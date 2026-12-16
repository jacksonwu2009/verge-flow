#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Exercise switches via the track, gesture and label on a disposable emulator."""
import json
import os
from pathlib import Path
import re
import time
from android import app, center, label, root, sh, snap, start, tap, tree, wait

strings = Path(__file__).resolve().parents[1]/'locales'/'strings'
def controls():
    items = [n for n in tree().iter('node') if n.get('package')==app and n.get('checkable')=='true']
    assert len(items)==3, [(c.get('class'),c.get('bounds')) for c in items]
    # Compose exposes a Role.Switch with merged children as a checkable View.
    assert all(c.get('clickable')=='true' and c.get('checked') in {'true','false'} for c in items)
    assert any('IPv6'==label(el) for el in items[0].iter('node'))
    return items

def state():
    return [c.get('checked')=='true' for c in controls()]

def verify(tag):
    words = json.loads((strings/(tag+'.json')).read_text())
    sh('cmd locale set-app-locales '+app+' --locales '+tag)
    sh('am force-stop '+app)
    start()
    wait(words['settings'],timeout=25,exact=True)
    tap(words['settings'])
    wait('IPv6',exact=True)
    ipv6,close,boot = controls()
    original = state()
    rtl = tag=='ar'
    scale = float(re.findall(r'\d+', sh('wm density'))[-1])/160
    def track(control):
        left,top,right,bottom = map(int,re.findall(r'\d+',control.get('bounds')))
        inset = round(42*scale)
        return (left+inset if rtl else right-inset,(top+bottom)//2)
    x,y = track(ipv6)
    cx,cy = track(close)
    print('tracks',tag,x,y,cx,cy,scale,original,flush=True)
    prefix='Switch-'+tag
    def capture(on):
        time.sleep(.35)
        snap(prefix+('-on' if on else '-off'))
    capture(original[0])
    sh(f'input tap {x} {y}')
    time.sleep(.4)
    assert state()==[not original[0],*original[1:]]
    capture(not original[0])
    dx = round(18*scale) * (1 if rtl != original[0] else -1)
    sh(f'input swipe {x-dx} {y} {x+dx} {y} 320')
    time.sleep(.45)
    assert state()==original
    tap(words['close_old'])
    assert state()==[original[0],not original[1],original[2]]
    sh(f'input tap {cx} {cy}')
    time.sleep(.4)
    assert state()==original
    sh(f'input tap {x} {y}; sleep .07; input tap {x} {y}')
    time.sleep(.6)
    assert state()==original
    # A cold start must reflect the same persisted state, not a temporary UI flag.
    sh('am force-stop '+app)
    start()
    wait(words['settings'],timeout=25,exact=True)
    tap(words['settings'])
    assert state()==original
    print('PASS switches',tag,'row, track, drag, reversal, restart',flush=True)
if __name__=='__main__':
    assert re.fullmatch(r'emulator-[0-9]+',os.environ['ANDROID_SERIAL'])
    assert sh('getprop ro.kernel.qemu').strip()=='1' and int(sh('getprop ro.build.version.sdk'))>=33
    assert 'foregroundId=' not in sh('dumpsys activity services '+app)
    root.mkdir(parents=True,exist_ok=True)
    language = re.search(r'\[(.*?)\]', sh('cmd locale get-app-locales '+app)).group(1).replace(' ','')
    try:
        for tag in ['zh-Hans','ar']:
            verify(tag)
    finally:
        sh('cmd locale set-app-locales '+app+(' --locales '+language if language else ''))
        sh('am force-stop '+app)
        start()
