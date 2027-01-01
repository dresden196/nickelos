#!/bin/bash
# Runs on the build host, against the test VM with "tester" signed in and
# Gentoo's repository there (gentoo-test.sh): `nickel install` (release-bugs
# 73) as a person types it, in a terminal, from their account:
#   1. a package with a license of its own (google-chrome): asked; a no
#      installs nothing and keeps nothing
#   2. a name several packages have (docker): the apps first, a pick; a no
#      at the plan
#   3. a name none has (zzzznope): says so
#   4. a package with nothing to ask (htop): sudo's password, installed, runs
#   5. google-chrome with a yes: installed next to the system's Chrome, which
#      stays as it was (81), and opens a page as the person; the license is
#      kept for the package
#   6. without a terminal, a new license is never accepted
# Both packages are removed again.
set -u
PASS=nickel-test-pw
vm() { timeout "${T:-120}" nickel-vmssh "$@"; }
fail=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: wanted '$2', got '$3'"; fail=1; fi; }

vm 'cat > /usr/local/nickel-tty.py' <<'P'
"""nickel-tty.py ANSWERS COMMAND...: the command in a terminal, as the signed-in
account; ANSWERS (| between them) go to its questions in turn, the password
to sudo's. Prints what the terminal showed, then "exit N"."""
import glob, os, pty, pwd, re, select, sys
user = next(u for u in pwd.getpwall() if 5000 <= u.pw_uid < 6000)
answers, password = sys.argv[1].split('|') if sys.argv[1] else [], os.environ['P']
pid, fd = pty.fork()
if pid == 0:
    os.initgroups(user.pw_name, user.pw_gid); os.setgid(user.pw_gid); os.setuid(user.pw_uid)
    os.chdir('/')
    os.execvpe(sys.argv[2], sys.argv[2:], {
        'HOME': user.pw_dir, 'USER': user.pw_name, 'TERM': 'dumb', 'LANG': 'C.UTF-8',
        'PATH': '/usr/lib/nickel-gentoo/bin:/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin'})
out, seen = b'', 0
while select.select([fd], [], [], 900)[0]:
    try:
        d = os.read(fd, 65536)
    except OSError:
        break
    if not d:
        break
    out += d
    tail = out[seen:]
    if re.search(rb'[Pp]assword[^\n]*: ?$', tail):
        seen = len(out); os.write(fd, password.encode() + b'\n')
    elif re.search(rb'(Accept it\?|Which one\?|Install\?|Use (it|them)\?)[^\n]*$', tail):
        seen = len(out); os.write(fd, (answers.pop(0) if answers else '').encode() + b'\n')
print(out.decode(errors='replace').replace('\r', ''))
print('exit', os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
P
tty() { local a=$1; shift; vm "P=$PASS python3 /usr/local/nickel-tty.py '$a' $*" </dev/null; }
kept() { vm 'cat /etc/portage/package.license/nickel-install /etc/portage/package.accept_keywords/nickel-install 2>/dev/null | grep -v "^#"' </dev/null; }
vm 'test -d /var/db/repos/gentoo/metadata' </dev/null || { echo "FAIL  Gentoo's repository isn't there: run gentoo-test.sh first"; exit 1; }
vm 'rm -f /etc/portage/package.license/nickel-install /etc/portage/package.accept_keywords/nickel-install' </dev/null
desktop=$(vm 'sha256sum /opt/google/chrome/chrome' </dev/null)

out=$(tty n nickel install google-chrome)
is "google-chrome: its license is asked" 1 "$(grep -c 'license of its own: google-chrome' <<<"$out")"
out=$(tty n nickel install displaylink)
is "displaylink (NickelOS's repository): its license is asked" 1 "$(grep -c 'license of its own: DisplayLink' <<<"$out")"
is "and its text is there to read" yes "$(vm 'test -s /usr/share/nickel-gentoo/repo/nickel/licenses/DisplayLink && echo yes' </dev/null)"
is "no: nothing installed" "exit 1" "$(tail -1 <<<"$out")"
is "no: nothing kept" "" "$(kept)"

out=$(tty '1|n' nickel install docker)
is "docker: the app first" "app-containers/docker" "$(awk '$1 == 1 { print $2 }' <<<"$out")"
is "docker: a plan for the one picked" 1 "$(grep -c '^app-containers/docker: ' <<<"$out")"
out=$(tty '' nickel install zzzznope)
is "a name no package has" 1 "$(grep -c 'no package is called zzzznope' <<<"$out")"

out=$(T=900 tty y nickel install htop)
is "htop installed" "exit 0" "$(tail -1 <<<"$out")"
is "htop runs" htop "$(vm 'htop --version' </dev/null | awk 'NR == 1 { print $1 }')"

out=$(T=900 tty 'y|y' nickel install google-chrome)
is "google-chrome installed" "exit 0" "$(tail -1 <<<"$out")"
is "next to the system's Chrome" "/opt/google/chrome-stable/google-chrome" "$(vm 'readlink /usr/bin/google-chrome-stable' </dev/null)"
is "the system's Chrome as it was" "$desktop" "$(vm 'sha256sum /opt/google/chrome/chrome' </dev/null)"
is "the license kept, for the package" "www-client/google-chrome google-chrome" "$(kept)"
out=$(tty '' google-chrome-stable --headless --disable-gpu --user-data-dir=/tmp/nickel-gc --dump-dom "'data:text/html,<p id=x></p><script>x.textContent=6*7</script>'")
is "it opens a page" 1 "$(grep -c '<p id="x">42</p>' <<<"$out")"

vm 'rm -f /etc/portage/package.license/nickel-install; emerge -C www-client/google-chrome sys-process/htop' </dev/null >/dev/null 2>&1
is "removed again" "" "$(vm 'ls -d /opt/google/chrome-stable /usr/bin/htop 2>/dev/null' </dev/null)"
out=$(vm 'nickel install -y google-chrome 2>&1; echo "exit $?"' </dev/null)
is "without a terminal: no license accepted" "exit 1" "$(tail -1 <<<"$out")"
is "and nothing kept" "" "$(kept)"
exit $fail
