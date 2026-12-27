#!/bin/bash
# Runs on the build host. /etc/passwd, group, shadow, subuid and subgid as
# ordinary files (nickel-accounts; release-bugs 62): what usermod, useradd,
# groupadd, gpasswd and an editor change stays when NickelOS writes them again
# and across a restart, and the people in Settings > Accounts can sign in
# whatever happened to the files: emptied, overwritten, deleted, a link or a
# directory in their place, the saved copies gone, the power cut. (In the
# first version a damaged passwd kept the system from starting: the repair
# came after ChromeOS's services.)
#   IMG=.../chromiumos_qemu_image.bin accounts-files-test.sh
set -u
export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-b} NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9232}
IMG=${IMG:-/srv/nickel/src/src/build/images/nickel/latest/chromiumos_qemu_image.bin}
unit=nickel-vmtest-b
up() { for _ in $(seq 60); do timeout 6 nickel-vmssh 'pgrep -f [n]ickel-accountsd' </dev/null >/dev/null 2>&1 && break; sleep 1; done; sleep 2; }
off() { nickel-vmctl reset; sleep 12; up; }
systemctl stop "${unit}" 2>/dev/null; systemctl reset-failed "${unit}" 2>/dev/null; sleep 1
systemd-run -q --unit "${unit}" --collect -E NICKEL_VMTEST_DIR -E NICKEL_VMTEST_SSHPORT /usr/local/bin/nickel-vmtest "${IMG}"
trap 'systemctl stop "${unit}"' EXIT
sleep 15; up
log=$(mktemp)
use() { timeout 60 nickel-vmssh 'bash -s' <<'DEV'
u() { dbus-send --system --print-reply --dest=org.nickelos.Accounts /org/nickelos/Accounts org.nickelos.Accounts."$@" 2>&1 | tail -1; }
u CreateUser string:alice "string:Alice E" string:correct-horse boolean:true >/dev/null
bad=0; ok() { echo "ok    $*"; }; no() { echo "FAIL  $*"; bad=1; }; t() { d=$1; shift; "$@" >/tmp/t.out 2>&1 && ok "$d" || no "$d: $(tail -1 /tmp/t.out)"; }
[ -z "$(awk '$5 ~ "^/etc/(passwd|group|shadow)$"' /proc/self/mountinfo)" ] && ok "plain files, nothing mounted over them" || no "still mounts"
[ "$(stat -c '%a %U' /etc/shadow)" = "600 root" ] && ok "shadow is root's alone" || no "shadow $(stat -c '%a %U' /etc/shadow)"
[ "$(id -u alice)" = 5000 ] && id alice | grep -q wheel && ok "alice, administrator" || no "alice: $(id alice 2>&1)"
[ "$(echo correct-horse | sudo -u alice sudo -S -k -p '' id -un 2>&1 | tail -1)" = root ] && ok "her password works for sudo" || no "sudo"
[ "$(echo wrong | sudo -u alice sudo -S -k -p '' id -un 2>&1 | tail -1)" != root ] && ok "a wrong one doesn't" || no "sudo with a wrong password"
t groupadd groupadd dev; t "usermod -aG" usermod -aG dev alice; t "useradd -r" useradd -r -d /var/lib/svc -s /sbin/nologin svc; t chsh usermod -s /bin/sh alice
t "gpasswd -a" gpasswd -a alice audio; echo "containers:2000000000:1000000" >> /etc/subuid; sed -i 's/^\(alice:[^:]*:[^:]*:[^:]*:\)[^:]*/\1Alice Edited/' /etc/passwd && ok "sed -i on /etc/passwd" || no "sed -i"
u CreateUser string:bob string:Bob string:hunter2 boolean:false >/dev/null
nickel-gentoo account group nkgrp gid 903 >/dev/null 2>&1
DEV
}
kept() { echo "-- $1"; timeout 30 nickel-vmssh "bash -s x ${2:-}" <<'DEV'
bad=0; ok() { echo "ok    $*"; }; no() { echo "FAIL  $*"; bad=1; }
p=$(getent passwd alice); [ "$p" = "alice:x:5000:5000:Alice Edited:/home/alice:/bin/sh" ] && ok "her shell and comment" || no "alice: $p"
id alice | grep -q '(dev)' && id alice | grep -q '(wheel)' && ok "in dev, still in wheel" || no "$(id alice)"
getent passwd svc | grep -q '/var/lib/svc:/sbin/nologin' && ok "svc" || no "svc gone"
grep -q '^containers:2000000000:1000000$' /etc/subuid && grep -q '^root:100000000:' /etc/subuid && ok "the hand-added range and root's" || no "subuid: $(tr '\n' ' ' < /etc/subuid)"
[ "$2" = nobob ] && { id bob >/dev/null 2>&1 && no "bob is still there" || ok "bob deleted"; } || { [ "$(id -u bob 2>/dev/null)" = 5001 ] && ok "bob" || no "bob: $(id bob 2>&1)"; }
getent group nkgrp >/dev/null && ok "Gentoo's group" || no "nkgrp"
[ "$(echo correct-horse | sudo -u alice sudo -S -k -p '' id -un 2>&1 | tail -1)" = root ] && ok "sudo" || no "sudo"
for f in passwd group; do d=$(cut -d: -f1 /etc/$f | sort | uniq -d | tr '\n' ' '); [ -z "$d" ] && ok "$f: no name twice" || no "$f twice: $d"; done
DEV
}
do_() { timeout 15 nickel-vmssh "$1; sync" </dev/null; }
{
use
kept "after NickelOS wrote the files again"
off; kept "after a restart"
do_ 'dbus-send --system --print-reply --dest=org.nickelos.Accounts /org/nickelos/Accounts org.nickelos.Accounts.DeleteUser string:bob >/dev/null; : > /etc/passwd; : > /etc/shadow; head -c 300 /dev/urandom > /etc/group'
off; kept "passwd and shadow emptied, group junk, power cut" nobob
do_ 'rm -f /etc/passwd /etc/shadow /etc/group; ln -s /nowhere /etc/shadow; mkdir /etc/group'
off; kept "passwd deleted, shadow a dead link, group a directory" nobob
do_ 'rm -rf /var/lib/nickel/accounts/last; : > /etc/passwd; rm -f /etc/shadow'
off; echo "-- the saved copies gone too: the people can still sign in"
[ "$(do_ 'echo correct-horse | sudo -u alice sudo -S -k -p "" id -un')" = root ] && echo "ok    alice and her password" || echo "FAIL  alice"
} 2>&1 | tee "${log}"
n=$(grep -c '^ok' "${log}"); f=$(grep -c '^FAIL' "${log}"); rm -f "${log}"
echo "== ${n} ok, ${f} failed"
[ "${f}" = 0 ] && [ "${n}" -ge 45 ]
