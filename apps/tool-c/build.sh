#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
OUT="${1:-$PWD/build/Clipart Studio.app}"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" .build/swift-cache
EXTRA_FLAGS=()
# Some upgraded Command Line Tools installations retain a duplicate 2023 module
# map. Hide only that stale map inside this build's virtual filesystem; do not
# edit the system toolchain.
TOOLCHAIN_INCLUDE="$(xcrun --find swiftc)"
TOOLCHAIN_INCLUDE="${TOOLCHAIN_INCLUDE:h:h}/include/swift"
if test -f "$TOOLCHAIN_INCLUDE/module.modulemap" && test -f "$TOOLCHAIN_INCLUDE/bridging.modulemap"; then
  : > .build/empty.modulemap
  python3 - "$TOOLCHAIN_INCLUDE/module.modulemap" "$(pwd)/.build" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[2]).resolve()
(root / 'toolchain-overlay.json').write_text(json.dumps({'version': 0, 'roots': [{'type': 'file', 'name': sys.argv[1], 'external-contents': str(root / 'empty.modulemap')}]}))
PY
  EXTRA_FLAGS=(-vfsoverlay "$(pwd)/.build/toolchain-overlay.json" -Xcc -ivfsoverlay -Xcc "$(pwd)/.build/toolchain-overlay.json")
fi
xcrun clang -fobjc-arc -mmacosx-version-min=14.0 -arch arm64 -c VisionBridge.m -o .build/VisionBridge.o
xcrun clang -fobjc-arc -mmacosx-version-min=14.0 -arch arm64 -c MovieBridge.m -o .build/MovieBridge.o
xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 -module-cache-path .build/swift-cache "${EXTRA_FLAGS[@]}" -import-objc-header VisionBridge.h Settings.swift Engine.swift AIWorker.swift ProductInfo.swift Collage.swift CoverArtwork.swift DesignLibrary.swift CoverEditor.swift CoverInspector.swift DetailPages.swift DetailEditor.swift SalesArtwork.swift SalesExporter.swift DeliveryPDF.swift Studio.swift Main.swift Tests.swift DetailTests.swift .build/VisionBridge.o .build/MovieBridge.o -o "$OUT/Contents/MacOS/ClipartStudio" -framework AppKit -framework SwiftUI -framework Vision -framework CoreImage -framework ImageIO -framework UniformTypeIdentifiers -framework AVFoundation -framework CoreMedia -framework CoreVideo
cat > "$OUT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ClipartStudio</string>
<key>CFBundleIdentifier</key><string>com.local.clipartstudio.v21</string>
<key>CFBundleName</key><string>Clipart Studio</string>
<key>CFBundleDisplayName</key><string>Clipart Studio</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.1</string>
<key>CFBundleVersion</key><string>14</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
</dict></plist>
PLIST
if test -f AppIcon.icns; then cp AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"; fi
/usr/bin/ditto Assets "$OUT/Contents/Resources/Assets"
/usr/bin/codesign --force --sign - "$OUT"
echo "Built: $OUT"
