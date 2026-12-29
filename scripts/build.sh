#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-Camera Mount.app}"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/AppIcon.iconset"
./scripts/mtp.sh
mkdir -p "$app/Contents/Frameworks"
for lib in libusb libmtp; do
    cp "build/mtp/$lib.dylib" "$app/Contents/Frameworks/"
    cp build/mtp/"$lib"-*/COPYING "$app/Contents/Resources/$lib-LICENSE"
    codesign --force --sign - "$app/Contents/Frameworks/$lib.dylib"
done
mkdir -p "$app/Contents/Resources/LibrarySources"
cp build/mtp/libusb-1.0.30.tar.bz2 build/mtp/libmtp-1.1.23.tar.gz scripts/mtp.sh "$app/Contents/Resources/LibrarySources/"
cp src/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/LICENSE"
clang -Wall -O2 -fobjc-arc -framework Cocoa scripts/packaging/Icon.m -o "$tmp/icon"
"$tmp/icon" "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
clang -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -Wall -Wextra -Wno-unused-parameter -fobjc-arc -O2 \
  -framework Cocoa -framework ImageCaptureCore -framework ServiceManagement \
  -Ibuild/mtp/libmtp-1.1.23/src -Ibuild/mtp/libusb-1.0.30/libusb -Lbuild/mtp -lmtp -lusb \
  -Wl,-rpath,@executable_path/../Frameworks src/MTP.m src/Main.m src/Updates.m src/Model.m src/Camera.m src/Disk.m src/Server.m src/Volume.m -o "$app/Contents/MacOS/CameraMount"
codesign --force --sign - "$app"
codesign --verify --deep --strict --all-architectures "$app"
