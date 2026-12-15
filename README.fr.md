<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Logo de Mopsy">

# Mopsy

**Découvrez pourquoi votre Mac est lent et récupérez la mémoire en toute sécurité.**<br>
Serveurs de dev oubliés, serveurs MCP orphelins, tâches de fond d’agents IA, tâches qui s’emballent : repérés, expliqués, nettoyés.

**macOS** · **Linux** (ligne de commande, panneau web, icône de barre d’état) · **Windows** (ligne de commande, panneau web, icône de barre d’état)

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#démarrage-rapide)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="Le panneau de Mopsy dans la barre des menus">

</div>

## Fonctionnalités

- **Un outil gratuit au lieu de trois.** Ce que vous bricoleriez avec le Moniteur d’activité, iStat Menus et `kill -9`,
  dans la barre des menus. Contrairement à eux, il connaît les agents IA et les conteneurs.
- **Il vous dit pourquoi c’est lent.** Il affiche le **taux de pagination**, ce qui fige réellement un Mac quand la mémoire
  manque, et nomme les tâches en cours qui en sont la cause.
- **Il connaît vos outils IA.** Voyez chaque session Claude Code, Codex, Gemini CLI, Cursor ou ZCode avec sa mémoire et ses
  serveurs MCP. Déchargez en un clic les modèles Ollama / LM Studio inactifs. Les résidus sont rattachés à l’agent qui les a
  lancés.
- **Il nettoie ce que personne n’utilise.** Serveurs de dev, exécuteurs de tests, serveurs MCP et navigateurs headless dont le
  parent a quitté. Mais aussi les tâches de fond des agents IA, les auxiliaires d’apps périmés et les `caffeinate` qui tournent
  depuis longtemps.
- **Mettre en pause plutôt que tuer.** Gelez une compilation ou une indexation lourde en un clic et reprenez-la plus tard sans
  perdre la progression.
- **Sûr par conception.** D’abord une simulation. Il vérifie l’identité de chaque processus avant chaque signal, tient un journal
  à partir duquel vous pouvez relancer, et ne touche jamais aux processus du système ou des autres utilisateurs.
- **Il parle à vos agents (MCP).** `mopsy mcp` permet à Claude Code, Codex ou Cursor de vérifier la marge de mémoire avant un
  travail lourd, de déclarer ce qu’ils exécutent et de demander des nettoyages. Tout ce qui dépasse ce que vous autorisez attend
  votre Approuver dans la barre des menus ; un agent ne peut jamais confirmer à votre place.
- **Un assistant avec votre propre modèle (facultatif).** Connectez n’importe quelle API au format OpenAI ou Anthropic (ou un
  Ollama / LM Studio local), puis demandez « pourquoi mon Mac est-il lent ? » dans le panneau ou avec `mopsy ask`. Il agit dans
  les mêmes limites que les agents et ne conserve rien de secret en clair.
- **Conçu pour être étendu.** Tout est un plugin derrière un même contrôle de sécurité.

## Démarrage rapide

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# Ou le script d’installation (vérifie le SHA-256 du téléchargement)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux : le même script installe la commande mopsy (x86_64 ou aarch64) dans ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Ou compilez depuis les sources (outils en ligne de commande Swift seulement, sans Xcode)
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # simulation : ce qui pourrait être nettoyé, et combien de mémoire cela occupe
mopsy sweep --yes    # le nettoyer, puis afficher un résumé d’une ligne
mopsy history        # ce qui a été nettoyé, et quand
```

L’app de la barre des menus démarre juste après l’installation. Les versions publiées ont une signature ad hoc et ne sont pas
notarisées. Si macOS bloque le premier lancement, ouvrez Réglages Système → Confidentialité et sécurité et cliquez sur
**Ouvrir quand même**.

**Avec un agent IA :** connectez Mopsy comme serveur MCP (`mopsy mcp config` affiche les commandes exactes), par exemple

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

Demandez-lui ensuite *« pourquoi mon Mac est-il lent ? »* ou dites-lui d’appeler `can_start` avant les grosses compilations.
Sans MCP, les agents peuvent quand même utiliser la CLI ; [llms.txt](llms.txt) leur indique de rester en lecture seule et de
vous demander avant de nettoyer quoi que ce soit.

**Sous Linux :** `mopsy tray` place Mopsy dans la zone de notification du système. L’icône affiche la mémoire utilisée en
pourcentage, colorée selon la pression (vert, ambre, rouge) ; survolez-la pour voir le swap et la pagination. Son menu fait le
travail quotidien directement : approuver ou refuser la demande d’un agent (ce qui peut perdre des données ouvre plutôt le
panneau), nettoyer les résidus, et mettre en pause ou reprendre une tâche en cours.

```bash
mopsy tray                  # l’icône ; relancez-la pour ouvrir le panneau complet
mopsy tray --install        # ajoute Mopsy au menu des applications (--autostart : lance l’icône à la connexion)
mopsy tray --stop           # l’arrête
```

Il faut un bureau avec une zone StatusNotifierItem : KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, et GNOME avec
l’extension "AppIndicator and KStatusNotifierItem Support" (activée d’office sous Ubuntu). À défaut, `mopsy tray` le signale,
garde les notifications actives et affiche l’icône dès qu’une zone apparaît.

**Vos serveurs, au même endroit :** ajoutez chaque machine une fois, puis voyez-les toutes côte à côte et agissez sur n’importe
laquelle (données de démonstration fictives) :

<img src="docs/images/web-servers.png" width="640" alt="Vue d’ensemble du panneau Mopsy : cet ordinateur et trois serveurs avec leur mémoire, leur pression, leurs résidus et les demandes en attente">

```bash
mopsy remote add gpu-box me@10.0.0.8   # un Host de ~/.ssh/config fonctionne aussi
mopsy remote install gpu-box           # si mopsy n’y est pas encore (demande d’abord)
mopsy remote                           # toutes les machines, une ligne chacune
mopsy panel                            # la même vue dans le navigateur ; on peut aussi y ajouter des serveurs
```

Mopsy utilise votre configuration et vos clés SSH et ne demande jamais de mot de passe. Sur le serveur, il exécute
`mopsy serve --stdio` dans la session SSH : rien n’écoute sur un port et il n’y a aucun jeton à copier. Le panneau lui-même ne
tourne que sur 127.0.0.1 avec un jeton renouvelé à chaque démarrage, si bien que les autres programmes et pages web ne peuvent
pas l’utiliser.

**Sous Windows (x64) :** téléchargez `mopsy-<version>-windows-x86_64.zip` depuis
[Releases](https://github.com/BradZhone/mopsy/releases/latest) (vérifiez-le avec le `.sha256` voisin), décompressez-le et
ajoutez le dossier `mopsy-<version>-windows-x86_64` à votre `PATH` (`mopsy.exe` a besoin des DLL placées à côté). Ensuite,
dans PowerShell ou Windows Terminal :

```powershell
mopsy tray           # Mopsy dans la zone de notification
mopsy tray --install # le lancer à l’ouverture de session (--uninstall l’annule ; --stop l’arrête)
mopsy panel          # le panneau dans le navigateur
mopsy sweep          # simulation, comme sur un Mac
mopsy mcp config     # connecter Claude Code, Codex ou Cursor
```

`mopsy tray` place dans la zone de notification une icône qui affiche la mémoire utilisée en pourcentage, colorée selon la
pression ; survolez-la pour voir le fichier d’échange et la pagination. Cliquez dessus pour ouvrir un volet comme ceux du volume
et du réseau de Windows : mémoire, fichier d’échange et CPU, ce qui ralentit le PC, demandes d’agents à approuver ou refuser,
résidus à terminer un par un ou tous à la fois, tâches en cours à mettre en pause ou reprendre, apps par mémoire, sessions IA et
modèles locaux, caches de développement, et vos serveurs. Tout ce qui peut être relancé ou perdre des données demande une
nouvelle confirmation sur place avant de s’exécuter. Un clic droit sur l’icône ouvre un menu avec les actions courantes, et
Mopsy affiche une notification quand un agent demande une approbation. Il est dessiné avec Direct2D, ne nécessite aucune
installation et libère les ressources de dessin du volet tant qu’il est fermé.

Les réglages se trouvent dans `%APPDATA%\Mopsy`, le journal dans `%LOCALAPPDATA%\Mopsy\Logs`. Les résidus sont rattachés à
l’agent qui les a lancés comme sur un Mac, sauf les processus exécutés en tant qu’administrateur, que Windows ne laisse pas
Mopsy lire ; les autres différences sont listées sous [Windows](docs/ARCHITECTURE.md#windows).

## Sécurité

| | |
| --- | --- |
| **D’abord une simulation** | `mopsy sweep` se contente de lister. Rien n’est terminé tant que vous n’ajoutez pas `--yes` ou ne cliquez pas sur Nettoyer dans le panneau. |
| **Pas de confusion de pid** | Chaque signal vise une identité `pid + heure de démarrage`, revérifiée juste avant l’envoi. Un pid recyclé n’est jamais touché. |
| **Des arbres entiers, sans fuite** | Les arbres de processus sont gelés, réanalysés, invités à quitter (SIGTERM), et seulement ensuite forcés. Les enfants créés pendant le délai de grâce sont aussi rattrapés. |
| **Utilisé veut dire intouchable** | Des connexions ouvertes, une activité CPU, des écritures récentes dans le journal ou un démarrage récent tiennent un processus à l’écart du nettoyage. |
| **Jamais touchés** | Sessions tmux et screen, services launchd, apps que vous avez ouvertes, vos motifs de protection, et les processus de root ou d’autres utilisateurs. |
| **L’automatisation est à activer** | Les règles sont réglées sur *demander* par défaut. Les règles *auto* commencent en mode fantôme, n’agissent que sur les résultats les plus sûrs et sont limitées en fréquence. |
| **Un seul contrôle pour tout** | Le panneau, la CLI et les agents IA passent tous par le même `ActionBroker`. Les agents ne peuvent pas confirmer à votre place. |
| **Journal** | Chaque action est consignée dans `~/Library/Logs/Mopsy/journal.jsonl` (lisible par le propriétaire seulement). Les résidus peuvent être relancés depuis l’historique. |

## Fonctionnalités en détail

**Nettoyer les résidus** (données de démonstration fictives) :

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep : une simulation qui liste quatre processus résiduels, puis les nettoie">

**Voir chaque ressource et agir dessus à travers le contrôle de sécurité :**

```bash
mopsy resources --json            # résidus, tâches en cours, apps, conteneurs, avec actions et niveaux de risque
mopsy act <resource-id> end --yes # les mêmes vérifications que le panneau
mopsy plugins                     # plugins installés et capacités qu’ils déclarent
mopsy docker                      # conteneurs : mémoire, CPU, inactivité, émulation x86
mopsy status                      # mémoire, swap, pagination et les plus gourmands
mopsy config                      # réglages en ligne de commande, par ex. mopsy config assistant.daily-tokens 2m
mopsy update                      # mettre à jour vers la dernière version (Homebrew : brew upgrade --cask mopsy)
mopsy                             # dans un terminal : un petit menu de ce qui précède
```

**Dans la barre des menus :**
- Mémoire, swap, CPU et pagination d’un coup d’œil, avec historique.
- « Qui utilise la mémoire », regroupé par app, avec *Quitter* et un *Forcer à quitter* confirmé séparément.
- Les tâches en cours qui ralentissent le Mac, avec *Pause*, *Reprendre* et *Terminer*.
- Les projets Compose de Docker / OrbStack, avec détection d’inactivité ; l’arrêt est toujours manuel.
- Les caches de développement sur disque (npm, pnpm, pip, Homebrew, Xcode, Gradle, `node_modules` oubliés…), nettoyés avec la
  commande propre à chaque outil ou placés dans la Corbeille. Pour nettoyer tout le disque, nous recommandons [Mole](https://github.com/tw93/Mole).
- Services de dev et VM : services Homebrew, simulateurs, émulateurs Android, démons Gradle, et machines dans Colima, Podman,
  Lima, minikube, k3d, UTM, Tart et Parallels.
- Des notifications quand la mémoire est sur le point de manquer ou qu’un processus ne cesse de grossir.

> En 10 langues : English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português et Русский. Mopsy suit la langue
> du système ; changez-la dans Réglages → Général, avec `mopsy config language fr`, ou pour une exécution avec `mopsy --lang fr`.

## Feuille de route

- **Windows** : Docker Desktop (il utilise un canal nommé) et le nettoyage des caches disque vers la Corbeille.
- **Versions signées et notarisées** dès qu’il y aura un compte Apple Developer, puis des mises à jour sur place.

Les idées et les votes sont les bienvenus dans [Discussions](https://github.com/BradZhone/mopsy/discussions).

## Contribuer

Les plugins sont la porte d’entrée la plus simple : un pack JSON ou un petit script dans n’importe quel langage suffit, sans
recompilation. [docs/PLUGINS.md](docs/PLUGINS.md) présente les trois types et [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
montre comment les éléments s’assemblent. Merci de lire [CONTRIBUTING.md](CONTRIBUTING.md) et le
[Code de conduite](CODE_OF_CONDUCT.md). Signalez les problèmes de sécurité en privé, comme décrit dans [SECURITY.md](SECURITY.md).

## Soutien

Si Mopsy a trouvé quelque chose que votre Mac cachait, une ⭐ aide d’autres personnes à le découvrir. Une capture d’écran de
votre résultat `mopsy sweep` aide encore plus.

## Licence

[MIT](LICENSE). Le nom et le logo identifient les versions officielles ; voir [TRADEMARK.md](TRADEMARK.md).
