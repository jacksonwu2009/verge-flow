#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
source "$(dirname "$0")/toolchain.sh"
export CC="$OHOS_NDK_HOME/llvm/bin/aarch64-unknown-linux-ohos-clang"
test -x "$CC" || { echo "Set OHOS_NDK_HOME to the HarmonyOS native SDK." >&2; exit 1; }
target=aarch64-unknown-linux-ohos
rust="$VF_ROOT/verge/target/$target/release/libflow_bridge.a"
core="$VF_BUILD/libflow.a"
lib="$VF_HARMONY/entry/libs/arm64-v8a"
mkdir -p "$lib"
if [[ "${1:-}" != "link" ]]; then
    if [[ "${1:-}" != "go" ]]; then
        (
            cd "$VF_ROOT/verge"
            export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_LINKER="$CC"
            sysroot="${OHOS_RUST_SYSROOT:-$VF_BUILD/rust-std-1.96.0-$target/rust-std-$target}"
            flags=("-C" "relocation-model=pic" "--remap-path-prefix=$PWD=/vf")
            if [[ -d "$sysroot/lib/rustlib/$target/lib" ]]; then
                flags=("--sysroot=$sysroot" "${flags[@]}")
            elif [[ -n "${OHOS_RUST_SYSROOT:-}" || ! -d "$(rustc --print sysroot)/lib/rustlib/$target/lib" ]]; then
                echo "Install $target for Rust or run bash scripts/prepare-rust.sh with Rust 1.96.0." >&2
                exit 1
            fi
            # rustc and Cargo use a unit separator to preserve spaces in paths.
            export CARGO_ENCODED_RUSTFLAGS="$(IFS=$'\x1f'; echo "${flags[*]}")"
            cargo build --offline -p flow-bridge --release --target "$target" --locked
        )
    fi
    (
        export GOROOT="${OHOS_GO_HOME:-$VF_BUILD/go-harmony}"
        export GOTOOLCHAIN=local GOENV=off
        if [[ ! -x "$GOROOT/bin/go" ]] || ! "$GOROOT/bin/go" tool dist list |grep '^openharmony/arm64$' >/dev/null; then
            echo 'Run scripts/prepare-go.sh or set OHOS_GO_HOME to a Go distribution supporting openharmony/arm64.' >&2
            exit 1
        fi
        export GOOS=openharmony GOARCH=arm64 CGO_ENABLED=1
        export PATH="$OHOS_NDK_HOME/llvm/bin:$PATH"
        export CC=aarch64-unknown-linux-ohos-clang AR=llvm-ar
        export CGO_CFLAGS="-O2 -g0 -fPIC -D_GNU_SOURCE -Wno-macro-redefined"
        cd "$VF_ROOT/native"
        "$GOROOT/bin/go" build -p "${GO_BUILD_JOBS:-6}" -mod=vendor -tags cmfa,with_gvisor,ohos,osusergo \
          -trimpath -buildvcs=false -buildmode=c-archive \
          -ldflags "-extar=llvm-ar -s -w -buildid= -X github.com/metacubex/mihomo/constant.Version=v1.19.35" \
          -o "$core" .
        test "$(wc -c <"$core")" -gt 5000000 || { echo "native archive incomplete" >&2; exit 1; }
    )
fi
cd "$VF_HARMONY"
"$CC" -std=c11 -D_GNU_SOURCE -Oz -fPIC -fvisibility=hidden -fstack-protector-strong -I"$VF_BUILD" \
    -ffunction-sections -fdata-sections -shared -Wl,--no-undefined,--gc-sections,--exclude-libs,ALL \
    -Wl,-z,relro,-z,now,-z,noexecstack,-z,max-page-size=16384,--build-id=sha1,-soname,libvergeflow.so \
    -Wl,--version-script=scripts/exports.map entry/src/main/cpp/bridge.c "$core" "$rust" \
    -lace_napi.z -ldl -lm -lpthread -o "$VF_BUILD/libvergeflow.so"
"$OHOS_NDK_HOME/llvm/bin/llvm-strip" --strip-all -o "$lib/libvergeflow.so" "$VF_BUILD/libvergeflow.so"
if "$OHOS_NDK_HOME/llvm/bin/llvm-readelf" -r "$lib/libvergeflow.so" | grep 'R_AARCH64_TLS_TPREL64' >/dev/null; then
    echo "Incompatible OHOS TLS model. Rebuild with a toolchain targeting openharmony." >&2
    exit 1
fi
