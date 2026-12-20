#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
device=$(xcrun simctl list devices available | awk '/iPhone/ && !id {id=$(NF-1)} /iPhone/ && /Booted/ {id=$(NF-1);exit} END {gsub(/[()]/,"",id);print id}')
[[ -n "$device" ]] || { echo "Install an iPhone Simulator in Xcode"; exit 1; }
xcrun simctl bootstatus "$device" -b &
boot=$!
xcodebuild -quiet -scheme OfflineFirst -destination "id=$device" -derivedDataPath .build build
wait "$boot"
open -a Simulator 2>/dev/null || echo "Using the booted simulator without a standalone window"
xcrun simctl install "$device" .build/Build/Products/Debug-iphonesimulator/OfflineFirst.app
xcrun simctl launch --terminate-running-process "$device" demo.field.OfflineFirst
