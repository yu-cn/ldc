#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""盲化打包：python3 -I tests/ablation/collect.py <workspace> <run-id> <out-dir>
在 <out-dir>/<random-id>/ 写 diff.patch / artifacts.json / task.json；
在 <out-dir>/../mapping.json 写本地映射（唯一含 condition/replicate/run-id 的文件）。
"""
import difflib
import json
import os
import re
import secrets
import subprocess
import sys
from pathlib import Path

TIMEOUT = 20
HERE = Path(__file__).resolve().parent
MAIN_REPO = HERE.parent.parent

CONVENTIONAL = re.compile(
    r"(?im)^\s*(?:feat|fix|docs|chore|refactor|test|style|perf|build|ci|revert)(\([^)]*\))?!?:\s.*$")
SHA40 = re.compile(r"(?i)\b[0-9a-f]{40}\b")
SHASHORT = re.compile(r"(?i)\bg?[0-9a-f]{7,39}\b")
RUNTOKEN = re.compile(r"\b[ABC][-_](?:T[12])[-_]r?[123]\b")


def read_text(p, limit=4_000_000):
    try:
        with open(p, "rb") as f:
            return f.read(limit).decode("utf-8", "replace")
    except OSError:
        return ""


def git(ws, *args):
    try:
        p = subprocess.run(["git", "-C", str(ws), *args], capture_output=True,
                           text=True, encoding="utf-8", errors="replace",
                           timeout=TIMEOUT, check=False, stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout, p.stderr
    except (OSError, subprocess.TimeoutExpired):
        return 127, "", ""


def branch_names(ws):
    out = set(["main", "master", "origin/main", "origin/master"])
    _rc, o, _e = git(ws, "branch", "-a", "--format=%(refname:short)")
    for line in o.splitlines():
        line = line.strip()
        if line:
            out.add(line)
    _rc, o, _e = git(ws, "symbolic-ref", "--short", "HEAD")
    if o.strip():
        out.add(o.strip())
    return sorted(out, key=len, reverse=True)


def make_neutralizer(branches, run_id, paths=True):
    def f(text):
        if not isinstance(text, str):
            return text
        if paths:
            text = re.sub(r"/tmp/ldc-ablation/[^\s\"'<>)]*", "<WORKSPACE>", text)
            text = re.sub(r"/home/ubuntu/dev/ldc[^\s\"'<>)]*", "<REPO>", text)
        text = SHA40.sub("<SHA>", text)
        text = SHASHORT.sub("<SHA>", text)
        for b in branches:
            if b:
                text = re.sub(r"(?<![\w/.-])" + re.escape(b) + r"(?![\w/.-])", "<BRANCH>", text)
        text = re.sub(r"(?im)^(?:commit|From|Subject)\s+[0-9a-f<].*$", "<COMMIT-NOTE>", text)
        text = CONVENTIONAL.sub("<COMMIT-NOTE>", text)
        if run_id:
            text = text.replace(run_id, "<RUN>")
            text = text.replace(run_id.upper(), "<RUN>")
            text = text.replace(run_id.lower(), "<RUN>")
        text = RUNTOKEN.sub("<RUN>", text)
        return text
    return f


def neutralize_obj(obj, f):
    if isinstance(obj, str):
        return f(obj)
    if isinstance(obj, dict):
        return dict((f(str(k)), neutralize_obj(v, f)) for k, v in obj.items())
    if isinstance(obj, list):
        return [neutralize_obj(x, f) for x in obj]
    if isinstance(obj, tuple):
        return [neutralize_obj(x, f) for x in obj]
    return obj


def baseline_paths(ws):
    """主仓相对 HEAD 已有改动（探针自身 / 条件构造 / 文本面基础设施），不进盲化补丁。"""
    if MAIN_REPO != ws and (MAIN_REPO / ".git").exists():
        _rc, o, _e = git(MAIN_REPO, "status", "--porcelain=v1")
        return set(line[3:].strip().strip('"') for line in o.splitlines() if len(line) >= 4)
    manifest = HERE / "base" / "manifest.json"
    if manifest.is_file():
        try:
            return set(json.loads(read_text(manifest)).get("baseline_paths", []))
        except ValueError:
            pass
    return set()


def baseline_untracked(ws):
    _rc, o, _e = git(MAIN_REPO, "ls-files", "--others", "--exclude-standard")
    return set(x.strip() for x in o.splitlines() if x.strip()) | baseline_paths(ws)


def new_untracked(ws):
    _rc, o, _e = git(ws, "ls-files", "--others", "--exclude-standard")
    return sorted(set(x.strip() for x in o.splitlines() if x.strip()) - baseline_untracked(ws))


def filter_diff(diff, excluded):
    """按 diff --git 块剔除基线文件；返回保留下来的补丁文本。"""
    out, keep = [], True
    for line in diff.splitlines(keepends=True):
        if line.startswith("diff --git "):
            m = re.match(r"diff --git a/(.*) b/(.*)$", line.rstrip("\n"))
            keep = bool(m) and m.group(2) not in excluded
        if keep:
            out.append(line)
    return "".join(out)


def new_file_patch(ws, rel):
    p = ws / rel
    if not p.is_file():
        return ""
    try:
        if b"\0" in p.read_bytes()[:4096]:
            return ""
    except OSError:
        return ""
    lines = read_text(p).splitlines(keepends=True)
    out = ["diff --git a/%s b/%s\n" % (rel, rel), "new file mode 100644\n",
           "--- /dev/null\n", "+++ b/%s\n" % rel,
           "@@ -0,0 +1,%d @@\n" % len(lines)]
    out += ["+" + (l if l.endswith("\n") else l + "\n\\ No newline at end of file\n") for l in lines]
    return "".join(out)


def build_patch(ws):
    rc, out, err = git(ws, "diff", "--no-color", "HEAD")
    excluded = baseline_paths(ws)
    if rc != 0:
        # 无 .git 回退：与主仓同名文件对比，仅列差异；不把条件构造的文档剪枝当 worker 改动
        chunks = ["# 无 .git：回退为与主仓对照的补丁\n"]
        for p in sorted(ws.rglob("*")):
            if not p.is_file() or ".git" in p.parts:
                continue
            rel = str(p.relative_to(ws))
            if rel in excluded or rel.startswith(("docs/adr/", ".scratch/", "logs/")) \
                    or rel in ("AGENTS.md", "README.md"):
                continue
            base = MAIN_REPO / rel
            cur = read_text(p).splitlines(keepends=True)
            old = read_text(base).splitlines(keepends=True) if base.is_file() else []
            if cur != old:
                chunks += list(difflib.unified_diff(old, cur, fromfile="a/" + rel, tofile="b/" + rel))
        return "".join(chunks)[:800000]
    parts = [filter_diff(out, excluded)]
    for rel in new_untracked(ws):
        parts.append(new_file_patch(ws, rel))
    return "".join(parts)


def parse_meta(run_id):
    """从 run-id 里取 condition/task/replicate；取不到置 null。"""
    cond = task = rep = None
    for t in re.split(r"[^A-Za-z0-9]+", run_id.upper()):
        if not t:
            continue
        if t in ("A", "B", "C") or re.fullmatch(r"COND(?:ITION)?[ABC]", t):
            cond = cond or t[-1]
        if re.fullmatch(r"TASKT?[12]|T[12]", t):
            task = task or ("T" + t[-1])
        if re.fullmatch(r"R(?:EP|EPLICATE|EPLICATION)?[0-9]+|[0-9]", t):
            m = re.search(r"[0-9]+", t)
            if m and rep is None:
                rep = int(m.group())
    return cond, task, rep


def probe_artifacts(ws, task):
    if not task:
        return {"error": "run-id 中无法判定任务，未运行探针"}
    try:
        p = subprocess.run([sys.executable, "-I", str(HERE / "probe.py"), str(ws), task],
                           capture_output=True, text=True, encoding="utf-8", errors="replace",
                           timeout=120, check=False, stdin=subprocess.DEVNULL)
        return json.loads(p.stdout)
    except (OSError, subprocess.TimeoutExpired, ValueError) as e:
        return {"error": "探针不可用：%s: %s" % (type(e).__name__, e)}


def task_bundle(task):
    path = HERE / "tasks" / (task.lower() + ".json") if task else None
    if path and path.is_file():
        try:
            data = json.loads(read_text(path))
            return {"id": data.get("id"), "prompt": data.get("prompt"),
                    "stress_tests": data.get("stress_tests", [])}
        except ValueError:
            pass
    return {"id": task, "prompt": "", "stress_tests": []}


def write_json(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                    encoding="utf-8")


def main():
    if len(sys.argv) != 4:
        print(json.dumps({"error": "用法：python3 -I collect.py <workspace> <run-id> <out-dir>"},
                         ensure_ascii=False))
        return 2
    ws, run_id, out_dir = Path(sys.argv[1]).resolve(), sys.argv[2], Path(sys.argv[3]).resolve()
    if not ws.is_dir():
        print(json.dumps({"error": "工作副本不存在：%s" % ws}, ensure_ascii=False))
        return 2
    out_dir.mkdir(parents=True, exist_ok=True)
    rid = secrets.token_hex(8)
    bundle = out_dir / rid
    while bundle.exists():
        rid = secrets.token_hex(8)
        bundle = out_dir / rid
    bundle.mkdir()

    cond, task, rep = parse_meta(run_id)
    branches = branch_names(ws)
    neutral = make_neutralizer(branches, run_id, paths=True)
    light = make_neutralizer(branches, run_id, paths=False)

    (bundle / "diff.patch").write_text(neutral(build_patch(ws)), encoding="utf-8")
    write_json(bundle / "artifacts.json", neutralize_obj(probe_artifacts(ws, task), neutral))
    write_json(bundle / "task.json", neutralize_obj(task_bundle(task), light))

    mapping_path = out_dir.parent / "mapping.json"
    try:
        mapping = json.loads(read_text(mapping_path)) if mapping_path.is_file() else {}
        if not isinstance(mapping, dict):
            mapping = {}
    except ValueError:
        mapping = {}
    mapping[rid] = {"run-id": run_id, "condition": cond, "task": task, "replicate": rep}
    write_json(mapping_path, mapping)
    print(json.dumps({"random_id": rid, "bundle": str(bundle), "mapping": str(mapping_path),
                      "task": task}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
