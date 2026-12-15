#!/usr/bin/env bash
# Rust makes group-key wraps (w1, w2), key checks and c2 messages; the real e2ee.js opens and checks every one.
# Usage: ./group-reverse.sh [cases per format, default 200]    (needs `npm ci` here first)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cargo build --release -q --manifest-path "$here/../core/Cargo.toml" -p cindrly-vec --bin group-reverse
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
"$here/../core/target/release/group-reverse" "$here/out/group.json" "$work/rust.json" "${1:-200}"
node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON "$here/group-verify.mjs" "$here/out/group.json" "$work/rust.json"
