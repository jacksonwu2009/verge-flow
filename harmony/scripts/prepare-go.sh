#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Build the OHOS compiler from a private COPY, never modify the system Go tree.
set -euo pipefail
source "$(dirname "$0")/toolchain.sh"
original="$(go env GOROOT)"
dest="${OHOS_GO_HOME:-$VF_BUILD/go-harmony}"
patch="$VF_HARMONY/toolchain/go-ohos-1.27.3.patch"
test "$(head -1 "$original/VERSION")" = "go1.27.4" || {
    echo "Start with Go 1.27.4, or set OHOS_GO_HOME to an already prepared OHOS toolchain." >&2
    exit 1
}
if [[ -e "$dest" ]]; then
    echo "Use a new directory for OHOS_GO_HOME. Existing directory: $dest" >&2; exit 1
fi
echo "35eb154bfb544f121f1b7ee9af22c494fc1771986f96cd6b30177485da51f688  $patch" | shasum -a 256 -c -
mkdir -p "$dest"
dest="$(cd "$dest" && pwd)"
for item in src lib api misc doc test VERSION LICENSE PATENTS README.md go.env; do
    if [[ -e "$original/$item" ]]; then cp -R "$original/$item" "$dest/"; fi
done
cd "$dest"
export GIT_CEILING_DIRECTORIES="$(dirname "$dest")"
git apply --check "$patch"
git apply "$patch"
export GOROOT_BOOTSTRAP="$original" GOTOOLCHAIN=local GOENV=off GOPROXY=off
export GOMAXPROCS="${GOMAXPROCS:-4}"
if [[ "$(uname -s)" == Darwin ]]; then
    export CC=/usr/bin/clang CXX=/usr/bin/clang++
fi
unset GOROOT
cd src
./make.bash
"$dest/bin/go" tool dist list | grep openharmony
