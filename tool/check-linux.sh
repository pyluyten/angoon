#!/usr/bin/env bash
set -eu
missing=0
for cmd in flutter git cargo rustc perl make clang++ cmake ninja pkg-config sshd ssh-keygen git-upload-pack secret-tool; do
  if ! command -v "$cmd" >/dev/null; then
    echo "Missing command: $cmd" >&2
    missing=1
  fi
done
if ! pkg-config --exists gtk+-3.0; then
  echo "Could not find GTK 3 using pkg-config." >&2
  missing=1
fi
if (( missing )); then
  echo "See the Linux instructions in the README." >&2
  exit 1
fi
flutter doctor -v
