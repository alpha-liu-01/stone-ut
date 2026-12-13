#!/bin/sh
# Live test of the adbd fixes (docs/roadmap-release.md, item 21), before they go into a boot image.
# Run install over SSH on Wi-Fi: it restarts adbd, so USB adb drops for a moment.
#
#   sh tools/phone-debug/stone-adbd-live-test.sh bundle      (on the PC: makes the bundle)
#   adb push out/stone-adbd-live.tar /home/phablet/
#   adb push tools/phone-debug/stone-adbd-live-test.sh /home/phablet/
#   adb shell -t 'sudo systemctl start ssh'
#   ssh -t phablet@PHONE 'sudo sh /home/phablet/stone-adbd-live-test.sh install'
#   adb shell 'sh /home/phablet/stone-adbd-live-test.sh status'        any time
#   ssh -t phablet@PHONE 'sudo sh /home/phablet/stone-adbd-live-test.sh crash'   adbd killed with SIGSEGV
#   usbreset BUS/DEV      (on the PC, from lsusb: the computer resetting the phone, cable in;
#                          a running adb server does not see it again by itself, a fresh one does:
#                          ADB_SERVER_SOCKET=tcp:localhost:5038 adb devices)
# Not soft_connect: writing "disconnect" to /sys/class/udc/4e00000.dwc3/soft_connect resets the
# phone on this kernel (PS_HOLD, no ramoops record; item 21).
#
# install: copies the rebuilt adbd to /run/stone-adbd and bind-mounts it over /usr/bin/adbd (only
# if that is the build the patches were made for), starts usb-gadget-rebind.py as a transient unit
# (stone-usb-gadget-rebind-live), and restarts adbd. Gone after a reboot.
# status: which adbd runs, the gadget, the binder's log, adbd's crashes and its PAM sessions.
ADBD=/usr/bin/adbd
STOCK=794973fa9732ad1ec16d48f030907158857bcf6b79739d654e686848e84e8d4b
NEW=c8233e360569ae898383023370f26f9ae92a033e7de75b4231858b567da45859
BUNDLE=/home/phablet/stone-adbd-live.tar
T=/run/stone-adbd
UDC=/sys/kernel/config/usb_gadget/g1/UDC

sha() { sha256sum < "$1" | cut -d' ' -f1; }

case "${1:-status}" in
bundle)
    ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
    tar -C "$ROOT/boot/ut-init/rootfs-overlay/usr/lib/stone" -cf "$ROOT/out/stone-adbd-live.tar" \
        adbd/adbd usb-gadget-rebind.py
    ls -l "$ROOT/out/stone-adbd-live.tar"
    ;;
install)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    rm -rf "$T"; mkdir -p "$T"
    tar -xf "$BUNDLE" -C "$T"
    [ "$(sha "$T/adbd/adbd")" = "$NEW" ] || { echo "the bundle's adbd is not $NEW; stop"; exit 1; }
    while mountpoint -q "$ADBD"; do umount -l "$ADBD"; done
    [ "$(sha "$ADBD")" = "$STOCK" ] || { echo "$ADBD is not $STOCK; stop"; exit 1; }
    chmod 755 "$T/adbd/adbd"
    mount --bind "$T/adbd/adbd" "$ADBD" && echo "adbd in place"
    systemctl stop stone-usb-gadget-rebind-live 2>/dev/null || true
    systemctl reset-failed stone-usb-gadget-rebind-live 2>/dev/null || true
    systemd-run --unit=stone-usb-gadget-rebind-live -p After=usb-moded.service \
        /usr/bin/python3 -I "$T/usb-gadget-rebind.py"
    sleep 1
    echo "restarting adbd (USB adb drops for a moment)"
    systemctl restart adbd
    sleep 3
    sh "$0" status
    ;;
crash)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    echo "killing adbd with SIGSEGV at $(date +%T.%N | cut -c1-12)"
    systemctl kill -s SEGV adbd
    sleep 4
    sh "$0" status
    ;;
status)
    pid=$(systemctl show -p MainPID --value adbd)
    if mountpoint -q "$ADBD"; then echo "adbd on disk: rebuilt ($(sha "$ADBD" | cut -c1-8))"; else echo "adbd on disk: packaged ($(sha "$ADBD" | cut -c1-8))"; fi
    echo "adbd pid $pid, started $(systemctl show -p ActiveEnterTimestamp --value adbd)"
    echo "usb-moded: $(/usr/sbin/usb_moded_util -q | sed -n 's/^mode = //p'); gadget UDC: $(cat $UDC 2>/dev/null)"
    echo "binder: $(systemctl is-active stone-usb-gadget-rebind-live)"
    journalctl -b -u stone-usb-gadget-rebind-live --no-pager -o short-precise 2>/dev/null | grep -v 'Started\|Starting' | tail -5
    echo "adbd crashes this boot: $(journalctl -b -u adbd --no-pager -o cat | grep -c 'status=11/SEGV')"
    since=$(systemctl show -p ActiveEnterTimestamp --value --timestamp=unix adbd)
    echo "PAM sessions since this adbd started: opened $(journalctl -b --since "$since" --no-pager -o cat 2>/dev/null | grep -c 'pam_unix(adbd.*session opened'), closed $(journalctl -b --since "$since" --no-pager -o cat 2>/dev/null | grep -c 'pam_unix(adbd.*session closed')"
    ;;
*)
    sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
