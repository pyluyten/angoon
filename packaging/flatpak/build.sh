#!/usr/bin/env bash
# Run from the repository root through make flatpak or make flatpak-install.
set -euo pipefail
id=io.github.pyluyten.Angoon
manifest=$id.yaml
[[ $(uname -m) == x86_64 ]] || { echo "Expected x86_64 Linux" >&2; exit 1; }
for tool in flatpak flatpak-builder appstreamcli; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
mkdir -p build/flatpak
work=$(mktemp -d "$PWD/build/flatpak/tmp.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
app=$work/app
flatpak-builder --disable-rofiles-fuse --sandbox \
  --repo="$work/repo" "$app" "$manifest"

flatpak build --runtime "$app" sh -ec '
  desktop-file-validate /app/share/applications/*.desktop
  command -v secret-tool
  # ldd on the executable already checks its plugins with the engine loaded.
  # Check dynamically loaded libraries (including the Git bridge) separately.
  linked=$(ldd /app/bin/angoon)
  if echo "$linked" | grep "not found"; then exit 1; fi
  for elf in /app/libexec/angoon/lib/*.so; do
    if echo "$linked" | grep -Fq "=> $elf "; then continue; fi
    deps=$(ldd "$elf" 2>&1) || { echo "$elf: $deps"; exit 1; }
    if echo "$deps" | grep "not found"; then echo "Check $elf"; exit 1; fi
  done'
# A pinned source build may differ from the current working tree.
version=$(sed -n 's/^version: *\([^+ ]*\).*/\1/p' "$app/files/libexec/angoon/data/flutter_assets/pubspec.yaml")
name=angoon-$version-linux-x64.flatpak
[[ $version =~ ^[0-9]+[.][0-9]+[.][0-9]+([-][a-zA-Z0-9.-]+)?$ ]] || { echo "Invalid packaged version: $version" >&2; exit 1; }
flatpak build-bundle --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo \
  "$work/repo" "$work/$name" "$id" stable
mv "$work/$name" "build/flatpak/$name"
echo "Built build/flatpak/$name"
if [[ ${1:-} == flatpak-install ]]; then
  # Flatpak rejects an identical bundle even with --or-update.
  ref="app/$id/x86_64/stable"
  built=$(<"$work/repo/refs/heads/$ref")
  if installed=$(flatpak info --user --show-commit "$ref" 2>/dev/null) &&
     [[ -n $built && $installed == "$built" ]]; then
    echo "Angoon is already up to date ($version)."
    exit 0
  fi
  flatpak install --user --noninteractive --or-update --bundle "build/flatpak/$name"
fi
