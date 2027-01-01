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
#   logged.
#
# CONFIG_BOOTPARAM_SOFTLOCKUP_PANIC off: ChromeOS restarts when a core runs
#   nothing else for 10 s. Slow storage and a virtual machine on a busy host
#   do that too, and it passes: an install to an SD card restarted halfway
#   (release-bugs 78). Other distributions log it; so does NickelOS, after
#   the kernel's 20 s (chromeos-bsp-nickel, 31-nickel-lockups.conf). A core
#   that stops answering altogether (hardlockup) still restarts the PC: it
#   won't come back, and nothing else would end it.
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
#
# CONFIG_DRM_XE=m: Intel's xe driver, the only one for Lunar Lake (Core
#   Ultra 200V), Panther Lake and Arc B-series (Battlemage); i915 doesn't
#   drive them. reven leaves it off, so those PCs had no GPU (release-bugs
#   47). By default xe binds only the chips it supports (no force_probe):
#   everything older stays on i915. Its firmware (xe/, i915's xe2lpd and
#   xe3lpd display firmware) comes with sys-kernel/linux-firmware-nickel.
#
# CONFIG_SND_SOC_INTEL_AVS=m and its DA7219, MAX98357A, DMIC and HDA boards:
#   sound on Apollo Lake Chromebooks (reef: HP x360 11 G1 EE and the rest;
#   coral: Acer C732, Lenovo 100e, Dell 5190), whose speakers, jack and
#   microphones hang off the audio DSP over I2S. Without AVS the kernel
#   gives them legacy HDA, HDMI only (release-bugs 36, GitHub issue 2).
#   Kernel patch 0013 keeps AVS to Apollo Lake Chromebooks: 6.18 would also
#   hand it Skylake/Kaby Lake laptops with a microphone array and Raptor
#   Lake-M and Fallow Creek PCs, off the drivers they work with now. Not the
#   smart-amp boards (MAX98927, MAX98373: Skylake/Kaby Lake Chromebooks),
#   which need Google's speaker protection. Its firmware (intel/avs) comes
#   with sys-kernel/linux-firmware-nickel; CRAS's settings for the cards:
#   chromeos-base/nickel-chromebook-audio, which are Google's and name the
#   cards the older way (avs_da7219...: CARDNAME_OBSOLETE).
#
# CONFIG_CGROUP_PIDS=y: the pids controller in NickelOS's cgroup v2 tree
#   (since 1.1.1, cgroup_no_v1=all: docs/cgroup-v2-port.md): process limits
#   for containers (Podman needs it), LXC (Waydroid) and Flatpak. reven
#   leaves it off. The v1-only options (CGROUP_FREEZER, CPUSETS_V1,
#   CGROUP_DEVICE, CGROUP_CPUACCT, CGROUP_NET_CLASSID) stay for now: with
#   cgroup_no_v1=all nothing mounts them.
#
# CONFIG_NF_TABLES and the nft modules (since 1.1.1): nftables, the firewall
#   every other distro's tools use (Podman's netavark for rootful
#   containers, firewalld, iptables-nft, libvirt). ChromeOS's own firewall
#   stays on legacy iptables (patchpanel, the iptables jobs); the two live
#   side by side. Modules only, loaded when a tool asks: they add kernel code
#   reachable from unprivileged user namespaces, as on every distro. Left
#   out: tproxy, xfrm, dup/fwd and flow offload (nothing here needs them).
#
# CONFIG_MEMCG=y (since 1.1.1): cgroup v2's memory controller, which every
#   distro has: Podman's --memory limits and its OOM reports (conmon reads
#   memory.events), memory limits for LXC (Waydroid) and Flatpak. It costs
#   accounting on every page; cgroups.conf hands it down the tree.
#
# CONFIG_USB_ROLE_SWITCH=y, CONFIG_USB_ROLES_INTEL_XHCI=m (since 1.1.1,
#   release-bugs 41): UCSI found no USB role switch on Intel USB-C ports
#   ("failed to get usb role switch", "PPM init failed") and
#   /sys/class/typec stayed empty.
#
# Docker and Kubernetes (since 1.1.2, release-bugs 54), what Moby's and
# k3s's check-config.sh ask for on top of Podman's:
#   CONFIG_POSIX_MQUEUE=y: runc mounts mqueue on every container's
#   /dev/mqueue (Docker, containerd, k3s): "error mounting mqueue ... no
#   such device" without it. Podman never mounts it. Its syscalls stay out
#   of Chrome's sandboxes and ChromeOS's services' seccomp policies.
#   CONFIG_BRIDGE_NETFILTER=m (and the physdev match): Kubernetes needs
#   bridged pod traffic to pass iptables (kube-proxy's services); Docker
#   loads it for --icc=false. A module, so the bridges of a system without
#   them (Waydroid's) aren't filtered.
#   The multiport, ipvs and set matches, IP_SET and IP_VS: kube-proxy (its
#   iptables mode needs multiport; IPVS mode ip_vs with rr, wrr, sh and
#   ipsets) and k3s's network policies (ipsets).
#   VXLAN, BRIDGE_VLAN_FILTERING, MACVLAN, IPVLAN, DUMMY: flannel (k3s's
#   default network), Docker's overlay, macvlan and ipvlan networks.
#   All modules but the two booleans: loaded only when a tool asks.
#   CONFIG_NETFILTER_XT_MATCH_DEVGROUP=y: ChromeOS's firewall lets local
#   networks through by interface group (our patchpanel patch 0003). Built
#   in: patchpanel loads its rules in one go, all or none.
# CONFIG_FW_LOADER_COMPRESS_ZSTD=y (since 1.1.2, release-bugs 63): the image
#   ships linux-firmware compressed, which makes room for all of it our
#   drivers name.
# CONFIG_IKCONFIG=y (since 1.1.3): the kernel's config at /proc/config.gz, as
#   Arch has it. Gentoo's packages check it for what they need and said they
#   couldn't, each of them; so do Docker's and Kubernetes' own checks. It was a
#   module (configs) that nothing loads.
NICKEL_KERNEL_CONFIG=(
	CONFIG_IKCONFIG=y
	CONFIG_IKCONFIG_PROC=y
	CONFIG_FW_LOADER_COMPRESS=y
	CONFIG_FW_LOADER_COMPRESS_ZSTD=y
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
	"# CONFIG_BOOTPARAM_SOFTLOCKUP_PANIC is not set"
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
	CONFIG_DRM_XE=m
	CONFIG_SND_SOC_INTEL_AVS=m
	CONFIG_SND_SOC_INTEL_AVS_MACH_DA7219=m
	CONFIG_SND_SOC_INTEL_AVS_MACH_MAX98357A=m
	CONFIG_SND_SOC_INTEL_AVS_MACH_DMIC=m
	CONFIG_SND_SOC_INTEL_AVS_MACH_HDAUDIO=m
	CONFIG_SND_SOC_INTEL_AVS_CARDNAME_OBSOLETE=y
	CONFIG_CGROUP_PIDS=y
	CONFIG_NF_TABLES=m
	CONFIG_NF_TABLES_INET=y
	CONFIG_NF_TABLES_NETDEV=y
	CONFIG_NF_TABLES_IPV4=y
	CONFIG_NF_TABLES_IPV6=y
	CONFIG_NF_TABLES_ARP=y
	CONFIG_NF_TABLES_BRIDGE=m
	CONFIG_NFT_NUMGEN=m
	CONFIG_NFT_CT=m
	CONFIG_NFT_CONNLIMIT=m
	CONFIG_NFT_LOG=m
	CONFIG_NFT_LIMIT=m
	CONFIG_NFT_MASQ=m
	CONFIG_NFT_REDIR=m
	CONFIG_NFT_NAT=m
	CONFIG_NFT_QUOTA=m
	CONFIG_NFT_REJECT=m
	CONFIG_NFT_COMPAT=m
	CONFIG_NFT_HASH=m
	CONFIG_NFT_FIB_INET=m
	CONFIG_NFT_FIB_IPV4=m
	CONFIG_NFT_FIB_IPV6=m
	CONFIG_NFT_SOCKET=m
	CONFIG_NFT_BRIDGE_META=m
	CONFIG_NFT_BRIDGE_REJECT=m
	CONFIG_MEMCG=y
	CONFIG_USB_ROLE_SWITCH=y
	CONFIG_USB_ROLES_INTEL_XHCI=m
	CONFIG_POSIX_MQUEUE=y
	CONFIG_NETFILTER_XT_MATCH_DEVGROUP=y
	CONFIG_BRIDGE_NETFILTER=m
	CONFIG_NETFILTER_XT_MATCH_PHYSDEV=m
	CONFIG_NETFILTER_XT_MATCH_MULTIPORT=m
	CONFIG_NETFILTER_XT_MATCH_IPVS=m
	CONFIG_NETFILTER_XT_SET=m
	CONFIG_IP_SET=m
	CONFIG_IP_SET_BITMAP_IP=m
	CONFIG_IP_SET_BITMAP_PORT=m
	CONFIG_IP_SET_HASH_IP=m
	CONFIG_IP_SET_HASH_IPPORT=m
	CONFIG_IP_SET_HASH_IPPORTIP=m
	CONFIG_IP_SET_HASH_IPPORTNET=m
	CONFIG_IP_SET_HASH_NET=m
	CONFIG_IP_SET_HASH_NETPORT=m
	CONFIG_IP_SET_HASH_NETIFACE=m
	CONFIG_IP_SET_LIST_SET=m
	CONFIG_IP_VS=m
	CONFIG_IP_VS_IPV6=y
	CONFIG_IP_VS_PROTO_TCP=y
	CONFIG_IP_VS_PROTO_UDP=y
	CONFIG_IP_VS_RR=m
	CONFIG_IP_VS_WRR=m
	CONFIG_IP_VS_SH=m
	CONFIG_IP_VS_NFCT=y
	CONFIG_VXLAN=m
	CONFIG_BRIDGE_VLAN_FILTERING=y
	CONFIG_MACVLAN=m
	CONFIG_IPVLAN=m
	CONFIG_DUMMY=m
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
	# The hardware drivers other distributions have (since 1.1.3,
	# release-bugs 68 and 70): scripts/gen-kernel-hardware.py makes the list.
	# First, so the options above win.
	local hardware=()
	mapfile -t hardware < <(grep '^CONFIG_' "${FILESDIR}/hardware.config")
	[ ${#hardware[@]} -gt 0 ] || die "nickel: no hardware.config"
	printf '%s\n' "${hardware[@]}" "${NICKEL_KERNEL_CONFIG[@]}" "${NICKEL_KERNEL_CONFIG_FROM_612[@]}" >> "${cfg}" || die
	kmake olddefconfig
	for opt in "${hardware[@]}" "${NICKEL_KERNEL_CONFIG[@]}" "${NICKEL_KERNEL_CONFIG_FROM_612[@]}"; do
		grep -qx "${opt}" "${cfg}" || die "nickel: ${opt} did not survive olddefconfig"
	done
	einfo "nickel: applied ${#hardware[@]} hardware drivers and ${NICKEL_KERNEL_CONFIG[*]}"
}
