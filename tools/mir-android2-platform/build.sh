#!/bin/sh
# Builds Mir's Android platform module (graphics-android2.so.16, from
# mir1-platform-graphics-android2-16) with this directory's patches, for the rootfs overlay
# (boot/ut-init/rootfs-overlay/usr/lib/stone/mir/graphics-android2.so.16). display-setup.sh
# bind-mounts it over the packaged module when that is the exact build the patches were made for.
#
#   sh tools/mir-android2-platform/build.sh            # patched, installed into the overlay
#   NOPATCH=1 sh tools/mir-android2-platform/build.sh  # unpatched, left in $WORK only
#
# The patches, applied in order:
#   0001 the system compositor no longer waits for the previous frame's present fence: 120 Hz
#        instead of 60 (this port's, roadmap-hardware-2.md item 11; mir-android2-platform !21)
#   0002 the display configuration read again when the vsync period changes: a refresh rate
#        switched through the composer reaches Mir, Lomiri and apps (giuliac-ut's 0001)
#   0003 the composer's refresh request answered with a frame, so a switch reaches a still
#        screen; not within 1.5 s of a display power change (giuliac-ut's 0002)
#   0004 one EGLImage per buffer and display, not per GL context: screen capture sessions no
#        longer leak GPU memory (giuliac-ut's 0003)
# docs/roadmap-release.md, item 21. mir-android2-platform at the commit the packaged
# 1.8.0~20260320103600.20~72f96d2 was built from, cross-built for Ubuntu 24.04 arm64 against the
# UBports 24.04-2.x libraries in Docker (no root, no qemu), with Debian's build flags.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/hybris-support/mir-android2-platform.git
COMMIT=72f96d2
WORK=${WORK:-$ROOT/out/mir-android2-platform-build}
OUT=$ROOT/boot/ut-init/rootfs-overlay/usr/lib/stone/mir
IMAGE=stone-mir-android2-cross

rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
if [ -z "${NOPATCH:-}" ]; then
    git -C "$WORK/src" -c user.name=stone -c user.email=stone@localhost am -q "$HERE"/mir-android2-platform-*.patch
fi

docker build -q -t "$IMAGE" "$HERE" >/dev/null
mkdir -p "$WORK/build"
cp "$ROOT/tools/biometryd/aarch64.cmake" "$WORK/"
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
    set -e
    export DEB_BUILD_MAINT_OPTIONS=hardening=+all
    eval "$(dpkg-architecture -aarm64 -c dpkg-buildflags --export=sh 2>/dev/null)"
    export CFLAGS="$CFLAGS $CPPFLAGS" CXXFLAGS="$CXXFLAGS $CPPFLAGS"
    cd /w/build
    cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None \
        -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
        -DPKG_CONFIG_EXECUTABLE=/usr/bin/aarch64-linux-gnu-pkg-config -DMIR_ENABLE_TESTS=OFF >/w/cmake.log
    make -j"$(nproc)" mirplatformgraphicsandroid >/w/make.log 2>&1 || { tail -40 /w/make.log; exit 1; }
    so=$(find . -name "graphics-android2.so.*" -type f | head -n 1)
    aarch64-linux-gnu-strip --strip-unneeded -o /w/graphics-android2.so.16 "$so"
'
sha256sum "$WORK/graphics-android2.so.16"
if [ -z "${NOPATCH:-}" ]; then
    mkdir -p "$OUT"
    install -m 644 "$WORK/graphics-android2.so.16" "$OUT/graphics-android2.so.16"
fi
