#!/usr/bin/env bash
# Round trip between the web client's real e2ee.js and the Rust core, with fresh random keys every round:
#   1. e2ee.js makes keys, DMs (d2, d3), group keys (w1, w2) and a channel message (c2)   (roundtrip-gen.mjs)
#   2. Rust opens all of them, checks the bindings and signatures, and makes its own d3, w2 and c2  (cindrly-vec)
#   3. e2ee.js opens what Rust made                                                         (roundtrip-verify.mjs)
# Usage: ./roundtrip.sh [rounds]    (default 1; needs `npm ci` here first)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
rounds="${1:-1}"
cargo build --release -q --manifest-path "$here/../core/Cargo.toml" -p cindrly-vec
vec="$here/../core/target/release/cindrly-vec"
work="$(mktemp -d)"
trap 'rm -f "$work"/*.json "$work"/*.log; rmdir "$work"' EXIT
node="node --disable-warning=MODULE_TYPELESS_PACKAGE_JSON"
for i in $(seq 1 "$rounds"); do
  $node "$here/roundtrip-gen.mjs" "$work/js.json" > /dev/null
  "$vec" "$work/js.json" "$work/rust.json" > "$work/rust.log" || { cat "$work/rust.log"; echo "round $i FAILED (Rust)"; exit 1; }
  $node "$here/roundtrip-verify.mjs" "$work/js.json" "$work/rust.json" > "$work/js.log" || { cat "$work/js.log"; echo "round $i FAILED (e2ee.js)"; exit 1; }
  echo "round $i: $(grep SUMMARY "$work/rust.log") | $(grep SUMMARY "$work/js.log")"
done
