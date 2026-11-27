#!/bin/bash
# The release verify chain (docs/STATUS.md "how to run things"): three things start together and the script waits for all:
# (a) the script check and THEN the whole headless suite (tools/run_tests.sh -j 4), (b) determinism_test, (c) the campaign_sim pins
# of both packs (format 11, the only format since 2026-11-26), one after the other. When they are done the windowed input test runs
# alone. Summarised one line per piece. Run from a clean checkout of the commit to verify:
#   tools/verify_all.sh <tag>            (outputs in $VERIFY_OUT, default /tmp/sc_verify)
# determinism_test (about 30 minutes) is the longest, so the suite waits for the script check at no cost in time: it has load-sensitive
# tests (hud_fit_test failed once with the script check's six Godot processes beside it), and this keeps the peak load down.
# The suite runs custom_battle_test, campaign_test, pack_test, battle_screen_test, lockstep_test and tutorial_test itself, so they
# are not run on their own: the lines "== cb ct pk bs ls tut" are made from the suite's per-test lines ("== cb: RESULT: PASS (suite:
# <its line>)" when the line begins with PASS, else "== cb: FAIL (suite: <its line, or no line>)": a known failure (XFAIL), a SKIP
# or a missing line fails the gate too). determinism_test and campaign_sim write nothing under user://, so they run beside the suite.
# The last line is "VERIFY_DONE"; a release chain must require it AND no FAIL in the summary.

# suite_line <summary key> <test name> <suite file>: the "== key:" line made from the suite's own line for that test
suite_line() {
	local l
	l=$(grep -a -E "^[A-Z]+ +$2 " "$3" | head -1 | tr -s ' ')
	case "$l" in
	PASS*) echo "== $1: RESULT: PASS (suite: $l)" ;;
	"") echo "== $1: FAIL (suite: no line)" ;;
	*) echo "== $1: FAIL (suite: $l)" ;;
	esac
}
# the six lines of one suite file
suite_lines() {
	local kv
	for kv in cb:custom_battle_test ct:campaign_test pk:pack_test bs:battle_screen_test ls:lockstep_test tut:tutorial_test; do
		suite_line "${kv%%:*}" "${kv#*:}" "$1"
	done
}
# tools/verify_all.sh --lines <suite file>: only those six lines (for trying the mapping on a crafted file)
if [ "${1:-}" = "--lines" ]; then suite_lines "$2"; exit 0; fi

O=${VERIFY_OUT:-/tmp/sc_verify}; mkdir -p "$O"
P=${1:-vx}
(tools/check_scripts.sh 2>&1 | tail -1 > $O/${P}_scr.txt; SC_TEST_OUT=$O/${P}_suite_logs tools/run_tests.sh -j 4 > $O/${P}_suite.txt 2>&1) &
(godot --headless --script res://tests/determinism_test.gd > $O/${P}_det.txt 2>&1) &
(godot --headless --script res://tests/campaign_sim.gd -- --seeds=6 --turns=60 --format=11 > $O/${P}_sim11.txt 2>&1; godot --headless --script res://tests/campaign_sim.gd -- --seeds=6 --turns=60 --pack=west --format=11 > $O/${P}_simw11.txt 2>&1) &
wait
# the input test needs a window (DISPLAY); it drops a drag / long-press check now and then: rerun on a FAIL
DISPLAY=${DISPLAY:-:0} timeout 900 godot --path . --resolution 1280x720 -s tests/input_test.gd > $O/${P}_inp.txt 2>&1
echo "== scr: $(cat $O/${P}_scr.txt)"
echo "== det: $(grep -E '^RESULT|^FAIL' $O/${P}_det.txt | tail -2 | tr '\n' ' ')"
suite_lines $O/${P}_suite.txt
echo "== sim11: $(grep -o 'hash [0-9a-f]\{8\}' $O/${P}_sim11.txt | awk '{printf "%s ", $2}')"
echo "== simw11: $(grep -o 'hash [0-9a-f]\{8\}' $O/${P}_simw11.txt | awk '{printf "%s ", $2}')"
echo "== suite: $(grep -a '^RESULT' $O/${P}_suite.txt | tail -1)"
echo "== inp: $(grep -E '^RESULT|^FAIL' $O/${P}_inp.txt | tail -2 | tr '\n' ' ')"
echo VERIFY_DONE
