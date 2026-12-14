# Angoon

I have isseues with git-journal. Loved it, but sorry. 

(mostly) vibe coded rangoon for linux and now uses it daily 
https://gitlab.com/pyluyten/rangoon

so time to have something light for android.
welcome, angoon.

# git journal limits

- you cannot fix a conflict, you delete repo and create it again 
- cannot access files outside of git-journal because it uses obsolete system
- pretty sure i deleted notes outside of git-journal but it put it back for some reason





# notes

```sh
flutter pub get
flutter devices
flutter run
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

1. Appuyer sur **Cloner**, générer la clé et copier la clé publique.
2. Ajouter cette clé sur le serveur Git avec un accès en lecture au dépôt de test.
3. Renseigner une adresse comme `git@serveur:groupe/notes.git` ou
   `ssh://git@serveur:2222/groupe/notes.git`. Laisser la branche vide
   pour utiliser celle du serveur.
4. Appuyer sur **Cloner**. Comparer l’empreinte SHA-256 affichée avec celle
   obtenue indépendamment auprès de l’hébergeur avant de confirmer.

Le prototype accepte un seul dépôt. Après le clonage, les notes Markdown
locales remplacent les exemples à l’écran. Les ouvertures suivantes sont
hors ligne. La synchronisation, le changement de dépôt et l’export ne
sont pas encore disponibles. Une désinstallation supprime le dépôt local
et la clé de cet appareil. Conserver les originaux sur le serveur.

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
avec une clé dédiée et une commande limitée à la lecture du dépôt fictif.
Il ne nécessite ni compte chez un hébergeur, ni clé SSH personnelle.
