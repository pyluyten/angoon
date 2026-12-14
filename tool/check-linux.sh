#!/usr/bin/env bash
set -eu
missing=0
for cmd in flutter git cargo rustc perl make clang++ cmake ninja pkg-config sshd ssh-keygen git-upload-pack secret-tool; do
  if ! command -v "$cmd" >/dev/null; then
    echo "Commande manquante : $cmd" >&2
    missing=1
  fi
done
if ! pkg-config --exists gtk+-3.0; then
  echo "GTK 3 introuvable via pkg-config." >&2
  missing=1
fi
if (( missing )); then
  echo "Voir les instructions Linux du README." >&2
  exit 1
fi
flutter doctor -v
