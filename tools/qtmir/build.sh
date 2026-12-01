#!/bin/sh
# Builds the QtMir.Application QML plugin (libqtmirapplicationplugin.so, from
# qml-module-qtmir0.1) that Lomiri loads, with this directory's patches, for
# the rootfs overlay (boot/ut-init/rootfs-overlay/usr/lib/stone/qtmir/).
# display-setup.sh bind-mounts it over the packaged plugin when that is the
# exact build these patches were made for. See docs/roadmap-release.md,
# item 20.
#
#   sh tools/qtmir/build.sh            # patched, installed into the overlay
#   NOPATCH=1 sh tools/qtmir/build.sh  # unpatched, left in $WORK only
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
    make -j"$(nproc)" qtmirapplicationplugin >/w/make.log
    aarch64-linux-gnu-strip --strip-unneeded -o /w/libqtmirapplicationplugin.so \
        src/modules/QtMir/Application/libqtmirapplicationplugin.so
'
sha256sum "$WORK/libqtmirapplicationplugin.so"
if [ -z "${NOPATCH:-}" ]; then
    mkdir -p "$OUT"
    install -m 644 "$WORK/libqtmirapplicationplugin.so" "$OUT/libqtmirapplicationplugin.so"
fi
