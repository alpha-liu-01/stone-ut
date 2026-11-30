#!/usr/bin/python3 -I
"""Functional test of /dev/ntsync (docs/roadmap-release.md item 19).

Runs as phablet once the module is loaded (/dev/ntsync is 0666):
    python3 -I stone-ntsync-test.py
Each check prints "ok" or "FAIL"; the last line counts them. The timeout
checks go through the module's own copy of schedule_hrtimeout_range_clock()
(both clocks, an already expired time and an infinite one); the wake checks
use a forked process, as Wine shares these objects between processes.
"""
import ctypes
import errno
import os
import signal
import struct
import sys
import time

U64_MAX = (1 << 64) - 1
WAIT_REALTIME = 0x1


def _ioc(direction, nr, size):
    return (direction << 30) | (size << 16) | (ord("N") << 8) | nr


W, R, WR = 1, 2, 3
CREATE_SEM = _ioc(W, 0x80, 8)
SEM_RELEASE = _ioc(WR, 0x81, 4)
WAIT_ANY = _ioc(WR, 0x82, 40)
WAIT_ALL = _ioc(WR, 0x83, 40)
CREATE_MUTEX = _ioc(W, 0x84, 8)
MUTEX_UNLOCK = _ioc(WR, 0x85, 8)
MUTEX_KILL = _ioc(W, 0x86, 4)
CREATE_EVENT = _ioc(W, 0x87, 8)
EVENT_SET = _ioc(R, 0x88, 4)
SEM_READ = _ioc(R, 0x8B, 8)
MUTEX_READ = _ioc(R, 0x8C, 8)
EVENT_READ = _ioc(R, 0x8D, 8)

results = []


def check(name, cond, detail=""):
    results.append(bool(cond))
    print("%s  %s%s" % ("ok  " if cond else "FAIL", name, (": " + detail) if detail else ""), flush=True)


libc = ctypes.CDLL(None, use_errno=True)
libc.ioctl.argtypes = [ctypes.c_int, ctypes.c_ulong, ctypes.c_void_p]


def raw_ioctl(fd, code, buf):
    """ioctl returning its integer result (fcntl.ioctl only returns the buffer)."""
    cbuf = ctypes.create_string_buffer(bytes(buf), len(buf))
    r = libc.ioctl(fd, code, cbuf)
    if r < 0:
        e = ctypes.get_errno()
        raise OSError(e, os.strerror(e))
    return r, cbuf.raw


def new_obj(dev, code, a, b):
    fd, _ = raw_ioctl(dev, code, struct.pack("II", a, b))
    return fd


def read2(obj, code):
    _, out = raw_ioctl(obj, code, b"\0" * 8)
    return struct.unpack("II", out)


def wait(dev, objs, timeout, flags=0, owner=0, all_=False):
    arr = (ctypes.c_uint32 * len(objs))(*objs)
    args = struct.pack("QQIIIIII", timeout, ctypes.addressof(arr), len(objs), 0, flags, owner, 0, 0)
    _, out = raw_ioctl(dev, WAIT_ALL if all_ else WAIT_ANY, args)
    return struct.unpack("QQIIIIII", out)[3]  # index


def mono_ns():
    return time.clock_gettime_ns(time.CLOCK_MONOTONIC)


def real_ns():
    return time.clock_gettime_ns(time.CLOCK_REALTIME)


def timed(fn):
    t = time.monotonic()
    try:
        r = fn()
        e = None
    except OSError as ex:
        r, e = None, ex.errno
    return r, e, (time.monotonic() - t) * 1000


def main():
    st = os.stat("/dev/ntsync")
    check("/dev/ntsync is a 0666 character device",
          (st.st_mode & 0o170000) == 0o020000 and (st.st_mode & 0o777) == 0o666, oct(st.st_mode & 0o777))
    dev = os.open("/dev/ntsync", os.O_RDWR | os.O_CLOEXEC)

    # Semaphore: a signaled wait takes a count; release returns the old count.
    sem = new_obj(dev, CREATE_SEM, 1, 2)
    idx = wait(dev, [sem], mono_ns() + 1_000_000_000)
    check("semaphore: wait on count 1 returns at once", idx == 0 and read2(sem, SEM_READ) == (0, 2))
    _, out = raw_ioctl(sem, SEM_RELEASE, struct.pack("I", 1))
    check("semaphore: release returns the old count", struct.unpack("I", out)[0] == 0 and read2(sem, SEM_READ) == (1, 2))
    wait(dev, [sem], 0)  # take it back to 0

    # Timeouts, through the module's schedule_hrtimeout_range_clock().
    _, e, ms = timed(lambda: wait(dev, [sem], mono_ns() + 100_000_000))
    check("timeout, monotonic clock, 100 ms", e == errno.ETIMEDOUT and 95 <= ms < 400, "%s after %.1f ms" % (errno.errorcode.get(e), ms))
    _, e, ms = timed(lambda: wait(dev, [sem], real_ns() + 100_000_000, flags=WAIT_REALTIME))
    check("timeout, realtime clock, 100 ms", e == errno.ETIMEDOUT and 95 <= ms < 400, "%s after %.1f ms" % (errno.errorcode.get(e), ms))
    _, e, ms = timed(lambda: wait(dev, [sem], 0))
    check("timeout already past (0)", e == errno.ETIMEDOUT and ms < 50, "%s after %.1f ms" % (errno.errorcode.get(e), ms))

    # Wake from another process: an auto-reset event set 50 ms later.
    ev = new_obj(dev, CREATE_EVENT, 0, 0)
    pid = os.fork()
    if pid == 0:
        time.sleep(0.05)
        raw_ioctl(ev, EVENT_SET, b"\0" * 4)
        os._exit(0)
    idx, e, ms = timed(lambda: wait(dev, [ev], mono_ns() + 2_000_000_000))
    os.waitpid(pid, 0)
    check("event set by another process wakes the wait", idx == 0 and 40 <= ms < 1000 and read2(ev, EVENT_READ) == (0, 0), "after %.1f ms" % ms)

    # Infinite timeout (U64_MAX: no timer, plain schedule()).
    pid = os.fork()
    if pid == 0:
        time.sleep(0.05)
        raw_ioctl(ev, EVENT_SET, b"\0" * 4)
        os._exit(0)
    idx, e, ms = timed(lambda: wait(dev, [ev], U64_MAX))
    os.waitpid(pid, 0)
    check("infinite wait woken by another process", idx == 0 and e is None, "after %.1f ms" % ms)

    # A signal interrupts an infinite wait (the -ERESTARTSYS path).
    class Alarm(Exception):
        pass

    def on_alarm(signum, frame):
        raise Alarm()

    old = signal.signal(signal.SIGALRM, on_alarm)
    signal.setitimer(signal.ITIMER_REAL, 0.1)
    t = time.monotonic()
    try:
        wait(dev, [ev], U64_MAX)
        interrupted = False
    except Alarm:
        interrupted = True
    ms = (time.monotonic() - t) * 1000
    signal.signal(signal.SIGALRM, old)
    check("a signal interrupts an infinite wait", interrupted and ms < 1000, "after %.1f ms" % ms)

    # Wait for all: a semaphore and a free mutex, taken together by owner 123.
    sem2 = new_obj(dev, CREATE_SEM, 1, 1)
    mtx = new_obj(dev, CREATE_MUTEX, 0, 0)
    idx = wait(dev, [sem2, mtx], mono_ns() + 1_000_000_000, owner=123, all_=True)
    check("wait all: semaphore and mutex taken together",
          read2(sem2, SEM_READ) == (0, 1) and read2(mtx, MUTEX_READ) == (123, 1))
    _, e, _ = timed(lambda: wait(dev, [sem2, mtx], mono_ns() + 50_000_000, owner=123, all_=True))
    check("wait all: not signaled while the semaphore is 0", e == errno.ETIMEDOUT)
    raw_ioctl(mtx, MUTEX_UNLOCK, struct.pack("II", 123, 0))
    check("mutex unlock by its owner", read2(mtx, MUTEX_READ) == (0, 0))

    # An abandoned mutex: killed owner, the next waiter gets EOWNERDEAD.
    mtx2 = new_obj(dev, CREATE_MUTEX, 5, 1)
    raw_ioctl(mtx2, MUTEX_KILL, struct.pack("I", 5))
    _, e, _ = timed(lambda: wait(dev, [mtx2], mono_ns() + 1_000_000_000, owner=7))
    check("killed owner: next waiter gets EOWNERDEAD and the mutex", e == errno.EOWNERDEAD and read2(mtx2, MUTEX_READ) == (7, 1))

    # Ping-pong between two processes through two auto-reset events.
    rounds = 2000
    a = new_obj(dev, CREATE_EVENT, 0, 0)
    b = new_obj(dev, CREATE_EVENT, 0, 0)
    pid = os.fork()
    if pid == 0:
        for _ in range(rounds):
            wait(dev, [a], U64_MAX)
            raw_ioctl(b, EVENT_SET, b"\0" * 4)
        os._exit(0)
    t = time.monotonic()
    for _ in range(rounds):
        raw_ioctl(a, EVENT_SET, b"\0" * 4)
        wait(dev, [b], mono_ns() + 5_000_000_000)
    us = (time.monotonic() - t) * 1e6 / rounds
    _, status = os.waitpid(pid, 0)
    check("ping-pong, %d rounds between two processes" % rounds, status == 0, "%.1f us a round (Python included)" % us)

    for fd in (sem, ev, sem2, mtx, mtx2, a, b, dev):
        os.close(fd)
    print("%d of %d checks passed" % (sum(results), len(results)))
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
