#!/bin/bash
# The release verify chain (docs/STATUS.md "how to run things"): the script check, the headless
# test suite (the named tests, then the whole run_tests.sh suite), the lockstep test, the campaign_sim pins of both packs (format 11, the only format since 2026-11-26)
# and the windowed input test,
# summarised one line per piece. Run from a clean checkout of the commit to verify:
#   tools/verify_all.sh <tag>            (outputs in $VERIFY_OUT, default /tmp/sc_verify)
# The last line is "VERIFY_DONE"; a release chain must require it AND no FAIL in the summary.
O=${VERIFY_OUT:-/tmp/sc_verify}; mkdir -p "$O"
P=${1:-vx}
tools/check_scripts.sh 2>&1 | tail -1 > $O/${P}_scr.txt
(godot --headless --script res://tests/determinism_test.gd > $O/${P}_det.txt 2>&1; godot --headless --script res://tests/custom_battle_test.gd > $O/${P}_cb.txt 2>&1; godot --headless --script res://tests/campaign_test.gd > $O/${P}_ct.txt 2>&1; godot --headless --script res://tests/pack_test.gd > $O/${P}_pk.txt 2>&1; godot --headless --script res://tests/battle_screen_test.gd > $O/${P}_bs.txt 2>&1) &
(godot --headless --script res://tests/lockstep_test.gd > $O/${P}_ls.txt 2>&1; godot --headless --script res://tests/tutorial_test.gd > $O/${P}_tut.txt 2>&1) &
(godot --headless --script res://tests/campaign_sim.gd -- --seeds=6 --turns=60 --format=11 > $O/${P}_sim11.txt 2>&1; godot --headless --script res://tests/campaign_sim.gd -- --seeds=6 --turns=60 --pack=west --format=11 > $O/${P}_simw11.txt 2>&1) &
wait
# the whole headless suite (tools/run_tests.sh: about 10 minutes at -j 4 on a quiet machine), its last line RESULT: PASS|FAIL (n of m).
# After the chains above, not beside them: it runs the named tests again, and two copies of one test at once could meet in user://.
SC_TEST_OUT=$O/${P}_suite_logs tools/run_tests.sh -j 4 > $O/${P}_suite.txt 2>&1
# the input test needs a window (DISPLAY); it drops a drag / long-press check now and then: rerun on a FAIL
DISPLAY=${DISPLAY:-:0} timeout 900 godot --path . --resolution 1280x720 -s tests/input_test.gd > $O/${P}_inp.txt 2>&1
echo "== scr: $(cat $O/${P}_scr.txt)"
for f in det cb ct pk bs ls tut; do echo "== $f: $(grep -E '^RESULT|^FAIL' $O/${P}_$f.txt | tail -2 | tr '\n' ' ')"; done
echo "== sim11: $(grep -o 'hash [0-9a-f]\{8\}' $O/${P}_sim11.txt | awk '{printf "%s ", $2}')"
echo "== simw11: $(grep -o 'hash [0-9a-f]\{8\}' $O/${P}_simw11.txt | awk '{printf "%s ", $2}')"
echo "== suite: $(grep -a '^RESULT' $O/${P}_suite.txt | tail -1)"
echo "== inp: $(grep -E '^RESULT|^FAIL' $O/${P}_inp.txt | tail -2 | tr '\n' ' ')"
echo VERIFY_DONE
