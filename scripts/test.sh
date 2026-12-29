#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
clang -Isrc -Wall -Wextra -fobjc-arc -framework Foundation src/Model.m src/Volume.m tests/VolumeTest.m -o "$tmp/volume-test"
"$tmp/volume-test"
if [[ "${1:-}" == "--mount" ]]; then
    clang -Isrc -Wall -Wextra -fobjc-arc -framework Cocoa -framework ImageCaptureCore \
        src/Disk.m src/Server.m src/Volume.m tests/MountTest.m -o "$tmp/mount-test"
    "$tmp/mount-test"
fi
clang -Isrc -Wall -Wextra -Wno-unused-parameter -fobjc-arc -framework Cocoa -framework ImageCaptureCore \
    src/Camera.m src/Model.m tests/CatalogTest.m -o "$tmp/catalog-test"
"$tmp/catalog-test"
clang -Isrc -Wall -Wextra -fobjc-arc -framework Foundation src/Updates.m tests/UpdatesTest.m -o "$tmp/updates-test"
"$tmp/updates-test"
if [[ "${1:-}" == "--mtp" || "${1:-}" == "--mount" ]]; then
    ./scripts/mtp.sh
    clang -Isrc -Wall -Wextra -Wno-unused-parameter -fobjc-arc -framework Cocoa -framework ImageCaptureCore \
        -Ibuild/mtp/libmtp-1.1.23/src -Ibuild/mtp/libusb-1.0.30/libusb -Lbuild/mtp -lmtp -lusb \
        -Wl,-rpath,"$PWD/build/mtp" src/Disk.m src/Server.m src/Volume.m src/MTP.m tests/MTPTest.m -o "$tmp/mtp-test"
    "$tmp/mtp-test" "$1"
fi
