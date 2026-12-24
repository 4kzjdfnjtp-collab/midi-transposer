#!/bin/bash
# 使い方: ./build.sh [バージョン]   → build/MIDI-Transposer.zip ができる
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-1.0.0}"
APP="build/MIDI Transposer.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS"

swiftc Sources/Engine.swift Tests/main.swift -o build/tests
./build/tests

for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -swift-version 5 -module-name MIDITransposer \
    -target "$ARCH-apple-macos12.0" Sources/*.swift -o "build/app-$ARCH"
done
lipo -create build/app-arm64 build/app-x86_64 -output "$APP/Contents/MacOS/MIDITransposer"

sed "s/__VERSION__/$VERSION/g" Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
ditto -c -k --keepParent "$APP" build/MIDI-Transposer.zip
