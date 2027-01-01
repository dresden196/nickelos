# Copyright 2026 The NickelOS Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=7

DESCRIPTION="ALSA ucm configuration files"
HOMEPAGE="https://www.alsa-project.org"
SRC_URI="https://www.alsa-project.org/files/pub/lib/${P}.tar.bz2"
LICENSE="BSD"
SLOT="0"
KEYWORDS="*"
# As the ebuild in chromiumos-overlay, whose place this takes.
IUSE="upstream-ucm2"

# The lookup and the libraries for every card, and the profiles below. The
# version is the image's alsa-lib's (Gentoo's): newer profiles use a syntax an
# older library refuses.
#
# Cards ChromeOS has no profile for: laptops with SoundWire, Atom tablets, a
# few others. UCM2 is looked up before ChromeOS's own (UCM1), so never add one
# ChromeOS has: HD Audio, sof-hda-dsp and USB (their volume and jacks are
# tuned for CRAS there), and Chromebooks' cards. AMD's microphone cards (acp6x,
# acp63) need none: upstream's only points to the HD Audio card's, and CRAS
# finds a lone microphone itself.
NICKEL_UCM2_CARDS=(
	acp3x-es83xx
	acp5x
	amd-soundwire
	broadwell-rt286
	broxton-rt298
	bytcht-cx2072x
	bytcht-es8316
	bytcr-rt5640
	bytcr-rt5651
	bytcr-wm5102
	cht-bsw-rt5672
	chtmax98090
	chtnau8824
	chtrt5645
	chtrt5650
	kblrt5660
	skylake-rt286
	SOF
	sof-ehl-rt5660
	sof-soundwire
)

src_prepare() {
	default
	# Look for ChromeOS's own profiles (/usr/share/alsa/ucm) too.
	sed -i -E 's/^Define\.V1 ""/Define.V1 yes/' ucm2/ucm.conf || die
	grep -q '^Define.V1 yes' ucm2/ucm.conf || die "ucm.conf: V1 not turned on"
	# No commands and no saved library settings at boot. alsactl runs these
	# in a sandbox that kills it for starting a program, so a card's other
	# boot settings weren't made either. They only fill /var/lib/alsa, which
	# neither that sandbox nor CRAS's has.
	find ucm2 -type f -name '*.conf' -exec \
		sed -i -E '/^[[:space:]]*(exec|cfg-save) "/d' {} + || die
}

src_install() {
	local dir card
	insinto /usr/share/alsa/ucm2
	doins ucm2/ucm.conf
	for dir in AMD HDA Intel blobs codecs common lib platforms sof-soundwire; do
		doins -r "ucm2/${dir}"
	done
	insinto /usr/share/alsa/ucm2/conf.d
	for card in "${NICKEL_UCM2_CARDS[@]}"; do
		[[ -d ucm2/conf.d/${card} ]] || die "no profile for ${card}"
		doins -r "ucm2/conf.d/${card}"
	done
}
