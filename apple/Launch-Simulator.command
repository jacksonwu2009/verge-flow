#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Use a dedicated simulator by default, and leave existing personal simulators alone.
set -euo pipefail
cd "$(dirname "$0")"
app="${FLOW_SIM_APP:-$PWD/VergeFlow.app}"
if [[ ! -d "$app" ]]; then
  app="$PWD/../build/apple/Build/Products/Release-iphonesimulator/VergeFlow.app"
fi
if [[ "$(uname -m)" != arm64 || ! -f "$app/VergeFlow" ]]; then
  echo "需要 Apple 芯片的 Mac。请完整解压，并让此脚本与 VergeFlow.app 保持在同一目录。"
  exit 1
fi
xcrun --find simctl >/dev/null || { echo "请安装 Xcode 和 iOS 模拟器，并选择 Xcode 的命令行工具。"; exit 1; }
codesign --verify --strict --deep "$app"
udid="${FLOW_SIMULATOR_ID:-}"
if [[ -z "$udid" ]]; then
  udid="$(python3 - <<'PY'
import json,subprocess,sys
def sim(*args):
    return subprocess.check_output(["xcrun","simctl",*args],text=True).strip()
info=json.loads(sim("list","-j"))
def version(s):
    return tuple(int(x) for x in s.split("."))
def preference(runtime):
    types=runtime.get("supportedDeviceTypes",[])
    return (version(runtime["version"]),any(t["name"]=="iPhone 17" for t in types),len(types))
for r in sorted([r for r in info["runtimes"] if ".iOS-" in r["identifier"] and r.get("isAvailable") and version(r["version"])[0]>=17],key=preference,reverse=True):
    rid=r["identifier"]
    found=next((d for d in info["devices"].get(rid,[]) if d["name"]=="Verge Flow" and d.get("isAvailable")),None)
    if found:
        print(found["udid"])
        break
    types=[d for d in r.get("supportedDeviceTypes",[]) if d.get("name","").startswith("iPhone")]
    if not types:
        devices=[d for d in info["devices"].get(rid,[]) if d.get("isAvailable") and "iPhone" in d.get("deviceTypeIdentifier","")]
        types=[{"identifier":d["deviceTypeIdentifier"]} for d in devices]
    if types:
        chosen=next((d for d in types if d["identifier"].endswith("iPhone-17")),types[0])
        print(sim("create","Verge Flow",chosen["identifier"],rid))
        break
else:
    sys.exit("请在 Xcode 的 Components 中安装 iOS 17 或更高版本的 iPhone 模拟器。")
PY
)"
fi
echo "正在启动 iPhone 模拟器…"
xcrun simctl bootstatus "$udid" -b
if [[ "${FLOW_SHOW_SIMULATOR:-1}" == 1 ]]; then
  open -a Simulator --args -CurrentDeviceUDID "$udid"
fi
xcrun simctl install "$udid" "$app"
xcrun simctl launch --terminate-running-process "$udid" app.vergeflow.mobile
echo "Verge Flow 已启动。你可以导入配置、测速或执行内核自检。模拟器不会接管 Mac 的网络流量。"
