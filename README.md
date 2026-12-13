# Angoon

Carnet Android en Flutter. Cette première version permet de rechercher et
de consulter les fichiers Markdown embarqués dans le dossier `assets/notes/`.
Le premier titre de niveau 1 sert de titre à la note quand il ouvre le fichier.
Le lecteur affiche le Markdown GitHub. Les liens HTTP et HTTPS s’ouvrent dans une application externe. Les images sont remplacées par leur texte alternatif.

Depuis ce dossier, avec un téléphone autorisé pour le débogage USB ou un émulateur actif, lancer les commandes suivantes.

```sh
nix develop ..
flutter pub get
flutter devices
flutter run
```

Si plusieurs cibles sont disponibles, utiliser `flutter run -d IDENTIFIANT`.
Après l’ajout d’un fichier `.md`, relancer l’application avec `flutter run` pour reconstruire les ressources.

## Vérifications dans le shell Nix

```sh
flutter analyze
flutter test
flutter build apk --debug
```

Les notes sont en lecture seule. La synchronisation Git et l’édition restent à développer.
