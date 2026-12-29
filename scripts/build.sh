#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-Camera Mount.app}"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/AppIcon.iconset"
cp src/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/LICENSE"
clang -Wall -O2 -fobjc-arc -framework Cocoa scripts/packaging/Icon.m -o "$tmp/icon"
"$tmp/icon" "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
clang -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -Wall -Wextra -Wno-unused-parameter -fobjc-arc -O2 \
  -framework Cocoa -framework ImageCaptureCore -framework ServiceManagement \
  src/Main.m src/Updates.m src/Model.m src/Camera.m src/Disk.m src/Server.m src/Volume.m -o "$app/Contents/MacOS/CameraMount"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
