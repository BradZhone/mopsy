<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy 的 Logo">

# Mopsy

**看清电脑为什么卡，安全地把内存要回来。**<br>
没人用的 dev server、孤儿 MCP 服务、AI agent 丢在后台的任务、跑飞的进程：看得见、说得清、清得掉。

**macOS** 菜单栏 App · **Linux** 托盘图标和面板窗口 · **Windows** 托盘图标和弹出面板 · 三个系统都有同一个 `mopsy` 命令，服务器上也能用

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#安装)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel-zh.png" width="440" alt="macOS 菜单栏里的 Mopsy 面板">

</div>

## 功能

- **一个免费工具，顶三个。** 以前要靠任务管理器、资源监视器加 `kill -9` 拼起来做的事，现在在菜单栏或托盘里点一下就行。而且这些工具都不认得 AI agent 和容器，Mopsy 认得。
- **告诉你为什么卡。** 它显示**换页速率**，也就是内存不够时真正让电脑卡住的东西，并指出是哪些正在跑的任务造成的。
- **认得你的 AI 工具。** 每个 Claude Code、Codex、Gemini CLI、Cursor 或 ZCode 会话占了多少内存、开着哪些 MCP 服务，一眼就能看到。闲着的 Ollama / LM Studio 模型一键卸载。残留进程能追溯到是哪个 agent 启动的。
- **清理没人用的东西。** 父进程已退出的 dev server、测试进程、MCP 服务和无头浏览器，还有 agent 丢在后台的任务、过时的 App 辅助进程，以及 Mac 上长时间运行的 `caffeinate`。
- **能暂停就不杀。** 一键冻结占资源的构建或索引任务，之后接着跑，进度不丢。
- **安全是默认的。** 先预演。每次发信号前都核对进程身份，留下能从中重新启动的清理记录，从不碰系统和其他用户的进程。
- **所有服务器一页看完。** 每台机器通过 SSH 添加一次，之后就能并排看所有机器，并对任意一台操作。不用开端口，也不用复制令牌。
- **和你的 agent 协作（MCP）。** `mopsy mcp` 让 Claude Code、Codex 或 Cursor 在跑大任务前先查内存够不够、登记自己在跑什么、请求清理。超出你允许范围的操作，会在 Mopsy 的面板里等你点「批准」；agent 永远不能替你确认。
- **接你自己模型的助手（可选）。** 接入任意 OpenAI 或 Anthropic 格式的 API（或本地的 Ollama / LM Studio），然后用 `mopsy ask` 或在 Mac 面板里问「为什么卡」。它的权限和 agent 一样受限，也不会以明文保存任何机密。
- **支持 10 种语言**，跟随系统语言。**为扩展而设计：** 所有功能都是插件，统一经过一个安全关卡。

## 各系统上有什么

| | macOS 13+ | Linux（x86_64、aarch64） | Windows（x64） |
| --- | --- | --- | --- |
| 面板 | 菜单栏 App | 托盘图标 + `mopsy-desktop` 窗口 | 托盘图标 + 弹出面板 |
| 残留进程、正在跑的任务、按内存排的 App、AI 会话、本地模型 | ✓ | ✓ | ✓ |
| 换页速率和「是什么在拖慢电脑」 | ✓ | ✓ | 内存负载（没有换页速率） |
| 容器（Docker、OrbStack、Colima） | ✓ | ✓ | 暂不支持 |
| 虚拟机和开发服务（Homebrew 服务、模拟器…） | ✓ | – | – |
| 开发缓存 | ✓ | ✓ | 仅限自带清理命令的 |
| 设置 | 设置窗口或 `mopsy config` | `mopsy config` | `mopsy config` |
| 内置助手 | 面板和 `mopsy ask` | `mopsy ask` | `mopsy ask` |
| 命令行、MCP 服务、通过 SSH 管理服务器、网页面板 | ✓ | ✓ | ✓ |

## 安装

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# 或者用安装脚本（会校验下载文件的 SHA-256）
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

安装完成后菜单栏 App 会立即启动，`mopsy` 会链接到 `~/.local/bin`。发布包用的是 ad-hoc 签名，没有经过公证。如果第一次打开被 macOS 拦下，到 系统设置 → 隐私与安全性 点**仍要打开**。

**Linux**

```bash
# 把 mopsy 命令装到 ~/.local/bin；加 --desktop 会一起装上 mopsy-desktop（面板窗口）、应用菜单项，
# 并让托盘在登录时启动。不加这个参数、在终端里运行时，脚本会问你。
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

在服务器上不用加 `--desktop`：`mopsy` 是一个不带任何桌面库的静态程序。`mopsy-desktop` 链接了 GTK 4，所以单独提供：`mopsy-desktop-<version>-linux-<arch>.tar.gz`，或者 `.deb`（`sudo apt install ./mopsy-desktop_<version>_amd64.deb` 会顺带装上 GTK 4）。缺 GTK 4 时，脚本会打印安装它的命令，但从不自己去装。

**Windows（x64）**

```powershell
# 在 PowerShell 里运行：下载最新版本，校验 SHA-256，替你装好（不需要管理员权限）
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

也可以从 [Releases](https://github.com/BradZhone/mopsy/releases/latest) 下载 `mopsy-<version>-windows-x86_64.zip`，解压后双击 `mopsy.exe`。两种方式都会把 Mopsy 装到 `%LOCALAPPDATA%\Programs\Mopsy`，加进 `PATH` 和开始菜单，并放进通知区域，现在就启动，以后每次登录也会启动。`mopsy remove --yes` 会把这些全部撤销。

**从源码安装：** 在 Mac 上（只需要 Swift 命令行工具，不需要 Xcode）运行 `git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`；在装了 Swift 6.1 的 Linux 上，运行 `swift build -c release --product mopsy`，再把 `.build/release/mopsy` 复制到 `PATH` 里的目录（面板窗口见 [CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)）。

## 试一试

```bash
mopsy sweep          # 预演：能清理什么，占了多少内存
mopsy sweep --yes    # 清理，然后打印一句总结
mopsy history        # 清理过什么、什么时候清理的
mopsy status         # 内存、交换区、换页和占用最多的程序
mopsy                # 在终端里：一个包含所有功能的小菜单
```

然后打开面板：点菜单栏里的 Mopsy（Mac），或者点托盘图标（Linux 和 Windows）。每个面板都会显示内存、交换区和换页以及诊断，等你批准或拒绝的 agent 请求，可以逐个或一次全部清理的残留进程，可以暂停、继续或结束的正在跑的任务，按内存排的 App，AI 会话和本地模型，容器，开发缓存，还有你的服务器。比「可撤销」风险高的操作都会先问你。

想先用虚构数据随便看看：`mopsy panel --demo`（任何系统，在浏览器里打开），Linux 上用 `mopsy-desktop --demo`，Windows 上用 `mopsy tray --demo`。

<img src="docs/images/mopsy-sweep-zh.gif" width="640" alt="mopsy sweep：先预演列出 4 个残留进程，然后清理它们（虚构的演示数据）">

## 在 Mac 上

Mopsy 住在菜单栏里。可以只显示内存，也可以加上交换区和 CPU，改成上下两行的紧凑样式，在 MacBook 的刘海旁边也放得下：

<img src="docs/images/menubar.png" width="320" alt="菜单栏图标的几种样式：只显示内存，或者分两行显示内存、交换区和 CPU">

面板里的齿轮按钮会打开设置：通用、清理规则、保护名单、提醒、插件、AI、服务器和清理记录。登录时自动启动在「通用」里。

- **看不到图标？** 菜单栏图标太多时，macOS 会把刘海旁边放不下的藏起来。再打开一次 Mopsy（用 Spotlight，或在访达里双击），它会在一个窗口里显示同样的面板，并告诉你怎么腾出位置。图标出现后，按住 ⌘ 把它拖到你想要的位置。
- 通知是可选的：不开通知，菜单栏上的 ⚠ 数字照样会提示有哪些需要处理。

## 在 Linux 上

`mopsy tray` 把 Mopsy 放进系统托盘。图标显示内存占用百分比，颜色跟着内存压力变（绿、橙、红）；鼠标停在上面能看到交换区和换页。左键点击会在图标旁边打开原生的面板窗口。窗口跟着系统的浅色或深色外观，点别处或按 Esc 就关闭，关闭后不占内存。右键打开菜单，日常操作在里面直接完成：批准或拒绝 agent 的请求、清理残留进程、暂停或继续正在跑的任务。没装 mopsy-desktop 时，左右键都打开菜单，完整面板在浏览器里打开。

```bash
mopsy tray                  # 托盘图标；再运行一次就打开完整面板
mopsy tray --install        # 把 Mopsy 加到应用菜单（--autostart：登录时启动托盘）
mopsy tray --stop           # 停止
mopsy config                # 所有设置：语言、agent 权限、助手等
```

它需要桌面支持 StatusNotifierItem 托盘：KDE Plasma、XFCE、Cinnamon、Budgie、LXQt、waybar，以及装了「AppIndicator and KStatusNotifierItem Support」扩展的 GNOME（Ubuntu 自带并默认开启）。没有托盘时，`mopsy tray` 会提示你，通知照常工作，托盘一出现图标就会显示。在 X11 上，面板窗口会紧挨着图标打开。Wayland 不允许程序自己决定窗口位置，由桌面来摆（GNOME 会放在屏幕中间），窗口也不一定能保持在最上层。设置 `MOPSY_DESKTOP=off` 就继续用菜单和网页面板。

设置存放在 `~/.local/share/mopsy`，清理记录在 `~/.local/state/mopsy`（或者在 `XDG_DATA_HOME` 和 `XDG_STATE_HOME` 下）。磁盘缓存会移到 freedesktop 回收站。

## 在 Windows 上

`mopsy tray` 会在通知区域放一个图标，显示内存占用百分比，颜色跟着内存压力变；鼠标停在上面能看到页面文件和换页。单击图标会弹出一个和 Windows 自带的音量、网络面板一样的弹出面板，分区和其他系统上的面板相同。能重新启动或可能丢数据的操作，执行前会在原地再问一次。右键图标是放着常用操作的菜单；agent 请求批准时，Mopsy 会弹出通知。它用 Direct2D 绘制，不用另外安装任何东西，弹出面板关着时会释放绘图资源。

```powershell
mopsy tray --install # 登录 Windows 时启动（--uninstall 取消，--stop 停止）
mopsy sweep          # 预演，和其他系统一样
mopsy mcp config     # 接入 Claude Code、Codex 或 Cursor
```

设置在 `%APPDATA%\Mopsy`，清理记录在 `%LOCALAPPDATA%\Mopsy\Logs`。残留进程能追溯到启动它的 agent；以管理员身份运行的进程除外，因为 Windows 不让 Mopsy 读取它们。其他差别见 [Windows](docs/ARCHITECTURE.md#windows)。

## 所有服务器放在一起管

每台机器添加一次，之后就能并排看所有机器，并直接对任意一台操作（图里是虚构的演示数据）：

<img src="docs/images/web-servers-zh.png" width="640" alt="Mopsy 面板的总览：这台电脑和三台服务器的内存、压力、残留进程和等待批准的请求">

```bash
mopsy remote add gpu-box me@10.0.0.8   # 也可以写 ~/.ssh/config 里的 Host 名
mopsy remote install gpu-box           # 那台机器上还没装 mopsy 时用（会先问你）
mopsy remote                           # 所有机器，一台一行
mopsy panel                            # 在浏览器里看同样的总览，也能在那里添加服务器
```

Mac 的 设置 → 服务器、Linux 的面板窗口和 Windows 的弹出面板显示的是同一份列表。Mopsy 用你的 SSH 配置和密钥，从不问密码。服务器那边在 SSH 会话里运行 `mopsy serve --stdio`：不监听任何端口，也没有令牌要复制。网页面板只在 127.0.0.1 上运行，每次启动换一个新令牌，其他程序和网页用不了它。

## 交给 AI agent

最省事的办法：把下面这段话复制给你的 AI agent（Claude Code、Codex、Cursor、Windsurf、Gemini CLI、ZCode），它会在需要时安装 Mopsy，并把 Mopsy 接到自己身上：

> 如果还没装 Mopsy (https://github.com/BradZhone/mopsy) 就安装它，运行安装命令前先问我：macOS 或 Linux 上用 `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`，Windows 上在 PowerShell 里用 `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`。然后运行 `mopsy mcp install --yes --only <你是哪个 agent>`（如果还找不到 `mopsy`，它在 `~/.local/bin/mopsy`，Windows 上是 `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe`），告诉我需要重启你，再检查 Mopsy 的 status 工具能不能用。

已经装好 Mopsy？Mac 上的 设置 → AI 里有同一句话，带着这份安装的路径，可以直接复制；`mopsy mcp prompt` 在任何系统上都能打印它。想自己动手的话，`mopsy mcp install` 会接入这台电脑上找到的所有 agent：agent 有自己的 `mcp add` 命令就用它，没有就先备份它的设置文件，再往里加一条配置。`mopsy mcp config` 会打印手动接入的步骤。

然后直接问 *「我的电脑为什么卡？」*，或者让它在跑大构建前先调用 `can_start`。agent 不经询问能做哪些事，在 Mac 上到 设置 → AI 里设，或者用 `mopsy config agent.autonomy 0|1|2`。不接 MCP，agent 也能用命令行；[llms.txt](llms.txt) 会告诉它们只做只读检查，清理任何东西前都要先问你。

**Mopsy 帮你协调 agent。** 每个 agent 会话（一个 Claude Code、Codex 或 ZCode 窗口）都靠它自己的进程认出来，所以 Mopsy 能和它说上话：

- **跑重活之前。** 对 Claude Code 和 Codex，`mopsy mcp install` 还会装上 Mopsy 的 hook（`--no-hooks` 不装；`mopsy hook remove` 移除）。内存快用完时，agent 要跑构建、测试、打包、容器或本地模型，Mopsy 会按你在 设置 → AI 里（或用 `mopsy config steward.mode`）选的方式处理。`remind` 放行，并提醒 agent 内存紧张。`hold` 是默认值，先拦下命令，并告诉 agent 原因。`free` 先腾出内存，但只做 agent 被允许做的事：暂停低优先级任务、卸载闲置模型。普通命令几毫秒就过去了。
- **有空间了，** 被拦下的 agent 会在下一次 hook 或调用 Mopsy 工具时收到通知。如果 Claude Code 启动时把 Mopsy 当作 channel（`--dangerously-load-development-channels server:mopsy`，channel 还在预览阶段），消息会立刻送到，agent 闲着也能收到。
- **你或助手的留言。** 可以给某个会话留言：在助手窗口的「Agent 协调」里，用 `mopsy steward tell N "…"`，或者直接让助手去说（「告诉 Codex 那个会话先别跑测试」）。`mopsy steward` 列出所有会话，以及 Mopsy 最近做了什么。

<img src="docs/images/coordination-zh.png" width="640" alt="助手窗口的「Agent 协调」：正在运行的 agent 会话，每个都有「留言…」按钮，下面是 Mopsy 最近的决定（虚构的演示数据）">

**内置助手**用的是你自己的模型，用起来就像聊天：它先看一眼这台机器，回答边生成边显示，建议的操作会变成按钮（或 `mopsy act` 命令），只有你按下才会执行，确认方式和面板里一样。对话会保留下来，追问时它记得上下文。在 Mac 上它有自己的窗口：在面板里提问，或者点旁边的聊天图标（图里是虚构的演示数据）：

<img src="docs/images/assistant-zh.png" width="640" alt="助手窗口：回答 Mac 为什么卡，并把建议的操作做成「暂停」「结束」「卸载」按钮">

在 Mac 上到 设置 → AI 里设置；在 Linux 和 Windows 上：

```bash
mopsy config assistant.format openai            # 或 anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # Key 在提示符下输入或用管道传入；永远不会写进 settings.json
mopsy config assistant.enabled on
mopsy ask                                       # 对话模式：/do N 执行一条建议，/new 重新开始
mopsy ask "why is it slow?"                     # 只问一个问题；-c 接着上一次对话，--steps 显示它调用了哪些工具
```

Key 由 Mopsy 自己保存在只有你能读的文件里，按这台电脑加密（拷到别的电脑上解不开），也从不弹窗要密码。每天的 token 用量有上限（`mopsy config assistant.daily-tokens 2m`，或 `unlimited`）。

## 安全

| | |
| --- | --- |
| **先预演** | `mopsy sweep` 只列出来。在你加上 `--yes` 或在面板里点「清理」之前，不会结束任何进程。 |
| **不会认错 pid** | 每个信号都以 `pid + 启动时间` 作为身份，发送前一刻再核对一次。被复用的 pid 永远不会被误杀。 |
| **整棵树一起抓** | 进程树会先冻结、重新扫描、请它退出，之后才强制结束。宽限期内 fork 出来的子进程也会被抓到。 |
| **在用就不碰** | 有打开的连接、CPU 活动、最近写过日志或刚启动不久，进程都不会被清理。 |
| **永远不碰** | tmux 和 screen 会话、系统运行的服务（launchd 任务、systemd 服务）、你开着的 App、你的保护规则，以及 root 或其他用户的进程。 |
| **自动化要你自己打开** | 规则默认是*询问*。*自动*规则先从影子模式开始，只处理最有把握的发现，并且有频率限制。 |
| **所有操作同一道关卡** | 面板、命令行和 AI agent 都经过同一个 `ActionBroker`。agent 不能替你确认。 |
| **清理记录** | 每次操作都记在只有你自己能读的 `journal.jsonl` 里（Mac 上在 `~/Library/Logs/Mopsy`）。残留进程可以从清理记录里重新启动。 |

一个进程是怎么一步步被判断的，见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged)。

## 命令行

```bash
mopsy resources --json            # 残留进程、正在跑的任务、App、容器，附带可做的操作和风险等级
mopsy act <resource-id> end --yes # 和面板一样的检查
mopsy plugins                     # 已安装的插件和它们声明的能力
mopsy docker                      # 容器：内存、CPU、闲置状态、x86 模拟
mopsy disk                        # Mopsy 能清理的开发缓存
mopsy config [KEY [VALUE]]        # 设置，例如 mopsy config language ja
mopsy update                      # 更新到最新版（Homebrew 安装的用 brew upgrade --cask mopsy）
mopsy --help                      # 其他所有命令
```

面板、命令行和 MCP 服务共用一个设置文件，在一处改了，其他地方也会跟着变。

**支持 10 种语言：** English、简体中文、繁體中文、日本語、한국어、Español、Français、Deutsch、Português 和 Русский。Mopsy 和它的安装脚本都跟随系统语言。在 Mac 上可以到 设置 → 通用 里切换，也可以用 `mopsy config language ja`，或者只对一次运行用 `mopsy --lang ja`。

## 后续计划

- **Windows**：支持 Docker Desktop（它走命名管道），以及把磁盘缓存清理到回收站。
- **签名并公证的 Mac 版本**：有了 Apple 开发者账号之后做，然后支持原地更新。

欢迎到 [Discussions](https://github.com/BradZhone/mopsy/discussions) 提想法、投票。每个版本改了什么、下一版在等什么，见 [CHANGELOG.md](CHANGELOG.md)。

## 参与贡献

最容易上手的是写插件：一个 JSON 包或任何语言写的小脚本就够了，不用重新编译。[docs/PLUGINS.md](docs/PLUGINS.md) 逐一介绍了三种写法，[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 讲各部分怎么配合。请先读 [CONTRIBUTING.md](CONTRIBUTING.md) 和[行为准则](CODE_OF_CONDUCT.md)。安全问题请按 [SECURITY.md](SECURITY.md) 里的方式私下报告。

## 支持

如果 Mopsy 帮你找到了电脑里藏着的东西，点个 ⭐ 能让更多人看到它。把你的 `mopsy sweep` 结果截图分享出去，帮助更大。

## 许可证

[MIT](LICENSE)。名称和 Logo 用来标识官方版本，见 [TRADEMARK.md](TRADEMARK.md)。
