#!/usr/bin/env python3
"""Keep one of a VM's cores from running anything, from outside (lockup-test.sh).

  stall-core.py soft SYM  a core at work in the kernel loops there, interrupts
                          on, preemption off: it answers, but runs nothing else
                          (a soft lockup). Not an idle core: the kernel never
                          counts one whose tick is stopped. SYM: the address of
                          __preempt_count in the VM's kernel; give a core work
                          first (dd from /dev/zero)
  stall-core.py hard      an idle core loops with its interrupts off: it
                          doesn't answer at all (a hard lockup)
  stall-core.py release   it goes on where it was

Through QEMU's gdb stub, on the VM of NICKEL_VMTEST_DIR: the kernel's own test
(LKDTM) needs debugfs, which the kernel's lockdown keeps closed. The core's
state before is kept in $D/stall-core.json.
"""
import json, os, socket, struct, sys

D = os.environ.get("NICKEL_VMTEST_DIR", "/srv/nickel/vmtest")
STATE = os.path.join(D, "stall-core.json")
SOCK = os.path.join(D, "gdb.sock")
RIP, EFLAGS, CS = 16 * 8, 17 * 8, 17 * 8 + 4
GS_BASE = 17 * 8 + 7 * 4 + 8
FREE = 0x80000000  # __preempt_count: nothing holds preemption off (no lock)


def monitor(line):
    s = socket.socket(socket.AF_UNIX)
    s.connect(os.path.join(D, "qmp.sock"))
    f = s.makefile("rw")
    f.readline()
    for c in ({"execute": "qmp_capabilities"},
              {"execute": "human-monitor-command", "arguments": {"command-line": line}}):
        f.write(json.dumps(c) + "\n")
        f.flush()
        while True:
            r = json.loads(f.readline())
            if "error" in r:
                sys.exit(f"monitor: {r['error']}")
            if "return" in r:
                break
    s.close()


class Gdb:
    """The VM stands still while this is connected."""

    def __init__(self):
        if os.path.exists(SOCK):
            os.unlink(SOCK)
        monitor(f"gdbserver unix:{SOCK},server=on,wait=off")
        self.s = socket.socket(socket.AF_UNIX)
        self.s.settimeout(10)
        self.s.connect(SOCK)
        self.cmd("?")

    def cmd(self, c):
        self.s.sendall(b"$%s#%02x" % (c.encode(), sum(c.encode()) & 255))
        while self.s.recv(1) != b"$":
            pass
        r = b""
        while (b := self.s.recv(1)) != b"#":
            r += b
        self.s.recv(2)
        self.s.sendall(b"+")
        r = r.decode()
        if r.startswith("E"):
            sys.exit(f"gdb stub: {c[:40]}: {r}")
        return r

    def cores(self):
        ids, r = [], self.cmd("qfThreadInfo")
        while r.startswith("m"):
            ids += r[1:].split(",")
            r = self.cmd("qsThreadInfo")
        return ids

    def regs(self, core):
        self.cmd("Hg" + core)
        return bytearray.fromhex(self.cmd("g"))

    def read(self, addr, n):
        return bytes.fromhex(self.cmd(f"m{addr:x},{n:x}"))

    def close(self):
        self.cmd("D")
        self.s.close()
        monitor("gdbserver none")


def u64(b, o):
    return struct.unpack_from("<Q", b, o)[0]


def stall(hard, sym=0):
    g = Gdb()
    for core in reversed(g.cores()):
        r = g.regs(core)
        rip, cs = u64(r, RIP), struct.unpack_from("<I", r, CS)[0]
        if cs & 3 or rip < 1 << 63:
            continue
        idle = g.read(rip - 1, 1) == b"\xf4"  # just past its hlt: no lock held
        count = 0
        if hard:
            if not idle:
                continue
        else:
            gs, flags = u64(r, GS_BASE), struct.unpack_from("<I", r, EFLAGS)[0]
            if idle or gs < 1 << 63 or not flags & 0x200:
                continue
            count = (gs + sym) & (1 << 64) - 1
            if struct.unpack("<I", g.read(count, 4))[0] != FREE:
                continue
        # The loop (jmp to itself) goes where no code is: the padding between
        # two functions.
        base = rip & ~0xfff
        page = g.read(base, 0x800) + g.read(base + 0x800, 0x800)
        pad = page.find(b"\xcc" * 8)
        if pad < 0:
            continue
        loop = base + pad + 2
        old = g.read(loop, 2)
        json.dump({"core": core, "regs": r.hex(), "loop": loop, "old": old.hex(),
                   "count": count},
                  open(STATE, "w"))
        g.cmd(f"M{loop:x},2:ebfe")
        struct.pack_into("<Q", r, RIP, loop)
        if count:
            g.cmd(f"M{count:x},4:{struct.pack('<I', FREE + 1).hex()}")
        if hard:
            flags = struct.unpack_from("<I", r, EFLAGS)[0] & ~0x200
            struct.pack_into("<I", r, EFLAGS, flags)
        g.cmd("G" + r.hex())
        g.close()
        print("an idle core stalled (hard)" if hard else "a core at work stalled (soft)")
        return
    g.close()
    sys.exit("no idle core found" if hard else "no core at work in the kernel found")


def release():
    st = json.load(open(STATE))
    g = Gdb()
    r = g.regs(st["core"])
    where = u64(r, RIP)
    if where != st["loop"]:
        # In an interrupt taken from the loop: the caller tries again.
        g.close()
        sys.exit(f"core {st['core']} is at {where:x}, not in the loop")
    if st.get("count"):
        now = struct.unpack("<I", g.read(st["count"], 4))[0]
        g.cmd(f"M{st['count']:x},4:{struct.pack('<I', now - 1).hex()}")
    g.cmd("G" + st["regs"])
    g.cmd(f"M{st['loop']:x},2:{st['old']}")
    g.close()
    print("the core released")


if __name__ == "__main__":
    what = sys.argv[1:]
    if what == ["hard"]:
        stall(True)
    elif len(what) == 2 and what[0] == "soft":
        stall(False, int(what[1], 16))
    elif what == ["release"]:
        release()
    else:
        sys.exit(__doc__)
