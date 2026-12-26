# Angoon for Flatpak

## Build from published sources

The x86_64 build uses Flatpak, flatpak-builder, AppStream and GNOME 51.
Install Flatpak on the host. With the flathub remote configured, install the
runtime, SDK and Clang extension:

```sh
flatpak install --user flathub org.gnome.Platform//51 org.gnome.Sdk//51 org.freedesktop.Sdk.Extension.llvm23//26.08
```

On NixOS, check out flatpak-flutter 0.15.0 alongside the Angoon repository.
From the Angoon root, run:

```sh
make flatpak-generate # Resolve dependencies after pushing changes
make flatpak          # Write build/flatpak/angoon-<version>-linux-x64.flatpak
make flatpak-install  # Build and install or update for the current user
make flatpak-run      # Launch the installed version
```

The first command runs
`flatpak-flutter-env ../flatpak-flutter/flatpak-flutter.py --cargo-locks rust angoon-manifest.yaml`.
If you already generated the files, start at `make flatpak`. Outside Nix,
run the Python generator directly with the same arguments.

[angoon-manifest.yaml](../../angoon-manifest.yaml) selects the published
Angoon main branch and Flutter 3.50.1. Generation pins the commit and dependencies
in `io.github.pyluyten.Angoon.yaml` and `generated/`. Keep them together.
Local edits and unpushed commits are excluded. Regenerate after pushing
or changing the input manifest. Downloads and build stages are cached under
`.flatpak-builder/`. Compilation runs in the Flatpak sandbox without network.

## Package local changes

Use `make flatpak FLATPAK_MODE=bundle` or
`make flatpak-install FLATPAK_MODE=bundle` for unpublished work. This path
requires the host Flutter and Rust toolchains and patchelf. On Arch, install
the additional tools with
`sudo pacman -S --needed flatpak flatpak-builder appstream patchelf`.

The script runs `flutter build linux --release`, relocates a copy in
`build/flatpak/bundle/` and packages it using
[angoon-bundle.yaml](../../angoon-bundle.yaml). The original Flutter output
is unchanged.

## Installation

If the exact same Flatpak commit is already installed, `make flatpak-install`
reports success without reinstalling. Changed builds update in place even when
the version number stays the same. Restart Angoon to use the update.

To install an existing bundle, only the runtime is needed.

```sh
flatpak install --user --bundle ./angoon-0.1.0-linux-x64.flatpak
flatpak run --user io.github.pyluyten.Angoon
```

The desktop entry is **Angoon**. The Flatpak keeps its own notebooks and
preferences under `~/.var/app/io.github.pyluyten.Angoon/`. It does not import
the development profile. Clone a test notebook and authorize its new public
key before trying sync. Restart the app and sync again to check key storage.

The build checks shared libraries against the runtime before creating the bundle.
Test on the target systems before sharing a bundle, especially after updating
the host toolchain. Local bundles are unsigned and do not publish to Flathub.
To uninstall while retaining data, run
`flatpak uninstall --user io.github.pyluyten.Angoon`.
