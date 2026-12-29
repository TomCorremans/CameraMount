#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/mtp
cd build/mtp
fetch() {
    if [[ ! -f "$1" ]]; then
        curl --fail --location --retry 3 --proto '=https' "$2" -o "$1.part"
        mv "$1.part" "$1"
    fi
    echo "$3  $1" | shasum -a 256 -c -
}
fetch libusb-1.0.30.tar.bz2 https://github.com/libusb/libusb/releases/download/v1.0.30/libusb-1.0.30.tar.bz2 \
    fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf
fetch libmtp-1.1.23.tar.gz https://downloads.sourceforge.net/project/libmtp/libmtp/1.1.23/libmtp-1.1.23.tar.gz \
    74a2b6e8cb4a0304e95b995496ea3ac644c29371649b892b856e22f12a0bdeed
if [[ -f ready && ready -nt ../../scripts/mtp.sh && -f libmtp.dylib && -f libusb.dylib ]]; then exit 0; fi
out="$PWD"
tar xf libusb-1.0.30.tar.bz2
tar xf libmtp-1.1.23.tar.gz
flags=(-arch x86_64 -arch arm64 -mmacosx-version-min=14.0 -O2 -dynamiclib)
(
    cd libusb-1.0.30
    ./configure > configure.log
    cd libusb
    clang "${flags[@]}" -fvisibility=hidden -I.. -I. core.c descriptor.c hotplug.c io.c strerror.c sync.c \
        os/{threads_posix,events_posix,darwin_usb}.c -framework IOKit -framework CoreFoundation -framework Security \
        -install_name @rpath/libusb.dylib -o "$out/libusb.dylib"
)
(
    cd libmtp-1.1.23
    LIBUSB_CFLAGS=-I../../libusb-1.0.30/libusb LIBUSB_LIBS=-lusb PKG_CONFIG=/usr/bin/true \
        ./configure --disable-mtpz > configure.log
    cd src
    clang "${flags[@]}" -DHAVE_CONFIG_H -I.. -I. -I../../libusb-1.0.30/libusb \
        libmtp.c unicode.c util.c playlist-spl.c ptp.c libusb1-glue.c -liconv -L../.. -lusb \
        -install_name @rpath/libmtp.dylib -o "$out/libmtp.dylib"
)
touch ready
