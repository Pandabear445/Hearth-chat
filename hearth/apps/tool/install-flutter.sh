#!/usr/bin/env bash
# Installs the pinned Flutter SDK from Google's release bucket (storage.googleapis.com/flutter_infra_release) and
# checks its sha256 before unpacking. Used by CI (.github/workflows/cindrly-native.yml); works locally too.
#   install-flutter.sh <linux|macos|windows> <install dir>
# On GitHub Actions it also puts flutter on the PATH of later steps.
# To move to a new Flutter: change FLUTTER_VERSION and the three sha256 values, all from
# https://storage.googleapis.com/flutter_infra_release/releases/releases_<os>.json (field "sha256").
set -euo pipefail

FLUTTER_VERSION=3.50.3
SHA_LINUX=2e33e549e2dc61593bad95296ca55da2bae072c2d84e9c010d80a982037364ce
SHA_MACOS_ARM64=2a6c9fef5472d4edf8ca56ac32ba9b09220146c10e07ca219cd4b7d65cb981ae
SHA_WINDOWS=83e0f5179acbef95a2f01db609753820296834fb7b4e15907a425726fb9963b3

os="${1:?usage: install-flutter.sh <linux|macos|windows> <install dir>}"
dest="${2:?usage: install-flutter.sh <linux|macos|windows> <install dir>}"
base=https://storage.googleapis.com/flutter_infra_release/releases/stable
case "$os" in
  linux) file="linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"; sha="$SHA_LINUX" ;;
  macos) file="macos/flutter_macos_arm64_${FLUTTER_VERSION}-stable.zip"; sha="$SHA_MACOS_ARM64" ;;
  windows) file="windows/flutter_windows_${FLUTTER_VERSION}-stable.zip"; sha="$SHA_WINDOWS" ;;
  *) echo "Unknown system: $os" >&2; exit 1 ;;
esac

mkdir -p "$dest"
archive="$dest/$(basename "$file")"
curl -fsSL --retry 3 -o "$archive" "$base/$file"
# Read from stdin: Git Bash on Windows puts a "\" before the hash when the path has backslashes.
got="$(sha256sum < "$archive" | cut -d' ' -f1)"
if [ "$got" != "$sha" ]; then
  echo "::error::Flutter download doesn't match its pinned sha256 (got $got)." >&2
  exit 1
fi
case "$archive" in
  *.tar.xz) tar -xJf "$archive" -C "$dest" ;;
  *) if command -v unzip > /dev/null; then unzip -q "$archive" -d "$dest"; else 7z x -bd -o"$dest" "$archive" > /dev/null; fi ;;
esac
rm -f "$archive"

bin="$dest/flutter/bin"
# Flutter's own git checks refuse a folder owned by another user (CI containers); this one is ours.
git config --global --add safe.directory "$dest/flutter"
"$bin/flutter" --disable-analytics > /dev/null
"$bin/flutter" --version
if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$bin" >> "$GITHUB_PATH"
fi
