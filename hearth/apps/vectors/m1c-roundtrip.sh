#!/usr/bin/env bash
# Reverse harness for attachments, the personal vault, chat backgrounds and push (milestone M1, package C):
#   1. the Rust core makes N of each with fresh randomness                      (cindrly-vec's vec-m1c)
#   2. the web client's e2ee.js and the server's http_ece open every one         (m1c-verify.mjs)
# Usage: ./m1c-roundtrip.sh [cases per format]    (default 200; needs `npm ci` here and in hearth/ first)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cases="${1:-200}"
cargo build --release -q --manifest-path "$here/../core/Cargo.toml" -p cindrly-vec --bin vec-m1c
work="$(mktemp -d)"
trap 'rm -f "$work"/*.json; rmdir "$work"' EXIT
"$here/../core/target/release/vec-m1c" "$here/out" "$work/rust.json" "$cases"
node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON "$here/m1c-verify.mjs" "$work/rust.json"
