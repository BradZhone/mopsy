<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy-Logo">

# Mopsy

**Finde heraus, warum dein Mac langsam ist, und hol dir den Speicher sicher zurück.**<br>
Vergessene Dev-Server, verwaiste MCP-Server, Hintergrundjobs von KI-Agents, außer Kontrolle geratene Aufgaben: erkannt, erklärt, aufgeräumt.

**macOS** · **Linux** (Kommandozeile, Web-Panel, Tray-Symbol) · **Windows** (Kommandozeile, Web-Panel, Tray-Symbol)

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#schnellstart)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="Das Menüleisten-Panel von Mopsy">

</div>

## Funktionen

- **Ein kostenloses Tool statt drei.** Was du dir sonst aus Aktivitätsanzeige, iStat Menus und `kill -9` zusammensuchst,
  direkt in der Menüleiste. Anders als diese kennt es KI-Agents und Container.
- **Sagt dir, warum es langsam ist.** Es zeigt die **Paging-Rate**, also das, was einen Mac bei Speichermangel wirklich
  einfrieren lässt, und nennt die laufenden Aufgaben, die sie verursachen.
- **Kennt deine KI-Tools.** Sieh jede Sitzung von Claude Code, Codex, Gemini CLI, Cursor oder ZCode mit ihrem Speicher und
  ihren MCP-Servern. Entlade inaktive Ollama- / LM-Studio-Modelle mit einem Klick. Reste werden auf den Agent zurückgeführt,
  der sie gestartet hat.
- **Räumt auf, was niemand nutzt.** Dev-Server, Test-Runner, MCP-Server und Headless-Browser, deren Elternprozess beendet ist.
  Außerdem Hintergrundaufgaben von KI-Agents, veraltete App-Hilfsprozesse und lange laufende `caffeinate`.
- **Pausieren statt abschießen.** Friere einen schweren Build oder Indexer mit einem Klick ein und setze ihn später fort, ohne
  Fortschritt zu verlieren.
- **Sicher von Grund auf.** Zuerst ein Probelauf. Vor jedem Signal prüft es die Identität des Prozesses, führt ein Protokoll, aus
  dem du neu starten kannst, und rührt nie System- oder fremde Prozesse an.
- **Spricht mit deinen Agents (MCP).** Mit `mopsy mcp` können Claude Code, Codex oder Cursor vor schwerer Arbeit den freien
  Speicher prüfen, anmelden, was sie ausführen, und Bereinigungen anfordern. Alles, was über deine Freigaben hinausgeht, wartet
  in der Menüleiste auf dein Genehmigen; ein Agent kann nie für dich bestätigen.
- **Ein Assistent mit deinem eigenen Modell (optional).** Verbinde eine beliebige API im OpenAI- oder Anthropic-Format (oder ein
  lokales Ollama / LM Studio) und frag im Panel oder mit `mopsy ask` „Warum ist mein Mac langsam?“. Er handelt in denselben
  Grenzen wie Agents und speichert nichts Geheimes im Klartext.
- **Auf Erweiterung ausgelegt.** Alles ist ein Plugin hinter einer gemeinsamen Sicherheitsprüfung.

## Schnellstart

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# Oder das Installationsskript (prüft die SHA-256 des Downloads)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux: dasselbe Skript installiert den Befehl mopsy (x86_64 oder aarch64) nach ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Oder aus dem Quellcode bauen (nur die Swift-Kommandozeilentools, kein Xcode)
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # Probelauf: was bereinigt werden könnte und wie viel Speicher es belegt
mopsy sweep --yes    # bereinigen, dann eine einzeilige Zusammenfassung ausgeben
mopsy history        # was wann bereinigt wurde
```

Die Menüleisten-App startet direkt nach der Installation. Release-Builds sind ad hoc signiert und nicht notarisiert. Blockiert
macOS den ersten Start, öffne Systemeinstellungen → Datenschutz & Sicherheit und klicke auf **Dennoch öffnen**.

**Mit einem KI-Agent:** Verbinde Mopsy als MCP-Server (`mopsy mcp config` gibt die genauen Befehle aus), z. B.

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

Frag dann *„Warum ist mein Mac langsam?“* oder sag ihm, dass es vor großen Builds `can_start` aufrufen soll. Ohne MCP können
Agents trotzdem die CLI nutzen; [llms.txt](llms.txt) weist sie an, nur lesend zu arbeiten und dich vor jeder Bereinigung zu fragen.

**Unter Linux:** `mopsy tray` legt Mopsy in den System-Tray. Das Symbol zeigt die Speichernutzung in Prozent, eingefärbt nach
Druck (grün, gelb, rot); fahre darüber, um Swap und Paging zu sehen. Sein Menü erledigt die alltägliche Arbeit direkt: die
Anfrage eines Agents genehmigen oder ablehnen (was Daten verlieren kann, öffnet stattdessen das Panel), Reste bereinigen und eine
laufende Aufgabe pausieren oder fortsetzen.

```bash
mopsy tray                  # das Tray-Symbol; erneut ausführen öffnet das ganze Panel
mopsy tray --install        # Mopsy zum App-Menü hinzufügen (--autostart: Tray beim Anmelden starten)
mopsy tray --stop           # beenden
```

Es braucht einen Desktop mit StatusNotifierItem-Tray: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar und GNOME mit der
Erweiterung "AppIndicator and KStatusNotifierItem Support" (bei Ubuntu bereits aktiv). Ohne Tray sagt `mopsy tray` das, lässt
die Mitteilungen weiterlaufen und zeigt das Symbol, sobald ein Tray erscheint.

**Deine Server an einem Ort:** Füge jeden Rechner einmal hinzu, dann siehst du alle nebeneinander und kannst auf jedem handeln
(erfundene Demodaten):

<img src="docs/images/web-servers.png" width="640" alt="Übersicht im Mopsy-Panel: dieser Computer und drei Server mit Speicher, Druck, Resten und wartenden Anfragen">

```bash
mopsy remote add gpu-box me@10.0.0.8   # ein Host aus ~/.ssh/config geht auch
mopsy remote install gpu-box           # falls mopsy dort noch fehlt (fragt vorher)
mopsy remote                           # alle Rechner, je eine Zeile
mopsy panel                            # dieselbe Übersicht im Browser; dort lassen sich auch Server hinzufügen
```

Mopsy nutzt deine SSH-Konfiguration und Schlüssel und fragt nie nach einem Passwort. Auf dem Server führt es
`mopsy serve --stdio` innerhalb der SSH-Sitzung aus: Nichts lauscht auf einem Port, und es gibt kein Token zum Kopieren. Das
Panel selbst läuft nur auf 127.0.0.1 mit einem Token, das bei jedem Start neu ist, sodass andere Programme und Webseiten es nicht
nutzen können.

**Unter Windows (x64):** Lade `mopsy-<version>-windows-x86_64.zip` von
[Releases](https://github.com/BradZhone/mopsy/releases/latest) herunter (prüfe es mit der `.sha256` daneben), entpacke es und
füge den Ordner `mopsy-<version>-windows-x86_64` zu deinem `PATH` hinzu (`mopsy.exe` braucht die DLLs daneben). Dann in
PowerShell oder Windows Terminal:

```powershell
mopsy tray           # Mopsy im Infobereich
mopsy tray --install # beim Anmelden starten (--uninstall entfernt das; --stop beendet es)
mopsy panel          # das Panel im Browser
mopsy sweep          # Probelauf, wie auf dem Mac
mopsy mcp config     # Claude Code, Codex oder Cursor verbinden
```

`mopsy tray` legt ein Symbol in den Infobereich, das die Speichernutzung in Prozent zeigt, eingefärbt nach Druck; fahre darüber,
um Auslagerungsdatei und Paging zu sehen. Ein Klick öffnet ein Flyout wie die eigenen Lautstärke- und Netzwerk-Flyouts von
Windows: Speicher, Auslagerungsdatei und CPU, was den PC bremst, Anfragen von Agents zum Genehmigen oder Ablehnen, Reste zum
einzelnen oder gesammelten Beenden, laufende Aufgaben zum Pausieren oder Fortsetzen, Apps nach Speicher, KI-Sitzungen und lokale
Modelle, Entwickler-Caches und deine Server. Alles, was neu gestartet werden muss oder Daten verlieren kann, fragt vor der
Ausführung noch einmal direkt nach. Ein Rechtsklick auf das Symbol öffnet ein Menü mit den alltäglichen Aktionen, und Mopsy zeigt
eine Mitteilung, wenn ein Agent um Genehmigung bittet. Es wird mit Direct2D gezeichnet, braucht keine Installation und gibt die
Zeichenressourcen des Flyouts frei, solange es geschlossen ist.

Einstellungen liegen in `%APPDATA%\Mopsy`, das Protokoll in `%LOCALAPPDATA%\Mopsy\Logs`. Reste werden wie auf dem Mac auf den
Agent zurückgeführt, der sie gestartet hat, außer bei Prozessen, die als Administrator laufen, denn die darf Mopsy unter Windows
nicht lesen; die übrigen Unterschiede stehen unter [Windows](docs/ARCHITECTURE.md#windows).

## Sicherheit

| | |
| --- | --- |
| **Zuerst ein Probelauf** | `mopsy sweep` listet nur auf. Nichts wird beendet, bis du `--yes` hinzufügst oder im Panel auf Bereinigen klickst. |
| **Keine PID-Verwechslungen** | Jedes Signal zielt auf eine Identität aus `pid + Startzeit`, die direkt vor dem Senden erneut geprüft wird. Eine wiederverwendete PID wird nie getroffen. |
| **Ganze Bäume, lückenlos** | Prozessbäume werden eingefroren, neu gescannt, zum Beenden aufgefordert (SIGTERM) und erst dann sofort beendet. Auch Kinder, die während der Schonfrist geforkt werden, werden erfasst. |
| **In Gebrauch heißt Finger weg** | Offene Verbindungen, CPU-Aktivität, frische Log-Einträge oder ein gerade erfolgter Start halten einen Prozess aus der Bereinigung heraus. |
| **Nie angefasst** | tmux- und screen-Sitzungen, launchd-Dienste, geöffnete Apps, deine Schutzmuster sowie Prozesse von root oder anderen Benutzern. |
| **Automatik nur auf Wunsch** | Regeln stehen standardmäßig auf *Fragen*. *Auto*-Regeln beginnen im Schattenmodus, handeln nur bei den sichersten Funden und sind in der Häufigkeit begrenzt. |
| **Eine Prüfung für alles** | Panel, CLI und KI-Agents laufen alle durch denselben `ActionBroker`. Agents können nicht in deinem Namen bestätigen. |
| **Protokoll** | Jede Aktion wird in `~/Library/Logs/Mopsy/journal.jsonl` protokolliert (nur für den Besitzer lesbar). Reste lassen sich aus dem Verlauf neu starten. |

## Funktionen im Detail

**Reste bereinigen** (erfundene Demodaten):

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: ein Probelauf listet vier übrig gebliebene Prozesse auf und bereinigt sie dann">

**Jede Ressource sehen und über die Sicherheitsprüfung darauf handeln:**

```bash
mopsy resources --json            # Reste, laufende Aufgaben, Apps, Container, mit Aktionen und Risikostufen
mopsy act <resource-id> end --yes # dieselben Prüfungen wie im Panel
mopsy plugins                     # installierte Plugins und die Fähigkeiten, die sie deklarieren
mopsy docker                      # Container: Speicher, CPU, Inaktivität, x86-Emulation
mopsy status                      # Speicher, Swap, Paging und die größten Verbraucher
mopsy config                      # Einstellungen per Kommandozeile, z. B. mopsy config assistant.daily-tokens 2m
mopsy update                      # auf die neueste Version aktualisieren (Homebrew: brew upgrade --cask mopsy)
mopsy                             # im Terminal: ein kleines Menü für all das
```

**In der Menüleiste:**
- Speicher, Swap, CPU und Paging auf einen Blick, mit Verlauf.
- „Wer belegt Speicher“, nach App gruppiert, mit *Beenden* und einem separat bestätigten *Sofort beenden*.
- Laufende Aufgaben, die den Mac bremsen, mit *Pausieren*, *Fortsetzen* und *Beenden*.
- Compose-Projekte in Docker / OrbStack mit Inaktivitätserkennung; gestoppt wird immer von Hand.
- Entwickler-Caches auf der Festplatte (npm, pnpm, pip, Homebrew, Xcode, Gradle, veraltete `node_modules` …), bereinigt mit dem
  eigenen Befehl des jeweiligen Tools oder in den Papierkorb gelegt. Für das Aufräumen der ganzen Festplatte empfehlen wir [Mole](https://github.com/tw93/Mole).
- Dev-Dienste und VMs: Homebrew-Dienste, Simulatoren, Android-Emulatoren, Gradle-Daemons und Maschinen in Colima, Podman, Lima,
  minikube, k3d, UTM, Tart und Parallels.
- Mitteilungen, wenn der Speicher bald ausgeht oder ein Prozess immer weiter wächst.

> In 10 Sprachen: English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português und Русский. Mopsy folgt deiner
> Systemsprache; ändere sie unter Einstellungen → Allgemein, mit `mopsy config language de` oder pro Aufruf mit `mopsy --lang de`.

## Roadmap

- **Windows**: Docker Desktop (es nutzt eine Named Pipe) und das Bereinigen von Festplatten-Caches in den Papierkorb.
- **Signierte und notarisierte Builds**, sobald es einen Apple-Developer-Account gibt, danach Updates an Ort und Stelle.

Ideen und Stimmen sind in den [Discussions](https://github.com/BradZhone/mopsy/discussions) willkommen.

## Mitwirken

Plugins sind der einfachste Einstieg: Ein JSON-Paket oder ein kleines Skript in einer beliebigen Sprache genügt, kein Neubau
nötig. [docs/PLUGINS.md](docs/PLUGINS.md) führt durch alle drei Arten, und [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) zeigt,
wie die Teile zusammenpassen. Bitte lies [CONTRIBUTING.md](CONTRIBUTING.md) und den [Verhaltenskodex](CODE_OF_CONDUCT.md).
Sicherheitsprobleme meldest du bitte vertraulich, wie in [SECURITY.md](SECURITY.md) beschrieben.

## Unterstützung

Wenn Mopsy etwas gefunden hat, das dein Mac versteckt hat, hilft ein ⭐ anderen, es zu finden. Ein Screenshot deines
`mopsy sweep`-Ergebnisses hilft noch mehr.

## Lizenz

[MIT](LICENSE). Name und Logo kennzeichnen offizielle Builds; siehe [TRADEMARK.md](TRADEMARK.md).
