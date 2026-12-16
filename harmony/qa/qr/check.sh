#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Run an independent detector against the actual ArkTS matrix encoder.
set -eu
: "${ZXING_CORE:?Point ZXING_CORE to the ZXing core 3.5.4 JAR}"
test -f "$ZXING_CORE"
src="$(cd "$(dirname "$0")" && pwd)"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
cp "$src/../../entry/src/main/ets/core/QRMatrix.ets" "$temp/QRMatrix.ts"
cp "$src/matrices.cjs" "$temp/"
node "$temp/matrices.cjs" > "$temp/matrices"
javac -d "$temp" -cp "$ZXING_CORE" "$src/QRSpec.java"
java -cp "$temp:$ZXING_CORE" QRSpec "$temp/matrices"
