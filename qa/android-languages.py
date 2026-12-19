#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Check tabs, direction and Activity continuity on a disposable Android 13+ emulator."""
from pathlib import Path
import json
import os
import re
import sys
import time
import unicodedata
from android import app, center, label, nodes, root, sh, snap, start

strings = Path(__file__).resolve().parents[1]/'locales'/'strings'

def load(tag):
    return json.loads((strings / (tag + '.json')).read_text('utf8'))

def norm(label):
    return unicodedata.normalize('NFC', label)

def select(tag):
    assert not tag or re.fullmatch('[a-zA-Z0-9,-]+',tag)
    sh('cmd locale set-app-locales '+app+(' --locales '+tag if tag else ''))

def activity_instance():
    # The ActivityRecord survives a relaunch, and an instance ID can recur
    # in a fresh process. Check both the PID and the local Activity.
    dump = sh('dumpsys activity '+app+'/.MainActivity')
    pid = re.search(r'\bpid=(\d+)', dump)
    instance = re.search(r'Local Activity ([0-9a-fA-F]+) State:', dump)
    assert pid and instance, 'Could not identify the running MainActivity'
    return pid.group(1), instance.group(1)

def verify(tag):
    text = load(tag)
    tabs = [norm(text[k]) for k in ('home','proxies','profiles','settings')]
    before = activity_instance()
    select(tag)
    time.sleep(.5)
    for _ in range(6):
        items = nodes()
        pos = {norm(label(n)):center(n)[0] for n in items}
        if all(name in pos for name in tabs):
            break
        time.sleep(.4)
    else:
        snap('failed-lang-'+tag)
        current = sh('cmd locale get-app-locales '+app).strip()
        missing = [name for name in tabs if name not in pos]
        raise AssertionError(f'Missing navigation labels {missing}, current locale {current}')
    direction = tag in ('ar','fa','he','ur')
    coords = [pos[t] for t in tabs]
    assert len(set(coords)) == 4 and coords == sorted(coords,reverse=direction), (tag, coords)
    snap('lang-'+tag)
    after = activity_instance()
    assert before == after, f'MainActivity recreated for {tag} ({before} -> {after})'
    print('PASS',tag,'RTL' if direction else 'LTR',flush=True)

def main(tags):
    assert re.fullmatch('emulator-[0-9]+',os.getenv('ANDROID_SERIAL',''))
    assert sh('getprop ro.kernel.qemu').strip() == '1' and int(sh('getprop ro.build.version.sdk')) >= 33
    root.mkdir(parents=True,exist_ok=True)
    supported = load('languages')
    assert set(tags) <= supported.keys()
    current = re.search(r'\[(.*?)\]',sh('cmd locale get-app-locales '+app)).group(1).replace(' ','')
    failures = []
    try:
        start()
        for tag in tags or sorted(supported):
            try:
                verify(tag)
            except Exception as error:
                print('FAIL',tag,error,flush=True)
                failures.append(tag)
    finally:
        select(current)
    if failures:
        raise SystemExit('Failed locales '+str(failures))

if __name__ == '__main__':
    main(sys.argv[1:])
