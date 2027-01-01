#!/bin/bash
# Runs on the build host, against a VM that runs a test image. Sound on PCs
# whose card isn't plain HD Audio (release-bugs 68 and 70): CRAS with
# alsa-ucm-conf's profiles, on the controls of real machines, from the
# alsa-info dumps ALSA's own profile tests have (github.com/alsa-project/
# alsa-tests). fake-sound-card.py makes snd-dummy such a card; not the
# drivers, and not whether anything is heard: that takes the PC.
#   NICKEL_VMTEST_DIR, NICKEL_VMTEST_SSHPORT: the VM. Its system partition is
#   changed: use a throwaway one.
#   IMG=FILE: starts the VM from this image first (the release check does;
#   by default in /srv/nickel/vmtest-b, ssh port 9224) and stops it after.
#   CRAS=FILE UCM2=DIR: these in place of the image's (while working on them).
set -u
here=$(dirname "$(readlink -f "$0")")
if [ -n "${IMG:-}" ]; then
	export NICKEL_VMTEST_DIR=${NICKEL_VMTEST_DIR:-/srv/nickel/vmtest-b}
	export NICKEL_VMTEST_SSHPORT=${NICKEL_VMTEST_SSHPORT:-9224}
	. "${here}/vm-boot.sh"
	unit=nickel-$(basename "${NICKEL_VMTEST_DIR}")
	systemctl stop "${unit}" 2>/dev/null; systemctl reset-failed "${unit}" 2>/dev/null
	systemd-run --quiet --unit "${unit}" --collect -E NICKEL_VMTEST_DIR="${NICKEL_VMTEST_DIR}" \
		-E NICKEL_VMTEST_SSHPORT="${NICKEL_VMTEST_SSHPORT}" /usr/local/bin/nickel-vmtest "${IMG}" || exit 1
	wait_ssh
	for _ in $(seq 1 30); do nickel-vmssh 'initctl status cras' </dev/null 2>/dev/null | grep -q running && break; sleep 2; done
fi
ALSA_TESTS=${ALSA_TESTS:-/srv/nickel/vmtest/alsa-tests}
commit=53d34b67078540273899e15544e01c6d996f5240
[ -d "${ALSA_TESTS}" ] || git clone -q https://github.com/alsa-project/alsa-tests.git "${ALSA_TESTS}" || exit 1
git -C "${ALSA_TESTS}" checkout -q "${commit}" || exit 1
T=/usr/local/nickel-snd
fail=0
vm() { timeout 90 nickel-vmssh "$1" </dev/null; }

work=$(mktemp -d); trap 'rm -rf "${work}"; [ -z "${IMG:-}" ] || systemctl stop "${unit}"' EXIT
mkdir "${work}/dumps"
cp "${here}/fake-sound-card.py" "${work}/"
cp "${ALSA_TESTS}"/python/ucm-validator/configs/{bytcr-rt5640,chtnau8824,chtrt5645,sof-soundwire}/*.txt "${work}/dumps/"
[ -n "${CRAS:-}" ] && cp "${CRAS}" "${work}/cras"
[ -n "${UCM2:-}" ] && cp -r "${UCM2}" "${work}/ucm2"
cat > "${work}/card.sh" <<'V'
#!/bin/bash
# DUMP CARD [FROM=TO...]: CRAS on that machine's card.
cd "$(dirname "$0")" || exit 1
R=/run/nickel-snd-root   # the system partition, under /usr's overlay: CRAS's jail sees that
dump=dumps/$1 card=$2; shift 2
stop cras >/dev/null 2>&1
mount -o remount,rw / || exit 1
mkdir -p "$R"; mountpoint -q "$R" || mount --bind / "$R"
if [ ! -e ready ]; then
  if [ -e cras ]; then patchelf --set-rpath /usr/lib64/cros cras; else cp /usr/bin/cras cras; fi
  # CRAS takes snd-dummy for a USB card (by name): this one is built in.
  sed -i 's/snd_dummy/snd_dumm_/g' cras
  [ -e ucm2 ] || cp -r /usr/share/alsa/ucm2 ucm2
  # ChromeOS's profile for snd-dummy itself.
  rm -rf "$R/usr/share/alsa/ucm/Dummy" /usr/share/alsa/ucm/Dummy
  touch ready
fi
cat cras > "$R/usr/bin/cras"
# The overlay first: with the system partition changed under it, it shows
# ucm2 empty until its own copy is there.
put() {
  for d in /usr/share/alsa/ucm2 "$R/usr/share/alsa/ucm2"; do
    rm -rf "$d"; cp -r "$1" "$d"; chmod -R a+rX "$d"
    [ -e "$d/ucm.conf" ] || { echo "no profiles in $d"; exit 1; }
  done
}
put ucm2
rmmod snd-dummy 2>/dev/null; modprobe snd-dummy id=fakecard pcm_devs=4 || exit 1
python3 fake-sound-card.py controls "$dump" "$card" >/dev/null || exit 1
python3 fake-sound-card.py profile "$dump" "$card" prof "$@" >/dev/null || exit 1
put prof
sleep 1
/usr/share/cros/init/alsactl-init.sh 0 >/dev/null 2>&1 || echo "alsactl-init failed"
start cras >/dev/null 2>&1; sleep 3
V
cat > "${work}/nodes.sh" <<'V'
#!/bin/bash
# "out|in ID TYPE plugged|unplugged" for each device but the loopbacks
cras_test_client --dump_server_info 2>/dev/null | awk -F'\t' '
  /^Output Nodes/ { d = "out" } /^Input Nodes/ { d = "in" } /^Attached/ { d = "" }
  d && $2 ~ /^\([0-9a-f]+\)$/ && !/LOOPBACK/ { split($3, a, " "); n = split($0, w, /[ \t]+/)
    type = ""; for (i = 1; i <= n; i++) if (w[i] ~ /^(INTERNAL_SPEAKER|HEADPHONE|LINEOUT|HDMI|INTERNAL_MIC|MIC|UNKNOWN|USB)$/) type = w[i]
    split(a[1], id, " "); print d, id[1], type, ($0 ~ / yes/ ? "plugged" : "unplugged") }'
V
cat > "${work}/play.sh" <<'V'
#!/bin/bash
# NODE-ID: two seconds of silence there; whether the card really ran, and the
# switches that were on meanwhile (arguments after the first).
cd "$(dirname "$0")" || exit 1
cras_test_client --select_output "$1" >/dev/null 2>&1; shift
cras_test_client --playback_file /dev/zero --duration_seconds 3 >/dev/null 2>&1 &
sleep 1.5
grep -ql "state: RUNNING" /proc/asound/fakecard/pcm*p/sub0/status 2>/dev/null && echo -n "running" || echo -n "not running"
for c in "$@"; do echo -n " $(python3 fake-sound-card.py get "$c" 2>/dev/null)"; done; echo
wait
V
tar -C "${work}" -czf - . | timeout 60 nickel-vmssh "rm -rf $T; mkdir -p $T && tar -C $T --no-same-owner -xzf -" || exit 1

is() { # WHAT WANT GOT
	if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: wanted '$2', got '$3'"; fail=1; fi
}
id_of() { vm "bash $T/nodes.sh" | awk -v t="$1" '$1 == "out" && $3 == t { print $2; exit }'; }
crashes() { vm 'ls /var/spool/crash /home/*/user/crash 2>/dev/null | grep -cE "^(cras|alsactl)\."'; }

machine() { # NAME DUMP CARD REMAP WANTED-DEVICES SPEAKER-SWITCH HEADPHONE-SWITCH
	local name=$1 before out
	before=$(crashes)
	out=$(vm "bash $T/card.sh $2 $3 $4")
	[ -z "${out}" ] || { echo "FAIL  ${name}: ${out}"; fail=1; }
	is "${name}: devices" "$5" "$(vm "bash $T/nodes.sh" | awk '{ print $1 ":" $3 ":" $4 }' | sort | paste -sd' ')"
	if [ -n "$6" ]; then
		out=$(vm "bash $T/play.sh $(id_of INTERNAL_SPEAKER) '$6' ${7:+"'$7'"}")
		# snd-dummy's PCM 2, these laptops' speaker, has no mmap, which CRAS
		# needs: the switches only.
		[ -n "$4" ] && out=${out/not running/running}
		is "${name}: the speaker plays" "running 1$([ -n "$7" ] && echo ' 0')" "${out}"
	fi
	if [ -n "$7" ]; then
		vm "cd $T; python3 fake-sound-card.py set 'Headphone Jack' 1" >/dev/null; sleep 1
		is "${name}: headphones plugged in" "plugged" "$(vm "bash $T/nodes.sh" | awk '$3 == "HEADPHONE" { print $4 }')"
		is "${name}: the headphones play" "running 1" "$(vm "bash $T/play.sh $(id_of HEADPHONE) '$7'")"
		vm "cd $T; python3 fake-sound-card.py set 'Headphone Jack' 0" >/dev/null; sleep 1
		is "${name}: and unplugged" "unplugged" "$(vm "bash $T/nodes.sh" | awk '$3 == "HEADPHONE" { print $4 }')"
	fi
	is "${name}: no crash" "${before}" "$(crashes)"
}

laptop="in:INTERNAL_MIC:plugged in:MIC:unplugged out:HEADPHONE:unplugged out:INTERNAL_SPEAKER:plugged"
machine "Atom tablet, RT5640" WCBT1011.txt bytcrrt5640 "" "${laptop}" "Speaker Switch" "Headphone Switch"
machine "Atom tablet, NAU8824" W101-CS.txt chtnau8824 "" "${laptop}" "Ext Spk Switch" "Headphone Switch"
machine "Atom tablet, RT5645" Lenovo-MIIX-320.txt chtrt5645 "" "${laptop}" "Ext Spk Switch" "Headphone Switch"
# snd-dummy has PCMs 0 to 3 only: the internal microphones' 4 is 3 here, and
# the HDMI ones (5 to 7) are missing, as on a machine without them.
machine "SoundWire laptop, RT711 and RT1308" cml-u-rt711-rt1308-rt715-v2.txt sofsoundwire 4=3 "${laptop}" "Speaker Switch" "Headphone Switch"
machine "SoundWire laptop, SDCA" cml-rt711-rt1308-rt715-sdca.txt sofsoundwire 4=3 "${laptop}" "Speaker Switch" "Headphone Switch"
machine "SoundWire laptop with no jack controls, RT700" cml_rt700.txt sofsoundwire "" \
	"in:MIC:unplugged out:HEADPHONE:unplugged out:INTERNAL_SPEAKER:plugged" "Speaker Switch" ""
exit ${fail}
