#!/bin/sh
# Live test of the live refresh rate switch and of apps at the panel's real rate
# (docs/roadmap-release.md, item 21), before they go into a boot image.
#
#   sh tools/phone-debug/stone-refresh-live-test.sh bundle       (on the PC: makes the bundle)
#   adb push out/stone-refresh-live.tar /home/phablet/
#   adb push tools/phone-debug/stone-refresh-live-test.sh /home/phablet/
#   adb shell -t 'sudo sh /home/phablet/stone-refresh-live-test.sh install'
#   adb shell 'sh /home/phablet/stone-refresh-live-test.sh status'        any time
#   adb shell 'sh /home/phablet/stone-refresh-live-test.sh set 60'        or 120 (as phablet)
#   adb shell 'sh /home/phablet/stone-refresh-live-test.sh anim [S]'      a Qt 5 test app, S s
#   adb shell -t 'sudo sh /home/phablet/stone-refresh-live-test.sh wake [N]'   N wakes
#
# install: unpacks the bundle into /run/stone-live (root's) and, each only if
# the installed file is the build the copy was made for:
#   - bind-mounts the two Qt platform plugins (new apps load them);
#   - bind-mounts the new Settings section, its back end and stone-refresh-rate;
#   - installs the D-Bus policy and starts display-service.py as a transient
#     unit (stone-display-live);
#   - stops lightdm, puts the rebuilt Mir module in place of the image's byte
#     patch, and starts lightdm again: Lomiri restarts, open apps close,
#     unlock again.
# A reboot brings back the image's files (the D-Bus policy in /etc stays; the
# next image installs the same file).
LIB=/usr/lib/aarch64-linux-gnu/mir1/server-platform/graphics-android2.so.16
LIB_STOCK=146cf674cde6fe8590f8150b0f7120a17083e7ef32724be38f7752b30dbdb18b
QPA5=/usr/lib/aarch64-linux-gnu/qt5/plugins/platforms/libqpa-ubuntumirclient.so
QPA5_STOCK=af0545bad0f3b815f0ce4a419f8e06ea8799a0f910d588b8a8962ca7ac12a372
QPA6=/usr/lib/aarch64-linux-gnu/qt6/plugins/platforms/libqpa-ubuntumirclient.so
QPA6_STOCK=433aff7edaffb80fba89bd67e9c0362d39c765a0c8cea3337b349e79423d17cf
BUNDLE=/home/phablet/stone-refresh-live.tar
T=/run/stone-live
DEST="io.stone.Display1 /io/stone/Display1 io.stone.Display1"
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus

sha() { sha256sum < "$1" | cut -d' ' -f1; }

# The files, as in the overlay (relative to boot/ut-init/rootfs-overlay)
FILES="usr/lib/stone/mir/graphics-android2.so.16
usr/lib/stone/qtubuntu/qt5/libqpa-ubuntumirclient.so
usr/lib/stone/qtubuntu/qt6/libqpa-ubuntumirclient.so
usr/lib/stone/display-service.py
usr/share/stone/settings/RefreshRate.qml
usr/share/stone/settings/refresh_rate.py
usr/bin/stone-refresh-rate
etc/dbus-1/system.d/io.stone.Display1.conf"

bind_over() {   # bind_over COPY TARGET [STOCK_SHA]
    while mountpoint -q "$2"; do umount -l "$2"; done
    if [ -n "${3:-}" ] && [ "$(sha "$2")" != "$3" ]; then
        echo "$2 is not the build the copy was made for; left alone"
        return 1
    fi
    mount --bind "$1" "$2" && echo "in place: $2"
}

case "${1:-status}" in
bundle)
    ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
    tar -C "$ROOT/boot/ut-init/rootfs-overlay" -cf "$ROOT/out/stone-refresh-live.tar" $FILES \
        -C "$ROOT/tools/phone-debug" anim-speed.qml stone-wake-test.py
    (cd "$ROOT/boot/ut-init/rootfs-overlay" && sha256sum $FILES | cut -c1-16)
    ls -l "$ROOT/out/stone-refresh-live.tar"
    ;;
install)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    [ -f "$BUNDLE" ] || { echo "$BUNDLE missing"; exit 1; }
    rm -rf "$T"; mkdir -p "$T"
    tar -xf "$BUNDLE" -C "$T"
    chmod 755 "$T/usr/bin/stone-refresh-rate"
    # Never leave the phone without a display, even if a step fails.
    trap 'systemctl is-active -q lightdm || systemctl start lightdm' EXIT
    systemctl stop stone-refresh-rate.path 2>/dev/null || true
    bind_over "$T/$(echo "$FILES" | sed -n 2p)" "$QPA5" "$QPA5_STOCK"
    bind_over "$T/$(echo "$FILES" | sed -n 3p)" "$QPA6" "$QPA6_STOCK"
    bind_over "$T/usr/share/stone/settings/RefreshRate.qml" /usr/share/stone/settings/RefreshRate.qml
    bind_over "$T/usr/share/stone/settings/refresh_rate.py" /usr/share/stone/settings/refresh_rate.py
    bind_over "$T/usr/bin/stone-refresh-rate" /usr/bin/stone-refresh-rate
    install -m 644 "$T/etc/dbus-1/system.d/io.stone.Display1.conf" /etc/dbus-1/system.d/
    busctl call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig
    systemctl stop stone-display-live 2>/dev/null || true
    systemctl reset-failed stone-display-live 2>/dev/null || true
    systemd-run --unit=stone-display-live -p Type=dbus -p BusName=io.stone.Display1 \
        /usr/bin/python3 -I "$T/usr/lib/stone/display-service.py"
    # The Mir module: the running compositor keeps it busy, so stop lightdm first
    systemctl stop lightdm
    i=0
    while pgrep -f lomiri-system-compositor >/dev/null && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
    bind_over "$T/usr/lib/stone/mir/graphics-android2.so.16" "$LIB" "$LIB_STOCK" ||
        echo "the compositor keeps the image's module"
    systemctl start lightdm
    sleep 8
    sh "$0" status
    echo "stone-refresh-live-test: done; unlock the phone" > /dev/tty 2>/dev/null || true
    ;;
status)
    for f in "$LIB" "$QPA5" "$QPA6" /usr/share/stone/settings/RefreshRate.qml /usr/bin/stone-refresh-rate; do
        if mountpoint -q "$f"; then m="$(findmnt -no SOURCE "$f" | sed 's/.*\[//; s/\]//')"; else m="(not mounted)"; fi
        echo "$(sha "$f" | cut -c1-8) $f <- $m"
    done
    pid=$(pgrep -f lomiri-system-compositor | head -n 1)
    [ -n "$pid" ] && echo "compositor $pid maps: $(grep -m1 graphics-android2 /proc/$pid/maps | awk '{print $6}')"
    echo "service: $(systemctl is-active stone-display-live)"
    busctl --system get-property $DEST RefreshRates 2>&1
    busctl --system get-property $DEST RefreshRate 2>&1
    echo "panel: $(python3 -I /usr/lib/stone/display-mode.py get 2>&1)"
    echo "system compositor: $(mirout /run/mir_socket 2>/dev/null | grep -oE '[0-9]+x[0-9]+ +[0-9.]+[*]' | head -1)"
    echo "Lomiri: $(mirout /run/user/32011/mir_socket 2>/dev/null | grep -oE '[0-9]+x[0-9]+ +[0-9.]+[*]' | head -1)"
    journalctl -u stone-display-live --no-pager -o cat 2>/dev/null | tail -4
    grep -h 'reading the display configuration\|redraw' /var/log/lightdm/*compositor*.log 2>/dev/null | tail -4
    ;;
set)
    busctl --system call $DEST SetRefreshRate u "${2:?60 or 120}" && sh "$0" status | sed -n '/^panel/,/^Lomiri/p'
    ;;
anim)
    cd "$T" 2>/dev/null || { echo "install first"; exit 1; }
    QT_LOGGING_RULES=qt.scenegraph.general=true GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 \
        QT_QPA_PLATFORM=ubuntumirclient MIR_SOCKET=/run/user/32011/mir_socket QT_SELECT=qt5 \
        timeout "${2:-8}" qmlscene anim-speed.qml 2>&1 | grep -E 'anim-speed|Animation Driver'
    ;;
wake)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    python3 -I "$T/stone-wake-test.py" "${2:-20}"
    ;;
*)
    sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
