set -e
cd "$(dirname "$0")/.."
mkdir -p build/modules
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
swiftc -suppress-warnings -O -whole-module-optimization -swift-version 5 -target arm64-apple-macos15 Sources/{Response,Analysis,Cursors,Hand,Pleats,Score,FlowRail,FastInk,LiveMeter,DeckLink}.swift Tests/FrameBudget.swift -o build/bench
build/bench "$@"
