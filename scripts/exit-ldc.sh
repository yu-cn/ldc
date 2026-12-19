#!/usr/bin/env bash
# exit-ldc.sh — LDC 退出执行体（ADR-0024；ldc exit 的执行体——对齐 WDC ADR-0010 同构语义）
# 两档：完整退出（默认）= LDC 写入面全退、数据面不动；状态退出（--keep-tools）= 只删 LDC 机器状态
#   （ADR-0024 行文称两档为 T2 / T1）。
# 声明面与安装面镜像（ADR-0024 修订 2026-12-05）：apt 面 / 钉子二进制 / dotfiles 落点 / 机器状态。
# apt 面按记账卸载（ADR-0028）：只卸 root 阶段记账（/var/lib/ldc/apt-installed）里在册的通用核心包与 gh——
#   dpkg 分不清「谁装的」，先于 LDC 在装的底座包不代卸；存量机账本为空，apt 面不代卸并提示。
# 共读的声明表（common.sh，防与安装面漂移）：core_pkgs · user_tools · DOCKER_PKGS · dotfiles_map · apt_ledger_*
# 安全：默认打印全计划；非交互（非 tty）且无 --yes 自动降级为预演零变更——执行加 --yes。
# 红线（对齐 WDC）：数据面不动（mise/uv 的 runtime/venv/cache、Docker 卷与镜像、NF 字体）；
#   可选包组（media-doc/etckeeper）指名装的自管不在退出面；桌面应用域（desktop-apps，ADR-0008）与
#   Docker 引擎同列——用户直接在用，打印指引不代卸（ADR-0024 修订二）。
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
. "$ROOT/scripts/lib/common.sh"

DRY=1; KEEP_TOOLS=0
for a in "$@"; do
    case "$a" in
        --yes) DRY=0 ;;
        --keep-tools) KEEP_TOOLS=1 ;;
    esac
done

# 交互确认（有 tty 且未 --yes）；非 tty 且未 --yes = 预演
if [ "$DRY" -eq 0 ]; then :
elif [ -t 0 ]; then
    phase 'ldc exit · 退出计划（确认前先看全计划）'
    step '确认' INFO '档位与动作见下方计划；确认退出输入 yes，其他任意键取消'
    printf '确认退出？'
    read -r ans
    [ "$ans" = "yes" ] || { step '退出' OK '已取消——未做任何变更'; exit 0; }
    DRY=0
fi

# --- 计划与公共数据 ------------------------------------------------------------
# apt 面（ADR-0028）：按声明顺序把在装的通用核心包与 gh 分成「在册」（LDC 装的，代卸）与「不在册」
# （先于 LDC 在装 / 记账前收敛的存量机——只提示）两拨；账本路径与分流逻辑都在 common.sh
CORE_PKGS=$(core_pkgs) \
    || { step 'apt 面' FAIL '清单不可读——退出中止（宁可不动也不半退）'; exit 1; }
LEDGER=$(apt_ledger_file)
mapfile -t apt_plan < <(apt_ledger_split "$LEDGER" $CORE_PKGS gh)
UNINST=${apt_plan[0]% }
LEFT=${apt_plan[1]% }
# 钉子二进制：工具表（common.sh user_tools）逐项 + uv 资产附带的 uvx（随 uv 同装同卸）
BINARIES=()
while IFS='|' read -r _name _pinfile bin; do BINARIES+=("$HOME/$bin"); done < <(user_tools)
BINARIES+=("$HOME/.local/bin/uvx")

phase "ldc exit · $([ "$KEEP_TOOLS" -eq 1 ] && echo '状态退出（--keep-tools）' || echo '完整退出（默认）')$([ "$DRY" -eq 1 ] && echo ' · 预演（--yes 执行）')"
if [ "$KEEP_TOOLS" -eq 0 ]; then
    step 'apt 面卸载' INFO "${UNINST:-无在册在装包}——只卸 root 阶段记账里的（$LEDGER，ADR-0028）——需 root（免密 sudo 直跑，否则打印交接命令）"
    if [ -n "$LEFT" ]; then
        step 'apt 面不代卸' INFO "声明清单里在装但不在册（先于 LDC 在装，或记账前收敛的存量机）：$LEFT——要清见 docs/undo-table.md"
    fi
    step 'gh 官方源' INFO '源行 /etc/apt/sources.list.d/github-cli.list + keyring（root；gh 包在册时随 apt 面卸载）'
    step '二进制卸载' INFO "uv/uvx/mise/starship/lazygit（$HOME/.local/bin；mise 数据 $HOME/.local/share/mise 不动——数据面）"
    step 'dotfiles 落点处置' INFO '有 .bak 还原原文件（ADR-0015 同款）、无则删；ldc 链接删除（放最后——本命令正用它）'
    step '不碰' INFO '可选包组（指名装自管）· 桌面应用域 code/Chrome/ibus-rime（指引不代卸）· Docker 引擎与卷/镜像（指引不代跑）· mise/uv 数据面 · NF 字体（共享）'
    step '状态删除' INFO "$HOME/.local/state/ldc/（渲染账本）+ $HOME/.ldc 指针 + $HOME/.local/bin/ldc 链接 + apt 记账 $LEDGER"
else
    step '状态删除' INFO "$HOME/.local/state/ldc/（渲染账本）+ $HOME/.ldc 指针 + $HOME/.local/bin/ldc 链接（apt 记账保留——后续完整退出还要靠它）"
fi
[ "$DRY" -eq 1 ] && { step '预演' OK '以上为计划预演，未做任何变更（CI/脚本执行加 --yes）'; exit 0; }

# --- 执行 ----------------------------------------------------------------------
FAILS=0
if [ "$KEEP_TOOLS" -eq 0 ]; then
    phase '退出 1/4 · apt 面卸载（root）'
    if [ -n "$UNINST" ]; then
        if [ "$(id -u)" -eq 0 ]; then
            apt-get remove -y --purge $UNINST >/dev/null 2>&1 && step 'apt remove' OK "已卸载（在册）：$UNINST" || { step 'apt remove' FAIL '见上'; FAILS=$((FAILS+1)); }
        elif sudo -n true >/dev/null 2>&1; then
            sudo -n apt-get remove -y --purge $UNINST >/dev/null 2>&1 && step 'apt remove' OK "已卸载（在册）：$UNINST" || { step 'apt remove' FAIL '见上'; FAILS=$((FAILS+1)); }
        else
            step 'apt remove' INFO "sudo 需密码——交接命令（root 跑完重跑本命令收尾）：sudo apt-get remove -y --purge$UNINST"
        fi
    else
        step 'apt 面' OK '无在册在装包——不代卸'
    fi
    # 账本随完整退出清掉（ADR-0028）；目录空了顺手撤
    if [ -f "$LEDGER" ]; then
        if [ "$(id -u)" -eq 0 ]; then
            rm -f "$LEDGER" && rmdir "${LEDGER%/*}" 2>/dev/null; step 'apt 记账' OK "已删 $LEDGER"
        elif sudo -n true >/dev/null 2>&1; then
            sudo -n rm -f "$LEDGER" && step 'apt 记账' OK "已删 $LEDGER"
        else
            step 'apt 记账' INFO "交接：sudo rm -f $LEDGER"
        fi
    fi
    # gh 官方源两件（源行 + keyring——安装面 add_vendor_repo 写入面的镜像）；清理不依赖 gh 包是否在册
    for f in /etc/apt/sources.list.d/github-cli.list /etc/apt/keyrings/githubcli-archive-keyring.gpg; do
        [ -f "$f" ] || continue
        if [ "$(id -u)" -eq 0 ]; then rm -f "$f"
        elif sudo -n true >/dev/null 2>&1; then sudo -n rm -f "$f"
        else step 'gh 官方源' INFO "交接：sudo rm -f $f"; continue; fi
        step 'gh 官方源' OK "已删 $f"
    done

    phase '退出 2/4 · 二进制卸载（user 级）'
    for b in "${BINARIES[@]}"; do
        [ -e "$b" ] && { rm -f "$b"; step "$(basename "$b")" OK '已删'; } || step "$(basename "$b")" OK '不在'
    done

    phase '退出 3/4 · dotfiles 落点处置'
    while IFS='|' read -r name _ target mode; do
        [ "$mode" = "link" ] && continue   # ldc 自身链接放最后（本命令正经它调用）
        t="$HOME/$target"
        if [ -f "$t" ] || [ -L "$t" ]; then
            if [ -f "$t.bak" ]; then
                mv -f "$t.bak" "$t" && rm -f "$t".bak.* && step "$name" OK '已还原 .bak 原文件（备份链清）'
            else
                rm -f "$t" && step "$name" OK '已删除（LDC 创建）'
            fi
        else
            step "$name" OK '本就不在'
        fi
    done < <(dotfiles_map)
    step 'Docker 引擎' INFO "不代跑——指引：sudo apt-get remove $DOCKER_PKGS（卷/镜像数据保留于 /var/lib/docker）"
    # 桌面应用域（desktop-apps）与 Docker 引擎同列不代卸——指引到 undo 表的手工撤销配方；
    # 仅桌面栈机器打印（headless/WSL/容器无此域，与安装面同读 desktop_stack_present）
    desktop_stack_present && step '桌面应用域' INFO '不代卸——指引见 docs/undo-table.md「桌面应用域」'
fi

phase '退出 4/4 · 状态删除'
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ldc"
[ -d "$STATE_DIR" ] && { rm -rf "$STATE_DIR"; step '状态目录' OK "已删 $STATE_DIR（渲染账本）"; } || step '状态目录' OK '本就不在'
[ -f "$HOME/.ldc" ] && { rm -f "$HOME/.ldc"; step "$HOME/.ldc 指针" OK '已删'; } || step "$HOME/.ldc 指针" OK '本就不在'
# ldc 自身符号链接最后删（本命令正经它调用）
[ -L "$HOME/.local/bin/ldc" ] && rm -f "$HOME/.local/bin/ldc"
step 'ldc 链接' OK '已删（仓库目录自行处置）'

phase '退出汇总'
if [ "$FAILS" -eq 0 ]; then
    if [ "$KEEP_TOOLS" -eq 1 ]; then outcome='机器状态已清，环境原样'
    else outcome='LDC 写入面已退（先于 LDC 在装的包未动）'; fi
    step 'ldc exit' OK "完成——$outcome；仓库 clone 自行处置"
    exit 0
else
    step 'ldc exit' FAIL "有 $FAILS 项失败——重跑幂等收尾"
    exit 1
fi
