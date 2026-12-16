<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy-Logo">

# Mopsy

**Finde heraus, warum dein Computer langsam ist, und hol dir den Speicher sicher zurück.**<br>
Vergessene Dev-Server, verwaiste MCP-Server, Hintergrundjobs von KI-Agents, außer Kontrolle geratene Aufgaben: erkannt, erklärt, aufgeräumt.

**macOS**-Menüleisten-App · **Linux**-Tray-Symbol und Panel-Fenster · **Windows**-Tray-Symbol und Flyout · ein `mopsy`-Befehl
auf allen dreien, Server inklusive

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#installation)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="Das Mopsy-Panel in der macOS-Menüleiste">

</div>

## Funktionen

- **Ein kostenloses Tool statt drei.** Was du dir sonst aus Task-Manager, Ressourcenmonitor und `kill -9` zusammensuchst,
  einen Klick entfernt in der Menüleiste oder im Tray. Anders als diese kennt es KI-Agents und Container.
- **Sagt dir, warum es langsam ist.** Es zeigt die **Paging-Rate**, also das, was einen Computer bei Speichermangel wirklich
  einfrieren lässt, und nennt die laufenden Aufgaben, die sie verursachen.
- **Kennt deine KI-Tools.** Sieh jede Sitzung von Claude Code, Codex, Gemini CLI, Cursor oder ZCode mit ihrem Speicher und
  ihren MCP-Servern. Entlade inaktive Ollama- / LM-Studio-Modelle mit einem Klick. Reste werden auf den Agent zurückgeführt,
  der sie gestartet hat.
- **Räumt auf, was niemand nutzt.** Dev-Server, Test-Runner, MCP-Server und Headless-Browser, deren Elternprozess beendet ist.
  Außerdem Hintergrundaufgaben von KI-Agents, veraltete App-Hilfsprozesse und auf dem Mac lange laufende `caffeinate`.
- **Pausieren statt abschießen.** Friere einen schweren Build oder Indexer mit einem Klick ein und setze ihn später fort, ohne
  Fortschritt zu verlieren.
- **Sicher von Grund auf.** Zuerst ein Probelauf. Vor jedem Signal prüft es die Identität des Prozesses, führt ein Protokoll, aus
  dem du neu starten kannst, und rührt nie System- oder fremde Prozesse an.
- **Alle deine Server auf einer Seite.** Füge einen Rechner einmal per SSH hinzu, dann siehst du alle Rechner nebeneinander und
  kannst auf jedem handeln. Kein Port zu öffnen, kein Token zu kopieren.
- **Spricht mit deinen Agents (MCP).** Mit `mopsy mcp` können Claude Code, Codex oder Cursor vor schwerer Arbeit den freien
  Speicher prüfen, anmelden, was sie ausführen, und Bereinigungen anfordern. Alles, was über deine Freigaben hinausgeht, wartet
  im Mopsy-Panel auf dein Genehmigen; ein Agent kann nie für dich bestätigen.
- **Ein Assistent mit deinem eigenen Modell (optional).** Verbinde eine beliebige API im OpenAI- oder Anthropic-Format (oder ein
  lokales Ollama / LM Studio) und frag mit `mopsy ask` oder im Mac-Panel „Warum ist alles so langsam?“. Er handelt in denselben
  Grenzen wie Agents und speichert nichts Geheimes im Klartext.
- **In 10 Sprachen**, passend zu deiner Systemsprache. **Auf Erweiterung ausgelegt:** Alles ist ein Plugin hinter einer
  gemeinsamen Sicherheitsprüfung.

## Was du auf jedem System bekommst

| | macOS 13+ | Linux (x86_64, aarch64) | Windows (x64) |
| --- | --- | --- | --- |
| Panel | Menüleisten-App | Tray-Symbol + Fenster `mopsy-desktop` | Tray-Symbol + Flyout |
| Reste, laufende Aufgaben, Apps nach Speicher, KI-Sitzungen, lokale Modelle | ✓ | ✓ | ✓ |
| Paging-Rate und „was den Rechner bremst“ | ✓ | ✓ | Speicherauslastung (keine Paging-Rate) |
| Container (Docker, OrbStack, Colima) | ✓ | ✓ | noch nicht |
| VMs und Dev-Dienste (Homebrew-Dienste, Simulatoren …) | ✓ | – | – |
| Entwickler-Caches | ✓ | ✓ | nur solche mit eigenem Bereinigungsbefehl |
| Einstellungen | Einstellungsfenster oder `mopsy config` | `mopsy config` | `mopsy config` |
| Eingebauter Assistent | Panel und `mopsy ask` | `mopsy ask` | `mopsy ask` |
| CLI, MCP-Server, Server per SSH, Web-Panel | ✓ | ✓ | ✓ |

## Installation

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# oder das Installationsskript (prüft die SHA-256 des Downloads)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

Die Menüleisten-App startet direkt nach der Installation, und `mopsy` wird nach `~/.local/bin` verlinkt. Release-Builds sind
ad hoc signiert und nicht notarisiert. Blockiert macOS den ersten Start, öffne Systemeinstellungen → Datenschutz & Sicherheit
und klicke auf **Dennoch öffnen**.

**Linux**

```bash
# der Befehl mopsy nach ~/.local/bin; --desktop fügt mopsy-desktop (das Panel-Fenster), den Eintrag im App-Menü
# und den Tray-Start beim Anmelden hinzu. Ohne die Option im Terminal ausgeführt, fragt das Skript nach.
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

Auf einem Server lässt du `--desktop` weg: `mopsy` ist ein einzelnes statisches Binary ohne Desktop-Bibliotheken.
`mopsy-desktop` linkt gegen GTK 4 und kommt deshalb separat, als `mopsy-desktop-<version>-linux-<arch>.tar.gz` oder als `.deb`
(`sudo apt install ./mopsy-desktop_<version>_amd64.deb` bringt GTK 4 gleich mit). Fehlt GTK 4, gibt das Skript den Befehl aus,
der es installiert, und installiert es nie selbst.

**Windows (x64)**

```powershell
# in PowerShell: lädt das neueste Release, prüft seine SHA-256 und installiert es für dich (ohne Administratorrechte)
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

Oder lade `mopsy-<version>-windows-x86_64.zip` von [Releases](https://github.com/BradZhone/mopsy/releases/latest) herunter,
entpacke es und doppelklicke auf `mopsy.exe`. So oder so landet Mopsy in `%LOCALAPPDATA%\Programs\Mopsy`, in deinem `PATH`,
im Startmenü und im Infobereich, ab sofort und bei jeder Anmeldung. `mopsy remove --yes` macht alles wieder rückgängig.

**Aus dem Quellcode:** auf dem Mac (nur die Swift-Kommandozeilentools, kein Xcode)
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`; unter Linux mit Swift 6.1
`swift build -c release --product mopsy` und `.build/release/mopsy` in deinen `PATH` kopieren (zum Panel-Fenster siehe
[CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)).

## Ausprobieren

```bash
mopsy sweep          # Probelauf: was bereinigt werden könnte und wie viel Speicher es belegt
mopsy sweep --yes    # bereinigen, dann eine einzeilige Zusammenfassung ausgeben
mopsy history        # was wann bereinigt wurde
mopsy status         # Speicher, Swap, Paging und die größten Verbraucher
mopsy                # im Terminal: ein kleines Menü für alles
```

Öffne dann das Panel: Klicke auf Mopsy in der Menüleiste (Mac) oder auf das Tray-Symbol (Linux und Windows). Jedes Panel zeigt
Speicher, Swap und Paging mit einer Diagnose, Anfragen von Agents zum Genehmigen oder Ablehnen, Reste zum einzelnen oder
gesammelten Bereinigen, laufende Aufgaben zum Pausieren, Fortsetzen oder Beenden, Apps nach Speicher, KI-Sitzungen und lokale
Modelle, Container, Entwickler-Caches und deine Server. Alles, was über umkehrbare Aktionen hinausgeht, fragt dich vorher.

Um dich zuerst mit erfundenen Daten umzusehen: `mopsy panel --demo` (auf jedem System, im Browser), `mopsy-desktop --demo` unter
Linux, `mopsy tray --demo` unter Windows.

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: ein Probelauf listet vier übrig gebliebene Prozesse auf und bereinigt sie dann (erfundene Demodaten)">

## Auf dem Mac

Mopsy sitzt in der Menüleiste. Es kann nur den Speicher zeigen oder auch Swap und CPU, in einem kompakten zweizeiligen Stil, der
neben die Notch eines MacBooks passt:

<img src="docs/images/menubar.png" width="320" alt="Die Stile des Menüleistensymbols: nur Speicher, oder Speicher, Swap und CPU in zwei Zeilen">

Das Zahnrad im Panel öffnet die Einstellungen: Allgemein, Regeln, Geschützt, Hinweise, Plugins, AI,
Server und Verlauf. Den Start beim Anmelden findest du unter Allgemein.

- **Du siehst das Symbol nicht?** Bei vielen Menüleistensymbolen blendet macOS die aus, die neben der Notch keinen Platz mehr
  finden. Öffne Mopsy erneut (über Spotlight oder per Doppelklick im Finder), dann zeigt es dasselbe Panel in einem Fenster,
  mit Möglichkeiten, Platz zu schaffen. Sobald das Symbol sichtbar ist, zieh es mit gedrückter ⌘-Taste an die gewünschte Stelle.
- Mitteilungen sind optional: Auch ohne sie zeigt der ⚠-Zähler in der Menüleiste, was Aufmerksamkeit braucht.

## Unter Linux

`mopsy tray` legt Mopsy in den System-Tray. Das Symbol zeigt die Speichernutzung in Prozent, eingefärbt nach Druck (grün, gelb,
rot); fahre darüber, um Swap und Paging zu sehen. Ein Linksklick öffnet das Panel als natives Fenster neben dem Symbol. Es folgt
dem hellen oder dunklen Stil, schließt sich, wenn du woanders hinklickst oder Esc drückst, und belegt nach dem Schließen keinen
Speicher mehr. Ein Rechtsklick öffnet ein Menü für die alltägliche Arbeit: die Anfrage eines Agents genehmigen oder ablehnen,
Reste bereinigen, eine laufende Aufgabe pausieren oder fortsetzen. Ohne mopsy-desktop öffnet jeder Klick das Menü, und das ganze
Panel öffnet sich im Browser.

```bash
mopsy tray                  # das Tray-Symbol; erneut ausführen öffnet das ganze Panel
mopsy tray --install        # Mopsy zum App-Menü hinzufügen (--autostart: Tray beim Anmelden starten)
mopsy tray --stop           # beenden
mopsy config                # alle Einstellungen: Sprache, Rechte der Agents, Assistent, …
```

Es braucht einen Desktop mit StatusNotifierItem-Tray: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar und GNOME mit der
Erweiterung "AppIndicator and KStatusNotifierItem Support" (bei Ubuntu bereits aktiv). Ohne Tray sagt `mopsy tray` das, lässt
die Mitteilungen weiterlaufen und zeigt das Symbol, sobald ein Tray erscheint. Unter X11 öffnet sich das Panel-Fenster direkt am
Symbol. Unter Wayland kann eine App ihre Fenster nicht selbst platzieren, deshalb entscheidet der Desktop (GNOME zentriert es),
und das Fenster bleibt womöglich nicht über anderen. `MOPSY_DESKTOP=off` behält das Menü und das Web-Panel bei.

Einstellungen liegen in `~/.local/share/mopsy`, das Protokoll in `~/.local/state/mopsy` (oder unter `XDG_DATA_HOME` und
`XDG_STATE_HOME`). Festplatten-Caches wandern in den freedesktop-Papierkorb.

## Unter Windows

`mopsy tray` legt ein Symbol in den Infobereich, das die Speichernutzung in Prozent zeigt, eingefärbt nach Druck; fahre darüber,
um Auslagerungsdatei und Paging zu sehen. Ein Klick öffnet ein Flyout wie die eigenen Lautstärke- und Netzwerk-Flyouts von
Windows, mit denselben Bereichen wie die anderen Panels. Alles, was neu gestartet werden muss oder Daten verlieren kann, fragt vor
der Ausführung noch einmal direkt nach. Ein Rechtsklick auf das Symbol öffnet ein Menü mit den alltäglichen Aktionen; Mopsy zeigt
eine Mitteilung, wenn ein Agent um Genehmigung bittet. Es wird mit Direct2D gezeichnet, braucht keine Installation und gibt die
Zeichenressourcen des Flyouts frei, solange es geschlossen ist.

```powershell
mopsy tray --install # beim Anmelden starten (--uninstall entfernt das; --stop beendet es)
mopsy sweep          # Probelauf, wie überall
mopsy mcp config     # Claude Code, Codex oder Cursor verbinden
```

Einstellungen liegen in `%APPDATA%\Mopsy`, das Protokoll in `%LOCALAPPDATA%\Mopsy\Logs`. Reste werden auf den Agent
zurückgeführt, der sie gestartet hat, außer bei Prozessen, die als Administrator laufen, denn die lässt Windows Mopsy nicht
lesen. Die übrigen Unterschiede stehen unter [Windows](docs/ARCHITECTURE.md#windows).

## Deine Server an einem Ort

Füge jeden Rechner einmal hinzu, dann siehst du alle nebeneinander und kannst auf jedem handeln (erfundene Demodaten):

<img src="docs/images/web-servers.png" width="640" alt="Übersicht im Mopsy-Panel: dieser Computer und drei Server mit Speicher, Druck, Resten und wartenden Anfragen">

```bash
mopsy remote add gpu-box me@10.0.0.8   # ein Host aus ~/.ssh/config geht auch
mopsy remote install gpu-box           # falls mopsy dort noch fehlt (fragt vorher)
mopsy remote                           # alle Rechner, je eine Zeile
mopsy panel                            # dieselbe Übersicht im Browser; dort lassen sich auch Server hinzufügen
```

Einstellungen → Server auf dem Mac, das Linux-Fenster und das Windows-Flyout zeigen dieselbe Liste. Mopsy nutzt deine
SSH-Konfiguration und Schlüssel und fragt nie nach einem Passwort. Auf dem Server führt es `mopsy serve --stdio` innerhalb der
SSH-Sitzung aus: Nichts lauscht auf einem Port, und es gibt kein Token zum Kopieren. Das Web-Panel läuft nur auf 127.0.0.1 mit
einem Token, das bei jedem Start neu ist, sodass andere Programme und Webseiten es nicht nutzen können.

## Mit KI-Agents

Am einfachsten: Kopiere das hier an deinen KI-Agent (Claude Code, Codex, Cursor, Windsurf, Gemini CLI, ZCode). Er installiert
Mopsy bei Bedarf und verbindet es mit sich selbst:

> Installiere Mopsy (https://github.com/BradZhone/mopsy), falls es nicht installiert ist, und frag mich, bevor du das
> Installationsprogramm ausführst: unter macOS oder Linux `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`,
> unter Windows in PowerShell `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`.
> Führe dann `mopsy mcp install --yes --only <welcher Agent du bist>` aus (falls `mopsy` noch nicht gefunden wird, liegt es
> unter `~/.local/bin/mopsy`, unter Windows unter `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe`), sag mir, dass ich dich neu
> starten soll, und prüfe, ob das status-Tool von Mopsy funktioniert.

Mopsy schon installiert? Unter Einstellungen → AI steht auf dem Mac derselbe Satz mit dem Pfad dieser Kopie, fertig zum
Kopieren, und `mopsy mcp prompt` gibt ihn überall aus. Selbst einrichten: `mopsy mcp install` richtet jeden Agent ein, den es
auf diesem Computer findet. Es nutzt den eigenen `mcp add`-Befehl des Agents, wo es einen gibt, und fügt sonst einen Eintrag in
seine Einstellungsdatei ein, nachdem es die Datei gesichert hat. `mopsy mcp config` gibt die Schritte zum Einrichten von Hand aus.

Frag dann *„Warum ist mein Computer langsam?“* oder sag ihm, dass es vor großen Builds `can_start` aufrufen soll. Was Agents
ohne Nachfrage tun dürfen, legst du auf dem Mac unter Einstellungen → AI fest oder mit `mopsy config agent.autonomy 0|1|2`. Ohne
MCP können Agents trotzdem die CLI nutzen; [llms.txt](llms.txt) weist sie an, nur lesend zu arbeiten und dich vor jeder
Bereinigung zu fragen.

**Mopsy koordiniert deine Agents.** Jede Agent-Sitzung (ein Fenster von Claude Code, Codex oder ZCode) wird an ihrem
eigenen Prozess erkannt, also kann Mopsy mit ihr sprechen:

- **Vor schwerer Arbeit.** Für Claude Code und Codex fügt `mopsy mcp install` auch die Mopsy-Hooks hinzu (`--no-hooks`
  lässt sie weg; `mopsy hook remove` entfernt sie). Will ein Agent bei fast erschöpftem Speicher einen Build, einen
  Testlauf, einen Bundler, Container oder ein lokales Modell starten, tut Mopsy, was du unter Einstellungen → AI oder
  mit `mopsy config steward.mode` gewählt hast. `remind` lässt ihn laufen und sagt dem Agent, dass der Speicher knapp
  ist. `hold`, der Standard, hält den Befehl zurück und sagt dem Agent, warum. `free` schafft erst Platz, aber nur im
  Rahmen dessen, was Agents tun dürfen: Es pausiert Aufgaben mit niedriger Priorität und entlädt inaktive Modelle.
  Gewöhnliche Befehle gehen in wenigen Millisekunden durch.
- **Wenn wieder Platz ist,** erfährt ein zurückgehaltener Agent das mit seinem nächsten Hook oder Aufruf eines
  Mopsy-Tools. Bei Claude Code, das mit Mopsy als Channel gestartet wurde
  (`--dangerously-load-development-channels server:mopsy`, solange Channels in der Vorschau sind), kommt die Nachricht
  sofort an, auch während der Agent untätig ist.
- **Nachrichten von dir oder vom Assistenten.** Hinterlasse einer Sitzung eine Nachricht: in der Ansicht
  Agent-Koordination im Fenster des Assistenten, mit `mopsy steward tell N "…"` oder indem du den Assistenten darum
  bittest („sag der Codex-Sitzung, sie soll mit ihren Tests warten“). `mopsy steward` listet die Sitzungen auf und was
  Mopsy zuletzt getan hat.

<img src="docs/images/coordination.png" width="640" alt="Die Ansicht Agent-Koordination im Fenster des Assistenten: die laufenden Agent-Sitzungen, jede mit einer Schaltfläche Nachricht …, und die letzten Entscheidungen von Mopsy (erfundene Demodaten)">

**Der eingebaute Assistent** nutzt dein eigenes Modell und funktioniert wie ein Chat: Er sieht sich zuerst den Rechner
an, die Antwort erscheint, während sie entsteht, und was er empfiehlt, wird zu Schaltflächen (oder
`mopsy act`-Befehlen), die erst laufen, wenn du sie drückst, mit derselben Bestätigung wie im Panel. Unterhaltungen
bleiben erhalten, sodass eine Rückfrage den Zusammenhang kennt. Auf dem Mac hat er ein eigenes Fenster: Frag im Panel
oder klick auf das Chat-Symbol daneben (erfundene Demodaten):

<img src="docs/images/assistant.png" width="640" alt="Das Fenster des Assistenten: eine Antwort darauf, warum der Mac langsam ist, mit Schaltflächen Pausieren, Beenden und Entladen für das, was er vorschlägt">

Auf dem Mac richtest du ihn unter Einstellungen → AI ein, unter Linux und Windows so:

```bash
mopsy config assistant.format openai            # oder anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # der Schlüssel, an der Eingabeaufforderung getippt oder per Pipe übergeben; nie in settings.json
mopsy config assistant.enabled on
mopsy ask                                       # eine Unterhaltung: /do N führt einen Vorschlag aus, /new fängt neu an
mopsy ask "why is it slow?"                     # eine einzelne Frage; -c setzt die letzte Unterhaltung fort, --steps zeigt die Tool-Aufrufe
```

Mopsy verwahrt den Schlüssel selbst, in einer Datei, die nur der Besitzer lesen kann, verschlüsselt für diesen Computer
(eine Kopie lässt sich auf einem anderen nicht öffnen), und fragt nie nach einem Passwort. Die Tokens pro Tag sind
gedeckelt (`mopsy config assistant.daily-tokens 2m` oder `unlimited`).

## Sicherheit

| | |
| --- | --- |
| **Zuerst ein Probelauf** | `mopsy sweep` listet nur auf. Nichts wird beendet, bis du `--yes` hinzufügst oder im Panel auf Bereinigen klickst. |
| **Keine PID-Verwechslungen** | Jedes Signal zielt auf eine Identität aus `pid + Startzeit`, die direkt vor dem Senden erneut geprüft wird. Eine wiederverwendete PID wird nie getroffen. |
| **Ganze Bäume, lückenlos** | Prozessbäume werden eingefroren, neu gescannt, zum Beenden aufgefordert und erst dann sofort beendet. Auch Kinder, die während der Schonfrist geforkt werden, werden erfasst. |
| **In Gebrauch heißt Finger weg** | Offene Verbindungen, CPU-Aktivität, frische Log-Einträge oder ein gerade erfolgter Start halten einen Prozess aus der Bereinigung heraus. |
| **Nie angefasst** | tmux- und screen-Sitzungen, Dienste, die das System ausführt (launchd-Jobs, systemd-Dienste), geöffnete Apps, deine Schutzmuster sowie Prozesse von root oder anderen Benutzern. |
| **Automatik nur auf Wunsch** | Regeln stehen standardmäßig auf *Fragen*. *Auto*-Regeln beginnen im Schattenmodus, handeln nur bei den sichersten Funden und sind in der Häufigkeit begrenzt. |
| **Eine Prüfung für alles** | Panels, CLI und KI-Agents laufen alle durch denselben `ActionBroker`. Agents können nicht in deinem Namen bestätigen. |
| **Protokoll** | Jede Aktion wird in einer nur für den Besitzer lesbaren `journal.jsonl` protokolliert (`~/Library/Logs/Mopsy` auf dem Mac). Reste lassen sich aus dem Verlauf neu starten. |

Wie ein Prozess Schritt für Schritt beurteilt wird, steht in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged).

## Kommandozeile

```bash
mopsy resources --json            # Reste, laufende Aufgaben, Apps, Container, mit Aktionen und Risikostufen
mopsy act <resource-id> end --yes # dieselben Prüfungen wie im Panel
mopsy plugins                     # installierte Plugins und die Fähigkeiten, die sie deklarieren
mopsy docker                      # Container: Speicher, CPU, Inaktivität, x86-Emulation
mopsy disk                        # Entwickler-Caches, die Mopsy bereinigen kann
mopsy config [KEY [VALUE]]        # Einstellungen, z. B. mopsy config language de
mopsy update                      # auf die neueste Version aktualisieren (Homebrew: brew upgrade --cask mopsy)
mopsy --help                      # alles andere
```

Panels, CLI und MCP-Server teilen sich eine Einstellungsdatei, eine Änderung an einer Stelle zeigt sich also auch an den anderen.

**In 10 Sprachen:** English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português und Русский. Mopsy und
sein Installationsskript folgen deiner Systemsprache. Ändern lässt sie sich auf dem Mac unter Einstellungen → Allgemein, mit
`mopsy config language de` oder pro Aufruf mit `mopsy --lang de`.

## Roadmap

- **Windows**: Docker Desktop (es nutzt eine Named Pipe) und das Bereinigen von Festplatten-Caches in den Papierkorb.
- **Signierte und notarisierte Mac-Builds**, sobald es einen Apple-Developer-Account gibt, danach Updates an Ort und Stelle.

Ideen und Stimmen sind in den [Discussions](https://github.com/BradZhone/mopsy/discussions) willkommen. Was sich in jeder
Version geändert hat und was auf die nächste wartet, steht in [CHANGELOG.md](CHANGELOG.md).

## Mitwirken

Plugins sind der einfachste Einstieg: Ein JSON-Paket oder ein kleines Skript in einer beliebigen Sprache genügt, kein Neubau
nötig. [docs/PLUGINS.md](docs/PLUGINS.md) führt durch alle drei Arten, und
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) zeigt, wie die Teile zusammenpassen. Bitte lies
[CONTRIBUTING.md](CONTRIBUTING.md) und den [Verhaltenskodex](CODE_OF_CONDUCT.md). Sicherheitsprobleme meldest du bitte
vertraulich, wie in [SECURITY.md](SECURITY.md) beschrieben.

## Unterstützung

Wenn Mopsy etwas gefunden hat, das dein Computer versteckt hat, hilft ein ⭐ anderen, es zu finden. Ein Screenshot deines
`mopsy sweep`-Ergebnisses hilft noch mehr.

## Lizenz

[MIT](LICENSE). Name und Logo kennzeichnen offizielle Builds; siehe [TRADEMARK.md](TRADEMARK.md).
