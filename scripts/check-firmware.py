#!/usr/bin/env python3
"""Every firmware file the shipped drivers name (MODULE_FIRMWARE) and upstream
linux-firmware has must be in the image: users can't add one (LoadPin), so a
driver without it is a device that doesn't work (release-bugs 63).

  check-firmware.py <board-sysroot>

Upstream's files are those WHENCE lists; linux-firmware-nickel installs it.
Run by nickel-build-stock before it makes an image."""
import fnmatch
import glob
import os
import re
import subprocess
import sys

root = sys.argv[1]
fw = os.path.join(root, "lib/firmware")
upstream = set()
for line in open(os.path.join(root, "usr/share/linux-firmware-nickel/WHENCE"), errors="replace"):
    m = re.match(r"(?:File|RawFile|Link):\s*(.+?)\s*(?:->.*)?$", line)
    if m:
        upstream.add(m.group(1).strip('"').replace("\\ ", " "))
have = set()
for r, _, files in os.walk(fw, followlinks=True):
    for n in files:
        if not os.path.exists(os.path.join(r, n)):
            sys.exit(f"{os.path.join(r, n)} leads nowhere")
        have.add(re.sub(r"\.(zst|xz)$", "", os.path.relpath(os.path.join(r, n), fw)))
kos = glob.glob(os.path.join(root, "lib/modules/*/**/*.ko*"), recursive=True)
if not upstream or not kos:
    sys.exit(f"no WHENCE or no kernel modules under {root}")
named = set()
for i in range(0, len(kos), 200):
    out = subprocess.run(["modinfo", "-F", "firmware"] + kos[i:i + 200], check=True,
                         capture_output=True, text=True).stdout
    named.update(n.strip() for n in out.splitlines() if n.strip())
for pattern in [n for n in named if "*" in n]:
    named.discard(pattern)
    named.update(fnmatch.filter(upstream, pattern))
missing = sorted((named & upstream) - have)
if missing:
    print(f"{len(missing)} firmware files that drivers name aren't in the image; "
          "run scripts/gen-firmware-list.py again:", file=sys.stderr)
    print("\n".join("  " + m for m in missing[:20]), file=sys.stderr)
    sys.exit(1)
print(f"firmware: all {len(named & upstream)} files the {len(kos)} modules name")
