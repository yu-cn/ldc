#!/usr/bin/env bash
# shellcheck disable=SC2088  # 标签文案中的 ~/ 是显示约定不参与展开；真实路径展开一律用 $HOME
# verify-machine.sh — 机器状态断言（只读，不改变任何状态）；任一 FAIL → exit 1
# 六组断言（对齐 WDC verify-machine.ps1 风格）：
#   ① dotfiles 落点与模板一致（ADR-0015 内容断言，断效果不断实现；落点映射见 common.sh dotfiles_map）+ hooksPath
#   ② gitidentity 存在且非占位（未填 = FAIL 是设计内护栏；LDC_SMOKE=1 容器冒烟降为存在性检查）
#   ③ root 阶段完成度（common.sh root_stage_report：与 install-packages.sh 的写入面逐项镜像——通用核心
#      清单逐包、gh、Docker 二进制与 daemon 声明键、docker 组、桌面应用清单、fd/bat 兼容链接、默认 shell）
#   ④ 语言栈与版本钉子（common.sh user_tools 表逐项 + node 可用）
#   ⑤ 桌面域（gsettings 读值比对；非桌面机器 SKIP）
#   ⑥ WSL 形态（systemd 生效——工单12 自 WDC probe.sh 移交；写入归 WDC，本仓只断效果）
# 用法：bash scripts/verify-machine.sh [--quick]   --quick 跳过 gsettings 读值比对（秒级）
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
. "$ROOT/scripts/lib/common.sh"

QUICK=0
[ "${1:-}" = "--quick" ] && QUICK=1
FAILS=0

assert_that() {
    # assert_that <名称> <失败提示> <检测命令串（eval 执行；$ROOT/$HOME 等在求值时展开）>
    local name=$1 hint=$2
    shift 2
    if eval "$*" >/dev/null 2>&1; then
        step "$name" OK
    else
        step "$name" FAIL "$hint"
        FAILS=$((FAILS + 1))
    fi
}

# assert_pin <名称> <钉子文件> <二进制>——断言与 install-user-tools 的收敛语义同宽：漂移→重跑 bootstrap 即收敛
assert_pin() {
    local name=$1 pinfile=$2 bin=$3 pin
    pin=$(pin_of "$pinfile") || exit 1
    if pin_satisfied "$pinfile" "$bin"; then
        step "$name = 钉子（$pin）" OK
    else
        step "$name = 钉子（$pin）" FAIL '重跑 bootstrap（user 工具阶段）'
        FAILS=$((FAILS + 1))
    fi
}

phase '1/6 · dotfiles 落点与接线（ADR-0015 内容断言）'
assert_dotfiles() {
    # assert_dotfiles <显示名> <模板绝对路径> <落点绝对路径> <mode>——落点状态经 dotfiles_entry_state 判定
    local name=$1 src=$2 dst=$3 mode=$4 state
    state=$(dotfiles_entry_state "$src" "$dst" "$mode")
    if [ "$state" = ok ]; then
        step "$name" OK
    else
        step "$name" FAIL '落点与模板不一致——机器侧改动先 ldc triage 分流，再重跑 bash bootstrap.sh（dotfiles 阶段）'
        FAILS=$((FAILS + 1))
    fi
}
while IFS='|' read -r name tmpl target mode; do
    assert_dotfiles "$name" "$ROOT/$tmpl" "$HOME/$target" "$mode"
done < <(dotfiles_map)
assert_that 'pre-commit 钩子已接线' 'git config core.hooksPath .githooks（或重跑 bootstrap）' \
    '[ "$(git -C "$ROOT" config core.hooksPath)" = ".githooks" ]'

phase '2/6 · 身份断言'
if [ "${LDC_SMOKE:-0}" = "1" ]; then
    assert_that '~/.gitidentity 存在（SMOKE 降级）' '重跑 bootstrap 生成占位' \
        '[ -e "$HOME/.gitidentity" ]'
else
    assert_that 'git 身份经 include 生效（非占位）' '编辑 ~/.gitidentity 填本机 name/email（未填 = FAIL 是设计内护栏）' \
        '[ -n "$(git config --global --includes --get user.name)" ] && [ -n "$(git config --global --includes --get user.email)" ]'
fi

phase '3/6 · root 阶段完成度（与安装面逐项镜像）'
# 逐项判定只在 common.sh root_stage_report 一处（ldc status / bootstrap 交接核销同读）；此处直接印出其报告
missing=0
root_stage_report || missing=$?
FAILS=$((FAILS + missing))

phase '4/6 · 语言栈与架构'
assert_that '架构受支持（amd64/arm64）' 'LDC 仅支持 amd64/arm64（ADR-0006）' 'ldc_arch >/dev/null'
while IFS='|' read -r name pinfile bin; do
    assert_pin "$name" "$pinfile" "$HOME/$bin"
done < <(user_tools)
assert_that 'node 可用' 'node 由 mise 或机器自留地（如 nvm）提供——重跑 bootstrap' 'node_available'

phase '5/6 · 桌面域'
if ! desktop_stack_present; then
    step '桌面域' SKIP '非桌面机器形态（headless/WSL/容器）——ADR-0005'
else
    assert_that 'JetBrainsMono NF 字体目录' '重跑 bootstrap（user 工具阶段）' \
        '[ -n "$(ls -A "$HOME/.local/share/fonts/JetBrainsMono-NF" 2>/dev/null)" ]'
    if ! desktop_session_reachable; then
        step 'gsettings 读值比对' SKIP '无图形会话——登录 GNOME 桌面后重跑 bootstrap'
    elif [ "$QUICK" -eq 1 ]; then
        step 'gsettings 读值比对' SKIP '--quick 跳过（会话在位）'
    else
        # schema 存在性降级与 apply-desktop 同口径：发行版无此组件（如 Debian 无 Ubuntu Dock）SKIP
        verify_schemas=$({ gsettings list-schemas; gsettings list-relocatable-schemas; } | sort -u)
        while read -r schema key value; do
            if ! grep -qx "$schema" <<<"$verify_schemas"; then
                step "gsettings: $schema $key" SKIP '此发行版无此 schema（组件未装）'
                continue
            fi
            assert_that "gsettings: $schema $key = $value" '' \
                "[ \"\$(gsettings get $schema $key)\" = \"$value\" ]"
        done < <(grep -vE '^[[:space:]]*(#|$)' "$ROOT/configs/desktop.gsettings")
    fi
fi

phase '6/6 · WSL 形态（systemd 断效果——写入归 WDC，ADR-0021）'
# systemd 生效：仅 WSL 形态断言（刚启用未重启的中间态会 FAIL——提示语给出收敛路径）；
# wsl.conf 写入归 WDC 单一实现——本断言只断效果（Docker 域依赖），断言面不随管理权走；
# 纯 Linux/容器不在此列（此前从未断言，不扩面）。「默认 shell = bash」断言在第 3 组（root 阶段完成度）
if is_wsl; then
    assert_that 'systemd 生效' 'systemd 未生效——wsl --shutdown 后下次进入生效，重跑 wdc bootstrap 补装 docker 域（wsl.conf 写入归 WDC，ADR-0021）' \
        '[ -d /run/systemd/system ]'
else
    step 'systemd 生效' SKIP '非 WSL 形态'
fi

phase '汇总'
if [ "$FAILS" -eq 0 ]; then
    step '机器断言' OK '全部通过——与声明一致'
    exit 0
fi
step '机器断言' FAIL "$FAILS 项未通过"
exit 1
