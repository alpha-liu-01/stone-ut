#!/usr/bin/python3 -I
"""The panel's refresh rate, switched live (stone-display.service, root).

docs/roadmap-release.md, item 21. Qualcomm's composer serves
vendor.display.config@2.0::IDisplayConfig on hwbinder (the client is
display-mode.py's DisplayConfig): setActiveConfig takes effect at the
composer's next commit, and refreshScreen makes the composer ask its client
for that frame. Mir answers the request with a frame and reads the new rate
(tools/mir-android2-platform patches 0003 and 0002), Lomiri follows Mir, and
apps follow through tools/qtubuntu's patch. So no display restart is needed.

io.stone.Display1 (/io/stone/Display1), the same interface as giuliac-ut's
io.giuliac.Display1:
  property RefreshRates (au): the panel's rates, ascending (60, 120)
  property RefreshRate (u): the rate of the composer's active config
  method SetRefreshRate(u hz): switch now, and keep it as the rate set at boot
  signal org.freedesktop.DBus.Properties.PropertiesChanged when the rate changes
From a shell: busctl call io.stone.Display1 /io/stone/Display1 io.stone.Display1
SetRefreshRate u 60. Any local user may call it (D-Bus policy
io.stone.Display1.conf); only the panel's own rates are accepted.

The choice is kept in /etc/stone/refresh-rate, which display-setup.sh also
applies before the system compositor starts at boot; at its start this
service sets it again if the panel is in another mode.
"""
import importlib.util
import os
import sys
import time

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

BUS_NAME = "io.stone.Display1"
OBJECT_PATH = "/io/stone/Display1"
INTERFACE = "io.stone.Display1"
RATE_FILE = "/etc/stone/refresh-rate"
WAIT_S = 120


def log(msg):
    print(msg, flush=True)


def load_display_mode():
    spec = importlib.util.spec_from_file_location("display_mode", "/usr/lib/stone/display-mode.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


dm = load_display_mode()


class Panel:
    """The composer's configs by rate; one client, made again if the composer restarted."""

    def __init__(self):
        self.dc = None
        deadline = time.monotonic() + WAIT_S
        while True:
            try:
                self.dc = dm.DisplayConfig("stone-display-service")
                break
            except RuntimeError as e:
                if time.monotonic() > deadline:
                    raise RuntimeError("display config service not available after %d s: %s" % (WAIT_S, e))
                time.sleep(1)
        self.hz_of = {}                                 # config -> nominal Hz
        for c in self.dc.configs():
            if c["vsync_ns"]:
                self.hz_of[c["index"]] = round(1e9 / c["vsync_ns"])
        self.rates = {}                                 # Hz -> the first config with that rate
        for cfg in sorted(self.hz_of):
            self.rates.setdefault(self.hz_of[cfg], cfg)
        log("panel rates: %s" % ", ".join("%d Hz (config %d)" % (hz, cfg)
                                         for hz, cfg in sorted(self.rates.items())))

    def _call(self, fn):
        try:
            return fn(self.dc)
        except RuntimeError as e:
            # The composer may have restarted with the Android container: register again once
            log("display config call failed (%s), registering again" % e)
            self.dc = dm.DisplayConfig("stone-display-service")
            return fn(self.dc)

    def current_hz(self):
        return self.hz_of.get(self._call(lambda dc: dc.active()), 0)

    def set_hz(self, hz):
        if hz not in self.rates:
            raise ValueError("%d Hz is not one of the panel's rates %s" % (hz, sorted(self.rates)))
        before = self.current_hz()
        if before != hz:
            # set_active() also asks for a screen refresh, so a still screen switches too
            self._call(lambda dc: dc.set_active(self.rates[hz]))
        now = self.current_hz()
        if now != hz:
            raise RuntimeError("asked for %d Hz, the composer reports %d Hz" % (hz, now))
        return before, now


def saved():
    try:
        with open(RATE_FILE) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def save(hz):
    os.makedirs(os.path.dirname(RATE_FILE), exist_ok=True)
    tmp = RATE_FILE + ".tmp"
    with open(tmp, "w") as f:
        f.write("%d\n" % hz)
    os.replace(tmp, RATE_FILE)


class Display(dbus.service.Object):
    def __init__(self, bus, panel):
        super().__init__(bus, OBJECT_PATH)
        self.panel = panel

    @dbus.service.method(INTERFACE, in_signature="u", out_signature="")
    def SetRefreshRate(self, hz):
        hz = int(hz)
        try:
            before, now = self.panel.set_hz(hz)
        except ValueError as e:
            raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.InvalidRate")
        except RuntimeError as e:
            raise dbus.exceptions.DBusException(str(e), name=INTERFACE + ".Error.Failed")
        save(hz)
        if before != now:
            log("refresh rate %d Hz (was %d Hz)" % (now, before))
            self.PropertiesChanged(INTERFACE, {"RefreshRate": dbus.UInt32(now)}, [])

    def props(self):
        return {"RefreshRates": dbus.Array([dbus.UInt32(h) for h in sorted(self.panel.rates)], signature="u"),
                "RefreshRate": dbus.UInt32(self.panel.current_hz())}

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        props = self.props() if interface == INTERFACE else {}
        if name not in props:
            raise dbus.exceptions.DBusException("no property %s.%s" % (interface, name),
                                                name="org.freedesktop.DBus.Error.UnknownProperty")
        return props[name]

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.props() if interface == INTERFACE else {}

    @dbus.service.signal(dbus.PROPERTIES_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    @dbus.service.method(dbus.INTROSPECTABLE_IFACE, in_signature="", out_signature="s")
    def Introspect(self):
        return """<node>
  <interface name="%s">
    <method name="SetRefreshRate"><arg name="hz" type="u" direction="in"/></method>
    <property name="RefreshRates" type="au" access="read"/>
    <property name="RefreshRate" type="u" access="read"/>
  </interface>
  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
    <method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
    <signal name="PropertiesChanged"><arg type="s"/><arg type="a{sv}"/><arg type="as"/></signal>
  </interface>
</node>""" % INTERFACE


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    panel = Panel()
    want = saved()
    if want is not None:
        try:
            before, now = panel.set_hz(want)
            if before != now:
                log("saved rate %d Hz set (was %d Hz)" % (now, before))
        except (ValueError, RuntimeError) as e:
            log("saved rate %d Hz not applied: %s" % (want, e))
    log("refresh rate %d Hz at start" % panel.current_hz())
    bus = dbus.SystemBus()
    Display(bus, panel)
    name = dbus.service.BusName(BUS_NAME, bus)  # noqa: F841 (the unit waits for it: Type=dbus)
    GLib.MainLoop().run()


if __name__ == "__main__":
    sys.exit(main())
