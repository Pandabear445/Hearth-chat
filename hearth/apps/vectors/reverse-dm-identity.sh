#!/usr/bin/env bash
# Reverse harness for identity, signing, safety numbers, the recovery key and DMs: the Rust core makes <cases> fresh
# random cases of every format it writes (cindrly-vec dm-identity) and the real e2ee.js opens and checks every one
# (reverse-dm-identity.mjs). Usage: ./reverse-dm-identity.sh [cases]   (default 200; needs `npm ci` here first)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cases="${1:-200}"
cargo build --release -q --manifest-path "$here/../core/Cargo.toml" -p cindrly-vec
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
"$here/../core/target/release/cindrly-vec" dm-identity "$cases" "$work/rust.json"
node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON "$here/reverse-dm-identity.mjs" "$work/rust.json"
