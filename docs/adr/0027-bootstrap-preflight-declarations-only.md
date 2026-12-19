# bootstrap 预检只验声明——shellcheck 与机制自测归开发面

2026-12-19 主人批准全仓考古评估的简化建议。bootstrap 第 2 阶段「无副作用校验」从首日跑的就是整个 `validate.sh`：bash -n、shellcheck、清单格式，外加后来长进去的十余项机制自测（架构映射、版本匹配、迁移抽取、daemon 合并、渲染账本、落点映射、CLI 建议、parity 契约）。考古量化的后果：① 本机一次无操作收敛的 139 行日志里 64 行是 validate 输出；② 用户机器上 shellcheck 版本与开发机不同即可能挡住收敛——`2e6fd69` 实录（容器 apt 版 0.9.0 对 SC2120 判定分歧，冒烟三腿红）；③ 同类前例：validate 的 jq 硬依赖事故（`292ebc3`）。自测与 lint 守的是「开发者改坏了仓库」，不是「这台机器上的声明是否可读」。

## 决策

`validate.sh` 增 `--preflight` 模式：bash -n 加清单格式与钉子文件检查；shellcheck 与机制自测跳过，各印一行 SKIP 指路。bootstrap 第 2 阶段改跑 `validate.sh --preflight`。pre-commit 与 CI `validate.yml` 维持全量不变（开发面把关的双闸）。

## 取舍

用户机器上失去「shellcheck 在本机报警」这道冗余——但它本是开发面的事，代价是版本分歧即可阻断收敛。CI 冒烟仍每周以容器 apt 版 shellcheck 跑一遍全量 validate（bootstrap 首跑时 shellcheck 尚未装、跳过；幂等重跑腿时已装、全量）。

## 拒绝的替代

- **维持全量**：日志信噪比与版本耦合两宗实录代价不变。
- **validate 整体退出 bootstrap**：清单格式错误应在动机器之前暴露，预检的价值在「声明可读」这一段，不能一并丢。
- **自测搬进独立 test.sh、validate 只留 lint**：pre-commit 与 CI 的入口、以及「validate 即无副作用校验」的既有叙事都要跟着改，收益不及 `--preflight` 一个开关。
