#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Build a second HAP with a private socket-pair fixture and the unchanged
# production core. It cannot start a VPN and has its own bundle/asset store.
set -euo pipefail
source "$(dirname "$0")/../scripts/toolchain.sh"
out="${VF_DEVICE_BUILD:-$VF_BUILD/device-test}"
src="$VF_HARMONY"
mkdir -p "$out"/entry/{libs/arm64-v8a,src}
cd "$out"
test "$PWD" != "$src"
cp -R "$src"/{AppScope,hvigor,build-profile.json5,hvigorfile.ts,oh-package.json5} .
cp "$src"/entry/{oh-package.json5,build-profile.json5,hvigorfile.ts} entry/
cp -R "$src/entry/src/main" entry/src/
cp "$src/entry/libs/arm64-v8a/libvergeflow.so" entry/libs/arm64-v8a/
cp "$src/qa/device/Index.ets" entry/src/main/ets/pages/Index.ets
python3 - <<'PY'
from pathlib import Path
import json,os
if os.getenv('VF_QA_NETWORK')=='1':
    page=Path('entry/src/main/ets/pages/Index.ets')
    page.write_text(page.read_text().replace('useLocalServer: boolean = false','useLocalServer: boolean = true'))
def change(path, fn):
    f=Path(path)
    doc=json.loads(f.read_text())
    fn(doc)
    f.write_text(json.dumps(doc,ensure_ascii=False,indent=2))
change('AppScope/app.json5',lambda d:d['app'].update(bundleName="app.vergeflow.probe"))
change('entry/src/main/module.json5',lambda d:d['module'].pop('extensionAbilities'))
change('entry/oh-package.json5',lambda d:d['dependencies'].update({'libflowprobe.so':'file:./src/main/cpp/types/libflowprobe'}))
defs=Path('entry/src/main/cpp/types/libflowprobe')
defs.mkdir(exist_ok=True)
(defs/'oh-package.json5').write_text('{"name":"libflowprobe.so","version":"1.0.0","types":"./index.d.ts","license":"GPL-3.0-only"}')
(defs/'index.d.ts').write_text(''.join('export const '+m+': () => number;\n' for m in ('openPair','sendDns','readDns','closePair','startHttp','readHttp')))
PY
"$OHOS_NDK_HOME/llvm/bin/aarch64-unknown-linux-ohos-clang" -std=c11 -Oz -fPIC -shared -Wl,--no-undefined \
   "$src/qa/device/loopback.c" -lace_napi.z -o entry/libs/arm64-v8a/libflowprobe.so
ohpm install
hvigorw --mode module -p product=default -p module=entry@default -p buildMode=debug assembleHap --no-daemon
ls -l "$PWD"/entry/build/default/outputs/default/*.hap
