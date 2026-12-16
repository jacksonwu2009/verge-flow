#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Run the press test and compare two held frames on a dedicated simulator."""
import json
import os
from pathlib import Path
import subprocess as sp
import tempfile
import time
import uuid

from PIL import Image

root = Path(__file__).resolve().parents[1]
sim = str(uuid.UUID(os.environ['FLOW_SIMULATOR_ID'])).upper()
target = 'app.vergeflow.mobile.UITests.xctrunner'
buttons = ('home', 'mode', 'profiles', 'add', 'text', 'example', 'language', 'system')
output = Path(os.environ.get('FLOW_QA_OUT', root / 'build')).resolve()
output.mkdir(parents=True, exist_ok=True)
out = Path(tempfile.mkdtemp(dir=output, prefix='press-ios-'))
derived = Path(os.environ.get('FLOW_DERIVED_DATA',root/'build'/'apple')).resolve()

def locate_marker():
    try:
        container = sp.check_output(['xcrun','simctl','get_app_container',sim,target,'data'],
                                    text=True, stderr=sp.DEVNULL).strip()
        return Path(container)/'tmp'/'flow-touch.json'
    except sp.CalledProcessError:
        return None

def sample(marker):
    data = json.loads(marker.read_text('utf8'))
    name = data['name']
    if name not in buttons:
        raise ValueError('Unexpected test control')
    frames = []
    for offset, state in ((.43,'before'),(2.35,'down'),(3.25,'held')):
        time.sleep(max(0, data['time']+offset-time.time()))
        path = out/f'{name}-{state}.png'
        sp.run(['xcrun','simctl','io',sim,'screenshot',str(path)],check=True,stderr=sp.DEVNULL)
        now = time.time()-data['time']
        if (state=='before' and now >= 1.6) or (state!='before' and now >= 4.1):
            raise RuntimeError(f'{name}: missed the {state} frame, retry on an idle simulator')
        with Image.open(path) as source:
            scale = source.width / data['screen']
            box = (max(0,int(data['x']*scale)),max(0,int(data['y']*scale)),
                   min(source.width,int((data['x']+data['width'])*scale)),
                   min(source.height,int((data['y']+data['height'])*scale)))
            if box[2]<=box[0] or box[3]<=box[1]:
                raise ValueError(f'{name}: no visible button area')
            frames.append(source.crop(box).convert('RGB').tobytes())
    initial = frames[0]
    if any(len(raw)!=len(initial) for raw in frames):
        raise ValueError('Screen dimensions changed during press')
    differences = [sum(initial[i:i+3]!=raw[i:i+3] for i in range(0,len(raw),3))
                   for raw in frames[1:]]
    print(name, box, 'changed pixels', differences, flush=True)
    return any(differences)

def observe(proc, start):
    results = {}
    marker = None
    retry = 0
    while proc.poll() is None and len(results)<len(buttons):
        if time.time()-start > 900:
            raise TimeoutError('XCTest took too long. Check build.log.')
        if (not marker or not marker.is_file()) and time.time()>retry:
            marker = locate_marker()
            retry = time.time()+1
        if marker and marker.is_file():
            try:
                info = json.loads(marker.read_text('utf8'))
                if info['time']>=start and info['name'] not in results:
                    results[info['name']] = sample(marker)
            except FileNotFoundError:
                # A stale marker can disappear when XCTest reinstalls its runner.
                marker = None
        time.sleep(.08)
    if proc.wait(timeout=150)!=0:
        raise SystemExit('XCTest failed. See build.log.')
    if set(results)!=set(buttons):
        raise SystemExit('Missing controls: '+str(set(buttons)-results.keys()))
    if any(results.values()):
        raise SystemExit('Pressed overlay detected: '+str([n for n in buttons if results[n]]))
    print('PASS', len(results), 'buttons')

if __name__=='__main__':
    print('Results:',out,flush=True)
    sp.run(['xcrun','simctl','bootstatus',sim,'-b'],check=True)
    args = ['xcodebuild','test','-project','apple/VergeFlow.xcodeproj','-scheme','VergeFlow',
            '-configuration','Release','-sdk','iphonesimulator','-destination',
            'platform=iOS Simulator,id='+sim,'-derivedDataPath',str(derived),
            '-parallel-testing-enabled','NO','-only-testing:FlowUITests/FlowUITests/testTouchAppearance',
            '-resultBundlePath',str(out/'Press.xcresult')]
    with (out/'build.log').open('w') as log:
        start = time.time()
        proc = sp.Popen(args, cwd=root, stdout=log, stderr=sp.STDOUT)
        try:
            observe(proc,start)
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=60)
