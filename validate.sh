#!/usr/bin/env bash
# validate.sh — 无副作用校验入口（独立可用，不需要 root）：
#   1. bash -n 全部脚本     2. shellcheck（已装则硬把关；未装警告放行——CI 兜底）
#   3. 清单格式检查（.pkg / .gsettings / 版本钉子 / dotfiles 模板在位）+ 关键机制自测（离线单测）
# pre-commit 钩子与 CI validate.yml 跑的也是本脚本（校验口径单一来源）。
# --preflight：只跑 1 与 3 的清单格式段（跳过 shellcheck 与机制自测）——bootstrap 第 2 阶段用：
#   用户机器上只验「声明是否可读」；lint 与自测守的是开发者，归 pre-commit / CI（ADR-0027）
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
. "$ROOT/scripts/lib/common.sh"
PREFLIGHT=0
[ "${1:-}" = "--preflight" ] && PREFLIGHT=1
fail=0

# 受检脚本面：三个根入口 + scripts/ 递归 + 钩子（pre-commit 为 POSIX sh，bash -n 可解析其子集）
sh_files=("$ROOT/bootstrap.sh" "$ROOT/validate.sh" "$ROOT/ldc" "$ROOT/.githooks/pre-commit")
while IFS= read -r f; do
    sh_files+=("$f")
done < <(find "$ROOT/scripts" -type f -name '*.sh' | sort)

phase 'Validate 1/3 · bash 语法检查（bash -n）'
for f in "${sh_files[@]}"; do
    rel=${f#"$ROOT"/}
    if bash -n "$f" 2>/dev/null; then
        step "$rel" OK
    else
        step "$rel" FAIL "$(bash -n "$f" 2>&1 | head -n 1)"
        fail=$((fail + 1))
    fi
done

phase 'Validate 2/3 · shellcheck'
if [ "$PREFLIGHT" -eq 1 ]; then
    step shellcheck SKIP '--preflight：开发面把关归 pre-commit / CI（ADR-0027）'
elif have shellcheck; then
    for f in "${sh_files[@]}"; do
        rel=${f#"$ROOT"/}
        out=$(shellcheck --severity=warning "$f" 2>&1)
        if [ $? -eq 0 ]; then
            step "$rel" OK
        else
            step "$rel" FAIL "$(printf '%s\n' "$out" | grep -E 'In .* line' | head -n 3 | tr '\n' ' ')"
            fail=$((fail + 1))
        fi
    done
else
    step shellcheck SKIP '未安装——本机警告放行（root 阶段 cli-tools.pkg 装上后自动把关；CI 必查兜底）'
fi

phase 'Validate 3/3 · 清单格式与关键机制自测'
for m in "$ROOT"/configs/*.pkg; do
    rel=${m#"$ROOT"/}
    bad=$(grep -vE '^[[:space:]]*(#|$)' "$m" | grep -vE '^[a-z0-9][a-z0-9+.-]*$' || true)
    if [ -z "$bad" ]; then
        step "$rel" OK
    else
        step "$rel" FAIL "非包名行：$(printf '%s' "$bad" | head -n 1)"
        fail=$((fail + 1))
    fi
done
for m in "$ROOT"/configs/*.gsettings; do
    rel=${m#"$ROOT"/}
    bad=$(grep -vE '^[[:space:]]*(#|$)' "$m" \
          | grep -vE "^[a-zA-Z0-9.-]+[[:space:]]+[a-zA-Z0-9._-]+[[:space:]]+('[^']*'|true|false|\[[^]]*\])[[:space:]]*$" || true)
    if [ -z "$bad" ]; then
        step "$rel" OK
    else
        step "$rel" FAIL "格式应为 schema key value（value 为引号串/布尔/列表）：$(printf '%s' "$bad" | head -n 1)"
        fail=$((fail + 1))
    fi
done
# 版本钉子检查（ADR-0011 + ADR-0020 收紧）：版本行格式 + sha256 行必配——分架构四钉须双 arch 行、
# nerd-fonts 须无 arch 行；starship-version 本批补入（原检查清单漏它，实为五钉）
for v in mise-version uv-version starship-version lazygit-version nerd-fonts-version; do
    val=$(head -n1 "$ROOT/configs/$v" | tr -d '[:space:]')
    # 白名单外的异行：注释空行 / 版本行 / sha256 行（带或不带 arch）之外的任何行
    bad=$(grep -vE '^[[:space:]]*(#|$)|^[A-Za-z0-9][A-Za-z0-9.]*[[:space:]]*$|^sha256( (amd64|arm64))? [0-9a-f]{64}[[:space:]]*$' "$ROOT/configs/$v" || true)
    sha_ok=1
    if [ "$v" = nerd-fonts-version ]; then
        grep -qE '^sha256 [0-9a-f]{64}$' "$ROOT/configs/$v" || sha_ok=0
    else
        grep -qE '^sha256 amd64 [0-9a-f]{64}$' "$ROOT/configs/$v" || sha_ok=0
        grep -qE '^sha256 arm64 [0-9a-f]{64}$' "$ROOT/configs/$v" || sha_ok=0
    fi
    if [[ $val =~ ^[A-Za-z0-9][A-Za-z0-9.]*$ ]] && [ -z "$bad" ] && [ "$sha_ok" -eq 1 ]; then
        step "configs/$v" OK "$val"
    else
        step "configs/$v" FAIL "版本行须非空单行、sha256 行必配（$([ "$v" = nerd-fonts-version ] && echo '无 arch 单行' || echo '双 arch 齐备')，ADR-0011/0020）$([ -n "$bad" ] && printf '；异行：%s' "$(printf '%s' "$bad" | head -n 1)")"
        fail=$((fail + 1))
    fi
done
for f in dotfiles/linux/bashrc dotfiles/linux/gitconfig dotfiles/shared/starship.toml; do
    if [ -f "$ROOT/$f" ]; then
        step "$f" OK
    else
        step "$f" FAIL '模板缺失'
        fail=$((fail + 1))
    fi
done
# 关键机制自测（离线单测；CI 冒烟补真实下载面，这里补逻辑面）——开发面把关，bootstrap 预检不跑（ADR-0027）
self_tests() {
arch_ok=1
[ "$(ldc_arch x86_64)" = amd64 ] || arch_ok=0
[ "$(ldc_arch aarch64)" = arm64 ] || arch_ok=0
[ "$(ldc_arch arm64)" = arm64 ] || arch_ok=0
if ldc_arch riscv64 >/dev/null 2>&1; then arch_ok=0; fi
if [ "$arch_ok" -eq 1 ]; then
    step '架构映射自测（ldc_arch）' OK 'x86_64→amd64 · aarch64/arm64→arm64 · 其余拒绝'
else
    step '架构映射自测（ldc_arch）' FAIL '映射不符预期'
    fail=$((fail + 1))
fi
# version_matches 边界：钉子不得误配更长数字段（1.3.0 ≠ 11.3.0）
vm_ok=1
version_matches 'mise 2026.10.25 (commit abc)' '2026.10.25' || vm_ok=0
version_matches 'lazygit version=0.66.2, d1a2b3' '0.66.2' || vm_ok=0
if version_matches 'uv 11.3.0' '1.3.0'; then vm_ok=0; fi
if version_matches 'starship 1.27.10' '1.27.0'; then vm_ok=0; fi
if [ "$vm_ok" -eq 1 ]; then
    step '版本匹配自测（version_matches）' OK '命中两例 · 拒绝误配两例'
else
    step '版本匹配自测（version_matches）' FAIL '边界行为不符预期'
    fail=$((fail + 1))
fi
# .bashrc.local 迁移抽取自测：标记块 + nvm 三行块，段间空行（ADR-0003 核心机制）
fx=$(mktemp)
cat > "$fx" <<'FXEOF'
# 原生段（不迁移）
export A=1
# >>> block one >>>
inner1
# <<< block one <<<
export B=2
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"
export C=3
FXEOF
fx_expect='# >>> block one >>>
inner1
# <<< block one <<<

export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"'
if [ "$(bashrc_local_extract "$fx")" = "$fx_expect" ]; then
    step '迁移抽取自测（bashrc_local_extract）' OK '标记块 + nvm 块、段间空行'
else
    step '迁移抽取自测（bashrc_local_extract）' FAIL '抽取结果与预期不符'
    fail=$((fail + 1))
fi
rm -f "$fx"
# docker daemon 声明文件与合并语义：依赖 jq（base-linux 包，root 阶段安装）——
# validate 可能跑在裸机（bootstrap 第 2 阶段先于 root），未装时降级放行（CI root 腿兜底）
if ! have jq; then
    step 'daemon 声明与合并自测' SKIP 'jq 未装（root 阶段后自动启用；CI 兜底）'
else
    if jq empty "$ROOT/configs/docker-daemon.json" >/dev/null 2>&1; then
        step 'configs/docker-daemon.json' OK '合法 JSON'
    else
        step 'configs/docker-daemon.json' FAIL '非法 JSON'
        fail=$((fail + 1))
    fi
    # 受保护合并语义自测：声明叶键胜出（max-file 覆盖）、机器自有键保留（mirrors/labels）
    dj_ex='{"registry-mirrors":["https://m.example"],"log-opts":{"max-file":"5","labels":"x"}}'
    dj_dec='{"log-driver":"json-file","log-opts":{"max-size":"50m","max-file":"3"},"live-restore":true}'
    dj_want='{"registry-mirrors":["https://m.example"],"log-driver":"json-file","log-opts":{"max-size":"50m","max-file":"3","labels":"x"},"live-restore":true}'
    if [ "$(jq -n -cS --argjson a "$dj_ex" --argjson b "$dj_dec" '$a * $b')" = "$(printf '%s' "$dj_want" | jq -cS .)" ]; then
        step 'daemon 合并自测（受保护合并）' OK '声明叶胜出 · 机器键保留'
    else
        step 'daemon 合并自测（受保护合并）' FAIL '合并语义不符预期'
        fail=$((fail + 1))
    fi
fi
# ADR-0015 渲染模型自测：dotfiles_entry_state 状态判定（render ok/absent/drift/残形 · link ok/drift）
ds_ok=1
ds_dir=$(mktemp -d)
printf 'a\n' > "$ds_dir/t"
printf 'a\n' > "$ds_dir/same"
printf 'b\n' > "$ds_dir/diff"
[ "$(dotfiles_entry_state "$ds_dir/t" "$ds_dir/same" render)" = ok ] || ds_ok=0
[ "$(dotfiles_entry_state "$ds_dir/t" "$ds_dir/diff" render)" = drift ] || ds_ok=0
[ "$(dotfiles_entry_state "$ds_dir/t" "$ds_dir/none" render)" = absent ] || ds_ok=0
ln -s "$ds_dir/t" "$ds_dir/lnk"
[ "$(dotfiles_entry_state "$ds_dir/t" "$ds_dir/lnk" render)" = drift ] || ds_ok=0   # 渲染模型不容符号链接残形
[ "$(dotfiles_entry_state "$ds_dir/t" "$ds_dir/lnk" link)" = ok ] || ds_ok=0
ln -sf /nonexistent "$ds_dir/lnk2"
[ "$(dotfiles_entry_state "$ds_dir/t" "$ds_dir/lnk2" link)" = drift ] || ds_ok=0
printf 'c\n' > "$ds_dir/reg"
[ "$(dotfiles_entry_state "$ds_dir/t" "$ds_dir/reg" link)" = drift ] || ds_ok=0
rm -rf "$ds_dir"
if [ "$ds_ok" -eq 1 ]; then
    step '落点状态自测（dotfiles_entry_state）' OK 'render ok/absent/drift/残形 · link ok/drift'
else
    step '落点状态自测（dotfiles_entry_state）' FAIL '状态判定不符预期'
    fail=$((fail + 1))
fi
# 渲染账本与方向判定自测（ADR-0015 补注）：set/get 往返、单行覆写、多条目共存、四方向分类——
# 在 HOME 隔离的子壳里跑（账本路径随 $HOME 展开），不影响真实账本
rs_home=$(mktemp -d)
rs_verdict=$(
    HOME="$rs_home"
    unset XDG_STATE_HOME
    ok=1
    t="$HOME/t"; x="$HOME/x"
    printf 'v1\n' > "$t"
    render_state_set "$t" "$(content_hash "$t")"
    [ "$(render_state_get "$t")" = "$(content_hash "$t")" ] || ok=0
    printf 'x\n' > "$x"
    render_state_set "$x" "$(content_hash "$x")"                      # 多条目共存
    printf 'v2\n' > "$t"
    render_state_set "$t" "$(content_hash "$t")"                      # 单行覆写
    [ "$(render_state_get "$x")" = "$(content_hash "$x")" ] || ok=0
    [ "$(render_state_get "$t")" = "$(content_hash "$t")" ] || ok=0
    tt="$HOME/tt"; xx="$HOME/xx"
    printf 'base\n' > "$tt"; printf 'base\n' > "$xx"
    render_state_set "$xx" "$(content_hash "$xx")"                    # R = hash(base)
    printf 'new\n' > "$tt"
    [ "$(drift_direction "$tt" "$xx")" = template-update ] || ok=0    # 落点未动 → 模板更新
    printf 'base\n' > "$tt"; printf 'hack\n' > "$xx"
    [ "$(drift_direction "$tt" "$xx")" = machine ] || ok=0            # 模板未动 → 机器侧改动
    printf 'newer\n' > "$tt"
    [ "$(drift_direction "$tt" "$xx")" = both ] || ok=0               # 双方都动 → 双向
    printf 'ghost\n' > "$HOME/gy"
    [ "$(drift_direction "$tt" "$HOME/gy")" = unknown ] || ok=0       # 无记录 → unknown
    [ "$ok" -eq 1 ] && echo PASS || echo FAIL
)
rm -rf "$rs_home"
if [ "$rs_verdict" = PASS ]; then
    step '渲染账本自测（render_state/drift_direction）' OK 'set/get 往返 · 覆写共存 · 四方向分类'
else
    step '渲染账本自测（render_state/drift_direction）' FAIL '账本或方向判定不符预期'
    fail=$((fail + 1))
fi
# 落点映射自测：dotfiles_map 引用的每个模板必须真实存在（防映射与仓库漂移）
map_bad=''
while IFS='|' read -r _name tmpl _target _mode; do
    [ -f "$ROOT/$tmpl" ] || map_bad+=" $tmpl"
done < <(dotfiles_map)
if [ -z "$map_bad" ]; then
    step '落点映射自测（dotfiles_map）' OK '全部模板在位'
else
    step '落点映射自测（dotfiles_map）' FAIL "模板缺失：$map_bad"
    fail=$((fail + 1))
fi
# 声明表自测：user_tools 的钉子文件必须在位、二进制落在 ~/.local/bin（安装面的实际落点）；
# compat_links 的源包必须在通用核心清单内（链接随该包安装才有意义）
table_bad=''
while IFS='|' read -r name pinfile bin; do
    [ -f "$ROOT/configs/$pinfile" ] || table_bad+=" 缺钉子文件 $pinfile"
    case $bin in .local/bin/*) ;; *) table_bad+=" $name 的落点不在 .local/bin" ;; esac
done < <(user_tools)
while IFS='|' read -r _src _name pkg; do
    core_pkgs | grep -qx "$pkg" || table_bad+=" 兼容链接源包 $pkg 不在通用核心清单"
done < <(compat_links)
if [ -z "$table_bad" ]; then
    step '声明表自测（user_tools / compat_links）' OK '钉子文件在位 · 落点在 .local/bin · 链接源包在核心清单'
else
    step '声明表自测（user_tools / compat_links）' FAIL "表项与仓库不符：$table_bad"
    fail=$((fail + 1))
fi
# 退出面记账自测（ADR-0028）：追加去重且有序、权限全局可读、账本不存在时读出为空且退 0、
# 在册/不在册分流（声明清单换行分隔——分流须先归一成空格填充串再判成员）。ldc exit 据此判定
# 「在册的才卸」，存量机（无账本）走不代卸分支
al_dir=$(mktemp -d)
al_file="$al_dir/apt-installed"
al_ok=1
apt_ledger_add "$al_file" ripgrep fzf || al_ok=0
apt_ledger_add "$al_file" fzf jq dpkg || al_ok=0
[ "$(apt_ledger_list "$al_file" | tr '\n' ' ')" = 'dpkg fzf jq ripgrep ' ] || al_ok=0
[ "$(stat -c %a "$al_file")" = 644 ] || al_ok=0
[ -z "$(apt_ledger_list "$al_dir/absent")" ] || al_ok=0
apt_ledger_list "$al_dir/absent" || al_ok=0
# 分流：dpkg 在册且必在装 → 第一行；bash 必在装但不在册 → 第二行；不存在的包不出现
[ "$(apt_ledger_split "$al_file" bash dpkg ldc-no-such-pkg)" = "$(printf 'dpkg \nbash ')" ] || al_ok=0
[ "$(apt_ledger_split "$al_dir/absent" bash dpkg)" = "$(printf '\nbash dpkg ')" ] || al_ok=0
rm -rf "$al_dir"
if [ "$al_ok" -eq 1 ]; then
    step '退出面记账自测（apt_ledger）' OK '追加去重有序 · 全局可读 · 缺账本读空且退 0 · 在册/不在册分流'
else
    step '退出面记账自测（apt_ledger）' FAIL '记账读写不符预期'
    fail=$((fail + 1))
fi
# 工作流 run 脚本语法检查：GitHub 把 run 块原文交给 shell 执行，YAML 能解析不代表脚本能跑
# （2026-12-19 实录：fresh-container 退出腿一行 if 被敲成 }，YAML 解析与肉眼审阅都不报）。
# 不引入 YAML 解析依赖——只认本仓在用的两种形态：`run: |` 字面块（按缩进取块、去公共缩进）与单行
# `run: <命令>`。默认按 sh 语法检查（容器任务的默认 shell 是 sh -e {0}，见 CI 日志的 shell 行）；
# 步骤在 run 之前写了 `shell: bash` 才按 bash 检查
wf_dir=$(mktemp -d)
wf_list=$(
    for wf in "$ROOT"/.github/workflows/*.yml; do
        awk -v dir="$wf_dir" -v fname="${wf##*/}" '
            function indent() { return match($0, /[^ ]/) ? RSTART - 1 : -1 }
            BEGIN { min = 99999 }   # 首个 run 块也要去公共缩进（否则含 heredoc 的块会被误判语法错）
            function flush(   i) {
                if (n > 0) {
                    for (i = 1; i <= n; i++) print substr(blk[i], min + 1) > out
                    close(out)
                    printf "%s\t%s\t%s\t%s\n", out, fname, shmode, stname
                }
                n = 0; min = 99999; out = ""
            }
            {
                ind = indent()
                if (inblk) {
                    if (ind < 0) { blk[++n] = ""; next }          # 块内空行
                    if (ind > runind) { blk[++n] = $0; if (ind < min) min = ind; next }
                    flush(); inblk = 0
                }
                if (ind < 0) next
                if ($0 ~ /^ *- / || $0 ~ /^ *-[a-z]+:/) # tab 属 IFS 空白，连续分隔符会被并掉——空字段用占位符
                { shmode = "sh"; stname = "-" }
                if ($0 ~ /^ *shell: *bash/) shmode = "bash"
                # 块文件名带 workflow 名：k 每次调用重置，跨 workflow 同名会互相覆盖（假绿）
                if ($0 ~ /^ *-? *run: *\|/) { inblk = 1; runind = ind; out = sprintf("%s/%s-block-%03d.sh", dir, fname, ++k); next }
                if ($0 ~ /^ *-? *run: *[^ ]/) {
                    out = sprintf("%s/%s-block-%03d.sh", dir, fname, ++k)
                    line = $0; sub(/^ *-? *run: */, "", line)
                    print line > out; close(out)
                    printf "%s\t%s\t%s\t%s\n", out, fname, shmode, stname
                    next
                }
                if ($0 ~ /^ *- *name:/) { stname = $0; sub(/^ *- *name: */, "", stname) }
            }
            END { if (inblk) flush() }
        ' "$wf"
    done
)
wf_bad=''
wf_n=0
while IFS=$'\t' read -r blk wf shell_mode wf_step; do
    [ -n "$blk" ] || continue
    wf_n=$((wf_n + 1))
    if [ "$shell_mode" = bash ]; then bash -n "$blk" 2>/dev/null || wf_bad+=" ${wf}「${wf_step}」"
    else sh -n "$blk" 2>/dev/null || wf_bad+=" ${wf}「${wf_step}」"; fi
done <<< "$wf_list"
rm -rf "$wf_dir"
if [ -z "$wf_bad" ] && [ "$wf_n" -gt 0 ]; then
    step '工作流 run 脚本语法自测' OK "$wf_n 个 run 块可被 sh 解析（shell: bash 的按 bash）"
else
    step '工作流 run 脚本语法自测' FAIL "语法错误：${wf_bad:-未取到任何 run 块}——run 块默认按 sh 检查（容器任务的默认 shell 是 sh -e），需要 bash 的步骤在 run 之前显式写 shell: bash"
    fail=$((fail + 1))
fi
# bootstrap 判定行自测：ldc status 抓「日志里最后一条 [OK|FAIL|PENDING] 行」，带色码的行也要认
# （终端启动的 bootstrap 曾把带色判定行写进日志，行首锚定对它全部落空——2026-12-19 修复）
bv_log=$(mktemp)
{
    printf '[OK] dotfiles\n'
    printf '\033[32m[OK] 收敛前行\033[0m\n'
    printf '\033[33m[PENDING] bootstrap - 1 项待办手工步骤\033[0m\n'
    echo '  · 桌面域：…… [LDC_TODO=desktop]'
} > "$bv_log"
if [ "$(bootstrap_verdict "$bv_log")" = '[PENDING] bootstrap - 1 项待办手工步骤' ]; then
    step '判定行自测（bootstrap_verdict）' OK '取最后一条状态行 · 色码行可匹配'
else
    step '判定行自测（bootstrap_verdict）' FAIL "实得「$(bootstrap_verdict "$bv_log")」"
    fail=$((fail + 1))
fi
rm -f "$bv_log"
# 仓内函数调用完整性自测：各脚本里处于命令位置的 snake_case 词，必须在 common.sh 或本脚本内有定义。
# common.sh 是 source 进来的，bash -n 与 shellcheck 都不报未定义函数——2026-12-19 实录：dotfiles_map_entries
# 退役后 triage 的循环 done 行漏改，交互式分诊会静默空转，而 validate 全绿。
# 命令位置取行首与 ; & | ( ` ! { 及 if then do else elif while until trap 之后；先抹掉 case 模式前缀（`x86_64)`），
# 再排除赋值（词后随 = 或 +=）与算术展开 `$(( … ))` 内部。外部命令极少带下划线，误报时加进下方白名单
undef=''
undef_allow=' '
for f in "${sh_files[@]}" "$ROOT/scripts/lib/common.sh"; do
    defs=$(grep -hoE '^[[:space:]]*[a-z_0-9]+\(\)' "$ROOT/scripts/lib/common.sh" "$f" | sed 's/[[:space:]]//g; s/[()]//g' | sort -u)
    for w in $(sed -E 's/^([[:space:]]*)[^ "()|]+(\|[^ "()|]+)*\)[[:space:]]*/\1/' "$f" \
              | grep -vE '^[[:space:]]*#' \
              | grep -oE '(\(\(|^|[;&|(`!]|if |then |do |else |elif |while |until |trap |\{ )[[:space:]]*[a-z_][a-z0-9]*(_[a-z0-9]+)+.?' \
              | grep -vE '^(\(\(|.*[=+])' | grep -oE '[a-z_][a-z0-9]*(_[a-z0-9]+)+' | sort -u); do
        case "$undef_allow" in *" $w "*) continue ;; esac
        printf '%s\n' "$defs" | grep -qx "$w" || undef+=" ${f#"$ROOT"/}:$w"
    done
done
if [ -z "$undef" ]; then
    step '仓内函数调用自测（命令位置的函数均有定义）' OK
else
    step '仓内函数调用自测（命令位置的函数均有定义）' FAIL "未定义：$undef"
    fail=$((fail + 1))
fi
# ldc 错命令建议（集成）：建议逻辑在仓库定位之前，无需 ~/.ldc 指针
bad_out=$(bash "$ROOT/ldc" syncz 2>&1)
bad_rc=$?
if [ "$bad_rc" -eq 1 ] && printf '%s' "$bad_out" | grep -q '你是想输「sync」吗'; then
    step 'CLI 建议自测（ldc 错命令）' OK 'syncz → sync，退出码 1'
else
    step 'CLI 建议自测（ldc 错命令）' FAIL '建议或退出码不符预期'
    fail=$((fail + 1))
fi
# CLI 帮助总览自测：LDC_COMMANDS 的每个子命令都必须出现在 `ldc help` 总览里
# （exit 子命令曾漏列——新增子命令时总览与命令表一起改）
help_missing=''
help_cmds=$(sed -n "s/^LDC_COMMANDS='\(.*\)'$/\1/p" "$ROOT/ldc")
for c in $help_cmds; do
    bash "$ROOT/ldc" help | grep -qE "(^|[^a-z-])ldc $c( |\$)" || help_missing+=" $c"
done
if [ -z "$help_missing" ]; then
    step 'CLI 帮助自测（ldc 总览列全子命令）' OK
else
    step 'CLI 帮助自测（ldc 总览列全子命令）' FAIL "总览缺：$help_missing"
    fail=$((fail + 1))
fi
# CLI parity 契约自测（cli-ux-batch 工单06）：实现命令表 == docs/cli-parity.md 契约注释行——
# 双仓同源契约由 guard 周检文件一致性，本断言把「改实现忘改契约」提前到提交时
impl_cmds=$(sed -n "s/^LDC_COMMANDS='\(.*\)'$/\1/p" "$ROOT/ldc")
contract_cmds=$(sed -n 's/^<!-- ldc-commands: \(.*\) -->$/\1/p' "$ROOT/docs/cli-parity.md" 2>/dev/null)
if [ -n "$impl_cmds" ] && [ "$impl_cmds" = "$contract_cmds" ]; then
    step 'CLI parity 契约自测（ldc 命令表）' OK "$impl_cmds"
else
    step 'CLI parity 契约自测（ldc 命令表）' FAIL "实现「$impl_cmds」≠ 契约「$contract_cmds」——改实现须同批改 docs/cli-parity.md（主作者位 LDC，双仓同源拷贝）"
    fail=$((fail + 1))
fi
# 文本面自测：散文里可机械执行的规则全部由 check-agent-text.sh 断言（声明单点/护栏/提交/CHANGELOG/ADR/CI 接线）
if ! bash "$ROOT/scripts/check-agent-text.sh"; then fail=$((fail + 1)); fi
}

if [ "$PREFLIGHT" -eq 1 ]; then
    step '关键机制自测' SKIP '--preflight：离线单测归 pre-commit / CI（ADR-0027）'
else
    self_tests
fi

phase 'Validate 汇总'
if [ "$fail" -eq 0 ]; then
    step '无副作用校验' OK '全部通过'
    exit 0
fi
step '无副作用校验' FAIL "$fail 项未通过"
exit 1
