# shellcheck shell=bash
# common.sh — bootstrap 各阶段共用的报告与工具函数（被 source，不直接执行）
# 输出口径与 WDC lib/common.ps1 对齐：phase 分阶段标题、step 逐项 [状态] 标签 - 详情
# 分节（按文件内顺序）：输出口径 · 机器形态 · 仓库定位 · 版本钉子 · 包清单与 apt · sudo 形态探测 ·
#   版本比较与首次接管迁移 · dotfiles 渲染模型 · 身份与运行时 · root 阶段完成度 · 架构 · 阶段运行与日志
# 「声明表」约定：安装面 / 断言面 / 预演面 / 退出面共读的事实只在本文件出现一次——
#   dotfiles_map（模板→落点）、user_tools（用户级钉子工具）、core_pkgs / DOCKER_PKGS / compat_links（root 阶段安装面）

# ===== 输出口径 =====
# 颜色：输出到终端时着色；重定向/tee 时自动素净（日志文件干净）。
# 注意：判定在 source 时刻做——输出恒经管道的入口（bootstrap.sh）须在 source 时重定向 stdout，
# 否则管道内的 step 行仍带色码（见 bootstrap.sh 的 source 行注释）
if [ -t 1 ]; then
    C_OK=$'\e[32m'; C_SKIP=$'\e[90m'; C_FAIL=$'\e[31m'
    C_CHANGED=$'\e[33m'; C_PHASE=$'\e[1;36m'; C_PLAN=$'\e[35m'; C_OFF=$'\e[0m'
else
    C_OK=''; C_SKIP=''; C_FAIL=''; C_CHANGED=''; C_PHASE=''; C_PLAN=''; C_OFF=''
fi

log()   { printf '[ldc] %s\n' "$*"; }

phase() { printf '\n%s=== %s ===%s\n' "$C_PHASE" "$*" "$C_OFF"; }

step() {
    # step <标签> <状态> [详情]；状态 ∈ OK/SKIP/FAIL/CHANGED/PENDING/INFO/PLAN
    # PLAN = 干跑预演的「将变更」（plan-machine.sh 专用——只投影，不改任何状态）
    local label=$1 state=$2 detail=${3:-} color
    case $state in
        OK)      color=$C_OK ;;
        SKIP)    color=$C_SKIP ;;
        FAIL)    color=$C_FAIL ;;
        CHANGED) color=$C_CHANGED ;;
        PLAN)    color=$C_PLAN ;;
        *)       color='' ;;
    esac
    local line="[$state] $label"
    [ -n "$detail" ] && line="$line - $detail"
    printf '%s%s%s\n' "$color" "$line" "$C_OFF"
}

have() { command -v "$1" >/dev/null 2>&1; }

# ===== 机器形态 =====
# 四个判定各管一件事：is_wsl（内核）· desktop_stack_present（桌面栈）· desktop_session_reachable（图形会话）
# · docker_skipped（docker 域是否适用）。「桌面域」= GNOME gsettings（configs/desktop.gsettings）；
# 「桌面应用域」= code/Chrome/ibus-rime（configs/desktop-apps.pkg）——两者都以桌面栈在位为门

is_wsl() {
    # WSL 形态判定（内核版本串含 microsoft——微软官方标记；/proc 只读文件，不依赖环境变量）。
    # WSLg 会话让 gsettings 可达（ADR-0008 补记），「有 gsettings」从此不等价「桌面机器」——
    # 桌面域门禁一律走 desktop_stack_present，勿裸用 have gsettings
    grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null
}

desktop_stack_present() {
    # 桌面栈门禁单一来源（ADR-0005/0008）：gsettings 在位 且 非 WSL。
    # WSLg 不是桌面机器——Linux GUI 软件与字体由 Windows 侧承载；headless/CI 容器同样为假
    have gsettings && ! is_wsl
}

desktop_session_reachable() {
    # 图形会话探测（效果级证据，ADR-0005）：清单首条 key 读得到 = 有图形会话；否则 SSH/无桌面。
    # 只对桌面栈机器有意义（非桌面机器整域不适用，先过 desktop_stack_present）
    local first schema key
    first=$(grep -vE '^[[:space:]]*(#|$)' "$(ldc_repo)/configs/desktop.gsettings" 2>/dev/null | head -n1)
    [ -n "$first" ] || return 1
    read -r schema key _ <<<"$first"
    gsettings get "$schema" "$key" >/dev/null 2>&1
}

docker_skipped() {
    # docker 域跳过判定（单一来源，工单12）：LDC_SKIP_DOCKER=1 外部覆盖优先（不想要 docker 的机器的
    # 逃生口）；否则无 systemd 即自跳——容器 / wsl.conf 刚写入未重启的中间态，装了也起不来，
    # 待重启后重跑补装（幂等）。安装面、断言面、预演面、完成度同读此判定；容器冒烟无需设置环境变量
    # （容器无 systemd 自跳，2026-12-19 起本仓 CI 不再注入）。原 WDC 侧透传判定随工单41 三件移交
    # 改为本仓自判定，WDC 包装层亦不再注入
    [ "${LDC_SKIP_DOCKER:-0}" = "1" ] && return 0
    [ -d /run/systemd/system ] && return 1
    return 0
}

root_target_user() {
    # root 阶段目标用户（chsh / docker 组的操作对象，工单12）：sudo 语境优先（本仓自身
    # bootstrap 流程 SUDO_USER 天然在位）；委托方 root 直调无 SUDO_USER——显式 LDC_USER
    # 兜底（WDC setup-ubuntu.sh 传 WSL 默认用户，ADR-0007 契约补记 2026-11-01）；
    # 都空（容器 root 冒烟）返回空串，调用方按「无目标用户」跳过
    printf '%s\n' "${SUDO_USER:-${LDC_USER:-}}"
}

# ===== 仓库定位 =====

ldc_repo() {
    # 仓库根：common.sh 恒位于 <repo>/scripts/lib/ 下，从自身位置推导（不受调用方 cwd 影响）
    printf '%s\n' "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
}

# ===== 版本钉子 =====

pin_of() {
    # pin_of <configs 文件名> —— 版本钉子唯一来源（升级只改 configs/ 下这一个文件）
    local f val
    f="$(ldc_repo)/configs/$1"
    if [ ! -f "$f" ]; then log "ERROR: 缺失 $f"; return 1; fi
    val=$(head -n1 "$f" | tr -d '[:space:]')
    if [ -z "$val" ]; then log "ERROR: $f 首行为空"; return 1; fi
    printf '%s\n' "$val"
}

pin_sha256() {
    # pin_sha256 <钉子文件名> [arch] —— 下载资产校验和（ADR-0011 供应链钉）：
    # 钉子文件 sha256 行格式 `sha256 <hex>`（arch 无关资产）或 `sha256 <arch> <hex>`（分架构资产）；
    # 传 arch 取对应行，未传取无 arch 行。无该行返回 1（调用方决定降级口径）。
    local f val
    f="$(ldc_repo)/configs/$1"
    if [ ! -f "$f" ]; then log "ERROR: 缺失 $f"; return 1; fi
    if [ -n "${2:-}" ]; then
        val=$(grep -E "^sha256 $2 [0-9a-f]{64}$" "$f" | head -n1 | awk '{print $3}')
    else
        val=$(grep -E "^sha256 [0-9a-f]{64}$" "$f" | head -n1 | awk '{print $2}')
    fi
    [ -n "$val" ] && printf '%s\n' "$val"
}

user_tools() {
    # 用户级钉子工具表：名|钉子文件|二进制（相对 $HOME）。断言面（verify）、预演面（plan）、
    # 退出面（exit）循环读本表——新增一个钉子工具只改这里（安装面另有资产命名例外，在调用点）
    cat <<'TOOLS'
uv|uv-version|.local/bin/uv
mise|mise-version|.local/bin/mise
starship|starship-version|.local/bin/starship
lazygit|lazygit-version|.local/bin/lazygit
TOOLS
}

pin_satisfied() {
    # pin_satisfied <钉子文件> <二进制> —— 二进制在位且自报版本与钉子一致
    local pin
    [ -x "$2" ] || return 1
    pin=$(pin_of "$1") || return 1
    version_matches "$("$2" --version 2>/dev/null || true)" "$pin"
}

# --- 钉子 tar.gz 安装与 tmp 登记（uv/mise/starship/lazygit 四段同构面收编的单一来源） ---

LDC_TMP_DIRS=()

ldc_tmp_register() {
    # ldc_tmp_register <目录> —— 登记临时目录；调用方 trap ldc_tmp_cleanup EXIT 后，
    # 正常退出与中断（INT/TERM 经 exit 转发）都统一清掉，不在 /tmp 留残
    LDC_TMP_DIRS+=("$1")
}

ldc_tmp_cleanup() {
    # 登记目录逐个清除（已由各步骤自行 rm 的条目重复删除无害）
    local d
    for d in ${LDC_TMP_DIRS[@]+"${LDC_TMP_DIRS[@]}"}; do rm -rf "$d"; done
}

pinned_tarball_install() {
    # pinned_tarball_install <工具名> <钉子文件名> <bin路径> <url> <解压内相对路径>:<落点绝对路径>…
    # 钉子 tar.gz 安装单一来源（原四段逐字拷贝收编，2026-11-07）：已装且版本匹配 → SKIP；
    # 下载 → 落盘验 sha256（pin_sha256，ADR-0011）→ 解压 → 逐件 install 0755；升级报 CHANGED、
    # 新装报 OK。url 与解压内路径由调用点拼装（各工具资产命名例外随调用点注释）；
    # 钉子值本函数自读（调用点为拼 url 读同一文件，同一次运行内必然一致）。
    # 返回 0 成功 / 1 失败（调用方计 fail）。sha256 缺行为防御性 INFO（validate 已必配，ADR-0020）。
    # 临时目录经 ldc_tmp_register 登记——调用方应 trap ldc_tmp_cleanup EXIT（install-user-tools 已接）
    local name=$1 pinfile=$2 bin=$3 url=$4 pair pin cur arch tmp got want
    pin=$(pin_of "$pinfile") || { step "$name" FAIL "钉子文件不可读（configs/$pinfile）"; return 1; }
    cur="$("$bin" --version 2>/dev/null || true)"
    if [ -x "$bin" ] && version_matches "$cur" "$pin"; then
        step "$name" SKIP "= 钉子 $pin"
        return 0
    fi
    arch=$(ldc_arch 2>/dev/null) || { step "$name" FAIL '架构不受支持（amd64/arm64，ADR-0006）'; return 1; }
    tmp=$(mktemp -d)
    ldc_tmp_register "$tmp"
    if ! curl -fsSL "$url" -o "$tmp/asset.tar.gz" 2>/dev/null; then
        step "$name" FAIL "下载失败（$url）"
        return 1
    fi
    got=$(sha256sum "$tmp/asset.tar.gz" | awk '{print $1}')
    want=$(pin_sha256 "$pinfile" "$arch" || true)
    if [ -n "$want" ] && [ "$got" != "$want" ]; then
        step "$name 校验和" FAIL "不符（预期 $want / 实得 $got）——疑似供应链异常，拒绝安装（ADR-0011）"
        return 1
    fi
    [ -z "$want" ] && step "$name 校验和" INFO '钉子未含 sha256 行——未校验（按 ADR-0011 补钉；validate 已必配）'
    if ! tar -xzf "$tmp/asset.tar.gz" -C "$tmp" 2>/dev/null; then
        step "$name" FAIL "解压失败（$url）"
        return 1
    fi
    shift 4
    for pair in "$@"; do
        if ! install -m 0755 "$tmp/${pair%%:*}" "${pair#*:}"; then
            step "$name" FAIL "安装失败（$tmp/${pair%%:*} → ${pair#*:}）"
            return 1
        fi
    done
    if [ -n "$cur" ]; then
        step "$name" CHANGED "升级 → $pin（$bin）"
    else
        step "$name" OK "$pin → $bin"
    fi
    return 0
}

# ===== 包清单与 apt =====

pkg_list() {
    # pkg_list <清单名> —— 输出包名逐行（去注释与空行）
    local f
    f="$(ldc_repo)/configs/$1"
    if [ ! -f "$f" ]; then log "ERROR: 缺失 $f"; return 1; fi
    grep -vE '^[[:space:]]*(#|$)' "$f"
}

core_pkgs() {
    # 通用核心清单（base-linux + cli-tools，ADR-0003）——安装面 / 断言面 / 预演面 / 退出面 /
    # 完成度共读的单一来源：install-packages.sh 装它、verify 断言它、plan 投影它、exit 卸它
    pkg_list base-linux.pkg && pkg_list cli-tools.pkg
}

# Docker 官方 apt 源的安装面（ADR-0019）：audit 的「特殊安装面」与 exit 的手工撤销指引同列
# shellcheck disable=SC2034  # 变量由 source 本文件的 install-packages / audit-machine / exit-ldc 读取（跨文件）
DOCKER_PKGS='docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin'

# ===== 退出面 apt 记账（ADR-0028）：root 阶段把「LDC 经 apt 实际装上」的包记进机器本地账本，ldc exit 只卸
# 在册的——dpkg 的手动标记分不清「谁装的」，先于 LDC 在装的底座包（git / ca-certificates …）不能代卸。
# 账本 root 写、全局可读；路径唯一来源 apt_ledger_file，读写的两个函数显式收路径（自测可换临时路径）=====

apt_ledger_file() { printf '/var/lib/ldc/apt-installed\n'; }

apt_ledger_add() {
    # apt_ledger_add <账本路径> <包名>… —— 追加去重后原子落盘（tmp + mv）；账本所在目录不存在则建。需 root。
    local f=$1
    shift
    [ "$#" -gt 0 ] || return 0
    mkdir -p "${f%/*}" 2>/dev/null || return 1
    { [ -f "$f" ] && cat "$f"; printf '%s\n' "$@"; } | sort -u > "$f.tmp" \
        && chmod 0644 "$f.tmp" && mv -f "$f.tmp" "$f"
}

apt_ledger_list() {
    # apt_ledger_list <账本路径> —— 逐行印出在册包名；账本不存在 = 空输出（存量机，或本就无缺失件）
    [ -f "$1" ] && cat "$1"
    return 0
}

apt_ledger_split() {
    # apt_ledger_split <账本路径> <包名>… —— 按给定顺序把「当前在装」的包分成两行：第一行在册
    # （LDC 装的，exit 代卸），第二行不在册（先于 LDC 在装 / 记账前收敛的存量机——只提示）。
    # 不在装的包不出现。声明清单是换行分隔的，这里统一成空格填充串再判成员（2026-12-19 首版用
    # case 匹配未经归一的清单串，只有紧随清单其后的 gh 碰巧命中——容器冒烟实录）
    local recorded p
    recorded=" $(apt_ledger_list "$1" | tr '\n' ' ')"
    shift
    for p in "$@"; do
        dpkg -s "$p" >/dev/null 2>&1 || continue
        case "$recorded" in *" $p "*) printf '%s ' "$p" ;; esac
    done
    printf '\n'
    for p in "$@"; do
        dpkg -s "$p" >/dev/null 2>&1 || continue
        case "$recorded" in *" $p "*) ;; *) printf '%s ' "$p" ;; esac
    done
    printf '\n'
}

pkg_install() {
    # pkg_install <包名>… —— 包安装薄抽象（决策表：apt 先行，多发行版日后增量加）
    # 幂等：dpkg 已装逐包报 SKIP；缺失件合并为一次 apt 事务（用 apt 自带的依赖解析与事务原子性，
    # 红线 11——不重写包管理）；整批失败退回逐包重试定位元凶。返回失败件数（0 = 全成）。需 root。
    # 实际装上的包记入退出面账本（ADR-0028）；记账失败不挡安装，只提示——退出时按存量机口径不代卸。
    local pkg rc=0 ver absent=() installed=()
    if ! have apt-get; then
        log 'ERROR: 未找到 apt-get——LDC v1 仅支持 Ubuntu/Debian（apt 系）'
        return 1
    fi
    for pkg in "$@"; do
        if dpkg -s "$pkg" >/dev/null 2>&1; then
            ver=$(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null)
            step "$pkg" SKIP "已装 $ver"
        else
            absent+=("$pkg")
        fi
    done
    [ "${#absent[@]}" -gt 0 ] || return 0
    if apt-get install -y -qq "${absent[@]}" >/dev/null 2>&1; then
        for pkg in "${absent[@]}"; do step "$pkg" OK 'apt 安装'; done
        installed=("${absent[@]}")
    else
        # 整批事务失败：退回逐包定位元凶（整批中已装上的件按已装报，不再重复装）
        step 'apt 事务' INFO "整批安装失败——退回逐包定位（${absent[*]}）"
        for pkg in "${absent[@]}"; do
            if dpkg -s "$pkg" >/dev/null 2>&1; then
                ver=$(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null)
                step "$pkg" OK "已装 $ver（整批事务部分成功）"
                installed+=("$pkg")
            elif apt-get install -y -qq "$pkg" >/dev/null 2>&1; then
                step "$pkg" OK 'apt 安装'
                installed+=("$pkg")
            else
                step "$pkg" FAIL 'apt 安装失败'
                rc=$((rc + 1))
            fi
        done
    fi
    if [ "${#installed[@]}" -gt 0 ] && ! apt_ledger_add "$(apt_ledger_file)" "${installed[@]}"; then
        step 'apt 记账' INFO '记账失败（/var/lib/ldc 不可写？）——ldc exit 时 apt 面将不代卸，手工撤销见 docs/undo-table.md'
    fi
    return "$rc"
}

compat_link() {
    # compat_link <源命令> <链接名> —— Debian 命名兼容（fdfind→fd、batcat→bat）：
    # 目标名已可直呼则跳过；源命令不存在（包未装）也跳过；否则幂等补 /usr/local/bin 链接
    local src=$1 name=$2 link="/usr/local/bin/$2"
    if have "$name"; then
        step "兼容链接 $name" SKIP '已可直呼'
    elif ! have "$src"; then
        step "兼容链接 $name" SKIP "无 $src 命令（无需兼容链接）"
    elif ln -sf "$(command -v "$src")" "$link"; then
        step "兼容链接 $name" CHANGED "$src → $link"
    else
        step "兼容链接 $name" FAIL
        return 1
    fi
    return 0
}

compat_links() {
    # Debian 命名兼容链接表：源命令|链接名|提供源命令的 apt 包。安装面（install-packages）、断言面
    # （root_stage_report）、预演面（plan）共读——新增一对只改这里
    cat <<'LINKS'
fdfind|fd|fd-find
batcat|bat|bat
LINKS
}

# --- 机器形态（续）：sudo 形态探测 ---
sudo_probe() {
    # sudo 形态探测（root 阶段的三路分发依据）：root（已提权/容器）/ nopasswd（免密可自动）/
    # interactive（需密码须交接）/ none
    if [ "$(id -u)" -eq 0 ]; then printf 'root\n'
    elif ! have sudo; then printf 'none\n'
    elif sudo -n true 2>/dev/null; then printf 'nopasswd\n'
    else printf 'interactive\n'; fi
}

# ===== 版本比较与首次接管迁移 =====

version_matches() {
    # version_matches <命令输出> <期望版本> —— 语义化包含匹配，且避免 1.3.0 误配 11.3.0
    printf '%s' "$1" | grep -qE "(^|[^0-9.])$2([^0-9.]|$)"
}

bashrc_local_extract() {
    # bashrc_local_extract <bashrc 文件> —— 抽取机器自留地段（ADR-0003 迁移机制）：
    # 全部标记块（# >>> ... >>> .. # <<< ... <<<，含端点）与 nvm 块（export NVM_DIR= 起三行），
    # 段间补空行。install-dotfiles 与 validate 自测共用（单一来源）
    awk '
        BEGIN { first = 1 }
        function seg() { if (!first) print ""; first = 0 }
        /^#[[:space:]]*>>>/ { seg(); inblk = 1; print; next }
        /^#[[:space:]]*<<</ { if (inblk) { print; inblk = 0 }; next }
        inblk { print; next }
        /^export NVM_DIR=/ { seg(); nvm = 3 }
        nvm > 0 { print; nvm--; next }
    ' "$1"
}

# ===== dotfiles 渲染模型（ADR-0015）：落点映射与状态判定（安装/断言/预演/分流/快照/退出共读） =====

dotfiles_map() {
    # 落点映射单一来源：显示名|仓库模板相对路径|机器落点（$HOME 起）|模式
    # 模式=render 渲染拷贝 / link 符号链接（仅 CLI 入口）。VSCode settings/keybindings 不在此列
    # （ADR-0023：全让位原生设置同步）。新增 dotfile 只改这里，各面自动同步（对齐 WDC dotfiles-map.ps1）
    cat <<'MAP'
~/.bashrc|dotfiles/linux/bashrc|.bashrc|render
~/.gitconfig|dotfiles/linux/gitconfig|.gitconfig|render
~/.config/starship.toml|dotfiles/shared/starship.toml|.config/starship.toml|render
~/.local/bin/ldc|ldc|.local/bin/ldc|link
MAP
}

# 各面读取约定：while IFS='|' read -r name tmpl target mode; do … done < <(dotfiles_map)

dotfiles_entry_state() {
    # dotfiles_entry_state <模板绝对路径> <落点绝对路径> <mode> —— 落点状态：ok|absent|drift
    # render：实体文件与模板 cmp 一致=ok / 缺失=absent / 符号链接残形（旧安装形态、外来链接）=drift / 内容不符=drift
    # link：指向模板的符号链接=ok / 其余已存在=drift / 缺失=absent
    local src=$1 dst=$2 mode=$3
    if [ "$mode" = link ]; then
        if [ -L "$dst" ]; then
            [ "$(readlink "$dst")" = "$src" ] && printf 'ok\n' || printf 'drift\n'
            return 0
        fi
        [ -e "$dst" ] && printf 'drift\n' || printf 'absent\n'
        return 0
    fi
    [ -L "$dst" ] && { printf 'drift\n'; return 0; }
    [ -f "$dst" ] || { printf 'absent\n'; return 0; }
    cmp -s "$dst" "$src" && printf 'ok\n' || printf 'drift\n'
    return 0
}

content_hash() {
    # content_hash <文件> —— sha256 十六进制（渲染账本与方向判定的内容指纹）
    sha256sum "$1" 2>/dev/null | awk '{print $1}'
}

render_state_file() {
    # 渲染账本（ADR-0015 补注：漂移方向判定）——sha256sum 兼容格式「<hash>␣␣<落点绝对路径>」
    # 记录上次渲染时各落点的内容指纹。账本可丢：缺失/损坏时方向判定退化为 unknown（等同
    # ADR-0015 首版行为），下次渲染自愈重建。
    printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/ldc/rendered.sha256"
}

render_state_get() {
    # render_state_get <落点绝对路径> —— 上次渲染时的内容 hash（无记录返回 1）
    local f dst=$1
    f=$(render_state_file)
    [ -f "$f" ] || return 1
    # 路径自第 67 字符起（64 位 hash + 2 空格）；精确匹配避免前缀串扰
    awk -v d="$dst" 'substr($0, 67) == d { print substr($0, 1, 64); found = 1; exit }
                     END { exit !found }' "$f"
}

render_state_set() {
    # render_state_set <落点绝对路径> <hash> —— 单行更新（有则覆写无则追加；tmp+mv 原子落盘）
    local f dst=$1 hash=$2 tmp
    f=$(render_state_file)
    mkdir -p "$(dirname "$f")"
    tmp=$(mktemp "$(dirname "$f")/.rendered.XXXXXX")
    { [ -f "$f" ] && awk -v d="$dst" 'substr($0, 67) != d' "$f"; printf '%s  %s\n' "$hash" "$dst"; } > "$tmp"
    mv "$tmp" "$f"
}

drift_direction() {
    # drift_direction <模板绝对路径> <落点绝对路径> —— 漂移方向（ADR-0015 补注）：
    #   template-update 模板更新（落点自上次渲染未动——纯模板更新，重渲染无机器侧内容可失）
    #   machine         机器侧改动（模板自上次渲染未动）
    #   both            双向漂移（吸收会盖掉模板更新——需人工判读 diff 再定）
    #   unknown         无账本记录（账本丢失 / 首版升级机器）
    local src=$1 dst=$2 rec
    rec=$(render_state_get "$dst") || { printf 'unknown\n'; return 0; }
    if [ "$(content_hash "$dst")" = "$rec" ]; then printf 'template-update\n'; return 0; fi
    if [ "$(content_hash "$src")" = "$rec" ]; then printf 'machine\n'; else printf 'both\n'; fi
    return 0
}

# ===== 身份与运行时 =====

git_identity_ok() {
    # 身份经 include 链生效（效果级，与 verify 断言同口径）；只判非空不取值——身份内容不进日志
    [ -n "$(git config --global --includes --get user.name 2>/dev/null)" ] && \
    [ -n "$(git config --global --includes --get user.email 2>/dev/null)" ]
}

node_available() {
    # node 可用性（效果级，ADR-0003 nvm/mise 共存）：PATH 直见，或 mise shims 在位，或 nvm 目录在位
    command -v node >/dev/null 2>&1 && return 0
    [ -x "$HOME/.local/share/mise/shims/node" ] && return 0
    ls "$HOME"/.nvm/versions/node/*/bin/node >/dev/null 2>&1
}

# ===== root 阶段完成度（只读；verify 断言面与 ldc status 快照同读——断言面即安装面，ADR-0004） =====

# shellcheck disable=SC2120  # 可选参 ${1:-} 由 ldc status 传入仓路径（跨文件，shellcheck 看不见）；本文件内的
# 无参调用走 ldc_repo 兜底——0.9.0（Ubuntu 24.04 apt 版）对带默认值的可选参仍报 SC2120、0.11 不报，
# 定点 disable 收口版本分歧（同下方 ldc_arch 先例）
root_handoff_cmd() {
    # root 阶段交接命令（ADR-0004）单一来源：bootstrap/verify/install-packages 报错口径一致
    local repo=${1:-}
    [ -n "$repo" ] || repo=$(ldc_repo)
    printf 'cd %s && sudo bash scripts/install-packages.sh' "$repo"
}

docker_daemon_declared_ok() {
    # daemon.json 是否已含全部声明键（ADR-0009 受保护合并的断言口径）：
    # target * declared == target ⟺ 声明的所有叶键在 target 中已同值（递归子集）
    local declared f=/etc/docker/daemon.json
    declared="$(ldc_repo)/configs/docker-daemon.json"
    [ -f "$f" ] || return 1
    jq -s -e '.[0] * .[1] == .[0]' "$f" "$declared" >/dev/null 2>&1
}

root_stage_report() {
    # root 阶段完成度逐项报告：与 install-packages.sh 的写入面逐项镜像——
    #   通用核心清单逐包 · gh · Docker 二进制与 daemon 声明键（docker_skipped 未跳过时）· docker 组
    #   · 桌面应用清单（仅桌面栈机器）· fd/bat 兼容链接 · 默认 shell。
    # 逐项印 step OK/SKIP/FAIL；返回缺失件数（0 = 完成）。
    # 调用方：verify 第 3 组直接印；ldc status / bootstrap 交接核销经 root_stage_complete 只要结论
    local pkg missing=0 handoff target cur_shell
    handoff="root 阶段待交接：$(root_handoff_cmd)"
    while read -r pkg; do
        if dpkg -s "$pkg" >/dev/null 2>&1; then step "apt: $pkg" OK
        else step "apt: $pkg" FAIL "$handoff"; missing=$((missing + 1)); fi
    done < <(core_pkgs)
    if have gh; then step 'gh 在位' OK
    else step 'gh 在位' FAIL "$handoff"; missing=$((missing + 1)); fi
    if docker_skipped; then
        step 'docker 在位' SKIP '外部 LDC_SKIP_DOCKER 或 systemd 未生效中间态'
    else
        if have docker; then step 'docker 在位' OK
        else step 'docker 在位' FAIL 'root 阶段安装（download.docker.com 官方 apt 源，ADR-0019）'; missing=$((missing + 1)); fi
        # daemon 声明键与 docker 组同属 root 阶段安装面（ADR-0009；docker 在位才要求）
        if have docker; then
            if docker_daemon_declared_ok; then
                step 'docker daemon 声明键在位（日志轮转 + live-restore）' OK
            else
                step 'docker daemon 声明键在位（日志轮转 + live-restore）' FAIL 'root 阶段受保护合并：sudo bash scripts/install-packages.sh'
                missing=$((missing + 1))
            fi
        fi
        target=${SUDO_USER:-$(id -un)}
        if getent group docker 2>/dev/null | grep -qw "$target"; then
            step 'docker 组' OK "$target 已在组"
        else
            step 'docker 组' FAIL "root 阶段 usermod：$target 入 docker 组——$handoff"; missing=$((missing + 1)); fi
    fi
    if desktop_stack_present; then
        while read -r pkg; do
            if dpkg -s "$pkg" >/dev/null 2>&1; then step "apt(桌面应用): $pkg" OK
            else step "apt(桌面应用): $pkg" FAIL "$handoff"; missing=$((missing + 1)); fi
        done < <(pkg_list desktop-apps.pkg)
    else
        step '桌面应用域' SKIP '非桌面机器形态（headless/WSL/容器）——ADR-0008'
    fi
    # Debian 命名兼容链接（与 install-packages.sh 的 compat_link 同判据：目标已可直呼或源命令缺失即无事）
    local src name
    while IFS='|' read -r src name _pkg; do
        if have "$name" || ! have "$src"; then
            step "兼容链接 $name" OK '已可直呼'
        else
            step "兼容链接 $name" FAIL "$handoff"; missing=$((missing + 1)); fi
    done < <(compat_links)
    # 默认 shell = bash（机器形态段 chsh；只读面以调用用户为对象——sudo 语境取 SUDO_USER）
    target=${SUDO_USER:-$(id -un)}
    cur_shell=$(getent passwd "$target" 2>/dev/null | cut -d: -f7)
    if [ "$cur_shell" = "/bin/bash" ]; then
        step '默认 shell = bash' OK
    else
        step '默认 shell = bash' FAIL "root 阶段 chsh——$handoff"; missing=$((missing + 1)); fi
    return "$missing"
}

root_stage_complete() {
    # root 阶段是否完成（只要结论）：逐项报告丢弃输出，仅取缺失件数
    root_stage_report >/dev/null
}

# ===== 架构 =====
# shellcheck disable=SC2120  # 可选参 ${1:-} 仅供 validate 离线自测（跨文件，shellcheck 看不见）；
# 仓内唯一调用点 pinned_tarball_install 无参传——0.9.0（CI 容器 apt 版）对带默认值的可选参仍
# 报 SC2120、0.11 不报，定点 disable 收口版本分歧（fresh-container 42372468935 三腿实录）
ldc_arch() {
    # uname -m → GitHub release 资产名用的架构段（amd64/arm64，ADR-0006 双架构一等公民）；
    # 全仓库唯一的架构判断点——新增二进制下载一律经此取资产段。不支持的架构返回 1。
    # 可选参数：传入 uname -m 形态的值供 validate 离线自测（缺省取本机实际架构）。
    local m=${1:-$(uname -m)}
    case $m in
        x86_64)         printf 'amd64\n' ;;
        aarch64|arm64)  printf 'arm64\n' ;;
        *) log "ERROR: 不支持的架构 $m（受支持：amd64/arm64，见 ADR-0006）"; return 1 ;;
    esac
}

# ===== 阶段运行与日志 =====

run_stage() {
    # run_stage <标签> <脚本> [参数…] —— 转发输出、返回脚本退出码。阶段脚本可独立运行、自带汇总行，
    # 故成功不重复打印；失败补一行带阶段名的 FAIL（脚本早退没印汇总时仍有迹可循）
    local label=$1 script=$2 rc=0
    shift 2
    bash "$script" "$@" || rc=$?
    [ "$rc" -eq 0 ] || step "$label" FAIL "退出码 $rc"
    return "$rc"
}

latest_bootstrap_log() {
    # 最近一次 bootstrap 日志路径（无则返回 1）
    local latest
    latest=$(ls -1t "$(ldc_repo)/logs"/bootstrap-*.log 2>/dev/null | head -n1)
    [ -n "$latest" ] || return 1
    printf '%s\n' "$latest"
}

bootstrap_verdict() {
    # bootstrap_verdict <日志> —— 日志里最后一条 [OK|FAIL|PENDING] 行（即 bootstrap 判定行：bootstrap.sh
    # 把它留在全部 [状态] 行的最末）。先剥 ANSI 色码再按行首匹配——终端启动的 bootstrap 曾把带色
    # 判定行写进日志，行首锚定对它全部落空（2026-12-19 修复；bootstrap.sh 侧同时不再着色）
    local esc
    esc=$(printf '\033')
    sed "s/${esc}\[[0-9;]*m//g" "$1" | grep -E '^\[(OK|FAIL|PENDING)\] ' | tail -n 1
}
