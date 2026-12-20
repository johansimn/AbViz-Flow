#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${ABVIZ_BUILD_DIR:-build}"
[[ "$build" = /* ]] || build="$PWD/mac/$build"
ABVIZ_BUILD_DIR="$build" bash mac/build.sh
base="$(mktemp -d "$PWD/mac/build/package.XXXXXXXX")"
dest="$base/AbViz Flow"
mkdir -p "$dest/Source"
ditto "$build/AbViz Flow.app" "$dest/AbViz Flow.app"
cp mac/README.md "$dest/"
cp -R mac/{Sources,Assets,Tests,Tools,Playhead.entitlements,Info.plist,build.sh} "$dest/Source/"
ditto -c -k --norsrc --keepParent "$dest" "$base/AbViz-Flow.zip"
unzip -tq "$base/AbViz-Flow.zip"
codesign --verify --deep --strict "$dest/AbViz Flow.app"
mv "$base/AbViz-Flow.zip" web/AbViz-Flow.zip
