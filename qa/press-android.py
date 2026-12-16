#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Compare actual frames before and during a held touch. Dedicated Chinese QA emulator only."""
import os
import re
import struct
import subprocess
import sys
import time
from android import app, wait, sh, start, center, tree, label as node_label

def frame(bounds, raw):
    width,height,fmt = struct.unpack_from('<III',raw)
    assert fmt in (1,2,5) and len(raw)-width*height*4 in (12,16), (width,height,fmt,len(raw))
    header = len(raw)-width*height*4
    left,top,right,bottom = bounds
    assert 0 <= left < right <= width and 0 <= top < bottom <= height, bounds
    return b''.join(raw[header+(y*width+left)*4:header+(y*width+right)*4] for y in range(top,bottom))

def touch_target(label, pos):
    # Compose can expose a separate semantics node for the text/icon inside a
    # button. Compare the entire hit target, including its margins and fill.
    for _ in range(5):
        root = tree()
        matches = [n for n in root.iter('node') if node_label(n) == label]
        if len(matches) > pos:
            child = matches[pos]
            parents = {sub:node for node in root.iter() for sub in node}
            target = child
            while target is not None and target.get('clickable') != 'true' and target.get('selected') != 'true':
                target = parents.get(target)
            assert target is not None, 'No clickable element for ' + label
            return target
        time.sleep(.35)
    raise AssertionError('No label on screen: ' + label)

def hold(label, pos=0, check=True):
    node = touch_target(label, pos)
    x,y = center(node)
    bounds = list(map(int,re.findall(r'\d+',node.get('bounds'))))
    time.sleep(.35)
    # Capture on-device so USB transfer latency cannot outlast the gesture.
    files = [f"/data/local/tmp/flow-press-{os.getpid()}-{n}.raw" for n in range(3)]
    try:
        sh(f"screencap {files[0]} && input motionevent DOWN {x} {y} && "
           f"sleep .11 && screencap {files[1]} && sleep .32 && screencap {files[2]}")
    finally:
        sh(f"input motionevent UP {x} {y}")
    try:
        before,early,late = [frame(bounds,subprocess.check_output(
            ["adb","exec-out","cat",file])) for file in files]
    finally:
        sh("rm -f " + " ".join(files))
    changes = [sum(before[i:i+4] != pic[i:i+4] for i in range(0,len(before),4)) for pic in (early,late)]
    print(label,bounds,'total pixels',len(before)//4,'changed',changes,flush=True)
    if check:
        assert not any(changes), label
    time.sleep(.5)

def main():
    assert re.fullmatch('emulator-[0-9]+',os.environ["ANDROID_SERIAL"])
    assert sh('getprop ro.kernel.qemu').strip() == '1'
    assert 'zh-' in sh('cmd locale get-app-locales '+app)
    start()
    if '--baseline' in sys.argv:
        hold('首页',check=False)
        hold('规则',check=False)
        hold('添加配置',check=False)
        return
    hold('首页')
    hold('添加配置')
    hold('关闭')
    hold('代理')
    hold('首页')
    hold('全局')
    hold('规则')
    hold('配置')
    hold('添加订阅')
    hold('文本')
    hold('填入直连示例')
    hold('导入配置')
    wait('仅直连')
    hold('设置')
    hold('语言')
    hold('跟随系统')

if __name__=='__main__':
    main()
