#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
target="${ABVIZ_BUILD_DIR:-build}/AbViz Flow.app"
app="$target/Contents"
res="$app/Resources"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$res" "$app/MacOS" build/AbViz.iconset
cp Info.plist "$app/"
cp Assets/*.wav "$res/"
swiftc -swift-version 5 -target arm64-apple-macos15 Sources/{Response,Cursors,Hand,Pleats}.swift Tools/Icon.swift -o build/icon-maker
build/icon-maker
for n in 16 32 128 256 512; do
  size=$(printf "%sx%s" "$n" "$n")
  sips -z "$n" "$n" build/icon.png --out "build/AbViz.iconset/icon_$size.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" build/icon.png --out "build/AbViz.iconset/icon_$size@2x.png" >/dev/null
done
python3 Tools/icon.py "$res/AbViz.icns"
swiftc -swift-version 5 -target arm64-apple-macos15 -O -whole-module-optimization -suppress-warnings Sources/*.swift -o "$app/MacOS/AbViz"
codesign --force --sign - --entitlements Playhead.entitlements --timestamp=none "$target"
codesign --verify --deep --strict "$target"
