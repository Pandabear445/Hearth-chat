#!/usr/bin/env bash
# Differential test of the key manager (milestone M2): the real secure.js runs N seeded random event sequences
# (default 500) and the targeted ones; the Rust key manager (cindrly-keys tests/diff.rs) replays every one and must
# decide the same at every event.
#   ./keys-diff.sh [n] [first-seed]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
n="${1:-500}"
from="${2:-1}"
tmp="$(mktemp -d)"
trap 'rm -rf -- "${tmp:?}"' EXIT
node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON "$here/keys-diff.mjs" --check --targeted
node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON "$here/keys-diff.mjs" --random "$n" --from "$from" --out "$tmp/random.json"
cd "$here/../core"
CINDRLY_KEYS_DIFF="$tmp/random.json" cargo test --locked --release -p cindrly-keys --test diff -- --nocapture
