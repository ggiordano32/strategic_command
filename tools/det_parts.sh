#!/usr/bin/env bash
# The determinism test in parallel parts (2026-11-30). Asks tests/determinism_test.gd for its parts
# (--list-parts: a partition of the full run, longest first), runs them as parallel headless Godot
# processes and prints one line a part, every FAIL line, the PASS total and a last line
#   RESULT: PASS (<n> parts, <m> PASS lines)   or   RESULT: FAIL (...)
# Exit 0 only when every part exited 0, printed its own "RESULT: PASS" and no FAIL line exists.
#
#   tools/det_parts.sh [-j N]            N parts at a time (default 8)
# Environment:
#   SC_DET_OUT      directory for <key>.txt (default $HOME/.cache/sc_det_out/<pid>; never /tmp)
#   SC_DET_TIMEOUT  seconds a part may run (default 2400); SC_DET_TIMEOUT=1 shows a crash is reported
#   SC_DET_KEYS     comma list of keys instead of --list-parts (timing a part, rerunning a failed one)
#   GODOT           the godot binary (default godot)
set -u
cd "$(dirname "$0")/.."
jobs=8
while getopts "j:" o; do
	case $o in
	j) jobs=$OPTARG ;;
	*) echo "usage: tools/det_parts.sh [-j N]" >&2; exit 2 ;;
	esac
done
godot=${GODOT:-godot}
out=${SC_DET_OUT:-$HOME/.cache/sc_det_out/$$}
tmo=${SC_DET_TIMEOUT:-2400}
mkdir -p "$out"
T=res://tests/determinism_test.gd

if [ -n "${SC_DET_KEYS:-}" ]; then
	keys=$(echo "$SC_DET_KEYS" | tr ',' '\n')
else
	keys=$(timeout 300 "$godot" --headless --path . --script $T -- --list-parts 2>/dev/null | grep -E '^[A-Za-z0-9_:@~.]+$')
fi
if [ -z "$keys" ]; then
	echo "RESULT: FAIL (no parts listed by --list-parts)"
	exit 1
fi

run_part() { # key
	local key=$1 f s e
	f=$out/$(echo "$key" | tr ':@~' '___').txt
	s=$(date +%s)
	timeout "$tmo" "$godot" --headless --path . --script $T -- "--only=$key" >"$f" 2>&1
	echo "$?" >"$f.rc"
	e=$(date +%s)
	echo $((e - s)) >"$f.sec"
}

start=$(date +%s)
running=0
for key in $keys; do
	run_part "$key" &
	running=$((running + 1))
	if [ "$running" -ge "$jobs" ]; then
		wait -n
		running=$((running - 1))
	fi
done
wait
wall=$(($(date +%s) - start))

for key in $keys; do
	f=$out/$(echo "$key" | tr ':@~' '___').txt
	rc=$(cat "$f.rc" 2>/dev/null || echo "?")
	sec=$(cat "$f.sec" 2>/dev/null || echo "?")
	p=$(grep -c '^PASS' "$f")
	fl=$(grep -c '^FAIL' "$f")
	why=""
	if ! grep -q '^RESULT: PASS' "$f"; then
		if ! grep -q '^RESULT:' "$f"; then why=" NO RESULT LINE (crash or timeout)"; else why=" RESULT: FAIL"; fi
	fi
	[ "$rc" != "0" ] && why="$why rc=$rc"
	[ "$fl" != "0" ] && why="$why FAIL lines"
	printf '%s rc=%s PASS=%s FAIL=%s %ss%s\n' "$key" "$rc" "$p" "$fl" "$sec" "$why"
done | sort -t' ' -k5 -rn >"$out/summary.txt"
cat "$out/summary.txt"
bad=$(grep -c -E 'NO RESULT|RESULT: FAIL|rc=[^0 ]|rc=0 .*FAIL lines|FAIL lines' "$out/summary.txt")
total=$(sed -n 's/.* PASS=\([0-9]*\) .*/\1/p' "$out/summary.txt" | awk '{t += $1} END {print t + 0}')
nparts=$(wc -l <"$out/summary.txt")
for key in $keys; do
	f=$out/$(echo "$key" | tr ':@~' '___').txt
	grep -H '^FAIL' "$f" 2>/dev/null
done
echo "wall clock ${wall}s, -j $jobs, output in $out"
echo "PASS lines: $total"
if [ "$bad" -eq 0 ]; then
	echo "RESULT: PASS ($nparts parts, $total PASS lines)"
	exit 0
fi
echo "RESULT: FAIL ($bad of $nparts parts failed: $(grep -E 'NO RESULT|RESULT: FAIL|rc=[^0 ]|FAIL lines' "$out/summary.txt" | cut -d' ' -f1 | paste -sd' '))"
exit 1
