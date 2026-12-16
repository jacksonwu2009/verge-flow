#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
from pathlib import Path
import json, shutil
here = Path(__file__).resolve().parents[1]
root = here.parent
raw = here/'entry/src/main/resources/rawfile'
strings = raw/'strings'
strings.mkdir(parents=True, exist_ok=True)
for name in ['GeoSite.dat.lzma','geoip.metadb.lzma']:
    shutil.copyfile(root/'resources'/name,raw/name)
languages = json.loads((root/'locales/strings/languages.json').read_text())
extras=json.loads((here/'strings-extra.json').read_text())
assert set(languages)==set(extras)
for name in list(languages)+['languages','errors','display']:
    doc = json.loads((root/'locales/strings'/(name+'.json')).read_text())
    if name in languages:
        assert set(doc) == set(json.loads((root/'locales/strings/en.json').read_text()))
        assert set(extras[name])=={'bundle_hint','auto_foreground'}
        assert extras[name]['bundle_hint'].count('{0}')==1 and extras[name]['auto_foreground']
        doc.update(extras[name])
    (strings/(name+'.json')).write_text(json.dumps(doc,ensure_ascii=False,separators=(',',':')))
print('Languages',len(languages))
