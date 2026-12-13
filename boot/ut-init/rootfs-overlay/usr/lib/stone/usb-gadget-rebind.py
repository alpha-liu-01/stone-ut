#!/usr/bin/python3 -I
"""Bind the USB gadget again when the kernel unbinds it (stone-usb-gadget-rebind.service, root).

docs/roadmap-release.md, item 21. Whenever adbd closes its FunctionFS endpoint 0, the kernel
unbinds the whole USB gadget: adb, MTP and USB networking go. adbd closes it when it exits (a
crash, a restart) and, with tools/adbd's patch 0002, at every disconnect (the cable unplugged,
the computer resetting the device or going to sleep), and opens its endpoints again at once.
But only usb-moded binds the gadget, and only when it changes mode, which neither case makes it
do. On Android the USB gadget HAL binds it again when adbd's endpoints are back; Ubuntu Touch
has nothing in that role.

So on each of the USB controller's (udc) change events, which come with every bind and unbind,
this binds the gadget again within 10 s if it is unbound, usb-moded is settled in a mode whose
configuration has adbd's function ("busy" while it changes mode: it binds the gadget itself
then), and adbd's endpoints are ready. usb-moded writes the controller's name only when it
differs from what is there, so a bind here never makes its own write fail.

The binding part of giuliac-ut's usb-recheck.py (the same maintainer's OnePlus Ace 5 port, where
it was written and tested; its other parts are for OnePlus's charger driver). The same logic is
offered to UBports inside usb-moded (usb-moded !28).
"""
import os
import subprocess
import sys
import threading
import time

GADGET = "/sys/kernel/config/usb_gadget/g1"
UDC = GADGET + "/UDC"
UDC_NAME = "4e00000.dwc3"
ADB_READY = "/dev/usb-ffs/adb/ep1"     # exists once adbd has written its descriptors
BIND_WAIT_S = 10
NO_BIND_MODES = (None, "busy", "undefined", "charging_only", "ask")
MONITOR = ["udevadm", "monitor", "--kernel", "--subsystem-match=udc"]

bind_wake = threading.Event()


def log(msg):
    print(msg, flush=True)


def usb_mode():
    out = subprocess.run(["/usr/sbin/usb_moded_util", "-q"], capture_output=True,
                         text=True).stdout
    for line in out.splitlines():
        if line.startswith("mode = "):
            return line[7:].strip()
    return None


def gadget_bound():
    try:
        with open(UDC) as f:
            return f.read().strip() != ""
    except OSError:
        return True                     # no gadget: nothing to bind


def adb_in_config():
    configs = GADGET + "/configs"
    try:
        return any(os.path.lexists(os.path.join(configs, c, "ffs.adb"))
                   for c in os.listdir(configs))
    except OSError:
        return False


def binder():
    while True:
        bind_wake.wait()
        bind_wake.clear()
        deadline = time.monotonic() + BIND_WAIT_S
        while time.monotonic() < deadline:
            if gadget_bound():
                break
            mode = usb_mode()
            if mode in NO_BIND_MODES or not adb_in_config():
                break
            if os.path.exists(ADB_READY):
                try:
                    with open(UDC, "w") as f:
                        f.write(UDC_NAME)
                    log("the USB gadget was unbound in mode %s: bound it again" % mode)
                    break
                except OSError:
                    pass                # adbd between closing and opening its endpoints
            time.sleep(0.2)


def main():
    threading.Thread(target=binder, daemon=True).start()
    bind_wake.set()                     # once at start
    p = subprocess.Popen(MONITOR, stdout=subprocess.PIPE, text=True)
    for line in p.stdout:
        if line.startswith("KERNEL[") and "(udc)" in line:
            bind_wake.set()
    log("udevadm monitor ended")
    return 1


if __name__ == "__main__":
    sys.exit(main())
