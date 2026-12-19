# 工单01：`ldc exit` 的卸载面——卸「LDC 实际装的」还是卸「声明清单」

Status: done

## 背景

2026-12-19 接手成本评估发现（本机预演实证）：`ldc exit` 的 apt 核心域卸载按声明清单逐包核销——`base-linux.pkg + cli-tools.pkg + gh` 里凡在装的都卸。但 dpkg 账本只知道「装了」，不知道「谁装的」：一台在用 LDC 之前就装着 `git` / `ca-certificates` / `gnupg` / `bash-completion` / `build-essential` 的机器，`ldc exit --yes` 会把它们一并卸掉。这与 ADR-0024 自己的红线「共享资源卸之伤及无关软件」相抵——豁免清单只列了 `libatomic1 fontconfig curl wget`，而按同一条理由 `ca-certificates` / `gnupg`（apt 的 HTTPS 与签名验证依赖）、`git`、`bash-completion` 都该在内。

README 的表述「apt + dpkg 账本——安装即记账、卸载面可机械核销（无注册表故无需 pre-install 快照）」只对全新机器成立。

本批评估建议把它作为行为风险单独开票，不与简化批混做——卸载是破坏性动作，口径要主人定。

## 内容（候选方案）

- [x] **方案 A——按层豁免**（未采纳）：`base-linux.pkg` 整体视作通用底座不卸（ADR-0003 对它的定义就是「每台开发机都需要」），退出面只卸 `cli-tools` + gh 与官方源。代价：「声明面全退」在 apt 面上不再字面成立。
- [x] **方案 B——记账**（采纳）：`pkg_install` 把自己**实际装上**的包（缺失件集合）记进机器本地状态，`ldc exit` 只卸记账里的包。代价：多一个状态文件；要定「记账之前就已收敛的存量机」怎么走。
- [x] 两案共同：README 与 undo 表的表述同步订正。（原拟「豁免清单与理由集中到 common.sh 一处」——采纳方案 B 后豁免清单整体作废，不再需要）

## 验收清单

- [x] 新机器：bootstrap 后 `ldc exit --yes` 的卸载结果与定夺口径一致——fresh-container 退出腿脚本原文在本地容器跑通，GitHub 全环腿锚点见实录
- [x] 预装了 `git` 等底座包的机器（本机形态）：预演的卸载清单不再出现底座包——它们列在「不代卸」提示行，指向 undo 表
- [x] ADR 落纸：[ADR-0028](../../../docs/adr/0028-exit-apt-surface-by-install-ledger.md)（新）+ ADR-0024 修订四；README / undo 表 / GLOSSARY「退出」词条同步（另新增「apt 记账」词条）
- [x] CHANGELOG 记账（行为变化，非 Breaking——只会卸得更少）

## Comments

- 2026-12-19 开票（接手成本评估落地批）：行为风险单独开票，不与简化批混做。
- 2026-12-19 定夺与落地（主人指示「都做了吧」，方案由实施会话择定）：选方案 B。理由：方案 A 只保护通用底座，cli-tools 里的 ripgrep / fzf / htop / shellcheck 恰是开发者最常自己预装的包，同一类误伤原样留下；记账才能做到「LDC 装的才卸」，且与 wdc exit 的「pre-install 快照优先还原」是同构语义。存量机口径：账本为空则 apt 面不代卸（与「全新机器本就无缺失件」同一表现），不做一次性回填——dpkg 分不清谁装的，回填只能猜。
- 落地形态：`pkg_install` 把本次实际装上的包追加进 `/var/lib/ldc/apt-installed`（root 写、全局可读，tmp + mv 原子落盘），gh 在其安装点入册；`apt_ledger_split` 按声明顺序把在装的包分成「在册 / 不在册」两拨，`ldc exit` 只卸在册的；账本随完整退出清掉，`--keep-tools` 保留。共享资源豁免清单作废。记账落在 `pkg_install` 内而不是由调用方读全局数组——数据流只有一处，也不需要跨文件的隐式变量。
- 实施中自查出两处缺陷（都没出仓）：
  1. 首版分流用 `case` 匹配未经归一的声明清单串（`core_pkgs` 的输出是换行分隔），只有紧随清单其后的 gh 碰巧命中——容器首跑 exit 只卸了 gh。修法：分流抽成 `apt_ledger_split`（先 `tr` 成空格填充串再判成员），并补进 validate 自测。
  2. fresh-container 退出腿的 gh 断言行在主体批次改写时被敲成 `}`（应为 `fi`）——YAML 解析、肉眼审阅都不报，把工作流步骤脚本原文交给 shell 执行才现形。
- 验证锚点（2026-12-19，本地 ubuntu:24.04 容器；fresh-container smoke 腿各步脚本自工作流 YAML 取出原文、按 CI 对容器任务的口径 `sh -e` 执行）：首装后账本 21 行、属主 root、权限 644，git / curl / ca-certificates（前置步骤装的）不在册；退出腿 rc=0——在册的 21 个包与 gh 全卸，三个先于 LDC 在装的包仍在装，账本与 `/var/lib/ldc` 清掉；重装后重新入册（git 仍不在册）；二遍零 CHANGED。存量机形态（删账本后预演）：带「不代卸」提示、零变更。另以伪账本的小容器单验两支：`--keep-tools --yes` 保留账本 / 工具 / gh 源，只清状态；完整退出清账本与目录、gh 源两件、二进制。
- 可迁移的教训：工作流 `run` 块的语法错误没有任何门禁拦得住——YAML 解析不查、validate 的受检面也不含 `.yml`。已升级为机械检查：validate 新增「工作流 run 脚本语法自测」（按缩进取块、默认 `sh -n`、`shell: bash` 的按 bash），本次的 `}` 笔误就是它的反向对照。
- GitHub 锚点（2026-12-19）：fresh-container [run 50460253407](https://github.com/yu-cn/ldc/actions/runs/50460253407)（workflow_dispatch，564b90f）五个 job 全绿——ubuntu-24.04 / debian-13 × amd64 / arm64 四条 smoke 腿 + handoff 腿。退出腿在四条腿上都只卸在册的包：amd64 的 Ubuntu 腿不代卸 git / curl / ca-certificates，arm64 的 Debian 腿还多一个镜像自带的 bash-completion——账本按「装之前在不在」分流，跨发行版行为一致。validate 在 564b90f（run 50460187348）与 eda9f20（run 50460491455）全绿。
