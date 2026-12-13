#!/bin/bash
# What the Bluetooth chip sends the host while nothing is used (docs/roadmap-release.md, item 21):
# with the LE keyboard connected, the phone woke about every 1.6 s through the chip's UART. Is it
# the keyboard's link, or BlueZ's background scan for the other paired devices (advertising
# reports)? Records SECONDS (default 60) of HCI traffic with btmon and prints counts only: no
# addresses, no data. Run with the cable in (no suspend), the screen off, the keyboard untouched.
#
#   adb push tools/phone-debug/stone-btmon-idle.sh /home/phablet/
#   adb shell -t 'sudo bash /home/phablet/stone-btmon-idle.sh'
#
# Writes /home/phablet/stone-btmon-idle.txt.
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
S=${1:-60}
OUT=/home/phablet/stone-btmon-idle.txt
RAW=$(mktemp)
wk() { for w in /sys/class/wakeup/wakeup*; do
    case "$(cat $w/name)" in *qup_uart*|hal_bluetooth*) echo "$(cat $w/name) $(cat $w/event_count)";; esac
done; }
W1=$(wk)
timeout "$S" btmon -i hci0 > "$RAW" 2>&1
W2=$(wk)
{
echo "== $S s of HCI traffic on hci0 ($(date +%T)), display $(cat /sys/class/drm/card0-DSI-1/dpms)"
echo "== HCI events (count, name)"
grep -o '> HCI Event: [A-Za-z ]*' "$RAW" | sed 's/> HCI Event: //; s/ *$//' | sort | uniq -c | sort -rn | head -15
echo "== LE meta event subtypes"
grep -o '^ *LE [A-Za-z ]*([0-9x]*)' "$RAW" | sed 's/^ *//' | sort | uniq -c | sort -rn | head -10
echo "== ACL data (direction, handle)"
grep -o '[<>] ACL Data [RT]X: Handle [0-9]*' "$RAW" | sort | uniq -c | sort -rn | head -6
echo "== HCI commands sent by the host"
grep -o '< HCI Command: [A-Za-z ]*' "$RAW" | sed 's/< HCI Command: //; s/ *$//' | sort | uniq -c | sort -rn | head -10
echo "== advertising: distinct advertisers $(grep -A3 'LE.*Advertising Report' "$RAW" | grep -o 'Address: [0-9A-F:]*' | sort -u | wc -l), reports from public/random addresses:"
grep -A4 'LE.*Advertising Report' "$RAW" | grep -o 'Address type: [A-Za-z]*' | sort | uniq -c
echo "== scan state: $(grep -c 'LE Set Scan Enable\|LE Set Extended Scan Enable' "$RAW") scan enable commands in the window"
echo "== the HAL's wake lock and the Bluetooth UART's wakeup source: events in the window"
join <(echo "$W1" | sort) <(echo "$W2" | sort) | awk '{print $1 ": " $3 - $2}'
} > "$OUT"
rm -f "$RAW"
chown phablet:phablet "$OUT"
echo "written: $OUT"
