#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Verify both offline databases by their original SHA-256 digests."""
import hashlib
import lzma
from pathlib import Path

root = Path(__file__).resolve().parents[1]
for line in (root / 'data.sha256').read_text().splitlines():
    expected, name = line.split()
    raw = lzma.decompress((root / 'resources' / (name + '.lzma')).read_bytes(), format=lzma.FORMAT_ALONE)
    if hashlib.sha256(raw).hexdigest() != expected:
        raise SystemExit(f'{name}: SHA-256 mismatch')
    print(f'{name} OK ({len(raw)} bytes)')
