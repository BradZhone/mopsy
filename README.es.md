<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Logotipo de Mopsy">

# Mopsy

**Descubre por qué tu ordenador va lento y recupera la memoria de forma segura.**<br>
Servidores de desarrollo olvidados, servidores MCP huérfanos, tareas en segundo plano de agentes de IA, procesos desbocados: detectados, explicados y limpiados.

**macOS**: app de la barra de menús · **Linux**: icono de bandeja y ventana de panel · **Windows**: icono de bandeja y panel
desplegable · un único comando `mopsy` en los tres, servidores incluidos

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#instalación)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="El panel de Mopsy en la barra de menús de macOS">

</div>

## Funciones

- **Una herramienta gratuita en lugar de tres.** Lo que armarías con un administrador de tareas, un monitor de recursos y
  `kill -9`, a un clic desde la barra de menús o la bandeja. A diferencia de todos ellos, entiende de agentes de IA y
  contenedores.
- **Te dice por qué va lento.** Muestra la **tasa de paginación**, que es lo que de verdad congela un ordenador cuando se
  acaba la memoria, y señala las tareas en ejecución que la provocan.
- **Conoce tus herramientas de IA.** Ve cada sesión de Claude Code, Codex, Gemini CLI, Cursor o ZCode con su memoria y sus
  servidores MCP. Descarga con un clic los modelos inactivos de Ollama / LM Studio. Los restos se rastrean hasta el agente
  que los inició.
- **Limpia lo que nadie usa.** Servidores de desarrollo, ejecutores de tests, servidores MCP y navegadores headless cuyo
  proceso padre ha salido. También tareas en segundo plano de agentes de IA, procesos auxiliares obsoletos de apps y, en un
  Mac, `caffeinate` que llevan mucho tiempo en marcha.
- **Pausa en lugar de matar.** Congela una compilación o una indexación pesada con un clic y reanúdala más tarde sin
  perder el progreso.
- **Seguro por diseño.** Primero, una simulación. Comprueba la identidad de cada proceso antes de cada señal, guarda un
  registro desde el que puedes reiniciar y nunca toca procesos del sistema ni de otros usuarios.
- **Todos tus servidores en una sola página.** Añade una máquina una vez por SSH y luego míralas todas juntas y actúa sobre
  cualquiera. Sin puertos que abrir ni tokens que copiar.
- **Habla con tus agentes (MCP).** `mopsy mcp` permite que Claude Code, Codex o Cursor comprueben si hay memoria antes de
  un trabajo pesado, registren lo que ejecutan y soliciten limpiezas. Todo lo que vaya más allá de lo que permitas espera
  tu Aprobar en el panel de Mopsy; un agente nunca puede confirmar por ti.
- **Un asistente con tu propio modelo (opcional).** Conecta cualquier API con formato OpenAI o Anthropic (o un Ollama /
  LM Studio local) y pregunta “¿por qué va lento?” con `mopsy ask` o en el panel del Mac. Actúa dentro de los mismos
  límites que los agentes y no guarda nada secreto en texto plano.
- **En 10 idiomas**, según el idioma de tu sistema. **Hecho para ampliarse:** todo es un plugin detrás de un único control
  de seguridad.

## Qué tienes en cada sistema

| | macOS 13+ | Linux (x86_64, aarch64) | Windows (x64) |
| --- | --- | --- | --- |
| Panel | app de la barra de menús | icono de bandeja + ventana `mopsy-desktop` | icono de bandeja + panel desplegable |
| Restos, tareas en ejecución, apps por memoria, sesiones de IA, modelos locales | ✓ | ✓ | ✓ |
| Tasa de paginación y “qué lo está ralentizando” | ✓ | ✓ | carga de memoria (sin tasa de paginación) |
| Contenedores (Docker, OrbStack, Colima) | ✓ | ✓ | todavía no |
| VM y servicios de desarrollo (servicios de Homebrew, simuladores…) | ✓ | – | – |
| Cachés de desarrollo | ✓ | ✓ | solo las que tienen su propio comando de limpieza |
| Ajustes | ventana de Ajustes o `mopsy config` | `mopsy config` | `mopsy config` |
| Asistente integrado | panel y `mopsy ask` | `mopsy ask` | `mopsy ask` |
| CLI, servidor MCP, servidores por SSH, panel web | ✓ | ✓ | ✓ |

## Instalación

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# o el script de instalación (verifica el SHA-256 de la descarga)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

La app de la barra de menús se inicia justo después de instalarla, y `mopsy` se enlaza en `~/.local/bin`. Las versiones
publicadas tienen firma ad hoc y no están notarizadas. Si macOS bloquea el primer inicio, abre Ajustes del Sistema →
Privacidad y seguridad y haz clic en **Abrir igualmente**.

**Linux**

```bash
# el comando mopsy en ~/.local/bin; --desktop añade mopsy-desktop (la ventana del panel), la entrada del menú de
# aplicaciones y el inicio de la bandeja al iniciar sesión. Si lo ejecutas en una terminal sin esa opción, el script pregunta.
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

En un servidor, omite `--desktop`: `mopsy` es un único binario estático sin bibliotecas de escritorio. `mopsy-desktop`
enlaza GTK 4, así que se distribuye aparte, como `mopsy-desktop-<version>-linux-<arch>.tar.gz` o como `.deb`
(`sudo apt install ./mopsy-desktop_<version>_amd64.deb` instala GTK 4 de paso). Si falta GTK 4, el script muestra el
comando que lo instala, pero nunca lo instala por su cuenta.

**Windows (x64)**

```powershell
# en PowerShell: descarga la última versión, comprueba su SHA-256 y la instala por ti (sin permisos de administrador)
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

O descarga `mopsy-<version>-windows-x86_64.zip` desde [Releases](https://github.com/BradZhone/mopsy/releases/latest),
descomprímelo y haz doble clic en `mopsy.exe`. En ambos casos Mopsy queda en `%LOCALAPPDATA%\Programs\Mopsy`, en tu `PATH`,
en el menú Inicio y en el área de notificación, desde ya y en cada inicio de sesión. `mopsy remove --yes` lo deshace todo.

**Desde el código fuente:** en un Mac (solo las herramientas de línea de comandos de Swift, sin Xcode)
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`; en Linux con Swift 6.1,
`swift build -c release --product mopsy` y copia `.build/release/mopsy` a un directorio de tu `PATH` (para la ventana del
panel, consulta [CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)).

## Pruébalo

```bash
mopsy sweep          # simulación: qué se podría limpiar y cuánta memoria ocupa
mopsy sweep --yes    # límpialo y muestra un resumen de una línea
mopsy history        # qué se limpió y cuándo
mopsy status         # memoria, swap, paginación y los que más usan
mopsy                # en una terminal: un pequeño menú con todo
```

Después abre el panel: haz clic en Mopsy en la barra de menús (Mac) o en el icono de bandeja (Linux y Windows). Todos los
paneles muestran la memoria, la swap y la paginación con un diagnóstico, las solicitudes de los agentes para aprobar o
rechazar, los restos para limpiar uno a uno o todos a la vez, las tareas en ejecución para pausar, reanudar o finalizar, las
apps por memoria, las sesiones de IA y los modelos locales, los contenedores, las cachés de desarrollo y tus servidores. Todo
lo que no sea reversible te pregunta antes.

Para echar un vistazo primero con datos inventados: `mopsy panel --demo` (en cualquier sistema, en el navegador),
`mopsy-desktop --demo` en Linux y `mopsy tray --demo` en Windows.

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: una simulación que lista cuatro procesos sobrantes y luego los limpia (datos de demostración inventados)">

## En un Mac

Mopsy vive en la barra de menús. Puede mostrar solo la memoria, o también la swap y la CPU, en un estilo compacto de dos
líneas que cabe junto a la muesca de un MacBook:

<img src="docs/images/menubar.png" width="320" alt="Los estilos del icono de la barra de menús: solo memoria, o memoria, swap y CPU en dos líneas">

El engranaje del panel abre Ajustes: General, Reglas, Protegidos, Alertas, Plugins, AI, Servidores e Historial. El inicio
al iniciar sesión está en General.

- **¿No ves el icono?** Cuando hay muchos iconos en la barra de menús, macOS oculta los que no caben junto a la muesca.
  Vuelve a abrir Mopsy (con Spotlight, o con doble clic en el Finder) y mostrará el mismo panel en una ventana, con formas
  de hacer sitio. En cuanto aparezca el icono, arrástralo con ⌘ hasta donde quieras.
- Las notificaciones son opcionales: sin ellas, el contador ⚠ de la barra de menús sigue indicando lo que requiere atención.

## En Linux

`mopsy tray` pone Mopsy en la bandeja del sistema. El icono muestra el porcentaje de memoria en uso, con un color según la
presión (verde, ámbar, rojo); pasa el puntero por encima para ver la swap y la paginación. Un clic izquierdo abre el panel
como ventana nativa junto al icono. Sigue el estilo claro u oscuro, se cierra al hacer clic en otro sitio o pulsar Esc, y no
deja nada en memoria una vez cerrado. Un clic derecho abre un menú para el trabajo diario: aprobar o rechazar la solicitud de
un agente, limpiar restos y pausar o reanudar una tarea en ejecución. Sin mopsy-desktop, cualquier clic abre el menú y el
panel completo se abre en el navegador.

```bash
mopsy tray                  # el icono de bandeja; vuelve a ejecutarlo para abrir el panel completo
mopsy tray --install        # añade Mopsy al menú de aplicaciones (--autostart: inicia la bandeja al iniciar sesión)
mopsy tray --stop           # lo detiene
mopsy config                # todos los ajustes: idioma, permisos de los agentes, asistente, …
```

Necesita un escritorio con bandeja StatusNotifierItem: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, y GNOME con la
extensión "AppIndicator and KStatusNotifierItem Support" (Ubuntu la trae activada). Si no la hay, `mopsy tray` lo indica,
mantiene las notificaciones y muestra el icono en cuanto aparezca una bandeja. En X11 la ventana del panel se abre justo
junto al icono. En Wayland una app no puede colocar sus propias ventanas, así que decide el escritorio (GNOME la centra), y
puede que la ventana no se quede por encima de las demás. `MOPSY_DESKTOP=off` mantiene el menú y el panel web.

Los ajustes están en `~/.local/share/mopsy` y el registro en `~/.local/state/mopsy` (o bajo `XDG_DATA_HOME` y
`XDG_STATE_HOME`). Las cachés de disco van a la Papelera de freedesktop.

## En Windows

`mopsy tray` pone en el área de notificación un icono que muestra el porcentaje de memoria en uso, con un color según la
presión; pasa el puntero por encima para ver el archivo de paginación y la paginación. Haz clic en él para abrir un panel
desplegable como los de volumen y red del propio Windows, con las mismas secciones que los demás paneles. Todo lo que se
pueda reiniciar o pueda perder datos vuelve a preguntar ahí mismo antes de ejecutarse. Haz clic derecho en el icono para ver
un menú con las acciones habituales; Mopsy muestra una notificación cuando un agente pide aprobación. Se dibuja con
Direct2D, no necesita instalar nada y libera los recursos de dibujo del panel desplegable mientras está cerrado.

```powershell
mopsy tray --install # lo inicia al iniciar sesión (--uninstall lo quita; --stop lo detiene)
mopsy sweep          # simulación, como en todas partes
mopsy mcp config     # conecta Claude Code, Codex o Cursor
```

Los ajustes están en `%APPDATA%\Mopsy` y el registro en `%LOCALAPPDATA%\Mopsy\Logs`. Los restos se rastrean hasta el agente
que los inició, salvo los procesos que se ejecutan como administrador, que Windows no deja leer a Mopsy. Las demás
diferencias están en [Windows](docs/ARCHITECTURE.md#windows).

## Tus servidores, en un solo lugar

Añade cada máquina una vez y luego míralas todas juntas y actúa sobre cualquiera (datos de demostración inventados):

<img src="docs/images/web-servers.png" width="640" alt="Vista general del panel de Mopsy: este ordenador y tres servidores con memoria, presión, restos y solicitudes pendientes">

```bash
mopsy remote add gpu-box me@10.0.0.8   # también vale un Host de ~/.ssh/config
mopsy remote install gpu-box           # si mopsy aún no está allí (pregunta antes)
mopsy remote                           # todas las máquinas, una línea cada una
mopsy panel                            # la misma vista en el navegador; también se pueden añadir servidores ahí
```

Ajustes → Servidores en el Mac, la ventana de Linux y el panel desplegable de Windows muestran la misma lista. Mopsy usa tu
configuración y tus claves SSH y nunca pide una contraseña. En el servidor ejecuta `mopsy serve --stdio` dentro de la sesión
SSH: no se escucha en ningún puerto y no hay token que copiar. El panel web solo funciona en 127.0.0.1 con un token nuevo en
cada inicio, así que otros programas y páginas web no pueden usarlo.

## Con agentes de IA

Lo más fácil: copia esto a tu agente de IA (Claude Code, Codex, Cursor, Windsurf, Gemini CLI, ZCode) y él instala Mopsy si
hace falta y lo conecta consigo mismo:

> Instala Mopsy (https://github.com/BradZhone/mopsy) si no está instalado, preguntándome antes de ejecutar el instalador:
> en macOS o Linux `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`,
> en Windows, en PowerShell, `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`.
> Después ejecuta `mopsy mcp install --yes --only <qué agente eres>` (si todavía no encuentras `mopsy`, está en
> `~/.local/bin/mopsy`, o en `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe` en Windows), dime que te reinicie y
> comprueba que la herramienta status de Mopsy funciona.

¿Ya tienes Mopsy instalado? En un Mac, Ajustes → AI tiene la misma frase con la ruta de esta copia, lista para copiar, y
`mopsy mcp prompt` la muestra en cualquier sistema. Para hacerlo tú mismo, `mopsy mcp install` configura todos los agentes
que encuentra en este ordenador: usa el propio comando `mcp add` del agente cuando lo tiene y, si no, añade una entrada a su
archivo de configuración tras hacer una copia de seguridad. `mopsy mcp config` muestra los pasos manuales.

Después pregúntale *“¿por qué va lento mi ordenador?”* o dile que llame a `can_start` antes de compilaciones grandes. Lo que
los agentes pueden hacer sin preguntar se configura en Ajustes → AI en un Mac, o con `mopsy config agent.autonomy 0|1|2`.
Sin MCP, los agentes pueden usar igualmente la CLI; [llms.txt](llms.txt) les indica que se limiten a leer y que te pregunten
antes de limpiar nada.

**Mopsy coordina a tus agentes.** Cada sesión de agente (una ventana de Claude Code, Codex o ZCode) se reconoce por su
propio proceso, así que Mopsy puede hablar con ella:

- **Antes del trabajo pesado.** Para Claude Code y Codex, `mopsy mcp install` también añade los hooks de Mopsy
  (`--no-hooks` los omite; `mopsy hook remove` los quita). Cuando un agente va a lanzar una compilación, una tanda de
  pruebas, un bundler, contenedores o un modelo local con la memoria casi agotada, Mopsy hace lo que elegiste en
  Ajustes → AI, o con `mopsy config steward.mode`. `remind` lo deja ejecutarse y avisa al agente de que la memoria está
  justa. `hold`, el valor por defecto, retiene el comando y le dice al agente por qué. `free` primero hace sitio, pero
  solo dentro de lo que los agentes pueden hacer: pausa tareas de prioridad baja y descarga modelos inactivos. Los
  comandos normales pasan en pocos milisegundos.
- **Cuando vuelve a haber sitio,** el agente retenido se entera con su próximo hook o llamada a una herramienta de
  Mopsy. En Claude Code iniciado con Mopsy como canal (`--dangerously-load-development-channels server:mopsy`, mientras
  los canales estén en vista previa), el mensaje llega al instante, incluso si el agente está inactivo.
- **Mensajes tuyos o del asistente.** Déjale un mensaje a una sesión: en la vista Coordinación de agentes de la ventana
  del asistente, con `mopsy steward tell N "…"`, o pidiéndoselo al asistente (“dile a la sesión de Codex que espere con
  sus pruebas”). `mopsy steward` lista las sesiones y lo que Mopsy hizo recientemente.

<img src="docs/images/coordination.png" width="640" alt="La vista Coordinación de agentes de la ventana del asistente: las sesiones de agentes en ejecución, cada una con un botón Mensaje…, y las decisiones recientes de Mopsy (datos de demostración inventados)">

**El asistente integrado** usa tu propio modelo y funciona como un chat: primero echa un vistazo a la máquina, responde
a medida que llega la respuesta y convierte lo que recomienda en botones (o comandos `mopsy act`) que solo se ejecutan
cuando los pulsas, con la misma confirmación que el panel. Las conversaciones se guardan, así que una pregunta de
seguimiento tiene el contexto. En un Mac tiene su propia ventana: pregunta en el panel o haz clic en el icono de chat
que hay al lado (datos de demostración inventados):

<img src="docs/images/assistant.png" width="640" alt="La ventana del asistente: una respuesta sobre por qué va lento el Mac, con botones Pausar, Finalizar y Descargar para lo que sugiere">

En un Mac, configúralo en Ajustes → AI; en Linux y Windows:

```bash
mopsy config assistant.format openai            # o anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # la clave, escrita en un prompt o por tubería; nunca en settings.json
mopsy config assistant.enabled on
mopsy ask                                       # una conversación: /do N ejecuta una sugerencia, /new empieza de nuevo
mopsy ask "why is it slow?"                     # una sola pregunta; -c continúa la última conversación, --steps muestra las llamadas a herramientas
```

Mopsy guarda la clave él mismo, en un archivo que solo puede leer su propietario, cifrada para este ordenador (una copia
no se puede abrir en otro), y nunca pide contraseña. Los tokens diarios tienen un límite
(`mopsy config assistant.daily-tokens 2m`, o `unlimited`).

## Seguridad

| | |
| --- | --- |
| **Primero, una simulación** | `mopsy sweep` solo lista. No se finaliza nada hasta que añades `--yes` o haces clic en Limpiar en el panel. |
| **Sin confusiones de pid** | Cada señal va dirigida a una identidad `pid + hora de inicio`, que se vuelve a comprobar justo antes de enviarla. Un pid reciclado nunca se ve afectado. |
| **Árboles completos** | Los árboles de procesos se congelan, se vuelven a analizar, se les pide que salgan y solo entonces se fuerza su final. También se capturan los hijos creados durante el periodo de gracia. |
| **En uso significa no tocar** | Las conexiones abiertas, la actividad de CPU, las escrituras recientes en el log o un inicio reciente mantienen un proceso fuera de la limpieza. |
| **Nunca se tocan** | Sesiones de tmux y screen, servicios que ejecuta el sistema (trabajos de launchd, servicios de systemd), apps que tienes abiertas, tus patrones de protección y procesos de root o de otros usuarios. |
| **La automatización es opcional** | Las reglas son *preguntar* por defecto. Las reglas *auto* empiezan en modo sombra, solo actúan sobre los hallazgos más seguros y tienen límite de frecuencia. |
| **Un único control para todo** | Los paneles, la CLI y los agentes de IA pasan por el mismo `ActionBroker`. Los agentes no pueden confirmar en tu nombre. |
| **Registro** | Cada acción se registra en un `journal.jsonl` que solo puede leer su propietario (`~/Library/Logs/Mopsy` en un Mac). Los restos se pueden reiniciar desde el historial. |

Cómo se evalúa un proceso, paso a paso, se explica en [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged).

## Línea de comandos

```bash
mopsy resources --json            # restos, tareas en ejecución, apps, contenedores, con acciones y niveles de riesgo
mopsy act <resource-id> end --yes # las mismas comprobaciones que el panel
mopsy plugins                     # plugins instalados y las capacidades que declaran
mopsy docker                      # contenedores: memoria, CPU, inactividad, emulación x86
mopsy disk                        # cachés de desarrollo que Mopsy puede limpiar
mopsy config [KEY [VALUE]]        # ajustes, p. ej. mopsy config language es
mopsy update                      # actualiza a la última versión (Homebrew: brew upgrade --cask mopsy)
mopsy --help                      # todo lo demás
```

Los paneles, la CLI y el servidor MCP comparten un único archivo de ajustes, así que un cambio en uno se refleja en los demás.

**En 10 idiomas:** English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português y Русский. Mopsy y su
script de instalación siguen el idioma del sistema. Cámbialo en Ajustes → General en un Mac, con
`mopsy config language es`, o en cada ejecución con `mopsy --lang es`.

## Hoja de ruta

- **Windows**: Docker Desktop (usa una canalización con nombre) y limpiar las cachés de disco enviándolas a la Papelera de reciclaje.
- **Versiones para Mac firmadas y notarizadas** cuando haya una cuenta de Apple Developer, y después actualizaciones en el sitio.

Las ideas y los votos son bienvenidos en [Discussions](https://github.com/BradZhone/mopsy/discussions). Qué cambió en cada
versión, y qué espera a la siguiente, está en [CHANGELOG.md](CHANGELOG.md).

## Contribuir

Los plugins son la forma más fácil de empezar: basta con un paquete JSON o un pequeño script en cualquier lenguaje, sin
recompilar nada. [docs/PLUGINS.md](docs/PLUGINS.md) explica los tres tipos y [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
muestra cómo encajan las piezas. Lee [CONTRIBUTING.md](CONTRIBUTING.md) y el [Código de conducta](CODE_OF_CONDUCT.md).
Informa de los problemas de seguridad en privado como se describe en [SECURITY.md](SECURITY.md).

## Apoyo

Si Mopsy encontró algo que tu ordenador escondía, una ⭐ ayuda a que otros lo encuentren. Una captura de tu resultado de
`mopsy sweep` ayuda todavía más.

## Licencia

[MIT](LICENSE). El nombre y el logotipo identifican las versiones oficiales; consulta [TRADEMARK.md](TRADEMARK.md).
