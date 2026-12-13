#!/bin/sh
# Does stone suspend with the screen off, and what wakes it (docs/roadmap-release.md, item 21)?
# As phablet, no root. After giuliac-ut's method (its docs/stage4-hardware.md, item 11): the time
# spent suspended is CLOCK_BOOTTIME minus CLOCK_MONOTONIC (the second stops during suspend); the
# kernel's own counters (/sys/power/suspend_stats, the SoC's sleep stats, the wakeup sources) say
# how often and why. The journal cannot: this port's journald does not read the kernel log.
#
#   sh stone-suspend-test.sh start     (cable in; then unplug, screen off, leave it alone)
#   sh stone-suspend-test.sh report    (afterwards: the log, and the wakeup sources that counted)
#
# start: snapshots the counters to /home/phablet/stone-suspend/start.txt and runs a logger
# (transient user unit stone-suspend-log) that appends one line every 10 s while the phone is
# awake: the seconds suspended so far, suspend successes and failures, the SoC's deepest sleep
# count, Wi-Fi's state. A gap between two lines is time asleep.
D=/home/phablet/stone-suspend
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus

snap() {   # one "key value" per line; wakeup sources as "wakeup<TAB>count<TAB>name"
    python3 -I - <<'PY'
import glob, re, time
print("asleep_s %.1f" % (time.clock_gettime(time.CLOCK_BOOTTIME) - time.clock_gettime(time.CLOCK_MONOTONIC)))
for f in ("success fail failed_freeze failed_prepare failed_suspend failed_suspend_late "
          "failed_suspend_noirq last_failed_dev last_failed_errno").split():
    try:
        print(f, open("/sys/power/suspend_stats/" + f).read().split("\n")[0].strip())
    except OSError:
        pass
try:
    name = None
    for line in open("/sys/power/soc_sleep/stats"):
        if re.match(r"^[a-z]", line):
            name = line.split()[0]
        m = re.match(r"\s*Count\s*:\s*(\d+)", line)
        if m and name:
            print("soc_%s_count %s" % (name, m.group(1)))
except OSError:
    pass
for w in sorted(glob.glob("/sys/class/wakeup/wakeup*")):
    try:
        print("wakeup\t%s\t%s" % (open(w + "/event_count").read().strip(), open(w + "/name").read().strip()))
    except OSError:
        pass
PY
}

case "${1:-}" in
start)
    rm -rf "$D"; mkdir -p "$D"
    snap > "$D/start.txt"
    systemctl --user stop stone-suspend-log 2>/dev/null; systemctl --user reset-failed stone-suspend-log 2>/dev/null
    systemd-run --user --unit=stone-suspend-log /bin/sh -c "while :; do
        a=\$(python3 -c 'import time; print(\"%.0f\" % (time.clock_gettime(time.CLOCK_BOOTTIME) - time.clock_gettime(time.CLOCK_MONOTONIC)))')
        echo \"\$(date +%T) asleep_s=\$a success=\$(cat /sys/power/suspend_stats/success) fail=\$(cat /sys/power/suspend_stats/fail) vmin=\$(awk '/^vmin/ {f=1} f && /Count/ {sub(/.*:/, \"\"); print; exit}' /sys/power/soc_sleep/stats) wlan0=\$(cat /sys/class/net/wlan0/operstate) usb=\$(cat /sys/class/power_supply/usb/online 2>/dev/null)\" >> $D/log.txt
        sleep 10
    done"
    echo "logging to $D/log.txt; now unplug the cable, turn the screen off and leave the phone alone"
    ;;
report)
    systemctl --user stop stone-suspend-log 2>/dev/null
    echo "== log (a gap between lines is time asleep)"
    cat "$D/log.txt"
    snap > "$D/end.txt"
    echo "== counters: start -> end"
    for k in asleep_s success fail failed_freeze failed_prepare failed_suspend last_failed_dev last_failed_errno soc_vmin_count soc_vlow_count; do
        echo "$k: $(grep "^$k " "$D/start.txt" | cut -d' ' -f2-) -> $(grep "^$k " "$D/end.txt" | cut -d' ' -f2-)"
    done
    echo "== wakeup sources that counted (events, name)"
    python3 -I - "$D/start.txt" "$D/end.txt" <<'PY'
import sys
def load(p):
    return {l.split("\t")[2].rstrip("\n"): int(l.split("\t")[1]) for l in open(p) if l.startswith("wakeup\t")}
a, b = load(sys.argv[1]), load(sys.argv[2])
for d, n in sorted(((b[n] - a.get(n, 0), n) for n in b if b[n] > a.get(n, 0)), reverse=True)[:12]:
    print(d, n)
PY
    ;;
*)
    sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
