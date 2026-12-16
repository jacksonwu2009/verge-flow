#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Build a native-only Rust archive for the host-side Go tests.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo "Run the host bridge tests on an Apple silicon Mac." >&2
    exit 1
fi
(cd verge && cargo build --release --locked --offline -p flow-bridge)
out=build/cgo/macos
mkdir -p "$out"
work="$(mktemp -d "$out.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
# Prelink the native objects before handing them to cgo. Rust ships its
# standard library with embedded LLVM IR, which Go rejects in #cgo archives.
xcrun ld -r -arch arm64 -platform_version macos 11.0 "$(xcrun --sdk macosx --show-sdk-version)" \
    -all_load verge/target/release/libflow_bridge.a -o "$work/bridge.o"
xcrun ar rcs "$work/libflow_bridge.a" "$work/bridge.o"
mv "$work/libflow_bridge.a" "$out/libflow_bridge.a"
