#!/bin/bash
# Runs on the build host, as root: SSH as a person turns it on (release-bugs
# 87), on a fresh image (latest, or IMG=) in its own VM (NICKEL_VMTEST_DIR
# /srv/nickel/vmtest-v, ssh port 9231). The test image's own sshd (Upstart's,
# port 22, not in a release) stays for the test; the service listens on 2200,
# from SSHD_OPTS: sshd_config.d is both's.
#   1. there and off: nothing listens, no host key is made for it yet
#   2. rc-service sshd start: signs in with a key, not without; the
#      firewall's port open for it, both kinds of address
#   3. a mistake in the settings: the running one stays, with its keys
#   4. stop: nothing listens, the port closed; a start that fails opens
#      nothing; a port from sshd_config.d is the one opened
#   5. rc-update add sshd default: up by itself after a restart
# The VM keeps running.
set -u
export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-v}
export NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9231}
D=$NICKEL_VMTEST_DIR
IMG=${IMG:-/srv/nickel/src/src/build/images/nickel/latest/chromiumos_qemu_image.bin}
. "$(dirname "$(readlink -f "$0")")/vm-boot.sh"
fail=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: wanted '$2', got '$3'"; fail=1; fi; }
vm() { timeout "${T:-60}" nickel-vmssh "$@" </dev/null; }
listens() { vm 'ss -ltnH "sport = :2200" | wc -l'; }
rules() { vm 'for i in iptables ip6tables; do $i -w -S INPUT | grep -c -- "--dport 2200 "; done' | tr '\n' ' '; }
login() { vm "ssh -p 2200 -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR $* root@127.0.0.1 echo in 2>&1 | tail -1"; }

unit=nickel-$(basename "$D")
systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null
systemd-run --quiet --unit "$unit" --collect -E NICKEL_VMTEST_DIR="$D" \
	-E NICKEL_VMTEST_SSHPORT="$NICKEL_VMTEST_SSHPORT" /usr/local/bin/nickel-vmtest "$IMG"
sleep 5
systemctl is-active -q "$unit" || { echo "FAIL  the VM did not start"; exit 1; }
wait_ssh

# SSHD_SERVICE=FILE: a service newer than the image's.
[ -z "${SSHD_SERVICE:-}" ] || timeout 60 nickel-vmssh 'rm -f /etc/init.d/sshd; cat > /etc/init.d/sshd; chmod 755 /etc/init.d/sshd' < "$SSHD_SERVICE"

# A test image's sshd answers before the login screen is up; services come
# after it (system-services), 15 s later on a busy host (39.24's release check).
is "OpenRC comes up" yes "$(T=150 vm 'for _ in $(seq 120); do initctl status nickel-openrc | grep -q running && { echo yes; break; }; sleep 1; done')"

echo "== 1. there, and off"
is "the service is known" 0 "$(vm 'rc-service --exists sshd; echo $?')"
is "not in a runlevel" 0 "$(vm 'rc-update show | grep -cw sshd')"
vm 'mkdir -p /etc/ssh/sshd_config.d; echo "SSHD_OPTS=\"-p 2200\"" > /etc/conf.d/sshd
	[ -f /root/try ] || ssh-keygen -q -t ed25519 -N "" -f /root/try
	mkdir -p /root/.ssh; cat /root/try.pub >> /root/.ssh/authorized_keys' 
is "nothing listens" 0 "$(listens)"

echo "== 2. rc-service sshd start"
key=$(vm 'cat /mnt/stateful_partition/etc/ssh/ssh_host_ed25519_key.pub')
is "starts" 0 "$(vm 'rc-service sshd start >/dev/null 2>&1; echo $?')"
[ "$fail" = 0 ] || vm 'echo "up $(cut -d. -f1 /proc/uptime) s, load $(cut -d" " -f1 /proc/loadavg)"; initctl status nickel-gentoo; initctl status nickel-openrc; rc-service sshd status; rc-service sshd start; echo "again: $?"; pgrep -af sshd | head -5; ls -la /run/openrc-sshd.pid; tail -5 /var/log/messages' 2>&1 | sed 's/^/      /' | cut -c1-200
is "listens, IPv4 and IPv6" 2 "$(listens)"
is "the firewall lets it in" "1 1 " "$(rules)"
is "signs in with a key" in "$(login -i /root/try)"
is "not without one" 1 "$(login -o PubkeyAuthentication=no | grep -c 'Permission denied')"
is "passwords aren't offered" 0 "$(login -o PubkeyAuthentication=no | grep -c password)"

echo "== 3. a mistake in the settings"
is "reload says so" 1 "$(vm 'echo "NoSuchThing yes" > /etc/ssh/sshd_config.d/10-mine.conf; rc-service sshd reload >/dev/null 2>&1; echo $?')"
is "the running one stays" in "$(login -i /root/try)"
is "the PC's keys stay" "$key" "$(vm 'cat /mnt/stateful_partition/etc/ssh/ssh_host_ed25519_key.pub')"
vm 'rm /etc/ssh/sshd_config.d/10-mine.conf'
is "reload with it corrected" 0 "$(vm 'rc-service sshd reload >/dev/null 2>&1; echo $?')"

echo "== 4. stop"
is "stops" 0 "$(vm 'rc-service sshd stop >/dev/null 2>&1; echo $?')"
is "nothing listens" 0 "$(listens)"
is "the port is closed" "0 0 " "$(rules)"

vm 'echo "NoSuchThing yes" > /etc/ssh/sshd_config.d/10-mine.conf'
is "a start that fails says so" 1 "$(vm 'rc-service sshd start >/dev/null 2>&1; echo $?')"
is "and opens nothing" "0 0 " "$(rules)"
vm 'rm /etc/ssh/sshd_config.d/10-mine.conf; echo "SSHD_OPTS=\"-p 22\"" > /etc/conf.d/sshd'
is "a port in use is no start" 1 "$(vm 'rc-service sshd start >/dev/null 2>&1; echo $?')"
vm 'echo "SSHD_OPTS=\"-p 2200\"" > /etc/conf.d/sshd'
vm 'echo "Port 2201" > /etc/ssh/sshd_config.d/10-mine.conf; mv /etc/conf.d/sshd /etc/conf.d/sshd.off; rc-service sshd start >/dev/null 2>&1'
is "a port from sshd_config.d" "2 1 1 " "$(vm 'ss -ltnH "sport = :2201" | wc -l; for i in iptables ip6tables; do $i -w -S INPUT | grep -c -- "--dport 2201 "; done' | tr '\n' ' ')"
vm 'rc-service sshd stop >/dev/null 2>&1; rm /etc/ssh/sshd_config.d/10-mine.conf; mv /etc/conf.d/sshd.off /etc/conf.d/sshd'

echo "== 5. at startup"
is "rc-update add" 0 "$(vm 'rc-update add sshd default >/dev/null 2>&1; echo $?')"
b=$(vm cat /proc/sys/kernel/random/boot_id)
vm 'sync; (sleep 1; reboot) >/dev/null 2>&1 &'
for _ in $(seq 40); do sleep 4; now=$(T=15 vm cat /proc/sys/kernel/random/boot_id 2>/dev/null); [ -n "$now" ] && [ "$now" != "$b" ] && break; done
is "restarted" yes "$([ -n "$now" ] && [ "$now" != "$b" ] && echo yes)"
for _ in $(seq 20); do [ "$(listens)" = 2 ] && break; sleep 3; done
is "listens by itself" 2 "$(listens)"
is "the firewall lets it in" "1 1 " "$(rules)"
is "signs in with a key" in "$(login -i /root/try)"
[ "$fail" = 0 ] && echo "== done: OK" || { echo "== done: FAILED"; exit 1; }
