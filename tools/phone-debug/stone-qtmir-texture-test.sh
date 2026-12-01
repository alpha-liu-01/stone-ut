#!/bin/sh
# Live test of the qtmir texture fix (docs/roadmap-release.md, item 20) before it
# goes into a boot image.
#
#   adb push out/qtmir-build/libqtmirapplicationplugin.so /home/phablet/
#   adb push tools/phone-debug/stone-qtmir-texture-test.sh /home/phablet/
#   adb shell -t 'sudo sh /home/phablet/stone-qtmir-texture-test.sh install'
#   adb shell 'sh /home/phablet/stone-qtmir-texture-test.sh restart'   # restarts Lomiri
#   adb shell 'sh /home/phablet/stone-qtmir-texture-test.sh status'    # any time
#   adb shell -t 'sudo sh /home/phablet/stone-qtmir-texture-test.sh remove'
#
# install: copies the patched plugin to /run/stone-qtmir (root's) and bind-mounts
#   it over the packaged one, only if both are the expected builds. Lomiri loads
#   it at its next start. Gone after a reboot.
# status: which plugin the running Lomiri has, its warnings since it started, the
#   GPU faults in the kernel log, and the count of the Adreno driver objects that
#   piled up in Lomiri with Wine's windows (UTDeck's heap-types.py found them by
#   their two vtable pointers, libGLESv2_adreno.so file offsets 0x41ce80 and
#   0x41cf30). Prints counts only, never memory contents.
STOCK=/usr/lib/aarch64-linux-gnu/qt5/qml/QtMir.0.1/Application/libqtmirapplicationplugin.so
STOCK_SHA=0bca91be435c6fb754ceeea0dfc59f5c12cc1878367261c76c7d803891074516
NEW=/home/phablet/libqtmirapplicationplugin.so
NEW_SHA=9f37c44d4ea6f0fd0d2e4152d6a2b00d1db3d9f369a020f3114769f8ecd66fba
RUN=/run/stone-qtmir
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus

sha() { sha256sum < "$1" | cut -d' ' -f1; }

case "${1:-status}" in
install)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    # A copy from an earlier install: replace it (Lomiri keeps the old one mapped).
    while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
    [ "$(sha "$STOCK")" = "$STOCK_SHA" ] || { echo "packaged plugin is not $STOCK_SHA; stop"; exit 1; }
    [ "$(sha "$NEW")" = "$NEW_SHA" ] || { echo "$NEW is not $NEW_SHA; stop"; exit 1; }
    mkdir -p "$RUN"
    install -m 644 "$NEW" "$RUN/libqtmirapplicationplugin.so.new"
    mv -f "$RUN/libqtmirapplicationplugin.so.new" "$RUN/libqtmirapplicationplugin.so"
    mount --bind "$RUN/libqtmirapplicationplugin.so" "$STOCK" && echo "mounted; restart Lomiri to load it"
    ;;
remove)
    [ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
    while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
    echo "unmounted; restart Lomiri to load the packaged plugin"
    ;;
restart)
    systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted"
    ;;
status)
    pid=$(pgrep -u 32011 -x lomiri | head -1)
    [ -n "$pid" ] || { echo "Lomiri is not running"; exit 1; }
    since=$(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)
    echo "lomiri pid $pid, started $since"
    if mountpoint -q "$STOCK"; then echo "plugin on disk: patched ($(sha "$STOCK" | cut -c1-8))"; else echo "plugin on disk: packaged"; fi
    # What the running process mapped (a restart is needed after install/remove).
    ino=$(stat -L -c %i "$STOCK")
    if grep -q "libqtmirapplicationplugin.so" /proc/$pid/maps; then
        grep "libqtmirapplicationplugin.so" /proc/$pid/maps | awk '{print $5}' | sort -u | while read i; do
            [ "$i" = "$ino" ] && echo "loaded: the file now on disk" || echo "loaded: another file (inode $i); restart Lomiri"
        done
    fi
    journalctl --user _PID="$pid" --no-pager -o cat 2>/dev/null > /tmp/stone-qtmir-log.$$
    printf 'warnings since start: no context %s, framebuffer incomplete %s, buffer type switches %s, wrappers made %s\n' \
        "$(grep -c 'MirGlBuffer::~MirGlBuffer: no context' /tmp/stone-qtmir-log.$$)" \
        "$(grep -c 'Framebuffer incomplete' /tmp/stone-qtmir-log.$$)" \
        "$(grep -c 'buffer type changed' /tmp/stone-qtmir-log.$$)" \
        "$(grep -c 'Mir buffer is gl:' /tmp/stone-qtmir-log.$$)"
    grep 'buffer type changed' /tmp/stone-qtmir-log.$$ | tail -3
    rm -f /tmp/stone-qtmir-log.$$
    printf 'kernel log: GPU page faults %s, premature free %s, GPU hang %s (kernel ring only, about 20 min)\n' \
        "$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')" \
        "$(dmesg 2>/dev/null | grep -c 'premature free')" \
        "$(dmesg 2>/dev/null | grep -c 'GPU hang')"
    echo "rss $(awk '/^VmRSS/ {print $2 " kB"}' /proc/$pid/status), kgsl maps $(grep -c kgsl /proc/$pid/maps)"
    python3 -I - "$pid" <<'EOF'
import struct, sys
pid = int(sys.argv[1])
maps = [l.split() for l in open('/proc/%d/maps' % pid)]
lib = [(int(f[0].split('-')[0], 16), int(f[0].split('-')[1], 16), int(f[2], 16))
       for f in maps if len(f) >= 6 and f[5].endswith('/libGLESv2_adreno.so')]
def addr(off):
    for b, e, o in lib:
        if o <= off < o + (e - b):
            return b + off - o
patterns = [struct.pack('<Q', a) for a in (addr(0x41ce80), addr(0x41cf30)) if a]
if len(patterns) != 2:
    sys.exit('libGLESv2_adreno.so mapping not found')
counts = [0, 0]
with open('/proc/%d/mem' % pid, 'rb') as mem:
    for f in maps:
        # anonymous private read-write memory: heap and malloc arenas
        if f[1] != 'rw-p' or (len(f) >= 6 and f[5].startswith('/')) or (len(f) >= 6 and f[5] in ('[stack]', '[vvar]')):
            continue
        b, e = (int(x, 16) for x in f[0].split('-'))
        pos = b
        while pos < e:
            n = min(1 << 22, e - pos)
            try:
                mem.seek(pos)
                data = mem.read(n)
            except OSError:
                pos += n
                continue
            for i, p in enumerate(patterns):
                counts[i] += data.count(p)
            pos += n
print('adreno driver objects (vtable 0x41ce80 / 0x41cf30): %d / %d' % tuple(counts))
EOF
    ;;
*)
    echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
