#!/bin/bash
# Read-only probe for the "Test first" table of docs/roadmap-release.md, item 21: the checks that
# need root. Changes nothing. Keep the screen on and the phone still while it runs (about 20 s:
# the crtc_event part samples the display threads' CPU time).
#
#   adb push tools/phone-debug/stone-test-first-probe.sh /home/phablet/
#   adb shell -t 'sudo bash /home/phablet/stone-test-first-probe.sh'
#
# Writes /home/phablet/stone-test-first.txt (phablet's). Only filtered lines are kept; MAC
# addresses and runs of 7 or more digits (phone numbers, IMSIs) are masked.
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
OUT=/home/phablet/stone-test-first.txt
A="lxc-attach -n android --elevated-privileges=LSM --"

mask() { sed -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/XX:XX:XX:XX:XX:XX/g; s/[0-9]{7,}/#######/g'; }

{
echo "== uptime $(cut -d' ' -f1 /proc/uptime) s, display $(cat /sys/class/drm/card0-DSI-1/dpms)"

echo "== crtc_event: vblankoffdelay and the display threads' CPU over 15 s"
echo "vblankoffdelay=$(cat /sys/module/drm/parameters/vblankoffdelay)"
ticks() { for t in /proc/[0-9]*/task/[0-9]*; do
    c=$(cat $t/comm 2>/dev/null) || continue
    case "$c" in crtc_event*|crtc_commit*|*sde*|*disp*|kgsl*) set -- $(cat $t/stat 2>/dev/null | sed 's/^.*) //')
        echo "$c ${t##*/} $(( ${12} + ${13} ))";; esac
done; }
ticks | sort > /tmp/stone-ticks.1; sleep 15; ticks | sort > /tmp/stone-ticks.2
hz=$(getconf CLK_TCK)
join -1 2 -2 2 <(sort -k2 /tmp/stone-ticks.1) <(sort -k2 /tmp/stone-ticks.2) 2>/dev/null |
    awk -v hz="$hz" '{d=$5-$3; if (d>0) printf "%-16s %6.1f%% of a core\n", $2, d*100/hz/15}' | sort -k2 -rn | head -8
rm -f /tmp/stone-ticks.1 /tmp/stone-ticks.2

echo "== suspend statistics (debugfs)"
grep -E "^(success|fail|failed_freeze|failed_prepare|failed_suspend|failed_resume|last_failed_dev|last_failed_errno)" /sys/kernel/debug/suspend_stats 2>&1 | head -12

echo "== A/B slot (bootctl in the container)"
for c in get-current-slot "is-slot-marked-successful 0" "is-slot-marked-successful 1" "is-slot-bootable 0" "is-slot-bootable 1"; do
    echo "$c: $($A /system/bin/bootctl $c 2>&1 | tr '\n' ' ')"
done

echo "== logcat: GNSS certificate service and XTRA"
$A /system/bin/logcat -d -b all 2>/dev/null | grep -i "cacert\|xtra-daemon\|xtra2\|Waited one second" | tail -12

echo "== logcat: ims_rtp_daemon"
$A /system/bin/logcat -d -b all 2>/dev/null | grep -i "ims_rtp\|DPL\|SingoConfig\|qvp_rtp" | tail -8
echo "init.svc.vendor.ims_rtp_daemon=$($A /system/bin/getprop init.svc.vendor.ims_rtp_daemon)"
echo "restarts in the kernel log: $(dmesg | grep -c "Service 'vendor.ims_rtp_daemon' .* exited")"

echo "== camera: frame-rate ranges"
$A /system/bin/dumpsys media.camera 2>/dev/null | grep -i -A2 "aeAvailableTargetFpsRanges" | head -12
} 2>&1 | mask > "$OUT"
chown phablet:phablet "$OUT"
echo "written: $OUT ($(wc -l < "$OUT") lines)"
