#!/usr/bin/env python3
"""release_gate.py <summary file> [--pins tools/balance/pins.json]: the strict gate of tools/release_chain.sh.

Reads the summary tools/verify_all.sh prints and passes (exit 0) only when
  - every step det cb ct pk bs ls tut suite inp shows "RESULT: PASS" and no FAIL on its "== step:" line;
  - the script check line "== scr:" is "All scripts clean (warnings as errors).";
  - the last line is VERIFY_DONE;
  - each "== sim12:", "== simw12:" line holds as many 8-hex hashes as the pin set
    (rome12, west12 of pins.json) and every one equals its pin. (The formats below 12 were removed on 2026-11-30: the
    10 px cells.)
A missing, empty or failed line is named; so is every hash that is not a pin. Exit 1 on any problem."""
import json, os, re, sys

STEPS = ["det", "cb", "ct", "pk", "bs", "ls", "tut", "suite", "inp"]
SIMS = [("sim12", "rome12"), ("simw12", "west12")]
SCR_OK = "All scripts clean (warnings as errors)."


def check(text, pins):
    """-> list of problem strings (empty = pass)."""
    lines = {}
    for ln in text.splitlines():
        m = re.match(r"^== (\w+):(.*)$", ln)
        if m:
            lines[m.group(1)] = m.group(2).strip()
    bad = []
    if "scr" not in lines:
        bad.append("scr: line missing")
    elif lines["scr"] != SCR_OK:
        bad.append("scr: not clean (%r)" % lines["scr"][:80])
    for s in STEPS:
        if s not in lines:
            bad.append("%s: line missing" % s)
        elif lines[s] == "":
            bad.append("%s: empty (the test wrote no RESULT line: crashed?)" % s)
        elif "FAIL" in lines[s]:
            bad.append("%s: FAIL (%s)" % (s, lines[s]))
        elif not re.search(r"RESULT: PASS\b", lines[s]):
            bad.append("%s: no RESULT: PASS (%r)" % (s, lines[s][:80]))
    for key, pk in SIMS:
        want = pins.get(pk)
        if key not in lines:
            bad.append("%s: line missing" % key)
            continue
        got = lines[key].split()
        if not got:
            bad.append("%s: empty (no campaign hashes printed)" % key)
            continue
        if not all(re.fullmatch(r"[0-9a-f]{8}", g) for g in got):
            bad.append("%s: not hashes (%r)" % (key, lines[key][:80]))
            continue
        if not want:
            bad.append("%s: no pin set %r in pins.json" % (key, pk))
            continue
        if len(got) != len(want):
            bad.append("%s: %d hashes, pins hold %d" % (key, len(got), len(want)))
        missing = [g for g in got if g not in want]
        if missing:
            bad.append("%s: not in pins.json %s: %s" % (key, pk, " ".join(missing)))
    nonblank = [l for l in text.splitlines() if l.strip()]
    if not nonblank or nonblank[-1].strip() != "VERIFY_DONE":
        bad.append("VERIFY_DONE: not the last line (the verify did not finish)")
    return bad


def main(argv):
    here = os.path.dirname(os.path.abspath(__file__))
    pins_path = os.path.join(here, "balance", "pins.json")
    args = list(argv)
    if "--pins" in args:
        i = args.index("--pins")
        pins_path = args[i + 1]
        del args[i:i + 2]
    if len(args) != 1:
        print(__doc__.split("\n")[0])
        return 2
    try:
        text = open(args[0]).read()
    except OSError as e:
        print("GATE FAILED: cannot read summary: %s" % e)
        return 1
    pins = json.load(open(pins_path))
    bad = check(text, pins)
    if bad:
        print("GATE FAILED:")
        for b in bad:
            print("  " + b)
        return 1
    print("GATE OK: scr + %s passed, %d pin sets equal pins.json" % (" ".join(STEPS), len(SIMS)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
