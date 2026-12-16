#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")"
root="$PWD"
destination="${FLOW_DERIVED_DATA:-$root/../build/apple}"
if [ "$#" -eq 0 ]; then set -- iphonesimulator iphoneos; fi
for sdk in "$@"; do
  case "$sdk" in
    iphoneos) where='generic/platform=iOS'; sign=NO ;;
    iphonesimulator) where='generic/platform=iOS Simulator'; sign=YES ;;
    *) echo "Usage: $0 [iphoneos | iphonesimulator]" >&2; exit 2;;
  esac
  for file in libflow.a libflow_bridge.a; do
    [[ -f "Native/$sdk/$file" ]] || { echo "Run bash apple/build-core.sh $sdk from the project root first."; exit 1; }
  done
  xcodebuild -project VergeFlow.xcodeproj -scheme VergeFlow -configuration Release -sdk "$sdk" \
    -destination "$where" -derivedDataPath "$destination" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED="$sign" build
  app="$destination/Build/Products/Release-$sdk/VergeFlow.app"
  test -x "$app/VergeFlow" && test -x "$app/PlugIns/FlowTunnel.appex/FlowTunnel"
  if [ "$sign" = YES ]; then codesign --verify --strict --deep "$app"; fi
  echo "Built $sdk: $app"
done
