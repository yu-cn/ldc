#!/usr/bin/env bash
# shellcheck disable=SC2088  # 标签文案中的 ~/ 是显示约定不参与展开；真实路径展开一律用 $HOME
# bootstrap.sh — LDC 开发环境唯一入口（GLOSSARY: bootstrap）
# 阶段：预检 → 声明预检 → root 阶段(或交接) → user 工具 → 桌面 → dotfiles(渲染拷贝) → 汇总
# 退出码：0 = 全部就绪；1 = 有 FAIL；2 = 有待办手工步骤（root 交接 / 身份未填 / 桌面机器待登录重跑）；
#         exit 2 的待办明细行尾带 [LDC_TODO=tag] 机器标记——委托方 WDC 解析用（GLOSSARY「LDC_TODO」，
#         ADR-0007 委托契约：标记字面量变更须与 WDC scripts/wsl/setup-ubuntu.sh 同日双改）
# 环境：LDC_SMOKE=1 容器冒烟降级（身份占位不计待办）；全程日志 tee 到 logs/bootstrap-<时间戳>.log
# 不适用 ≠ 待办：非桌面机器（WSL/headless/容器）的桌面域是形态级不适用，不产生待办（ADR-0025）
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# common.sh 在 source 时刻按「stdout 是否终端」决定是否着色；本脚本的输出恒经管道 tee 落盘，
# source 时把 stdout 暂指 /dev/null 让判定为否——否则管道内的 step 行带色码进日志，
# ldc status 抓判定行的行首匹配对它落空（2026-12-19 修复）
# shellcheck source=scripts/lib/common.sh
. "$ROOT/scripts/lib/common.sh" >/dev/null

main() {
    local pending=0 fails=0 handoff="" desktop_pending=0 rc=0
    # LDC_SMOKE=1（容器冒烟，ADR-0004）：身份待办语义不适用——容器刻意保持占位，
    # 故占位记 INFO 不计待办，bootstrap 可退 0 让 CI 继续跑 verify
    local smoke=0
    [ "${LDC_SMOKE:-0}" = "1" ] && smoke=1

    # 以 sudo 启动的守护（ADR-0004）：EUID=0 且 SUDO_USER 在位 = 「sudo bash bootstrap.sh」——
    # sudo 已把 HOME 重置为 /root，user 阶段会把工具与 dotfiles 装进 /root，真实用户的家目录分毫未动。
    # 容器 root 与 root 直登（无 SUDO_USER）是合法形态，不在此列
    if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ]; then
        step '启动方式' FAIL '以 sudo 启动——user 阶段会装进 /root。请以普通用户运行：bash bootstrap.sh（root 阶段由它交接或经免密 sudo 自动执行）'
        return 1
    fi

    # 运行锁（GLOSSARY「运行锁」；ADR-0013，wdc 0ad0788 同思想）：flock 抢占式，防两个收敛
    # 会话并发踩 apt/下载事务。内核语义兜底崩溃释放；只读入口（status/verify/plan/triage）不取锁
    local lock_file="${XDG_RUNTIME_DIR:-/tmp}/ldc-bootstrap-$UID.lock"
    if ! exec 9>"$lock_file" 2>/dev/null; then
        step '运行锁' FAIL "锁文件不可写：$lock_file"
        return 1
    fi
    if ! flock -n 9; then
        step '运行锁' FAIL '已有一次收敛在跑——等它结束再跑（本次退出）'
        return 1
    fi

    phase '1/7 · 预检'
    if [ ! -r /etc/os-release ]; then
        step '操作系统' FAIL '缺 /etc/os-release（非 Ubuntu/Debian？）'
        return 1
    fi
    # shellcheck disable=SC1091
    . /etc/os-release   # 提供 ID / PRETTY_NAME
    case "${ID:-}" in
        ubuntu|debian) step '操作系统' OK "$PRETTY_NAME（$(uname -m)）" ;;
        *)             step '操作系统' FAIL "仅支持 ubuntu/debian，当前 ID=${ID:-未知}"; return 1 ;;
    esac
    # 架构门禁（ADR-0006）：双架构一等公民，其余架构在预检即失败——而不是等到 lazygit 下载中途炸
    if arch_asset=$(ldc_arch); then
        step '架构' OK "$(uname -m) → ${arch_asset} 资产"
    else
        step '架构' FAIL '受支持架构仅 amd64/arm64（ADR-0006）'
        return 1
    fi
    if ! have curl; then
        step curl FAIL '前置依赖缺失：先 apt 装 curl 再跑 bootstrap'
        return 1
    fi
    step curl OK
    if [ "${BASH_VERSINFO[0]:-0}" -lt 4 ]; then
        step 'bash ≥ 4' FAIL "当前 ${BASH_VERSION}"
        return 1
    fi
    step 'bash ≥ 4' OK "${BASH_VERSION%(*}"

    # 声明预检只验「这台机器上的声明是否可读」（语法 + 清单格式）；shellcheck 与机制自测守的是
    # 「开发者改坏了仓库」，归 pre-commit / CI——用户机器上的 shellcheck 版本分歧不该挡住收敛（ADR-0027）
    phase '2/7 · 声明预检（语法 + 清单格式）'
    if ! bash "$ROOT/validate.sh" --preflight; then
        step '声明预检' FAIL '未通过——修复后重跑'
        return 1
    fi

    phase '3/7 · root 阶段（ADR-0004 sudo 交接）'
    case "$(sudo_probe)" in
        root)
            # 容器/已提权上下文：直接内联执行（CI fresh-container 冒烟路径）
            run_stage 'root 阶段' "$ROOT/scripts/install-packages.sh" || fails=$((fails + 1))
            ;;
        nopasswd)
            step 'sudo 形态' INFO '免密 sudo——自动执行 root 阶段'
            sudo --preserve-env=LDC_SKIP_DOCKER bash "$ROOT/scripts/install-packages.sh" \
                || fails=$((fails + 1))
            ;;
        interactive)
            # 需密码形态先核销：交接命令已手动跑过（root 阶段写入面逐项在位）则视为完成，不再重复打扰
            if root_stage_complete; then
                step 'root 阶段' OK '已核销（写入面逐项在位——交接命令此前已执行）'
            else
                handoff=$(root_handoff_cmd)
                step 'root 阶段' PENDING 'sudo 需密码（无法交互输入）——见末尾交接命令'
                pending=$((pending + 1))
            fi ;;
        none)
            step 'root 阶段' FAIL '无 sudo 且非 root——无法执行 root 阶段'
            fails=$((fails + 1))
        ;;
    esac

    phase '4/7 · user 工具（uv / mise / starship / lazygit / 字体）'
    run_stage 'user 工具' "$ROOT/scripts/install-user-tools.sh" || fails=$((fails + 1))

    phase '5/7 · 桌面域（gsettings）'
    bash "$ROOT/scripts/apply-desktop.sh" || rc=$?
    case $rc in
        0) : ;;
        2) if desktop_stack_present; then
                desktop_pending=1; pending=$((pending + 1))   # 桌面机器无图形会话——活待办：登录桌面后重跑
            fi ;;                                           # 非桌面机器：形态级不适用，脚本已印 SKIP（ADR-0025）
        *) step '桌面域' FAIL "退出码 $rc"; fails=$((fails + 1)) ;;
    esac

    phase '6/7 · dotfiles（渲染拷贝 + .bashrc.local + 身份占位）'
    run_stage 'dotfiles' "$ROOT/scripts/install-dotfiles.sh" || fails=$((fails + 1))

    phase '7/7 · 汇总'
    # 身份占位是待办（手工步骤）：不填 git 拒绝提交（护栏），不阻断 bootstrap
    if git_identity_ok; then
        step 'git 身份' OK '已生效'
    elif [ "$smoke" -eq 1 ]; then
        step 'git 身份' INFO '占位（SMOKE 降级——容器冒烟不填身份）'
    else
        step 'git 身份' PENDING '~/.gitidentity 未填（占位已生成）'
        pending=$((pending + 1))
    fi

    # 判定行：step 输出的 [OK|FAIL|PENDING] bootstrap 行即 ldc status 的抓取目标（保持为最后一条 [状态] 行）
    if [ "$fails" -gt 0 ]; then
        step 'bootstrap' FAIL "$fails 项失败——见上方各阶段明细（重跑幂等）"
        return 1
    fi
    if [ "$pending" -gt 0 ]; then
        step 'bootstrap' PENDING "$pending 项待办手工步骤（见下）"
        echo
        if [ -n "$handoff" ]; then
            echo '━━ root 阶段交接（sudo 需密码，请手动执行）━━'
            printf '    %s\n' "$handoff"
            echo '━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━'
        fi
        # 待办明细行尾的 [LDC_TODO=tag] 是委托契约（ADR-0007 补记 2026-10-26）：WDC 的
        # setup-ubuntu.sh 按标记而非散文文案判定 exit 2 语义——标记字面量属契约，变更同日双改；
        # 新增待办类别必须配新标记（委托方未知标记按「真问题」浮出，不静默容忍）
        echo '── 待办手工步骤 ──'
        [ -n "$handoff" ] && printf '  · root 阶段：%s [LDC_TODO=root-handoff]\n' "$handoff"
        [ "$desktop_pending" -eq 1 ] && echo '  · 桌面域：登录 GNOME 桌面会话后重跑 bash bootstrap.sh（应用 gsettings） [LDC_TODO=desktop]'
        git_identity_ok || echo '  · git 身份：编辑 ~/.gitidentity 填本机 name/email（填后 git 才能提交） [LDC_TODO=git-identity]'
        return 2
    fi
    step 'bootstrap' OK '全部阶段完成——机器与声明一致'
    return 0
}

mkdir -p "$ROOT/logs"
# 日志轮转：保留最近 20 份（含本次）——判读以最近为主，更旧的随跑清理（logs/ 不入库）
ls -1t "$ROOT/logs"/bootstrap-*.log 2>/dev/null | tail -n +20 | xargs -r rm -f
LOG="$ROOT/logs/bootstrap-$(date +%Y%m%d-%H%M%S).log"
main "$@" 2>&1 | tee "$LOG"
exit "${PIPESTATUS[0]}"
