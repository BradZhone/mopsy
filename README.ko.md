<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy 로고">

# Mopsy

**Mac이 왜 느린지 알아보고, 안전하게 메모리를 되찾으세요.**<br>
남은 개발 서버, 고아 MCP 서버, AI 에이전트의 백그라운드 작업, 폭주하는 작업까지: 찾아내고, 설명하고, 정리해요.

**macOS** · **Linux**(명령줄, 웹 패널, 트레이 아이콘) · **Windows**(명령줄, 웹 패널, 트레이 아이콘)

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#빠른-시작)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="Mopsy 메뉴 막대 패널">

</div>

## 기능

- **도구 세 개 대신 무료 도구 하나.** 활성 상태 보기, iStat Menus, `kill -9`를 조합해서 하던 일을 메뉴 막대에서 할 수 있어요.
  게다가 그 어떤 도구와도 달리 AI 에이전트와 컨테이너를 알아요.
- **왜 느린지 알려 줘요.** 메모리가 부족할 때 실제로 Mac을 멈추게 하는 **페이징 속도**를 보여 주고, 그 원인이 되는 실행 중인
  작업을 짚어 줘요.
- **AI 도구를 알아요.** Claude Code, Codex, Gemini CLI, Cursor, ZCode 세션마다 메모리와 MCP 서버를 확인할 수 있어요.
  유휴 상태의 Ollama / LM Studio 모델은 클릭 한 번으로 언로드해요. 잔여 프로세스는 그것을 시작한 에이전트까지 추적해요.
- **아무도 쓰지 않는 것을 정리해요.** 부모 프로세스가 종료된 개발 서버, 테스트 실행기, MCP 서버, headless 브라우저.
  AI 에이전트의 백그라운드 작업, 오래된 앱 도우미, 오래 실행되는 `caffeinate`도 포함돼요.
- **종료 대신 일시 정지.** 무거운 빌드나 인덱싱을 클릭 한 번으로 멈추고, 진행 상황을 잃지 않고 나중에 재개해요.
- **처음부터 안전하게 설계했어요.** 먼저 미리 보기부터 해요. 신호를 보낼 때마다 프로세스의 신원을 확인하고, 다시 시작할 수 있는
  기록을 남기며, 시스템이나 다른 사용자의 프로세스는 절대 건드리지 않아요.
- **에이전트와 대화해요(MCP).** `mopsy mcp`를 쓰면 Claude Code, Codex, Cursor가 무거운 작업 전에 메모리 여유를 확인하고,
  실행하는 작업을 등록하고, 정리를 요청할 수 있어요. 허용한 범위를 넘는 작업은 메뉴 막대에서 ‘승인’을 기다려요.
  에이전트가 대신 확인할 수는 없어요.
- **내 모델로 쓰는 어시스턴트(선택 사항).** OpenAI 또는 Anthropic 형식의 API(또는 로컬 Ollama / LM Studio)를 연결하면
  패널이나 `mopsy ask`에서 “내 Mac은 왜 느릴까?”라고 물어볼 수 있어요. 에이전트와 같은 한도 안에서 작업하며, 비밀 정보를
  평문으로 보관하지 않아요.
- **확장을 염두에 뒀어요.** 모든 기능이 플러그인이고, 하나의 안전 검사를 거쳐요.

## 빠른 시작

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# 또는 설치 스크립트(다운로드의 SHA-256을 검증해요)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux: 같은 스크립트가 mopsy 명령(x86_64 또는 aarch64)을 ~/.local/bin에 설치해요
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# 또는 소스에서 빌드(Swift 명령줄 도구만 있으면 되고, Xcode는 필요 없어요)
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # 미리 보기: 정리할 수 있는 항목과 차지하는 메모리
mopsy sweep --yes    # 정리한 뒤 한 줄 요약 출력
mopsy history        # 무엇을 언제 정리했는지
```

설치가 끝나면 메뉴 막대 앱이 바로 시작돼요. 릴리스 빌드는 ad-hoc 서명이며 공증되지 않았어요. macOS가 첫 실행을 막으면
시스템 설정 → 개인정보 보호 및 보안을 열고 **그래도 열기**를 클릭하세요.

**AI 에이전트와 함께:** Mopsy를 MCP 서버로 연결하세요(정확한 명령은 `mopsy mcp config`가 출력해요). 예:

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

그다음 *“내 Mac은 왜 느릴까?”*라고 묻거나, 큰 빌드 전에 `can_start`를 호출하라고 알려 주세요. MCP가 없어도 에이전트는 CLI를
쓸 수 있어요. [llms.txt](llms.txt)는 에이전트에게 읽기 전용을 지키고, 무엇이든 정리하기 전에 먼저 물어보라고 안내해요.

**Linux에서:** `mopsy tray`는 Mopsy를 시스템 트레이에 넣어요. 아이콘은 메모리 사용량을 백분율로 보여 주고, 압력에 따라
색이 바뀌어요(초록, 주황, 빨강). 마우스를 올리면 스왑과 페이징이 보여요. 메뉴에서 일상적인 작업을 바로 할 수 있어요.
에이전트의 요청 승인 또는 거부(데이터를 잃을 수 있는 작업은 대신 패널을 열어요), 잔여 항목 정리, 실행 중인 작업의 일시 정지와
재개예요.

```bash
mopsy tray                  # 트레이 아이콘. 다시 실행하면 전체 패널이 열려요
mopsy tray --install        # 앱 메뉴에 Mopsy 추가(--autostart: 로그인할 때 트레이 시작)
mopsy tray --stop           # 중지
```

StatusNotifierItem 트레이가 있는 데스크톱이 필요해요. KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, 그리고
"AppIndicator and KStatusNotifierItem Support" 확장 프로그램을 설치한 GNOME(Ubuntu는 기본으로 켜져 있어요)이에요.
트레이가 없으면 `mopsy tray`가 알려 주고, 알림은 계속 작동하며, 트레이가 나타나는 즉시 아이콘을 보여 줘요.

**서버를 한곳에서:** 기기마다 한 번만 추가하면 모두 나란히 보면서 어느 기기에서든 작업할 수 있어요
(가상의 데모 데이터):

<img src="docs/images/web-servers.png" width="640" alt="Mopsy 패널 개요: 이 컴퓨터와 서버 세 대의 메모리, 압력, 잔여 항목, 대기 중인 요청">

```bash
mopsy remote add gpu-box me@10.0.0.8   # ~/.ssh/config의 Host도 쓸 수 있어요
mopsy remote install gpu-box           # 아직 mopsy가 없다면(먼저 물어봐요)
mopsy remote                           # 모든 기기를 한 줄씩
mopsy panel                            # 같은 개요를 브라우저에서. 서버도 여기서 추가할 수 있어요
```

Mopsy는 SSH 설정과 키를 사용하며 암호를 묻지 않아요. 서버에서는 SSH 세션 안에서 `mopsy serve --stdio`를 실행할 뿐이라,
포트에서 수신 대기하는 것도 없고 복사할 토큰도 없어요. 패널 자체는 127.0.0.1에서만 실행되고 시작할 때마다 새 토큰을 쓰기 때문에,
다른 프로그램이나 웹 페이지는 패널을 사용할 수 없어요.

**Windows(x64)에서:** [Releases](https://github.com/BradZhone/mopsy/releases/latest)에서
`mopsy-<version>-windows-x86_64.zip`을 다운로드하고(옆에 있는 `.sha256`으로 확인하세요), 압축을 풀어
`mopsy-<version>-windows-x86_64` 폴더를 `PATH`에 추가하세요(`mopsy.exe`에는 옆의 DLL이 필요해요). 그다음 PowerShell이나
Windows 터미널에서:

```powershell
mopsy tray           # 알림 영역에 Mopsy 표시
mopsy tray --install # 로그인할 때 시작(--uninstall로 해제, --stop으로 중지)
mopsy panel          # 브라우저에서 패널 열기
mopsy sweep          # 미리 보기, Mac과 같아요
mopsy mcp config     # Claude Code, Codex, Cursor 연결
```

`mopsy tray`는 알림 영역에 아이콘을 두고, 메모리 사용량을 백분율로 보여 주며 압력에 따라 색을 바꿔요. 마우스를 올리면
페이징 파일과 페이징이 보여요. 클릭하면 Windows 기본 볼륨·네트워크 플라이아웃 같은 플라이아웃이 열려요. 메모리, 페이징 파일과
CPU, PC를 느리게 하는 원인, 승인하거나 거부할 에이전트의 요청, 하나씩 또는 한꺼번에 종료할 잔여 항목, 일시 정지하거나 재개할
실행 중인 작업, 메모리순 앱, AI 세션과 로컬 모델, 개발자 캐시, 그리고 서버까지요. 다시 시작해야 하거나 데이터를 잃을 수 있는
작업은 실행하기 전에 그 자리에서 한 번 더 물어봐요. 아이콘을 오른쪽 클릭하면 일상적인 작업 메뉴가 열리고, 에이전트가 승인을
요청하면 Mopsy가 알림을 보여 줘요. Direct2D로 그려지고, 설치할 것이 없으며, 플라이아웃이 닫혀 있는 동안에는 그리기 리소스를
해제해요.

설정은 `%APPDATA%\Mopsy`, 기록은 `%LOCALAPPDATA%\Mopsy\Logs`에 있어요. 잔여 프로세스는 Mac에서처럼 그것을 시작한 에이전트까지
추적하지만, 관리자 권한으로 실행되는 프로세스는 Windows가 Mopsy의 읽기를 허용하지 않아 예외예요. 그 밖의 차이는
[Windows](docs/ARCHITECTURE.md#windows)에 정리되어 있어요.

## 안전

| | |
| --- | --- |
| **먼저 미리 보기** | `mopsy sweep`은 목록만 보여 줘요. `--yes`를 붙이거나 패널에서 ‘정리’를 클릭하기 전에는 아무것도 종료하지 않아요. |
| **PID 혼동 없음** | 모든 신호는 `pid + 시작 시각` 신원을 대상으로 하며, 보내기 직전에 다시 확인해요. 재사용된 PID를 잘못 건드리는 일은 없어요. |
| **트리 전체를 빠짐없이** | 프로세스 트리를 정지하고, 다시 스캔하고, 종료를 요청한(SIGTERM) 뒤에야 강제 종료해요. 유예 시간 동안 fork된 하위 프로세스도 잡아내요. |
| **사용 중이면 손대지 않아요** | 열린 연결, CPU 활동, 최근 로그 기록, 막 시작된 상태 중 하나라도 있으면 정리 대상에서 빠져요. |
| **절대 건드리지 않는 것** | tmux와 screen 세션, launchd 서비스, 열려 있는 앱, 보호 패턴, root나 다른 사용자의 프로세스. |
| **자동화는 직접 켜야 해요** | 규칙의 기본값은 *묻기*예요. *자동* 규칙은 섀도 모드로 시작하고, 가장 확실한 발견에만 작동하며, 횟수 제한이 있어요. |
| **모든 것에 하나의 관문** | 패널, CLI, AI 에이전트 모두 같은 `ActionBroker`를 거쳐요. 에이전트가 대신 확인할 수는 없어요. |
| **기록** | 모든 작업은 `~/Library/Logs/Mopsy/journal.jsonl`(소유자만 읽기 가능)에 기록돼요. 잔여 항목은 기록에서 다시 시작할 수 있어요. |

## 기능 자세히 보기

**잔여 항목 정리**(가상의 데모 데이터):

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: 잔여 프로세스 네 개를 나열하는 미리 보기와 정리">

**모든 리소스를 보고 안전 검사를 거쳐 작업하기:**

```bash
mopsy resources --json            # 잔여 항목, 실행 중인 작업, 앱, 컨테이너와 각 작업 및 위험 단계
mopsy act <resource-id> end --yes # 패널과 같은 검사
mopsy plugins                     # 설치된 플러그인과 선언한 기능
mopsy docker                      # 컨테이너: 메모리, CPU, 유휴 상태, x86 에뮬레이션
mopsy status                      # 메모리, 스왑, 페이징, 가장 많이 사용하는 항목
mopsy config                      # 명령줄에서 설정, 예: mopsy config assistant.daily-tokens 2m
mopsy update                      # 최신 릴리스로 업데이트(Homebrew: brew upgrade --cask mopsy)
mopsy                             # 터미널에서: 위 기능들의 작은 메뉴
```

**메뉴 막대에서:**
- 메모리, 스왑, CPU, 페이징을 한눈에, 기록과 함께.
- 앱별로 묶은 ‘메모리를 사용하는 항목’. *종료*와 따로 확인하는 *강제 종료*.
- Mac을 느리게 하는 실행 중인 작업. *일시 정지*, *재개*, *종료*.
- 유휴 상태를 감지하는 Docker / OrbStack Compose 프로젝트. 중지는 항상 직접 해요.
- 디스크의 개발자 캐시(npm, pnpm, pip, Homebrew, Xcode, Gradle, 오래된 `node_modules`…). 각 도구의 명령으로 정리하거나
  휴지통으로 옮겨요. 디스크 전체 정리에는 [Mole](https://github.com/tw93/Mole)을 추천해요.
- 개발 서비스와 VM: Homebrew 서비스, 시뮬레이터, Android 에뮬레이터, Gradle 데몬, 그리고 Colima, Podman, Lima, minikube,
  k3d, UTM, Tart, Parallels의 머신.
- 메모리가 곧 부족해지거나 프로세스가 계속 커질 때 알림.

> 10개 언어를 지원해요: English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português, Русский. Mopsy는 시스템 언어를
> 따라가요. 설정 → 일반, `mopsy config language ko`, 또는 실행할 때 `mopsy --lang ko`로 바꿀 수 있어요.

## 로드맵

- **Windows**: Docker Desktop(이름 있는 파이프 사용)과 디스크 캐시를 휴지통으로 정리하기.
- **서명 및 공증된 빌드**: Apple Developer 계정이 생기면, 이어서 제자리 업데이트도 지원해요.

아이디어와 투표는 [Discussions](https://github.com/BradZhone/mopsy/discussions)에서 환영해요.

## 기여하기

플러그인이 가장 쉬운 시작점이에요. JSON 팩이나 아무 언어로 쓴 작은 스크립트면 충분하고, 다시 빌드할 필요도 없어요.
[docs/PLUGINS.md](docs/PLUGINS.md)에서 세 가지 종류를 모두 설명하고, [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)에서
각 부분이 어떻게 맞물리는지 보여 줘요. [CONTRIBUTING.md](CONTRIBUTING.md)와 [행동 강령](CODE_OF_CONDUCT.md)을 읽어 주세요.
보안 문제는 [SECURITY.md](SECURITY.md)에 설명된 대로 비공개로 알려 주세요.

## 응원하기

Mopsy가 Mac이 숨기고 있던 것을 찾아냈다면, ⭐ 하나가 다른 사람들이 Mopsy를 찾는 데 도움이 돼요.
`mopsy sweep` 결과 스크린샷을 공유해 주시면 더 큰 도움이 돼요.

## 라이선스

[MIT](LICENSE). 이름과 로고는 공식 빌드를 나타내요. [TRADEMARK.md](TRADEMARK.md)를 참고하세요.
