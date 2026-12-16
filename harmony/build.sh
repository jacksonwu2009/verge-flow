#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
source "$(dirname "$0")/scripts/toolchain.sh"
cd "$VF_HARMONY"
case "${1:-release}" in release|debug) ;; *) echo 'usage: ./build.sh [debug|release]' >&2; exit 2;; esac
if [[ "${VF_SKIP_NATIVE:-0}" != 1 ]]; then bash scripts/native.sh; fi
test -s entry/libs/arm64-v8a/libvergeflow.so
python3 scripts/assets.py
ohpm install
hvigorw --mode module -p product=default -p module=entry@default -p buildMode="${1:-release}" assembleHap --no-daemon
ls -lh entry/build/default/outputs/default/*.hap
