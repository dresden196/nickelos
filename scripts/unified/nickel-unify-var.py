#!/usr/bin/env python3
# NickelOS's image step (nickel-unify): the directories the image's packages
# have in /var, as a tmpfiles.d file, so startup makes them.
#
# On other distributions a package brings its directories in /var. The image
# has no /var (it's on the data partition, and chromeos_startup applies
# tmpfiles.d to it), so a package counted on somebody naming each: LXC's
# /var/lib/lxc/rootfs was missing on every new installation, and no container
# of LXC's or Incus's started (release-bugs 67; the test PCs had it from an
# older build). From the packages' own records instead, with the mode and
# owner the package gives it. Nothing that a tmpfiles.d file names already.
#   nickel-unify-var.py ROOT BOARD_ROOT GENTOO_ROOT
import glob
import os
import stat
import sys

R, B, G = sys.argv[1:4]
OUT = 'usr/lib/tmpfiles.d/nickel-var.conf'
# Made by the system itself, or not a package's to keep.
SKIP = ('/var/run', '/var/lock', '/var/tmp', '/var/db/pkg', '/var/empty')


def names(path):
    out = {}
    for line in open(os.path.join(R, path)):
        f = line.split(':')
        if len(f) > 2:
            out.setdefault(int(f[2]), f[0])
    return out


users, groups = names('etc/passwd'), names('etc/group')
listed = set()
for conf in glob.glob(os.path.join(R, 'usr/lib/tmpfiles.d/*.conf')):
    if conf.endswith('/' + os.path.basename(OUT)):
        continue
    for line in open(conf, errors='replace'):
        f = line.split()
        if len(f) > 1 and f[0][0] in 'dDqQvL':
            listed.add(f[1].rstrip('/'))
want = {}
for contents in sorted(glob.glob(os.path.join(R, 'var/db/pkg/*/*/CONTENTS'))):
    pkg = '/'.join(contents.split('/')[-3:-1])
    for line in open(contents, errors='surrogateescape'):
        if not line.startswith('dir /var/'):
            continue
        d = line[4:].rstrip('\n')
        if d in listed or d.startswith(SKIP) or any(c.isspace() for c in d):
            continue
        want.setdefault(d, pkg)
lines = []
for d in sorted(want):
    mode, uid, gid = 0o755, 0, 0
    for root in (G, B):
        try:
            st = os.lstat(root + d)
        except OSError:
            continue
        if stat.S_ISDIR(st.st_mode):
            mode, uid, gid = stat.S_IMODE(st.st_mode), st.st_uid, st.st_gid
            break
    # An owner the image doesn't know would be nobody's.
    lines.append('d %s %04o %s %s -\n' % (d, mode, users.get(uid, 'root'), groups.get(gid, 'root')))
with open(os.path.join(R, OUT), 'w') as f:
    f.write('# NickelOS: the directories the image\'s packages have in /var\n'
            '# (nickel-unify-var.py, from their records).\n')
    f.writelines(lines)
print('/var: %d directories of packages, for startup to make (%s)' % (len(lines), OUT))
