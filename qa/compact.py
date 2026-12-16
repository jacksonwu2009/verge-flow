#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Lossless ZIP recompression. For Android use BEFORE zipalign and signing.
Python 3.9+ and zopfli 0.2.3. Does not change file contents or storage methods.
"""
import argparse
import hashlib
import os
import struct
from pathlib import Path
import zlib
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED
import zopfli.zlib

def deflate(raw, cache, passes):
    key = hashlib.sha256(raw).hexdigest() + f'.{passes}.deflate'
    path = cache / key if cache else None
    if path and path.is_file():
        data = path.read_bytes()
        if zlib.decompress(data, -15) == raw:
            return data
    data = zopfli.zlib.compress(raw, numiterations=passes)[2:-4]
    if zlib.decompress(data, -15) != raw:
        raise ValueError('Invalid deflate stream')
    if path:
        temp = path.with_suffix('.tmp-' + str(os.getpid()))
        temp.write_bytes(data)
        temp.replace(path)
    return data

def compact(src, output, cache=None, passes=10):
    if src.resolve() == output.resolve():
        raise ValueError('Choose a separate output path')
    if cache:
        cache.mkdir(exist_ok=True, parents=True)
    with ZipFile(src) as archive, src.open('rb') as source:
        if len(set(archive.namelist())) != len(archive.infolist()) or len(archive.infolist()) >= 65535:
            raise ValueError('Duplicate names or ZIP64')
        if src.suffix == '.apk':
            source.seek(archive.start_dir - 16)
            if source.read(16) == b'APK Sig Block 42' or any(n.upper().endswith(('.RSA','.DSA','.EC')) for n in archive.namelist()):
                raise ValueError('Use an unsigned input APK')
        temp = output.with_suffix(output.suffix + '.partial')
        index = []
        with temp.open('wb') as f:
            for part in archive.infolist():
                if part.compress_type not in (ZIP_DEFLATED, ZIP_STORED) or part.flag_bits & 1:
                    raise ValueError('Unexpected ZIP entry type')
                name = part.filename.encode('utf8')
                method = part.compress_type
                source.seek(part.header_offset + 26)
                n, extra = struct.unpack('<HH', source.read(4))
                source.seek(n+extra, 1)
                data = source.read(part.compress_size)
                if method == ZIP_DEFLATED and part.file_size >= 8192:
                    raw = archive.read(part)
                    count = passes if len(raw) >= 500000 else 3
                    new = deflate(raw, cache, count)
                    if len(new) < len(data):
                        data = new
                    if len(raw) >= 500000:
                        print(part.filename, part.compress_size, '->', len(data), flush=True)
                year, month, day, hour, minute, second = part.date_time
                t = hour << 11 | minute << 5 | second // 2
                date = (year - 1980) << 9 | month << 5 | day
                pos = f.tell()
                fields = (20, 0x800 if not name.isascii() else 0, method, t, date,
                          part.CRC, len(data), part.file_size, len(name), 0)
                f.write(struct.pack('<I5H3I2H', 0x04034B50, *fields))
                f.write(name)
                f.write(data)
                index.append(struct.pack('<I6H3I5H2I', 0x02014B50,
                    (part.create_system << 8) | part.create_version,
                    *fields, 0, 0, part.internal_attr, part.external_attr, pos) + name)
            offset = f.tell()
            for line in index:
                f.write(line)
            f.write(struct.pack('<I4H2IH', 0x06054B50, 0, 0, len(index), len(index), f.tell()-offset, offset, 0))
        with ZipFile(temp) as check:
            if check.namelist() != archive.namelist():
                raise ValueError('Archive list changed')
            for entry in archive.infolist():
                if check.read(entry.filename) != archive.read(entry):
                    raise ValueError(entry.filename)
        temp.replace(output)
    print(src.stat().st_size, '->', output.stat().st_size, flush=True)

if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('input', type=Path)
    p.add_argument('output', type=Path)
    p.add_argument('--cache', type=Path)
    p.add_argument('--passes', type=int, default=10)
    ns = p.parse_args()
    compact(ns.input, ns.output, ns.cache, ns.passes)
