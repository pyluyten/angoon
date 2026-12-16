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
[[ $dir =~ ^/[a-zA-Z0-9_./-]+$ ]] || { echo "Unsupported demo path." >&2; exit 1; }
conflicts=0
if [[ ${1:-} == conflicts ]]; then conflicts=1; shift; fi
fixture="$dir/fixture"
(
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  git init -q --initial-branch=main --template= "$fixture"
  mkdir "$fixture/Notebook"
  cp assets/notes/*.md "$fixture/Notebook/"
  cat > "$fixture/welcome.md" <<'NOTE'
# Welcome to the lab

These notes come from a **real Git repository** cloned over SSH on this computer.

## Things to try

- [x] Verify the server fingerprint and clone the repository
- [ ] Search for *honey* with **Ctrl + F**
- [ ] View the Markdown source with the code button
- [ ] Open another folder in read-only mode with **Ctrl + O**

> Closing this session will stop the server and delete the clone.
NOTE
  if (( conflicts )); then
    for name in Shopping Travel Dream Garden; do
      printf '# %s\n\nShared version of %s.\n' "$name" "$name" >"$fixture/Notebook/$name.md"
    done
  fi
  git -C "$fixture" add .
  git -C "$fixture" -c user.name=Angoon -c user.email=lab@localhost commit -qm "Lab notebook"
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
    for side in local remote; do
      work="$fixture"
      if [[ $side == local ]]; then work="$local_repo"; fi
      for name in Shopping Travel Addition; do
        printf '# %s\n\nChange on the %s side.\n' "$name" "$side" >"$work/Notebook/$name.md"
      done
      if [[ $side == local ]]; then
        rm "$work/Notebook/Garden.md"
        echo 'One more idea' >>"$work/Notebook/Dream.md"
      else
        rm "$work/Notebook/Dream.md"
        echo 'Sow carrots' >>"$work/Notebook/Garden.md"
        echo '# Automatic merge' >"$work/agreement.md"
      fi
      git -C "$work" add .
      git -C "$work" commit -qm "Changes on the $side side"
    done
    git -C "$fixture" push -q "$dir/remote.git" main
    mkdir "$ANGOON_LAB_HOME/hosts"
    ssh-keygen -lf "$dir/host.pub" | cut -d' ' -f2 | tr -d '\n' >"$ANGOON_LAB_HOME/hosts/127.0.0.1:$port"
  )
  if [[ ${1:-} == --test ]]; then
    flutter test --no-pub -r expanded tool/conflicts_test.dart
    git -C "$dir/remote.git" show main:Notebook/Shopping.md | grep -Fx '# Merge'
    exit
  fi
  echo "Open Sync and select Resolve to review the five conflicts."
  flutter run -d linux "$@"
  exit
fi
if [[ ${1:-} == --test ]]; then
  export ANGOON_TEST_HOST="$(ssh-keygen -lf "$dir/host.pub" | cut -d' ' -f2)"
  flutter test --no-pub -r expanded tool/demo_test.dart
  remaining=$(git -C "$dir/remote.git" ls-tree --name-only main -- welcome.md)
  test -z "$remaining"
  git -C "$dir/remote.git" show main:writing.md | grep -Fx '# Writing'
  exit
fi
echo "In Angoon, select Clone, generate a key and compare this fingerprint before confirming."
ssh-keygen -lf "$dir/host.pub" | cut -d' ' -f2
flutter run -d linux "$@"
