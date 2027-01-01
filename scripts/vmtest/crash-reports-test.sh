#!/bin/bash
# Runs on the build host, against the test VM with "tester" signed in: a
# crash is recorded when the directory is full of old reports (release-bugs
# 71): the oldest one goes, with its logs. For a system program's reports
# (/var/spool/crash) and for the account's (its own crash directory).
set -u
vm() { timeout 60 nickel-vmssh "$@" </dev/null; }
fail=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: wanted '$2', got '$3'"; fail=1; fi; }
one() { # WHAT DIR HOW-TO-RUN-AS
	local what=$1 dir=$2 as=$3
	vm "cd $dir && rm -rf /var/tmp/nickel-crash && mkdir /var/tmp/nickel-crash && find . -maxdepth 1 -type f -exec mv -t /var/tmp/nickel-crash {} +
owner=\$(stat -c %u:%g .); for i in \$(seq 1 32); do for e in meta dmp log; do f=old\$i.20260101.000000.00000.\$i.\$e; : > \$f
touch -d @\$((1767225600 + i * 3600)) \$f; done; done; $4"
	is "$what: full" 32 "$(vm "ls $dir | grep -c '\.meta\$'")"
	vm "$as sleep 71 & sleep 1; kill -SEGV \$(pgrep -fx 'sleep 71'); wait" >/dev/null 2>&1
	for _ in $(seq 1 15); do [ "$(vm "ls $dir | grep -cE '^(sleep|coreutils).*\.meta\$'")" = 1 ] && break; sleep 1; done
	is "$what: the new crash is recorded" 1 "$(vm "ls $dir | grep -cE '^(sleep|coreutils).*\.meta\$'")"
	is "$what: the oldest report went, with its log" "" "$(vm "ls $dir | grep '^old1\.'")"
	is "$what: the next one stays" 3 "$(vm "ls $dir | grep -c '^old2\.'")"
	vm "cd $dir && rm -f old*.20260101.* sleep.* coreutils.*; find /var/tmp/nickel-crash -type f -exec mv -t . {} +; rm -rf /var/tmp/nickel-crash"
}
one "a system program" /var/spool/crash "" ":"
user=$(vm 'getent passwd | awk -F: "\$3 >= 5000 && \$3 < 6000 { print \$1; exit }"')
dir=$(vm 'ls -d /run/daemon-store/crash/*/ | head -1')
one "$user's program" "$dir" "nickel-session-exec" "chown $user old*"
exit $fail
