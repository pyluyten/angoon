#!/usr/bin/env bash
# The fixture binds only to loopback and only serves its own temporary repo.
set -euo pipefail
export TEST_SSHD="$(command -v sshd)"
export TEST_UPLOAD_PACK="$(command -v git-upload-pack)"
export TEST_RECEIVE_PACK="$(command -v git-receive-pack)"
cargo test --locked --manifest-path rust/Cargo.toml --test clone -- --include-ignored
