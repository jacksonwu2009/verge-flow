#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Verify the release package, not an intermediate build directory."""
import json, re, lzma, hashlib, sys
from pathlib import Path
from zipfile import ZipFile, ZIP_STORED

base = Path(__file__).resolve().parents[1]
product = Path(sys.argv[1]) if len(sys.argv)>1 else base/'entry/build/default/outputs/default/entry-default-unsigned.hap'
def digest(data):
    return hashlib.sha256(data).hexdigest()
def placeholder_map(d):
    return {k:sorted(re.findall(r'{\d+}',v)) for k,v in d.items()}
with ZipFile(product) as z:
    assert z.testzip() is None
    names = z.namelist()
    assert len(names)==len(set(names))
    manifest=json.loads(z.read('module.json'))
    app=manifest['app']
    assert app['bundleName']=='app.vergeflow.mobile' and not app.get('debug')
    assert app['minAPIVersion']%1000==12 and app['targetAPIVersion']%1000==26
    m=manifest['module']
    assert set(m['deviceTypes'])=={'phone','tablet'} and m['compressNativeLibs']
    assert {e['name'] for e in m['requestPermissions']}=={'ohos.permission.INTERNET','ohos.permission.PRIVACY_WINDOW','ohos.permission.CAMERA'}
    assert any(a['type']=='vpn' and a['name']=='FlowTunnel' and not a['exported'] for a in m['extensionAbilities'])
    libs=[n for n in names if n.endswith('.so')]
    assert libs==['libs/arm64-v8a/libvergeflow.so'],libs
    so=z.read(libs[0])
    assert so[:6]==b'\x7fELF\x02\x01' and int.from_bytes(so[18:20],'little')==183
    assert z.getinfo(libs[0]).compress_type!=ZIP_STORED
    assert digest(so)==digest((base/'entry'/libs[0]).read_bytes())
    print('Core',digest(so))
    for n in names:
        assert not n.lower().endswith(('.yaml','.yml','.jks','.p12','.cer','.p7b','.pem','.keystore','.log','.map')),n
        if n.endswith('.abc'):
            code=z.read(n)
            assert b'libflowprobe.so' not in code and b'127.0.0.1:45831' not in code
    db={'geoip.metadb':'90cf2cee77ab8202d4315491f9f85d7f8c6a1861907bf21ba9799d27df6010ba',
        'GeoSite.dat':'abd006f37ee36c8fb3c3ea0b6ca1c5770a641798c1e38775cf5886942ed43d7f'}
    for name,expected in db.items():
        assert digest(lzma.decompress(z.read('resources/rawfile/'+name+'.lzma')))==expected
    def doc(lang):
        return json.loads(z.read('resources/rawfile/strings/'+lang+'.json'))
    langs=doc('languages')
    en=doc('en')
    assert len(langs)==45 and len(en) >= 367
    src='\n'.join(p.read_text() for p in (base/'entry/src/main/ets').rglob('*.ets'))
    direct=set(re.findall(r"(?:\.t|\.inform|\.record|\.open|FlowError|\.finish)\('([a-z_]+)'",src))
    assert direct<=set(en),sorted(direct-set(en))
    for lang in langs:
        labels=doc(lang)
        assert labels['system_vpn']=='VPN',lang
        assert set(labels)==set(en) and all(x.strip() for x in labels.values()),lang
        assert placeholder_map(labels)==placeholder_map(en),lang
        if not lang.startswith('zh-') and lang!='ja':
            assert not re.search('[\u3400-\u9fff]', ''.join(labels.values())),lang
    print('PASS',len(langs),'languages x',len(en),'labels, 2 rule databases, private VPN extension, ARM64, release')
    print(product.name,product.stat().st_size,'bytes',digest(product.read_bytes()))
