<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Logo de Mopsy">

# Mopsy

**Découvrez pourquoi votre ordinateur est lent et récupérez la mémoire en toute sécurité.**<br>
Serveurs de dev oubliés, serveurs MCP orphelins, tâches de fond d’agents IA, tâches qui s’emballent : repérés, expliqués, nettoyés.

**macOS** : app de la barre des menus · **Linux** : icône de barre d’état et fenêtre de panneau · **Windows** : icône de
barre d’état et volet · une seule commande `mopsy` sur les trois, serveurs compris

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#installation)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="Le panneau de Mopsy dans la barre des menus de macOS">

</div>

## Fonctionnalités

- **Un outil gratuit au lieu de trois.** Ce que vous bricoleriez avec un gestionnaire de tâches, un moniteur de ressources
  et `kill -9`, à un clic depuis la barre des menus ou la barre d’état. Contrairement à eux, il connaît les agents IA et
  les conteneurs.
- **Il vous dit pourquoi c’est lent.** Il affiche le **taux de pagination**, ce qui fige réellement un ordinateur quand la
  mémoire manque, et nomme les tâches en cours qui en sont la cause.
- **Il connaît vos outils IA.** Voyez chaque session Claude Code, Codex, Gemini CLI, Cursor ou ZCode avec sa mémoire et ses
  serveurs MCP. Déchargez en un clic les modèles Ollama / LM Studio inactifs. Les résidus sont rattachés à l’agent qui les a
  lancés.
- **Il nettoie ce que personne n’utilise.** Serveurs de dev, exécuteurs de tests, serveurs MCP et navigateurs headless dont
  le parent a quitté. Mais aussi les tâches de fond des agents IA, les auxiliaires d’apps périmés et, sur un Mac, les
  `caffeinate` qui tournent depuis longtemps.
- **Mettre en pause plutôt que tuer.** Gelez une compilation ou une indexation lourde en un clic et reprenez-la plus tard
  sans perdre la progression.
- **Sûr par conception.** D’abord une simulation. Il vérifie l’identité de chaque processus avant chaque signal, tient un
  journal à partir duquel vous pouvez relancer, et ne touche jamais aux processus du système ou des autres utilisateurs.
- **Tous vos serveurs sur une seule page.** Ajoutez une machine une fois via SSH, puis voyez-les toutes côte à côte et
  agissez sur n’importe laquelle. Aucun port à ouvrir, aucun jeton à copier.
- **Il parle à vos agents (MCP).** `mopsy mcp` permet à Claude Code, Codex ou Cursor de vérifier la marge de mémoire avant
  un travail lourd, de déclarer ce qu’ils exécutent et de demander des nettoyages. Tout ce qui dépasse ce que vous autorisez
  attend votre Approuver dans le panneau de Mopsy ; un agent ne peut jamais confirmer à votre place.
- **Un assistant avec votre propre modèle (facultatif).** Connectez n’importe quelle API au format OpenAI ou Anthropic (ou
  un Ollama / LM Studio local), puis demandez « pourquoi c’est lent ? » avec `mopsy ask` ou dans le panneau du Mac. Il agit
  dans les mêmes limites que les agents et ne conserve rien de secret en clair.
- **En 10 langues**, selon la langue de votre système. **Conçu pour être étendu :** tout est un plugin derrière un même
  contrôle de sécurité.

## Ce que vous obtenez sur chaque système

| | macOS 13+ | Linux (x86_64, aarch64) | Windows (x64) |
| --- | --- | --- | --- |
| Panneau | app de la barre des menus | icône de barre d’état + fenêtre `mopsy-desktop` | icône de barre d’état + volet |
| Résidus, tâches en cours, apps par mémoire, sessions IA, modèles locaux | ✓ | ✓ | ✓ |
| Taux de pagination et « ce qui ralentit » | ✓ | ✓ | charge mémoire (sans taux de pagination) |
| Conteneurs (Docker, OrbStack, Colima) | ✓ | ✓ | pas encore |
| VM et services de dev (services Homebrew, simulateurs…) | ✓ | – | – |
| Caches de développement | ✓ | ✓ | seulement ceux qui ont leur propre commande de nettoyage |
| Réglages | fenêtre Réglages ou `mopsy config` | `mopsy config` | `mopsy config` |
| Assistant intégré | panneau et `mopsy ask` | `mopsy ask` | `mopsy ask` |
| CLI, serveur MCP, serveurs via SSH, panneau web | ✓ | ✓ | ✓ |

## Installation

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# ou le script d’installation (vérifie le SHA-256 du téléchargement)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

L’app de la barre des menus démarre juste après l’installation, et `mopsy` est lié dans `~/.local/bin`. Les versions
publiées ont une signature ad hoc et ne sont pas notarisées. Si macOS bloque le premier lancement, ouvrez Réglages Système →
Confidentialité et sécurité et cliquez sur **Ouvrir quand même**.

**Linux**

```bash
# la commande mopsy dans ~/.local/bin ; --desktop ajoute mopsy-desktop (la fenêtre du panneau), l’entrée du menu des
# applications et le lancement de l’icône à la connexion. Lancé dans un terminal sans cette option, le script pose la question.
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

Sur un serveur, omettez `--desktop` : `mopsy` est un seul binaire statique, sans bibliothèque de bureau. `mopsy-desktop`
est lié à GTK 4 et se distribue donc à part, en `mopsy-desktop-<version>-linux-<arch>.tar.gz` ou en `.deb`
(`sudo apt install ./mopsy-desktop_<version>_amd64.deb` installe GTK 4 au passage). Si GTK 4 manque, le script affiche la
commande qui l’installe, sans jamais l’installer lui-même.

**Windows (x64)**

```powershell
# dans PowerShell : télécharge la dernière version, vérifie son SHA-256 et l’installe pour vous (sans droits d’administrateur)
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

Ou téléchargez `mopsy-<version>-windows-x86_64.zip` depuis [Releases](https://github.com/BradZhone/mopsy/releases/latest),
décompressez-le et double-cliquez sur `mopsy.exe`. Dans les deux cas, Mopsy s’installe dans `%LOCALAPPDATA%\Programs\Mopsy`,
dans votre `PATH`, dans le menu Démarrer et dans la zone de notification, dès maintenant et à chaque ouverture de session.
`mopsy remove --yes` annule tout cela.

**Depuis les sources :** sur un Mac (outils en ligne de commande Swift seulement, sans Xcode)
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh` ; sous Linux avec Swift 6.1,
`swift build -c release --product mopsy`, puis copiez `.build/release/mopsy` dans un dossier de votre `PATH` (pour la
fenêtre du panneau, voir [CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)).

## Essayer

```bash
mopsy sweep          # simulation : ce qui pourrait être nettoyé, et combien de mémoire cela occupe
mopsy sweep --yes    # le nettoyer, puis afficher un résumé d’une ligne
mopsy history        # ce qui a été nettoyé, et quand
mopsy status         # mémoire, swap, pagination et les plus gourmands
mopsy                # dans un terminal : un petit menu avec tout
```

Ouvrez ensuite le panneau : cliquez sur Mopsy dans la barre des menus (Mac) ou sur l’icône de la barre d’état (Linux et
Windows). Chaque panneau affiche la mémoire, le swap et la pagination avec un diagnostic, les demandes des agents à approuver
ou refuser, les résidus à nettoyer un par un ou tous à la fois, les tâches en cours à mettre en pause, reprendre ou terminer,
les apps par mémoire, les sessions IA et les modèles locaux, les conteneurs, les caches de développement et vos serveurs.
Tout ce qui va au-delà d’une action réversible vous demande d’abord.

Pour faire le tour avec des données fictives : `mopsy panel --demo` (sur tout système, dans le navigateur),
`mopsy-desktop --demo` sous Linux, `mopsy tray --demo` sous Windows.

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep : une simulation qui liste quatre processus résiduels, puis les nettoie (données de démonstration fictives)">

## Sur Mac

Mopsy vit dans la barre des menus. Il peut afficher la mémoire seule, ou aussi le swap et le CPU, dans un style compact sur
deux lignes qui tient à côté de l’encoche d’un MacBook :

<img src="docs/images/menubar.png" width="320" alt="Les styles de l’icône de la barre des menus : la mémoire seule, ou la mémoire, le swap et le CPU sur deux lignes">

La roue dentée du panneau ouvre les Réglages : Général, Règles, Protégés, Alertes, Plugins, AI, Serveurs et Historique. Le
lancement à l’ouverture de session se trouve dans Général.

- **Vous ne voyez pas l’icône ?** Quand la barre des menus contient beaucoup d’icônes, macOS masque celles qui ne tiennent
  pas à côté de l’encoche. Rouvrez Mopsy (avec Spotlight, ou par un double clic dans le Finder) : il affiche le même panneau
  dans une fenêtre, avec des moyens de faire de la place. Une fois l’icône visible, faites-la glisser avec ⌘ là où vous
  voulez.
- Les notifications sont facultatives : sans elles, le compteur ⚠ de la barre des menus montre toujours ce qui demande votre
  attention.

## Sous Linux

`mopsy tray` place Mopsy dans la zone de notification du système. L’icône affiche la mémoire utilisée en pourcentage,
colorée selon la pression (vert, ambre, rouge) ; survolez-la pour voir le swap et la pagination. Un clic gauche ouvre le
panneau dans une fenêtre native à côté de l’icône. Il suit le style clair ou sombre, se ferme quand vous cliquez ailleurs ou
appuyez sur Échap, et ne garde rien en mémoire une fois fermé. Un clic droit ouvre un menu pour le travail quotidien :
approuver ou refuser la demande d’un agent, nettoyer les résidus, mettre en pause ou reprendre une tâche en cours. Sans
mopsy-desktop, tout clic ouvre le menu et le panneau complet s’ouvre dans le navigateur.

```bash
mopsy tray                  # l’icône ; relancez-la pour ouvrir le panneau complet
mopsy tray --install        # ajoute Mopsy au menu des applications (--autostart : lance l’icône à la connexion)
mopsy tray --stop           # l’arrête
mopsy config                # tous les réglages : langue, permissions des agents, assistant, …
```

Il faut un bureau avec une zone StatusNotifierItem : KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, et GNOME avec
l’extension "AppIndicator and KStatusNotifierItem Support" (activée d’office sous Ubuntu). À défaut, `mopsy tray` le signale,
garde les notifications actives et affiche l’icône dès qu’une zone apparaît. Sous X11, la fenêtre du panneau s’ouvre juste à
côté de l’icône. Sous Wayland, une app ne peut pas placer ses propres fenêtres : c’est le bureau qui décide (GNOME la
centre), et la fenêtre peut ne pas rester au-dessus des autres. `MOPSY_DESKTOP=off` garde le menu et le panneau web.

Les réglages se trouvent dans `~/.local/share/mopsy`, le journal dans `~/.local/state/mopsy` (ou sous `XDG_DATA_HOME` et
`XDG_STATE_HOME`). Les caches disque vont dans la Corbeille freedesktop.

## Sous Windows

`mopsy tray` place dans la zone de notification une icône qui affiche la mémoire utilisée en pourcentage, colorée selon la
pression ; survolez-la pour voir le fichier d’échange et la pagination. Cliquez dessus pour ouvrir un volet comme ceux du
volume et du réseau de Windows, avec les mêmes sections que les autres panneaux. Tout ce qui peut être relancé ou perdre des
données demande une nouvelle confirmation sur place avant de s’exécuter. Un clic droit sur l’icône ouvre un menu avec les
actions courantes ; Mopsy affiche une notification quand un agent demande une approbation. Il est dessiné avec Direct2D, ne
nécessite aucune installation et libère les ressources de dessin du volet tant qu’il est fermé.

```powershell
mopsy tray --install # le lancer à l’ouverture de session (--uninstall l’annule ; --stop l’arrête)
mopsy sweep          # simulation, comme partout
mopsy mcp config     # connecter Claude Code, Codex ou Cursor
```

Les réglages se trouvent dans `%APPDATA%\Mopsy`, le journal dans `%LOCALAPPDATA%\Mopsy\Logs`. Les résidus sont rattachés à
l’agent qui les a lancés, sauf les processus exécutés en tant qu’administrateur, que Windows ne laisse pas Mopsy lire. Les
autres différences sont listées sous [Windows](docs/ARCHITECTURE.md#windows).

## Vos serveurs, au même endroit

Ajoutez chaque machine une fois, puis voyez-les toutes côte à côte et agissez sur n’importe laquelle (données de
démonstration fictives) :

<img src="docs/images/web-servers.png" width="640" alt="Vue d’ensemble du panneau Mopsy : cet ordinateur et trois serveurs avec leur mémoire, leur pression, leurs résidus et les demandes en attente">

```bash
mopsy remote add gpu-box me@10.0.0.8   # un Host de ~/.ssh/config fonctionne aussi
mopsy remote install gpu-box           # si mopsy n’y est pas encore (demande d’abord)
mopsy remote                           # toutes les machines, une ligne chacune
mopsy panel                            # la même vue dans le navigateur ; on peut aussi y ajouter des serveurs
```

Réglages → Serveurs sur le Mac, la fenêtre Linux et le volet Windows affichent la même liste. Mopsy utilise votre
configuration et vos clés SSH et ne demande jamais de mot de passe. Sur le serveur, il exécute `mopsy serve --stdio` dans la
session SSH : rien n’écoute sur un port et il n’y a aucun jeton à copier. Le panneau web ne tourne que sur 127.0.0.1 avec un
jeton renouvelé à chaque démarrage, si bien que les autres programmes et pages web ne peuvent pas l’utiliser.

## Avec des agents IA

Le plus simple : copiez ceci à votre agent IA (Claude Code, Codex, Cursor, Windsurf, Gemini CLI, ZCode) ; il installe Mopsy si
besoin et le connecte à lui-même :

> Installe Mopsy (https://github.com/BradZhone/mopsy) s’il n’est pas installé, en me demandant avant de lancer l’installateur :
> sous macOS ou Linux `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`,
> sous Windows dans PowerShell `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`.
> Lance ensuite `mopsy mcp install --yes --only <quel agent tu es>` (si `mopsy` est encore introuvable, il se trouve dans
> `~/.local/bin/mopsy`, ou `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe` sous Windows), dis-moi de te redémarrer, puis
> vérifie que l’outil status de Mopsy fonctionne.

Mopsy est déjà installé ? Sur un Mac, Réglages → AI propose la même phrase avec le chemin de cette copie, prête à copier, et
`mopsy mcp prompt` l’affiche partout. Pour le faire vous-même, `mopsy mcp install` configure tous les agents qu’il trouve sur
cet ordinateur : il utilise la commande `mcp add` de l’agent quand elle existe et sinon ajoute une entrée à son fichier de
configuration, après en avoir fait une sauvegarde. `mopsy mcp config` affiche les étapes manuelles.

Demandez-lui ensuite *« pourquoi mon ordinateur est-il lent ? »* ou dites-lui d’appeler `can_start` avant les grosses
compilations. Ce que les agents peuvent faire sans demander se règle dans Réglages → AI sur un Mac, ou avec
`mopsy config agent.autonomy 0|1|2`. Sans MCP, les agents peuvent quand même utiliser la CLI ; [llms.txt](llms.txt) leur
indique de rester en lecture seule et de vous demander avant de nettoyer quoi que ce soit.

**Mopsy coordonne vos agents.** Chaque session d’agent (une fenêtre de Claude Code, Codex ou ZCode) est reconnue par son
propre processus, Mopsy peut donc lui parler :

- **Avant un travail lourd.** Pour Claude Code et Codex, `mopsy mcp install` ajoute aussi les hooks de Mopsy
  (`--no-hooks` les omet ; `mopsy hook remove` les retire). Quand un agent s’apprête à lancer une compilation, des
  tests, un bundler, des conteneurs ou un modèle local alors que la mémoire est presque épuisée, Mopsy fait ce que vous
  avez choisi dans Réglages → AI, ou avec `mopsy config steward.mode`. `remind` le laisse tourner et prévient l’agent
  que la mémoire est juste. `hold`, le réglage par défaut, retient la commande et explique pourquoi à l’agent. `free`
  fait d’abord de la place, mais uniquement dans les limites de ce que les agents peuvent faire : il met en pause les
  tâches de priorité basse et décharge les modèles inactifs. Les commandes ordinaires passent en quelques millisecondes.
- **Quand il y a de nouveau de la place,** l’agent retenu en est informé à son prochain hook ou appel d’outil Mopsy.
  Avec Claude Code lancé avec Mopsy comme canal (`--dangerously-load-development-channels server:mopsy`, tant que les
  canaux sont en préversion), le message arrive tout de suite, même quand l’agent est inactif.
- **Des messages de votre part ou de l’assistant.** Laissez un message à une session : dans la vue Coordination des
  agents de la fenêtre de l’assistant, avec `mopsy steward tell N "…"`, ou en le demandant à l’assistant (« dis à la
  session Codex d’attendre avant ses tests »). `mopsy steward` liste les sessions et ce que Mopsy a fait récemment.

<img src="docs/images/coordination.png" width="640" alt="La vue Coordination des agents de la fenêtre de l’assistant : les sessions d’agents en cours, chacune avec un bouton Message…, et les décisions récentes de Mopsy (données de démonstration fictives)">

**L’assistant intégré** utilise votre propre modèle et fonctionne comme une discussion : il jette d’abord un œil à la
machine, affiche sa réponse au fur et à mesure, et transforme ce qu’il recommande en boutons (ou en commandes
`mopsy act`) qui ne s’exécutent que lorsque vous appuyez dessus, avec la même confirmation que dans le panneau. Les
conversations sont conservées, donc une question de suivi garde le contexte. Sur un Mac, il a sa propre fenêtre : posez
votre question dans le panneau, ou cliquez sur l’icône de discussion à côté (données de démonstration fictives) :

<img src="docs/images/assistant.png" width="640" alt="La fenêtre de l’assistant : une réponse expliquant pourquoi le Mac est lent, avec des boutons Pause, Terminer et Décharger pour ce qu’il suggère">

Sur un Mac, configurez-le dans Réglages → AI ; sous Linux et Windows :

```bash
mopsy config assistant.format openai            # ou anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # la clé, saisie à l’invite ou passée par un pipe ; jamais dans settings.json
mopsy config assistant.enabled on
mopsy ask                                       # une conversation : /do N exécute une suggestion, /new recommence
mopsy ask "why is it slow?"                     # une seule question ; -c reprend la dernière conversation, --steps affiche les appels d’outils
```

Mopsy garde la clé lui-même, dans un fichier lisible par le seul propriétaire et chiffré pour cet ordinateur (une copie ne
peut pas être ouverte sur un autre), et ne demande jamais de mot de passe. Les jetons par jour sont plafonnés
(`mopsy config assistant.daily-tokens 2m`, ou `unlimited`).

## Sécurité

| | |
| --- | --- |
| **D’abord une simulation** | `mopsy sweep` se contente de lister. Rien n’est terminé tant que vous n’ajoutez pas `--yes` ou ne cliquez pas sur Nettoyer dans le panneau. |
| **Pas de confusion de pid** | Chaque signal vise une identité `pid + heure de démarrage`, revérifiée juste avant l’envoi. Un pid recyclé n’est jamais touché. |
| **Des arbres entiers, sans fuite** | Les arbres de processus sont gelés, réanalysés, invités à quitter, et seulement ensuite forcés. Les enfants créés pendant le délai de grâce sont aussi rattrapés. |
| **Utilisé veut dire intouchable** | Des connexions ouvertes, une activité CPU, des écritures récentes dans le journal ou un démarrage récent tiennent un processus à l’écart du nettoyage. |
| **Jamais touchés** | Sessions tmux et screen, services que le système exécute (tâches launchd, services systemd), apps que vous avez ouvertes, vos motifs de protection, et les processus de root ou d’autres utilisateurs. |
| **L’automatisation est à activer** | Les règles sont réglées sur *demander* par défaut. Les règles *auto* commencent en mode fantôme, n’agissent que sur les résultats les plus sûrs et sont limitées en fréquence. |
| **Un seul contrôle pour tout** | Les panneaux, la CLI et les agents IA passent tous par le même `ActionBroker`. Les agents ne peuvent pas confirmer à votre place. |
| **Journal** | Chaque action est consignée dans un `journal.jsonl` lisible par le seul propriétaire (`~/Library/Logs/Mopsy` sur un Mac). Les résidus peuvent être relancés depuis l’historique. |

La façon dont un processus est jugé, étape par étape, est décrite dans [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged).

## Ligne de commande

```bash
mopsy resources --json            # résidus, tâches en cours, apps, conteneurs, avec actions et niveaux de risque
mopsy act <resource-id> end --yes # les mêmes vérifications que le panneau
mopsy plugins                     # plugins installés et capacités qu’ils déclarent
mopsy docker                      # conteneurs : mémoire, CPU, inactivité, émulation x86
mopsy disk                        # caches de développement que Mopsy peut nettoyer
mopsy config [KEY [VALUE]]        # réglages, par ex. mopsy config language fr
mopsy update                      # mettre à jour vers la dernière version (Homebrew : brew upgrade --cask mopsy)
mopsy --help                      # tout le reste
```

Les panneaux, la CLI et le serveur MCP partagent un même fichier de réglages : un changement dans l’un apparaît dans les
autres.

**En 10 langues :** English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português et Русский. Mopsy et son
script d’installation suivent la langue du système. Changez-la dans Réglages → Général sur un Mac, avec
`mopsy config language fr`, ou pour une exécution avec `mopsy --lang fr`.

## Feuille de route

- **Windows** : Docker Desktop (il utilise un canal nommé) et le nettoyage des caches disque vers la Corbeille.
- **Versions Mac signées et notarisées** dès qu’il y aura un compte Apple Developer, puis des mises à jour sur place.

Les idées et les votes sont les bienvenus dans [Discussions](https://github.com/BradZhone/mopsy/discussions). Ce qui a
changé à chaque version, et ce qui attend la prochaine, se trouve dans [CHANGELOG.md](CHANGELOG.md).

## Contribuer

Les plugins sont la porte d’entrée la plus simple : un pack JSON ou un petit script dans n’importe quel langage suffit, sans
recompilation. [docs/PLUGINS.md](docs/PLUGINS.md) présente les trois types et [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
montre comment les éléments s’assemblent. Merci de lire [CONTRIBUTING.md](CONTRIBUTING.md) et le
[Code de conduite](CODE_OF_CONDUCT.md). Signalez les problèmes de sécurité en privé, comme décrit dans [SECURITY.md](SECURITY.md).

## Soutien

Si Mopsy a trouvé quelque chose que votre ordinateur cachait, une ⭐ aide d’autres personnes à le découvrir. Une capture
d’écran de votre résultat `mopsy sweep` aide encore plus.

## Licence

[MIT](LICENSE). Le nom et le logo identifient les versions officielles ; voir [TRADEMARK.md](TRADEMARK.md).
