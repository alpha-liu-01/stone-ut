#!/bin/sh
# Live test of the rebuilt Mir and qtmir server libraries (docs/roadmap-release.md, item 21),
# before they go into a boot image.
#
#   sh tools/phone-debug/stone-mir-server-test.sh bundle    (on the PC: makes the bundle)
#   adb push out/stone-mir-server.tar /home/phablet/
#   adb push tools/phone-debug/stone-mir-server-test.sh /home/phablet/
#   adb shell -t 'sudo sh /home/phablet/stone-mir-server-test.sh install'
#   adb shell 'sh /home/phablet/stone-mir-server-test.sh status'
#
# install: copies both libraries to /run/stone-mir-server, stops lightdm (the system compositor and
# Lomiri both load libmir1server), bind-mounts the copies over the packaged libraries (only if
# those are the builds the patches were made for) and starts lightdm again: open apps close,
# unlock again. Gone after a reboot.
MIR1=/usr/lib/aarch64-linux-gnu/libmir1server.so.53
MIR1_STOCK=86fec11056878dfac0e04d69fc0b256d5e5148392cfa82f564fe53b056ffe863
MIR1_NEW=1a34d94566502b27e2a5d8c46675ed8c1e8584e108a1e94e409f58f397c85a86
QS=/usr/lib/aarch64-linux-gnu/libqt5mir1server.so.1
QS_STOCK=0091f7ded4e3b8035bed7a3588cb54b0a1197d681ab6d59b69af3ec4aa041f46
QS_NEW=c47cb42e7e3a6aadd17f48e9693a7416172751957d44d994c3aaa99e987174dd
BUNDLE=/home/phablet/stone-mir-server.tar
T=/run/stone-mir-server
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus

sha() { sha256sum < "$1" | cut -d' ' -f1; }

case "${1:-status}" in
bundle)
    ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
    tar -C "$ROOT/boot/ut-init/rootfs-overlay/usr/lib/stone" -cf "$ROOT/out/stone-mir-server.tar" \
        mir1/libmir1server.so.53 qtmir/libqt5mir1server.so.1
    ls -l "$ROOT/out/stone-mir-server.tar"
    ;;
install)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    rm -rf "$T"; mkdir -p "$T"
    tar -xf "$BUNDLE" -C "$T"
    [ "$(sha "$T/mir1/libmir1server.so.53")" = "$MIR1_NEW" ] || { echo "bundle's Mir is not $MIR1_NEW; stop"; exit 1; }
    [ "$(sha "$T/qtmir/libqt5mir1server.so.1")" = "$QS_NEW" ] || { echo "bundle's qtmir is not $QS_NEW; stop"; exit 1; }
    # Never leave the phone without a display, even if a step fails.
    trap 'systemctl is-active -q lightdm || systemctl start lightdm' EXIT
    systemctl stop lightdm
    i=0
    while pgrep -f lomiri-system-compositor >/dev/null && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
    for pair in "$MIR1 $MIR1_STOCK $T/mir1/libmir1server.so.53" "$QS $QS_STOCK $T/qtmir/libqt5mir1server.so.1"; do
        set -- $pair
        while mountpoint -q "$1"; do umount -l "$1"; done
        if [ "$(sha "$1")" = "$2" ]; then mount --bind "$3" "$1" && echo "in place: $1"
        else echo "$1 is not the build the patches were made for; left alone"; fi
    done
    systemctl start lightdm
    sleep 8
    sh "$0" status
    echo "stone-mir-server-test: done; unlock the phone" > /dev/tty 2>/dev/null || true
    ;;
status)
    for f in "$MIR1" "$QS"; do
        mountpoint -q "$f" && echo "rebuilt ($(sha "$f" | cut -c1-8)): $f" || echo "packaged ($(sha "$f" | cut -c1-8)): $f"
    done
    echo "system compositor pid $(pgrep -f '^lomiri-system-compositor' | head -1), Lomiri pid $(pgrep -u 32011 -x lomiri | head -1), started $(systemctl --user show -p ActiveEnterTimestamp --value lomiri-full-greeter)"
    echo "subsurface warnings since Lomiri started: $(journalctl --user _PID=$(pgrep -u 32011 -x lomiri | head -1) --no-pager -o cat 2>/dev/null | grep -c 'wl_subsurface.visiblity')"
    echo "Lomiri aborts this boot: $(journalctl --user -b --no-pager -o cat | grep -c 'previousState != Mir::MinimizedState')"
    ;;
*)
    sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
