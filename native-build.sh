#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME to your Android SDK}"
NDK="${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/27.1.12297006}"
case "$(uname -s)" in
  Darwin) host=darwin-x86_64 ;;
  Linux) host=linux-x86_64 ;;
  *) echo 'Use macOS or Linux with the Android NDK.' >&2 ; exit 1 ;;
esac
export GOOS=android GOARCH=arm64 CGO_ENABLED=1
export CC="$NDK/toolchains/llvm/prebuilt/$host/bin/aarch64-linux-android29-clang"
test -x "$CC" || { echo "NDK compiler not found: $CC" >&2; exit 1; }
mkdir -p app/src/main/jniLibs/arm64-v8a build/native
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$CC"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS="${CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS:--C relocation-model=pic}"
(
    if [ -z "${CARGO_ENCODED_RUSTFLAGS:-}" ]; then
        flags="${RUSTFLAGS:-$CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS}"
        encoded="${flags// /$'\x1f'}"
        if [[ "$flags" != *"--remap-path-prefix="* ]]; then
            export CARGO_ENCODED_RUSTFLAGS="${encoded:+$encoded$'\x1f'}--remap-path-prefix=$PWD/verge=/vf"
        fi
    fi
    cd verge
    cargo build --offline -p flow-bridge --release --target aarch64-linux-android --locked
)
# Rust's prebuilt standard library can contain optional LLVM bitcode. Give
# cgo only a native-code copy, leaving Cargo's outputs and cache untouched.
mkdir -p build/cgo/android-arm64
"$NDK/toolchains/llvm/prebuilt/$host/bin/llvm-objcopy" \
    --remove-section=.llvmbc --remove-section=.llvmcmd \
    verge/target/aarch64-linux-android/release/libflow_bridge.a \
    build/cgo/android-arm64/libflow_bridge.a
cd native
# Android 10 still needs the pre-standard RELR tags. Keep archive symbols local while retaining the JNI
# entry points so lld can discard unused code in the Rust archive.
# cgo links the Rust archive via an absolute path, which can change the Go
# action ID across checkouts. Keep an ELF build ID based on linked contents.
go build -p "${GO_BUILD_JOBS:-4}" -mod=vendor -trimpath -buildvcs=false -tags cmfa,with_gvisor \
    -buildmode=c-shared -ldflags '-buildid= -s -w -X github.com/metacubex/mihomo/constant.Version=v1.19.35 -extldflags=-Wl,-z,max-page-size=16384,--pack-dyn-relocs=android+relr,--use-android-relr-tags,--gc-sections,--icf=safe,--exclude-libs,ALL,--build-id=sha1,-O2' \
    -o ../build/native/libvergeflow.so .
cp ../build/native/libvergeflow.so ../app/src/main/jniLibs/arm64-v8a/
