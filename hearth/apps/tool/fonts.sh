#!/usr/bin/env bash
# Makes the app's bundled fonts (M4 spec §4.3) from the same files the web client serves, losslessly: woff2 is a
# compressed container around the TrueType tables, and fontTools' woff2 decompress gives the tables back unchanged.
#
#   Figtree (text) and Bricolage Grotesque (display): hearth/public/fonts (variable fonts, latin and latin-ext subsets)
#   JetBrains Mono 400 (code, safety numbers): @fontsource/jetbrains-mono 5.2.8 from npm
#   Noto Emoji (monochrome, variable; goldens only, never shipped): google/fonts at the commit below (the npm
#   @fontsource/noto-emoji package only carries a handful of glyphs)
#
# Every input is checked against the sha256 below before it is used. Needs python3 with fontTools 4.55.3 and
# brotli 1.1.0 (pip install fonttools==4.55.3 brotli==1.1.0), npm and curl. Writes app/assets/fonts/ (+ licences) and
# app/test/support/fonts/. Usage: tool/fonts.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
apps="$(dirname "$here")"
web="$apps/../public/fonts"
out="$apps/app/assets/fonts"
testout="$apps/app/test/support/fonts"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT

check() { # file sha256
  local got
  got="$(sha256sum "$1" | cut -d' ' -f1)"
  if [ "$got" != "$2" ]; then echo "fonts.sh: $1 has sha256 $got, expected $2" >&2; exit 1; fi
}

convert() { # in.woff2 out.ttf
  python3 -I -c 'import sys
from fontTools.ttLib import woff2
woff2.decompress(sys.argv[1], sys.argv[2])' "$1" "$2"
}

web_font() { # name sha256 out
  check "$web/$1" "$2"
  convert "$web/$1" "$3"
}

mkdir -p "$out/licenses" "$testout"
web_font figtree-latin-wght-normal.woff2 4ba7d3d096695818fe0686be4f1e82c6b05134e18a22260336130335027462dd "$out/Figtree.ttf"
web_font figtree-latin-ext-wght-normal.woff2 bf7828e2c258cffcfa50a048ee388a36b95bc16b452e8d36fa797635dbe15965 "$out/FigtreeExt.ttf"
web_font figtree-latin-wght-italic.woff2 7242fa62d13d46172816b266f03c027999faa3755a52c2124bc2c440f6f4b983 "$out/Figtree-Italic.ttf"
web_font figtree-latin-ext-wght-italic.woff2 a0cc105b3241fe952fd58ba226633f8ba733b16fd5419affbda6c8cc5c627a0b "$out/FigtreeExt-Italic.ttf"
web_font bricolage-grotesque-latin-opsz-normal.woff2 a79fdb52d4a5c76552452f69202add96e287401fff03d3e8c0e38b4dcb5a99cd "$out/Bricolage.ttf"
web_font bricolage-grotesque-latin-ext-opsz-normal.woff2 776f6dcaf03636cd69a5802c94808cc8896c0a66c8e9ce0fe147231b6ee01957 "$out/BricolageExt.ttf"
cp "$web/licenses/figtree.txt" "$out/licenses/Figtree-OFL.txt"
cp "$web/licenses/bricolage-grotesque.txt" "$out/licenses/BricolageGrotesque-OFL.txt"

npm_font() { # package@version tarball-sha256 dir
  (cd "$work" && npm pack --silent "$1" > /dev/null)
  local tgz
  tgz="$(ls "$work"/*.tgz | head -1)"
  check "$tgz" "$2"
  mkdir -p "$work/$3"
  tar xzf "$tgz" -C "$work/$3"
  rm -f -- "$tgz"
}

npm_font @fontsource/jetbrains-mono@5.2.8 6626da48530eb76b183d06acef52b4609d8ea3a35a7ed5d4fd8ef656eaca0a3c jb
convert "$work/jb/package/files/jetbrains-mono-latin-400-normal.woff2" "$out/CindrlyMono.ttf"
convert "$work/jb/package/files/jetbrains-mono-latin-ext-400-normal.woff2" "$out/CindrlyMonoExt.ttf"
cp "$work/jb/package/LICENSE" "$out/licenses/JetBrainsMono-OFL.txt"

emoji_commit=99c71a05dd6b9e1224bd42d3ecef52ad91f72f65
curl -sSfL -o "$work/NotoEmoji.ttf" "https://raw.githubusercontent.com/google/fonts/$emoji_commit/ofl/notoemoji/NotoEmoji%5Bwght%5D.ttf"
check "$work/NotoEmoji.ttf" de6c18832938afc99caf132b39d6a30a19bac7f2e812e28db2535b4608d27551
cp "$work/NotoEmoji.ttf" "$testout/NotoEmoji-Regular.ttf"
curl -sSfL -o "$testout/NotoEmoji-OFL.txt" "https://raw.githubusercontent.com/google/fonts/$emoji_commit/ofl/notoemoji/OFL.txt"

(cd "$out" && sha256sum ./*.ttf) > "$out/SHA256SUMS"
(cd "$testout" && sha256sum ./*.ttf) > "$testout/SHA256SUMS"
echo "fonts.sh: wrote $(ls "$out"/*.ttf | wc -l) app fonts and the test emoji font"
