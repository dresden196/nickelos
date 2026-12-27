# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=7

# Broadcom's own Wi-Fi driver, wl, for the chips no open driver in the kernel
# can run here (release-bugs 55): the BCM4360, BCM4352 and BCM4331 of the
# 2012-2015 Macs, and older ones b43 needs firmware for that nobody may pass
# on. NickelOS loads only modules signed with its key, so users can't build
# it themselves as on other distributions.
#
# From Gentoo's net-wireless/broadcom-sta: Broadcom's sources (2015, no longer
# maintained) with the patches that Gentoo, Arch and others share for newer
# kernels. Broadcom's licence allows passing the software on with a copy of
# it, which goes into /usr/share/licenses.
#
# wl claims every network card of the "other" class, so it never loads by
# itself (blacklisted) and never binds by its table: 79-nickel-broadcom-wl.rules
# gives it the devices it is for, one by one.
inherit toolchain-funcs

COMMIT="6b1a7cc8dae345d249359b37dc2920776040beb2"
MY_P="hybrid-v35_64-nodebug-pcoem-${PV//./_}"

DESCRIPTION="Broadcom's Wi-Fi driver for the chips the kernel's open drivers can't run"
HOMEPAGE="https://www.broadcom.com/support/802.11 https://github.com/joanbm/broadcom-wl-linux-mainline"
SRC_URI="https://docs.broadcom.com/docs-and-downloads/docs/linux_sta/${MY_P}.tar.gz
	https://github.com/joanbm/broadcom-wl-linux-mainline/archive/${COMMIT}.tar.gz -> broadcom-wl-linux-mainline-${COMMIT}.tar.gz"

LICENSE="Broadcom GPL-2"
SLOT="0"
KEYWORDS="*"
RESTRICT="mirror strip"

KERNEL_PKG="sys-kernel/nickel-kernel"
DEPEND="${KERNEL_PKG}:="
RDEPEND="${KERNEL_PKG}:="

S="${WORKDIR}"

src_prepare() {
	eapply "${WORKDIR}/broadcom-wl-linux-mainline-${COMMIT}"/patches/*.patch
	eapply_user
}

src_compile() {
	local kernel_out="${SYSROOT}/usr/src/linux"
	local kernel_src="${CHROOT_SOURCE_ROOT:-/mnt/host/source}/src/third_party/kernel/gentoo-6.18"
	[[ -f ${kernel_src}/Makefile ]] || die "no kernel sources at ${kernel_src}"

	# API: cfg80211, which wpa_supplicant and shill speak (the kernel has no
	# wireless extensions). The warnings are clang's about 2015's style; the
	# kernel makes them errors. The casts are of a struct that starts with
	# the work_struct the callback is given.
	env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CPPFLAGS \
		emake -C "${kernel_src}" O="${kernel_out}" M="${S}" \
		ARCH=x86_64 LLVM=1 CC="$(tc-getCC)" LD=ld.lld \
		API=CFG80211 \
		KCFLAGS="-Wno-error -Wno-cast-function-type-strict -Wno-misleading-indentation -Wno-macro-redefined" \
		modules

	$(tc-getSTRIP) --strip-debug wl.ko || die
	"${kernel_out}/scripts/sign-file" sha256 \
		"${kernel_out}/certs/signing_key.pem" \
		"${kernel_out}/certs/signing_key.x509" \
		wl.ko || die "signing wl.ko failed"
}

src_install() {
	local kver
	kver=$(<"${SYSROOT}/usr/src/linux/include/config/kernel.release") || die
	insinto "/lib/modules/${kver}/extra"
	doins wl.ko

	insinto /lib/modprobe.d
	newins "${FILESDIR}"/modprobe.conf nickel-broadcom-wl.conf
	insinto /lib/udev/rules.d
	doins "${FILESDIR}"/79-nickel-broadcom-wl.rules
	insinto /usr/share/licenses/broadcom-wl
	newins lib/LICENSE.txt LICENSE.txt
}

pkg_postinst() {
	local kver
	kver=$(<"${SYSROOT}/usr/src/linux/include/config/kernel.release") || die
	depmod -b "${ROOT:-/}" -a "${kver}" || die "depmod failed"
}
