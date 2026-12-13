#!/bin/sh
# Builds the Qt 5 and Qt 6 platform plugins apps use (ubuntumirclient, from qtubuntu-android and
# qtubuntu-qt6) with this directory's patch, for the rootfs overlay:
#   boot/ut-init/rootfs-overlay/usr/lib/stone/qtubuntu/qt5/libqpa-ubuntumirclient.so
#   boot/ut-init/rootfs-overlay/usr/lib/stone/qtubuntu/qt6/libqpa-ubuntumirclient.so
# display-setup.sh bind-mounts each over the packaged plugin when that is the exact build the
# patch was made for. Without the patch every app takes its screen for 60 Hz: on the 120 Hz panel
# its animations run at twice their speed, and a refresh rate change never reaches it
# (docs/roadmap-release.md, item 21).
#
#   sh tools/qtubuntu/build.sh            # patched, installed into the overlay
#   NOPATCH=1 sh tools/qtubuntu/build.sh  # unpatched, left in $WORK only
#
# From giuliac-ut's tools/qtubuntu/build.sh (the same maintainer's OnePlus Ace 5 port, where the
# patch was written and tested); paths and names changed. qtubuntu at the commit the packaged
# qtubuntu-android and qtubuntu-qt6 0.66~20260611093408.21~b4f0209 were built from, cross-built
# for Ubuntu 24.04 arm64 against the UBports 24.04-2.x libraries in Docker (no root, no qemu), as
# debian/rules builds them: the Qt 5 plugin with Debian's cross qmake, the Qt 6 one with CMake and
# Debian's compiler flags, both with PLATFORM_API_TOUCH. The image builds on tools/biometryd's,
# which this script builds first if it is missing.
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
REPO=https://gitlab.com/ubports/development/core/qtubuntu.git
COMMIT=b4f0209c3d7dd59c66755927418a544722850824
WORK=${WORK:-$ROOT/out/qtubuntu-build}
OUT=$ROOT/boot/ut-init/rootfs-overlay/usr/lib/stone/qtubuntu
IMAGE=stone-qtubuntu-cross

rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"
if [ -z "${NOPATCH:-}" ]; then
    git -C "$WORK/src" -c user.name=stone -c user.email=stone@localhost am -q "$HERE"/qtubuntu-*.patch
fi
cp "$ROOT/tools/biometryd/aarch64.cmake" "$WORK/"
docker image inspect stone-biometryd-cross >/dev/null 2>&1 ||
    docker build -q -t stone-biometryd-cross "$ROOT/tools/biometryd" >/dev/null
docker build -q -t "$IMAGE" "$HERE" >/dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$WORK:/w" "$IMAGE" sh -c '
    set -e
    mkdir -p /w/build
    cd /w/build
    aarch64-linux-gnu-qmake "QMAKE_CXXFLAGS=-DPLATFORM_API_TOUCH" /w/src/qtubuntu.pro >/w/qmake.log 2>&1 ||
        { cat /w/qmake.log; exit 1; }
    make -j"$(nproc)" >/w/make.log 2>&1 || { tail -40 /w/make.log; exit 1; }
    aarch64-linux-gnu-strip -o /w/libqpa-ubuntumirclient.so src/ubuntumirclient/libqpa-ubuntumirclient.so
    # Qt 6: the host Qt (QT_HOST_PATH) gives the tools, the arm64 Qt the libraries; the flags
    # taken in the source tree, as dpkg-buildpackage does (source paths recorded as ".")
    cd /w/src
    export DEB_BUILD_MAINT_OPTIONS=hardening=+all DEB_HOST_ARCH=arm64
    export CFLAGS="$(dpkg-buildflags --get CFLAGS 2>/dev/null)" CXXFLAGS="$(dpkg-buildflags --get CXXFLAGS 2>/dev/null)" \
        CPPFLAGS="$(dpkg-buildflags --get CPPFLAGS 2>/dev/null)" LDFLAGS="$(dpkg-buildflags --get LDFLAGS 2>/dev/null)"
    mkdir -p /w/build-qt6
    cd /w/build-qt6
    cmake /w/src -DCMAKE_TOOLCHAIN_FILE=/w/aarch64.cmake -DCMAKE_BUILD_TYPE=None \
        -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
        -DQT_HOST_PATH=/usr -DQT_HOST_PATH_CMAKE_DIR=/usr/lib/x86_64-linux-gnu/cmake \
        -DPLATFORM_API_TOUCH=ON >/w/cmake-qt6.log 2>&1 || { tail -40 /w/cmake-qt6.log; exit 1; }
    make -j"$(nproc)" >/w/make-qt6.log 2>&1 || { tail -40 /w/make-qt6.log; exit 1; }
    aarch64-linux-gnu-strip -o /w/libqpa-ubuntumirclient-qt6.so \
        "$(find . -name libqpa-ubuntumirclient.so -type f | head -n1)"
'
sha256sum "$WORK/libqpa-ubuntumirclient.so" "$WORK/libqpa-ubuntumirclient-qt6.so"
if [ -z "${NOPATCH:-}" ]; then
    mkdir -p "$OUT/qt5" "$OUT/qt6"
    install -m 644 "$WORK/libqpa-ubuntumirclient.so" "$OUT/qt5/libqpa-ubuntumirclient.so"
    install -m 644 "$WORK/libqpa-ubuntumirclient-qt6.so" "$OUT/qt6/libqpa-ubuntumirclient.so"
fi
