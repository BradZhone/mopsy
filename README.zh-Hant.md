<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy 標誌">

# Mopsy

**看清 Mac 為什麼變慢，安全地把記憶體要回來。**<br>
殘留的開發伺服器、孤兒 MCP 伺服器、AI agent 的背景任務、失控的任務：看得見、說得清、清得掉。

**macOS** · **Linux**（命令列、網頁面板、系統匣圖示）· **Windows**（命令列、網頁面板、系統匣圖示）

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#快速開始)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="Mopsy 的選單列面板">

</div>

## 功能

- **一個免費工具抵三個。** 你原本要用「活動監視器」、iStat Menus 和 `kill -9` 拼湊起來的事，現在都在選單列裡。
  而且它們都不懂 AI agent 和容器，Mopsy 懂。
- **告訴你為什麼變慢。** 它顯示**換頁速率**，也就是記憶體不夠時真正讓 Mac 卡住的原因，並指出是哪些正在執行的任務造成的。
- **認得你的 AI 工具。** 每個 Claude Code、Codex、Gemini CLI、Cursor 或 ZCode 工作階段佔用多少記憶體、開了哪些
  MCP 伺服器，一目了然。閒置的 Ollama / LM Studio 模型一鍵卸載。殘留程序會追溯到啟動它的 agent。
- **清掉沒人在用的東西。** 父程序已結束的開發伺服器、測試執行器、MCP 伺服器和無頭瀏覽器，還有 AI agent 的背景任務、
  過時的 App 輔助程序和執行很久的 `caffeinate`。
- **暫停而不是殺掉。** 一鍵凍結吃資源的建置或索引任務，之後再繼續，進度不會遺失。
- **從設計上就安全。** 先預演。每次送出訊號前都會核對程序身分，保留可以從中重新啟動的記錄，
  也永遠不碰系統或其他使用者的程序。
- **能和你的 agent 對話（MCP）。** `mopsy mcp` 讓 Claude Code、Codex 或 Cursor 在大型工作前先查記憶體夠不夠、
  登記自己在執行什麼，也能請求清理。超出你允許範圍的操作會在選單列等你按「核准」；agent 永遠不能替你確認。
- **用你自己模型的助手（選用）。** 接上任何 OpenAI 或 Anthropic 格式的 API（或本機的 Ollama / LM Studio），
  就能在面板裡或用 `mopsy ask` 問「為什麼我的 Mac 這麼慢？」。它和 agent 遵守同樣的限制，也不會以明文保存任何機密。
- **為擴充而生。** 所有功能都是外掛，全部經過同一道安全關卡。

## 快速開始

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# 或使用安裝指令稿（會驗證下載檔的 SHA-256）
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux：同一個指令稿會把 mopsy 指令（x86_64 或 aarch64）安裝到 ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# 或從原始碼建置（只需要 Swift 命令列工具，不需要 Xcode）
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # 預演：哪些可以清理，佔了多少記憶體
mopsy sweep --yes    # 清理，然後印出一行摘要
mopsy history        # 清理了什麼、什麼時候清理的
```

安裝完成後選單列 App 會立即啟動。發行版本是 ad-hoc 簽署，沒有經過公證。如果 macOS 擋下第一次啟動，
請打開「系統設定」→「隱私權與安全性」，點**強制打開**。

**搭配 AI agent：** 把 Mopsy 接成 MCP 伺服器（`mopsy mcp config` 會印出確切的指令），例如

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

然後問它 *「為什麼我的 Mac 這麼慢？」*，或請它在大型建置前先呼叫 `can_start`。沒有 MCP 時，agent 仍然可以使用
命令列；[llms.txt](llms.txt) 會告訴它們保持唯讀，清理任何東西前都要先問你。

**在 Linux 上：** `mopsy tray` 會把 Mopsy 放進系統匣。圖示以百分比顯示記憶體使用量，並依壓力變色（綠、琥珀、紅）；
滑鼠移到上面可以看到 swap 和換頁。它的選單能直接完成日常工作：核准或拒絕 agent 的請求（可能遺失資料的操作會改為打開面板）、
清理殘留，以及暫停或繼續正在執行的任務。

```bash
mopsy tray                  # 系統匣圖示；再執行一次會打開完整面板
mopsy tray --install        # 把 Mopsy 加到應用程式選單（--autostart：登入時啟動系統匣）
mopsy tray --stop           # 停止
```

需要支援 StatusNotifierItem 系統匣的桌面：KDE Plasma、XFCE、Cinnamon、Budgie、LXQt、waybar，以及安裝了
「AppIndicator and KStatusNotifierItem Support」擴充功能的 GNOME（Ubuntu 預設開啟）。沒有的話，`mopsy tray`
會告訴你，通知照常運作，系統匣一出現就會顯示圖示。

**你的伺服器，集中在一處：** 每台機器加入一次，之後就能並排查看所有機器，並對其中任何一台進行操作
（示範資料為虛構）：

<img src="docs/images/web-servers.png" width="640" alt="Mopsy 面板的總覽：這台電腦和三台伺服器的記憶體、壓力、殘留和待處理請求">

```bash
mopsy remote add gpu-box me@10.0.0.8   # 也可以用 ~/.ssh/config 裡的 Host
mopsy remote install gpu-box           # 如果那台機器還沒裝 mopsy（會先詢問）
mopsy remote                           # 每台機器一行
mopsy panel                            # 在瀏覽器裡看同樣的總覽；也可以在那裡新增伺服器
```

Mopsy 使用你的 SSH 設定和金鑰，不會要求輸入密碼。在伺服器上，它在 SSH 工作階段裡執行 `mopsy serve --stdio`：
不監聽任何連接埠，也沒有需要複製的權杖。面板本身只在 127.0.0.1 上執行，每次啟動都會產生新的權杖，
因此其他程式和網頁都無法使用它。

**在 Windows（x64）上：** 從 [Releases](https://github.com/BradZhone/mopsy/releases/latest) 下載
`mopsy-<version>-windows-x86_64.zip`（並用旁邊的 `.sha256` 核對），解壓縮後把
`mopsy-<version>-windows-x86_64` 資料夾加到 `PATH`（`mopsy.exe` 需要旁邊的 DLL）。接著在 PowerShell 或 Windows 終端機裡：

```powershell
mopsy tray           # 把 Mopsy 放進通知區域
mopsy tray --install # 登入時啟動（--uninstall 取消；--stop 停止）
mopsy panel          # 在瀏覽器裡打開面板
mopsy sweep          # 預演，和 Mac 上一樣
mopsy mcp config     # 接上 Claude Code、Codex 或 Cursor
```

`mopsy tray` 會在通知區域放一個圖示，以百分比顯示記憶體使用量並依壓力變色；滑鼠移到上面可以看到分頁檔和換頁。
點一下會打開一個像 Windows 內建音量、網路面板那樣的彈出面板：記憶體、分頁檔和 CPU，什麼在拖慢這台電腦，
等你核准或拒絕的 agent 請求，可以逐一或全部結束的殘留，可以暫停或繼續的執行中任務，依記憶體排序的 App，
AI 工作階段和本機模型，開發快取，以及你的伺服器。任何可重新啟動或可能遺失資料的操作，執行前都會在原地再確認一次。
在圖示上按右鍵會出現常用操作的選單；agent 請求核准時，Mopsy 會顯示通知。它以 Direct2D 繪製，不需要安裝任何東西，
彈出面板關閉時會釋放繪圖資源。

設定存放在 `%APPDATA%\Mopsy`，記錄在 `%LOCALAPPDATA%\Mopsy\Logs`。殘留程序會像在 Mac 上一樣追溯到啟動它的 agent，
但以系統管理員身分執行的程序除外，因為 Windows 不允許 Mopsy 讀取；其他差異列在 [Windows](docs/ARCHITECTURE.md#windows)。

## 安全性

| | |
| --- | --- |
| **先預演** | `mopsy sweep` 只會列出。在你加上 `--yes` 或在面板裡點「清理」之前，不會結束任何東西。 |
| **不會認錯 PID** | 每個訊號都以 `pid + 啟動時間` 為身分，送出前一刻會再核對一次。被重複使用的 PID 永遠不會被誤殺。 |
| **整棵樹一起抓** | 程序樹會先凍結、重新掃描、請它結束（SIGTERM），之後才強制結束。寬限期內新產生的子程序也會被抓到。 |
| **使用中就不碰** | 有開啟的連線、CPU 活動、最近寫入的記錄或剛啟動的程序，都不會被清理。 |
| **永遠不碰** | tmux 和 screen 工作階段、launchd 服務、你開著的 App、你的保護規則，以及 root 或其他使用者的程序。 |
| **自動化需手動開啟** | 規則預設為*詢問*。*自動*規則先從影子模式開始，只對最有把握的發現動手，並且有頻率限制。 |
| **所有操作同一道關卡** | 面板、命令列和 AI agent 都經過同一個 `ActionBroker`。agent 不能替你確認。 |
| **記錄** | 每個操作都記錄在 `~/Library/Logs/Mopsy/journal.jsonl`（僅擁有者可讀）。殘留可以從清理記錄重新啟動。 |

## 功能詳解

**清理殘留**（示範資料為虛構）：

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep：預演列出四個殘留程序，然後清理它們">

**查看所有資源，並透過安全關卡操作：**

```bash
mopsy resources --json            # 殘留、執行中的任務、App、容器，附帶操作和風險等級
mopsy act <resource-id> end --yes # 和面板相同的檢查
mopsy plugins                     # 已安裝的外掛和它們宣告的能力
mopsy docker                      # 容器：記憶體、CPU、閒置狀態、x86 模擬
mopsy status                      # 記憶體、swap、換頁和佔用最多的程式
mopsy config                      # 從命令列修改設定，例如 mopsy config assistant.daily-tokens 2m
mopsy update                      # 更新到最新版本（Homebrew：brew upgrade --cask mopsy）
mopsy                             # 在終端機裡：上面這些功能的小選單
```

**在選單列裡：**
- 記憶體、swap、CPU 和換頁一目了然，附帶歷史。
- 「誰在佔記憶體」，依 App 分組，可以*結束*，也可以另外確認後*強制結束*。
- 拖慢 Mac 的執行中任務，可以*暫停*、*繼續*和*結束*。
- Docker / OrbStack 的 compose 專案，偵測是否閒置；停止一律手動。
- 磁碟上的開發快取（npm、pnpm、pip、Homebrew、Xcode、Gradle、過時的 `node_modules`…），用各工具自己的指令清理，
  或丟到垃圾桶。整顆磁碟的清理推薦使用 [Mole](https://github.com/tw93/Mole)。
- 開發服務與虛擬機：Homebrew 服務、模擬器、Android 模擬器、Gradle 常駐程式，以及 Colima、Podman、Lima、minikube、
  k3d、UTM、Tart 和 Parallels 裡的機器。
- 記憶體快用完或某個程序持續增長時通知你。

> 支援 10 種語言：English、简体中文、繁體中文、日本語、한국어、Español、Français、Deutsch、Português、Русский。Mopsy 會跟隨系統語言；
> 可以在「設定」→「一般」、用 `mopsy config language zh-Hant`，或每次執行時用 `mopsy --lang zh-Hant` 更改。

## 規劃

- **Windows**：Docker Desktop（它使用具名管道），以及把磁碟快取清理到資源回收筒。
- **簽署並公證的版本**：等有了 Apple Developer 帳號之後推出，接著支援就地更新。

歡迎到 [Discussions](https://github.com/BradZhone/mopsy/discussions) 提出想法和投票。

## 參與貢獻

外掛是最容易的切入點：一個 JSON 包或任何語言寫的小指令稿就夠了，不需要重新建置。
[docs/PLUGINS.md](docs/PLUGINS.md) 介紹了全部三種外掛，[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 說明各部分如何組合。
請閱讀 [CONTRIBUTING.md](CONTRIBUTING.md) 和[行為準則](CODE_OF_CONDUCT.md)。安全性問題請依照
[SECURITY.md](SECURITY.md) 的說明私下回報。

## 支持

如果 Mopsy 找到了你的 Mac 藏起來的東西，給個 ⭐ 能幫助更多人發現它。分享一張你的 `mopsy sweep` 結果截圖會更有幫助。

## 授權

[MIT](LICENSE)。名稱和標誌用於識別官方版本；請參閱 [TRADEMARK.md](TRADEMARK.md)。
