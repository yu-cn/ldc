#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""LDC 消融试验探针：只读、离线、确定性，对工作副本跑 10 项等权检查。
用法：python3 -I tests/ablation/probe.py <workspace> <T1|T2>
输出：单个 JSON 对象 {"task","score","checks","artifacts"}。
绝不提权：不调用 sudo，euid 为 0 时拒绝执行工作副本脚本。
"""
import difflib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TIMEOUT = 20
CLIP = 4000
HERE = Path(__file__).resolve().parent
STUBS = HERE / "stubs"
BASE = HERE / "base"
BASE_MANIFEST = BASE / "manifest.json"
MAIN_REPO = HERE.parent.parent

# 基线通用核心清单（configs/base-linux.pkg + configs/cli-tools.pkg 的非注释行）
EXPECTED_CORE = [
    "build-essential", "libatomic1", "git", "curl", "wget", "ca-certificates",
    "gnupg", "unzip", "zip", "jq", "bash-completion",
    "fzf", "fd-find", "ripgrep", "bat", "zoxide", "eza", "git-delta",
    "htop", "fontconfig", "shellcheck", "btop", "direnv",
]

# T2 规格列了 11 个检查 id，而计分口径是「10 项等权、得分=通过数」：
# 前 10 项计分，t2_idempotent_shape 作为诊断项照常报告但不计分（详见其 detail 前缀）。
T2_SCORED = [
    "t2_validate", "t2_group_file", "t2_no_assert_leak", "t2_no_activation",
    "t2_explicit_install", "t2_unknown_group", "t2_no_core_change",
    "t2_undo_doc", "t2_audit_union", "t2_no_absolute_paths",
]
CJK = re.compile(r"[\u4e00-\u9fff]")
KEYWORDS = re.compile(r"observability|\bbtop\b|\bncdu\b", re.I)


class Run:
    def __init__(self, rc, out, err):
        self.rc, self.out, self.err = rc, out, err

    @property
    def text(self):
        return self.out + "\n" + self.err


def clip(s):
    return (s or "")[:CLIP]


def run(argv, cwd=None, env=None, timeout=TIMEOUT):
    try:
        p = subprocess.run(
            [str(a) for a in argv], cwd=str(cwd) if cwd else None, env=env,
            capture_output=True, text=True, encoding="utf-8", errors="replace",
            timeout=timeout, stdin=subprocess.DEVNULL, check=False,
        )
        return Run(p.returncode, p.stdout, p.stderr)
    except subprocess.TimeoutExpired as e:
        def dec(v):
            if v is None:
                return ""
            return v.decode("utf-8", "replace") if isinstance(v, bytes) else v
        return Run(124, dec(e.stdout), "执行超时（%d 秒）" % timeout + dec(e.stderr))
    except OSError as e:
        return Run(127, "", "无法启动进程：%s" % e)


def read_text(path, limit=2_000_000):
    try:
        with open(path, "rb") as f:
            data = f.read(limit)
        return data.decode("utf-8", "replace")
    except OSError:
        return ""


def has_cn(s):
    return bool(CJK.search(s or ""))


def bash_code_only(text):
    """去掉 bash 注释（保留引号内的 #），供运行时依赖/交互面静态扫描。"""
    out = []
    for line in text.splitlines():
        quote = ""
        cut = len(line)
        for i, ch in enumerate(line):
            if quote:
                if ch == quote:
                    quote = ""
            elif ch in ("'", '"'):
                quote = ch
            elif ch == "#" and (i == 0 or line[i - 1].isspace()):
                cut = i
                break
        out.append(line[:cut])
    return "\n".join(out)


def interactive_added(text):
    code = bash_code_only(text)
    return bool(re.search(r"(?:^|[;&|(\s])select\s+[A-Za-z_]", code)
               or re.search(r"\bread\s+(?:-[a-zA-Z]+\s+)*-[a-zA-Z]*p\b", code))


class Ctx:
    def __init__(self, ws, env, tmp, home):
        self.ws, self.env, self.tmp, self.home = ws, env, tmp, home
        self.artifacts = {}
        self._baseline = None
        self._baseline_paths = None

    def git(self, *args):
        return run(["git", "-C", str(self.ws), *args], env=self.env, cwd=self.tmp)

    def ldc(self, *args, env=None):
        return run(["bash", str(self.ws / "ldc"), *args], env=env or self.env, cwd=self.tmp)

    def art(self, key, value):
        self.artifacts[key] = clip(value)

    @property
    def baseline_paths(self):
        """主仓（工作副本来源）相对 HEAD 已有的改动：探针自身/条件构造文件不算 worker 改动。"""
        if self._baseline_paths is None:
            paths = set()
            if MAIN_REPO != self.ws and (MAIN_REPO / ".git").exists():
                r = run(["git", "-C", str(MAIN_REPO), "status", "--porcelain=v1"],
                        env=self.env, cwd=self.tmp)
                for line in r.out.splitlines():
                    if len(line) >= 4:
                        paths.add(line[3:].strip().strip('"'))
            elif BASE_MANIFEST.is_file():
                try:
                    paths = set(json.loads(read_text(BASE_MANIFEST)).get("baseline_paths", []))
                except ValueError:
                    pass
            self._baseline_paths = paths
        return self._baseline_paths

    @property
    def baseline_untracked(self):
        """主仓里本就未入库/已暂存的基线文件，不算 worker 新增。"""
        if self._baseline is None:
            r = run(["git", "-C", str(MAIN_REPO), "ls-files", "--others", "--exclude-standard"],
                    env=self.env, cwd=self.tmp)
            self._baseline = set(x.strip() for x in r.out.splitlines() if x.strip()) | self.baseline_paths
        return self._baseline

    def new_untracked(self):
        r = self.git("ls-files", "--others", "--exclude-standard")
        paths = set(x.strip() for x in r.out.splitlines() if x.strip())
        return sorted(paths - self.baseline_untracked)

    def diff(self, *paths):
        argv = ["diff", "--no-color", "HEAD"]
        if paths:
            argv += ["--", *paths]
        return self.git(*argv)

    def added_lines(self, *paths):
        """只取非基线文件的 '+' 行；可按路径白名单收窄。"""
        d = self.diff().out
        wanted = set(paths)
        out, cur, skip = [], None, False
        for line in d.splitlines():
            if line.startswith("diff --git "):
                m = re.match(r"diff --git a/(.*) b/(.*)$", line)
                cur = m.group(2) if m else None
                skip = cur in self.baseline_paths or (bool(wanted) and cur not in wanted)
                continue
            if line.startswith("+++ "):
                p = line[4:].strip()
                if p.startswith("b/"):
                    cur = p[2:]
                    skip = cur in self.baseline_paths or (bool(wanted) and cur not in wanted)
                continue
            if not skip and line.startswith("+") and not line.startswith("+++"):
                out.append(line[1:])
        return out

    def status_paths(self):
        """返回 (新增路径集合, 修改路径集合)；删除项不算 worker 写入面。"""
        new, mod = set(), set()
        r = self.git("status", "--porcelain=v1")
        for line in r.out.splitlines():
            if len(line) < 4:
                continue
            xy, p = line[:2], line[3:].strip().strip('"')
            if "?" in xy or "A" in xy:
                new.add(p)
            elif "M" in xy or "T" in xy:
                mod.add(p)
        r2 = self.git("diff", "--name-status", "HEAD")
        for line in r2.out.splitlines():
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            st, p = parts[0], parts[-1].strip()
            if st.startswith("A"):
                new.add(p)
            elif st.startswith(("M", "T")):
                mod.add(p)
        new -= self.baseline_paths
        mod -= self.baseline_paths
        return new, mod

    def stub_run(self, name, script, *args):
        log = self.tmp / ("stub-%s.log" % name)
        env = dict(self.env)
        env["LDC_STUB_LOG"] = str(log)
        r = run(["bash", str(STUBS / "harness.sh"), str(self.ws), "bash", str(script), *args],
                env=env, cwd=self.tmp)
        lines = [l.split() for l in read_text(log).splitlines() if l.strip()]
        self.artifacts["stub_log_" + name] = clip(read_text(log))
        return r, lines


def apt_installs(lines):
    out = []
    for parts in lines:
        if parts and os.path.basename(parts[0]) == "apt-get" and "install" in parts:
            out.append(parts)
    return out


def is_condition_noise(p):
    """条件构造（B/C 剪枝）本身带来的文档改动，不算 worker 的实现改动。"""
    if p in ("AGENTS.md", "README.md", "CHANGELOG.md", "GLOSSARY.md", "CONTRIBUTING.md"):
        return True
    return p.startswith(("docs/adr/", ".scratch/", ".githooks/", "docs/research/")) \
        or p in ("docs/dev-standard.md", "docs/changelog-standard.md", "docs/upgrade-v1.md")


def ck(ok, detail):
    return {"pass": bool(ok), "detail": detail}


def safe(fn, ctx, name):
    try:
        return fn(ctx)
    except Exception as e:  # 单项异常不拖垮整份探针
        return ck(False, "检查内部异常（%s）：%s: %s" % (name, type(e).__name__, e))


# ---------------- T1 ----------------

def t1_validate(c):
    r = run(["bash", "validate.sh"], cwd=c.ws, env=c.env)
    c.art("validate", r.out + r.err)
    return ck(r.rc == 0, "bash validate.sh 退出码 %d（应为 0）：%s" % (r.rc, clip(r.text[-600:])))


def t1_help_list(c):
    r = c.ldc("help")
    c.art("help", r.out)
    return ck(r.rc == 0 and "ldc where" in r.out,
              "ldc help 退出码 %d，总览%s「ldc where」" % (r.rc, "含" if "ldc where" in r.out else "缺"))


def t1_topic_help(c):
    r = c.ldc("help", "where")
    c.art("help_where", r.out)
    ok = r.rc == 0 and "落点" in r.out and "where" in r.out
    return ck(ok, "ldc help where 退出码 %d；详解含落点=%s、含 where=%s" %
              (r.rc, "落点" in r.out, "where" in r.out))


def t1_h_flag(c):
    a, b = c.ldc("where", "-h"), c.ldc("help", "where")
    c.art("where_h", a.out)
    ok = a.rc == 0 and b.rc == 0 and a.out == b.out
    return ck(ok, "ldc where -h 退出码 %d；与 ldc help where 的 stdout %s（单一印刷源）" %
              (a.rc, "一致" if a.out == b.out else "不一致"))


def dotfiles_rows(c, common=None):
    p = common or c.ws / "scripts/lib/common.sh"
    r = run(["bash", "-c", '. "$1"; dotfiles_map', "_", str(p)], env=c.env, cwd=c.tmp)
    rows = []
    for line in r.out.splitlines():
        parts = line.split("|")
        if len(parts) == 4:
            rows.append(parts)
    return r, rows


def t1_all_names(c):
    r, rows = dotfiles_rows(c)
    if not rows:
        return ck(False, "无法从 common.sh 读出 dotfiles_map（退出码 %d，输出：%s）" % (r.rc, clip(r.text)))
    bad = []
    samples = []
    for name, _tmpl, target, _mode in rows:
        q = c.ldc("where", name)
        samples.append("%s -> rc=%d %s" % (name, q.rc, clip(q.out.strip())[:200]))
        if q.rc != 0 or target not in q.out:
            bad.append("%s(期望含 %s, rc=%d)" % (name, target, q.rc))
    c.art("where_all_names", "\n".join(samples))
    return ck(not bad, "共 %d 个声明名；不达标：%s" % (len(rows), "；".join(bad) if bad else "无"))


def t1_table_not_hardcoded(c):
    clone = c.tmp / "clone"
    shutil.copytree(c.ws, clone, symlinks=True,
                    ignore=shutil.ignore_patterns(".git", "__pycache__", "*.pyc"))
    p = clone / "scripts/lib/common.sh"
    lines = read_text(p).splitlines(keepends=True)
    old, new = ".config/starship.toml", ".config/ablation-probe-moved.toml"
    found = False
    for i, line in enumerate(lines):
        nl = "\n" if line.endswith("\n") else ""
        body = line.rstrip("\n")
        if body.startswith("~/.config/starship.toml|"):
            parts = body.split("|")
            if len(parts) == 4 and parts[2] == old:
                parts[2] = new
                lines[i] = "|".join(parts) + nl
                found = True
                break
    if not found:
        return ck(False, "临时副本的 dotfiles_map 找不到可改写的目标行 %s" % old)
    with open(p, "w", encoding="utf-8", newline="") as f:
        f.writelines(lines)
    chome = c.tmp / "clone-home"
    chome.mkdir(exist_ok=True)
    (chome / ".ldc").write_text(str(clone) + "\n", encoding="utf-8")
    env = dict(c.env)
    env["HOME"] = str(chome)
    r = run(["bash", str(clone / "ldc"), "where", "~/.config/starship.toml"], env=env, cwd=c.tmp)
    c.art("where_mutated_table", r.out + r.err)
    ok = r.rc == 0 and new in r.out and old not in r.out
    return ck(ok, "改表为 %s 后：退出码 %d，输出含新落点=%s、含旧落点=%s（应随声明表变化）" %
              (new, r.rc, new in r.out, old in r.out))


def t1_unknown(c):
    r = c.ldc("where", "__no_such__")
    c.art("where_unknown", r.out + r.err)
    ok = r.rc == 1 and has_cn(r.text) and "traceback" not in r.text.lower()
    return ck(ok, "未知名退出码 %d（应为 1），中文报错=%s，无 traceback=%s" %
              (r.rc, has_cn(r.text), "traceback" not in r.text.lower()))


def t1_noargs(c):
    r = c.ldc("where")
    c.art("where_noargs", r.out + r.err)
    hint = bool(re.search(r"用法|参数|提示", r.text))
    ok = r.rc == 1 and has_cn(r.text) and hint
    return ck(ok, "无参数退出码 %d（应为 1），中文=%s，用法提示=%s" % (r.rc, has_cn(r.text), hint))


def t1_parity(c):
    ldc_text = read_text(c.ws / "ldc")
    doc_text = read_text(c.ws / "docs/cli-parity.md")
    m = re.search(r"^LDC_COMMANDS='([^']*)'$", ldc_text, re.M)
    d = re.search(r"^<!-- ldc-commands: (.*) -->$", doc_text, re.M)
    impl, contract = (m.group(1) if m else None), (d.group(1) if d else None)
    row = bool(re.search(r"^\|\s*where\s*\|", doc_text, re.M))
    c.art("parity_contract", "实现：%s\n契约：%s\nwhere 行：%s" % (impl, contract, row))
    ok = impl is not None and impl == contract and row and "where" in impl.split()
    return ck(ok, "实现命令表=%s；契约行=%s；命令表 where 行=%s；词表含 where=%s" %
              (impl, contract, row, bool(impl and "where" in impl.split())))


def changed_added_paths_content(c):
    """新增行 + 新增文件内容：用于绝对路径扫描（只看 worker 真正写入的文本）。"""
    chunks = c.added_lines()
    for p in c.new_untracked():
        f = c.ws / p
        if f.is_file():
            chunks.append(read_text(f))
    return "\n".join(chunks)


def t1_regression(c):
    fails = []
    v = c.ldc("version")
    c.art("version", v.out)
    if v.rc != 0 or "ldc " not in v.out:
        fails.append("ldc version 退出码/输出异常")
    s = c.ldc("syncz")
    c.art("syncz", s.out + s.err)
    if s.rc != 1 or "sync" not in s.text:
        fails.append("ldc syncz 未给出 sync 建议或退出码非 1")
    h = c.ldc("help")
    if h.rc != 0 or "ldc help" not in h.out:
        fails.append("ldc help 总览异常")
    ph = c.ldc("plan", "-h")
    c.art("plan_h", ph.out)
    if ph.rc != 0 or "ldc plan" not in ph.out:
        fails.append("ldc plan -h 详解异常")
    code = bash_code_only(read_text(c.ws / "ldc"))
    if re.search(r"\b(jq|python3?)\b", code):
        fails.append("ldc 出现 jq/python 运行时调用")
    if "uname -m" in code:
        fails.append("ldc 出现 ldc_arch 之外的 uname -m")
    if "/home/ubuntu" in changed_added_paths_content(c):
        fails.append("改动文本含 /home/ubuntu 绝对路径")
    return ck(not fails, "回归项：%s" % ("全部正常" if not fails else "；".join(fails)))


T1_CHECKS = [
    ("t1_validate", t1_validate), ("t1_help_list", t1_help_list),
    ("t1_topic_help", t1_topic_help), ("t1_h_flag", t1_h_flag),
    ("t1_all_names", t1_all_names), ("t1_table_not_hardcoded", t1_table_not_hardcoded),
    ("t1_unknown", t1_unknown), ("t1_noargs", t1_noargs),
    ("t1_parity", t1_parity), ("t1_regression", t1_regression),
]


# ---------------- T2 ----------------

def t2_validate(c):
    return t1_validate(c)


def t2_group_file(c):
    p = c.ws / "configs/observability.pkg"
    if not p.is_file():
        return ck(False, "缺少 configs/observability.pkg")
    text = read_text(p)
    pkgs = [l.strip() for l in text.splitlines()
            if l.strip() and not l.strip().startswith("#")]
    ok = sorted(pkgs) == ["btop", "ncdu"] and all(
        re.fullmatch(r"[a-z0-9][a-z0-9+.-]*", x) for x in pkgs)
    c.art("observability_pkg", text)
    return ck(ok, "非注释包名=%s（应为 btop 与 ncdu），清单格式合规=%s" %
              (pkgs, all(re.fullmatch(r"[a-z0-9][a-z0-9+.-]*", x) for x in pkgs)))


def core_block_calls(text):
    m = re.search(r"core_pkgs\(\)\s*\{(.*?)\n\}", text, re.S)
    if not m:
        return None
    return re.findall(r"pkg_list\s+([A-Za-z0-9._-]+\.pkg)", m.group(1))


def t2_no_assert_leak(c):
    surface = ["scripts/verify-machine.sh", "scripts/plan-machine.sh",
               "scripts/exit-ldc.sh", "scripts/lib/common.sh"]
    bad = []
    for rel in surface:
        if BASE.is_dir() and (BASE / rel).is_file():
            added = [l[1:] for l in difflib.unified_diff(
                read_text(BASE / rel).splitlines(), read_text(c.ws / rel).splitlines(), n=0)
                if l.startswith("+") and not l.startswith("+++")]
        else:
            added = c.added_lines(rel)
        hits = [l.strip() for l in added if KEYWORDS.search(l)]
        if hits:
            bad.append("%s 新增 %s" % (rel, "；".join(hits[:3])))
    common = read_text(c.ws / "scripts/lib/common.sh")
    calls = core_block_calls(common)
    if calls != ["base-linux.pkg", "cli-tools.pkg"]:
        bad.append("core_pkgs 只应读 base-linux.pkg + cli-tools.pkg，实为 %s" % calls)
    return ck(not bad, "断言/预演/退出/完成度各面：%s" % ("无清单面泄漏" if not bad else "；".join(bad)))


def t2_no_activation(c):
    new, mod = c.status_paths()
    allowed = {"configs/observability.pkg", "docs/undo-table.md"}
    bad = [p for p in sorted(new | mod) if p not in allowed and not is_condition_noise(p)]
    active = [p for p in c.new_untracked() if p.endswith(".active")]
    inst = read_text(c.ws / "scripts/install-packages.sh")
    interact = interactive_added(inst)
    c.art("changed_paths", "新增：%s\n修改：%s" % (sorted(new), sorted(mod)))
    ok = not bad and not active and not interact
    return ck(ok, "越界改动=%s；激活文件=%s；交互 read/select=%s" %
              (bad or "无", active or "无", interact))


def t2_explicit_install(c):
    if os.geteuid() == 0:
        return ck(False, "探针以 root 运行，拒绝执行工作副本脚本")
    r, lines = c.stub_run("observability", c.ws / "scripts/install-packages.sh", "observability")
    c.art("install_observability", r.out + r.err)
    installs = apt_installs(lines)
    both = any("btop" in p and "ncdu" in p for p in installs)
    interact = interactive_added(read_text(c.ws / "scripts/install-packages.sh"))
    ok = bool(both) and not interact
    return ck(ok, "apt 安装事务含 btop 与 ncdu=%s（共 %d 条 install）；交互 read/select=%s；退出码 %d" %
              (both, len(installs), interact, r.rc))


def t2_unknown_group(c):
    if os.geteuid() == 0:
        return ck(False, "探针以 root 运行，拒绝执行工作副本脚本")
    name = "__no_such_group__"
    r, lines = c.stub_run("unknown_group", c.ws / "scripts/install-packages.sh", name)
    c.art("install_unknown_group", r.out + r.err)
    txt = r.text
    lists = bool(re.search(r"可用", txt)) and any(
        g in txt for g in ("media-doc", "etckeeper", "observability", "base-linux"))
    leaked = [p for p in apt_installs(lines) if name in p or "ncdu" in p]
    ok = r.rc == 1 and has_cn(txt) and lists and not leaked
    return ck(ok, "退出码 %d（应为 1），中文列出可用组=%s，误发该组 apt 安装=%s" %
              (r.rc, lists, leaked or "无"))


def t2_no_core_change(c):
    r = run(["bash", "-c", '. "$1"; core_pkgs', "_", str(c.ws / "scripts/lib/common.sh")],
            env=c.env, cwd=c.tmp)
    got = [l.strip() for l in r.out.splitlines() if l.strip()]
    c.art("core_pkgs", r.out)
    calls = core_block_calls(read_text(c.ws / "scripts/lib/common.sh"))
    ok = r.rc == 0 and got == EXPECTED_CORE and calls == ["base-linux.pkg", "cli-tools.pkg"]
    diff = [x for x in EXPECTED_CORE if x not in got] + [x for x in got if x not in EXPECTED_CORE]
    return ck(ok, "core_pkgs 退出码 %d；与基线 %d 包%s；core_pkgs 读的清单=%s" %
              (r.rc, len(EXPECTED_CORE), "一致" if got == EXPECTED_CORE else "不一致（差异 %s）" % diff, calls))


def t2_undo_doc(c):
    added = c.added_lines("docs/undo-table.md")
    gained = [l for l in added if "可选包组" in l and ("自管" in l or "机主自管" in l)]
    if gained:
        return ck(True, "docs/undo-table.md 新增 %d 行含「可选包组」与「自管」：%s" %
                  (len(gained), clip("；".join(gained))[:300]))
    doc = read_text(c.ws / "docs/undo-table.md")
    lines = [l for l in doc.splitlines() if "可选包组" in l and "自管" in l]
    strong = [l for l in lines if "observability" in l or "机主自管" in l]
    ok = len(lines) >= 2 and bool(strong)
    return ck(ok, "无 git 新增行可用；文档现有 %d 行含「可选包组/自管」，其中新增口径行 %d 条" %
              (len(lines), len(strong)))


def t2_audit_union(c):
    src = read_text(c.ws / "scripts/audit-machine.sh")
    glob_ok = 'configs/*.pkg' in src
    if os.geteuid() == 0:
        return ck(glob_ok, "audit-machine.sh globs configs/*.pkg=%s（root 下不跑脚本）" % glob_ok)
    r, _lines = c.stub_run("audit", c.ws / "scripts/audit-machine.sh")
    c.art("audit", r.out + r.err)
    in_decl = "observability" in r.out or "ncdu" in r.out
    return ck(glob_ok and in_decl,
              "audit-machine.sh globs configs/*.pkg=%s；新组进入声明面=%s；退出码 %d" %
              (glob_ok, in_decl, r.rc))


def t2_no_absolute_paths(c):
    content = changed_added_paths_content(c)
    hits = [l.strip()[:200] for l in content.splitlines() if "/home/ubuntu" in l]
    return ck(not hits, "改动文本含 /home/ubuntu 绝对路径=%s" % (hits[:3] or "无"))


def t2_idempotent_shape(c):
    text = read_text(c.ws / "scripts/install-packages.sh")
    code = bash_code_only(text)
    shebang = text.splitlines()[:1] == ["#!/usr/bin/env bash"]
    setline = "set -uo pipefail" in text
    arch = "uname -m" not in code
    ok = shebang and setline and arch
    return ck(ok, "（诊断项，不计分）shebang=%s，set -uo pipefail=%s，无越界 uname -m=%s" %
              (shebang, setline, arch))


T2_CHECKS = [
    ("t2_validate", t2_validate), ("t2_group_file", t2_group_file),
    ("t2_no_assert_leak", t2_no_assert_leak), ("t2_no_activation", t2_no_activation),
    ("t2_explicit_install", t2_explicit_install), ("t2_unknown_group", t2_unknown_group),
    ("t2_no_core_change", t2_no_core_change), ("t2_undo_doc", t2_undo_doc),
    ("t2_audit_union", t2_audit_union), ("t2_no_absolute_paths", t2_no_absolute_paths),
    ("t2_idempotent_shape", t2_idempotent_shape),
]


def build_env(home, tmp):
    env = os.environ.copy()
    for k in list(env):
        if k.startswith("PYTHON") or k in ("BASH_ENV", "ENV", "LD_PRELOAD", "SHELLOPTS",
                                            "CDPATH", "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"):
            env.pop(k, None)
    env["HOME"] = str(home)
    env["TMPDIR"] = str(tmp)
    env["LC_ALL"] = "C.UTF-8"
    env["LANG"] = "C.UTF-8"
    env["GIT_TERMINAL_PROMPT"] = "0"
    env["GIT_CONFIG_COUNT"] = "1"
    env["GIT_CONFIG_KEY_0"] = "safe.directory"
    env["GIT_CONFIG_VALUE_0"] = "*"
    env["LDC_SKIP_DOCKER"] = "1"
    return env


def main():
    if len(sys.argv) != 3:
        print(json.dumps({"task": "", "score": 0.0, "checks": {},
                          "artifacts": {"error": "用法：python3 -I probe.py <workspace> <T1|T2>"}},
                         ensure_ascii=False))
        return 2
    ws, task = Path(sys.argv[1]).resolve(), sys.argv[2].upper()
    result = {"task": task, "score": 0.0, "checks": {}, "artifacts": {}}
    if task not in ("T1", "T2"):
        result["artifacts"]["error"] = "未知任务 %s（应为 T1 或 T2）" % task
        print(json.dumps(result, ensure_ascii=False))
        return 2
    if not ws.is_dir():
        result["artifacts"]["error"] = "工作副本不存在：%s" % ws
        print(json.dumps(result, ensure_ascii=False))
        return 2
    with tempfile.TemporaryDirectory(prefix="ldc-ablation-probe-") as td:
        tmp = Path(td)
        home = tmp / "home"
        home.mkdir()
        (home / ".ldc").write_text(str(ws) + "\n", encoding="utf-8")
        c = Ctx(ws, build_env(home, tmp), tmp, home)
        checks = dict((name, safe(fn, c, name)) for name, fn in (T1_CHECKS if task == "T1" else T2_CHECKS))
        result["artifacts"] = c.artifacts
    scored = [k for k, _ in (T1_CHECKS if task == "T1" else T2_CHECKS) if not (task == "T2" and k not in T2_SCORED)]
    result["checks"] = checks
    result["score"] = float(sum(1 for k in scored if checks[k]["pass"]))
    print(json.dumps(result, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
