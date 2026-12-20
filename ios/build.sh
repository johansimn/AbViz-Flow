#!/bin/bash
# Builds AbViz Flow for iPhone from the Mac's sources plus ios/Sources.
#   bash ios/build.sh            → build/device/AbViz Flow.app (unsigned: sign it with sign.sh)
#   bash ios/build.sh simulator  → build/simulator/AbViz Flow.app (ad-hoc signed)
# Optional: BUNDLE_ID=com.you.abviz (each Apple ID needs its own) and SPOTIFY_CLIENT_ID=… (your
# Spotify app, with the redirect URI abviz-flow://spotify-callback).
set -euo pipefail
cd "$(dirname "$0")"
kind="${1:-device}"
if [ "$kind" = simulator ]; then sdk=iphonesimulator; target=arm64-apple-ios18.0-simulator; platform=iPhoneSimulator
else sdk=iphoneos; target=arm64-apple-ios18.0; platform=iPhoneOS; fi
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
app="build/$kind/AbViz Flow.app"
rm -rf "$app"; mkdir -p "$app" "$CLANG_MODULE_CACHE_PATH" build/icon

# The icon, drawn by the Mac's own Wash pen.
xcrun swiftc -swift-version 5 -target arm64-apple-macos15 ../mac/Sources/{Response,Cursors,Hand,Pleats}.swift Tools/Icon.swift -o build/icon-maker
build/icon-maker build/icon/icon.png
assets=build/icon/Assets.xcassets
rm -rf "$assets"; mkdir -p "$assets/AppIcon.appiconset" "$assets/Paper.colorset"
cp build/icon/icon.png "$assets/AppIcon.appiconset/icon.png"
cat > "$assets/Contents.json" <<'J'
{"info":{"author":"xcode","version":1}}
J
cat > "$assets/AppIcon.appiconset/Contents.json" <<'J'
{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
J
cat > "$assets/Paper.colorset/Contents.json" <<'J'
{"colors":[{"color":{"color-space":"srgb","components":{"red":"0.965","green":"0.957","blue":"0.941","alpha":"1.000"}},"idiom":"universal"}],"info":{"author":"xcode","version":1}}
J
xcrun actool "$assets" --compile "$app" --platform "$(echo $sdk)" --minimum-deployment-target 18.0 \
  --app-icon AppIcon --target-device iphone --output-partial-info-plist build/icon/partial.plist >/dev/null

cp Info.plist "$app/Info.plist"
/usr/libexec/PlistBuddy -c "Merge build/icon/partial.plist" "$app/Info.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms array" -c "Add :CFBundleSupportedPlatforms:0 string $platform" \
  -c "Add :DTPlatformName string $sdk" -c "Add :DTSDKName string $sdk$(xcrun --sdk $sdk --show-sdk-version)" "$app/Info.plist"
if [ -n "${BUNDLE_ID:-}" ]; then /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$app/Info.plist"; fi
if [ -n "${SPOTIFY_CLIENT_ID:-}" ]; then /usr/libexec/PlistBuddy -c "Set :SpotifyClientID $SPOTIFY_CLIENT_ID" "$app/Info.plist"; fi
plutil -convert binary1 "$app/Info.plist"
printf 'APPL????' > "$app/PkgInfo"
cp ../mac/Assets/*.wav "$app/"

xcrun swiftc -swift-version 5 -sdk "$(xcrun --sdk $sdk --show-sdk-path)" -target $target -O -whole-module-optimization -suppress-warnings \
  ../mac/Sources/*.swift Sources/*.swift -o "$app/AbViz"
if [ "$kind" = simulator ]; then codesign --force --sign - --timestamp=none "$app"; fi
echo "Built $app"
