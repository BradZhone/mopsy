<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy のロゴ">

# Mopsy

**Mac が遅い理由を見つけて、安全にメモリを取り戻します。**<br>
残った開発サーバ、孤立した MCP サーバ、AI エージェントのバックグラウンドジョブ、暴走したタスク。見つけて、理由を示して、片付けます。

**macOS** · **Linux**（コマンドライン、Web パネル、トレイアイコン）· **Windows**（コマンドライン、Web パネル、トレイアイコン）

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#クイックスタート)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="Mopsy のメニューバーパネル">

</div>

## 特長

- **3 つのツールの代わりに無料の 1 つ。** アクティビティモニタ、iStat Menus、`kill -9` を組み合わせてやっていたことが、
  メニューバーでできます。しかもそのどれとも違い、AI エージェントとコンテナを理解しています。
- **遅い理由を教えてくれます。** メモリ不足のときに実際に Mac を固まらせる**ページングレート**を表示し、
  その原因になっている実行中のタスクを示します。
- **AI ツールを把握しています。** Claude Code、Codex、Gemini CLI、Cursor、ZCode の各セッションについて、メモリと
  MCP サーバを確認できます。アイドル状態の Ollama / LM Studio のモデルはワンクリックでアンロードできます。
  残ったプロセスは、それを起動したエージェントまでたどれます。
- **誰も使っていないものを片付けます。** 親プロセスが終了した開発サーバ、テストランナー、MCP サーバ、headless ブラウザ。
  AI エージェントのバックグラウンドタスク、古くなったアプリのヘルパー、長時間動き続ける `caffeinate` も対象です。
- **終了させずに一時停止。** 重いビルドやインデックス作成をワンクリックで凍結し、進行状況を失わずにあとで再開できます。
- **安全を前提にした設計。** まずドライラン。シグナルを送るたびにプロセスの識別情報を確認し、再起動に使える記録を残し、
  システムやほかのユーザのプロセスには一切触れません。
- **エージェントと連携（MCP）。** `mopsy mcp` を使うと、Claude Code、Codex、Cursor が重い作業の前にメモリの余裕を確認し、
  実行するものを登録し、クリーンアップをリクエストできます。許可した範囲を超える操作はメニューバーであなたの「承認」を
  待ちます。エージェントがあなたの代わりに確認することはできません。
- **自分のモデルで動くアシスタント（任意）。** OpenAI 形式または Anthropic 形式の API（またはローカルの Ollama /
  LM Studio）を接続すると、パネルや `mopsy ask` で「Mac が遅いのはなぜ？」と聞けます。エージェントと同じ制限の中で
  動作し、秘密情報を平文で保存することはありません。
- **拡張しやすい設計。** すべてがプラグインで、ひとつの安全チェックを通ります。

## クイックスタート

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# またはインストールスクリプト（ダウンロードの SHA-256 を検証します）
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux: 同じスクリプトで mopsy コマンド（x86_64 または aarch64）を ~/.local/bin にインストールします
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# またはソースからビルド（Swift のコマンドラインツールだけで、Xcode は不要）
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # ドライラン: クリーンアップできるものと、それが使っているメモリ
mopsy sweep --yes    # クリーンアップして、1 行の概要を表示
mopsy history        # 何をいつクリーンアップしたか
```

メニューバーアプリはインストール直後に起動します。リリースビルドは ad-hoc 署名で、公証は受けていません。
初回起動が macOS にブロックされた場合は、システム設定 → プライバシーとセキュリティを開き、**このまま開く**をクリックしてください。

**AI エージェントと使う:** Mopsy を MCP サーバとして接続します（正確なコマンドは `mopsy mcp config` で表示されます）。例:

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

そのあと *「Mac が遅いのはなぜ？」* と聞いたり、大きなビルドの前に `can_start` を呼ぶよう指示したりできます。MCP がなくても
エージェントは CLI を使えます。[llms.txt](llms.txt) は、読み取り専用を守り、何かをクリーンアップする前にあなたに
確認するようエージェントに伝えています。

**Linux では:** `mopsy tray` でシステムトレイに Mopsy を置けます。アイコンはメモリ使用率をパーセントで表示し、
プレッシャーに応じて色が変わります（緑、黄、赤）。ポインタを重ねるとスワップとページングが表示されます。メニューから日常の
操作を直接行えます。エージェントのリクエストの承認・拒否（データが失われる可能性のあるものは代わりにパネルを開きます）、
残留のクリーンアップ、実行中のタスクの一時停止・再開です。

```bash
mopsy tray                  # トレイアイコン。もう一度実行するとパネル全体を開きます
mopsy tray --install        # Mopsy をアプリメニューに追加（--autostart: ログイン時にトレイを起動）
mopsy tray --stop           # 停止
```

StatusNotifierItem トレイのあるデスクトップが必要です。KDE Plasma、XFCE、Cinnamon、Budgie、LXQt、waybar、そして
"AppIndicator and KStatusNotifierItem Support" 拡張機能を入れた GNOME（Ubuntu では最初から有効）です。トレイがない場合は
`mopsy tray` がそのことを伝え、通知は動かし続け、トレイが現れた時点でアイコンを表示します。

**サーバをひとまとめに:** 各マシンを一度追加すれば、すべてを並べて確認し、どれに対しても操作できます
（架空のデモデータです）:

<img src="docs/images/web-servers.png" width="640" alt="Mopsy パネルの概要: このコンピュータと 3 台のサーバのメモリ、プレッシャー、残留、承認待ちのリクエスト">

```bash
mopsy remote add gpu-box me@10.0.0.8   # ~/.ssh/config の Host も使えます
mopsy remote install gpu-box           # まだ mopsy が入っていない場合（先に確認します）
mopsy remote                           # すべてのマシンを 1 行ずつ
mopsy panel                            # 同じ概要をブラウザで。サーバはそこからも追加できます
```

Mopsy は SSH の設定と鍵を使い、パスワードを尋ねることはありません。サーバ上では SSH セッションの中で
`mopsy serve --stdio` を実行するだけで、ポートで待ち受けるものはなく、コピーするトークンもありません。パネル自体は
127.0.0.1 でのみ動作し、起動のたびに新しいトークンを使うため、ほかのプログラムや Web ページからは使えません。

**Windows（x64）では:** [Releases](https://github.com/BradZhone/mopsy/releases/latest) から
`mopsy-<version>-windows-x86_64.zip` をダウンロードし（隣の `.sha256` で照合してください）、展開して
`mopsy-<version>-windows-x86_64` フォルダを `PATH` に追加します（`mopsy.exe` には隣にある DLL が必要です）。そのあと
PowerShell または Windows ターミナルで:

```powershell
mopsy tray           # 通知領域に Mopsy を表示
mopsy tray --install # サインイン時に起動（--uninstall で解除、--stop で停止）
mopsy panel          # ブラウザでパネルを開く
mopsy sweep          # ドライラン。Mac と同じです
mopsy mcp config     # Claude Code、Codex、Cursor を接続
```

`mopsy tray` は通知領域にアイコンを置き、メモリ使用率をパーセントで表示して、プレッシャーに応じて色を変えます。
ポインタを重ねるとページファイルとページングが表示されます。クリックすると、Windows 標準の音量やネットワークのフライアウトの
ようなフライアウトが開きます。メモリ、ページファイル、CPU、PC を遅くしているもの、承認または拒否を待つエージェントの
リクエスト、1 つずつまたはまとめて終了できる残留、一時停止・再開できる実行中のタスク、メモリ順のアプリ、AI セッションと
ローカルモデル、開発用キャッシュ、そしてサーバです。再起動が必要になるものやデータが失われる可能性があるものは、実行前に
その場でもう一度確認します。アイコンを右クリックすると日常の操作のメニューが開き、エージェントが承認を求めると Mopsy が
通知を表示します。Direct2D で描画され、何もインストールする必要がなく、フライアウトを閉じている間は描画リソースを解放します。

設定は `%APPDATA%\Mopsy`、記録は `%LOCALAPPDATA%\Mopsy\Logs` に保存されます。残ったプロセスは Mac と同じように起動した
エージェントまでたどれますが、管理者として実行されているプロセスは Windows が Mopsy に読み取りを許さないため例外です。
そのほかの違いは [Windows](docs/ARCHITECTURE.md#windows) にまとめています。

## 安全性

| | |
| --- | --- |
| **まずドライラン** | `mopsy sweep` は一覧表示するだけです。`--yes` を付けるかパネルで「クリーンアップ」をクリックするまで、何も終了しません。 |
| **PID を取り違えない** | すべてのシグナルは `pid + 起動時刻` という識別情報を対象にし、送信の直前に再確認します。再利用された PID を誤って狙うことはありません。 |
| **ツリーごと確実に** | プロセスツリーを凍結して再スキャンし、終了を求め（SIGTERM）、それから強制終了します。猶予期間中に fork された子プロセスも捕捉します。 |
| **使用中なら手を出さない** | 開いている接続、CPU の動き、最近のログ書き込み、起動したばかりであることのいずれかがあれば、クリーンアップの対象外です。 |
| **絶対に触れないもの** | tmux や screen のセッション、launchd サービス、開いているアプリ、保護パターン、root やほかのユーザのプロセス。 |
| **自動化はオプトイン** | ルールのデフォルトは*確認*です。*自動*のルールはシャドウモードから始まり、最も確信度の高い検出結果にだけ動作し、回数にも上限があります。 |
| **すべてに同じ関門** | パネル、CLI、AI エージェントのすべてが同じ `ActionBroker` を通ります。エージェントがあなたの代わりに確認することはできません。 |
| **記録** | すべての操作は `~/Library/Logs/Mopsy/journal.jsonl`（所有者のみ読み取り可）に記録されます。残留は履歴から再起動できます。 |

## 機能の詳細

**残留をクリーンアップ**（架空のデモデータです）:

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: 4 つの残留プロセスを一覧表示するドライランと、そのクリーンアップ">

**すべてのリソースを確認し、安全チェックを通して操作:**

```bash
mopsy resources --json            # 残留、実行中のタスク、アプリ、コンテナと、その操作とリスク段階
mopsy act <resource-id> end --yes # パネルと同じチェック
mopsy plugins                     # インストール済みのプラグインと宣言している機能
mopsy docker                      # コンテナ: メモリ、CPU、アイドル状態、x86 エミュレーション
mopsy status                      # メモリ、スワップ、ページング、使用量の多いもの
mopsy config                      # コマンドラインで設定。例: mopsy config assistant.daily-tokens 2m
mopsy update                      # 最新リリースにアップデート（Homebrew: brew upgrade --cask mopsy）
mopsy                             # ターミナルで: 上記をまとめた小さなメニュー
```

**メニューバーでは:**
- メモリ、スワップ、CPU、ページングをひと目で、履歴付きで確認。
- アプリ別にまとめた「メモリを使っているもの」。*終了*と、別途確認する*強制終了*ができます。
- Mac を遅くしている実行中のタスク。*一時停止*、*再開*、*終了*ができます。
- Docker / OrbStack の Compose プロジェクトとアイドル検出。停止は常に手動です。
- ディスク上の開発用キャッシュ（npm、pnpm、pip、Homebrew、Xcode、Gradle、古い `node_modules`…）。各ツール自身のコマンドで
  クリーンアップするか、ゴミ箱に移動します。ディスク全体のクリーンアップには [Mole](https://github.com/tw93/Mole) をおすすめします。
- 開発サービスと VM: Homebrew サービス、シミュレータ、Android エミュレータ、Gradle デーモン、そして Colima、Podman、Lima、
  minikube、k3d、UTM、Tart、Parallels のマシン。
- メモリが尽きそうなときや、プロセスが増え続けるときの通知。

> 10 言語に対応しています：English、简体中文、繁體中文、日本語、한국어、Español、Français、Deutsch、Português、Русский。Mopsy はシステムの
> 言語に従います。設定 → 一般、`mopsy config language ja`、または実行ごとに `mopsy --lang ja` で変更できます。

## ロードマップ

- **Windows**: Docker Desktop（名前付きパイプを使用）と、ディスクキャッシュのごみ箱へのクリーンアップ。
- **署名・公証済みのビルド**: Apple Developer アカウントを用意できたら。その後、その場でのアップデートに対応します。

アイデアや投票は [Discussions](https://github.com/BradZhone/mopsy/discussions) で歓迎しています。

## コントリビュート

いちばん入りやすいのはプラグインです。JSON パックか、任意の言語で書いた小さなスクリプトがあれば十分で、再ビルドは不要です。
[docs/PLUGINS.md](docs/PLUGINS.md) で 3 種類すべてを順に説明し、[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) で全体の
構成を示しています。[CONTRIBUTING.md](CONTRIBUTING.md) と[行動規範](CODE_OF_CONDUCT.md)をお読みください。
セキュリティの問題は [SECURITY.md](SECURITY.md) に書かれた方法で非公開で報告してください。

## サポート

Mopsy が Mac に隠れていたものを見つけたら、⭐ を付けてもらえるとほかの人が見つけやすくなります。
`mopsy sweep` の結果のスクリーンショットを共有してもらえると、さらに助かります。

## ライセンス

[MIT](LICENSE)。名前とロゴは公式ビルドを示すものです。[TRADEMARK.md](TRADEMARK.md) を参照してください。
