#!/bin/sh
# Live test of item 21's small fixes and of the MTP reconnect change (docs/roadmap-release.md,
# item 21), before they go into a boot image.
#
#   sh tools/phone-debug/stone-small-fixes-test.sh bundle      (on the PC: makes the bundle)
#   adb push out/stone-small-fixes.tar /home/phablet/
#   adb push tools/phone-debug/stone-small-fixes-test.sh /home/phablet/
#   adb shell -t 'sudo sh /home/phablet/stone-small-fixes-test.sh install'
#   adb shell 'sh /home/phablet/stone-small-fixes-test.sh user'      (as phablet, no sudo)
#   adb shell 'sh /home/phablet/stone-small-fixes-test.sh status'
#   adb shell 'sh /home/phablet/stone-small-fixes-test.sh user-remove'
#
# install (root, until a reboot): bind-mounts the new /etc/environment, mms-route.py and
# logd-watchdog.py over the image's, restarts stone-mms-route and stone-logd-watchdog, and
# compares the "lxc.seccomp" log lines of one lxc-attach without and one with
# --elevated-privileges=LSM.
# user (phablet): the call handler's recovery drop-in in the runtime unit directory (until a
# reboot), and the MTP reconnect script without its session-start replug through a drop-in in
# ~/.config (it stays across reboots, for the boot test; user-remove deletes it).
BUNDLE=/home/phablet/stone-small-fixes.tar
T=/run/stone-small-fixes
H=/home/phablet/stone-small-fixes
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
FILES="etc/environment
usr/lib/stone/mms-route.py
usr/lib/stone/logd-watchdog.py
usr/lib/stone/usb-mtp-reconnect.py
etc/systemd/user/lomiri-telephony-service-handler.service.d/zz-stone-recover.conf"
HANDLER_DROPIN=$XDG_RUNTIME_DIR/systemd/user/lomiri-telephony-service-handler.service.d
MTP_DROPIN=/home/phablet/.config/systemd/user/stone-usb-mtp-reconnect.service.d

bind_over() {
    while mountpoint -q "$2"; do umount -l "$2"; done
    mount --bind "$1" "$2" && echo "in place: $2"
}

seccomp_lines() { journalctl -b --no-pager -o cat | grep -c 'Unsupported config key "lxc.seccomp"'; }

case "${1:-status}" in
bundle)
    ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
    tar -C "$ROOT/boot/ut-init/rootfs-overlay" -cf "$ROOT/out/stone-small-fixes.tar" $FILES
    ls -l "$ROOT/out/stone-small-fixes.tar"
    ;;
install)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    rm -rf "$T"; mkdir -p "$T"
    tar -xf "$BUNDLE" -C "$T"
    chmod 644 "$T/etc/environment"; chmod 755 "$T"/usr/lib/stone/*.py
    bind_over "$T/etc/environment" /etc/environment
    bind_over "$T/usr/lib/stone/mms-route.py" /usr/lib/stone/mms-route.py
    systemctl restart stone-mms-route && echo "stone-mms-route restarted"
    bind_over "$T/usr/lib/stone/logd-watchdog.py" /usr/lib/stone/logd-watchdog.py
    systemctl restart stone-logd-watchdog && echo "stone-logd-watchdog restarted"
    a=$(seccomp_lines)
    lxc-attach -n android -- /system/bin/getprop ro.build.version.sdk >/dev/null
    sleep 1; b=$(seccomp_lines)
    lxc-attach -n android --elevated-privileges=LSM -- /system/bin/getprop ro.build.version.sdk >/dev/null
    sleep 1; c=$(seccomp_lines)
    echo "lxc.seccomp lines: $a before, +$((b - a)) after an attach without the flag, +$((c - b)) after one with it"
    ;;
user)
    [ "$(id -u)" = 32011 ] || { echo "run as phablet"; exit 1; }
    mkdir -p "$H" "$HANDLER_DROPIN" "$MTP_DROPIN"
    tar -xf "$BUNDLE" -C "$H"
    cp "$H/etc/systemd/user/lomiri-telephony-service-handler.service.d/zz-stone-recover.conf" "$HANDLER_DROPIN/"
    printf '[Service]\nExecStart=\nExecStart=/usr/bin/python3 -I %s/usr/lib/stone/usb-mtp-reconnect.py\n' "$H" \
        > "$MTP_DROPIN/zz-stone-test.conf"
    systemctl --user daemon-reload
    systemctl --user show -p DropInPaths lomiri-telephony-service-handler stone-usb-mtp-reconnect
    ;;
user-remove)
    rm -f "$HANDLER_DROPIN/zz-stone-recover.conf" "$MTP_DROPIN/zz-stone-test.conf"
    rmdir "$HANDLER_DROPIN" "$MTP_DROPIN" 2>/dev/null
    rm -rf "$H"
    systemctl --user daemon-reload && echo "test drop-ins removed"
    ;;
status)
    for f in /etc/environment /usr/lib/stone/mms-route.py /usr/lib/stone/logd-watchdog.py; do
        mountpoint -q "$f" && echo "test copy: $f" || echo "image's:   $f"
    done
    echo "adb shell's GLIBC_TUNABLES: [${GLIBC_TUNABLES:-}]"
    echo "stone-mms-route: $(systemctl is-active stone-mms-route)"
    journalctl -u stone-mms-route --since "-30min" --no-pager -o short-precise | tail -6 | cut -c1-160
    echo "MMS host routes: $(ip -4 route | grep -c ' dev rmnet')"
    echo "dnsmasq 'failed to load names' this boot: $(journalctl -b --no-pager -o cat | grep -c 'failed to load names from .*mms-hosts')"
    systemctl --user show -p DropInPaths lomiri-telephony-service-handler stone-usb-mtp-reconnect
    journalctl --user -u stone-usb-mtp-reconnect -b --no-pager -o short-precise | tail -4
    ;;
*)
    sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
