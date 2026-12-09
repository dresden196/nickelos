# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

# DisplayLink docks and adapters: evdi is the kernel module DisplayLink's
# manager draws its displays through, and libevdi the library it uses for
# that. The manager itself is DisplayLink's closed program, which NickelOS
# doesn't ship; you install it on the Gentoo side, where this package (same
# name as GURU's) counts as installed. Its module has to come from the image:
# NickelOS loads only modules signed with the build's key, from the system
# partition, so one built on the device would be refused. Built here against
# the board kernel and signed; the kernel's := dependency and
# nickel-build-stock's module check rebuild it for every kernel. Not loaded
# at boot: DisplayLink's service loads it (modprobe evdi) when it starts.
# Chrome shows evdi's displays like any other (ChromeOS's DisplayLink path).

EAPI=7

inherit toolchain-funcs

DESCRIPTION="Extensible Virtual Display Interface: DisplayLink's kernel module and library"
HOMEPAGE="https://github.com/DisplayLink/evdi"
SRC_URI="https://github.com/DisplayLink/${PN}/archive/v${PV}.tar.gz -> ${P}.tar.gz"

LICENSE="GPL-2 LGPL-2.1+"
SLOT="0/1"
KEYWORDS="*"
# The module is signed in src_compile; Portage's strip would break the
# signature.
RESTRICT="strip"

KERNEL_PKG="sys-kernel/nickel-kernel"
DEPEND="${KERNEL_PKG}:=
	x11-libs/libdrm"
RDEPEND="${KERNEL_PKG}:="

PATCHES=(
	# Our kernel has no virtual terminals (CONFIG_VT off, as ChromeOS's).
	"${FILESDIR}/${P}-without-vt.patch"
)

src_compile() {
	local kernel_out="${SYSROOT}/usr/src/linux"
	# The kernel's build directory points at its long-gone portage work dir
	# for sources; the cros-workon checkout is the same commit.
	local kernel_src="${CHROOT_SOURCE_ROOT:-/mnt/host/source}/src/third_party/kernel/gentoo-6.18"
	[[ -f ${kernel_src}/Makefile ]] || die "no kernel sources at ${kernel_src}"

	# kbuild reads ARCH, CFLAGS and LDFLAGS from the environment; portage's
	# values (ARCH=amd64, user flags) are not the kernel's. CONFIG_DRM_EVDI
	# names the module for an out-of-tree build (evdi's Kbuild).
	# KCFLAGS=-Wno-error: evdi probes the kernel's API with conftest.sh,
	# compiling snippets with the kernel's flags, and our kernel has
	# CONFIG_WERROR: a probe's unused static function then failed it, evdi
	# took nearly every API for missing and didn't build on 6.18. conftest
	# adds its own -Werror for what it tests (implicit declarations, pointer
	# types).
	env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CPPFLAGS \
		emake -C "${kernel_src}" O="${kernel_out}" M="${S}/module" \
		ARCH=x86_64 LLVM=1 CC="$(tc-getCC)" LD=ld.lld \
		KCFLAGS=-Wno-error CONFIG_DRM_EVDI=m modules

	# Strip, then sign: a signature covers the file as shipped.
	$(tc-getSTRIP) --strip-debug module/evdi.ko || die
	"${kernel_out}/scripts/sign-file" sha256 \
		"${kernel_out}/certs/signing_key.pem" \
		"${kernel_out}/certs/signing_key.x509" \
		module/evdi.ko || die "signing evdi.ko failed"

	emake -C library CC="$(tc-getCC)"
}

src_install() {
	local kver
	kver=$(<"${SYSROOT}/usr/src/linux/include/config/kernel.release") || die
	insinto "/lib/modules/${kver}/extra"
	doins module/evdi.ko

	emake -C library DESTDIR="${D}" PREFIX="${EPREFIX}/usr" \
		LIBDIR="${EPREFIX}/usr/$(get_libdir)" install
	insinto /usr/include
	doins library/evdi_lib.h
	dodoc README.md
}

pkg_postinst() {
	local kver
	kver=$(<"${SYSROOT}/usr/src/linux/include/config/kernel.release") || die
	depmod -b "${ROOT:-/}" -a "${kver}" || die "depmod failed"
}
