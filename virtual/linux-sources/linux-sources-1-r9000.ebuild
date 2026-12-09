# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=7

# NickelOS's kernel is sys-kernel/nickel-kernel (Gentoo's gentoo-sources),
# not one of ChromiumOS's (chromiumos-overlay's virtual picks those by the
# kernel-* USE flag). The board keeps USE=kernel-6_12, which other packages
# read as "6.12 or newer" for kernel features; 6.18 has all of them.

DESCRIPTION="NickelOS's kernel (virtual)"
HOMEPAGE="https://nickelos.dev"
LICENSE="metapackage"
SLOT="0"
KEYWORDS="*"
S="${WORKDIR}"

RDEPEND="sys-kernel/nickel-kernel"
