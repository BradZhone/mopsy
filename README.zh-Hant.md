<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy 標誌">

# Mopsy

**看清電腦為什麼變慢，安全地把記憶體要回來。**<br>
殘留的開發伺服器、孤兒 MCP 伺服器、AI agent 的背景任務、失控的任務：看得見、說得清、清得掉。

**macOS** 選單列 App · **Linux** 系統匣圖示和面板視窗 · **Windows** 系統匣圖示和彈出面板 · 三個系統都有同一個 `mopsy` 指令，
伺服器上也能用

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#安裝)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="macOS 選單列裡的 Mopsy 面板">

</div>

## 功能

- **一個免費工具抵三個。** 你原本要用工作管理員、資源監視器和 `kill -9` 拼湊起來的事，現在在選單列或系統匣裡點一下就好。
  而且它們都不懂 AI agent 和容器，Mopsy 懂。
- **告訴你為什麼變慢。** 它顯示**換頁速率**，也就是記憶體不夠時真正讓電腦卡住的原因，並指出是哪些正在執行的任務造成的。
- **認得你的 AI 工具。** 每個 Claude Code、Codex、Gemini CLI、Cursor 或 ZCode 工作階段佔用多少記憶體、開了哪些
  MCP 伺服器，一目了然。閒置的 Ollama / LM Studio 模型一鍵卸載。殘留程序會追溯到啟動它的 agent。
- **清掉沒人在用的東西。** 父程序已結束的開發伺服器、測試執行器、MCP 伺服器和無頭瀏覽器，還有 AI agent 的背景任務、
  過時的 App 輔助程序，以及 Mac 上執行很久的 `caffeinate`。
- **暫停而不是殺掉。** 一鍵凍結吃資源的建置或索引任務，之後再繼續，進度不會遺失。
- **從設計上就安全。** 先預演。每次送出訊號前都會核對程序身分，保留可以從中重新啟動的記錄，
  也永遠不碰系統或其他使用者的程序。
- **所有伺服器集中在一頁。** 每台機器透過 SSH 加入一次，之後就能並排查看所有機器，並對其中任何一台進行操作。
  不用開連接埠，也不用複製權杖。
- **能和你的 agent 對話（MCP）。** `mopsy mcp` 讓 Claude Code、Codex 或 Cursor 在大型工作前先查記憶體夠不夠、
  登記自己在執行什麼，也能請求清理。超出你允許範圍的操作會在 Mopsy 的面板裡等你按「核准」；agent 永遠不能替你確認。
- **用你自己模型的助手（選用）。** 接上任何 OpenAI 或 Anthropic 格式的 API（或本機的 Ollama / LM Studio），
  就能用 `mopsy ask` 或在 Mac 面板裡問「為什麼這麼慢？」。它和 agent 遵守同樣的限制，也不會以明文保存任何機密。
- **支援 10 種語言**，跟隨系統語言。**為擴充而生：** 所有功能都是外掛，全部經過同一道安全關卡。

## 各系統上有什麼

| | macOS 13+ | Linux（x86_64、aarch64） | Windows（x64） |
| --- | --- | --- | --- |
| 面板 | 選單列 App | 系統匣圖示 + `mopsy-desktop` 視窗 | 系統匣圖示 + 彈出面板 |
| 殘留程序、執行中的任務、依記憶體排序的 App、AI 工作階段、本機模型 | ✓ | ✓ | ✓ |
| 換頁速率和「什麼在拖慢電腦」 | ✓ | ✓ | 記憶體負載（沒有換頁速率） |
| 容器（Docker、OrbStack、Colima） | ✓ | ✓ | 尚未支援 |
| 虛擬機和開發服務（Homebrew 服務、模擬器…） | ✓ | – | – |
| 開發快取 | ✓ | ✓ | 僅限有自己清理指令的 |
| 設定 | 設定視窗或 `mopsy config` | `mopsy config` | `mopsy config` |
| 內建助手 | 面板和 `mopsy ask` | `mopsy ask` | `mopsy ask` |
| 命令列、MCP 伺服器、透過 SSH 管理伺服器、網頁面板 | ✓ | ✓ | ✓ |

## 安裝

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# 或使用安裝指令稿（會驗證下載檔的 SHA-256）
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

安裝完成後選單列 App 會立即啟動，`mopsy` 會連結到 `~/.local/bin`。發行版本是 ad-hoc 簽署，沒有經過公證。
如果 macOS 擋下第一次啟動，請打開「系統設定」→「隱私權與安全性」，點**強制打開**。

**Linux**

```bash
# 把 mopsy 指令安裝到 ~/.local/bin；加上 --desktop 會一併安裝 mopsy-desktop（面板視窗）、應用程式選單項目，
# 並讓系統匣在登入時啟動。沒加這個參數而在終端機裡執行時，指令稿會詢問你。
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

在伺服器上不用加 `--desktop`：`mopsy` 是一個不帶任何桌面函式庫的靜態執行檔。`mopsy-desktop` 連結了 GTK 4，
所以另外提供：`mopsy-desktop-<version>-linux-<arch>.tar.gz` 或 `.deb`
（`sudo apt install ./mopsy-desktop_<version>_amd64.deb` 會順便裝上 GTK 4）。缺少 GTK 4 時，指令稿會印出安裝它的指令，
但絕不會自己去裝。

**Windows（x64）**

```powershell
# 在 PowerShell 裡執行：下載最新版本、驗證 SHA-256，並替你安裝好（不需要系統管理員權限）
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

或者從 [Releases](https://github.com/BradZhone/mopsy/releases/latest) 下載 `mopsy-<version>-windows-x86_64.zip`，
解壓縮後按兩下 `mopsy.exe`。兩種方式都會把 Mopsy 安裝到 `%LOCALAPPDATA%\Programs\Mopsy`，加進 `PATH` 和「開始」
功能表，並放進通知區域，現在就啟動，之後每次登入也會啟動。`mopsy remove --yes` 會把這些全部復原。

**從原始碼安裝：** 在 Mac 上（只需要 Swift 命令列工具，不需要 Xcode）執行
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`；在裝有 Swift 6.1 的 Linux 上，
執行 `swift build -c release --product mopsy`，再把 `.build/release/mopsy` 複製到 `PATH` 裡（面板視窗請見
[CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)）。

## 試試看

```bash
mopsy sweep          # 預演：哪些可以清理，佔了多少記憶體
mopsy sweep --yes    # 清理，然後印出一行摘要
mopsy history        # 清理了什麼、什麼時候清理的
mopsy status         # 記憶體、swap、換頁和佔用最多的程式
mopsy                # 在終端機裡：涵蓋所有功能的小選單
```

接著打開面板：點選單列裡的 Mopsy（Mac），或點系統匣圖示（Linux 和 Windows）。每個面板都會顯示記憶體、swap 和換頁以及診斷，
等你核准或拒絕的 agent 請求，可以逐一或全部清理的殘留，可以暫停、繼續或結束的執行中任務，依記憶體排序的 App，
AI 工作階段和本機模型，容器，開發快取，以及你的伺服器。風險高於「可復原」的操作都會先問你。

想先用虛構資料四處看看：`mopsy panel --demo`（任何系統，在瀏覽器裡），Linux 上用 `mopsy-desktop --demo`，
Windows 上用 `mopsy tray --demo`。

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep：預演列出四個殘留程序，然後清理它們（示範資料為虛構）">

## 在 Mac 上

Mopsy 住在選單列裡。可以只顯示記憶體，也可以加上 swap 和 CPU，改成上下兩行的精簡樣式，在 MacBook 的瀏海旁邊也放得下：

<img src="docs/images/menubar.png" width="320" alt="選單列圖示的樣式：只顯示記憶體，或分兩行顯示記憶體、swap 和 CPU">

面板裡的齒輪會打開「設定」：一般、規則、保護名單、提醒、外掛、AI、伺服器和清理記錄。登入時啟動在「一般」裡。

- **看不到圖示？** 選單列圖示太多時，macOS 會把瀏海旁邊放不下的藏起來。再打開一次 Mopsy（用 Spotlight，或在 Finder 裡按兩下），
  它會在視窗裡顯示同樣的面板，並告訴你怎麼騰出空間。圖示出現後，按住 ⌘ 把它拖到你想要的位置。
- 通知是選用的：不開通知，選單列上的 ⚠ 數字仍會提示有哪些需要處理。

## 在 Linux 上

`mopsy tray` 會把 Mopsy 放進系統匣。圖示以百分比顯示記憶體使用量，並依壓力變色（綠、琥珀、紅）；滑鼠移到上面可以看到
swap 和換頁。按左鍵會在圖示旁邊以原生視窗打開面板。它會跟隨淺色或深色外觀，點別處或按 Esc 就會關閉，關閉後不佔記憶體。
按右鍵會打開日常工作的選單：核准或拒絕 agent 的請求、清理殘留、暫停或繼續執行中的任務。沒有 mopsy-desktop 時，
點哪一鍵都會打開選單，完整面板則在瀏覽器裡打開。

```bash
mopsy tray                  # 系統匣圖示；再執行一次會打開完整面板
mopsy tray --install        # 把 Mopsy 加到應用程式選單（--autostart：登入時啟動系統匣）
mopsy tray --stop           # 停止
mopsy config                # 所有設定：語言、agent 權限、助手…
```

需要支援 StatusNotifierItem 系統匣的桌面：KDE Plasma、XFCE、Cinnamon、Budgie、LXQt、waybar，以及安裝了
「AppIndicator and KStatusNotifierItem Support」擴充功能的 GNOME（Ubuntu 預設開啟）。沒有的話，`mopsy tray` 會告訴你，
通知照常運作，系統匣一出現就會顯示圖示。在 X11 上，面板視窗會緊貼著圖示打開。在 Wayland 上，App 不能自己決定視窗位置，
所以由桌面決定（GNOME 會置中），視窗也不一定能維持在最上層。設定 `MOPSY_DESKTOP=off` 就會繼續使用選單和網頁面板。

設定存放在 `~/.local/share/mopsy`，記錄在 `~/.local/state/mopsy`（或在 `XDG_DATA_HOME` 和 `XDG_STATE_HOME` 底下）。
磁碟快取會移到 freedesktop 垃圾桶。

## 在 Windows 上

`mopsy tray` 會在通知區域放一個圖示，以百分比顯示記憶體使用量並依壓力變色；滑鼠移到上面可以看到分頁檔和換頁。
點一下會打開一個像 Windows 內建音量、網路面板那樣的彈出面板，內容區塊和其他面板相同。任何可能重新啟動或遺失資料的操作，
執行前都會在原地再確認一次。在圖示上按右鍵會出現常用操作的選單；agent 請求核准時，Mopsy 會顯示通知。它以 Direct2D 繪製，
不需要安裝任何東西，彈出面板關閉時會釋放繪圖資源。

```powershell
mopsy tray --install # 登入時啟動（--uninstall 取消；--stop 停止）
mopsy sweep          # 預演，和其他系統一樣
mopsy mcp config     # 接上 Claude Code、Codex 或 Cursor
```

設定存放在 `%APPDATA%\Mopsy`，記錄在 `%LOCALAPPDATA%\Mopsy\Logs`。殘留程序會追溯到啟動它的 agent，
但以系統管理員身分執行的程序除外，因為 Windows 不允許 Mopsy 讀取。其他差異列在 [Windows](docs/ARCHITECTURE.md#windows)。

## 你的伺服器，集中在一處

每台機器加入一次，之後就能並排查看所有機器，並對其中任何一台進行操作（示範資料為虛構）：

<img src="docs/images/web-servers.png" width="640" alt="Mopsy 面板的總覽：這台電腦和三台伺服器的記憶體、壓力、殘留和待處理請求">

```bash
mopsy remote add gpu-box me@10.0.0.8   # 也可以用 ~/.ssh/config 裡的 Host
mopsy remote install gpu-box           # 如果那台機器還沒裝 mopsy（會先詢問）
mopsy remote                           # 每台機器一行
mopsy panel                            # 在瀏覽器裡看同樣的總覽；也可以在那裡新增伺服器
```

Mac 的「設定」→「伺服器」、Linux 的視窗和 Windows 的彈出面板顯示的是同一份清單。Mopsy 使用你的 SSH 設定和金鑰，
不會要求輸入密碼。在伺服器上，它在 SSH 工作階段裡執行 `mopsy serve --stdio`：不監聽任何連接埠，也沒有需要複製的權杖。
網頁面板只在 127.0.0.1 上執行，每次啟動都會產生新的權杖，因此其他程式和網頁都無法使用它。

## 搭配 AI agent

最簡單的方法：把下面這段話複製給你的 AI agent（Claude Code、Codex、Cursor、Windsurf、Gemini CLI、ZCode），它會在
需要時安裝 Mopsy，並把 Mopsy 接到自己身上：

> 如果還沒安裝 Mopsy (https://github.com/BradZhone/mopsy) 就安裝它，執行安裝程式前先問我：
> macOS 或 Linux 上用 `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`，
> Windows 上在 PowerShell 裡用 `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`。
> 然後執行 `mopsy mcp install --yes --only <你是哪個 agent>`（如果還找不到 `mopsy`，它在 `~/.local/bin/mopsy`，
> Windows 上則是 `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe`），告訴我需要重新啟動你，再確認 Mopsy 的 status 工具能用。

已經裝好 Mopsy？Mac 上的「設定」→「AI」裡有同一段話，帶著這份安裝的路徑，可以直接複製；`mopsy mcp prompt` 在任何
系統上都能印出它。想自己來的話，`mopsy mcp install` 會設定這台電腦上找到的每個 agent：agent 有自己的 `mcp add`
指令就用它，沒有的話先備份它的設定檔，再在裡面加一筆設定。`mopsy mcp config` 會印出手動設定的步驟。

然後問它 *「為什麼我的電腦這麼慢？」*，或請它在大型建置前先呼叫 `can_start`。agent 不經詢問可以做哪些事，在 Mac 上於
「設定」→「AI」設定，或用 `mopsy config agent.autonomy 0|1|2`。沒有 MCP 時，agent 仍然可以使用命令列；
[llms.txt](llms.txt) 會告訴它們保持唯讀，清理任何東西前都要先問你。

**Mopsy 幫你協調 agent。** 每個 agent 工作階段（一個 Claude Code、Codex 或 ZCode 視窗）都靠它自己的程序來辨認，所以
Mopsy 能和它對話：

- **執行吃重的工作之前。** 對 Claude Code 和 Codex，`mopsy mcp install` 也會裝上 Mopsy 的 hook（`--no-hooks`
  不裝；`mopsy hook remove` 移除）。記憶體快用完時，agent 要執行建置、測試、打包、容器或本機模型，Mopsy
  會照你在「設定」→「AI」裡（或用 `mopsy config steward.mode`）選的方式處理。`remind` 放行，並提醒 agent
  記憶體吃緊。`hold` 是預設值，先攔下指令，並告訴 agent 原因。`free` 先騰出記憶體，但只做 agent 被允許做的事：
  暫停低優先順序的任務、卸載閒置的模型。一般指令幾毫秒就會通過。
- **有空間時，** 被攔下的 agent 會在下一次 hook 或呼叫 Mopsy 工具時收到通知。如果 Claude Code 啟動時把 Mopsy 當作
  channel（`--dangerously-load-development-channels server:mopsy`，channel 仍在預覽階段），訊息會立刻送達，即使 agent
  正閒著也一樣。
- **你或助手的留言。** 可以給某個工作階段留言：在助手視窗的「Agent 協調」裡、用 `mopsy steward tell N "…"`，
  或直接請助手轉告（「告訴 Codex 那個工作階段先別跑測試」）。`mopsy steward` 會列出所有工作階段，以及 Mopsy
  最近做了什麼。

<img src="docs/images/coordination.png" width="640" alt="助手視窗的「Agent 協調」：正在執行的 agent 工作階段，每個都有「留言…」按鈕，以及 Mopsy 最近的決定（示範資料為虛構）">

**內建助手**使用你自己的模型，用起來就像聊天：它會先看一下這台機器，回答邊產生邊顯示，並把建議的操作變成按鈕（或
`mopsy act` 指令），只有你按下才會執行，確認方式和面板一樣。對話會保留下來，追問時它記得前後文。在 Mac
上它有自己的視窗：在面板裡提問，或點旁邊的聊天圖示（示範資料為虛構）：

<img src="docs/images/assistant.png" width="640" alt="助手視窗：回答 Mac 為什麼變慢，並把建議的操作做成「暫停」「結束」「卸載」按鈕">

在 Mac 上於「設定」→「AI」設定；在 Linux 和 Windows 上：

```bash
mopsy config assistant.format openai            # 或 anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # 金鑰：在提示下輸入或用管道傳入；絕不會寫進 settings.json
mopsy config assistant.enabled on
mopsy ask                                       # 對話模式：/do N 執行一則建議，/new 重新開始
mopsy ask "why is it slow?"                     # 只問一個問題；-c 接續上一次對話，--steps 會顯示它呼叫了哪些工具
```

金鑰由 Mopsy 自己存放在只有擁有者能讀取的檔案裡，依這台電腦加密（複製到別台電腦上解不開），也從不要求輸入密碼。
每天的 token 用量有上限（`mopsy config assistant.daily-tokens 2m`，或 `unlimited`）。

## 安全性

| | |
| --- | --- |
| **先預演** | `mopsy sweep` 只會列出。在你加上 `--yes` 或在面板裡點「清理」之前，不會結束任何東西。 |
| **不會認錯 PID** | 每個訊號都以 `pid + 啟動時間` 為身分，送出前一刻會再核對一次。被重複使用的 PID 永遠不會被誤殺。 |
| **整棵樹一起抓** | 程序樹會先凍結、重新掃描、請它結束，之後才強制結束。寬限期內 fork 出來的子程序也會被抓到。 |
| **使用中就不碰** | 有開啟的連線、CPU 活動、最近寫入的記錄或剛啟動的程序，都不會被清理。 |
| **永遠不碰** | tmux 和 screen 工作階段、系統執行的服務（launchd 工作、systemd 服務）、你開著的 App、你的保護規則，以及 root 或其他使用者的程序。 |
| **自動化需手動開啟** | 規則預設為*詢問*。*自動*規則先從影子模式開始，只對最有把握的發現動手，並且有頻率限制。 |
| **所有操作同一道關卡** | 面板、命令列和 AI agent 都經過同一個 `ActionBroker`。agent 不能替你確認。 |
| **記錄** | 每個操作都記錄在僅擁有者可讀的 `journal.jsonl`（Mac 上在 `~/Library/Logs/Mopsy`）。殘留可以從清理記錄重新啟動。 |

一個程序如何一步步被判斷，請見 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged)。

## 命令列

```bash
mopsy resources --json            # 殘留、執行中的任務、App、容器，附帶操作和風險等級
mopsy act <resource-id> end --yes # 和面板相同的檢查
mopsy plugins                     # 已安裝的外掛和它們宣告的能力
mopsy docker                      # 容器：記憶體、CPU、閒置狀態、x86 模擬
mopsy disk                        # Mopsy 能清理的開發快取
mopsy config [KEY [VALUE]]        # 設定，例如 mopsy config language ja
mopsy update                      # 更新到最新版本（Homebrew：brew upgrade --cask mopsy）
mopsy --help                      # 其他所有指令
```

面板、命令列和 MCP 伺服器共用同一個設定檔，在一處修改，其他地方也會跟著變。

**支援 10 種語言：** English、简体中文、繁體中文、日本語、한국어、Español、Français、Deutsch、Português 和 Русский。
Mopsy 和它的安裝指令稿會跟隨系統語言。可以在 Mac 的「設定」→「一般」、用 `mopsy config language zh-Hant`，
或每次執行時用 `mopsy --lang zh-Hant` 更改。

## 規劃

- **Windows**：Docker Desktop（它使用具名管道），以及把磁碟快取清理到資源回收筒。
- **簽署並公證的 Mac 版本**：等有了 Apple Developer 帳號之後推出，接著支援就地更新。

歡迎到 [Discussions](https://github.com/BradZhone/mopsy/discussions) 提出想法和投票。每個版本改了什麼、
下一版還有什麼在等著，請見 [CHANGELOG.md](CHANGELOG.md)。

## 參與貢獻

外掛是最容易的切入點：一個 JSON 包或任何語言寫的小指令稿就夠了，不需要重新建置。
[docs/PLUGINS.md](docs/PLUGINS.md) 逐一介紹全部三種外掛，[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) 說明各部分如何組合。
請閱讀 [CONTRIBUTING.md](CONTRIBUTING.md) 和[行為準則](CODE_OF_CONDUCT.md)。安全性問題請依照
[SECURITY.md](SECURITY.md) 的說明私下回報。

## 支持

如果 Mopsy 找到了你的電腦藏起來的東西，給個 ⭐ 能幫助更多人發現它。分享一張你的 `mopsy sweep` 結果截圖會更有幫助。

## 授權

[MIT](LICENSE)。名稱和標誌用於識別官方版本；請參閱 [TRADEMARK.md](TRADEMARK.md)。
