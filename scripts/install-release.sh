#!/bin/bash
# Installs a released Mopsy build without compiling:
#
#   curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
#
# Options (after `bash -s --` when piped):
#   --version X.Y.Z   install that release instead of the latest
#   --prefix DIR      where the CLI links go (default ~/.local/bin; no sudo needed)
#   --apps DIR        where Mopsy.app goes (default ~/Applications)
#   --no-launch       don't quit a running copy or open the app afterwards (scripted installs, tests)
#   --uninstall       quit the app and remove the app, CLI links and login item; keeps settings and history
#   (messages follow the system language; MOPSY_LANG=ja picks one)
#   --desktop         Linux: also install mopsy-desktop, the panel window the tray icon opens, and start the tray at
#                     login (asked when run interactively in a desktop session); --no-desktop never asks
#
# Every download is checked against the SHA-256 published with the release.
set -euo pipefail

REPO="BradZhone/mopsy"
VERSION=""
PREFIX="$HOME/.local/bin"
APPS="$HOME/Applications"
UNINSTALL=0
LAUNCH=1
DESKTOP=ask

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2#v}"; shift 2 ;;
    --prefix) PREFIX="$2"; shift 2 ;;
    --apps) APPS="$2"; shift 2 ;;
    --no-launch) LAUNCH=0; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --desktop) DESKTOP=yes; shift ;;
    --no-desktop) DESKTOP=no; shift ;;
    -h|--help) sed -n '2,17p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

# Messages in the language of the system (MOPSY_LANG wins): one row per message, one column per language, in the
# order of LANGS. A missing translation falls back to English.
LANGS="en zh zh-Hant ja ko es fr de pt-BR ru"
MESSAGES=$(cat <<'MESSAGES'
dl_cli	Downloading mopsy %s for Linux %s...	正在下载 mopsy %s（Linux %s）…	正在下載 mopsy %s（Linux %s）…	mopsy %s（Linux %s）をダウンロードしています…	mopsy %s(Linux %s)를 내려받는 중…	Descargando mopsy %s para Linux %s...	Téléchargement de mopsy %s pour Linux %s…	Lade mopsy %s für Linux %s herunter …	Baixando o mopsy %s para Linux %s...	Загрузка mopsy %s для Linux %s…
dl_desktop	Downloading mopsy-desktop %s...	正在下载 mopsy-desktop %s…	正在下載 mopsy-desktop %s…	mopsy-desktop %s をダウンロードしています…	mopsy-desktop %s를 내려받는 중…	Descargando mopsy-desktop %s...	Téléchargement de mopsy-desktop %s…	Lade mopsy-desktop %s herunter …	Baixando o mopsy-desktop %s...	Загрузка mopsy-desktop %s…
dl_mac	Downloading Mopsy %s...	正在下载 Mopsy %s…	正在下載 Mopsy %s…	Mopsy %s をダウンロードしています…	Mopsy %s를 내려받는 중…	Descargando Mopsy %s...	Téléchargement de Mopsy %s…	Lade Mopsy %s herunter …	Baixando o Mopsy %s...	Загрузка Mopsy %s…
installed	Installed %s %s to %s	已把 %s %s 安装到 %s	已將 %s %s 安裝到 %s	%s %s を %s にインストールしました	%s %s을(를) %s에 설치했어요	%s %s instalado en %s	%s %s installé dans %s	%s %s nach %s installiert	%s %s instalado em %s	%s %s установлен в %s
need_gtk	mopsy-desktop needs GTK 4, which isn't installed. Install it with:	mopsy-desktop 需要 GTK 4，系统里还没有。可以这样安装：	mopsy-desktop 需要 GTK 4，系統裡還沒有。可以這樣安裝：	mopsy-desktop には GTK 4 が必要ですが、インストールされていません。次のコマンドでインストールできます：	mopsy-desktop에는 GTK 4가 필요한데 설치되어 있지 않아요. 다음 명령으로 설치할 수 있어요:	mopsy-desktop necesita GTK 4, que no está instalado. Instálalo con:	mopsy-desktop a besoin de GTK 4, qui n’est pas installé. Installez-le avec :	mopsy-desktop braucht GTK 4, das nicht installiert ist. Installiere es mit:	O mopsy-desktop precisa do GTK 4, que não está instalado. Instale com:	Для mopsy-desktop нужен GTK 4, но он не установлен. Установите его командой:
until_gtk	Until then a click on the tray icon opens its menu, and the panel opens in the browser.	在那之前，点托盘图标会打开菜单，面板在浏览器里打开。	在那之前，點系統匣圖示會開啟選單，面板在瀏覽器裡開啟。	それまでは、トレイアイコンをクリックするとメニューが開き、パネルはブラウザで開きます。	그전까지는 트레이 아이콘을 누르면 메뉴가 열리고, 패널은 브라우저에서 열려요.	Mientras tanto, al hacer clic en el icono de la bandeja se abre su menú, y el panel se abre en el navegador.	En attendant, un clic sur l’icône ouvre son menu, et le panneau s’ouvre dans le navigateur.	Bis dahin öffnet ein Klick auf das Tray-Symbol sein Menü, und das Panel öffnet sich im Browser.	Até lá, clicar no ícone da bandeja abre o menu, e o painel abre no navegador.	До тех пор щелчок по значку в трее открывает меню, а панель открывается в браузере.
tray_started	Started the tray icon. A tray that was already running keeps going until you log in again.	托盘图标已启动。之前已经在运行的托盘会继续运行，直到你下次登录。	系統匣圖示已啟動。之前已在執行的會繼續執行，直到你下次登入。	トレイアイコンを起動しました。すでに動いていたトレイは、次にログインするまで動き続けます。	트레이 아이콘을 시작했어요. 이미 실행 중이던 트레이는 다시 로그인할 때까지 계속 실행돼요.	Se inició el icono de la bandeja. Una bandeja que ya estaba en marcha sigue hasta tu próximo inicio de sesión.	L’icône est lancée. Une icône déjà lancée continue jusqu’à votre prochaine connexion.	Das Tray-Symbol wurde gestartet. Ein bereits laufendes läuft bis zur nächsten Anmeldung weiter.	O ícone da bandeja foi iniciado. Um que já estava rodando continua até o próximo login.	Значок в трее запущен. Уже работавший значок продолжит работать до следующего входа.
add_path	Add %s to your PATH to use mopsy.	把 %s 加到 PATH 里就能直接用 mopsy。	把 %s 加到 PATH 裡就能直接使用 mopsy。	mopsy を使うには %s を PATH に追加してください。	mopsy를 쓰려면 %s를 PATH에 추가하세요.	Añade %s a tu PATH para usar mopsy.	Ajoutez %s à votre PATH pour utiliser mopsy.	Füge %s zu deinem PATH hinzu, um mopsy zu verwenden.	Adicione %s ao seu PATH para usar o mopsy.	Добавьте %s в PATH, чтобы пользоваться mopsy.
try	Try: mopsy sweep    (a dry run; nothing is ended until you add --yes)	试试：mopsy sweep    （只是预演；不加 --yes 不会结束任何进程）	試試：mopsy sweep    （只是預演；不加 --yes 不會結束任何程序）	試してみる：mopsy sweep    （ドライランです。--yes を付けない限り何も終了しません）	이렇게 해 보세요: mopsy sweep    (미리 보기라서 --yes를 붙이기 전엔 아무것도 끝내지 않아요)	Prueba: mopsy sweep    (es un simulacro; no se termina nada hasta que añadas --yes)	Essayez : mopsy sweep    (simulation : rien n’est arrêté tant que vous n’ajoutez pas --yes)	Probier: mopsy sweep    (ein Probelauf; nichts wird beendet, bis du --yes anhängst)	Experimente: mopsy sweep    (uma simulação; nada é encerrado até você adicionar --yes)	Попробуйте: mopsy sweep    (пробный прогон; ничего не завершится, пока не добавите --yes)
ask_desktop	Also install the desktop panel (mopsy-desktop: click the tray icon for a native panel window; needs GTK 4)? [y/N] 	要一起安装桌面面板吗？（mopsy-desktop：点托盘图标弹出原生面板，需要 GTK 4）[y/N] 	要一起安裝桌面面板嗎？（mopsy-desktop：點系統匣圖示彈出原生面板，需要 GTK 4）[y/N] 	デスクトップパネルもインストールしますか？（mopsy-desktop：トレイアイコンをクリックするとネイティブのパネルが開きます。GTK 4 が必要）[y/N] 	데스크톱 패널도 설치할까요? (mopsy-desktop: 트레이 아이콘을 누르면 네이티브 패널이 열려요. GTK 4 필요) [y/N] 	¿Instalar también el panel de escritorio? (mopsy-desktop: haz clic en el icono de la bandeja para abrir un panel nativo; necesita GTK 4) [y/N] 	Installer aussi le panneau de bureau ? (mopsy-desktop : un clic sur l’icône ouvre un panneau natif ; nécessite GTK 4) [y/N] 	Auch das Desktop-Panel installieren? (mopsy-desktop: ein Klick auf das Tray-Symbol öffnet ein natives Panel; braucht GTK 4) [y/N] 	Instalar também o painel de desktop? (mopsy-desktop: clique no ícone da bandeja para abrir um painel nativo; precisa do GTK 4) [y/N] 	Установить и панель рабочего стола? (mopsy-desktop: щелчок по значку в трее открывает нативную панель; нужен GTK 4) [y/N] 
removed_linux	mopsy removed. Settings and history are kept in ~/.local/share/mopsy and ~/.local/state/mopsy.	已移除 mopsy。设置和清理记录保留在 ~/.local/share/mopsy 和 ~/.local/state/mopsy。	已移除 mopsy。設定和清理紀錄保留在 ~/.local/share/mopsy 和 ~/.local/state/mopsy。	mopsy を削除しました。設定と履歴は ~/.local/share/mopsy と ~/.local/state/mopsy に残しています。	mopsy를 제거했어요. 설정과 기록은 ~/.local/share/mopsy와 ~/.local/state/mopsy에 남아 있어요.	mopsy eliminado. Los ajustes y el historial se conservan en ~/.local/share/mopsy y ~/.local/state/mopsy.	mopsy supprimé. Les réglages et l’historique restent dans ~/.local/share/mopsy et ~/.local/state/mopsy.	mopsy entfernt. Einstellungen und Verlauf bleiben in ~/.local/share/mopsy und ~/.local/state/mopsy.	mopsy removido. Ajustes e histórico ficam em ~/.local/share/mopsy e ~/.local/state/mopsy.	mopsy удалён. Настройки и история остались в ~/.local/share/mopsy и ~/.local/state/mopsy.
removed_mac	Mopsy removed. Settings and history are kept in ~/Library/Application Support/Mopsy and ~/Library/Logs/Mopsy.	已移除 Mopsy。设置和清理记录保留在 ~/Library/Application Support/Mopsy 和 ~/Library/Logs/Mopsy。	已移除 Mopsy。設定和清理紀錄保留在 ~/Library/Application Support/Mopsy 和 ~/Library/Logs/Mopsy。	Mopsy を削除しました。設定と履歴は ~/Library/Application Support/Mopsy と ~/Library/Logs/Mopsy に残しています。	Mopsy를 제거했어요. 설정과 기록은 ~/Library/Application Support/Mopsy와 ~/Library/Logs/Mopsy에 남아 있어요.	Mopsy eliminado. Los ajustes y el historial se conservan en ~/Library/Application Support/Mopsy y ~/Library/Logs/Mopsy.	Mopsy supprimé. Les réglages et l’historique restent dans ~/Library/Application Support/Mopsy et ~/Library/Logs/Mopsy.	Mopsy entfernt. Einstellungen und Verlauf bleiben in ~/Library/Application Support/Mopsy und ~/Library/Logs/Mopsy.	Mopsy removido. Ajustes e histórico ficam em ~/Library/Application Support/Mopsy e ~/Library/Logs/Mopsy.	Mopsy удалён. Настройки и история остались в ~/Library/Application Support/Mopsy и ~/Library/Logs/Mopsy.
skip_link	skip: %s exists and is not a link	跳过：%s 已存在，而且不是链接	略過：%s 已存在，而且不是連結	スキップ：%s はすでにあり、リンクではありません	건너뜀: %s가 이미 있고 링크가 아니에요	omitido: %s existe y no es un enlace	ignoré : %s existe et n’est pas un lien	übersprungen: %s existiert und ist kein Link	ignorado: %s já existe e não é um link	пропущено: %s уже существует и не является ссылкой
unsupported_os	This installer is for macOS and Linux. On Windows, download mopsy-<version>-windows-x86_64.zip from https://github.com/BradZhone/mopsy/releases/latest	这个安装脚本适用于 macOS 和 Linux。Windows 请从 https://github.com/BradZhone/mopsy/releases/latest 下载 mopsy-<版本>-windows-x86_64.zip	這個安裝腳本適用於 macOS 和 Linux。Windows 請從 https://github.com/BradZhone/mopsy/releases/latest 下載 mopsy-<版本>-windows-x86_64.zip	このインストーラーは macOS と Linux 用です。Windows では https://github.com/BradZhone/mopsy/releases/latest から mopsy-<バージョン>-windows-x86_64.zip をダウンロードしてください	이 설치 스크립트는 macOS와 Linux용이에요. Windows에서는 https://github.com/BradZhone/mopsy/releases/latest 에서 mopsy-<버전>-windows-x86_64.zip을 내려받으세요	Este instalador es para macOS y Linux. En Windows, descarga mopsy-<versión>-windows-x86_64.zip desde https://github.com/BradZhone/mopsy/releases/latest	Cet installateur est pour macOS et Linux. Sous Windows, téléchargez mopsy-<version>-windows-x86_64.zip depuis https://github.com/BradZhone/mopsy/releases/latest	Dieses Installationsskript ist für macOS und Linux. Unter Windows lade mopsy-<Version>-windows-x86_64.zip von https://github.com/BradZhone/mopsy/releases/latest herunter	Este instalador é para macOS e Linux. No Windows, baixe mopsy-<versão>-windows-x86_64.zip em https://github.com/BradZhone/mopsy/releases/latest	Этот установщик для macOS и Linux. Для Windows скачайте mopsy-<версия>-windows-x86_64.zip на https://github.com/BradZhone/mopsy/releases/latest
no_release	could not find the latest release of %s	找不到 %s 的最新版本	找不到 %s 的最新版本	%s の最新リリースが見つかりません	%s의 최신 릴리스를 찾을 수 없어요	no se encontró la última versión de %s	impossible de trouver la dernière version de %s	die neueste Version von %s wurde nicht gefunden	não foi possível encontrar a versão mais recente de %s	не удалось найти последний выпуск %s
dl_failed	download failed: %s	下载失败：%s	下載失敗：%s	ダウンロードに失敗しました：%s	내려받기 실패: %s	falló la descarga: %s	échec du téléchargement : %s	Download fehlgeschlagen: %s	falha no download: %s	не удалось загрузить: %s
checksum	checksum mismatch for %s	%s 的校验和不对	%s 的檢查碼不符	%s のチェックサムが一致しません	%s의 체크섬이 맞지 않아요	la suma de comprobación de %s no coincide	la somme de contrôle de %s ne correspond pas	Prüfsumme von %s stimmt nicht	checksum de %s não confere	контрольная сумма %s не совпадает
no_arch	no Linux build for %s yet	还没有适用于 %s 的 Linux 版本	還沒有適用於 %s 的 Linux 版本	%s 用の Linux ビルドはまだありません	%s용 Linux 빌드는 아직 없어요	todavía no hay versión de Linux para %s	pas encore de version Linux pour %s	noch kein Linux-Build für %s	ainda não há versão para Linux em %s	сборки для Linux на %s пока нет
bad_signature	the app's signature does not verify	App 的签名校验没有通过	App 的簽章驗證沒有通過	アプリの署名を検証できません	앱 서명을 확인할 수 없어요	la firma de la app no se puede verificar	la signature de l’app ne se vérifie pas	die Signatur der App lässt sich nicht prüfen	a assinatura do app não pôde ser verificada	подпись приложения не проходит проверку
no_app	the archive does not contain Mopsy.app	压缩包里没有 Mopsy.app	壓縮檔裡沒有 Mopsy.app	アーカイブに Mopsy.app が含まれていません	압축 파일에 Mopsy.app이 없어요	el archivo no contiene Mopsy.app	l’archive ne contient pas Mopsy.app	das Archiv enthält kein Mopsy.app	o arquivo não contém o Mopsy.app	в архиве нет Mopsy.app
MESSAGES
)

# The first supported language in what the system prefers: MOPSY_LANG, macOS's language list, then the locale variables.
pick_language() {
  local wanted=""
  if [ -n "${MOPSY_LANG:-}" ]; then wanted="$MOPSY_LANG"
  elif [ "$(uname -s)" = Darwin ]; then
    wanted=$(defaults read -g AppleLanguages 2>/dev/null | tr -d ' "(),' | grep -m1 . || true)
  fi
  [ -n "$wanted" ] || { wanted="${LANGUAGE:-}"; wanted="${wanted%%:*}"; }
  [ -n "$wanted" ] || wanted="${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}"
  wanted=$(printf '%s' "$wanted" | sed 's/\..*//; s/_/-/g' | tr '[:upper:]' '[:lower:]')
  case "$wanted" in
    zh-hant*|zh-tw*|zh-hk*|zh-mo*) echo zh-Hant ;;
    zh*) echo zh ;;
    pt*) echo pt-BR ;;
    ja*|ko*|es*|fr*|de*|ru*) echo "${wanted%%-*}" ;;
    *) echo en ;;
  esac
}
UI_LANG=$(pick_language)
COLUMN=$(( $(printf '%s\n' $LANGS | grep -nx "$UI_LANG" | cut -d: -f1) + 1 ))

# msg KEY [ARGS...]: the message in UI_LANG, with %s filled in order.
msg() {
  local key="$1"; shift
  local fmt
  fmt=$(printf '%s\n' "$MESSAGES" | awk -F'\t' -v k="$key" -v c="$COLUMN" '$1 == k { print ($c != "" ? $c : $2); exit }')
  [ -n "$fmt" ] || fmt="$key"
  # shellcheck disable=SC2059
  printf -- "$fmt" "$@"
}
say() { printf '%s\n' "$*"; }
die() { printf '✗ %s\n' "$*" >&2; exit 1; }

OS=$(uname -s)
case "$OS" in
  Darwin|Linux) ;;
  *) die "$(msg unsupported_os)" ;;
esac

quit_app() {
  [ "$LAUNCH" = 1 ] || return 0
  if pgrep -xq MopsyApp; then
    osascript -e 'tell application id "io.github.bradzhone.mopsy" to quit' >/dev/null 2>&1 || pkill -x MopsyApp || true
    for _ in $(seq 1 20); do pgrep -xq MopsyApp || break; sleep 0.2; done
  fi
}

# Only removes links that point into a Mopsy app bundle, never a file the user put there.
remove_link() {
  if [ -L "$1" ] && readlink "$1" | grep -q "Mopsy.app/"; then rm -f "$1"; fi
}

# Downloads a release file and its .sha256 into $TMP, and checks one against the other.
fetch() {
  curl -fsSL "$BASE/$1" -o "$TMP/$1" || die "$(msg dl_failed "$BASE/$1")"
  curl -fsSL "$BASE/$1.sha256" -o "$TMP/$1.sha256" || die "$(msg dl_failed "$BASE/$1.sha256")"
  EXPECTED=$(awk '{print $1}' "$TMP/$1.sha256")
  ACTUAL=$(sha256sum "$TMP/$1" | awk '{print $1}')
  [ -n "$EXPECTED" ] && [ "$EXPECTED" = "$ACTUAL" ] || die "$(msg checksum "$1")"
}

# The command that installs GTK 4 on this distribution. The installer never installs it itself.
gtk_hint() {
  if command -v apt-get >/dev/null 2>&1; then echo "sudo apt install libgtk-4-1"
  elif command -v dnf >/dev/null 2>&1; then echo "sudo dnf install gtk4"
  elif command -v pacman >/dev/null 2>&1; then echo "sudo pacman -S gtk4"
  elif command -v zypper >/dev/null 2>&1; then echo "sudo zypper install libgtk-4-1"
  else echo "install GTK 4 (libgtk-4.so.1) with your package manager"
  fi
}

# Linux: the command-line tool (with the tray, MCP server and assistant), installed to --prefix; in a desktop
# session, optionally mopsy-desktop too, the panel window that links GTK 4.
if [ "$OS" = Linux ]; then
  if [ "$UNINSTALL" = 1 ]; then
    # The app-menu entry and login item first, while mopsy is still there to remove them.
    [ -x "$PREFIX/mopsy" ] && "$PREFIX/mopsy" tray --uninstall >/dev/null 2>&1 || true
    rm -f "$PREFIX/mopsy" "$PREFIX/mopsy-desktop"
    say "$(msg removed_linux)"
    exit 0
  fi
  if [ "$DESKTOP" = ask ]; then
    DESKTOP=no
    # Only in a desktop session, and only when someone can answer (piped from curl, stdin is the script).
    if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && [ -t 1 ] && [ -r /dev/tty ]; then
      msg ask_desktop
      read -r answer < /dev/tty || answer=""
      case "$answer" in [yY]*) DESKTOP=yes ;; esac
    fi
  fi
  case "$(uname -m)" in
    x86_64|amd64) ARCH=x86_64 ;;
    aarch64|arm64) ARCH=aarch64 ;;
    *) die "$(msg no_arch "$(uname -m)")" ;;
  esac
  if [ -z "$VERSION" ]; then
    TAG=$(curl -fsSL --max-time 30 "https://api.github.com/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)
    VERSION="${TAG#v}"
    [ -n "$VERSION" ] || die "$(msg no_release "$REPO")"
  fi
  TGZ="mopsy-$VERSION-linux-$ARCH.tar.gz"
  BASE="${MOPSY_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/v$VERSION}"
  TMP=$(mktemp -d "${TMPDIR:-/tmp}/mopsy-install.XXXXXX")
  trap 'rm -rf "$TMP"' EXIT
  say "$(msg dl_cli "$VERSION" "$ARCH")"
  fetch "$TGZ"
  tar -xzf "$TMP/$TGZ" -C "$TMP"
  mkdir -p "$PREFIX"
  install -m 0755 "$TMP/mopsy" "$PREFIX/mopsy"
  say "$(msg installed mopsy "$VERSION" "$PREFIX/mopsy")"
  if [ "$DESKTOP" = yes ]; then
    DTGZ="mopsy-desktop-$VERSION-linux-$ARCH.tar.gz"
    say "$(msg dl_desktop "$VERSION")"
    fetch "$DTGZ"
    mkdir -p "$TMP/desktop"
    tar -xzf "$TMP/$DTGZ" -C "$TMP/desktop"
    install -m 0755 "$TMP/desktop/mopsy-desktop" "$PREFIX/mopsy-desktop"
    say "$(msg installed mopsy-desktop "$VERSION" "$PREFIX/mopsy-desktop")"
    if ldd "$PREFIX/mopsy-desktop" 2>/dev/null | grep -q "not found"; then
      say "$(msg need_gtk)"
      say "  $(gtk_hint)"
      say "$(msg until_gtk)"
    fi
    # The app-menu entry, and the tray at login; a left click on its icon then opens the panel window.
    "$PREFIX/mopsy" tray --install --autostart
    if [ "$LAUNCH" = 1 ]; then
      nohup "$PREFIX/mopsy" tray --no-open >/dev/null 2>&1 &
      say "$(msg tray_started)"
    fi
  fi
  case ":$PATH:" in *":$PREFIX:"*) ;; *) say "$(msg add_path "$PREFIX")" ;; esac
  say "$(msg try)"
  exit 0
fi

if [ "$UNINSTALL" = 1 ]; then
  quit_app
  remove_link "$PREFIX/mopsy"
  rm -rf "$APPS/Mopsy.app"
  # The login item is only removed if it launches the copy being uninstalled.
  AGENT="$HOME/Library/LaunchAgents/io.github.bradzhone.mopsy.plist"
  if [ -f "$AGENT" ] && grep -qF "$APPS/Mopsy.app" "$AGENT"; then
    launchctl bootout "gui/$(id -u)" "$AGENT" >/dev/null 2>&1 || true
    rm -f "$AGENT"
  fi
  say "$(msg removed_mac)"
  exit 0
fi

if [ -z "$VERSION" ]; then
  # The latest release's tag, from the GitHub API (some networks block github.com but not the API).
  TAG=$(curl -fsSL --max-time 30 "https://api.github.com/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)
  VERSION="${TAG#v}"
  [ -n "$VERSION" ] && [ "$VERSION" != "latest" ] || die "$(msg no_release "$REPO")"
fi

ZIP="Mopsy-$VERSION.zip"
BASE="${MOPSY_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/v$VERSION}"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/mopsy-install.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

say "$(msg dl_mac "$VERSION")"
curl -fsSL "$BASE/$ZIP" -o "$TMP/$ZIP" || die "$(msg dl_failed "$BASE/$ZIP")"
curl -fsSL "$BASE/$ZIP.sha256" -o "$TMP/$ZIP.sha256" || die "$(msg dl_failed "$BASE/$ZIP.sha256")"
EXPECTED=$(awk '{print $1}' "$TMP/$ZIP.sha256")
ACTUAL=$(shasum -a 256 "$TMP/$ZIP" | awk '{print $1}')
[ -n "$EXPECTED" ] && [ "$EXPECTED" = "$ACTUAL" ] || die "$(msg checksum "$ZIP") ($EXPECTED ≠ $ACTUAL)"

ditto -x -k "$TMP/$ZIP" "$TMP/unpacked"
[ -d "$TMP/unpacked/Mopsy.app" ] || die "$(msg no_app)"
# Downloaded with curl, so there is no quarantine flag; the app is ad-hoc signed, not notarized.
codesign --verify --strict "$TMP/unpacked/Mopsy.app" || die "$(msg bad_signature)"

quit_app
mkdir -p "$APPS" "$PREFIX"
rm -rf "$APPS/Mopsy.app"
ditto "$TMP/unpacked/Mopsy.app" "$APPS/Mopsy.app"
for name in mopsy; do
  if [ -e "$PREFIX/$name" ] && [ ! -L "$PREFIX/$name" ]; then
    say "$(msg skip_link "$PREFIX/$name")"
  else
    ln -sf "$APPS/Mopsy.app/Contents/Resources/mopsy" "$PREFIX/$name"
  fi
done
[ "$LAUNCH" = 1 ] && open "$APPS/Mopsy.app"

say "$(msg installed Mopsy "$VERSION" "$APPS/Mopsy.app")"
case ":$PATH:" in *":$PREFIX:"*) ;; *) say "$(msg add_path "$PREFIX")" ;; esac
say "$(msg try)"
