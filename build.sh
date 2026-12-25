#!/bin/bash
# 使い方: ./build.sh [バージョン]   → build/MIDI-Transposer.zip ができる
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-1.0.0}"
APP="build/MIDI Transposer.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset

swiftc Sources/Engine.swift Tests/main.swift -o build/tests
./build/tests

for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -swift-version 5 -module-name MIDITransposer \
    -target "$ARCH-apple-macos12.0" Sources/*.swift -o "build/app-$ARCH"
done
lipo -create build/app-arm64 build/app-x86_64 -output "$APP/Contents/MacOS/MIDITransposer"

for SIZE in 16 32 128 256 512; do
  sips -z $SIZE $SIZE icon.png --out "build/AppIcon.iconset/icon_${SIZE}x${SIZE}.png" >/dev/null
  sips -z $((SIZE * 2)) $((SIZE * 2)) icon.png --out "build/AppIcon.iconset/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

sed "s/__VERSION__/$VERSION/g" Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
ditto -c -k --keepParent "$APP" build/MIDI-Transposer.zip
