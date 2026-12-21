#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
app="${1:-$PWD/build/Curate.app}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp Curate.icns "$app/Contents/Resources/"
mkdir -p .build/swift-cache
extra=()
toolchain_include="$(xcrun --find swiftc)"
toolchain_include="${toolchain_include:h:h}/include/swift"
if test -f "$toolchain_include/module.modulemap" && test -f "$toolchain_include/bridging.modulemap"; then
  : > .build/empty.modulemap
  python3 - "$toolchain_include/module.modulemap" "$PWD/.build" <<'PYTHON'
import json, pathlib, sys
root = pathlib.Path(sys.argv[2]).resolve()
(root / 'toolchain-overlay.json').write_text(json.dumps({'version': 0, 'roots': [{'type': 'file', 'name': sys.argv[1], 'external-contents': str(root / 'empty.modulemap')}]}))
PYTHON
  extra=(-vfsoverlay "$PWD/.build/toolchain-overlay.json" -Xcc -ivfsoverlay -Xcc "$PWD/.build/toolchain-overlay.json")
fi
xcrun swiftc -module-cache-path "$PWD/.build/swift-cache" "${extra[@]}" -O -whole-module-optimization -swift-version 5 -target arm64-apple-macosx13.0 Source/Core.swift Source/App.swift Source/Filmstrip.swift Source/InputFocus.swift -o "$app/Contents/MacOS/Curate" -framework SwiftUI -framework AppKit -framework ImageIO -framework CryptoKit
codesign --force --sign - "$app"
echo "Built: $app"
