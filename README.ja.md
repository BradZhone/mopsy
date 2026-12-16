<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy のロゴ">

# Mopsy

**コンピュータが遅い理由を見つけて、安全にメモリを取り戻します。**<br>
残った開発サーバ、孤立した MCP サーバ、AI エージェントのバックグラウンドジョブ、暴走したタスク。見つけて、理由を示して、片付けます。

**macOS** メニューバーアプリ · **Linux** トレイアイコンとパネルウインドウ · **Windows** トレイアイコンとフライアウト ·
3 つすべてで同じ `mopsy` コマンド、サーバでも使えます

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#インストール)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="macOS のメニューバーに表示された Mopsy のパネル">

</div>

## 特長

- **3 つのツールの代わりに無料の 1 つ。** タスクマネージャ、リソースモニタ、`kill -9` を組み合わせてやっていたことが、
  メニューバーやトレイからワンクリックでできます。しかもそのどれとも違い、AI エージェントとコンテナを理解しています。
- **遅い理由を教えてくれます。** メモリ不足のときに実際にコンピュータを固まらせる**ページングレート**を表示し、
  その原因になっている実行中のタスクを示します。
- **AI ツールを把握しています。** Claude Code、Codex、Gemini CLI、Cursor、ZCode の各セッションについて、メモリと
  MCP サーバを確認できます。アイドル状態の Ollama / LM Studio のモデルはワンクリックでアンロードできます。
  残ったプロセスは、それを起動したエージェントまでたどれます。
- **誰も使っていないものを片付けます。** 親プロセスが終了した開発サーバ、テストランナー、MCP サーバ、headless ブラウザ。
  AI エージェントのバックグラウンドタスク、古くなったアプリのヘルパー、Mac では長時間動き続ける `caffeinate` も対象です。
- **終了させずに一時停止。** 重いビルドやインデックス作成をワンクリックで凍結し、進行状況を失わずにあとで再開できます。
- **安全を前提にした設計。** まずドライラン。シグナルを送るたびにプロセスの識別情報を確認し、再起動に使える記録を残し、
  システムやほかのユーザのプロセスには一切触れません。
- **すべてのサーバを 1 ページに。** SSH でマシンを一度追加すれば、すべてのマシンを並べて確認し、どれに対しても操作できます。
  開けるポートも、コピーするトークンもありません。
- **エージェントと連携（MCP）。** `mopsy mcp` を使うと、Claude Code、Codex、Cursor が重い作業の前にメモリの余裕を確認し、
  実行するものを登録し、クリーンアップをリクエストできます。許可した範囲を超える操作は Mopsy のパネルであなたの「承認」を
  待ちます。エージェントがあなたの代わりに確認することはできません。
- **自分のモデルで動くアシスタント（任意）。** OpenAI 形式または Anthropic 形式の API（またはローカルの Ollama /
  LM Studio）を接続すると、`mopsy ask` や Mac のパネルで「遅いのはなぜ？」と聞けます。エージェントと同じ制限の中で
  動作し、秘密情報を平文で保存することはありません。
- **10 言語に対応**し、システムの言語に従います。**拡張しやすい設計:** すべてがプラグインで、ひとつの安全チェックを通ります。

## 各システムでできること

| | macOS 13+ | Linux（x86_64、aarch64） | Windows（x64） |
| --- | --- | --- | --- |
| パネル | メニューバーアプリ | トレイアイコン + `mopsy-desktop` ウインドウ | トレイアイコン + フライアウト |
| 残留、実行中のタスク、メモリ順のアプリ、AI セッション、ローカルモデル | ✓ | ✓ | ✓ |
| ページングレートと「何が遅くしているか」 | ✓ | ✓ | メモリ負荷（ページングレートなし） |
| コンテナ（Docker、OrbStack、Colima） | ✓ | ✓ | 未対応 |
| VM と開発サービス（Homebrew サービス、シミュレータ…） | ✓ | – | – |
| 開発用キャッシュ | ✓ | ✓ | 専用のクリーンコマンドがあるものだけ |
| 設定 | 設定ウインドウまたは `mopsy config` | `mopsy config` | `mopsy config` |
| 内蔵アシスタント | パネルと `mopsy ask` | `mopsy ask` | `mopsy ask` |
| CLI、MCP サーバ、SSH 経由のサーバ管理、Web パネル | ✓ | ✓ | ✓ |

## インストール

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# またはインストールスクリプト（ダウンロードの SHA-256 を検証します）
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

メニューバーアプリはインストール直後に起動し、`mopsy` は `~/.local/bin` にリンクされます。リリースビルドは ad-hoc 署名で、
公証は受けていません。初回起動が macOS にブロックされた場合は、システム設定 → プライバシーとセキュリティを開き、
**このまま開く**をクリックしてください。

**Linux**

```bash
# mopsy コマンドを ~/.local/bin に入れます。--desktop を付けると mopsy-desktop（パネルウインドウ）、アプリメニューの項目、
# ログイン時のトレイ起動も追加します。付けずにターミナルで実行すると、スクリプトが確認します。
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

サーバでは `--desktop` を付けないでください。`mopsy` はデスクトップ用ライブラリを含まない単一の静的バイナリです。
`mopsy-desktop` は GTK 4 にリンクしているため、`mopsy-desktop-<version>-linux-<arch>.tar.gz` または `.deb` として別に
提供しています（`sudo apt install ./mopsy-desktop_<version>_amd64.deb` なら GTK 4 も一緒に入ります）。GTK 4 がない場合、
スクリプトはそれをインストールするコマンドを表示するだけで、自分でインストールすることはありません。

**Windows（x64）**

```powershell
# PowerShell で: 最新リリースをダウンロードし、SHA-256 を検証してインストールします（管理者権限は不要）
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

または [Releases](https://github.com/BradZhone/mopsy/releases/latest) から `mopsy-<version>-windows-x86_64.zip` をダウンロードし、
展開して `mopsy.exe` をダブルクリックします。どちらの方法でも、Mopsy は `%LOCALAPPDATA%\Programs\Mopsy` に入り、`PATH` と
スタートメニューに追加され、今すぐ、そしてサインインのたびに通知領域に表示されます。`mopsy remove --yes` ですべて元に戻せます。

**ソースから:** Mac では（Swift のコマンドラインツールだけで、Xcode は不要）
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`。Swift 6.1 のある Linux では
`swift build -c release --product mopsy` を実行し、`.build/release/mopsy` を `PATH` の通った場所にコピーします
（パネルウインドウについては [CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop) を参照）。

## 試してみる

```bash
mopsy sweep          # ドライラン: クリーンアップできるものと、それが使っているメモリ
mopsy sweep --yes    # クリーンアップして、1 行の概要を表示
mopsy history        # 何をいつクリーンアップしたか
mopsy status         # メモリ、スワップ、ページング、使用量の多いもの
mopsy                # ターミナルで: すべてをまとめた小さなメニュー
```

次にパネルを開きます。メニューバーの Mopsy（Mac）か、トレイアイコン（Linux と Windows）をクリックしてください。
どのパネルにも、メモリ、スワップ、ページングと診断、承認または拒否を待つエージェントのリクエスト、1 つずつまたはまとめて
クリーンアップできる残留、一時停止・再開・終了できる実行中のタスク、メモリ順のアプリ、AI セッションとローカルモデル、
コンテナ、開発用キャッシュ、そしてサーバが表示されます。元に戻せる操作より影響の大きいものは、先にあなたに確認します。

まず架空のデータで見てみるには、`mopsy panel --demo`（どのシステムでも、ブラウザで）、Linux では `mopsy-desktop --demo`、
Windows では `mopsy tray --demo` を使います。

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: 4 つの残留プロセスを一覧表示するドライランと、そのクリーンアップ（架空のデモデータ）">

## Mac では

Mopsy はメニューバーに常駐します。メモリだけを表示することも、スワップと CPU も合わせて表示することもでき、
MacBook のノッチの横にも収まるコンパクトな 2 行のスタイルになります:

<img src="docs/images/menubar.png" width="320" alt="メニューバーアイコンのスタイル: メモリのみ、またはメモリ、スワップ、CPU の 2 行表示">

パネルの歯車から設定を開けます。タブは一般、ルール、保護、アラート、プラグイン、AI、サーバ、履歴です。
ログイン時の起動は「一般」にあります。

- **アイコンが見えない場合:** メニューバーのアイコンが多いと、macOS はノッチの横に収まらないものを隠します。
  Mopsy をもう一度開くと（Spotlight か、Finder でダブルクリック）、同じパネルがウインドウで表示され、場所を空ける方法も
  案内されます。アイコンが表示されたら、⌘ を押しながら好きな位置までドラッグしてください。
- 通知は任意です。通知がなくても、メニューバーの ⚠ の数で対応が必要なものがわかります。

## Linux では

`mopsy tray` でシステムトレイに Mopsy を置けます。アイコンはメモリ使用率をパーセントで表示し、プレッシャーに応じて
色が変わります（緑、黄、赤）。ポインタを重ねるとスワップとページングが表示されます。左クリックすると、アイコンの横に
ネイティブウインドウとしてパネルが開きます。ライトとダークのスタイルに従い、ほかの場所をクリックするか Esc を押すと閉じ、
閉じたあとはメモリに何も残しません。右クリックすると日常の操作のメニューが開きます。エージェントのリクエストの承認・拒否、
残留のクリーンアップ、実行中のタスクの一時停止・再開です。mopsy-desktop がない場合は、どちらのクリックでもメニューが開き、
パネル全体はブラウザで開きます。

```bash
mopsy tray                  # トレイアイコン。もう一度実行するとパネル全体を開きます
mopsy tray --install        # Mopsy をアプリメニューに追加（--autostart: ログイン時にトレイを起動）
mopsy tray --stop           # 停止
mopsy config                # すべての設定: 言語、エージェントの権限、アシスタントなど
```

StatusNotifierItem トレイのあるデスクトップが必要です。KDE Plasma、XFCE、Cinnamon、Budgie、LXQt、waybar、そして
"AppIndicator and KStatusNotifierItem Support" 拡張機能を入れた GNOME（Ubuntu では最初から有効）です。トレイがない場合は
`mopsy tray` がそのことを伝え、通知は動かし続け、トレイが現れた時点でアイコンを表示します。X11 では、パネルウインドウは
アイコンのすぐ横に開きます。Wayland ではアプリが自分でウインドウの位置を決められないため、デスクトップが決めます
（GNOME では中央）。ウインドウがほかのウインドウより前面に留まらないこともあります。`MOPSY_DESKTOP=off` にすると、
メニューと Web パネルを使い続けます。

設定は `~/.local/share/mopsy`、記録は `~/.local/state/mopsy`（または `XDG_DATA_HOME` と `XDG_STATE_HOME` の下）に
保存されます。ディスクキャッシュは freedesktop のゴミ箱に移動します。

## Windows では

`mopsy tray` は通知領域にアイコンを置き、メモリ使用率をパーセントで表示して、プレッシャーに応じて色を変えます。
ポインタを重ねるとページファイルとページングが表示されます。クリックすると、Windows 標準の音量やネットワークの
フライアウトのようなフライアウトが開き、ほかのパネルと同じセクションが並びます。再起動が必要になるものやデータが
失われる可能性があるものは、実行前にその場でもう一度確認します。アイコンを右クリックすると日常の操作のメニューが開き、
エージェントが承認を求めると Mopsy が通知を表示します。Direct2D で描画され、何もインストールする必要がなく、
フライアウトを閉じている間は描画リソースを解放します。

```powershell
mopsy tray --install # サインイン時に起動（--uninstall で解除、--stop で停止）
mopsy sweep          # ドライラン。ほかのシステムと同じです
mopsy mcp config     # Claude Code、Codex、Cursor を接続
```

設定は `%APPDATA%\Mopsy`、記録は `%LOCALAPPDATA%\Mopsy\Logs` に保存されます。残ったプロセスは起動したエージェントまで
たどれますが、管理者として実行されているプロセスは Windows が Mopsy に読み取りを許さないため例外です。
そのほかの違いは [Windows](docs/ARCHITECTURE.md#windows) にまとめています。

## サーバをひとまとめに

各マシンを一度追加すれば、すべてを並べて確認し、どれに対しても操作できます（架空のデモデータです）:

<img src="docs/images/web-servers.png" width="640" alt="Mopsy パネルの概要: このコンピュータと 3 台のサーバのメモリ、プレッシャー、残留、承認待ちのリクエスト">

```bash
mopsy remote add gpu-box me@10.0.0.8   # ~/.ssh/config の Host も使えます
mopsy remote install gpu-box           # まだ mopsy が入っていない場合（先に確認します）
mopsy remote                           # すべてのマシンを 1 行ずつ
mopsy panel                            # 同じ概要をブラウザで。サーバはそこからも追加できます
```

Mac の設定 → サーバ、Linux のウインドウ、Windows のフライアウトにも同じ一覧が表示されます。Mopsy は SSH の設定と鍵を使い、
パスワードを尋ねることはありません。サーバ上では SSH セッションの中で `mopsy serve --stdio` を実行するだけで、ポートで
待ち受けるものはなく、コピーするトークンもありません。Web パネルは 127.0.0.1 でのみ動作し、起動のたびに新しいトークンを
使うため、ほかのプログラムや Web ページからは使えません。

## AI エージェントと使う

いちばん簡単なのは、次の文を AI エージェント（Claude Code、Codex、Cursor、Windsurf、Gemini CLI、ZCode）にコピーして渡す
方法です。必要なら Mopsy をインストールし、自分自身に接続してくれます。

> Mopsy (https://github.com/BradZhone/mopsy) がインストールされていなければインストールしてください。インストーラを
> 実行する前に私に確認してください。macOS か Linux では `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`、
> Windows では PowerShell で `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex` です。
> そのあと `mopsy mcp install --yes --only <自分がどのエージェントか>` を実行し（`mopsy` がまだ見つからない場合は
> `~/.local/bin/mopsy`、Windows では `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe` にあります）、あなたを再起動するよう私に
> 伝えて、Mopsy の status ツールが動くか確認してください。

Mopsy をインストール済みなら、Mac の設定 → AI に、このコピーのパスが入った同じ文がコピーできる状態で用意されています。
`mopsy mcp prompt` はどこでもこの文を表示します。自分で設定するなら、`mopsy mcp install` がこのコンピュータで見つかった
すべてのエージェントを設定します。エージェント自身の `mcp add` コマンドがあればそれを使い、なければ設定ファイルを
バックアップしたうえで、そこに項目を 1 つ追加します。`mopsy mcp config` は手動の手順を表示します。

そのあと *「コンピュータが遅いのはなぜ？」* と聞いたり、大きなビルドの前に `can_start` を呼ぶよう指示したりできます。
エージェントが確認なしでできることは、Mac では設定 → AI で、または `mopsy config agent.autonomy 0|1|2` で決めます。
MCP がなくてもエージェントは CLI を使えます。[llms.txt](llms.txt) は、読み取り専用を守り、何かをクリーンアップする前に
あなたに確認するようエージェントに伝えています。

**Mopsy はエージェントどうしを調整します。** エージェントの各セッション（Claude Code、Codex、ZCode のウィンドウ 1 つ）
は、それ自身のプロセスで見分けられるので、Mopsy はセッションとやりとりできます:

- **重い作業の前に。** Claude Code と Codex では、`mopsy mcp install` が Mopsy の hook も追加します（`--no-hooks`
  で追加しない、`mopsy hook remove` で削除）。メモリがほぼ限界のときに、エージェントがビルド、テスト、バンドラ、
  コンテナ、ローカルモデルを実行しようとすると、Mopsy は設定 → AI で（または `mopsy config steward.mode` で）
  選んだとおりに対応します。`remind` は実行させたうえで、メモリが逼迫していることをエージェントに伝えます。デフォルトの
  `hold` はコマンドを保留し、その理由をエージェントに伝えます。`free` は先にメモリを空けますが、
  エージェントに許可された範囲でだけです: 優先度の低いタスクを一時停止し、アイドル状態のモデルをアンロードします。
  普通のコマンドは数ミリ秒で通過します。
- **空きができたら、** 保留されたエージェントは、次の hook か Mopsy のツールの呼び出しでそれを知らされます。Mopsy
  をチャンネルとして起動した Claude Code（`--dangerously-load-development-channels server:mopsy`、
  チャンネルがプレビューの間）では、エージェントがアイドル状態でもメッセージがすぐに届きます。
- **あなたやアシスタントからのメッセージ。** セッションにメッセージを残せます: アシスタントのウィンドウの
  「エージェントの連携」で、`mopsy steward tell N "…"` で、またはアシスタントに頼んで（「Codex
  のセッションにテストを控えるよう伝えて」）。`mopsy steward` はセッションの一覧と、Mopsy が最近行ったことを表示します。

<img src="docs/images/coordination.png" width="640" alt="アシスタントのウィンドウの「エージェントの連携」: 実行中のエージェントのセッションとそれぞれの「メッセージ…」ボタン、Mopsy の最近の判断（架空のデモデータ）">

**内蔵アシスタント**は自分のモデルを使い、チャットのように使えます。まずマシンの状態を確認し、
回答はストリーミングで表示され、勧める操作はボタン（または `mopsy act` コマンド）になります。
それらはあなたが押したときにだけ、パネルと同じ確認を経て実行されます。会話は保存されるので、
続けて質問しても文脈が引き継がれます。Mac では専用のウィンドウがあり、パネルで質問するか、
その横のチャットアイコンをクリックします（架空のデモデータです）:

<img src="docs/images/assistant.png" width="640" alt="アシスタントのウィンドウ: Mac が遅い理由への回答と、提案された操作の「一時停止」「終了」「アンロード」ボタン">

Mac では設定 → AI で設定します。Linux と Windows では:

```bash
mopsy config assistant.format openai            # または anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # キーはプロンプトで入力するかパイプで渡します。settings.json には保存しません
mopsy config assistant.enabled on
mopsy ask                                       # 会話モード: /do N で提案を実行、/new で最初から
mopsy ask "why is it slow?"                     # 1 回だけ質問。-c で前回の会話を続け、--steps でツール呼び出しを表示
```

キーは Mopsy 自身が、所有者だけが読めるファイルにこのコンピュータ用に暗号化して保存します（コピーしてもほかのコンピュータでは
開けません）。パスワードを求められることはありません。1 日あたりのトークン数には上限があります
（`mopsy config assistant.daily-tokens 2m`、または `unlimited`）。

## 安全性

| | |
| --- | --- |
| **まずドライラン** | `mopsy sweep` は一覧表示するだけです。`--yes` を付けるかパネルで「クリーンアップ」をクリックするまで、何も終了しません。 |
| **PID を取り違えない** | すべてのシグナルは `pid + 起動時刻` という識別情報を対象にし、送信の直前に再確認します。再利用された PID を誤って狙うことはありません。 |
| **ツリーごと確実に** | プロセスツリーを凍結して再スキャンし、終了を求め、それから強制終了します。猶予期間中に fork された子プロセスも捕捉します。 |
| **使用中なら手を出さない** | 開いている接続、CPU の動き、最近のログ書き込み、起動したばかりであることのいずれかがあれば、クリーンアップの対象外です。 |
| **絶対に触れないもの** | tmux や screen のセッション、システムが動かしているサービス（launchd ジョブ、systemd サービス）、開いているアプリ、保護パターン、root やほかのユーザのプロセス。 |
| **自動化はオプトイン** | ルールのデフォルトは*確認*です。*自動*のルールはシャドウモードから始まり、最も確信度の高い検出結果にだけ動作し、回数にも上限があります。 |
| **すべてに同じ関門** | パネル、CLI、AI エージェントのすべてが同じ `ActionBroker` を通ります。エージェントがあなたの代わりに確認することはできません。 |
| **記録** | すべての操作は所有者だけが読める `journal.jsonl`（Mac では `~/Library/Logs/Mopsy`）に記録されます。残留は履歴から再起動できます。 |

プロセスをどう判断するかの手順は [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged) にあります。

## コマンドライン

```bash
mopsy resources --json            # 残留、実行中のタスク、アプリ、コンテナと、その操作とリスク段階
mopsy act <resource-id> end --yes # パネルと同じチェック
mopsy plugins                     # インストール済みのプラグインと宣言している機能
mopsy docker                      # コンテナ: メモリ、CPU、アイドル状態、x86 エミュレーション
mopsy disk                        # Mopsy がクリーンアップできる開発用キャッシュ
mopsy config [KEY [VALUE]]        # 設定。例: mopsy config language ja
mopsy update                      # 最新リリースにアップデート（Homebrew: brew upgrade --cask mopsy）
mopsy --help                      # そのほかすべて
```

パネル、CLI、MCP サーバは 1 つの設定ファイルを共有しているため、どこかで変更するとほかにも反映されます。

**10 言語に対応:** English、简体中文、繁體中文、日本語、한국어、Español、Français、Deutsch、Português、Русский。
Mopsy とそのインストールスクリプトはシステムの言語に従います。Mac の設定 → 一般、`mopsy config language ja`、
または実行ごとに `mopsy --lang ja` で変更できます。

## ロードマップ

- **Windows**: Docker Desktop（名前付きパイプを使用）と、ディスクキャッシュのごみ箱へのクリーンアップ。
- **署名・公証済みの Mac ビルド**: Apple Developer アカウントを用意できたら。その後、その場でのアップデートに対応します。

アイデアや投票は [Discussions](https://github.com/BradZhone/mopsy/discussions) で歓迎しています。各リリースで何が
変わったか、次のリリースに何が控えているかは [CHANGELOG.md](CHANGELOG.md) にあります。

## コントリビュート

いちばん入りやすいのはプラグインです。JSON パックか、任意の言語で書いた小さなスクリプトがあれば十分で、再ビルドは不要です。
[docs/PLUGINS.md](docs/PLUGINS.md) で 3 種類すべてを順に説明し、[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) で全体の
構成を示しています。[CONTRIBUTING.md](CONTRIBUTING.md) と[行動規範](CODE_OF_CONDUCT.md)をお読みください。
セキュリティの問題は [SECURITY.md](SECURITY.md) に書かれた方法で非公開で報告してください。

## サポート

Mopsy がコンピュータに隠れていたものを見つけたら、⭐ を付けてもらえるとほかの人が見つけやすくなります。
`mopsy sweep` の結果のスクリーンショットを共有してもらえると、さらに助かります。

## ライセンス

[MIT](LICENSE)。名前とロゴは公式ビルドを示すものです。[TRADEMARK.md](TRADEMARK.md) を参照してください。
