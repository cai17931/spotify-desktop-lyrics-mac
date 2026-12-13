#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/Lyrics.iconset dist
APP="dist/Spotify Lyrics.app"
mkdir -p "$APP/Contents/"{MacOS,Resources}
swift Tools/Icon.swift .build/Lyrics.iconset
iconutil -c icns .build/Lyrics.iconset -o "$APP/Contents/Resources/Lyrics.icns"
cp Resources/Info.plist "$APP/Contents/"
cp -R Resources/*.lproj LICENSE "$APP/Contents/Resources/"
plutil -lint "$APP/Contents/Info.plist" Resources/*.lproj/InfoPlist.strings
for arch in arm64 x86_64; do
    swiftc -swift-version 5 -target "$arch-apple-macos13.0" -O -whole-module-optimization Sources/*.swift -o ".build/SpotifyLyrics-$arch"
done
lipo -create .build/SpotifyLyrics-{arm64,x86_64} -output "$APP/Contents/MacOS/SpotifyLyrics"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" dist/SpotifyLyrics-Mac.zip
