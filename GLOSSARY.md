# 词汇表

| 术语 | 含义 |
|---|---|
| **LDC** | Linux Developer Config：本仓库与其命令行工具的名字（`ldc`），与姊妹项目 WDC（Windows Developer Config）同构命名——声明式 Linux 开发环境，一条命令把 Ubuntu/Debian 机器收敛到声明状态 |
| **bootstrap** | 收敛入口（`bootstrap.sh`）：预检 → 声明预检 → root 阶段 → user 工具 → 桌面 → dotfiles → 汇总；幂等可重放 |
| **收敛** | 把机器带到声明状态的动作（借自配置管理领域的 converge）：bootstrap 跑一遍即一次收敛。一次性配置姿态下只在显式时点发生 |
| **声明预检** | bootstrap 第 2 阶段（`validate.sh --preflight`）：只验脚本语法与清单格式；shellcheck 与机制自测守的是开发者，归 pre-commit / CI（ADR-0027） |
| **声明式层** | `configs/` 下的纯文本清单（`.pkg` / `.gsettings` / 版本钉子），一行一事实（ADR-0002） |
| **编排层** | `scripts/` 各阶段脚本负责的流程控制：sudo 交接、二进制安装、迁移机制 |
| **dotfiles 层** | `dotfiles/` 仓库目录（模板=唯一声明源），bootstrap 渲染拷贝安装到 `~`（覆盖前备份 `*.bak`；ADR-0015）；例外 `~/.local/bin/ldc` 保持符号链接。`linux/` 为 Linux 专属模板，`shared/` 为与 WDC 同款的平台无关模板（两仓各存一份拷贝，无自动同步） |
| **X 面** | 某类动作触及的全部位置——安装面（`install-*`：写入机器）、断言面（`verify`：只读核对）、预演面（`plan`：只读投影）、退出面（`exit`：反向撤销）。四面对同一份声明应逐项镜像 |
| **声明表** | `scripts/lib/common.sh` 里只出现一次、各面共读的事实清单：`dotfiles_map`（模板→落点）、`user_tools`（用户级钉子工具）、`core_pkgs`（通用核心包清单）、`compat_links`（Debian 命名兼容链接）、`DOCKER_PKGS`（Docker 安装面）。新增声明项只改表 |
| **域** | 一份清单对应的一个覆盖面：base-linux / cli-tools / desktop（GNOME 桌面域）/ desktop-apps（桌面应用域） |
| **桌面域 / 桌面应用域** | 桌面域 = GNOME 偏好（`configs/desktop.gsettings`，ADR-0005）；桌面应用域 = code / Chrome / ibus-rime（`configs/desktop-apps.pkg`，ADR-0008）。两者都以桌面栈在位为门 |
| **桌面栈** | `desktop_stack_present()` 的判定对象：机器装有 GNOME 桌面栈（gsettings 在位且非 WSL）。无桌面栈的机器（WSL / headless / 容器）桌面域与桌面应用域皆不适用——bootstrap 记 SKIP、不产生待办（ADR-0025）；桌面栈机器但无图形会话（SSH 上下文）才是待办 |
| **通用核心** | 「每台 Ubuntu/Debian 开发机都需要」的内容，判据决定什么进仓库（ADR-0003）；同轴判例：VSCode 扩展/设置/键位属**账号态**，让位原生设置同步（ADR-0023） |
| **一次性配置** | 默认姿态（ADR-0022）：bootstrap 跑一次即休眠，机器日常归用户、漂移合法；更新（拉新声明再跑）与回归（拉回当前声明）皆为显式手动行为，回归前先 `ldc plan` 预演 |
| **退出（exit）** | `ldc exit` 的完整退出语义（ADR-0024，对齐 wdc exit）：LDC 写入面全退（apt 面/二进制/dotfiles 落点）、数据面不动（runtime/venv/cache、Docker 卷）；不代跑面另列（Docker 引擎、桌面应用域、可选包组、NF 字体——指引见 undo 表）；默认预演 `--yes` 执行；`--keep-tools` 为只删机器状态的「状态退出」 |
| **apt 记账** | `/var/lib/ldc/apt-installed`：root 阶段记下 LDC 经 apt 实际装上的包（一行一个；装之前就在位的不记）；`ldc exit` 的 apt 面只卸在册的——dpkg 分不清「谁装的」（ADR-0028）。记账之前的存量机无账本，apt 面不代卸、只提示 |
| **可选包组** | 常用但非每台必需的工具清单（如 media-doc）：平铺 `configs/<名>.pkg`，指名安装、装没装由 dpkg 记账，不进断言面（ADR-0010） |
| **干跑预演（plan）** | 只读投影「重跑会做什么」：OK=已就位 / PLAN=将变更 / SKIP=不适用 / INFO=需手工；与 verify（断言现状）互补，sudo 前先看一眼 |
| **清单准入对账（audit）** | `ldc audit` 只读对账：①自装未声明（showmanual − 全部 .pkg 并集 − 特殊安装面 gh/docker，滤系统底座）= 准入候选；②已声明未装 = 收敛待办。恒 exit 0，核销语义在 verify |
| **机器自留地** | 机器私有内容，不入仓库不受移除清单影响；shell 侧的载体是 `~/.bashrc.local` |
| **`.bashrc.local`** | 机器自留地的 shell 段：首次接管时从原 bashrc 迁移标记块/nvm 块而来，模板最末尾加载、可覆盖模板 |
| **`.gitconfig.local`** | 机器自留地的 git 段（与 .bashrc.local 同构）：gh 凭据助手等按机配置，模板经 `[include]` 引用 |
| **钉子** | 版本钉子：`configs/*-version` 单一来源，升级只改这一个文件（mise / uv / lazygit / starship / nerd-fonts）；机器上的版本偏离钉子时重跑 bootstrap 即拉回 |
| **架构映射** | `ldc_arch()`：全仓库唯一的架构判断点，`uname -m` → GitHub 资产段（amd64/arm64）；其它架构拒绝（ADR-0006） |
| **受保护合并** | daemon.json 的声明式管理方式：jq 递归合并，声明叶键胜出、机器自有键保留，绝不整文件接管（ADR-0009） |
| **root 阶段** | 需提权的系统层（`install-packages.sh`，可独立 sudo）：通用核心清单核销、fd/bat 兼容链接、gh 官方源、桌面应用域（桌面栈机器）、默认 shell、Docker 官方 apt 源与 daemon.json 合并、docker 组 |
| **user 阶段** | 免提权的用户层：uv / mise / starship / lazygit / 字体 + dotfiles |
| **交接命令** | sudo 需密码时 bootstrap 末尾打印的单条手工命令（ADR-0004）；exit 2 = 有待办 |
| **写穿** | 机器侧工具直改落点渲染物（gh auth setup-git 等）；ADR-0015 后仓库不受污染，triage 负责分流 |
| **分流（triage）** | 落点漂移的逐文件处置：吸收=落点回写模板（显式路径暂存）/ 还原=自模板重渲染（ADR-0015） |
| **落点内容断言** | verify 的「落点与模板一致」检查（ADR-0015：断效果不断实现，取代旧「防写穿断言」的 readlink+HEAD 比对） |
| **落点映射（dotfiles_map）** | `common.sh` 声明表之一：「模板→落点」映射，安装/断言/预演/分流/快照/退出共读（对齐 WDC dotfiles-map.ps1） |
| **渲染（render）** | bootstrap 把模板**原样拷贝**到落点（无变量替换；覆盖前轮转备份 `.bak`/`.bak.N`，同内容幂等跳过；ADR-0015）。「渲染物」即落点上的这份拷贝 |
| **渲染账本（rendered.sha256）** | `~/.local/state/ldc/rendered.sha256`：上次渲染时各落点的内容指纹（sha256sum 兼容格式，可丢自愈）；`drift_direction` 据此判漂移方向（template-update/machine/both/unknown），纯模板更新重渲染免 .bak（ADR-0015 补注） |
| **判定行** | bootstrap 输出里最后一条 `[OK|FAIL|PENDING] bootstrap …` 行，`ldc status` 据此报「最近 bootstrap」结果（抓取时先剥色码再匹配） |
| **LDC_SMOKE** | 容器冒烟降级开关：bootstrap 的身份占位不计待办，verify 身份断言降为存在性检查（占位即过） |
| **LDC_TODO** | bootstrap exit 2 待办明细行尾的机器标记 `[LDC_TODO=tag]`（root-handoff / desktop / git-identity）：委托方 WDC 按标记判定语义，字面量属委托契约、变更同日双改（ADR-0007） |
| **LDC_SKIP_DOCKER** | 不想要 docker 的机器的外部覆盖（显式设 `1` 跳过 docker 域）；无 systemd 的机器（容器 / systemd 未生效的 WSL）由 `docker_skipped()` 自跳，无需设置 |
| **运行锁** | bootstrap 收敛进程持有的 flock 文件锁（`${XDG_RUNTIME_DIR:-/tmp}/ldc-bootstrap-$UID.lock`）：同一时刻只允许一个收敛会话（bootstrap / `ldc sync`），后来者 exit 1 让路；持锁进程崩溃由内核自动释放（ADR-0013） |
