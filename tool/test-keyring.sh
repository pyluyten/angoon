#!/usr/bin/env bash
# Run only in a private bus, with a temporary daemon, home and keyring.
set -euo pipefail
export FLUTTER_SUPPRESS_ANALYTICS=true
export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
dir=$(mktemp -d)
trap 'rm -rf -- "$dir"' EXIT
export HOME="$dir" XDG_RUNTIME_DIR="$dir/run" XDG_DATA_HOME="$dir/data"
export XDG_CACHE_HOME="$dir/cache" XDG_CONFIG_HOME="$dir/config"
unset GNOME_KEYRING_CONTROL GNOME_KEYRING_PID DBUS_SESSION_BUS_ADDRESS
mkdir -m 700 "$XDG_RUNTIME_DIR"
dbus-run-session -- bash -eu -c '
  printf %s angoon | gnome-keyring-daemon --foreground --unlock --components=secrets >"$HOME/keyring.log" &
  daemon=$!
  trap "kill $daemon 2>/dev/null || true" EXIT
  sleep 1
  kill -0 "$daemon"
  ANGOON_TEST_KEYRING=1 flutter test --no-pub -r expanded test/desktop_test.dart --plain-name "Trousseau Linux"
'
