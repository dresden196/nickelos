# NickelOS's kernel: Gentoo's gentoo-sources 6.18 with these patches

NickelOS 1.1.3 runs Gentoo's kernel, `sys-kernel/gentoo-sources-6.18.71`,
with the patches in `patches/` on top. It is built the way ChromiumOS builds
its own kernel (`sys-kernel/nickel-kernel`, ChromiumOS's cros-kernel eclass),
with NickelOS's config additions in `profiles/base/bashrc/nickel-kernel.bashrc`.

The base is exactly what gentoo-sources-6.18.71 unpacks:

- `linux-6.18.tar.xz` from kernel.org;
- `genpatches-6.18-82.base.tar.xz` and `genpatches-6.18-82.extras.tar.xz`
  from Gentoo, applied in order.

On that, `patches/` (`git am` them in order):

- `chromeos/`: ChromeOS's kernel config fragments and scripts, which the
  build reads, from ChromiumOS's chromeos-6.12 branch;
- the ChromiumOS security module (LSM) and its fixes, and four NickelOS
  patches to it (two for overlayfs; blocked symlinks logged in a line, not a stack trace; memfds and programs on tmpfs mounts may
  run, as on other distributions);
- SELinux's PERMISSIVE_DONTAUDIT;
- `/proc/<pid>/task/<tid>/latency_sensitive`;
- dm-verity's ChromeOS table format, which ChromeOS's imageloader uses to
  mount DLCs.
- amdgpu's fixed names for the audio devices of AMD Stoney Ridge
  Chromebooks (upstream in 6.19), without which their sound never loads.
- the audio DSP driver (AVS) on Apollo Lake Chromebooks only: 6.18 would
  also give it Skylake/Kaby Lake PCs and Raptor Lake-M, off the drivers
  they work with.
- sound on Dell laptops that 6.18.69 took it from: a quirk for two sound
  codecs, which had never run before, hides their volume control.

Each patch keeps its original author and says what changed for 6.18.
`COMMIT` is the commit of NickelOS's kernel tree these patches come from; the
build checks that it is the one `sys-kernel/nickel-kernel` builds.
