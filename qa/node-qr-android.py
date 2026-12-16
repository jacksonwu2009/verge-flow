#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""VLESS QR integration on a dedicated emulator. Synthetic IDs and test networks only."""
from pathlib import Path
import argparse
import os
import re
import shlex
import time

from android import app, call, center, label, nodes, root, sh, start

parser = argparse.ArgumentParser()
parser.add_argument('action', choices=['camera', 'album', 'mixed'])
parser.add_argument('--avd', required=True, help='Name of the disposable Android 16 AVD')
parser.add_argument('--images', type=Path, help='Directory containing the node.png fixture')
args = parser.parse_args()
if not re.fullmatch(r'emulator-[0-9]+', os.getenv('ANDROID_SERIAL', '')) or sh('getprop ro.kernel.qemu').strip() != '1':
    raise SystemExit('Use a dedicated Android emulator only.')
if call('emu', 'avd', 'name').splitlines()[0] != args.avd:
    raise SystemExit('Refusing to change a different device')
root.mkdir(parents=True, exist_ok=True)
source = Path(__file__).resolve().parents[1]
node = '测试中继 + / #1'
other = 'Relay • IPv6'


def wait(text, *, part=False, seconds=55):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            matches = [n for n in nodes() if (text in label(n) if part else text == label(n))]
        except AssertionError:
            continue
        if matches:
            return matches[0]
        time.sleep(0.5)
    # Do not dump a potentially sensitive screen or clipboard to logs.
    raise AssertionError('Expected fixture control did not appear: ' + text.split('://')[0])


def tap(text, part=False):
    x, y = center(wait(text, part=part))
    sh(f'input tap {x} {y}')
    time.sleep(0.6)


def back():
    sh('input keyevent KEYCODE_BACK')
    time.sleep(0.65)


def photos():
    files = sh('ls -1 "/sdcard/Pictures/Verge Flow" 2>/dev/null || true')
    return {f for f in files.splitlines() if re.fullmatch(r'VergeFlow-[0-9]+\.png', f)}


def save(name):
    before = photos()
    tap('保存图片')
    wait('图片已保存到相册。')
    new = photos() - before
    assert len(new) == 1
    dest = root / ('android-node-' + name + '.png')
    call('pull', '/sdcard/Pictures/Verge Flow/' + new.pop(), str(dest))
    assert dest.read_bytes().startswith(b'\x89PNG\r\n\x1a\n')


def scan():
    album = args.action == 'album'
    if album:
        if not args.images:
            parser.error('Specify --images for album mode')
        photo = args.images / 'node.png'
        dest = '/sdcard/Pictures/vf-node-' + str(time.time_ns()) + '.png'
        call('push', str(photo), dest)
        sh('touch ' + dest)
        sh('am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file://' + dest)
    tap('扫码添加')
    for attempt in range(2):
        if album:
            tap('相册')
            tap('Photo taken', part=True)
        wait('确认添加节点')
        texts = [label(n) for n in nodes()]
        assert 'vless://••••••@192.0.2.18:443' in texts and node in texts
        assert not any('00000000-' in text for text in texts)
        if attempt == 0:
            tap('显示')
            actual = label(wait('vless://00000000-', part=True))
            fixture = (source / 'qa/qr-fixture.swift').read_text()
            expected = re.search(r'let nodeFixture = "([^"]+)"', fixture).group(1)
            assert actual == expected, 'Unexpected fixture. Import cancelled.'
            tap('隐藏')
            tap('重新扫描')
    tap('确认添加')
    wait(node)
    wait('分享节点')
    tap('分享节点')
    wait('用另一台设备扫码添加此节点')
    wait('VLESS  ·  REALITY  ·  TCP')
    save(args.action)
    tap('复制链接')
    wait('链接已复制')
    back()
    wait('扫码添加')


def mixed():
    sample = (source / 'native/node_share_test.go').read_text().split('const nodeSample = `', 1)[1].split('`', 1)[0]
    sh('am start -W -a android.intent.action.SEND -t text/plain -n ' + app +
       '/.MainActivity --es android.intent.extra.TEXT ' + shlex.quote(sample))
    wait('查看或编辑内容', part=True)
    tap('导入配置')
    wait('3 个节点  ·  2 条规则')
    tap('分享节点')
    wait('选择要分享的节点')
    wait(node)
    assert not any(label(n) == 'Extra' for n in nodes())
    tap(other)
    wait('VLESS  ·  TLS  ·  TCP')
    save('v6')
    tap('返回')
    wait('选择要分享的节点')
    tap(node)
    wait('VLESS  ·  REALITY  ·  TCP')
    save('first')
    back()
    wait('选择要分享的节点')
    back()
    wait('扫码添加')


sh('wm dismiss-keyguard')
sh('am force-stop ' + app)
start()
tap('配置')
wait('扫码添加')
if args.action == 'mixed':
    mixed()
else:
    scan()
print('PASS VLESS QR', args.action, flush=True)
