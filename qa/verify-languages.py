#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Check shared UI strings, native errors, language declarations and packaged data."""
from pathlib import Path
from zipfile import ZipFile
import json
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT/'locales/strings'
ANDROID = ROOT/'app/src/main'
APPLE = ROOT/'apple'

def unique(items):
    result = dict(items)
    if len(result) != len(items):
        raise ValueError('Duplicate translation key')
    return result

def table(tag):
    return json.loads((CATALOG / (tag + '.json')).read_text('utf8'), object_pairs_hook=unique)

def check(value, detail):
    if not value:
        raise ValueError(detail)

def slots(text):
    return sorted(re.findall(r'\{\d\}', text))

PROMPTS = {'NSLocalNetworkUsageDescription':'local_network', 'NSCameraUsageDescription':'qr_camera_use',
           'NSPhotoLibraryAddUsageDescription':'qr_save_use'}

def check_files():
    tags = set(table('languages'))
    check(len(tags) == 45, 'Language count')
    check({p.stem for p in CATALOG.glob('*.json')} == tags | {'languages','errors','display'}, 'Catalog list')
    manifest = ET.parse(ANDROID/'res/xml/locales_config.xml').getroot()
    declared = [v.get('{http://schemas.android.com/apk/res/android}name') for v in manifest]
    check(sorted(declared) == sorted(tags), 'Android declared locales')
    for role in ['App','Tunnel']:
        data = plistlib.loads((APPLE/role/'Info.plist').read_bytes())
        check(sorted(data['CFBundleLocalizations']) == sorted(tags), role + ' declared locales')
    base = table('en')
    errors = table('errors')
    aliases = table('display')
    for alias, key in aliases.items():
        kind, name = alias.split('/',1)
        check(kind in ('term','region','group','profile') and bool(name), 'Invalid display label')
        if kind == 'region':
            check(re.fullmatch('[A-Z]{2}', key), 'Invalid region code')
        else:
            check(key in base and slots(name)==slots(base[key]), 'Invalid alias ' + alias)
    sources = list((ANDROID/'java').rglob('*.kt'))
    for folder in ['App', 'Shared', 'Tunnel']:
        sources += list((APPLE/folder).glob('*.swift'))
    for file in sources:
        text = file.read_text('utf8')
        check(not re.search(r'[\u3400-\u9fff]', text), str(file) + ' contains hardcoded Chinese text')
        for key in re.findall(r'\b(?:tr|Notice|Issue|FlowIssue|perform|task)\("([a-z_]+)"', text):
            check(key in base, f'{file.name} / {key}')
    for path in (ROOT/'native').glob('*.go'):
        if path.name.endswith('_test.go'):
            continue
        for message in re.findall(r'(?:errors\.New\(|"error":)"([^"]+)"',path.read_text('utf8')):
            if re.search(r'[\u3400-\u9fff]', message):
                check(message in errors, f'Unmapped error in {path.name}')
    for key in errors.values():
        check(key in base and not slots(base[key]), 'Unknown native error ' + key)
    check(len(base) >= 365, 'Unexpectedly small translation table')
    for tag in sorted(tags):
        labels = table(tag)
        check(labels.keys() == base.keys(), f'{tag}: {labels.keys() ^ base.keys()}')
        for key, text in labels.items():
            check(isinstance(text, str) and text and text == text.strip(), f'{tag}/{key} blank or padded')
            check(slots(text) == slots(base[key]), f'{tag}/{key} arguments')
            check(not re.search(r'[\x00-\x1f{}\ufffd]', re.sub(r'\{\d\}','',text)), f'{tag}/{key} invalid character')
            check(not re.search(r'[\u202a-\u202e\u2066-\u2069]', text), f'{tag}/{key} direction override')
            if tag not in {'zh-Hans','zh-Hant','ja'}:
                check(not re.search(r'[\u3400-\u9fff]', text), f'{tag}/{key} unexpected CJK')
        for key in ('direct_only','local','local_name'):
            check(aliases.get('profile/'+labels[key]) == key, f'Unknown {tag} generated profile title')
        check(aliases.get('group/'+labels['demo_group'])=='demo_group', f'Unknown {tag} demo policy')
        if tag != 'en':
            check(labels['subscription'] != 'URL', f'{tag}: unlocalized subscription tab')
        check(labels['system_vpn'] == 'VPN', f'{tag} home VPN label')
        if tag == 'ar':
            for key, value in labels.items():
                if key == 'system_vpn':  # The acronym is identical in all locales.
                    continue
                check(re.search(r'[\u0600-\u06FF]', value), f'Arabic missing from {key}')
        tabs = [labels[k] for k in ('home','proxies','profiles','settings')]
        check(len(set(tabs)) == 4, f'{tag} ambiguous tabs')
        if tag != 'en':
            check(sum(labels[k] == base[k] for k in base) < len(base)//5, f'{tag} excessive fallback')
        check(not re.search(r'[,{}#:\n"\[\]]',labels['demo_group']), f'{tag} unsafe sample name')
        strings = (APPLE/'App'/(tag+'.lproj')/'InfoPlist.strings').read_text('utf8')
        expected = ''.join('"'+k+'" = '+json.dumps(labels[n],ensure_ascii=False)+';\n' for k,n in PROMPTS.items())
        check(strings==expected, f'{tag} permission prompts')
    print(f'{len(tags)} complete languages, {len(base)} keys each, {len(errors)} native errors')

def check_archive(path):
    if path.suffix == '.apk':
        root = 'assets/'
    else:
        root = ('Payload/' if path.suffix == '.ipa' else '') + 'VergeFlow.app/'
    with ZipFile(path) as archive:
        total = 0
        for p in CATALOG.glob('*.json'):
            name = root+'strings/'+p.name
            check(archive.read(name)==p.read_bytes(),f'{path.name}: {name}')
            total += archive.getinfo(name).compress_size
        if path.suffix != '.apk':
            for tag in table('languages'):
                contents = archive.read(root+tag+'.lproj/InfoPlist.strings')
                if contents.startswith(b'bplist'):
                    check(plistlib.loads(contents) == {k:table(tag)[n] for k,n in PROMPTS.items()}, tag)
            check(len([f for f in archive.namelist() if f.endswith('/FlowEngine.framework/FlowEngine')]) == 1, 'Expected one framework')
        print(f'{path.name} · shared locale data: {total:,} compressed bytes')

if __name__ == '__main__':
    check_files()
    for item in sys.argv[1:]:
        check_archive(Path(item))
