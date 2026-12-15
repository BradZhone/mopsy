<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Logo do Mopsy">

# Mopsy

**Descubra por que seu Mac está lento e recupere a memória com segurança.**<br>
Servidores de desenvolvimento esquecidos, servidores MCP órfãos, tarefas em segundo plano de agentes de IA, tarefas descontroladas: encontrados, explicados, limpos.

**macOS** · **Linux** (linha de comando, painel web, ícone de bandeja) · **Windows** (linha de comando, painel web, ícone de bandeja)

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#início-rápido)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="O painel do Mopsy na barra de menus">

</div>

## Recursos

- **Uma ferramenta gratuita no lugar de três.** O que você montaria com o Monitor de Atividade, o iStat Menus e `kill -9`,
  na barra de menus. Diferente de todos eles, ele entende de agentes de IA e contêineres.
- **Diz por que está lento.** Mostra a **taxa de paginação**, que é o que realmente trava um Mac quando a memória acaba, e
  aponta as tarefas em execução que a causam.
- **Conhece suas ferramentas de IA.** Veja cada sessão do Claude Code, Codex, Gemini CLI, Cursor ou ZCode com sua memória e seus
  servidores MCP. Descarregue com um clique os modelos ociosos do Ollama / LM Studio. Os restos são rastreados até o agente que
  os iniciou.
- **Limpa o que ninguém usa.** Servidores de desenvolvimento, executores de testes, servidores MCP e navegadores headless cujo
  processo pai encerrou. Também tarefas em segundo plano de agentes de IA, auxiliares de apps obsoletos e `caffeinate` rodando
  há muito tempo.
- **Pausa em vez de matar.** Congele um build ou indexação pesada com um clique e retome depois sem perder o progresso.
- **Seguro desde o projeto.** Primeiro uma simulação. Ele confere a identidade de cada processo antes de cada sinal, mantém um
  registro a partir do qual você pode reiniciar e nunca mexe em processos do sistema ou de outros usuários.
- **Conversa com seus agentes (MCP).** `mopsy mcp` permite que Claude Code, Codex ou Cursor verifiquem a folga de memória antes
  de trabalhos pesados, registrem o que executam e peçam limpezas. Tudo o que for além do que você permite espera o seu Aprovar
  na barra de menus; um agente nunca pode confirmar por você.
- **Um assistente com seu próprio modelo (opcional).** Conecte qualquer API no formato OpenAI ou Anthropic (ou um Ollama /
  LM Studio local) e pergunte “por que meu Mac está lento?” no painel ou com `mopsy ask`. Ele age dentro dos mesmos limites que
  os agentes e não guarda nada secreto em texto simples.
- **Feito para ser estendido.** Tudo é um plugin por trás de uma única verificação de segurança.

## Início rápido

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# Ou o script de instalação (verifica o SHA-256 do download)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux: o mesmo script instala o comando mopsy (x86_64 ou aarch64) em ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Ou compile a partir do código-fonte (só as ferramentas de linha de comando do Swift, sem Xcode)
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # simulação: o que poderia ser limpo e quanta memória ocupa
mopsy sweep --yes    # limpa e mostra um resumo de uma linha
mopsy history        # o que foi limpo, e quando
```

O app da barra de menus inicia logo após a instalação. As versões publicadas têm assinatura ad hoc e não são notarizadas. Se o
macOS bloquear a primeira abertura, abra Ajustes do Sistema → Privacidade e Segurança e clique em **Abrir Mesmo Assim**.

**Com um agente de IA:** conecte o Mopsy como servidor MCP (`mopsy mcp config` mostra os comandos exatos), por exemplo

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

Depois pergunte *“por que meu Mac está lento?”* ou peça que ele chame `can_start` antes de builds grandes. Sem MCP, os agentes
ainda podem usar a CLI; [llms.txt](llms.txt) diz a eles para ficarem só na leitura e perguntarem a você antes de limpar qualquer
coisa.

**No Linux:** `mopsy tray` coloca o Mopsy na bandeja do sistema. O ícone mostra a memória em uso em porcentagem, colorido pela
pressão (verde, âmbar, vermelho); passe o mouse sobre ele para ver swap e paginação. O menu faz o trabalho do dia a dia
diretamente: aprovar ou recusar a solicitação de um agente (o que pode perder dados abre o painel), limpar restos e pausar ou
retomar uma tarefa em execução.

```bash
mopsy tray                  # o ícone da bandeja; execute de novo para abrir o painel completo
mopsy tray --install        # adiciona o Mopsy ao menu de aplicativos (--autostart: inicia a bandeja ao entrar)
mopsy tray --stop           # para
```

É preciso um desktop com bandeja StatusNotifierItem: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar e GNOME com a extensão
"AppIndicator and KStatusNotifierItem Support" (o Ubuntu já vem com ela ativada). Sem uma, o `mopsy tray` avisa, mantém as
notificações funcionando e mostra o ícone assim que uma bandeja aparecer.

**Seus servidores em um só lugar:** adicione cada máquina uma vez e depois veja todas lado a lado e aja em qualquer uma
(dados de demonstração fictícios):

<img src="docs/images/web-servers.png" width="640" alt="Visão geral do painel do Mopsy: este computador e três servidores com memória, pressão, restos e solicitações pendentes">

```bash
mopsy remote add gpu-box me@10.0.0.8   # um Host do ~/.ssh/config também funciona
mopsy remote install gpu-box           # se o mopsy ainda não estiver lá (pergunta antes)
mopsy remote                           # todas as máquinas, uma linha cada
mopsy panel                            # a mesma visão no navegador; também dá para adicionar servidores lá
```

O Mopsy usa sua configuração e suas chaves SSH e nunca pede senha. No servidor, ele executa `mopsy serve --stdio` dentro da
sessão SSH: nada escuta em uma porta e não há token para copiar. O painel em si roda só em 127.0.0.1, com um token novo a cada
início, então outros programas e páginas web não conseguem usá-lo.

**No Windows (x64):** baixe `mopsy-<version>-windows-x86_64.zip` em
[Releases](https://github.com/BradZhone/mopsy/releases/latest) (confira com o `.sha256` ao lado), descompacte e adicione a pasta
`mopsy-<version>-windows-x86_64` ao seu `PATH` (o `mopsy.exe` precisa das DLLs ao lado dele). Depois, no PowerShell ou no
Windows Terminal:

```powershell
mopsy tray           # o Mopsy na área de notificação
mopsy tray --install # inicia quando você entra (--uninstall remove isso; --stop o para)
mopsy panel          # o painel no navegador
mopsy sweep          # simulação, igual no Mac
mopsy mcp config     # conecta Claude Code, Codex ou Cursor
```

`mopsy tray` coloca na área de notificação um ícone que mostra a memória em uso em porcentagem, colorido pela pressão; passe o
mouse sobre ele para ver o arquivo de paginação e a paginação. Clique nele para abrir um painel suspenso como os de volume e rede
do próprio Windows: memória, arquivo de paginação e CPU, o que está deixando o PC lento, solicitações de agentes para aprovar ou
recusar, restos para encerrar um a um ou todos de uma vez, tarefas em execução para pausar ou retomar, apps por memória, sessões
de IA e modelos locais, caches de desenvolvimento e seus servidores. Tudo o que pode ser reiniciado ou perder dados pergunta mais
uma vez ali mesmo antes de executar. Clique com o botão direito no ícone para ver um menu com as ações do dia a dia, e o Mopsy
mostra uma notificação quando um agente pede aprovação. Ele é desenhado com Direct2D, não precisa instalar nada e libera os
recursos de desenho do painel suspenso enquanto ele está fechado.

Os ajustes ficam em `%APPDATA%\Mopsy` e o registro em `%LOCALAPPDATA%\Mopsy\Logs`. Os restos são rastreados até o agente que os
iniciou como no Mac, exceto processos executados como administrador, que o Windows não deixa o Mopsy ler; as outras diferenças
estão em [Windows](docs/ARCHITECTURE.md#windows).

## Segurança

| | |
| --- | --- |
| **Primeiro uma simulação** | `mopsy sweep` só lista. Nada é encerrado até você adicionar `--yes` ou clicar em Limpar no painel. |
| **Sem confusão de pid** | Cada sinal mira uma identidade `pid + horário de início`, conferida de novo logo antes do envio. Um pid reciclado nunca é atingido. |
| **Árvores inteiras, sem escapar** | As árvores de processos são congeladas, varridas de novo, recebem o pedido para encerrar (SIGTERM) e só então são forçadas. Filhos criados durante o prazo de tolerância também são pegos. |
| **Em uso quer dizer não mexer** | Conexões abertas, atividade de CPU, gravações recentes no log ou um início recente mantêm um processo fora da limpeza. |
| **Nunca são tocados** | Sessões do tmux e do screen, serviços do launchd, apps que você tem abertos, seus padrões de proteção e processos do root ou de outros usuários. |
| **Automação só se você quiser** | As regras vêm como *perguntar*. Regras *auto* começam em modo sombra, só agem nas descobertas de maior confiança e têm limite de frequência. |
| **Uma verificação para tudo** | Painel, CLI e agentes de IA passam todos pelo mesmo `ActionBroker`. Agentes não podem confirmar em seu nome. |
| **Registro** | Cada ação é registrada em `~/Library/Logs/Mopsy/journal.jsonl` (só o dono pode ler). Restos podem ser reiniciados a partir do histórico. |

## Recursos em detalhe

**Limpar restos** (dados de demonstração fictícios):

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: uma simulação que lista quatro processos remanescentes e depois os limpa">

**Veja cada recurso e aja sobre ele pela verificação de segurança:**

```bash
mopsy resources --json            # restos, tarefas em execução, apps, contêineres, com ações e níveis de risco
mopsy act <resource-id> end --yes # as mesmas verificações do painel
mopsy plugins                     # plugins instalados e os recursos que declaram
mopsy docker                      # contêineres: memória, CPU, ociosidade, emulação x86
mopsy status                      # memória, swap, paginação e os que mais usam
mopsy config                      # ajustes pela linha de comando, por ex. mopsy config assistant.daily-tokens 2m
mopsy update                      # atualiza para a versão mais recente (Homebrew: brew upgrade --cask mopsy)
mopsy                             # no terminal: um pequeno menu com o que está acima
```

**Na barra de menus:**
- Memória, swap, CPU e paginação num relance, com histórico.
- “Quem usa memória”, agrupado por app, com *Encerrar* e um *Forçar encerramento* confirmado à parte.
- Tarefas em execução que deixam o Mac lento, com *Pausar*, *Retomar* e *Encerrar*.
- Projetos Compose do Docker / OrbStack, com detecção de ociosidade; parar é sempre manual.
- Caches de desenvolvimento no disco (npm, pnpm, pip, Homebrew, Xcode, Gradle, `node_modules` esquecidos…), limpos com o
  comando de cada ferramenta ou movidos para o Lixo. Para limpar o disco inteiro, recomendamos o [Mole](https://github.com/tw93/Mole).
- Serviços de desenvolvimento e VMs: serviços do Homebrew, simuladores, emuladores Android, daemons do Gradle e máquinas no
  Colima, Podman, Lima, minikube, k3d, UTM, Tart e Parallels.
- Notificações quando a memória está para acabar ou um processo não para de crescer.

> Em 10 idiomas: English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português e Русский. O Mopsy segue o idioma
> do sistema; mude em Ajustes → Geral, com `mopsy config language pt-BR`, ou a cada execução com `mopsy --lang pt-BR`.

## Roteiro

- **Windows**: Docker Desktop (ele usa um pipe nomeado) e limpeza dos caches de disco para a Lixeira.
- **Versões assinadas e notarizadas** quando houver uma conta Apple Developer, e depois atualizações no próprio lugar.

Ideias e votos são bem-vindos em [Discussions](https://github.com/BradZhone/mopsy/discussions).

## Como contribuir

Plugins são o caminho mais fácil: um pacote JSON ou um pequeno script em qualquer linguagem basta, sem recompilar nada.
[docs/PLUGINS.md](docs/PLUGINS.md) explica os três tipos e [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) mostra como as partes se
encaixam. Leia o [CONTRIBUTING.md](CONTRIBUTING.md) e o [Código de Conduta](CODE_OF_CONDUCT.md). Relate problemas de segurança
de forma privada, como descrito no [SECURITY.md](SECURITY.md).

## Apoie

Se o Mopsy encontrou algo que seu Mac estava escondendo, uma ⭐ ajuda outras pessoas a encontrá-lo. Uma captura de tela do seu
resultado do `mopsy sweep` ajuda ainda mais.

## Licença

[MIT](LICENSE). O nome e o logo identificam as versões oficiais; veja [TRADEMARK.md](TRADEMARK.md).
