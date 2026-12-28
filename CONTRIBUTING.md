# techs

dart flutter git2 

## Linux


```sh
sudo pacman -S --needed make
make arch-deps
```

Install [SDK Flutter stable](https://docs.flutter.dev/install/manual)

```sh
export PATH="$HOME/develop/flutter/bin:$PATH"
make doctor
make build
make check
make demo
```

`make run` for the persistent profile.

Run `make flatpak` to package the working tree, including uncommitted edits.
See [Flatpak instructions](packaging/flatpak/README.md) for prerequisites,
installation and the maintainer-only manifest refresh.

## windows

To do.

### Local Windows installer

`Angoon-Setup-x.y.z.exe` is a snapshot of the build used to create it; it does
not download updates. Running an older installer again will reinstall that same
older version, even after `git pull`.

To package the current checkout, run `.\windows\build_installer.ps1` in
PowerShell. It rebuilds the Windows release and creates
`build\installer\Angoon-Setup-x.y.z.exe`, using the version in `pubspec.yaml`.
Close Angoon and run this newly generated installer to update the existing
installation. Bump the version in `pubspec.yaml` for a new distributed release.


# Hierarchy

See tool/README for more information

| Folder     |                                |
| ---------- | ------------------------------ |
| lib        | flutter iface, editor, storage |
| lib native | bridge dart->rust              |
| rust src   | git, ssh                       |
| android    | os specific                    |
| linux      | os specific                    |
| test       | flutter + rust                 |
| tool       | compile, demo, test            |


# android principles

- app private storage. libgit2 has full access without permission.
- angoon shares read only & only content, not `.git`, keys, ..


## App version and Android APK

Edit the unquoted `version: major.minor.patch+build` line in `pubspec.yaml`.
Android uses the part before `+` as the version name and the integer after it
as the version code. Increase the code for every distributed build.
Android, Windows and Linux show the full version in **About**.

Run `make apk` from the project root on NixOS. The APK includes ARM64 and
x86_64 and is written to `build/app/outputs/flutter-apk/app-release.apk`.
The release build currently uses the debug signing key for local testing.
Configure a dedicated release key before public distribution.


# Release process

1. Update the version above, run `make check` on Linux and commit the release changes.
2. Tag that commit with the public version (for example, `git tag -a v0.1.0 -m "Angoon 0.1.0"`). Push the tag with `git push origin v0.1.0`.
3. Create a release from the tag. The host generates source archives automatically. A source-only release can stop here after adding the changelog below.
4. For binary releases, build from the same tag on each platform. Attach only tested packages and their checksums.

## Optional release files

Replace `0.1.0` with the public version, without the build number.

| Release file | Build and contents |
| --- | --- |
| `angoon-0.1.0-android.apk` | Run `make apk` on NixOS and rename `build/app/outputs/flutter-apk/app-release.apk`. See the signing warning above. |
| `angoon-0.1.0-windows-x64.zip` | Run `flutter build windows --release` on Windows. Zip the entire `build/windows/x64/runner/Release/` directory, including `angoon.exe`, all DLLs and `data/`. |
| `angoon-0.1.0-linux-x64.flatpak` | Run `make flatpak` on x86_64 Linux. See [Flatpak instructions](packaging/flatpak/README.md) for prerequisites and testing. |
| `angoon-0.1.0-linux-x64.tar.gz` | Run `./tool/lab flutter build linux --release` on x86_64 Linux. Archive the entire `build/linux/x64/release/bundle/` directory, preserving executable permissions. |
| `SHA256SUMS` | Generate from the final, renamed packages as shown below. |

Windows builds require Visual Studio with C++ desktop tools, Rust for
`x86_64-pc-windows-msvc` and Perl. Include `LICENSE` and `AUTHORS` in both
desktop archives. Test each package outside the build tree with a disposable
notebook. Check **About**, edit a note, restart and verify Git sync.
For Linux, list the distributions actually tested.

On Linux, collect only the packages for this release in an empty directory.
Run these commands there before uploading the packages and `SHA256SUMS`.

```sh
sha256sum angoon-0.1.0-* > SHA256SUMS
sha256sum -c SHA256SUMS
```

## Changelog

