# Sourced by the tests that boot a VM (nickel-vmtest).
#
# wait_ssh: until the guest's sshd answers, 4 s apart; WAIT_SSH_FIRST
# (default 15 s) before the first try, WAIT_SSH_TRIES (default 90) tries.
# A VM whose firmware dropped to its UEFI shell is reset, twice at most: with
# the host busy, OVMF's boot from the disk failed and it went on to the shell,
# where the VM waits for nothing (unified-update's VM on N, booted right after
# the update payload was made: the release checks of 16883.27.1 and 27.3).
# The VM is NICKEL_VMTEST_DIR's, as for nickel-vmssh and nickel-vmctl.
wait_ssh() {
	local first=${WAIT_SSH_FIRST:-15} tries=${WAIT_SSH_TRIES:-90} i resets=0 seen=0
	local serial="${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest}/serial.log"
	sleep "$first"
	for i in $(seq 1 "$tries"); do
		timeout 15 nickel-vmssh true </dev/null 2>/dev/null && return 0
		# Only what the firmware wrote since the last reset: a boot that
		# goes on to Linux writes little, and the old prompt stays above it.
		if [ "$resets" -lt 2 ] && tail -c +$((seen + 1)) "$serial" 2>/dev/null | grep -q 'Shell>'; then
			resets=$((resets + 1))
			seen=$(stat -c %s "$serial")
			echo "the VM's firmware is at its UEFI shell: reset ($resets)"
			nickel-vmctl reset
			sleep "$first"
		fi
		sleep 4
	done
	echo "SSH NEVER CAME UP"
	exit 1
}
