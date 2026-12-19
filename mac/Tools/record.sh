#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
FF="${ABVIZ_FFMPEG:-ffmpeg}"
mkdir -p build/modules build/gallery
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
swiftc -suppress-warnings -O -swift-version 5 -target arm64-apple-macos15 Sources/{Response,Analysis,Decoder,Movie,Cursors,Hand,Pleats,Score,FlowRail}.swift Tools/Preview.swift -o build/playback
for mode in wash score flourish;do
  case "$mode" in
    wash) start=0; width=960 ;;
    score) start=15; width=600 ;;
    flourish) start=7.5; width=600 ;;
  esac
  build/playback "$mode" | "$FF" -nostdin -loglevel error -f rawvideo -pix_fmt bgra -s 1920x1080 -r 60 -i - \
    -ss "$start" -i "Assets/Side A.wav" -t 7.5 -map 0:v -map 1:a -map_metadata -1 -movflags +faststart \
    -c:v libx264 -preset fast -threads 4 -crf 16 -pix_fmt yuv420p -c:a aac -b:a 224k "build/gallery/$mode.mp4"
  "$FF" -nostdin -loglevel error -ss 1.875 -i "build/gallery/$mode.mp4" -t 3.75 -an \
    -vf "fps=24,scale=$width:-2:flags=lanczos" -c:v libwebp_anim -quality 84 -compression_level 4 -loop 0 "build/gallery/$mode.webp"
  ls -lh build/gallery/$mode.*
done
