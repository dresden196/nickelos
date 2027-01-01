#!/usr/bin/env python3
"""Regenerate sys-kernel/linux-firmware-nickel: file list, LICENSE, license texts.

Run on the build host after `setup_board --board=nickel` and after emerging
sys-kernel/linux-firmware and sys-firmware/sof-firmware for the board, and
again whenever LINUX_FIRMWARE in profiles/base/make.defaults changes or the
ebuild moves to a new upstream release.

  gen-firmware-list.py <flex-firmware-list> <upstream-src-dir> <board-sysroot> <src-root> [modules-dir]

flex-firmware-list: one path per line, relative to /lib/firmware, taken from a
    ChromeOS Flex image (find lib/firmware on its ROOT-A). Only the names are
    used, as the selection of hardware to support.
upstream-src-dir: the extracted linux-firmware-<PV> tarball the ebuild uses.
board-sysroot: e.g. /srv/nickel/src/out/build/nickel
src-root: the ChromiumOS source root (for the existing license directories),
    e.g. /srv/nickel/src
modules-dir: the board kernel's modules, e.g.
    /srv/nickel/src/out/build/nickel/lib/modules/6.18.65-g<commit>. Every
    firmware file any of its drivers names (MODULE_FIRMWARE) is added to
    Flex's selection, as far as upstream has it: Flex's image is a list of
    the hardware Google tested, and other distributions ship all of
    linux-firmware (release-bugs 47, a GPU without its firmware shows nothing
    past the splash; 63, everything else). Users can't add a file themselves
    (LoadPin). Give it on every run. nickel-build-stock stops when a driver
    names a file that upstream has and the image doesn't: run this again.

Writes:
    sys-kernel/linux-firmware-nickel/files/firmware.list
    the LICENSE block of the ebuild (between the GENERATED markers)
    licenses/<name> for licenses the tree does not already carry
"""
import fnmatch
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

flex_list, upstream, sysroot, src_root = sys.argv[1:5]
modules = sys.argv[5] if len(sys.argv) > 5 else None
overlay = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
pkgdir = os.path.join(overlay, "sys-kernel", "linux-firmware-nickel")
ebuild = sorted(glob.glob(os.path.join(pkgdir, "linux-firmware-nickel-*.ebuild")))[-1]

# Stage exactly the way the ebuild does, so WHENCE "Link:" entries exist.
stage = tempfile.mkdtemp(prefix="lfw-stage-")
subprocess.run([os.path.join(upstream, "copy-firmware.sh"), stage], cwd=upstream,
               check=True, stdout=subprocess.DEVNULL)

# 1. Selection: Flex's set minus what the board's own packages install, minus
#    what upstream does not carry, closed over symlinks.
want = [l.rstrip("\n") for l in open(flex_list) if l.strip()]
# The drivers' own lists (MODULE_FIRMWARE), from the kernel we ship. Some
# name a pattern (brcmfmac: a file per board).
if modules:
    kos = glob.glob(os.path.join(modules, "**", "*.ko*"), recursive=True)
    if not any(os.path.basename(k).startswith("amdgpu.ko") for k in kos):
        sys.exit(f"no kernel modules under {modules}")
    named = set()
    for i in range(0, len(kos), 200):
        out = subprocess.run(["modinfo", "-F", "firmware"] + kos[i:i + 200], check=True,
                             capture_output=True, text=True).stdout
        named.update(l.strip() for l in out.splitlines() if l.strip())
    everything = [os.path.relpath(os.path.join(r, n), stage)
                  for r, ds, fs in os.walk(stage) for n in fs + ds
                  if n in fs or os.path.islink(os.path.join(r, n))]
    for pattern in [n for n in named if "*" in n]:
        named.discard(pattern)
        named.update(fnmatch.filter(everything, pattern))
    want += sorted(named - set(want))
else:
    print("no modules-dir: Flex's selection only", file=sys.stderr)
# Whole upstream directories, for what drivers load by names no module lists:
# intel/avs, the audio DSP firmware and topologies of Apollo Lake
# Chromebooks (2 MB; the topologies are named per board at runtime), and
# cirrus and ti, the tuning of laptops' speaker amplifiers (CS35L41, CS35L56,
# TAS2781: a file per laptop, named from its ID; without it the speakers stay
# silent or quiet).
for d in ("intel/avs", "cirrus", "ti"):
    for root, _, files in os.walk(os.path.join(stage, d)):
        for name in files:
            p = os.path.relpath(os.path.join(root, name), stage)
            if p not in want:
                want.append(p)
owned = set()
for pkg in ("sys-kernel/linux-firmware-", "sys-firmware/sof-firmware-",
            "net-wireless/wireless-regdb-"):
    for contents in glob.glob(os.path.join(sysroot, "var/db/pkg", pkg + "*", "CONTENTS")):
        # Not ours: linux-firmware-nickel matches the pattern too, and once
        # installed it would count every file of the last list as the
        # board's (a rerun then kept only the new GPU files).
        if "/linux-firmware-nickel-" in contents:
            continue
        for line in open(contents):
            kind, _, rest = line.partition(" ")
            if kind in ("obj", "sym") and rest.startswith("/lib/firmware/"):
                # CONTENTS: "obj <path> <md5> <mtime>" / "sym <path> -> <tgt> <mtime>"
                path = rest.rsplit(" ", 2)[0] if kind == "obj" else rest.split(" -> ")[0]
                owned.add(path[len("/lib/firmware/"):])
if not any(o for o in owned):
    sys.exit(f"no firmware package CONTENTS under {sysroot}; emerge them first")

present = lambda p: os.path.lexists(os.path.join(stage, p))


def through_links(p):
    """P, and where a directory in its path is a link (NVIDIA's chips share a
    family's firmware that way), the links and the real path instead: copied
    through the link, every chip got its own 50 MB (16883.39.9 ran out of
    room)."""
    parts, at, links = p.split("/"), "", set()
    for i, part in enumerate(parts):
        q = os.path.normpath(os.path.join(at, part))
        while i < len(parts) - 1 and os.path.islink(os.path.join(stage, q)):
            links.add(q)
            q = os.path.normpath(os.path.join(os.path.dirname(q),
                                              os.readlink(os.path.join(stage, q))))
        at = q
    return links | {at}


sel, missing = set(), []
for p in want:
    if p in owned:
        continue
    if present(p):
        sel |= through_links(p)
    else:
        missing.append(p)
changed = True
while changed:
    changed = False
    for p in list(sel):
        full = os.path.join(stage, p)
        if os.path.islink(full):
            t = os.path.normpath(os.path.join(os.path.dirname(p), os.readlink(full)))
            if os.path.isdir(os.path.join(stage, t)):
                continue  # what is wanted from it is listed by its real path
            new = through_links(t) - sel - owned
            if new:
                if not present(t):
                    sys.exit(f"link {p} -> {t}: target missing upstream")
                sel |= new
                changed = True

with open(os.path.join(pkgdir, "files", "firmware.list"), "w") as f:
    f.write("# Generated by scripts/gen-firmware-list.py. Do not edit by hand.\n")
    f.write("\n".join(sorted(sel)) + "\n")

# 2. Licenses, from WHENCE. Each "Driver:" block lists File/RawFile/Link lines
#    and Licence/License lines; every license a block names is applied to every
#    file in it. That over-attributes in a few mixed blocks, which only adds
#    license texts to the credits page, never drops one.
SEP = re.compile(r"^-{10,}\s*$")
REF = re.compile(r"\b(LICEN[CS]E\.[\w.+-]+|GPL-[23]\.0[\w+-]*|Apache-2\.0|MIT)\b")
file_lics, files, lics = {}, [], set()


def flush():
    global files, lics
    for f in files:
        file_lics.setdefault(f, set()).update(lics)
    files, lics = [], set()


for line in open(os.path.join(upstream, "WHENCE"), errors="replace"):
    if SEP.match(line):
        flush()
        continue
    m = re.match(r"^(?:File|RawFile|Link):\s*(.+?)\s*(?:->.*)?$", line)
    if m:
        files.append(m.group(1).strip().strip('"'))
        continue
    if re.match(r"^Licen[cs]e:", line):
        lics.update(REF.findall(line))
flush()

# Map upstream names to the names license directories already use.
RENAME = {"GPL-2.0": "GPL-2", "GPL-2.0-only": "GPL-2", "GPL-2.0-or-later": "GPL-2+",
          "GPL-3.0": "GPL-3", "GPL-3.0-only": "GPL-3", "Apache-2.0": "Apache-2.0"}
needed, unlicensed = set(), []
for p in sel:
    names = file_lics.get(p)
    if not names:
        unlicensed.append(p)
        continue
    needed.update(RENAME.get(n, n) for n in names)
# Files WHENCE has no entry for fall under the umbrella of upstream's tree; we
# record WHENCE itself for them (it carries the per-vendor terms).
if unlicensed:
    needed.add("linux-firmware-WHENCE")

licdirs = [os.path.join(src_root, "src/third_party", d, "licenses")
           for d in ("portage-stable", "chromiumos-overlay", "eclass-overlay")]
ours = os.path.join(overlay, "licenses")
os.makedirs(ours, exist_ok=True)
copied = []
for n in sorted(needed):
    if any(os.path.exists(os.path.join(d, n)) for d in licdirs):
        continue
    if n == "linux-firmware-WHENCE":
        src = os.path.join(upstream, "WHENCE")
    else:
        orig = {v: k for k, v in RENAME.items()}.get(n, n)
        src = next((s for s in (os.path.join(upstream, "LICENSES", orig),
                                os.path.join(upstream, orig)) if os.path.exists(s)), None)
        if src is None:
            sys.exit(f"license {n} not in the tree and not in upstream LICENSES/")
    shutil.copyfile(src, os.path.join(ours, n))
    copied.append(n)

text = open(ebuild).read()
block = ("# BEGIN GENERATED LICENSE (scripts/gen-firmware-list.py)\n"
         'LICENSE="\n' + "".join(f"\t{n}\n" for n in sorted(needed)) + '"\n'
         "# END GENERATED LICENSE")
new, n = re.subn(r"# BEGIN GENERATED LICENSE.*?# END GENERATED LICENSE", block, text, flags=re.S)
if n != 1:
    sys.exit(f"{ebuild}: GENERATED LICENSE markers not found")
open(ebuild, "w").write(new)
shutil.rmtree(stage)

by = {}
for p in missing:
    d = p.split("/")[0] if "/" in p else "(top)"
    by[d] = by.get(d, 0) + 1
print(f"selected {len(sel)} files; not available upstream: "
      + ", ".join(f"{k}:{v}" for k, v in sorted(by.items(), key=lambda x: -x[1])))
print(f"licenses: {len(needed)} ({', '.join(sorted(needed))})")
print(f"license texts added to overlay: {', '.join(copied) or 'none'}")
if unlicensed:
    print(f"no WHENCE entry ({len(unlicensed)}): {unlicensed[:5]}")
