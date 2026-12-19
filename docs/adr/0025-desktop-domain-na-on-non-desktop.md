# 非桌面机器的桌面域是不适用，不是待办

2026-12-19 主人批准全仓考古评估的简化建议。评估定位到 bootstrap 尾部最绕的一段：`exit 2` 一码三义。非桌面机器（WSL / headless / 容器）上 `desktop_stack_present` 为假，apply-desktop 退 2，bootstrap 把它记成「桌面域待办」——一条该机器永远无法完成的待办（「登录 GNOME 桌面会话后重跑」）。后果链：① bootstrap 常态 exit 2（本机 2026-12-06 日志实证：全部已就位仍 `[PENDING] 1 项待办`）；② `ldc sync` 全量路径在 verify 之前以 exit 2 退出，首次 sync 永远跑不到验收；③ 为消化这条待办，[ADR-0021](0021-convergence-ledger-fast-path.md) 造出「形态级终态」特判、WDC 造出 `{desktop}` 容忍分支、CI 冒烟造出 `LDC_SMOKE` 的桌面分支。原决策（[ADR-0005](0005-desktop-domain-on-demand.md)：无会话 SKIP 记为待办）针对的是「桌面机器在 SSH 上下文」——那是活待办；把同一条待办套到没有桌面栈的机器上是过度泛化。

## 决策

- 桌面域对非桌面机器是**形态级不适用**：`desktop_stack_present` 为假 → bootstrap 记 SKIP、不计待办（SKIP 行由 apply-desktop 照常印出）。
- 桌面栈机器无图形会话（SSH 上下文）仍是待办：exit 2 与 `[LDC_TODO=desktop]` 语义、字面量都不变，只是产生面收窄到真桌面机器。
- `LDC_SMOKE` 的桌面降级分支随之删除（身份降级保留——容器冒烟不填身份）。
- 非桌面机器全部就位时 bootstrap 退 0，`ldc sync` 全量路径得以走到 verify。

## 统筹（ADR-0007）

委托契约零变更。WDC `setup-ubuntu.sh` 的严格容忍分支条件是「exit 2 且待办恰为 {desktop}」；本决策后 WSL 上 LDC 退 0、零待办，直通成功，WDC 侧无需改码。该容忍分支自此成为不可达代码（无害），清理与叙事同步归 WDC 侧。fresh-container 的 `LDC_TODO=root-handoff` 断言不受影响（handoff 路径的待办是 root 交接）。

## 取舍

[ADR-0021](0021-convergence-ledger-fast-path.md) 曾以「动标记产生面、收益与风险不成比」拒绝本方案，当时算的是契约成本。本次评估的增量事实：① WDC 容忍分支对 exit 0 天然直通，无需改码（已核对其 `setup-ubuntu.sh` 与 `fresh-machine.yml`，后者无相关断言）；② 姿态反转（[ADR-0022](0022-oneshot-posture-manual-update-reconverge.md)）后 bootstrap 是被鼓励的手动重跑，每次都打印一条无法完成的待办，误导面扩大；③ 为消化这条待办而生的三层特判是全仓最费解的代码。

## 拒绝的替代

- **保持现状只改文案**：「登录桌面后重跑」在 WSL 上仍是假待办，sync 仍在 verify 前退出。
- **给 apply-desktop 加第三种退出码区分 N/A**：多一个码进 bootstrap 的 case；N/A 本就无需上抛，SKIP 行已由脚本印出。
- **细化 `desktop_stack_present` 把 WSL 排除得更准**：判定没有错，错在把「不适用」记成了「待办」，与判定粒度无关。
