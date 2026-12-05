# 参考资源吸收账本（ADR-0014）

记录每次对 microsoft/WindowsDeveloperConfig 的检查与借鉴吸收（对标参考 = wsl-comfort；
它是参考资源不是 LDC 的上游——LDC 独立自持，2026-11-07 主人定性，ADR-0014 补记）。
基线的机器可读版本在 [upstream-baseline.json](./upstream-baseline.json)，由
`scripts/check-upstream.sh -UpdateBaseline` 维护。

## 检查记录

| 日期 | 参考 HEAD | 结论 | 备注 |
|---|---|---|---|
| 2026-10-25 | fb564611cf | 建立基线 | wsl-comfort apt 清单真源（`COMFORT_APT_*` 数组 15 包）；深版调研（2026-10-19，一手核实）在 wdc 仓 `docs/research/`，本仓视角见 [research/windowsdeveloperconfig.md](research/windowsdeveloperconfig.md) |
| 2026-11-01 | fb564611cf | 无变化 | 补记：0.10.0 收口时实跑过一次（CHANGELOG 0.10.0 有载），当时漏入账；日期取 0.10.0 收节日，实跑在此之前 |
| 2026-12-05 | e4921dde07 | 无变化（15 包与基线一致） | 补检：账本长期未记致 `ldc status` 提醒持续触发；参考 HEAD 已前移、清单未变，基线无需固化 |

## 吸收记录

| 日期 | 吸收内容 | 参考来源 | 进入本仓库的位置 |
|---|---|---|---|
| 2026-10-25 | 运行锁思想（全局互斥防并发收敛） | 引擎 `Global\WindowsDevConfigSetup` | ADR-0013 / bootstrap.sh flock（对等实现；与 wdc 0ad0788 同源评估、各仓各面） |

（基线建立前的历史参考——Starship / 现代 CLI 工具等思路——经 wdc 调研间接完成，无独立账本可考，不补记。）
