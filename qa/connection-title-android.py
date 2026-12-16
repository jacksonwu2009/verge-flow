#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Reproduce the last-letter wrap in English on a disposable portrait AVD."""

import argparse
import os
import re
import time

from android import app, call, label, nodes, sh, start


def check_title():
    for _ in range(8):
        items = {label(node): node for node in nodes()}
        title = items.get("Disconnected")
        power = items.get("Connect VPN")
        if power is None:
            power = items.get("Import profile")
        if title is not None and power is not None:
            break
        time.sleep(0.5)
    else:
        raise AssertionError("Return to the disconnected Home page before running the test")

    def bounds(node):
        return tuple(map(int, re.findall(r"\d+", node.get("bounds"))))

    left, top, right, bottom = bounds(title)
    button, _, _, _ = bounds(power)
    gap = (button - right) / density
    height = (bottom - top) / density
    # 32 sp at 1.22 em is at most 40 dp for one line in this fixture.
    if not (left < right and 0 < height <= 40 and gap >= 12):
        raise AssertionError(f"Unexpected title height {height:.1f} dp or button gap {gap:.1f} dp")
    print(f"PASS English title height {height:.1f} dp, button gap {gap:.1f} dp")


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--avd", required=True, help="Name of the disposable Android 16 AVD")
args = parser.parse_args()
if (not re.fullmatch(r"emulator-\d+", os.getenv("ANDROID_SERIAL", ""))
        or sh("getprop ro.kernel.qemu").strip() != "1"
        or call("emu", "avd", "name").splitlines()[0] != args.avd):
    raise SystemExit("Use a dedicated Android emulator")
if int(sh("getprop ro.build.version.sdk")) < 33:
    raise SystemExit("Per-app languages require Android 13 or newer")
density = int(re.findall(r"density: (\d+)", sh("wm density"))[-1]) / 160
width, height = map(int, re.findall(r"size: (\d+)x(\d+)", sh("wm size"))[-1])
if not (width < height and 320 <= round(width / density) <= 360
        and float(sh("settings get system font_scale")) == 1):
    raise SystemExit("Use 320–360 dp portrait width and normal font scale")
current = re.search(r"\[(.*?)\]", sh("cmd locale get-app-locales " + app)).group(1).replace(" ", "")
if current and not re.fullmatch(r"[a-zA-Z0-9,-]+", current):
    raise SystemExit("Unexpected locale setting")
try:
    sh("cmd locale set-app-locales " + app + " --locales en")
    start()
    check_title()
finally:
    sh("cmd locale set-app-locales " + app + (" --locales " + current if current else ""))

