#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Swipe, scrub, cancel, check grouping, then repeat in RTL on a dedicated emulator."""
from pathlib import Path
import json
import os
import re
import time
from android import app, center, label, root, sh, snap, start, tap, tree, wait

strings = Path(__file__).resolve().parents[1]/'locales'/'strings'
keys = ['home','proxies','profiles','settings']

def check(index, text, timeout=14):
    stop = time.monotonic()+timeout
    while time.monotonic()<stop:
        doc = tree()
        parents = {child:parent for parent in doc.iter() for child in parent}
        tabs = []
        for key in keys:
            choices = [n for n in doc.iter('node') if label(n)==text[key]]
            if not choices:
                break
            item = max(choices,key=lambda n:center(n)[1])
            while item is not None and item.get('selected')!='true' and item.get('clickable')!='true':
                item = parents.get(item)
            if item is not None:
                tabs.append(item)
        if len(tabs)==4 and [t.get('selected') for t in tabs] == ['true' if n==index else 'false' for n in range(4)]:
            positions = [center(t) for t in tabs]
            assert max(p[1] for p in positions)-min(p[1] for p in positions)<20
            print('PASS selected',keys[index],positions[index],flush=True)
            return positions
        time.sleep(.3)
    snap('TabFailure')
    raise AssertionError('Expected '+keys[index]+', selected '+str([n.get('bounds') for n in tabs if n.get('selected')=='true']))

def swipe(x, y, endX, endY, duration=380):
    sh(f'input swipe {x} {y} {endX} {endY} {duration}')
    time.sleep(.65)

def run(tag):
    text = json.loads((strings/(tag+'.json')).read_text())
    rtl = tag == 'ar'
    sh('cmd locale set-app-locales '+app+' --locales '+tag)
    sh('am force-stop '+app)
    start()
    coords = check(0,text,timeout=28)
    xs = [x for x,_ in coords]
    assert xs==sorted(xs,reverse=rtl)
    y = int(coords[0][1]*0.45)
    def across(next_page,expected):
        a,b = (3,0) if next_page else (0,3)
        swipe(xs[a],y,xs[b],y)
        check(expected,text)
    def scrub(i,j):
        swipe(*coords[i], *coords[j],duration=620)
        check(j,text)
    across(False,0)
    across(True,1)
    snap('SwipeNodes-'+tag)
    across(True,2)
    wait(text['subscribe'],exact=True)
    across(True,3)
    across(True,3)
    language = wait(text['language'],exact=True)
    group = wait(text['system_section'],exact=True)
    network = wait(text['network'],exact=True)
    assert center(network)[1]<center(group)[1]<center(language)[1]
    snap('System-'+tag)
    if not rtl:
        tap(text['language'])
        wait(text['system_language'],exact=True)
        swipe(xs[0],y,xs[3],y)
        wait(text['system_language'],exact=True)
        snap('Languages')
        sh('input keyevent 4')
        check(3,text)
    swipe(xs[1],int(y*1.6),xs[1],int(y*.6))
    check(3,text)
    across(False,2)
    scrub(2,0)
    scrub(0,3)
    sh(f'input tap {xs[1]} {coords[1][1]}')
    check(1,text)
    scrub(1,2)
    sh('input keyevent 4')
    check(0,text)
    print('PASS swipe, bar scrub, edges, vertical scroll, language and back',tag,flush=True)

if __name__=='__main__':
    assert re.fullmatch('emulator-[0-9]+',os.environ['ANDROID_SERIAL'])
    assert sh('getprop ro.kernel.qemu').strip()=='1' and int(sh('getprop ro.build.version.sdk'))>=33
    root.mkdir(parents=True,exist_ok=True)
    current=re.search(r'\[(.*?)\]',sh('cmd locale get-app-locales '+app)).group(1).replace(' ','')
    assert re.fullmatch('[a-zA-Z0-9,-]*',current)
    try:
        for code in ('zh-Hans','ar'):run(code)
    finally:
        sh('cmd locale set-app-locales '+app+(' --locales '+current if current else ''))

