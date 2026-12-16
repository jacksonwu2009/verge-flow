#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Optional, for rebuilding the native library when rustup is not used.
set -euo pipefail
source "$(dirname "$0")/toolchain.sh"
case "$(rustc --version)" in
  'rustc 1.96.0 '*) ;;
  *) echo "Install Rust 1.96.0 or supply your toolchain's OHOS target with rustup." >&2; exit 1;;
esac
cd "$VF_BUILD"
pkg=rust-std-1.96.0-aarch64-unknown-linux-ohos
if [[ ! -f "$pkg.tar.xz" ]]; then
  curl --proto '=https' --proto-redir '=https' --retry 2 -fsSL \
    "https://static.rust-lang.org/dist/2026-05-28/$pkg.tar.xz" -o "$pkg.partial"
  mv "$pkg.partial" "$pkg.tar.xz"
fi
echo "62e568aa246417459ee14ab53a9e1cdfa8072bbd4609b3cc9829c9c4932ca5b6  $pkg.tar.xz" | shasum -a 256 -c -
tar -xf "$pkg.tar.xz"
test -d "$pkg/rust-std-aarch64-unknown-linux-ohos/lib/rustlib/aarch64-unknown-linux-ohos/lib"
