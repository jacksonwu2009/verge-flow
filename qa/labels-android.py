#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Disposable emulator only. Use --seed on a blank app and --pages after seeding."""
import json
import os
import re
import sys
import time
import unicodedata
from pathlib import Path
from android import app, center, label, link, nodes, root, sh, snap, start, tap, wait

strings=Path(__file__).resolve().parents[1]/'locales'/'strings'
def table(tag):
    return json.loads((strings/(tag+'.json')).read_text())
def norm(s):
    return unicodedata.normalize('NFC',s)
def select(tag):
    assert re.fullmatch('[a-zA-Z0-9,-]*',tag)
    sh('cmd locale set-app-locales '+app+(' --locales '+tag if tag else ''))
def screen(tag, name, *tokens, shot=False):
    until=time.monotonic()+22
    while time.monotonic()<until:
        fields=nodes()
        values=[norm(label(n)) for n in fields if n.get('package')==app]
        text='\n'.join(values)
        if all(norm(token) in text for token in tokens):
            if tag not in {'ja','zh-Hans','zh-Hant'}:
                assert not re.search(r'[\u3400-\u9fff]',text), f'Unexpected Han text on {tag}/{name}'
            if shot:
                snap(name)
            print('PASS', tag, name, len(values), 'visible labels', flush=True)
            return fields
        time.sleep(.4)
    snap('Missing-'+tag+'-'+name)
    raise AssertionError(f'Missing label: {tag}/{name}: {[s for s in tokens if norm(s) not in text]}')
def page(fields, text):
    tabs=[n for n in fields if norm(label(n))==norm(text)]
    x,y=max(map(center,tabs),key=lambda p:p[1])
    sh(f'input tap {x} {y}')
    time.sleep(.4)
def back():
    sh('input keyevent 4')
    time.sleep(.55)
def seed():
    select('zh-Hans')
    sh('am force-stop '+app)
    start()
    wait('添加第一份配置',timeout=26)
    link('http://10.0.2.2:18080/sub-labels','Flow UI')
    tap('添加订阅')
    tap('文本')
    tap('填入直连示例')
    tap('导入配置')
    wait('仅直连')
    tap('代理')
    tap('Line-新加坡-02')
    tap('首页')
    wait('Line-新加坡-02')
    tap('设置')
    tap('语言')
    tap('العربية')
    ar=table('ar')
    screen('ar','ArabicSettings',ar['system_section'],ar['language'],shot=True)
    tap(ar['home'])
    screen('ar','ArabicHome',ar['generated_group'],'سنغافورة',shot=True)
    tap(ar['events'])
    screen('ar','ArabicEvents',ar['switched_proxy'],ar['added'],shot=True)
    back()
    tap(ar['proxies'])
    screen('ar','ArabicNodes',ar['auto_test'],ar['direct'],'سنغافورة',shot=True)
    tap(ar['see_rules'])
    screen('ar','ArabicRules',ar['generated_group'],ar['direct'],'no-resolve',shot=True)
    back()
    tap(ar['profiles'])
    screen('ar','ArabicProfiles',ar['direct_only'],'Flow UI',shot=True)
    tap(ar['subscribe'])
    screen('ar','ArabicImport',ar['subscription'],ar['address'],ar['optional_name'],shot=True)
    back()
    tap(ar['settings'])
    tap(ar['language'])
    tap(ar['system_language'])
    select('zh-Hans')
    wait('设置',timeout=25)
    tap('首页')
    wait('Line-新加坡-02',timeout=15)
    print('PASS ar live switch, retained selection', flush=True)
def verify(tag):
    t=table(tag)
    select(tag)
    sh('am force-stop '+app)
    start()
    home=screen(tag,'Home','Flow UI',t['traffic'],t['generated_group'],'-02')
    keys=['home','proxies','profiles','settings']
    x=[max((center(n) for n in home if norm(label(n))==norm(t[k])),key=lambda p:p[1])[0] for k in keys]
    assert len(set(x))==4 and x==sorted(x,reverse=tag in ('ar','fa','he','ur')), tag
    snap('lang-'+tag)
    page(home,t['proxies'])
    p=screen(tag,'Nodes',t['generated_group'],t['auto_test'],t['direct'],t['search_proxy'])
    page(p,t['profiles'])
    p=screen(tag,'Profiles','Flow UI',t['direct_only'],t['subscribe'])
    page(p,t['subscribe'])
    screen(tag,'Import',t['address'],t['subscription'],t['file'],t['text'])
    back()
    page(p,t['settings'])
    screen(tag,'Settings',t['network'],t['system_section'],t['language'])
    print('PASS pages',tag,flush=True)
if __name__=='__main__':
    assert re.fullmatch(r'emulator-[0-9]+',os.environ['ANDROID_SERIAL'])
    assert sh('getprop ro.kernel.qemu').strip()=='1' and int(sh('getprop ro.build.version.sdk'))>=33
    assert 'foregroundId=' not in sh('dumpsys activity services '+app)
    root.mkdir(parents=True,exist_ok=True)
    current=re.search(r'\[(.*?)\]',sh('cmd locale get-app-locales '+app)).group(1).replace(' ','')
    try:
        if sys.argv[1]=='--seed':
            seed()
        elif sys.argv[1]=='--pages':
            supported=table('languages')
            tags=sys.argv[2:] or sorted(supported)
            assert set(tags)<=supported.keys()
            failures=[]
            for tag in tags:
                try:
                    verify(tag)
                except Exception as error:
                    failures.append(tag)
                    print('FAIL',tag,error,flush=True)
            assert not failures,failures
        else:
            sys.exit('Expected --seed or --pages')
    finally:
        select(current)

