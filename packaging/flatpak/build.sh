#!/usr/bin/env bash
# Run from the repository root through make flatpak or make flatpak-install.
set -euo pipefail
id=io.github.pyluyten.Angoon
mode=${FLATPAK_MODE:-source}
tools=(flatpak flatpak-builder appstreamcli)
case "$mode" in
  source)
    manifest=$id.yaml
    if [[ ! -f $manifest ]]; then
      echo "Missing $manifest. Run make flatpak-generate first." >&2
      exit 1
    fi
    ;;
  bundle)
    manifest=angoon-bundle.yaml
    tools+=(patchelf flutter)
    ;;
  *) echo "FLATPAK_MODE must be source or bundle" >&2; exit 1 ;;
esac
[[ $(uname -m) == x86_64 ]] || { echo "Expected x86_64 Linux" >&2; exit 1; }
for tool in "${tools[@]}"; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
mkdir -p build/flatpak
work=$(mktemp -d "$PWD/build/flatpak/tmp.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
app=$work/app
if [[ $mode == source ]]; then
  # Keep downloaded sources and SDK build stages between builds.
  builder_args=(--sandbox)
else
  builder_args=(--state-dir="$work/state")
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
fi
flatpak-builder --disable-rofiles-fuse "${builder_args[@]}" \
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
