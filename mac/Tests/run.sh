#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/modules
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
swiftc -O -swift-version 5 -suppress-warnings -target arm64-apple-macos15 Sources/DeckLink.swift Tests/DeckLinkTests.swift -o build/deckTest
build/deckTest
swiftc -swift-version 5 -target arm64-apple-macos15 Sources/{Response,DeckLink,LiveClock,Mirror}.swift Tests/Sync.swift -o build/sync
build/sync
swiftc -O -swift-version 5 -suppress-warnings -target arm64-apple-macos15 Sources/{Response,Analysis}.swift Tests/Grid.swift -o build/grid
build/grid
swiftc -swift-version 5 -suppress-warnings -target arm64-apple-macos15 Sources/{Response,LiveMeter,PlaybackTitle,Player,DeckLink,LiveClock,Mirror,Analysis,Decoder,Movie,Cursors,Hand,Pleats,Score,FlowRail}.swift Tests/Follow.swift -o build/follow
build/follow
bash Tools/preview.sh
swiftc -O -swift-version 5 -suppress-warnings -target arm64-apple-macos15 Sources/{Response,LiveMeter,DeckLink,Analysis,Cursors,Hand,Pleats,Score,FlowRail}.swift Tests/Levels.swift -o build/levels
build/levels
