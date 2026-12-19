# Spec：2026-12-19 接手成本评估落地批

Status: **已发布**——v1.1.0 tag/release 落章 2026-12-19（独立编号：本批无委托契约联动，dev-standard §5「各发各的」；WDC 现 v1.2.0）

## 背景

主人要求对全仓做一次考古式评估（Git 历史、架构演变、哪些是历史遗留、新工程师接手的认知成本），并批准按评估建议尽量落地。评估的要点：

- 仓库没有 PR：主干开发、agent 会话直推，136 个提交里 73 个是 docs；骨架（configs / scripts / dotfiles）自首日未变。
- 死代码接近零，遗留是语义性的：三件机制的立论前提被后续决策撤走却原样留下（收敛账本快速路径、`env.sh` 事实文件、status 的参考资源提醒）；`exit 2` 在非桌面机器上一码三义。
- 同一份安装知识被手工编码进 4–6 个脚本（安装 / 断言 / 预演 / 退出 / 完成度），没有任何机制保证一致；plan 从不在 CI 执行，漂移过两次。
- 终端启动 bootstrap 时判定行带色码入日志，`ldc status` 抓取落空（CI 与 agent 会话是非 tty，从未暴露）。

## 范围（本批已落地）

| 项 | 落点 | ADR |
|---|---|---|
| 非桌面机器的桌面域是不适用、不是待办 | `bootstrap.sh`；`[LDC_TODO=desktop]` 产生面收窄到真桌面机器 | [0025](../../docs/adr/0025-desktop-domain-na-on-non-desktop.md) |
| 收敛账本与 `ldc sync` 快速路径退役（`--full` 保留为空操作） | `common.sh` / `ldc` / `bootstrap.sh` | [0026](../../docs/adr/0026-retire-posture-reversed-mechanisms.md) |
| `env.sh` 事实文件退役（fzf 两行直接写进 bashrc 模板） | `install-user-tools.sh` / `verify` / `exit` / `validate` / bashrc 模板 | 0026 |
| `ldc status` 的参考资源 30 天提醒退役（`upstream_check` 键暂留恒 null） | `ldc` | 0026 |
| bootstrap 预检只验声明（`validate.sh --preflight`） | `validate.sh` / `bootstrap.sh` | [0027](../../docs/adr/0027-bootstrap-preflight-declarations-only.md) |
| 声明表化：五张表 + `root_stage_report` 单一判定源 | `common.sh` 与全部阶段脚本 / verify / plan / exit / audit | —（内部重构） |
| bootstrap 拒绝以 sudo 启动；root 阶段完成度与安装面逐项镜像 | `bootstrap.sh` / `common.sh` | [0004 补记](../../docs/adr/0004-root-user-two-phase-and-sudo-handoff.md) |
| 判定行色码入日志的修复；`ldc help` 补 exit、verify 六组；plan 补默认 shell | `bootstrap.sh` / `ldc` / `plan-machine.sh` | — |
| `dotfiles_map` 去生效门列；CI 去冗余 `LDC_SKIP_DOCKER`，只读面冒烟补 plan / status / audit / triage（含漂移路径），补 sudo 守护腿 | `common.sh` / `fresh-container.yml` | — |
| `ldc exit` 的 apt 面按记账卸载：只卸 root 阶段实际装上的包，先于 LDC 在装的不代卸（[工单 01](done/01-exit-removal-scope.md)） | `common.sh` / `install-packages.sh` / `exit-ldc.sh` / `validate.sh` / `fresh-container.yml` | [0028](../../docs/adr/0028-exit-apt-surface-by-install-ledger.md)（ADR-0024 修订四） |
| 文档订正：ADR 误引与断链、六份标题归一、GLOSSARY 补八个词条、AGENTS 坑1 压缩、triage「红线」措辞 | 各文档 | — |
| README 首屏演示重录：三段对齐落地后的真实输出（推送后录——仓库行须真实为「与 origin/main 一致」）；实录在 ldc-1.0.0-research 工单 03 | `docs/demo.cast` / `docs/demo.gif` | — |
| LDC 缩写展开：Linux Developer Config（对齐 WDC README 首行的 Windows Developer Config——评估时全仓与 WDC 都从未展开过，不臆造；主人指示「都做了吧」后按同构命名定案） | README / GLOSSARY / AGENTS | — |

## 已评估、本批不做

- **`configs/desktop.gsettings` 改名 `gnome.gsettings`**：1.0.0 起 SemVer 完整生效，清单文件改名对 fork 维护者属破坏性变更，收益（与 `desktop-apps.pkg` 区分）不抵——改以 GLOSSARY 与 `common.sh` 注释说明两域的对应关系。
- **`suggest_cmd` 的莱文斯坦距离**：cli-parity 契约「唯一前缀命中优先，再看编辑距离 ≤2」绑定的双仓 UX 约定，单侧删除即破坏 parity；留着。
- **存量机的一次性清理**（删旧的 `env.sh` / `converged`）：都是无害孤儿文件，不值得为它们加一段迁移代码；undo 表注明可手删。

## 验证锚点

- 本机（WSL，Ubuntu 26.04）：`validate.sh` 全量全绿（含六个新自测：声明表完整性、退出面记账读写与分流、bootstrap 判定行解析、仓内函数调用完整性、`ldc help` 总览列全命令表、工作流 run 脚本语法——后两者的反向对照分别注入「调用已删函数 / 拼错函数名 / common.sh 定义被改名 / trap 引用未定义函数」五例与「`}` 代 `fi` / 漏 `fi`」两例，自测逐一点名到文件与步骤）；`validate.sh --preflight` 41 行（全量 71 行）；`ldc verify --quick` 全绿；伪终端实跑 `bootstrap.sh` 退 0（此前退 2）、日志 0 条色码行（139 → 106 行）、bashrc 走纯模板更新路径无新 `.bak`；二遍零 CHANGED；`ldc sync --full` 一路走到 verify 全绿。
- 本地容器（ubuntu:24.04，root 内联路径；fresh-container smoke 腿各步脚本自工作流 YAML 取出原文、按 CI 对容器任务的口径 `sh -e` 执行——CI 日志的 shell 行实证容器任务默认是 `sh -e {0}` 而非 bash）：bootstrap 退 0 且 docker 域无 `LDC_SKIP_DOCKER` 自跳；verify 退 0；只读面冒烟步骤退 0——plan 零「将变更」、`ldc status --json` 合法、audit 跑完两方向且 gh 不在「自装未声明」候选、triage 零漂移退 0 且制造一处漂移后经伪终端迭代到漂移项（`.bashrc` 还原后与模板逐字节一致）；sudo 守卫步骤退 0；`ldc exit --yes` 按工具表卸五件二进制、还原 `.bak`；重装时四个钉子真实下载通过 sha256；二遍零 CHANGED。
- exit 记账（ADR-0028）的容器验证：首装后账本 21 行、属主 root、权限 644，前置步骤装的 git / curl / ca-certificates 不在册；退出腿 rc=0——在册的 21 个包与 gh 全卸，三个先于 LDC 在装的包仍在装，账本与 `/var/lib/ldc` 清掉；重装后重新入册；存量机形态（删账本后预演）带「不代卸」提示且零变更。`--keep-tools` 保留账本与工具、只清状态——另以伪账本的小容器单验两支（全环脚本的第 9 段把「第 8 段已删账本」误判为失败，属测试脚本问题）。
- 容器内另跑 `validate.sh` 全量，对的是旧版工具链（mawk 1.3.4 / grep 3.11 / sed 4.9 / shellcheck 0.9.0）：首跑暴露 0.9.0 对 `root_handoff_cmd` 报 SC2120——本批把完成度判定收进 `root_stage_report` 后 `common.sh` 内多了一个无参调用；按 `ldc_arch` 先例定点 disable，旧版 shellcheck 全仓 16 个文件复验通过（本机 0.11 不报，只在 apt 版上现形）。
- CI：fresh-container 手动触发 [run 50460253407](https://github.com/yu-cn/ldc/actions/runs/50460253407)（564b90f）五个 job 全绿——ubuntu-24.04 / debian-13 × amd64 / arm64 四条 smoke 腿 + handoff 腿；只读面冒烟、sudo 守卫、退出腿的记账断言在四条腿上全部首次在 GitHub 上通过（本地只跑过 ubuntu:24.04 amd64）。validate 在 564b90f（run 50460187348）与 eda9f20（run 50460491455）全绿。

## 跨仓待办（ADR-0007 统筹）

- `docs/cli-parity.md`（sync 行与 exit 行）与 `docs/changelog-standard.md`（「机器对等」词条出处）为本仓主作者位，改动须同步 WDC 拷贝——dev-standard-guard 周检逐字比对，不同步即红。**已闭环**（2026-12-19）：wdc 32adad6 字节级同步（动 WDC 前经 API 核对其 main 末端与既有拷贝——拷贝等于本仓改动前的版本，差异只来自本批）；双仓 dev-standard-guard 绿（LDC run 50460854234、wdc run 50460861658），wdc validate run 50460838998 绿。
- WDC `setup-ubuntu.sh` 的「exit 2 且待办恰为 {desktop} 才容忍」分支自 ADR-0025 起不可达（无害）；其清理与叙事同步归 WDC 侧。
- WDC 的 converged.json 快速路径属其辖区实现，去留归 WDC 自决（ADR-0026 统筹节）；`wdc exit` 的 pre-install 快照与 LDC 的 apt 记账是同构语义（ADR-0028 统筹节）。

## 发布（2026-12-19）

主人指令「发版收尾」→ 升级指引补 1.1.0 行为差异 f967023 → CHANGELOG 收节 af985cf（Unreleased 33 条摘录为版本节，重立空 Unreleased，compare 链续 1.1.0...HEAD）→ 注解 tag v1.1.0（2add93d → af985cf）→ [release v1.1.0](https://github.com/yu-cn/ldc/releases/tag/v1.1.0)（latest）。

- **版本号口径**：1.0.0 起 SemVer 完整生效，本批有 Added、无 Breaking，走 MINOR；独立编号、不对齐 WDC——dev-standard §5「同号同日仅限联动变更」，本批主体是本仓自己的 ADR 与重构。
- **发版门槛**：fresh-container [run 50462098908](https://github.com/yu-cn/ldc/actions/runs/50462098908) @ 68f1303 五 job 全绿（发布时点的 HEAD；其后的收节提交只动文档）；本机 `ldc sync` 实跑存量机升级路径 rc=0、verify 全量全绿；文档终查零陈旧引用；收节提交上 validate [run 50462805165](https://github.com/yu-cn/ldc/actions/runs/50462805165) 与 dev-standard-guard [run 50462886100](https://github.com/yu-cn/ldc/actions/runs/50462886100) 绿。
- **与 v1.0.0 收节的一处差异**：v1.0.0 收节提交 8b810cb 只把 `## [Unreleased]` 改名为版本节，没有重立空 Unreleased（changelog-standard §2 要求重立；节头到下一条目 85ac5ea 才补回）。本批按规范收节。
