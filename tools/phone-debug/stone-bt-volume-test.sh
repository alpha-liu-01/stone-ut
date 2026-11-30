#!/bin/sh
# Live test of bt-volume.py (docs/roadmap-hardware-2.md, item 13, quiet
# music). Runs as phablet, no sudo; the helper runs from /home/phablet as a
# transient user unit, not from the overlay. Earbuds must be connected.
#   sh stone-bt-volume-test.sh status|start|lower|reconnect|stop
# Device addresses are masked.
set -u
export XDG_RUNTIME_DIR=/run/user/32011
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus
UNIT=stone-bt-volume-test
m() { sed -E 's/([0-9A-Fa-f]{2})([:_][0-9A-Fa-f]{2}){4}[:_]([0-9A-Fa-f]{2})/\1:..:..:..:..:\3/g'; }
sink() { pactl list sinks short | awk '$2 ~ /^bluez_sink\..*\.a2dp_sink$/ {print $2; exit}'; }
dev() { bluetoothctl devices Connected | awk '{print $2; exit}'; }

status() {
    s=$(sink)
    if [ -z "$s" ]; then echo "no A2DP sink"; else
        echo "A2DP sink: $(pactl get-sink-volume "$s" | head -1 | m)"
    fi
    for t in $(busctl --system tree org.bluez --list 2>/dev/null | grep -E '/fd[0-9]+$'); do
        echo "transport $(echo "$t" | m): Volume $(busctl --system get-property org.bluez "$t" org.bluez.MediaTransport1 Volume 2>/dev/null)"
    done
    echo "helper: $(systemctl --user is-active $UNIT)"
    journalctl --user -u $UNIT --no-pager -o short-monotonic 2>/dev/null | tail -5 | m
}

case ${1:-status} in
status) status ;;
start)
    systemctl --user stop $UNIT 2>/dev/null
    systemd-run --user --unit=$UNIT /usr/bin/python3 -I /home/phablet/bt-volume.py
    sleep 2; status ;;
lower)
    s=$(sink); [ -n "$s" ] || { echo "no A2DP sink"; exit 1; }
    pactl set-sink-volume "$s" 31%
    sleep 2; status ;;
reconnect)
    d=$(dev); [ -n "$d" ] || { echo "nothing connected"; exit 1; }
    bluetoothctl disconnect "$d" | m | tail -1
    sleep 4
    bluetoothctl connect "$d" | m | tail -1
    i=0; while [ -z "$(sink)" ] && [ $i -lt 20 ]; do sleep 1; i=$((i + 1)); done
    sleep 3; echo "A2DP sink back after ${i} s"; status ;;
stop) systemctl --user stop $UNIT; status ;;
esac
