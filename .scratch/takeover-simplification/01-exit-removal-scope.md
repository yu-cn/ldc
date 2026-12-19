# 工单01：`ldc exit` 的卸载面——卸「LDC 实际装的」还是卸「声明清单」

Status: ready

## 背景

2026-12-19 接手成本评估发现（本机预演实证）：`ldc exit` 的 apt 核心域卸载按声明清单逐包核销——`base-linux.pkg + cli-tools.pkg + gh` 里凡在装的都卸。但 dpkg 账本只知道「装了」，不知道「谁装的」：一台在用 LDC 之前就装着 `git` / `ca-certificates` / `gnupg` / `bash-completion` / `build-essential` 的机器，`ldc exit --yes` 会把它们一并卸掉。这与 ADR-0024 自己的红线「共享资源卸之伤及无关软件」相抵——豁免清单只列了 `libatomic1 fontconfig curl wget`，而按同一条理由 `ca-certificates` / `gnupg`（apt 的 HTTPS 与签名验证依赖）、`git`、`bash-completion` 都该在内。

README 的表述「apt + dpkg 账本——安装即记账、卸载面可机械核销（无注册表故无需 pre-install 快照）」只对全新机器成立。

本批评估建议把它作为行为风险单独开票，不与简化批混做——卸载是破坏性动作，口径要主人定。

## 内容（候选方案，待定夺后先写 ADR）

- [ ] **方案 A——按层豁免**（改动最小）：`base-linux.pkg` 整体视作通用底座不卸（ADR-0003 对它的定义就是「每台开发机都需要」），退出面只卸 `cli-tools` + gh 与官方源。`libatomic1` 的单独豁免被吸收。代价：「声明面全退」在 apt 面上不再字面成立，ADR-0024 的措辞要改。
- [ ] **方案 B——记账**（口径最准）：`pkg_install` 把自己**实际装上**的包（现成的 `absent` 数组）记进机器本地状态（root 可写、用户可读，如 `/var/lib/ldc/installed-apt`），`ldc exit` 只卸记账里的包。代价：需要处理「记账之前就已收敛的存量机」——它们的记账为空，退回方案 A 的口径还是退回现状，需要定；多一个状态文件。
- [ ] 两案共同：豁免清单与理由集中到 `common.sh` 一处（现在 `exit-ldc.sh` 的 `EXEMPT` 是手抄的第二份判断）；README 与 undo 表的表述同步订正。

## 验收清单

- [ ] 新机器：bootstrap 后 `ldc exit --yes` 的卸载结果与定夺口径一致，fresh-container 全环腿绿
- [ ] 预装了 `git` 等底座包的机器（本机形态）：预演清单不再出现底座包
- [ ] ADR 落纸（修订 ADR-0024 或新 ADR），README / undo 表 / GLOSSARY「退出」词条同步
- [ ] CHANGELOG 记账（行为变化，非 Breaking——只会卸得更少）
