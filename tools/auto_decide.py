#!/usr/bin/env python3
"""Auto-resolve early stop: read tests/auto_decide_probe.gd output (one JSON line a case, in DIR/*.jsonl or a file)
and print the completion fit (what the rest of each battle did to the units at the stop) and full run against
early stop (winner flips, losses by side, rule (d) of the rout rules, wall time by size).
  python3 tools/auto_decide.py DIR_OR_FILE [--fit]
campaign_rules.md "Auto-resolve stops when the battle is decided (as built, 2026-11-12)"."""
import json, sys, glob, os


def load(path):
    files = sorted(glob.glob(os.path.join(path, "*.jsonl"))) if os.path.isdir(path) else [path]
    rows = []
    for fn in files:
        rows += [json.loads(l) for l in open(fn) if l.strip()]
    return rows


def fit(rows):
    acc = {}
    win = {"beaten": [0, 0], "decided": [0, 0]}
    for r in rows:
        st = r["stop"]
        if not st: continue
        w = st["w"]; l = 1 - w; hz = st["horse"]
        fight = 0
        for a, b in zip(st["units"], r["units_end"]):
            sd, state, wd, alive, k, ro, wdn, cav = a
            if sd < 0 or alive <= 0: continue
            if sd == l:
                cls = "routing" if state == 1 else ("leaving" if wd else "fighting")
                if state >= 2: continue
                key = (st["how"], cls, hz)
                x = acc.setdefault(key, [0, 0, 0, 0, 0])
                x[0] += alive; x[1] += b[4] - k; x[2] += b[5] - ro; x[3] += b[6] - wdn; x[4] += 1
                if cls == "fighting": fight += alive
        wk = sum(b[4] - a[4] for a, b in zip(st["units"], r["units_end"]) if a[0] == w)
        win[st["how"]][0] += wk; win[st["how"]][1] += fight
    for k in sorted(acc):
        x = acc[k]
        print("%-8s %-9s horse %d units %3d men %5d -> killed %3d%% routed off %3d%% withdrawn %3d%%" % (k[0], k[1], k[2], x[4], x[0], 100*x[1]//max(x[0],1), 100*x[2]//max(x[0],1), 100*x[3]//max(x[0],1)))
    for h, v in win.items():
        print("winner extra killed on %s stops: %d per %d loser fighting men = %d%%" % (h, v[0], v[1], 100 * v[0] // max(v[1], 1)))


def compare(rows):
    def lost(p): return p["k"] + p["r"] * 30 // 100
    def men(p): return p["k"] + p["r"] + p["w"] + p["rem"]
    flips = 0
    dl = [[], []]; ef = 0; tot = {"full": [0, 0], "early": [0, 0]}
    print("%-18s %5s %-8s %5s %5s | %-26s | %-26s | saved" % ("case", "men", "stop", "tick", "end", "winner side lost full->early", "loser side lost full->early"))
    by_size = {}
    for r in rows:
        st = r["stop"]
        tot_us = r["run_us"] + r["setup_us"]
        if not st:
            print("%-18s %5d %-8s ran to the end (%s) %5d" % (r["name"], r["men"] * (2 if r["scale"] == 50 else 1), "-", "draw" if r["draw"] else "?", r["ticks"]))
            early_us = tot_us
        else:
            early_us = st["us"] + r["setup_us"]
            if st["winner"] != r["winner"] or r["draw"]: flips += 1
            W = r["winner"]; L = 1 - W
            fw, fl = lost(r["camp"][W]), lost(r["camp"][L])
            ew, el = lost(st["camp"][W]), lost(st["camp"][L])
            mw, ml = men(r["camp"][W]), men(r["camp"][L])
            dl[0].append(100 * (ew - fw) / mw); dl[1].append(100 * (el - fl) / ml)
            tot["full"][0] += fw; tot["full"][1] += fl; tot["early"][0] += ew; tot["early"][1] += el
            # crules rule (d): loser lost < 10 % of its men and ticks <= 3000
            ef_full = fl * 100 < ml * 10 and r["ticks"] <= 3000
            ef_early = el * 100 < ml * 10 and st["ticks"] <= 3000
            if ef_full != ef_early: ef += 1
            print("%-18s %5d %-8s %5d %5d | %5d of %5d -> %5d (%+5.1f%%) | %5d of %5d -> %5d (%+5.1f%%) | %3.0f%% %s" % (r["name"], mw + ml, st["how"], st["tick"], r["ticks"], fw, mw, ew, dl[0][-1], fl, ml, el, dl[1][-1], 100 * (1 - early_us / tot_us), "EARLYFLAG %d->%d" % (ef_full, ef_early) if ef_full != ef_early else ""))
        m = sum(men(p) for p in r["camp"])
        band = "~600" if m < 900 else ("~1,500" if m < 2000 else ("~2,500" if m < 3000 else "3,000-5,200"))
        b = by_size.setdefault(band, [0, 0, 0, 0]); b[0] += tot_us; b[1] += early_us; b[2] += 1
        b[3] = max(b[3], tot_us)
    print("winner flips", flips, " rule (d) early-withdrawal flag changed in", ef, "cases")
    for i, nm in enumerate(("winners", "losers")):
        d = dl[i]
        print("%s lost, early - full, %% of their men: mean %+.1f, mean abs %.1f, worst %+.1f / %+.1f" % (nm, sum(d)/len(d), sum(abs(x) for x in d)/len(d), min(d), max(d)))
    print("totals lost (stopped cases): winners full %d early %d, losers full %d early %d" % (tot["full"][0], tot["early"][0], tot["full"][1], tot["early"][1]))
    for band in ("~600", "~1,500", "~2,500", "3,000-5,200"):
        if band in by_size:
            b = by_size[band]
            print("size %-12s n=%2d  sim wall full %5.1f s -> early %5.1f s (%.0f%% less)" % (band, b[2], b[0]/1e6/b[2], b[1]/1e6/b[2], 100*(1-b[1]/b[0])))


if __name__ == "__main__":
    rows = load(sys.argv[1])
    if "--fit" in sys.argv:
        fit(rows)
    else:
        compare(rows)
