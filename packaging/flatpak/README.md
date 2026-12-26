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

The build downloads the sources pinned in [the generated manifest](../../io.github.pyluyten.Angoon.yaml)
and compiles offline inside the SDK. It needs no local Flutter, Rust,
flatpak-flutter or parent development shell. Downloads and build stages are
cached under `.flatpak-builder/`.

**The manifest selects the application commit.** Switching branches changes
the packaging files you test. The app itself stays at the pinned revision
until you regenerate the manifest. Use `make run` to test local edits.

## Refresh dependencies (maintainers only)

The input [angoon-manifest.yaml](../../angoon-manifest.yaml) selects the
published Angoon main branch and Flutter 3.50.1. Push application changes
before refreshing. For a release, select the published tag in the Angoon
Git source instead of the branch and verify the resulting commit.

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
