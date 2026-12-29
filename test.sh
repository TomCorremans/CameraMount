#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
clang -Wall -Wextra -fobjc-arc -framework Foundation Model.m Volume.m VolumeTest.m -o "$tmp/volume-test"
"$tmp/volume-test"
if [[ "${1:-}" == "--mount" ]]; then
    clang -Wall -Wextra -fobjc-arc -framework Cocoa -framework ImageCaptureCore \
        Disk.m Server.m Volume.m MountTest.m -o "$tmp/mount-test"
    "$tmp/mount-test"
fi
clang -Wall -Wextra -Wno-unused-parameter -fobjc-arc -framework Cocoa -framework ImageCaptureCore \
    Camera.m Model.m CatalogTest.m -o "$tmp/catalog-test"
"$tmp/catalog-test"
