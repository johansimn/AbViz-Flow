#!/bin/bash
# Signs build/device/AbViz Flow.app for an iPhone with a development profile.
#   bash ios/sign.sh <profile.mobileprovision> <signing identity (name or SHA-1)>
# The profile must be for the bundle ID the app was built with (studio.abviz.flow, or BUNDLE_ID).
# A free Apple ID's Personal Team gets one from Xcode (see "Start on iPhone" in the README);
# it lasts 7 days.
set -euo pipefail
cd "$(dirname "$0")"
profile="$1"; identity="$2"
app="build/device/AbViz Flow.app"
cp "$profile" "$app/embedded.mobileprovision"
security cms -D -i "$profile" > build/profile.plist
/usr/libexec/PlistBuddy -x -c "Print :Entitlements" build/profile.plist > build/entitlements.plist
codesign --force --sign "$identity" --timestamp=none --entitlements build/entitlements.plist "$app"
codesign --verify --deep --strict "$app"
echo "Signed $app"
