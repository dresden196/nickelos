# Sourced by what builds a GRUB image with its menu inside (scripts/iso/
# build-grub.sh, scripts/buildhost/bin/nickel-image-grub, build-grub.sh here):
# its first config, and the boot splash the menus draw (their "splash" function).
#   splash_files DIR   the last frame of NickelOS's boot animation, for both
#                      kinds of screen, and a font (GRUB's own ascii.pf2, for
#                      its messages) into DIR/boot, for the memdisk
#   $splash_modules    what drawing them takes
splash_modules="gfxterm gfxterm_background font png video video_fb bitmap bitmap_scale"
# early_config OUT: early.cfg for grub-mkimage -c, without its comments. GRUB
# runs it with its rescue parser, which knows none: "#" is an unknown command
# (a message at every start), and the apostrophe in one opened a quote that
# took the rest of the file, the lines that close the shell included.
early_config() {
	grep -vE '^[[:space:]]*(#|$)' "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/early.cfg" > "$1"
	grep -q '^set superusers=' "$1"
}
splash_files() {
	local sb frames
	sb=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
	frames=$sb/../../chromeos-base/chromeos-bsp-nickel/files/boot-splash
	mkdir -p "$1/boot"
	cp "$frames/images_100_percent/boot_splash_frame20.png" "$1/boot/splash.png"
	cp "$frames/images_200_percent/boot_splash_frame20.png" "$1/boot/splash-hires.png"
	cp "$sb/ascii.pf2" "$1/boot/ascii.pf2"
}
