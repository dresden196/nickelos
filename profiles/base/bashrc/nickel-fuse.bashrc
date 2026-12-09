# NickelOS: FUSE 2's fusermount mounts for the user again, and what it mounts
# can run.
#
# AppImages with the older runtime (libfuse 2; Electron apps' among them:
# Obsidian, balenaEtcher) mount themselves with fusermount and run from that
# mount. R159's chromiumos-overlay took both away from users: fusermount lost
# its cap_sys_admin file capability (2ea61d1f: on ChromeOS every legitimate
# FUSE mount comes from cros-disks or a daemon with CAP_SYS_ADMIN of its own),
# and libfuse 2 and fusermount mount noexec, with "exec" refused to anyone but
# root (5f22db78). Such AppImages then failed with "fusermount: mount failed:
# Operation not permitted" (release check, 16883.27.1). On NickelOS a user's
# own FUSE mounts are legitimate, so fusermount gets what it had up to R157.
# fusermount3 is Gentoo's (setuid, exec allowed) and needs nothing.
cros_post_src_prepare_nickel_fuse() {
	local p=${FILESDIR}/${PN}-2.9.8-enforce-noexec.patch
	[[ -f ${p} ]] || return 0
	patch -R -p1 -s -d "${S}" <"${p}" || die "nickel: reverting ${p##*/}"
}

cros_post_pkg_postinst_nickel_fuse() {
	setcap cap_sys_admin=ep "${EROOT%/}/usr/bin/fusermount" ||
		die "nickel: cap_sys_admin on fusermount"
}
