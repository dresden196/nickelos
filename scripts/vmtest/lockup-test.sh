#!/bin/bash
# Runs on the build host, as root: what a stuck core does (release-bugs 78),
# on a fresh image (latest, or IMG=) in its own VM (NICKEL_VMTEST_DIR
# /srv/nickel/vmtest-v, ssh port 9231), whose core stall-core.py stops:
#   1. the settings: no panic on a soft lockup, one on a hard lockup, 10 s
#   2. a core that runs nothing else for 35 s: logged, no restart; let go,
#      the system runs on it again
#   3. a core that stops answering: the PC restarts
# The VM keeps running.
set -u
export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-v}
export NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9231}
D=$NICKEL_VMTEST_DIR
here=$(dirname "$(readlink -f "$0")")
IMG=${IMG:-/srv/nickel/src/src/build/images/nickel/latest/chromiumos_qemu_image.bin}
fail=0
bad() { echo "FAIL: $*"; fail=1; }
vm() { timeout 20 nickel-vmssh "$@" </dev/null; }
boot() { vm cat /proc/sys/kernel/random/boot_id 2>/dev/null; }
. "$here/vm-boot.sh"

unit=nickel-$(basename "$D")
systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null
systemd-run --unit "$unit" --collect -E NICKEL_VMTEST_DIR="$D" \
	-E NICKEL_VMTEST_SSHPORT="$NICKEL_VMTEST_SSHPORT" \
	/usr/local/bin/nickel-vmtest "$IMG" >/dev/null
sleep 5
systemctl is-active -q "$unit" || { echo "the VM did not start"; exit 1; }
wait_ssh

echo "== 1. settings (cores: $(vm nproc))"
got=$(vm 'sysctl -n kernel.softlockup_panic kernel.hardlockup_panic kernel.watchdog_thresh' | tr '\n' ' ')
echo "softlockup_panic hardlockup_panic watchdog_thresh: $got"
[ "$got" = "0 1 10 " ] || bad "settings: want 0 1 10"

echo "== 2. a core that runs nothing else"
b=$(boot); [ -n "$b" ] || { echo "FAIL: no boot id"; exit 1; }
# __preempt_count's address: from the build's map of this very kernel, moved
# as far as the VM's kernel was at its start (KASLR).
map=/srv/nickel/src/out/build/nickel/boot/System.map-$(vm uname -r)
link=$(awk '$3 == "__preempt_count" { print $1 }' "$map")
text=$(awk '$3 == "_text" { print $1 }' "$map")
now=$(vm cat /proc/kallsyms | awk '$3 == "_text" { print $1; exit }')
[ -n "$link" ] && [ -n "$text" ] && [ -n "$now" ] || { echo "FAIL: no address of __preempt_count ($map)"; exit 1; }
sym=$(printf %x $((0x$link + 0x$now - 0x$text)))
vm 'for c in 2 5; do nohup taskset -c $c timeout 90 dd if=/dev/zero of=/dev/null bs=1M >/dev/null 2>&1 & done'
sleep 2
for i in $(seq 40); do
	python3 "$here/stall-core.py" soft "$sym" && break
	[ "$i" = 40 ] && { echo "FAIL: no core at work in 40 tries"; exit 1; }
	sleep 0.2
done
sleep 35
# Let go first: with a core stuck, a sign-in can wait for something only that
# core would do, so no answer now says nothing about a restart.
for _ in $(seq 40); do python3 "$here/stall-core.py" release && break; sleep 0.3; done
for _ in $(seq 12); do now=$(boot); [ -n "$now" ] && break; sleep 5; done
if [ "$now" = "$b" ]; then
	echo "still the same start"
	seen=$(vm "dmesg | grep -m1 -o 'BUG: soft lockup.*'" | sed 's/CPU#[0-9]*/CPU#N/; s/ \[.*//; s/ for [0-9]*s/ for Ns/')
	if [ -n "$seen" ]; then echo "logged: $seen"; else bad "no soft lockup in the log"; fi
	# A process on each core in turn: the one let go runs programs again.
	ran=$(vm 'for c in $(seq 0 $(($(nproc) - 1))); do timeout 3 taskset -c $c echo $c; done' | wc -l)
	if [ "$ran" = "$(vm nproc)" ]; then echo "all $ran cores run programs again"; else bad "$ran cores run programs"; fi
else
	bad "the VM restarted or doesn't answer (${now:-no answer})"
fi

echo "== 3. a core that stops answering"
b=$(boot); [ -n "$b" ] || { sleep 60; b=$(boot); }
for i in $(seq 20); do
	python3 "$here/stall-core.py" hard && break
	[ "$i" = 20 ] && { echo "FAIL: no idle core in 20 tries"; exit 1; }
	sleep 0.5
done
SECONDS=0
for _ in $(seq 36); do
	sleep 5; now=$(boot); [ -n "$now" ] && [ "$now" != "$b" ] && break
done
if [ -n "$now" ] && [ "$now" != "$b" ]; then echo "restarted, back within $SECONDS s"; else bad "no restart"; fi
[ "$fail" = 0 ] && echo "== done: OK" || { echo "== done: FAILED"; exit 1; }
