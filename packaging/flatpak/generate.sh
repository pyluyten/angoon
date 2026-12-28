#!/usr/bin/env bash
set -euo pipefail

# flatpak-flutter 0.15 clones Flutter but skips local dir sources. Give it
# the dependency files next to its checkout without touching the host Pub cache.
mkdir -p .flatpak-builder/build
inputs=$(mktemp -d .flatpak-builder/build/inputs.XXXXXXXX)
trap 'rm -rf -- "$inputs"' EXIT
cp pubspec.yaml pubspec.lock rust/Cargo.lock "$inputs/"
relative=../${inputs##*/}
"$@" --app-pubspec "$relative" --cargo-locks "$relative" angoon-manifest.yaml

# The sandbox sees the actual project at its root, not the temporary inputs.
manifest=io.github.pyluyten.Angoon.yaml
grep -Fq "setup-flutter.sh -C $relative" "$manifest"
sed -i "s|setup-flutter.sh -C $relative|setup-flutter.sh|" "$manifest"
