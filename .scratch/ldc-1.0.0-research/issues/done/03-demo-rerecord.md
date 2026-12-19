# 03 demo 重录——三段 `ldc` / `ldc plan` / `ldc exit` 预演

Status: ready-for-agent
Type: task

## 定夺

grilling R1 Q5c + R2 Q3：重录，三段对齐 WDC 终版叙事（快照 / plan / exit 预演），verify 段出镜让位——断言已有 CI badge 与 README 边界段背书，exit 上 demo 才是 1.0.0 完整退出承诺面的宣告。

## 内容

1. `docs/demo.cast` 重录：三段 `ldc`（快照）/ `ldc plan`（干跑预演）/ `ldc exit`（预演口径——非 tty 自动降级预演，零变更安全，录制环境天然落在预演档）
2. agg 转 `docs/demo.gif`（README 嵌播位 caption 同步三段口径）
3. 帧级自检：中文清晰、无腰斩、提示符与配色观感与现版一致（对齐 WDC f53fe1f 终版的验证纪律）

## 验收

- [x] demo.cast / demo.gif 落地，README caption 与三段实际内容一致
- [x] 预演段确认零变更（录制后 `bash scripts/verify-machine.sh --quick` 仍全绿）

## Comments

- 2026-11-22 开票（grilling 收口批）；同日实施收口（待 commit）。上一版 9124d93（2026-11-01，vp→mise 换轨后三段 `ldc`/`ldc plan`/`ldc verify --quick`）。
- 生成配方沿现版：真实命令输出脱敏生成（prompt 固定 `demo@ldc:~$`、真实 HOME 前缀→`/home/demo`（仓库不落本地真实路径）、仓库行归一全绿口径、组名脱敏）；逐字打字 50ms/字符，agg v1.9.0 转 GIF。
- 节奏修订一版：首版 exit 预演输出挤在末 0.3s 一闪而过（帧检抓出）——exit 段行流出降速 0.05s/行 + 片尾驻留 1.6s（GIF 循环前读屏时间）；终版 96 帧 / 7.21s / 1.4MB。
- 帧级自检（ffmpeg 抽帧 + 视觉判读）：status 段与 exit 驻留帧两检全过——中文清晰、长行自然换行无截断、提示符/排版正常；状态标签单色与现版观感一致（管线捕获无 ANSI，现版 cast 同款）。
- 录制环境实录：`ldc exit` 走非 tty 自动降级预演（ADR-0024 口径），exit 0 零变更；录后 verify --quick 全绿实证。
- 2026-12-05 重录（历史包袱核查收尾）：三段对齐清理后的真实输出——plan 阶段 4 标题去「/ 扩展」、两行 VSCode SKIP 留痕退役（跳过 9→7），exit 预演含 gh 官方源 / lazygit / env.sh 与订正后的「不碰」行；97 帧 / 7.23s / 1.4MB，尺寸 1079×784 不变。**参数实证：agg 全默认**——默认参数重转旧 cast，产物与旧 `demo.gif` 逐字节一致，配方里需要记的只有节奏模型。
- 节奏模型（下次重录直接照用）：回车后 0.27s 空行 → status / plan 行 12ms/行、exit 行 50ms/行 → 段尾 0.19s（exit 0.23s）→ 下一提示符首字符 +0.05s；片尾空事件 +1.6s，末帧由 agg 默认 `--last-frame-duration 3` 驻留。仓库行本次未归一——推送后真实判读即「与 origin/main 一致」（生成脚本断言之，不满足即报错而非静默改写）。帧检三帧（status / plan 中段 / 片尾）全过，录后 verify --quick 全绿。
- 2026-12-19 重录（接手成本评估落地后，含 exit 按记账卸载）：三段对齐落地后的真实输出——`ldc` 去参考资源检查行、root 阶段改「写入面逐项在位」；plan 的兼容链接与默认 shell 入镜、已就位项一律 OK（46 / 0 / 3）；exit 预演改按记账卸载、带「不代卸」行（本机是存量机形态）。97 帧 / 7.30s / 1.4MB，尺寸不变，agg v1.9.0 默认参数。**脱敏面新增默认 shell 行的用户名**（plan 补默认 shell 投影后多一处露出）。**生成方式脚本化**：不靠 asciinema 录制——按上面的节奏模型把真实输出排成 cast 事件（逐字打字 50ms、行间隔 12 / 50ms、段尾空行、片尾空事件 +1.6s）；仓库行断言为「与 origin/main 一致」，不满足即报错，所以要在推送后、工作区干净时录。帧检三帧（status / plan 中段 / 片尾）全过。agg 取自官方 release（v1.9.0 x86_64-unknown-linux-gnu），sha256 对照 GitHub API 给出的 digest。
