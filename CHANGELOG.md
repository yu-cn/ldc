# Changelog

[![Keep a Changelog](https://img.shields.io/badge/Keep%20a%20Changelog-2.0.0-informational)](https://keepachangelog.com/en/2.0.0/)

本项目所有显著变更记录于此文件。

- 格式遵循 [Keep a Changelog 2.0.0](https://keepachangelog.com/en/2.0.0/) 的中文化改造版（[docs/changelog-standard.md](docs/changelog-standard.md)，双仓同源、主作者位 LDC）——显著变更人为记录、六类型（Added/Changed/Deprecated/Removed/Fixed/Security）分类归档、每版本 compare 链接可跳转、倒序排列；破坏性变更以 `Breaking:` 标记写在对应类型节内（不单列节）
- 版本号遵循 [Semantic Versioning](https://semver.org/lang/zh-CN/)（v0.x 阶段破坏性变更走 MINOR；**1.0.0 起 SemVer 完整生效**——破坏性变更走 MAJOR，承诺面即「一次性配置 + 显式更新/回归 + 完整退出」）；提交信息遵循 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/)——feat / fix 驱动版本号。发布动作与验证锚点见各 [release](https://github.com/yu-cn/ldc/releases)。

## [Unreleased]

## [1.1.0] - 2026-12-19

### Added
- bootstrap 拒绝以 sudo 启动（[ADR-0004](docs/adr/0004-root-user-two-phase-and-sudo-handoff.md) 补记）：`sudo bash bootstrap.sh` 此前会把 user 阶段的工具与 dotfiles 装进 `/root`（HOME 被 sudo 重置），真实用户分毫未动且无任何提示；现在 EUID=0 且 `SUDO_USER` 在位即拒绝（exit 1 + 判定行），容器 root 与 root 直登不受影响
- `validate.sh --preflight` 模式（[ADR-0027](docs/adr/0027-bootstrap-preflight-declarations-only.md)）：bootstrap 第 2 阶段改称「声明预检」，只跑脚本语法与清单格式检查；shellcheck 与机制自测仍由 pre-commit 与 CI 全量执行。效果：无操作收敛的 bootstrap 日志约减四分之一（本机 139 → 106 行），用户机器上的 shellcheck 版本分歧不再可能挡住收敛（`2e6fd69` 实录过的事故类）
- `ldc plan` 补「默认 shell」投影（root 阶段的 chsh 此前不在预演里）；已就位的项一律报 OK（此前兼容链接、docker 组、hooksPath 报 SKIP，与 plan 自己的口径表不符）
- verify 与 `ldc status` 的「root 阶段完成度」扩为与安装面逐项镜像（[ADR-0004](docs/adr/0004-root-user-two-phase-and-sudo-handoff.md) 补记）：在包清单、gh、docker 之外另核 daemon 声明键、docker 组、桌面应用清单、fd/bat 兼容链接、默认 shell。存量机影响：预装了 gh / docker 但从未跑过 root 阶段的机器，`ldc status` 此前报「已核销」，现在如实报未完成并给出交接命令
- CI 冒烟新增只读面与 sudo 守护两段：已收敛机器上 `ldc plan` 必须零「将变更」、`ldc status` 人读与 `--json` 出口可用、`audit-machine.sh` 跑完两个方向且 gh 不被算成「自装未声明」、`triage-dotfiles-drift.sh` 零漂移退 0 且制造一处漂移后分诊循环确实迭代到它（此前 plan / status / audit / triage 从不在 CI 执行）；「以 sudo 启动的守护」应拒绝
- validate 机制自测新增六项：声明表完整性（`user_tools` / `compat_links` 表项必须与仓库相符）、退出面记账读写（追加去重、缺账本读空、在册 / 不在册分流）、bootstrap 判定行解析（色码行可匹配）、仓内函数调用完整性（命令位置的函数必须在 `common.sh` 或本脚本内有定义——`common.sh` 是 source 进来的，bash -n 与 shellcheck 都不报未定义函数，函数改名 / 退役后漏改的调用点此前只能靠人工发现）、`ldc help` 总览必须列全命令表、工作流 run 脚本语法（run 块默认按 sh 解析——YAML 能解析不代表脚本能跑，2026-12-19 退出腿一行 `if` 被敲成 `}` 即此类）

### Changed
- **非桌面机器的桌面域不再记为待办**（[ADR-0025](docs/adr/0025-desktop-domain-na-on-non-desktop.md)）：WSL / 服务器 / 容器上「登录 GNOME 桌面后重跑」是一条永远无法完成的待办，此前 bootstrap 因此常态 exit 2、`ldc sync` 全量路径在 verify 之前就退出。现在这类机器全部就位即退 0，`[LDC_TODO=desktop]` 只在真桌面机器无图形会话时出现（委托契约字面量不变，WDC 侧 exit 0 直通、无需改码）。存量机影响：下次 bootstrap / `ldc sync` 的退出码由 2 变 0，待办行消失
- **收敛账本与 `ldc sync` 快速路径退役**（[ADR-0026](docs/adr/0026-retire-posture-reversed-mechanisms.md)）：一次性配置姿态下 sync 是罕见的显式动作（ADR-0022），「已收敛则跳过 bootstrap」省下的本就是用户显式要求的回归动作；sync 现恒为 fetch → pull → bootstrap → verify 全量，`--full` 旗标保留为空操作。存量机影响：`~/.local/state/ldc/converged` 残留无害（`ldc exit` 仍整目录清理）
- **`env.sh` 事实文件退役**（[ADR-0026](docs/adr/0026-retire-posture-reversed-mechanisms.md)）：vp 退役后 `~/.config/ldc/env.sh` 只剩 fzf 两行存在性守卫，这两行直接写进 bashrc 模板（与同文件其余 source 行同款）；install-user-tools 的生成阶段、verify 断言、exit 处置与「事实外置契约自测」一并删除。存量机影响：下次收敛重渲染 bashrc（落点未被手改时不产 `.bak`）；旧的 `env.sh` 成孤儿文件，可手删
- **`ldc status` 不再提醒「参考资源检查」**（[ADR-0026](docs/adr/0026-retire-posture-reversed-mechanisms.md)）：wsl-comfort 已定性为参考资源而非上游（ADR-0014 补记），终端用户的机器快照不该提醒仓库维护者的检查事务；`check-upstream.sh` 与账本保留，检查节奏归维护者安排
- **`ldc exit` 的 apt 面改为按记账卸载**（[ADR-0028](docs/adr/0028-exit-apt-surface-by-install-ledger.md)，[ADR-0024](docs/adr/0024-ldc-exit.md) 修订四）：root 阶段把实际装上的包记进 `/var/lib/ldc/apt-installed`，`ldc exit` 只卸在册的通用核心包与 gh。此前按声明清单逐包核销——dpkg 账本分不清「谁装的」，一台在用 LDC 之前就装着 `git` / `ca-certificates` / `gnupg` 的机器会被一并卸掉（伤及 apt 自身的 HTTPS 与签名验证），与 ADR-0024 自己的共享资源红线相抵。存量机影响：账本为空（或只含此后新装的包），apt 面不代卸，预演多一行「声明清单里在装但不在册」并指向 undo 表——只会卸得更少。共享资源豁免清单（libatomic1 / fontconfig / curl / wget）随之作废；fresh-container 退出腿相应断言「先于 LDC 在装的 git 仍在位、在册的 jq 已卸、账本已清」
- 声明表化（内部重构，零行为变更）：安装面 / 断言面 / 预演面 / 退出面共读 `common.sh` 的五张表（`dotfiles_map` / `user_tools` / `core_pkgs` / `compat_links` / `DOCKER_PKGS`）——此前「通用核心清单」在 5 处、「钉子版本检查」在 6 处各抄一份；root 阶段完成度只剩 `root_stage_report` 一个判定源
- bootstrap 阶段汇总行去重：阶段脚本自带汇总行（可独立运行），`run_stage` 成功时不再重复打印（`[OK] user 工具 - 全部就位` 后紧跟 `[OK] user 工具` 的双行消失）
- CLI 输出与文档不再使用「T1 / T2」档位代号（[ADR-0024](docs/adr/0024-ldc-exit.md) 修订三）：改称「状态退出 / 完整退出」
- README 与 GLOSSARY 展开 LDC 缩写——Linux Developer Config，与 WDC（Windows Developer Config）同构命名（此前全仓从未展开过）
- 历史残留订正（零行为变更）：`ldc help verify` 的「五组断言」订正为六组；ADR-0004 三处误引订正为 wdc 同号 ADR（本仓 ADR-0004 讲 sudo 交接）；ADR-0007 指向已归档工单的断链修正；ADR-0002 / 0005 / 0006 / 0017 补后继决策指针；六份 ADR 标题归一为裸标题；triage 输出的「禁 git add -A」不再称红线（该条属 WDC，本仓规范从未收录）；changelog-standard 引用的「机器对等」词条标明在 wdc GLOSSARY；GLOSSARY 新增 LDC、收敛、声明预检、X 面、声明表、桌面域 / 桌面应用域、桌面栈、判定行八个词条，「渲染」注明为原样拷贝，env.sh 词条随机制退役删除；AGENTS 已知坑1 压缩为一行档案、结构速览补阶段脚本与声明表约定；get.sh 头注释示例 tag 改占位符
- 历史残留订正（零行为变更）：①dotfiles 模板头对齐渲染拷贝模型（[ADR-0015](docs/adr/0015-copy-render-not-symlink.md)）——starship 模板原仍写「符号链接到位 / 新开终端即生效」；bashrc 模板去除 uv 官方 `curl | sh` 安装器时代的 `~/.local/bin/env` source 行（v0.9.0 改钉子安装后新机不再生成，PATH 由模板自身保证）；存量机下次收敛重渲染这两个落点（落点未被手改时不产 `.bak`）。②`ldc` 帮助与 bootstrap 待办文案补齐 [ADR-0022](docs/adr/0022-oneshot-posture-manual-update-reconverge.md) 改口：`ldc sync` 不再称「日常同步」，git 身份待办不再提示「首次 commit」（对 clone 用户是空操作，且与 triage「勿 git add -A」口径相左）。③VSCode 设置/键位让位（[ADR-0023](docs/adr/0023-vscode-handoff-native-sync.md)）后的残留：移除 install-dotfiles / plan-machine 里指向已删功能的「VSCode 配置渲染」SKIP 行，写穿举例去掉 VSCode。④过时表述订正——README「无 systemd 的 WSL 建议 `LDC_SKIP_DOCKER=1`」（`docker_skipped()` 已自跳）、README 手抄钉值改指 `configs/*-version`、install-packages.sh 头注释仍列 wsl.conf（已归 WDC）、字体与桌面应用域门禁表述仍写「仅 gsettings 机器」、调研笔记补「参考资源非上游」措辞说明
- VSCode 让位后的 SKIP 留痕行退役（[ADR-0023](docs/adr/0023-vscode-handoff-native-sync.md) 修订）：install-user-tools 的「VSCode 扩展」空阶段、plan-machine 与 verify-machine 各一行留痕一并移除——「登录 VSCode 开启同步」的提示已由 README 与升级指引承载，每次收敛 / 预演 / 断言仍打印指向不存在功能的 SKIP 行只剩噪声；validate 去掉针对已退役 vp 的路径防回潮守卫。同批文档卫生：ADR-0003 / 0006 / 0008 / 0011 补后继决策指针，两份 ADR-0021 加编号消歧说明，AGENTS.md 补齐 1.0.0 承诺面（一次性配置姿态、`ldc exit`、结构速览五个脚本、委托契约字面量），参考资源对账补检并记账（与基线一致，`ldc status` 的 30 天提醒清零）
- 收尾订正（不扩退出面）：`ldc exit` 把 desktop-apps 写成「可选包组（自管）」系归类有误——它是 ADR-0008 的桌面应用域（桌面栈机器 bootstrap 自动装、verify 断言），[ADR-0024](docs/adr/0024-ldc-exit.md) 修订二裁定**维持不代卸**，理由改述为与 Docker 引擎同类的「用户直接在用，指路不代跑」：`exit` 落点处置段补一行指引（仅桌面栈机器打印），undo 表补「桌面应用域」手工撤销一节（含两家厂商源两件）、Docker 条目补全为安装面同列五件 + 官方源两件；`ldc help exit`、GLOSSARY 同步改口。[ADR-0016](docs/adr/0016-vp-retire-mise-takeover.md) 补 vp 迁移豁免的保留条件（机主确认无 v0.8.0 及更早的存量机后同批删除）；dev-standard §2 跨仓引用示例的旧哈希更正（438f77c→368f74d，迁移后等价提交；WDC 拷贝已同步，wdc 331a502）
- README 首屏演示重录：三段（`ldc` / `ldc plan` / `ldc exit` 预演）对齐本轮全部改动后的真实输出——`ldc` 去掉「参考资源检查」行、root 阶段改「写入面逐项在位」；plan 阶段标题去「/ 扩展」、VSCode SKIP 留痕消失、兼容链接与默认 shell 入镜且已就位项一律 OK（已就位 41→46、跳过 7→3）；exit 预演含 gh 官方源与 lazygit，apt 面改述为按记账卸载并带「不代卸」行。配方不变（真实命令输出脱敏生成，agg v1.9.0 默认参数；1079×784 / 97 帧 / 7.3 秒 / 1.4MB）
- 双仓同源文档对齐 wdc legacy-debt 批（主作者位在本仓，先改此处、wdc 拷贝同批同步；裁定与证据见 wdc 工单08 / 工单10）：dev-standard §1 的 WDC scope 词表对齐实际用法——已退役的 `upstream` / `fonts` 除名，补登记实际在用的 `get` / `verify` / `exit` / `clean-legacy` / `changelog` / `scratch`（`scratch` 是 wdc 第二常用的 scope，36 次；此前 327 条提交里 22 个用过的 scope 未登记），括注补「退役组件同批除名」；本仓词表未动。cli-parity `exit` 行 wdc 侧描述跟上实现：`-WithWsl` 对 wsl.conf 两声明键自 wdc 373cc37 起保护摘除，不再「只指路」，「平台层半档」改「平台层还原」。零行为变更
- dev-standard §1 的 LDC scope 词表对齐实际用法（wdc 工单11 实录注明「LDC 自己的词表是否同有漂移未核」，本条补核；判据同 WDC 侧——实际在用且落点组件在位才登记）：133 条提交里 5 个在用的 scope 未登记，补登记 `scratch`（9 次）、`changelog`（9 次）、`cli-parity`（4 次）、`exit`（2 次，`scripts/exit-ldc.sh` 在位）、`demo`（2 次，`docs/demo.*`）；一次性与特定批次的 9 个（`1.0.0` / `upstream` / `scripts` / `release` / `posture` / `governance` / `docs` / `dev-standard` / `bashrc`）不追认，历史不回改；已登记的 17 个均在用、无退役残留。零行为变更；wdc 拷贝同批同步

### Deprecated
- `ldc sync --full`：sync 已恒全量，旗标保留为空操作并打印提示（[ADR-0026](docs/adr/0026-retire-posture-reversed-mechanisms.md)）；下个 MAJOR 移除
- `ldc status --json` 的 `upstream_check` 键：恒 `null`（判定逻辑随参考资源提醒退役）；下个 MAJOR 移除

### Removed
- `dotfiles_map` 的「生效门」列与按机器形态过滤的 `dotfiles_map_entries`：最后一个 `desktop` 门条目随 ADR-0023 修订删除，机制已无使用者
- CI 冒烟注入的 `LDC_SKIP_DOCKER=1`：容器无 systemd，`docker_skipped()` 自跳（WDC 包装层早已不再注入）；变量本身保留为不想要 docker 的机器的外部覆盖

### Fixed

- 终端启动 bootstrap 时判定行带色码写进日志、`ldc status` 抓取落空：`common.sh` 在管道之前 source，`[ -t 1 ]` 为真，bootstrap 自身的状态行带 ANSI 落盘，而行首锚定的抓取正则对它全部不匹配（CI 与 agent 会话是非 tty，故从未暴露）。bootstrap 改在 source 时重定向 stdout（日志恒素净），`ldc status` 抓取前先剥色码
- `ldc help` 总览漏列 `ldc exit`（`ldc help exit` 详解在，总览没有）；validate 新增自测防再漏
- CHANGELOG 0.11.0 条目「dev-standard §46」为笔误，订正为 §5（文件只有 8 节）
- validate.sh 执行位补回：e8fb90f（1.0.0 收节批）提交时丢 +x（100755→100644），CI fresh checkout 直接 Permission denied（exit 126）自该批起连红（磁盘副本亦无 +x，本地调用未走执行位故未察觉）
- `ldc plan` 的 docker 投影与安装面同口径：跳过判定接入 `docker_skipped()`（单一来源；原只看 `LDC_SKIP_DOCKER=1` 与 `have docker`）——无 systemd 的机器（如未启用 systemd 的 WSL）上原报「将配置官方 apt 源并安装」，bootstrap 实际跳过；`ldc plan` 已是回归前推荐步骤（ADR-0022），该偏差会误导回归前的判读
- `ldc exit` 完整退出面补齐三处遗漏（[ADR-0024](docs/adr/0024-ldc-exit.md) 修订，对齐「声明面全退」原则）：lazygit 二进制原漏列未卸；gh 只删 apt 源行、不卸包（留下无源的孤儿包）——现随 apt 核心域卸载，源行与 keyring 一并清理；`~/.config/ldc/env.sh` 事实文件随状态删除（`--keep-tools` 不删；该文件其后随 [ADR-0026](docs/adr/0026-retire-posture-reversed-mechanisms.md) 整体退役，见 Changed）。fresh-container 退出腿相应加声明面断言
- CI 冒烟前置步骤的 apt 安装带退避重试：2026-11-30 定时 `fresh-container` 假红——handoff 与 ubuntu-24.04-amd64 两腿在前置步骤同时 `Unable to locate package git`，实因 runner 侧连不上 `archive.ubuntu.com`（索引拉取超时），与代码无关，原一次失败即整腿红。现三次尝试（间隔 20 / 40 秒），持续不通仍按原样失败

## [1.0.0] - 2026-11-22

### Added
- `ldc exit [--yes] [--keep-tools]`（[ADR-0024](docs/adr/0024-ldc-exit.md)，对齐 WDC 同日 ADR-0010 同构语义——双仓承诺面对齐）：T2 完整退出（默认）= apt 核心域卸载（**共享资源豁免**：libatomic1/fontconfig/curl/wget——公共库与通用工具卸之伤及无关软件）+ gh apt 源清理 + uv/uvx/mise/starship 二进制卸载（**数据面不动**：runtime/venv/cache）+ dotfiles 落点处置（`.bak` 还原原文件/无则删，ADR-0015 同款）+ 状态删除（渲染/收敛账本、`~/.ldc` 指针、ldc 链接）；`--keep-tools`=T1 只删状态；默认预演（非 tty 自动降级，`--yes` 执行）；sudo 需密码机器走交接命令哲学。**不代跑**：Docker 引擎（指引）、可选包组（自管）、NF 字体（共享资源）。fresh-container 加「装了→退→退了→装」全环腿

### Changed
- LDC 定位改「一次性配置 + 显式更新/回归」（[ADR-0022](docs/adr/0022-oneshot-posture-manual-update-reconverge.md)，镜像 WDC 同日 [ADR-0009](https://github.com/yu-cn/wdc/blob/main/docs/adr/0009-oneshot-manual-update-reconverge.md)，主人定夺双仓保持+姿态对齐）：bootstrap 跑一次即休眠，机器日常归用户、漂移合法；`ldc sync` 从「日常一键同步」降格为手动更新/回归入口，快照/verify/triage/audit 定性按需诊断，`ldc plan` 升格为回归前推荐预演。纯姿态与叙事变更，零行为变更；多机「随时全绿」承诺收缩为手动时点对齐
- VSCode 扩展全让位原生设置同步（[ADR-0023](docs/adr/0023-vscode-handoff-native-sync.md)，镜像 WDC 同日判例）：`configs/vscode-extensions.txt` 清单除名，install-user-tools 安装段 / plan-machine 投影 / verify-machine 断言退役为 SKIP 留痕；code 本体照装（桌面机器形态），扩展/设置/键位登录 VSCode 同步自动恢复——账号是事实源，仓库不再替账号做主

### Fixed
- validate 清单检查随 ADR-0023 除名收口：`vscode-extensions.txt` 已删而检查硬编码残留，文件缺席时 grep 静默空转报假 OK（80357bd——收节批提交的 validate 输出 stderr 泄漏线索抓出）

## [0.14.0] - 2026-11-14

### Changed
- wsl.conf 管理权回 WDC（工单13，[ADR-0021](docs/adr/0021-wsl-platform-config-back-to-wdc.md) 修订 ADR-0007 补记②；主人 2026-11-14 定夺「WSL 配置归 WDC」，联动 WDC ADR-0008 同日）——`/etc/wsl.conf` 整文件归 WDC `setup-ubuntu.sh` root 阶段保护合并（`[boot]` systemd / `[user]` default，未管理段保护不碰）；本仓 install-packages.sh 机器形态段瘦身为默认 shell + docker 组两件。「systemd 生效」效果断言保留（Docker 域依赖，断效果不断实现），收敛路径改指 wdc bootstrap。fresh-machine 时序不变（WDC root 阶段在委托本仓之前写入；`docker_skipped()` 无 systemd 中间态自跳口径不变）

## [0.13.0] - 2026-11-07

### Added
- `ldc status --json` 机器可读出口（cli-ux 批工单01，联动 wdc 同批 `-Json`）：单行紧凑 JSON（`repo/dotfiles/identity/root_stage/last_bootstrap/upstream_check/hints`，布尔出 true/false）——agent 判定不再 scrape 颜色文本；status 分支重构为先算后印，人读输出与 JSON 出口共用同一批判定
- ldc 子命令 Tab 补全（cli-ux 批工单05，联动 wdc 同批）：bashrc 注册 `complete -F`，词表 sed 解析自脚本本体 `LDC_COMMANDS` 单一来源——改词表一处生效，配置不抄列表
- `docs/cli-parity.md` 双仓 CLI parity 契约（cli-ux 批工单06，主作者位本仓，双仓同源拷贝）：命令表（含旗标与退出码）+ 共用 UX 约定（裸命令只读 / 打错建议 / `-h` 语义 / JSON 出口 / BEL / 补全单一来源）；dev-standard-guard 周检循环纳入本文件，validate 加「实现命令表 == 契约注释行」断言——改实现忘改契约提交即红

### Changed
- 子命令后接 `-h/--help` 出该命令详解（cli-ux 批工单02，联动 wdc 同批）：原被静默吞掉；help 印刷收敛为 `print_topic_help` 单一函数（`ldc help <topic>` 与新拦截共用）
- `ldc sync` 收尾 BEL 提示（cli-ux 批工单04，联动 wdc 同批）：trap EXIT 覆盖快速路径/全量/FAIL/PENDING 全部收尾路径——切走窗口结束有感知
- `ldc help` 总览补退出码注册表（0 成功 · 1 失败 · 2 有待办手工步骤）

### Fixed
- `ldc log N` 参数校验（cli-ux 批工单03）：非正整数以 ldc 口径报错 exit 1，不再把 tail 的报错泄露给调用方

## [0.12.0] - 2026-11-07

### Added
- `ldc sync` 收敛账本快速路径（[ADR-0021](docs/adr/0021-convergence-ledger-fast-path.md)，联动 wdc 工单42 同构）：已收敛且声明未变（账本记「上次达终态时的 HEAD」== 当前 HEAD 且工作区干净）时跳过 bootstrap，仅 verify --quick 秒级复核——日常收敛免重跑幂等 SKIP 的七阶段。账本缺失/损坏/不匹配、工作区脏（未提交的声明编辑）一律回退全量（假账本会假绿，宁可慢不可假绿）；`ldc sync --full` 强制全量。终态口径含形态级终态：非桌面机器（WSL/headless/容器）的桌面域 SKIP 是形态级 N/A 不算活待办（与委托方 WDC 的容忍分支同款语义），bootstrap 退出码与 `[LDC_TODO=desktop]` 契约面零变化
- 钉子新鲜度周巡检 workflow（[ADR-0020](docs/adr/0020-pin-freshness-patrol.md)）：GitHub API 对五钉子（uv / mise / starship / lazygit / nerd-fonts）的上游 `releases/latest`，workflow summary 列「钉 X / 上游 Y」明细——只提醒不升级（钉子升级 = 人的决定 + sha256 同 commit 重算，ADR-0011，自动化会绕过重算纪律），恒 exit 0 不红 badge（钉子滞后于上游是常态非事故）
- CI 冒烟矩阵补 debian 腿并补齐双发行版 × 双架构四腿（ubuntu:24.04 / debian:13 × amd64/arm64）：README / 预检承诺的 ubuntu/debian 双发行版自此各有实证腿——Debian 命名差异（fdfind/batcat）由兼容链接段真实覆盖，此前仅 ubuntu:24.04 双架构。Debian 版本定夺 13+（主人 2026-11-07 定夺）：12/bookworm 仓库缺 eza/git-delta（debian 腿首跑即暴露的真缺口），README 承诺面同步收敛为「Ubuntu 24.04+ / Debian 13+」

### Changed
- dotfiles 备份轮转设上限（[ADR-0015 补记](docs/adr/0015-copy-render-not-symlink.md)，联动 wdc 工单44 同语义同日）：`.bak` 本体 + 编号系列至多 3 份——本体永不清，编号系列超出删 mtime 最老并逐项报告（删除动作可见；「机器侧内容绝不静默丢弃」以「报告在」的形态保持）——此前无限递增，长跑机器攒档
- Docker 安装面收编 download.docker.com 官方 apt 源（[ADR-0019](docs/adr/0019-docker-vendor-apt-repo.md)）——get.docker.com 管道脚本退役（全仓最后一个 curl | sh 安装面），与 gh / VSCode / Chrome 同款 `add_vendor_repo` 配方（keyring + 源 + 一次 apt 事务装 docker-ce 与 buildx / compose 插件）；marker 判重兼容既有安装（get.docker.com 装过的机器幂等直入，无需迁移）；版本不钉与 gh 同口径（apt 事务与 dpkg 账本即记账，红线 11）
- 四段钉子安装器收编单一来源：uv / mise / starship / lazygit 的「下载 → sha256 落盘验 → 解压 → install」同构面（约 200 行四份拷贝、文案已现漂移）收敛为 common.sh `pinned_tarball_install`，资产命名例外注释保留在调用点；临时目录统一登记（`ldc_tmp_*`）+ trap 清理，中断不在 /tmp 留残
- 包安装合批：`pkg_install` 缺失件合并为单次 apt 事务（新机收敛不再逐包 ~20 次独立事务；整批失败退回逐包定位元凶），逐包 `[OK]/[SKIP]` 口径不变——用 apt 自带的事务与依赖解析（红线 11）
- VSCode 扩展安装 fast-path：先 `code --list-extensions` 做差集（与 verify / plan 同款 comm 口径）只装缺失件——已装件零 marketplace 往返，每次收敛省 30 次网络请求
- `ldc status` 远端判读带 5s 超时 + 禁交互（坏网络不再挂起「秒级快照」；fetch 未达按本地缓存判读并 INFO 标注）；get.sh 复用路径显式传 tag 即升级重钉（同 tag 重跑 no-op 幂等，原仅作用于 fresh clone）
- validate 钉子检查收紧为 sha256 行必配（[ADR-0020](docs/adr/0020-pin-freshness-patrol.md) 对 ADR-0011 的机械收口）：分架构四钉须双 arch 行齐备、nerd-fonts 须无 arch 行——缺即 FAIL（原「有则查格式、无则放行」拦不住「升版本忘更哈希」落地）
- wsl-comfort 定性为**参考资源非上游**（主人 2026-11-07 定性，[ADR-0014 补记](docs/adr/0014-upstream-tracking.md)）：LDC 独立自持、不跟随其演进——check-upstream / 吸收账本 / `ldc status` 的措辞与输出标签由「上游」改为「参考资源」，机制、文件名与 `-UpdateBaseline` 参数不动；LDC 唯一的真上游关系在钉子资产一侧（ADR-0020 巡检盯的那侧）
- bootstrap 日志轮转：`logs/` 保留最近 20 份，更旧的随跑清理

### Fixed
- CI 冒烟容器（apt shellcheck 0.9.0）与新版（0.11）对带默认值可选参的 SC2120 判定分歧收口：`pinned_tarball_install` 收编引入的仓内无参调用点触发 0.9.0 报警致冒烟三腿红（11-02 以来首次冒烟暴露）——`ldc_arch` 定义点定点 disable 并注明版本分歧
- `ldc sync` fetch 失败不再静默继续——原按陈旧 origin/main 判「一致」可能漏拉仍报全绿（盲同步风险），现 FAIL 中止
- 钉版形态（get.sh LDC_TAG 钉 tag 后 detached HEAD）不再误判：`ldc status` 原对钉版机误报「落后 N」，`ldc sync` 原在 pull 上撞 detached HEAD 失败——钉版是合法形态，现单列口径（status INFO 标注、sync 跳过仓库同步仅收敛机器）
- validate 钉子检查清单补 starship-version（原仅四钉在册、实为五钉，starship 的版本行与 sha256 行此前不在格式检查面）
- README 系统清单陈旧订正：移除 v0.11.0 已除名的 tree、补同版吸收的 btop / direnv


## [0.11.0] - 2026-11-01

### Added
- `configs/cli-tools.pkg` 吸收 btop、direnv（[ADR-0018](docs/adr/0018-wsl-comfort-leftover-cleanup.md)）——本机 wsl-comfort（微软 Comfort Shell）残留定夺：btop 原为其可选包唯一留存；direnv 原局限于 Homebrew、bashrc 模板的 direnv 探测钩子自此激活。活体残留（六垫片 / `/home/linuxbrew` / 系统级旧 starship / 日志与脚本 / 孤儿 nvm——归属修正为机器自有非 comfort 所装）经机主授权一次性清理，「只装不删」红线不变；配方与证据入 ADR-0018 与工单 dev-env 11

### Changed
- 承接 WDC 移交三件（[ADR-0007](docs/adr/0007-wdc-ldc-coordination.md) 补记，联动 [wdc 工单41](https://github.com/yu-cn/wdc)「边界最小核心化」，工单12）——`install-packages.sh` 新增「机器形态」段：默认 shell=bash（幂等 chsh）、wsl.conf systemd=true（is_wsl 门控）、docker 组 usermod 归位（`root_target_user()` = SUDO_USER ?: LDC_USER，root 直调缺 SUDO_USER 由 LDC_USER 契约补）；`docker_skipped()` 单一来源（LDC_SKIP_DOCKER=1 外部覆盖优先、无 systemd 中间态自跳）四处换面同口径——原 WDC wrapper 的透传判定退役；verify 五组扩六组（默认 shell=bash 全形态、systemd 生效 is_wsl 门控，承接 WDC probe.sh 两键）
- bashrc Ctrl-T 加 bat 右侧实时预览（FZF_CTRL_T_OPTS，对齐 wdc pwsh 侧 cc46108；fd/bat 任一缺席不设）；`configs/cli-tools.pkg` 移除 tree（eza lt 完全覆盖，已装机残留按「只装不删」留存）；apt 索引 24h 内已更新（lists mtime 本地判定）则跳过（工单12 顺手项）
- dev-standard §5 补澄清句：同号同日仅限联动变更——无契约联动的批次不追齐版本号（v0.10.0 锚点回看：wdc 功能批 × 本仓治理批零交集仍同号同日，属过度执行；工单41 定澄清）
- WSL 便利垫片补全（[ADR-0017](docs/adr/0017-languages-surface-consolidation.md) 补遗，真机 wsl-comfort 残留排查驱动）：open 垫片对存在路径经 wslpath 转 Windows 形式（收编上游同名 shim 实现，原漏收）；补 xdg-open→open 探测门控委托（WSL 无 xdg-utils，`gh --web` 一类调用不再断链）——wsl-comfort 时代 `~/bin` 六 shim（pbcopy/pbpaste/open/xdg-open/fd/bat）确认由声明面接管
- CHANGELOG.md 升级 Keep a Changelog 2.0.0 并落地中文化改造版规范（docs/changelog-standard.md，本仓主笔、双仓同源）：版本节连字符归一、破坏性条目改 `Breaking:` 标记、节内六类型 canonical 序、修复 Unreleased compare 链陈旧；dev-standard-guard 同源守护扩展至 changelog-standard.md
- `.gitignore` 补全防误添加面：ZCode 工具工作区（`.v2c/`、`.video_agent/`、`.zcode/`）、退役面 `/HANDOFF.md` 防回流（f5a8610 退役）、`*.bak` 与编辑器/跨系统垃圾（`.vscode/`、`.idea/`、swap、`.DS_Store`、`Thumbs.db`、`desktop.ini`）、`__pycache__/`——`logs/`（bootstrap 每跑落一份日志）沿用既有忽略；`docs/demo.cast`（录制源）与 `*.gif` 为有意入库资产，保持不忽略

## [0.10.0] - 2026-11-01

### Changed
- 工单面统一收口（治理批，联动 [wdc v0.10.0](https://github.com/yu-cn/wdc/releases/tag/v0.10.0)）——14 张已收口票补 `Status: done` 行并归档 `done/`（dev-env 01–10、upstream-borrow 01–04、git-free-quickstart 01）：flock 运行锁 / 上游跟进面（research 笔记 + 账本 + check-upstream.sh）/ get.sh 钉版 / CI 幂等重跑段经巡检确认均已实现，票面不可读曾致「已实现误判为未实现」（双仓两连实录）；dev-standard §2 补「收口即时置终态」纪律（双仓同源同批）
- 上游基线核销：check-upstream 实跑无差异（HEAD fb564611 与 2026-10-25 基线一致、包清单零变化）

## [0.9.0] - 2026-10-31

### Added
- WSL 剪贴板/open 垫片：bashrc 模板 `clip.exe`/`explorer.exe` 探测门控段——pbcopy/pbpaste/open（[ADR-0017](docs/adr/0017-languages-surface-consolidation.md)，上游 WSL Comfort 同款件的 LDC 形态）
- `configs/mise-version`、`configs/uv-version` 双钉（哈希自官方 release 资产实算/侧车对齐，ADR-0011）
- VSCode 扩展清单补 fss/ZCode 上游推荐三件（better-comments / mermaid-preview / tailwindcss）——vite-plus 扩展包退役零损失核实（联动 wdc 工单39）

### Changed
- **Breaking:** 语言管理器 vp 退役、mise 升正（[ADR-0016](docs/adr/0016-vp-retire-mise-takeover.md)）——`install-user-tools.sh` 的 vp 安装/env 编排块换 mise（GitHub release + sha256 双钉、双架构经 `ldc_arch()`）+ `mise use -g node@lts` 默认环境；存量机一次性迁移豁免（探测到 vp 即按其安装器写入面反向清除，「只装不删」红线显式例外）；uv 从官方 curl|sh 升 release+sha256 双钉（ADR-0011）；env.sh 事实文件收缩为 fzf 面（mise/uv 布局固定、直接在 bashrc 模板声明）；verify/plan/validate 断言与投影换面；VSCode 清单去 `voidzero.vite-plus-extension-pack`；AGENTS 红线1、GLOSSARY、README 同步；dev-standard §6 钉子同值标注「当前无实例」（本仓主笔，WDC 拷贝随其工单39）
- README 首屏演示重录——换轨后真实输出（plan/verify mise 钉子行），agg v1.9.0 重转 GIF
## [0.8.0] - 2026-10-27

### Added
- get.sh 支持 `LDC_REPO` 覆盖引导地址（fork 用户一条命令对齐手动路径）与 `LDC_TAG` env 钉版（与位置参数同义，对齐 WDC get.ps1 的 env 口径）
- CI 新增 dev-standard-guard 双仓同源守护工作流：每周拉姊妹仓 WDC 的 `docs/dev-standard.md` 去 CR 归一比对，漂移即红（主作者位在本仓；刻意不挂 push——双仓协同编辑必有先后，瞬时红污染 badge）

### Changed
- bootstrap exit 2 的待办明细行尾追加机器标记 `[LDC_TODO=tag]`（root-handoff / desktop / git-identity）——委托方 WDC 的 WSL 阶段改按标记判定待办语义，退役散文文案 grep（委托契约增补，[LDC ADR-0007 补记](docs/adr/0007-wdc-ldc-coordination.md)）；人类可读待办文案不变
- dev-standard §5 补「双仓版本对齐」约定：双仓联动变更（委托契约 / 同源规范 / 同值钉子）发版时两仓版本号对齐收口（LDC_TODO 契约两仓同批积压 `[Unreleased]` 的实录定规矩）——本版与 WDC v0.8.0 同号同日为首次执行

## [0.7.0] - 2026-10-26

### Added
- `ldc audit` 清单准入对账：自装未声明（对全部 `.pkg` 并集的差集，喂清单准入）与已声明未装（收敛待办）两个方向，只读恒 exit 0
- 可选包组 `etckeeper`：`/etc` 纳入 git 审计——apt 事务前后与每日自动 commit（systemd timer + apt 钩子），root 写入面（daemon.json 合并等）自此有机器侧留痕
- 漂移方向判定（ADR-0015 补注）：渲染账本 `~/.local/state/ldc/rendered.sha256` 判定 template-update / machine / both / unknown 四方向——纯模板更新直接重渲染、不再产生 `.bak`
- CHANGELOG（本文件，Keep a Changelog 格式）与 README 首屏终端速览演示（`docs/demo.cast` + agg 转 GIF 嵌播）

## [0.6.0] - 2026-10-25

### Added
- 工具布局事实文件 `~/.config/ldc/env.sh`：bashrc 模板不再硬编码 vp / fzf 路径，上游换布局只改安装器
- verify `assert_pin`：starship / lazygit / vp 三钉全入断言面；红线 11「不重写包管理」入册
- 中文输入换代 ibus-rime + 雾凇拼音（ADR-0005 补记）
- bootstrap flock 运行锁（ADR-0013）；上游跟进机制（ADR-0014：check-upstream + status 30 天提醒）；get.sh 支持 tag 钉版
- CI 冒烟补幂等重跑段（第二遍 exit 0 且零 CHANGED 才放行）

### Changed
- **Breaking:** dotfiles 落点由符号链接改为安装期渲染拷贝（[ADR-0015](docs/adr/0015-copy-render-not-symlink.md)）——仓库缺席不再影响已收敛机器（只剩 `ldc` CLI 自身）；机器侧直改落点不再污染仓库，verify / status 改内容断言、triage 分流（吸收 / 还原）；覆盖前轮转备份 `.bak`

## [0.5.0] - 2026-10-24

### Added
- `scripts/get.sh` 零前置远程一键引导：缺 git / curl 自动 apt 装、`~/.ldc` 指针复用、转发 bootstrap

## [0.4.0] - 2026-10-24

### Added
- 可选包组（ADR-0010）：清单即菜单、`install-packages.sh <组>` 显式指名、dpkg 记账不进断言面（首个成员 media-doc）
- `ldc plan` 干跑预演：只读投影重跑会做什么（OK / PLAN / SKIP / INFO）

### Changed
- 下载资产从只钉版本升级为版本 + sha256 同文件双钉（ADR-0011），校验不符即拒绝安装

## [0.3.0] - 2026-10-24

### Added
- Docker daemon.json 受保护合并（ADR-0009）：声明叶键胜出、机器自有键保留、绝不自动重启
- WSL 发行版环境由 WDC 委托 LDC 收敛（ADR-0007 契约落地），Linux 侧单一来源归位

## [0.2.0] - 2026-10-24

### Added
- 桌面应用域（ADR-0008）：VSCode + 扩展清单 + Chrome，双架构厂商源对称
- CI 验证面扩三腿（handoff + amd64 / arm64 容器冒烟）

## [0.1.0] - 2026-10-23

### Added
- 首个发布锚点：bootstrap 七阶段收敛（预检 → 校验 → root 交接 → user 工具 → 桌面 → dotfiles → 汇总）、verify 机器断言、`ldc` CLI、dotfiles 机器自留地（ADR-0003）、双架构一等公民（ADR-0006）

[Unreleased]: https://github.com/yu-cn/ldc/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/yu-cn/ldc/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/yu-cn/ldc/compare/v0.14.0...v1.0.0
[0.14.0]: https://github.com/yu-cn/ldc/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/yu-cn/ldc/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/yu-cn/ldc/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/yu-cn/ldc/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/yu-cn/ldc/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/yu-cn/ldc/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/yu-cn/ldc/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/yu-cn/ldc/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/yu-cn/ldc/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/yu-cn/ldc/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/yu-cn/ldc/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/yu-cn/ldc/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/yu-cn/ldc/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/yu-cn/ldc/releases/tag/v0.1.0
