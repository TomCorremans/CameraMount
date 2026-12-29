#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v dmgbuild >/dev/null || { echo "Install dmgbuild as described in .github/CONTRIBUTING.md" >&2; exit 1; }
mkdir -p build
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
app="$tmp/Camera Mount.app"
./scripts/build.sh "$app"
lipo "$app/Contents/MacOS/CameraMount" -verify_arch arm64 x86_64
clang -Wall -O2 -fobjc-arc -framework Cocoa scripts/packaging/background.m -o "$tmp/draw"
"$tmp/draw" "$tmp"
dmgbuild -s scripts/packaging/settings.py -D "app=$app" -D "background=$tmp/background.png" \
    "Install Camera Mount" "$tmp/CameraMount.dmg"
hdiutil verify "$tmp/CameraMount.dmg"
# Packaging may change extended attributes after signing. Verify the actual payload.
(
    mount="$tmp/check"
    mkdir "$mount"
    hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mount" "$tmp/CameraMount.dmg"
    trap 'hdiutil detach "$mount"' EXIT
    test "$(readlink "$mount/Applications")" = /Applications
    codesign --verify --deep --all-architectures --strict "$mount/Camera Mount.app"
)
cp "$tmp/CameraMount.dmg" build/CameraMount.dmg
(cd build && shasum -a 256 CameraMount.dmg > CameraMount.dmg.sha256)
