#!/usr/bin/env bash
# macOS with Xcode only. Builds the Rust core as an iOS static library, then the Notification Service Extension
# executable with and without it, and prints the sizes (Markdown, for the CI job summary).
#   build.sh <output dir>
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
core="$here/../../core"
out="${1:?usage: build.sh <output dir>}"
mkdir -p "$out"

# In core/, rustup uses the pinned toolchain (rust-toolchain.toml).
(cd "$core" && rustup toolchain install && rustup target add aarch64-apple-ios)
(cd "$core" && IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo build --release --locked -p cindrly_ffi --target aarch64-apple-ios)
lib="$core/target/aarch64-apple-ios/release/libcindrly_ffi.a"

build() { # name, extra swiftc flags...
  local name="$1"; shift
  xcrun --sdk iphoneos swiftc -target arm64-apple-ios17.0 -O -application-extension -parse-as-library \
    -module-name NotificationService "$here/NotificationService.swift" "$@" \
    -framework UserNotifications -framework Security \
    -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -dead_strip -o "$out/$name"
  xcrun strip -x "$out/$name"
}
build nse-without-core
# The .a itself, not -lcindrly_ffi: the same folder has a .dylib too, which the linker would prefer.
build nse-with-core -D CINDRLY_RUST -import-objc-header "$core/crates/cindrly-ffi/include/cindrly_nse.h" "$lib"

size() { stat -f%z "$1"; }
kb() { echo "$(( ($1 + 1023) / 1024 )) KB"; }
without=$(size "$out/nse-without-core"); with=$(size "$out/nse-with-core"); lib_size=$(size "$lib")
echo "| What | Size |"
echo "|---|---|"
echo "| libcindrly_ffi.a (aarch64-apple-ios, release, whole archive) | $(kb "$lib_size") |"
echo "| Extension executable without the core (stripped) | $(kb "$without") |"
echo "| Extension executable with the core linked (stripped, dead code removed) | $(kb "$with") |"
echo "| Added by the core | $(kb $(( with - without ))) |"
