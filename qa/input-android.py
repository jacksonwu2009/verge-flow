#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Run on a disposable portrait emulator with a long proxy group and a docked IME."""
import os
import re
import time
from android import app, center, label, sh, start, tap, tree, wait


def bounds(node):
    return tuple(map(int, re.findall(r'-?\d+', node.get('bounds'))))


def keyboard_top():
    for line in sh('dumpsys window').splitlines():
        match = re.search(r'type=ime frame=\[0,(\d+)\].* visible=true', line)
        if match:
            return int(match[1])
    return 0


def check(name, action=None):
    deadline = time.monotonic() + 25
    while time.monotonic() < deadline:
        # The hierarchy and insets come from two separate adb calls. Don't
        # compare a layout captured before the keyboard opened with a later IME.
        before = keyboard_top()
        if not before:
            time.sleep(.2)
            continue
        items = [n for n in tree().iter('node') if n.get('package') == app]
        fields = [n for n in items if n.get('focused') == 'true'
                  and n.get('class') == 'android.widget.EditText']
        top = keyboard_top()
        if fields and top == before:
            break
        time.sleep(.2)
    else:
        raise AssertionError(f'{name}: need a focused text field and a visible software keyboard')
    _, y, _, bottom = bounds(fields[0])
    assert y < bottom <= top, (name, y, bottom, top)
    if action:
        buttons = [bounds(n) for n in items if label(n) == action]
        assert any(bottom <= t < b <= top for _, t, _, b in buttons), (name, bottom, buttons, top)
    else:
        # Only the proxy list counts. The pager itself is also scrollable.
        lists = [bounds(n) for n in items if n.get('scrollable') == 'true' and bounds(n)[1] >= bottom]
        assert any(abs(b-top) <= 1 for _, _, _, b in lists), (name, lists, top)
    print('PASS', name, 'field', y, bottom, 'IME', top, flush=True)


def back():
    sh('input keyevent KEYCODE_BACK')
    time.sleep(.65)


def cancel_editor():
    # The import draft already has a name. Cancelling the nested editor
    # must discard only the unsaved body, even with the keyboard still up.
    tap('文本')
    tap('配置内容')
    wait('完成', exact=True)
    field = next(n for n in tree().iter('node') if n.get('class') == 'android.widget.EditText')
    sh('input tap %d %d' % center(field))
    sh('input text 56789')
    wait('56789', exact=True)
    check('text editor', '完成')
    # Android 16 dumps the current window animation style as wanim=0x...
    # The activity keeps its animation. Neither editor uses a platform
    # fade or a separate dim layer, and the raw text stays protected.
    windows = re.split(r'(?m)^  Window #\d+ ', sh('dumpsys window windows'))
    editors = [w for w in windows if app in w.split('\n', 1)[0] and ' ty=APPLICATION ' in w]
    assert len(editors) == 2, 'Expected both the import form and the protected editor'
    assert 'SECURE' in editors[0], 'Raw text must remain protected'
    assert all('DIM_BEHIND' not in w and 'wanim=' not in w for w in editors), 'Unexpected dialog fade'
    tap('关闭')
    wait('1234', exact=True)
    wait('配置内容', exact=True)
    tap('配置内容')
    wait('完成', exact=True)
    assert not any('56789' in label(n) for n in tree().iter('node'))
    back()
    wait('1234', exact=True)
    tap('关闭')
    wait('添加订阅', exact=True)
    print('PASS cancel preserves the outer draft and discards inner edits', flush=True)


if __name__ == '__main__':
    assert re.fullmatch(r'emulator-\d+', os.environ['ANDROID_SERIAL'])
    assert sh('getprop ro.kernel.qemu').strip() == '1'
    start()
    tap('代理')
    tap('搜索节点或协议')
    check('empty search')
    sh('input text 0')
    wait('0', exact=True)
    check('filtered search')
    sh('input keyevent KEYCODE_DEL')
    wait('搜索节点或协议', exact=True)
    check('cleared search')
    back()
    tap('配置')
    tap('添加订阅')
    tap('填入测试地址')
    tap('配置名称（可选）')
    sh('input text 1234')
    wait('1234', exact=True)
    check('profile name', '导入配置')
    back()
    cancel_editor()
