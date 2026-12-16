#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ANDROID_HOME:?Set ANDROID_HOME}"
: "${ANDROID_SERIAL:?Use a new disposable Android emulator in English}"
apk="${1:-app/build/outputs/apk/debug/app-debug.apk}"
test -f "$apk" || { echo "Please pass the signed application APK as the first argument."; exit 1; }
sdk="${ANDROID_JAR:-$ANDROID_HOME/platforms/android-37.0/android.jar}"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/build-tools/${ANDROID_BUILD_TOOLS:-36.0.0}:$PATH"
if [[ ! "$ANDROID_SERIAL" =~ ^emulator-[0-9]+$ ]] || [[ "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" != 1 ]]; then
    echo "Please use an Android emulator only."; exit 1
fi
if adb shell pm list packages |grep -E '^package:app\.vergeflow\.(mobile|check)$' >/dev/null; then
    echo "Use a clean AVD. This script does not remove previous versions or disable existing VPNs."
    exit 1
fi
curl --noproxy '*' -fsS http://127.0.0.1:18080/direct | grep -F 'Direct local fixture'
curl --noproxy '*' -fsS http://127.0.0.1:18084/rules | grep -F 'flow.local'
work="$(mktemp -d "$PWD/build-qa.XXXXXXXX")"
export FLOW_QA_OUT="$work"
umask 077
mkdir -p "$work/classes" "$work/out"
javac -source 11 -target 11 -classpath "$sdk" -d "$work/classes" qa/probe/Probe.java
d8 --min-api 29 --lib "$sdk" --output "$work/out" "$work/classes/app/vergeflow/check/"*.class
aapt package -f -M qa/probe/AndroidManifest.xml -I "$sdk" -F "$work/out/raw.apk"
(cd "$work/out" && zip -q raw.apk classes.dex)
zipalign -f 4 "$work/out/raw.apk" "$work/out/probe.apk"
# The probe uses a throwaway key. Never request or share the application's publishing key.
export PROBE_PASSWORD="$(openssl rand -hex 24)"
keytool -genkeypair -keyalg RSA -alias probe -keysize 2048 -validity 2 -keystore "$work/test.p12" \
  -storepass:env PROBE_PASSWORD -keypass:env PROBE_PASSWORD -dname "CN=Flow Local QA"
apksigner sign --ks "$work/test.p12" --ks-pass env:PROBE_PASSWORD "$work/out/probe.apk"
unset PROBE_PASSWORD
python3 -c 'from pathlib import Path; import os; (Path(os.environ["FLOW_QA_OUT"])/"test.p12").unlink()'
adb install --no-incremental "$work/out/probe.apk"
adb install --no-incremental "$apk"
# Use the same app language on the test emulator, independent of its system locale.
adb shell cmd locale set-app-locales app.vergeflow.mobile --locales zh-Hans
python3 -u qa/android.py
echo "Results: $work"
