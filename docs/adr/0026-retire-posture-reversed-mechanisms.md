# 姿态反转后的收尾：收敛账本快速路径、env.sh 事实文件、status 参考资源提醒退役

2026-12-19 主人批准全仓考古评估的简化建议。考古按「原问题是否仍在」逐项核查，三件机制的立论前提已被后续决策撤走，机制却因「零行为变更」条款原样留下：

- **收敛账本快速路径**（[ADR-0021](0021-convergence-ledger-fast-path.md)，11-07）：解决「sync 是日常命令、每次全量 417 秒」。11-21 [ADR-0022](0022-oneshot-posture-manual-update-reconverge.md) 把 sync 降为手动更新/回归入口（罕见操作），并为守「零行为变更」明言机制不动——省时的对象不复存在，却带来 bootstrap 尾部的形态级终态特判、一个状态文件、4 个函数与 8 处文档。
- **`env.sh` 事实文件**（[ADR-0015](0015-copy-render-not-symlink.md) 决策 5）：解决「bashrc 为 vp 硬编码 5 条候选安装路径，模板追不上安装器布局」。vp 于 10-31 退役（[ADR-0016](0016-vp-retire-mise-takeover.md)）后文件只剩 fzf 两行，而这两行自带存在性守卫——与 bashrc 模板对 bash_completion、lesspipe 的直接 `[ -f ] && .` 完全同款。间接层失去了被间接的东西，却拖着 verify 断言、exit 分支、GLOSSARY 词条，以及 validate 里一个反向强制该间接层的「事实外置契约自测」。
- **`ldc status` 的「参考资源检查」30 天提醒**（[ADR-0014](0014-upstream-tracking.md)）：立论是「wsl-comfort 是上游」。11-07 [ADR-0014 补记](0014-upstream-tracking.md) 已定性「参考资源非上游，LDC 不跟随其演进」。结果是终端用户的机器快照提醒仓库维护者去改一份仓库内文档，fork 用户无从行动；账本自记「提醒持续触发」才补检。

## 决策

1. **收敛账本与快速路径退役**：bootstrap 不再记账（`converged_ledger_*` 删除）；`ldc sync` 恒为 fetch → pull → bootstrap → verify 全量。`--full` 旗标保留为空操作（Deprecated，下个 MAJOR 移除）——1.0.0 起 SemVer 完整生效，不留静默报错的旧旗标。
2. **`env.sh` 退役**：fzf 键位与补全的两行存在性守卫 source 直接写进 bashrc 模板；install-user-tools 的 env.sh 阶段、verify 的 env.sh 断言、exit 的 env.sh 处置、validate 的事实外置契约自测、GLOSSARY 词条一并删除。
3. **status 的参考资源提醒退役**：人读行与 `--json` 的天数判定删除；`upstream_check` 键暂留恒 `null`（Deprecated，下个 MAJOR 移除——机器可读出口不静默变键）。`check-upstream.sh`、基线与账本文档保留（[ADR-0014 补记](0014-upstream-tracking.md)：机制保留），检查节奏归维护者自行安排。

## 存量机影响

- `~/.local/state/ldc/converged` 残留无害：无人再读，`ldc exit` 仍整目录清理。
- `~/.config/ldc/env.sh` 成孤儿文件：重渲染后的 bashrc 不再 source 它，可手删；重渲染前旧 bashrc 仍 source 它，行为不变。
- 下一次 `ldc sync` 必为全量（多一次幂等重跑）。

## 取舍

快速路径退役放弃了「无变更 sync 省一次 bootstrap」——一次性姿态下这次重跑本就是用户显式要求的回归动作，且全量路径顺带把 verify 带上（此前在非桌面机器上被 exit 2 挡在前面）。`env.sh` 退役放弃了「未来工具布局事实的落点」——为假想需求保留间接层正是 YAGNI；真有布局会漂的工具时，届时在其安装点写带守卫的 source 行即可。

## 拒绝的替代

- **把快速路径改成仓内判定**（pull 无新提交且 `verify --quick` 全绿则跳过 bootstrap）：判定本体就是一次 quick 断言，省下的只是 bootstrap 本身，换来一条「先断言、后决定是否收敛」的逆向流程。
- **`env.sh` 留作空壳等未来复用**：空壳加契约自测，成了只为存在而存在的层。
- **只删提醒、留 JSON 判定**：同一逻辑的另一半，无提醒则天数无读者。

## 统筹

[cli-parity](../cli-parity.md) 的 sync 行「快速路径两仓同构」须改并同步 WDC 拷贝（主作者位本仓）。WDC 侧的 converged.json 属其辖区实现，去留归 WDC 自决（[ADR-0007](0007-wdc-ldc-coordination.md) 对等原则），本仓不代为决定。cli-parity 的 JSON 键口径清单不含 `upstream_check`，无需联动。
