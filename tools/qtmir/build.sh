#!/bin/sh
# Builds two of qtmir's files that Lomiri loads, with this directory's patches,
# for the rootfs overlay (boot/ut-init/rootfs-overlay/usr/lib/stone/qtmir/).
# display-setup.sh bind-mounts each over the packaged one when that is the
# exact build these patches were made for:
# - the QtMir.Application QML plugin (libqtmirapplicationplugin.so, from
#   qml-module-qtmir0.1), patches 0001 and 0002: Lomiri with Wine's windows
#   (docs/roadmap-release.md, item 20);
# - qtmir's server library (libqt5mir1server.so.1, from libqt5mir1server1,
#   with the window management policy), patches 0003 and 0004 (from
#   giuliac-ut, item 21): Lomiri no longer aborts when a window that minimized
#   itself is activated, and the shell's first state for a new window no
#   longer undoes a fullscreen its client set itself.
#
#   sh tools/qtmir/build.sh            # patched, installed into the overlay
#   NOPATCH=1 sh tools/qtmir/build.sh  # unpatched, left in $WORK only
#   REF=/path/libqt5mir1server.so.1 sh tools/qtmir/build.sh
#                                      # also compares the server library's
#                                      # exported symbols, needed libraries
#                                      # and soname with REF (the packaged one)
#
# qtmir at the commit of the installed package
# (0.7.2+0~20260902145802.6+ubports24.04.2~1.gbp418ba7), cross-built for
# Ubuntu 24.04 arm64 against the UBports 24.04-2.x libraries in Docker
# (no root, no qemu), with Debian's build flags.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/qtmir.git
COMMIT=418ba72318961b9a6341c0ee9d81802ef0b61ca3
WORK=${WORK:-$ROOT/out/qtmir-build}
OUT=$ROOT/boot/ut-init/rootfs-overlay/usr/lib/stone/qtmir
IMAGE=stone-qtmir-cross

rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
if [ -z "${NOPATCH:-}" ]; then
    git -C "$WORK/src" -c user.name=stone -c user.email=stone@localhost am -q "$HERE"/qtmir-*.patch
fi

docker build -q -t "$IMAGE" "$HERE" >/dev/null
mkdir -p "$WORK/build"
cp "$HERE/aarch64.cmake" "$WORK/"
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
    set -e
    export DEB_BUILD_MAINT_OPTIONS=hardening=+all
    eval "$(dpkg-architecture -aarm64 -c dpkg-buildflags --export=sh 2>/dev/null)"
    export CFLAGS="$CFLAGS $CPPFLAGS" CXXFLAGS="$CXXFLAGS $CPPFLAGS"
    cd /w/build
    cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None \
        -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
        -DPKG_CONFIG_EXECUTABLE=/usr/bin/aarch64-linux-gnu-pkg-config \
        -DWITH_CONTENTHUB=ON -DWerror=ON -DNO_TESTS=ON >/w/cmake.log
    make -j"$(nproc)" qtmirapplicationplugin qtmirserver >/w/make.log
    aarch64-linux-gnu-strip --strip-unneeded -o /w/libqtmirapplicationplugin.so \
        src/modules/QtMir/Application/libqtmirapplicationplugin.so
    lib=$(find . -name "libqt5mir1server.so.1" | head -n 1)
    aarch64-linux-gnu-strip --strip-unneeded -o /w/libqt5mir1server.so.1 "$(readlink -f "$lib")"
'
sha256sum "$WORK/libqtmirapplicationplugin.so" "$WORK/libqt5mir1server.so.1"
if [ -n "${REF:-}" ]; then
    LIB="$WORK/libqt5mir1server.so.1"
    syms() { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
    dyn() { readelf -d "$1" | grep -E 'NEEDED|SONAME' | awk '{print $NF}'; }
    syms "$REF" >"$WORK/ref.syms"; syms "$LIB" >"$WORK/new.syms"
    dyn "$REF" >"$WORK/ref.dyn"; dyn "$LIB" >"$WORK/new.dyn"
    echo "exported symbols: $(wc -l <"$WORK/ref.syms") in the reference, $(wc -l <"$WORK/new.syms") in the build"
    if ! diff "$WORK/ref.syms" "$WORK/new.syms" >"$WORK/syms.diff" || ! diff "$WORK/ref.dyn" "$WORK/new.dyn"; then
        head -20 "$WORK/syms.diff"
        echo "the build does not match the reference" >&2
        exit 1
    fi
    echo "symbols, needed libraries and soname match the reference"
fi
if [ -z "${NOPATCH:-}" ]; then
    mkdir -p "$OUT"
    install -m 644 "$WORK/libqtmirapplicationplugin.so" "$OUT/libqtmirapplicationplugin.so"
    install -m 644 "$WORK/libqt5mir1server.so.1" "$OUT/libqt5mir1server.so.1"
fi
