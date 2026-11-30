# 🐹 Hamsteria : Lanppart3

**Mod speedrun et compétition LAN pour [Hamsteria Demo](https://store.steampowered.com/app/4440600/) (Steam, Godot 4.5.2)**, chargé par le [Godot Mod Loader](https://github.com/GodotModding/godot-mod-loader) 7.0.1.

Chrono en jeu, temps de passage aux 28 checkpoints, **départ synchronisé** entre tous les PC, classement en direct, contrôle de l'ordre des checkpoints et disqualification des glitchs. Le tout distribué en **un seul `.exe`** avec un lanceur tout doux plein de hamsters.

<p align="center">
  <img src="docs/images/launcher-menu.png" width="32%" alt="Menu du lanceur">
  <img src="docs/images/launcher-timer.png" width="32%" alt="Jeu avec Timer">
  <img src="docs/images/launcher-competition.png" width="32%" alt="Compétition officielle">
</p>

### ⬇️ [Télécharger Hamsteria Lanppart3.exe (dernière version)](https://github.com/xams0/hamsteria-lanppart3/releases/latest)

---

## Sommaire

- [Nouveautés v1.2](#nouveautés-v12--le-mod-nest-actif-que-via-le-lanceur)
- [Ce que fait le mod](#ce-que-fait-le-mod)
- [Comment ça marche](#comment-ça-marche)
- [Joueur : installer et lancer](#joueur--installer-et-lancer)
- [Admin : organiser une course](#admin--organiser-une-course)
- [Installation manuelle](#installation-manuelle-sans-le-lanceur)
- [Fonctionnement technique](#fonctionnement-technique)
- [Dépannage](#dépannage)
- [Développement](#développement)

---

## Nouveautés v1.2 : le mod n'est actif que via le lanceur

Jusqu'à la v1.0, une fois le mod installé, **chaque** lancement du jeu chargeait le Mod Loader, même
depuis Steam. Désormais :

- **lancé par `Hamsteria Lanppart3.exe`** → jeu moddé (chrono, mode course…) ;
- **lancé depuis Steam** (ou n'importe où ailleurs) → **Hamsteria Demo d'origine**, sans Mod Loader ni mod.

<p align="center"><img src="docs/images/activation-v1.2.svg" width="860" alt="Activation du mod uniquement via le lanceur"></p>

Le mod se charge grâce à un fichier `override.cfg` à côté de `HamsteriaDemo.exe`, que Godot lit **une seule
fois, au démarrage**. La v1.2 joue là-dessus :

1. L'installation dépose un modèle **`override.lanppart.cfg`**, ignoré par Godot sous ce nom.
2. Au clic sur **LANCER**, le lanceur le copie en `override.cfg` puis lance le jeu via Steam.
3. Dès son démarrage, le mod **supprime `override.cfg`** : le Mod Loader est déjà chargé pour cette partie,
   mais le prochain lancement depuis Steam sera le jeu original.
4. Filet de sécurité : si le jeu ne démarre pas ou plante avant le mod, le lanceur retire `override.cfg`
   à sa prochaine ouverture (jamais pendant que le jeu tourne).

Mise à jour depuis la v1.0 : lancer simplement le nouvel exe, il remplace l'ancien `override.cfg` permanent.

---

## Ce que fait le mod

- **Chrono** affiché en jeu, lancé au bouton Start, arrêté à l'arrivée (entrée dans l'OVNI final).
- **Temps de passage** à chaque checkpoint (28 dans la démo), affichés à l'écran et envoyés au serveur.
- **Départ synchronisé** entre plusieurs PC (LAN ou en ligne) : les joueurs sont gelés jusqu'à ce que
  l'admin lance le départ, compte à rebours de 5 s, puis tout le monde part au même instant.
- **Temps limite** optionnel (45 min par défaut) avec compte à rebours affiché.
- **Règles de course** vérifiées par le serveur : ordre des checkpoints, disqualification d'une arrivée
  sans les 28 CP, arrivée définitive (pas de deuxième tentative).
- **Page admin** web : lancement du départ, PAUSE / STOP, classement en direct, export CSV.
- **Lanceur graphique** : installation automatique du mod, IP du serveur + pseudo, test de connexion,
  lancement via Steam, désinstallation propre.

---

## Comment ça marche

<p align="center"><img src="docs/images/architecture.svg" width="860" alt="Architecture : serveur admin et PC des joueurs"></p>

- Les **joueurs** n'ont besoin que de **`Hamsteria Lanppart3.exe`** (≈ 440 Ko) : il contient le lanceur,
  les installeurs, le Godot Mod Loader, le mod et l'icône. Il peut être placé n'importe où (Téléchargements,
  Bureau, clé USB…).
- L'**admin** lance en plus le serveur (`server/`, Node.js sans dépendance) et suit la course dans son navigateur.
- Le serveur est **l'autorité** : chrono officiel, ordre des checkpoints, classement et disqualifications.
- Sans serveur, le mod fonctionne seul : **Jeu avec Timer** (chrono personnel).

Au lancement, l'exe extrait son contenu dans `%LOCALAPPDATA%\HamsteriaLanppart3\app\<version>\`
(une fois par version, les anciennes versions sont nettoyées) puis ouvre le lanceur.

---

## Joueur : installer et lancer

1. Hamsteria Demo doit être installé via Steam.
2. Télécharger et double-cliquer sur **`Hamsteria Lanppart3.exe`**.
3. **Installation** : si le mod n'est pas installé, le lanceur propose « Installer maintenant ? » dès
   l'ouverture (bouton vert **Installer le mod** dans le menu ; il s'installe aussi au lancement d'une partie).
   Une fois installé, le bouton devient **Désinstaller le mod**.
   **Emplacement du jeu** : trouvé automatiquement dans les bibliothèques Steam ; sinon le lanceur
   demande le dossier (celui qui contient `HamsteriaDemo.exe`).
4. Choisir un mode dans le menu principal :

| Mode | Ce qui se passe |
|---|---|
| **Jeu avec Timer** | Le jeu s'ouvre normalement et on choisit dans son menu : solo, coop locale, ou coop en ligne Steam (un joueur héberge et invite l'autre). Chrono à 00:00.000 qui démarre au lancement de la partie. Pas de serveur de course. |
| **Compétition officielle** | Saisir l'**adresse du serveur Lanppart** (`192.168.1.16` ou `192.168.1.16:24680`) et le **pseudo**, puis **LANCER**. |

Pour chaque mode, le lanceur installe ou met à jour le mod si besoin, l'active pour ce lancement, puis
lance le jeu via Steam (`steam://rungameid/4440600`) et se ferme. En Compétition, il teste d'abord le
serveur (10 essais, les pastilles de la capture ci-dessus) :
- serveur trouvé → **mode course** ;
- pas de réponse → **Jeu avec Timer** (chrono à 00:00.000, démarre au bouton Start).

> 💡 Pour jouer à Hamsteria **sans** le mod, il suffit de le lancer depuis Steam (v1.2).

**À la fin de la première installation**, le lanceur propose d'ajouter une icône
« Hamsteria Lanppart3 » sur le bureau. Elle pointe vers une copie de l'exe dans
`%LOCALAPPDATA%\HamsteriaLanppart3\` : elle marche même si l'exe téléchargé est supprimé, et la
copie est mise à jour quand on lance une version plus récente de l'exe.

L'IP et le pseudo sont mémorisés dans `hamsteria_lanppart.cfg`, créé dans le **dossier natif du jeu**
(à côté de `HamsteriaDemo.exe`).

En jeu : **F8** affiche / masque le chrono.

### Jeu avec Timer (sans serveur)
- Valable en solo comme en coop locale ou en ligne (chaque joueur qui a le mod a son chrono).
- Le chrono démarre au lancement de la partie et se met en pause avec le jeu.
- Il s'arrête (en doré) à l'entrée dans l'OVNI final.

### Mode course
- Après Start, le hamster est **gelé** : « En attente du départ… ».
- Au départ : compte à rebours **5-4-3-2-1 GO !**, puis tout le monde est libéré au même instant.
- Le chrono est commun et **ne s'arrête pas** si le joueur met pause.
- La téléportation aux checkpoints (menu pause) est **désactivée**.
- Temps limite : « Reste 44:59 » (rouge sous 5 min) ; à zéro → « TEMPS ÉCOULÉ », hamster gelé.
- **PAUSE** de l'admin : hamster gelé, chrono figé ; à la reprise, compte à rebours de 5 s puis
  le chrono repart d'où il s'était arrêté.
- **STOP** de l'admin : « COURSE ARRÊTÉE », hamster gelé, temps figés.
- Le chrono s'arrête à l'**entrée dans la zone de l'OVNI**, avant la cinématique de décollage :
  la cinématique et le générique ne comptent pas.
- **Arrivée définitive** : le joueur reste « Arrivé » même de retour au menu. S'il relance Start pendant la
  course, son hamster est gelé avec « Déjà arrivé : 12:34.567 » : pas de deuxième tentative. C'est vrai même
  si le jeu est relancé : le serveur lui renvoie son arrivée et ses temps de passage.
- **Ordre des checkpoints** (ordre officiel = celui du menu « Checkpoints » du jeu, 28 CP) : les temps
  de passage s'affichent « CP 4/28 Rolling Log ». Si un CP est franchi alors qu'un CP précédent ne l'a
  pas été, le serveur le signale sous les checkpoints :
  « ⚠ CP 2 franchi avant CP 1 Roll Up — Retourne les valider, sinon disqualification à l'arrivée ».
  Revenir valider le CP manquant est accepté : le message disparaît.
- **Disqualification** : une arrivée n'est valide que si les 28 CP ont été franchis (sinon le joueur a
  forcément glitché) : « DISQUALIFIÉ : N CP manquant(s) », chrono en rouge.
- **Relancer Start en pleine course** (sans être arrivé) ne remet pas le chrono à zéro : les checkpoints
  déjà passés restent acquis.
- En cas de coupure réseau, la course continue ; les temps sont renvoyés à la reconnexion.

### Désinstaller

Bouton **Désinstaller le mod** du menu principal : après confirmation, supprime **uniquement** ce
qu'ont créé le mod et le Mod Loader, puis ferme le lanceur :
- dossier du jeu : `override.cfg` (seulement s'il vient du Mod Loader), `override.lanppart.cfg`,
  `addons\mod_loader`, `addons\JSON_Schema_Validator`, les 3 fichiers de `godot\`,
  `mods\Maxime-SpeedrunTimer.zip`, `mod-hooks.zip`, `hamsteria_lanppart.cfg` ; les dossiers `addons`,
  `godot`, `mods` seulement s'ils sont vides ;
- `%APPDATA%\Godot\app_userdata\HamsteriaDemo` : `speedrun_race.cfg`, `mod_loader_cache.json`,
  `mod_user_profiles.json`, `mod_configs\`, `logs\modloader*.log`.
  **Conservés** : sauvegarde (`savegame.json`), options, logs du jeu, caches, fichiers Steam ;
- `%LOCALAPPDATA%\HamsteriaLanppart3\` et l'icône du bureau (seulement si elle pointe vers ce dossier).

Pour réinstaller : relancer `Hamsteria Lanppart3.exe`.

---

## Admin : organiser une course

<p align="center"><img src="docs/images/admin.png" width="860" alt="Page admin pendant une course"></p>
<p align="center"><sub>Course simulée : un arrivé, un joueur qui a sauté un CP (⚠), un disqualifié (DSQ) arrivé sans les 28 CP.</sub></p>

Prérequis : **[Node.js](https://nodejs.org/)** sur le PC admin.

1. Lancer **`server\start-server.bat`** (autoriser Node dans le pare-feu Windows au premier lancement).
2. La console affiche les adresses à donner aux joueurs (port **24680**).
3. Ouvrir **http://localhost:8080** (page admin).
4. Attendre que les joueurs soient au statut **Prêt**.
5. Régler le **temps limite** (minutes, `0` = aucun) puis **Lancer le départ**.
6. Pendant la course :
   - **PAUSE** : fige le chrono et gèle tous les hamsters. Le bouton devient **REPRENDRE** :
     compte à rebours synchronisé de 5 s, puis le chrono repart là où il s'était arrêté (la pause n'est pas comptée).
   - **STOP** : termine la course, fige les temps et sauvegarde le classement.
   - **Terminer la course quand tous les participants sont arrivés** (case cochée par défaut) :
     la course se termine seule dès que tous ceux qui ont pris le départ sont arrivés, même
     déconnectés. Un joueur qui a planté sans finir bloque donc la fin automatique : fais STOP.
     Les spectateurs restés au menu ne comptent pas.
   - **Temps limite atteint** : « TEMPS ÉCOULÉ » et hamster gelé pour ceux qui ne sont pas arrivés,
     chrono figé au temps limite, classement sauvegardé.
7. **Nouvelle course (reset timer)** : disponible une fois la course arrêtée (STOP ou temps écoulé).
   Remet le chrono à zéro et renvoie au menu principal les joueurs qui ont roulé, pour une nouvelle manche.

**Admin joueur** : un joueur qui joue sur le PC du serveur (même IP, reconnu par le serveur) voit
« Admin : F1 = fin » sous le chrono. **F1** le téléporte au dernier checkpoint
(`EndingFlipperCheckpoint`, le flipper qui propulse vers l'OVNI) pour tester l'arrivée.
Ce checkpoint compte comme passé : outil de test uniquement.

### Classement
1. Joueurs arrivés avec les 28 CP, par temps d'arrivée.
2. Puis les non arrivés, par nombre de checkpoints passés ; à égalité, le plus rapide au dernier checkpoint.
3. Enfin les **disqualifiés** (arrivés sans tous les CP), rang « DSQ », temps barré.

La page admin affiche aussi, par joueur : « ⚠ CP sauté(s) » tant qu'un CP précédent manque,
« Ordre non respecté, régularisé » s'il a revalidé ses CP ensuite, et les CP franchis dans le désordre (⚠)
dans le détail des passages. Le CSV contient une colonne « Remarques ».

Le détail des passages par joueur est dépliable ; **Exporter le classement (CSV)** télécharge le tableau.
Les résultats de chaque course sont aussi enregistrés dans `server\results.json` (créé automatiquement).

### Options du serveur
```
node server.js [--port 24680] [--admin-port 8080] [--admin-host 127.0.0.1] [--admin-key secret]
```
- Par défaut la page admin n'est accessible que depuis le PC du serveur.
- `--admin-host 0.0.0.0 --admin-key secret` : page admin accessible depuis le réseau via
  `http://IP:8080/?key=secret`.

### Jouer en ligne
Les joueurs doivent pouvoir joindre le port TCP **24680** du PC admin :
- le plus simple : un VPN de jeu type **Radmin VPN**, ZeroTier ou Tailscale (adresse en `26.x.x.x` pour Radmin) ;
- sinon : redirection du port 24680 (TCP) sur la box vers le PC admin.

---

## Installation manuelle (sans le lanceur)

```powershell
powershell -ExecutionPolicy Bypass -File .\installers\install.ps1 [-GameDir "D:\SteamLibrary\steamapps\common\Hamsteria Demo"] [-Server "192.168.1.16:24680"] [-PlayerName "Pseudo"] [-Activate]
```
- Sans `-GameDir` : utilise le dossier du jeu mémorisé (`game_dir` dans `speedrun_race.cfg`).
- `-Activate` : active le mod pour le **prochain** lancement du jeu seulement (ce que fait le lanceur).
  Sans lui, le jeu lancé depuis Steam reste l'original.
- `-Server none` : repasse en Jeu avec Timer (sans serveur).

Désinstallation : `powershell -ExecutionPolicy Bypass -File .\installers\uninstall.ps1 [-GameDir "..."]`

---

## Fichiers de configuration

| Fichier | Rôle |
|---|---|
| `override.lanppart.cfg` (dossier du jeu) | Modèle de `override.cfg`, inactif sous ce nom (v1.2). |
| `hamsteria_lanppart.cfg` (dossier du jeu) | Mémoire du lanceur : dernière IP serveur et pseudo. |
| `%APPDATA%\Godot\app_userdata\HamsteriaDemo\speedrun_race.cfg` | Config lue par le mod : `server` (vide = Jeu avec Timer), `name`, `id` (identifiant joueur, généré automatiquement), et `game_dir` (dossier du jeu, retenu par le lanceur). |
| `%APPDATA%\Godot\app_userdata\HamsteriaDemo\logs\modloader.log` | Log du Mod Loader et du mod. |

L'exe distribué ne contient aucune donnée personnelle : IP, pseudo et dossier du jeu restent sur chaque PC.

---

## Fonctionnement technique

### Installation du Mod Loader
L'installation officielle (`--setup-create-override-cfg`) copierait ~3,3 Go de fichiers `.godot`
dans le dossier du jeu. `installers\install.ps1` fait une installation légère, sans modifier le `.pck` :
- `override.lanppart.cfg` : modèle de `override.cfg`, qui ajoute les autoloads `ModLoaderStore` et
  `ModLoader`, et `use_hidden_project_data_directory=false` pour que le jeu lise `res://godot/` au lieu de
  `res://.godot/`. Copié en `override.cfg` par le lanceur juste avant chaque lancement, retiré par le mod
  dès son démarrage (voir [v1.2](#nouveautés-v12--le-mod-nest-actif-que-via-le-lanceur)) ;
- `godot\` : `global_script_class_cache.cfg`, `extension_list.cfg` et `uid_cache.bin`, extraits du `.pck`.
  Le cache de classes fusionne celles du jeu et celles du Mod Loader ;
- `addons\` : le Mod Loader (Godot lit les fichiers absents du `.pck` à côté de l'exe) ;
- `mods\Maxime-SpeedrunTimer.zip` : le mod (chemins en `/`, obligatoire pour le ZIPReader de Godot).

Sans `override.cfg`, ces fichiers sont inertes : le jeu utilise son propre `.godot` interne et n'enregistre
aucun autoload du Mod Loader.

**Piège Godot 4.4+ :** les entrées du cache de classes sans `is_abstract` / `is_tool` sont ignorées.
Le Mod Loader 7.0.1 (prévu pour Godot 4.1–4.3) ne les fournit pas : `installers\install.ps1` les ajoute
(`is_tool` détecté via `@tool` en tête de script).

### Points d'accroche dans le jeu
Les scripts du jeu sont compilés en bytecode (non modifiables) ; le mod s'y branche de l'extérieur :

| Élément | Utilisation |
|---|---|
| `root_scene.gd` (scène `Root`, signal `game_start_sig`, méthode `main_menu_reset`) | Début de partie ; retour au menu à la « Nouvelle course ». |
| `ufo_takeoff.gd` (Area3D, `body_entered` sur `CarBody`) | Arrivée. |
| `checkpoint.gd` (propriété `already_triggered`) | Temps de passage (surveillance à chaque frame). |
| `DemoLevel/Wheeler` (RigidBody3D `CarBody`, `wheel*`, `HamsterBody*`) | Gel du hamster via `freeze`, réappliqué à chaque frame physique. |
| `start_game.gd` (menu Start visible) | Détection du retour au menu principal. |
| Boutons reliés à `_on_check_point_menu_pressed` | Désactivés en mode course. |
| `count_down.gd` (`NumberSound`, `GoSound`) | Sons du compte à rebours. |

### Protocole client ↔ serveur
TCP, un objet JSON par ligne.

| Sens | Message |
|---|---|
| client → serveur | `hello {id, name, race, splits, finish_ms}`, `ping {c}`, `status {race, status}`, `split {race, cp, n, ms}`, `finish {race, ms}` |
| serveur → client | `pong {c, s}`, `state {race, phase, start_at, release_at, frozen_elapsed, end_reason, duration_ms}`, `restore {race, splits, finish_ms}`, `order {race, skipped, furthest}`, `verdict {race, dsq, missing}` |

- `phase` : `lobby` (attente) → `running` ⇄ `paused` → `finished`, avec `end_reason` =
  `time` (temps écoulé), `stop` (STOP admin) ou `all_finished` (tous arrivés).
- `restore` : envoyé après `hello` si le joueur a déjà des résultats dans la course en cours.
- Temps de course : figé (`frozen_elapsed`) en pause ou à la fin ; sinon `now − start_at` une fois
  `release_at` passé. À la reprise, le serveur décale `start_at` pour exclure la durée de la pause.
- API admin (POST) : `/api/start?minutes=45`, `/api/pause`, `/api/resume`, `/api/stop`, `/api/reset`,
  `/api/autoend?on=1|0`.
- **Synchro d'horloge** : ping/pong, on garde l'échantillon au plus petit aller-retour
  (offset = `s − (envoi + réception) / 2`). Le départ est une date sur l'horloge du serveur
  (`start_at` = ordre + 1,5 s de marge + 5 s de compte à rebours) : chaque PC libère son hamster
  à cet instant, indépendamment de son ping.
- Le lanceur teste le serveur en envoyant un `ping` et en attendant un `pong`.

---

## Dépannage

- **Windows SmartScreen / antivirus bloque `Hamsteria Lanppart3.exe`** (exe non signé, surtout s'il a été
  téléchargé) : « Informations complémentaires » → « Exécuter quand même ». En dernier recours, le lanceur
  peut être ouvert directement : `powershell -ExecutionPolicy Bypass -File launcher\launcher.ps1`.
- **Pas de chrono en jeu** : le jeu a-t-il bien été lancé **depuis le lanceur** (v1.2) ? Sinon, vérifier
  `modloader.log` (lignes `Maxime-SpeedrunTimer: Init` et
  `Branché sur la scène Root (28 checkpoints, …)`), puis « Désinstaller le mod » et relancer depuis l'exe.
- **Le mod est resté actif en lançant depuis Steam** (jeu planté avant le démarrage du mod) : ouvrir puis
  fermer le lanceur, il retire `override.cfg`.
- **Mauvais dossier du jeu mémorisé** : corriger ou supprimer la ligne `game_dir` de `%APPDATA%\Godot\app_userdata\HamsteriaDemo\speedrun_race.cfg`.
- **Le lanceur ne trouve pas le serveur** : serveur lancé ? pare-feu autorisé pour Node ?
  bonne IP (celle affichée par la console du serveur) ?
- **Après une mise à jour du jeu ou une vérification Steam** : relancer `Hamsteria Lanppart3.exe` (réinstalle au besoin).
- Erreur bénigne dans le log : `res://mods-unpacked/` introuvable (le Mod Loader cherche aussi des mods non zippés).

---

## Développement

```
├─ ico/hamster.ico                 Icône de l'exe et du lanceur
├─ installers/install.ps1          Installe le Mod Loader + le mod dans le dossier du jeu
├─ installers/uninstall.ps1        Désinstallation complète (bouton « Désinstaller le mod »)
├─ launcher/launcher.ps1           Lanceur (WinForms, thème hamsters)
├─ launcher/HamsteriaLanppart3.cs  Source de l'exe (extraction + ouverture du lanceur)
├─ launcher/build_exe.ps1          Construit l'exe en y embarquant tout le reste
├─ ModLoader/addons/               Godot Mod Loader 7.0.1 (sans GDRE) + JSON Schema Validator
├─ mods-unpacked/Maxime-SpeedrunTimer/
│  ├─ manifest.json
│  ├─ mod_main.gd                  Logique : chrono, checkpoints, gel du hamster, mode course
│  ├─ race_client.gd               Client TCP + synchro d'horloge avec le serveur
│  └─ hud.gd                       Affichage en jeu
├─ server/                         PC admin uniquement (non inclus dans l'exe)
│  ├─ start-server.bat
│  ├─ server.js                    Serveur Node.js, sans dépendance
│  └─ admin.html                   Page admin
└─ docs/images/                    Captures et schémas de ce README
```

**Construire l'exe** (Windows, .NET Framework 4 inclus dans Windows) :

```powershell
powershell -ExecutionPolicy Bypass -File launcher\build_exe.ps1
```

L'exe n'utilise que ce qu'il contient : le reconstruire après toute modification du mod, du lanceur, des
installeurs ou de l'icône. Il n'est pas versionné dans le dépôt : il est publié dans les
[Releases](https://github.com/xams0/hamsteria-lanppart3/releases).

---

## Crédits

- **Hamsteria** est un jeu de ses auteurs ; ce mod non officiel n'en contient aucun fichier.
- [Godot Mod Loader](https://github.com/GodotModding/godot-mod-loader) et JSON Schema Validator : licences
  dans `ModLoader/addons/`.
- Mod, lanceur et serveur : Maxime, pour la LAN party **Lanppart3** 🐹
