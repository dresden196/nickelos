# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=7

DESCRIPTION="NickelOS: Google's audio settings for Chromebooks whose sound needs them"
# Google's files (files/root, see files/README); NickelOS's table.
LICENSE="BSD-Google GPL-2"
SLOT="0"
KEYWORDS="*"

S="${WORKDIR}"

src_install() {
	insinto /
	doins -r "${FILESDIR}"/root/*
	insinto /usr/share/nickel
	doins "${FILESDIR}"/chromebook-audio
}
