<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy 로고">

# Mopsy

**컴퓨터가 왜 느린지 알아보고, 안전하게 메모리를 되찾으세요.**<br>
남은 개발 서버, 고아 MCP 서버, AI 에이전트의 백그라운드 작업, 폭주하는 작업까지: 찾아내고, 설명하고, 정리해요.

**macOS** 메뉴 막대 앱 · **Linux** 트레이 아이콘과 패널 창 · **Windows** 트레이 아이콘과 플라이아웃 · 세 시스템 모두에서
쓰는 `mopsy` 명령 하나(서버 포함)

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#설치)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="macOS 메뉴 막대의 Mopsy 패널">

</div>

## 기능

- **도구 세 개 대신 무료 도구 하나.** 작업 관리자, 리소스 모니터, `kill -9`를 조합해서 하던 일을 메뉴 막대나 트레이에서
  클릭 한 번으로 할 수 있어요. 게다가 그 어떤 도구와도 달리 AI 에이전트와 컨테이너를 알아요.
- **왜 느린지 알려 줘요.** 메모리가 부족할 때 실제로 컴퓨터를 멈추게 하는 **페이징 속도**를 보여 주고, 그 원인이 되는
  실행 중인 작업을 짚어 줘요.
- **AI 도구를 알아요.** Claude Code, Codex, Gemini CLI, Cursor, ZCode 세션마다 메모리와 MCP 서버를 확인할 수 있어요.
  유휴 상태의 Ollama / LM Studio 모델은 클릭 한 번으로 언로드해요. 잔여 프로세스는 그것을 시작한 에이전트까지 추적해요.
- **아무도 쓰지 않는 것을 정리해요.** 부모 프로세스가 종료된 개발 서버, 테스트 실행기, MCP 서버, headless 브라우저.
  AI 에이전트의 백그라운드 작업, 오래된 앱 도우미, 그리고 Mac에서는 오래 실행되는 `caffeinate`도 포함돼요.
- **종료 대신 일시 정지.** 무거운 빌드나 인덱싱을 클릭 한 번으로 멈추고, 진행 상황을 잃지 않고 나중에 재개해요.
- **처음부터 안전하게 설계했어요.** 먼저 미리 보기부터 해요. 신호를 보낼 때마다 프로세스의 신원을 확인하고, 다시 시작할 수
  있는 기록을 남기며, 시스템이나 다른 사용자의 프로세스는 절대 건드리지 않아요.
- **모든 서버를 한 페이지에서.** SSH로 기기를 한 번만 추가하면 모든 기기를 나란히 보면서 어느 기기에서든 작업할 수 있어요.
  열어야 할 포트도, 복사할 토큰도 없어요.
- **에이전트와 대화해요(MCP).** `mopsy mcp`를 쓰면 Claude Code, Codex, Cursor가 무거운 작업 전에 메모리 여유를 확인하고,
  실행하는 작업을 등록하고, 정리를 요청할 수 있어요. 허용한 범위를 넘는 작업은 Mopsy 패널에서 ‘승인’을 기다려요.
  에이전트가 대신 확인할 수는 없어요.
- **내 모델로 쓰는 어시스턴트(선택 사항).** OpenAI 또는 Anthropic 형식의 API(또는 로컬 Ollama / LM Studio)를 연결한 뒤
  `mopsy ask`나 Mac 패널에서 “왜 느릴까?”라고 물어보세요. 에이전트와 같은 한도 안에서 작업하며, 비밀 정보를 평문으로
  보관하지 않아요.
- **10개 언어를 지원**하고 시스템 언어를 따라가요. **확장을 염두에 뒀어요:** 모든 기능이 플러그인이고, 하나의 안전 검사를
  거쳐요.

## 시스템별 지원 기능

| | macOS 13+ | Linux (x86_64, aarch64) | Windows (x64) |
| --- | --- | --- | --- |
| 패널 | 메뉴 막대 앱 | 트레이 아이콘 + `mopsy-desktop` 창 | 트레이 아이콘 + 플라이아웃 |
| 잔여 항목, 실행 중인 작업, 메모리순 앱, AI 세션, 로컬 모델 | ✓ | ✓ | ✓ |
| 페이징 속도와 ‘무엇이 느리게 하는지’ | ✓ | ✓ | 메모리 부하(페이징 속도 없음) |
| 컨테이너(Docker, OrbStack, Colima) | ✓ | ✓ | 아직 지원 안 함 |
| VM과 개발 서비스(Homebrew 서비스, 시뮬레이터…) | ✓ | – | – |
| 개발자 캐시 | ✓ | ✓ | 자체 정리 명령이 있는 것만 |
| 설정 | 설정 창 또는 `mopsy config` | `mopsy config` | `mopsy config` |
| 내장 어시스턴트 | 패널과 `mopsy ask` | `mopsy ask` | `mopsy ask` |
| CLI, MCP 서버, SSH로 연결한 서버, 웹 패널 | ✓ | ✓ | ✓ |

## 설치

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# 또는 설치 스크립트(다운로드의 SHA-256을 검증해요)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

설치가 끝나면 메뉴 막대 앱이 바로 시작되고, `mopsy`는 `~/.local/bin`에 링크돼요. 릴리스 빌드는 ad-hoc 서명이며 공증되지
않았어요. macOS가 첫 실행을 막으면 시스템 설정 → 개인정보 보호 및 보안을 열고 **그래도 열기**를 클릭하세요.

**Linux**

```bash
# mopsy 명령을 ~/.local/bin에 설치해요. --desktop을 붙이면 mopsy-desktop(패널 창), 앱 메뉴 항목,
# 로그인할 때 트레이 시작이 추가돼요. 붙이지 않고 터미널에서 실행하면 스크립트가 물어봐요.
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

서버에서는 `--desktop`을 빼세요. `mopsy`는 데스크톱 라이브러리가 필요 없는 정적 바이너리 하나예요. `mopsy-desktop`은
GTK 4에 링크되므로 `mopsy-desktop-<version>-linux-<arch>.tar.gz` 또는 `.deb`로 따로 제공돼요
(`sudo apt install ./mopsy-desktop_<version>_amd64.deb`를 쓰면 GTK 4도 함께 설치돼요). GTK 4가 없으면 스크립트는 설치
명령을 출력할 뿐, 직접 설치하지는 않아요.

**Windows(x64)**

```powershell
# PowerShell에서: 최신 릴리스를 다운로드하고 SHA-256을 확인한 뒤 대신 설치해 줘요(관리자 권한 필요 없음)
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

또는 [Releases](https://github.com/BradZhone/mopsy/releases/latest)에서 `mopsy-<version>-windows-x86_64.zip`을
다운로드하고 압축을 푼 다음 `mopsy.exe`를 더블클릭하세요. 어느 방법이든 Mopsy는 `%LOCALAPPDATA%\Programs\Mopsy`에
설치되고, `PATH`와 시작 메뉴에 추가되며, 지금 바로 그리고 로그인할 때마다 알림 영역에 나타나요. `mopsy remove --yes`로
모두 되돌릴 수 있어요.

**소스에서 빌드:** Mac에서는(Swift 명령줄 도구만 있으면 되고, Xcode는 필요 없어요)
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`를 실행하세요. Swift 6.1이 있는
Linux에서는 `swift build -c release --product mopsy`를 실행한 뒤 `.build/release/mopsy`를 `PATH`에 있는 곳으로
복사하세요(패널 창은 [CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)를 참고하세요).

## 사용해 보기

```bash
mopsy sweep          # 미리 보기: 정리할 수 있는 항목과 차지하는 메모리
mopsy sweep --yes    # 정리한 뒤 한 줄 요약 출력
mopsy history        # 무엇을 언제 정리했는지
mopsy status         # 메모리, 스왑, 페이징, 가장 많이 사용하는 항목
mopsy                # 터미널에서: 모든 기능을 담은 작은 메뉴
```

그다음 패널을 여세요. 메뉴 막대의 Mopsy(Mac)나 트레이 아이콘(Linux, Windows)을 클릭하면 돼요. 어느 패널이든 메모리,
스왑, 페이징을 진단과 함께 보여 주고, 승인하거나 거부할 에이전트의 요청, 하나씩 또는 한꺼번에 정리할 잔여 항목, 일시
정지하거나 재개하거나 종료할 실행 중인 작업, 메모리순 앱, AI 세션과 로컬 모델, 컨테이너, 개발자 캐시, 그리고 서버까지
보여 줘요. 되돌릴 수 있는 수준을 넘는 작업은 먼저 물어봐요.

가상의 데이터로 먼저 둘러보려면 `mopsy panel --demo`(모든 시스템, 브라우저에서), Linux에서는 `mopsy-desktop --demo`,
Windows에서는 `mopsy tray --demo`를 실행하세요.

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: 잔여 프로세스 네 개를 나열하는 미리 보기와 정리(가상의 데모 데이터)">

## Mac에서

Mopsy는 메뉴 막대에 있어요. 메모리만 보여 줄 수도 있고 스왑과 CPU까지 보여 줄 수도 있으며, MacBook의 노치 옆에도 들어가는
간결한 두 줄 스타일도 있어요.

<img src="docs/images/menubar.png" width="320" alt="메뉴 막대 아이콘 스타일: 메모리만, 또는 메모리, 스왑, CPU를 두 줄로">

패널의 톱니바퀴를 누르면 설정이 열려요. 탭은 일반, 규칙, 보호, 알림, 플러그인, AI, 서버, 기록이에요. 로그인할 때 시작하는
옵션은 일반에 있어요.

- **아이콘이 보이지 않나요?** 메뉴 막대 아이콘이 많으면 macOS는 노치 옆에 들어가지 않는 아이콘을 숨겨요. Mopsy를 다시
  열면(Spotlight, 또는 Finder에서 더블 클릭) 같은 패널을 창으로 보여 주고, 공간을 확보하는 방법도 알려 줘요. 아이콘이
  나타나면 ⌘ 키를 누른 채 원하는 위치로 드래그하세요.
- 알림은 선택 사항이에요. 알림이 없어도 메뉴 막대의 ⚠ 개수로 확인이 필요한 항목을 알 수 있어요.

## Linux에서

`mopsy tray`는 Mopsy를 시스템 트레이에 넣어요. 아이콘은 메모리 사용량을 백분율로 보여 주고, 압력에 따라 색이 바뀌어요
(초록, 주황, 빨강). 마우스를 올리면 스왑과 페이징이 보여요. 왼쪽 클릭하면 아이콘 옆에 패널이 네이티브 창으로 열려요. 밝은
스타일이나 어두운 스타일을 따르고, 다른 곳을 클릭하거나 Esc를 누르면 닫히며, 닫힌 뒤에는 메모리에 아무것도 남기지 않아요.
오른쪽 클릭하면 일상적인 작업을 위한 메뉴가 열려요. 에이전트의 요청 승인 또는 거부, 잔여 항목 정리, 실행 중인 작업의 일시
정지와 재개예요. mopsy-desktop이 없으면 어느 쪽을 클릭하든 메뉴가 열리고, 전체 패널은 브라우저에서 열려요.

```bash
mopsy tray                  # 트레이 아이콘. 다시 실행하면 전체 패널이 열려요
mopsy tray --install        # 앱 메뉴에 Mopsy 추가(--autostart: 로그인할 때 트레이 시작)
mopsy tray --stop           # 중지
mopsy config                # 모든 설정: 언어, 에이전트 권한, 어시스턴트, …
```

StatusNotifierItem 트레이가 있는 데스크톱이 필요해요. KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, 그리고
"AppIndicator and KStatusNotifierItem Support" 확장 프로그램을 쓰는 GNOME(Ubuntu는 기본으로 켜져 있어요)이에요. 트레이가
없으면 `mopsy tray`가 알려 주고, 알림은 계속 작동하며, 트레이가 나타나는 즉시 아이콘을 보여 줘요. X11에서는 패널 창이
아이콘 바로 옆에 열려요. Wayland에서는 앱이 자기 창의 위치를 정할 수 없어서 데스크톱이 위치를 정하고(GNOME은 화면 가운데에
둬요), 창이 다른 창 위에 머물지 않을 수도 있어요. `MOPSY_DESKTOP=off`로 설정하면 패널 창 대신 메뉴와 웹 패널을 써요.

설정은 `~/.local/share/mopsy`, 기록은 `~/.local/state/mopsy`(또는 `XDG_DATA_HOME`과 `XDG_STATE_HOME` 아래)에 있어요.
디스크 캐시는 freedesktop 휴지통으로 옮겨요.

## Windows에서

`mopsy tray`는 알림 영역에 아이콘을 두고, 메모리 사용량을 백분율로 보여 주며 압력에 따라 색을 바꿔요. 마우스를 올리면
페이징 파일과 페이징이 보여요. 클릭하면 Windows 기본 볼륨·네트워크 플라이아웃 같은 플라이아웃이 열리고, 다른 패널과 같은
섹션을 보여 줘요. 다시 시작해야 하거나 데이터를 잃을 수 있는 작업은 실행하기 전에 그 자리에서 한 번 더 물어봐요. 아이콘을
오른쪽 클릭하면 일상적인 작업 메뉴가 열리고, 에이전트가 승인을 요청하면 Mopsy가 알림을 보여 줘요. Direct2D로 그려지고,
따로 설치할 것이 없으며, 플라이아웃이 닫혀 있는 동안에는 그리기 리소스를 해제해요.

```powershell
mopsy tray --install # 로그인할 때 시작(--uninstall로 해제, --stop으로 중지)
mopsy sweep          # 미리 보기, 어디서나 같아요
mopsy mcp config     # Claude Code, Codex, Cursor 연결
```

설정은 `%APPDATA%\Mopsy`, 기록은 `%LOCALAPPDATA%\Mopsy\Logs`에 있어요. 잔여 프로세스는 그것을 시작한 에이전트까지
추적하지만, 관리자 권한으로 실행되는 프로세스는 Windows가 Mopsy의 읽기를 허용하지 않아 예외예요. 그 밖의 차이는
[Windows](docs/ARCHITECTURE.md#windows)에 정리되어 있어요.

## 서버를 한곳에서

기기마다 한 번만 추가하면 모두 나란히 보면서 어느 기기에서든 작업할 수 있어요(가상의 데모 데이터).

<img src="docs/images/web-servers.png" width="640" alt="Mopsy 패널 개요: 이 컴퓨터와 서버 세 대의 메모리, 압력, 잔여 항목, 대기 중인 요청">

```bash
mopsy remote add gpu-box me@10.0.0.8   # ~/.ssh/config의 Host도 쓸 수 있어요
mopsy remote install gpu-box           # 아직 mopsy가 없다면(먼저 물어봐요)
mopsy remote                           # 모든 기기를 한 줄씩
mopsy panel                            # 같은 개요를 브라우저에서. 서버도 여기서 추가할 수 있어요
```

Mac의 설정 → 서버, Linux 창, Windows 플라이아웃에서도 같은 목록을 보여 줘요. Mopsy는 SSH 설정과 키를 사용하며 암호를
묻지 않아요. 서버에서는 SSH 세션 안에서 `mopsy serve --stdio`를 실행할 뿐이라, 포트에서 수신 대기하는 것도 없고 복사할
토큰도 없어요. 웹 패널은 127.0.0.1에서만 실행되고 시작할 때마다 새 토큰을 쓰기 때문에, 다른 프로그램이나 웹 페이지는
웹 패널을 사용할 수 없어요.

## AI 에이전트와 함께

가장 쉬운 방법은 다음 문장을 AI 에이전트(Claude Code, Codex, Cursor, Windsurf, Gemini CLI, ZCode)에게 복사해 보내는
거예요. 필요하면 Mopsy를 설치하고 자기 자신에게 연결해요.

> Mopsy가 설치되어 있지 않으면 설치해 주세요(https://github.com/BradZhone/mopsy). 설치 프로그램을 실행하기 전에는
> 먼저 저에게 물어봐 주세요. macOS나 Linux에서는 `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`,
> Windows에서는 PowerShell에서 `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`를 쓰면 돼요.
> 그다음 `mopsy mcp install --yes --only <어떤 에이전트인지>`를 실행하고(`mopsy`를 아직 찾을 수 없다면
> `~/.local/bin/mopsy`, Windows에서는 `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe`에 있어요), 다시 시작해 달라고 저에게
> 말해 준 뒤, Mopsy의 status 도구가 작동하는지 확인해 주세요.

Mopsy가 이미 설치되어 있나요? Mac에서는 설정 → AI에 이 사본의 경로가 들어간 같은 문장이 복사할 수 있게 준비되어 있고,
`mopsy mcp prompt`는 어디서든 그 문장을 출력해요. 직접 하려면 `mopsy mcp install`이 이 컴퓨터에서 찾은 모든 에이전트를
설정해요. 에이전트에 자체 `mcp add` 명령이 있으면 그것을 쓰고, 없으면 설정 파일을 백업한 뒤 항목을 하나 추가해요.
`mopsy mcp config`는 수동 설정 단계를 출력해요.

그다음 *“내 컴퓨터는 왜 느릴까?”*라고 묻거나, 큰 빌드 전에 `can_start`를 호출하라고 알려 주세요. 에이전트가 묻지 않고 할
수 있는 작업은 Mac의 설정 → AI에서, 또는 `mopsy config agent.autonomy 0|1|2`로 정해요. MCP가 없어도 에이전트는 CLI를
쓸 수 있어요. [llms.txt](llms.txt)는 에이전트에게 읽기 전용을 지키고, 무엇이든 정리하기 전에 먼저 물어보라고 안내해요.

**Mopsy가 에이전트들을 조율해요.** 에이전트 세션(Claude Code, Codex 또는 ZCode 창 하나)은 각자의 프로세스로 구분되기
때문에 Mopsy가 각 세션과 대화할 수 있어요.

- **무거운 작업 전에.** Claude Code와 Codex의 경우 `mopsy mcp install`이 Mopsy의 hook도 설치해요(`--no-hooks`는 설치하지
  않고, `mopsy hook remove`는 제거해요). 메모리가 거의 바닥났을 때 에이전트가 빌드, 테스트, 번들러, 컨테이너, 로컬
  모델을 실행하려고 하면 Mopsy는 설정 → AI에서(또는 `mopsy config steward.mode`로) 고른 대로 처리해요. `remind`는
  실행하게 두고 메모리가 빠듯하다고 에이전트에게 알려요. 기본값인 `hold`는 명령을 보류하고 그 이유를 에이전트에게
  알려요. `free`는 먼저 메모리를 확보하지만, 에이전트에게 허용된 범위 안에서만 해요: 낮은 우선순위 작업을 일시 정지하고
  유휴 모델을 언로드해요. 일반 명령은 몇 밀리초 만에 통과해요.
- **다시 여유가 생기면** 보류된 에이전트는 다음 hook이나 Mopsy 도구 호출 때 그 사실을 전달받아요. Mopsy를 채널로 지정해
  시작한 Claude Code(`--dangerously-load-development-channels server:mopsy`, 채널이 미리 보기인 동안)에서는 에이전트가
  유휴 상태여도 메시지가 바로 도착해요.
- **나 또는 어시스턴트가 보내는 메시지.** 세션에 메시지를 남길 수 있어요. 어시스턴트 창의 ‘에이전트 조율’ 화면에서,
  `mopsy steward tell N "…"`로, 또는 어시스턴트에게 부탁해서(“Codex 세션에 테스트를 잠시 미루라고 전해 줘”) 남기면 돼요.
  `mopsy steward`는 세션 목록과 Mopsy가 최근에 한 일을 보여 줘요.

<img src="docs/images/coordination.png" width="640" alt="어시스턴트 창의 ‘에이전트 조율’ 화면: 실행 중인 에이전트 세션과 각각의 ‘메시지…’ 버튼, Mopsy의 최근 결정(가상의 데모 데이터)">

**내장 어시스턴트**는 내 모델을 사용하고 채팅처럼 동작해요. 먼저 컴퓨터 상태를 살펴보고, 답변은 스트리밍으로 바로바로
보여 주며, 추천하는 작업은 버튼(또는 `mopsy act` 명령)으로 만들어 줘요. 이 버튼은 직접 눌렀을 때만, 패널과 같은 확인을
거쳐 실행돼요. 대화가 저장되기 때문에 이어서 물어봐도 맥락을 기억해요. Mac에서는 전용 창이 있어요. 패널에서 묻거나, 그
옆의 채팅 아이콘을 클릭하세요(가상의 데모 데이터).

<img src="docs/images/assistant.png" width="640" alt="어시스턴트 창: Mac이 느린 이유에 대한 답변과, 제안한 작업을 위한 ‘일시 정지’, ‘종료’, ‘언로드’ 버튼">

Mac에서는 설정 → AI에서 설정하고, Linux와 Windows에서는 다음과 같이 해요.

```bash
mopsy config assistant.format openai            # 또는 anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # 키는 프롬프트에 입력하거나 파이프로 전달해요. settings.json에는 저장하지 않아요
mopsy config assistant.enabled on
mopsy ask                                       # 대화 모드: /do N은 제안을 실행, /new는 새로 시작
mopsy ask "why is it slow?"                     # 질문 하나만; -c는 지난 대화를 이어 가고, --steps는 도구 호출을 보여 줘요
```

키는 Mopsy가 직접, 소유자만 읽을 수 있는 파일에 이 컴퓨터용으로 암호화해 보관해요(복사해도 다른 컴퓨터에서는 열 수 없어요).
비밀번호를 묻는 일도 없어요. 하루 토큰 사용량에는 상한이 있어요 (`mopsy config assistant.daily-tokens 2m`, 또는 `unlimited`).

## 안전

| | |
| --- | --- |
| **먼저 미리 보기** | `mopsy sweep`은 목록만 보여 줘요. `--yes`를 붙이거나 패널에서 ‘정리’를 클릭하기 전에는 아무것도 종료하지 않아요. |
| **PID 혼동 없음** | 모든 신호는 `pid + 시작 시각` 신원을 대상으로 하며, 보내기 직전에 다시 확인해요. 재사용된 PID를 잘못 건드리는 일은 없어요. |
| **트리 전체를 빠짐없이** | 프로세스 트리를 정지하고, 다시 스캔하고, 종료를 요청한 뒤에야 강제 종료해요. 유예 시간 동안 fork된 하위 프로세스도 잡아내요. |
| **사용 중이면 손대지 않아요** | 열린 연결, CPU 활동, 최근 로그 기록, 막 시작된 상태 중 하나라도 있으면 정리 대상에서 빠져요. |
| **절대 건드리지 않는 것** | tmux와 screen 세션, 시스템이 실행하는 서비스(launchd 작업, systemd 서비스), 열려 있는 앱, 보호 패턴, root나 다른 사용자의 프로세스. |
| **자동화는 직접 켜야 해요** | 규칙의 기본값은 *묻기*예요. *자동* 규칙은 섀도 모드로 시작하고, 가장 확실한 발견에만 작동하며, 횟수 제한이 있어요. |
| **모든 것에 하나의 관문** | 패널, CLI, AI 에이전트 모두 같은 `ActionBroker`를 거쳐요. 에이전트가 대신 확인할 수는 없어요. |
| **기록** | 모든 작업은 소유자만 읽을 수 있는 `journal.jsonl`(Mac에서는 `~/Library/Logs/Mopsy`)에 기록돼요. 잔여 항목은 기록에서 다시 시작할 수 있어요. |

프로세스를 어떻게 판단하는지는 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged)에서 단계별로
설명해요.

## 명령줄

```bash
mopsy resources --json            # 잔여 항목, 실행 중인 작업, 앱, 컨테이너와 각 작업 및 위험 단계
mopsy act <resource-id> end --yes # 패널과 같은 검사
mopsy plugins                     # 설치된 플러그인과 선언한 기능
mopsy docker                      # 컨테이너: 메모리, CPU, 유휴 상태, x86 에뮬레이션
mopsy disk                        # Mopsy가 정리할 수 있는 개발자 캐시
mopsy config [KEY [VALUE]]        # 설정, 예: mopsy config language ko
mopsy update                      # 최신 릴리스로 업데이트(Homebrew: brew upgrade --cask mopsy)
mopsy --help                      # 그 밖의 모든 것
```

패널, CLI, MCP 서버는 설정 파일 하나를 공유하므로, 한곳에서 바꾸면 다른 곳에도 반영돼요.

**10개 언어 지원:** English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português, Русский. Mopsy와
설치 스크립트는 시스템 언어를 따라가요. Mac에서는 설정 → 일반에서 바꾸거나, `mopsy config language ko`로 바꾸거나, 실행할
때마다 `mopsy --lang ko`로 지정할 수 있어요.

## 로드맵

- **Windows**: Docker Desktop(이름 있는 파이프 사용)과 디스크 캐시를 휴지통으로 정리하기.
- **서명 및 공증된 Mac 빌드**: Apple Developer 계정이 생기면, 이어서 제자리 업데이트도 지원해요.

아이디어와 투표는 [Discussions](https://github.com/BradZhone/mopsy/discussions)에서 환영해요. 릴리스마다 무엇이
바뀌었는지, 다음 릴리스에 무엇이 준비되어 있는지는 [CHANGELOG.md](CHANGELOG.md)에서 볼 수 있어요.

## 기여하기

플러그인이 가장 쉬운 시작점이에요. JSON 팩이나 아무 언어로 쓴 작은 스크립트면 충분하고, 다시 빌드할 필요도 없어요.
[docs/PLUGINS.md](docs/PLUGINS.md)에서 세 가지 종류를 모두 설명하고, [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)에서
각 부분이 어떻게 맞물리는지 보여 줘요. [CONTRIBUTING.md](CONTRIBUTING.md)와 [행동 강령](CODE_OF_CONDUCT.md)을 읽어 주세요.
보안 문제는 [SECURITY.md](SECURITY.md)에 설명된 대로 비공개로 알려 주세요.

## 응원하기

Mopsy가 컴퓨터가 숨기고 있던 것을 찾아냈다면, ⭐ 하나가 다른 사람들이 Mopsy를 찾는 데 도움이 돼요.
`mopsy sweep` 결과 스크린샷을 공유해 주시면 더 큰 도움이 돼요.

## 라이선스

[MIT](LICENSE). 이름과 로고는 공식 빌드를 나타내요. [TRADEMARK.md](TRADEMARK.md)를 참고하세요.
