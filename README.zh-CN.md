<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy logo">

# Mopsy

**看清 Mac 为什么卡，安全地把内存要回来。**<br>
没人用的 dev server、孤儿 MCP 服务、AI agent 丢在后台的任务、跑飞的进程：看得见、说得清、清得掉。

**macOS** · **Linux**（命令行、网页面板、托盘图标）· **Windows**（命令行、网页面板、托盘图标）

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#快速开始)

<img src="docs/images/panel-zh.png" width="440" alt="Mopsy 菜单栏面板">

</div>

## 功能

- **一个免费工具，顶「活动监视器 + iStat Menus + 手动 kill」**，而且认得 AI agent 和容器。
- **告诉你为什么卡**：显示真正让 Mac 卡住的「换页速率」，并指出是哪个正在跑的任务造成的。
- **认得你的 AI 工具**：列出每个 Claude Code、Codex、Gemini CLI、Cursor、ZCode 会话占的内存和开着的 MCP 服务；闲着的 Ollama / LM Studio 模型一键卸载；残留进程能追溯到是哪个 agent 留下的。
- **清理没人用的残留**：父进程已退出的 dev server、测试进程、MCP 服务、无头浏览器、Agent 后台任务、App 重启后留下的旧辅助进程、一直阻止休眠的 `caffeinate`。
- **顺手清开发缓存**：npm、pnpm、pip、Homebrew、Xcode、Gradle 和很久没动的 node_modules，用各工具自带的命令清理或移到废纸篓，永远手动确认。整机磁盘清理推荐 [Mole](https://github.com/tw93/Mole)。
- **能暂停就不杀**：一键冻结占资源的构建或索引任务，之后接着跑，进度不丢。
- **安全是默认的**：先预演；每次发信号前都核对进程身份；每次操作都有记录，能从记录里重新启动；从不碰系统和其他用户的进程。
- **和你的 agent 协作（MCP）**：`mopsy mcp` 让 Claude Code、Codex、Cursor 在跑大任务前先问内存够不够、登记自己在跑什么、请求清理。超出你允许范围的操作，会在菜单栏里等你点「批准」；agent 不能替你确认。
- **接你自己模型的助手（可选）**：接入任意 OpenAI 或 Anthropic 格式的 API（或本地 Ollama / LM Studio），在面板里或用 `mopsy ask` 问「为什么卡」。它的权限和 agent 一样受限，Key 存在钥匙串里。
- **插件化**：所有功能都是插件，统一经过一个安全关卡。

## 快速开始

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# 或者用安装脚本（会校验下载文件的 SHA-256）
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux：同一个脚本会把 mopsy 命令（x86_64 或 aarch64）装到 ~/.local/bin；
# 加 --desktop 会一起装上 mopsy-desktop，也就是点托盘图标打开的面板窗口（在终端里运行时会问你）
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop

# 或者从源码安装（只需要 Swift 命令行工具，不需要 Xcode）
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # 预演：列出能清理的残留进程和它们占的内存，不结束任何进程
mopsy sweep --yes    # 真的清理，最后打印一句总结
mopsy history        # 清理记录
```

安装后菜单栏 App 会自动启动，命令行会链接到 `~/.local/bin/mopsy` 和 `~/.local/bin/mopsy`。发布包用的是 ad-hoc 签名，没有经过 Apple 公证；如果第一次打开被拦下，到 系统设置 → 隐私与安全性 点「仍要打开」。

<img src="docs/images/mopsy-sweep-zh.gif" width="640" alt="mopsy sweep：先预演列出 4 个残留进程，确认后清理（演示数据）">

**交给 AI agent：** 把 Mopsy 接成 MCP 服务（`mopsy mcp config` 会打印具体命令），比如：

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

然后直接问「我的 Mac 为什么卡」，或者让它在跑大构建前先调用 `can_start`。不接 MCP 也能用命令行；[llms.txt](llms.txt) 会告诉 agent 只做只读检查，清理前要先问你。

**在 Linux 上：** `mopsy tray` 把 Mopsy 放进系统托盘。图标直接显示内存占用百分比，颜色跟着内存压力变（绿、橙、红）；鼠标停在上面能看到交换区和换页。日常操作在菜单里直接完成：批准或拒绝 agent 的请求（可能丢数据的会改为打开面板）、清理残留进程、暂停或继续正在跑的任务。

装了 **mopsy-desktop** 之后，左键点图标会在图标旁边打开原生的面板窗口，右键打开菜单。窗口里的内容和 Mac 面板一样：内存、交换区和换页以及诊断，agent 等你批准或拒绝的请求，残留进程（可以逐个清理，也可以全部清理），正在跑的任务（暂停、继续或结束），按内存排的 App，AI 会话和本地模型，容器，开发缓存，还有你的服务器（点开就能就地处理）。比「可撤销」风险高的操作会先在窗口里问你，批准可能丢数据的请求要再明确确认一次。窗口跟着系统的浅色或深色外观，点别处或按 Esc 就关闭，关闭后不占内存。没装 mopsy-desktop 时，点图标打开菜单，完整面板在浏览器里打开。

```bash
mopsy tray                  # 托盘图标；再运行一次就打开完整面板
mopsy tray --install        # 加到应用菜单（--autostart：登录时启动托盘）
mopsy tray --stop           # 停止
mopsy-desktop --demo        # 单独打开面板窗口，用演示数据
```

Linux 版分成两个包。`mopsy` 是一个不带任何桌面库的静态程序，服务器上也能用。`mopsy-desktop` 链接了 GTK 4，所以单独提供：`mopsy-desktop-<版本>-linux-<架构>.tar.gz`，或者 `.deb`（`sudo apt install ./mopsy-desktop_<版本>_amd64.deb` 会顺带装上 GTK 4）。安装脚本的 `--desktop` 会把它放在 `mopsy` 旁边，把 Mopsy 加到应用菜单，并让托盘在登录时启动。缺 GTK 4 时脚本会打印安装它的命令，但不会自己去装。设置 `MOPSY_DESKTOP=off` 就继续用菜单和网页面板。

它需要桌面支持 StatusNotifierItem 托盘：KDE Plasma、XFCE、Cinnamon、Budgie、LXQt、waybar，以及装了「AppIndicator and KStatusNotifierItem Support」扩展的 GNOME（Ubuntu 自带并默认开启）。没有托盘时 `mopsy tray` 会提示一次，通知照常工作，托盘一出现图标就会显示。在 X11 上面板窗口会紧挨着图标打开；Wayland 不允许程序自己决定窗口位置，由桌面来摆（GNOME 会放在屏幕中间），窗口也不一定能保持在最上层。

**所有服务器放在一起管：** 每台机器添加一次，之后就能并排看所有机器，并直接对任意一台操作（图里是演示数据）：

<img src="docs/images/web-servers-zh.png" width="640" alt="Mopsy 面板的总览：这台电脑和三台服务器的内存、压力、残留和等待批准的请求">

```bash
mopsy remote add gpu-box me@10.0.0.8   # 也可以写 ~/.ssh/config 里的 Host 名
mopsy remote install gpu-box           # 那台机器上还没装 mopsy 时帮你装（会先问你）
mopsy remote                           # 所有机器，一台一行
mopsy panel                            # 在浏览器里看同样的总览，也能在页面上添加服务器
```

Mopsy 用你平时的 SSH 配置和密钥登录，不会问密码。服务器那边在 SSH 会话里运行 `mopsy serve --stdio`，不监听任何端口，也没有令牌要复制。面板本身只在本机 127.0.0.1 上运行，每次启动换一个令牌，其他程序和网页用不了它。

**在 Windows（x64）上：** 从 [Releases](https://github.com/BradZhone/mopsy/releases/latest) 下载
`mopsy-<版本>-windows-x86_64.zip`（可以用旁边的 `.sha256` 校验），解压后把 `mopsy-<版本>-windows-x86_64` 文件夹加到
`PATH`（`mopsy.exe` 要和旁边的 DLL 放在一起），然后在 PowerShell 或 Windows Terminal 里运行：

```powershell
mopsy tray           # 把 Mopsy 放进通知区域
mopsy tray --install # 登录 Windows 时自动启动（--uninstall 取消，--stop 停止）
mopsy panel          # 在浏览器里打开面板
mopsy sweep          # 预演，和 Mac 上一样
mopsy mcp config     # 接入 Claude Code、Codex 或 Cursor
```

`mopsy tray` 会在通知区域放一个图标，上面显示内存占用的百分比，颜色跟着内存压力变；鼠标悬停能看到页面文件和换页。单击图标会弹出和
Windows 自带的音量、网络面板一样的小窗：内存、页面文件和 CPU，是什么让电脑变慢，agent 等你批准或拒绝的请求，可以逐个或一次全部结束的残留进程，
可以暂停或继续的任务，按内存排的 App，AI 会话和本地模型，开发缓存，还有你的服务器。能重新启动或可能丢数据的操作，会先在原地再问一次。
右键图标是放着常用操作的菜单；agent 请求批准时会弹出通知。它用 Direct2D 绘制，不用另外安装任何东西，小窗关着时不占绘图资源。

设置在 `%APPDATA%\Mopsy`，清理记录在 `%LOCALAPPDATA%\Mopsy\Logs`。残留进程能像在 Mac 上一样追溯到启动它的 agent；以管理员身份运行的进程 Windows 不让 Mopsy 读，所以除外。其他差别见 [Windows](docs/ARCHITECTURE.md#windows)。

**看不到菜单栏图标？** 在有刘海的 MacBook 上，菜单栏图标太多时 macOS 会把放不下的藏起来。这时打开 Mopsy（⌘ 空格搜索，或在访达里双击）会弹出一个独立窗口，里面有同样的面板和腾位置的办法。图标出现后按住 ⌘ 往右拖，它会记住位置。

第一次启动时，系统会问能否发通知。不允许也能正常用，菜单栏上的 ⚠ 数字照样会提示有几项可清理。要开机自启，到 设置 → 通用 → 登录时自动启动 打开，它会写一个 `~/Library/LaunchAgents/io.github.bradzhone.mopsy.plist`。

界面支持 10 种语言：English、简体中文、繁體中文、日本語、한국어、Español、Français、Deutsch、Português、Русский。默认跟随系统语言，可以在 设置 → 通用 里切换，也可以用 `mopsy config language ja`，或者只对一次运行用 `mopsy --lang ja`。

## 功能详解

1. **实时显示资源占用**：内存压力、swap 用量、CPU，以及按 App 汇总的内存。内存数字包含被压缩的部分，和活动监视器、`top` 显示的一致。某个进程内存持续上涨（默认 10 分钟内涨 500M）时会提醒，这通常是内存泄漏。
   - **“谁在占内存”可以操作。** 展开一个自己运行的程序，会看到“退出…”和“强制结束…”；退出先请求正常退出，不会自动升级为强杀。只有程序没有响应时，才会再次确认强制结束。每次操作都核对 PID + 启动时间，避免进程号复用导致误杀。
   - root 或其他用户的系统服务（例如 ToDesk）只显示占用量，不提供结束按钮；Mopsy 不申请管理员权限，也不会静默结束这类服务。
   - 内存快用完时（swap 用掉六成以上，或内存压力警告且 swap 超过 2G），面板顶部会出现提示框：说明离 macOS 弹出「强制退出应用程序」窗口还有多远，列出能做的事，包括占内存最多的程序（含 root 运行的系统服务，比如远程桌面的后台）和长时间没重启时的重启建议。
   - **卡的时候告诉你是谁在拖慢电脑。** 真正让 Mac 卡住的是"换页"：内存不够时系统每秒把几百 M 数据在内存和磁盘之间搬来搬去。面板头部显示每秒换页量，换页频繁时会列出「正在拖慢电脑的任务」：你自己正在跑的大任务（按脚本整组统计，标出 tmux 会话和项目目录），每个都可以「暂停」或「结束」。暂停用 SIGSTOP，进度不丢，点「继续」接着跑；退出 Mopsy 或它意外退出后重新启动时，会自动让暂停的任务继续，不会有任务被一直冻住。这些任务不是残留，永远不会被自动清理。
   - tmux、screen 等终端复用器下面的进程是你正在用的会话，永远不会被当成残留。
   - 它自己很轻：面板关着时平均约 0.7% 个 CPU 核（含每分钟一次的容器检查）、约 25M 内存。
2. **找出并清理没人要的残留进程**：父进程已退出的 dev server、MCP 服务、无头浏览器、`http.server`、测试进程，App 重启后留下的旧辅助进程，一直阻止休眠的 `caffeinate` 等。每条规则可以单独设成关、只列出、询问或自动。

菜单栏上可以只显示内存，也可以加上 swap 和 CPU。显示两项以上时改成上下两行的紧凑样式（M 内存、S swap、C CPU），三项全开约 80pt 宽，在有刘海的 MacBook 上也放得下：

<img src="docs/images/menubar.png" width="320" alt="菜单栏图标的几种样式">

### 容器（Docker / OrbStack）

装了 OrbStack、Docker Desktop 或 Colima 时，面板里会多一个「容器」区：

- 每个 compose / Supabase 项目一行：容器数、CPU、内存，以及有没有程序在用。「在用」是看本机有没有程序连着它映射出来的端口；默认 4 小时没有连接算闲置，标成橙色。
- 闲置只提示，不会自动停。点「停止」并确认后才停，容器和数据卷都保留，可以在「清理记录」里一键重新启动。
- 有容器在模拟运行 x86 镜像（在 Apple 芯片上要边翻译边执行，多花几倍 CPU）时单独标出来，持续占满 CPU 时发通知。
- 虚拟机本身在本机占多少内存、镜像和数据卷占多少磁盘，也会显示出来，但不提供删除。

命令行也能看：`mopsy docker`。直接连 Docker 的 socket，不会每次都启动 `docker` 命令。

## 怎么判断一个进程能不能清

1. **选候选**：当前用户自己的、父进程已经退出（被 launchd 收养）的进程。以下几类一律跳过：
   - 系统路径下的程序；
   - LaunchAgents 登记的服务（包括 `brew services`）；
   - 已注册的 App 主程序；
   - 保护名单里的程序，以及进程树里含有这些程序的整棵树。保护名单的正则既匹配命令行，也匹配工作目录，所以写 `Work/my-app` 就能保护整个项目。
2. **认类别**：看命令行和路径，判断它是哪一类残留。每一类有一个初始可信度。
3. **看还有没有人在用**：下面任何一条成立，结论就只能是"仅提示"。
   - 有外部连接连着它监听的端口；
   - 整棵进程树的 CPU 占用超过 2%；
   - 日志 15 分钟内还在更新；
   - 启动不到 10 分钟。

   下面这种情况会让可信度降一档：它正主动连着本机另一个程序，比如 playwright 连着 Electron 的调试端口。连数据库、OrbStack / Docker 不算。

   下面两种情况会让可信度升到最高一档：
   - 同一个目录里已经重新启动了一份同样的命令（父进程还活着），这个是之前留下的。这种旧副本的 CPU 占用不算"还在用"，比如两个 `--watch` 在抢着重新编译同一批文件；
   - Agent 放到后台的脚本监听着端口，但没有任何连接。

   启动它的 ZCode 会话还开着时，不再降档，而是等更久：要连续闲置 30 分钟（可调）才自动清理。ZCode 的会话进程一开就是好几天，几乎每个残留进程都带着它的标记，以前因此全部降成"建议清理"，自动清理一次都没触发过。
4. **出结论**：分三档，**可自动清理 / 建议清理 / 仅提示**。

App 重启后留下的旧后台（比如 ZCode 重启后的旧 `zcode-host`）只清理它自己的那一套：会话进程、MCP 服务、工具 shell。在旧会话里启动的 dev server、写日志文件的后台任务、监听端口的进程会被保留下来，旧后台清掉后再单独判断。

## 清理时会做什么

整棵进程树一起处理，按下面的顺序：

1. 核对进程号和启动时间，对不上就拒绝。这样不会误杀一个碰巧复用了同一进程号的新进程。
2. 冻结整棵树（SIGSTOP），补扫一遍，把冻结期间新出现的子进程也冻上。
3. 发 SIGTERM，再发 SIGCONT 让它恢复运行，等最多 5 秒。
4. 把还活着的再冻结一次、再补扫一遍。这一步是为了抓住不理 TERM、在宽限期里还在 fork 的进程。
5. 再核对一次身份，对剩下的发 SIGKILL。
6. 写一行清理记录到 `~/Library/Logs/Mopsy/journal.jsonl`。文件只有你自己能读。

清理记录里可以对清掉的命令点"重新启动"，按原来的命令行和目录再跑一次。这只是尽力而为，因为原来的环境变量没有保存。

## 自动清理的安全措施

- **默认不自动清理。** 所有可清理的规则默认是"询问"，你点了才动手。
- **影子模式默认开启。** 规则设成"自动"后，开始只记录"本来会清掉什么"，不真的动手。确认一段时间没有误判，再关掉影子模式。
- **只处理最有把握的一档。** 自动清理只针对"可自动清理"这一档，并且同一个进程要连续两次扫描都被判为可清理才会动手；由还开着的 Agent 会话启动的，要连续闲置 30 分钟。这期间只要有连接、日志更新或 CPU 忙，就重新计时。
- **看得见它在等什么。** 规则设成"自动"时，面板上每一项下面会写明：约多久后自动清理、为什么没清（暂停、到了每小时上限、影子模式），或者为什么还要你确认。等着自动清理的项不发通知，也不计入菜单栏的 ⚠ 数字。
- **限速。** 每条规则每小时最多自动清理 3 次，所有规则合计最多 10 次。
- **宽限期和暂停。** 启动后 10 分钟内、睡眠唤醒后 5 分钟内不会自动清理。面板上可以随时暂停 1 小时。
- **正常退出和强制结束分开。** “谁在占内存”里的“退出…”只发正常退出请求，最多等待 4 秒；仍有进程存活时，才弹出“强制结束”确认。强制结束会丢失未保存的数据。
- **不操作其他用户。** root、WindowServer、ToDesk 等服务只展示，普通用户没有结束入口；需要结束它们请使用系统管理员授权的工具。

## 命令行

```bash
mopsy sweep [--yes] [--json] # 预演 / 清理残留进程，最后打印一句总结
mopsy history [条数]          # 清理记录
mopsy status                 # 内存、swap、换页和占内存最多的程序
mopsy config                 # 在命令行里改设置，比如 mopsy config assistant.daily-tokens 2m
mopsy disk                   # 能清理的开发缓存（npm、pip、Homebrew、Xcode、很久没动的 node_modules 等）
mopsy update                 # 更新到最新版（Homebrew 安装的用 brew upgrade --cask mopsy）
mopsy remove --yes           # 卸载 App 和命令行（保留设置和清理记录）
mopsy                        # 在终端里直接运行：一个小菜单
mopsy --version              # 版本
mopsy                  # 只读：按三档列出发现，用和 App 同一份设置
mopsy --plan           # 同时打印每项的身份和处理步骤
mopsy --json           # 给脚本或 agent 用
mopsy --defaults       # 忽略设置文件
mopsy id PID           # 打印进程身份（pid + 启动时间）
mopsy reap PID 启动时间  # 安全结束一棵进程树
mopsy plugins          # 列出插件、它们声明的权限和是否启用
mopsy resources --json # 所有插件报告的资源和可做的操作
mopsy act 资源id 操作 --yes   # 经过和 App 同一个安全关卡执行；不加 --yes 只提示需要确认
```

设置文件在 `~/Library/Application Support/Mopsy/settings.json`，App 和命令行共用。可以直接编辑，然后在 设置 → 通用 里点"重新读取设置文件"。

## 开发

```bash
swift build                    # 编译
swift test                     # 单元测试（当前版本数量见 CI/输出；包含真实进程树和信号安全测试）
./scripts/regression.sh        # 端到端：造一批测试孤儿进程，检查判断和清理结果，最后全部清掉
./scripts/build-app.sh         # 打包 dist/Mopsy.app
dist/Mopsy.app/Contents/MacOS/MopsyApp --snapshot /tmp/shots [dark]   # 把面板和设置页渲染成 PNG（只读）
```

| 位置 | 内容 |
|---|---|
| `Sources/MopsyCore` | 核心逻辑，App 和命令行共用：进程快照（`ProcTable`）、TCP 连接（`Sockets`）、系统指标（`System`）、launchd 服务（`Launchd`）、规则（`Rules`）、扫描和判断（`Scanner`）、自动清理策略（`Policy`）、安全结束进程树（`Reaper`）、设置（`Settings`）、清理记录和重新启动（`Journal`）、显示用的文字（`Present`）、内存快用完的判断和其他用户的大进程（`MemoryRisk`）、正在跑的大任务和暂停/继续（`HeavyJobs`） |
| `Sources/MopsyKit` | 插件 API：资源（`Resource`）、操作和风险分级（`ActionDescriptor`、`RiskTier`）、权限（`Capability`）、插件注册表（`PluginRegistry`）、统一执行操作的安全关卡（`ActionBroker`） |
| `Sources/MopsyPlugins` | 内置插件：残留进程（`leftovers`）、正在跑的任务（`jobs`）、谁在占内存（`apps`）、AI agent 会话（`ai-agents`）、本地模型（`local-models`）、容器（`containers`）、虚拟机（`vms`）、开发服务（`dev-services`）、开发缓存（`disk`），以及 JSON 规则包和外部插件 |
| `Sources/MopsyMCP` | `mopsy mcp`：给 agent 用的 MCP 服务 |
| `Sources/MopsySteward` | 可选的内置助手：OpenAI / Anthropic 两种接口格式、工具循环、记忆、每日预算、脱敏 |
| `Sources/MopsyApp` | 菜单栏 App：`AppModel`（定时器、扫描、清理），`AppDelegate`（菜单栏图标和弹出面板），`PanelView`，`SettingsView`，`Notifier`，`LoginItem` |
| `Sources/mopsy` | 命令行 |
| `Tests/MopsyTests` | 单元测试，用伪造的进程表测试规则；`ReaperTests` 会起真实的子进程来测 |
| `scripts/` | 打包、安装、端到端回归、生成图标和宣传图 |
| `docs/` | 架构、插件开发、截图，`docs/releases/` 是每个版本的发布说明 |

## 后续计划

- **Windows**：支持 Docker Desktop（它走命名管道）、把磁盘缓存清理到回收站。
- **签名和公证**：有了 Apple 开发者账号之后做，再加上原地自动更新。

欢迎到 [Discussions](https://github.com/BradZhone/mopsy/discussions) 提想法、投票。

## 参与贡献

最容易上手的是写插件：一个 JSON 文件或任何语言写的小脚本就够了，不用重新编译。[docs/PLUGINS.md](docs/PLUGINS.md) 介绍了三种写法，[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 讲各部分怎么配合。请先看 [CONTRIBUTING.md](CONTRIBUTING.md) 和 [行为准则](CODE_OF_CONDUCT.md)。安全问题请按 [SECURITY.md](SECURITY.md) 私下报告。版本变化见 [CHANGELOG.md](CHANGELOG.md)。

## 支持

如果 Mopsy 帮你找到了 Mac 里藏着的东西，点个 ⭐ 能让更多人看到它。把你的 `mopsy sweep` 结果截图分享出去，帮助更大。

## 许可证

[MIT](LICENSE)。名称和 Logo 用来标识官方版本，见 [TRADEMARK.md](TRADEMARK.md)。
