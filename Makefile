.DEFAULT_GOAL := help
LAB := ./tool/lab
RUST_PACKAGE ?= rust
ARCH_PACKAGES := base-devel git openssh $(RUST_PACKAGE) perl clang cmake ninja pkgconf gtk3 libsecret dbus gnome-keyring curl unzip zip xz glu

.PHONY: help arch-deps doctor deps build run demo analyze test test-ssh test-keyring check

help:
	@echo "make arch-deps   Installer les paquets Arch avec pacman (SDK Flutter séparé)"
	@echo "make doctor      Vérifier les outils et Flutter"
	@echo "make build       Compiler Angoon Linux en debug"
	@echo "make run         Ouvrir le laboratoire"
	@echo "make demo        Essayer le clone SSH local"
	@echo "make test        Tester Flutter et le pont Rust"
	@echo "make check       Analyse, tests Flutter, SSH et trousseau"

arch-deps:
	@test -f /etc/arch-release || { echo "Cette cible nécessite Arch Linux."; exit 1; }
	sudo pacman -S --needed $(ARCH_PACKAGES)

doctor:
	$(LAB) bash tool/check-linux.sh

deps:
	$(LAB) flutter pub get

build: deps
	$(LAB) flutter build linux --debug --no-pub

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
