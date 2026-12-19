# AGENTS.md — 在本仓库干活的 agent 请先读

LDC（Linux Developer Config，与 WDC〔Windows Developer Config〕同构命名）：一条命令把 Ubuntu/Debian 机器收敛到声明状态（幂等、可重放、可迁移），思路与结构对齐 [WDC](https://github.com/yu-cn/wdc)。默认姿态是**一次性配置**（ADR-0022）：bootstrap 跑一次即休眠，更新与回归皆为显式手动行为——漂移是合法状态，不做日常纠察；完整退出走 `ldc exit`（ADR-0024）。

## 语言与风格

- 文档、脚本注释、脚本输出**全中文**（对齐 WDC 习惯）；bash 脚本 `#!/usr/bin/env bash` + `set -uo pipefail`
- 例外：`.githooks/pre-commit` 为有意的 POSIX `sh`（钩子在最小环境也要能跑），不套用 bash 条款
- 输出口径统一走 `scripts/lib/common.sh` 的 `phase` / `step`（与 bootstrap/verify 同一观感）
- 提交信息遵循 Conventional Commits 1.0.0，完整开发规范（分支提交 / 工单 / ADR / 关卡 / 发布 / 双仓统筹）见 [CONTRIBUTING.md](CONTRIBUTING.md)（对外）与 [docs/dev-standard.md](docs/dev-standard.md)（对内，双仓同源、主作者位 LDC）——本文只留红线级摘要：feat/fix 驱动版本号（v0.x 破坏性走 MINOR，1.0.0 起走 MAJOR）、已推送历史不回改（tag 锚定）、锚点走正文或 trailer 脚注
- ADR 风格：短、含取舍与「拒绝的替代」；新决策先写 ADR 再动代码

## 结构速览

- `configs/` 声明式层（清单与版本钉子；可选包组平铺其中——指名安装、不进断言，ADR-0010） · `scripts/` 编排层（阶段脚本 install-packages / install-user-tools / install-dotfiles / apply-desktop） · `dotfiles/` dotfiles 层（ADR-0002；落点渲染拷贝见 ADR-0015）
- **声明表在 `scripts/lib/common.sh`**：安装面（`install-*`）、断言面（verify）、预演面（plan）、退出面（exit）对同一份声明逐项镜像，共读五张表——`dotfiles_map`（落点映射）、`user_tools`（用户级钉子工具）、`core_pkgs`（通用核心清单）、`compat_links`（fd/bat 兼容链接）、`DOCKER_PKGS`。新增声明项只改表，不要在四个脚本里各抄一份；root 阶段完成度只有 `root_stage_report` 一个判定源（verify 与 `ldc status` / bootstrap 交接核销同读）；退出面的 apt 记账读写也在本文件（`apt_ledger_file` / `apt_ledger_add` / `apt_ledger_list` / `apt_ledger_split`，ADR-0028——`ldc exit` 只卸 root 阶段记账里的包，先于 LDC 在装的不代卸）
- `bootstrap.sh` 唯一入口（`scripts/get.sh` 远程一键引导，转发它）· `validate.sh` 无副作用校验（bootstrap 第 2 阶段只跑 `--preflight`：语法 + 清单格式；shellcheck 与机制自测归 pre-commit / CI，ADR-0027）· `ldc` CLI · `scripts/verify-machine.sh` 机器断言 · `scripts/plan-machine.sh` 干跑预演（只读）· `scripts/audit-machine.sh` 清单准入对账 · `scripts/triage-dotfiles-drift.sh` 落点漂移分流 · `scripts/check-upstream.sh` 参考资源对账 · `scripts/exit-ldc.sh` 退出执行体（`ldc exit`，ADR-0024；apt 面按记账卸载，ADR-0028）
- `CONTRIBUTING.md` 对外贡献指南 · `docs/dev-standard.md` 内部开发规范（双仓同源，主作者位 LDC，ADR-0012） · `docs/changelog-standard.md` CHANGELOG 格式规范（Keep a Changelog 2.0.0 中文化改造版，双仓同源，主作者位 LDC）

## 姊妹仓库 WDC 统筹（ADR-0007）

LDC 与 WDC 同主人关联项目，改动需跨仓库统筹：

- **Linux 侧模板主作者位在 LDC**：`dotfiles/linux/` 与 WDC 的 `dotfiles/wsl/` 是同源拷贝，WDC 侧已冻结待退役——改 Linux 侧 shell/git/提示符习惯只改 LDC，勿反向同步
- **钉子同值**：跨仓同值钉子同日双改、各自记账（机制保留；随 vp 退役当前无实例——ADR-0016）
- **WSL 委托契约**：WDC 的 WSL 阶段最终形态是调用 LDC（clone/pull → root 委托 install-packages.sh → user 委托 bootstrap.sh → 验收委托 verify --quick）；改动 bootstrap 各阶段脚本的入口契约（参数、退出码、独立可跑性）前先想 WDC 调用方；契约字面量 `[LDC_TODO=tag]` 待办标记与 `LDC_USER`（ADR-0007 补记）变更须与 WDC `scripts/wsl/setup-ubuntu.sh` 同日双改——WDC 侧按标记计数判定 exit 2 语义，散文文案不在契约内

## 红线（改动前自查）

1. **版本钉子单一来源**：mise/uv/lazygit/starship/nerd-fonts 的版本只存在 `configs/*-version`，升级只改这一个文件，脚本与断言都读它（starship/uv 的 rust triple 与 lazygit 的 x86_64、mise 的 x64 资产命名例外都在 install-user-tools 调用点注释）；五钉子的 sha256 行（`sha256 [amd64|arm64] <hex>`）与版本行同文件同次更新、重算自官方 release 资产（ADR-0011）
2. **`.bashrc.local` / `.gitconfig.local` 是机器自留地**：永不入仓库、永不覆写（已存在只提示）；nvm 属自留地，不卸载、不主动清理（bootstrap 收敛面是「只装不删」语义，无移除清单——WDC 的 remove-leftovers 不搬过来；删除面仅两处显式例外：用户显式调用的 `ldc exit` 退出 ADR-0024、vp 退役迁移豁免 ADR-0016）
3. **git 身份不入仓库**：模板经 `[include] path = ~/.gitidentity` 引用；占位文件的 name/email 必须保持注释态（这是「未填则拒提交」护栏生效的前提）
4. **dotfiles 落点是模板的渲染拷贝**（ADR-0015，2026-10-25 反转原「符号链接」条款）：机器与仓库只在 bootstrap 收敛时耦合——落点漂移=机器侧直改落点或模板未重渲染；verify 内容断言暴露、triage 分流（吸收=落点回写模板并显式暂存 / 还原=自模板重渲染）；覆盖落点前必备份 `.bak`（绝不静默丢弃机器侧内容）；改模板须重跑 bootstrap / ldc sync 才生效
5. **不替用户做首次 commit**：身份未填时提交会造出占位作者污染历史；交接命令见 README/AGENTS 惯例
6. **install-packages.sh 必须可独立 `sudo bash` 运行**（ADR-0004 交接命令依赖此性质）
7. **exit 码语义**：0 就绪 / 1 失败 / 2 有待办手工步骤——`ldc status` 与 CI 依赖此约定；不适用不是待办（非桌面机器的桌面域记 SKIP，ADR-0025）
8. **架构适配单点**（ADR-0006）：新增二进制下载一律经 `ldc_arch()` 取资产段（amd64/arm64），勿散落 `uname -m` 判断；CI 双发行版×双架构冒烟矩阵是承诺的验证面
9. **daemon.json 只做受保护合并**（ADR-0009）：jq 递归合并，声明叶键胜出、机器自有键保留，绝不整文件接管、绝不自动重启 docker
10. **可选包组不进断言面**（ADR-0010）：通用核心之外的清单（configs/ 下 base-linux/cli-tools/desktop-apps 以外的 .pkg）只经 install-packages.sh 显式指名安装，装没装由 dpkg 记账——不进 verify / root_stage_complete，不建激活文件、不做交互选择
11. **不重写包管理**：凡 apt/dpkg 已有的能力——依赖解析、安装账本、卸载、升级事务——LDC 一行不重写；LDC 在软件面只做声明（清单/钉子）、收敛（幂等重放）、断言（verify 对账）。（2026-10-25 定性，源自「LDC 是否在干包管理」的定位讨论——LDC 之于 apt 是 Ansible 之于 apt，不是 Nix 之于 apt）

## 修改后的自查

```bash
bash validate.sh                      # bash -n + shellcheck（如在）+ 清单格式 + 机制自测（开发面全量）
bash scripts/verify-machine.sh --quick # 本机断言（只读）
bash scripts/plan-machine.sh           # 干跑预演（只读）——改安装面后看投影是否符合预期：已收敛机器上必须零「将变更」
```

交付涉及提权/桌面/身份时，如实报告待办，不要把 SKIP/PENDING 说成 OK。

## 已知坑

1. **仓库缺席不再影响系统配置**（历史档案，2026-10-25 经 ADR-0015 根治）：v0.5 及以前落点是符号链接，仓库被删即 `~/.gitconfig` / `~/.bashrc` / `~/.config/starship.toml` 三条死链，git 一切命令 fatal。改渲染拷贝后仓库缺席只影响 `ldc` CLI 自身（自描述报错带恢复指引：重新 clone → `bash bootstrap.sh` 重渲染 → verify 验收）。

2. **Windows 侧经 `\\wsl.localhost` 的写操作会剥 Linux 执行位**（2026-11-14 实录：一轮跨侧会话后仓库 12 个 755 文件全变 644——含 `.githooks/pre-commit`，而 git 对不可执行钩子**静默跳过**，把关失守无任何报错；UNC 路径下调用的还是 Windows git，mode 语义与路径分隔符均不可靠）。修复配方（发行版内执行）：`git ls-files -s | awk '$1=="100755"{print $4}' | xargs chmod 755`。规避：LDC 侧 git 提交一律在发行版内跑（`wsl.exe -- bash -c 'cd ~/dev/ldc && git …'`）；agent 经 UNC 写过文件后必查 `git diff` 的 `old mode/new mode` 行——同一实录里单文件 chmod 修复曾漏扫全仓（首报仅 2 文件、实发 12 文件）。
