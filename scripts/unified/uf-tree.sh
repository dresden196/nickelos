#!/bin/bash
# Runs on the build host, as root: puts scripts/unified/gentoo/tree's ebuilds
# (its README) into the Unified root's copy of Gentoo's repository. The files/
# an ebuild needs are the snapshot's; Manifest lines are added to its own.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
repo=${NICKEL_GENTOO_ROOT:-/srv/nickel/unified/root}/var/db/repos/gentoo
cd "$here/gentoo/tree"
for e in */*/*.ebuild; do
	d=${e%/*}
	[ -d "$repo/$d" ] || { echo "$d isn't in the snapshot" >&2; exit 1; }
	[ -f "$repo/$e" ] && cmp -s "$e" "$repo/$e" || cp "$e" "$repo/$e"
	while read -r line; do
		grep -qxF -- "$line" "$repo/$d/Manifest" || echo "$line" >> "$repo/$d/Manifest"
	done < <(grep '^DIST' "$d/Manifest")
	# The ebuild's own line: Portage takes no ebuild without one here.
	sed -i "/^EBUILD ${e##*/} /d" "$repo/$d/Manifest"
	echo "EBUILD ${e##*/} $(stat -c %s "$e") BLAKE2B $(b2sum < "$e" | cut -d' ' -f1) SHA512 $(sha512sum < "$e" | cut -d' ' -f1)" >> "$repo/$d/Manifest"
	echo "$e"
done
