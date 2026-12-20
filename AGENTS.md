# AGENTS.md — LDC 干活前读

LDC（Linux Developer Config，与 WDC 同构命名）把 Ubuntu/Debian 机器收敛到声明状态。默认姿态是一次性配置：bootstrap 跑一次即休眠，更新与回归皆显式手动；漂移是合法状态，不做日常纠察；完整退出走 `ldc exit`。

## 检查覆盖不到的判断

- 新决策先写 ADR 再动代码；ADR 要短、含取舍与「拒绝的替代」，只为真实事故或需求立规矩。
- Linux 侧模板与清单主作者位在 LDC，WDC 侧冻结待退役；改 Linux 侧 shell/git/提示符习惯只改 LDC，勿反向同步。契约字面量 `[LDC_TODO=tag]` 与 `LDC_USER` 变更须与 WDC `scripts/wsl/setup-ubuntu.sh` 同日双改。
- 改 bootstrap 各阶段脚本的入口契约（参数、退出码、独立可跑性）前先想 WDC 调用方。
- 跨仓同源拷贝（dev-standard / changelog-standard / cli-parity）改动须两仓同日同步；同一时刻一个仓库只归一个会话改动，跨仓按序推进。
- 不替用户做首次 commit：身份未填时提交会污染历史。
- 交付涉及提权/桌面/身份时如实报告待办，不要把 SKIP/PENDING 说成 OK。
- 不重写 apt/dpkg 已有的能力：LDC 在软件面只做声明、收敛、断言。

## 检查即规范

其余约定全部由 validate.sh 的文本面与机制自测、pre-commit 与 CI 断言承载：改代码前先看检查输出，别在散文里找答案。声明表见 `scripts/lib/common.sh`，钉子见 `configs/*-version`，命令表见 `ldc` 与 `docs/cli-parity.md`。
