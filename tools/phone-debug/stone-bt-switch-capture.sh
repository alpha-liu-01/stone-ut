#!/bin/bash
# What the Bluetooth switch in the indicator (or System Settings) does on stone: the rfkill
# switches, the kernel's Bluetooth power lines, the Bluetooth HAL and bluebinder
# (docs/roadmap-release.md, item 21; giuliac-ut found its switch cutting the chip's power).
# Changes nothing; only records for SECONDS (default 100).
#
#   adb push tools/phone-debug/stone-bt-switch-capture.sh /home/phablet/
#   adb shell -t 'sudo bash /home/phablet/stone-bt-switch-capture.sh'
#   ... then switch Bluetooth off, wait 15 s, on, wait 15 s, and once more
#
# Writes /home/phablet/stone-bt-switch.txt; Bluetooth addresses masked.
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
S=${1:-100}
OUT=/home/phablet/stone-bt-switch.txt
A="lxc-attach -n android --elevated-privileges=LSM --"
mask() { sed -E -u 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/XX:XX:XX:XX:XX:XX/g'; }
hal() { pgrep -f 'android.hardware.bluetooth@1.0-service-qti' | head -1; }
rf() { for r in /sys/class/rfkill/rfkill*; do printf '%s=%s ' "$(cat $r/name)" "$(cat $r/soft)$(cat $r/hard)"; done; }

: > "$OUT"; chown phablet:phablet "$OUT"
echo "== start $(date +%T.%N | cut -c1-12): HAL pid $(hal), bluebinder pid $(pgrep -x bluebinder), rfkill (soft,hard) $(rf)" >> "$OUT"
T0=$(date +%s)
N=$(dmesg 2>/dev/null | wc -l)
(dmesg -w 2>/dev/null | tail -n +$((N + 1)) | grep --line-buffered -i "bt_\|btpower\|bt-reset\|bt_en\|bten\|rfkill\|hci\|wcn\|bluetooth\|slim.*bt\|regulator.*bt" | sed -u 's/^/K /' | mask >> "$OUT") &
(journalctl -f -n 0 -o short-precise -u bluebinder -u bluetooth -u stone-bt-autoconnect -u stone-vhci 2>/dev/null | sed -u 's/^/J /' | mask >> "$OUT") &
(journalctl -f -n 0 -o short-precise _COMM=ayatana-indicat 2>/dev/null | sed -u 's/^/U /' | mask >> "$OUT") &
($A /system/bin/logcat -T 1 -b all 2>/dev/null | grep --line-buffered -i "bluetooth\|bt_vendor\|BtHal\|vendor.qti.bluetooth\|ssr\|wcnss\|hci_\|uart\|soc " | sed -u 's/^/L /' | mask >> "$OUT") &
prev=""; prevhal=$(hal)
while [ $(( $(date +%s) - T0 )) -lt "$S" ]; do
    now=$(rf); h=$(hal)
    [ "$now" != "$prev" ] && echo "== $(date +%T.%N | cut -c1-12) rfkill $now" >> "$OUT" && prev=$now
    [ "$h" != "$prevhal" ] && echo "== $(date +%T.%N | cut -c1-12) HAL pid $prevhal -> ${h:-none}" >> "$OUT" && prevhal=$h
    sleep 0.25
done
echo "== end $(date +%T.%N | cut -c1-12): HAL pid $(hal), bluebinder pid $(pgrep -x bluebinder), rfkill $(rf)" >> "$OUT"
pkill -P $$ 2>/dev/null; kill $(jobs -p) 2>/dev/null
sleep 1
echo "written: $OUT ($(wc -l < "$OUT") lines)"
