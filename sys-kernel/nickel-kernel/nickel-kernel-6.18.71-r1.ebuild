# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=7

# NickelOS's kernel: Gentoo's sys-kernel/gentoo-sources, built the way
# ChromiumOS builds its own (cros-kernel: reven's splitconfig, modules,
# /boot), in place of chromeos-kernel-6_12 (docs/vision.md, "Gentoo's kernel
# in place of ChromeOS's"; each release takes the newest gentoo-sources Gentoo
# marks stable on amd64). The tree, src/third_party/kernel/gentoo-6.18:
#   - tag gentoo-sources-6.18.71: linux-6.18 (kernel.org) and
#     genpatches-6.18-82 base + extras, one commit each, checked against
#     Gentoo's Manifest: the same sources gentoo-sources-6.18.71 unpacks;
#   - branch nickel on it: chromeos/ (ChromeOS's config and scripts, which
#     cros-kernel reads), the ChromiumOS LSM and its fixes, our LSM
#     patches (memfds may run; one line per blocked symlink; two for overlayfs, formerly
#     patches/sys-kernel/chromeos-kernel-6_12), SELinux's
#     PERMISSIVE_DONTAUDIT, /proc/.../latency_sensitive (resourced writes
#     it) and dm-verity's ChromeOS table format (imageloader mounts every DLC
#     with it), each from chromeos-6.12. NTSYNC is upstream since 6.14.
# NickelOS's config additions stay in profiles/base/bashrc/nickel-kernel.bashrc.

CROS_WORKON_COMMIT="9acce7365b9fcb466bc29f17eda2196e86928759"
CROS_WORKON_TREE="396118ffd8d79823f127bfbf427527dbb6b5a0e0"
CROS_WORKON_PROJECT="nickelos/kernel-gentoo"
CROS_WORKON_LOCALNAME="kernel/gentoo-6.18"
CROS_WORKON_EGIT_BRANCH="nickel"

AFDO_LOCATION=""
AFDO_PROFILE_VERSION=""
ARM_AFDO_PROFILE_VERSION=""
AFDO_FROZEN_PROFILE_VERSION=""
ARM_AFDO_FROZEN_PROFILE_VERSION=""

inherit cros-workon cros-kernel

HOMEPAGE="https://wiki.gentoo.org/wiki/Kernel"
DESCRIPTION="NickelOS's kernel: Gentoo's gentoo-sources 6.18 with the ChromiumOS LSM"
KEYWORDS="*"

# Both install the kernel and its modules.
RDEPEND="!sys-kernel/chromeos-kernel-6_12"
