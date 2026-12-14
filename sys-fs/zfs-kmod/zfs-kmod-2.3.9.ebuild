# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=7

inherit autotools multiprocessing toolchain-funcs

DESCRIPTION="OpenZFS's kernel modules (spl, zfs), built and signed for NickelOS's kernel"
HOMEPAGE="https://github.com/openzfs/zfs"
# Gentoo's stable OpenZFS; 2.3.9 supports Linux 4.18 to 7.2.
SRC_URI="https://github.com/openzfs/zfs/releases/download/zfs-${PV}/zfs-${PV}.tar.gz"
S="${WORKDIR}/zfs-${PV}"

# CDDL, shipped built as Ubuntu ships it (docs/vision.md, "ZFS").
LICENSE="CDDL"
SLOT="0/${PVR}"
KEYWORDS="*"
IUSE="debug"
RESTRICT="strip"

KERNEL_PKG="sys-kernel/nickel-kernel"
DEPEND="${KERNEL_PKG}:="
RDEPEND="${KERNEL_PKG}:="

PATCHES=(
	# Gentoo's: configure's kernel probes take the whole kbuild toolchain
	# (GENTOO_MAKEARGS_EVAL), not only KERNEL_CC/LD/LLVM.
	"${FILESDIR}/${PN}-2.1.11-gentoo.patch"
)

src_prepare() {
	default
	eautoreconf
}

src_configure() {
	# The kernel's build directory (its Makefile includes the cros-workon
	# checkout, the commit nickel-kernel built) and its toolchain: clang and
	# lld as the kernel was built, ARCH=x86_64 (portage's ARCH is amd64).
	# Not KERNEL_LLVM=1: with it configure's compiler checks call a bare
	# "clang", which ChromeOS's wrappers refuse ("Do not call unprefixed
	# tools"); LLVM=1 reaches kbuild through GENTOO_MAKEARGS_EVAL (probes) and
	# the module build's command line.
	# kbuild reads CFLAGS, LDFLAGS and friends from the environment; portage's
	# are the userspace ones.
	unset CFLAGS CXXFLAGS LDFLAGS CPPFLAGS
	local kernel_out="${SYSROOT}/usr/src/linux"
	local kernel_src="${CHROOT_SOURCE_ROOT:-/mnt/host/source}/src/third_party/kernel/gentoo-6.18"
	[[ -f ${kernel_src}/Makefile ]] || die "no kernel sources at ${kernel_src}"
	local myconf=(
		--with-config=kernel
		--with-linux="${kernel_src}"
		--with-linux-obj="${kernel_out}"
		$(use_enable debug)
		KERNEL_CC="$(tc-getCC)"
		KERNEL_LD=ld.lld
		KERNEL_ARCH=x86_64
		GENTOO_MAKEARGS_EVAL="ARCH=x86_64 LLVM=1 CC=$(tc-getCC) LD=ld.lld"
		TEST_JOBS="$(makeopts_jobs)"
	)
	econf "${myconf[@]}"
}

src_compile() {
	unset CFLAGS CXXFLAGS LDFLAGS CPPFLAGS
	emake -C module LLVM=1
	local kernel_out="${SYSROOT}/usr/src/linux" ko
	# Strip, then sign: a signature covers the file as shipped. NickelOS's
	# kernel loads only signed modules.
	for ko in module/spl.ko module/zfs.ko; do
		$(tc-getSTRIP) --strip-debug "${ko}" || die
		"${kernel_out}/scripts/sign-file" sha256 \
			"${kernel_out}/certs/signing_key.pem" \
			"${kernel_out}/certs/signing_key.x509" \
			"${ko}" || die "signing ${ko} failed"
	done
}

src_install() {
	local kver
	kver=$(<"${SYSROOT}/usr/src/linux/include/config/kernel.release") || die
	insinto "/lib/modules/${kver}/extra"
	doins module/spl.ko module/zfs.ko
	# ARC, ZFS's cache, takes up to 5/8 of memory by default, and ChromeOS
	# counts it as used: Chrome would discard tabs while a pool is imported.
	# A quarter of the memory instead (kmod runs install commands with sh).
	insinto /etc/modprobe.d
	newins - zfs.conf <<-'EOF'
		# NickelOS: ZFS's ARC at a quarter of the memory (sys-fs/zfs-kmod).
		install zfs /sbin/modprobe --ignore-install zfs zfs_arc_max=$(( $(awk '/^MemTotal:/ {print $2}' /proc/meminfo) * 256 ))
	EOF
	dodoc AUTHORS COPYRIGHT META README.md
}
