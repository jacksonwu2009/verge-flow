#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
: "${FLOW_SIMULATOR_ID:?Pass the UDID of an empty disposable iPhone simulator. See qa/README.md.}"
if [[ ! "$FLOW_SIMULATOR_ID" =~ ^[0-9A-Fa-f-]{36}$ ]]; then echo 'Invalid simulator UDID.'; exit 1; fi
curl --noproxy '*' --silent --show-error --fail http://127.0.0.1:18080/direct | grep -F 'Direct local fixture'
curl --noproxy '*' --silent --show-error --fail http://127.0.0.1:18084/rules |grep -F 'flow.local'
xcrun simctl bootstatus "$FLOW_SIMULATOR_ID" -b
destination="${FLOW_DERIVED_DATA:-$PWD/build/apple}"
artifacts="${FLOW_TEST_RESULTS:-$PWD/build/ios-smoke-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$artifacts"
for test in testSubscription testDelayAndInvalidUpdate testOfflineImport testRemoteResources testSubscriptionErrors testLanguageSwitch; do
  echo "Testing $test"
  xcodebuild test -project apple/VergeFlow.xcodeproj -scheme VergeFlow -configuration Release -sdk iphonesimulator \
    -destination "platform=iOS Simulator,id=$FLOW_SIMULATOR_ID" -derivedDataPath "$destination" -parallel-testing-enabled NO \
    -only-testing:"FlowUITests/FlowUITests/$test" -resultBundlePath "$artifacts/$test.xcresult" \
    >"$artifacts/$test.log" 2>&1 || { tail -30 "$artifacts/$test.log"; exit 1; }
  grep 'Test Case\|TEST SUCCEEDED' "$artifacts/$test.log" |tail -5
done
echo "Results: $artifacts"
