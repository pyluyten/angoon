# Angoon for Flatpak

This local x86_64 package uses the Linux release build and the GNOME 51 runtime.
It requires Flatpak on the host. For building, use the normal Linux development
environment with `flatpak-builder` and `patchelf`. On Arch, run
`sudo pacman -S --needed flatpak flatpak-builder appstream patchelf`.
With Flathub configured, install the build prerequisites once.

```sh
flatpak install flathub org.gnome.Platform//51 org.gnome.Sdk//51
```

From the repository root, run these targets inside the development shell.
On NixOS you can also use `./tool/lab make flatpak-install` directly.

```sh
make flatpak          # Write build/flatpak/angoon-<version>-linux-x64.flatpak
make flatpak-install  # Build and install or update for the current user
make flatpak-run      # Launch the installed version
```

If the exact same Flatpak commit is already installed, `make flatpak-install`
reports success without reinstalling. Changed builds update in place even when
the version number stays the same. Restart Angoon to use the update.

Both build targets run `flutter build linux --release` on the host. The script
uses `patchelf` on a copy in `build/flatpak/bundle/`, leaving the Flutter
output intact. Then `flatpak-builder` reads [angoon-manifest.yaml](../../angoon-manifest.yaml)
to package the copy, desktop files, icon and licenses and set sandbox permissions.
The manifest needs this prepared directory and cannot build from a fresh checkout
on its own.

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
