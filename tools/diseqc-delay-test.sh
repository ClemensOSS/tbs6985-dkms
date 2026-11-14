#!/bin/bash
# Find the shortest LNB power-up delay (tas2101 lnb_powerup_ms) at which a
# DiSEqC 1.0 switch still follows the command on the first tune after open.
#
#   tools/diseqc-delay-test.sh [delay-ms ...]     (default: 0 25 50 75 100 150 200)
#   ADAPTER=6 TRIALS=5 tools/diseqc-delay-test.sh 0 50 100
#
# Runs as your user; asks sudo only to write the module parameter, and
# restores the original value at the end. Close the viewer first.
#
# Every port B tune is preceded by a port A reference tune, so the switch
# has to actually move. All transponders are chosen so that no other
# satellite has one within 10 MHz on the same polarisation: a lock means
# the switch went to the right port.
set -u
ADAPTER=${ADAPTER:-6}
TRIALS=${TRIALS:-3}
INSPECTOR=${INSPECTOR:-$HOME/Code/OpenTVViewer/build/opentv-inspector}
FE=/dev/dvb/adapter$ADAPTER/frontend0
PARAM=/sys/module/tas2101/parameters/lnb_powerup_ms
DELAYS=("$@")
[ ${#DELAYS[@]} -gt 0 ] || DELAYS=(0 25 50 75 100 150 200)

# frequency-kHz symbol-rate pol fec system modulation port
REF=(10964000 22000000 H 2 1 2 A)                      # 19.2E
TESTS=("11023000 23000000 H 3 1 2 B"                    # 28.2E low band, 18 V
       "11306000 27500000 V 2 1 2 B"                    # 28.2E low band, 13 V
       "12129000 29900000 V 3 1 2 B")                   # 23.5E high band, 13 V
NAMES=("28.2E 11023 H low" "28.2E 11306 V low" "23.5E 12129 V high")

[ -e "$PARAM" ] || {
	echo "$PARAM missing: load tbs6985-dkms >= 0.1.2" >&2; exit 1; }
[ -x "$INSPECTOR" ] || { echo "inspector not found: $INSPECTOR" >&2; exit 1; }

tune() { "$INSPECTOR" --cli --tune-satellite "$FE" "$@" >/dev/null 2>&1; }

if ! tune "${REF[@]}"; then
	echo "port A reference does not lock on $FE (viewer still running?)" >&2
	exit 1
fi

orig=$(cat "$PARAM")
trap 'echo "$orig" | sudo tee "$PARAM" >/dev/null' EXIT

printf '%-8s' delay; printf ' | %-18s' "${NAMES[@]}"; echo
for d in "${DELAYS[@]}"; do
	echo "$d" | sudo tee "$PARAM" >/dev/null || exit 1
	printf '%-8s' "${d}ms"
	for t in "${TESTS[@]}"; do
		ok=0 n=0 reffail=0
		for _ in $(seq "$TRIALS"); do
			if ! tune "${REF[@]}"; then reffail=$((reffail + 1)); continue; fi
			n=$((n + 1))
			# shellcheck disable=SC2086
			tune $t && ok=$((ok + 1))
		done
		cell="$ok/$n"
		[ $reffail -gt 0 ] && cell="$cell (A failed $reffail)"
		printf ' | %-18s' "$cell"
	done
	echo
done
