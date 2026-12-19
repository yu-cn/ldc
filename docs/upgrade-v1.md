# 存量机升级指引（LDC 版）

> 适用：已用旧版 LDC 收敛过的 Ubuntu/Debian 机器（WSL Ubuntu 走 WDC 委托路径或独立直用均可）。对齐 WDC docs/upgrade-v1.md。各版行为差异在「升级中自动发生什么」里按版本倒序排列。

## 一条命令

```bash
ldc sync
```

fetch → `pull --ff-only` → 全量 bootstrap → verify。sudo 需密码的机器照旧走 root 阶段交接（末尾打印单条命令）。幂等、落点 `.bak` 保护。bootstrap 须以普通用户运行——`sudo bash bootstrap.sh` 自 1.1.0 起直接拒绝。

## 升级中自动发生什么（无需干预）

### 1.1.0（2026-12-19）

| 变化 | 对存量机的效果 |
|---|---|
| 非桌面机器的桌面域不再记待办（[ADR-0025](adr/0025-desktop-domain-na-on-non-desktop.md)） | WSL / 服务器 / 容器上其余全部就位时，bootstrap 与 `ldc sync` 的退出码由 2 变 0，「登录 GNOME 桌面后重跑」那条永远做不完的待办行消失；桌面机器行为不变 |
| bootstrap 拒绝以 sudo 启动（[ADR-0004](adr/0004-root-user-two-phase-and-sudo-handoff.md) 补记） | `sudo bash bootstrap.sh` 直接 exit 1（此前会把工具与 dotfiles 装进 `/root`，真实用户分毫未动且无提示）；root 阶段照旧走交接命令 |
| `ldc sync` 恒全量，收敛账本与快速路径退役（[ADR-0026](adr/0026-retire-posture-reversed-mechanisms.md)） | sync 不再「已收敛则跳过」，每次都是完整的 bootstrap 回归；`--full` 仍可用但已是空操作（下个 MAJOR 移除）；`~/.local/state/ldc/converged` 残留无害 |
| `env.sh` 事实文件退役（[ADR-0026](adr/0026-retire-posture-reversed-mechanisms.md)） | fzf 两行写进 bashrc 模板，下次收敛重渲染 `~/.bashrc`；旧的 `~/.config/ldc/env.sh` 成孤儿，可手删 |
| root 阶段完成度逐项核（[ADR-0004](adr/0004-root-user-two-phase-and-sudo-handoff.md) 补记） | 预装了 gh / docker 但从未跑过 root 阶段的机器，`ldc status` 由「已核销」改为如实报未完成并给出交接命令——照命令补跑 root 阶段即可 |
| `ldc exit` 的 apt 面按记账卸载（[ADR-0028](adr/0028-exit-apt-surface-by-install-ledger.md)） | 升级上来的存量机账本为空：`ldc exit` 不卸 apt 包，预演多一行「声明清单里在装但不在册」并指向 [undo 表](undo-table.md)；只会卸得更少——不再碰 LDC 之前就在装的 git / ca-certificates / gnupg |
| 终端启动的 bootstrap 日志恒素净 | 判定行不再带色码落盘，`ldc status` 能抓到在终端里跑的收敛结果 |

落点重渲染沿用 `.bak` 保护：机器侧手改过的落点不会被静默覆盖。

### 1.0.0（2026-11-22）

| 变化 | 对存量机的效果 |
|---|---|
| VSCode 扩展全让位原生设置同步（[ADR-0023](adr/0023-vscode-handoff-native-sync.md)） | 扩展清单与安装动作已退役（收敛流程不再有扩展安装阶段）；已装扩展**原样保留**，转为账号同步自管 |
| 定位叙事（[ADR-0022](adr/0022-oneshot-posture-manual-update-reconverge.md)） | 零行为变更——`ldc sync` 改口「手动更新/回归入口」，漂移合法不纠察 |
| 新增 `ldc exit`（[ADR-0024](adr/0024-ldc-exit.md)） | 完整退出面就绪（声明面全退、数据面不动、默认预演） |

## 建议的手动事（升级前后皆可）

1. **登录 VSCode 开设置同步**——扩展/设置/键位随账号走（不开启也不坏：扩展冻结在当前版本）
2. WSL 内的机器顺带跑 `ldc audit` 看自装未声明面（对账口径，只报不裁）
3. 手删两个孤儿文件（可选，1.1.0 起无人读写）：`~/.config/ldc/env.sh`、`~/.local/state/ldc/converged`

## 可选：回退钉版

出问题可钉旧版重引导（get.sh 既有能力）：

```bash
curl -fsSL https://raw.githubusercontent.com/yu-cn/ldc/main/scripts/get.sh | bash -s -- v1.0.0
```

已装机器升级重跑同一命令带新 tag 即重钉。

## 新能力速览

- `ldc plan`——更新/回归前预演（漂移积累越久回归覆盖面越大，先看一眼）
- `ldc exit [--yes] [--keep-tools]`——完整退出（预演默认；apt 面只卸 root 阶段记账里的包——升级上来的存量机账本为空、apt 面不代卸，[ADR-0028](adr/0028-exit-apt-surface-by-install-ledger.md)；数据面不动红线见 [undo 表](undo-table.md)）
