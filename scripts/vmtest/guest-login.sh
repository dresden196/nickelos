#!/bin/bash
# Runs on the build host: from the OOBE welcome screen of the running test VM
# (NICKEL_VMTEST_DIR's), sign in as guest: Get started, setup's page with its
# two ways to start (Chrome 0089), the account page's Browse as Guest, the
# guest terms. NICKEL_TEST_EXPERIENCE=minimal picks Minimal on the way, as
# setup-account.sh does. Fails when no guest session started.
vm() { nickel-vmssh "$@" </dev/null; }
state() { vm "dbus-send --system --print-reply --dest=org.chromium.SessionManager /org/chromium/SessionManager org.chromium.SessionManagerInterface.RetrieveSessionState 2>/dev/null" | grep -oE 'string "[a-z]+"' | tail -1; }
wait_log() { for i in $(seq 1 "${2:-40}"); do vm "grep -qs '$1' /var/log/chrome/chrome" && return 0; sleep 2; done; echo "TIMEOUT waiting for: $1"; return 1; }
wait_log "AdvanceToScreen" 60 || exit 1; sleep 15
nickel-vmctl click 214 649
wait_log "SetCurrentScreen: nickel-setup" 60 || exit 1; sleep 10
if [ "${NICKEL_TEST_EXPERIENCE:-}" = minimal ]; then
	nickel-vmctl key shift-tab; sleep 1; nickel-vmctl key down; sleep 1
fi
nickel-vmctl click 1028 647
wait_log "SetCurrentScreen: local-account-creation" 60 || exit 1; sleep 10
nickel-vmctl click 87 776
wait_log "SetCurrentScreen: guest-tos" 60 || exit 1; sleep 25
nickel-vmctl click 1028 647
for i in $(seq 1 30); do [ "$(state)" = 'string "started"' ] && { echo "guest session started"; sleep 20; exit 0; }; sleep 3; done
echo "FAIL: no guest session"
exit 1
