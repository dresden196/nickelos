#!/bin/bash
# Runs on the build host, as root: OpenVPN from Settings (shill) and on its
# own (release-bugs 89), on a fresh image (latest, or IMG=) in its own VM
# (NICKEL_VMTEST_DIR /srv/nickel/vmtest-v, ssh port 9231). The servers run on
# this host in a network namespace of their own, reached by the VM at
# 10.0.2.2: the Unified root's openvpn, and ChromeOS's old 2.4 from the
# board's root with negotiation off, as servers of its time.
#   1. the version; Gentoo's isn't masked
#   2. shill, user and password, a server of today: connected; accounts' and
#      guests' traffic and DNS go through it (93); the agreed cipher
#   3. shill, a wrong password: refused, and said so
#   4. shill, a profile's cipher (AES-256-CBC) with the 2.4 server
#   5. shill, a certificate from ChromeOS's store (chaps; without a TPM it
#      keeps them in software), named by its short ID as Settings does
#   6. openvpn on its own, as a person or another client starts it, with a
#      profile of today (data-ciphers, providers); its DNS is used, and
#      /etc/resolv.conf is NickelOS's link again after it
# The VM keeps running.
set -u
export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-v}
export NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9231}
D=$NICKEL_VMTEST_DIR
IMG=${IMG:-/srv/nickel/src/src/build/images/nickel/latest/chromiumos_qemu_image.bin}
G=${NICKEL_GENTOO_ROOT:-/srv/nickel/unified/root}
B=${NICKEL_BOARD_ROOT:-/srv/nickel/src/out/build/nickel}
OLD=${NICKEL_OLD_OPENVPN:-/srv/nickel/openvpn-2.4}
here=$(dirname "$(readlink -f "$0")")
. "$here/vm-boot.sh"
fail=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: wanted '$2', got '$3'"; fail=1; fi; }
vm() { timeout "${T:-60}" nickel-vmssh "$@"; }
ns=vpntest
t=$(mktemp -d /srv/nickel/vpn-test.XXXXXX)
pids=()
cleanup() {
	[ ${#pids[@]} = 0 ] || kill "${pids[@]}" 2>/dev/null
	ip netns pids "$ns" 2>/dev/null | xargs -r kill 2>/dev/null
	ip netns del "$ns" 2>/dev/null
	rm -rf "$t" "$G/root/vpn-test" "$OLD/root/vpn-test"
}
trap cleanup EXIT

# Keys for this run only.
(cd "$t" && openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=vpn-test-ca -keyout ca.key -out ca.crt
openssl req -newkey rsa:2048 -nodes -subj /CN=server -keyout server.key -out server.csr
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 2 -out server.crt \
	-extfile <(printf 'extendedKeyUsage=serverAuth\nkeyUsage=digitalSignature,keyEncipherment\n')
openssl req -newkey rsa:2048 -nodes -subj /CN=client -keyout client.key -out client.csr
openssl x509 -req -in client.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 2 -outform DER -out client.der \
	-extfile <(printf 'extendedKeyUsage=clientAuth\nkeyUsage=digitalSignature\n')
openssl pkcs8 -topk8 -nocrypt -in client.key -outform DER -out client-key.der) 2>/dev/null
cat > "$t/login.sh" <<'X'
#!/bin/sh
[ "$(sed -n 1p "$1")" = tester ] && [ "$(sed -n 2p "$1")" = vpn-test-pw ]
X
chmod 755 "$t/login.sh"
ip netns add "$ns" && ip -n "$ns" link set lo up || exit 1
serve() { # ROOT PORT NET OPTION...
	local root=$1 port=$2 net=$3; shift 3
	mkdir -p "$root/root/vpn-test"; cp "$t"/{ca.crt,server.crt,server.key,login.sh} "$root/root/vpn-test/"
	{ printf '%s\n' "port $port" "proto tcp-server" "dev tun$port" "dev-type tun" "topology subnet" \
		"server $net.0 255.255.255.0" "ca ca.crt" "cert server.crt" "key server.key" "dh none" \
		"tmp-dir /tmp" "verb 3" \
		"push \"route 10.250.0.0 255.255.0.0\"" "$@"; } > "$root/root/vpn-test/$port.conf"
	ip netns exec "$ns" chroot "$root" /usr/sbin/openvpn --cd /root/vpn-test --config "$port.conf" > "$D/vpn-server-$port.log" 2>&1 &
	pids+=($!)
	socat "TCP-LISTEN:$port,bind=127.0.0.1,fork,reuseaddr" "EXEC:ip netns exec $ns socat STDIO TCP\:127.0.0.1\:$port" 2>/dev/null &
	pids+=($!)
}
login=("verify-client-cert none" "username-as-common-name" "script-security 2"
	"auth-user-pass-verify /root/vpn-test/login.sh via-file")
serve "$G" 11940 10.99.1 "${login[@]}" 'push "dhcp-option DNS 10.99.1.1"'
serve "$G" 11942 10.99.3 "verify-client-cert require"
serve "$OLD" 11941 10.99.2 "${login[@]}" "cipher AES-256-CBC" "ncp-disable"
up() { local p; for p in 11940 11941 11942; do grep -q 'Initialization Sequence Completed' "$D/vpn-server-$p.log" || return 1; done; }
for ((i = 0; i < 60; i++)); do up && break; sleep 1; done # a busy host takes a while
up || {
	echo "FAIL  the servers did not start"
	for f in "$D"/vpn-server-1194?.log; do tail -n 3 "$f"; done
	exit 1
}
echo "servers: $(sed -n -E 's/.*(OpenVPN 2\.[0-9.]+) .*/\1/p' "$D/vpn-server-11940.log" "$D/vpn-server-11941.log" | tr '\n' ' ')"

unit=nickel-$(basename "$D")
systemctl stop "$unit" 2>/dev/null; systemctl reset-failed "$unit" 2>/dev/null
systemd-run --quiet --unit "$unit" --collect -E NICKEL_VMTEST_DIR="$D" \
	-E NICKEL_VMTEST_SSHPORT="$NICKEL_VMTEST_SSHPORT" /usr/local/bin/nickel-vmtest "$IMG"
sleep 5
systemctl is-active -q "$unit" || { echo "FAIL  the VM did not start"; exit 1; }
wait_ssh
vm 'mkdir -p /usr/local/vpn-test; cat > /usr/local/vpn-test/ca.crt' < "$t/ca.crt"
vm 'cat > /usr/local/vpn-test/vpn.py' <<'P'
"""vpn.py NAME PORT PASSWORD|certificate [CIPHER]: an OpenVPN service in shill, as
Settings makes it; connects, prints the state it ends in and its error."""
import sys, time
import gi
from gi.repository import Gio, GLib
name, port, password = sys.argv[1:4]
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
def call(path, iface, method, args=None):
    return bus.call_sync('org.chromium.flimflam', path, 'org.chromium.flimflam.' + iface, method,
                         args, None, Gio.DBusCallFlags.NONE, 30000, None)
S = lambda v: GLib.Variant('s', v)
conf = {'Type': S('vpn'), 'Provider.Type': S('openvpn'), 'Provider.Host': S('10.0.2.2'), 'Name': S(name),
        'GUID': S('vpn-test-' + name), 'OpenVPN.Port': S(port), 'OpenVPN.Proto': S('tcp'),
        'OpenVPN.User': S('tester'), 'OpenVPN.Password': S(password), 'OpenVPN.Verb': S('4'),
        'OpenVPN.CACertPEM': GLib.Variant('as', [open('/usr/local/vpn-test/ca.crt').read()])}
if password == 'certificate':
    del conf['OpenVPN.User'], conf['OpenVPN.Password']
    conf['OpenVPN.Pkcs11.ID'] = S('a1b2c3'); conf['OpenVPN.Pkcs11.PIN'] = S('111111')
elif len(sys.argv) > 4:
    conf['OpenVPN.Cipher'] = S(sys.argv[4])
path = call('/', 'Manager', 'ConfigureService', GLib.Variant('(a{sv})', (conf,))).unpack()[0]
props = lambda: call(path, 'Service', 'GetProperties').unpack()[0]
call(path, 'Service', 'Connect')
state = ''
for _ in range(80):
    p = props(); state = p['State']
    if state in ('online', 'ready', 'no-connectivity', 'redirect-found', 'portal-suspected', 'failure'):
        break
    if state == 'idle' and p.get('PreviousError'):
        break
    time.sleep(0.5)
up = state not in ('idle', 'failure', 'association', 'configuration')
print('connected' if up else 'refused', p.get('Error') if state == 'failure' else p.get('PreviousError') if not up else '')
P
connect() { vm "python3 /usr/local/vpn-test/vpn.py $*" </dev/null 2>&1 | tail -1 | sed 's/ *$//'; }
drop() { vm "python3 - <<'P'
from gi.repository import Gio, GLib
b = Gio.bus_get_sync(Gio.BusType.SYSTEM)
c = lambda p, i, m, a=None: b.call_sync('org.chromium.flimflam', p, 'org.chromium.flimflam.' + i, m, a, None, 0, 30000, None)
for s in c('/', 'Manager', 'GetProperties').unpack()[0]['Services']:
    try:
        if c(s, 'Service', 'GetProperties').unpack()[0]['Type'] == 'vpn': c(s, 'Service', 'Disconnect')
    except GLib.Error: pass
P" </dev/null >/dev/null 2>&1; sleep 3; }
# What the server at the tunnel's other end sees, asked as an account (as
# Chrome and apps run), or as user ID $2: the tunnel's address, or nothing. Not
# a ping as root: a Settings VPN doesn't carry root's, and another network may
# have that address.
cat > "$t/who.py" <<'X'
import http.server, socket, threading
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s): s.send_response(200); s.end_headers(); s.wfile.write(b"vpn " + s.client_address[0].encode())
    def log_message(s, *a): pass
def dns():
    k = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); k.bind(("0.0.0.0", 53))
    while True:
        q, a = k.recvfrom(512)
        ok = b"\x06inside\x04test" in q and q[-4:-2] == b"\0\x01"
        ans = b"\xc0\x0c\0\x01\0\x01\0\0\0\x05\0\x04\x0a\x63\x01\x01" if ok else b""
        end = q.index(b"\0", 12) + 5
        k.sendto(q[:2] + (b"\x81\x80" if ok else b"\x81\x83") + q[4:6] + (b"\0\x01" if ok else b"\0\0") + b"\0\0\0\0" + q[12:end] + ans, a)
threading.Thread(target=dns, daemon=True).start()
http.server.ThreadingHTTPServer(("0.0.0.0", 8099), H).serve_forever()
X
ip netns exec "$ns" python3 "$t/who.py" 2>/dev/null &
pids+=($!)
as() { vm "python3 - ${2:-5000} $1" <<'X' 2>/dev/null
import os, sys, time, urllib.request
os.setgid(1000); os.setuid(int(sys.argv[1]))
for _ in range(4):
    try:
        r = urllib.request.urlopen("http://%s:8099/" % sys.argv[2], timeout=3).read().decode()
        print("yes" if r.startswith("vpn 10.99.") else "from " + r); break
    except OSError: time.sleep(1)
else: print("no")
X
}
logged() { vm "grep -a 'Negotiated cipher' /var/log/net.log /var/log/messages 2>/dev/null | tail -1 | sed 's/.*cipher: //'" </dev/null; }

echo "== 1. the openvpn there"
is "2.7" 2.7 "$(vm 'openvpn --version | sed -n -E "1s/OpenVPN ([0-9]+\.[0-9]+).*/\1/p"' </dev/null)"
is "shill's is the same" same "$(vm '[ /usr/sbin/openvpn -ef "$(command -v openvpn)" ] && echo same' </dev/null)"
is "not held back" 0 "$(vm 'grep -c net-vpn/openvpn /etc/portage/package.mask/nickel-held-back' </dev/null)"
is "Google's changes are in it" 2 "$(vm 'grep -aoE "Data channel cipher,%s|redirect_private" /usr/sbin/openvpn | sort -u | wc -l' </dev/null)"

echo "== 2. Settings, a server of today"
is "connects" connected "$(connect today 11940 vpn-test-pw)"
is "an account's traffic goes through it" yes "$(as 10.99.1.1)"
is "the last account's too" yes "$(as 10.99.1.1 5999)"
is "a guest's too" yes "$(as 10.99.1.1 1000)"
is "a name only the VPN's DNS knows" yes "$(as host.inside.test)"
is "the agreed cipher" AES-256-GCM "$(logged)"
drop
is "gone after it" 0 "$(vm 'pgrep -c -x openvpn' </dev/null)"

echo "== 3. a wrong password"
is "refused" refused "$(connect wrong 11940 not-this-one | cut -d' ' -f1)"
drop

echo "== 4. an old server, a profile with its cipher"
is "connects" connected "$(connect old 11941 vpn-test-pw AES-256-CBC)"
is "an account's traffic goes through it" yes "$(as 10.99.2.1)"
drop

echo "== 5. a certificate from ChromeOS's store"
for f in client.der client-key.der; do vm "cat > /usr/local/vpn-test/$f" < "$t/$f"; done
is "kept in the store" 2 "$(vm 'cd /usr/local/vpn-test; for x in client.der:cert client-key.der:privkey; do
	p11_replay --slot=0 --import --path=${x%:*} --type=${x#*:} --id=a1b2c3 2>&1 | grep -c "C_CreateObject: CKR_OK"; done | grep -c 1' </dev/null)"
is "connects" connected "$(connect certificate 11942 certificate)"
is "an account's traffic goes through it" yes "$(as 10.99.3.1)"
is "signed in as" client "$(sed -n -E 's/.*VERIFY OK: depth=0, CN=([a-z]+).*/\1/p' "$D/vpn-server-11942.log" | tail -1)"
drop

echo "== 6. openvpn on its own, a profile of today"
dns=$(vm 'readlink /etc/resolv.conf; cat /etc/resolv.conf' </dev/null)
vm 'cd /usr/local/vpn-test; printf "tester\nvpn-test-pw\n" > login; chmod 600 login; cat > today.ovpn' <<'X'
client
dev tun
proto tcp
remote 10.0.2.2 11940
ca ca.crt
auth-user-pass login
remote-cert-tls server
providers legacy default
data-ciphers AES-256-GCM:CHACHA20-POLY1305
X
is "connects" 1 "$(vm 'cd /usr/local/vpn-test; openvpn --config today.ovpn --daemon --writepid pid --log log
	for i in $(seq 20); do grep -q "Initialization Sequence Completed" log && break; sleep 1; done; grep -c "Initialization Sequence Completed" log' </dev/null)"
is "an account's traffic goes through it" yes "$(as 10.99.1.1)"
is "its DNS comes first" 10.99.1.1 "$(vm 'sed -n "s/^nameserver //p" /etc/resolv.conf | head -1' </dev/null)"
vm 'kill $(cat /usr/local/vpn-test/pid); sleep 3' </dev/null
is "NickelOS's DNS is as before" "$dns" "$(vm 'readlink /etc/resolv.conf; cat /etc/resolv.conf' </dev/null)"
[ "$fail" = 0 ] && echo "== done: OK" || { echo "== done: FAILED"; exit 1; }
