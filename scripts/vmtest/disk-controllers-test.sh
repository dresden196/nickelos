#!/bin/bash
# Runs on the build host, as root: NickelOS starts with its disk on the
# controllers QEMU has (release-bugs 82): VMware's paravirtual one and LSI's
# SAS (workstations; VMware and older servers). On MegaRAID (Dell's PERC) the
# disk is found, no more: QEMU 8.2's refuses every read, Ubuntu's kernel's
# too. The kernel must have their drivers built in: nothing loads modules
# before the root disk. QEMU loads the kernel, from the image, as this
# firmware knows none of them; and the other built-in ones, by name, in the
# kernel.
#   IMG=FILE   the image (latest by default); VM in NICKEL_VMTEST_DIR
set -u
export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-b}
export NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9224}
IMG=${IMG:-/srv/nickel/src/src/build/images/nickel/latest/chromiumos_qemu_image.bin}
. "$(dirname "$(readlink -f "$0")")/vm-boot.sh"
unit=nickel-$(basename "$NICKEL_VMTEST_DIR")
t=$(mktemp -d)
trap 'systemctl stop "$unit" 2>/dev/null; rm -rf "$t"' EXIT
loop=$(losetup -f --show -rP "$IMG"); mkdir "$t/m"
mount -o ro "${loop}p12" "$t/m" && cp "$t/m/syslinux/vmlinuz.A" "$t/vmlinuz"
umount "$t/m"; losetup -d "$loop"
fail=0
start() { # DISK
	systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null
	systemd-run --quiet --unit "$unit" --collect -E NICKEL_VMTEST_DIR="$NICKEL_VMTEST_DIR" \
		-E NICKEL_VMTEST_SSHPORT="$NICKEL_VMTEST_SSHPORT" -E NICKEL_VMTEST_DISK="$1" \
		-E NICKEL_VMTEST_KERNEL="$t/vmlinuz" -E NICKEL_VMTEST_APPEND="cgroup_no_v1=all" \
		/usr/local/bin/nickel-vmtest "$IMG"
}
start megasas-gen2
log=$NICKEL_VMTEST_DIR/serial.log
for _ in $(seq 1 90); do grep -aqs 'Waiting for root device' "$log" && break; sleep 1; done
if grep -aq 'megaraid_sas .*FW now in Ready' "$log" && grep -aq 'Attached SCSI disk' "$log"; then
	echo "ok    megasas-gen2: its disk is found"
else
	echo "FAIL  megasas-gen2: no disk"; fail=1
fi
for c in pvscsi:vmw_pvscsi mptsas1068:mptsas; do
	disk=${c%:*} driver=${c#*:}
	start "$disk"
	(WAIT_SSH_TRIES=25; wait_ssh) >/dev/null || { echo "FAIL  $disk: didn't start"; fail=1; continue; }
	got=$(timeout 20 nickel-vmssh 'd=$(readlink -f "/sys/block/$(basename "$(rootdev -s -d)")"); h=$(grep -oE "host[0-9]+" <<<"$d" | head -1); cat "/sys/class/scsi_host/$h/proc_name"' </dev/null 2>/dev/null)
	if [ "$got" = "$driver" ]; then echo "ok    $disk: started from it"; else echo "FAIL  $disk: root is on '$got', not $driver"; fail=1; fi
done
missing=
for d in sata_nv sata_sis sata_via sata_uli sata_sil sata_sil24 sata_mv sata_promise pata_amd pata_atiixp pata_jmicron pata_marvell pata_via isci mpt3sas hpsa smartpqi aacraid; do
	timeout 20 nickel-vmssh "grep -q '/$d\.ko' /lib/modules/\$(uname -r)/modules.builtin" </dev/null || missing+=" $d"
done
[ -z "$missing" ] && echo "ok    the other controllers' drivers are built in" || { echo "FAIL  not built in:$missing"; fail=1; }
exit $fail
