#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
umask 077
FLOW_TLS_DIR="$(mktemp -d)"
export FLOW_TLS_DIR
a=""
b=""
cleanup() {
  if [[ -n "$a" ]]; then kill "$a" 2>/dev/null || true; fi
  if [[ -n "$b" ]]; then kill "$b" 2>/dev/null || true; fi
  python3 -c 'from pathlib import Path;import os
d=Path(os.environ["FLOW_TLS_DIR"])
for name in ("localhost.crt","localhost.key"):
    p=d/name
    if p.is_file():p.unlink()
d.rmdir()'
}
trap cleanup EXIT
trap 'exit 0' INT TERM
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$FLOW_TLS_DIR/localhost.key" \
  -out "$FLOW_TLS_DIR/localhost.crt" -subj "/CN=localhost" -days 1 >/dev/null 2>&1
python3 -u fixtures.py & a="$!"
python3 -u network.py & b="$!"
echo "等待两条 READY。仅监听 127.0.0.1，不向外转发流量。按 Ctrl-C 退出。"
while kill -0 "$a" 2>/dev/null && kill -0 "$b" 2>/dev/null; do sleep 1; done
exit 1
