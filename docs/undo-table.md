# undo 表——退出与手工撤销对照（LDC 版）

> `ldc exit`（[ADR-0024](../adr/0024-ldc-exit.md)）的手工对照正典：声明面各域的撤销动作逐项列出，不跑 exit 也能手工拆解。对齐 WDC docs/undo-table.md 同款做法。
>
> 与 WDC 侧的结构差异（2026-11-22 1.0.0 立项定性）：Windows 注册表值不可机械推导原值，故 WDC 另有 pre-install 快照作还原基准；LDC 三个写入面全部可推导或已留底——apt 面 undo 由 dpkg 账本机械核销（本表）、dotfiles 落点 `.bak` 即首次渲染前快照、daemon.json 受保护合并只写声明键——「不可推导原值」面不存在，无需快照等价物。

## apt 核心域（base-linux + cli-tools，configs/*.pkg 单一来源）

```bash
sudo apt-get remove -y --purge build-essential git ca-certificates gnupg unzip zip \
    jq bash-completion fzf fd-find ripgrep bat zoxide eza git-delta htop shellcheck btop direnv gh
sudo rm -f /etc/apt/sources.list.d/github-cli.list /etc/apt/keyrings/githubcli-archive-keyring.gpg   # gh 官方源两件
```

**共享资源豁免不卸**（ADR-0024 红线——卸之伤及无关软件）：`libatomic1`（node/mise 链接依赖）、`fontconfig`（字体子系统公共件）、`curl`/`wget`（通用网络工具）。fd/bat 的兼容链接（`/usr/local/bin/fd`、`bat`）随 `--purge` 后手动核对残留。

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
| VSCode settings/keybindings（desktop 形态） | 已随 ADR-0023 让位原生设置同步——账号态，不处置 |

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
- **状态**：`~/.local/state/ldc/`（渲染+收敛账本）、`~/.ldc` 指针、`~/.config/ldc/env.sh`（事实文件；`--keep-tools` 不删——bashrc 落点仍在位）——删
- **可选包组**（media-doc / etckeeper）：指名装属自管，不在退出面
- **NF 字体**（`~/.local/share/fonts/JetBrainsMono-NF`）：共享资源不卸（对齐 WDC 红线）
