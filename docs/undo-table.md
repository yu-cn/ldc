# undo 表——退出与手工撤销对照（LDC 版）

> `ldc exit`（[ADR-0024](../adr/0024-ldc-exit.md)）的手工对照正典：各写入面的撤销动作逐项列出，不跑 exit 也能手工拆解。对齐 WDC docs/undo-table.md 同款做法。
>
> 与 WDC 侧的结构差异（2026-11-22 1.0.0 立项定性；2026-12-19 随 [ADR-0028](../adr/0028-exit-apt-surface-by-install-ledger.md) 订正）：Windows 注册表值不可机械推导原值，故 WDC 另有 pre-install 快照作还原基准；LDC 的写入面可推导或已留底——apt 面「装之前在不在」由 root 阶段记账回答（`/var/lib/ldc/apt-installed`，WDC 快照同构语义的最小形态）、dotfiles 落点 `.bak` 即首次渲染前快照、daemon.json 受保护合并只写声明键——无需全量快照等价物。

## apt 面（通用核心清单 base-linux + cli-tools + gh）

`ldc exit` 只卸其中 root 阶段记账里的包（下称在册）；手工全清命令如下，含先于 LDC 在装的——每一包自行取舍：

```bash
sudo apt-get remove -y --purge build-essential git ca-certificates gnupg unzip zip \
    jq bash-completion fzf fd-find ripgrep bat zoxide eza git-delta htop shellcheck btop direnv gh
sudo rm -f /etc/apt/sources.list.d/github-cli.list /etc/apt/keyrings/githubcli-archive-keyring.gpg   # gh 官方源两件
sudo rm -f /var/lib/ldc/apt-installed                                                                     # apt 记账（ADR-0028）
```

**先于 LDC 在装的不代卸**（ADR-0028）：root 阶段只把实际装上的包记进账本，`ldc exit` 按账本卸——dpkg 分不清「谁装的」。记账之前的存量机账本为空，apt 面不代卸，要清用上面的手工命令。`libatomic1`（node/mise 链接依赖）、`fontconfig`（字体子系统公共件）、`curl`/`wget`（通用网络工具）是最典型的共享件，卸前想清楚。fd/bat 的兼容链接（`/usr/local/bin/fd`、`bat`）随 `--purge` 后手动核对残留。

## 二进制（user 级，~/.local/bin）

```bash
rm -f ~/.local/bin/uv ~/.local/bin/uvx ~/.local/bin/mise ~/.local/bin/starship ~/.local/bin/lazygit
```

**数据面不动**（红线）：`~/.local/share/mise`（语言 runtime）、uv cache、venv 一概保留。

## dotfiles 落点（ADR-0015 渲染拷贝）

| 落点 | 处置 |
|---|---|
| `~/.bashrc` / `~/.gitconfig` / `~/.config/starship.toml` | 有 `.bak`（首次渲染前原文件）还原之；无则删（LDC 创建） |
| `~/.local/bin/ldc` | 删（符号链接） |

## 桌面域 gsettings（desktop.gsettings 声明面）

逐键回 GNOME 默认（清单即 `configs/desktop.gsettings`）：

```bash
gsettings reset <schema> <key>    # 每声明行一条；无桌面会话跳过
```

输入源/rime 词库（`~/.config/ibus/rime`）属机器自留地，不碰。

## 桌面应用域（desktop-apps——`ldc exit` 不代卸，手工撤销）

桌面栈机器由 bootstrap 自动装（ADR-0008），是用户日常在用的浏览器 / 编辑器 / 输入法——与 Docker 引擎同列「指路不代跑」（ADR-0024 修订二），`exit` 不动。手工撤销（先按上节回 gsettings 的输入源声明，再卸 ibus-rime）：

```bash
sudo apt-get remove -y --purge code google-chrome-stable ibus-rime
sudo rm -f /etc/apt/sources.list.d/vscode.list /etc/apt/keyrings/microsoft.gpg \
           /etc/apt/sources.list.d/google-chrome.list /etc/apt/keyrings/google.gpg   # 两家厂商源（源行 + keyring）
```

VSCode / Chrome 的用户配置与 rime 词库（`~/.config/ibus/rime`）属机器自留地，不碰。

## Docker / 状态 / 不碰面

- **Docker 引擎**：不代跑（ADR-0024）——`sudo apt-get remove docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`（安装面同列五件）+ 官方源两件（`/etc/apt/sources.list.d/docker.list`、`/etc/apt/keyrings/docker.gpg`——本仓写入面，ADR-0019；在位才删）；卷/镜像保留于 `/var/lib/docker`
- **状态**：`~/.local/state/ldc/`（渲染账本）、`~/.ldc` 指针、`/var/lib/ldc/apt-installed`（apt 记账，root）——删。（ADR-0026 之前收敛过的存量机可能另有孤儿文件 `~/.config/ldc/env.sh` 与 `~/.local/state/ldc/converged`：已无人读写，随手删即可）
- **可选包组**（media-doc / etckeeper）：指名装属自管，不在退出面
- **NF 字体**（`~/.local/share/fonts/JetBrainsMono-NF`）：共享资源不卸（对齐 WDC 红线）
