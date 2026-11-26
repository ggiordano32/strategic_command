#!/usr/bin/env python3
"""Regenerate every faction crest from the chosen Klein candidates with each faction's identifying colours, and audit them.
  python3 tools/menu_art/crest_regen.py regen [CAND_DIR] [--only west/dutch]   # crest_flatten.py for every faction
  python3 tools/menu_art/crest_regen.py audit [DIR_A [DIR_B]]                  # colours present per faction (shares of the crest)
Needs only PIL + numpy + scipy and the candidate PNGs (default ~/Applications/ComfyUI/output/crests/<pack>_<key>_<n>_00001_.png);
no model or service. CHOSEN is the candidate picked by eye in the first pass (found again by silhouette: every committed
crest matches one candidate's outline exactly). ACCENTS are the colours that make a crest read as its nation, one to three:
the map colour where the crest is built on it (Rome's shields, England's red, Itza's jade), the flag's own colours where the
map colour is not in the picture (Dutch orange / white / blue, the map colour being teal; Miskito's green turtle, the map colour being purple;
candidate 3 of Miskito has the drawn mark's lagoon blue ring and would take a second accent 1e5f8c, not picked: the first pass chose 1). White is the bone of the palette; gold and ink are always there."""
import os
import subprocess
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CAND = os.path.expanduser("~/Applications/ComfyUI/output/crests")
OUT = os.path.join(ROOT, "assets", "ui", "crests")
BASE = {"gold": "b08a40", "ink": "1a1410", "bone": "e8dcb0"}

# key -> (candidate number, [(name, hex)] accents). Accents come after gold / ink / bone in the palette.
FACTIONS = {
    "west/new_spain": (2, [("red", "b3262b")]),
    "west/tierra_firme": (2, [("orange", "e0702a")]),
    "west/england": (1, [("red", "c8402f")]),
    "west/france": (2, [("blue", "3f7fd8")]),
    "west/dutch": (1, [("orange", "e8731a"), ("blue", "21468b")]),
    "west/brethren": (1, [("grey", "4a4a52")]),
    "west/itza": (1, [("jade", "2f9e5a")]),
    "west/miskito": (1, [("turtle green", "5e9a3c")]),
    "rome/rome": (1, [("red", "c8402f")]),
    "rome/carthage": (4, [("purple", "7a4fc4")]),
    "rome/macedon": (2, [("yellow", "e0b02a")]),
    "rome/epirus": (3, [("orange", "e07a2a")]),
    "rome/greeks": (4, [("blue", "3f7fd8")]),
    "rome/syracuse": (1, [("teal", "2fa8a0")]),
    "rome/iberians": (2, [("brown", "8a5a2b")]),
    "rome/gauls": (4, [("green", "3c9a3c")]),
}
# What each crest must show to read as its faction (name -> hex of the palette entry that carries it), for the audit.
EXPECT = {
    "west/new_spain": ["gold", "red"], "west/tierra_firme": ["orange"], "west/england": ["red"], "west/france": ["blue"],
    "west/dutch": ["orange", "blue"], "west/brethren": [], "west/itza": ["jade"], "west/miskito": ["turtle green"],
    "rome/rome": ["red"], "rome/carthage": ["purple"], "rome/macedon": ["yellow"], "rome/epirus": ["orange"],
    "rome/greeks": ["blue"], "rome/syracuse": ["teal"], "rome/iberians": ["brown"], "rome/gauls": ["green"],
}
MIN_SHARE = 0.02   # a colour counts as present at 2 % of the crest's opaque pixels


def regen(cand: str, only: str) -> None:
    for k, (n, acc) in FACTIONS.items():
        if only and k != only:
            continue
        pack, key = k.split("/")
        src = os.path.join(cand, "%s_%s_%d_00001_.png" % (pack, key, n))
        d = os.path.join(OUT, pack)
        subprocess.run([sys.executable, os.path.join(HERE, "crest_flatten.py"), src, ",".join(h for _, h in acc),
                        os.path.join(d, key + ".png"), os.path.join(d, key + "_64.png")], check=True)
        print("made", k)


def shares(path: str, pal: dict) -> dict:
    """Share of the opaque pixels nearest to each palette entry (the images are flat, so exact up to resampling)."""
    a = np.asarray(Image.open(path).convert("RGBA")).astype(int)
    m = a[..., 3] > 200
    px = a[m][:, :3]
    names = list(pal)
    p = np.array([[int(pal[n][i:i + 2], 16) for i in (0, 2, 4)] for n in names], float)
    d = ((px[:, None, :] - p[None]) ** 2).sum(2)
    idx = d.argmin(1)
    return {n: float((idx == i).sum()) / max(len(px), 1) for i, n in enumerate(names)}


def audit(dirs: list) -> None:
    for k, (_, acc) in FACTIONS.items():
        pack, key = k.split("/")
        pal = dict(BASE)
        pal.update(dict(acc))
        row = []
        for d in dirs:
            s = shares(os.path.join(d, pack, key + ".png"), pal)
            row.append(" ".join("%s %d%%" % (n, round(v * 100)) for n, v in s.items() if v >= MIN_SHARE))
            miss = [e for e in EXPECT[k] if s.get(e, 0) < MIN_SHARE]
            row[-1] += "  MISSING: " + ",".join(miss) if miss else ""
        print("%-18s %s" % (k, "  ||  ".join(row)))


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else ""
    if only:
        args = [a for a in args if a != only]
    if not args or args[0] not in ("regen", "audit"):
        sys.exit(__doc__)
    if args[0] == "regen":
        regen(args[1] if len(args) > 1 else CAND, only)
    else:
        audit(args[1:] or [OUT])
