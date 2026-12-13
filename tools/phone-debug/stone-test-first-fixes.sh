#!/bin/bash
# Live test of item 21's "Test first" fixes (docs/roadmap-release.md), until the next reboot.
# Keep the screen on and the phone still for the first 30 s (the crtc_event measurements).
#
#   adb push boot/ut-init/rootfs-overlay/usr/lib/stone/gnss-cacert.py /home/phablet/
#   adb push tools/phone-debug/stone-test-first-fixes.sh /home/phablet/
#   adb shell -t 'sudo bash /home/phablet/stone-test-first-fixes.sh'
#
# 1. vblankoffdelay 0 (the vendor's early-boot script sets -1): crtc_event's CPU time before and
#    after, 15 s each.
# 2. ims_rtp_daemon stopped in the container; its restarts counted for 30 s.
# 3. cpu.uclamp.min max in the three groups above a user's own.
# 4. gnss-cacert.py started as radio (transient unit stone-gnss-cacert-live); the HAL client's
#    "Waited one second for vendor.qti.hardware.cacert" lines counted before and after.
# 5. The cameras' full frame-rate lists.
# Writes /home/phablet/stone-test-first-fixes.txt; MAC addresses and long numbers masked.
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
OUT=/home/phablet/stone-test-first-fixes.txt
A="lxc-attach -n android --elevated-privileges=LSM --"
mask() { sed -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/XX:XX:XX:XX:XX:XX/g; s/[0-9]{7,}/#######/g'; }

crtc() {   # percent of a core used by crtc_event threads over $1 s
    t() { for x in /proc/[0-9]*/task/[0-9]*; do
        case "$(cat $x/comm 2>/dev/null)" in crtc_event*) set -- $(sed 's/^.*) //' $x/stat 2>/dev/null); echo $(( ${12} + ${13} ));; esac
    done | awk '{s+=$1} END {print s+0}'; }
    a=$(t); sleep "$1"; b=$(t)
    awk -v d=$((b - a)) -v hz="$(getconf CLK_TCK)" -v s="$1" 'BEGIN {printf "%.1f", d*100/hz/s}'
}
waits() { $A /system/bin/logcat -d -b all 2>/dev/null | grep -c "Waited one second for vendor.qti.hardware.cacert"; }

{
echo "== 1. vblankoffdelay (display $(cat /sys/class/drm/card0-DSI-1/dpms))"
echo "before: vblankoffdelay=$(cat /sys/module/drm/parameters/vblankoffdelay), crtc_event $(crtc 15) % of a core"
echo 0 > /sys/module/drm/parameters/vblankoffdelay
echo "after:  vblankoffdelay=$(cat /sys/module/drm/parameters/vblankoffdelay), crtc_event $(crtc 15) % of a core"

echo "== 2. ims_rtp_daemon"
r0=$(dmesg | grep -c "Service 'vendor.ims_rtp_daemon' .* exited")
$A /system/bin/setprop ctl.stop vendor.ims_rtp_daemon
sleep 30
r1=$(dmesg | grep -c "Service 'vendor.ims_rtp_daemon' .* exited")
echo "state: $($A /system/bin/getprop init.svc.vendor.ims_rtp_daemon); restarts in the 30 s after the stop: $((r1 - r0))"
echo "IMS in ofono: $(busctl --system call org.ofono /ril_0 org.ofono.IpMultimediaSystem GetProperties 2>&1 | grep -o '"Registered" b [a-z]*\|"VoiceCapable" b [a-z]*\|"SmsCapable" b [a-z]*' | tr '\n' ' ')"

echo "== 3. cpu.uclamp.min"
for g in user.slice user.slice/user-32011.slice user.slice/user-32011.slice/user@32011.service; do
    echo max > /sys/fs/cgroup/$g/cpu.uclamp.min; echo "$g: $(cat /sys/fs/cgroup/$g/cpu.uclamp.min)"
done

echo "== 4. GNSS certificate service"
w0=$(waits)
mkdir -p /run/stone-gnss-cacert && install -m 755 /home/phablet/gnss-cacert.py /run/stone-gnss-cacert/
systemctl stop stone-gnss-cacert-live 2>/dev/null; systemctl reset-failed stone-gnss-cacert-live 2>/dev/null
systemd-run --unit=stone-gnss-cacert-live -p User=radio -p Group=radio /usr/bin/python3 -I /run/stone-gnss-cacert/gnss-cacert.py
sleep 20
w1=$(waits)
echo "service: $(systemctl is-active stone-gnss-cacert-live); 'Waited one second' lines: $w0 before, +$((w1 - w0)) in the 20 s after the start"
journalctl -u stone-gnss-cacert-live --no-pager -o cat | grep -v "^Started\|^Starting" | tail -5
$A /system/bin/logcat -d -b all 2>/dev/null | grep -i "xtra\|cacert" | tail -6

echo "== 5. camera frame-rate ranges"
$A /system/bin/dumpsys media.camera 2>/dev/null | grep -A5 "aeAvailableTargetFpsRanges (10014)"
} 2>&1 | mask > "$OUT"
chown phablet:phablet "$OUT"
echo "written: $OUT ($(wc -l < "$OUT") lines)"
