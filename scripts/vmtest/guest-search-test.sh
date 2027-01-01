#!/bin/bash
# Runs on the build host, as root: which search engine a guest gets (Chrome
# 0139, release-bugs 80), on a fresh image (latest, or IMG=) in its own VM
# (NICKEL_VMTEST_DIR /srv/nickel/vmtest-v, ssh port 9231), with Chrome's
# DevTools:
#   1. Browse as Guest from setup's welcome screen
#   2. the browser's first window doesn't ask for a search engine
#   3. words typed in the address bar go to DuckDuckGo
#   4. the guest can still pick another engine (chrome://settings/search)
# NICKEL_TEST_EXPERIENCE=minimal (or full): setup's choice on the way; on a
# Minimal device Chrome asks accounts (0092), and asked guests too.
# Screenshots: $D/flow/guest-search-*.png. The VM keeps running.
set -u
export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-v}
export NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9231}
D=$NICKEL_VMTEST_DIR
here=$(dirname "$(readlink -f "$0")")
IMG=${IMG:-/srv/nickel/src/src/build/images/nickel/latest/chromiumos_qemu_image.bin}
DEVTOOLS=${DEVTOOLS:-9331}
fail=0
bad() { echo "FAIL: $*"; fail=1; }
vm() { nickel-vmssh "$@" </dev/null; }
shot() { sleep 2; nickel-vmctl shot "$D/flow/guest-search-$1.png"; }
. "$here/vm-boot.sh"

mkdir -p "$D/flow"
unit=nickel-$(basename "$D")
systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null
systemd-run --unit "$unit" --collect -E NICKEL_VMTEST_DIR="$D" \
	-E NICKEL_VMTEST_SSHPORT="$NICKEL_VMTEST_SSHPORT" \
	/usr/local/bin/nickel-vmtest "$IMG" >/dev/null
sleep 5
systemctl is-active -q "$unit" || { echo "the VM did not start"; journalctl -u "$unit" | tail -5; exit 1; }
tunnel=
cleanup() { [ -n "$tunnel" ] && kill "$tunnel" 2>/dev/null; }
trap cleanup EXIT
wait_ssh
for _ in $(seq 60); do vm "grep -qs AdvanceToScreen /var/log/chrome/chrome" && break; sleep 2; done
vm 'mount -o remount,rw / 2>/dev/null
echo --remote-debugging-port=9223 >> /etc/chrome_dev.conf
stop ui >/dev/null; rm -f /var/log/chrome/chrome; start ui >/dev/null'

echo "== 1. Browse as Guest (setup: ${NICKEL_TEST_EXPERIENCE:-as it starts})"
bash "$here/guest-login.sh" || { shot nologin; exit 1; }
ssh -i /root/.ssh/cros_testing_rsa -p "$NICKEL_VMTEST_SSHPORT" \
	-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
	-N -L "$DEVTOOLS":127.0.0.1:9223 root@127.0.0.1 &
tunnel=$!
sleep 3
echo "device's choice: $(vm "python3 -c \"import json; print(json.load(open('/home/chronos/Local State')).get('nickel', {}).get('setup', {}).get('pending_experience'))\"")"
urls() { curl -s "http://127.0.0.1:$DEVTOOLS/json/list" | python3 -c "
import json, sys
print('\n'.join(t['type'] + ' ' + t['url'][:150] for t in json.load(sys.stdin)))"; }
js() {
	cat > "$D/guest-search.js"
	python3 "$here/cdp-eval.py" "$DEVTOOLS" "$1" "$D/guest-search.js" | tr -d '\n' | sed -E 's/  +/ /g'; echo
}
[ -n "$(urls 2>/dev/null)" ] || { echo "FAIL: no DevTools in the guest session"; shot nodevtools; exit 1; }

echo "== 2. the browser's first window"
python3 "$here/cdp-eval.py" "$DEVTOOLS" --open about:blank
sleep 20
shot 1-window
if urls | grep -q 'chrome://search-engine-choice'; then
	bad "asked for a search engine"
else
	echo "not asked for a search engine"
fi

echo "== 3. words typed in the address bar"
nickel-vmctl key ctrl-t; sleep 3
nickel-vmctl key ctrl-l; sleep 1
nickel-vmctl type 'nickel plating'; sleep 1
nickel-vmctl key ret; sleep 10
shot 2-search
got=$(urls | grep -E 'nickel(\+|%20)plating' | head -1)
echo "went to: ${got:-nothing}"
case "$got" in *duckduckgo.com/*) ;; *) bad "not DuckDuckGo"; urls ;; esac

echo "== 4. another engine can be picked"
python3 "$here/cdp-eval.py" "$DEVTOOLS" --open chrome://settings/search
sleep 5
settings=$(js chrome://settings/search <<'JS'
(async () => {
  const p = (await import('chrome://settings/settings.js'));
  const b = p.SearchEnginesBrowserProxyImpl.getInstance();
  const name = l => (l.defaults.find(e => e.default) || {}).name;
  let l = await b.getSearchEnginesList();
  const before = name(l);
  const other = l.defaults.find(e => !e.default && e.canBeDefault);
  if (!other) return {before, others: 0};
  // As the page does: 1 is chrome://settings/search (Chrome stops itself
  // on 0), null no choice to keep for the next guest.
  b.setDefaultSearchEngine(other.id, 1, null);
  await new Promise(r => setTimeout(r, 1500));
  l = await b.getSearchEnginesList();
  return {before, picked: other.name, after: name(l),
          offered: l.defaults.map(e => e.name)};
})()
JS
)
echo "settings: $settings"
case "$settings" in *'"before": "DuckDuckGo'*) ;; *) bad "Settings doesn't have DuckDuckGo as the engine" ;; esac
python3 -c 'import json, sys
s = json.loads(sys.argv[1][sys.argv[1].index("{"):sys.argv[1].rindex("}") + 1])
sys.exit(s.get("picked") is None or s["after"] != s["picked"])' "$settings" 2>/dev/null || bad "the engine picked in Settings wasn't taken"
shot 3-settings
# Not the one of this test's own "stop ui" right after the start: on a busy
# host Chrome takes longer to go than it's given, is aborted, and says so.
crashes=$(vm 'n=0; for m in /var/spool/crash/chrome*.meta /home/chronos/crash/chrome*.meta /run/daemon-store/crash/*/chrome*.meta; do
	[ -f "$m" ] && ! grep -aq "browser_shutdown_hang=true" "$m" && n=$((n + 1)); done; echo $n')
echo "chrome crashes: $crashes"
[ "$crashes" = 0 ] || bad "Chrome crashed"
[ "$fail" = 0 ] && echo "== done: OK" || echo "== done: FAILED"
exit "$fail"
