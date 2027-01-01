#!/usr/bin/env python3
# Copyright 2026 The NickelOS Authors
# Use of this source code is governed by a BSD-style license that can be
# found in the LICENSE file.
"""Lists the hardware drivers another distribution's kernel has and ours doesn't.

ChromeOS turns on the drivers of the machines it is sold on; a distribution
turns on every PC's. This takes the difference from the config of a kernel of
the same version (Arch's linux-lts: its packaging repository's config.x86_64)
and writes the options to add, sys-kernel/nickel-kernel/files/hardware.config,
which profiles/base/bashrc/nickel-kernel.bashrc puts on top of ours.

  gen-kernel-hardware.py KERNEL_TREE OUR_CONFIG THEIR_CONFIG > hardware.config

KERNEL_TREE is a scratch copy (its .config is replaced; the Kconfig files,
Makefiles and scripts/ are enough). OUR_CONFIG is the board's config without
the list. An option the kernel's own rules turn down with our config is left
out, so the build can insist on every line.

Drivers come as modules: one is loaded only where its hardware is, so a PC that
works now runs what it ran before. What must be built in for them (BUILT_IN) is
listed by hand, since a built-in option changes every PC; so are the disk
controllers NickelOS can start from. No text consoles (VT), no serial console,
no NUMA or memory-error handling come along.
Only drivers/ and sound/: network protocols and filesystems, which programs
can make the kernel load, are chosen one by one in nickel-kernel.bashrc.
"""

import os
import re
import shutil
import subprocess
import sys

# Directories (of the Kconfig file) left out: not in PCs, for servers, for
# development, or a decision of its own (software RAID, IOMMU).
SKIP_DIR = re.compile(
    r"drivers/(staging|infiniband|target|comedi|gpib|fpga|ntb|nvme|siox|w1|"
    r"ipack|mcb|vme|parport|pcmcia|xen|greybus|counter|uio|vfio|vhost|vdpa|"
    r"virt|accel/(habanalabs|qaic)|crypto|dma|edac|mtd|most|isdn|atm|"
    r"net/(hamradio|arcnet|fddi|hippi|wan|can|dsa|wireless/virtual)|"
    r"interconnect|firmware|perf|remoteproc|rpmsg|dax|cxl|nvdimm|md|block|"
    r"connector|hwtracing|raid|ata/pata_parport|scsi/pcmcia|cpufreq|cpuidle|iommu|clk|"
    r"devfreq|usb/gadget|char|misc|base|nvmem|pci|ptp|regulator|rtc|"
    r"watchdog|hwmon/pmbus|"
    r"iio/(dac|chemical|potentiometer|potentiostat|frequency|cdc|amplifiers|"
    r"resolver|health|test|trigger|dummy|multiplexer|afe|addac|filter)|"
    r"thermal|powercap)(/|$)"
)
SKIP_NAME = re.compile(
    r"DEBUG|TEST|SELFTEST|KUNIT|MOCK|_SIM$|FAULT|TRACE|EXPERT|DEPRECATED|"
    r"HYPERV|XEN|DUMMY|INJECT|DBG|SPECTRAL|"
    # The old OSS sound devices, the PC speaker.
    r"_OSS|OSSEMUL|SEQUENCER_OSS|INPUT_PCSPKR|"
    # Drivers that would take a device from the one it works with now: AVS is
    # kept to Apollo Lake Chromebooks (kernel patch 0013).
    r"^SND_SOC_INTEL_AVS|"
    # Storage networks and their cards, and disks on a printer port, on ISA or
    # by nothing but their class (another driver's then).
    r"^SCSI_(.*ISCSI|.*FCOE|QLA_|LPFC|EFCT|BFA_FC|SNIC|FC_ATTRS|SRP_ATTRS|PPA|"
    r"IMM|DH)|^(BE2ISCSI|QEDI$)|^FUSION_(FC|LAN|CTL)|^PATA_(LEGACY|PLATFORM|ACPI)$|"
    # Virtual or development displays and serial ports.
    r"^(DRM_VKMS|DRM_VGEM|DRM_I915_GVT|TINYDRM|DRM_PANEL|DRM_ST7|DRM_SSD|"
    r"NULL_TTY|PCI_STUB|MMC_SPI)"
)
# Modules from directories left out above.
EXTRA = """
INTEL_PCH_THERMAL INT340X_THERMAL ACPI_THERMAL_REL INT3406_THERMAL
INTEL_BXT_PMIC_THERMAL
INTEL_MEI_GSC INTEL_MEI_HDCP INTEL_MEI_PXP INTEL_MEI_VSC INTEL_MEI_VSC_HW
MISC_ALCOR_PCI MISC_RTSX_USB TIFM_CORE TIFM_7XX1 SENSORS_LIS3_I2C EEPROM_AT24
EEPROM_EE1004
""".split()
# Built in, each needed by drivers above (the reason beside it).
BUILT_IN = {
    # Atom tablets' power chips: battery, brightness, sound and Wi-Fi power
    # go through ACPI regions that must exist before the devices are probed.
    "I2C_DESIGNWARE_CORE", "I2C_DESIGNWARE_PLATFORM", "I2C_DESIGNWARE_BAYTRAIL",
    "INTEL_SOC_PMIC", "INTEL_SOC_PMIC_CHTWC", "INTEL_SOC_PMIC_CHTDC_TI",
    "MFD_AXP20X", "MFD_AXP20X_I2C", "MFD_INTEL_PMC_BXT",
    "PMIC_OPREGION", "BYTCRC_PMIC_OPREGION", "CHTCRC_PMIC_OPREGION",
    "XPOWER_PMIC_OPREGION", "BXT_WC_PMIC_OPREGION", "CHT_WC_PMIC_OPREGION",
    "CHT_DC_TI_PMIC_OPREGION",
    # and their brightness.
    "PWM", "PWM_CRC", "PWM_LPSS", "PWM_LPSS_PCI", "PWM_LPSS_PLATFORM",
    "GPIO_CRYSTAL_COVE", "EXTCON",
    # Bluetooth, Surface keyboards and pens on a serial bus.
    "SERIAL_CORE", "SERIAL_8250", "SERIAL_8250_PNP", "SERIAL_8250_DMA",
    "SERIAL_DEV_BUS", "SERIAL_DEV_CTRL_TTYPORT", "SURFACE_AGGREGATOR_BUS",
    # The disk controllers a PC can have NickelOS on: nothing loads modules
    # before the root disk. Cards for more disks stay modules.
    # SATA and IDE on PC boards (NVIDIA nForce and Macs with it, SiS, VIA, ULi,
    # AMD/ATI, JMicron and Marvell chips), the usual SATA cards.
    "SATA_NV", "SATA_SIS", "SATA_VIA", "SATA_ULI", "SATA_SVW", "SATA_VITESSE",
    "SATA_ACARD_AHCI", "SATA_PROMISE", "SATA_SIL", "SATA_SIL24", "SATA_MV",
    "SATA_PMP",
    "PATA_AMD", "PATA_ATIIXP", "PATA_JMICRON", "PATA_MARVELL", "PATA_VIA",
    "PATA_SIS", "PATA_ALI", "PATA_SCH", "PATA_OLDPIIX", "PATA_IT8213",
    "PATA_IT821X", "PATA_SERVERWORKS",
    # SAS and RAID in workstations and small servers (Intel C600, LSI and
    # Dell's PERC, HP's Smart Array, Adaptec, Marvell).
    "SCSI_ISCI", "SCSI_MPT3SAS", "MEGARAID_SAS", "SCSI_HPSA", "SCSI_SMARTPQI",
    "SCSI_AACRAID", "SCSI_MVSAS", "SCSI_SAS_ATTRS", "SCSI_SAS_LIBSAS",
    "SCSI_SAS_ATA",
    # VMware's, and the older LSI one it offers.
    "VMWARE_PVSCSI", "FUSION", "FUSION_SPI", "FUSION_SAS",
    # AMD's IOMMU, as Intel's is on: what a Thunderbolt or PCIe device may
    # reach in memory, passing one to a VM, AMD's NPU.
    "AMD_IOMMU",
}
# Options that are only yes or no: taken where they widen a driver in these
# directories, never elsewhere.
BOOL_DIR = re.compile(
    r"(sound|drivers/(hid|input|media|leds|bluetooth|platform|net/wireless|"
    r"net/ethernet|net/usb|usb/(serial|misc|storage|typec)|soundwire))(/|$)"
)
BOOL_EXTRA = {"DRM_AMDGPU_SI", "DRM_AMDGPU_CIK", "DRM_AMD_DC_SI", "BT_HCIUART_BCM",
              "BT_HCIUART_RTL", "BT_HCIUART_INTEL"}


def load(path):
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"CONFIG_(\w+)=(.*)", line)
            if m:
                out[m[1]] = m[2]
    return out


def definitions(tree):
    where, kind = {}, {}
    for root, _, files in os.walk(tree):
        for name in sorted(files):
            if not name.startswith("Kconfig"):
                continue
            path = os.path.join(root, name)
            cur = None
            with open(path, encoding="utf-8", errors="replace") as f:
                for line in f:
                    m = re.match(r"\s*(?:menu)?config (\w+)", line)
                    if m:
                        cur = m[1]
                        where.setdefault(cur, os.path.relpath(root, tree))
                        continue
                    m = re.match(r"\s+(?:def_)?(tristate|bool)\b", line)
                    if m and cur:
                        kind.setdefault(cur, m[1])
    return where, kind


def main():
    tree, ours, theirs = sys.argv[1], load(sys.argv[2]), load(sys.argv[3])
    where, kind = definitions(tree)
    out = {}
    for name, value in theirs.items():
        if value not in ("y", "m") or name not in where:
            continue
        if name in BUILT_IN:
            if ours.get(name) != "y":
                out[name] = "y"
            continue
        if name in ours:
            continue
        if name in EXTRA or name in BOOL_EXTRA:
            out[name] = value
            continue
        d = where[name]
        if not d.startswith(("drivers/", "sound/")) or d == "drivers/tty":
            continue
        if SKIP_DIR.match(d) or SKIP_NAME.search(name):
            continue
        if kind.get(name) == "tristate":
            out[name] = "m"
        elif value == "y" and BOOL_DIR.match(d):
            out[name] = "y"
    config = os.path.join(tree, ".config")
    while True:
        shutil.copy(sys.argv[2], config)
        with open(config, "a", encoding="utf-8") as f:
            f.writelines(f"CONFIG_{k}={v}\n" for k, v in out.items())
        subprocess.run(["make", "-s", "-C", tree, "ARCH=x86_64", "olddefconfig"],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        got = load(config)
        gone = [k for k in out if got.get(k) != out[k]]
        if not gone:
            break
        for k in gone:
            del out[k]
    print("# Made by scripts/gen-kernel-hardware.py: hardware drivers that Arch's")
    print("# kernel has and ChromeOS's config leaves out. Don't edit by hand.")
    for name in sorted(out):
        print(f"CONFIG_{name}={out[name]}")


main()
