<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Logo do Mopsy">

# Mopsy

**Descubra por que seu computador está lento e recupere a memória com segurança.**<br>
Servidores de desenvolvimento esquecidos, servidores MCP órfãos, tarefas em segundo plano de agentes de IA, tarefas descontroladas: encontrados, explicados, limpos.

App da barra de menus no **macOS** · ícone de bandeja e janela de painel no **Linux** · ícone de bandeja e painel suspenso no
**Windows** · um só comando `mopsy` nos três, servidores incluídos

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#instalação)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="O painel do Mopsy na barra de menus do macOS">

</div>

## Recursos

- **Uma ferramenta gratuita no lugar de três.** O que você montaria com um gerenciador de tarefas, um monitor de recursos e
  `kill -9`, a um clique na barra de menus ou na bandeja. Diferente de todos eles, ele entende de agentes de IA e contêineres.
- **Diz por que está lento.** Mostra a **taxa de paginação**, que é o que realmente trava um computador quando a memória acaba,
  e aponta as tarefas em execução que a causam.
- **Conhece suas ferramentas de IA.** Veja cada sessão do Claude Code, Codex, Gemini CLI, Cursor ou ZCode com sua memória e seus
  servidores MCP. Descarregue com um clique os modelos ociosos do Ollama / LM Studio. Os restos são rastreados até o agente que
  os iniciou.
- **Limpa o que ninguém usa.** Servidores de desenvolvimento, executores de testes, servidores MCP e navegadores headless cujo
  processo pai encerrou. Também tarefas em segundo plano de agentes de IA, auxiliares de apps obsoletos e, no Mac, `caffeinate`
  rodando há muito tempo.
- **Pausa em vez de matar.** Congele um build ou indexação pesada com um clique e retome depois sem perder o progresso.
- **Seguro desde o projeto.** Primeiro uma simulação. Ele confere a identidade de cada processo antes de cada sinal, mantém um
  registro a partir do qual você pode reiniciar e nunca mexe em processos do sistema ou de outros usuários.
- **Todos os seus servidores em uma página.** Adicione uma máquina uma vez por SSH e veja todas lado a lado, agindo em qualquer
  uma delas. Nenhuma porta para abrir, nenhum token para copiar.
- **Conversa com seus agentes (MCP).** `mopsy mcp` permite que Claude Code, Codex ou Cursor verifiquem a folga de memória antes
  de trabalhos pesados, registrem o que executam e peçam limpezas. Tudo o que for além do que você permite espera o seu Aprovar
  no painel do Mopsy; um agente nunca pode confirmar por você.
- **Um assistente com seu próprio modelo (opcional).** Conecte qualquer API no formato OpenAI ou Anthropic (ou um Ollama /
  LM Studio local) e pergunte “por que está lento?” com `mopsy ask` ou no painel do Mac. Ele age dentro dos mesmos limites que
  os agentes e não guarda nada secreto em texto simples.
- **Em 10 idiomas**, seguindo o idioma do sistema. **Feito para ser estendido:** tudo é um plugin por trás de uma única
  verificação de segurança.

## O que você tem em cada sistema

| | macOS 13+ | Linux (x86_64, aarch64) | Windows (x64) |
| --- | --- | --- | --- |
| Painel | app da barra de menus | ícone de bandeja + janela `mopsy-desktop` | ícone de bandeja + painel suspenso |
| Restos, tarefas em execução, apps por memória, sessões de IA, modelos locais | ✓ | ✓ | ✓ |
| Taxa de paginação e “o que está deixando lento” | ✓ | ✓ | carga de memória (sem taxa de paginação) |
| Contêineres (Docker, OrbStack, Colima) | ✓ | ✓ | ainda não |
| VMs e serviços de desenvolvimento (serviços do Homebrew, simuladores…) | ✓ | – | – |
| Caches de desenvolvimento | ✓ | ✓ | só os que têm comando de limpeza próprio |
| Ajustes | janela de Ajustes ou `mopsy config` | `mopsy config` | `mopsy config` |
| Assistente integrado | painel e `mopsy ask` | `mopsy ask` | `mopsy ask` |
| CLI, servidor MCP, servidores por SSH, painel web | ✓ | ✓ | ✓ |

## Instalação

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# ou o script de instalação (verifica o SHA-256 do download)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

O app da barra de menus inicia logo após a instalação, e o `mopsy` ganha um link em `~/.local/bin`. As versões publicadas têm
assinatura ad hoc e não são notarizadas. Se o macOS bloquear a primeira abertura, abra Ajustes do Sistema → Privacidade e
Segurança e clique em **Abrir Mesmo Assim**.

**Linux**

```bash
# o comando mopsy em ~/.local/bin; --desktop adiciona o mopsy-desktop (a janela do painel), a entrada no menu de aplicativos
# e o início da bandeja ao entrar. Executado num terminal sem essa opção, o script pergunta.
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

Num servidor, deixe de fora o `--desktop`: o `mopsy` é um único binário estático, sem bibliotecas de desktop. O `mopsy-desktop`
usa o GTK 4, por isso vem separado, como `mopsy-desktop-<version>-linux-<arch>.tar.gz` ou como `.deb`
(`sudo apt install ./mopsy-desktop_<version>_amd64.deb` já traz o GTK 4 junto). Se o GTK 4 estiver faltando, o script mostra o
comando que o instala e nunca o instala por conta própria.

**Windows (x64)**

```powershell
# no PowerShell: baixa a versão mais recente, confere o SHA-256 e instala para você (sem direitos de administrador)
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

Ou baixe `mopsy-<version>-windows-x86_64.zip` em [Releases](https://github.com/BradZhone/mopsy/releases/latest), descompacte e
clique duas vezes em `mopsy.exe`. De um jeito ou de outro, o Mopsy vai para `%LOCALAPPDATA%\Programs\Mopsy`, para o seu `PATH`,
para o menu Iniciar e para a área de notificação, agora e a cada login. `mopsy remove --yes` desfaz tudo isso.

**A partir do código-fonte:** no Mac (só as ferramentas de linha de comando do Swift, sem Xcode)
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`; no Linux com Swift 6.1,
`swift build -c release --product mopsy` e copie `.build/release/mopsy` para o seu `PATH` (para a janela do painel, veja o
[CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)).

## Experimente

```bash
mopsy sweep          # simulação: o que poderia ser limpo e quanta memória ocupa
mopsy sweep --yes    # limpa e mostra um resumo de uma linha
mopsy history        # o que foi limpo, e quando
mopsy status         # memória, swap, paginação e os que mais usam
mopsy                # no terminal: um pequeno menu com tudo
```

Depois abra o painel: clique no Mopsy na barra de menus (Mac) ou no ícone da bandeja (Linux e Windows). Todo painel mostra
memória, swap e paginação com um diagnóstico, solicitações de agentes para aprovar ou recusar, restos para limpar um a um ou
todos de uma vez, tarefas em execução para pausar, retomar ou encerrar, apps por memória, sessões de IA e modelos locais,
contêineres, caches de desenvolvimento e seus servidores. Tudo o que vai além do reversível pergunta antes.

Para dar uma olhada primeiro com dados fictícios: `mopsy panel --demo` (em qualquer sistema, no navegador), `mopsy-desktop --demo`
no Linux, `mopsy tray --demo` no Windows.

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: uma simulação que lista quatro processos remanescentes e depois os limpa (dados de demonstração fictícios)">

## No Mac

O Mopsy fica na barra de menus. Ele pode mostrar só a memória ou também swap e CPU, num estilo compacto de duas linhas que cabe
ao lado do notch de um MacBook:

<img src="docs/images/menubar.png" width="320" alt="Os estilos do ícone da barra de menus: só memória, ou memória, swap e CPU em duas linhas">

A engrenagem no painel abre os Ajustes: Geral, Regras, Protegidos, Alertas, Plugins, AI,
Servidores e Histórico. Iniciar ao entrar fica em Geral.

- **Não encontra o ícone?** Com muitos ícones na barra de menus, o macOS esconde os que não cabem ao lado do notch. Abra o
  Mopsy de novo (pelo Spotlight ou com dois cliques no Finder) e ele mostra o mesmo painel numa janela, com formas de abrir
  espaço. Quando o ícone aparecer, arraste-o com ⌘ para onde quiser.
- As notificações são opcionais: sem elas, a contagem ⚠ na barra de menus continua mostrando o que precisa de atenção.

## No Linux

`mopsy tray` coloca o Mopsy na bandeja do sistema. O ícone mostra a memória em uso em porcentagem, colorido pela pressão (verde,
âmbar, vermelho); passe o mouse sobre ele para ver swap e paginação. Um clique com o botão esquerdo abre o painel como uma janela
nativa ao lado do ícone. Ele segue o estilo claro ou escuro, fecha quando você clica em outro lugar ou aperta Esc e não ocupa
nada na memória depois de fechado. Um clique com o botão direito abre um menu para o trabalho do dia a dia: aprovar ou recusar a
solicitação de um agente, limpar restos, pausar ou retomar uma tarefa em execução. Sem o mopsy-desktop, qualquer clique abre o
menu e o painel completo abre no navegador.

```bash
mopsy tray                  # o ícone da bandeja; execute de novo para abrir o painel completo
mopsy tray --install        # adiciona o Mopsy ao menu de aplicativos (--autostart: inicia a bandeja ao entrar)
mopsy tray --stop           # para
mopsy config                # todos os ajustes: idioma, permissões dos agentes, assistente, …
```

É preciso um desktop com bandeja StatusNotifierItem: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar e GNOME com a extensão
"AppIndicator and KStatusNotifierItem Support" (o Ubuntu já vem com ela ativada). Sem uma, o `mopsy tray` avisa, mantém as
notificações funcionando e mostra o ícone assim que uma bandeja aparecer. No X11, a janela do painel abre bem junto ao ícone. No
Wayland, um app não pode posicionar as próprias janelas, então quem decide é o desktop (o GNOME a centraliza), e a janela pode
não ficar acima das outras. `MOPSY_DESKTOP=off` mantém o menu e o painel web.

Os ajustes ficam em `~/.local/share/mopsy` e o registro em `~/.local/state/mopsy` (ou em `XDG_DATA_HOME` e `XDG_STATE_HOME`).
Os caches de disco vão para a Lixeira do freedesktop.

## No Windows

`mopsy tray` coloca na área de notificação um ícone que mostra a memória em uso em porcentagem, colorido pela pressão; passe o
mouse sobre ele para ver o arquivo de paginação e a paginação. Clique nele para abrir um painel suspenso como os de volume e rede
do próprio Windows, com as mesmas seções dos outros painéis. Tudo o que pode ser reiniciado ou perder dados pergunta mais uma vez
ali mesmo antes de executar. Clique com o botão direito no ícone para ver um menu com as ações do dia a dia; o Mopsy mostra uma
notificação quando um agente pede aprovação. Ele é desenhado com Direct2D, não precisa instalar nada e libera os recursos de
desenho do painel suspenso enquanto ele está fechado.

```powershell
mopsy tray --install # inicia quando você entra (--uninstall remove isso; --stop o para)
mopsy sweep          # simulação, como em todo lugar
mopsy mcp config     # conecta Claude Code, Codex ou Cursor
```

Os ajustes ficam em `%APPDATA%\Mopsy` e o registro em `%LOCALAPPDATA%\Mopsy\Logs`. Os restos são rastreados até o agente que os
iniciou, exceto processos executados como administrador, que o Windows não deixa o Mopsy ler. As outras diferenças estão em
[Windows](docs/ARCHITECTURE.md#windows).

## Seus servidores em um só lugar

Adicione cada máquina uma vez e depois veja todas lado a lado e aja em qualquer uma (dados de demonstração fictícios):

<img src="docs/images/web-servers.png" width="640" alt="Visão geral do painel do Mopsy: este computador e três servidores com memória, pressão, restos e solicitações pendentes">

```bash
mopsy remote add gpu-box me@10.0.0.8   # um Host do ~/.ssh/config também funciona
mopsy remote install gpu-box           # se o mopsy ainda não estiver lá (pergunta antes)
mopsy remote                           # todas as máquinas, uma linha cada
mopsy panel                            # a mesma visão no navegador; também dá para adicionar servidores lá
```

Ajustes → Servidores no Mac, a janela do Linux e o painel suspenso do Windows mostram a mesma lista. O Mopsy usa sua
configuração e suas chaves SSH e nunca pede senha. No servidor, ele executa `mopsy serve --stdio` dentro da sessão SSH: nada
escuta em uma porta e não há token para copiar. O painel web roda só em 127.0.0.1, com um token novo a cada início, então outros
programas e páginas web não conseguem usá-lo.

## Com agentes de IA

O jeito mais fácil: copie isto para o seu agente de IA (Claude Code, Codex, Cursor, Windsurf, Gemini CLI, ZCode) e ele instala o
Mopsy se precisar e conecta o Mopsy a si mesmo:

> Instale o Mopsy (https://github.com/BradZhone/mopsy) se ele não estiver instalado, me perguntando antes de executar o instalador:
> no macOS ou Linux `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`,
> no Windows, no PowerShell, `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`.
> Depois execute `mopsy mcp install --yes --only <qual agente você é>` (se `mopsy` ainda não for encontrado, ele fica em
> `~/.local/bin/mopsy`, ou em `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe` no Windows), me diga para reiniciar você e
> verifique se a ferramenta status do Mopsy funciona.

O Mopsy já está instalado? Em Ajustes → AI no Mac está a mesma frase com o caminho desta cópia, pronta para copiar, e
`mopsy mcp prompt` a mostra em qualquer sistema. Para fazer você mesmo, `mopsy mcp install` configura todos os agentes que
encontrar neste computador: usa o próprio comando `mcp add` do agente quando existe e, se não, adiciona uma entrada ao arquivo de
configurações dele, depois de fazer um backup do arquivo. `mopsy mcp config` mostra os passos manuais.

Depois pergunte *“por que meu computador está lento?”* ou peça que ele chame `can_start` antes de builds grandes. O que os
agentes podem fazer sem perguntar é definido em Ajustes → AI no Mac ou com `mopsy config agent.autonomy 0|1|2`. Sem MCP, os
agentes ainda podem usar a CLI; [llms.txt](llms.txt) diz a eles para ficarem só na leitura e perguntarem a você antes de limpar
qualquer coisa.

**O Mopsy coordena seus agentes.** Cada sessão de agente (uma janela do Claude Code, Codex ou ZCode) é reconhecida pelo
próprio processo, então o Mopsy consegue falar com ela:

- **Antes de trabalho pesado.** Para o Claude Code e o Codex, o `mopsy mcp install` também adiciona os hooks do Mopsy
  (`--no-hooks` os deixa de fora; `mopsy hook remove` os remove). Quando um agente está para rodar um build, uma bateria
  de testes, um bundler, contêineres ou um modelo local com a memória quase esgotada, o Mopsy faz o que você escolheu em
  Ajustes → AI, ou com `mopsy config steward.mode`. `remind` deixa rodar e avisa o agente de que a memória está
  apertada. `hold`, o padrão, segura o comando e diz ao agente por quê. `free` primeiro abre espaço, mas só dentro do
  que os agentes podem fazer: pausa tarefas de prioridade baixa e descarrega modelos ociosos. Comandos comuns passam em
  poucos milissegundos.
- **Quando há espaço de novo,** o agente segurado fica sabendo no próximo hook ou chamada de ferramenta do Mopsy. No
  Claude Code iniciado com o Mopsy como canal (`--dangerously-load-development-channels server:mopsy`, enquanto os
  canais estão em prévia), a mensagem chega na hora, mesmo com o agente ocioso.
- **Mensagens suas ou do assistente.** Deixe uma mensagem para uma sessão: na visão Coordenação de agentes da janela do
  assistente, com `mopsy steward tell N "…"` ou pedindo ao assistente (“diga à sessão do Codex para segurar os testes”).
  `mopsy steward` lista as sessões e o que o Mopsy fez recentemente.

<img src="docs/images/coordination.png" width="640" alt="A visão Coordenação de agentes da janela do assistente: as sessões de agentes em execução, cada uma com um botão Mensagem…, e as decisões recentes do Mopsy (dados de demonstração fictícios)">

**O assistente integrado** usa seu próprio modelo e funciona como um chat: primeiro dá uma olhada na máquina, mostra a
resposta conforme ela chega e transforma o que recomenda em botões (ou comandos `mopsy act`) que só rodam quando você os
aperta, com a mesma confirmação do painel. As conversas ficam guardadas, então uma pergunta de acompanhamento tem o
contexto. No Mac ele tem uma janela própria: pergunte no painel ou clique no ícone de chat ao lado (dados de
demonstração fictícios):

<img src="docs/images/assistant.png" width="640" alt="A janela do assistente: uma resposta sobre por que o Mac está lento, com botões Pausar, Encerrar e Descarregar para o que ele sugere">

No Mac, configure-o em Ajustes → AI; no Linux e no Windows:

```bash
mopsy config assistant.format openai            # ou anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # a chave, digitada no prompt ou passada por pipe; nunca no settings.json
mopsy config assistant.enabled on
mopsy ask                                       # uma conversa: /do N executa uma sugestão, /new recomeça
mopsy ask "why is it slow?"                     # uma pergunta só; -c continua a última conversa, --steps mostra as chamadas de ferramentas
```

O Mopsy guarda a chave ele mesmo, num arquivo que só o dono pode ler, criptografada para este computador (uma cópia não
abre em outro), e nunca pede senha. Os tokens por dia têm limite (`mopsy config assistant.daily-tokens 2m` ou
`unlimited`).

## Segurança

| | |
| --- | --- |
| **Primeiro uma simulação** | `mopsy sweep` só lista. Nada é encerrado até você adicionar `--yes` ou clicar em Limpar no painel. |
| **Sem confusão de pid** | Cada sinal mira uma identidade `pid + horário de início`, conferida de novo logo antes do envio. Um pid reciclado nunca é atingido. |
| **Árvores inteiras, sem escapar** | As árvores de processos são congeladas, varridas de novo, recebem o pedido para encerrar e só então são forçadas. Filhos criados durante o prazo de tolerância também são pegos. |
| **Em uso quer dizer não mexer** | Conexões abertas, atividade de CPU, gravações recentes no log ou um início recente mantêm um processo fora da limpeza. |
| **Nunca são tocados** | Sessões do tmux e do screen, serviços que o sistema executa (jobs do launchd, serviços do systemd), apps que você tem abertos, seus padrões de proteção e processos do root ou de outros usuários. |
| **Automação só se você quiser** | As regras vêm como *perguntar*. Regras *auto* começam em modo sombra, só agem nas descobertas de maior confiança e têm limite de frequência. |
| **Uma verificação para tudo** | Painéis, CLI e agentes de IA passam todos pelo mesmo `ActionBroker`. Agentes não podem confirmar em seu nome. |
| **Registro** | Cada ação é registrada num `journal.jsonl` que só o dono pode ler (`~/Library/Logs/Mopsy` no Mac). Restos podem ser reiniciados a partir do histórico. |

Como um processo é avaliado, passo a passo, está em [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged).

## Linha de comando

```bash
mopsy resources --json            # restos, tarefas em execução, apps, contêineres, com ações e níveis de risco
mopsy act <resource-id> end --yes # as mesmas verificações do painel
mopsy plugins                     # plugins instalados e os recursos que declaram
mopsy docker                      # contêineres: memória, CPU, ociosidade, emulação x86
mopsy disk                        # caches de desenvolvimento que o Mopsy consegue limpar
mopsy config [KEY [VALUE]]        # ajustes, por ex. mopsy config language pt-BR
mopsy update                      # atualiza para a versão mais recente (Homebrew: brew upgrade --cask mopsy)
mopsy --help                      # todo o resto
```

Os painéis, a CLI e o servidor MCP compartilham um único arquivo de ajustes, então uma mudança em um aparece nos outros.

**Em 10 idiomas:** English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português e Русский. O Mopsy e seu
script de instalação seguem o idioma do sistema. Mude em Ajustes → Geral no Mac, com `mopsy config language pt-BR` ou a cada
execução com `mopsy --lang pt-BR`.

## Roteiro

- **Windows**: Docker Desktop (ele usa um pipe nomeado) e limpeza dos caches de disco para a Lixeira.
- **Versões do Mac assinadas e notarizadas** quando houver uma conta Apple Developer, e depois atualizações no próprio lugar.

Ideias e votos são bem-vindos em [Discussions](https://github.com/BradZhone/mopsy/discussions). O que mudou em cada versão, e o
que está esperando pela próxima, está no [CHANGELOG.md](CHANGELOG.md).

## Como contribuir

Plugins são o caminho mais fácil: um pacote JSON ou um pequeno script em qualquer linguagem basta, sem recompilar nada.
[docs/PLUGINS.md](docs/PLUGINS.md) explica os três tipos e
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) mostra como as partes se encaixam. Leia o
[CONTRIBUTING.md](CONTRIBUTING.md) e o [Código de Conduta](CODE_OF_CONDUCT.md). Relate problemas de segurança
de forma privada, como descrito no [SECURITY.md](SECURITY.md).

## Apoie

Se o Mopsy encontrou algo que seu computador estava escondendo, uma ⭐ ajuda outras pessoas a encontrá-lo. Uma captura de tela do
seu resultado do `mopsy sweep` ajuda ainda mais.

## Licença

[MIT](LICENSE). O nome e o logo identificam as versões oficiais; veja [TRADEMARK.md](TRADEMARK.md).
