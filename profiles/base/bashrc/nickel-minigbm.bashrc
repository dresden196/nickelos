# minigbm with its xe backend as well as i915's. Intel's xe kernel driver
# (CONFIG_DRM_XE, nickel-kernel.bashrc) is the one for Lunar Lake, Panther
# Lake and Arc B-series, and Chrome allocates its buffers through minigbm,
# which picks a backend by the kernel driver's name: built without DRV_XE it
# has none for "xe", and Chrome has no GPU there (release-bugs 47). The
# ebuild has no switch for it; the backend (xe.c, external/xe_drm.h) is in
# the source, and both backends build side by side.
cros_post_src_configure_nickel_minigbm() {
	use video_cards_intel || return 0
	append-cppflags -DDRV_XE
	export DRV_XE=1
}
