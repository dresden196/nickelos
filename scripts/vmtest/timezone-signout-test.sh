#!/bin/bash
# Runs on the build host, as root: two things a person notices at once, on a
# fresh image (latest, or IMG=) in its own VM (NICKEL_VMTEST_DIR
# /srv/nickel/vmtest-v, ssh port 9231):
#   1. the time zone (release-bugs 100): Linux apps, and what Flatpak goes by
#      (/etc/timezone), have the zone Chrome sets, also after a change; a
#      link to something else than a zone changes nothing
#   2. signing out (release-bugs 99, 83): the sign-in screen comes back with
#      ui-post-stop as it is, 30 s slower, and when it's ended for being out
#      of time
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

unit=nickel-$(basename "$D")
systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null
systemd-run --quiet --unit "$unit" --collect -E NICKEL_VMTEST_DIR="$D" \
	-E NICKEL_VMTEST_SSHPORT="$NICKEL_VMTEST_SSHPORT" /usr/local/bin/nickel-vmtest "$IMG"
sleep 5
systemctl is-active -q "$unit" || { echo "FAIL  the VM did not start"; exit 1; }
wait_ssh
for _ in $(seq 30); do vm 'status ui; status nickel-hostnamed' | grep -c running | grep -q 2 && break; sleep 2; done
sleep 10

echo "== 1. the time zone"
link() { vm "ln -sfn '$1' /var/lib/timezone/localtime"; sleep 2; }
# The zone by name, as Flatpak gets it, and the C library's.
zone() { vm 'echo "$(cat /etc/timezone) $(date +%Z)"'; }
link /usr/share/zoneinfo/Asia/Tokyo
is "a zone" "Asia/Tokyo JST" "$(zone)"
link /usr/share/zoneinfo/America/New_York
is "another one" America/New_York "$(zone | cut -d' ' -f1)"
link /usr/share/zoneinfo/../../../etc/passwd
is "not a zone: as before" America/New_York "$(vm cat /etc/timezone)"
link /usr/share/zoneinfo/Europe/Berlin
vm 'restart nickel-hostnamed >/dev/null; sleep 2'
is "after the service restarts" Europe/Berlin "$(vm cat /etc/timezone)"
is "its rights" "644 root" "$(vm 'stat -c "%a %U" /etc/timezone')"

echo "== 2. signing out"
vm 'mkdir -p /usr/local/so; p=/usr/share/cros/init/ui-post-stop
awk "{print} /^trap /{print \"sleep 30\"}" $p > /usr/local/so/slow; chmod 755 /usr/local/so/slow
sed "s/^kill timeout .*/kill timeout 10/" /etc/init/ui.conf > /usr/local/so/short.conf'
is "the slow one is slow" 1 "$(vm 'grep -c "^sleep 30" /usr/local/so/slow')"
# signout SECONDS: how it went within that time
signout() {
	T=$(($1 + 30)) vm "rm -f /tmp/ui-respawn-timestamps; a=\$(pgrep -ox session_manager)
dbus-send --system --print-reply --dest=org.chromium.SessionManager /org/chromium/SessionManager org.chromium.SessionManagerInterface.StopSessionWithReason uint32:1 >/dev/null
for i in \$(seq $1); do sleep 1; b=\$(pgrep -ox session_manager); [ -n \"\$b\" ] && [ \"\$b\" != \"\$a\" ] && { echo back; exit; }; done; echo 'not back'"
}
is "as it is" back "$(signout 40)"
sleep 5
vm 'mount --bind /usr/local/so/slow /usr/share/cros/init/ui-post-stop'
is "30 s slower" back "$(signout 70)"
sleep 5
vm 'stop ui >/dev/null; mount --bind /usr/local/so/short.conf /etc/init/ui.conf; initctl reload-configuration; start ui >/dev/null; sleep 5'
is "out of time" back "$(signout 40)"
is "and it says so" 1 "$(vm 'grep -a "ui-post-stop.*out of time" /var/log/messages | grep -vc grep')"
[ $fail = 0 ] && echo "== done: OK" || echo "== done: FAILED"
exit $fail
