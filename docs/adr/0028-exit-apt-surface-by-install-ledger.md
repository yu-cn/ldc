# ldc exit 的 apt 面按记账卸载——LDC 装的才卸

## 背景

2026-12-19 接手成本评估落地时核实（[工单 takeover-simplification/01](../../.scratch/takeover-simplification/done/01-exit-removal-scope.md)）：[ADR-0024](0024-ldc-exit.md) 的完整退出按声明清单逐包核销 apt 面——通用核心清单与 gh 里凡在装的都卸。但 dpkg 账本只知道「装了」，不知道「谁装的」：一台在用 LDC 之前就装着 `git` / `ca-certificates` / `gnupg` / `bash-completion` / `build-essential` 的机器，`ldc exit --yes` 会把它们一并卸掉——卸 `ca-certificates` / `gnupg` 直接伤及 apt 自身的 HTTPS 与签名验证，与 ADR-0024 自己的红线「共享资源卸之伤及无关软件」相抵。豁免清单只列了四个包，而按同一条理由整份清单都该在内。README「无注册表故无需 pre-install 快照」的说法只对全新机器成立。

## 决策

1. **root 阶段记账**：`pkg_install` 把本次**实际装上**的包——缺失件集合，装之前不在位的那部分——追加进机器本地账本 `/var/lib/ldc/apt-installed`（root 写、全局可读，一行一个包名，tmp + mv 原子落盘）；gh 包在其安装点入册。装之前就在位的包不记：它们不是 LDC 装的。账本是「LDC 经 apt 装过什么」的如实记录——通用核心清单与 gh 的在册包由 `ldc exit` 代卸，可选包组与桌面应用域的在册包仍按原裁定不代卸（自管 / 指路）；Docker 包不经 `pkg_install`，不记（本就只打印指引）。
2. **`ldc exit` 只卸在册的包**：完整退出在 apt 面卸「账本里在册且当前在装」的包；声明清单里在装但不在册的包不代卸，预演与执行各打印一行提示并指向 [undo 表](../undo-table.md)。账本随完整退出清掉；`--keep-tools` 保留它——后续的完整退出还要靠它。
3. **存量机**（记账机制之前收敛的）：账本为空，apt 面不代卸——与「全新机器上本就无缺失件」是同一表现，打印同一行提示。不为存量机做一次性回填：dpkg 分不清谁装的，回填只能猜。
4. 共享资源豁免清单（`libatomic1 fontconfig curl wget`）随之作废：在册的才卸，先于 LDC 在装的自然不在册。

## 取舍

- 代价：多一个状态文件；「声明面全退」在 apt 面上改述为「LDC 装的才退」——全新机器上两者等价，存量机器上前者本就不成立。
- 记账失败（`/var/lib` 不可写之类）不挡安装：打印一行提示，退出时按存量机口径不代卸。

## 拒绝的替代

- **按层豁免**（通用底座整体不卸，只卸 cli-tools 与 gh）：改动最小，但 cli-tools 里的 ripgrep / fzf / htop / shellcheck 恰是开发者最常自己预装的包——同一类误伤原样留下，只是换了十二个包。
- **维持现状**：全新机器上准确，存量机器上会卸掉 apt 自身的依赖。
- **pre-install 全量快照**（WDC `wdc exit` 同款）：Windows 注册表值不可机械推导原值，才需要快照作还原基准（见 undo 表）；apt 面只需回答「装之前在不在」，缺失件集合就是答案。
- **`apt remove --autoremove`**：连坐依赖树不可控（ADR-0024 已拒）。

## 存量机影响与统筹

- 存量机的 `ldc exit` 预演多一行「声明清单里在装但不在册」提示，apt 面不再代卸——只会卸得更少，不是破坏性变更。
- WDC：`wdc exit` 的「pre-install 快照优先还原」是同构语义，两仓自此对齐；LDC 侧没有委托契约面变化。
