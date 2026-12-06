#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
mkdir -p build
RESULT_PATH="build/Journal-$(date +%Y%m%d-%H%M%S).xcresult"
DEVICE_ID=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next(device["udid"] for key,devices in sorted(d["devices"].items(),reverse=True) if "iOS" in key for device in devices if device["name"].startswith("iPhone")))')
xcodebuild test \
  -project MyApp.xcodeproj \
  -scheme MyApp \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO \
  -resultBundlePath "$RESULT_PATH" \
  CODE_SIGNING_ALLOWED=NO

