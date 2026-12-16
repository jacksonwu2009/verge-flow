#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Exercise only synthetic QR fixtures on a disposable Android 16 emulator."""
from pathlib import Path
import argparse
import os
import re
import time
from android import app, call, label, nodes, root, sh, snap, start, tap, wait

parser = argparse.ArgumentParser()
parser.add_argument('case', choices=['camera', 'album', 'invalid'])
parser.add_argument('fixtures_log', type=Path)
parser.add_argument('--images', type=Path)
args = parser.parse_args()
if not re.fullmatch(r'emulator-[0-9]+', os.getenv('ANDROID_SERIAL', '')) or sh('getprop ro.kernel.qemu').strip() != '1':
    raise SystemExit('Use a dedicated Android emulator only.')
if not args.fixtures_log.is_file():
    raise SystemExit('Provide the local qa/serve.sh log.')
if args.case != 'camera' and not args.images:
    parser.error('--images must point to the directory created by qr-fixture.swift')

def requests():
    return args.fixtures_log.read_text().count('get 18080 /sub-' + args.case)

def choose_latest():
    tap('相册')
    wait('Photo taken', timeout=35)
    tap('Photo taken', exact=False)

def review(expected):
    wait('确认添加订阅', timeout=35)
    text = [label(n) for n in nodes()]
    assert 'http://10.0.2.2:18080/••••••' in text
    assert not any('demo+' in s or '相机不可用' in s for s in text)
    tap('显示')
    assert expected in [label(n) for n in nodes()]
    tap('隐藏')

def prepare():
    root.mkdir(parents=True, exist_ok=True)
    sh('wm dismiss-keyguard')
    sh('am force-stop ' + app)
    if args.case != 'camera':
        photo = args.images / (args.case + '.png')
        target = '/sdcard/Pictures/vf-qa-' + str(time.time_ns()) + '.png'
        call('push', str(photo), target)
        sh('touch ' + target)
        sh('am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file://' + target)
    start()
    wait('配置', timeout=50, exact=True)
    tap('配置')
    tap('扫码添加')
    if args.case != 'camera':
        wait('相机不可用', timeout=25)
        choose_latest()

def test():
    before = requests()
    prepare()
    if args.case == 'invalid':
        wait('未识别到有效的订阅或 VLESS 节点二维码。', timeout=35)
        assert not any(label(n) == '确认添加' for n in nodes())
        assert requests() == before
        sh('input keyevent KEYCODE_BACK')
        return
    index = '42' if args.case == 'camera' else '43'
    expected = 'http://10.0.2.2:18080/sub-' + args.case + '?token=demo+q%2Fa%3D&check=' + index
    review(expected)
    tap('重新扫描')
    if args.case == 'album':
        wait('相机不可用', timeout=25)
        choose_latest()
    wait('确认添加订阅', timeout=35)
    assert requests() == before, 'Fetched before review'
    tap('确认添加')
    wait('分享订阅', timeout=35, exact=True)
    assert requests() == before + 1
    if args.case == 'album':
        time.sleep(3)
        snap('qr-profiles')
        tap('分享订阅')
        wait('用另一台设备扫码添加订阅', timeout=20)
        tap('保存图片')
        wait('图片已保存到相册。', timeout=20)
        path = sh('ls -1t "/sdcard/Pictures/Verge Flow"').splitlines()[0].strip()
        assert re.fullmatch(r'VergeFlow-[0-9]+\.png', path)
        call('pull', '/sdcard/Pictures/Verge Flow/' + path, str(root/'android-qr.png'))
        tap('分享二维码')
        wait('Sharing image', timeout=20)
        sh('input keyevent KEYCODE_BACK')
        assert requests() == before + 1

test()
print('PASS QR', args.case, flush=True)
