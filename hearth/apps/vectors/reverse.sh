#!/usr/bin/env bash
# Reverse harness (plan section 4.3): for every vectors/reverse-<area>.mjs, Rust (cindrly-vec) makes N cases of that
# format with real randomness, and the real e2ee.js must open/verify all of them.
# Usage: ./reverse.sh [n] [area...]     (default 200 cases, every area; needs `npm ci` here first)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
n="${1:-200}"
shift || true
cargo build --release -q --manifest-path "$here/../core/Cargo.toml" -p cindrly-vec
vec="$here/../core/target/release/cindrly-vec"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
node="node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON"
if [ "$#" -gt 0 ]; then areas=("$@"); else
  areas=(); for f in "$here"/reverse-*.mjs; do a="${f##*/reverse-}"; areas+=("${a%.mjs}"); done
fi
failed=()
for area in "${areas[@]}"; do
  if ! "$vec" reverse "$area" "$n" "$work/$area.json"; then failed+=("$area (Rust)"); continue; fi
  $node "$here/reverse-$area.mjs" "$work/$area.json" || failed+=("$area")
done
if [ "${#failed[@]}" -gt 0 ]; then
  echo "::error title=Reverse harness::the real e2ee.js refused Rust-made output: ${failed[*]}"
  exit 1
fi
echo "reverse harness: ${#areas[@]} areas x $n cases, all opened by the real e2ee.js"
