#!/bin/bash
# Runs on the build host. The package records NickelOS brings into
# /var/db/pkg after an update (nickel-gentoo; release-bugs 72) through a power
# cut: right after they're written, in the middle, and records an earlier
# version left damaged; a package of the person's own stays throughout. And
# written data reaches the disk within half a minute.
#   IMG=.../chromiumos_qemu_image.bin records-powercut-test.sh
#   NICKEL_GENTOO=FILE: that nickel-gentoo in place of the image's (while
#   working on it); SYSCTL=FILE: the same for 30-nickel-writeback.conf.
set -u
export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-b} NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9232}
IMG=${IMG:-/srv/nickel/src/src/build/images/nickel/latest/chromiumos_qemu_image.bin}
unit=${UNIT:-nickel-vmtest-b}
fail=0
up() { for _ in $(seq 60); do timeout 6 nickel-vmssh 'pgrep -f [n]ickel-accountsd' </dev/null >/dev/null 2>&1 && return; sleep 1; done; echo "FAIL  the VM doesn't answer"; exit 1; }
cut_power() { nickel-vmctl reset; sleep 12; up; }
vm() { timeout 60 nickel-vmssh "G=/mnt/stateful_partition/nickel-gentoo; S=\$G/.os; V=/var/db/pkg; $1" </dev/null; }
check() { # what
	local out
	out=$(vm 'n=$(ls -d $V/*/*/ | wc -l); e=$(find $V -mindepth 3 -maxdepth 3 -name BUILD_TIME -size 0 | wc -l); m=0; for c in $(tar --zstd -tf /usr/share/nickel-gentoo/pkgdb.tar.zst 2>/dev/null | sed "s|^\./||" | grep "/BUILD_TIME$"); do [ -s "$V/$c" ] || m=$((m+1)); done; echo "$e $m $([ -s $V/app-misc/nk-yours-1/BUILD_TIME ] && echo yes || echo no) $([ -s $S/build ] && echo yes || echo no) $(cat $G/.rebuild 2>/dev/null | wc -w) ($n packages)"')
	case "${out}" in
	"0 0 yes yes 0 "*) echo "ok    $1 ${out#0 0 yes yes 0 }" ;;
	*) echo "FAIL  $1: damaged, missing, yours there, done, to rebuild: ${out}"; fail=1 ;;
	esac
}
systemctl stop "${unit}" 2>/dev/null; systemctl reset-failed "${unit}" 2>/dev/null; sleep 1
systemd-run -q --unit "${unit}" --collect -E NICKEL_VMTEST_DIR -E NICKEL_VMTEST_SSHPORT /usr/local/bin/nickel-vmtest "${IMG}"
trap 'systemctl stop "${unit}"' EXIT
sleep 15; up
put() { # FILE PATH-in-the-image: under the overlays
	timeout 30 nickel-vmssh "mkdir -p /tmp/r && mount --bind / /tmp/r && mount -o remount,rw /tmp/r; cat > /tmp/r$2; mount -o remount,ro /tmp/r; umount /tmp/r; sync" < "$1"
}
[ -n "${NICKEL_GENTOO:-}" ] && put "${NICKEL_GENTOO}" /usr/sbin/nickel-gentoo
[ -n "${SYSCTL:-}" ] && put "${SYSCTL}" /etc/sysctl.d/30-nickel-writeback.conf
vm 'd=$V/app-misc/nk-yours-1; mkdir -p $d; echo 1766700000 >$d/BUILD_TIME; echo 0 >$d/SLOT; echo gentoo >$d/repository; echo app-misc >$d/CATEGORY; echo nk-yours-1 >$d/PF; : >$d/USE; echo "obj /usr/share/nk-yours 0 0" >$d/CONTENTS; sync'

# 1. An update's first start, the power cut as soon as the PC is up.
vm 'echo another >$S/build; sync'
cut_power; cut_power
check "power cut right after an update's records"
# 2. In the middle: some written, some empty, the rest gone, not marked done.
vm 'rm -f $S/build; ls -d $V/*/*/ | grep -v nk-yours | awk "NR%3==0" | xargs rm -rf; for d in $(ls -d $V/*/*/ | grep -v nk-yours | awk "NR%4==0"); do for f in $d*; do : >$f; done; done; sync'
cut_power
check "power cut in the middle of them"
# 3. Marked done, but damaged (an earlier version).
vm 'for d in $(ls -d $V/*/*/ | grep -v nk-yours | awk "NR%2==0"); do for f in $d*; do : >$f; done; done; sync'
cut_power
check "damaged records repaired at the next start"
# 4. The marks damaged too.
vm ': >$S/records.json; : >$S/build; sync'
cut_power
check "with damaged marks"
# 5. Written data, half a minute later.
out=$(vm 'findmnt -no OPTIONS /var | grep -o "commit=[0-9]*"; findmnt -no OPTIONS /mnt/stateful_partition | grep -o "commit=[0-9]*"; for d in /var/lib /home; do echo kept >$d/nk-cut; done; sleep 40' | paste -sd' ')
cut_power
[ "$(vm 'cat /var/lib/nk-cut /home/nk-cut; rm -f /var/lib/nk-cut /home/nk-cut' | paste -sd' ')" = "kept kept" ] &&
	echo "ok    data written 40 s before a power cut is there (${out})" || { echo "FAIL  data written 40 s before a power cut is lost (${out})"; fail=1; }
exit ${fail}
