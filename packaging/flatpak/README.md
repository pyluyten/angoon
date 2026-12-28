# Angoon for Flatpak

## Build from a clone (x86_64 Linux)

Install Flatpak, flatpak-builder, GNU Make, Bash, AppStream (appstreamcli),
Git, Git LFS, patch, unzip and xz. With the flathub remote configured, install
the runtime, SDK and Clang extension once:

```sh
flatpak install --user flathub org.gnome.Platform//51 org.gnome.Sdk//51 org.freedesktop.Sdk.Extension.llvm23//26.08
```

On NixOS with Flatpak enabled, a standalone shell is sufficient:

```sh
nix shell nixpkgs#gnumake nixpkgs#flatpak-builder nixpkgs#appstream nixpkgs#git nixpkgs#git-lfs nixpkgs#patch nixpkgs#unzip nixpkgs#xz
```

From the repository root:

```sh
make flatpak          # Write build/flatpak/angoon-<version>-linux-x64.flatpak
make flatpak-install  # Build and install or update for the current user
make flatpak-run      # Launch the installed version
```

The build uses the current working tree, including uncommitted changes.
Switch branches or check out a release tag before running `make flatpak`.
For a release, use a clean checkout.

Only the SDKs and dependencies are pinned in [the generated manifest](../../io.github.pyluyten.Angoon.yaml).
The build downloads them and compiles offline inside the SDK. It needs no local
Flutter, Rust, flatpak-flutter or parent development shell. Downloads and build
stages are cached under `.flatpak-builder/`.

## Refresh dependencies (maintainers only)

Refresh after changing [angoon-manifest.yaml](../../angoon-manifest.yaml),
the Flutter SDK version, `pubspec.lock` or `rust/Cargo.lock`. Ordinary edits to
Dart or Rust sources do not require regeneration or a push.

Run `make flatpak-generate` with flatpak-flutter 0.15.0 on PATH. The Angoon
Nix development shell provides that command. To select a different local
installation, use `make flatpak-generate FLATPAK_FLUTTER=/path/to/flatpak-flutter.py`.

Review and commit `io.github.pyluyten.Angoon.yaml` and `generated/` together.
Include any changes to the input manifest. Test with `make flatpak`.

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
