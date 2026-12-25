#!/usr/bin/env bash
# Run from the repository root through make flatpak or make flatpak-install.
set -euo pipefail
id=io.github.pyluyten.Angoon
manifest=angoon-manifest.yaml
version=$(sed -n 's/^version: *\([^+ ]*\).*/\1/p' pubspec.yaml)
name=angoon-$version-linux-x64.flatpak
[[ -n $version && $(uname -m) == x86_64 ]] || { echo "Expected a version and x86_64 Linux" >&2; exit 1; }
for tool in flatpak flatpak-builder appstreamcli patchelf flutter; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
mkdir -p build/flatpak
work=$(mktemp -d "$PWD/build/flatpak/tmp.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
app=$work/app
bundle=$PWD/build/flatpak/bundle
flutter build linux --release
mkdir "$work/bundle"
cp -R build/linux/x64/release/bundle/{angoon,lib,data} "$work/bundle/"
rm -rf -- "$bundle"
mv "$work/bundle" "$bundle"

# Only relocate the staged copy. The lab still uses the host loader.
patchelf --set-interpreter /lib64/ld-linux-x86-64.so.2 "$bundle/angoon"
for elf in "$bundle/angoon" "$bundle"/lib/*.so; do
  [[ $elf == */libapp.so ]] && continue
  chmod u+w "$elf"
  while read -r dep; do
    if [[ $dep == /* ]]; then
      patchelf --replace-needed "$dep" "${dep##*/}" "$elf"
    fi
  done < <(patchelf --print-needed "$elf")
  path='$ORIGIN'
  if [[ $elf == "$bundle/angoon" ]]; then path='$ORIGIN/lib'; fi
  patchelf --set-rpath "$path" "$elf"
done
flatpak-builder --disable-rofiles-fuse --state-dir="$work/state" \
  --repo="$work/repo" "$app" "$manifest"

flatpak build --runtime "$app" sh -ec '
  desktop-file-validate /app/share/applications/*.desktop
  command -v secret-tool
  for elf in /app/bin/angoon /app/libexec/angoon/lib/*.so; do
    deps=$(ldd "$elf" 2>&1) || { echo "$elf: $deps"; exit 1; }
    if echo "$deps" | grep "not found"; then echo "Check $elf"; exit 1; fi
  done'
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
