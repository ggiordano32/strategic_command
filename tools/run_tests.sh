#!/bin/bash
# The Godot test suite in one command: every tests/*_test.gd, three at a time, each under a timeout, one line a test and a
# last line "RESULT: PASS|FAIL (n of m)". (determinism_test is not in it: 30-50 minutes, run by the release verify chain.)
#
#   tools/run_tests.sh                run the list headless (a window-only test prints "SKIP: needs a window" and counts as skipped)
#   tools/run_tests.sh --window       also run the window-only tests in a window (under xvfb-run when there is no DISPLAY)
#   tools/run_tests.sh --only=a,b     only these tests (names without _test.gd or with it)
#   tools/run_tests.sh -j N           N at a time (default 3: each Godot is heavy, and a shared machine has other users)
#
# A line is PASS, SKIP, FAIL, TIMEOUT, XFAIL (a failure listed in tests/known_failures.txt with its reason: a real fault in the
# game or an unfinished test rewrite, written down; it does not fail the run) or XPASS (a listed failure that passes now: remove it
# from the file). "n of m" counts the tests run: n passed (XPASS included) of m that are not XFAIL or SKIP.
# Logs: $SC_TEST_OUT (default ~/.cache/sc_test_runs). Godot: $GODOT (default godot). Per-test timeout: $SC_TEST_TIMEOUT s
# (default 900; lockstep_test 1800).
# Exit code 0 on PASS, 1 on FAIL.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
GODOT=${GODOT:-godot}
OUT=${SC_TEST_OUT:-$HOME/.cache/sc_test_runs}
TMO=${SC_TEST_TIMEOUT:-900}

# Window-only tests: name|arguments after "--" (the flags the test's header names). Run headless they print SKIP.
WINDOW_ONLY="
anim_pilot_test|--soldiers=gpu --quality=high
banner_test|--pack=west
campaign_input_test|
figures3d_test|--soldiers=gpu --quality=high
ghost_fringe_test|--soldiers=gpu --quality=high
ground2_test|
input_test|
plants3d_test|--quality=high
range_label_test|
sea_tap_test|
siege3d_test|
street_form_card_test|
table_motion_test|
town3d_test|--quality=high
town_paint_test|--pack=both
town_tap_test|
touch_view_test|
"

# Headless tests whose checks hold at one graphics quality only: name|arguments after "--". (A machine's saved setting may be
# Graphics Low, where the impact layer draws puffs and rings only; the test checks High's clods, fans and scars.)
HEAD_ARGS="
impact_fx_test|--quality=high
"

# Checks that are not named *_test.gd and run headless by default, one line each: name:label|arguments after "--" (the script
# is the name before the colon; the log is $OUT/name_label.head.log). --only=grid_scale_probe selects both.
PROBES="
grid_scale_probe:rome|--pack=rome --compare
grid_scale_probe:west|--pack=west --compare
"

timeout_of() {
	case "$1" in
	lockstep_test) echo $((TMO > 1800 ? TMO : 1800)) ;;
	*) echo "$TMO" ;;
	esac
}

# --one NAME MODE: run one test, write its log, print its line.
if [ "${1:-}" = "--one" ]; then
	name=$2
	mode=$3
	mkdir -p "$OUT"
	log="$OUT/${name//:/_}.$mode.log"
	script=${name%%:*}
	extra=$(echo "$WINDOW_ONLY" | grep "^$name|" | cut -d'|' -f2)
	args=()
	[ -n "$extra" ] && [ "$mode" = window ] && args=(-- $extra)
	hextra=$(echo "$HEAD_ARGS" | grep "^$name|" | cut -d'|' -f2)
	[ -n "$hextra" ] && [ "$mode" = head ] && args=(-- $hextra)
	pextra=$(echo "$PROBES" | grep "^$name|" | cut -d'|' -f2)
	[ -n "$pextra" ] && [ "$mode" = head ] && args=(-- $pextra)
	t0=$(date +%s)
	cd "$ROOT" || exit 2
	if [ "$mode" = head ]; then
		timeout "$(timeout_of "$name")" "$GODOT" --headless --path . -s "tests/$script.gd" "${args[@]}" >"$log" 2>&1
	elif [ -n "${DISPLAY:-}" ]; then
		timeout "$(timeout_of "$name")" "$GODOT" --path . --resolution 1280x720 -s "tests/$script.gd" "${args[@]}" >"$log" 2>&1
	else
		timeout "$(timeout_of "$name")" xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path . --resolution 1280x720 -s "tests/$script.gd" "${args[@]}" >"$log" 2>&1
	fi
	rc=$?
	secs=$(($(date +%s) - t0))
	nerr=$(grep -ac "^SCRIPT ERROR" "$log")
	known=$(grep "^$name|" "$ROOT/tests/known_failures.txt" 2>/dev/null | head -1 | cut -d'|' -f2)
	if [ $rc -eq 0 ] && grep -aq "^SKIP: needs a window" "$log" && ! grep -aq "^FAIL" "$log"; then
		st=SKIP
		note="needs a window"
	elif [ $rc -eq 0 ] && ! grep -aq "^FAIL" "$log"; then
		st=PASS
		note=""
		[ "$nerr" -gt 0 ] && note="($nerr script errors in the log)"
		[ -n "$known" ] && [ "$mode" = window ] && st=XPASS && note="passes now: remove it from tests/known_failures.txt"
		[ -n "$known" ] && [ "$mode" = head ] && st=XPASS && note="passes now: remove it from tests/known_failures.txt"
	else
		if [ $rc -eq 124 ]; then st=TIMEOUT; else st=FAIL; fi
		note=$(grep -a "^FAIL" "$log" | head -1 | cut -c1-150)
		[ -z "$note" ] && note=$(grep -a "^SCRIPT ERROR" "$log" | head -1 | cut -c1-150)
		[ -n "$known" ] && st=XFAIL && note="$known"
	fi
	printf '%-7s %-28s %-6s %4ss  %s\n' "$st" "$name" "$mode" "$secs" "$note"
	exit 0
fi

WINDOW=0
ONLY=""
JOBS=3
while [ $# -gt 0 ]; do
	case "$1" in
	--window) WINDOW=1 ;;
	--only=*) ONLY=${1#--only=} ;;
	-j) shift; JOBS=$1 ;;
	*) echo "usage: $0 [--window] [--only=a,b] [-j N]"; exit 2 ;;
	esac
	shift
done

cd "$ROOT" || exit 2
mkdir -p "$OUT"
names=$(ls tests/*_test.gd | xargs -n1 basename | sed 's/\.gd$//' | grep -v '^determinism_test$')
names=$(printf '%s\n%s\n' "$names" "$(echo "$PROBES" | cut -d'|' -f1 | sed '/^$/d')")
if [ -n "$ONLY" ]; then
	sel=""
	unknown=0
	for o in $(echo "$ONLY" | tr ',' ' '); do
		o=${o%_test}
		if echo "$names" | grep -qx "${o}_test"; then
			sel="$sel ${o}_test"
		elif echo "$names" | grep -q "^$o:"; then
			sel="$sel $(echo "$names" | grep "^$o:" | tr '\n' ' ')"
		else
			echo "unknown test: $o"
			unknown=1
		fi
	done
	[ $unknown -eq 1 ] && exit 2
	names=$(for n in $names; do for s in $sel; do [ "$n" = "$s" ] && echo "$n"; done; done)
fi
# Longest first, so the slow ones do not start last.
jobs=$(for n in $names; do echo "$n head"; done)
if [ $WINDOW -eq 1 ]; then
	win=$(for n in $names; do echo "$WINDOW_ONLY" | grep -q "^$n|" && echo "$n window"; done)
	jobs=$(printf '%s\n%s\n' "$(echo "$win")" "$jobs" | sed '/^$/d')
fi
# each line goes to the inherited standard error as it comes (not through tee /dev/stderr: that reopens the path, and with
# the output in a file the reopened copy has its own write position and the summary lines overwrote the file's start)
res=$(echo "$jobs" | xargs -r -P "$JOBS" -L 1 "$ROOT/tools/run_tests.sh" --one | while IFS= read -r l; do printf '%s\n' "$l"; printf '%s\n' "$l" >&2; done)
pass=$(echo "$res" | grep -c '^\(PASS\|XPASS\) ')
fail=$(echo "$res" | grep -c '^\(FAIL\|TIMEOUT\) ')
xf=$(echo "$res" | grep -c '^XFAIL ')
sk=$(echo "$res" | grep -c '^SKIP ')
total=$((pass + fail))
echo "($xf known failures, $sk skipped; logs in $OUT)"
if [ "$fail" -eq 0 ] && [ "$total" -gt 0 ]; then
	echo "RESULT: PASS ($pass of $total)"
	exit 0
fi
echo "RESULT: FAIL ($pass of $total)"
exit 1
