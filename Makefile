.DEFAULT_GOAL := help
LAB := ./tool/lab
RUST_PACKAGE ?= rust
ARCH_PACKAGES := base-devel git openssh $(RUST_PACKAGE) perl clang cmake ninja pkgconf gtk3 libsecret dbus gnome-keyring curl unzip zip xz glu

.PHONY: apk install-launcher help arch-deps doctor deps build run demo analyze test test-ssh test-keyring check

help:
	@echo "make flatpak-generate   Resolve source dependencies with flatpak-flutter (Nix)"
	@echo "make flatpak, flatpak-install, flatpak-run   Package, install or launch Angoon"
	@echo "make arch-deps   Install Arch packages with pacman (Flutter SDK separate)"
	@echo "make doctor      Check tools and Flutter"
	@echo "make build       Build Angoon for Linux in debug mode"
	@echo "make apk         Build the Android release APK for local testing (NixOS)"
	@echo "make install-launcher   Add Angoon to the Linux applications menu"
	@echo "make run         Open the lab"
	@echo "make demo        Try cloning over local SSH"
	@echo "make test        Test Flutter and the Rust bridge"
	@echo "make check       Run analysis, Flutter, SSH and keyring tests"

arch-deps:
	@test -f /etc/arch-release || { echo "This target requires Arch Linux."; exit 1; }
	sudo pacman -S --needed $(ARCH_PACKAGES)

doctor:
	$(LAB) bash tool/check-linux.sh

deps:
	$(LAB) flutter pub get

apk: deps
	$(LAB) flutter build apk --release --target-platform android-arm64,android-x64 --no-pub

build: deps
	$(LAB) flutter build linux --debug --no-pub

install-launcher: build
	@set -eu; set -- build/linux/*/debug/bundle/data/org.angoon.Laboratoire.desktop; \
	test "$$#" -eq 1 && test -f "$$1" || { echo "Missing or ambiguous Linux launcher"; exit 1; }; \
	install -Dm644 "$$1" "$${XDG_DATA_HOME:-$$HOME/.local/share}/applications/org.angoon.Laboratoire.desktop"

run:
	$(LAB)

demo:
	$(LAB) demo

analyze: deps
	$(LAB) flutter analyze --no-pub

test: deps
	$(LAB) cargo build --locked --lib --manifest-path rust/Cargo.toml --target-dir rust/target
	$(LAB) env ANGOON_TEST_NATIVE=1 flutter test --no-pub -j1 -r expanded

test-ssh:
	$(LAB) bash tool/test-ssh.sh

test-keyring: deps
	$(LAB) bash tool/test-keyring.sh

.NOTPARALLEL:
check: analyze test test-ssh test-keyring

.PHONY: flatpak flatpak-install flatpak-run flatpak-generate
flatpak-generate:
	$(LAB) flatpak-flutter-env ../flatpak-flutter/flatpak-flutter.py --cargo-locks rust angoon-manifest.yaml

flatpak flatpak-install:
	$(LAB) bash packaging/flatpak/build.sh $@

flatpak-run:
	flatpak run --user io.github.pyluyten.Angoon
