<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Logotipo de Mopsy">

# Mopsy

**Descubre por qué tu Mac va lento y recupera la memoria de forma segura.**<br>
Servidores de desarrollo olvidados, servidores MCP huérfanos, tareas en segundo plano de agentes de IA, procesos desbocados: detectados, explicados y limpiados.

**macOS** · **Linux** (línea de comandos, panel web, icono de bandeja) · **Windows** (línea de comandos, panel web, icono de bandeja)

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#inicio-rápido)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="El panel de Mopsy en la barra de menús">

</div>

## Funciones

- **Una herramienta gratuita en lugar de tres.** Lo que armarías con el Monitor de Actividad, iStat Menus y `kill -9`,
  en la barra de menús. A diferencia de todas ellas, entiende de agentes de IA y contenedores.
- **Te dice por qué va lento.** Muestra la **tasa de paginación**, que es lo que de verdad congela un Mac cuando se
  acaba la memoria, y señala las tareas en ejecución que la provocan.
- **Conoce tus herramientas de IA.** Ve cada sesión de Claude Code, Codex, Gemini CLI, Cursor o ZCode con su memoria y sus
  servidores MCP. Descarga con un clic los modelos inactivos de Ollama / LM Studio. Los restos se rastrean hasta el agente
  que los inició.
- **Limpia lo que nadie usa.** Servidores de desarrollo, ejecutores de tests, servidores MCP y navegadores headless cuyo
  proceso padre ha salido. También tareas en segundo plano de agentes de IA, procesos auxiliares obsoletos de apps y
  `caffeinate` que llevan mucho tiempo en marcha.
- **Pausa en lugar de matar.** Congela una compilación o una indexación pesada con un clic y reanúdala más tarde sin
  perder el progreso.
- **Seguro por diseño.** Primero, una simulación. Comprueba la identidad de cada proceso antes de cada señal, guarda un
  registro desde el que puedes reiniciar y nunca toca procesos del sistema ni de otros usuarios.
- **Habla con tus agentes (MCP).** `mopsy mcp` permite que Claude Code, Codex o Cursor comprueben si hay memoria antes de
  un trabajo pesado, registren lo que ejecutan y soliciten limpiezas. Todo lo que vaya más allá de lo que permitas espera
  tu Aprobar en la barra de menús; un agente nunca puede confirmar por ti.
- **Un asistente con tu propio modelo (opcional).** Conecta cualquier API con formato OpenAI o Anthropic (o un Ollama /
  LM Studio local) y pregunta “¿por qué va lento mi Mac?” en el panel o con `mopsy ask`. Actúa dentro de los mismos
  límites que los agentes y no guarda nada secreto en texto plano.
- **Hecho para ampliarse.** Todo es un plugin detrás de un único control de seguridad.

## Inicio rápido

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# O el script de instalación (verifica el SHA-256 de la descarga)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux: el mismo script instala el comando mopsy (x86_64 o aarch64) en ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# O compila desde el código fuente (solo las herramientas de línea de comandos de Swift, sin Xcode)
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # simulación: qué se podría limpiar y cuánta memoria ocupa
mopsy sweep --yes    # límpialo y muestra un resumen de una línea
mopsy history        # qué se limpió y cuándo
```

La app de la barra de menús se inicia justo después de instalarla. Las versiones publicadas tienen firma ad hoc y no están
notarizadas. Si macOS bloquea el primer inicio, abre Ajustes del Sistema → Privacidad y seguridad y haz clic en **Abrir igualmente**.

**Con un agente de IA:** conecta Mopsy como servidor MCP (`mopsy mcp config` muestra los comandos exactos), por ejemplo

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

Después pregúntale *“¿por qué va lento mi Mac?”* o dile que llame a `can_start` antes de compilaciones grandes. Sin MCP, los
agentes pueden usar igualmente la CLI; [llms.txt](llms.txt) les indica que se limiten a leer y que te pregunten antes de
limpiar nada.

**En Linux:** `mopsy tray` pone Mopsy en la bandeja del sistema. El icono muestra el porcentaje de memoria en uso, con un
color según la presión (verde, ámbar, rojo); pasa el puntero por encima para ver la swap y la paginación. Su menú hace el
trabajo diario directamente: aprobar o rechazar la solicitud de un agente (lo que pueda perder datos abre el panel), limpiar
restos y pausar o reanudar una tarea en ejecución.

```bash
mopsy tray                  # el icono de bandeja; vuelve a ejecutarlo para abrir el panel completo
mopsy tray --install        # añade Mopsy al menú de aplicaciones (--autostart: inicia la bandeja al iniciar sesión)
mopsy tray --stop           # lo detiene
```

Necesita un escritorio con bandeja StatusNotifierItem: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, y GNOME con la
extensión "AppIndicator and KStatusNotifierItem Support" (Ubuntu la trae activada). Si no la hay, `mopsy tray` lo indica,
mantiene las notificaciones y muestra el icono en cuanto aparezca una bandeja.

**Tus servidores, en un solo lugar:** añade cada máquina una vez y luego míralas todas juntas y actúa sobre cualquiera
(datos de demostración inventados):

<img src="docs/images/web-servers.png" width="640" alt="Vista general del panel de Mopsy: este ordenador y tres servidores con memoria, presión, restos y solicitudes pendientes">

```bash
mopsy remote add gpu-box me@10.0.0.8   # también vale un Host de ~/.ssh/config
mopsy remote install gpu-box           # si mopsy aún no está allí (pregunta antes)
mopsy remote                           # todas las máquinas, una línea cada una
mopsy panel                            # la misma vista en el navegador; también se pueden añadir servidores ahí
```

Mopsy usa tu configuración y tus claves SSH y nunca pide una contraseña. En el servidor ejecuta `mopsy serve --stdio`
dentro de la sesión SSH: no se escucha en ningún puerto y no hay token que copiar. El panel en sí solo funciona en
127.0.0.1 con un token nuevo en cada inicio, así que otros programas y páginas web no pueden usarlo.

**En Windows (x64):** descarga `mopsy-<version>-windows-x86_64.zip` desde
[Releases](https://github.com/BradZhone/mopsy/releases/latest) (compruébalo con el `.sha256` que lo acompaña), descomprímelo
y añade la carpeta `mopsy-<version>-windows-x86_64` a tu `PATH` (`mopsy.exe` necesita las DLL que tiene al lado). Luego, en
PowerShell o Windows Terminal:

```powershell
mopsy tray           # Mopsy en el área de notificación
mopsy tray --install # lo inicia al iniciar sesión (--uninstall lo quita; --stop lo detiene)
mopsy panel          # el panel en el navegador
mopsy sweep          # simulación, igual que en un Mac
mopsy mcp config     # conecta Claude Code, Codex o Cursor
```

`mopsy tray` pone en el área de notificación un icono que muestra el porcentaje de memoria en uso, con un color según la
presión; pasa el puntero por encima para ver el archivo de paginación y la paginación. Haz clic en él para abrir un panel
desplegable como los de volumen y red del propio Windows: memoria, archivo de paginación y CPU, qué está ralentizando el PC,
solicitudes de agentes para aprobar o rechazar, restos para finalizar uno a uno o todos a la vez, tareas en ejecución para
pausar o reanudar, apps por memoria, sesiones de IA y modelos locales, cachés de desarrollo y tus servidores. Todo lo que se
pueda reiniciar o pueda perder datos vuelve a preguntar ahí mismo antes de ejecutarse. Haz clic derecho en el icono para ver
un menú con las acciones habituales, y Mopsy muestra una notificación cuando un agente pide aprobación. Se dibuja con
Direct2D, no necesita instalar nada y libera los recursos de dibujo del panel mientras está cerrado.

Los ajustes están en `%APPDATA%\Mopsy` y el registro en `%LOCALAPPDATA%\Mopsy\Logs`. Los restos se rastrean hasta el agente
que los inició igual que en un Mac, salvo los procesos que se ejecutan como administrador, que Windows no deja leer a Mopsy;
las demás diferencias están en [Windows](docs/ARCHITECTURE.md#windows).

## Seguridad

| | |
| --- | --- |
| **Primero, una simulación** | `mopsy sweep` solo lista. No se finaliza nada hasta que añades `--yes` o haces clic en Limpiar en el panel. |
| **Sin confusiones de pid** | Cada señal va dirigida a una identidad `pid + hora de inicio`, que se vuelve a comprobar justo antes de enviarla. Un pid reciclado nunca se ve afectado. |
| **Árboles completos** | Los árboles de procesos se congelan, se vuelven a analizar, se les pide que salgan (SIGTERM) y solo entonces se fuerza su final. También se capturan los hijos creados durante el periodo de gracia. |
| **En uso significa no tocar** | Las conexiones abiertas, la actividad de CPU, las escrituras recientes en el log o un inicio reciente mantienen un proceso fuera de la limpieza. |
| **Nunca se tocan** | Sesiones de tmux y screen, servicios de launchd, apps que tienes abiertas, tus patrones de protección y procesos de root o de otros usuarios. |
| **La automatización es opcional** | Las reglas son *preguntar* por defecto. Las reglas *auto* empiezan en modo sombra, solo actúan sobre los hallazgos más seguros y tienen límite de frecuencia. |
| **Un único control para todo** | El panel, la CLI y los agentes de IA pasan por el mismo `ActionBroker`. Los agentes no pueden confirmar en tu nombre. |
| **Registro** | Cada acción se registra en `~/Library/Logs/Mopsy/journal.jsonl` (solo legible por el propietario). Los restos se pueden reiniciar desde el historial. |

## Funciones en detalle

**Limpiar restos** (datos de demostración inventados):

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: una simulación que lista cuatro procesos sobrantes y luego los limpia">

**Ve cada recurso y actúa sobre él a través del control de seguridad:**

```bash
mopsy resources --json            # restos, tareas en ejecución, apps, contenedores, con acciones y niveles de riesgo
mopsy act <resource-id> end --yes # las mismas comprobaciones que el panel
mopsy plugins                     # plugins instalados y las capacidades que declaran
mopsy docker                      # contenedores: memoria, CPU, inactividad, emulación x86
mopsy status                      # memoria, swap, paginación y los que más usan
mopsy config                      # ajustes desde la línea de comandos, p. ej. mopsy config assistant.daily-tokens 2m
mopsy update                      # actualiza a la última versión (Homebrew: brew upgrade --cask mopsy)
mopsy                             # en una terminal: un pequeño menú con lo anterior
```

**En la barra de menús:**
- Memoria, swap, CPU y paginación de un vistazo, con historial.
- “Quién usa memoria”, agrupado por app, con *Salir* y un *Forzar salida* que se confirma aparte.
- Tareas en ejecución que ralentizan el Mac, con *Pausar*, *Reanudar* y *Finalizar*.
- Proyectos de Compose de Docker / OrbStack, con detección de inactividad; detenerlos siempre es manual.
- Cachés de desarrollo en disco (npm, pnpm, pip, Homebrew, Xcode, Gradle, `node_modules` olvidados…), limpiadas con el
  propio comando de cada herramienta o trasladadas a la Papelera. Para limpiar todo el disco recomendamos [Mole](https://github.com/tw93/Mole).
- Servicios de desarrollo y VM: servicios de Homebrew, simuladores, emuladores de Android, daemons de Gradle y máquinas en
  Colima, Podman, Lima, minikube, k3d, UTM, Tart y Parallels.
- Notificaciones cuando la memoria está a punto de agotarse o un proceso no deja de crecer.

> En 10 idiomas: English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português y Русский. Mopsy sigue el idioma
> del sistema; cámbialo en Ajustes → General, con `mopsy config language es`, o en cada ejecución con `mopsy --lang es`.

## Hoja de ruta

- **Windows**: Docker Desktop (usa una canalización con nombre) y limpiar las cachés de disco enviándolas a la Papelera de reciclaje.
- **Versiones firmadas y notarizadas** cuando haya una cuenta de Apple Developer, y después actualizaciones en el sitio.

Las ideas y los votos son bienvenidos en [Discussions](https://github.com/BradZhone/mopsy/discussions).

## Contribuir

Los plugins son la forma más fácil de empezar: basta con un paquete JSON o un pequeño script en cualquier lenguaje, sin
recompilar nada. [docs/PLUGINS.md](docs/PLUGINS.md) explica los tres tipos y [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
muestra cómo encajan las piezas. Lee [CONTRIBUTING.md](CONTRIBUTING.md) y el [Código de conducta](CODE_OF_CONDUCT.md).
Informa de los problemas de seguridad en privado como se describe en [SECURITY.md](SECURITY.md).

## Apoyo

Si Mopsy encontró algo que tu Mac escondía, una ⭐ ayuda a que otros lo encuentren. Una captura de tu resultado de
`mopsy sweep` ayuda todavía más.

## Licencia

[MIT](LICENSE). El nombre y el logotipo identifican las versiones oficiales; consulta [TRADEMARK.md](TRADEMARK.md).
