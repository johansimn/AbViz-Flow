#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
swiftc -suppress-warnings -O -swift-version 5 -target arm64-apple-macos15 Sources/{Response,Analysis,Decoder,Movie,Cursors,Hand,Pleats,Score,FlowRail}.swift Tools/Preview.swift -o build/preview
build/preview test
if [ -n "${1:-}" ];then
 build/preview | "${ABVIZ_FFMPEG:-ffmpeg}" -nostdin -v error -f rawvideo -pix_fmt bgra -s 1920x1080 -r 60 -i - -i "Assets/Side A.wav" -t 30 -c:v libx264 -crf 15 -preset fast -threads 5 -pix_fmt yuv420p -c:a aac -b:a 256k -movflags +faststart -shortest -n "$1"
fi
