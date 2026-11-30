#!/bin/bash
# Tests of tools/release_gate.py: a real passing summary, then crafted copies (one line missing, empty, FAIL, one hash changed...).
# usage: tools/test_release_gate.sh [real summary file]   (default: newest ~/.cache/sc_chain/*_summary.txt that passes)
cd "$(dirname "$0")/.." || exit 2
G="python3 tools/release_gate.py"
T=$(mktemp -d "${TMPDIR:-/tmp}/gate.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
S=${1:-$(ls -t "$HOME"/.cache/sc_chain/*_summary.txt 2>/dev/null | head -1)}
fail=0
t() { # name, expected exit, file
  $G "$3" > "$T/out" 2>&1; rc=$?
  if [ "$rc" = "$2" ]; then r=ok; else r=WRONG; fail=1; fi
  printf '%-34s expect %s got %s  %s  %s\n' "$1" "$2" "$rc" "$r" "$(sed -n 2p "$T/out" | cut -c1-60)"
}
# the det line as tools/verify_all.sh makes it from the output of tools/det_parts.sh (its RESULT line and FAIL lines), on a summary
# made here from tools/balance/pins.json (no real summary needed): a PASS runner output passes, a FAIL one and one without a
# RESULT line (runner killed) do not
python3 - "$T" <<'PY'
import json, sys
T = sys.argv[1]
p = json.load(open("tools/balance/pins.json"))
base = ["== scr: All scripts clean (warnings as errors)."]
for k in "cb ct pk bs ls tut".split():
    base.append("== %s: RESULT: PASS (suite: PASS x)" % k)
base += ["== sim12: " + " ".join(p["rome12"]) + " ", "== simw12: " + " ".join(p["west12"]) + " ",
         "== suite: RESULT: PASS (1 of 1)", "== inp: RESULT: PASS "]
for name, det in (("pass", "RESULT: PASS (87 parts, 242 PASS lines)"),
                  ("fail", "FAIL golden: x RESULT: FAIL (1 of 87 parts failed: golden)"),
                  ("noresult", "")):
    open("%s/d_%s.txt" % (T, name), "w").write("\n".join(base[:1] + ["== det: " + det] + base[1:]) + "\nVERIFY_DONE\n")
PY
t "det runner PASS output" 0 "$T/d_pass.txt"
t "det runner FAIL output" 1 "$T/d_fail.txt"
t "det runner no RESULT line" 1 "$T/d_noresult.txt"
[ -f "$S" ] || { echo "no real summary to test the rest with"; [ $fail = 0 ] && exit 2; exit 1; }
t "real summary" 0 "$S"
for step in scr det cb ct pk bs ls tut inp sim12 simw12; do
  grep -v "^== $step:" "$S" > "$T/m.txt"; t "line missing: $step" 1 "$T/m.txt"
  sed "s/^== $step:.*/== $step: /" "$S" > "$T/e.txt"; t "line empty: $step" 1 "$T/e.txt"
done
sed 's/^== det: RESULT: PASS/== det: FAIL x RESULT: PASS/' "$S" > "$T/f.txt"; t "FAIL on det" 1 "$T/f.txt"
sed 's/^== bs: RESULT: PASS/== bs: RESULT: FAIL/' "$S" > "$T/f2.txt"; t "RESULT: FAIL on bs" 1 "$T/f2.txt"
python3 - "$S" "$T/h.txt" <<'PY'
import sys, re
t = open(sys.argv[1]).read()
def flip(m):
    h = m.group(2)
    return m.group(1) + ("0" if h[0] != "0" else "1") + h[1:]
t2 = re.sub(r"(^== simw12: )([0-9a-f]{8})", flip, t, count=1, flags=re.M)
open(sys.argv[2], "w").write(t2)
PY
t "one hash changed (simw12)" 1 "$T/h.txt"
grep -v '^VERIFY_DONE' "$S" > "$T/nd.txt"; t "no VERIFY_DONE" 1 "$T/nd.txt"
sed 's/^== scr:.*/== scr: foo.gd:3 warning/' "$S" > "$T/sc.txt"; t "script check dirty" 1 "$T/sc.txt"
: > "$T/empty.txt"; t "empty file" 1 "$T/empty.txt"
[ $fail = 0 ] && echo "ALL GATE TESTS OK" || echo "GATE TESTS FAILED"
exit $fail
