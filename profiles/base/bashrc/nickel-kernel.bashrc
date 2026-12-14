# Kernel config NickelOS needs on top of reven's splitconfig.
#
# cros-kernel only enables option groups (fragments) it defines itself, behind
# USE flags it declares, so a board overlay cannot add one. This hook edits the
# config after cros-kernel_src_configure and re-normalizes it; cros-kernel
# explicitly supports that ("ebuild touched config"), it just skips its
# incremental-config shortcut.
#
# CONFIG_VIRTIO_BLK=y: reven builds it as a module and boots without an
#   initramfs, so a root disk on virtio (Proxmox, libvirt and QEMU defaults)
#   is never found and boot hangs forever.
#
# CONFIG_SECURITY_CHROMIUMOS_NO_UNPRIVILEGED_UNSAFE_MOUNTS off: the ChromiumOS
#   LSM otherwise refuses any mount with exec/suid/dev made inside an
#   unprivileged user namespace ("requires CAP_SYS_ADMIN in init ns"), which
#   breaks bubblewrap and so every Flatpak app. Off = standard Linux behavior:
#   such mounts stay confined to the user's own namespaces.
#
# CONFIG_SECURITY_CHROMIUMOS_NO_SYMLINK_MOUNT off: otherwise mount() fails
#   with ELOOP whenever the target path contains any symlink. bubblewrap
#   applies mount flags through /proc/self/fd/N (a symlink), so Flatpak's
#   sandbox setup fails ("Can't bind mount / on /: Too many levels of
#   symbolic links"). Off = standard Linux mount semantics.
#
# CONFIG_BOOTPARAM_HUNG_TASK_PANIC off: ChromeOS panics (and, with
#   PANIC_TIMEOUT=-1, reboots at once) when a task waits on I/O for 120 s.
#   On a PC that only means slow storage: a sync to a cheap USB stick
#   rebooted the NVIDIA test PC mid-write twice (2026-10-06), losing the
#   data and leaving ext2 inconsistent. Hung tasks are still detected and
#   logged; softlockup and hardlockup panics, real kernel bugs, stay.
#
# CONFIG_ANDROID_BINDERFS=y: Android in Waydroid talks over binder. The
#   kernel's three fixed binder devices (binder, hwbinder, vndbinder) are
#   enough for one Android; binderfs gives each container instance its own,
#   as Waydroid prefers.

#
# CONFIG_HSA_AMD=y: AMD's compute interface (/dev/kfd), which ROCm and HIP
#   need: PyTorch and other AI tools on AMD, Blender's HIP renderer, Gentoo's
#   ROCm packages. ChromeOS builds amdgpu without it (no /dev/kfd on
#   the AMD test PC, 2026-10-21). Vulkan compute (llama.cpp) works without it.
#   HSA_AMD_SVM (HIP's managed memory) needs DEVICE_PRIVATE, which needs
#   memory hotplug, off in ChromeOS's config: not yet.
#
# CONFIG_HID_PLAYSTATION=m (+ PLAYSTATION_FF, and LEDS_CLASS_MULTICOLOR,
#   which it needs for the light bar): Sony's DualShock 4 and DualSense as
#   proper gamepads with rumble, touchpad and motion sensors. ChromeOS
#   leaves it out; games outside Steam saw a bare HID device.
#
# CONFIG_HID_STEAM=m: the Steam Controller and Steam Deck's controls as a
#   gamepad without Steam running (with Steam, Steam drives them as before).
#
# CONFIG_NTSYNC=y: /dev/ntsync, Windows' synchronization objects for Wine
#   and Proton (upstream's working driver since 6.14; ChromeOS's 6.12 needed
#   it backported). Built in, so the device is always there.
#
# CONFIG_SYSFB_SIMPLEFB=y, CONFIG_DRM_SIMPLEDRM=y: a display on the
#   firmware's framebuffer, on any GPU, before (or without) its driver: the
#   ISO's installer draws there (scripts/iso). NickelOS itself starts with
#   it off, as before (scripts/build_kernel_image.sh: initcall_blacklist).
# CONFIG_ISO9660_FS, FAT_FS, VFAT_FS, EXFAT_FS, NTFS3_FS and the NLS tables
#   they use (437, ISO 8859-1, UTF-8) =y: the ISO's start-up finds the
#   medium on these (a disc or a stick written as it is, Rufus's FAT stick,
#   Ventoy's exFAT or NTFS one), and a module loaded from its initramfs would
#   pin LoadPin to the initramfs: the live session it starts could then load
#   no module of its own (graphics, Wi-Fi, sound). Built in, the start-up
#   loads none (scripts/iso).
#
# CONFIG_BTRFS_FS=y, BTRFS_FS_POSIX_ACL=y: btrfs, which Fedora (Silverblue
#   too) and openSUSE install on, so their disks open in Files and under
#   Other drives (cros-disks patch 0004); ChromeOS's config leaves it out.
#   Built in like the other filesystems here.
#
# CONFIG_XFS_FS=y, XFS_POSIX_ACL=y: XFS, which RHEL, Rocky, Alma and
#   CentOS install on and NAS boxes and servers format data disks with, so
#   such disks open in Files (cros-disks patch 0005). XFS_SUPPORT_V4=y too,
#   as Arch has it: 6.18 leaves it off, and without it a disk made before
#   2015's v5 format (CentOS 6 era, older NAS boxes) won't mount.
#
# CONFIG_PROC_MEM_FORCE_PTRACE=y: writes through /proc/<pid>/mem that force
#   their way past a mapping's protections only for a process tracing the
#   target (debuggers). ChromeOS's 6.12 refused every write there with an
#   option of its own (PROC_MEM_RESTRICT_WRITE_ALL), which 6.18 doesn't
#   have; this is upstream's nearest, between that and Linux's default
#   (ALWAYS_FORCE).
#
# CONFIG_DRM_AMD_ACP=y, SND_SOC_AMD_ACP=m, SND_SOC_AMD_CZ_DA7219MX98357_MACH=m,
#   SND_DESIGNWARE_I2S=m: sound on AMD Stoney Ridge Chromebooks (A4-9120C,
#   A6-9220C: HP 11A G6/G8 EE, 14A G5, Acer 311 C721, Lenovo 14e, 100e and
#   300e Gen 2 AMD), whose speakers and jack hang off the GPU's audio
#   coprocessor over I2S (DA7219 or RT5682, MAX98357A). amdgpu adds the
#   coprocessor's devices only with DRM_AMD_ACP, and only on Carrizo and
#   Stoney; on any other board it finds no ACP and powers it down. Needs
#   kernel patch 0012 (6.19's fixed device names). CRAS's settings for them:
#   chromeos-base/nickel-chromebook-audio.
NICKEL_KERNEL_CONFIG=(
	CONFIG_VIRTIO_BLK=y
	CONFIG_HSA_AMD=y
	CONFIG_LEDS_CLASS_MULTICOLOR=y
	CONFIG_HID_PLAYSTATION=m
	CONFIG_PLAYSTATION_FF=y
	CONFIG_HID_STEAM=m
	CONFIG_NTSYNC=y
	"# CONFIG_SECURITY_CHROMIUMOS_NO_UNPRIVILEGED_UNSAFE_MOUNTS is not set"
	"# CONFIG_SECURITY_CHROMIUMOS_NO_SYMLINK_MOUNT is not set"
	"# CONFIG_BOOTPARAM_HUNG_TASK_PANIC is not set"
	CONFIG_ANDROID_BINDERFS=y
	CONFIG_SYSFB_SIMPLEFB=y
	CONFIG_DRM_SIMPLEDRM=y
	CONFIG_ISO9660_FS=y
	CONFIG_FAT_FS=y
	CONFIG_VFAT_FS=y
	CONFIG_EXFAT_FS=y
	CONFIG_NTFS3_FS=y
	CONFIG_BTRFS_FS=y
	CONFIG_BTRFS_FS_POSIX_ACL=y
	CONFIG_XFS_FS=y
	CONFIG_XFS_POSIX_ACL=y
	CONFIG_XFS_SUPPORT_V4=y
	"# CONFIG_PROC_MEM_ALWAYS_FORCE is not set"
	CONFIG_PROC_MEM_FORCE_PTRACE=y
	CONFIG_NLS_CODEPAGE_437=y
	CONFIG_NLS_ISO8859_1=y
	CONFIG_NLS_UTF8=y
	CONFIG_DRM_AMD_ACP=y
	CONFIG_SND_SOC_AMD_ACP=m
	CONFIG_SND_SOC_AMD_CZ_DA7219MX98357_MACH=m
	CONFIG_SND_DESIGNWARE_I2S=m
)

# ChromeOS's 6.12 config sets these, and on 6.18 olddefconfig dropped them
# without a word: they now sit behind an option that config doesn't know
# (legacy iptables behind NETFILTER_XTABLES_LEGACY since 6.13: without it
# the firewall's iptables crashed at every boot of 16883.27.4) or behind one
# of ours added only in this hook (HID_LOGITECH needs LEDS_CLASS_MULTICOLOR:
# Logitech's Unifying and Bolt receivers). Found by comparing 1.0.x's 6.12
# config with 27.4's (options on there that 6.18 has but left off); left
# out: Mellanox switches, the floppy IOMMU workaround, ath9k on embedded
# boards, md's file bitmaps, the deprecated sysfs syscall, and library
# options nothing can set (CRC7, CRYPTO_SIMD...: what needs them selects
# them). Checked with olddefconfig in the SDK. When Gentoo's
# kernel moves to the next longterm branch, compare the configs again.
#
# The USB stack built in (USB, its host controllers, storage, UAS, HID):
# ChromeOS's config never sets CONFIG_USB itself; on 6.12 its in-tree evdi
# (DRM_EVDI=y, which selects USB) made it built in. 6.18 has no in-tree evdi,
# so USB fell to a module, and with no initramfs a kernel on a USB stick
# couldn't reach its root: 16883.27.6 never came up from USB (installer-ui;
# the ISO and its live session boot from USB too). Also compare what was
# built in on 6.12 and is a module now (only these, and DRM_TTM, its helper
# and DRM_UDL, which can stay modules).
NICKEL_KERNEL_CONFIG_FROM_612=(
	CONFIG_USB=y
	CONFIG_USB_XHCI_HCD=y
	CONFIG_USB_XHCI_PCI=y
	CONFIG_USB_EHCI_HCD=y
	CONFIG_USB_EHCI_PCI=y
	CONFIG_USB_OHCI_HCD=y
	CONFIG_USB_OHCI_HCD_PCI=y
	CONFIG_USB_UHCI_HCD=y
	CONFIG_USB_STORAGE=y
	CONFIG_USB_STORAGE_REALTEK=y
	CONFIG_USB_UAS=y
	CONFIG_USB_HID=y
	CONFIG_USB_ACM=y
	CONFIG_USB_MON=y
	CONFIG_NETFILTER_XTABLES_LEGACY=y
	CONFIG_CGROUP_NET_CLASSID=y
	CONFIG_CRYPTO_CRYPTD=y
	CONFIG_CRYPTO_NULL=y
	CONFIG_CRYPTO_SHA1=y
	CONFIG_HID_HAPTIC=y
	CONFIG_HID_LOGITECH=m
	CONFIG_HID_LOGITECH_DJ=m
	CONFIG_HID_LOGITECH_HIDPP=m
	CONFIG_IP6_NF_FILTER=y
	CONFIG_IP6_NF_IPTABLES_LEGACY=y
	CONFIG_IP6_NF_MANGLE=y
	CONFIG_IP6_NF_MATCH_RPFILTER=y
	CONFIG_IP6_NF_NAT=m
	CONFIG_IP6_NF_RAW=y
	CONFIG_IP6_NF_TARGET_MASQUERADE=m
	CONFIG_IP6_NF_TARGET_REJECT=m
	CONFIG_IP_NF_FILTER=y
	CONFIG_IP_NF_IPTABLES_LEGACY=y
	CONFIG_IP_NF_MANGLE=y
	CONFIG_IP_NF_NAT=m
	CONFIG_IP_NF_RAW=y
	CONFIG_IP_NF_SECURITY=y
	CONFIG_IP_NF_TARGET_MASQUERADE=m
	CONFIG_IP_NF_TARGET_REDIRECT=m
	CONFIG_IP_NF_TARGET_REJECT=y
	CONFIG_NETFILTER_XT_NAT=m
	CONFIG_NETFILTER_XT_TARGET_CT=m
	CONFIG_NETFILTER_XT_TARGET_DSCP=y
	CONFIG_NETFILTER_XT_TARGET_MASQUERADE=m
	CONFIG_NETFILTER_XT_TARGET_REDIRECT=m
	CONFIG_NETFILTER_XT_TARGET_TPROXY=y
	CONFIG_NETFILTER_XT_TARGET_TRACE=y
	CONFIG_NF_NAT=m
	CONFIG_NF_NAT_FTP=m
	CONFIG_NF_NAT_MASQUERADE=y
	CONFIG_NF_NAT_PPTP=m
	CONFIG_NF_NAT_REDIRECT=y
	CONFIG_NF_NAT_TFTP=m
	CONFIG_NF_REJECT_IPV4=y
	CONFIG_NF_TPROXY_IPV4=y
	CONFIG_NF_TPROXY_IPV6=y
	CONFIG_THERMAL_GOV_USER_SPACE=y
)

cros_post_src_configure_nickel_kernel_config() {
	local cfg opt
	cfg="$(get_build_cfg)"
	printf '%s\n' "${NICKEL_KERNEL_CONFIG[@]}" "${NICKEL_KERNEL_CONFIG_FROM_612[@]}" >> "${cfg}" || die
	kmake olddefconfig
	for opt in "${NICKEL_KERNEL_CONFIG[@]}" "${NICKEL_KERNEL_CONFIG_FROM_612[@]}"; do
		grep -qx "${opt}" "${cfg}" || die "nickel: ${opt} did not survive olddefconfig"
	done
	einfo "nickel: applied ${NICKEL_KERNEL_CONFIG[*]}"
}
