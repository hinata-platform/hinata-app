#!/usr/bin/env bash
# Mirrors the Flutter web engine's fallback fonts into the web build.
#
# Out of the box the engine fetches Roboto and the Noto fonts it needs for
# scripts and emoji the bundled fonts lack from fonts.gstatic.com, straight
# from the visitor's browser. web/flutter_bootstrap.js points the engine at
# /font-fallback/ instead; this script fills that folder at build time with
# exactly the files the engine of this SDK asks for, under the same paths.
#
# Usage: deploy/mirror-font-fallbacks.sh <flutter-sdk-root> <build/web dir>
set -euo pipefail

sdk="${1:?flutter SDK root}"
out="${2:?web build directory}/font-fallback"
engine="$sdk/bin/cache/flutter_web_sdk/lib/_engine/engine"
source_url="https://fonts.gstatic.com/s"

list="$(mktemp)"
trap 'rm -f "$list"' EXIT

# Every fallback font the engine knows, plus the Roboto default it loads at
# start-up. Paths look like 'notosanssc/v37/<id>.<n>.woff2'.
grep -ho "'[a-z0-9]*/v[0-9]*/[A-Za-z0-9_.-]*'" \
  "$engine/font_fallback_data.dart" \
  "$engine/skwasm/skwasm_impl/font_collection.dart" \
  "$engine/canvaskit/fonts.dart" | tr -d "'" | sort -u > "$list"
grep -ho "roboto/v[0-9]*/[A-Za-z0-9_.-]*\.woff2" \
  "$engine/skwasm/skwasm_impl/font_collection.dart" >> "$list"
sort -u -o "$list" "$list"

count="$(wc -l < "$list")"
if [ "$count" -lt 100 ] || ! grep -q '^roboto/' "$list"; then
  echo "mirror-font-fallbacks: unexpected font list ($count entries) in $engine" >&2
  exit 1
fi

mkdir -p "$out"
# shellcheck disable=SC2016
xargs -P 8 -I{} sh -c '
  mkdir -p "$(dirname "$2/$1")"
  curl -fsSL --retry 3 --proto =https -o "$2/$1" "$3/$1"
' _ {} "$out" "$source_url" < "$list"

got="$(find "$out" -type f | wc -l)"
if [ "$got" -ne "$count" ]; then
  echo "mirror-font-fallbacks: expected $count files, got $got" >&2
  exit 1
fi
echo "mirror-font-fallbacks: $got files, $(du -sh "$out" | cut -f1)"
