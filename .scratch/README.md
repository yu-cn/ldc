# .scratch — 工单与规格的过程档案

这里记录每一批工作的**过程**：立票时的背景与范围（spec）、实施中的勾选与实录（工单）、收口时的验证锚点。工单即档案，收口后移入各批的 `done/`，不删除。

- **这不是规范**。约束以 [AGENTS.md](../AGENTS.md)（agent 契约与红线）、[docs/adr/](../docs/adr/)（决策记录）与 [docs/dev-standard.md](../docs/dev-standard.md)（开发规范）为准；工单里的「现状」描述是写下当时的样子，可能与代码不符。
- **工单流本身**见 dev-standard §2；外部贡献者无需关心本目录（[CONTRIBUTING.md](../CONTRIBUTING.md)）。
- 带批次前缀的引用（如「dev-env 工单12」「wdc-borrow 工单02」）指向对应批次目录；「wdc 工单NN」「WDC 工单NN」指姊妹仓库 WDC 的工单。不带前缀的「工单NN」**没有统一的默认批次**——按主题所属的批次解读（`ldc` 里 status / 帮助 / 日志相关的编号属 `cli-ux-batch/`，安装面相关的属 `dev-env/`）；`docs/dev-standard.md` 与 `docs/cli-parity.md` 是双仓同源文档，其中不带仓库名的工单号指 WDC 自己的工单。拿不准时按编号在各批 `done/` 里检索标题。

## 批次索引（按时间）

| 目录 | 主题 | 状态 |
|---|---|---|
| `dev-env/` | 开发环境主体：脚手架、双架构、WDC 委托、桌面域、docker、可选包组、vp→mise 换轨、承接 WDC 三件、wsl.conf 回 WDC（工单 01–13） | 全部归档 |
| `git-free-quickstart/` | get.sh 远程一键引导 | 全部归档 |
| `upstream-borrow/` | 借鉴批：运行锁、参考资源对账、get.sh 钉版、CI 幂等重跑（工单 01–04） | 全部归档 |
| `copy-render/` | dotfiles 落点由符号链接改渲染拷贝（ADR-0015） | 全部归档 |
| `wdc-borrow/` | 借鉴批：备份轮转上限、收敛账本快速路径（工单 01–02；后者的机制已于 2026-12-19 退役，见 `takeover-simplification/`） | 全部归档 |
| `optimize-batch/` | 优化批：docker apt 源、钉子巡检、安装器收编、合批安装、CLI 体验（工单 01–05） | 全部归档 |
| `cli-ux-batch/` | CLI 体验：status --json、-h 详解、log 校验、sync BEL、Tab 补全、parity 契约（工单 01–06） | 全部归档 |
| `ldc-1.0.0-research/` | 1.0.0 立项与发布（issues 01–04） | 全部归档 |
| `takeover-simplification/` | 2026-12-19 接手成本评估落地：退役失去前提的机制、声明表化、缺陷订正、exit 卸载面按记账（spec + 工单 01）；随 v1.1.0 发布（2026-12-19） | 全部归档 |
