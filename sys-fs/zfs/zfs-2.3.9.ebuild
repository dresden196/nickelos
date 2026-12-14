# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=7

inherit autotools toolchain-funcs udev

DESCRIPTION="OpenZFS's tools (zpool, zfs, mount.zfs) and libraries, for NickelOS"
HOMEPAGE="https://github.com/openzfs/zfs"
# The same release as sys-fs/zfs-kmod: tools and modules must match.
SRC_URI="https://github.com/openzfs/zfs/releases/download/zfs-${PV}/zfs-${PV}.tar.gz"

LICENSE="CDDL"
SLOT="0/5"
KEYWORDS="*"

DEPEND="
	dev-libs/openssl:=
	net-libs/libtirpc:=
	sys-apps/util-linux
	sys-libs/zlib:=
	virtual/libudev:=
"
RDEPEND="${DEPEND}
	~sys-fs/zfs-kmod-${PV}
"

src_prepare() {
	default
	eautoreconf
}

src_configure() {
	# Gentoo's layout (mount finds mount.zfs in /sbin). No Python (the
	# arcstat-style scripts), no PAM, no init scripts or systemd units:
	# NickelOS imports no pool at startup; `sudo zpool import` does (the
	# guide's ZFS section).
	local myconf=(
		--bindir="${EPREFIX}/bin"
		--sbindir="${EPREFIX}/sbin"
		--localstatedir="${EPREFIX}/var"
		--with-config=user
		--with-udevdir="$(get_udevdir)"
		--with-vendor=gentoo
		--enable-shared
		--disable-static
		--disable-systemd
		--disable-sysvinit
		--disable-pam
		--disable-pyzfs
		--disable-nls
		--without-python
		# Found in the board otherwise, but not in the image: the libraries
		# then needed symbols nothing has (nickel-unify's check, 27.13).
		--without-libunwind
		# configure's kernel-compiler checks run even for the tools, with a
		# bare "gcc" unless told, which ChromeOS's wrappers refuse.
		KERNEL_CC="$(tc-getCC)"
	)
	econf "${myconf[@]}"
}

src_install() {
	default
	find "${ED}" -name '*.la' -delete || die
	# The test suite, initramfs hooks and init leftovers aren't used here.
	rm -rf "${ED}"/usr/share/zfs/{test-runner,zfs-tests,runfiles} \
		"${ED}"/usr/share/zfs/*.sh "${ED}"/usr/lib/dracut \
		"${ED}"/usr/share/initramfs-tools "${ED}"/etc/init.d \
		"${ED}"/etc/conf.d "${ED}"/etc/default || die
}
