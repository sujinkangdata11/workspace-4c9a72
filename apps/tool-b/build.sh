#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
app="${1:-$PWD/build/핑크크리스마스 목업 스튜디오.app}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp studio.html Studio.icns "$app/Contents/Resources/"
xcrun clang -fobjc-arc -mmacosx-version-min=13.0 -arch arm64 main.m -o "$app/Contents/MacOS/Studio" -framework Cocoa -framework WebKit -framework AVFoundation -framework CoreImage -framework ImageIO -framework UniformTypeIdentifiers -framework CoreMedia -framework CoreVideo
codesign --force --sign - "$app"
echo "Built: $app"
