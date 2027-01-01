#!/usr/bin/env python3
"""Make snd-dummy look like another PC's sound card, from its alsa-info dump.

Runs in the test VM, as root (sound-profiles-test.sh copies it there). The
kernel refuses modules it didn't sign, so no fake driver of our own: the card
is snd-dummy's, the machine's mixer controls and jacks are added to it as
user controls, with their types, ranges, dB scales and values, and the
machine's profile is copied to where the lookup finds it for "Dummy".

  fake-sound-card.py controls DUMP CARD     add the controls (CARD: its id, e.g.
                                            bytcrrt5640), with every switch off
                                            and no jack plugged in: the profile
                                            has to turn on what's needed
  fake-sound-card.py profile DUMP CARD OUT [FROM=TO...]
                                            a copy of ./ucm2 in OUT
                                            whose profile for Dummy is CARD's.
                                            FROM=TO: PCM numbers to change, as
                                            snd-dummy has 0 to 3 only
  fake-sound-card.py get|set NAME [VALUE]   a boolean control (a jack, a switch)
"""
import ctypes as C
import os
import re
import shlex
import shutil
import sys

UCM2 = "ucm2"  # the test's own copy of /usr/share/alsa/ucm2
IFACES = {"CARD": 0, "HWDEP": 1, "MIXER": 2, "PCM": 3}
A = C.CDLL("libasound.so.2")
A.snd_strerror.restype = C.c_char_p


def check(rc, what):
    if rc < 0:
        raise RuntimeError(f"{what}: {A.snd_strerror(rc).decode()}")
    return rc


def controls_of(dump, card):
    """The controls in the dump's alsactl section, as dicts."""
    text = open(dump, errors="replace").read()
    m = re.search(rf"^state\.{re.escape(card)} \{{\n(.*?)^\}}", text, re.S | re.M)
    if not m:
        sys.exit(f"no state of card {card} in {dump}")
    for block in re.findall(r"^\tcontrol\.\d+ \{\n(.*?)^\t\}", m[1], re.S | re.M):
        ctl = {}
        for line in block.splitlines():
            words = shlex.split(line)
            if len(words) == 2 and words[1] != "{":
                ctl[words[0]] = words[1]
        yield ctl


class Card:
    def __init__(self):
        self.ctl = C.c_void_p()
        check(A.snd_ctl_open(C.byref(self.ctl), b"hw:fakecard", 0), "open hw:fakecard")

    def elem_id(self, name, iface="MIXER", index=0, device=0):
        e = C.c_void_p()
        A.snd_ctl_elem_id_malloc(C.byref(e))
        A.snd_ctl_elem_id_set_interface(e, IFACES[iface])
        A.snd_ctl_elem_id_set_name(e, name.encode())
        A.snd_ctl_elem_id_set_index(e, index)
        A.snd_ctl_elem_id_set_device(e, device)
        return e

    def value(self, e):
        v = C.c_void_p()
        A.snd_ctl_elem_value_malloc(C.byref(v))
        A.snd_ctl_elem_value_set_id(v, e)
        return v

    def add(self, c):
        """False for a kind no profile sets (IEC958 status, ELD bytes)."""
        kind, count = c["type"], int(c["count"])
        e = self.elem_id(c["name"], c["iface"], int(c.get("index", 0)),
                         int(c.get("device", 0)))
        vals = [c.get(f"value.{i}", c.get("value")) for i in range(count)]
        if kind == "BOOLEAN":
            check(A.snd_ctl_elem_add_boolean(self.ctl, e, count), c["name"])
            vals = [False] * count
        elif kind == "INTEGER":
            lo, hi = (int(x) for x in re.match(r"(-?\d+) - (-?\d+)", c["range"]).groups())
            check(A.snd_ctl_elem_add_integer(self.ctl, e, count, C.c_long(lo),
                                             C.c_long(hi), C.c_long(1)), c["name"])
            vals = [int(v) for v in vals]
            if "dbmin" in c:
                tlv = (C.c_uint * 4)(4, 8, int(c["dbmin"]) & 0xFFFFFFFF,
                                     int(c["dbmax"]) & 0xFFFFFFFF)
                check(A.snd_ctl_elem_tlv_write(self.ctl, e, tlv), c["name"] + " dB")
        elif kind == "ENUMERATED":
            items = []
            while f"item.{len(items)}" in c:
                # The kernel refuses an empty label, which some drivers have.
                items.append(c[f"item.{len(items)}"] or "-")
            labels = (C.c_char_p * len(items))(*(i.encode() for i in items))
            check(A.snd_ctl_elem_add_enumerated(self.ctl, e, count, len(items),
                                                labels), c["name"])
            vals = [items.index(v or "-") if (v or "-") in items else int(v) for v in vals]
        else:
            return False
        v = self.value(e)
        for i, x in enumerate(vals):
            if kind == "BOOLEAN":
                A.snd_ctl_elem_value_set_boolean(v, i, C.c_long(x))
            elif kind == "INTEGER":
                A.snd_ctl_elem_value_set_integer(v, i, C.c_long(x))
            else:
                A.snd_ctl_elem_value_set_enumerated(v, i, x)
        check(A.snd_ctl_elem_write(self.ctl, v), c["name"] + " value")
        return True

    def find(self, name):
        """A named boolean, on whichever interface it is."""
        for iface in ("CARD", "MIXER"):
            v = self.value(self.elem_id(name, iface))
            if A.snd_ctl_elem_read(self.ctl, v) >= 0:
                return v
        sys.exit(f"no control {name}")


def card_info(dump, card):
    text = open(dump, errors="replace").read()
    driver, name = re.search(
        rf"^ *\d+ \[{re.escape(card)} *\]: (\S+) - (.*)$", text, re.M).groups()
    m = re.search(rf"^Card hw:\d+ '{re.escape(card)}'/'(.*)'\n(.*\n)(.*\n)", text, re.M)
    comp = re.search(r"Components\s*: '(.*)'", m[3])
    return {"CardDriver": driver, "CardName": name.strip(), "CardLongName": m[1],
            "CardComponents": comp[1] if comp else ""}


def make_profile(dump, card, out, remap):
    info = card_info(dump, card)
    shutil.rmtree(out, ignore_errors=True)
    shutil.copytree(UCM2, out)
    src = f"{UCM2}/conf.d/{info['CardDriver']}"
    for f in (info["CardLongName"], info["CardDriver"]):
        if os.path.exists(f"{src}/{f}.conf"):
            break
    else:
        sys.exit(f"no profile for {info}")
    os.makedirs(f"{out}/conf.d/Dummy", exist_ok=True)
    shutil.copy(f"{src}/{f}.conf", f"{out}/conf.d/Dummy/Dummy.conf")
    # What the profile asks the kernel is this machine's answer, not Dummy's.
    for root, _, files in os.walk(out):
        for f in files:
            path = f"{root}/{f}"
            if not f.endswith(".conf") or path == f"{out}/ucm.conf" or os.path.islink(path):
                continue
            text = new = open(path, errors="surrogateescape").read()
            for k, v in info.items():
                new = new.replace("${%s}" % k, v)
            for a, b in remap:
                new = new.replace("hw:${CardId},%s\"" % a, "hw:${CardId},%s\"" % b)
                new = new.replace("${find-device:type=pcm,stream=capture,field=id,regex='%s'}" % a, b)
            if new != text:
                open(path, "w", errors="surrogateescape").write(new)
    print(info)


def main():
    cmd, args = sys.argv[1], sys.argv[2:]
    if cmd == "controls":
        card, added, skipped = Card(), 0, 0
        for c in controls_of(*args):
            if card.add(c):
                added += 1
            else:
                skipped += 1
        print(f"{added} controls added, {skipped} skipped (IEC958, bytes)")
    elif cmd == "profile":
        make_profile(*args[:3], [a.split("=") for a in args[3:]])
    elif cmd in ("get", "set"):
        card = Card()
        v = card.find(args[0])
        if cmd == "set":
            A.snd_ctl_elem_value_set_boolean(v, 0, C.c_long(int(args[1])))
            check(A.snd_ctl_elem_write(card.ctl, v), args[0])
        print(A.snd_ctl_elem_value_get_boolean(v, 0))
    else:
        sys.exit(__doc__)


main()
