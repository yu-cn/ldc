# ldc exit——一次性配置的退出面（声明面全退、数据面不动）

WDC 1.0.0 收官批（ADR-0010）把退出面做齐后，两仓承诺面不对称——LDC 仍是「只装不删」设计。主人 2026-11-22 定夺五件提前进 1.0.0，其中头等即 LDC 补 `ldc exit`（同构语义、各自母语实现——双边最优化）。上游对照（microsoft/WindowsDeveloperConfig 有 uninstall 但 "previous settings are not restored"）与本仓差异同 WDC 侧论述，不赘。

## 决策

- **`ldc exit [--yes] [--keep-tools]`**，执行体 `scripts/exit-ldc.sh`。T2 完整退出（默认）：apt 核心域卸载（base-linux + cli-tools 清单逐包 dpkg 在装核销）→ gh apt 源清理 → uv/uvx/mise/starship 二进制卸载 → dotfiles 落点处置（`.bak` 本体=首次渲染前原文件还原、无则删——ADR-0015 同款）→ 状态删除（`~/.local/state/ldc/` 两账本、`~/.ldc` 指针、`~/.local/bin/ldc` 链接——链接最后删，本命令正经它调用）。T1（`--keep-tools`）：只删状态。
- **预演默认**：非 tty 且无 `--yes` 自动降级预演零变更（对齐 wdc exit 的 CI 友好设计）；有 tty 无 `--yes` 打印全计划后问 yes。
- **root 面交接哲学**（对齐 bootstrap）：容器/root 上下文直跑；免密 sudo 直跑；sudo 需密码则收集成单条交接命令打印（不打断、不静默）。
- **红线（对齐 WDC 共享资源/数据面原则）**：共享资源豁免不卸（libatomic1/fontconfig/curl/wget——公共库与通用工具，卸之伤及无关软件；NF 字体同 WDC 豁免）；语言数据面不动（mise/uv 的 runtime/venv/cache）；**Docker 引擎打印指引不代跑**（用户直接使用概率高，卷/镜像数据在 `/var/lib/docker`）；可选包组（desktop-apps/media-doc）指名装的自管不在退出面。
- fresh-container 加全环腿：bootstrap → verify → `exit --yes` → 状态断言 → 重装 bootstrap（装了→退→退了→装）。

## 取舍

拒绝的替代：**Docker 引擎代卸**（误伤面大——数据卷语义复杂，指路即可）；**可选包组一并卸**（指名装的属用户自管，越权）；**apt remove --autoremove**（连坐依赖树不可控，逐包显式与安装面镜像）；**交互式逐项确认**（预演+一次确认足够，对齐 wdc）。

**修订（2026-12-05，历史包袱核查收口）**：T2 退出面补齐三处与「声明面全退」原则不符的遗漏，不扩面——①lazygit 二进制入卸载清单（原漏列，与其余四件钉子二进制同列）；②gh 包随 apt 核心域卸载，官方源的源行与 keyring 一并清理（原只删 `.list` 不卸包，留下无源的孤儿包；undo 表「gh 包随上行走」自此成立）；③`~/.config/ldc/env.sh` 事实文件随状态删除（dotfiles 落点处置后无人再读；`--keep-tools` 不删——bashrc 落点仍在位、仍 source 它）。desktop-apps、Docker 引擎、NF 字体维持原裁定；fd/bat 兼容链接仍按 undo 表手动核对。

**修订二（2026-12-05，收尾）**：决策段把 desktop-apps 归入「可选包组（指名装的自管）」系归类有误——它是 ADR-0008 的**桌面应用域**：有桌面栈的机器 bootstrap 自动装、verify 自动断言，既非指名装、也非自管。**裁定：维持不在退出面**，理由由「自管越权」改述为与 Docker 引擎同类的「用户直接在用，指路不代跑」——浏览器 / 编辑器 / 输入法代卸的误伤面不亚于 Docker。落地：`exit` 落点处置段补一行指引（仅桌面栈机器打印，与安装面同读 `desktop_stack_present`），[undo 表](../undo-table.md) 补手工撤销一节（含两家厂商源两件）。与「声明面全退」的张力如实留痕：T2 在桌面机器上不等于声明面清零。

**修订三（2026-12-19）**：①修订一所涉 `~/.config/ldc/env.sh` 事实文件随 [ADR-0026](0026-retire-posture-reversed-mechanisms.md) 整体退役，退出面不再涉它；②CLI 输出与本仓规范不再使用「T1 / T2」代号（它来自 wdc 侧的档位编号，本仓无定义），改称「状态退出（`--keep-tools`）/ 完整退出（默认）」；③二进制卸载清单改由 `common.sh` 的 `user_tools` 表派生（另加 uv 资产附带的 uvx），不再手抄。

**修订四（2026-12-19）**：apt 面由「声明清单逐包核销」改为「只卸 root 阶段记账里的包」——dpkg 账本分不清谁装的，按清单卸会卸掉先于 LDC 在装的底座包（`git` / `ca-certificates` / `gnupg` …），与本 ADR 的共享资源红线相抵；决策、存量机影响与拒绝的替代见 [ADR-0028](0028-exit-apt-surface-by-install-ledger.md)。共享资源豁免清单随之作废；「声明面全退」在 apt 面上的准确表述是「LDC 装的才退」。
