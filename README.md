# Angoon

angoon is a markdown editor with git synchronization, mostly for android. I have isseues with git-journal. Loved it, but sorry. Welcome, angoon.

git journal does not offer to solve sync issues. angoon has a screen for this.
git journal does not expose file system. angoon exposes notes as read only. (ssh-key, .git, are obviously not exposed.)

angoon will keep growing to solve my needs. make a bug report if it does something wrong.


## Platforms

- Linux : The real use case is android, but i will try to grow the Linux build to replace rangoon which I use as of today https://gitlab.com/pyluyten/rangoon
- Windws : it may also help me on windows but I am not sure to invest much time in it!


## techs & testing contributing 

dart flutter git2 



### Arch Linux

Le dépôt Angoon suffit. Le lanceur utilise les outils du système sans Nix,
sans flake parent et sans SDK Android. Depuis la racine du dépôt, sur un
système Arch à jour, installer Make si nécessaire puis les dépendances.

```sh
sudo pacman -S --needed make
make arch-deps
```

La cible `arch-deps` appelle explicitement sudo et pacman. Si Rust est déjà
géré par rustup, utiliser `make arch-deps RUST_PACKAGE=rustup` et vérifier
qu’une chaîne stable est active avec `rustup show`.

Installer le [SDK Flutter stable](https://docs.flutter.dev/install/manual)
dans un dossier accessible en écriture et ajouter son dossier `bin` au PATH.
Le projet demande Dart 3.14 ou supérieur dans la série 3.x. La version testée
sur NixOS est Flutter 3.50.1. Pour un SDK extrait dans `~/develop/flutter`,
ajouter la première ligne au fichier de démarrage du shell.

```sh
export PATH="$HOME/develop/flutter/bin:$PATH"
make doctor
make build
make check
make demo
```

Vérifier la ligne Linux de [Flutter Doctor](https://docs.flutter.dev/platform-integration/linux/setup).
Les avertissements Android n’empêchent pas de développer pour Linux.
Le binaire debug x86-64 se trouve dans `build/linux/x64/debug/bundle/angoon`.
La commande facultative `make install-launcher` ajoute Angoon au menu des
applications Linux de l’utilisateur. Le lanceur pointe vers cette compilation
debug. Relancer la commande après un déplacement du projet.
Garder le dossier `bundle` complet si on déplace le binaire.

`make run` lance le profil persistant et `make demo` lance le serveur
temporaire. Les commandes `./tool/lab` et `./tool/lab demo` fonctionnent
aussi directement. Exécuter le laboratoire et les tests avec un compte
utilisateur ordinaire. Le service SSH du système peut rester désactivé.

`make check` regroupe l’analyse, les tests Flutter avec le pont Rust,
le test SSH local et le test du trousseau isolé. Pour les lancer séparément,
utiliser `make analyze`, `make test`, `make test-ssh` et `make test-keyring`.

### NixOS

Depuis `~/androidshell/angoon`, avec le flake et son verrou dans le dossier
parent, lancer l’une de ces commandes.

```sh
./tool/lab demo       # Essayer un vrai clone SSH sur la boucle locale
./tool/lab            # Utiliser le profil Linux persistant
./tool/lab bash       # Ouvrir le shell Nix du projet
```

Pour utiliser les mêmes cibles Make dans le shell Nix, lancer par exemple
`./tool/lab make check`. La variable `ANGOON_LAB_MODE` accepte `auto`
(par défaut), `native` ou `nix` pour forcer le choix du lanceur.

En mode Nix, le lanceur copie uniquement `../flake.nix` et `../flake.lock` dans un dossier
temporaire pour que Nix évite de parcourir les sorties de compilation.
Dans le shell, la commande équivalente pour le profil persistant est
`flutter run -d linux`. La première compilation construit aussi les bibliothèques
natives. Conserver la session ouverte pour profiter du rechargement à chaud.

### Premier essai sans compte

1. Lancer `./tool/lab demo`. Le terminal affiche une empreinte SHA-256.
2. Cliquer sur **Cloner**, puis sur **Générer une clé Ed25519**.
   Le serveur de test autorise la clé publique. L’adresse est préremplie.
3. Cliquer sur **Cloner**, comparer les deux empreintes et confirmer si
   elles correspondent. Le carnet de six notes contient une page d’accueil.
4. Modifier une note, ouvrir **Sync**, créer un commit puis appuyer sur **GO**.
5. Appuyer sur `q` dans le terminal. Le script arrête le serveur et supprime
   son dépôt, le profil et le clone temporaires. Relancer pour recommencer.

Le serveur écoute uniquement sur `127.0.0.1` et autorise la lecture et l’écriture du seul
dépôt fictif. La clé privée du client reste en mémoire. Éviter la commande
de détachement `d` pendant cette démonstration, car la fin de la commande
Flutter entraîne le nettoyage de la session.

### Utilisation sur le bureau

| Action | Raccourci |
| --- | --- |
| Rechercher dans les titres, le contenu et les chemins | Ctrl+F |
| Ouvrir un dossier de fichiers Markdown | Ctrl+O |
| Relire les fichiers du disque | F5 |
| Effacer le filtre ou revenir à la liste en fenêtre étroite | Échap |
| Recharger le code Dart dans le terminal Flutter | r |
| Redémarrer la partie Dart | R |
| Arrêter l’application | q |

Le bouton en forme de téléphone ouvre **Aperçu mobile**. Il utilise la liste
et le lecteur Flutter d’Android avec les notes du carnet courant. On peut
naviguer, chercher et basculer du thème clair au thème sombre sans perdre
le filtre du bureau. La fenêtre ne reproduit ni les services Android ni
les gestes système. Vérifier ces aspects sur le Pixel ou dans l’émulateur.

Le menu ☰ permet de changer de carnet ou de cloner un premier dépôt.
Dans **Paramètres**, on peut masquer les extraits. Le bouton de tri à droite
de la recherche classe les notes par titre ou par date de modification locale.
Un clonage peut modifier ces dates. Angoon conserve le tri et l’affichage
des extraits dans le profil de l’appareil.

La recherche inclut le titre, le chemin et le texte Markdown. Dans les titres
et les chemins, `idees` retrouve aussi « Idées ». Un appui long sur une note
active la sélection. Toucher les autres notes à ajouter ou à retirer, puis
la corbeille pour vérifier les chemins avant de confirmer. Retour ou Échap
quitte la sélection. La suppression des fichiers est locale et immédiate
après confirmation. Pour un dépôt, la publier avec **Créer un commit** puis
**GO** dans **Sync**.

Le bouton **+** crée un fichier Markdown à la racine du carnet actif.
Garder le nom horodaté ou le remplacer. La création réserve immédiatement
le fichier, même si on le laisse vide. Le crayon ouvre le texte Markdown
complet. Les changements sont enregistrés automatiquement sur cet appareil,
sans commit ni envoi. La coche termine l’édition. Le premier titre Markdown
de niveau 1 sert de titre dans la liste. Changer ce titre conserve le nom du fichier.
En mode `demo`, les modifications disparaissent à la fermeture du laboratoire.
Un dossier ouvert manuellement reste en lecture seule. La recherche descend
dans les sous-dossiers en ignorant les liens symboliques et les entrées
cachées. Choisir un dossier de notes dédié. Pour l’ouvrir directement,
utiliser `ANGOON_NOTES_DIR="$HOME/mes-notes" ./tool/lab`.
Les boutons du lecteur affichent le rendu ou la source et copient le Markdown.
F5 relit le disque sans contacter le serveur.

### Essai avec un hébergeur

Sur Android et Linux, ouvrir **☰ → Cloner un dépôt**, nommer le carnet puis choisir
**GitHub**, **GitLab** ou **SSH**. Générer la clé de cet appareil et copier
sa partie publique. Pour GitHub et GitLab, saisir `compte/dépôt` (sous-groupes
GitLab acceptés) ou coller le lien HTTPS ou SSH du projet. Angoon construit
l’adresse SSH. Les boutons ouvrent les pages de création et de configuration
dans le navigateur. La création du dépôt et l’ajout de la clé restent manuels.
Voir les instructions de [GitHub](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/managing-deploy-keys)
et de [GitLab](https://docs.gitlab.com/user/project/deploy_keys/).
Pour une instance auto-hébergée, utiliser **SSH** avec l’adresse complète.

### Gérer plusieurs dépôts

Dans **☰ → Ajouter un dépôt Git**, donner un nom local unique au carnet.
Chaque dépôt dispose de sa propre clé SSH et de ses empreintes de serveur.
Le menu permet de passer d’un carnet à l’autre hors ligne. **Sync** concerne
uniquement le dépôt affiché. Angoon mémorise le dernier dépôt sélectionné.
Le dépôt des versions précédentes reste à sa place sous le nom **Dépôt Git**.

Le menu **⋮** de chaque dépôt donne accès à **Assistant Git** pour copier
la clé publique et retrouver les réglages de déploiement. **Supprimer de cet
appareil** efface la copie locale et son historique après confirmation.
Le serveur et les autres carnets restent intacts. En cas de changements,
de commits en avance ou d’état incertain, il faut aussi recopier le nom.
La vérification est locale et se base sur le dernier état connu du serveur.
Envoyer les changements à conserver avant de supprimer la copie.
La clé et les empreintes restent disponibles pour un nouveau clonage sous
le même nom. Pour retirer l’accès côté serveur, révoquer la clé chez l’hébergeur.

Les démonstrations SSH temporaires restent limitées au serveur local.

Le profil Linux utilise `$XDG_DATA_HOME/angoon-lab` ou, par défaut,
`~/.local/share/angoon-lab`. Les nouveaux clones vivent dans
`repositories/<identifiant>/notes/`. Le clone historique reste dans `notes/`. La clé privée est enregistrée via
`secret-tool` dans le trousseau Secret Service de la session Linux.
Un trousseau déverrouillé est nécessaire pour le clonage persistant.
Pour isoler un autre essai, fournir un dossier absolu dédié avec
`ANGOON_LAB_HOME`. Les données Android restent indépendantes.

Les deux plateformes partagent le
moteur Rust, le lecteur Markdown et la recherche. Après une modification de Rust ou de GTK, quitter puis
relancer pour recompiler la partie native.

### Dépendances et tests Linux

Le flake parent fournit aussi GTK 3, libsysprof-capture, Clang, CMake, Ninja,
libsecret et pkg-config. Les tests graphiques hors écran peuvent utiliser
Xvfb. Pour tester le trousseau dans un bus D-Bus et un profil jetables,
`dbus-run-session` et `gnome-keyring-daemon` doivent être disponibles.

```sh
./tool/lab flutter build linux --debug
./tool/lab demo --test
./tool/lab env ANGOON_TEST_NATIVE=1 flutter test -j1
./tool/lab bash tool/test-ssh.sh
./tool/lab bash tool/test-keyring.sh
```

## Android

Choisir explicitement le téléphone ou l’émulateur lorsque Flutter présente
plusieurs cibles.

```sh
flutter devices
flutter run -d IDENTIFIANT_ANDROID
```

## Vérifications dans le shell Nix

```sh
flutter analyze
flutter test
flutter build apk --debug
```


## Premier clonage SSH

Depuis le dossier `angoon`, entrer dans le shell avec `nix develop ..`.
Le shell parent doit fournir Rust, Cargo, les sources de la bibliothèque
standard correspondant à rustc (`RUST_SRC_PATH`), le NDK 28.2
(`ANDROID_NDK_HOME`), Perl, Git, OpenSSH et les outils Flutter.
Le script de compilation cible Linux x86_64 comme machine de développement.

```sh
flutter pub get
flutter run
```

Gradle lance `tool/android-rust.sh` pour construire la bibliothèque native.
Le premier lancement compile aussi OpenSSL, libssh2 et libgit2.
Le script utilise la fonctionnalité expérimentale Cargo `-Zbuild-std`
avec les sources Rust fournies par Nix.

1. Ouvrir **☰ → Cloner un dépôt**, nommer le carnet et choisir **GitHub**, **GitLab** ou **SSH**.
2. Générer la clé et copier la clé publique. Indiquer le projet ou l’adresse
   SSH complète. Laisser la branche vide pour utiliser celle du serveur.
3. Ajouter la clé au dépôt depuis le navigateur. La lecture suffit pour
   cloner. Autoriser aussi l’écriture pour envoyer des commits.
4. Appuyer sur **Cloner**. Comparer l’empreinte SHA-256 affichée avec celle
   obtenue indépendamment auprès de l’hébergeur avant de confirmer.

Une désinstallation Android supprime les carnets locaux et leurs clés.
Envoyer les modifications à conserver au préalable.

### Consulter les carnets depuis Android

Dans une autre application, choisir **Ouvrir un fichier**, puis **☰ → Angoon**
dans le sélecteur système. Le premier niveau contient tous les carnets
présents sur le téléphone. Les dossiers conservent leur arborescence.
Seules les notes Markdown sont proposées. Le fournisseur refuse toute
écriture, même quand l’interface Flutter est fermée. Il exclut les éléments
cachés, les liens symboliques et les fichiers internes du profil.

Le sélecteur transmet l’accès choisi à l’application destinataire. Une
application peut conserver une autorisation de lecture et enregistrer sa
propre copie. Préférer un fichier à un dossier pour limiter cet accès.
Si Angoon n’apparaît pas, vérifier que l’application utilise le sélecteur
Android et accepte les fichiers Markdown (`text/markdown`), `text/*` ou
tous les fichiers. Les applications demandant uniquement `text/plain`
peuvent masquer les notes.

Pour envoyer un instantané, ouvrir une note dans Angoon et toucher
**Partager → Partager le texte** ou **Partager le fichier .md**. Le second
choix crée une copie temporaire dans le cache. Les modifications de cette
copie ne remontent jamais au carnet.

### Synchronisation manuelle

**Sync** ouvre le panneau du dépôt Git. Angoon examine les fichiers locaux,
puis vérifie la branche distante par SSH sans changer les notes. Une clé en
lecture suffit pour récupérer les changements. L’envoi nécessite un accès
en écriture. Si le serveur est indisponible, le commit local reste possible.

**Créer un commit** inclut toutes les notes Markdown ajoutées, modifiées ou supprimées
affichées dans la liste. Relire cette liste avant validation. L’identité de
cette première version est `Angoon <angoon@localhost>`.

**GO** vérifie de nouveau le serveur puis envoie les commits ou avance la
branche locale si elle est en retard. Aucun envoi forcé. Après un refus d’envoi,
le commit reste sur l’appareil.

### Résoudre une divergence

Avec un carnet propre, ouvrir **Sync → Résoudre**. Toucher une note pour
voir son chemin complet, les deux versions et leur ancêtre commun s’il existe.
Choisir explicitement pour chaque conflit la version locale, la version
distante ou un brouillon manuel. Si une version a été supprimée, choisir
**Conserver** ou **Supprimer**. Les conflits non pris en charge restent
visibles et bloquent la validation. La résolution vise les fichiers Markdown
ordinaires en UTF-8, avec un budget total de 8 Mio pour les versions affichées.

**Annuler** abandonne les choix sans modifier les notes ni l’index.
**Appliquer** demande confirmation, revérifie les deux commits et le carnet,
puis crée un commit de fusion local. Même sans conflit, la fusion demande
confirmation. Revenir aux notes pour les relire ou appuyer sur **GO** pour
envoyer le résultat.

Pour essayer sur Linux, lancer `./tool/lab conflicts`. Un dépôt temporaire
et un serveur SSH local simulent cinq conflits et un ajout sans conflit.
Quitter avec `q` dans le terminal. Pour le test automatisé, lancer depuis
la racine du projet après installation des dépendances Flutter.

```sh
./tool/lab cargo build --locked --lib --manifest-path rust/Cargo.toml
./tool/lab conflicts --test
```

### Développement du moteur

Pour modifier l’API Rust, installer dans le shell Nix `cargo-expand`,
`rustfmt` et `flutter_rust_bridge_codegen` à la version indiquée
dans `rust/Cargo.toml`, puis lancer `flutter_rust_bridge_codegen generate`.
Les fichiers générés sont versionnés avec le code source.

```sh
bash tool/test-ssh.sh
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm64,android-x64
```

Le test SSH lance un serveur OpenSSH temporaire sur la boucle locale,
avec une clé dédiée et une commande limitée au dépôt fictif.
Il ne nécessite ni compte chez un hébergeur, ni clé SSH personnelle.



















