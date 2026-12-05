# 下载资产供应链钉：sha256 与版本同文件钉死

starship / lazygit / nerd-fonts 三个直接下载的资产原先只钉版本不钉内容——release 资产被替换时无从发现（版本号对了、内容可以不对）。解法：sha256 与版本钉在**同一个钉子文件**（单一来源不变），行格式 `sha256 [amd64|arm64] <64位hex>`（JetBrainsMono.zip 无分架构，用无 arch 行）；install-user-tools 下载后先校验再落盘，不符即拒绝安装并报「疑似供应链异常」。升级钉子的动作从「改一行」变为「版本行 + sha 行同次重算」，仍是单文件单次编辑。

边界：vp / uv / docker 走官方 curl|sh 安装器，资产不是直接下载，不在此钉（信任锚是安装器域名本身）；apt 包由发行版源签名兜底，不重复钉。WDC 统筹不受影响：vp-version 无 sha 行，同值约定不变。

拒绝的替代：独立 `configs/*-sha256` 文件（文件数翻倍，违背钉子单文件直觉）；GPG 签名验证（release 资产无统一签名基建，sha256 已覆盖「内容替换」威胁面）；钉子缺 sha 行时硬失败（升级流程允许版本先行、哈希随后补的中间态，INFO 提示补齐即可）。

**补记（2026-12-05 注；决策分别见于 [ADR-0017](0017-languages-surface-consolidation.md) / [ADR-0019](0019-docker-vendor-apt-repo.md) / [ADR-0020](0020-pin-freshness-patrol.md)）**：本文三处表述已随后续决策变动——①边界条款的 uv 自 v0.9.0 起改为 GitHub release 资产 + sha256 双钉（ADR-0017）；②Docker 自 v0.12.0 起收编厂商 apt 源、不再走 get.docker.com（ADR-0019）——「curl|sh 安装器」在 LDC 安装面已无实例（仅余 get.sh 引导入口本身）；③上段「钉子缺 sha 行时硬失败」原列为拒绝的替代，已由 ADR-0020 反转：validate 对 sha256 行必配硬把关，安装器的缺行 INFO 仅留作绕过 validate 直跑时的防御层。「vp-version 无 sha 行」随 vp 退役（ADR-0016）成为历史。
