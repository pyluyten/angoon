
# Angoon — Choix techniques

Angoon permet de lire, rechercher et modifier hors ligne des notes Markdown sur Android. Le cas d’usage de départ est celui d’une personne qui travaille sur plusieurs appareils avec un dépôt Git privé de 100 à 1 000 petites notes `.md`.

Deux objectifs guident les choix techniques. L’utilisateur doit pouvoir ouvrir ses notes dans une autre application et reprendre la main lorsqu’une synchronisation échoue.

## 1. Sauvegarder, faire un commit et synchroniser

Ces trois actions ont des effets distincts. L’interface indique ce qui reste à faire.

| Action | Déclenchement | Résultat |
| --- | --- | --- |
| Sauvegarder | Automatique dès la modification dans Angoon | Le fichier local contient le nouveau texte. |
| Faire un commit | Décision explicite de l’utilisateur | Git conserve une version dans l’historique local. |
| Synchroniser | Appui sur « Synchroniser » | Angoon récupère les changements distants, les intègre si possible et envoie les commits locaux. |

Angoon signale les fichiers à commiter et les commits à envoyer. Il ne crée aucun commit à la fermeture ou au passage en arrière-plan. L’utilisateur peut laisser des modifications locales en attente aussi longtemps qu’il le souhaite.

**Toute opération réseau exige une action explicite.** Aucun échange automatique au démarrage, au retour dans l’application ou au rétablissement du réseau. L’état distant affiché est celui du dernier échange réussi, avec sa date.

## 2. Fichiers et recherche

Le dépôt Git réside dans le stockage privé de l’application. Les fichiers Markdown du répertoire de travail font foi. Ce choix donne à libgit2 un accès direct aux fichiers sans demander la permission Android d’accéder à tout le stockage.

Angoon conserve le texte brut en mémoire pour la liste et la recherche plein texte. Le chemin relatif identifie chaque note, y compris lorsque deux dossiers contiennent un fichier du même nom. Le lecteur construit le rendu Markdown à l’ouverture.

Au lancement, au retour au premier plan et après une opération qui modifie les fichiers, Angoon actualise la liste et le contenu en mémoire. Un brouillon en cours d’édition doit être préservé si le fichier a changé entre-temps.

## 3. Accès externe en lecture seule

**Seul Angoon peut modifier les notes du dépôt local.** Les autres applications disposent de deux modes d’accès.

- **Consulter l’original** via le sélecteur de documents Android. Un `DocumentsProvider` en Kotlin permet de lire les notes même lorsque l’interface Flutter est fermée.
- **Partager une copie** sous forme de texte ou de fichier `.md`. L’application destinataire peut modifier sa copie. Ces changements ne sont pas répercutés dans Angoon.

Le fournisseur expose uniquement les dossiers et les notes autorisés du répertoire de travail. Il exclut `.git`, les clés, la configuration privée et tout chemin ou lien symbolique permettant de sortir du périmètre autorisé.

Le fournisseur annonce uniquement les opérations de lecture et refuse toute demande d’écriture, de création, de renommage, de déplacement ou de suppression, même si une application l’appelle directement.

## 4. Synchronisation manuelle

1. Terminer les sauvegardes locales et vérifier l’état du dépôt, y compris les fichiers non suivis et les conflits en cours. En cas d’échec de sauvegarde, s’arrêter.
2. S’il reste des modifications, afficher les fichiers concernés et proposer un commit explicite. Si l’utilisateur préfère attendre, conserver ses fichiers et interrompre la synchronisation.
3. Récupérer les références distantes avec `fetch`, puis comparer la branche locale à sa branche distante de suivi.
4. Appliquer le cas correspondant dans le tableau ci-dessous. Vérifier de nouveau l’état des fichiers avant toute opération qui les remplace.
5. Actualiser les notes et afficher le résultat. En cas d’échec, indiquer la dernière étape réussie et l’action à reprendre.

| État après le fetch | Action |
| --- | --- |
| Branches identiques | Terminer sans modifier les fichiers. |
| Branche locale en avance | Vérifier l’état local puis envoyer les commits avec `push`. |
| Branche locale en retard | Avancer la branche locale par avance rapide (*fast-forward*). |
| Historiques divergents | Présenter les différences et proposer une fusion. L’utilisateur valide le commit de fusion avant l’envoi. |
| Branche de suivi absente ou historique incompatible | Suspendre la synchronisation et demander à l’utilisateur de vérifier le dépôt et la branche. |

Pour chaque conflit, afficher le chemin et les deux versions. Proposer **Garder ma version**, **Garder la version distante** ou **Fusionner manuellement**. Attendre la résolution de tous les conflits et la validation du commit avant tout envoi.

## 5. Diagnostic et récupération

L’utilisateur doit pouvoir consulter l’état local hors ligne, voir les différences et identifier les commits encore à envoyer. Il peut aussi tester la connexion SSH, lancer un fetch seul ou réessayer un envoi refusé après avoir vérifié la cause.

Si un push échoue après un commit réussi, le message doit indiquer que le commit est conservé sur l’appareil. Une nouvelle tentative reprend depuis l’état réel du dépôt. Les diagnostics précisent l’étape, la branche et l’erreur technique, sans inclure de secret.

**Aucun push forcé, reset destructif ou effacement du dépôt en réponse automatique à une erreur.** Si un nouveau clonage est nécessaire, le réaliser dans un dossier distinct et préserver l’ancien dépôt.

Le stockage privé disparaît à la désinstallation. Prévoir un export de toutes les notes vers un emplacement choisi par l’utilisateur, utilisable même si Git est en panne. Cet export préserve les fichiers présents sur disque. Un commit uniquement local reste lui aussi vulnérable à la perte de l’appareil.

## 6. Répartition des responsabilités

| Composant | Responsabilité |
| --- | --- |
| Flutter et Dart | Interface, recherche, édition et orchestration de la synchronisation. |
| Interface Dart `GitEngine` | Opérations Git élémentaires utilisables séparément pour le diagnostic ou ensemble pour la synchronisation. |
| Rust via `flutter_rust_bridge` | Implémentation de `GitEngine` avec le crate `git2` et les bibliothèques embarquées libgit2, libssh2 et OpenSSL. |
| Kotlin et Android | Fournisseur de documents, partage système et protection des clés avec Android Keystore. |

Les opérations Git passent par une file séquentielle par dépôt et s’exécutent hors du thread d’interface. Angoon termine les sauvegardes en cours avant de modifier le répertoire de travail et suspend les écritures de son éditeur pendant cette mise à jour.

## 7. Authentification et confiance SSH

Angoon accepte une URL Git SSH et une branche de suivi, indépendamment des API des hébergeurs. L’authentification se fait exclusivement par clé.

- Générer une paire Ed25519 dédiée à l’appareil avec le crate Rust `ssh-key`. Afficher la clé publique pour que l’utilisateur puisse l’ajouter à son serveur.
- Chiffrer la clé privée avec une clé de chiffrement protégée par Android Keystore. Fournir la clé SSH déchiffrée à libgit2 en mémoire uniquement pendant son utilisation.
- À la première connexion, afficher l’empreinte de la clé du serveur pour vérification et confirmation. Mémoriser la clé approuvée pour l’hôte et le port. Refuser toute connexion si elle change, jusqu’à une nouvelle vérification explicite.

## 8. Vérifications prioritaires avant adoption

- Compiler les dépendances natives pour le Pixel ARM64 et l’émulateur x86_64. Vérifier leurs licences et la prise en charge d’Ed25519 de bout en bout.
- Cloner un dépôt de test privé par SSH, effectuer un commit et un push, puis vérifier le refus d’une clé d’hôte modifiée.
- Ouvrir une note depuis une autre application avec Flutter fermé. Vérifier que la lecture fonctionne, que les demandes de modification sont refusées et que modifier une copie partagée laisse l’original intact.
- Simuler une coupure réseau après un commit, un push refusé et un conflit sur la même note depuis deux appareils. Vérifier la reprise sans perte de modifications.
- Exporter les notes hors ligne et vérifier que les fichiers et leurs sous-dossiers sont lisibles indépendamment d’Angoon.


