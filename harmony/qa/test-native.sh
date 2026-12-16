#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
bash "$root/qa/build-host-bridge.sh"
cd "$root/verge"
cargo test --release --locked --offline -p flow-bridge
cd "$root/native"
go test -p 4 -count=1 -timeout 150s -trimpath -mod=vendor -tags cmfa,with_gvisor,harmonytest -run '^TestHarmony' -v .
go test -p 4 -count=1 -timeout 160s -trimpath -mod=vendor -tags cmfa,with_gvisor .
