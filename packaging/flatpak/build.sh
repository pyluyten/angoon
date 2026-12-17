#!/usr/bin/env bash
# Run from the repository root through make flatpak or make flatpak-install.
set -euo pipefail
id=io.github.pyluyten.Angoon
runtime=51
version=$(sed -n 's/^version: *\([^+ ]*\).*/\1/p' pubspec.yaml)
name=angoon-$version-linux-x64.flatpak
[[ -n $version && $(uname -m) == x86_64 ]] || { echo "Expected a version and x86_64 Linux" >&2; exit 1; }
for tool in flatpak patchelf flutter; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
mkdir -p build/flatpak
work=$(mktemp -d "$PWD/build/flatpak/tmp.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
app=$work/app
files=$app/files
bundle=$files/libexec/angoon
flatpak build-init "$app" "$id" org.gnome.Sdk org.gnome.Platform "$runtime"
flutter build linux --release
mkdir -p "$bundle" "$files/bin"
cp -R build/linux/x64/release/bundle/{angoon,lib,data} "$bundle/"
rm -f "$bundle/data/org.angoon.Laboratoire.desktop"
ln -s ../libexec/angoon/angoon "$files/bin/angoon"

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
install -Dm644 packaging/flatpak/angoon.desktop "$files/share/applications/$id.desktop"
install -Dm644 packaging/flatpak/angoon.metainfo.xml "$files/share/metainfo/$id.metainfo.xml"
install -Dm644 assets/branding/angoon.png "$files/share/icons/hicolor/512x512/apps/$id.png"
install -Dm644 -t "$files/share/licenses/$id" AUTHORS LICENSE

flatpak build --runtime "$app" sh -ec '
  desktop-file-validate /app/share/applications/*.desktop
  command -v secret-tool
  for elf in /app/bin/angoon /app/libexec/angoon/lib/*.so; do
    deps=$(ldd "$elf" 2>&1) || { echo "$elf: $deps"; exit 1; }
    if echo "$deps" | grep "not found"; then echo "Check $elf"; exit 1; fi
  done'
flatpak build-finish --command=angoon --share=network --share=ipc \
  --socket=wayland --socket=fallback-x11 --device=dri "$app"
flatpak build-export "$work/repo" "$app" stable
flatpak build-bundle --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo \
  "$work/repo" "$work/$name" "$id" stable
mv "$work/$name" "build/flatpak/$name"
echo "Built build/flatpak/$name"
if [[ ${1:-} == flatpak-install ]]; then
  flatpak install --user --noninteractive --or-update --bundle "build/flatpak/$name"
fi
