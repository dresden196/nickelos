# Copyright 2026 NickelOS
# Distributed under the terms of the GNU General Public License v2

EAPI=8

# NickelOS: Synaptics' closed manager for DisplayLink docks, as it comes, next
# to the image's evdi (release-bugs 32). Its license is asked for and lets it
# be passed on unmodified only: no strip, no patchelf.

DESCRIPTION="Monitors on DisplayLink docks and adapters (Synaptics' manager)"
HOMEPAGE="https://www.synaptics.com/products/displaylink-graphics"
MY_BUILD="6.4.0-22"
MY_PATH="2026-10/DisplayLink%20USB%20Graphics%20Software%20for%20Ubuntu6.4-EXE.zip"
SRC_URI="https://www.synaptics.com/sites/default/files/exe_files/${MY_PATH} -> ${P}.zip"
S="${WORKDIR}"

LICENSE="DisplayLink"
SLOT="0"
KEYWORDS="-* amd64"
RESTRICT="bindist mirror strip test"

# Its libusb comes from the system, as in Synaptics' own installer.
RDEPEND="
	sys-apps/util-linux
	sys-devel/gcc:*
	sys-libs/glibc
	>=x11-drivers/evdi-1.15
	<x11-drivers/evdi-1.16
	dev-libs/libusb:1
"
BDEPEND="app-arch/unzip"

QA_PREBUILT="opt/displaylink/DisplayLinkManager"

src_unpack() {
	default
	# A shell script with a tar.gz after it (makeself): its size is in it.
	local run="run/displaylink-driver-${MY_BUILD}.run" size
	size=$(sed -n 's/^filesizes="\([0-9]*\)"$/\1/p;/^filesizes=/q' "${run}") || die
	[[ -n ${size} ]] || die "no size in ${run}"
	mkdir dl || die
	tail -c "${size}" "${run}" | tar -xzf - -C dl || die
}

src_install() {
	exeinto /opt/displaylink
	doexe dl/x64-ubuntu-1604/DisplayLinkManager
	insinto /opt/displaylink
	doins dl/*.spkg dl/LICENSE dl/3rd_party_licences.txt
	newinitd "${FILESDIR}"/displaylink.initd displaylink
}

pkg_postinst() {
	# There to be plugged in to: on from the start, and now.
	if [[ -z ${ROOT} ]]; then
		rc-update add displaylink default >/dev/null
		rc-service displaylink restart </dev/null || ewarn "displaylink didn't start"
	fi
	elog "Plug in the dock: its monitors come up, and are in Settings > Device > Displays."
}

pkg_prerm() {
	if [[ -z ${ROOT} && -z ${REPLACED_BY_VERSION} ]]; then
		rc-service displaylink stop </dev/null
		rc-update del displaylink default >/dev/null
	fi
}
