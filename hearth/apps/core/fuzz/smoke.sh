#!/usr/bin/env bash
# Runs every fuzz target for a while (default 60 s each; CI gives each 120 s, so 10 minutes in all for 5 targets).
# Needs a nightly compiler (pinned below, like everything else) and cargo-fuzz:
#   rustup toolchain install nightly-2026-12-14 --profile minimal && cargo install cargo-fuzz --version 0.13.2 --locked
# Usage: ./smoke.sh [seconds] [target...]
# A crash leaves its input in artifacts/<target>/ and fails; `cargo +nightly-2026-12-14 fuzz run <target> <file>` replays it.
set -euo pipefail
cd "$(dirname "$0")"
secs="${1:-60}"
tc="+${FUZZ_TOOLCHAIN:-nightly-2026-12-14}"
shift || true
if [ "$#" -gt 0 ]; then targets=("$@"); else mapfile -t targets < <(cargo "$tc" fuzz list); fi
for t in "${targets[@]}"; do
  echo "== $t ($secs s)"
  # -rss_limit_mb: the Argon2-free targets stay far below it; a leak or blow-up fails instead of swapping.
  log="$(mktemp)"
  status=0
  cargo "$tc" fuzz run --release "$t" -- -max_total_time="$secs" -rss_limit_mb=2048 -print_final_stats=1 > "$log" 2>&1 || status=$?
  grep -E '^(Done |stat::number_of_executed_units|SUMMARY|==[0-9]+==)' "$log" || true
  if [ "$status" -ne 0 ] || [ -n "$(ls -A "artifacts/$t" 2>/dev/null)" ]; then
    tail -40 "$log"
    echo "::error title=Fuzzing::$t failed (exit $status); a crashing input is in hearth/apps/core/fuzz/artifacts/$t"
    exit 1
  fi
  rm -f "$log"
done
echo "fuzz smoke: ${#targets[@]} targets x $secs s, no crash"
