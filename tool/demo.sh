#!/usr/bin/env bash
# Start a single isolated Git server and a disposable Angoon profile.
set -euo pipefail
umask 077
mkdir -p "$HOME/.cache"
dir=$(mktemp -d "$HOME/.cache/angoon-demo.XXXXXXXX")
server=
cleanup() {
  if [[ -n "$server" ]]; then
    kill "$server" 2>/dev/null || true
    wait "$server" 2>/dev/null || true
  fi
  rm -rf -- "$dir"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

# No user-supplied shell syntax in sshd's forced command.
[[ $dir =~ ^/[a-zA-Z0-9_./-]+$ ]] || { echo "Chemin de démonstration non pris en charge." >&2; exit 1; }
conflicts=0
if [[ ${1:-} == conflicts ]]; then conflicts=1; shift; fi
fixture="$dir/fixture"
(
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  git init -q --initial-branch=main --template= "$fixture"
  mkdir "$fixture/Carnet"
  cp assets/notes/*.md "$fixture/Carnet/"
  cat > "$fixture/accueil.md" <<'NOTE'
# Bienvenue au laboratoire

Ces notes proviennent d’un **vrai clone Git** via SSH sur cette machine.

## À essayer

- [x] Vérifier l’empreinte du serveur et cloner le dépôt
- [ ] Chercher *miel* avec **Ctrl + F**
- [ ] Afficher le Markdown avec le bouton de code
- [ ] Ouvrir un autre dossier en lecture seule avec **Ctrl + O**

> Le serveur et ce clone disparaîtront à la fermeture de la session.
NOTE
  if (( conflicts )); then
    for name in Courses Voyages Rêve Jardin; do
      printf '# %s\n\nVersion commune de %s.\n' "$name" "$name" >"$fixture/Carnet/$name.md"
    done
  fi
  git -C "$fixture" add .
  git -C "$fixture" -c user.name=Angoon -c user.email=lab@localhost commit -qm "Carnet du laboratoire"
  git clone -q --bare --no-local "$fixture" "$dir/remote.git"
)

export ANGOON_LAB_HOME="$dir/profile" ANGOON_SESSION_KEY=1
unset ANGOON_NOTES_DIR
mkdir "$ANGOON_LAB_HOME"
ssh-keygen -q -t ed25519 -N '' -f "$dir/host"
user=$(id -un)
port=$(shuf -i 20000-60000 -n 1)
# Never execute the client command. Both operations use our disposable repo.
cat > "$dir/serve" <<SCRIPT
case "\$SSH_ORIGINAL_COMMAND" in
  git-upload-pack*) exec "$(command -v git-upload-pack)" "$dir/remote.git" ;;
  git-receive-pack*) exec "$(command -v git-receive-pack)" "$dir/remote.git" ;;
  *) exit 1 ;;
esac
SCRIPT
cat > "$dir/sshd_config" <<CONFIG
ListenAddress 127.0.0.1
Port $port
HostKey $dir/host
PidFile $dir/pid
AuthorizedKeysFile $ANGOON_LAB_HOME/session.pub
AllowUsers $user
AuthenticationMethods publickey
PasswordAuthentication no
DisableForwarding yes
PermitTTY no
PermitUserRC no
ForceCommand /bin/sh $dir/serve
CONFIG
"$(command -v sshd)" -D -e -f "$dir/sshd_config" 2>"$dir/server.log" &
server=$!
sleep .3
kill -0 "$server" || { cat "$dir/server.log" >&2; exit 1; }
export ANGOON_DEMO_URL="ssh://$user@127.0.0.1:$port/fixture"
if (( conflicts )); then
  (
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
    export GIT_AUTHOR_NAME=Angoon GIT_COMMITTER_NAME=Angoon
    export GIT_AUTHOR_EMAIL=lab@localhost GIT_COMMITTER_EMAIL=lab@localhost
    local_repo="$ANGOON_LAB_HOME/notes"
    git clone -q --no-local "$dir/remote.git" "$local_repo"
    git -C "$local_repo" remote set-url origin "$ANGOON_DEMO_URL"
    for side in local distant; do
      work="$fixture"
      if [[ $side == local ]]; then work="$local_repo"; fi
      for name in Courses Voyages Ajout; do
        printf '# %s\n\nChangement sur le poste %s.\n' "$name" "$side" >"$work/Carnet/$name.md"
      done
      if [[ $side == local ]]; then
        rm "$work/Carnet/Jardin.md"
        echo 'Une idée de plus' >>"$work/Carnet/Rêve.md"
      else
        rm "$work/Carnet/Rêve.md"
        echo 'Semer les carottes' >>"$work/Carnet/Jardin.md"
        echo '# Accord automatique' >"$work/accord.md"
      fi
      git -C "$work" add .
      git -C "$work" commit -qm "Changements sur le poste $side"
    done
    git -C "$fixture" push -q "$dir/remote.git" main
    mkdir "$ANGOON_LAB_HOME/hosts"
    ssh-keygen -lf "$dir/host.pub" | cut -d' ' -f2 | tr -d '\n' >"$ANGOON_LAB_HOME/hosts/127.0.0.1:$port"
  )
  if [[ ${1:-} == --test ]]; then
    flutter test --no-pub -r expanded tool/conflicts_test.dart
    git -C "$dir/remote.git" show main:Carnet/Courses.md | grep -Fx '# Fusion'
    exit
  fi
  echo "Ouvre Sync puis Résoudre pour examiner les cinq conflits."
  flutter run -d linux "$@"
  exit
fi
if [[ ${1:-} == --test ]]; then
  export ANGOON_TEST_HOST="$(ssh-keygen -lf "$dir/host.pub" | cut -d' ' -f2)"
  flutter test --no-pub -r expanded tool/demo_test.dart
  remaining=$(git -C "$dir/remote.git" ls-tree --name-only main -- accueil.md)
  test -z "$remaining"
  git -C "$dir/remote.git" show main:essai.md | grep -Fx '# Essai'
  exit
fi
echo "Dans Angoon, clique sur Cloner, génère la clé puis compare cette empreinte avant de confirmer."
ssh-keygen -lf "$dir/host.pub" | cut -d' ' -f2
flutter run -d linux "$@"
