#!/usr/bin/env python3
# NickelOS's image step (nickel-unify, after nickel-unify-os.py): the ebuilds
# the OS's Gentoo packages were built from, as a repository in the image,
# nickel-os, above Gentoo's.
#
# Your Gentoo layer syncs Gentoo's live tree, and Gentoo edits ebuilds in
# place: on 2026-11-27 mesa-26.1.8-r1, perf-6.19.12 and
# thin-provisioning-tools-1.3.1 lost LLVM 18 and 19 without a new revision.
# emerge -uDN (--newuse) takes such an edit for a change of flags and rebuilds
# the OS's package from today's tree, which needs newer OS packages than the
# OS's (masked: NickelOS updates bring those), and the world update stops.
# With the ebuilds the OS was built from in a repository Portage prefers,
# --newuse compares the OS's packages with their own ebuilds: only your
# changes count. Rebuilding an OS package with your own flags builds it from
# the same ebuild the OS used; a newer version (package.unmask) still comes
# from Gentoo's tree. An OS update brings the ebuilds of its own packages.
#
# For each of the image's records from Gentoo's repository: its ebuild, the
# package's Manifest, metadata.xml and files/, its metadata cache entry, and
# every eclass it inherits (the repository's own, so the cache entries stay
# valid whatever Gentoo's eclasses become). Masters: gentoo.
#   nickel-unify-os-repo.py VDB GENTOO_REPO OUT
import os, shutil, sys

VDB, REPO, OUT = sys.argv[1:4]


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ''


def package_name(cat, pf):
    """The package directory of CATEGORY/PF in the repository: the longest
    name with PF's ebuild in it."""
    names = [pn for pn in os.listdir(os.path.join(REPO, cat))
             if pf.startswith(pn + '-')
             and os.path.isfile(os.path.join(REPO, cat, pn, pf + '.ebuild'))]
    return max(names, key=len) if names else None


if os.path.exists(OUT):
    shutil.rmtree(OUT)
os.makedirs(os.path.join(OUT, 'profiles'))
os.makedirs(os.path.join(OUT, 'metadata', 'md5-cache'))
os.makedirs(os.path.join(OUT, 'eclass'))

copied, missing, eclasses, pkgdirs = 0, [], set(), set()
for cat in sorted(os.listdir(VDB)):
    if not os.path.isdir(os.path.join(REPO, cat)):
        continue
    for pf in sorted(os.listdir(os.path.join(VDB, cat))):
        if read(os.path.join(VDB, cat, pf, 'repository')) != 'gentoo':
            continue
        pn = package_name(cat, pf)
        if not pn:
            missing.append('%s/%s' % (cat, pf))
            continue
        src, dst = os.path.join(REPO, cat, pn), os.path.join(OUT, cat, pn)
        if (cat, pn) not in pkgdirs:
            pkgdirs.add((cat, pn))
            os.makedirs(dst)
            for name in ('Manifest', 'metadata.xml'):
                if os.path.isfile(os.path.join(src, name)):
                    shutil.copy2(os.path.join(src, name), dst)
            if os.path.isdir(os.path.join(src, 'files')):
                shutil.copytree(os.path.join(src, 'files'), os.path.join(dst, 'files'))
        shutil.copy2(os.path.join(src, pf + '.ebuild'), dst)
        copied += 1
        cache = os.path.join(REPO, 'metadata', 'md5-cache', cat, pf)
        if os.path.isfile(cache):
            os.makedirs(os.path.join(OUT, 'metadata', 'md5-cache', cat), exist_ok=True)
            shutil.copy2(cache, os.path.join(OUT, 'metadata', 'md5-cache', cat, pf))
            for line in read(cache).splitlines():
                if line.startswith('_eclasses_='):
                    eclasses.update(line[len('_eclasses_='):].split('\t')[0::2])
        eclasses.update(read(os.path.join(VDB, cat, pf, 'INHERITED')).split())

for name in sorted(eclasses):
    src = os.path.join(REPO, 'eclass', name + '.eclass')
    if os.path.isfile(src):
        shutil.copy2(src, os.path.join(OUT, 'eclass'))

with open(os.path.join(OUT, 'profiles', 'repo_name'), 'w') as f:
    f.write('nickel-os\n')
with open(os.path.join(OUT, 'metadata', 'layout.conf'), 'w') as f:
    f.write('# NickelOS: the ebuilds the OS\'s Gentoo packages were built from\n'
            '# (nickel-unify-os-repo.py); OS updates replace it.\n'
            'masters = gentoo\nthin-manifests = true\nsign-manifests = false\n'
            'sign-commits = false\ncache-formats = md5-dict\n')

size = sum(os.path.getsize(os.path.join(d, n)) for d, _, ns in os.walk(OUT) for n in ns)
print("the OS's ebuilds (nickel-os): %d of Gentoo's packages, %d eclasses, %.1f MB%s" % (
    copied, len(eclasses), size / 1e6,
    '; no ebuild in the tree for: ' + ' '.join(missing) if missing else ''))
