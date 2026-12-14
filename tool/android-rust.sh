#!/usr/bin/env bash
# Run from the Flutter project root in the Nix dev shell.
set -euo pipefail
export ANDROID_NDK_ROOT="${ANDROID_NDK_HOME:?Use nix develop ..}"
bin="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin"
export PATH="$bin:$PATH"
export CARGO_TARGET_DIR="$PWD/rust/target/android"
# Nix provides the standard library sources matching the host compiler.
export RUSTC_BOOTSTRAP=1 __CARGO_TESTS_ONLY_SRC_ROOT="${RUST_SRC_PATH:?}"
export CARGO_PROFILE_DEV_DEBUG=0
for abi in "${@:-arm64-v8a}"; do
  case "$abi" in
    arm64-v8a) target=aarch64-linux-android ;;
    x86_64) target=x86_64-linux-android ;;
    *) echo "Unsupported ABI: $abi" >&2; exit 1 ;;
  esac
  key=${target//-/_}
  export "CC_$key=$bin/${target}24-clang" "AR_$key=$bin/llvm-ar"
  export "CARGO_TARGET_${key^^}_LINKER=$bin/${target}24-clang"
  export "CARGO_TARGET_${key^^}_RUSTFLAGS=-C link-arg=-Wl,-z,max-page-size=16384"
  cargo build --manifest-path rust/Cargo.toml -j2 -Zbuild-std=std,panic_abort --target "$target"
  install -Dm755 "$CARGO_TARGET_DIR/$target/debug/libangoon_git.so" \
    "android/app/src/main/jniLibs/$abi/libangoon_git.so"
done
