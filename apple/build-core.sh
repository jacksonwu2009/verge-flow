#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"/..
root="$PWD"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
export PATH="/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin:$HOME/.cargo/bin:$PATH"
if [ "$#" -eq 0 ]; then set -- iphonesimulator iphoneos; fi
for sdk in "$@"; do
  suffix=""
  target=aarch64-apple-ios
  case "$sdk" in
    iphonesimulator) suffix=-simulator; target=aarch64-apple-ios-sim ;;
    iphoneos) ;;
    *) echo "Usage: $0 [iphoneos | iphonesimulator]" >&2; exit 2;;
  esac
  out="$root/apple/Native/$sdk"
  mkdir -p "$out"
  (
    unset SDKROOT GOOS GOARCH CGO_CFLAGS CGO_LDFLAGS CC
    export CC=/usr/bin/clang
    if [[ "$sdk" == "iphoneos" ]]; then
      flags="${CARGO_TARGET_AARCH64_APPLE_IOS_RUSTFLAGS:-}"
    else
      flags="${CARGO_TARGET_AARCH64_APPLE_IOS_SIM_RUSTFLAGS:-}"
    fi
    # Cargo's encoded form preserves whitespace in the project path.
    if [ -z "${CARGO_ENCODED_RUSTFLAGS:-}" ]; then
      flags="${RUSTFLAGS:-$flags}"
      encoded="${flags// /$'\x1f'}"
      export CARGO_ENCODED_RUSTFLAGS="${encoded:+$encoded$'\x1f'}--remap-path-prefix=$root/verge=/vf"
    fi
    cd verge
    cargo build --offline --locked -p flow-bridge --target "$target" --release
    cp "target/$target/release/libflow_bridge.a" "$out/libflow_bridge.a"
  )
  (
    cd native
    export SDKROOT="$(xcrun --sdk "$sdk" --show-sdk-path)"
    export GOOS=ios GOARCH=arm64 CGO_ENABLED=1 CC=/usr/bin/clang
    export CGO_CFLAGS="-isysroot $SDKROOT -target arm64-apple-ios17.0$suffix"
    export CGO_LDFLAGS="$CGO_CFLAGS"
    go build -p "${GO_BUILD_JOBS:-4}" -mod=vendor -trimpath -buildvcs=false -tags cmfa,with_gvisor \
      -buildmode=c-archive -ldflags '-s -w -X github.com/metacubex/mihomo/constant.Version=v1.19.35' \
      -o "$out/libflow.a" .
  )
done
