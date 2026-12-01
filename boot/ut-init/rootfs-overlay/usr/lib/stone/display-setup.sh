#!/bin/sh
# Smooth 120 Hz on stone; runs before lightdm (stone-display-setup.service).
#
# 1. lomiri-system-compositor (Mir's android2 platform, real_hwc2_wrapper.cpp,
#    RealHwc2Wrapper::set()) blocks after every HWC present until the
#    *previous* frame's present fence signals ("FIXME: is needed at all?").
#    Qualcomm's composer signals it a vsync late, so every frame costs two
#    vsyncs: 60 Hz on the 120 Hz panel. A copy of graphics-android2.so.16 with
#    that sync_wait() timeout changed from -1 to 0 (one instruction) is
#    bind-mounted over the original. Back pressure still comes from Mir's
#    three framebuffers, each guarded by the present fence of the frame after
#    it. Only done when the installed file is the exact build the patch was
#    made for; any other build (package update) is left alone and logged.
# 2. GPU: msm-adreno-tz sees the GPU ~60% busy while Lomiri scrolls (CPU, GPU
#    and the system compositor work one after another) and keeps it at its
#    lowest clock, 266 MHz, which takes ~16 ms per frame. mod_percent=200 makes
#    it count busy time double, so it ramps under that load and still drops
#    back when idle. (On Android, the QTI perf HAL raises the floors on touch.)
# 3. Refresh rate: if /etc/stone/refresh-rate says 60, switch the panel to its
#    60 Hz mode before the system compositor starts (Mir reads the rate once,
#    at start, and paces all clients by it). Default: 120 Hz.
# 4. System Settings > Brightness gets a "Refresh rate" section: a copy of the
#    stock page with a Loader for /usr/share/stone/settings/RefreshRate.qml is
#    bind-mounted over it, only when the stock page is the exact version the
#    copy was made from (otherwise the page is left alone and logged).
# 5. Lomiri's QtMir.Application plugin (qml-module-qtmir0.1): a build with
#    tools/qtmir's two patches is bind-mounted over the packaged one, only when
#    that is the exact build the patches were made for. Without them Lomiri
#    deletes and rebinds textures Mir owns; with Wine's windows the screen
#    flashes to the wallpaper and Lomiri crashes (docs/roadmap-release.md,
#    item 20). Lomiri starts after lightdm, so after this.
LIB=/usr/lib/aarch64-linux-gnu/mir1/server-platform/graphics-android2.so.16
STOCK_SHA=146cf674cde6fe8590f8150b0f7120a17083e7ef32724be38f7752b30dbdb18b
PATCHED_SHA=bc58bdfd7c258787d2291f489d08dfa7fa973356283147cdabcbf6c70e07347d
PATCH_OFFSET=247860          # 0x3c834: mov w1,#-1 (01 00 80 12) -> mov w1,#0 (01 00 80 52)
RUN=/run/stone-display
GPU=/sys/class/kgsl/kgsl-3d0/devfreq
RATE_FILE=/etc/stone/refresh-rate
PAGE=/usr/share/lomiri-system-settings/qml-plugins/brightness/PageComponent.qml
PAGE_STOCK_SHA=c7bd6ca81f0743aea02538ff33ba9b2ec6b25db5cc96d5b565b3485312404c42
PAGE_COPY=/usr/share/stone/settings/brightness-PageComponent.qml
QTMIR=/usr/lib/aarch64-linux-gnu/qt5/qml/QtMir.0.1/Application/libqtmirapplicationplugin.so
QTMIR_STOCK_SHA=0bca91be435c6fb754ceeea0dfc59f5c12cc1878367261c76c7d803891074516
QTMIR_COPY=/usr/lib/stone/qtmir/libqtmirapplicationplugin.so
QTMIR_COPY_SHA=9f37c44d4ea6f0fd0d2e4152d6a2b00d1db3d9f369a020f3114769f8ecd66fba

log() { echo "stone-display-setup: $*"; }

patch_compositor() {
    if mountpoint -q "$LIB"; then
        log "compositor: already patched"
        return
    fi
    sum=$(sha256sum < "$LIB" | cut -d' ' -f1)
    if [ "$sum" != "$STOCK_SHA" ]; then
        log "compositor: $LIB is not the build the patch was made for ($sum); left alone, 60 Hz frame pacing"
        return
    fi
    mkdir -p "$RUN"
    # Build the copy under a new name and rename it into place: when this
    # runs again after a dpkg run, the running compositor still has the old
    # copy mapped, and rewriting that file in place crashes it.
    new="$RUN/graphics-android2.so.16.new"
    cp "$LIB" "$new"
    printf '\001\000\200\122' | dd of="$new" bs=1 seek=$PATCH_OFFSET conv=notrunc status=none
    if [ "$(sha256sum < "$new" | cut -d' ' -f1)" != "$PATCHED_SHA" ]; then
        log "compositor: patched copy has the wrong checksum; not used"
        rm -f "$new"
        return
    fi
    mv -f "$new" "$RUN/graphics-android2.so.16"
    mount --bind "$RUN/graphics-android2.so.16" "$LIB" && log "compositor: present-fence wait removed"
}

gpu_governor() {
    i=0
    while [ ! -w "$GPU/mod_percent" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
    if echo 200 > "$GPU/mod_percent" 2>/dev/null; then
        log "gpu: msm-adreno-tz mod_percent=200"
    else
        log "gpu: $GPU/mod_percent not available"
    fi
}

refresh_rate() {
    rate=$(cat "$RATE_FILE" 2>/dev/null)
    [ "$rate" = 60 ] || return 0
    # The composer comes up with the Android container; give it 30 s.
    i=0
    while [ $i -lt 60 ]; do
        if python3 -I /usr/lib/stone/display-mode.py set 60 >/dev/null 2>&1; then
            log "refresh rate: 60 Hz ($RATE_FILE)"
            return
        fi
        sleep 0.5; i=$((i + 1))
    done
    log "refresh rate: display config service not available; staying at 120 Hz"
}

settings_page() {
    if mountpoint -q "$PAGE"; then
        log "settings: brightness page already replaced"
        return
    fi
    sum=$(sha256sum < "$PAGE" | cut -d' ' -f1)
    if [ "$sum" != "$PAGE_STOCK_SHA" ]; then
        log "settings: $PAGE is not the version the copy was made from ($sum); no refresh rate section"
        return
    fi
    mount --bind "$PAGE_COPY" "$PAGE" && log "settings: refresh rate section added to Brightness"
}

qtmir_plugin() {
    if mountpoint -q "$QTMIR"; then
        log "qtmir: patched plugin already in place"
        return
    fi
    sum=$(sha256sum < "$QTMIR" | cut -d' ' -f1)
    if [ "$sum" != "$QTMIR_STOCK_SHA" ]; then
        log "qtmir: $QTMIR is not the build the patches were made for ($sum); left alone"
        return
    fi
    if [ "$(sha256sum < "$QTMIR_COPY" | cut -d' ' -f1)" != "$QTMIR_COPY_SHA" ]; then
        log "qtmir: $QTMIR_COPY has the wrong checksum; not used"
        return
    fi
    mount --bind "$QTMIR_COPY" "$QTMIR" && log "qtmir: texture ownership fixes in place"
}

# dpkg replaces a file by renaming a new one over it, and a rename onto a
# mount point fails (EBUSY): with these bind mounts in place, an upgrade of
# mir1-platform-graphics-android2-16, lomiri-system-settings or
# qml-module-qtmir0.1 would abort.
# /etc/apt/apt.conf.d/99stone-update-fixups calls "unmount" before dpkg runs
# and "mounts" afterwards, which binds the copies again only when the newly
# installed files are still the builds they were made from. The running
# compositor and Settings keep what they loaded until they restart.
unmount() {
    for f in "$LIB" "$PAGE" "$QTMIR"; do
        while mountpoint -q "$f"; do
            umount -l "$f" && log "unmounted the copy over $f"
        done
    done
}

case "${1:-boot}" in
boot)
    patch_compositor
    gpu_governor
    refresh_rate
    settings_page
    qtmir_plugin
    ;;
mounts)
    patch_compositor
    settings_page
    qtmir_plugin
    ;;
unmount)
    unmount
    ;;
*)
    echo "usage: $0 [boot|mounts|unmount]" >&2
    exit 1
    ;;
esac
exit 0
