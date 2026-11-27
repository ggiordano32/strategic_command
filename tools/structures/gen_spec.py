#!/usr/bin/env python3
"""Generates the structure layers of spec.json (style D miniatures for the
overworld). Run:  python3 tools/structures/gen_spec.py

Reads materials, bands, light, palettes and the small `defs` of the existing
spec.json, adds the new defs and writes the structure entries. Every entry is
one sprite layer named <group>__<layer>; the layers of a group share the
group's `frame` (ground rectangle [x0 y0 x1 y1] in metres + height) so they
overlay exactly when drawn at the same anchor (ground origin 0,0,0).

Groups (West, ground R = 29 m): town_s / town_m / town_l (colonial), native,
maya, haven; add-ons for all of them: port (harbour), yard (slipway), walls1
(palisade), walls2 (stone wall with towers), walls3 (star fort), the walls
in a back and a front half (back is drawn before the base, front after).
Rome: rtown_s / rtown_m / rtown_l and rwalls1 / 2 / 3 (square). Ships:
ship_<kind>__h<0..7> (heading k * 45 deg, 0 = east, anticlockwise on the map).
"""
import json
import math
import os
import random

HERE = os.path.dirname(os.path.abspath(__file__))
SPEC_PATH = os.path.join(HERE, "spec.json")
OLD = json.load(open(SPEC_PATH))
MAT = OLD["materials"]
DEFS = OLD["defs"]
R = 29.0          # base tile radius (m)
WR = 25.5         # wall ring radius
ZEX = 1.7         # height exaggeration of everything not on the ground

MAT.update({
    "ochre": [0.9, 0.7, 0.36], "pastel_blue": [0.62, 0.76, 0.84], "pastel_green": [0.68, 0.82, 0.62],
    "glass": [0.98, 0.9, 0.55], "brick": [0.72, 0.38, 0.28], "cobble": [0.72, 0.68, 0.6],
    "palisade": [0.62, 0.45, 0.26], "sail_dark": [0.84, 0.8, 0.68], "hull_dk": [0.3, 0.2, 0.13],
    "hull_lt": [0.62, 0.42, 0.24], "ferry_deck": [0.86, 0.74, 0.52], "ship_gold": [0.95, 0.78, 0.22], "canoe": [0.52, 0.33, 0.18],
})


def part(s, p=None, m="whitewash", **k):
    d = {"s": s, "m": m}
    if p is not None:
        d["p"] = [round(v, 3) for v in p]
    d.update(k)
    return d


def box(p, sz, m="whitewash", **k):
    return part("box", p, m, sz=list(sz), **k)


def cyl(p, rad, h, m, n=8, rad2=None, **k):
    d = part("cyl", p, m, rad=rad, h=h, n=n, **k)
    if rad2 is not None:
        d["rad2"] = rad2
    return d


def cone(p, rad, h, m, n=8, **k):
    return part("cone", p, m, rad=rad, h=h, n=n, **k)


def roof(p, sz, m="primary", ridge=1.0, **k):
    return part("roof", p, m, sz=list(sz), ridge=ridge, **k)


def sph(p, sz, m, n=6, **k):
    return part("sph", p, m, sz=list(sz), n=n, **k)


def use(name, p, r=0, sc=None, map=None, **k):
    d = {"use": name, "p": [round(v, 3) for v in p], "r": r}
    if sc is not None:
        d["sc"] = sc
    if map:
        d["map"] = map
    d.update(k)
    return d


def circle(n, r, jit=0.0, seed=1, a0=0, a1=360):
    return {"circle": [n, r, jit, seed, a0, a1]}


def pol(r, deg):
    a = math.radians(deg)
    return (r * math.cos(a), r * math.sin(a))


# ---------------------------------------------------------------- defs

DEFS.update({
    "house": [
        box([0, 0, 0], [5, 4, 3.8], "whitewash"),
        roof([0, 0, 3.8], [6.4, 5.4, 4.6], "primary"),
        box([0, -2.02, 0], [1.1, 0.1, 1.8], "dark_wood", ol=0),
        box([-1.5, -2.02, 1.2], [0.9, 0.1, 0.9], "dark_wood", ol=0),
        box([1.4, -2.02, 1.2], [0.9, 0.1, 0.9], "dark_wood", ol=0),
    ],
    "house_tall": [
        box([0, 0, 0], [4.6, 4, 7], "whitewash"),
        roof([0, 0, 7], [5.8, 5, 4.6], "primary"),
        box([0, -2.02, 0], [1.1, 0.1, 1.8], "dark_wood", ol=0),
        box([0, -2.02, 4.4], [1.0, 0.1, 1.2], "secondary", ol=0),
        box([-1.4, -2.02, 2.2], [0.8, 0.1, 0.9], "dark_wood", ol=0),
    ],
    "mansion": [
        box([0, 0, 0], [9, 6, 5], "coquina"),
        box([0, 0, 5], [9.6, 6.6, 0.5], "secondary"),
        roof([0, 0, 5.5], [10.4, 7.4, 4.2], "primary", ridge=0.55),
        box([0, -3.02, 0], [1.6, 0.1, 2.4], "dark_wood", ol=0),
        box([-3, -3.02, 1.6], [1.0, 0.1, 1.2], "dark_wood", ol=0),
        box([3, -3.02, 1.6], [1.0, 0.1, 1.2], "dark_wood", ol=0),
        box([0, -3.3, 0], [3.2, 1.0, 0.5], "stone_lt", ol=0),
    ],
    "chapel": [
        box([0, 0, 0], [6, 9, 5], "whitewash"),
        roof([0, 0, 5], [10, 7, 3.6], "primary", r=90),
        box([0, -6.5, 0], [4, 4, 11], "whitewash"),
        cone([0, -6.5, 11], 3.3, 4.8, "primary", n=4),
        box([0, -6.5, 15.6], [0.5, 0.5, 2.6], "gold"),
        box([0, -6.5, 17.0], [1.8, 0.5, 0.5], "gold"),
        box([0, -8.52, 0], [1.4, 0.1, 2.6], "dark_wood", ol=0),
    ],
    "church": [
        box([0, 0, 0], [11, 17, 8], "whitewash"),
        roof([0, 0, 8], [19, 12.4, 4.6], "primary", r=90),
        box([0, -11, 0], [7, 7, 21], "whitewash"),
        box([0, -11, 21], [8, 8, 1.2], "secondary"),
        box([0, -14.52, 14], [1.2, 0.1, 2.6], "dark_wood", ol=0),
        box([0, -14.52, 0], [2.4, 0.1, 3.6], "dark_wood", ol=0),
        cone([0, -11, 22.2], 5.8, 9.5, "primary", n=4),
        box([0, -11, 31.5], [0.7, 0.7, 4], "gold"),
        box([0, -11, 33.3], [2.6, 0.7, 0.7], "gold"),
    ],
    "cathedral": [
        box([0, 0, 0], [14, 22, 11], "whitewash"),
        roof([0, 0, 11], [24, 16, 6], "primary", r=90),
        box([-5.2, -14, 0], [6, 7, 25], "whitewash"),
        box([5.2, -14, 0], [6, 7, 25], "whitewash"),
        box([-5.2, -14, 25], [7, 8, 1.2], "secondary"),
        box([5.2, -14, 25], [7, 8, 1.2], "secondary"),
        cone([-5.2, -14, 26.2], 5.2, 8.5, "primary", n=4),
        cone([5.2, -14, 26.2], 5.2, 8.5, "primary", n=4),
        box([-5.2, -14, 34.5], [0.6, 0.6, 3.4], "gold"),
        box([-5.2, -14, 36.2], [2.2, 0.6, 0.6], "gold"),
        box([5.2, -14, 34.5], [0.6, 0.6, 3.4], "gold"),
        box([5.2, -14, 36.2], [2.2, 0.6, 0.6], "gold"),
        box([0, -14.3, 0], [4.6, 0.7, 14], "whitewash"),
        box([0, -17.52, 0], [3, 0.1, 5.4], "dark_wood", ol=0),
        cyl([0, 1, 11], 4.6, 5.0, "whitewash", n=8),
        sph([0, 1, 16], [4.9, 4.9, 3.8], "primary", n=8),
        box([0, 1, 19.4], [0.5, 0.5, 3], "gold"),
    ],
    "fountain": [
        cyl([0, 0, 0], 3.0, 0.9, "stone_lt", n=8),
        cyl([0, 0, 0.9], 2.5, 0.2, "water_dk", n=8, ol=0),
        cyl([0, 0, 0.9], 0.6, 2.6, "stone_lt", n=6),
        sph([0, 0, 3.6], [1.4, 1.4, 0.8], "stone_lt", n=6),
    ],
    "well": [
        cyl([0, 0, 0], 1.3, 1.2, "stone", n=8),
        box([-1.1, 0, 1.2], [0.3, 0.3, 2.2], "dark_wood"),
        box([1.1, 0, 1.2], [0.3, 0.3, 2.2], "dark_wood"),
        roof([0, 0, 3.2], [3.2, 3.0, 1.4], "primary", ridge=1.0),
    ],
    "tree": [
        cyl([0, 0, 0], 0.45, 3.4, "wood", n=6, rad2=0.35),
        sph([0, 0, 4.4], [3.1, 3.1, 3.1], "grass_dk", n=7),
        sph([0.6, 0.4, 6.0], [2.0, 2.0, 1.8], "leaf", n=6, ol=0),
    ],
    "totem": [
        cyl([0, 0, 0], 0.9, 14, "wood", n=6),
        box([0, -0.5, 4], [2.6, 0.5, 2.0], "primary"),
        sph([0, -0.6, 8], [1.5, 0.9, 1.5], "jade", n=6),
        box([0, -0.5, 10.5], [3.4, 0.5, 1.0], "secondary"),
        cone([0, 0, 14], 1.0, 2.6, "accent", n=6),
    ],
    "stela": [box([0, 0, 0], [1.8, 0.8, 6.0], "stone_lt"), box([0, -0.42, 3.2], [1.0, 0.1, 1.6], "jade", ol=0)],
    "tent": [roof([0, 0, 0], [5.0, 4.2, 3.6], "sail", ridge=1.0), box([0, -2.12, 0], [1.2, 0.1, 1.9], "dark_wood", ol=0)],
    "pennant": [
        cyl([0, 0, 0], 0.28, 12, "dark_wood", n=6),
        box([-2.6, 0, 8.4], [5.2, 0.16, 3.2], "primary"),
        box([-2.6, 0, 9.3], [5.22, 0.18, 1.0], "secondary", ol=0),
    ],
    "crate": [box([0, 0, 0], [1.8, 1.8, 1.6], "plank"), box([0, 0, 1.6], [1.9, 1.9, 0.2], "dark_wood", ol=0)],
    "post": [cyl([0, 0, -1.5], 0.45, 4.5, "dark_wood", n=6)],
    "rock_big": [sph([0, 0, 0], [3.6, 3.0, 2.4], "rock", n=7), sph([1.6, 1.0, 0.6], [1.8, 1.6, 1.4], "rock_dk", n=6)],
    "roman_house": [
        box([0, 0, 0], [5.2, 4.4, 3.4], "marble"),
        roof([0, 0, 3.4], [6.4, 5.6, 3.0], "primary", ridge=0.7),
        box([0, -2.22, 0], [1.1, 0.1, 1.9], "dark_wood", ol=0),
    ],
    "hovel": [
        box([0, 0, 0], [4.4, 3.6, 2.4], "mud"),
        roof([0, 0, 2.4], [5.6, 4.8, 3.2], "thatch", ridge=0.85),
        box([0, -1.82, 0], [0.9, 0.1, 1.5], "dark_wood", ol=0),
    ],
    "shrine": [
        box([0, 0, 0], [6, 6, 0.9], "marble"),
        cyl([-2.1, -2.1, 0.9], 0.5, 5.2, "marble", n=8, ol=0), cyl([2.1, -2.1, 0.9], 0.5, 5.2, "marble", n=8, ol=0),
        cyl([-2.1, 2.1, 0.9], 0.5, 5.2, "marble", n=8, ol=0), cyl([2.1, 2.1, 0.9], 0.5, 5.2, "marble", n=8, ol=0),
        roof([0, 0, 6.1], [7.0, 7.0, 3.2], "primary", ridge=0.0),
    ],
    "temple_front": [
        box([0, 0, 0], [20, 12, 1.2], "marble"),
    ] + [cyl([-8.1 + 3.24 * i, -4.2, 1.2], 0.72, 9.6, "marble", n=8, ol=0) for i in range(6)] + [
        box([0, -0.4, 10.8], [19, 11, 1.1], "marble"),
        roof([0, -0.4, 11.9], [19.6, 12, 5.6], "marble", ridge=1.0),
        box([0, -4.75, 12.4], [8, 0.3, 3.0], "primary", ol=0),
        box([0, 0.6, 1.2], [14, 7.2, 9.6], "stone_lt", ol=0),
    ],
    "basilica": [
        box([0, 0, 0], [16, 8, 7], "marble"),
        roof([0, 0, 7], [17, 9.4, 4.6], "primary", ridge=1.0),
        box([0, -4.02, 0], [3, 0.1, 4.2], "dark_wood", ol=0),
    ],
    "tower_rome": [
        cyl([0, 0, 0], 3.2, 11, "stone_lt", n=10, rad2=2.9),
        cyl([0, 0, 10.4], 3.8, 1.3, "stone_lt", n=10),
        cone([0, 0, 11.7], 4.2, 5.0, "primary", n=10),
    ],
})
OLD["defs"] = DEFS

# ---------------------------------------------------------------- helpers

def scatter(n, rmin, rmax, seed, avoid, sep=7.0, tries=4000, ymax=None, ymin=None):
    rng = random.Random(seed)
    out = []
    t = 0
    while len(out) < n and t < tries:
        t += 1
        r = rmin + (rmax - rmin) * math.sqrt(rng.random())
        a = rng.random() * 2 * math.pi
        x, y = r * math.cos(a), r * math.sin(a)
        if ymax is not None and y > ymax:
            continue
        if ymin is not None and y < ymin:
            continue
        if abs(y) < 3.4:       # the main street
            continue
        if abs(x) < 3.4 and y > 0:
            continue
        if any((x - ax) ** 2 + (y - ay) ** 2 < ar * ar for ax, ay, ar in avoid):
            continue
        if any((x - qx) ** 2 + (y - qy) ** 2 < sep * sep for qx, qy, _ in out):
            continue
        out.append((x, y, rng.uniform(-9, 9)))
    return out


def streets(r_in=20.0):
    return [
        part("poly", None, "dirt", pts=circle(16, 19.5, 0.07, 6), z0=0, z1=0.18, ol=0),
        box([0, 0, 0], [58, 5.2, 0.34], "dirt", ol=0),
        box([0, 14, 0], [5.2, 28, 0.34], "dirt", ol=0),
    ]


def tile(top="grass", n=20, seed=5, rr=R, jit=0.035):
    return part("poly", None, top, pts=circle(n, rr, jit, seed), z0=-0.3, z1=0.0, ground=1)


def tile_rect(half=R * 0.93, top="grass"):
    return part("poly", None, top, pts={"rect": [-half, -half, half, half]}, z0=-0.3, z1=0.0, ground=1)


WALL_COLS = ["whitewash", "coquina", "ochre", "pastel_blue", "whitewash", "pastel_green", "whitewash", "coquina"]


def houses(positions, tall_every=4, seed=1, mansion_at=None):
    out = []
    rng = random.Random(seed)
    for i, (x, y, r) in enumerate(positions):
        name = "house_tall" if (i % tall_every == tall_every - 1) else "house"
        out.append(use(name, [x, y, 0], r, map={"whitewash": WALL_COLS[(i * 3 + rng.randint(0, 7)) % len(WALL_COLS)]}))
    return out


def trees(positions, palm_every=3):
    out = []
    for i, (x, y, _) in enumerate(positions):
        out.append(use("palm" if i % palm_every == 0 else "tree", [x, y, 0], i * 47 % 360))
    return out


def rim_trees(n, seed, rr=R - 3.2, skip=None):
    rng = random.Random(seed)
    out = []
    for i in range(n):
        a = 360.0 * i / n + rng.uniform(-8, 8)
        if skip and skip(a):
            continue
        x, y = pol(rr * rng.uniform(0.94, 1.0), a)
        out.append((x, y, 0))
    return out


# ---------------------------------------------------------------- bases (West)

S = {}   # struct name -> entry


def add(name, parts, frame, zex=ZEX, nm=None):
    S[name] = {"name": nm or name, "zex": zex, "frame": frame, "parts": parts}


FRAME_W = [-36, -66, 62, 36, 40]       # West ground groups: tile + harbour + yard
FRAME_R = [-36, -36, 36, 36, 34]


def colonial(size):
    p = [tile("grass", 22, 5)] + streets()
    if size == "s":
        church = [use("chapel", [-1, 14.5, 0], 0, sc=1.0)]
        n_h, rmax = 7, 21
        avoid = [(-1, 14.5, 8.5), (0, 0, 5.5)]
        extra = [use("well", [7.5, 0.0, 0.35], 0)]
    elif size == "m":
        church = [use("church", [-2, 14.5, 0], 0, sc=0.92)]
        n_h, rmax = 13, 22
        avoid = [(-2, 15, 11.5), (0, 0, 6)]
        extra = [use("fountain", [0, 0, 0.3], 0, sc=0.8)]
    else:
        church = [use("cathedral", [-2, 16, 0], 0, sc=0.9), use("mansion", [14.5, 11, 0], -8, sc=0.86)]
        n_h, rmax = 18, 23
        avoid = [(-2, 15, 13), (14.5, 11, 8), (0, 0, 6)]
        extra = [use("fountain", [0, 0, 0.3], 0, sc=1.0)]
    pos = scatter(n_h, 8.5, rmax, 11 + len(size), avoid, sep=6.4 if size != "l" else 6.0)
    p += church + extra + houses(pos, 4, 7)
    tp = rim_trees(7 if size == "s" else 5, 3 + len(size), skip=lambda a: 40 < a < 140 and size != "s" or 280 < a < 340)
    p += trees(tp)
    return p


for sz in "sml":
    add("town_%s__base" % sz, colonial(sz), FRAME_W, nm="Colonial town " + sz.upper())


def native():
    p = [tile("grass", 20, 2), part("poly", None, "dirt", pts=circle(14, 21, 0.07, 9), z0=0, z1=0.2, ol=0)]
    huts = [(-11, -8, 10), (-14, 4, 70), (-3.5, 12, 30), (10, 10, 50), (9, -10.5, 20), (-17, -13, 40), (16.5, -1, 0), (-5, 19, 60)]
    for i, (x, y, r) in enumerate(huts):
        p.append(use("hut", [x, y, 0], r, sc=1.15))
    p += [use("hut", [-1.2, -4.0, 0], 0, sc=1.9, map={"thatch": "primary"}),
          use("palapa", [3, -15, 0], -5, sc=1.2), use("palapa", [-20, -2, 0], 80, sc=1.2), use("palapa", [14, 15, 0], 30, sc=1.2),
          cyl([6.4, 3.4, 0], 1.9, 0.5, "rock", n=8), cyl([6.4, 3.4, 0.3], 1.1, 0.6, "black", n=6, ol=0),
          use("smoke", [6.4, 3.4, 0.4], 0, sc=1.6),
          use("totem", [-9.5, -17, 0], 0, sc=1.0),
          use("pennant", [19, -11, 0], 0, sc=0.9)]
    p += trees(rim_trees(8, 9), 2)
    p += [use("crate", [-6, -13, 0], 20, sc=0.8), use("crate", [-4.5, -14.5, 0], 0, sc=0.6)]
    return p


add("native__base", native(), FRAME_W, nm="Native village")


def maya():
    p = [tile("grass", 22, 12, rr=R, jit=0.04)]
    p.append(part("poly", None, "stone_lt", pts={"rect": [-22, -22, 22, 22]}, z0=0, z1=0.5, ol=0))
    levels = [(27, 4.4, "stone_lt"), (22.6, 4.4, "stone"), (18, 4.4, "stone_lt"), (13.6, 4.4, "stone"), (9.4, 4.4, "stone_lt")]
    z = 0.5
    for w, h, m in levels:
        p.append(box([0, 0, z], [w, w, h], m))
        z += h
    p.append(box([0, 0, z], [6.4, 6.4, 5.2], "stone_lt"))
    p.append(box([0, -3.22, z + 0.2], [2.0, 0.1, 3.2], "black", ol=0))
    p.append(box([0, 0, z + 5.2], [7.4, 7.4, 0.9], "secondary"))
    p.append(box([0, 0, z + 6.1], [3.2, 1.2, 7.6], "stone_lt"))
    p.append(box([0, 0, z + 13.7], [4.2, 1.4, 1.0], "primary"))
    # the stair, in the primary colour
    p.append(part("wedge", [0, -10.05, 0.5], "primary", sz=[12.5, 5.0, 22.0], r=-90))
    for sx in (-4.6, 4.6):
        p.append(cyl([sx, -5, z + 5.2], 0.3, 9.5, "dark_wood", n=6))
        p.append(box([sx, -5, z + 11], [0.2, 2.8, 3.2], "jade"))
    p += [use("maya_house", [-24, -9, 0], 80, sc=1.1), use("maya_house", [-21, 8, 0], 15, sc=1.1),
          use("maya_house", [23, 6, 0], -20, sc=1.1), use("maya_house", [20, -12, 0], 75, sc=1.1),
          use("maya_house", [0, 24, 0], 0, sc=1.1),
          use("stela", [-14, -22, 0], 0), use("stela", [14, -22, 0], 0), use("stela", [-22, 17, 0], 90)]
    p += trees(rim_trees(9, 4, skip=lambda a: 250 < a < 290), 2)
    return p


add("maya__base", maya(), FRAME_W, nm="Maya temple town")


def haven():
    p = [tile("sand", 20, 13, jit=0.05),
         part("poly", None, "grass_dk", pts=circle(14, 17.5, 0.12, 14), z0=0, z1=0.18, ol=0)]
    sh = [(-8, 12, 15), (6, 13, -10), (-17, 2, 70), (16, 2, -50), (10, -9, 5), (-10, -11, -20), (0, -16, 10), (-21, 12, 30)]
    for i, (x, y, r) in enumerate(sh):
        p.append(use("shack", [x, y, 0], r, sc=1.15, map={"primary": "primary" if i % 2 == 0 else "dark_wood"}))
    p += [use("tent", [4, 3, 0], 10, sc=1.2),
          use("skull_rock", [-19, 19, 0], 0, sc=1.45),
          use("pole_flag_black", [11, 7, 0], 0, sc=1.2),
          use("hullframe", [-6, -2, 0], 12, sc=1.3),
          use("cannon", [17, -9, 0], 120, sc=1.2), use("cannon", [-22, -5, 0], 200, sc=1.2),
          use("barrel", [2, -10, 0], 0, sc=1.4), use("barrel", [3.6, -10.8, 0], 0, sc=1.4), use("barrel", [1, -11.6, 0], 0, sc=1.4),
          use("rock_big", [22, 10, 0], 0, sc=1.2),
          cyl([-1, 6, 0], 1.5, 0.4, "rock", n=8), use("smoke", [-1, 6, 0.3], 0, sc=1.3)]
    p += trees(rim_trees(7, 6, skip=lambda a: 60 < a < 130), 2)
    return p


add("haven__base", haven(), FRAME_W, nm="Pirate haven")


# ---------------------------------------------------------------- add-ons (West)

def pier():
    p = []
    # planks from the tile rim out to sea, along a diagonal to the south-east
    pts = []
    base_a = -52
    for k in range(4):
        r = 21.0 + 7.0 * k
        pts.append(pol(r, base_a))
    # deck as one rotated box
    ang = base_a
    mid = pol(33.0, ang)
    p.append(box([mid[0], mid[1], 0.2], [30, 8.0, 0.8], "plank", r=ang, ol=1))
    for k in range(6):
        c = pol(22.0 + 5.4 * k, ang)
        for sd in (-1, 1):
            px = c[0] + sd * 3.6 * math.cos(math.radians(ang + 90))
            py = c[1] + sd * 3.6 * math.sin(math.radians(ang + 90))
            p.append(use("post", [px, py, 0], 0))
    end = pol(46.5, ang)
    p.append(use("crane", [end[0] - 1.0, end[1] + 1.0, 1.0], ang + 20, sc=1.2))
    p.append(use("crate", [pol(38.5, ang)[0] + 2.4, pol(38.5, ang)[1] + 1.5, 1.0], 20, sc=1.1))
    p.append(use("crate", [pol(36.5, ang)[0] - 2.2, pol(36.5, ang)[1] - 1.0, 1.0], -15, sc=0.9))
    p.append(use("barrel", [pol(41.5, ang)[0] - 1.6, pol(41.5, ang)[1] + 2.4, 1.0], 0, sc=1.4))
    p.append(use("barrel", [pol(40.5, ang)[0] - 2.8, pol(40.5, ang)[1] + 1.2, 1.0], 0, sc=1.4))
    # a warehouse on the tile rim and a rowboat
    wp = pol(30.5, -8)
    p.append(use("warehouse", [wp[0], wp[1], 0], 90 + 8, sc=0.95))
    p.append(use("lighthouse_l", [27.5, 14.5, 0], 0, sc=1.0))
    p.append(use("rowboat", [pol(31.5, -80)[0], pol(31.5, -80)[1], -0.4], 20, sc=1.0))
    return p


DEFS["lighthouse_l"] = [
    cyl([0, 0, 0], 5.2, 2.2, "rock", n=8),
    cyl([0, 0, 2.2], 3.7, 6.0, "whitewash", n=8, rad2=3.3),
    cyl([0, 0, 8.2], 3.3, 5.5, "primary", n=8, rad2=2.95),
    cyl([0, 0, 13.7], 2.95, 5.5, "whitewash", n=8, rad2=2.6),
    cyl([0, 0, 19.2], 2.6, 4.5, "primary", n=8, rad2=2.3),
    cyl([0, 0, 23.7], 3.6, 0.9, "stone", n=8),
    cyl([0, 0, 24.6], 1.9, 3.0, "glass", n=8, ol=0),
    cone([0, 0, 27.6], 3.0, 3.4, "primary", n=8),
    cyl([0, 0, 31.0], 0.2, 2.2, "dark_wood", n=6),
    box([0.9, 0, 32.2], [1.8, 0.1, 1.0], "secondary", ol=0),
]
DEFS["rowboat"] = [
    part("poly", None, "plank", pts=[[-3.2, -1.2], [1.2, -1.6], [3.6, 0], [1.2, 1.6], [-3.2, 1.2]], z0=-0.2, z1=0.9, sc0=0.6, sc1=1.0),
    box([0, 0, 0.9], [2.2, 0.3, 0.2], "dark_wood", ol=0),
]
DEFS["warehouse"] = [
    box([0, 0, 0], [12, 7.4, 5.2], "plank"),
    roof([0, 0, 5.2], [13.2, 8.6, 4.8], "primary"),
    box([0, -3.77, 0], [3.0, 0.12, 3.2], "dark_wood", ol=0),
    box([4.2, -3.77, 1.8], [1.2, 0.12, 1.2], "dark_wood", ol=0),
    box([-4.2, -3.77, 1.8], [1.2, 0.12, 1.2], "dark_wood", ol=0),
]
DEFS["crane"] = [
    box([0, 0, 0], [2.6, 2.6, 0.6], "stone"),
    box([0, 0, 0.6], [1.4, 1.4, 11.5], "wood"),
    box([3.6, 0, 11.0], [9.0, 0.8, 0.8], "dark_wood"),
    box([-2.2, 0, 10.6], [2.6, 1.6, 1.6], "iron"),
    box([0, 0, 12.2], [1.2, 1.2, 1.2], "secondary"),
    cyl([6.9, 0, 5.6], 0.08, 5.4, "rope", n=4, ol=0),
    box([6.9, 0, 5.0], [1.0, 1.0, 0.8], "iron"),
]


def yard():
    p = []
    ang = -128
    c0 = pol(21, ang)
    # slipway: a wedge running down to the sea (high end at the tile)
    mid = pol(33.5, ang)
    p.append(part("wedge", [mid[0], mid[1], 0.1], "plank", sz=[26, 9.4, 2.4], r=ang + 180))
    # the hull on the stocks: a few ribs
    hp = pol(32.0, ang)
    p.append(use("hullframe", [hp[0], hp[1], 1.8], ang + 180 + 0, sc=1.0))
    # shed and crane and logs
    sp = pol(21.8, -168)
    p.append(use("warehouse", [sp[0], sp[1], 0], 180 + 16, sc=0.8, map={"primary": "secondary"}))
    cp = pol(37.5, -100)
    p.append(use("crane", [cp[0], cp[1], 0], 0, sc=1.0))
    for k, (rr, aa) in enumerate([(30, -158), (31.4, -153), (29.5, -150)]):
        q = pol(rr, aa)
        p.append(use("log", [q[0], q[1], 0], 70 + 8 * k, sc=1.3))
    p.append(use("pennant", [pol(21, -178)[0], pol(21, -178)[1], 0], 0, sc=0.7))
    return p


add("port__harbour", pier(), FRAME_W, nm="Harbour")
add("yard__slipway", yard(), FRAME_W, nm="Shipyard slipway")


# walls: back (y >= 0) and front (y < 0) halves

def palisade(half, r=WR):
    p = []
    n = 44
    for k in range(n):
        a = 360.0 * (k + 0.5) / n
        s = math.sin(math.radians(a))
        if (half == "back") != (s >= 0):
            continue
        x, y = pol(r, a)
        p.append(cyl([x, y, 0], 0.95, 5.2, "palisade", n=6, rad2=0.85))
        p.append(cone([x, y, 5.2], 0.95, 1.8, "palisade", n=6))
    a0, a1 = (0, 180) if half == "back" else (180, 360)
    p.append(part("wall", None, "dark_wood", pts=circle(22, r, 0.0, 1, a0, a1), closed=False, t=0.9, t2=0.9, h=3.4, z0=0.8))
    # a gate post pair in the south front
    if half == "front":
        for sx in (-3.2, 3.2):
            p.append(cyl([sx, -r, 0], 1.1, 8.0, "dark_wood", n=6))
        p.append(box([0, -r, 6.6], [8.4, 1.2, 1.1], "secondary"))
    return p


def stone_wall(half, r=WR):
    p = []
    a0, a1 = (0, 180) if half == "back" else (180, 360)
    p.append(part("wall", None, "stone_lt", pts=circle(20, r, 0.0, 1, a0, a1), closed=False, t=3.2, t2=2.4, h=4.4))
    p.append(part("wall", None, "stone", pts=circle(20, r, 0.0, 1, a0, a1), closed=False, t=3.4, t2=3.4, h=0.7, z0=4.4, ol=0))
    for k in range(8):
        a = 45.0 * k
        s = math.sin(math.radians(a))
        if abs(s) < 1e-6:
            if half == "back":
                continue   # the east / west towers belong to the front half
        elif (half == "back") != (s > 0):
            continue
        x, y = pol(r, a)
        p.append(cyl([x, y, 0], 2.9, 7.4, "stone_lt", n=8, rad2=2.6))
        p.append(cyl([x, y, 7.0], 3.4, 1.0, "stone", n=8))
        p.append(cone([x, y, 8.0], 3.5, 3.6, "primary", n=8))
    if half == "front":
        # the gate: an arch between two squat towers
        p.append(box([0, -r, 0], [9.0, 4.4, 7.6], "stone_lt"))
        p.append(box([0, -r - 2.22, 0], [3.6, 0.1, 5.0], "black", ol=0))
        p.append(box([0, -r, 7.6], [10, 5.2, 0.9], "stone"))
        p.append(box([0, -r, 8.5], [3.2, 0.7, 4.4], "primary"))
    return p


def star_pts(n=8, ro=27.4, ri=21.6):
    pts = []
    for i in range(n * 2):
        a = 180.0 * i / n
        pts.append(pol(ro if i % 2 == 0 else ri, a))
    return pts


def star_fort(half):
    p = []
    pts = star_pts()
    n = len(pts)
    idx = list(range(0, n // 2 + 1)) if half == "back" else list(range(n // 2, n + 1))
    path = [list(pts[i % n]) for i in idx]
    p.append(part("wall", None, "sand", pts=path, closed=False, t=9.5, t2=7.8, h=0.7, ol=0))
    p.append(part("wall", None, "coquina", pts=path, closed=False, t=3.4, t2=2.2, h=4.0, z0=0.2))
    p.append(part("wall", None, "stone_lt", pts=path, closed=False, t=2.8, t2=2.8, h=0.6, z0=4.2, ol=0))
    for i in range(0, n, 2):
        a = 180.0 * i / (n // 2)
        s = math.sin(math.radians(a))
        if abs(s) < 1e-6:
            if half == "back":
                continue
        elif (half == "back") != (s > 0):
            continue
        x, y = pol(ro_ := 25.6, a)
        p.append(use("cannon", [x, y, 4.9], a, sc=0.95))
        pass
    if half == "front":
        p.append(use("pennant", [pol(21.5, 270)[0], pol(21.5, 270)[1], 0], 0, sc=1.2))
    return p


for half in ("back", "front"):
    add("walls1__%s" % half, palisade(half), FRAME_W, zex=ZEX, nm="Palisade " + half)
    add("walls2__%s" % half, stone_wall(half), FRAME_W, zex=ZEX, nm="Stone wall " + half)
    add("walls3__%s" % half, star_fort(half), FRAME_W, zex=ZEX, nm="Star fort " + half)


# ---------------------------------------------------------------- Rome

def rome_base(size):
    p = [tile_rect(R * 0.93, "grass")]
    p.append(part("poly", None, "cobble", pts={"rect": [-22, -22, 22, 22]}, z0=0, z1=0.22, ol=0))
    p.append(box([0, 0, 0], [50, 4.8, 0.3], "dirt", ol=0))
    p.append(box([0, 0, 0], [4.8, 50, 0.3], "dirt", ol=0))
    avoid = [(0, 0, 8)]
    if size == "s":
        p.append(use("shrine", [0, 11, 0], 0, sc=0.9))
        pos = scatter(8, 8, 20, 21, avoid + [(0, 11, 6)], sep=6.2)
        p += [use("hovel", [x, y, 0], r) for (x, y, r) in pos]
        p += trees(rim_trees(5, 3, rr=R * 0.8), 9)
    elif size == "m":
        p.append(use("temple_front", [0, 12, 0], 0, sc=0.75))
        pos = scatter(14, 8, 21, 22, avoid + [(0, 12, 11)], sep=6.2)
        p += [use("roman_house", [x, y, 0], r) for (x, y, r) in pos]
        p.append(use("fountain", [0, 0, 0.3], 0, sc=0.7))
        p += trees(rim_trees(4, 4, rr=R * 0.8), 9)
    else:
        p.append(use("temple_front", [0, 14, 0], 0, sc=0.9))
        p.append(use("basilica", [-14, -4, 0], 0, sc=0.85))
        p.append(use("tower_rome", [-19, 19, 0], 0, sc=0.7))
        p.append(use("tower_rome", [19, 19, 0], 0, sc=0.7))
        pos = scatter(15, 9, 22, 23, avoid + [(0, 14, 13), (-14, -4, 10), (-19, 19, 4), (19, 19, 4)], sep=6.0)
        p += [use("roman_house", [x, y, 0], r, sc=0.98) for (x, y, r) in pos]
        p.append(use("fountain", [3, -2, 0.3], 0, sc=0.8))
    return p


for sz in "sml":
    add("rtown_%s__base" % sz, rome_base(sz), FRAME_R, nm="Roman " + sz)


def rome_walls(level, half):
    h = 25.0
    p = []
    if half == "back":
        path = [[h, 0], [h, h], [-h, h], [-h, 0]]
    else:
        path = [[-h, 0], [-h, -h], [h, -h], [h, 0]]
    if level == 1:
        p.append(part("wall", None, "dark_wood", pts=path, closed=False, t=1.0, t2=1.0, h=4.6))
        for (x, y) in ([(h, h), (-h, h)] if half == "back" else [(-h, -h), (h, -h), (-h, 0), (h, 0)]):
            p.append(cyl([x, y, 0], 1.3, 8.0, "dark_wood", n=6))
        return p
    th, ht = (3.4, 7.0) if level == 2 else (4.0, 9.0)
    p.append(part("wall", None, "stone_lt", pts=path, closed=False, t=th, t2=th * 0.78, h=ht))
    p.append(part("wall", None, "stone", pts=path, closed=False, t=th + 0.3, t2=th + 0.3, h=0.7, z0=ht, ol=0))
    corners = [(h, h), (-h, h)] if half == "back" else [(-h, -h), (h, -h), (-h, 0), (h, 0)]
    for (x, y) in corners:
        if y == 0:
            continue
        p.append(cyl([x, y, 0], 3.5, ht + 3.5, "stone_lt", n=10, rad2=3.1))
        p.append(cyl([x, y, ht + 3.0], 4.1, 1.2, "stone", n=10))
        p.append(cone([x, y, ht + 4.2], 4.3, 5.0, "primary", n=10))
    if level == 3:
        mids = [(0, h)] if half == "back" else [(0, -h)]
        for (x, y) in mids:
            p.append(box([x, y, 0], [8, 6, ht + 3.0], "stone_lt"))
            p.append(box([x, y, ht + 3.0], [9, 7, 1.0], "stone"))
    if half == "front":
        p.append(box([0, -h, 0], [8, 5, ht + 3.0], "stone_lt"))
        p.append(box([0, -h - 2.52, 0], [3.4, 0.1, 5.2], "black", ol=0))
        p.append(box([0, -h, ht + 3.0], [9, 6, 1.0], "stone"))
        p.append(box([0, -h - 2.7, ht + 1.6], [3.0, 0.5, 2.6], "primary", ol=0))
    return [q for q in p if q]


for lv in (1, 2, 3):
    for half in ("back", "front"):
        add("rwalls%d__%s" % (lv, half), rome_walls(lv, half), FRAME_R, nm="Roman walls %d %s" % (lv, half))


# ---------------------------------------------------------------- ships

def sail(x, z, w, h, m="sail", lean=40.0, band=True):
    """A square sail as two panels in a shallow V (so it reads from every heading)."""
    out = []
    for sd in (-1, 1):
        y = sd * w * 0.22
        out.append(box([x, y, z], [0.24, w * 0.58, h], m, r=[0, 0, sd * lean]))
        if band:
            out.append(box([x, y, z + h * 0.5 - 0.5], [0.3, w * 0.58 + 0.02, 0.9], "primary", r=[0, 0, sd * lean], ol=0))
    return out


def hull_poly(L, Bm, stern=0.84, bow=0.66):
    # a keel-line plan, bow +x
    return [[-L * 0.5, -Bm * stern * 0.5], [-L * 0.28, -Bm * 0.5], [L * 0.12, -Bm * 0.5], [L * 0.5, 0], [L * 0.12, Bm * 0.5], [-L * 0.28, Bm * 0.5], [-L * 0.5, Bm * stern * 0.5]]


def ship_parts(kind):
    p = []
    if kind == "sloop":
        L, B, H = 17, 6.6, 3.4
        pts = hull_poly(L, B)
        p += [part("poly", None, "hull_lt", pts=pts, z0=-0.8, z1=H, sc0=0.5, sc1=1.0),
              part("wall", None, "secondary", pts=pts, closed=True, t=0.6, h=0.8, z0=H),
              box([-5.5, 0, H], [4.2, 4.4, 1.8], "hull_dk"),
              cyl([1.0, 0, H], 0.4, 17, "dark_wood", n=6)]
        p += sail(-2.8, 10.5, 7.0, 11.0, lean=40)       # mainsail (fore-aft drawn broad)
        p += sail(5.2, 8.0, 4.4, 8.0, lean=40, band=False)
        p += [cyl([8.0, 0, H - 0.2], 0.28, 8.0, "dark_wood", n=6, r=[0, 66, 0])]
        p += [box([-4.2, 0, 8.0], [3.2, 0.14, 2.0], "primary"), cyl([-4.2, 0, H + 1.8], 0.15, 6, "dark_wood", n=4, ol=0)]
        return p, 10.0, 22
    if kind == "brigantine":
        L, B, H = 22, 7.6, 3.8
        pts = hull_poly(L, B)
        p += [part("poly", None, "hull_lt", pts=pts, z0=-0.9, z1=H, sc0=0.5, sc1=1.0),
              part("wall", None, "secondary", pts=pts, closed=True, t=0.6, h=0.8, z0=H),
              box([-7.5, 0, H], [5.0, 5.2, 2.2], "hull_dk"),
              box([-7.5, 0, H + 2.2], [5.2, 5.4, 0.4], "secondary"),
              cyl([-1.8, 0, H], 0.42, 19, "dark_wood", n=6), cyl([5.0, 0, H], 0.36, 16, "dark_wood", n=6)]
        p += sail(-2.0, 11.0, 8.2, 8.0) + sail(-2.0, 18.6, 6.0, 5.4) + sail(5.4, 10.0, 7.2, 7.0)
        p += [cyl([10.0, 0, H - 0.3], 0.3, 9.0, "dark_wood", n=6, r=[0, 68, 0])]
        p += [box([-9.4, 0, 9.2], [3.2, 0.14, 2.0], "primary"), cyl([-9.4, 0, H + 2.6], 0.15, 7, "dark_wood", n=4, ol=0)]
        return p, 12.0, 26
    if kind == "frigate":
        L, B, H = 30, 9.6, 4.6
        pts = hull_poly(L, B)
        p += [part("poly", None, "hull_lt", pts=pts, z0=-1.1, z1=H, sc0=0.5, sc1=1.0),
              part("wall", None, "secondary", pts=pts, closed=True, t=0.7, h=0.9, z0=H),
              box([-9.5, 0, H], [6.6, 7.0, 2.8], "hull_dk"), box([-9.5, 0, H + 2.8], [6.8, 7.2, 0.5], "secondary"),
              box([12.0, 0, H], [4.0, 5.0, 1.4], "hull_dk")]
        for gx in (-3, 0.5, 4):
            for sd in (-1, 1):
                p.append(box([gx, sd * (B * 0.5 + 0.04), H * 0.5], [1.0, 0.1, 0.9], "black", ol=0))
        for mx, mh in ((-4.0, 24), (3.6, 27), (10.2, 19)):
            p.append(cyl([mx, 0, H], 0.46, mh, "dark_wood", n=6))
        p += sail(-4.4, 11.0, 10.5, 9.0) + sail(-4.4, 20.0, 8.2, 6.4) + sail(3.2, 12.0, 11.5, 10.0) + sail(3.2, 22.0, 8.6, 7.0) + sail(9.8, 10.0, 8.0, 7.0)
        p += [cyl([14.0, 0, H + 0.2], 0.3, 10.0, "dark_wood", n=6, r=[0, 68, 0])]
        p += [box([-11.5, 0, 12.0], [3.6, 0.14, 2.2], "primary"), cyl([-11.5, 0, H + 3.3], 0.16, 8.5, "dark_wood", n=4, ol=0)]
        return p, 15.0, 36
    if kind == "galleon":
        L, B, H = 36, 13.2, 5.6
        pts = hull_poly(L, B, 0.78, 0.6)
        p += [part("poly", None, "hull_lt", pts=pts, z0=-1.4, z1=H, sc0=0.5, sc1=1.0),
              part("wall", None, "secondary", pts=pts, closed=True, t=0.8, h=1.0, z0=H),
              box([-11.5, 0, H], [9.0, 9.4, 4.4], "hull_dk"), box([-11.5, 0, H + 4.4], [9.4, 9.8, 0.6], "secondary"),
              box([-13.4, 0, H + 1.2], [0.3, 7.4, 1.6], "gold", ol=0), box([-13.7, 0, H + 3.4], [0.3, 5.0, 1.2], "gold", ol=0),
              box([13.0, 0, H], [5.2, 6.4, 2.4], "hull_dk"), box([13.0, 0, H + 2.4], [5.4, 6.6, 0.4], "secondary")]
        for gx in (-3.5, 0, 3.5):
            for sd in (-1, 1):
                p.append(box([gx, sd * (B * 0.5 + 0.04), H * 0.45], [1.2, 0.1, 1.1], "black", ol=0))
                p.append(box([gx, sd * (B * 0.5 + 0.04), H * 0.45 + 1.5], [1.2, 0.1, 1.1], "ship_gold", ol=0))
        for mx, mh in ((-5.0, 31), (3.0, 35), (9.8, 24)):
            p.append(cyl([mx, 0, H], 0.55, mh, "dark_wood", n=6))
        p += sail(-5.3, 12.5, 12.5, 11.0) + sail(-5.3, 23.5, 10.0, 8.0) + sail(2.7, 13.5, 13.5, 12.5) + sail(2.7, 26.0, 10.5, 9.0) + sail(9.5, 12.5, 9.2, 8.0)
        p += [cyl([17.0, 0, H + 1.8], 0.38, 12.0, "dark_wood", n=6, r=[0, 70, 0])]
        p += [box([-13.0, 0, 15.5], [4.2, 0.16, 2.8], "primary"), cyl([-13.0, 0, H + 5.0], 0.2, 10.5, "dark_wood", n=4, ol=0)]
        p += [box([3.0, 0, 38.0], [3.4, 0.14, 2.2], "primary"), cyl([3.0, 0, 34.0], 0.16, 5.0, "dark_wood", n=4, ol=0)]
        return p, 18.0, 42
    if kind == "ship_of_the_line":
        L, B, H = 40, 13.4, 6.0
        pts = hull_poly(L, B, 0.8, 0.62)
        p += [part("poly", None, "hull_dk", pts=pts, z0=-1.4, z1=H, sc0=0.5, sc1=1.0),
              part("wall", None, "secondary", pts=pts, closed=True, t=0.8, h=1.0, z0=H),
              box([-13.5, 0, H], [9.0, 9.2, 3.6], "hull_lt"), box([-13.5, 0, H + 3.6], [9.4, 9.6, 0.5], "secondary"),
              box([14.0, 0, H], [5.0, 6.4, 1.8], "hull_lt")]
        for gx in (-5, -1.8, 1.4, 4.6, 7.8):
            for sd in (-1, 1):
                p.append(box([gx, sd * (B * 0.5 + 0.04), H * 0.3], [1.1, 0.1, 1.0], "black", ol=0))
                p.append(box([gx, sd * (B * 0.5 + 0.04), H * 0.3 + 1.6], [1.1, 0.1, 1.0], "black", ol=0))
        p.append(part("wall", None, "ship_gold", pts=pts, closed=True, t=0.7, h=0.5, z0=H * 0.32, ol=0))
        for mx, mh in ((-6.2, 33), (2.2, 38), (10.6, 27)):
            p.append(cyl([mx, 0, H], 0.6, mh, "dark_wood", n=6))
        p += sail(-6.5, 13.0, 13.5, 12.0) + sail(-6.5, 25.0, 11.0, 9.0) + sail(1.9, 14.0, 14.5, 13.5) + sail(1.9, 27.5, 11.5, 10.0) + sail(10.3, 13.0, 10.0, 9.0) + sail(10.3, 23.0, 7.5, 6.0)
        p += [cyl([18.5, 0, H + 1.4], 0.4, 12.0, "dark_wood", n=6, r=[0, 70, 0])]
        p += [box([-14.0, 0, 16.5], [4.8, 0.16, 3.0], "primary"), cyl([-14.0, 0, H + 4.1], 0.2, 12, "dark_wood", n=4, ol=0)]
        return p, 20.0, 46
    # war canoe
    L, B, H = 20, 3.8, 1.2
    pts = [[-L * 0.5, -B * 0.32], [-L * 0.2, -B * 0.5], [L * 0.2, -B * 0.5], [L * 0.5, -0.1], [L * 0.5, 0.1], [L * 0.2, B * 0.5], [-L * 0.2, B * 0.5], [-L * 0.5, B * 0.32]]
    p += [part("poly", None, "canoe", pts=pts, z0=-0.6, z1=H, sc0=0.55, sc1=1.0),
          part("wall", None, "secondary", pts=pts, closed=True, t=0.5, h=0.5, z0=H),
          box([L * 0.5 + 0.3, 0, 1.5], [0.8, 0.9, 2.2], "canoe"),
          sph([L * 0.5 - 0.9, 1.0, 0.9], [0.6, 0.15, 0.6], "bone", ol=0), sph([L * 0.5 - 0.9, -1.0, 0.9], [0.6, 0.15, 0.6], "bone", ol=0),
          sph([L * 0.5 - 0.9, 1.0, 0.9], [0.25, 0.18, 0.25], "black", ol=0), sph([L * 0.5 - 0.9, -1.0, 0.9], [0.25, 0.18, 0.25], "black", ol=0)]
    for k in range(7):
        x = -L * 0.38 + k * 2.3
        for sd in (-1, 1):
            p.append(sph([x, sd * 1.0, H + 0.9], [0.55, 0.55, 0.9], "primary" if k % 2 == 0 else "accent", ol=0))
            p.append(cyl([x + 0.3, sd * 2.0, H + 0.4], 0.14, 3.2, "dark_wood", n=4, r=[sd * 38, 0, 0], ol=0))
    p += [cyl([-1.0, 0, H], 0.22, 11, "dark_wood", n=6), box([-1.0, 0, 11.0], [3.4, 0.14, 2.6], "primary"),
          box([-2.4, 0, 12.7], [0.2, 0.2, 1.6], "jade", ol=0), box([-0.4, 0, 12.9], [0.2, 0.2, 1.8], "secondary", ol=0)]
    return p, 8.0, 15


SHIPS = ["sloop", "brigantine", "frigate", "galleon", "ship_of_the_line", "war_canoe"]
for kind in SHIPS:
    parts, hw, zmax = ship_parts(kind)
    for hd in range(8):
        add("ship_%s__h%d" % (kind, hd), [{"use": "ship_%s_def" % kind, "p": [0, 0, 0], "r": 45.0 * hd}],
            [-hw * 1.2, -hw * 1.2, hw * 1.2, hw * 1.2, zmax], zex=1.45, nm="%s h%d" % (kind, hd))
    DEFS["ship_%s_def" % kind] = parts


def galley_parts(kind):
    """(R3, Rome's navy) Oared ships: a long narrow hull, a bronze ram at the waterline, banks of oars along both
    sides, one mast with the square sail furled on its yard, a raised stern post. The quinquereme carries a
    second bank and, unless Punic, the corvus (a raised boarding bridge on a post by the bow)."""
    p = []
    if kind == "lembos":
        L, B, H, pairs, mast = 18, 3.8, 1.9, 5, 10
    elif kind == "trireme":
        L, B, H, pairs, mast = 28, 4.6, 2.4, 8, 14
    else:
        L, B, H, pairs, mast = 34, 5.8, 2.9, 9, 17
    pts = [[-L * 0.5, -B * 0.3], [-L * 0.3, -B * 0.5], [L * 0.28, -B * 0.5], [L * 0.5, -0.25], [L * 0.5, 0.25], [L * 0.28, B * 0.5],
           [-L * 0.3, B * 0.5], [-L * 0.5, B * 0.3]]
    p += [part("poly", None, "hull_lt", pts=pts, z0=-0.7, z1=H, sc0=0.55, sc1=1.0),
          part("wall", None, "primary", pts=pts, closed=True, t=0.5, h=0.7, z0=H),
          box([0, 0, H], [L * 0.62, B * 0.62, 0.35], "hull_dk", ol=0)]
    # the ram: a bronze beak at the waterline, a cone pointing forward (+x)
    p.append(cone([L * 0.5 - 0.2, 0, -0.1], 0.7 + B * 0.07, 2.6 + B * 0.15, "ship_gold", n=6, r=[0, 90, 0]))
    # the stern post, curving up
    p.append(box([-L * 0.5 + 0.4, 0, H], [0.5, 0.5, 2.6 + B * 0.2], "hull_dk"))
    p.append(box([-L * 0.5 + 1.2, 0, H + 2.5 + B * 0.2], [1.6, 0.4, 0.4], "ship_gold", ol=0))
    # oars: two banks (quinquereme: a third short one), each a thin rod angled out and down to the water
    banks = 1 if kind == "lembos" else 2
    for k in range(pairs):
        x = -L * 0.34 + k * (L * 0.62 / max(pairs - 1, 1))
        for sd in (-1, 1):
            for b in range(banks):
                z = H - 0.2 + 0.0 * b
                reach = B * 0.5 + 3.4 + 0.6 * b
                p.append(cyl([x + 0.35 * b, sd * (B * 0.5 - 0.1), z + 0.5 * b], 0.1, reach, "dark_wood", n=4, r=[-sd * 118, 0, 0], ol=0))
    # one mast, the sail furled on its yard (a roll across the ship) and the faction's band
    p.append(cyl([-L * 0.04, 0, H], 0.34, mast, "dark_wood", n=6))
    p.append(cyl([-L * 0.04, B * 0.95, H + mast * 0.8], 0.26, B * 1.9, "dark_wood", n=6, r=[90, 0, 0]))
    p.append(cyl([-L * 0.04, B * 0.85, H + mast * 0.8 - 0.55], 0.5, B * 1.7, "sail", n=8, r=[90, 0, 0], ol=0))
    p.append(cyl([-L * 0.04, B * 0.25, H + mast * 0.8 - 0.55], 0.54, B * 0.5, "primary", n=8, r=[90, 0, 0], ol=0))
    if kind == "quinquereme":
        # the corvus: a post by the bow and a plank hauled up on it
        p.append(cyl([L * 0.3, 0, H], 0.3, 7.0, "dark_wood", n=6))
        p.append(box([L * 0.3 + 2.2, 0, H + 6.4], [5.2, 1.3, 0.35], "dark_wood", r=[0, -28, 0]))
        p.append(cone([L * 0.3 + 4.6, 0, H + 7.6], 0.4, 1.2, "black", n=4, r=[0, 180, 0], ol=0))
    return p, L * 0.5 + 3.0, int(mast + H + 3)


GALLEYS = ["lembos", "trireme", "quinquereme", "quinquereme_p"]
for kind in GALLEYS:
    parts, hw, zmax = galley_parts("quinquereme" if kind == "quinquereme_p" else kind)
    if kind == "quinquereme_p":   # the Punic one: the same hull without the corvus
        parts = [q for q in parts if not (q.get("m") == "dark_wood" and q.get("s") == "cyl" and q.get("h") == 7.0)
                 and not (q.get("s") == "box" and q.get("sz") == [5.2, 1.3, 0.35]) and q.get("m") != "black"]
    for hd in range(8):
        add("ship_%s__h%d" % (kind, hd), [{"use": "ship_%s_def" % kind, "p": [0, 0, 0], "r": 45.0 * hd}],
            [-hw * 1.2, -hw * 1.2, hw * 1.2, hw * 1.2, zmax], zex=1.45, nm="%s h%d" % (kind, hd))
    DEFS["ship_%s_def" % kind] = parts


# ---------------------------------------------------------------- the ferry (2026-11-13)
# Rome's two crossings (Venetia - Illyria, Numidia - Mauretania) are ferries on the map: a broad flat-bottomed barge
# (a ponto) that carries an army over, and a landing stage at each shore (the piece p_ferry_stage below).
def ferry_parts():
    """A beamy, low, double-ended barge: a flat deck with a ramp at each end, a short mast with the sail brailed up to
    its yard, a pair of steering oars on the quarters, four sweeps a side, an awning in the faction's colour amidships
    and the army's baggage under it (a cart, casks, sacks)."""
    L, B, H, mast = 22.0, 8.0, 1.5, 9.0
    p = []
    pts = [[-L * 0.5, -B * 0.34], [-L * 0.36, -B * 0.5], [L * 0.36, -B * 0.5], [L * 0.5, -B * 0.34], [L * 0.5, B * 0.34],
           [L * 0.36, B * 0.5], [-L * 0.36, B * 0.5], [-L * 0.5, B * 0.34]]
    p += [part("poly", None, "hull_lt", pts=pts, z0=-0.6, z1=H, sc0=0.72, sc1=1.0),
          part("wall", None, "hull_lt", pts=pts, closed=True, t=0.45, h=0.75, z0=H),
          box([0, 0, H], [L * 0.86, B * 0.8, 0.25], "ferry_deck", ol=0)]
    # a faction band along each side under the rail
    for sd in (-1, 1):
        p.append(box([0, sd * (B * 0.5 + 0.05), H - 0.55], [L * 0.7, 0.14, 0.45], "primary", ol=0))
    # the ramps: a sloping gangway over each end
    for e in (-1, 1):
        p.append(box([e * (L * 0.5 + 0.9), 0, H - 0.5], [3.2, B * 0.5, 0.3], "ferry_deck", r=[0, e * 16, 0]))
        for sd in (-1, 1):
            p.append(cyl([e * (L * 0.5 - 0.5), sd * B * 0.3, H], 0.26, 1.7, "hull_dk", n=6))
    # the mast, forward of the middle, the sail brailed up to its yard
    mx = L * 0.14
    p.append(cyl([mx, 0, H], 0.36, mast, "dark_wood", n=6))
    p.append(cyl([mx, B * 0.8, H + mast * 0.82], 0.24, B * 1.6, "dark_wood", n=6, r=[90, 0, 0]))
    p.append(cyl([mx, B * 0.7, H + mast * 0.82 - 0.75], 0.85, B * 1.4, "sail", n=8, r=[90, 0, 0], ol=0))
    p.append(cone([mx, 0, H + mast], 0.3, 0.9, "ship_gold", n=5, ol=0))
    # the awning amidships aft: four posts and a ridged cloth in the faction's colour
    ax = -L * 0.16
    for a in (-1, 1):
        for b in (-1, 1):
            p.append(cyl([ax + a * 3.2, b * B * 0.3, H], 0.16, 2.9, "dark_wood", n=5, ol=0))
    p.append(roof([ax, 0, H + 2.9], [7.4, B * 0.74, 1.3], "primary", ridge=1.0))
    # the baggage under it: a cart, casks, sacks
    p += [box([ax - 0.6, -0.9, H + 0.25], [3.0, 1.6, 0.9], "hull_lt"),
          cyl([ax - 1.6, -1.9, H + 0.6], 0.62, 0.35, "hull_dk", n=8, r=[90, 0, 0], ol=0),
          cyl([ax + 0.4, -1.9, H + 0.6], 0.62, 0.35, "hull_dk", n=8, r=[90, 0, 0], ol=0),
          cyl([ax + 1.9, 1.3, H + 0.25], 0.6, 1.2, "hull_dk", n=8), cyl([ax + 0.7, 1.6, H + 0.25], 0.6, 1.2, "hull_dk", n=8),
          sph([ax - 1.8, 1.5, H + 0.6], [0.8, 0.6, 0.45], "sail", ol=0), sph([ax - 2.6, 0.9, H + 0.55], [0.7, 0.6, 0.4], "sail", ol=0)]
    # two steering oars on the quarters, their blades in the water
    for sd in (-1, 1):
        p.append(cyl([-L * 0.42, sd * (B * 0.42), H + 1.4], 0.14, 5.2, "dark_wood", n=4, r=[sd * 150, 0, 18], ol=0))
        p.append(box([-L * 0.5 - 0.5, sd * (B * 0.5 + 1.1), -0.3], [1.4, 0.2, 0.9], "dark_wood", ol=0))
    # sweeps: four a side forward, angled out and down to the water
    for k in range(4):
        x = L * 0.02 + k * 2.3
        for sd in (-1, 1):
            p.append(cyl([x, sd * (B * 0.5 - 0.1), H + 0.5], 0.1, 5.0, "dark_wood", n=4, r=[-sd * 118, 0, 0], ol=0))
    return p, L * 0.5 + 3.4, int(mast + H + 3)


_fp, _fhw, _fz = ferry_parts()
for hd in range(8):
    add("ship_ferry__h%d" % hd, [{"use": "ship_ferry_def", "p": [0, 0, 0], "r": 45.0 * hd}],
        [-_fhw * 1.2, -_fhw * 1.2, _fhw * 1.2, _fhw * 1.2, _fz], zex=1.45, nm="ferry h%d" % hd)
DEFS["ship_ferry_def"] = _fp


# ---------------------------------------------------------------- pieces (the overworld kit, 2026-10-15)
# Single pieces for game/campaign/town_plan.gd / town_layer.gd: houses, churches, walls, quays ... each at
# 8 yaws (k * 45 deg anticlockwise from "front towards south (-y)"; pieces symmetric under a half turn have 4,
# round ones 1). Names p_<piece>__y<k>; the frame is "auto" (tight bounds, a fixed scale).
MAT.update({
    "tree_g1": [0.07, 0.17, 0.06], "tree_g2": [0.10, 0.22, 0.08], "tree_dry": [0.25, 0.28, 0.12], "palm_leaf": [0.10, 0.25, 0.08],
    "orange": [0.16, 0.32, 0.10], "fruit": [0.95, 0.55, 0.15], "wall_ochre": [0.86, 0.72, 0.45],
})
PIECES = []     # (name, yaws, def name)


def piece(name, parts, yaws=8):
    DEFS["pc_" + name] = parts
    PIECES.append((name, yaws))


def house_colour(base, colour, tall=False):
    return [dict(q, m=colour) if q.get("m") == "whitewash" else q for q in DEFS[base]]


# ---------------------------------------------------------------------------------------------------------------------
# The towns pass (2026-11-26, the main session's models): the colonial town's houses, churches and mansion rebuilt as
# buildings of their place and time instead of tall boxes under pyramid roofs. Proportions are true before the kit's
# height exaggeration (ZEX): a storey is 2.8 to 2.9 m, a tile roof rises 1.8 to 2.1 m. Footprints stay inside the piece
# table of campaign/ctown.gd (PD), which the town plan lays the pieces out by. Roofs are "roof_tile": the tile's own
# colour with the owner's colour as a glaze (SPEC "tints": a partial primary mask), so a town reads as tiled roofs in
# its owner's hue, not as plastic; flags, awnings and shutters carry the full colour.
MAT.update({"roof_tile": [1.0, 0.92, 0.84], "plinth": [0.60, 0.54, 0.46], "shadow": [0.15, 0.11, 0.09],
            "balcony": [0.52, 0.36, 0.22], "bell": [0.72, 0.55, 0.20]})
TINTS = {"roof_tile": 0.8}      # the owner's colour stays the roof's hue (a town's owner is read from its roofs), the tile warms and softens it
ZEXP = {}                       # per piece height exaggeration (default ZEX): houses a little more, so a town stands up from the map
RT = "roof_tile"


def panel(face, a, wall, z, w, h, m="dark_wood", d=0.1):
    """A door, window or shutter lying on a wall: face "s" / "n" (the wall at y = wall, `a` its x) or "e" / "w" (the
    wall at x = wall, `a` its y)."""
    if face == "s":
        return box([a, wall - 0.02, z], [w, d, h], m, ol=0)
    if face == "n":
        return box([a, wall + 0.02, z], [w, d, h], m, ol=0)
    if face == "e":
        return box([wall + 0.02, a, z], [d, w, h], m, ol=0)
    return box([wall - 0.02, a, z], [d, w, h], m, ol=0)


def door(face, a, wall, w=1.1, h=2.0, frame="stone_lt", m="dark_wood"):
    return [panel(face, a, wall, 0, w + 0.44, h + 0.26, frame, d=0.06), panel(face, a, wall, 0, w, h, m, d=0.14)]


def window(face, a, wall, z=0.95, w=0.85, h=1.2, m="dark_wood"):
    return [panel(face, a, wall, z, w, h, m)]


def arch(x, wall, z, w, h, m="shadow"):
    """An arched opening on a south wall (y = wall): w wide, the arch springing at z + h."""
    return [box([x, wall - 0.02, z], [w, 0.1, h], m, ol=0), cyl([x, wall + 0.03, z + h], w / 2, 0.1, m, n=10, r=[90, 0, 0], ol=0)]


def tile_roof(cx, cy, z, sx, sy, rise, ridge=0.45, along="x", m=RT, over=0.4):
    """A tile roof over a body sx x sy whose walls end at z: the eave `over` proud all round with its shadow line, the
    ridge along x or y (ridge 1 a gable, less a hip, 0 a pyramid)."""
    q = [box([cx, cy, z - 0.16], [sx + 2 * over - 0.1, sy + 2 * over - 0.1, 0.18], "shadow", ol=0)]
    if along == "x":
        q.append(roof([cx, cy, z], [sx + 2 * over, sy + 2 * over, rise], m, ridge=ridge))
    else:
        q.append(roof([cx, cy, z], [sy + 2 * over, sx + 2 * over, rise], m, ridge=ridge, r=90))
    return q


def body(cx, cy, sx, sy, h, W, pl=0.5):
    return [box([cx, cy, 0], [sx, sy, h], W), box([cx, cy, 0], [sx + 0.14, sy + 0.14, pl], "plinth", ol=0)]


def cross(x, y, z, h=1.3, w=0.8, t=0.16):
    return [box([x, y, z], [t, t, h], "gold", ol=0), box([x, y, z + h * 0.52], [w, t, t], "gold", ol=0)]


def dome(x, y, z, r, W, m=RT, n=8, lantern=True, top="cross"):
    """A drum's cap: the cornice ring, a low dome (the kit's height exaggeration makes it a hemisphere), a lantern; z the
    top of the drum."""
    q = [cyl([x, y, z], r * 1.08, 0.24, "stone_lt", n=n, ol=0), sph([x, y, z + 0.24], [r, r, r * 0.6], m, n=n)]
    if lantern:
        zt = z + 0.2 + r * 0.56
        q += [cyl([x, y, zt], r * 0.24, r * 0.3, "stone_lt", n=6, ol=0), cone([x, y, zt + r * 0.3], r * 0.34, r * 0.3, m, n=6, ol=0)]
        if top == "cross":
            q += cross(x, y, zt + r * 0.55, h=r * 0.5, w=r * 0.34, t=0.14)
    return q


def cap(x, y, z, side, h, m=RT, top="ball"):
    """A tower's tile cap: a low pyramid on its cornice, a gilt ball or a cross on the point."""
    q = [box([x, y, z], [side + 0.5, side + 0.5, 0.26], "stone_lt"), cone([x, y, z + 0.26], (side / 2 + 0.2) * 1.414, h, m, n=4)]
    if top == "cross":
        q += cross(x, y, z + 0.1 + h, h=1.0, w=0.6, t=0.14)
    else:
        q += [sph([x, y, z + 0.3 + h], [0.2, 0.2, 0.14], "gold", n=5, ol=0)]
    return q


def belfry(tx, ty, z, side, W, h=2.5):
    """The bell stage of a tower: an open arch on each face, the bell seen through the south one."""
    hs = side / 2
    q = [box([tx, ty, z], [side, side, h], W)]
    q += arch(tx, ty - hs, z + 0.35, side * 0.38, h * 0.42)
    q += [panel("e", ty, tx + hs, z + 0.35, side * 0.38, h * 0.6, "shadow"), panel("w", ty, tx - hs, z + 0.35, side * 0.38, h * 0.6, "shadow"),
          panel("n", tx, ty + hs, z + 0.35, side * 0.38, h * 0.6, "shadow")]
    q += [sph([tx, ty - hs + 0.2, z + 0.95], [0.3, 0.26, 0.3], "bell", n=5, ol=0)]
    return q


# ---- houses of one storey (PD house_s: 6.4 x 5.4 m)
def house_s_hip(W):
    q = body(0, 0, 5.6, 4.6, 2.9, W) + tile_roof(0, 0, 2.9, 5.6, 4.6, 1.9, ridge=0.42)
    q += door("s", 0.0, -2.3) + window("s", -1.8, -2.3) + window("s", 1.8, -2.3)
    q += window("e", 0.2, 2.8) + window("w", 0.2, -2.8) + window("n", -1.6, 2.3) + door("n", 0.9, 2.3, w=0.9, frame="plinth")
    return q


def house_s_portal(W):
    q = body(0, 0.45, 5.6, 3.7, 2.9, W) + tile_roof(0, 0.45, 2.9, 5.6, 3.7, 2.0, ridge=1.0)
    q += [box([0, -2.05, 0], [5.9, 1.3, 0.22], "stone_lt", ol=0), part("wedge", [0, -2.0, 2.25], RT, sz=[1.5, 6.2, 0.6], r=-90)]
    q += [box([x, -2.55, 0.22], [0.3, 0.3, 2.05], "balcony", ol=0) for x in (-2.7, -0.9, 0.9, 2.7)]
    q += door("s", 0.0, -1.4) + window("s", -1.8, -1.4) + window("s", 1.8, -1.4)
    q += window("e", 0.5, 2.8) + window("w", 0.5, -2.8) + window("n", -1.5, 2.3) + door("n", 1.0, 2.3, w=0.9, frame="plinth")
    return q


def house_s_ell(W):
    q = body(-0.5, -0.75, 4.6, 3.1, 2.9, W) + tile_roof(-0.5, -0.75, 2.9, 4.6, 3.1, 1.8, ridge=0.5)
    q += [box([1.55, 1.15, 0], [2.3, 2.7, 2.5], W)] + tile_roof(1.55, 1.15, 2.5, 2.3, 2.7, 1.4, ridge=0.55, along="y", over=0.3)
    q += [box([-1.75, 2.3, 0], [3.1, 0.3, 1.7], W), box([-3.15, 1.5, 0], [0.3, 1.9, 1.7], W)]
    q += [cyl([-1.7, 1.45, 0], 0.16, 1.5, "dark_wood", n=5, ol=0), sph([-1.7, 1.45, 2.15], [1.15, 1.15, 0.95], "orange", n=6, ol=0)]
    q += door("s", -0.5, -2.3) + window("s", -2.0, -2.3) + window("s", 1.0, -2.3)
    q += window("e", 1.2, 2.7, w=0.8) + window("w", -0.75, -2.8) + window("n", 1.55, 2.5, w=0.8)
    return q


def house_s_azotea(W):
    q = body(0, 0, 5.6, 4.6, 3.1, W)
    q += [box([0, 0, 3.1], [5.8, 4.8, 0.55], "stone_lt"), box([0, 0, 3.1], [5.1, 4.1, 0.57], "cobble", ol=0)]
    q += [box([1.45, 0.95, 3.6], [2.2, 2.0, 1.7], W)] + tile_roof(1.45, 0.95, 5.3, 2.2, 2.0, 0.9, ridge=0.5, over=0.25)
    q += [panel("s", 1.45, -0.05, 3.67, 0.8, 1.4), panel("w", 0.95, 0.35, 3.67, 0.8, 1.4)]
    q += [part("wedge", [0, -2.75, 2.2], "primary", sz=[1.0, 2.4, 0.45], r=-90)]
    q += door("s", 0.0, -2.3) + window("s", -1.8, -2.3) + window("s", 1.8, -2.3) + window("e", 0.0, 2.8) + window("w", 0.0, -2.8)
    q += window("n", -1.5, 2.3) + door("n", 1.0, 2.3, w=0.9, frame="plinth")
    return q


# ---- houses of two storeys (PD house_m: 5.8 x 5.0 m)
def _balcony_s(cx, wall, w, z=2.78, m="balcony", posts=True, top=5.0):
    """A wooden balcony on a south wall: the floor, the rail and the posts up to its own strip of tiles."""
    q = [box([cx, wall - 0.47, z], [w, 0.95, 0.16], m, ol=0), box([cx, wall - 0.9, z + 0.14], [w, 0.1, 0.8], m, ol=0)]
    if posts:
        n = max(2, int(round(w / 1.6)) + 1)
        q += [box([cx - w / 2 + 0.07 + (w - 0.14) * i / (n - 1), wall - 0.9, z + 0.9], [0.14, 0.14, top - z - 0.9], m, ol=0) for i in range(n)]
        q += [part("wedge", [cx, wall - 0.42, top - 0.05], RT, sz=[1.15, w + 0.3, 0.5], r=-90)]
    return q


HM = 5.4     # two storeys of 2.7 m


def house_m_balcony(W):
    q = body(0, 0.3, 5.4, 3.7, HM, W) + tile_roof(0, 0.3, HM, 5.4, 3.7, 1.9, ridge=0.5)
    q += _balcony_s(0, -1.55, 5.3, z=2.6, top=4.75)
    q += door("s", 0.0, -1.55, w=1.3, h=2.1) + window("s", -1.8, -1.55, h=1.25) + window("s", 1.8, -1.55, h=1.25)
    q += [panel("s", x, -1.55, 2.76, 0.9, 1.7) for x in (-1.5, 1.5)]
    for z in (0.95, 3.5):
        q += window("e", 0.3, 2.7, z=z) + window("w", 0.3, -2.7, z=z)
    q += window("n", -1.5, 2.15, z=3.5) + window("n", 1.5, 2.15, z=3.5) + door("n", 0.0, 2.15, w=0.9, frame="plinth")
    return q


def house_m_corner(W):
    q = body(-0.25, 0.3, 5.3, 3.7, HM, W) + tile_roof(-0.25, 0.3, HM, 5.3, 3.7, 1.9, ridge=0.5)
    q += _balcony_s(-0.25, -1.55, 5.2, z=2.6, top=4.75)
    # the balcony turns the east corner
    q += [box([2.87, -0.15, 2.6], [0.95, 3.75, 0.16], "balcony", ol=0), box([3.3, -0.15, 2.74], [0.1, 3.75, 0.8], "balcony", ol=0)]
    q += [box([3.3, y, 3.5], [0.14, 0.14, 1.25], "balcony", ol=0) for y in (-1.9, -0.7, 0.5, 1.6)]
    q += [part("wedge", [2.82, -0.15, 4.7], RT, sz=[1.15, 4.0, 0.5])]
    q += door("s", 1.2, -1.55, w=1.4, h=2.1, m="primary") + window("s", -1.7, -1.55, h=1.25)
    q += [panel("s", x, -1.55, 2.76, 0.9, 1.7) for x in (-1.7, 1.0)] + [panel("e", 0.3, 2.4, 2.76, 0.9, 1.7)]
    q += window("e", 0.3, 2.4, z=0.95) + window("w", 0.3, -2.9, z=0.95) + window("w", 0.3, -2.9, z=3.5) + window("n", -1.6, 2.15, z=3.5) + window("n", 1.2, 2.15, z=3.5)
    return q


def house_m_arcade(W):
    q = body(0, 0.6, 5.4, 3.4, HM, W) + tile_roof(0, 0.6, HM, 5.4, 3.4, 1.9, ridge=0.5)
    # the arcade (portales) under a terrace
    q += [box([0, -1.7, 0], [5.4, 1.2, 2.7], W), box([0, -1.7, 2.7], [5.6, 1.4, 0.22], "stone_lt"), box([0, -2.3, 2.9], [5.6, 0.14, 0.7], "stone_lt", ol=0)]
    for x in (-1.75, 0.0, 1.75):
        q += arch(x, -2.3, 0.0, 1.2, 1.65)
    q += [panel("s", x, -1.1, 2.92, 0.9, 1.7, "primary") for x in (-1.5, 1.5)]
    for z in (0.95, 3.5):
        q += window("e", 0.6, 2.7, z=z) + window("w", 0.6, -2.7, z=z)
    q += window("n", -1.5, 2.3, z=3.5) + window("n", 1.5, 2.3, z=3.5) + door("n", 0.0, 2.3, w=0.9, frame="plinth")
    return q


def house_m_mirador(W):
    q = body(0, 0.25, 5.4, 3.9, HM, W)
    q += [box([0, 0.25, HM], [5.6, 4.1, 0.5], "stone_lt"), box([0, 0.25, HM], [4.9, 3.4, 0.52], "cobble", ol=0)]
    # the look-out over the stair
    q += [box([1.4, 1.1, HM + 0.45], [2.2, 2.1, 2.1], W)] + tile_roof(1.4, 1.1, HM + 2.55, 2.2, 2.1, 1.1, ridge=0.0, over=0.3)
    q += [panel("s", 1.4, 0.05, HM + 0.9, 0.9, 1.1, "shadow"), panel("e", 1.1, 2.5, HM + 0.9, 0.9, 1.1, "shadow"), panel("w", 1.1, 0.3, HM + 0.9, 0.9, 1.1, "shadow"),
          panel("n", 1.4, 2.15, HM + 0.9, 0.9, 1.1, "shadow")]
    q += _balcony_s(0, -1.7, 2.0, z=2.6, posts=False) + [panel("s", 0, -1.7, 2.76, 0.95, 1.8)]
    q += [part("wedge", [0, -2.2, 4.7], "primary", sz=[1.0, 2.3, 0.4], r=-90)]
    q += door("s", 0.0, -1.7, w=1.3, h=2.1) + window("s", -1.9, -1.7, h=1.25) + window("s", 1.9, -1.7, h=1.25)
    q += window("s", -1.9, -1.7, z=3.5) + window("s", 1.9, -1.7, z=3.5)
    for z in (0.95, 3.5):
        q += window("e", 0.25, 2.7, z=z) + window("w", 0.25, -2.7, z=z)
    q += window("n", -1.5, 2.2, z=3.5) + door("n", 0.0, 2.2, w=0.9, frame="plinth")
    return q


for _c in ("wh", "oc", "bl", "co"):
    ZEXP["house_s_" + _c] = 1.95
    ZEXP["house_m_" + _c] = 1.9
HOUSE_FORMS = {"wh": ("whitewash", house_s_hip, house_m_balcony), "oc": ("ochre", house_s_portal, house_m_corner),
               "bl": ("pastel_blue", house_s_ell, house_m_arcade), "co": ("coquina", house_s_azotea, house_m_mirador)}


# ---- the mansion (PD: 9.0 x 6.4 m): the governor's house, an arcade below and a gallery above, the owner's flag
def mansion_new():
    W = "coquina"
    q = body(0, 0.35, 8.4, 5.0, 5.8, W, pl=0.6) + [box([0, 0.35, 5.8], [8.7, 5.3, 0.3], "secondary")]
    q += tile_roof(0, 0.35, 6.1, 8.4, 5.0, 2.0, ridge=0.6)
    for x in (-3.2, -1.6, 1.6, 3.2):
        q += arch(x, -2.15, 0.0, 1.15, 1.9)
    q += [panel("s", 0, -2.15, 0, 1.9, 2.9, "stone_lt", d=0.06)] + arch(0, -2.17, 0.0, 1.4, 2.0, "dark_wood")
    q += _balcony_s(0, -2.15, 8.2, z=2.95, top=5.3)
    q += [panel("s", x, -2.15, 3.12, 0.9, 1.8) for x in (-3.0, -1.0, 1.0, 3.0)]
    for z in (1.0, 3.8):
        q += [panel("e", y, 4.2, z, 0.85, 1.25) for y in (-0.8, 1.5)] + [panel("w", y, -4.2, z, 0.85, 1.25) for y in (-0.8, 1.5)]
    q += [panel("n", x, 2.85, 3.8, 0.85, 1.25) for x in (-2.8, -0.9, 0.9, 2.8)] + [panel("n", x, 2.85, 1.0, 0.85, 1.25) for x in (-2.8, 2.8)]
    q += door("n", 0.0, 2.85, w=1.2, h=2.1, frame="plinth")
    q += [cyl([0, 0.35, 8.0], 0.1, 3.3, "dark_wood", n=5, ol=0), box([1.0, 0.35, 10.1], [2.0, 0.1, 1.15], "primary", ol=0)]
    return q


# ---- the chapel (PD: 5.8 x 9.0 m): a mission church under a bell gable
def chapel_new():
    W = "whitewash"
    q = body(0, 0.5, 4.8, 7.4, 3.9, W) + tile_roof(0, 0.5, 3.9, 4.8, 7.4, 2.1, ridge=1.0, along="y")
    q += [box([0, -3.45, 0], [5.6, 0.7, 5.3], W), box([0, -3.45, 5.3], [3.4, 0.7, 1.7], W), box([0, -3.45, 7.0], [1.5, 0.7, 0.8], W)]
    q += [box([0, -3.45, 5.24], [5.8, 0.8, 0.18], "stone_lt", ol=0), box([0, -3.45, 6.94], [3.6, 0.8, 0.16], "stone_lt", ol=0)]
    q += arch(-0.8, -3.8, 5.6, 0.7, 0.7) + arch(0.8, -3.8, 5.6, 0.7, 0.7)
    q += [sph([sx * 0.8, -3.78, 5.95], [0.24, 0.2, 0.28], "bell", n=5, ol=0) for sx in (-1, 1)]
    q += cross(0, -3.45, 7.8)
    q += [panel("s", 0, -3.8, 0, 1.9, 2.9, "stone_lt", d=0.06)] + arch(0, -3.82, 0, 1.3, 1.9, "dark_wood") + [cyl([0, -3.77, 4.0], 0.45, 0.1, "shadow", n=10, r=[90, 0, 0], ol=0)]
    q += [box([2.95, 2.3, 0], [1.3, 2.6, 2.4], W), part("wedge", [3.0, 2.3, 2.4], RT, sz=[1.6, 3.0, 0.9])]
    q += [box([-2.6, y, 0], [0.5, 0.9, 2.8], W) for y in (-1.0, 2.2)]
    q += [panel("w", y, -2.4, 1.6, 0.7, 1.5, "shadow") for y in (0.6, 3.2)] + [panel("e", y, 2.4, 1.6, 0.7, 1.5, "shadow") for y in (-1.2, 0.5)]
    q += [panel("n", 0, 4.2, 1.8, 0.8, 1.5, "shadow")]
    return q


# ---- the church (PD: 8.8 x 14.0 m): the parish church, one bell tower and a dome over the sanctuary
def church_new():
    W = "whitewash"
    nx = 0.7
    q = body(nx, 0.6, 6.2, 11.4, 5.8, W, pl=0.6) + tile_roof(nx, 0.6, 5.8, 6.2, 11.4, 2.6, ridge=1.0, along="y")
    q += [box([nx, -5.45, 0], [6.8, 0.8, 7.0], W), box([nx, -5.45, 7.0], [4.4, 0.8, 1.5], W), box([nx, -5.45, 8.5], [2.2, 0.8, 1.0], W)]
    q += [box([nx, -5.45, 6.94], [7.0, 0.9, 0.2], "stone_lt", ol=0), box([nx, -5.45, 8.44], [4.6, 0.9, 0.18], "stone_lt", ol=0)]
    q += cross(nx, -5.45, 9.5, h=1.5, w=0.9, t=0.2)
    q += [panel("s", nx, -5.85, 0, 2.9, 4.2, "stone_lt", d=0.06)] + arch(nx, -5.87, 0, 1.9, 2.5, "dark_wood")
    q += [cyl([nx, -5.84, 5.6], 0.65, 0.1, "shadow", n=10, r=[90, 0, 0], ol=0)]
    q += [box([nx + sx * 2.9, -5.92, 0], [0.5, 0.25, 7.0], "stone_lt", ol=0) for sx in (-1, 1)]
    tx, ty = -3.0, -4.3
    q += [box([tx, ty, 0], [2.8, 2.8, 9.4], W), box([tx, ty, 9.4], [3.1, 3.1, 0.3], "stone_lt")]
    q += belfry(tx, ty, 9.7, 2.5, W) + cap(tx, ty, 12.2, 2.5, 1.7, top="cross")
    q += [panel("s", tx, ty - 1.4, 0, 0.9, 1.9), panel("s", tx, ty - 1.4, 5.0, 0.6, 1.3, "shadow")]
    dy = 4.3
    q += [cyl([nx, dy, 5.8], 2.4, 1.9, W, n=8)] + dome(nx, dy, 7.7, 2.4, W, top="none")
    q += [box([nx + sx * 3.35, y, 0], [0.6, 1.0, 3.9], W) for sx in (-1, 1) for y in (-1.6, 1.4)]
    q += [panel("e", y, nx + 3.1, 2.2, 0.8, 2.0, "shadow") for y in (-3.0, 0.0, 3.0)] + [panel("w", y, nx - 3.1, 2.2, 0.8, 2.0, "shadow") for y in (0.0, 3.0)]
    q += [panel("n", nx, 6.3, 2.4, 0.9, 2.0, "shadow")]
    return q


# ---- the cathedral (PD: 10.0 x 15.8 m): two towers, aisles under their own tiles, the crossing dome, the apse
def cathedral_new():
    W = "coquina"
    q = [box([0, 0.3, 0], [5.4, 12.0, 7.6], W)] + [box([sx * 3.6, 0.3, 0], [2.0, 12.0, 4.8], W) for sx in (-1, 1)]
    q += [box([0, 0.3, 0], [9.34, 12.14, 0.6], "plinth", ol=0)]
    q += tile_roof(0, 0.3, 7.6, 5.4, 12.0, 2.6, ridge=1.0, along="y", over=0.3)
    q += [part("wedge", [3.75, 0.3, 4.8], RT, sz=[2.5, 12.4, 1.3]), part("wedge", [-3.75, 0.3, 4.8], RT, sz=[2.5, 12.4, 1.3], r=180)]
    ty = 2.6
    q += [box([0, ty, 0], [9.8, 3.6, 7.2], W)] + tile_roof(0, ty, 7.2, 9.8, 3.6, 2.2, ridge=1.0, over=0.3)
    q += [cyl([0, ty, 7.6], 2.9, 2.5, W, n=8)] + arch(0, ty - 2.68, 8.1, 0.8, 1.0) + dome(0, ty, 10.1, 2.9, W, n=10)
    q += [cyl([0, 6.3, 0], 2.5, 6.4, W, n=8), cone([0, 6.3, 6.4], 2.9, 1.9, RT, n=8)]
    fy = -6.1
    q += [box([0, fy, 0], [5.8, 0.9, 8.6], W), box([0, fy, 8.6], [4.0, 0.9, 1.6], W), box([0, fy, 10.2], [2.0, 0.9, 1.1], W)]
    q += [box([0, fy, 8.54], [6.0, 1.0, 0.2], "stone_lt", ol=0), box([0, fy, 10.14], [4.2, 1.0, 0.18], "stone_lt", ol=0)]
    q += cross(0, fy, 11.3, h=1.6, w=1.0, t=0.2)
    q += [panel("s", 0, fy - 0.45, 0, 3.0, 4.6, "stone_lt", d=0.06)] + arch(0, fy - 0.47, 0, 2.0, 2.9, "dark_wood")
    q += [cyl([0, fy - 0.44, 6.6], 0.85, 0.1, "shadow", n=12, r=[90, 0, 0], ol=0)]
    q += [box([sx * 2.6, fy - 0.5, 0], [0.5, 0.25, 8.6], "stone_lt", ol=0) for sx in (-1, 1)]
    for sx in (-1, 1):
        tx, tyy = sx * 3.7, -5.0
        q += [box([tx, tyy, 0], [2.7, 2.7, 10.6], W), box([tx, tyy, 10.6], [3.0, 3.0, 0.3], "stone_lt")]
        q += belfry(tx, tyy, 10.9, 2.4, W) + cap(tx, tyy, 13.4, 2.4, 1.8)
        q += [panel("s", tx, tyy - 1.35, 0, 1.0, 2.2), panel("s", tx, tyy - 1.35, 5.5, 0.6, 1.4, "shadow")]
    q += [box([sx * 4.75, y, 0], [0.5, 0.9, 3.6], W) for sx in (-1, 1) for y in (-2.2, 0.0)]
    q += [panel("e", y, 4.6, 1.6, 0.8, 1.9, "shadow") for y in (-2.2, 0.0)] + [panel("w", y, -4.6, 1.6, 0.8, 1.9, "shadow") for y in (-2.2, 0.0)]
    return q


for cname in ("wh", "oc", "bl", "co"):
    _col, _fs, _fm = HOUSE_FORMS[cname]
    piece("house_s_" + cname, _fs(_col))
    piece("house_m_" + cname, _fm(_col))
for cname, col in (("sa", "wall_ochre"), ("wh", "whitewash")):
    piece("adobe_" + cname, [
        box([0, 0, 0], [5.4, 4.6, 3.2], col),
        box([0, 0, 3.2], [5.8, 5.0, 0.5], "secondary"),
        box([0, 0.2, 3.7], [4.2, 3.6, 0.3], "stone"),
        box([0, -2.32, 0], [1.1, 0.1, 1.9], "dark_wood", ol=0),
        box([-1.7, -2.32, 1.1], [0.9, 0.1, 0.9], "dark_wood", ol=0),
        box([1.7, -2.32, 1.1], [0.9, 0.1, 0.9], "dark_wood", ol=0),
    ])
Y4 = [0, 2, 4, 6]
Y8 = list(range(8))
for nm, fn in (("chapel", chapel_new), ("church", church_new), ("cathedral", cathedral_new), ("mansion", mansion_new)):
    piece(nm, fn(), Y8)     # eight yaws (the towns pass): a tower on one corner and a flag are not the same from behind
DEFS["pc_fort_raw"] = ([
    box([0, 0, 0], [22, 22, 4.2], "coquina"),
    box([0, 0, 4.2], [22.6, 22.6, 0.7], "stone_lt"),
    box([0, 0, 4.9], [11, 11, 4.0], "stone_lt"),
    box([0, 0, 8.9], [11.8, 11.8, 0.8], "stone"),
    box([0, -11.02, 0], [4.4, 0.1, 3.0], "black", ol=0),
] + [cyl([sx * 11, sy * 11, 0], 3.6, 8.0, "coquina", n=8, rad2=3.3) for sx in (-1, 1) for sy in (-1, 1)] + [
    cyl([sx * 11, sy * 11, 8.0], 4.1, 0.8, "stone", n=8) for sx in (-1, 1) for sy in (-1, 1)] + [
    cone([sx * 11, sy * 11, 8.8], 4.0, 3.4, "primary", n=8) for sx in (-1, 1) for sy in (-1, 1)] + [
    cyl([0, 0, 9.7], 0.22, 7.0, "dark_wood", n=6, ol=0), box([1.3, 0, 14.6], [2.6, 0.12, 1.6], "primary", ol=0),
])
piece("fort", [use("pc_fort_raw", [0, 0, 0], 0, sc=0.72)], [0])
piece("fountain", DEFS["fountain"], 1)
piece("well", DEFS["well"], 1)
piece("hut", DEFS["hut"])
piece("hut_big", [use("hut", [0, 0, 0], 0, sc=1.6, map={"thatch": "primary"})])
piece("palapa", DEFS["palapa"])
piece("totem", DEFS["totem"], 1)
piece("maya_house", DEFS["maya_house"])
_pyr = []
_z = 0.0
for _w, _h, _m in [(27, 4.4, "stone_lt"), (22.6, 4.4, "stone"), (18, 4.4, "stone_lt"), (13.6, 4.4, "stone"), (9.4, 4.4, "stone_lt")]:
    _pyr.append(box([0, 0, _z], [_w, _w, _h], _m))
    _z += _h
_pyr += [box([0, 0, _z], [6.4, 6.4, 5.2], "stone_lt"), box([0, -3.22, _z + 0.2], [2.0, 0.1, 3.2], "black", ol=0),
         box([0, 0, _z + 5.2], [7.4, 7.4, 0.9], "secondary"), box([0, 0, _z + 6.1], [3.2, 1.2, 7.6], "stone_lt"),
         box([0, 0, _z + 13.7], [4.2, 1.4, 1.0], "primary"),
         part("wedge", [0, -10.05, 0.0], "primary", sz=[12.5, 5.0, 22.0], r=-90)]
DEFS["pc_pyr_raw"] = _pyr
piece("maya_pyramid", [use("pc_pyr_raw", [0, 0, 0], 0, sc=0.72)], [0])
piece("stela", DEFS["stela"], 1)
piece("shack_a", DEFS["shack"])
piece("shack_b", [dict(q, m="dark_wood") if q.get("m") == "primary" else q for q in DEFS["shack"]])
piece("tent", DEFS["tent"])
piece("cannon", DEFS["cannon"])
piece("barrels", [use("barrel", [0, 0, 0], 0, sc=1.4), use("barrel", [1.6, -0.8, 0], 0, sc=1.4), use("barrel", [-0.8, -1.6, 0], 0, sc=1.4)], 1)
piece("hullframe", [use("hullframe", [0, 0, 1.2], 0, sc=1.1)])
piece("rowboat", DEFS["rowboat"])
piece("skull_rock", [use("skull_rock", [0, 0, 0], 0, sc=1.3)], 1)
piece("flagpole", DEFS["pole_flag_black"], 1)
piece("roman_house", DEFS["roman_house"])
piece("hovel", DEFS["hovel"])
piece("shrine", DEFS["shrine"], 1)
piece("temple", [use("temple_front", [0, 0, 0], 0, sc=0.62)], Y4)
piece("basilica", [use("basilica", [0, 0, 0], 0, sc=0.8)], Y4)
piece("tower_rome", DEFS["tower_rome"], 1)
# walls: along local x, 6 m long, a half turn symmetric
piece("pal_wall", [cyl([x, 0, 0], 0.7, 4.8, "palisade", n=6, rad2=0.62) for x in (-2.5, -1.5, -0.5, 0.5, 1.5, 2.5)] +
      [cone([x, 0, 4.8], 0.7, 1.4, "palisade", n=6) for x in (-2.5, -1.5, -0.5, 0.5, 1.5, 2.5)] +
      [box([0, 0.55, 2.2], [6, 0.35, 0.4], "dark_wood", ol=0), box([0, 0.55, 3.6], [6, 0.35, 0.4], "dark_wood", ol=0)], 4)
piece("pal_post", [cyl([0, 0, 0], 1.0, 7.0, "dark_wood", n=6, rad2=0.85), cone([0, 0, 7.0], 1.0, 2.4, "dark_wood", n=6),
                   box([0, 0, 5.4], [0.2, 0.2, 0.2], "secondary", ol=0)], 1)
piece("pal_gate", [cyl([sx, 0, 0], 1.05, 7.4, "dark_wood", n=6) for sx in (-3.4, 3.4)] +
      [box([0, 0, 6.0], [8.6, 1.3, 1.1], "secondary"), box([0, 0, 0], [5.0, 0.4, 5.2], "plank", ol=0),
       box([0, 0, 6.2], [0.2, 0.2, 0.2], "primary", ol=0)], 4)
piece("stone_wall", [box([0, 0, 0], [6.1, 3.0, 4.4], "stone_lt"), box([0, 0, 4.4], [6.1, 3.4, 0.7], "stone")] +
      [box([x, 0, 5.1], [1.1, 3.4, 0.6], "stone") for x in (-2.4, 0, 2.4)], 4)
piece("stone_tower", [cyl([0, 0, 0], 2.9, 7.4, "stone_lt", n=8, rad2=2.6), cyl([0, 0, 7.0], 3.4, 1.0, "stone", n=8),
                      cone([0, 0, 8.0], 3.5, 3.6, "primary", n=8)], 1)
piece("stone_gate", [box([0, 0, 0], [9.0, 4.4, 7.6], "stone_lt"), box([0, -2.22, 0], [3.6, 0.1, 5.0], "black", ol=0),
                     box([0, 0, 7.6], [10, 5.2, 0.9], "stone"), box([0, -2.4, 8.5], [3.2, 0.7, 4.4], "primary")], 4)
piece("bast_wall", [box([0, 0, 0], [6.1, 4.4, 3.6], "coquina"), box([0, 0, 3.6], [6.1, 4.8, 0.6], "stone_lt")], 4)
piece("bast_point", [part("poly", None, "coquina", pts=[[-4.5, -4.2], [3.5, -4.2], [7.4, 0], [3.5, 4.2], [-4.5, 4.2]], z0=0, z1=4.0, sc0=1.0, sc1=0.96),
                     part("poly", None, "stone_lt", pts=[[-4.5, -4.2], [3.5, -4.2], [7.4, 0], [3.5, 4.2], [-4.5, 4.2]], z0=4.0, z1=4.6, sc0=1.0, sc1=1.0, ol=0),
                     use("cannon", [3.2, 0, 4.6], 0, sc=0.8)])
piece("bast_gate", [box([0, 0, 0], [9.0, 5.2, 6.2], "coquina"), box([0, -2.62, 0], [3.8, 0.1, 4.6], "black", ol=0),
                    box([0, 0, 6.2], [9.6, 5.8, 0.8], "stone_lt"), box([0, -2.8, 7.0], [3.0, 0.6, 3.6], "primary", ol=0)], 4)
# harbour
piece("quay", [box([0, 0, 0], [6.1, 3.6, 0.9], "stone_lt"), box([0, -1.75, 0], [6.1, 0.2, 0.9], "stone", ol=0),
               cyl([-2.2, -1.2, 0.9], 0.3, 0.7, "dark_wood", n=6, ol=0), cyl([2.2, -1.2, 0.9], 0.3, 0.7, "dark_wood", n=6, ol=0)])
piece("pier", [box([0, -6.0, 0.35], [3.8, 13.0, 0.5], "plank")] +
      [cyl([sx * 2.0, y, -1.5], 0.35, 2.5, "dark_wood", n=6, ol=0) for sx in (-1, 1) for y in (-1.5, -4.5, -7.5, -10.5)] +
      [use("crate", [1.0, -8.5, 0.6], 20, sc=0.9), use("barrel", [-1.0, -9.5, 0.6], 0, sc=1.2)])
piece("crane", DEFS["crane"])
# the ferry's landing stage (2026-11-13): a broad timber jetty on piles running out into the water (-y), a ramp at its
# head, mooring posts, the ferryman's hut with a roof in the faction's colour at the land end, a beacon and the cargo waiting
piece("ferry_stage", [box([0, -7.0, 0.5], [6.4, 15.0, 0.5], "plank")] +
      [cyl([sx, sy, -1.2], 0.38, 2.4, "dark_wood", n=6) for sx in (-2.9, 2.9) for sy in (-13.6, -10.2, -6.8, -3.4, 0.0)] +
      [box([0, -15.6, 0.1], [5.0, 3.0, 0.3], "plank", r=[18, 0, 0])] +
      [cyl([sx, -13.8, 1.0], 0.42, 1.9, "hull_dk", n=6) for sx in (-2.7, 2.7)] +
      [box([sx, -7.0, 1.0], [0.18, 13.0, 0.18], "dark_wood", ol=0) for sx in (-3.05, 3.05)] +
      [cyl([sx, sy, 1.0], 0.14, 1.0, "dark_wood", n=4, ol=0) for sx in (-3.05, 3.05) for sy in (-12.0, -8.0, -4.0, -0.5)] +
      [box([-5.4, 2.6, 0], [5.0, 4.2, 2.6], "whitewash"), roof([-5.4, 2.6, 2.6], [5.8, 5.0, 2.0], "primary", ridge=0.8),
       box([-5.4, 0.48, 0], [1.2, 0.1, 1.9], "dark_wood", ol=0),
       cyl([3.6, 2.4, 0], 0.3, 5.2, "dark_wood", n=6), cyl([3.6, 2.4, 5.2], 0.7, 0.5, "black", n=6, ol=0),
       cone([3.6, 2.4, 5.6], 0.55, 1.5, "fruit", n=5, ol=0),
       use("barrel", [1.2, 1.6, 0], 0, sc=1.4), use("barrel", [2.4, 0.6, 0], 0, sc=1.4), use("barrel", [1.0, 3.2, 0], 0, sc=1.4),
       box([-1.2, 2.4, 0], [1.8, 1.4, 1.2], "hull_lt"), sph([-1.2, 2.4, 1.5], [0.9, 0.7, 0.45], "sail", ol=0)])
piece("warehouse", DEFS["warehouse"])
piece("shed", [dict(q, m="secondary") if q.get("m") == "primary" else q for q in DEFS["warehouse"]])
piece("slipway", [part("wedge", [0, -8.0, 0.1], "plank", sz=[18, 8.4, 2.2], r=-90),
                  use("hullframe", [0, -7.0, 1.6], 90, sc=0.9)])
piece("lighthouse", [use("lighthouse_l", [0, 0, 0], 0, sc=0.8)], 1)
piece("canoe", [part("poly", None, "canoe", pts=[[-4.5, -0.9], [-1.8, -1.3], [2.2, -1.3], [4.5, -0.1], [4.5, 0.1], [2.2, 1.3], [-1.8, 1.3], [-4.5, 0.9]], z0=-0.2, z1=0.8, sc0=0.6, sc1=1.0)])
# trees (the map's palette)
piece("tree_b1", [cyl([0, 0, 0], 0.4, 3.0, "wood", n=6, rad2=0.3), sph([0, 0, 4.2], [2.7, 2.7, 2.3], "tree_g1", n=7),
                  sph([-0.6, -0.5, 5.0], [1.4, 1.4, 1.2], "tree_g2", n=6, ol=0)], 1)
piece("tree_b2", [cyl([0, 0, 0], 0.4, 2.6, "wood", n=6, rad2=0.3), sph([0, 0, 3.8], [3.2, 3.2, 2.7], "tree_g2", n=7),
                  sph([-0.7, -0.6, 4.8], [1.6, 1.6, 1.3], "tree_g1", n=6, ol=0)], 1)
DEFS["pc_palm"] = [dict(q, m="palm_leaf") if q.get("m") == "leaf" else q for q in DEFS["palm"]]
piece("palm_a", DEFS["pc_palm"], 1)
piece("palm_b", [use("pc_palm", [0, 0, 0], 140, sc=1.15)], 1)
piece("orange", [cyl([0, 0, 0], 0.3, 1.6, "wood", n=6), sph([0, 0, 2.7], [1.9, 1.9, 1.7], "orange", n=7),
                 sph([0.7, -0.9, 3.0], [0.28, 0.28, 0.28], "fruit", n=4, ol=0), sph([-0.8, -0.4, 2.4], [0.28, 0.28, 0.28], "fruit", n=4, ol=0)], 1)

# native village kit (2026-10-15): council longhouse, drying rack, stilt house, Maya temple platform
piece("longhouse", [box([0, 0, 0], [11.0, 4.6, 2.2], "mud"), roof([0, 0, 2.2], [12.4, 6.0, 3.6], "thatch", ridge=0.85),
                    box([-3.0, -2.32, 0], [1.0, 0.1, 1.5], "dark_wood", ol=0), box([3.0, -2.32, 0], [1.0, 0.1, 1.5], "dark_wood", ol=0),
                    box([5.7, 0, 0.5], [0.3, 1.6, 1.6], "dark_wood", ol=0)])
piece("rack", [cyl([sx, sy, 0], 0.22, 3.4, "dark_wood", n=5) for sx in (-1.9, 1.9) for sy in (-0.7, 0.7)] +
      [box([0, 0.7, 2.6], [4.2, 0.2, 0.2], "dark_wood", ol=0), box([0, -0.7, 2.6], [4.2, 0.2, 0.2], "dark_wood", ol=0),
       box([0, 0, 1.2], [4.0, 1.2, 0.15], "plank", ol=0)] +
      [box([x, 0, 1.4], [0.45, 0.9, 0.3], "fruit", ol=0) for x in (-1.4, -0.4, 0.6, 1.5)] +
      [box([x, 0.75, 1.9], [0.25, 0.1, 0.9], "wall_ochre", ol=0) for x in (-1.5, -0.5, 0.5, 1.5)])
piece("stilt_house", [cyl([sx, sy, 0], 0.28, 2.4, "dark_wood", n=5) for sx in (-1.8, 1.8) for sy in (-1.5, 1.5)] +
      [box([0, 0, 2.3], [4.6, 3.8, 0.3], "plank"), box([0, 0, 2.6], [3.8, 3.0, 1.7], "plank"),
       roof([0, 0, 4.3], [5.8, 4.8, 3.0], "thatch", ridge=0.85), box([0, -1.52, 2.6], [1.0, 0.1, 1.3], "dark_wood", ol=0),
       box([0, -2.6, 0.6], [0.9, 0.12, 2.2], "dark_wood", ol=0, r=[-25, 0, 0])])
piece("maya_platform", [box([0, 0, 0], [12.0, 12.0, 1.4], "stone_lt"), box([0, 0, 1.4], [9.6, 9.6, 1.4], "stone"),
                        box([0, -6.8, 0], [3.4, 1.6, 0.7], "stone"), box([0, -5.9, 0.7], [3.0, 1.4, 0.7], "stone_lt"),
                        box([0, -5.2, 1.4], [2.6, 1.2, 0.7], "stone"),
                        box([0, 0.6, 2.8], [5.0, 4.2, 2.6], "stone_lt"), box([0, -1.52, 2.8], [1.6, 0.1, 1.8], "black", ol=0),
                        roof([0, 0.6, 5.4], [6.0, 5.2, 2.4], "thatch", ridge=0.8), box([-3.6, -3.4, 2.8], [0.9, 0.6, 3.0], "primary"),
                        box([3.6, -3.4, 2.8], [0.9, 0.6, 3.0], "primary")], Y4)
# landscape trees and rocks (game/campaign/landtrees.gd): crowns and rock bodies are the primary colour (tinted per tree by the map palette), highlights the secondary, shadow sides the accent
MAT.update({"primary": [0.55, 0.64, 0.50], "secondary": [0.70, 0.78, 0.60], "primary": [0.46, 0.58, 0.48], "secondary": [0.56, 0.68, 0.54],
            "primary": [0.62, 0.64, 0.46], "primary": [0.55, 0.68, 0.45], "primary": [0.74, 0.72, 0.68], "accent": [0.58, 0.56, 0.52]})
piece("lt_b1", [cyl([0, 0, 0], 0.4, 2.6, "wood", n=6, rad2=0.3), sph([0, 0, 3.8], [3.0, 3.0, 2.6], "primary", n=7),
                sph([-0.8, -0.7, 4.9], [1.6, 1.6, 1.3], "secondary", n=6, ol=0)], 1)
piece("lt_b2", [cyl([0, 0, 0], 0.4, 2.4, "wood", n=6, rad2=0.3), sph([-0.4, 0, 3.4], [2.7, 2.6, 2.3], "primary", n=7),
                sph([1.2, 0.8, 4.0], [2.0, 2.0, 1.8], "primary", n=6), sph([-1.0, -0.9, 4.6], [1.4, 1.4, 1.2], "secondary", n=6, ol=0)], 1)
piece("lt_b3", [cyl([0, 0, 0], 0.45, 2.0, "wood", n=6, rad2=0.35), sph([0, 0, 3.1], [3.4, 3.2, 2.0], "primary", n=7),
                sph([-1.0, -0.8, 4.0], [1.7, 1.7, 1.1], "secondary", n=6, ol=0)], 1)
for _i, (_h, _r) in enumerate([(1.0, 1.0), (1.25, 0.88), (0.85, 1.12)]):
    piece("lt_pine%d" % (_i + 1), [cyl([0, 0, 0], 0.35, 1.6 * _h, "wood", n=6),
                                   cone([0, 0, 1.2 * _h], 2.7 * _r, 3.4 * _h, "primary", n=7), cone([0, 0, 3.2 * _h], 2.2 * _r, 3.1 * _h, "secondary", n=7),
                                   cone([0, 0, 5.0 * _h], 1.5 * _r, 3.0 * _h, "primary", n=7)], 1)
piece("lt_scrub1", [sph([0, 0, 1.1], [2.3, 2.1, 1.7], "primary", n=6), sph([-0.5, -0.5, 1.8], [1.2, 1.1, 0.9], "secondary", n=5, ol=0)], 1)
piece("lt_scrub2", [sph([-0.8, 0, 1.0], [1.7, 1.6, 1.4], "primary", n=6), sph([1.0, 0.5, 0.9], [1.5, 1.4, 1.2], "primary", n=6)], 1)
piece("lt_cypress", [cyl([0, 0, 0], 0.3, 1.0, "wood", n=6), cone([0, 0, 0.8], 1.5, 9.0, "primary", n=7)], 1)
piece("lt_palm1", [cyl([0, 0, 0], 0.38, 6.5, "wood", n=6, rad2=0.22, r=[0, 6, 0]), sph([0.6, 0, 6.4], [3.2, 3.2, 1.0], "primary", n=6), sph([0.6, 0, 7.1], [1.8, 1.8, 0.8], "primary", n=6)], 1)
piece("lt_palm2", [use("pc_palm_lt", [0, 0, 0], 140, sc=1.1)], 1) if False else None
DEFS["pc_palm_lt"] = [cyl([0, 0, 0], 0.38, 6.5, "wood", n=6, rad2=0.22, r=[0, -8, 0]), sph([-0.7, 0, 6.3], [3.0, 3.0, 1.0], "primary", n=6), sph([-0.7, 0, 7.0], [1.7, 1.7, 0.8], "primary", n=6)]
piece("lt_palm2", DEFS["pc_palm_lt"], 1)
piece("lt_rock1", [sph([0, 0, 0.2], [1.6, 1.4, 1.2], "primary", n=6), sph([1.0, 0.6, 0], [0.8, 0.7, 0.6], "accent", n=5)], 1)
piece("accent", [sph([0, 0, 0.1], [1.3, 1.5, 1.0], "primary", n=6), sph([-0.9, -0.5, 0], [0.7, 0.7, 0.5], "accent", n=5)], 1)
piece("lt_rock3", [sph([0, 0, 0.2], [1.9, 1.3, 0.9], "primary", n=6)], 1)
piece("lt_crag", [box([0, 0, 0], [2.4, 2.0, 3.0], "accent", r=18), box([0.8, 0.6, 0], [1.6, 1.4, 2.2], "primary", r=-25), box([-0.9, -0.6, 0], [1.2, 1.2, 1.6], "primary", r=40)], 1)

# ---------------------------------------------------------------- landmarks and growth (step 2, 2026-10-15)
# Rule of cool mixed with reality: slightly exaggerated, recognisable silhouettes. Heights are stretched by ZEX.
def rock_slab(r, h=1.2, z0=-1.0, seed=3, m="rock", n=12, jit=0.12):
    return part("poly", None, m, pts=circle(n, r, jit, seed), z0=z0, z1=h, sc0=1.08, sc1=0.94)


def poly_up(pts, z0, z1, m, sc0=1.0, sc1=1.0, **k):
    return part("poly", None, m, pts=pts, z0=z0, z1=z1, sc0=sc0, sc1=sc1, **k)


def tri(cx, cy, r, a0=-90.0):
    return [[cx + r * math.cos(math.radians(a0 + 120 * i)), cy + r * math.sin(math.radians(a0 + 120 * i))] for i in range(3)]


def diamond(cx, cy, r):
    return [[cx - r, cy], [cx, cy + r], [cx + r, cy], [cx, cy - r]]


# 1 El Morro (Havana): a triangular fortress on the headland with its lighthouse, the town side to the south
_morro = [rock_slab(17.5, 1.4, -1.2, 5, n=14, jit=0.16)]
_tr = [[-12.5, -8.0], [12.5, -8.0], [0.0, 13.5]]
_morro += [poly_up(_tr, 0.8, 6.2, "coquina", 1.0, 0.94), poly_up([[-11.0, -6.6], [11.0, -6.6], [0.0, 11.0]], 6.2, 6.9, "stone_lt", 1.0, 1.0, ol=0)]
for _x, _y in ((-12.5, -8.0), (12.5, -8.0), (0.0, 13.5)):
    _morro += [cyl([_x, _y, 0.8], 3.1, 7.2, "coquina", n=8, rad2=2.9), cyl([_x, _y, 8.0], 3.5, 0.7, "stone", n=8), cone([_x, _y, 8.7], 3.4, 3.0, "primary", n=8)]
_morro += [box([0, -8.02, 0.8], [4.2, 0.1, 3.4], "black", ol=0), box([0, 0.5, 6.9], [9.0, 7.0, 4.0], "stone_lt"), box([0, 0.5, 10.9], [9.8, 7.8, 0.8], "stone"),
           box([-2.5, -3.02, 7.6], [1.2, 0.1, 1.4], "dark_wood", ol=0), box([2.5, -3.02, 7.6], [1.2, 0.1, 1.4], "dark_wood", ol=0)]
_morro += [cyl([0, 6.2, 10.9], 2.1, 12.5, "stone_lt", n=8, rad2=1.5), cyl([0, 6.2, 23.2], 2.6, 0.8, "stone", n=8), cyl([0, 6.2, 24.0], 1.3, 2.6, "glass", n=8, ol=0),
           cone([0, 6.2, 26.6], 1.9, 2.4, "primary", n=8), cyl([-5.5, 1.0, 10.9], 0.18, 6.5, "dark_wood", n=4, ol=0), box([-4.4, 1.0, 15.2], [2.2, 0.12, 1.4], "primary", ol=0)]
_morro += [use("cannon", [-2.4, 9.8, 6.9], 0, sc=0.85), use("cannon", [2.4, 9.8, 6.9], 0, sc=0.85), use("cannon", [-8.5, -4.6, 6.9], 0, sc=0.85), use("cannon", [8.5, -4.6, 6.9], 0, sc=0.85)]
piece("morro", _morro, Y4)

# 2 La Fuerza (Havana): the old square castle with its corner bastions and the bell tower
piece("fuerza", [box([0, 0, 0], [16, 16, 5.2], "coquina"), box([0, 0, 5.2], [16.6, 16.6, 0.7], "stone_lt"), box([0, 0, 5.9], [9, 9, 3.4], "stone_lt"), box([0, 0, 9.3], [9.8, 9.8, 0.7], "stone"),
                 box([0, -8.02, 0], [3.6, 0.1, 3.0], "black", ol=0)] +
      [poly_up(diamond(sx * 8.0, sy * 8.0, 4.2), 0, 5.0, "coquina", 1.0, 0.94) for sx in (-1, 1) for sy in (-1, 1)] +
      [box([-3.0, 3.0, 10.0], [3.0, 3.0, 5.0], "stone_lt"), cone([-3.0, 3.0, 15.0], 2.5, 3.4, "primary", n=4), cyl([-3.0, 3.0, 18.2], 0.16, 3.0, "gold", n=4, ol=0),
       cyl([3.0, 0, 10.0], 0.18, 7.0, "dark_wood", n=4, ol=0), box([4.1, 0, 15.4], [2.2, 0.12, 1.4], "primary", ol=0)], [0])

# 3 Castillo San Felipe de Barajas (Cartagena): terraced bastions climbing its hill
_sf = [rock_slab(16.5, 3.2, -1.0, 7, n=12, jit=0.14, m="rock_dk"), poly_up(tri(0, 1, 14.0, 90), 2.0, 7.0, "coquina", 1.0, 0.9), poly_up(tri(0, 1, 11.5, 90), 7.0, 11.8, "stone_lt", 1.0, 0.92),
       poly_up(tri(0, 1.5, 8.5, 90), 11.8, 16.0, "coquina", 1.0, 0.92), poly_up(tri(0, 1.5, 7.2, 90), 16.0, 16.7, "stone", 1.0, 1.0, ol=0)]
_sf += [box([0, 2.0, 16.7], [5.0, 4.4, 4.0], "stone_lt"), box([0, 2.0, 20.7], [5.8, 5.2, 0.7], "stone"), box([0, -0.22, 17.4], [1.4, 0.1, 1.8], "black", ol=0),
        cyl([0, 2.0, 21.4], 0.2, 8.0, "dark_wood", n=4, ol=0), box([1.5, 2.0, 27.0], [3.0, 0.14, 1.8], "primary", ol=0)]
_sf += [use("cannon", [x, y, 7.0], 0, sc=0.8) for x, y in ((-6.0, -6.0), (6.0, -6.0), (0, -9.0))]
_sf += [part("wedge", [0, -13.5, 0.0], "stone", sz=[7.0, 3.2, 3.2], r=-90)]
piece("san_felipe", _sf, [0])

# 4 El Morro of San Juan: six tiers on the point, sentry boxes, the flag
_mj = [rock_slab(17.5, 1.4, -1.2, 9, n=14, jit=0.12)]
_mj += [box([0, 0, 0.6], [26, 14, 6.4], "coquina"), box([0, 0, 7.0], [26.8, 14.8, 0.8], "stone_lt"), box([-1.5, 1.0, 7.8], [19, 9.6, 5.0], "coquina"), box([-1.5, 1.0, 12.8], [19.8, 10.4, 0.8], "stone_lt"),
        box([-2.5, 2.0, 13.6], [11.5, 6.0, 4.6], "stone_lt"), box([-2.5, 2.0, 18.2], [12.3, 6.8, 0.8], "stone"), box([0, -7.02, 0.6], [4.4, 0.1, 3.6], "black", ol=0)]
_mj += [box([x, -7.02, 3.2], [1.0, 0.1, 1.6], "black", ol=0) for x in (-8, -4.5, 4.5, 8)] + [box([x, -5.02, 9.4], [1.0, 0.1, 1.5], "black", ol=0) for x in (-8, -4, 0, 4)]
_mj += [cyl([x, y, 7.8], 0.9, 3.0, "stone_lt", n=6) for x, y in ((-12.0, -6.4), (12.0, -6.4), (-9.5, -4.4), (9.5, -4.4))] + [cone([x, y, 10.8], 1.1, 1.2, "primary", n=6) for x, y in ((-12.0, -6.4), (12.0, -6.4), (-9.5, -4.4), (9.5, -4.4))]
_mj += [cyl([9.0, 4.4, 13.6], 1.9, 8.5, "coquina", n=8, rad2=1.6), cyl([9.0, 4.4, 22.0], 2.3, 0.7, "stone", n=8), cyl([9.0, 4.4, 22.7], 1.1, 2.0, "glass", n=8, ol=0), cone([9.0, 4.4, 24.7], 1.6, 1.8, "primary", n=8),
        cyl([-7.5, 3.0, 18.2], 0.2, 8.0, "dark_wood", n=4, ol=0), box([-6.2, 3.0, 24.0], [2.6, 0.12, 1.6], "primary", ol=0)]
_mj += [use("cannon", [x, -5.5, 7.8], 0, sc=0.85) for x in (-6.0, -2.0, 2.0, 6.0)]
piece("morro_sj", _mj, Y4)

# 5 Harbour fort (Portobelo's San Jeronimo / Santiago; every West port's first fort): square, four towers, a sea battery
piece("harbour_fort", [rock_slab(11.5, 0.9, -0.8, 11, n=12, jit=0.1, m="rock_dk"), box([0, 0, 0.5], [13, 11, 4.4], "coquina"), box([0, 0, 4.9], [13.6, 11.6, 0.7], "stone_lt"), box([0, 0.5, 5.6], [6.4, 5.4, 3.0], "stone_lt"),
                       box([0, 0.5, 8.6], [7.0, 6.0, 0.6], "stone"), box([0, -5.52, 0.5], [3.0, 0.1, 2.8], "black", ol=0)] +
      [cyl([sx * 6.5, sy * 5.5, 0.5], 2.3, 7.4, "coquina", n=8, rad2=2.1) for sx in (-1, 1) for sy in (-1, 1)] +
      [cyl([sx * 6.5, sy * 5.5, 7.9], 2.7, 0.6, "stone", n=8) for sx in (-1, 1) for sy in (-1, 1)] +
      [cone([sx * 6.5, sy * 5.5, 8.5], 2.6, 2.4, "primary", n=8) for sx in (-1, 1) for sy in (-1, 1)] +
      [cyl([0, 1.0, 9.2], 0.18, 6.0, "dark_wood", n=4, ol=0), box([1.2, 1.0, 13.4], [2.4, 0.12, 1.4], "primary", ol=0)] +
      [use("cannon", [x, -3.2, 5.6], 0, sc=0.8) for x in (-3.0, 0.0, 3.0)], [0])

# 6 Castillo de San Marcos (St Augustine): the square star fort of coquina in its moat
_sm = [box([0, 0, -0.1], [34, 34, 0.5], "water_dk", ol=0), box([0, 0, 0.3], [21, 21, 5.4], "coquina"), box([0, 0, 5.7], [21.8, 21.8, 0.8], "stone_lt"), box([0, 0, 6.5], [13.0, 13.0, 3.6], "stone_lt"), box([0, 0, 10.1], [13.8, 13.8, 0.8], "stone")]
for _sx in (-1, 1):
    for _sy in (-1, 1):
        _cx, _cy = _sx * 12.2, _sy * 12.2
        _sm += [poly_up(diamond(_cx, _cy, 6.6), 0.3, 5.2, "coquina", 1.0, 0.95), poly_up(diamond(_cx, _cy, 5.8), 5.2, 5.9, "stone_lt", 1.0, 1.0, ol=0),
                cyl([_cx, _cy, 5.9], 0.9, 2.6, "stone_lt", n=6), cone([_cx, _cy, 8.5], 1.1, 1.2, "primary", n=6)]
_sm += [box([0, -10.52, 0.3], [4.4, 0.1, 3.4], "black", ol=0), box([0, -14.0, 0.1], [3.6, 6.0, 0.4], "plank", ol=0), cyl([0, 0, 10.9], 0.22, 8.0, "dark_wood", n=4, ol=0), box([1.5, 0, 17.0], [3.0, 0.14, 1.8], "primary", ol=0)]
piece("san_marcos", _sm, [0])

# 7 Alcazar de Colon (Santo Domingo): the admiral's palace, a long arcaded block with loggias and corner towers
_ac = [box([0, 0, 0], [22, 10, 7.0], "coquina"), box([0, 0, 7.0], [22.8, 10.8, 0.7], "stone_lt"), box([0, -0.5, 7.7], [16, 8.6, 4.4], "coquina"), box([0, -0.5, 12.1], [16.8, 9.4, 0.7], "stone_lt")]
_ac += [box([x, -5.02, 0.0], [1.7, 0.1, 3.2], "black", ol=0) for x in (-8.5, -5.1, -1.7, 1.7, 5.1, 8.5)] + [box([x, -5.02, 3.4], [1.2, 0.1, 0.5], "stone", ol=0) for x in (-8.5, -5.1, -1.7, 1.7, 5.1, 8.5)]
_ac += [box([x, -4.82, 8.7], [1.0, 0.1, 1.6], "dark_wood", ol=0) for x in (-6.0, -3.0, 0, 3.0, 6.0)]
_ac += [box([sx * 11.0, 0, 0], [3.8, 7.0, 11.0], "coquina") for sx in (-1, 1)] + [box([sx * 11.0, 0, 11.0], [4.4, 7.6, 0.8], "stone_lt") for sx in (-1, 1)] + [roof([sx * 11.0, 0, 11.8], [4.6, 7.8, 2.6], "primary", ridge=0.4) for sx in (-1, 1)]
_ac += [box([0, 0.5, 12.8], [8.0, 5.0, 2.0], "stone_lt"), roof([0, 0.5, 14.8], [8.8, 5.8, 2.6], "primary", ridge=0.6)]
piece("alcazar", _ac, Y4)

# 8 San Juan de Ulua (Veracruz): the fortress on its rock island
_ul = [rock_slab(17.5, 1.2, -1.6, 13, n=14, jit=0.14), box([0, 0, 0.4], [21, 15, 4.2], "coquina"), box([0, 0, 4.6], [21.8, 15.8, 0.7], "stone_lt")]
_ul += [poly_up([[-8.0, -4.5], [4.0, -4.5], [6.0, 0], [4.0, 4.5], [-8.0, 4.5]], 5.3, 8.3, "stone_lt", 1.0, 0.96), box([-1.5, 0.8, 8.3], [9.0, 7.0, 3.8], "coquina"), box([-1.5, 0.8, 12.1], [9.8, 7.8, 0.7], "stone"), box([0, -7.52, 0.4], [3.6, 0.1, 3.0], "black", ol=0)]
_ul += [poly_up(diamond(sx * 10.5, sy * 7.5, 3.8), 0.4, 4.9, "coquina", 1.0, 0.95) for sx in (-1, 1) for sy in (-1, 1)]
_ul += [cyl([sx * 10.5, sy * 7.5, 4.9], 1.2, 3.2, "stone_lt", n=6) for sx in (-1, 1) for sy in (-1, 1)] + [cone([sx * 10.5, sy * 7.5, 8.1], 1.4, 1.4, "primary", n=6) for sx in (-1, 1) for sy in (-1, 1)]
_ul += [cyl([6.0, -0.5, 8.3], 1.7, 8.0, "stone_lt", n=8, rad2=1.4), cyl([6.0, -0.5, 16.3], 2.1, 0.7, "stone", n=8), cone([6.0, -0.5, 17.0], 1.9, 2.2, "primary", n=8),
        cyl([-5.0, 0.8, 12.8], 0.2, 7.0, "dark_wood", n=4, ol=0), box([-3.8, 0.8, 18.0], [2.6, 0.12, 1.6], "primary", ol=0),
        box([-14.0, -11.0, -0.2], [3.0, 8.0, 0.4], "plank", r=-35, ol=0)]
piece("ulua", _ul, [0])

# 9 The great Itza temple (Tayasal): a tall stepped pyramid with the roof-comb temple and its stair
_it = []
_z = 0.0
for _w, _h, _m in [(26, 4.6, "stone_lt"), (22, 4.6, "stone"), (18.4, 4.6, "stone_lt"), (15, 4.6, "stone"), (11.8, 4.6, "stone_lt"), (9.0, 4.6, "stone")]:
    _it.append(box([0, 0, _z], [_w, _w, _h], _m))
    _z += _h
_it += [box([0, 0, _z], [7.4, 6.0, 5.6], "stone_lt"), box([0, -3.02, _z + 0.1], [2.2, 0.1, 3.4], "black", ol=0), box([0, 0, _z + 5.6], [8.4, 7.0, 0.9], "primary"),
        box([0, 0.5, _z + 6.5], [4.0, 1.0, 7.0], "stone_lt"), box([0, 0.5, _z + 13.5], [5.0, 1.2, 0.9], "secondary"), box([0, -1.0, _z + 6.5], [1.2, 0.5, 1.2], "jade", ol=0),
        part("wedge", [0, -12.0, 0.0], "stone", sz=[14.0, 5.6, _z], r=-90)]
_it += [box([sx * 3.4, -4.4, _z + 0.0], [0.8, 0.8, 1.6], "jade", ol=0) for sx in (-1, 1)]
DEFS["pc_itza_raw"] = _it
piece("itza_temple", [use("pc_itza_raw", [0, 0, 0], 0, sc=0.82)], [0])

# 10 Port Royal: Fort Charles (low brick fort with a gun deck), a tavern, a gallows
piece("fort_charles", [rock_slab(12.5, 0.7, -0.8, 15, n=12, jit=0.1, m="sand"), box([0, 0, 0.2], [18, 12, 4.4], "brick"), box([0, 0, 4.6], [18.6, 12.6, 0.6], "stone_lt"), box([-3.5, 1.5, 5.2], [7.0, 6.0, 3.8], "brick"),
                      box([-3.5, 1.5, 9.0], [7.8, 6.8, 0.6], "stone_lt"), roof([-3.5, 1.5, 9.6], [8.0, 7.0, 2.8], "primary", ridge=0.5), box([0, -6.02, 0.2], [3.0, 0.1, 2.8], "black", ol=0),
                      cyl([7.2, -3.6, 0.2], 2.0, 6.4, "brick", n=8, rad2=1.9), cone([7.2, -3.6, 6.6], 2.2, 2.2, "primary", n=8), cyl([-7.0, 4.0, 4.6], 0.2, 8.0, "dark_wood", n=4, ol=0), box([-5.8, 4.0, 11.0], [2.4, 0.12, 1.5], "primary", ol=0)] +
      [use("cannon", [x, -4.4, 5.2], 0, sc=0.85) for x in (-6.5, -3.5, 0.5, 3.5)], [0])
piece("tavern", [box([0, 0, 0], [8.0, 5.6, 5.2], "wood"), box([0, 0, 5.2], [8.4, 6.0, 0.4], "dark_wood"), roof([0, 0, 5.6], [9.2, 6.8, 3.6], "primary", ridge=0.9),
                 box([0, -2.82, 0], [1.2, 0.1, 2.0], "dark_wood", ol=0), box([-2.4, -2.82, 1.2], [1.2, 0.1, 1.0], "glass", ol=0), box([2.4, -2.82, 1.2], [1.2, 0.1, 1.0], "glass", ol=0),
                 box([-2.4, -2.82, 3.4], [1.0, 0.1, 1.0], "glass", ol=0), box([2.4, -2.82, 3.4], [1.0, 0.1, 1.0], "glass", ol=0), box([0, -2.82, 3.4], [1.0, 0.1, 1.0], "glass", ol=0),
                 box([3.0, 2.0, 5.6], [1.0, 1.0, 3.6], "stone"), cyl([-4.6, -3.2, 0], 0.16, 4.8, "dark_wood", n=4, ol=0), box([-4.6, -3.2, 3.4], [0.2, 1.4, 0.9], "secondary", ol=0)] +
      [cyl([x, -3.6, 0], 0.5, 0.9, "wood", n=6) for x in (2.8, 3.8)], Y4)
piece("gallows", [box([0, 0, 0], [5.0, 4.0, 0.9], "stone"), box([0, 0, 0.9], [4.0, 3.0, 0.4], "plank"), cyl([-1.2, 0, 1.3], 0.28, 7.0, "dark_wood", n=5), box([0.2, 0, 8.0], [3.2, 0.3, 0.3], "dark_wood"),
                   box([-0.8, 0, 7.0], [0.2, 0.2, 1.5], "dark_wood", ol=0, r=[0, 30, 0]), cyl([1.4, 0, 6.2], 0.07, 1.8, "rope", n=4, ol=0), sph([1.4, 0, 5.9], [0.3, 0.3, 0.5], "black", n=5, ol=0),
                   box([1.2, 0.2, 1.3], [0.8, 0.8, 0.5], "dark_wood", ol=0)], 1)

# 11 Port-de-Paix: the rock fort on its crag; a careened ship on the beach
_rf = [poly_up(circle(9, 6.5, 0.18, 21), -0.8, 9.0, "rock_dk", 1.2, 0.78), poly_up(circle(9, 5.2, 0.15, 23), 9.0, 12.0, "rock", 1.0, 0.9),
       poly_up(circle(8, 8.4, 0.22, 25), -0.8, 2.6, "rock", 1.05, 0.9)]
_rf += [box([0, 0, 12.0], [8.0, 7.0, 2.8], "stone_lt"), box([0, 0, 14.8], [8.8, 7.8, 0.6], "stone"), box([0, -3.52, 12.0], [2.0, 0.1, 2.0], "black", ol=0), cyl([-2.8, 2.5, 14.8], 1.6, 5.0, "stone_lt", n=8, rad2=1.4),
        cone([-2.8, 2.5, 19.8], 1.9, 2.4, "primary", n=8), cyl([2.5, 1.0, 14.8], 0.16, 9.0, "dark_wood", n=4, ol=0), box([3.6, 1.0, 22.0], [2.4, 0.12, 1.6], "black", ol=0)]
_rf += [use("cannon", [x, -3.3, 14.8], 0, sc=0.7) for x in (-2.5, 0.5, 3.0)]
piece("rock_fort", _rf, [0])
_hp = hull_poly(15.0, 5.2)
piece("careened", [part("poly", None, "hull_lt", pts=_hp, z0=-1.0, z1=3.2, sc0=0.45, sc1=1.0, r=[32, 0, 0]), part("wall", None, "secondary", pts=_hp, closed=True, t=0.5, h=0.6, z0=3.2, r=[32, 0, 0]),
                   cyl([-1.0, 3.0, 2.6], 0.22, 9.0, "dark_wood", n=5, r=[-72, 0, 0]), cyl([-5.5, -2.8, 0], 0.2, 4.0, "dark_wood", n=4, r=[28, 0, 12], ol=0), cyl([4.0, -3.0, 0], 0.2, 4.0, "dark_wood", n=4, r=[28, 0, -12], ol=0),
                   box([-2.0, -3.2, 0.1], [3.0, 1.6, 0.5], "plank", ol=0), use("barrel", [3.0, -4.6, 0], 0, sc=1.2), use("crate", [5.0, -4.4, 0], 20, sc=0.9)], Y4)

# 12 Campeche's baluarte and Merida's twin-towered cathedral
_bp = [[-5.0, -4.8], [4.0, -4.8], [8.4, 0], [4.0, 4.8], [-5.0, 4.8]]
piece("baluarte", [poly_up(_bp, 0, 4.6, "coquina", 1.0, 0.96), poly_up(_bp, 4.6, 5.3, "stone_lt", 1.0, 1.0, ol=0),
                   cyl([7.0, 0, 5.3], 0.95, 2.6, "stone_lt", n=6), cone([7.0, 0, 7.9], 1.2, 1.3, "primary", n=6), use("cannon", [2.6, 0, 5.3], 0, sc=0.8), cyl([-2.0, 0, 5.3], 0.1, 5.5, "dark_wood", n=4, ol=0)], Y4)
_tc = [box([0, 0, 0], [15, 23, 11.5], "whitewash"), roof([0, 0, 11.5], [25, 16.4, 6], "primary", r=90)]
for _sx in (-1, 1):
    _tc += [box([_sx * 5.4, -14.5, 0], [6, 7, 26], "whitewash"), box([_sx * 5.4, -14.5, 26], [7, 8, 1.2], "secondary"), cone([_sx * 5.4, -14.5, 27.2], 5.2, 9.0, "primary", n=4),
            box([_sx * 5.4, -14.5, 36.0], [0.6, 0.6, 3.4], "gold"), box([_sx * 5.4, -14.5, 37.7], [2.2, 0.6, 0.6], "gold"), box([_sx * 5.4, -18.02, 14.0], [1.2, 0.1, 2.8], "dark_wood", ol=0)]
_tc += [box([0, -14.5, 0], [4.6, 7.0, 15], "whitewash"), box([0, -18.02, 0], [3.2, 0.1, 5.6], "dark_wood", ol=0), box([0, -18.0, 8.0], [3.0, 0.5, 5.0], "stone_lt", ol=0)]
DEFS["pc_tc_raw"] = _tc
piece("twin_cathedral", [use("pc_tc_raw", [0, 0, 0], 0, sc=0.78)], Y4)

# 13 Rome: Capitoline temple, Byrsa, the Cothon, Euryalus, the Acropolis, a Greek temple
_cp = [box([0, 0, 0], [26, 20, 3.2], "marble"), part("wedge", [0, -12.5, 0.0], "marble", sz=[6.0, 11.0, 3.2], r=-90), box([0, 0, 3.2], [22, 15, 1.0], "marble")]
_cp += [cyl([-9.0 + 3.6 * i, -5.6, 4.2], 0.85, 10.4, "marble", n=8, ol=0) for i in range(6)] + [cyl([-9.0 + 3.6 * i, 5.6, 4.2], 0.85, 10.4, "marble", n=8, ol=0) for i in range(6)]
_cp += [box([0, 0, 14.6], [21.5, 14, 1.3], "marble"), roof([0, 0, 15.9], [22.2, 14.8, 6.4], "marble", ridge=1.0), box([0, -5.75, 16.2], [10, 0.3, 3.6], "primary", ol=0), box([0, 0, 4.2], [14.5, 8.4, 10.4], "stone_lt", ol=0)]
_cp += [box([0, -6.0, 22.0], [3.2, 0.5, 1.4], "gold", ol=0), cyl([0, -6.0, 23.3], 0.3, 1.2, "gold", n=4, ol=0)]
DEFS["pc_cp_raw"] = _cp
piece("capitol", [use("pc_cp_raw", [0, 0, 0], 0, sc=0.72)], Y4)

_by = [poly_up(circle(16, 17.0, 0.04, 31), -0.6, 0.6, "sand", 1.04, 1.0, ol=0)]
for _i, (_r, _h, _m) in enumerate([(14.5, 4.4, "stone_lt"), (11.2, 4.4, "sand"), (8.0, 4.4, "stone_lt")]):
    _z0 = _i * 4.4
    _by += [cyl([0, 0, _z0], _r, _h, _m, n=14, rad2=_r * 0.96), cyl([0, 0, _z0 + _h - 0.1], _r + 0.5, 0.7, "stone", n=14)]
_by += [cyl([14.5 * math.cos(math.radians(a)), 14.5 * math.sin(math.radians(a)), 0], 1.5, 7.4, "stone_lt", n=8) for a in (35, 145, 215, 325)]
_by += [cone([14.5 * math.cos(math.radians(a)), 14.5 * math.sin(math.radians(a)), 7.4], 1.8, 2.4, "primary", n=8) for a in (35, 145, 215, 325)]
_by += [box([0, 0, 13.2], [8, 7, 4.2], "marble"), box([0, -3.52, 13.2], [3.0, 0.1, 3.0], "black", ol=0), roof([0, 0, 17.4], [9, 8, 3.4], "primary", ridge=0.7), part("wedge", [0, -16.0, 0.0], "stone", sz=[8.0, 4.4, 9.0], r=-90)]
piece("byrsa", _by, [0])

_ct = [cyl([0, 0, 0], 14.5, 1.0, "stone_lt", n=20), cyl([0, 0, 1.0], 11.4, 0.25, "water_dk", n=20, ol=0), cyl([0, 0, 1.0], 3.6, 1.0, "stone_lt", n=12), box([0, 0, 2.0], [3.6, 3.6, 2.8], "marble"), roof([0, 0, 4.8], [4.4, 4.4, 2.2], "primary", ridge=0.0)]
for _k in range(10):
    _a = math.radians(_k * 36 + 8)
    _ct += [box([13.4 * math.cos(_a), 13.4 * math.sin(_a), 0.2], [4.6, 3.0, 3.0], "marble", r=math.degrees(_a)), roof([13.4 * math.cos(_a), 13.4 * math.sin(_a), 3.2], [5.0, 3.6, 1.8], "primary", ridge=0.9, r=math.degrees(_a))]
for _a0 in (20, 140, 260):
    _a = math.radians(_a0)
    _ct += [part("poly", [7.4 * math.cos(_a), 7.4 * math.sin(_a), 0.0], "hull_dk", pts=hull_poly(8.0, 2.2), z0=1.0, z1=1.9, sc0=0.6, sc1=1.0, r=_a0 + 90)]
_ct += [cyl([-3.0, -14.0, 0], 1.0, 8.0, "stone_lt", n=8), cone([-3.0, -14.0, 8.0], 1.3, 1.6, "primary", n=8), cyl([3.0, -14.0, 0], 1.0, 8.0, "stone_lt", n=8), cone([3.0, -14.0, 8.0], 1.3, 1.6, "primary", n=8)]
piece("cothon", _ct, [0])

_eu = [rock_slab(17.0, 1.2, -1.0, 41, n=12, jit=0.14, m="rock"), poly_up([[-14.0, -7.0], [14.0, -7.0], [0.0, 12.0]], 1.0, 5.0, "stone_lt", 1.0, 0.96), poly_up([[-14.0, -7.0], [14.0, -7.0], [0.0, 12.0]], 5.0, 5.8, "stone", 1.04, 1.0, ol=0)]
_eu += [box([x, y, 0.4], [5.4, 5.4, 12.0], "stone_lt") for x, y in ((-14.0, -7.0), (14.0, -7.0), (0.0, 12.0))] + [box([x, y, 12.4], [6.2, 6.2, 1.0], "stone") for x, y in ((-14.0, -7.0), (14.0, -7.0), (0.0, 12.0))]
_eu += [box([x + dx, y + dy, 13.4], [1.4, 1.4, 1.2], "stone") for x, y in ((-14.0, -7.0), (14.0, -7.0), (0.0, 12.0)) for dx, dy in ((-2.0, -2.0), (2.0, -2.0), (-2.0, 2.0), (2.0, 2.0))]
_eu += [box([0, -7.02, 1.0], [4.4, 0.1, 3.6], "black", ol=0), box([0, -1.5, 5.8], [6, 5, 5.0], "stone_lt"), roof([0, -1.5, 10.8], [6.8, 5.8, 2.4], "primary", ridge=0.6), cyl([-6, 0, 5.8], 0.18, 7.0, "dark_wood", n=4, ol=0), box([-4.8, 0, 11.4], [2.4, 0.12, 1.5], "primary", ol=0)]
piece("euryalus", _eu, [0])

_ap = [poly_up(circle(14, 16.0, 0.12, 51), -1.0, 9.0, "rock", 1.1, 0.8), poly_up(circle(14, 12.6, 0.06, 52), 9.0, 9.8, "stone_lt", 1.0, 1.0, ol=0)]
_ap += [use("temple_front", [-1.0, 1.0, 9.8], 0, sc=0.62), box([8.0, -8.5, 9.8], [5.6, 3.6, 5.0], "marble"), roof([8.0, -8.5, 14.8], [6.2, 4.2, 2.2], "primary", ridge=0.9),
        part("wedge", [-3.0, -14.5, 0.0], "stone_lt", sz=[11.0, 4.0, 9.8], r=-90)]
_ap += [cyl([-11.0 * math.cos(math.radians(a)), 11.0 * math.sin(math.radians(a)), 9.8], 0.9, 3.0, "stone_lt", n=6) for a in (20, 80, 140, 200)]
piece("acropolis", _ap, [0])
piece("greek_temple", [box([0, 0, 0], [16, 11, 1.2], "stone_lt"), box([0, 0, 1.2], [14, 9, 0.8], "marble"), box([0, 0.4, 2.0], [10, 6, 7.4], "stone_lt", ol=0)] +
      [cyl([-5.4 + 2.16 * i, -3.6, 2.0], 0.55, 7.4, "marble", n=8, ol=0) for i in range(6)] + [box([0, 0, 9.4], [14, 9, 0.9], "marble"), roof([0, 0, 10.3], [14.6, 9.8, 4.0], "marble", ridge=1.0), box([0, -4.0, 10.6], [6.0, 0.3, 2.2], "primary", ol=0)], [0])

# 14 growth: burnt houses (a sack), a besieger's camp
piece("burnt", [box([0, 0, 0], [5.0, 4.0, 2.4], "black"), box([-1.2, 0.6, 2.4], [2.2, 0.3, 1.8], "dark_wood", ol=0), box([1.6, -0.8, 2.4], [0.3, 1.8, 1.2], "black", ol=0),
                box([-0.4, 0, 0.4], [3.6, 2.8, 0.5], "rock_dk", ol=0), cyl([1.8, 1.4, 0], 0.18, 3.2, "dark_wood", n=4, r=[14, 6, 0], ol=0),
                sph([0.6, 0.4, 4.0], [1.6, 1.5, 1.2], "smoke", n=5, ol=0), sph([1.0, 0.7, 6.0], [1.9, 1.7, 1.5], "smoke", n=5, ol=0), sph([1.5, 1.2, 8.3], [2.2, 2.0, 1.7], "smoke", n=5, ol=0)], Y4)
piece("camp_tent", [roof([0, 0, 0], [5.6, 4.4, 3.4], "sail", ridge=1.0), box([0, -2.25, 0], [1.3, 0.12, 2.0], "dark_wood", ol=0),
                    box([0, -2.2, 2.3], [1.5, 0.1, 0.5], "primary", ol=0), cyl([3.0, 0, 0], 0.1, 5.2, "dark_wood", n=4, ol=0),
                    box([3.0, 0, 4.0], [0.1, 1.3, 0.8], "primary", ol=0), box([3.0, 0.9, 4.0], [0.1, 0.9, 0.5], "secondary", ol=0)], Y4)
MAT.update({"flame": [1.0, 0.62, 0.15], "earth": [0.46, 0.34, 0.2], "ash": [0.18, 0.16, 0.15]})
piece("camp_fire", [cyl([0, 0, 0], 1.3, 0.4, "rock_dk", n=7), cyl([0, 0, 0.3], 0.9, 0.2, "ash", n=7, ol=0),
                    box([0, 0, 0.5], [1.8, 0.35, 0.35], "dark_wood", ol=0, r=[0, 0, 40]), box([0, 0, 0.7], [1.8, 0.35, 0.35], "dark_wood", ol=0, r=[0, 0, -40]),
                    cone([0, 0, 0.6], 0.8, 2.4, "flame", n=5, ol=0)], 1)
piece("camp_stakes", [cyl([x * 1.1, 0.2 * ((x % 2) * 2 - 1), 0], 0.28, 3.2, "palisade", n=4, r=[0, 0, 0]) for x in range(-3, 4)] +
      [box([0, 0, 0.5], [7.6, 0.25, 0.25], "dark_wood", ol=0)], Y4)
piece("camp_earth", [box([0, 0, 0], [7.0, 2.4, 1.2], "earth"), box([0, 0.4, 1.2], [7.0, 1.2, 0.5], "earth", ol=0),
                     cyl([-2.6, -1.5, 0], 0.7, 1.9, "palisade", n=6), cyl([0, -1.5, 0], 0.7, 1.9, "palisade", n=6), cyl([2.6, -1.5, 0], 0.7, 1.9, "palisade", n=6)], Y4)
piece("camp_flag", [cyl([0, 0, 0], 0.28, 11, "dark_wood", n=6), box([-3.0, 0, 6.8], [6.0, 0.16, 3.8], "primary"), box([-3.0, 0, 8.6], [6.02, 0.18, 1.2], "secondary", ol=0)], 1)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 2 (2026-11-26, the main session's models): the native villages, the buccaneers' camp, the adobe
# houses, the tavern and the well, in place of gold cones and boxes. Thatch is "thatch_t": straw with the owner's colour
# as a lighter glaze than the tiles' (a thatched village still shows whose it is); cane and daub walls, door cloths in
# the owner's colour. Footprints stay inside campaign/ctown.gd PD.
MAT.update({"thatch_t": [1.0, 0.90, 0.66], "thatch_dk": [0.60, 0.48, 0.28], "cane": [0.82, 0.70, 0.48],
            "daub": [0.80, 0.68, 0.52], "adobe": [0.86, 0.72, 0.50], "board": [0.62, 0.47, 0.30]})
TINTS["thatch_t"] = 0.42
TH = "thatch_t"


def repiece(name, parts, yaws=None):
    """Replaces a piece defined above (or adds one): the same name, the new parts."""
    DEFS["pc_" + name] = parts
    for i in range(len(PIECES)):
        if PIECES[i][0] == name:
            if yaws is not None:
                PIECES[i] = (name, yaws)
            return
    PIECES.append((name, 8 if yaws is None else yaws))


def stadium(hl, hw, n=5, sc=1.0):
    """A house plan with rounded ends: half length hl along x, half width hw."""
    cx = hl - hw
    pts = []
    for i in range(n + 1):
        a = -math.pi / 2 + math.pi * i / n
        pts.append([(cx + hw * math.cos(a)) * sc, hw * math.sin(a) * sc])
    for i in range(n + 1):
        a = math.pi / 2 + math.pi * i / n
        pts.append([(-cx + hw * math.cos(a)) * sc, hw * math.sin(a) * sc])
    return pts


def thatch_hip(cx, cy, z, sx, sy, rise, ridge=0.5, over=0.55, along="x"):
    """A hipped thatch roof in two tiers (the skirt and the crown), its eave shadow, a dark ridge roll."""
    q = [box([cx, cy, z - 0.16], [sx + 2 * over - 0.1, sy + 2 * over - 0.1, 0.18], "shadow", ol=0)]
    r = 0 if along == "x" else 90
    a, b = (sx, sy) if along == "x" else (sy, sx)
    q.append(roof([cx, cy, z], [a + 2 * over, b + 2 * over, rise], TH, ridge=ridge, r=r))
    q.append(roof([cx, cy, z + rise * 0.34], [(a + 2 * over) * 0.80, (b + 2 * over) * 0.74, rise * 0.76], TH, ridge=ridge * 1.08, r=r))
    rl = (a + 2 * over) * 0.80 * ridge * 1.08
    if along == "x":
        q.append(box([cx, cy, z + rise * 1.06], [rl + 0.3, 0.28, 0.16], "thatch_dk", ol=0))
    else:
        q.append(box([cx, cy, z + rise * 1.06], [0.28, rl + 0.3, 0.16], "thatch_dk", ol=0))
    return q


def door_cloth(x, wall, w=0.9, h=1.6, m="primary"):
    """A doorway on a south wall: the dark opening, a wooden lintel, a cloth hung half across it."""
    return [box([x, wall - 0.02, 0], [w, 0.12, h], "shadow", ol=0), box([x, wall - 0.05, h], [w + 0.34, 0.14, 0.16], "dark_wood", ol=0),
            box([x - w * 0.22, wall - 0.07, h * 0.42], [w * 0.5, 0.06, h * 0.58], m, ol=0)]


def hut_round():
    """The bohio: a round cane wall, a conical thatch in two tiers over wide eaves, a topknot."""
    r, wall, rise = 2.0, 1.85, 2.9
    q = [cyl([0, 0, 0], r, wall, "cane", n=8)]
    q += door_cloth(0, -r * 0.924, 0.85, 1.5)
    q += [cyl([r * 0.93 * math.cos(math.radians(a)), r * 0.93 * math.sin(math.radians(a)), 0], 0.1, wall, "dark_wood", n=4, ol=0)
          for a in (225, 315, 180, 0)]
    q += [cyl([0, 0, wall - 0.14], r + 0.5, 0.16, "shadow", n=12, ol=0)]
    q += [cyl([0, 0, wall], r + 0.62, rise * 0.46, TH, n=12, rad2=(r + 0.62) * 0.58)]
    q += [cone([0, 0, wall + rise * 0.38], (r + 0.62) * 0.70, rise * 0.66, TH, n=12)]
    q += [cyl([0, 0, wall + rise * 0.40], (r + 0.62) * 0.71, 0.16, "primary", n=12, ol=0)]
    q += [cyl([0, 0, wall + rise * 1.0], 0.22, 0.40, "primary", n=6, ol=0)]
    return q


def hut_chief():
    """The caney: the chief's long house, a porch on posts across its front."""
    q = [box([0, 0.6, 0], [5.6, 4.0, 2.5], "cane"), box([0, 0.6, 0], [5.7, 4.1, 0.3], "dark_wood", ol=0)]
    q += thatch_hip(0, 0.6, 2.5, 5.6, 4.0, 3.1, ridge=0.5)
    q += door_cloth(0, -1.4, 1.1, 1.8)
    q += [box([x, -1.42, 1.0], [0.6, 0.08, 0.7], "shadow", ol=0) for x in (-1.8, 1.8)]
    q += [cyl([sx, -2.5, 0], 0.12, 1.7, "wood", n=5) for sx in (-2.3, 2.3)]
    q += [box([0, -2.0, 1.7], [5.4, 1.1, 0.16], TH)]
    q += [box([0, 0.6, 2.5 + 3.1 * 1.06 + 0.16], [3.0, 0.3, 0.14], "primary", ol=0)]
    q += [cyl([-2.9, -3.0, 0], 0.2, 2.8, "wood", n=5), box([-2.9, -3.12, 1.8], [0.5, 0.14, 0.5], "primary", ol=0),
          sph([-2.9, -3.0, 2.95], [0.3, 0.3, 0.26], "bone", n=5, ol=0)]
    return q


def palapa_new():
    """An open shelter: four posts, a thatch over a hammock and a bench."""
    q = [cyl([sx, sy, 0], 0.14, 2.1, "dark_wood", n=5) for sx in (-1.8, 1.8) for sy in (-1.4, 1.4)]
    q += [box([0, -1.4, 1.95], [3.8, 0.14, 0.14], "dark_wood", ol=0), box([0, 1.4, 1.95], [3.8, 0.14, 0.14], "dark_wood", ol=0)]
    q += thatch_hip(0, 0, 2.1, 3.9, 3.1, 2.1, ridge=0.42, over=0.5)
    q += [box([0.2, 0.2, 0.75], [2.9, 0.7, 0.1], "primary", ol=0, r=[0, 0, 8]), box([-0.9, -0.9, 0], [1.3, 0.5, 0.42], "board", ol=0)]
    return q


def maya_house_new():
    """The Maya na: an apsidal house of limed wattle on a low stone platform, a steep thatch with rounded ends."""
    hl, hw, rise = 2.5, 1.75, 3.1
    q = [poly_up(stadium(hl, hw, sc=1.14), 0, 0.34, "stone_lt"), poly_up(stadium(hl, hw), 0.34, 2.15, "whitewash")]
    q += [box([0, -hw - 0.0, 0.34], [0.9, 0.12, 1.5], "shadow", ol=0), box([0, -hw - 0.04, 1.84], [1.24, 0.14, 0.16], "dark_wood", ol=0),
          box([-0.2, -hw - 0.06, 1.0], [0.44, 0.06, 0.84], "primary", ol=0)]
    q += [poly_up(stadium(hl, hw, sc=1.24), 2.0, 2.16, "shadow", ol=0)]
    cx = hl - hw
    q += [roof([0, 0, 2.15], [2 * cx + 0.1, 2 * (hw + 0.5), rise], TH, ridge=1.0),
          cone([cx, 0, 2.15], hw + 0.5, rise, TH, n=12), cone([-cx, 0, 2.15], hw + 0.5, rise, TH, n=12),
          box([0, 0, 2.15 + rise - 0.1], [2 * cx + 0.9, 0.3, 0.2], "primary", ol=0)]
    return q


def longhouse_new():
    """The council house: a long cane hall under one thatch, two doors, a carved post by the main one."""
    q = [box([0, 0.3, 0], [10.2, 4.0, 2.3], "cane")]
    q += thatch_hip(0, 0.3, 2.3, 10.2, 4.0, 3.4, ridge=0.80, over=0.6)
    q += [box([0, 0.3, 2.3 + 3.4 * 1.06 + 0.16], [7.0, 0.3, 0.14], "primary", ol=0)]
    q += door_cloth(-2.4, -1.7, 1.0, 1.7) + door_cloth(2.6, -1.7, 0.9, 1.6, m="secondary")
    q += [cyl([-3.5, -2.5, 0], 0.24, 3.4, "wood", n=5), box([-3.5, -2.64, 2.0], [0.6, 0.14, 0.6], "primary", ol=0),
          box([-3.5, -2.64, 1.1], [0.6, 0.14, 0.3], "jade", ol=0), cone([-3.5, -2.5, 3.4], 0.3, 0.6, "accent", n=5, ol=0)]
    q += [box([x, 0.3, 2.3 + 3.4 * 1.0], [0.14, 1.5, 0.14], "dark_wood", ol=0, r=[0, 0, a]) for x, a in ((-4.3, 0), (4.3, 0))]
    return q


def stilt_house_new():
    """A shore house on posts: a plank floor, cane walls, a thatch, a ladder to the door."""
    q = [cyl([sx, sy, 0], 0.16, 2.0, "dark_wood", n=5) for sx in (-1.9, 0, 1.9) for sy in (-1.5, 1.5)]
    q += [box([0, 0, 1.9], [4.8, 3.9, 0.22], "board"), box([0, 0.15, 2.12], [3.9, 3.0, 1.8], "cane")]
    q += thatch_hip(0, 0.15, 3.92, 3.9, 3.0, 2.3, ridge=0.45, over=0.5)
    q += [box([0.3, -1.37, 2.12], [0.8, 0.12, 1.35], "shadow", ol=0), box([0.1, -1.41, 2.7], [0.4, 0.06, 0.75], "primary", ol=0),
          box([0.3, -2.3, 0.0], [0.7, 0.12, 2.5], "dark_wood", ol=0, r=[-32, 0, 0])]
    return q


def shack(kind):
    """A buccaneer's shack of ship's planks: a patched roof, a barrel by the door. kind 0: a palm thatch gable; 1: a lean-to
    of boards with a sailcloth patch and a stove pipe."""
    q = [box([0, 0.1, 0], [4.6, 3.6, 2.25], "wood"), box([0, 0.1, 0], [4.7, 3.7, 0.3], "dark_wood", ol=0)]
    q += [box([x, -1.72, 0.3], [0.07, 0.06, 1.95], "dark_wood", ol=0) for x in (-1.9, -1.2, 1.15, 1.9)]
    q += [box([-0.2, -1.72, 0], [0.95, 0.12, 1.7], "shadow", ol=0), box([1.5, -1.72, 1.0], [0.7, 0.1, 0.6], "dark_wood", ol=0)]
    if kind == 0:
        q += [box([0, 0.1, 2.1], [5.2, 4.3, 0.16], "shadow", ol=0), roof([0, 0.1, 2.25], [5.4, 4.5, 1.7], TH, ridge=1.0),
              roof([0, 0.1, 2.25 + 0.6], [5.5, 3.2, 1.25], TH, ridge=1.0), box([0, 0.1, 4.0], [5.6, 0.26, 0.14], "thatch_dk", ol=0)]
    else:
        q += [wedge_w(0, 0.1, 2.25, 5.3, 4.4, 1.3, "board"), box([0.9, -0.5, 2.9], [1.5, 1.4, 0.08], "sail_dark", ol=0, r=[0, 13.5, 0]),
              cyl([-1.6, 1.0, 3.2], 0.13, 1.2, "iron", n=5, ol=0)]
    q += [cyl([-1.7, -2.15, 0], 0.4, 0.85, "wood", n=7), cyl([-1.7, -2.15, 0.55], 0.42, 0.08, "iron", n=7, ol=0),
          box([-0.2, -1.8, 1.72], [1.3, 0.3, 0.1], "primary", ol=0)]
    return q


def wedge_w(cx, cy, z, sx, sy, rise, m):
    """A lean-to roof, high along the west side."""
    return part("wedge", [cx, cy, z], m, sz=[sx, sy, rise])


def tent_new():
    """A sailcloth ridge tent, its mouth to the front, a pennant on the pole."""
    q = [roof([0, 0, 0], [3.9, 4.4, 2.5], "sail", ridge=1.0, r=90)]
    q += [box([0, -1.97, 0], [1.3, 0.06, 1.45], "shadow", ol=0), box([-0.55, -2.0, 0], [0.5, 0.05, 1.3], "sail_dark", ol=0, r=[0, -14, 0])]
    q += [cyl([0, -1.95, 0], 0.07, 3.2, "dark_wood", n=4, ol=0), box([0.5, -1.95, 2.72], [1.0, 0.05, 0.42], "primary", ol=0)]
    q += [box([1.7, -1.6, 0], [0.7, 0.6, 0.55], "board"), cyl([-1.9, -1.5, 0], 0.32, 0.7, "wood", n=6)]
    return q


def adobe_new(W):
    """A flat-roofed adobe: a parapet, the roof beams' ends along the front, a ladder to the roof, a blanket aired on
    the wall."""
    q = [box([0, 0, 0], [5.2, 4.2, 2.7], W), box([0, 0, 0], [5.3, 4.3, 0.35], "plinth", ol=0),
         box([0, 0, 2.7], [5.36, 4.36, 0.34], W), box([0, 0, 3.0], [4.7, 3.7, 0.06], "dirt", ol=0)]
    q += [box([x, -2.22, 2.2], [0.16, 0.34, 0.16], "dark_wood", ol=0) for x in (-2.0, -1.2, -0.4, 0.4, 1.2, 2.0)]
    q += door("s", -1.0, -2.1, w=0.9, h=1.8, frame="dark_wood", m="primary")
    q += [panel("s", 1.2, -2.1, 1.0, 0.7, 0.8, "shadow"), box([1.2, -2.2, 0.92], [0.9, 0.12, 0.1], "dark_wood", ol=0)]
    q += [box([2.72, 0.5, 0], [0.1, 0.6, 3.2], "dark_wood", ol=0, r=[0, -9, 0]), box([-1.7, 1.2, 3.04], [1.3, 0.8, 0.08], "primary", ol=0)]
    q += [sph([2.0, -2.75, 0.0], [0.55, 0.55, 0.62], W, n=6), box([2.0, -3.02, 0], [0.3, 0.1, 0.3], "shadow", ol=0)]
    return q


def tavern_new():
    """The tavern: a stone ground floor, a jettied timber storey, a tile roof, the sign over the door, barrels, an outside
    stair."""
    q = [box([0, 0.2, 0], [8.0, 5.4, 2.8], "stone_lt"), box([0, 0.2, 0], [8.1, 5.5, 0.4], "plinth", ol=0),
         box([0, 0.05, 2.8], [8.5, 5.9, 2.5], "whitewash"), box([0, 0.05, 2.8], [8.6, 6.0, 0.22], "dark_wood", ol=0),
         box([0, 0.05, 5.12], [8.6, 6.0, 0.2], "dark_wood", ol=0)]
    q += [box([x, -2.92, 2.8], [0.16, 0.08, 2.5], "dark_wood", ol=0) for x in (-4.2, -2.1, 0.0, 2.1, 4.2)]
    q += tile_roof(0, 0.05, 5.3, 8.5, 5.9, 2.5, ridge=1.0)
    q += door("s", -0.6, -2.5, w=1.3, h=2.1, frame="dark_wood") + window("s", -2.9, -2.5, z=0.9, w=1.0, h=1.1) + window("s", 2.3, -2.5, z=0.9, w=1.0, h=1.1)
    q += [panel("s", x, -2.9, 3.55, 0.9, 1.1, "glass") for x in (-3.1, -1.05, 1.05, 3.1)]
    q += [box([1.0, -3.3, 2.3], [0.1, 1.0, 0.1], "iron", ol=0), box([1.0, -3.75, 1.5], [1.1, 0.1, 0.75], "primary", ol=0)]
    q += [cyl([3.2, -3.1, 0], 0.5, 1.0, "wood", n=7), cyl([3.2, -3.1, 0.62], 0.52, 0.09, "iron", n=7, ol=0), cyl([2.2, -3.2, 0], 0.42, 0.9, "wood", n=7)]
    q += [box([3.6, 2.0, 5.3], [0.9, 0.9, 3.4], "stone_lt"), box([3.6, 2.0, 8.7], [1.1, 1.1, 0.2], "stone", ol=0)]
    q += [part("wedge", [-4.75, 0.6, 0], "board", sz=[1.3, 3.6, 2.8], r=90), box([-4.75, -1.5, 2.6], [1.3, 0.9, 0.2], "board", ol=0)]
    return q


def well_new():
    q = [cyl([0, 0, 0], 1.15, 0.95, "stone", n=8), cyl([0, 0, 0.95], 0.85, 0.06, "shadow", n=8, ol=0),
         box([-1.0, 0, 0.9], [0.2, 0.2, 2.0], "dark_wood"), box([1.0, 0, 0.9], [0.2, 0.2, 2.0], "dark_wood"),
         cyl([-1.0, 0, 2.1], 0.13, 2.0, "wood", n=5, r=[0, 90, 0], ol=0)]
    q += [box([0, 0, 2.82], [2.7, 2.1, 0.12], "shadow", ol=0), roof([0, 0, 2.9], [2.9, 2.3, 1.1], RT, ridge=1.0)]
    return q


repiece("hut", hut_round())
repiece("hut_big", hut_chief())
repiece("palapa", palapa_new())
repiece("maya_house", maya_house_new())
repiece("longhouse", longhouse_new())
repiece("stilt_house", stilt_house_new())
repiece("shack_a", shack(0))
repiece("shack_b", shack(1))
repiece("tent", tent_new())
repiece("adobe_sa", adobe_new("adobe"))
repiece("adobe_wh", adobe_new("whitewash"))
repiece("tavern", tavern_new())
repiece("well", well_new())
for _n in ("hut", "hut_big", "palapa", "maya_house", "stilt_house", "shack_a", "shack_b", "adobe_sa", "adobe_wh"):
    ZEXP[_n] = 1.9
for _n in ("longhouse", "tent", "tavern"):
    ZEXP[_n] = 1.8
P2_NAMES = ["hut", "hut_big", "palapa", "maya_house", "longhouse", "stilt_house", "shack_a", "shack_b", "tent", "adobe_sa", "adobe_wh",
            "tavern", "well"]
# (end of the towns pass, piece 2)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 3 (2026-11-26, the main session's models): the fortifications, in the Spanish colonial manner
# instead of round towers under onion caps in the owner's colour. A work of the 1500s and 1600s in the Indies is low
# and thick: a battered scarp of coquina or limestone, a cordon where the terreplein begins, a parapet cut by
# embrasures, angle bastions with a garita (a domed sentry box) corbelled out at the salient, a gate that is a
# portal with pilasters, a pediment and a bell gable. The owner shows on flags, banners, the garitas' tiled domes
# and the arms over a gate, not on a hat. Footprints stay inside campaign/ctown.gd PD; the heights where a piece
# meets the drawn curtain (game/campaign/town_ring.gd SPEC) are the curtain's.
MAT.update({"coq_lt": [0.95, 0.90, 0.76], "coq_dk": [0.70, 0.62, 0.46]})
CQ, CL, CD = "coquina", "coq_lt", "coq_dk"


def wall_run(pts, t, t2, h, z0=0.0, m=CQ, closed=False, **k):
    """A wall along a polyline, t thick at its foot and t2 at its top (a batter on both faces)."""
    return part("wall", None, m, pts=[[round(p[0], 3), round(p[1], 3)] for p in pts], closed=closed, t=t, t2=t2, h=h, z0=z0, **k)


def flag(x, y, z, h=4.6, w=2.3, fh=1.4, m="primary"):
    """A flag on its pole (the foot at z); the cloth flies east, a pale band across it."""
    return [cyl([x, y, z], 0.13, h, "dark_wood", n=4, ol=0), box([x + w / 2 + 0.08, y, z + h - fh - 0.1], [w, 0.12, fh], m, ol=0),
            box([x + w / 2 + 0.08, y, z + h - fh * 0.66 - 0.1], [w + 0.02, 0.14, fh * 0.3], "secondary" if m == "primary" else "bone", ol=0)]


def garita(x, y, z, s=1.0, m=RT):
    """A sentry box at a salient: the corbel under it, the round box with its watch slits, a tiled dome, a ball; z its floor."""
    q = [cone([x, y, z + 0.06], 0.74 * s, 1.0 * s, CL, n=6, r=[180, 0, 0], ol=0), cyl([x, y, z], 0.62 * s, 1.7 * s, CL, n=6),
         cyl([x, y, z + 1.7 * s], 0.76 * s, 0.14 * s, CQ, n=6, ol=0), sph([x, y, z + 1.86 * s], [0.68 * s, 0.68 * s, 0.6 * s], m, n=6),
         sph([x, y, z + 2.52 * s], [0.13 * s, 0.13 * s, 0.15 * s], "gold", n=5, ol=0)]
    for a in (0, 90, 180, 270):
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
        q.append(box([x + 0.58 * s * ca, y + 0.58 * s * sa, z + 0.75 * s], [0.12, 0.26 * s, 0.6 * s], "shadow", r=a, ol=0))
    return q


def merlons(a, b, z, off, w=2.3, gap=0.75, d=0.85, h=0.95, m=CQ, ends=None):
    """Parapet blocks along a -> b, `off` to the left of the direction (negative: the right), embrasures between them
    and half an embrasure at each end (so two stretches meet in a whole one)."""
    ax, ay = a
    bx, by = b
    L = math.hypot(bx - ax, by - ay)
    ux, uy = (bx - ax) / L, (by - ay) / L
    nx, ny = -uy, ux
    ang = math.degrees(math.atan2(uy, ux))
    e = gap / 2 if ends is None else ends
    n = max(1, int(round((L - 2 * e + gap) / (w + gap))))
    ww = (L - 2 * e - gap * (n - 1)) / n
    q = []
    for i in range(n):
        s = e + ww / 2 + i * (ww + gap)
        q.append(box([ax + ux * s + nx * off, ay + uy * s + ny * off, z], [ww, d, h], m, r=ang))
    return q


def rim(x, y, z, r, n=8, d=0.55, h=0.85, m="stone", fill=0.62):
    """Merlons round a drum's rim (radius r at their outer face)."""
    q = []
    tw = 2 * r * math.tan(math.pi / n) * fill
    for i in range(n):
        a = 360.0 * i / n
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
        rr = (r - d / 2) * math.cos(math.pi / n)
        q.append(box([x + rr * ca, y + rr * sa, z], [d, tw, h], m, r=a))
    return q


def drum(x, y, z, r0, r1, h, m="stone_lt", cap="stone", n=8, mer=True):
    """A torreon: a battered drum, its cap band, merlons round the rim."""
    q = [cyl([x, y, z], r0, h, m, n=n, rad2=r1), cyl([x, y, z + h], r1 + 0.3, 0.6, cap, n=n)]
    if mer:
        q += rim(x, y, z + h + 0.6, r1 + 0.3, n=n, m=cap)
    return q


def arch2(x, wall, z, w, h, side=-1, m="shadow"):
    """An arched opening on the wall y = wall facing south (side -1) or north (1): w wide, springing at z + h."""
    return [box([x, wall + side * 0.02, z], [w, 0.1, h], m, ol=0), cyl([x, wall + (0.03 if side < 0 else 0.07), z + h], w / 2, 0.1, m, n=10, r=[90, 0, 0], ol=0)]


def shield(x, wall, z, side=-1, s=1.0, m="primary"):
    """The arms over a gate: a shield in the owner's colour on its stone field."""
    y = wall + side * 0.05
    return [box([x, y, z], [1.3 * s, 0.08, 1.5 * s], CL, ol=0), box([x, y + side * 0.04, z + 0.42 * s], [0.9 * s, 0.08, 0.9 * s], m, ol=0),
            box([x, y + side * 0.04, z + 0.16 * s], [0.5 * s, 0.08, 0.3 * s], m, ol=0)]


def gun(x, y, z, yaw, sc=0.8):
    """A gun on the terreplein (drawn at three quarters of the size asked: the kit's cannon is a siege piece)."""
    return use("cannon", [x, y, z], yaw, sc=sc * 0.74)


# ---- the level 2 wall's tower and gate (grey masonry: the drawn "stone" curtain, body 4.4, cap 5.1, merlons 5.95 m)
def torreon():
    """A drum tower standing a storey above the curtain: crenellated, a banner on its face, a flag."""
    q = drum(0, 0, 0, 2.95, 2.62, 6.6)
    q += [cyl([0, 0, 0], 3.05, 0.5, "stone", n=8, rad2=2.95, ol=0)]
    q += [box([0, -2.66, 2.9], [1.2, 0.1, 2.5], "primary", ol=0), box([0, -2.68, 5.3], [1.44, 0.12, 0.2], "dark_wood", ol=0)]
    q += [box([sx * 1.75, -1.95, 2.2], [0.14, 0.12, 0.9], "shadow", r=sx * 45, ol=0) for sx in (-1, 1)]
    q += flag(0, 0, 7.2, h=4.2, w=2.1, fh=1.3)
    return q


def gate_stone():
    """The gate of a walled town: a gatehouse a storey above the curtain, the arch, the arms over it, merlons and banners; both faces alike."""
    q = [box([0, 0, 0], [9.0, 4.4, 6.6], "stone_lt"), box([0, 0, 0], [9.2, 4.6, 0.5], "stone", ol=0), box([0, 0, 6.6], [9.5, 4.9, 0.6], "stone")]
    for side in (-1, 1):
        wy = side * 2.2
        q += arch2(0, wy, 0, 3.2, 2.5, side, "black")
        q += shield(0, wy, 4.5, side)
        q += [box([sx * 3.1, wy + side * 0.04, 2.6], [0.9, 0.1, 2.9], "primary", ol=0) for sx in (-1, 1)]
        q += [box([sx * 3.1, wy + side * 0.05, 5.4], [1.1, 0.12, 0.18], "dark_wood", ol=0) for sx in (-1, 1)]
    q += merlons((-4.75, 0), (4.75, 0), 7.2, 2.02, w=1.5, gap=0.8, d=0.8, h=0.85, m="stone", ends=0.0)
    q += merlons((-4.75, 0), (4.75, 0), 7.2, -2.02, w=1.5, gap=0.8, d=0.8, h=0.85, m="stone", ends=0.0)
    q += flag(0, 0, 7.2, h=4.4, w=2.2, fh=1.35)
    return q


# ---- the bastioned trace (coquina: the drawn "bast" curtain, body 3.6, cordon to 4.2 m)
BAST = [(-4.2, -3.2), (-0.6, -4.9), (7.4, 0.0), (-0.6, 4.9), (-4.2, 3.2)]


def _scaled(pts, s):
    cx = sum(p[0] for p in pts) / len(pts)
    cy = sum(p[1] for p in pts) / len(pts)
    return [(cx + (x - cx) * s, cy + (y - cy) * s) for x, y in pts]


def bastion(P=BAST, zc=3.6, guns=True, flagpole=True, sc=1.0):
    """An angle bastion, the salient towards +x: the battered scarp on its darker foot, the cordon, a parapet round its
    faces and flanks, guns on the terreplein, the garita at the salient, a flag at the gorge."""
    q = [poly_up(P, 0, zc, CQ, 1.0, 0.93), poly_up(P, 0, 0.6, CD, 1.035, 1.0, ol=0), poly_up(P, zc, zc + 0.26, CL, 0.955, 0.955, ol=0)]
    par = _scaled(P, 0.86)
    q.append(wall_run(par, 0.95, 0.8, 0.9, zc + 0.26, CQ))
    tip = _scaled(P, 0.93)[2]
    q += garita(tip[0] - 0.25, tip[1], zc + 0.26, 1.0 * sc)
    if guns:
        q += [gun(2.4, -1.7, zc + 0.05, -58, 0.72), gun(2.4, 1.7, zc + 0.05, 58, 0.72)]
    if flagpole:
        q += flag(-2.6, 0, zc, h=5.0, w=2.2, fh=1.35)
    return q


def gate_bast():
    """The town gate of a bastioned trace: the rampart pierced by an arch, a portal of pale stone with pilasters, the
    arms and a pediment, a bell gable over it, a garita at each end; both faces alike."""
    q = [wall_run([(-4.5, 0), (4.5, 0)], 5.2, 4.5, 3.6), wall_run([(-4.5, 0), (4.5, 0)], 5.34, 5.2, 0.6, 0, CD, ol=0),
         wall_run([(-4.5, 0), (4.5, 0)], 4.76, 4.76, 0.26, 3.6, CL, ol=0)]
    for side in (-1, 1):
        wy = side * 2.62
        q += [box([0, wy - side * 0.2, 0], [5.4, 0.5, 5.0], CL), box([0, wy - side * 0.16, 5.0], [5.9, 0.6, 0.3], CQ, ol=0)]
        q += arch2(0, wy + side * 0.06, 0, 2.6, 2.0, side, "black")
        q += [box([sx * 2.25, wy + side * 0.08, 0], [0.5, 0.14, 5.0], CQ, ol=0) for sx in (-1, 1)]
        q += shield(0, wy + side * 0.06, 3.55, side, 0.9)
        q += [roof([0, wy - side * 0.2, 5.3], [5.6, 0.5, 1.2], CL, ridge=0.0)]
    q += [box([0, 0, 3.86], [5.0, 4.6, 1.14], CL, ol=0)]
    q += [box([0, 0, 5.0], [1.6, 0.6, 2.7], CL), box([0, -0.32, 6.5], [0.62, 0.06, 0.85], "shadow", ol=0), box([0, 0.32, 6.5], [0.62, 0.06, 0.85], "shadow", ol=0),
          sph([0, -0.3, 6.95], [0.22, 0.12, 0.26], "bell", n=5, ol=0), sph([0, 0.3, 6.95], [0.22, 0.12, 0.26], "bell", n=5, ol=0), roof([0, 0, 7.7], [1.9, 0.8, 0.7], RT, ridge=1.0)]
    q += cross(0, 0, 8.35, h=0.9, w=0.5, t=0.12)
    q += garita(-3.9, 0, 3.86, 0.95) + garita(3.9, 0, 3.86, 0.95)
    return q


BALU = [(-5.0, -4.3), (0.4, -5.2), (8.4, 0.0), (0.4, 5.2), (-5.0, 4.3)]


def baluarte_new():
    """One of Campeche's baluartes: a broad bastion with its guns, a garita at the salient and at each shoulder, the ramp at the gorge."""
    zc = 4.4
    q = [poly_up(BALU, 0, zc, CQ, 1.0, 0.94), poly_up(BALU, 0, 0.6, CD, 1.03, 1.0, ol=0), poly_up(BALU, zc, zc + 0.28, CL, 0.962, 0.962, ol=0)]
    q.append(wall_run(_scaled(BALU, 0.88), 1.0, 0.85, 0.95, zc + 0.28, CQ))
    top = _scaled(BALU, 0.94)
    q += garita(top[2][0] - 0.3, 0, zc + 0.28, 1.1) + garita(top[1][0], top[1][1] + 0.35, zc + 0.28, 0.9) + garita(top[3][0], top[3][1] - 0.35, zc + 0.28, 0.9)
    q += [gun(3.2, -2.0, zc + 0.05, -57, 0.78), gun(3.2, 2.0, zc + 0.05, 57, 0.78), gun(-1.0, -3.0, zc + 0.05, -85, 0.78), gun(-1.0, 3.0, zc + 0.05, 85, 0.78)]
    q += [box([-2.6, 0, zc], [2.4, 2.2, 1.9], CL), box([-2.6, 0, zc + 1.9], [2.7, 2.5, 0.2], CQ, ol=0), box([-2.6, -1.12, zc], [0.8, 0.08, 1.4], "shadow", ol=0)]
    q += flag(-2.6, 0, zc + 2.1, h=4.2, w=2.3, fh=1.4)
    return q


# ---- forts
def fort_square(half=5.4, zc=3.8, br=3.5, keep=True, m=CQ):
    """A small square fort of four bastions: curtains between arrowhead bastions, a garita at each salient, a gate in
    the south curtain, the commandant's house with a tiled roof in the court, guns, the flag."""
    q = [box([0, 0, 0], [2 * half, 2 * half, zc], m), box([0, 0, 0], [2 * half + 0.16, 2 * half + 0.16, 0.6], CD, ol=0),
         box([0, 0, zc], [2 * half + 0.3, 2 * half + 0.3, 0.26], CL, ol=0)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            cx, cy = sx * half, sy * half
            d = [(cx - sx * br * 0.5, cy - sy * br * 0.5), (cx + sx * br * 0.55, cy - sy * br * 0.75), (cx + sx * br * 0.92, cy + sy * br * 0.92),
                 (cx - sx * br * 0.75, cy + sy * br * 0.55)]
            if sx * sy < 0:
                d = [d[0], d[3], d[2], d[1]]
            q += [poly_up(d, 0, zc, m, 1.0, 0.93), poly_up(d, 0, 0.6, CD, 1.04, 1.0, ol=0), poly_up(d, zc, zc + 0.26, CL, 0.96, 0.96, ol=0)]
            q.append(wall_run(_scaled(d, 0.84), 0.7, 0.6, 0.8, zc + 0.26, m, closed=True))
            tp = _scaled(d, 0.93)[2]
            q += garita(tp[0] - sx * 0.3, tp[1] - sy * 0.3, zc + 0.26, 0.85)
    for a, b, off in (((-half, -half), (half, -half), 0.42), ((half, half), (-half, half), 0.42), ((-half, half), (-half, -half), 0.42), ((half, -half), (half, half), 0.42)):
        q += merlons(a, b, zc + 0.26, off, w=1.7, gap=0.7, d=0.75, h=0.8, m=m, ends=2.9)
    q += arch2(0, -half - 0.02, 0, 2.2, 1.7, -1, "black") + shield(0, -half - 0.02, 2.75, -1, 0.7)
    q += [gun(-half + 1.2, -half + 1.0, zc + 0.05, -90, 0.7), gun(half - 1.2, -half + 1.0, zc + 0.05, -90, 0.7)]
    if keep:
        q += [box([0, 0.9, zc], [5.4, 3.6, 2.7], "whitewash"), box([0, -0.92, zc], [0.9, 0.08, 1.7], "dark_wood", ol=0)]
        q += [box([sx * 1.7, -0.92, zc + 0.9], [0.7, 0.08, 0.9], "dark_wood", ol=0) for sx in (-1, 1)]
        q += tile_roof(0, 0.9, zc + 2.7, 5.4, 3.6, 1.5, ridge=0.5)
        q += flag(-3.6, 2.6, zc + 0.26, h=6.4, w=2.6, fh=1.6)
    return q


def harbour_fort_new():
    """A harbour castle (Portobelo's San Jeronimo, Santiago; every West port's first fort): a low battery along the
    water with its embrasures and guns, a tower house behind it, garitas at the ends, on its rock."""
    q = [rock_slab(11.5, 0.9, -0.8, 11, n=12, jit=0.1, m="rock_dk")]
    q += [wall_run([(-6.6, -3.4), (6.6, -3.4), (6.6, 3.6), (-6.6, 3.6)], 2.6, 2.0, 3.4, 0.5, CQ, closed=True), box([0, 0.1, 0.5], [12.0, 6.0, 3.0], CQ, ol=0),
          wall_run([(-6.6, -3.4), (6.6, -3.4), (6.6, 3.6), (-6.6, 3.6)], 2.74, 2.6, 0.6, 0.5, CD, closed=True, ol=0),
          wall_run([(-6.6, -3.4), (6.6, -3.4), (6.6, 3.6), (-6.6, 3.6)], 2.3, 2.3, 0.26, 3.9, CL, closed=True, ol=0)]
    q += merlons((-7.3, -3.4), (7.3, -3.4), 4.16, -0.62, w=2.2, gap=0.85, d=0.8, h=0.85, ends=1.2)
    q += [gun(x, -2.4, 3.55, -90, 0.72) for x in (-3.05, 0.0, 3.05)]
    q += [box([0.8, 1.9, 3.5], [6.2, 3.6, 3.6], CL), box([0.8, 1.9, 7.1], [6.6, 4.0, 0.3], CQ, ol=0), box([0.8, 0.08, 3.5], [1.0, 0.08, 1.9], "dark_wood", ol=0)]
    q += [box([0.8 + sx * 2.0, 0.08, 5.0], [0.7, 0.08, 1.0], "dark_wood", ol=0) for sx in (-1, 1)]
    q += tile_roof(0.8, 1.9, 7.4, 6.2, 3.6, 1.7, ridge=0.5)
    q += garita(-7.0, -3.9, 4.16, 1.0) + garita(7.0, -3.9, 4.16, 1.0) + garita(-7.0, 4.1, 4.16, 0.9)
    q += arch2(0, 4.92, 0.5, 1.9, 1.5, 1, "black")
    q += flag(-4.6, 2.2, 3.5, h=7.6, w=2.6, fh=1.6)
    return q


def decap(parts, lantern=()):
    """A landmark as it stands, without its hats: every cone in the owner's colour goes; a small one (a garita's) gives
    way to a tiled dome and its ball, a tower's to merlons round the rim (a tower listed in `lantern`, by index among
    the cones, keeps a cupola: it carries a light)."""
    q = []
    k = 0
    for p in parts:
        if p.get("s") == "cone" and p.get("m") == "primary":
            x, y, z = p["p"]
            r = p["rad"]
            if r <= 1.5 or k in lantern:
                q += [sph([x, y, z + 0.02], [r * 0.82, r * 0.82, r * 0.72], RT, n=6 if r <= 1.5 else 8), sph([x, y, z + r * 0.74], [0.14, 0.14, 0.16], "gold", n=5, ol=0)]
            else:
                q += [cyl([x, y, z - 0.02], r * 0.98, 0.5, "stone", n=p.get("n", 8))] + rim(x, y, z + 0.48, r * 0.98, n=p.get("n", 8), m="stone")
            k += 1
        elif p.get("s") == "roof" and p.get("m") == "primary":
            q.append(dict(p, m=RT))
        elif p.get("m") == "water_dk":
            continue                    # (San Marcos's moat was a blue square under the fort)
        else:
            q.append(p)
    return q


def morro_new():
    """El Morro of Havana: the castle on its headland, the landward front of two bastions towards the town (south), the
    sea platform running out to the point with the light tower on it."""
    q = [rock_slab(17.5, 1.4, -1.2, 5, n=14, jit=0.16)]
    body = [(-9.5, -6.5), (9.5, -6.5), (7.0, 5.0), (0.0, 13.0), (-7.0, 5.0)]
    q += [poly_up(body, 0.8, 6.4, CQ, 1.0, 0.94), poly_up(body, 0.8, 1.6, CD, 1.025, 1.0, ol=0), poly_up(body, 6.4, 6.7, CL, 0.955, 0.955, ol=0)]
    q.append(wall_run(_scaled(body, 0.88), 0.9, 0.75, 0.9, 6.7, CQ, closed=True))
    for sx in (-1, 1):
        d = [(sx * 6.5, -6.0), (sx * 6.2, -9.2), (sx * 14.0, -11.5), (sx * 12.2, -3.6), (sx * 8.6, -3.0)]
        if sx < 0:
            d = d[::-1]
        q += [poly_up(d, 0.8, 5.6, CQ, 1.0, 0.93), poly_up(d, 0.8, 1.5, CD, 1.04, 1.0, ol=0), poly_up(d, 5.6, 5.86, CL, 0.96, 0.96, ol=0)]
        q.append(wall_run(_scaled(d, 0.85), 0.8, 0.7, 0.85, 5.86, CQ, closed=True))
        sal = [v for v in _scaled(d, 0.93) if abs(v[0]) > 12.0 and v[1] < -9.0][0]
        q += garita(sal[0] - sx * 0.35, sal[1] + 0.3, 5.86, 1.0)
        q += [gun(sx * 9.6, -8.6, 5.65, -90 + sx * 16, 0.8), gun(sx * 11.4, -6.4, 5.65, -90 + sx * 76, 0.8)]
    q += arch2(0, -6.52, 0.8, 2.6, 2.0, -1, "black") + shield(0, -6.5, 4.3, -1, 0.9)
    q += [box([0, -0.6, 6.4], [8.4, 5.6, 3.4], CL), box([0, -0.6, 9.8], [8.9, 6.1, 0.3], CQ, ol=0)]
    q += [box([x, -3.42, 7.0], [1.0, 0.08, 1.5], "dark_wood", ol=0) for x in (-2.6, 0.0, 2.6)]
    q += tile_roof(0, -0.6, 10.1, 8.4, 5.6, 2.0, ridge=0.55)
    q += garita(0.0, 12.2, 6.7, 1.05)
    q += [cyl([0, 7.4, 6.4], 2.0, 11.8, CL, n=8, rad2=1.5), cyl([0, 7.4, 18.2], 2.3, 0.6, CQ, n=8), cyl([0, 7.4, 18.8], 1.15, 2.2, "glass", n=8, ol=0),
          cyl([0, 7.4, 21.0], 1.5, 0.3, CQ, n=8, ol=0), sph([0, 7.4, 21.3], [1.3, 1.3, 1.15], RT, n=8), sph([0, 7.4, 22.5], [0.2, 0.2, 0.24], "gold", n=5, ol=0),
          box([0, 5.38, 9.4], [0.7, 0.08, 1.3], "shadow", ol=0), box([0, 5.52, 13.4], [0.6, 0.08, 1.1], "shadow", ol=0)]
    q += [gun(-3.2, 8.2, 6.5, 115, 0.8), gun(3.2, 8.2, 6.5, 65, 0.8), gun(-5.6, 3.4, 6.5, 160, 0.8), gun(5.6, 3.4, 6.5, 20, 0.8)]
    q += flag(-5.0, 2.6, 6.4, h=8.4, w=2.9, fh=1.8)
    return q


def fuerza_new():
    """La Real Fuerza of Havana: the old square castle with its four pointed bastions in the moat, and the round tower
    with the Giraldilla, the bronze weathervane, on its dome."""
    q = fort_square(half=5.6, zc=4.4, br=3.7, keep=False)
    q += [box([0.6, 0.6, 4.4], [6.4, 6.0, 2.9], CL), box([0.6, 0.6, 7.3], [6.9, 6.5, 0.3], CQ, ol=0), box([0.6, -2.42, 4.4], [1.0, 0.08, 1.8], "dark_wood", ol=0)]
    q += [box([0.6 + sx * 2.0, -2.42, 5.3], [0.7, 0.08, 1.0], "dark_wood", ol=0) for sx in (-1, 1)]
    q += tile_roof(0.6, 0.6, 7.6, 6.4, 6.0, 1.7, ridge=0.35)
    q += [cyl([-3.9, 3.9, 4.4], 1.5, 7.6, CL, n=8, rad2=1.3), cyl([-3.9, 3.9, 12.0], 1.6, 0.3, CQ, n=8, ol=0), sph([-3.9, 3.9, 12.3], [1.25, 1.25, 1.05], RT, n=8),
          cyl([-3.9, 3.9, 13.3], 0.1, 1.0, "gold", n=4, ol=0), box([-3.9, 3.9, 14.3], [0.3, 0.2, 0.9], "gold", ol=0), box([-3.72, 3.9, 14.75], [0.7, 0.1, 0.12], "gold", ol=0),
          box([-3.9, 2.52, 8.6], [0.5, 0.08, 1.0], "shadow", ol=0)]
    q += flag(3.6, 3.4, 4.66, h=7.4, w=2.7, fh=1.7)
    return q


def alcazar_new():
    """The Alcazar de Colon (Santo Domingo): the viceroy's palace of pale stone, two storeys, a loggia of five arches
    over five between the solid end blocks, a flat roof; the owner's cloths hang from the upper loggia."""
    q = []
    for sx in (-1, 1):
        q += [box([sx * 8.6, 0, 0], [5.2, 9.6, 8.2], CQ), box([sx * 8.6, 0, 0], [5.36, 9.76, 0.6], CD, ol=0), box([sx * 8.6, 0, 8.2], [5.6, 10.0, 0.5], CL), box([sx * 8.6, 0, 8.2], [4.9, 9.3, 0.52], "cobble", ol=0),
              box([sx * 8.6, 0, 4.0], [5.3, 9.7, 0.22], CL, ol=0)]
        for z in (1.2, 5.2):
            q += [box([sx * 8.6, -4.82, z], [0.9, 0.08, 1.6], "dark_wood", ol=0), box([sx * 8.6, 4.82, z], [0.9, 0.08, 1.6], "dark_wood", ol=0),
                  box([sx * 11.22, 0, z], [0.08, 0.9, 1.6], "dark_wood", ol=0)]
    q += [box([0, 0.3, 0], [12.2, 7.8, 8.0], CQ), box([0, 0.2, 8.0], [12.4, 8.9, 0.5], CL), box([0, 0.2, 8.0], [11.7, 8.2, 0.52], "cobble", ol=0)]
    for side, wy in ((-1, -3.9), (1, 4.3)):
        q += [box([0, wy, 0], [12.0, 0.5, 3.7], CL), box([0, wy, 3.7], [12.2, 0.7, 0.4], CQ, ol=0), box([0, wy, 4.1], [12.0, 0.5, 3.6], CL), box([0, wy, 7.7], [12.2, 0.7, 0.3], CQ, ol=0)]
        for i in range(5):
            x = -4.6 + 2.3 * i
            q += arch2(x, wy + side * 0.25, 0, 1.5, 1.9, side) + arch2(x, wy + side * 0.25, 4.1, 1.5, 1.8, side)
        if side < 0:
            q += [box([x, wy - 0.38, 4.2], [1.1, 0.08, 1.3], "primary", ol=0) for x in (-2.3, 0.0, 2.3)]
    q += flag(0, 0.3, 8.5, h=5.6, w=2.6, fh=1.6)
    return q


def lighthouse_new():
    """A harbour light of the Indies: a stout tapering tower of whitewashed stone with two bands in the owner's colour,
    the gallery, the lantern and its tiled cupola."""
    q = [cyl([0, 0, 0], 3.3, 1.6, "stone", n=8, rad2=3.0), cyl([0, 0, 1.6], 2.7, 16.0, "whitewash", n=8, rad2=1.75),
         cyl([0, 0, 5.6], 2.52, 2.2, "primary", n=8, rad2=2.39, ol=0), cyl([0, 0, 11.6], 2.17, 2.2, "primary", n=8, rad2=2.04, ol=0),
         cyl([0, 0, 17.6], 2.5, 0.5, "stone_lt", n=8), cyl([0, 0, 18.1], 1.3, 2.4, "glass", n=8, ol=0), cyl([0, 0, 20.5], 1.65, 0.3, "stone_lt", n=8, ol=0),
         sph([0, 0, 20.8], [1.45, 1.45, 1.25], RT, n=8), sph([0, 0, 22.1], [0.22, 0.22, 0.26], "gold", n=5, ol=0),
         box([0, -2.72, 1.6], [1.0, 0.08, 2.0], "dark_wood", ol=0), box([0, -2.3, 8.6], [0.5, 0.08, 1.0], "shadow", ol=0), box([0, -1.98, 14.4], [0.5, 0.08, 1.0], "shadow", ol=0)]
    q += [cyl([2.3 * math.cos(math.radians(a)), 2.3 * math.sin(math.radians(a)), 18.1], 0.07, 1.0, "dark_wood", n=4, ol=0) for a in range(0, 360, 45)]
    return q


repiece("stone_tower", torreon())
repiece("stone_gate", gate_stone())
repiece("bast_point", bastion())
repiece("bast_gate", gate_bast())
repiece("baluarte", baluarte_new())
DEFS["pc_fort_raw"] = fort_square()
repiece("fort", fort_square())
repiece("harbour_fort", harbour_fort_new())
repiece("morro", morro_new())
repiece("fuerza", fuerza_new())
repiece("alcazar", alcazar_new())
repiece("lighthouse", lighthouse_new())
for _n, _lan in (("morro_sj", (4,)), ("san_marcos", ()), ("ulua", ()), ("fort_charles", ()), ("rock_fort", ())):
    repiece(_n, decap(DEFS["pc_" + _n], _lan))
P3_NAMES = ["stone_tower", "stone_gate", "bast_point", "bast_gate", "baluarte", "fort", "harbour_fort", "morro", "fuerza", "alcazar", "lighthouse",
            "morro_sj", "san_marcos", "ulua", "fort_charles", "rock_fort"]
# (end of the towns pass, piece 3)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 4 (2026-11-26, the main session's models): Rome's towns, in place of boxes under flat red
# roofs, a box temple and a round tower under a cone. A town of Italy in the third century before our era: houses
# closed to the street round an atrium (the roof falls inward to its opening, the walls stuccoed over a dark red
# dado, shops and a tiled pentice on the street), a temple in the Tuscan manner (a high podium climbed from the
# front only, a deep porch of widely spaced columns, a low wide roof with terracotta figures on it), a basilica with
# its colonnade on the square, a watchtower with a timber gallery, walls of squared stone with square towers and an
# arched gate between two of them. The village's house is a thatched hut of wattle and daub. The owner shows on the
# tiles (the tile glaze of the kit), the gables of the temples, door cloths, shields over the gates and the
# standards (a cloth hung from a crossbar: a vexillum). Footprints stay inside campaign/ctown.gd PD; the wall
# pieces meet the drawn curtain of game/campaign/town_ring.gd ("stone" 4.4 / 5.1 / 5.95 m, "stone_hi" 6.0 / 6.8 /
# 7.7 m before the kit's height exaggeration) and stand above both.
MAT.update({"stucco": [0.94, 0.85, 0.66], "stucco_sh": [0.66, 0.57, 0.43], "dado": [0.60, 0.27, 0.19],
            "terracotta": [0.80, 0.46, 0.28]})
SQ = lambda a: [[-a, -a], [a, -a], [a, a], [-a, a]]


def column(x, y, z, h, r=0.34, m="marble", n=8):
    """A column: its base, the tapering shaft, a square capital; z its foot, h the whole height."""
    return [cyl([x, y, z], r * 1.3, 0.18, m, n=n, ol=0), cyl([x, y, z + 0.18], r, h - 0.46, m, n=n, rad2=r * 0.82),
            box([x, y, z + h - 0.28], [r * 2.8, r * 2.8, 0.28], m, ol=0)]


def vexillum(x, y, z, h=2.6, s=1.4, m="primary"):
    """A standard: a square cloth hung from a crossbar on a pole, a gilt fringe and point; the cloth faces south."""
    zc = z + h - 0.25
    return [cyl([x, y, z], 0.08, h, "dark_wood", n=4, ol=0), box([x, y, zc], [s + 0.2, 0.09, 0.09], "dark_wood", ol=0),
            box([x, y - 0.03, zc - s], [s, 0.07, s], m, ol=0), box([x, y - 0.04, zc - s - 0.14], [s, 0.08, 0.14], "gold", ol=0),
            sph([x, y, z + h], [0.13, 0.13, 0.17], "gold", n=5, ol=0)]


def brazier(x, y, z, s=1.0):
    return [cyl([x, y, z], 0.2 * s, 0.5 * s, "iron", n=6, rad2=0.26 * s, ol=0), cone([x, y, z + 0.5 * s], 0.22 * s, 0.5 * s, "flame", n=5, ol=0)]


def clipeus(x, wall, z, side=-1, r=0.6, m="primary"):
    """A round shield hung on the wall y = wall facing south (side -1) or north (1): the owner's colour, a gilt boss."""
    y0 = wall + (0.02 if side < 0 else 0.1)
    y1 = wall + (-0.06 if side < 0 else 0.18)
    return [cyl([x, y0, z], r, 0.1, m, n=10, r=[90, 0, 0], ol=0), cyl([x, y1, z], r * 0.34, 0.08, "gold", n=8, r=[90, 0, 0], ol=0)]


def atrium_roof(cx, cy, z, sx, sy, rise, hole=(1.25, 1.0), W="stucco", m=RT):
    """The roof of an atrium house: the outer walls carried up as a low parapet under a line of tiles, four tiled
    planes falling inward to the opening over the atrium (the compluvium), dark below; z the walls' top."""
    t = 0.26
    ix, iy = sx - 2 * t, sy - 2 * t
    hx, hy = hole
    dx, dy = (ix - hx) / 2, (iy - hy) / 2
    o = t / 2
    ring = [(cx - sx / 2 + o, cy - sy / 2 + o), (cx + sx / 2 - o, cy - sy / 2 + o), (cx + sx / 2 - o, cy + sy / 2 - o), (cx - sx / 2 + o, cy + sy / 2 - o)]
    q = [wall_run(ring, t, t, rise + 0.16, z0=z, m=W, closed=True),
         wall_run(ring, t + 0.14, t + 0.14, 0.12, z0=z + rise + 0.16, m=m, closed=True, ol=0)]
    q += [box([cx, cy, z], [ix, iy, 0.12], m, ol=0)]
    q += [part("wedge", [cx - ix / 2 + dx / 2, cy, z + 0.12], m, sz=[dx, iy, rise]),
          part("wedge", [cx + ix / 2 - dx / 2, cy, z + 0.12], m, sz=[dx, iy, rise], r=180),
          part("wedge", [cx, cy + iy / 2 - dy / 2, z + 0.12], m, sz=[dy, ix, rise], r=-90),
          part("wedge", [cx, cy - iy / 2 + dy / 2, z + 0.12], m, sz=[dy, ix, rise], r=90)]
    q += [box([cx, cy, z + 0.12], [hx, hy, 0.05], "shadow", ol=0)]
    return q


def domus():
    """The town house: a low block closed to the street round its atrium, a door between two shops under a tiled
    pentice on posts, an upper room over the back corner under its own tiles, small high windows."""
    W = "stucco"
    sx, sy, H, cy = 5.6, 4.1, 2.5, 0.45
    wall = cy - sy / 2
    q = [box([0, cy, 0], [sx, sy, H], W), box([0, cy, 0], [sx + 0.12, sy + 0.12, 0.6], "dado", ol=0)]
    q += atrium_roof(0, cy, H, sx, sy, 0.6, hole=(1.4, 1.1))
    ux, uy = sx / 2 - 1.3, cy + sy / 2 - 0.9
    q += [box([ux, uy, H], [2.6, 1.8, 1.9], W)] + tile_roof(ux, uy, H + 1.9, 2.6, 1.8, 0.6, ridge=1.0, over=0.25)
    q += [panel("s", ux, uy - 0.9, H + 0.95, 0.6, 0.6, "shadow"), panel("e", uy, ux + 1.3, H + 0.95, 0.6, 0.6, "shadow")]
    q += door("s", 0.0, wall, w=1.0, h=1.95, frame="stone_lt")
    for s in (-1, 1):
        q += [panel("s", s * 1.85, wall, 0.0, 1.4, 1.8, "shadow"), box([s * 1.85, wall - 0.12, 0], [1.4, 0.22, 0.6], "board", ol=0)]
    q += [box([0, wall - 0.45, 2.02], [sx + 0.2, 0.8, 0.1], "shadow", ol=0), part("wedge", [0, wall - 0.45, 2.1], RT, sz=[0.9, sx + 0.3, 0.5], r=-90)]
    q += [box([s * (sx / 2 + 0.02), wall - 0.8, 0], [0.14, 0.14, 2.1], "dark_wood", ol=0) for s in (-1, 1)]
    q += [panel("e", cy - 0.5, sx / 2, 1.55, 0.6, 0.45, "shadow"), panel("w", cy + 0.6, -sx / 2, 1.55, 0.6, 0.45, "shadow"),
          panel("w", cy - 0.8, -sx / 2, 1.55, 0.6, 0.45, "shadow"), panel("n", -1.3, cy + sy / 2, 1.55, 0.6, 0.45, "shadow")]
    q += door("n", -0.2, cy + sy / 2, w=0.85, h=1.8, frame="stone_lt")
    return q


def taberna():
    """A shop house of two storeys: the shops open to the street under a pentice, the dwelling over them behind a
    timber balcony, a low tiled gable."""
    W = "stucco"
    sx, sy, H, cy = 5.2, 3.5, 4.9, 0.55
    wall = cy - sy / 2
    q = [box([0, cy, 0], [sx, sy, H], W), box([0, cy, 0], [sx + 0.12, sy + 0.12, 0.6], "dado", ol=0)]
    q += tile_roof(0, cy, H, sx, sy, 1.0, ridge=1.0, over=0.4)
    for x in (-1.65, 0.0, 1.65):
        q += [panel("s", x, wall, 0.0, 1.25, 1.85, "shadow")]
    q += [box([x, wall - 0.12, 0], [1.25, 0.22, 0.6], "board", ol=0) for x in (-1.65, 1.65)]
    q += [box([0, wall - 0.45, 2.02], [sx + 0.2, 0.8, 0.1], "shadow", ol=0), part("wedge", [0, wall - 0.45, 2.1], RT, sz=[0.9, sx + 0.3, 0.45], r=-90)]
    q += [box([s * (sx / 2 + 0.02), wall - 0.8, 0], [0.14, 0.14, 2.1], "dark_wood", ol=0) for s in (-1, 1)]
    # the balcony of the upper floor and its shuttered openings
    q += [box([0, wall - 0.42, 2.75], [3.6, 0.8, 0.14], "balcony", ol=0), box([0, wall - 0.8, 2.89], [3.6, 0.1, 0.7], "balcony", ol=0)]
    q += [panel("s", x, wall, 2.9, 0.8, 1.5, "dark_wood") for x in (-0.9, 0.9)] + [panel("s", s * 2.05, wall, 3.3, 0.55, 0.8, "shadow") for s in (-1, 1)]
    for f, w2 in (("e", sx / 2), ("w", -sx / 2)):
        q += [panel(f, cy, w2, 3.3, 0.6, 0.8, "shadow"), panel(f, cy + 0.7, w2, 1.5, 0.5, 0.45, "shadow")]
    q += [panel("n", x, cy + sy / 2, 3.3, 0.6, 0.8, "shadow") for x in (-1.4, 1.4)] + door("n", 0.3, cy + sy / 2, w=0.85, h=1.8, frame="stone_lt")
    return q


def insula():
    """A tenement of a city: shops below, two floors of small windows over them, the lower wall painted dark red, a
    balcony along the first floor, a low hipped roof of tiles."""
    W = "stucco"
    sx, sy, H, cy = 5.4, 4.2, 6.3, 0.3
    wall = cy - sy / 2
    q = [box([0, cy, 0], [sx, sy, H], W), box([0, cy, 0], [sx + 0.1, sy + 0.1, 2.2], "dado", ol=0)]
    q += tile_roof(0, cy, H, sx, sy, 1.05, ridge=0.5, over=0.4)
    q += [panel("s", x, wall - 0.03, 0.0, 1.2, 1.8, "shadow") for x in (-1.75, 0.0, 1.75)]
    q += [box([0, wall - 0.4, 2.3], [sx + 0.1, 0.75, 0.14], "balcony", ol=0), box([0, wall - 0.75, 2.44], [sx + 0.1, 0.1, 0.65], "balcony", ol=0)]
    for z in (2.9, 4.7):
        q += [panel("s", x, wall, z, 0.6, 0.9, "shadow") for x in (-1.9, -0.65, 0.65, 1.9)]
        q += [panel("n", x, cy + sy / 2, z, 0.6, 0.9, "shadow") for x in (-1.6, 0.0, 1.6)]
        for f, w2 in (("e", sx / 2), ("w", -sx / 2)):
            q += [panel(f, cy + y, w2, z, 0.6, 0.9, "shadow") for y in (-1.0, 1.0)]
    q += [panel("e", cy, sx / 2 + 0.03, 0.0, 1.1, 1.8, "shadow")] + door("n", 0.0, cy + sy / 2 + 0.03, w=0.9, h=1.8, frame="stone_lt")
    return q


def casa():
    """The countryman's hut and a village's house: wattle and daub between posts on a stone footing under a deep
    thatch, a cloth in the door, a lean-to of boards at one end, storage jars by the door."""
    cx, cy, sx, sy, H = 0.3, 0.25, 3.6, 2.9, 2.1
    wall = cy - sy / 2
    q = [box([cx, cy, 0], [sx, sy, H], "daub"), box([cx, cy, 0], [sx + 0.12, sy + 0.12, 0.5], "plinth", ol=0)]
    q += thatch_hip(cx, cy, H, sx, sy, 2.1, ridge=0.5, over=0.5)
    q += door_cloth(cx - 0.5, wall, 0.9, 1.65)
    q += [panel("s", cx + 1.0, wall, 1.05, 0.5, 0.5, "shadow"), panel("e", cy + 0.1, cx + sx / 2, 1.05, 0.5, 0.5, "shadow"),
          panel("n", cx - 0.6, cy + sy / 2, 1.05, 0.5, 0.5, "shadow")]
    q += [box([cx + x, wall - 0.03, 0.5], [0.12, 0.08, H - 0.5], "dark_wood", ol=0) for x in (-sx / 2 + 0.06, 0.25, sx / 2 - 0.06)]
    q += [box([cx - sx / 2 - 0.5, cy + 0.2, 0], [1.0, 1.9, 1.3], "board"),
          part("wedge", [cx - sx / 2 - 0.53, cy + 0.2, 1.3], "thatch_dk", sz=[1.15, 2.1, 0.5], r=180)]
    q += [cyl([cx + 0.35, wall - 0.4, 0], 0.26, 0.6, "terracotta", n=6, rad2=0.19, ol=0), cyl([cx + 0.85, wall - 0.36, 0], 0.2, 0.45, "terracotta", n=6, rad2=0.15, ol=0)]
    return q


def tuscan_temple(w, d, pod=1.5, colh=4.3, cols=4, rows=2, doors=3, rise=1.45, over=0.6, cr=0.38, y0=0.0, stair=1.0, fires=True, figure=True):
    """A temple in the Tuscan manner, its front to the south: the podium (w wide, d deep, centred on y0) climbed by
    a stair between cheeks on the front only, a deep porch of widely spaced columns, the cella behind as wide as
    the porch, a low wide tiled roof with deep eaves, the gable in the owner's colour over the porch and at the
    back, terracotta and gilt figures on the roof."""
    yf, yb = y0 - d / 2, y0 + d / 2
    q = [box([0, y0, 0], [w, d, pod], "stone_lt"), box([0, y0, 0], [w + 0.2, d + 0.2, 0.28], "stone", ol=0),
         box([0, y0, pod - 0.16], [w + 0.2, d + 0.2, 0.16], "marble", ol=0)]
    sw = w * 0.56
    n = 5
    for i in range(n):
        q.append(box([0, yf - (i + 0.5) * stair / n, 0], [sw, stair / n + 0.02, pod * (n - i) / (n + 1)], "marble" if i % 2 == 0 else "plinth", ol=0))
    ck = (w - sw) / 2
    for s in (-1, 1):
        q.append(box([s * (sw / 2 + ck / 2), yf - stair / 2, 0], [ck, stair, pod * 0.72], "stone_lt"))
        if fires:
            q += brazier(s * (sw / 2 + ck / 2), yf - stair / 2, pod * 0.72, 1.1)
    bw = w - 0.8
    y_front, y_back = yf + 0.5, yb - 0.3
    porch = (y_back - y_front) * (0.46 if rows > 1 else 0.36)
    ycf = y_front + porch
    zt = pod + colh
    xs = [(-(cols - 1) / 2 + i) * (bw - 2 * cr - 0.1) / (cols - 1) for i in range(cols)]
    for k in range(rows):
        yy = y_front + (k * (porch - 0.9) / (rows - 1) if rows > 1 else 0.0)
        for x in xs:
            q += column(x, yy, pod, colh, cr)
    q += [box([0, (y_front + ycf) / 2, pod], [bw, porch + 2 * cr, 0.05], "plinth", ol=0)]
    q += [box([0, (ycf + y_back) / 2, pod], [bw, y_back - ycf, colh], "stucco"), box([0, (ycf + y_back) / 2, pod], [bw + 0.1, y_back - ycf + 0.1, 0.8], "dado", ol=0),
          panel("s", 0, ycf, pod, bw, colh, "stucco_sh", d=0.06)]
    dx = [0.0] if doors == 1 else [(-(doors - 1) / 2 + i) * bw * 0.31 for i in range(doors)]
    for i, x in enumerate(dx):
        big = doors == 1 or i == doors // 2
        dw, dh = (cr * 4.4, colh * 0.72) if big else (cr * 3.4, colh * 0.6)
        q += [panel("s", x, ycf - 0.04, pod, dw + 0.4, dh + 0.2, "stone_lt", d=0.06), panel("s", x, ycf - 0.06, pod, dw, dh, "dark_wood", d=0.1)]
    ye = (y_front - cr + y_back) / 2
    de = y_back - y_front + cr
    q += [box([0, ye, zt], [bw + 0.3, de + 0.3, 0.5], "marble"), box([0, ye, zt + 0.5], [bw + 0.3 + 2 * over - 0.2, de + 0.3 + 2 * over - 0.2, 0.14], "terracotta", ol=0)]
    zr = zt + 0.6
    rw, rd = bw + 0.3, de + 0.3
    q += tile_roof(0, ye, zr, rw, rd, rise, ridge=1.0, along="y", over=over)
    tw = (rw + 2 * over) * 0.84
    for side in (-1, 1):
        yg = ye + side * (rd / 2 + over)
        q.append(roof([0, yg + side * 0.03, zr + rise * 0.08], [0.14, tw, rise * 0.84], "primary", ridge=1.0, r=90, ol=0))
        q.append(box([0, yg - side * 0.2, zr - 0.06], [rw + 2 * over + 0.1, 0.5, 0.2], "marble", ol=0))
        q += [cyl([0, yg + side * 0.09 + (0.0 if side < 0 else 0.1), zr + rise * 0.36], rise * 0.17, 0.1, "gold", n=10, r=[90, 0, 0], ol=0)]
        q += [box([s * (rw / 2 + over - 0.25), yg - side * 0.25, zr + 0.1], [0.4, 0.4, 0.55], "terracotta", ol=0) for s in (-1, 1)]
    if figure:
        zf = zr + rise - 0.1
        yg = ye - (rd / 2 + over) + 0.45
        q += [box([0, yg, zf], [0.9, 0.5, 0.3], "terracotta", ol=0), cyl([0, yg, zf + 0.3], 0.2, 0.9, "gold", n=5, rad2=0.14, ol=0), sph([0, yg, zf + 1.3], [0.17, 0.17, 0.2], "gold", n=5, ol=0)]
    return q


def rome_temple():
    return tuscan_temple(10.6, 7.9, y0=0.35)


def capitolium():
    """The temple of Jupiter on the Capitol: the Tuscan temple at its largest, six columns across and three rows
    deep before three cellae, the four-horse chariot in gilt terracotta on the gable."""
    q = tuscan_temple(17.2, 15.0, pod=2.3, colh=5.8, cols=6, rows=3, doors=3, rise=2.1, over=0.9, cr=0.5, y0=0.95, stair=1.9, figure=False)
    zf = 2.3 + 5.8 + 0.6 + 2.1 - 0.15
    yg = 0.95 - 15.0 / 2 + 0.5 - 0.5 + 0.2 + 0.6
    q += [box([0, yg, zf], [2.6, 0.8, 0.3], "terracotta", ol=0), box([0, yg + 0.1, zf + 0.3], [0.9, 0.6, 0.7], "gold", ol=0),
          cyl([0, yg + 0.1, zf + 1.0], 0.2, 0.8, "gold", n=5, rad2=0.14, ol=0)]
    q += [box([x, yg - 0.1, zf + 0.3], [0.3, 0.7, 0.6], "gold", ol=0) for x in (-1.05, -0.62, 0.62, 1.05)]
    return q


def aedicula():
    """A village's shrine: a small temple, two columns before its door on a low podium, the altar and its fire in front."""
    q = tuscan_temple(4.0, 4.5, pod=0.8, colh=2.9, cols=2, rows=1, doors=1, rise=0.85, over=0.4, cr=0.3, y0=0.75, stair=0.6, fires=False, figure=False)
    q += [box([0, -2.8, 0], [1.0, 0.7, 0.75], "stone"), box([0, -2.8, 0.75], [1.14, 0.84, 0.12], "marble", ol=0)] + brazier(0, -2.8, 0.87, 0.8)
    return q


def basilica_hall():
    """The hall on a forum: a tall nave lit by a clerestory, a colonnade open to the square along its front under a
    lean-to of tiles, a closed aisle behind; gable ends east and west, a door in each."""
    W = "stucco"
    L, nw, nh, ad, ah = 11.4, 3.2, 6.2, 1.5, 3.3
    q = [box([0, 0, 0], [L, nw, nh], W)] + tile_roof(0, 0, nh, L, nw, 1.25, ridge=1.0, over=0.35)
    for i in range(6):
        x = -L / 2 + 1.3 + i * (L - 2.6) / 5
        q += [panel("s", x, -nw / 2, 4.7, 0.6, 0.85, "shadow"), panel("n", x, nw / 2, 4.7, 0.6, 0.85, "shadow")]
    # the closed aisle behind
    q += [box([0, nw / 2 + ad / 2, 0], [L, ad, ah], W), box([0, nw / 2 + ad / 2, 0], [L + 0.1, ad + 0.1, 0.7], "dado", ol=0),
          part("wedge", [0, nw / 2 + ad / 2 + 0.1, ah], RT, sz=[ad + 0.3, L + 0.5, 0.9], r=90)]
    q += [panel("n", x, nw / 2 + ad, 1.7, 0.55, 0.7, "shadow") for x in (-3.8, -1.3, 1.3, 3.8)]
    # the colonnade on the square
    yc = -nw / 2 - ad + 0.32
    q += [box([0, -nw / 2 - ad / 2, 0], [L + 0.2, ad + 0.3, 0.3], "stone_lt"), panel("s", 0, -nw / 2, 0.3, L, ah, "stucco_sh", d=0.06)]
    for i in range(7):
        q += column(-L / 2 + 0.5 + i * (L - 1.0) / 6, yc, 0.3, ah - 0.3, 0.3)
    q += [panel("s", x, -nw / 2 - 0.04, 0.3, 1.1, 2.3, "dark_wood", d=0.1) for x in (-3.3, 0.0, 3.3)]
    q += [box([0, yc, ah], [L + 0.1, 0.55, 0.35], "marble"), box([0, -nw / 2 - ad / 2 - 0.02, ah + 0.25], [L + 0.4, ad + 0.2, 0.12], "shadow", ol=0),
          part("wedge", [0, -nw / 2 - ad / 2 - 0.1, ah + 0.35], RT, sz=[ad + 0.35, L + 0.5, 0.85], r=-90)]
    for s, f in ((1, "e"), (-1, "w")):
        q += [panel(f, 0, s * L / 2, 0.0, 1.5, 2.9, "stone_lt", d=0.06), panel(f, 0, s * (L / 2 + 0.02), 0.0, 1.1, 2.6, "dark_wood", d=0.1),
              panel(f, 0, s * L / 2, 4.4, 0.9, 1.0, "shadow")]
    return q


def specula_raw():
    """A watchtower: squared stone, the door a storey up, a timber gallery round the upper room, a pyramid of tiles."""
    a, H = 1.9, 7.0
    q = [poly_up(SQ(a), 0, H, "stone_lt", sc0=1.07, sc1=0.95), poly_up(SQ(a), 0, 0.8, "stone", sc0=1.14, sc1=1.08, ol=0)]
    q += [box([0, 0, z], [2 * a * (1.07 - 0.12 * z / H) + 0.04, 2 * a * (1.07 - 0.12 * z / H) + 0.04, 0.1], "stone", ol=0) for z in (2.5, 4.8)]
    q += [panel("s", 0, -a * 1.0, 2.7, 0.8, 1.5, "shadow"), panel("e", 0, a * 0.99, 4.0, 0.3, 0.9, "shadow"),
          panel("w", 0, -a * 0.99, 4.0, 0.3, 0.9, "shadow"), panel("n", 0, a * 0.99, 4.0, 0.3, 0.9, "shadow")]
    g = 2.65
    q += [box([0, 0, H], [2 * g, 2 * g, 0.2], "dark_wood")]
    q += [box([sx * 1.5, sy * (a + 0.35), H - 0.9], [0.14, 0.14, 0.9], "dark_wood", ol=0) for sx in (-1, 1) for sy in (-1, 1)]
    q += [box([0, s * (g - 0.06), H + 0.2], [2 * g, 0.1, 0.75], "plank", ol=0) for s in (-1, 1)]
    q += [box([s * (g - 0.06), 0, H + 0.2], [0.1, 2 * g, 0.75], "plank", ol=0) for s in (-1, 1)]
    q += [box([sx * (g - 0.08), sy * (g - 0.08), H + 0.2], [0.16, 0.16, 2.5], "dark_wood", ol=0) for sx in (-1, 1) for sy in (-1, 1)]
    u = 1.6
    q += [box([0, 0, H + 0.2], [2 * u, 2 * u, 2.5], "stucco")]
    q += [panel("s", 0, -u, H + 0.9, 1.1, 1.3, "shadow"), panel("n", 0, u, H + 0.9, 1.1, 1.3, "shadow"),
          panel("e", 0, u, H + 0.9, 1.1, 1.3, "shadow"), panel("w", 0, -u, H + 0.9, 1.1, 1.3, "shadow")]
    q += [box([0, 0, H + 2.56], [2 * g + 0.5, 2 * g + 0.5, 0.16], "shadow", ol=0), cone([0, 0, H + 2.7], (g + 0.35) * 1.414, 1.7, RT, n=4)]
    q += brazier(g - 0.5, -(g - 0.5), H + 0.2, 0.9)
    return q


DEFS["specula_raw"] = specula_raw()


def specula():
    return [use("specula_raw", [0, 0, 0], 45)] + vexillum(0, 0, 7.0 + 2.7 + 1.6, h=2.3, s=1.3)


def rome_wall_tower():
    """A tower of the town wall: square, of squared stone, a storey above the curtain, crenellated, an arched
    window in every face, the standard on it."""
    a, H = 2.1, 7.6
    q = [box([0, 0, 0], [2 * a, 2 * a, H], "stone_lt"), box([0, 0, 0], [2 * a + 0.3, 2 * a + 0.3, 0.6], "stone", ol=0),
         box([0, 0, 3.1], [2 * a + 0.06, 2 * a + 0.06, 0.1], "stone", ol=0), box([0, 0, H], [2 * a + 0.5, 2 * a + 0.5, 0.5], "stone")]
    c = a + 0.25
    cs = [(-c, -c), (c, -c), (c, c), (-c, c)]
    for i in range(4):
        q += merlons(cs[i], cs[(i + 1) % 4], H + 0.5, 0.25, w=0.95, gap=0.6, d=0.5, h=0.85, m="stone", ends=0)
    DEFS["rome_tower_face"] = arch2(0, -a, 5.0, 0.9, 0.9, -1) + [box([0, -a - 0.02, 1.6], [0.26, 0.1, 1.0], "shadow", ol=0)]
    q += [use("rome_tower_face", [0, 0, 0], r) for r in (0, 90, 180, 270)]
    q += vexillum(0, 0, H + 0.5, h=3.0, s=1.4)
    return q


def rome_gate():
    """A town gate: an arched passage through a gatehouse between two square towers, the same on both faces; a
    gallery of small arches over the passage, the owner's shield over the arch, standards on the towers."""
    q = [box([0, 0, 0], [3.8, 3.6, 7.0], "stone_lt"), box([0, 0, 6.2], [3.86, 3.7, 0.12], "stone", ol=0), box([0, 0, 7.0], [3.9, 3.9, 0.45], "stone")]
    for side, wall in ((-1, -1.8), (1, 1.8)):
        q += arch2(0, wall, 0, 2.5, 2.7, side)
        q += [box([sx * 1.45, wall + side * 0.03, 0], [0.34, 0.1, 2.7], "stone", ol=0) for sx in (-1, 1)]
        q += clipeus(0, wall, 4.85, side, 0.6)
        q += arch2(-1.2, wall, 4.7, 0.55, 0.6, side) + arch2(1.2, wall, 4.7, 0.55, 0.6, side)
    q += merlons((-1.9, -1.95), (1.9, -1.95), 7.45, 0.25, w=0.9, gap=0.55, d=0.5, h=0.8, m="stone", ends=0)
    q += merlons((1.9, 1.95), (-1.9, 1.95), 7.45, 0.25, w=0.9, gap=0.55, d=0.5, h=0.8, m="stone", ends=0)
    for s in (-1, 1):
        cx, hw, hd, H = s * 3.1, 1.3, 2.2, 8.6
        q += [box([cx, 0, 0], [2 * hw, 2 * hd, H], "stone_lt"), box([cx, 0, 0], [2 * hw + 0.2, 2 * hd + 0.2, 0.6], "stone", ol=0),
              box([cx, 0, 3.1], [2 * hw + 0.06, 2 * hd + 0.06, 0.1], "stone", ol=0), box([cx, 0, H], [2 * hw + 0.3, 2 * hd + 0.3, 0.5], "stone")]
        cw, cd = hw + 0.15, hd + 0.15
        cs = [(cx - cw, -cd), (cx + cw, -cd), (cx + cw, cd), (cx - cw, cd)]
        for i in range(4):
            q += merlons(cs[i], cs[(i + 1) % 4], H + 0.5, 0.25, w=0.9, gap=0.55, d=0.5, h=0.85, m="stone", ends=0)
        for side, wall in ((-1, -hd), (1, hd)):
            q += arch2(cx, wall, 5.6, 0.7, 0.8, side) + [box([cx, wall + side * 0.02, 1.8], [0.24, 0.1, 0.9], "shadow", ol=0)]
        q += vexillum(cx, 0, H + 0.5, h=2.8, s=1.25)
    return q


repiece("roman_house", domus())
piece("roman_house_b", taberna())
piece("roman_house_c", insula())
repiece("hovel", casa())
repiece("temple", rome_temple(), Y4)
repiece("shrine", aedicula(), Y4)
repiece("basilica", basilica_hall(), Y4)
repiece("tower_rome", specula(), 1)
repiece("capitol", capitolium(), Y4)
piece("rome_tower", rome_wall_tower(), [0, 1])
piece("rome_gate", rome_gate(), 4)
ZEXP.update({"roman_house": 1.85, "roman_house_b": 1.8, "roman_house_c": 1.8, "hovel": 1.85})
P4_NAMES = ["roman_house", "roman_house_b", "roman_house_c", "hovel", "temple", "shrine", "basilica", "capitol", "tower_rome", "rome_tower", "rome_gate"]
# (end of the towns pass, piece 4)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 5 (2026-11-26, the main session's models): the other peoples of the Rome pack. A town is DRAWN
# in the manner of the people who founded it (CData.region_culture; TownPlan.SKIN exchanges the Italic set's names at
# draw time, the plan and its footprints are the Italic set's): the Greeks' cities (a Doric temple on its steps with
# the colonnade all round, a stoa, a round shrine, limewashed courtyard houses under low tiled gables), the Punic
# towns (cubic houses of several storeys with roof terraces and awnings, a walled sanctuary with a chapel under an
# Egyptian cornice and two pillars before it, a hall on piers) and the hill peoples' strongholds from Iberia to
# Illyria (timber and daub under steep thatch, round stone houses, a chief's hall with shields on its gable, a sacred
# enclosure of posts). Every piece stands inside the footprint of the Italic piece it is drawn for.
MAT.update({"lime": [0.97, 0.95, 0.88], "lime_sh": [0.68, 0.66, 0.60], "clay_roof": [0.86, 0.76, 0.60], "dry_stone": [0.66, 0.62, 0.55]})


def doric(x, y, z, h, r=0.36, m="marble", n=8):
    """A Doric column: no base, a strong taper, the cushion and the square slab of its capital."""
    return [cyl([x, y, z], r, h - 0.42, m, n=n, rad2=r * 0.76), cyl([x, y, z + h - 0.42], r * 0.8, 0.2, m, n=n, rad2=r * 1.25, ol=0),
            box([x, y, z + h - 0.22], [r * 2.7, r * 2.7, 0.22], m, ol=0)]


def crepis(L, W, z=0.0, n=3, tread=0.36, rise=0.3):
    """The stepped platform of a Greek temple: n steps all round, the top one L x W."""
    return [box([0, 0, z + rise * i], [L + 2 * tread * (n - 1 - i), W + 2 * tread * (n - 1 - i), rise], "marble" if i % 2 == 0 else "stone_lt") for i in range(n)]


def doric_temple(L=11.0, W=6.2, colh=3.7, nl=8, ns=4, rise=1.25, cr=0.36, band="primary"):
    """A Doric temple, its long side to the south and its door to the east: three steps all round, the colonnade
    all round the cella, the frieze banded in the owner's colour, low gables east and west in the owner's colour,
    gilt figures on the gables."""
    q = crepis(L, W)
    z0 = 0.9
    px, py = L / 2 - cr - 0.12, W / 2 - cr - 0.12
    for i in range(nl):
        x = -px + 2 * px * i / (nl - 1)
        q += doric(x, -py, z0, colh, cr) + doric(x, py, z0, colh, cr)
    for j in range(1, ns - 1):
        y = -py + 2 * py * j / (ns - 1)
        q += doric(-px, y, z0, colh, cr) + doric(px, y, z0, colh, cr)
    cl, cw = L - 3.6, W - 2.9
    q += [box([-0.3, 0, z0], [cl, cw, colh], "lime"), box([-0.3, 0, z0], [cl + 0.1, cw + 0.1, 0.5], "stone_lt", ol=0),
          panel("s", -0.3, -cw / 2, z0 + 0.5, cl, colh - 0.5, "lime_sh", d=0.05), panel("e", 0, -0.3 + cl / 2, z0, 1.5, colh * 0.75, "dark_wood", d=0.1)]
    zt = z0 + colh
    q += [box([0, 0, zt], [L, W, 0.3], "marble"), box([0, 0, zt + 0.3], [L + 0.04, W + 0.04, 0.26], band, ol=0), box([0, 0, zt + 0.56], [L + 0.3, W + 0.3, 0.16], "marble", ol=0)]
    zr = zt + 0.72
    q += tile_roof(0, 0, zr, L, W, rise, ridge=1.0, along="x", over=0.25)
    for s in (-1, 1):
        xg = s * (L / 2 + 0.25)
        q.append(roof([xg + s * 0.03, 0, zr + rise * 0.1], [0.14, (W + 0.5) * 0.84, rise * 0.8], "primary", ridge=1.0, ol=0))
        q += [sph([xg - s * 0.1, 0, zr + rise + 0.05], [0.2, 0.2, 0.34], "gold", n=5, ol=0)]
        q += [box([xg - s * 0.15, t * (W / 2 + 0.1), zr + 0.05], [0.3, 0.3, 0.45], "gold", ol=0) for t in (-1, 1)]
    return q


def tholos():
    """A round shrine: steps, a ring of columns round the cella, a frieze in the owner's colour, a cone of tiles."""
    q = [cyl([0, 0, 0.25 * i], 3.0 - 0.3 * i, 0.25, "marble" if i % 2 == 0 else "stone_lt", n=16) for i in range(3)]
    z0 = 0.75
    for i in range(10):
        a = math.radians(18 + 36 * i)
        q += doric(2.05 * math.cos(a), 2.05 * math.sin(a), z0, 3.0, 0.24)
    q += [cyl([0, 0, z0], 1.35, 3.0, "lime", n=12), box([0, -1.33, z0], [0.8, 0.1, 2.0], "dark_wood", ol=0)]
    zt = z0 + 3.0
    q += [cyl([0, 0, zt], 2.4, 0.26, "marble", n=16), cyl([0, 0, zt + 0.26], 2.42, 0.22, "primary", n=16, ol=0), cyl([0, 0, zt + 0.48], 2.55, 0.14, "marble", n=16, ol=0)]
    q += [cone([0, 0, zt + 0.62], 2.75, 1.35, RT, n=16), sph([0, 0, zt + 1.95], [0.2, 0.2, 0.3], "gold", n=5, ol=0)]
    return q


def stoa():
    """The colonnade on the market square: two steps, a row of columns along the front, shops behind in the shade,
    a long low roof of tiles; the frieze in the owner's colour."""
    L, D = 12.0, 5.2
    cy = 0.2
    q = [box([0, cy, 0], [L + 0.5, D + 0.5, 0.25], "stone_lt"), box([0, cy, 0.25], [L, D, 0.25], "marble")]
    z0, colh = 0.5, 3.5
    yf = cy - D / 2 + 0.4
    for i in range(9):
        q += doric(-L / 2 + 0.45 + i * (L - 0.9) / 8, yf, z0, colh, 0.3)
    yb = cy + D / 2
    q += [box([0, yb - 1.1, z0], [L, 2.2, colh], "lime"), panel("s", 0, yb - 2.2, z0, L, colh, "lime_sh", d=0.05)]
    q += [panel("s", -L / 2 + 1.3 + i * (L - 2.6) / 4, yb - 2.24, z0, 1.0, 2.1, "dark_wood", d=0.1) for i in range(5)]
    q += [box([s * (L / 2 - 0.15), cy, z0], [0.3, D, colh], "lime") for s in (-1, 1)]
    zt = z0 + colh
    q += [box([0, cy, zt], [L, D, 0.28], "marble"), box([0, cy, zt + 0.28], [L + 0.04, D + 0.04, 0.22], "primary", ol=0), box([0, cy, zt + 0.5], [L + 0.24, D + 0.24, 0.14], "marble", ol=0)]
    q += tile_roof(0, cy, zt + 0.64, L, D, 1.0, ridge=1.0, along="x", over=0.25)
    return q


def greek_house(two=False, shop=False):
    """A Greek house: limewashed wings on a stone footing round a court closed to the street, a porch on posts along
    the main wing, low tiled gables; `two` raises the side wing to two storeys, `shop` opens a workshop on the street."""
    W = "lime"
    Hm = 3.7
    q = [box([0, 1.2, 0], [5.4, 2.2, Hm], W), box([0, 1.2, 0], [5.5, 2.3, 0.5], "plinth", ol=0)]
    q += tile_roof(0, 1.2, Hm, 5.4, 2.2, 0.7, ridge=1.0, over=0.28)
    h2 = 3.4 if two else 2.15
    q += [box([-1.75, -0.95, 0], [1.9, 2.3, h2], W), box([-1.75, -0.95, 0], [2.0, 2.4, 0.5], "plinth", ol=0)]
    q += tile_roof(-1.75, -0.95, h2, 1.9, 2.3, 0.55, ridge=1.0, along="y", over=0.22)
    # the court: its wall and door on the street, the porch, the paving, jars and the house altar
    q += [box([0.95, -0.95, 0], [3.5, 2.3, 0.06], "cobble", ol=0)]
    q += [wall_run([(-0.8, -2.0), (2.6, -2.0), (2.6, 0.1)], 0.24, 0.24, 1.7, m=W)]
    q += [box([1.2, -2.14, 0], [1.2, 0.08, 1.62], "stone_lt", ol=0), box([1.2, -2.16, 0], [0.9, 0.1, 1.45], "dark_wood", ol=0)]
    q += [box([0.9, -0.28, 1.86], [3.3, 0.72, 0.1], "shadow", ol=0), part("wedge", [0.9, -0.3, 1.94], RT, sz=[0.8, 3.4, 0.4], r=-90)]
    q += [box([x, -0.62, 0], [0.13, 0.13, 1.94], "dark_wood", ol=0) for x in (-0.6, 0.9, 2.4)]
    q += [cyl([2.1, -1.5, 0], 0.26, 0.62, "terracotta", n=6, rad2=0.18, ol=0), cyl([1.7, -1.6, 0], 0.2, 0.46, "terracotta", n=6, rad2=0.14, ol=0),
          box([0.1, -1.3, 0], [0.5, 0.4, 0.6], "stone_lt", ol=0)]
    zw = Hm - 1.15
    q += [panel("s", x, 0.1, zw, 0.55, 0.65, "shadow") for x in (0.2, 1.7)] + [panel("n", x, 2.3, zw, 0.55, 0.65, "shadow") for x in (-1.5, 0.0, 1.5)]
    q += [panel("e", 1.2, 2.7, zw, 0.55, 0.65, "shadow"), panel("w", 1.2, -2.7, zw, 0.55, 0.65, "shadow"), panel("n", 1.0, 2.3, 0.0, 0.8, 1.7, "dark_wood")]
    if two:
        q += [panel("w", -0.95, -2.7, 2.2, 0.5, 0.65, "shadow"), panel("s", -1.75, -2.1, 2.2, 0.5, 0.65, "shadow")]
    if shop:
        q += [panel("s", -1.75, -2.1, 0.0, 1.3, 1.6, "shadow"), box([-1.75, -2.22, 0], [1.3, 0.2, 0.6], "board", ol=0),
              box([-1.75, -2.5, 1.75], [1.7, 0.7, 0.08], "primary", ol=0)]
    else:
        q += [panel("s", -1.75, -2.1, 1.15, 0.5, 0.5, "shadow")]
    return q


def RECT(hx, hy, cx=0.0, cy=0.0):
    return [[cx - hx, cy - hy], [cx + hx, cy - hy], [cx + hx, cy + hy], [cx - hx, cy + hy]]


def terrace(cx, cy, z, sx, sy, par=0.6, W="lime", awn=None, hut=True, jars=True):
    """A flat roof used as a terrace: the parapet, the clay floor, the stair hut, jars, an awning on four posts
    (awn: (dx, dy, w, d) from the centre; in the owner's colour)."""
    t = 0.22
    q = [box([cx, cy, z], [sx - 0.1, sy - 0.1, 0.08], "clay_roof", ol=0), wall_run(RECT(sx / 2 - t / 2, sy / 2 - t / 2, cx, cy), t, t, par, z0=z, m=W, closed=True)]
    if hut:
        q += [box([cx + sx / 2 - 0.85, cy + sy / 2 - 0.8, z], [1.3, 1.2, 1.5], W), box([cx + sx / 2 - 0.85, cy + sy / 2 - 0.8, z + 1.5], [1.42, 1.32, 0.1], "clay_roof", ol=0),
              box([cx + sx / 2 - 0.85, cy + sy / 2 - 1.42, z], [0.6, 0.08, 1.2], "shadow", ol=0)]
    if jars:
        q += [cyl([cx - sx / 2 + 0.6, cy + sy / 2 - 0.6, z + 0.08], 0.22, 0.5, "terracotta", n=6, rad2=0.15, ol=0)]
    if awn:
        ax, ay, aw, ad = cx + awn[0], cy + awn[1], awn[2], awn[3]
        q += [box([ax + sx_ * (aw / 2 - 0.06), ay + sy_ * (ad / 2 - 0.06), z], [0.1, 0.1, 1.55], "dark_wood", ol=0) for sx_ in (-1, 1) for sy_ in (-1, 1)]
        q += [box([ax, ay, z + 1.55], [aw + 0.2, ad + 0.2, 0.08], "primary")]
    return q


def punic_house(st=2, annex=1, sh=2.15):
    """A Punic house: cubes of limewashed brick, several storeys, flat roofs behind parapets used as terraces (an
    awning in the owner's colour, jars, the stair hut), a painted band under the parapet, few and small windows."""
    W = "lime"
    H = sh * st
    mx, msx, msy, cy = -0.85, 3.7, 3.9, 0.3
    q = [box([mx, cy, 0], [msx, msy, H], W), box([mx, cy, 0], [msx + 0.1, msy + 0.1, 0.55], "wall_ochre", ol=0), box([mx, cy, H - 0.42], [msx + 0.04, msy + 0.04, 0.2], "primary", ol=0)]
    q += terrace(mx, cy, H, msx, msy, awn=(-0.5, -0.7, 1.9, 1.6))
    wall = cy - msy / 2
    q += [panel("s", mx - 0.6, wall, 0, 1.24, 1.9, "stone_lt", d=0.06), panel("s", mx - 0.6, wall, 0, 0.9, 1.7, "dark_wood", d=0.12)]
    for k in range(st):
        z = sh * k + 1.05
        q += [panel("s", mx + 1.0, wall, z, 0.42, 0.55, "shadow")] + ([panel("s", mx - 0.6, wall, z, 0.42, 0.55, "shadow")] if k > 0 else [])
        q += [panel("w", cy + 0.4, mx - msx / 2, z, 0.42, 0.55, "shadow"), panel("n", mx, cy + msy / 2, z, 0.42, 0.55, "shadow")]
    if annex > 0:
        ax, asx, asy = 1.95, 1.9, 3.2
        ah = sh * annex
        acy = cy - 0.35
        q += [box([ax, acy, 0], [asx, asy, ah], W), box([ax, acy, 0], [asx + 0.1, asy + 0.1, 0.55], "wall_ochre", ol=0), box([ax, acy, ah - 0.42], [asx + 0.04, asy + 0.04, 0.2], "primary", ol=0)]
        q += terrace(ax, acy, ah, asx, asy, hut=False)
        q += [panel("s", ax, acy - asy / 2, 0, 0.8, 1.6, "shadow"), panel("e", acy, ax + asx / 2, 1.05, 0.42, 0.55, "shadow")]
        q += [panel("e", cy + 0.9, mx + msx / 2, ah + 1.0, 0.42, 0.55, "shadow")] if st > annex else []
    return q


def cavetto(cx, cy, z, hx, hy, h=0.55, m="lime"):
    """An Egyptian cornice: the wall top flaring outward under a flat band."""
    return [poly_up(RECT(hx, hy, cx, cy), z, z + h, m, sc0=1.0, sc1=1.0 + 0.5 / max(hx, hy)), box([cx, cy, z + h], [2 * hx + 1.0, 2 * hy + 1.0, 0.14], m, ol=0)]


def naiskos(cx, cy, z, w=3.6, d=2.8, h=3.8, pil=4.4):
    """A Punic chapel: a cube under an Egyptian cornice, a gilt sun over its door, the door hung in the owner's
    colour, two free pillars in the owner's colour with gilt heads before it."""
    q = [box([cx, cy, z], [w, d, h], "lime")] + cavetto(cx, cy, z + h, w / 2, d / 2)
    wall = cy - d / 2
    q += [panel("s", cx, wall, z, 1.5, h * 0.72, "stone_lt", d=0.06), panel("s", cx, wall - 0.02, z, 1.1, h * 0.66, "shadow", d=0.1),
          panel("s", cx - 0.28, wall - 0.05, z + h * 0.2, 0.5, h * 0.46, "primary", d=0.06)]
    q += [cyl([cx, wall + 0.02, z + h * 0.86], 0.3, 0.1, "gold", n=10, r=[90, 0, 0], ol=0), box([cx, wall - 0.05, z + h * 0.86 - 0.05], [1.5, 0.06, 0.1], "gold", ol=0)]
    for s_ in (-1, 1):
        px = cx + s_ * (w / 2 + 0.1)
        q += [cyl([px, wall - 0.9, z], 0.3, pil, "primary", n=8, rad2=0.22), cyl([px, wall - 0.9, z + pil], 0.36, 0.3, "gold", n=8, rad2=0.2, ol=0),
              box([px, wall - 0.9, z], [0.8, 0.8, 0.25], "stone_lt", ol=0)]
    return q


def punic_sanctuary():
    """A Punic sanctuary: a walled court, the gate between two pylons, the chapel at the back on its steps, the
    altar and its fire in the court, a row of votive stones, a portico along one wall."""
    hx, hy, cy = 6.1, 4.1, 0.1
    q = [box([0, cy, 0], [2 * hx, 2 * hy, 0.08], "sand", ol=0)]
    ring = [(-1.3, cy - hy), (-hx, cy - hy), (-hx, cy + hy), (hx, cy + hy), (hx, cy - hy), (1.3, cy - hy)]
    q += [wall_run(ring, 0.4, 0.34, 2.3, m="lime"), wall_run(ring, 0.5, 0.5, 0.5, m="wall_ochre", ol=0)]
    for s_ in (-1, 1):
        q += [box([s_ * 1.55, cy - hy, 0], [0.9, 0.8, 3.2], "lime")] + cavetto(s_ * 1.55, cy - hy, 3.2, 0.45, 0.4, h=0.4)
    q += [box([0, cy + hy - 2.3, 0.08 + 0.25 * i], [5.6 - 0.6 * i, 3.9 - 0.4 * i, 0.25], "stone_lt") for i in range(2)]
    q += naiskos(0, cy + hy - 2.0, 0.58)
    q += [box([0, cy - 1.3, 0.08], [1.3, 1.0, 0.8], "stone"), box([0, cy - 1.3, 0.88], [1.5, 1.2, 0.12], "stone_lt", ol=0)] + brazier(0, cy - 1.3, 1.0, 1.1)
    for i in range(5):
        x = 2.6 + 0.62 * i
        q += [box([x, cy - 2.6 + 0.25 * (i % 2), 0.08], [0.34, 0.2, 0.95 + 0.2 * (i % 3)], "stone_lt", ol=0)]
    q += [box([-hx + 1.1, cy + 0.2, 2.2], [1.9, 5.0, 0.12], "clay_roof"), box([-hx + 1.1, cy + 0.2, 2.08], [1.8, 4.9, 0.12], "shadow", ol=0)]
    q += [box([-hx + 1.95, cy + 0.2 + y, 0.08], [0.2, 0.2, 2.1], "lime", ol=0) for y in (-2.3, -0.75, 0.75, 2.3)]
    return q


def punic_shrine():
    """A small Punic shrine: the chapel on a step with its two pillars, votive stones beside it."""
    q = [box([0, 0.5, 0], [5.0, 4.2, 0.3], "stone_lt")] + naiskos(0, 1.0, 0.3, w=2.6, d=2.2, h=3.0, pil=3.4)
    for i in range(4):
        q += [box([-2.0 + 0.5 * (i % 2), -1.9 + 0.55 * i * 0.5, 0.3], [0.3, 0.18, 0.8 + 0.2 * (i % 2)], "stone_lt", ol=0)]
    q += [box([1.9, -1.5, 0.3], [0.7, 0.6, 0.6], "stone", ol=0)] + brazier(1.9, -1.5, 0.9, 0.8)
    return q


def punic_hall():
    """The hall on a Punic market: a long flat roofed block on square piers, the stalls between them under awnings
    in the owner's colour, a terrace with its parapet above."""
    L, D, H, cy = 11.6, 4.6, 4.0, 0.5
    q = [box([0, cy + 0.6, 0], [L, D - 1.2, H], "lime"), box([0, cy + 0.6, 0], [L + 0.1, D - 1.1, 0.55], "wall_ochre", ol=0)]
    yf = cy - D / 2 + 0.3
    q += [box([-L / 2 + 0.35 + i * (L - 0.7) / 6, yf, 0], [0.6, 0.6, H], "lime") for i in range(7)]
    q += [box([0, cy, H - 0.6], [L, D, 0.6], "lime"), box([0, cy, H - 0.42], [L + 0.04, D + 0.04, 0.2], "primary", ol=0), panel("s", 0, cy - D / 2 + 1.2, 0, L, H - 0.6, "lime_sh", d=0.05)]
    q += [panel("s", -L / 2 + 1.3 + i * (L - 2.6) / 5, cy - D / 2 + 1.16, 0, 1.0, 2.2, "shadow", d=0.1) for i in range(6)]
    q += [box([-L / 2 + 1.3 + i * (L - 2.6) / 5 * 2, yf - 0.75, 2.3], [1.5, 1.2, 0.08], "primary", ol=0) for i in range(3)]
    q += terrace(0, cy, H, L, D, awn=(-3.0, 0.3, 2.6, 2.0))
    return q


def gable_cross(x, y, z, along="x", s=1.0):
    """The crossed ends of a thatched roof's gable timbers."""
    rr = [0, 35, 0] if along == "y" else [35, 0, 0]
    r2 = [0, -35, 0] if along == "y" else [-35, 0, 0]
    return [box([x, y, z], [0.12, 0.12, 1.1 * s], "dark_wood", r=rr, ol=0), box([x, y, z], [0.12, 0.12, 1.1 * s], "dark_wood", r=r2, ol=0)]


def oppidum_house(long=False, granary=False):
    """A house of the hill peoples: posts and daub on a stone footing under a steep thatch that comes low, the door
    hung with the owner's cloth, a wattle fence and a woodpile; `granary` adds a store raised on posts."""
    sx, sy, H = (4.9, 3.0, 1.9) if long else (4.2, 3.2, 1.9)
    cx, cy = (0.0, 0.5) if not granary else (-0.6, 0.5)
    if granary:
        sx = 3.6
    wall = cy - sy / 2
    q = [box([cx, cy, 0], [sx, sy, H], "daub"), box([cx, cy, 0], [sx + 0.12, sy + 0.12, 0.45], "dry_stone", ol=0)]
    q += thatch_hip(cx, cy, H, sx, sy, 3.0, ridge=0.78, over=0.5)
    q += gable_cross(cx - sx * 0.39 - 0.3, cy, H + 3.0) + gable_cross(cx + sx * 0.39 + 0.3, cy, H + 3.0)
    q += door_cloth(cx, wall, 0.95, 1.6)
    q += [box([cx + x, wall - 0.03, 0.45], [0.13, 0.08, H - 0.45], "dark_wood", ol=0) for x in (-sx / 2 + 0.07, -sx / 4, sx / 4, sx / 2 - 0.07)]
    q += [box([cx + sx / 2 - 0.5, wall - 0.5, 0], [0.8, 0.45, 0.4], "board", ol=0)]
    q += [wall_run([(cx - sx / 2 - 0.4, wall - 0.1), (cx - sx / 2 - 0.4, wall - 1.3), (cx - 0.5, wall - 1.3)], 0.1, 0.1, 0.45, m="palisade")]
    if granary:
        gx, gy = 2.05, -0.4
        q += [box([gx + a, gy + b, 0], [0.16, 0.16, 1.2], "dark_wood", ol=0) for a in (-0.6, 0.6) for b in (-0.6, 0.6)]
        q += [box([gx, gy, 1.2], [1.6, 1.6, 1.3], "board")] + thatch_hip(gx, gy, 2.5, 1.6, 1.6, 1.5, ridge=0.2, over=0.3)
    return q


def round_house():
    """A round house of the hill forts: a dry stone wall, a tall cone of thatch, the owner's cloth in the door, a
    curved yard wall."""
    r, wall, rise = 2.1, 1.55, 3.4
    q = [cyl([0, 0.3, 0], r, wall, "dry_stone", n=10)]
    q += door_cloth(0, 0.3 - r * 0.95, 0.85, 1.4)
    q += [cyl([0, 0.3, wall - 0.14], r + 0.45, 0.16, "shadow", n=12, ol=0), cyl([0, 0.3, wall], r + 0.55, rise * 0.42, TH, n=12, rad2=(r + 0.55) * 0.6),
          cone([0, 0.3, wall + rise * 0.36], (r + 0.55) * 0.72, rise * 0.7, TH, n=12), cyl([0, 0.3, wall + rise * 0.98], 0.2, 0.3, "thatch_dk", n=6, ol=0)]
    arc = [(2.75 * math.cos(math.radians(a)), 0.3 + 2.4 * math.sin(math.radians(a))) for a in (200, 225, 250, 275, 300, 325)]
    q += [wall_run(arc, 0.3, 0.26, 0.7, m="dry_stone")]
    return q


def chief_hall():
    """The chief's hall: a great timber hall with its gable to the square. The steep thatch comes down over two low
    aisles; the gable wall is of planks hung with shields (the owner's among them) under crossed gable timbers;
    carved door posts, a standard with a gilt boar and the fire before the aisles."""
    sx, sy, H, cy, over, rise = 6.4, 7.0, 2.4, 0.45, 0.55, 4.2
    wall = cy - sy / 2
    q = [box([0, cy, 0], [sx, sy, H], "board"), box([0, cy, 0], [sx + 0.14, sy + 0.14, 0.5], "dry_stone", ol=0)]
    for s_ in (-1, 1):
        ax = s_ * (sx / 2 + 1.1)
        q += [box([ax, cy + 0.3, 0], [2.2, sy - 1.4, 1.5], "daub"), box([ax, cy + 0.3, 0], [2.3, sy - 1.3, 0.45], "dry_stone", ol=0),
              box([ax + s_ * 0.2, cy + 0.3, 1.36], [2.9, sy - 0.7, 0.14], "shadow", ol=0),
              part("wedge", [ax + s_ * 0.2, cy + 0.3, 1.5], TH, sz=[2.9, sy - 0.6, 1.0], r=0 if s_ > 0 else 180),
              panel("s", ax, cy + 0.3 - (sy - 1.4) / 2, 0.7, 0.5, 0.5, "shadow")]
    q += thatch_hip(0, cy, H, sx, sy, rise, ridge=1.0, over=over, along="y")
    yg = wall - over - 0.08
    gw, gh = (sx + 2 * over) * 0.86, rise * 0.86
    q += [roof([0, yg, H + 0.04], [0.14, gw, gh], "plank", ridge=1.0, r=90)]
    q += gable_cross(0, yg, H + rise, along="y", s=1.2)
    q += [panel("s", 0, wall, 0, 1.9, 2.2, "dark_wood", d=0.1), panel("s", 0, wall - 0.03, 0, 1.3, 1.95, "shadow", d=0.1)]
    q += [box([s_ * 1.05, wall - 0.14, 0], [0.26, 0.26, 2.4], "dark_wood", ol=0) for s_ in (-1, 1)]
    for x, z, m in ((-1.85, 0.62, "primary"), (0.0, 0.62, "bone"), (1.85, 0.62, "primary"), (-0.95, 1.7, "secondary"), (0.95, 1.7, "primary")):
        q += [cyl([x, yg - 0.03, H + z], 0.44, 0.1, m, n=8, r=[90, 0, 0], ol=0), cyl([x, yg - 0.12, H + z], 0.14, 0.08, "gold", n=6, r=[90, 0, 0], ol=0)]
    q += [cyl([0, yg - 0.03, H + 2.65], 0.3, 0.1, "gold", n=8, r=[90, 0, 0], ol=0)]
    q += [cyl([4.3, -3.3, 0], 0.08, 3.4, "dark_wood", n=4, ol=0), box([4.3, -3.3, 3.4], [0.9, 0.3, 0.45], "gold", ol=0), box([4.3, -3.33, 2.4], [0.7, 0.06, 0.9], "primary", ol=0)]
    q += [cyl([-4.3, -3.3, 0], 0.55, 0.22, "dry_stone", n=8, ol=0)] + brazier(-4.3, -3.3, 0.2, 1.2)
    return q


def nemeton():
    """A sacred enclosure: a ring of carved posts, two of them a gateway under a lintel, the standing stone in the
    middle with the offerings and the fire before it; the owner's cloth tied to the gateway."""
    q = [cyl([0, 0, 0], 3.1, 0.1, "mud", n=12, ol=0)]
    for i in range(9):
        a = math.radians(-90 + 40 * i + 20)
        hh = 2.6 if i not in (0, 8) else 3.2
        q += [cyl([2.7 * math.cos(a), 2.7 * math.sin(a), 0], 0.2, hh, "dark_wood", n=6, rad2=0.15), sph([2.7 * math.cos(a), 2.7 * math.sin(a), hh], [0.2, 0.2, 0.24], "bone", n=5, ol=0)]
    a0, a1 = math.radians(-70), math.radians(-110)
    q += [box([0, 2.7 * math.sin(a0), 3.2], [2.3, 0.26, 0.26], "dark_wood"), box([0.5, 2.7 * math.sin(a0) - 0.05, 2.3], [0.5, 0.06, 0.9], "primary", ol=0)]
    q += [poly_up(SQ(0.55), 0.1, 3.3, "dry_stone", sc0=1.0, sc1=0.55), box([0, -0.9, 0.1], [0.9, 0.5, 0.35], "dry_stone", ol=0), sph([0.2, -0.9, 0.5], [0.16, 0.16, 0.12], "gold", n=5, ol=0)]
    q += brazier(-1.2, -1.3, 0.1, 1.0)
    return q


def long_house():
    """The assembly house and store of a stronghold: a long house of planks raised on posts under one thatch, a
    ladder to its door, shields along the wall."""
    L, D, H, cy, z0 = 11.0, 3.8, 2.0, 0.4, 0.9
    q = [box([-L / 2 + 0.4 + i * (L - 0.8) / 7, cy + s_ * (D / 2 - 0.3), 0], [0.24, 0.24, z0], "dark_wood", ol=0) for i in range(8) for s_ in (-1, 1)]
    q += [box([0, cy, z0], [L, D, 0.2], "dark_wood"), box([0, cy, z0 + 0.2], [L - 0.3, D - 0.3, H], "board")]
    q += thatch_hip(0, cy, z0 + 0.2 + H, L - 0.3, D - 0.3, 3.2, ridge=0.86, over=0.55)
    q += gable_cross(-(L - 0.3 + 1.1) * 0.4 * 0.86 * 1.08 - 0.2, cy, z0 + 0.2 + H + 3.2) + gable_cross((L - 0.3 + 1.1) * 0.4 * 0.86 * 1.08 + 0.2, cy, z0 + 0.2 + H + 3.2)
    wall = cy - (D - 0.3) / 2
    q += [panel("s", 0, wall, z0 + 0.2, 1.2, 1.7, "shadow"), box([0, wall - 0.5, 0], [0.9, 1.0, 0.12], "plank", r=[-42, 0, 0], ol=0)]
    q += [cyl([x, wall + 0.02, z0 + 1.3], 0.38, 0.1, "primary" if i % 2 == 0 else "bone", n=8, r=[90, 0, 0], ol=0) for i, x in enumerate((-4.2, -2.8, 2.8, 4.2))]
    return q


repiece("greek_temple", [use("pc_gk_temple_l", [0, 0, 0], 0)], Y4)
DEFS["pc_gk_temple_l"] = doric_temple(14.6, 8.4, colh=4.6, nl=10, ns=6, rise=1.6, cr=0.42)
piece("gk_temple", doric_temple(), Y4)
piece("gk_shrine", tholos(), 1)
piece("gk_stoa", stoa(), Y4)
piece("gk_house", greek_house())
piece("gk_house_b", greek_house(shop=True))
piece("gk_house_c", greek_house(two=True))
piece("pu_temple", punic_sanctuary(), Y4)
piece("pu_shrine", punic_shrine(), Y4)
piece("pu_hall", punic_hall(), Y4)
piece("pu_house", punic_house(2, 1))
piece("pu_house_b", punic_house(2, 2))
piece("pu_house_c", punic_house(3, 2))
piece("ce_temple", chief_hall(), Y4)
piece("ce_shrine", nemeton(), 1)
piece("ce_hall", long_house(), Y4)
piece("ce_house", oppidum_house())
piece("ce_house_b", round_house())
piece("ce_house_c", oppidum_house(granary=True))
ZEXP.update({"gk_house": 1.8, "gk_house_b": 1.8, "gk_house_c": 1.8, "pu_house": 1.75, "pu_house_b": 1.7, "pu_house_c": 1.65,
             "ce_house": 1.85, "ce_house_b": 1.85, "ce_house_c": 1.85})
P5_NAMES = ["greek_temple", "gk_temple", "gk_shrine", "gk_stoa", "gk_house", "gk_house_b", "gk_house_c", "pu_temple", "pu_shrine", "pu_hall",
            "pu_house", "pu_house_b", "pu_house_c", "ce_temple", "ce_shrine", "ce_hall", "ce_house", "ce_house_b", "ce_house_c"]
# (end of the towns pass, piece 5)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 6 (2026-11-26, the main session's models): the great places of the Rome pack rebuilt in the
# manner of piece 5's sets. The Acropolis of Athens (the walled rock, the ramp to the gate building, the great temple
# with its colonnade to the town, the bronze goddess, the old temple with its porch of maidens), the Byrsa of Carthage
# (the citadel hill in two terraces, the great stair, the temple of Eshmun at the top), the round war harbour (the ring
# of ship sheds, the admiral's island and its tower, the channel and the chain towers) and Euryalus above Syracuse (the
# battery of five towers standing out before their curtain, the keep narrowing behind them to the rear tower).
def blob(n, rx, ry, jit, seed):
    """A closed outline: an ellipse with a fixed waver (the same every run)."""
    out = []
    for i in range(n):
        a = 2 * math.pi * i / n
        j = 1.0 + jit * math.sin(seed * 12.9898 + i * 78.233)
        out.append([rx * j * math.cos(a), ry * j * math.sin(a)])
    return out


def stair_s(cx, y0, y1, z0, z1, w, n=10, a="stone_lt", b="marble"):
    """A stair climbing north from (y0, z0) to (y1, z1): n treads as stacked blocks in two alternating stones."""
    d = (y1 - y0) / n
    return [box([cx, y0 + d * (i + 0.5), z0], [w, d + 0.02, (z1 - z0) * (i + 1) / n], a if i % 2 == 0 else b, ol=0 if i % 2 else 1) for i in range(n)]


def stair_x(x0, x1, cy, z0, z1, w, n=12, a="stone_lt", b="marble"):
    """A stair climbing from (x0, z0) to (x1, z1) along x: n treads as stacked blocks in two alternating stones."""
    d = (x1 - x0) / n
    return [box([x0 + d * (i + 0.5), cy, z0], [abs(d) + 0.02, w, (z1 - z0) * (i + 1) / n], a if i % 2 == 0 else b, ol=0 if i % 2 else 1) for i in range(n)]


def crenel_tower(x, y, z, s, h, m="stone_lt", cap="stone", band=None, r=0):
    """A square tower with a projecting cap and four corner merlons; `band` paints a stripe under the cap."""
    q = [box([x, y, z], [s, s, h], m, r=r), box([x, y, z + h], [s + 0.5, s + 0.5, 0.55], cap, r=r)]
    if band:
        q.append(box([x, y, z + h - 0.9], [s + 0.06, s + 0.06, 0.35], band, r=r, ol=0))
    c, sn = math.cos(math.radians(r)), math.sin(math.radians(r))
    e = s / 2 + 0.02
    for dx, dy in ((-e, -e), (e, -e), (-e, e), (e, e)):
        q.append(box([x + dx * c - dy * sn, y + dx * sn + dy * c, z + h + 0.55], [0.8, 0.8, 0.75], cap, r=r, ol=0))
    return q


def acropolis_new():
    """The Acropolis of Athens: the flat topped rock with its walls built up sheer, the stair along the south side to the
    gate building at the west end, the great temple along the south edge with its long colonnade to the town, the
    bronze goddess with her gilt spear before it, the old temple with its porch of maidens behind her."""
    base = blob(16, 15.2, 11.2, 0.07, 51)
    q = [poly_up(base, -1.0, 7.2, "rock", 1.08, 0.87), poly_up(base, 7.2, 8.5, "stone_lt", 0.87, 0.87), poly_up(base, 8.5, 8.66, "sand", 0.855, 0.855, ol=0)]
    zt = 8.66
    # the way up: a stair along the south flank from the east to the landing under the gate at the west end
    q += stair_x(4.0, -10.6, -11.5, 0.0, 8.5, 2.6, n=13) + [box([-12.0, -10.0, 0.0], [2.8, 5.6, 8.5], "stone_lt")]
    # the gate building at the west end: the hall, its columned wing to the south
    gx, gy = -10.4, -0.2
    q += [box([gx, gy, zt], [3.8, 5.6, 3.3], "marble")] + tile_roof(gx, gy, zt + 3.3, 3.8, 5.6, 1.05, ridge=1.0, along="x", over=0.25)
    q += [box([gx + 0.2, gy - 4.2, zt], [4.0, 2.6, 2.5], "marble"), panel("s", gx + 0.2, gy - 5.5, zt, 3.2, 2.1, "shadow", d=0.3),
          box([gx + 0.2, gy - 4.2, zt + 2.5], [4.3, 2.9, 0.3], "marble", ol=0)] + tile_roof(gx + 0.2, gy - 4.2, zt + 2.8, 4.2, 2.8, 0.65, ridge=1.0, along="x", over=0.15)
    for i in range(4):
        q += doric(gx - 1.2 + i * 0.95, gy - 5.65, zt, 2.5, 0.2)
    # the great temple
    q += [use("pc_parthenon", [3.7, -1.5, zt], 0)]
    # the old temple behind the goddess, its porch of maidens toward the town
    ex, ey = -6.0, 4.9
    q += [box([ex, ey, zt], [5.0, 3.0, 3.1], "marble")] + tile_roof(ex, ey, zt + 3.1, 5.0, 3.0, 0.9, ridge=1.0, along="x", over=0.2)
    px, py = ex + 0.9, ey - 2.2
    q += [box([px, py, zt], [2.4, 1.5, 0.6], "marble"), box([px, py, zt + 2.3], [2.6, 1.7, 0.3], "marble")]
    q += [cyl([px - 0.8 + 0.8 * i, py - 0.5, zt + 0.6], 0.17, 1.7, "stone_lt", n=6, ol=0) for i in range(3)]
    # the bronze goddess: her pedestal, the figure, the shield, the spear with its gilt point
    ax, ay = -6.4, -4.3
    q += [box([ax, ay, zt], [1.6, 1.6, 1.4], "marble"), cyl([ax, ay, zt + 1.4], 0.56, 3.0, "gold", n=6, rad2=0.36), sph([ax, ay, zt + 4.7], [0.36, 0.36, 0.4], "gold", n=5, ol=0),
          cyl([ax - 0.6, ay - 0.5, zt + 2.6], 0.7, 0.12, "gold", n=8, r=[90, 0, 0], ol=0), cyl([ax + 0.66, ay, zt + 1.4], 0.07, 5.2, "dark_wood", n=4, ol=0),
          cone([ax + 0.66, ay, zt + 6.6], 0.17, 0.6, "gold", n=4, ol=0)]
    # an altar with its fire at the east end
    q += [box([11.4, 0.6, zt], [1.3, 1.1, 0.8], "stone_lt")] + brazier(11.4, 0.6, zt + 0.8, 1.0)
    return q


def byrsa_new():
    """The Byrsa of Carthage: the citadel hill in two terraces behind limewashed walls with square towers, houses on
    the lower terrace, the great stair up the south side, and at the top the temple of Eshmun: a chapel under an
    Egyptian cornice with its two pillars in the owner's colour."""
    q = [poly_up(circle(16, 16.2, 0.04, 31), -0.6, 0.6, "sand", 1.04, 1.0, ol=0)]
    z1, z2 = 4.3, 8.3
    q += [cyl([0, 0, 0], 14.0, z1, "lime", n=16, rad2=13.3), cyl([0, 0, 0], 14.12, 0.8, "wall_ochre", n=16, ol=0),
          cyl([0, 0, z1], 13.6, 0.7, "lime", n=16), cyl([0, 0, z1], 12.9, 0.4, "sand", n=16, ol=0)]
    q += [cyl([0, 0, z1 + 0.4], 8.4, z2 - z1 - 0.4, "lime", n=14, rad2=8.0), cyl([0, 0, z2], 8.3, 0.6, "lime", n=14), cyl([0, 0, z2], 7.6, 0.34, "sand", n=14, ol=0)]
    for a0 in (205, 245, 295, 335, 25, 155):
        a = math.radians(a0)
        q += crenel_tower(13.7 * math.cos(a), 13.7 * math.sin(a), 0, 2.8, 6.6, m="lime", cap="lime", band="primary", r=a0)
    # the houses of the lower terrace: cubes with their terraces, some under an awning
    for k, a0 in enumerate((180, 215, 240, 300, 325, 0, 150, 30, 120, 60)):
        a = math.radians(a0)
        hx, hy, hh = 10.7 * math.cos(a), 10.7 * math.sin(a), 2.3 + 0.5 * (k % 3)
        q += [box([hx, hy, z1 + 0.4], [2.7, 2.7, hh], "lime", r=a0), box([hx, hy, z1 + 0.4 + hh - 0.5], [2.74, 2.74, 0.18], "primary", r=a0, ol=0),
              box([hx, hy, z1 + 0.4 + hh], [2.2, 2.2, 0.08], "clay_roof", r=a0, ol=0)]
        if k % 2 == 0:
            q += [box([hx, hy, z1 + 0.4 + hh + 1.2], [1.6, 1.4, 0.08], "primary", r=a0)] + \
                 [box([hx + sx_ * 0.7 * math.cos(a) - sy_ * 0.6 * math.sin(a), hy + sx_ * 0.7 * math.sin(a) + sy_ * 0.6 * math.cos(a), z1 + 0.4 + hh], [0.09, 0.09, 1.2], "dark_wood", ol=0)
                  for sx_ in (-1, 1) for sy_ in (-1, 1)]
    # the great stair, with fires at its foot
    q += stair_s(0, -16.6, -7.6, 0.0, z2 + 0.3, 5.0, n=12)
    for s_ in (-1, 1):
        q += [box([s_ * 3.1, -16.0, 0], [0.9, 0.9, 1.5], "lime")] + brazier(s_ * 3.1, -16.0, 1.5, 1.1)
    # the temple of Eshmun
    q += [box([0, 0.9, z2 + 0.34], [9.0, 7.0, 0.3], "stone_lt"), box([0, 1.1, z2 + 0.64], [7.6, 6.0, 0.3], "marble", ol=0)]
    q += naiskos(0, 1.4, z2 + 0.94, w=6.0, d=4.6, h=5.2, pil=6.2)
    q += [cyl([s_ * 5.6, -3.4, z2 + 0.34], 0.2, 1.6, "tree_g2", n=5, rad2=0.02, ol=0) for s_ in (-1, 1)]
    return q


def cothon_new():
    """The round war harbour of Carthage: the ring of ship sheds under tiled gables with columns at their mouths, the
    basin, the admiral's island with its own sheds and the tower from which the trumpet gave the orders, galleys on
    the water, the channel out to the south between two towers."""
    q = [cyl([0, 0, 0], 14.5, 1.0, "stone_lt", n=24), cyl([0, 0, 0.92], 11.3, 0.2, "water_dk", n=24, ol=0), box([0, -13.0, 0.93], [3.4, 4.8, 0.2], "water_dk", ol=0)]
    for k in range(13):
        a0 = -52 + k * (284 / 12.0)
        a = math.radians(a0)
        c, sn = math.cos(a), math.sin(a)
        q += [box([12.95 * c, 12.95 * sn, 1.0], [3.3, 4.4, 2.2], "lime", r=a0), roof([12.95 * c, 12.95 * sn, 3.2], [3.7, 4.8, 1.2], RT, ridge=1.0, r=a0)]
        q += [box([11.28 * c, 11.28 * sn, 1.0], [0.14, 3.7, 1.75], "shadow", r=a0, ol=0)]
        q += [cyl([11.2 * c - t * sn, 11.2 * sn + t * c, 1.0], 0.17, 2.2, "marble", n=6, ol=0) for t in (-1.95, 0.0, 1.95)]
    # the admiral's island
    q += [cyl([0, 0, 0.9], 4.5, 1.2, "stone_lt", n=14)]
    for a0 in (0, 60, 120, 180, 240, 300):
        a = math.radians(a0)
        q += [box([3.0 * math.cos(a), 3.0 * math.sin(a), 2.1], [2.3, 2.5, 1.6], "lime", r=a0), roof([3.0 * math.cos(a), 3.0 * math.sin(a), 3.7], [2.6, 2.8, 0.8], RT, ridge=1.0, r=a0)]
    q += [cyl([0, 0, 2.1], 1.35, 5.4, "lime", n=10, rad2=1.15), cyl([0, 0, 7.5], 1.75, 0.25, "dark_wood", n=10), cyl([0, 0, 7.75], 1.15, 1.3, "lime", n=10),
          cone([0, 0, 9.05], 1.6, 1.2, "primary", n=10), cyl([0, 0, 10.2], 0.07, 2.0, "dark_wood", n=4, ol=0), box([0.75, 0, 11.3], [1.4, 0.1, 0.8], "primary", ol=0)]
    q += [box([0, 7.9, 1.8], [1.3, 7.2, 0.22], "plank")] + [box([s_ * 0.6, 4.6 + 1.7 * i, 0.9], [0.14, 0.14, 0.95], "dark_wood", ol=0) for i in range(4) for s_ in (-1, 1)]
    # galleys on the water, their bows to the island
    for a0 in (35, 150, 205, 330):
        a = math.radians(a0)
        q += [part("poly", [7.9 * math.cos(a), 7.9 * math.sin(a), 0.0], "hull_dk", pts=hull_poly(5.6, 1.5), z0=1.12, z1=1.75, sc0=0.6, sc1=1.0, r=a0 + 180),
              box([7.9 * math.cos(a), 7.9 * math.sin(a), 1.75], [3.4, 0.5, 0.1], "primary", r=a0, ol=0)]
    # the channel's towers
    for s_ in (-1, 1):
        q += crenel_tower(s_ * 3.0, -13.6, 0, 2.2, 5.4, m="lime", cap="lime", band="primary")
    return q


def euryalus_new():
    """Euryalus, the fortress at the head of Syracuse's plateau: the battery of five towers that carried the catapults
    standing out before their curtain, the keep narrowing behind them to the rear tower, a gate tower on the flank,
    the standard."""
    q = [rock_slab(17.0, 1.2, -1.0, 41, n=12, jit=0.14, m="rock")]
    by = -4.6
    q += [box([0, by, 0.2], [23.6, 1.8, 4.2], "stone_lt"), box([0, by, 4.4], [23.9, 2.2, 0.45], "stone", ol=0)]
    q += [box([-9.4 + 2.35 * i, by - 0.95, 4.85], [1.1, 0.4, 0.6], "stone", ol=0) for i in range(9) if i % 2 == 1]
    for i, x in enumerate((-10.4, -5.2, 0.0, 5.2, 10.4)):
        ty = by - 1.7
        q += crenel_tower(x, ty, 0.2, 3.6, 7.4)
        q += [box([x, ty, 0.2], [3.9, 3.9, 1.2], "stone", ol=0), box([x, ty, 4.8], [3.68, 3.68, 0.3], "stone", ol=0),
              panel("s", x, ty - 1.8, 2.8, 0.45, 1.2, "shadow", d=0.06), panel("s", x, ty - 1.8, 5.6, 0.45, 1.0, "shadow", d=0.06)]
        if i in (1, 3):
            q += [box([x, ty, 8.15], [1.7, 0.3, 0.3], "dark_wood", ol=0), box([x, ty, 8.15], [0.2, 0.2, 1.9], "dark_wood", r=[0, 38, 0], ol=0)]
    keep = [(-11.6, by + 0.8), (-4.6, 8.6), (4.6, 8.6), (11.6, by + 0.8)]
    q += [poly_up([[-11.0, by + 0.8], [11.0, by + 0.8], [4.2, 8.2], [-4.2, 8.2]], 0.2, 0.6, "sand", 1.0, 1.0, ol=0),
          wall_run(keep, 1.5, 1.3, 4.0, z0=0.2, m="stone_lt"), wall_run(keep, 1.8, 1.8, 0.45, z0=4.2, m="stone", ol=0)]
    q += [box([0, 1.6, 0.6], [8.6, 3.0, 2.6], "lime")] + tile_roof(0, 1.6, 3.2, 8.6, 3.0, 0.9, ridge=1.0, along="x", over=0.25)
    q += crenel_tower(0, 9.4, 0.2, 4.2, 8.6)
    q += [cone([0, 9.4, 9.35], 2.6, 1.8, RT, n=4, r=45)]
    q += crenel_tower(12.9, 1.8, 0.2, 3.3, 5.9) + [panel("s", 12.9, 1.8 - 1.65, 0.2, 1.4, 2.3, "shadow", d=0.2)]
    q += flag(-2.6, 9.4, 8.8, h=4.2, w=2.2, fh=1.3)
    return q


DEFS["pc_parthenon"] = doric_temple(13.4, 6.6, colh=4.3, nl=9, ns=5, rise=1.4, cr=0.37)
repiece("acropolis", acropolis_new(), [0])
repiece("byrsa", byrsa_new(), [0])
repiece("cothon", cothon_new(), [0])
repiece("euryalus", euryalus_new(), [0])
P6_NAMES = ["acropolis", "byrsa", "cothon", "euryalus"]
# (end of the towns pass, piece 6)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 7 (2026-11-26, the main session's models): the ancient harbour. A harbour of the Rome pack drew
# the colonial warehouse, the same building again as its shed and the colonial lighthouse. Three pieces drawn in their
# place in every town of the pack (TownPlan.SKIN_PACK): the storehouse (a long buttressed hall on a raised floor), the
# ship sheds (two slips under tiled gables, galleys drawn up bow to the water) and the pharos (a square stage, an
# eight sided stage, a round top with the fire).
def horreum():
    """A storehouse of the ancient harbour: a long masonry hall on a raised floor, buttresses along both long walls,
    slits under the eaves, two wide doors on the quay side each with its loading ramp, a low tiled roof; jars and
    sacks stacked outside."""
    L, D, H, cy = 11.4, 5.2, 3.5, 0.5
    wall = cy - D / 2
    q = [box([0, cy, 0], [L, D, H], "stucco"), box([0, cy, 0], [L + 0.14, D + 0.14, 0.75], "stone_lt", ol=0)]
    step = (L - 0.7) / 6
    for i in range(7):
        x = -L / 2 + 0.35 + i * step
        q += [box([x, wall - 0.2, 0], [0.5, 0.42, H - 0.35], "stucco_sh"), box([x, cy + D / 2 + 0.2, 0], [0.5, 0.42, H - 0.35], "stucco_sh")]
    for i in range(6):
        x = -L / 2 + 0.35 + (i + 0.5) * step
        if i in (1, 4):
            q += [panel("s", x, wall, 0.75, 1.5, 2.25, "stone_lt", d=0.06), panel("s", x, wall, 0.75, 1.2, 2.05, "dark_wood", d=0.12),
                  part("wedge", [x, wall - 0.85, 0], "stone_lt", sz=[1.7, 1.4, 0.75], r=-90)]
        else:
            q += [panel("s", x, wall, H - 0.95, 0.7, 0.3, "shadow"), panel("n", x, cy + D / 2, H - 0.95, 0.7, 0.3, "shadow")]
    q += [panel("e", cy, L / 2, 0.75, 1.1, 1.9, "dark_wood"), panel("w", cy, -L / 2, H - 0.95, 0.7, 0.3, "shadow")]
    q += tile_roof(0, cy, H, L, D, 1.25, ridge=1.0, along="x", over=0.35)
    # the goods on the quay side: jars standing in a row, sacks
    q += [cyl([-0.9 + 0.5 * i, wall - 0.75, 0], 0.2, 0.75, "terracotta", n=6, rad2=0.1, ol=0) for i in range(4)]
    q += [box([4.9, wall - 0.7, 0], [0.9, 0.6, 0.4], "sail", ol=0), box([5.0, wall - 0.7, 0.4], [0.6, 0.5, 0.3], "sail", ol=0)]
    return q


def neosoikos():
    """The ship sheds: two slips side by side under two tiled gables, solid side walls, a row of piers between the
    slips, columns at the mouths, a galley drawn up in each with her bow and ram to the water."""
    L, bay, H, cy = 6.6, 3.3, 2.7, 0.3
    y0 = cy - L / 2
    half = bay + 0.2
    q = [box([0, cy, 0], [2 * half + 0.5, L, 0.14], "stone_lt", ol=0)]
    q += [box([s_ * half, cy, 0], [0.4, L, H], "lime") for s_ in (-1, 1)]
    q += [box([0, y0 + 0.3 + i * (L - 0.6) / 3, 0], [0.45, 0.45, H], "lime") for i in range(4)]
    q += [box([0, cy + L / 2 - 0.2, 0], [2 * half, 0.4, H], "lime")]
    for s_ in (-1, 1):
        bx = s_ * half / 2
        q += [box([bx, y0 + 0.5, 0.14], [bay - 0.3, 0.12, H - 0.3], "shadow", ol=0)]
        q += [part("poly", [bx, cy - 1.4, 0], "hull_dk", pts=hull_poly(6.0, 1.5), z0=0.3, z1=1.15, sc0=0.6, sc1=1.0, r=-90),
              box([bx, cy - 2.5, 1.15], [0.3, 3.0, 0.08], "primary", ol=0), box([bx, y0 - 1.15, 0.45], [0.22, 0.5, 0.22], "gold", ol=0)]
        q += tile_roof(bx, cy, H, bay + 0.25, L, 1.05, ridge=1.0, along="y", over=0.25)
    for x in (-half, 0.0, half):
        q += doric(x, y0 - 0.12, 0, H, 0.24)
    return q


def pharos():
    """The lighthouse of an ancient harbour: a square stage tapering upward on its platform, an eight sided stage, a
    round top with the fire; a stair to the door, slits up the stage, a band in the owner's colour."""
    q = [box([0, 0, 0], [6.2, 6.2, 0.8], "stone_lt")]
    q += stair_s(0, -3.5, -2.3, 0.0, 0.8, 1.6, n=3)
    q += [poly_up(SQ(2.3), 0.8, 7.0, "lime", 1.0, 0.84), box([0, 0, 7.0], [4.3, 4.3, 0.4], "stone_lt", ol=0),
          box([0, 0, 5.9], [4.02, 4.02, 0.3], "primary", ol=0)]
    q += [box([sx_ * 1.85, sy_ * 1.85, 7.4], [0.6, 0.6, 0.7], "stone_lt", ol=0) for sx_ in (-1, 1) for sy_ in (-1, 1)]
    q += [panel("s", 0, -2.3, 0.8, 1.0, 1.9, "shadow", d=0.3), panel("s", 0, -2.1, 3.6, 0.35, 0.9, "shadow", d=0.3), panel("s", 0, -2.0, 5.0, 0.35, 0.7, "shadow", d=0.3)]
    q += [cyl([0, 0, 7.4], 1.5, 3.8, "lime", n=8, rad2=1.3), cyl([0, 0, 11.2], 1.65, 0.35, "stone_lt", n=8, ol=0)]
    q += [cyl([0, 0, 11.55], 0.9, 1.7, "lime", n=10), cyl([0, 0, 13.25], 1.15, 0.3, "stone_lt", n=10, ol=0)]
    q += brazier(0, 0, 13.55, 1.7)
    return q


piece("horreum", horreum())
piece("neosoikos", neosoikos())
piece("pharos", pharos(), 1)
P7_NAMES = ["horreum", "neosoikos", "pharos"]
# (end of the towns pass, piece 7)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 8 (2026-11-26, the main session's models): the walls of the founding peoples. Every town of the
# Rome pack stood behind the Roman tower and gate, whoever founded it. A tower and a gate for each of the other three
# manners, on the Roman pieces' footprints (TownPlan.SKIN exchanges rome_tower and rome_gate): the Greek tower of
# squared limestone with a shuttered chamber under a tiled roof and the gate under a gable between two such towers;
# the Punic tower of limewashed brick on an ochre footing, battered, under an Egyptian cornice with rounded merlons,
# and the gate with a gilt sun over a tall doorway; the hill peoples' tower, a timber stage under thatch on a base of
# dry stone laced with beams, and the gate, plank doors between two rampart heads under a thatched fighting stage.
MAT.update({"poros": [0.90, 0.83, 0.66], "poros_sh": [0.68, 0.61, 0.47]})


def round_merlons(a, b, z, n, rad=0.5, t=0.36, m="lime", turn=0):
    """Rounded merlons (the Punic manner) along a -> b: n half discs standing on the parapet at z. `turn` 90 for a
    parapet that runs along y."""
    ax, ay = a
    bx, by = b
    return [cyl([ax + (bx - ax) * (i + 0.5) / n, ay + (by - ay) * (i + 0.5) / n, z], rad, t, m, n=10, r=[90, 0, turn], ol=0) for i in range(n)]


def batter(cx, cy, hx, hy, z0, z1, m, sc=0.92):
    """A block whose walls lean inward as they rise."""
    return part("poly", [cx, cy, 0], m, pts=RECT(hx, hy), z0=z0, z1=z1, sc0=1.0, sc1=sc)


def beam_ends(x0, x1, wall, zs, n, side=-1):
    """The timber lacing of a hill fort's rampart: rows of beam ends in a face of dry stone (side -1 the south face)."""
    return [box([x0 + (x1 - x0) * (i + 0.5) / n, wall + side * 0.03, z], [0.26, 0.12, 0.26], "dark_wood", ol=0) for z in zs for i in range(n)]


def gk_window(f, x, wall, z, w=0.7, h=0.95):
    """A chamber window with its two shutters thrown open."""
    return [panel(f, x, wall, z, w, h, "shadow")] + [panel(f, x + s2 * (w / 2 + 0.17), wall, z, 0.3, h, "plank", d=0.07) for s2 in (-1, 1)]


def gk_wall_tower():
    """A tower of a Greek town wall: squared limestone in drafted courses, a chamber above the curtain with shuttered
    windows for the engines, a pyramid of tiles."""
    a, H, ch = 2.1, 6.3, 2.1
    q = [box([0, 0, 0], [2 * a, 2 * a, H], "poros"), box([0, 0, 0], [2 * a + 0.3, 2 * a + 0.3, 0.55], "poros_sh", ol=0)]
    q += [box([0, 0, z], [2 * a + 0.05, 2 * a + 0.05, 0.07], "poros_sh", ol=0) for z in (1.5, 2.45, 3.4, 4.35, 5.3)]
    q += [box([0, 0, H], [2 * a + 0.36, 2 * a + 0.36, 0.28], "poros_sh"), box([0, 0, H + 0.28], [2 * a + 0.1, 2 * a + 0.1, ch], "poros")]
    w = a + 0.05
    DEFS["gk_tower_face"] = gk_window("s", -0.95, -w, H + 0.85) + gk_window("s", 0.95, -w, H + 0.85) + [box([0, -a - 0.02, 2.6], [0.22, 0.1, 1.0], "shadow", ol=0)]
    q += [use("gk_tower_face", [0, 0, 0], r) for r in (0, 90, 180, 270)]
    top = H + 0.28 + ch
    q += [box([0, 0, top], [2 * a + 0.8, 2 * a + 0.8, 0.14], "shadow", ol=0), cone([0, 0, top + 0.14], (a + 0.5) * 1.414, 1.55, RT, n=4),
          cyl([0, 0, top + 1.55], 0.17, 0.4, "gold", n=6, ol=0)]
    return q


def gk_town_gate():
    """A Greek town gate: a doorway under a stone lintel, the owner's shield over it, a tiled gable across the passage,
    between two towers with shuttered chambers under hipped roofs; the same on both faces."""
    q = [box([0, 0, 0], [3.8, 3.4, 5.9], "poros"), box([0, 0, 5.9], [3.9, 3.7, 0.3], "poros_sh")]
    for side, wall in ((-1, -1.7), (1, 1.7)):
        f = "s" if side < 0 else "n"
        q += [panel(f, 0, wall, 0, 2.3, 3.1, "shadow", d=0.25)]
        q += [box([sx * 1.4, wall + side * 0.06, 0], [0.42, 0.14, 3.1], "poros_sh", ol=0) for sx in (-1, 1)]
        q += [box([0, wall + side * 0.06, 3.1], [3.5, 0.16, 0.42], "poros_sh", ol=0)]
        q += clipeus(0, wall, 4.6, side, 0.62)
    q += tile_roof(0, 0, 6.2, 3.8, 3.9, 0.85, ridge=1.0, along="y", over=0.1)
    for s in (-1, 1):
        cx, hw, hd, H, ch = s * 3.1, 1.3, 2.2, 6.7, 1.9
        q += [box([cx, 0, 0], [2 * hw, 2 * hd, H], "poros"), box([cx, 0, 0], [2 * hw + 0.2, 2 * hd + 0.2, 0.55], "poros_sh", ol=0)]
        q += [box([cx, 0, z], [2 * hw + 0.05, 2 * hd + 0.05, 0.07], "poros_sh", ol=0) for z in (1.5, 2.45, 3.4, 4.35, 5.3)]
        q += [box([cx, 0, H], [2 * hw + 0.3, 2 * hd + 0.3, 0.28], "poros_sh"), box([cx, 0, H + 0.28], [2 * hw + 0.08, 2 * hd + 0.08, ch], "poros")]
        for side, wall in ((-1, -hd - 0.04), (1, hd + 0.04)):
            f = "s" if side < 0 else "n"
            q += gk_window(f, cx, wall, H + 0.78, 0.7, 0.9) + [box([cx, wall, 2.4], [0.22, 0.1, 1.0], "shadow", ol=0)]
        q += tile_roof(cx, 0, H + 0.28 + ch, 2 * hw + 0.1, 2 * hd + 0.1, 1.2, ridge=0.4, along="y", over=0.35)
    return q


def pu_wall_tower():
    """A tower of a Punic town wall: limewashed brick on an ochre footing, the walls leaning inward, a band in the
    owner's colour, an Egyptian cornice, rounded merlons."""
    a, H = 2.1, 7.7
    t = a * 0.9
    q = [batter(0, 0, a, a, 0, H, "lime", 0.9), box([0, 0, 0], [2 * a + 0.3, 2 * a + 0.3, 1.5], "wall_ochre"),
         box([0, 0, H - 1.25], [2 * t + 0.2, 2 * t + 0.2, 0.42], "primary", ol=0)]
    q += cavetto(0, 0, H, t, t, 0.5)
    e = t + 0.5
    DEFS["pu_tower_face"] = round_merlons((-e, -e + 0.18), (e, -e + 0.18), H + 0.64, 3) + \
        [box([0, -2.0, 3.0], [0.24, 0.12, 1.0], "shadow", ol=0), box([0, -1.95, 5.0], [0.24, 0.12, 0.8], "shadow", ol=0)]
    q += [use("pu_tower_face", [0, 0, 0], r) for r in (0, 90, 180, 270)]
    return q


def pu_town_gate():
    """A Punic town gate: a tall doorway in ochre jambs under a cornice, a gilt sun over it, a band in the owner's
    colour, rounded merlons along the walk, between two leaning towers; the same on both faces."""
    q = [box([0, 0, 0], [3.8, 3.6, 6.3], "lime"), box([0, 0, 0], [3.86, 3.7, 1.5], "wall_ochre", ol=0)]
    q += cavetto(0, 0, 6.3, 1.9, 1.8, 0.5)
    for side, wall in ((-1, -1.8), (1, 1.8)):
        f = "s" if side < 0 else "n"
        q += [panel(f, 0, wall, 0, 2.2, 3.5, "shadow", d=0.25)]
        q += [box([sx * 1.32, wall + side * 0.07, 0], [0.4, 0.16, 3.5], "wall_ochre", ol=0) for sx in (-1, 1)]
        q += [box([0, wall + side * 0.08, 3.5], [3.1, 0.2, 0.3], "wall_ochre", ol=0), box([0, wall + side * 0.12, 3.8], [3.5, 0.3, 0.16], "wall_ochre", ol=0)]
        q += [cyl([0, wall + side * 0.06, 4.7], 0.42, 0.14, "gold", n=10, r=[90, 0, 0], ol=0), box([0, wall + side * 0.03, 5.4], [3.7, 0.1, 0.36], "primary", ol=0)]
        q += round_merlons((-1.9, side * 2.12), (1.9, side * 2.12), 6.94, 3)
    for s in (-1, 1):
        cx, hw, hd, H = s * 3.1, 1.3, 2.2, 8.2
        q += [batter(cx, 0, hw, hd, 0, H, "lime", 0.92), box([cx, 0, 0], [2 * hw + 0.2, 2 * hd + 0.2, 1.5], "wall_ochre"),
              box([cx, 0, H - 1.2], [2 * hw * 0.93 + 0.14, 2 * hd * 0.93 + 0.14, 0.4], "primary", ol=0)]
        tw, td = hw * 0.92, hd * 0.92
        q += cavetto(cx, 0, H, tw, td, 0.5)
        ew, ed = tw + 0.5, td + 0.5
        for side in (-1, 1):
            q += round_merlons((cx - ew, side * (ed - 0.18)), (cx + ew, side * (ed - 0.18)), H + 0.64, 2, rad=0.46)
            q += round_merlons((cx + side * (ew - 0.18), -ed), (cx + side * (ew - 0.18), ed), H + 0.64, 3, rad=0.46, turn=90)
            q += [box([cx, side * hd * 0.955, 3.2], [0.24, 0.12, 1.0], "shadow", ol=0)]
    return q


def ce_wall_tower():
    """A tower of a hill fort: a base of dry stone laced with beams, a timber stage with a plank breastwork hung with
    shields, a pyramid of thatch on four posts."""
    a, Hb = 2.1, 5.5
    g = a + 0.2
    q = [box([0, 0, 0], [2 * a, 2 * a, Hb], "dry_stone"), box([0, 0, Hb], [2 * a + 0.6, 2 * a + 0.6, 0.2], "dark_wood")]
    DEFS["ce_tower_face"] = beam_ends(-a, a, -a, (1.1, 2.5, 3.9), 4) + [box([0, -(a + 0.2), Hb + 0.2], [2 * a + 0.5, 0.12, 1.05], "plank", ol=0)] + \
        [cyl([x, -(a + 0.3), Hb + 0.75], 0.42, 0.1, "primary", n=8, r=[90, 0, 0], ol=0) for x in (-1.05, 1.05)]
    q += [use("ce_tower_face", [0, 0, 0], r) for r in (0, 90, 180, 270)]
    q += [box([sx * g, sy * g, Hb + 0.2], [0.26, 0.26, 2.7], "dark_wood", ol=0) for sx in (-1, 1) for sy in (-1, 1)]
    q += [box([0, 0, Hb + 2.9], [2 * g + 0.5, 2 * g + 0.5, 0.14], "dark_wood", ol=0), cone([0, 0, Hb + 3.04], (g + 0.6) * 1.414, 2.1, TH, n=4)]
    return q


def ce_town_gate():
    """A hill fort's gate: plank doors between two heads of the rampart (dry stone laced with beams, a plank
    breastwork on each), four great posts carrying a fighting stage hung with shields under a hipped thatch; the same
    on both faces."""
    q = []
    for s in (-1, 1):
        cx, hw, hd, H = s * 3.1, 1.3, 2.2, 5.0
        q += [box([cx, 0, 0], [2 * hw, 2 * hd, H], "dry_stone")]
        for side, wall in ((-1, -hd), (1, hd)):
            q += beam_ends(cx - hw, cx + hw, wall, (1.1, 2.5, 3.9), 3, side) + [box([cx, wall - side * 0.1, H], [2 * hw, 0.14, 1.05], "plank", ol=0)]
        q += [box([cx + s * (hw - 0.07), 0, H], [0.14, 2 * hd, 1.05], "plank", ol=0)]
    q += [box([sx * 1.6, sy * 1.5, 0], [0.36, 0.36, 7.3], "dark_wood") for sx in (-1, 1) for sy in (-1, 1)]
    q += [box([0, 0, 0], [2.9, 0.18, 3.3], "plank"), box([0, 0, 3.3], [3.5, 0.4, 0.32], "dark_wood")]
    q += [box([0, sy * 0.1, z], [2.9, 0.06, 0.18], "dark_wood", ol=0) for sy in (-1, 1) for z in (0.8, 2.3)]
    q += [box([0, sy * 0.1, 0], [0.1, 0.06, 3.3], "shadow", ol=0) for sy in (-1, 1)]
    q += [box([0, 0, 4.6], [4.0, 3.7, 0.2], "dark_wood")]
    for side, wall in ((-1, -1.78), (1, 1.78)):
        q += [box([0, wall, 4.8], [3.7, 0.12, 1.05], "plank", ol=0)]
        q += [cyl([x, wall + side * 0.1, 5.35], 0.42, 0.1, "primary", n=8, r=[90, 0, 0], ol=0) for x in (-1.05, 0.0, 1.05)]
    q += thatch_hip(0, 0, 7.3, 4.3, 4.0, 1.9, ridge=0.55, over=0.45, along="x")
    return q


piece("gk_tower", gk_wall_tower(), [0, 1])
piece("gk_gate", gk_town_gate(), 4)
piece("pu_tower", pu_wall_tower(), [0, 1])
piece("pu_gate", pu_town_gate(), 4)
piece("ce_tower", ce_wall_tower(), [0, 1])
piece("ce_gate", ce_town_gate(), 4)
P8_NAMES = ["gk_tower", "gk_gate", "pu_tower", "pu_gate", "ce_tower", "ce_gate"]
# (end of the towns pass, piece 8)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 9 (2026-11-26, the main session's models): the nations of the West pack. Every colonial town
# was the Spanish set (plastered houses under low tiled hips, portales, azoteas, balconies). A town founded by the
# English, the French or the Dutch is now DRAWN in its founders' manner (TownPlan.SKIN exchanges the Spanish set's
# house names at draw time; the plan and its footprints are the Spanish set's). The English: timber frames with close
# studding and a jettied upper floor under steep gables, brick with stone quoins and string courses, great brick
# chimney stacks (Port Royal's tall brick houses were the talk of the Indies). The French: the Creole house on its
# raised floor with a gallery on posts under a roof that breaks pitch, colombage under a steep half hipped roof with
# lucarnes, the double gallery, the pavilion roof. The Dutch: brick fronts with white bands under crow stepped gables,
# a hoist beam over the loft door, the plastered bell gable of Curacao, the neck gable. Roofs stay "roof_tile" (the
# owner's colour as a glaze), shutters and loft doors carry the full colour.
MAT.update({"daub_wh": [0.95, 0.92, 0.84], "timber": [0.25, 0.17, 0.12], "brick_dk": [0.55, 0.29, 0.21], "ijssel": [0.86, 0.72, 0.44],
            "iron": [0.20, 0.20, 0.22]})


def gable_roof(cx, cy, z, sx, sy, rise, W, along="x", over=0.4, verge=0.12, m=RT, timber=None, slice_m=None):
    """A gabled roof over a body sx x sy whose walls end at z, the ridge along x or y: the eaves `over` proud on the
    long sides, only a verge at the ends, and the gable walls in W (not the roof's colour) with a tie beam, a king
    post and two struts when `timber`."""
    L, S = (sx, sy) if along == "x" else (sy, sx)
    full = S + 2 * over
    r = 0 if along == "x" else 90
    q = [box([cx, cy, z - 0.16], [L + 0.1, full - 0.1, 0.18] if along == "x" else [full - 0.1, L + 0.1, 0.18], "shadow", ol=0),
         roof([cx, cy, z], [L + 2 * verge, full, rise], m, ridge=1.0, r=r)]
    wg = full - 0.7
    rg = rise * wg / full
    for sg in (-1, 1):
        e = L / 2 + verge + 0.03
        px, py = (cx + sg * e, cy) if along == "x" else (cx, cy + sg * e)
        q.append(roof([px, py, z], [0.08, wg, rg], slice_m or W, ridge=1.0, r=r, ol=0))
        if timber:
            e2 = e + 0.05
            px, py = (cx + sg * e2, cy) if along == "x" else (cx, cy + sg * e2)
            for (off, w, h, zz) in ((0.0, wg - 0.1, 0.15, 0.02), (0.0, 0.15, rg - 0.22, 0.02), (-wg * 0.24, 0.13, rg * 0.42, 0.02), (wg * 0.24, 0.13, rg * 0.42, 0.02)):
                if along == "x":
                    q.append(box([px, py + off, z + zz], [0.06, w, h], timber, ol=0))
                else:
                    q.append(box([px + off, py, z + zz], [w, 0.06, h], timber, ol=0))
    return q


def studs(face, a0, a1, wall, z0, z1, n, m="timber", rail=True):
    """Close studding on a wall face: n posts from a0 to a1 with a sill and a head rail."""
    q = [panel(face, a0 + (a1 - a0) * i / float(n - 1), wall, z0, 0.13, z1 - z0, m, d=0.07) for i in range(n)]
    if rail:
        q += [panel(face, (a0 + a1) / 2.0, wall, z0, abs(a1 - a0) + 0.13, 0.13, m, d=0.07),
              panel(face, (a0 + a1) / 2.0, wall, z1 - 0.13, abs(a1 - a0) + 0.13, 0.13, m, d=0.07)]
    return q


def chimney(x, y, z0, z1, m="brick", sx=0.75, sy=0.62, cap="stone_lt"):
    """A chimney stack from z0 to z1 with its oversailing cap and the dark of the flue."""
    return [box([x, y, z0], [sx, sy, z1 - z0], m), box([x, y, z1 - 0.14], [sx + 0.18, sy + 0.18, 0.16], cap, ol=0),
            box([x, y, z1], [sx * 0.5, sy * 0.5, 0.16], "shadow", ol=0)]


def casement(face, a, wall, z, w=0.9, h=1.1, frame="daub_wh", pane="shadow", shut=None):
    """A framed window: the frame, the dark of the glass, a mullion; `shut` hangs an open shutter each side in that
    material."""
    q = [panel(face, a, wall, z - 0.07, w + 0.22, h + 0.14, frame, d=0.07), panel(face, a, wall, z, w, h, pane, d=0.11),
         panel(face, a, wall, z, 0.07, h, frame, d=0.13)]
    if shut:
        q += [panel(face, a - w / 2 - 0.28, wall, z, 0.36, h, shut, d=0.1), panel(face, a + w / 2 + 0.28, wall, z, 0.36, h, shut, d=0.1)]
    return q


def dormer(x, y, z, face="s", w=0.95, h=0.9, d=1.3, W="lime", m=RT, hip=False):
    """A dormer standing on a roof slope: its front at y (faces s and n) or at x (e and w), z its sill; the body runs
    back into the roof."""
    sg = 1 if face in ("n", "e") else -1
    if face in ("s", "n"):
        cy = y - sg * d / 2
        return [box([x, cy, z], [w, d, h], W), roof([x, cy, z + h], [d + 0.15, w + 0.3, 0.5], m, ridge=0.55 if hip else 1.0, r=90),
                panel(face, x, y, z + 0.12, w - 0.3, h - 0.24, "shadow", d=0.08)]
    cx = x - sg * d / 2
    return [box([cx, y, z], [d, w, h], W), roof([cx, y, z + h], [d + 0.15, w + 0.3, 0.5], m, ridge=0.55 if hip else 1.0),
            panel(face, y, x, z + 0.12, w - 0.3, h - 0.24, "shadow", d=0.08)]


def quoins(face, a, wall, z0, z1, m="stone_lt", n=5):
    """Corner stones on a wall face at a: alternately long and short."""
    h = (z1 - z0) / float(n)
    return [panel(face, a, wall, z0 + h * i, 0.42 if i % 2 == 0 else 0.26, h * 0.62, m, d=0.06) for i in range(n)]


# ---- the English
def en_cottage():
    """A timber framed house of a storey and a half: close studding on a brick footing, the upper floor jettied over
    the street, a steep gable, the brick stack built against the west gable."""
    W, T = "daub_wh", "timber"
    q = [box([0, 0.15, 0], [5.0, 3.7, 2.5], W), box([0, 0.15, 0], [5.1, 3.8, 0.5], "brick_dk", ol=0)]
    q += [box([0, -0.1, 2.5], [5.2, 4.2, 0.18], T, ol=0), box([0, -0.1, 2.68], [5.2, 4.2, 1.85], W)]
    q += gable_roof(0, -0.1, 4.53, 5.2, 4.2, 2.1, W, timber=T, over=0.35)
    q += studs("s", -2.4, 2.4, -1.7, 0.5, 2.5, 8) + studs("s", -2.5, 2.5, -2.2, 2.68, 4.53, 9)
    q += studs("e", -1.55, 1.85, 2.5, 0.5, 2.5, 5) + studs("e", -2.1, 1.9, 2.6, 2.68, 4.53, 6)
    q += studs("n", -2.4, 2.4, 2.0, 0.5, 2.5, 8) + studs("n", -2.5, 2.5, 2.0, 2.68, 4.53, 9)
    q += studs("w", -1.55, 1.85, -2.5, 0.5, 2.5, 5) + studs("w", -2.1, 1.9, -2.6, 2.68, 4.53, 6)
    q += [panel("s", -1.3, -1.7, 0.0, 1.0, 2.0, "dark_wood", d=0.14), panel("s", 1.05, -1.7, 1.0, 1.5, 1.05, "shadow", d=0.11),
          panel("s", 1.05, -1.7, 1.0, 0.08, 1.05, W, d=0.13), panel("s", 0.55, -1.7, 1.0, 0.08, 1.05, W, d=0.13), panel("s", 1.55, -1.7, 1.0, 0.08, 1.05, W, d=0.13)]
    q += [panel("s", x, -2.2, 3.15, 1.05, 0.95, "shadow", d=0.11) for x in (-1.45, 1.45)] + [panel("s", x, -2.2, 3.15, 0.08, 0.95, W, d=0.13) for x in (-1.45, 1.45)]
    q += [panel("e", 0.0, 2.6, 3.15, 0.9, 0.9, "shadow", d=0.11), panel("n", 0.0, 2.0, 3.15, 0.9, 0.9, "shadow", d=0.11)]
    q += [panel("e", 0.15, 2.5, 1.0, 0.9, 1.0, "shadow", d=0.11), panel("n", 1.2, 2.0, 0.0, 0.9, 1.9, "dark_wood", d=0.14), panel("n", -1.3, 2.0, 1.0, 0.9, 1.0, "shadow", d=0.11)]
    # the stack: broad at the hearth, drawn in above the eaves
    q += [box([-2.95, 0.15, 0], [0.9, 1.7, 3.0], "brick_dk"), box([-2.95, 0.15, 3.0], [0.8, 1.25, 0.5], "brick_dk", ol=0)] + chimney(-2.95, 0.15, 3.5, 7.5, m="brick_dk", sx=0.72, sy=0.9)
    return q


def en_brick():
    """A brick house of a storey and a half: stone quoins and a band under the eaves, brick gables with a stack
    in each, two dormers and a gabled hood over the door."""
    B = "brick_dk"
    q = [box([0, 0.2, 0], [5.3, 3.8, 3.0], B), box([0, 0.2, 0], [5.4, 3.9, 0.5], "plinth", ol=0)]
    q += gable_roof(0, 0.2, 3.0, 5.3, 3.8, 2.15, B, over=0.35)
    for sx_ in (-1, 1):
        q += quoins("s", sx_ * 2.44, -1.7, 0.5, 2.8) + quoins("n", sx_ * 2.44, 2.1, 0.5, 2.8)
    q += [panel("s", 0, -1.7, 2.8, 5.3, 0.17, "stone_lt", d=0.06), panel("n", 0, 2.1, 2.8, 5.3, 0.17, "stone_lt", d=0.06)]
    q += [panel("s", 0.0, -1.7, 0.0, 1.0, 2.05, "dark_wood", d=0.14), part("wedge", [0.0, -2.05, 2.25], RT, sz=[0.7, 1.7, 0.45], r=-90),
          box([-0.7, -2.3, 0], [0.12, 0.12, 2.25], "daub_wh", ol=0), box([0.7, -2.3, 0], [0.12, 0.12, 2.25], "daub_wh", ol=0)]
    q += casement("s", -1.65, -1.7, 1.0) + casement("s", 1.65, -1.7, 1.0) + casement("n", -1.4, 2.1, 1.0) + casement("n", 1.4, 2.1, 1.0)
    q += casement("e", 0.2, 2.65, 1.0, w=0.8) + casement("w", 0.2, -2.65, 1.0, w=0.8) + casement("e", 0.2, 2.72, 3.5, w=0.7, h=0.9) + casement("w", 0.2, -2.72, 3.5, w=0.7, h=0.9)
    q += dormer(-1.45, -1.55, 3.25, "s", W="daub_wh") + dormer(1.45, -1.55, 3.25, "s", W="daub_wh") + dormer(0.0, 1.95, 3.25, "n", W="daub_wh")
    q += chimney(-2.2, 0.2, 4.0, 6.5, m=B, sx=0.7, sy=0.9) + chimney(2.2, 0.2, 4.0, 6.5, m=B, sx=0.7, sy=0.9)
    return q


def en_merchant():
    """The merchant's house: a brick ground floor with the shop's window and board, two jettied floors of timber
    frame, twin gables to the street, the great stack behind, a painted sign on its bracket."""
    B, W, T = "brick_dk", "daub_wh", "timber"
    q = [box([0, 0.45, 0], [4.8, 3.3, 2.8], B), box([0, 0.45, 0], [4.9, 3.4, 0.5], "plinth", ol=0)]
    q += [box([0, 0.25, 2.8], [5.0, 3.7, 0.18], T, ol=0), box([0, 0.25, 2.98], [5.0, 3.7, 2.3], W)]
    q += [box([0, 0.05, 5.28], [5.2, 4.1, 0.18], T, ol=0), box([0, 0.05, 5.46], [5.2, 4.1, 0.75], W)]
    for x in (-1.3, 1.3):
        q += gable_roof(x, 0.05, 6.21, 2.6, 4.1, 2.0, W, along="y", over=0.16, verge=0.1, timber=T)
    q += studs("s", -2.4, 2.4, -1.6, 2.98, 5.28, 9) + studs("s", -2.5, 2.5, -2.0, 5.46, 6.21, 9)
    q += studs("e", -1.3, 1.8, 2.5, 2.98, 5.28, 5) + studs("w", -1.3, 1.8, -2.5, 2.98, 5.28, 5) + studs("n", -2.4, 2.4, 2.1, 2.98, 5.28, 9)
    q += studs("e", -1.7, 1.8, 2.6, 5.46, 6.21, 5, rail=False) + studs("w", -1.7, 1.8, -2.6, 5.46, 6.21, 5, rail=False)
    # the shop: door, the wide window with its let-down board
    q += [panel("s", -1.5, -1.2, 0.0, 1.0, 2.1, "dark_wood", d=0.14), panel("s", 0.9, -1.2, 0.95, 2.3, 1.25, "shadow", d=0.11),
          panel("s", 0.9, -1.2, 0.95, 0.08, 1.25, W, d=0.13), box([0.9, -1.5, 0.85], [2.3, 0.45, 0.08], "board", ol=0)]
    q += [panel("s", x, -1.6, 3.55, 1.1, 1.2, "shadow", d=0.11) for x in (-1.3, 1.3)] + [panel("s", x, -1.6, 3.55, 0.08, 1.2, W, d=0.13) for x in (-1.3, 1.3)]
    q += [panel("s", x, -2.07, 6.5, 0.7, 0.75, "shadow", d=0.1) for x in (-1.3, 1.3)]
    q += [panel("e", 0.3, 2.5, 3.55, 0.9, 1.1, "shadow", d=0.11), panel("w", 0.3, -2.5, 3.55, 0.9, 1.1, "shadow", d=0.11), panel("e", 0.5, 2.4, 1.0, 0.9, 1.1, "shadow", d=0.11),
          panel("n", 0.0, 2.1, 0.0, 0.9, 1.9, "dark_wood", d=0.14)]
    q += [box([2.25, -2.0, 4.55], [0.08, 0.9, 0.08], "iron", ol=0), box([2.25, -2.3, 3.75], [0.1, 0.7, 0.72], "primary", ol=0)]
    q += chimney(0.0, 1.75, 5.4, 9.3, m=B, sx=1.2, sy=0.7)
    return q


def en_townhouse():
    """A brick town house of two full floors under a hipped roof: quoins, a string course, tall framed windows, a
    hooded door, dormers, a tall stack at each end."""
    B = "brick_dk"
    q = [box([0, 0.2, 0], [5.1, 3.8, 5.9], B), box([0, 0.2, 0], [5.2, 3.9, 0.5], "plinth", ol=0)]
    q += tile_roof(0, 0.2, 5.9, 5.1, 3.8, 2.0, ridge=0.36, over=0.38)
    q += [box([0, 0.2, 5.62], [5.3, 4.0, 0.2], "stone_lt", ol=0)]
    for sx_ in (-1, 1):
        q += quoins("s", sx_ * 2.34, -1.7, 0.5, 5.6, n=9) + quoins("n", sx_ * 2.34, 2.1, 0.5, 5.6, n=9)
    q += [panel("s", 0, -1.7, 2.9, 5.1, 0.16, "stone_lt", d=0.06), panel("e", 0.2, 2.55, 2.9, 3.8, 0.16, "stone_lt", d=0.06), panel("w", 0.2, -2.55, 2.9, 3.8, 0.16, "stone_lt", d=0.06),
          panel("n", 0, 2.1, 2.9, 5.1, 0.16, "stone_lt", d=0.06)]
    q += [panel("s", 0.0, -1.7, 0.0, 1.45, 2.4, "stone_lt", d=0.07), panel("s", 0.0, -1.7, 0.0, 1.0, 2.1, "dark_wood", d=0.14),
          roof([0.0, -1.86, 2.4], [0.3, 1.7, 0.42], "stone_lt", ridge=1.0, r=90, ol=0)]
    for x in (-1.6, 1.6):
        q += casement("s", x, -1.7, 0.95, w=0.85, h=1.35) + casement("s", x, -1.7, 3.6, w=0.85, h=1.45) + casement("n", x, 2.1, 3.6, w=0.85, h=1.45)
    q += casement("s", 0.0, -1.7, 3.6, w=0.85, h=1.45)
    for z in (0.95, 3.6):
        q += casement("e", 0.2, 2.55, z, w=0.85, h=1.35) + casement("w", 0.2, -2.55, z, w=0.85, h=1.35)
    q += [panel("n", 0.0, 2.1, 0.0, 0.9, 1.95, "dark_wood", d=0.14)]
    q += dormer(-1.1, -1.5, 6.1, "s", W="daub_wh", h=0.8) + dormer(1.1, -1.5, 6.1, "s", W="daub_wh", h=0.8)
    q += chimney(-2.0, 0.2, 6.3, 9.1, m=B, sx=0.7, sy=1.0) + chimney(2.0, 0.2, 6.3, 9.1, m=B, sx=0.7, sy=1.0)
    return q


# ---- the French
def _gallery_posts(xs, y, z0, z1, m="timber", t=0.15):
    return [box([x, y, z0], [t, t, z1 - z0], m, ol=0) for x in xs]


def fr_creole():
    """The Creole house: a plastered house of posts on a raised brick floor, the gallery on posts round three sides,
    one roof over both that breaks from a steep hip to a shallow skirt, shutters in the owner's colour."""
    W, T = "lime", "timber"
    q = [box([0, 0, 0], [5.8, 4.7, 0.4], "brick_dk"), box([0, 0, 0.4], [5.7, 4.6, 0.08], "board", ol=0)]
    q += [box([0, 0.35, 0.48], [4.3, 3.1, 2.6], W)]
    q += studs("s", -2.05, 2.05, -1.2, 0.48, 3.08, 6, rail=False) + studs("e", -1.1, 1.8, 2.15, 0.48, 3.08, 4, rail=False) \
        + studs("w", -1.1, 1.8, -2.15, 0.48, 3.08, 4, rail=False) + studs("n", -2.05, 2.05, 1.9, 0.48, 3.08, 6, rail=False)
    q += _gallery_posts((-2.7, -1.62, -0.54, 0.54, 1.62, 2.7), -2.15, 0.48, 2.72) + [box([sx_ * 2.7, y, 0.48], [0.15, 0.15, 2.24], T, ol=0) for sx_ in (-1, 1) for y in (-0.95, 0.25, 1.45)]
    q += [box([0, -2.15, 2.62], [5.6, 0.12, 0.12], T, ol=0)]
    # the roof: the skirt over the gallery, the steep hip over the house
    q += [box([0, 0, 2.6], [6.0, 4.9, 0.14], "shadow", ol=0), part("poly", [0, 0, 0], RT, pts=RECT(3.1, 2.55), z0=2.72, z1=3.08, sc0=1.0, sc1=0.76)]
    q += [roof([0, 0, 3.08], [3.1 * 2 * 0.76, 2.55 * 2 * 0.76, 2.35], RT, ridge=0.34)]
    q += [panel("s", x, -1.2, 0.48, 0.85, 2.05, "primary", d=0.12) for x in (-1.35, 0.0, 1.35)] + [panel("s", x, -1.2, 0.48, 0.08, 2.05, "lime", d=0.14) for x in (-1.35, 0.0, 1.35)]
    q += [panel("e", 0.35, 2.15, 0.48, 0.85, 2.05, "primary", d=0.12), panel("w", 0.35, -2.15, 0.48, 0.85, 2.05, "primary", d=0.12), panel("n", -1.0, 1.9, 0.48, 0.85, 1.9, "dark_wood", d=0.12)]
    q += [box([0, -2.62, 0], [1.5, 0.55, 0.2], "stone_lt", ol=0), box([0, -2.5, 0.2], [1.5, 0.3, 0.2], "stone_lt", ol=0)]
    q += chimney(0.0, 0.0, 4.6, 6.15, m="brick", sx=0.7, sy=0.6)
    return q


def fr_colombage():
    """A house of colombage: posts set close in plaster on a stone sill, a steep half hipped roof with a lucarne,
    a stone stack at the east end, a lean-to behind."""
    W, T = "lime", "timber"
    q = [box([0, 0.0, 0], [5.3, 3.5, 2.8], W), box([0, 0.0, 0], [5.4, 3.6, 0.5], "stone_lt", ol=0)]
    q += studs("s", -2.5, 2.5, -1.75, 0.5, 2.8, 10) + studs("n", -2.5, 2.5, 1.75, 0.5, 2.8, 10) + studs("e", -1.6, 1.6, 2.65, 0.5, 2.8, 6) + studs("w", -1.6, 1.6, -2.65, 0.5, 2.8, 6)
    q += tile_roof(0, 0.0, 2.8, 5.3, 3.5, 2.6, ridge=0.7, over=0.42)
    q += [box([0.3, 2.3, 0], [3.6, 1.1, 1.9], W), part("wedge", [0.3, 2.35, 1.9], RT, sz=[1.3, 3.9, 0.75], r=90)]
    q += [panel("s", -0.9, -1.75, 0.0, 1.0, 2.0, "primary", d=0.14), panel("s", 1.2, -1.75, 1.0, 1.0, 1.15, "shadow", d=0.11), panel("s", 0.52, -1.75, 1.0, 0.36, 1.15, "primary", d=0.12),
          panel("s", 1.88, -1.75, 1.0, 0.36, 1.15, "primary", d=0.12), panel("s", -2.0, -1.75, 1.2, 0.6, 0.8, "shadow", d=0.11)]
    q += [panel("w", 0.0, -2.65, 1.0, 0.9, 1.1, "shadow", d=0.11), panel("w", -0.63, -2.65, 1.0, 0.34, 1.1, "primary", d=0.12), panel("w", 0.63, -2.65, 1.0, 0.34, 1.1, "primary", d=0.12)]
    q += dormer(0.3, -1.6, 3.2, "s", W=W, h=0.95, hip=True)
    q += [box([2.95, 0.0, 0], [0.75, 1.3, 3.2], "stone_lt")] + chimney(2.95, 0.0, 3.2, 6.5, m="stone_lt", sx=0.7, sy=0.85, cap="plinth")
    return q


def fr_galleries():
    """The town house with the double gallery: two plastered floors, a gallery on posts before each with a rail to
    the upper one, the stair at the west end, one hipped roof over house and galleries, lucarnes, tall shuttered doors."""
    W, T = "stucco", "timber"
    q = [box([0, 0.6, 0], [5.0, 3.2, 5.5], W), box([0, 0.6, 0], [5.1, 3.3, 0.5], "brick", ol=0)]
    q += [box([0, -1.6, 0], [5.3, 1.25, 0.3], "brick", ol=0), box([0, -1.6, 2.72], [5.3, 1.25, 0.14], "board", ol=0), box([0, -2.17, 2.86], [5.3, 0.08, 0.14], T, ol=0),
          box([0, -2.17, 3.5], [5.3, 0.08, 0.1], T, ol=0)]
    q += [box([-2.55 + 0.425 * i, -2.17, 2.86], [0.07, 0.07, 0.7], T, ol=0) for i in range(13)]
    q += _gallery_posts((-2.55, -1.275, 0.0, 1.275, 2.55), -2.17, 0.3, 5.42)
    q += tile_roof(0, 0.0, 5.5, 5.0, 4.4, 2.3, ridge=0.36, over=0.34)
    for z in (0.3, 2.86):
        q += [panel("s", x, -1.0, z, 0.9, 2.1, "primary", d=0.12) for x in (-1.5, 0.0, 1.5)] + [panel("s", x, -1.0, z, 0.08, 2.1, W, d=0.14) for x in (-1.5, 0.0, 1.5)]
    for z in (0.95, 3.5):
        q += [panel("e", 0.6, 2.5, z, 0.85, 1.3, "primary", d=0.12), panel("n", -1.4, 2.2, z, 0.85, 1.3, "primary", d=0.12), panel("n", 1.4, 2.2, z, 0.85, 1.3, "primary", d=0.12),
              panel("w", 1.1, -2.5, z, 0.85, 1.3, "primary", d=0.12)]
    # the stair at the west end, up to the gallery
    q += [box([-2.95, -2.0 + 0.36 * i, 0], [0.8, 0.36, 0.34 * (i + 1)], "board", ol=0) for i in range(8)]
    q += dormer(-1.2, -1.55, 5.75, "s", W=W, h=0.85, hip=True) + dormer(1.2, -1.55, 5.75, "s", W=W, h=0.85, hip=True)
    q += chimney(1.9, 0.9, 6.2, 8.6, m="brick", sx=0.7, sy=0.7)
    return q


def fr_pavillon():
    """The master's house: two stuccoed floors with stone corners and a band, an iron balcony over the door, the tall
    pavilion roof with three lucarnes to the street and one each side, a stone stack at each end."""
    W = "stucco"
    q = [box([0, 0.2, 0], [5.0, 3.7, 5.3], W), box([0, 0.2, 0], [5.1, 3.8, 0.5], "stone_lt", ol=0)]
    q += tile_roof(0, 0.2, 5.3, 5.0, 3.7, 3.2, ridge=0.3, over=0.3)
    q += [box([0, 0.2, 5.05], [5.2, 3.9, 0.2], "stone_lt", ol=0)]
    for sx_ in (-1, 1):
        q += quoins("s", sx_ * 2.3, -1.65, 0.5, 5.05, n=8) + quoins("n", sx_ * 2.3, 2.05, 0.5, 5.05, n=8)
    q += [panel("s", 0, -1.65, 2.72, 5.0, 0.15, "stone_lt", d=0.06)]
    q += [panel("s", 0.0, -1.65, 0.0, 1.5, 2.45, "stone_lt", d=0.07), panel("s", 0.0, -1.65, 0.0, 1.1, 2.2, "primary", d=0.14), panel("s", 0.0, -1.65, 0.0, 0.07, 2.2, "stone_lt", d=0.15)]
    # the balcony: a stone slab on brackets, an iron rail
    q += [box([0.0, -2.05, 2.75], [2.3, 0.75, 0.12], "stone_lt", ol=0), box([0.0, -2.4, 2.87], [2.3, 0.06, 0.75], "iron", ol=0), box([-1.13, -2.05, 2.87], [0.06, 0.7, 0.75], "iron", ol=0),
          box([1.13, -2.05, 2.87], [0.06, 0.7, 0.75], "iron", ol=0)]
    q += [panel("s", 0.0, -1.65, 2.87, 1.0, 1.95, "primary", d=0.12), panel("s", 0.0, -1.65, 2.87, 0.07, 1.95, W, d=0.14)]
    for x in (-1.65, 1.65):
        q += casement("s", x, -1.65, 0.95, w=0.8, h=1.45, frame="stone_lt", shut="primary") + casement("s", x, -1.65, 3.3, w=0.8, h=1.45, frame="stone_lt", shut="primary")
        q += casement("n", x, 2.05, 3.3, w=0.8, h=1.45, frame="stone_lt")
    for z in (0.95, 3.3):
        q += casement("e", 0.2, 2.5, z, w=0.8, h=1.45, frame="stone_lt", shut="primary") + casement("w", 0.2, -2.5, z, w=0.8, h=1.45, frame="stone_lt", shut="primary")
    q += [panel("n", 0.0, 2.05, 0.0, 0.9, 1.95, "dark_wood", d=0.14)]
    q += dormer(-1.35, -1.55, 5.55, "s", W=W, w=0.85, h=0.95, hip=True) + dormer(0.0, -1.55, 5.55, "s", W=W, w=0.85, h=0.95, hip=True) + dormer(1.35, -1.55, 5.55, "s", W=W, w=0.85, h=0.95, hip=True)
    q += dormer(2.4, 0.2, 5.55, "e", W=W, w=0.85, h=0.95, hip=True) + dormer(-2.4, 0.2, 5.55, "w", W=W, w=0.85, h=0.95, hip=True) + dormer(0.0, 1.95, 5.55, "n", W=W, w=0.85, h=0.95, hip=True)
    q += chimney(-1.75, 0.55, 6.3, 9.2, m="stone_lt", sx=0.65, sy=0.8, cap="plinth") + chimney(1.75, 0.55, 6.3, 9.2, m="stone_lt", sx=0.65, sy=0.8, cap="plinth")
    return q


# ---- the Dutch
def step_gable(cx, y, z, sx, rise, m, n=5, t=0.34, cap="stone_lt", span=None):
    """A crow stepped gable standing at y above the wall head z of a house sx wide whose ridge runs along y: n steps
    each under its stone slab, a pinnacle with a gilt ball on the last."""
    S = span if span else sx + 0.3
    h = (rise + 0.55) / float(n)
    q = []
    w = sx
    for i in range(n):
        w = sx if i == 0 else max(0.62, S * (1.0 - i * h / rise) + 0.3)
        q += [box([cx, y, z + h * i], [w, t, h], m, ol=1 if i == 0 else 0), box([cx, y, z + h * (i + 1) - 0.03], [w + 0.12, t + 0.1, 0.09], cap, ol=0)]
    zt = z + h * n
    q += [box([cx, y, zt], [0.3, t, 0.45], m, ol=0), box([cx, y, zt + 0.45], [0.42, t + 0.1, 0.08], cap, ol=0), sph([cx, y, zt + 0.6], [0.13, 0.13, 0.1], "gold", n=5, ol=0)]
    return q


def bands(face, a, wall, w, zs, m="stone_lt", h=0.13):
    return [panel(face, a, wall, z, w, h, m, d=0.06) for z in zs]


def hoist(cx, y, z, face="s", length=0.95):
    """The hoist beam over a loft door, its block hanging."""
    sg = -1 if face == "s" else 1
    return [box([cx, y + sg * length / 2, z], [0.15, length, 0.15], "dark_wood", ol=0), box([cx, y + sg * (length - 0.12), z - 0.3], [0.1, 0.1, 0.3], "iron", ol=0)]


def nl_step():
    """A brick house with its crow stepped gable to the street: white bands across the front, the door and a cross
    window with shutters half in the owner's colour, the loft door under the hoist beam, a lean-to at the side."""
    B = "brick"
    q = [box([-0.5, 0.0, 0], [4.3, 4.5, 3.1], B), box([-0.5, 0.0, 0], [4.4, 4.6, 0.45], "plinth", ol=0)]
    q += [box([-0.5, 0.0, 2.95], [4.5, 4.3, 0.17], "shadow", ol=0), roof([-0.5, 0.0, 3.1], [4.3, 4.6, 2.6], RT, ridge=1.0, r=90)]
    q += step_gable(-0.5, -2.25, 3.1, 4.3, 2.6, B) + step_gable(-0.5, 2.25, 3.1, 4.3, 2.6, B)
    q += bands("s", -0.5, -2.42, 4.3, (1.0, 2.25, 3.05)) + [panel("s", -0.5, -2.42, 3.7, 3.4, 0.12, "stone_lt", d=0.06), panel("s", -0.5, -2.42, 4.75, 1.7, 0.12, "stone_lt", d=0.06)]
    q += [panel("s", -1.65, -2.42, 0.0, 1.0, 2.1, "primary", d=0.14), panel("s", -1.65, -2.42, 2.1, 1.0, 0.4, "shadow", d=0.12)]
    q += casement("s", 0.35, -2.42, 0.95, w=1.3, h=1.5, frame="daub_wh") + [panel("s", 0.35, -2.42, 1.62, 1.3, 0.07, "daub_wh", d=0.13),
                                                                           panel("s", -0.52, -2.42, 0.95, 0.38, 0.67, "primary", d=0.1), panel("s", 1.22, -2.42, 0.95, 0.38, 0.67, "primary", d=0.1)]
    q += [panel("s", -0.5, -2.42, 3.25, 0.8, 1.05, "primary", d=0.12)] + hoist(-0.5, -2.42, 4.5)
    q += casement("e", 0.0, 1.65, 1.0, w=0.8, h=1.1, frame="daub_wh") + casement("w", 0.0, -2.65, 1.0, w=0.8, h=1.1, frame="daub_wh") + casement("n", -0.5, 2.42, 1.0, w=1.0, h=1.2, frame="daub_wh")
    q += [box([2.2, 0.6, 0], [1.3, 3.0, 2.2], B), part("wedge", [2.25, 0.6, 2.2], RT, sz=[1.5, 3.2, 0.7]), panel("s", 2.2, -0.9, 0.0, 0.8, 1.8, "dark_wood", d=0.12)]
    q += chimney(-0.5, 0.6, 5.2, 6.7, sx=0.6, sy=0.6)
    return q


def bell_gable(cx, y, z, sx, rise, m, t=0.34, trim="lime"):
    """A bell gable at y above the wall head z: the shoulders drawn in under their scrolls, the waist, the round
    head, all edged in white."""
    h = rise + 0.25
    prof = ((1.0, 0.0, 0.16), (0.8, 0.16, 0.38), (0.58, 0.38, 0.62), (0.44, 0.62, 0.78))
    q = []
    for (k, a, b) in prof:
        q += [box([cx, y, z + h * a], [sx * k, t, h * (b - a)], m, ol=1 if a == 0.0 else 0)]
    r = sx * 0.22
    q += [cyl([cx, y, z + h * 0.78], r, t, m, n=12, r=[90, 0, 0]), cyl([cx, y - 0.02, z + h * 0.74], 0.42, t, trim, n=10, r=[90, 0, 0], ol=0),
          cyl([cx, y - 0.04, z + h * 0.74], 0.26, t, "shadow", n=8, r=[90, 0, 0], ol=0)]
    # the scrolls on the shoulders and the white edges
    for sg in (-1, 1):
        q += [cyl([cx + sg * sx * 0.45, y, z + h * 0.16 + 0.22], 0.3, t + 0.06, trim, n=8, r=[90, 0, 0], ol=0),
              cyl([cx + sg * sx * 0.34, y, z + h * 0.38 + 0.18], 0.24, t + 0.06, trim, n=8, r=[90, 0, 0], ol=0),
              box([cx + sg * sx * 0.25, y, z + h * 0.62], [0.12, t + 0.06, h * 0.18], trim, ol=0)]
    q += [box([cx, y, z + h * 0.78 + r - 0.02], [0.3, t + 0.06, 0.3], trim, ol=0), sph([cx, y, z + h * 0.78 + r + 0.36], [0.13, 0.13, 0.1], "gold", n=5, ol=0)]
    return q


def nl_bell():
    """The plastered house of the islands: ochre walls edged in white, a bell gable to the street and a plain one
    behind, tall shuttered windows, a flight of steps to the door."""
    W = "ochre"
    q = [box([0, 0.0, 0], [5.0, 4.4, 3.2], W), box([0, 0.0, 0], [5.1, 4.5, 0.5], "lime", ol=0)]
    q += [box([0, 0.0, 3.05], [5.2, 4.2, 0.17], "shadow", ol=0), roof([0, 0.0, 3.2], [4.2, 5.3, 2.5], RT, ridge=1.0, r=90)]
    q += bell_gable(0, -2.2, 3.2, 5.0, 2.5, W) + [roof([0, 2.2, 3.2], [0.34, 5.0, 2.36], W, ridge=1.0, r=90), box([0, 2.2, 3.2], [5.0, 0.4, 0.14], "lime", ol=0)]
    for sx_ in (-1, 1):
        q += [panel("s", sx_ * 2.36, -2.37, 0.5, 0.3, 2.7, "lime", d=0.07), panel("n", sx_ * 2.36, 2.37, 0.5, 0.3, 2.7, "lime", d=0.07)]
    q += [panel("s", 0, -2.37, 3.02, 5.0, 0.18, "lime", d=0.08)]
    q += [panel("s", 0.0, -2.37, 0.5, 1.5, 2.3, "lime", d=0.07), panel("s", 0.0, -2.37, 0.5, 1.05, 2.0, "primary", d=0.14), box([0, -2.75, 0], [1.9, 0.7, 0.25], "stone_lt", ol=0),
          box([0, -2.6, 0.25], [1.6, 0.4, 0.25], "stone_lt", ol=0)]
    for x in (-1.6, 1.6):
        q += casement("s", x, -2.37, 1.0, w=0.8, h=1.5, frame="lime", shut="primary")
    q += casement("s", 0.0, -2.37, 3.6, w=0.8, h=1.0, frame="lime", shut="primary")
    q += casement("e", 0.0, 2.5, 1.0, w=0.8, h=1.4, frame="lime", shut="primary") + casement("w", 0.0, -2.5, 1.0, w=0.8, h=1.4, frame="lime", shut="primary")
    q += casement("n", -1.3, 2.37, 1.0, w=0.8, h=1.4, frame="lime") + [panel("n", 1.2, 2.37, 0.0, 0.9, 2.0, "dark_wood", d=0.14)]
    return q


def nl_merchant():
    """The merchant's house: four floors of brick under a tall stepped gable, loft doors in the owner's colour one
    above the other under the hoist beam, a window each side on every floor, white bands."""
    B = "brick"
    q = [box([0, 0.0, 0], [4.4, 4.5, 6.2], B), box([0, 0.0, 0], [4.5, 4.6, 0.45], "plinth", ol=0)]
    q += [box([0, 0.0, 6.05], [4.6, 4.3, 0.17], "shadow", ol=0), roof([0, 0.0, 6.2], [4.3, 4.7, 2.9], RT, ridge=1.0, r=90)]
    q += step_gable(0, -2.25, 6.2, 4.4, 2.9, B, n=6) + step_gable(0, 2.25, 6.2, 4.4, 2.9, B, n=6)
    q += bands("s", 0, -2.42, 4.4, (2.55, 2.75, 4.45, 6.1)) + [panel("s", 0, -2.42, 7.3, 2.9, 0.12, "stone_lt", d=0.06)]
    q += [panel("s", -1.35, -2.42, 0.0, 1.0, 2.1, "dark_wood", d=0.14), panel("s", -1.35, -2.42, 2.1, 1.0, 0.35, "shadow", d=0.12)]
    q += casement("s", 0.85, -2.42, 0.9, w=1.5, h=1.45, frame="daub_wh") + [panel("s", 0.85, -2.42, 1.55, 1.5, 0.07, "daub_wh", d=0.13)]
    for z in (2.95, 4.65):
        q += [panel("s", 0.0, -2.42, z, 0.95, 1.4, "primary", d=0.12)] + casement("s", -1.45, -2.42, z + 0.1, w=0.75, h=1.2, frame="daub_wh") + casement("s", 1.45, -2.42, z + 0.1, w=0.75, h=1.2, frame="daub_wh")
        q += casement("e", 0.0, 2.2, z + 0.1, w=0.8, h=1.2, frame="daub_wh") + casement("w", 0.0, -2.2, z + 0.1, w=0.8, h=1.2, frame="daub_wh")
    q += [panel("s", 0.0, -2.42, 6.3, 0.85, 1.15, "primary", d=0.12)] + hoist(0.0, -2.42, 7.75)
    q += casement("n", 0.0, 2.42, 3.0, w=1.0, h=1.3, frame="daub_wh") + [panel("n", 0.0, 2.42, 0.0, 0.9, 2.0, "dark_wood", d=0.14)]
    q += chimney(0.0, 0.9, 8.3, 9.9, sx=0.6, sy=0.6)
    return q


def neck_gable(cx, y, z, sx, rise, m, t=0.34, trim="lime"):
    """A neck gable at y above the wall head z: the tall neck under a little pediment, a white scroll in each
    shoulder."""
    h = rise + 0.75
    q = [box([cx, y, z], [sx, t, h * 0.2], m), box([cx, y, z + h * 0.2], [sx * 0.46, t, h * 0.62], m, ol=0),
         box([cx, y, z + h * 0.82 - 0.03], [sx * 0.46 + 0.24, t + 0.1, 0.12], trim, ol=0), roof([cx, y, z + h * 0.82 + 0.09], [t + 0.1, sx * 0.46 + 0.24, h * 0.18], trim, ridge=1.0, r=90, ol=0)]
    for sg in (-1, 1):
        q += [cyl([cx + sg * sx * 0.34, y, z + h * 0.2 + 0.36], 0.42, t + 0.04, trim, n=10, r=[90, 0, 0], ol=0),
              cyl([cx + sg * sx * 0.29, y, z + h * 0.2 + 0.95], 0.2, t + 0.04, trim, n=8, r=[90, 0, 0], ol=0)]
    q += [box([cx, y, z + h * 0.2 - 0.03], [sx + 0.1, t + 0.1, 0.1], trim, ol=0)]
    return q


def nl_pair():
    """Two narrow houses wall to wall: a brick one under a stepped gable and a taller plastered one under a neck
    gable, each with its door, its windows and a loft door under a hoist beam."""
    B, W = "ijssel", "pastel_green"
    q = [box([-1.35, 0.0, 0], [2.6, 4.5, 5.0], B), box([1.35, 0.0, 0], [2.6, 4.5, 5.7], W), box([0, 0.0, 0], [5.4, 4.6, 0.45], "plinth", ol=0)]
    q += [roof([-1.35, 0.0, 5.0], [4.3, 2.8, 2.0], RT, ridge=1.0, r=90), roof([1.35, 0.0, 5.7], [4.3, 2.8, 2.0], RT, ridge=1.0, r=90)]
    q += step_gable(-1.35, -2.25, 5.0, 2.6, 2.0, B, n=4, span=2.8) + step_gable(-1.35, 2.25, 5.0, 2.6, 2.0, B, n=4, span=2.8)
    q += neck_gable(1.35, -2.25, 5.7, 2.6, 2.0, W) + [roof([1.35, 2.25, 5.7], [0.34, 2.6, 1.9], W, ridge=1.0, r=90)]
    q += bands("s", -1.35, -2.42, 2.6, (2.6, 4.9), m="daub_wh") + bands("s", 1.35, -2.42, 2.6, (2.8, 5.55), m="lime")
    for (x, zz, dz) in ((-1.35, (2.95,), 0.0), (1.35, (3.1,), 0.0)):
        q += [panel("s", x - 0.65, -2.42, 0.0, 0.85, 2.05, "primary" if x > 0 else "dark_wood", d=0.14)]
        q += casement("s", x + 0.6, -2.42, 0.95, w=0.8, h=1.35, frame="daub_wh")
        for z in zz:
            q += casement("s", x - 0.65, -2.42, z, w=0.7, h=1.3, frame="daub_wh") + casement("s", x + 0.65, -2.42, z, w=0.7, h=1.3, frame="daub_wh")
    q += [panel("s", -1.35, -2.42, 5.1, 0.7, 1.0, "primary", d=0.12)] + hoist(-1.35, -2.42, 6.35, length=0.8)
    q += [panel("s", 1.35, -2.42, 6.35, 0.6, 0.95, "primary", d=0.12)] + hoist(1.35, -2.42, 7.5, length=0.8)
    for z in (1.0, 3.1):
        q += casement("e", 0.0, 2.65, z, w=0.8, h=1.2, frame="daub_wh") + casement("w", 0.0, -2.65, z, w=0.8, h=1.2, frame="daub_wh")
    q += [panel("n", -1.35, 2.42, 0.0, 0.85, 2.0, "dark_wood", d=0.14), panel("n", 1.35, 2.42, 0.0, 0.85, 2.0, "dark_wood", d=0.14)]
    q += casement("n", -1.35, 2.42, 3.0, w=0.8, h=1.2, frame="daub_wh") + casement("n", 1.35, 2.42, 3.1, w=0.8, h=1.2, frame="daub_wh")
    q += chimney(-1.35, 0.8, 6.3, 7.5, sx=0.55, sy=0.55, m="brick") + chimney(1.35, 0.8, 7.0, 8.2, sx=0.55, sy=0.55, m="brick")
    return q


ZEXP.update({"en_house": 1.8, "en_house_b": 1.8, "en_house_c": 1.7, "en_house_d": 1.7, "fr_house": 1.85, "fr_house_b": 1.8, "fr_house_c": 1.7, "fr_house_d": 1.7,
             "nl_house": 1.8, "nl_house_b": 1.8, "nl_house_c": 1.65, "nl_house_d": 1.7})
piece("en_house", en_cottage())
piece("en_house_b", en_brick())
piece("en_house_c", en_merchant())
piece("en_house_d", en_townhouse())
piece("fr_house", fr_creole())
piece("fr_house_b", fr_colombage())
piece("fr_house_c", fr_galleries())
piece("fr_house_d", fr_pavillon())
piece("nl_house", nl_step())
piece("nl_house_b", nl_bell())
piece("nl_house_c", nl_merchant())
piece("nl_house_d", nl_pair())
# (end of the towns pass, piece 9)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 10 (2026-11-26, the main session's models): the churches of the West pack's nations. After
# piece 9 an English, a French or a Dutch town had its own houses round the Spanish church: a bell gable, a domed
# sanctuary, two towers under tile caps. Each nation now has its chapel, its parish church and its great church on the
# same three plots (TownPlan.SKIN; the plan lays out "chapel", "church" and "cathedral"). The English: squared pale
# stone, a west tower with battlements and pinnacles, a clock, buttresses, a lead spire on the great church. The
# French: limewashed walls with stone dressings under a steep roof, a round apse, a needle spire riding the ridge, two
# towers capped a l'imperiale and a fleche over the crossing. The Dutch: brick with white bands under stepped gables,
# an open bell turret under a pear shaped cap, the eight sided preaching church, a tower crowned by two open lanterns.
MAT.update({"lead": [0.55, 0.58, 0.62], "ashlar": [0.80, 0.77, 0.70], "ashlar_dk": [0.60, 0.57, 0.51]})


def battlements(cx, cy, z, side, m, h=0.6, n=3, t=0.32):
    """Merlons round the head of a square tower, n to a face, the corners solid."""
    hs = side / 2
    w = side / (2 * n - 1)
    q = []
    for i in range(n):
        o = -hs + w / 2 + 2 * w * i
        q += [box([cx + o, cy - hs + t / 2, z], [w, t, h], m, ol=0), box([cx + o, cy + hs - t / 2, z], [w, t, h], m, ol=0),
              box([cx - hs + t / 2, cy + o, z], [t, w, h], m, ol=0), box([cx + hs - t / 2, cy + o, z], [t, w, h], m, ol=0)]
    return q


def pinnacles(cx, cy, z, side, m, h=1.3):
    hs = side / 2 - 0.16
    q = []
    for sx_ in (-1, 1):
        for sy_ in (-1, 1):
            q += [box([cx + sx_ * hs, cy + sy_ * hs, z], [0.36, 0.36, h * 0.45], m, ol=0), cone([cx + sx_ * hs, cy + sy_ * hs, z + h * 0.45], 0.3, h * 0.6, m, n=4, ol=0)]
    return q


def needle(cx, cy, z, r, h, m, n=8, top="cross"):
    """A spire: a cone of n sides with a cross or a gilt cock on its point."""
    q = [cone([cx, cy, z], r, h, m, n=n)]
    if top == "cross":
        q += cross(cx, cy, z + h - 0.2, h=1.0, w=0.6, t=0.13)
    elif top == "cock":
        q += [cyl([cx, cy, z + h - 0.15], 0.05, 0.7, "iron", n=4, ol=0), sph([cx, cy, z + h + 0.3], [0.13, 0.13, 0.1], "gold", n=5, ol=0),
              box([cx, cy, z + h + 0.5], [0.55, 0.07, 0.3], "gold", ol=0)]
    return q


def onion(cx, cy, z, r, m="lead", top="cock"):
    """The pear shaped cap of a Dutch turret: the bulb, its drawn out neck, a gilt cock or a ball."""
    q = [sph([cx, cy, z + r * 0.7], [r, r, r * 0.75], m, n=8), cone([cx, cy, z + r * 1.2], r * 0.5, r * 1.5, m, n=8, ol=0)]
    zt = z + r * 2.7
    if top == "cock":
        q += [cyl([cx, cy, zt - 0.15], 0.05, 0.6, "iron", n=4, ol=0), sph([cx, cy, zt + 0.25], [0.13, 0.13, 0.1], "gold", n=5, ol=0), box([cx, cy, zt + 0.45], [0.5, 0.07, 0.28], "gold", ol=0)]
    else:
        q += [sph([cx, cy, zt], [0.15, 0.15, 0.12], "gold", n=5, ol=0)]
    return q


def open_lantern(cx, cy, z, r, h, m="daub_wh", n=8, bell=True):
    """An open stage of posts between a floor and a cornice, the bell hanging in it."""
    q = [cyl([cx, cy, z], r * 1.08, 0.18, m, n=n)]
    for i in range(n):
        a = math.radians(360.0 * i / n + 180.0 / n)
        q.append(box([cx + (r - 0.1) * math.cos(a), cy + (r - 0.1) * math.sin(a), z + 0.18], [0.15, 0.15, h - 0.36], m, ol=0))
    if bell:
        q.append(sph([cx, cy, z + h * 0.45], [r * 0.42, r * 0.42, r * 0.42], "bell", n=6, ol=0))
    q.append(cyl([cx, cy, z + h - 0.18], r * 1.12, 0.18, m, n=n))
    return q


def clock_s(x, wall, z, r=0.6):
    """A clock face on a south wall."""
    return [cyl([x, wall - 0.03, z], r, 0.1, "daub_wh", n=12, r=[90, 0, 0], ol=0), box([x, wall - 0.15, z], [0.07, 0.05, r * 0.75], "shadow", ol=0),
            box([x + r * 0.25, wall - 0.15, z - 0.035], [r * 0.5, 0.05, 0.07], "shadow", ol=0)]


def rose_s(x, wall, z, r, frame="stone_lt"):
    """A round window on a south wall."""
    return [cyl([x, wall - 0.03, z], r, 0.1, frame, n=12, r=[90, 0, 0], ol=0), cyl([x, wall - 0.06, z], r * 0.74, 0.1, "shadow", n=12, r=[90, 0, 0], ol=0)]


def framed(face, a, wall, z, w, h, frame, bars=0):
    """A tall church window: its frame, the dark of the glass, `bars` 1 a mullion, 2 a mullion and a transom."""
    q = [panel(face, a, wall, z - 0.08, w + 0.26, h + 0.22, frame, d=0.07), panel(face, a, wall, z, w, h, "shadow", d=0.11)]
    if bars >= 1:
        q.append(panel(face, a, wall, z, 0.07, h, frame, d=0.13))
    if bars >= 2:
        q.append(panel(face, a, wall, z + h * 0.58, w, 0.07, frame, d=0.13))
    return q


def step_gable_x(x, cy, z, sy, rise, m, n=5, t=0.34, cap="stone_lt", span=None):
    """step_gable for a gable that faces east or west: it stands at x, the house sy wide along y."""
    S = span if span else sy + 0.3
    h = (rise + 0.55) / float(n)
    q = []
    for i in range(n):
        w = sy if i == 0 else max(0.62, S * (1.0 - i * h / rise) + 0.3)
        q += [box([x, cy, z + h * i], [t, w, h], m, ol=1 if i == 0 else 0), box([x, cy, z + h * (i + 1) - 0.03], [t + 0.1, w + 0.12, 0.09], cap, ol=0)]
    zt = z + h * n
    q += [box([x, cy, zt], [t, 0.3, 0.45], m, ol=0), box([x, cy, zt + 0.45], [t + 0.1, 0.42, 0.08], cap, ol=0), sph([x, cy, zt + 0.6], [0.13, 0.13, 0.1], "gold", n=5, ol=0)]
    return q


# ---- the English
def _en_tower(tx, ty, ts, th, S, D, stages, door_w=1.2, spire=None, flag=True):
    """The west tower: a plinth, string courses at `stages`, angle buttresses to the street, the door under its arch,
    a window, the clock, the bell openings on every face, battlements and pinnacles; a lead spire or the flag."""
    hs = ts / 2
    wall = ty - hs
    q = [box([tx, ty, 0], [ts, ts, th], S), box([tx, ty, 0], [ts + 0.14, ts + 0.14, 0.6], D, ol=0)]
    q += [box([tx, ty, z], [ts + 0.16, ts + 0.16, 0.16], D, ol=0) for z in (stages[0], stages[1], th - 0.16)]
    q += [box([tx + sx_ * (hs + 0.05), wall - 0.05, 0], [0.62, 0.62, stages[1] - 0.6], S, ol=0) for sx_ in (-1, 1)]
    q += [panel("s", tx, wall, 0, door_w + 0.7, door_w * 1.42 + 0.95, D, d=0.06)] + arch(tx, wall - 0.03, 0, door_w, door_w * 1.42, "dark_wood")
    q += framed("s", tx, wall, stages[0] - 1.75, 0.75, 1.3, D, bars=1)
    q += clock_s(tx, wall, (stages[0] + stages[1]) / 2 + 0.1, r=min(0.75, ts * 0.19))
    zb = stages[1] + 0.55
    hb = th - stages[1] - 1.25
    for (face, a, wl) in (("s", tx, wall), ("n", tx, ty + hs), ("e", ty, tx + hs), ("w", ty, tx - hs)):
        q += [panel(face, a - ts * 0.16, wl, zb, ts * 0.17, hb, "shadow", d=0.1), panel(face, a + ts * 0.16, wl, zb, ts * 0.17, hb, "shadow", d=0.1)]
        q += [panel(face, a, wl, zb + hb * k, ts * 0.56, 0.07, D, d=0.12) for k in (0.3, 0.6)]
    q += battlements(tx, ty, th, ts, S) + pinnacles(tx, ty, th, ts, S, h=1.3 if spire is None else 1.8)
    if spire is not None:
        q += [cyl([tx, ty, th], spire[0] * 1.05, 0.3, D, n=8, ol=0)] + needle(tx, ty, th + 0.3, spire[0], spire[1], "lead", n=8, top="cock")
    elif flag:
        q += [cyl([tx, ty, th], 0.07, 2.7, "dark_wood", n=5, ol=0), box([tx + 0.8, ty, th + 1.75], [1.6, 0.08, 0.95], "primary", ol=0)]
    return q


def en_chapel():
    """A chapel of squared pale stone: a steep roof, a gabled porch, a bellcote under a lead cap astride the gable,
    buttresses, an east window."""
    S, D = "ashlar", "ashlar_dk"
    q = [box([0, 0.75, 0], [4.6, 6.6, 3.6], S), box([0, 0.75, 0], [4.72, 6.72, 0.55], D, ol=0)]
    q += gable_roof(0, 0.75, 3.6, 4.6, 6.6, 2.7, S, along="y", over=0.35)
    q += [box([0, -3.3, 0], [2.2, 1.5, 2.3], S)] + gable_roof(0, -3.3, 2.3, 2.2, 1.5, 1.1, S, along="y", over=0.2, verge=0.1) + arch(0, -4.07, 0, 1.0, 1.35, "dark_wood")
    q += [box([0, -2.3, 5.5], [1.2, 1.2, 1.7], S), panel("s", 0, -2.9, 5.95, 0.5, 0.9, "shadow"), panel("e", -2.3, 0.6, 5.95, 0.5, 0.9, "shadow"), panel("w", -2.3, -0.6, 5.95, 0.5, 0.9, "shadow"),
          box([0, -2.3, 7.2], [1.4, 1.4, 0.14], D, ol=0), cone([0, -2.3, 7.34], 0.95, 1.6, "lead", n=4)] + cross(0, -2.3, 8.75, h=0.9, w=0.55, t=0.12)
    q += [box([sx_ * 2.5, y, 0], [0.5, 0.7, 2.9], S, ol=0) for sx_ in (-1, 1) for y in (-1.9, 0.75, 3.4)]
    for y in (-0.55, 2.1):
        q += framed("e", y, 2.3, 1.2, 0.65, 1.8, D, bars=1) + framed("w", y, -2.3, 1.2, 0.65, 1.8, D, bars=1)
    q += framed("n", 0, 4.05, 1.3, 1.3, 2.3, D, bars=1)
    return q


def en_church():
    """The parish church: a west tower with battlements, pinnacles, a clock and the flag; a nave with buttresses and
    tall windows under a steep roof; a lower chancel with its east window."""
    S, D = "ashlar", "ashlar_dk"
    q = [box([0, 1.0, 0], [6.0, 8.4, 5.0], S), box([0, 1.0, 0], [6.12, 8.52, 0.6], D, ol=0)]
    q += gable_roof(0, 1.0, 5.0, 6.0, 8.4, 3.0, S, along="y", over=0.35)
    q += [box([0, 6.0, 0], [4.4, 1.8, 3.8], S)] + gable_roof(0, 6.0, 3.8, 4.4, 1.8, 2.3, S, along="y", over=0.25) + framed("n", 0, 6.9, 1.2, 1.6, 2.4, D, bars=1)
    q += _en_tower(0.0, -4.9, 3.4, 11.0, S, D, (4.3, 7.7))
    q += [box([sx_ * 3.2, y, 0], [0.55, 0.8, 4.0], S, ol=0) for sx_ in (-1, 1) for y in (-2.9, -0.1, 2.7, 5.0)]
    for y in (-1.5, 1.3, 3.85):
        q += framed("e", y, 3.0, 1.5, 0.8, 2.6, D, bars=1) + framed("w", y, -3.0, 1.5, 0.8, 2.6, D, bars=1)
    return q


def en_cathedral():
    """The great church: a tall west tower under a lead spire, the nave with its clerestory over lean-to aisles,
    buttresses, the chancel with a great east window."""
    S, D = "ashlar", "ashlar_dk"
    q = [box([0, 0.9, 0], [5.4, 9.6, 7.4], S)] + [box([sx_ * 3.6, 0.9, 0], [1.9, 9.6, 4.2], S) for sx_ in (-1, 1)]
    q += [box([0, 0.9, 0], [9.22, 9.72, 0.6], D, ol=0)]
    q += gable_roof(0, 0.9, 7.4, 5.4, 9.6, 2.8, S, along="y", over=0.3)
    q += [part("wedge", [3.7, 0.9, 4.2], RT, sz=[2.3, 9.9, 1.2]), part("wedge", [-3.7, 0.9, 4.2], RT, sz=[2.3, 9.9, 1.2], r=180)]
    for y in (-2.6, -0.2, 2.2, 4.6):
        q += [panel("e", y, 2.7, 5.75, 0.7, 1.25, "shadow", d=0.1), panel("w", y, -2.7, 5.75, 0.7, 1.25, "shadow", d=0.1)]
        q += framed("e", y, 4.55, 1.3, 0.75, 2.2, D, bars=1) + framed("w", y, -4.55, 1.3, 0.75, 2.2, D, bars=1)
    q += [box([sx_ * 4.75, y, 0], [0.5, 0.7, 3.9], S, ol=0) for sx_ in (-1, 1) for y in (-3.8, -1.4, 1.0, 3.4, 5.6)]
    q += [box([0, 6.6, 0], [5.0, 2.2, 6.0], S)] + gable_roof(0, 6.6, 6.0, 5.0, 2.2, 2.5, S, along="y", over=0.25)
    q += [panel("n", 0, 7.7, 1.6, 2.5, 3.6, D, d=0.07), panel("n", 0, 7.7, 1.7, 2.1, 3.3, "shadow", d=0.11)] + [panel("n", x, 7.7, 1.7, 0.09, 3.3, D, d=0.13) for x in (-0.5, 0.5)]
    q += _en_tower(0.0, -5.9, 4.0, 13.0, S, D, (5.0, 9.0), door_w=1.5, spire=(1.5, 6.0))
    return q


# ---- the French
def fr_chapel():
    """A limewashed chapel on a stone sill: a steep roof, a round apse under its cone, the door in a stone surround
    under a round window, a needle spire riding the ridge, a sacristy."""
    W = "lime"
    q = [box([0, -0.2, 0], [4.6, 6.2, 3.8], W), box([0, -0.2, 0], [4.72, 6.32, 0.55], "stone_lt", ol=0)]
    q += gable_roof(0, -0.2, 3.8, 4.6, 6.2, 3.0, W, along="y", over=0.35)
    q += [cyl([0, 2.9, 0], 2.3, 3.6, W, n=10), cone([0, 2.9, 3.6], 2.6, 2.3, RT, n=10)]
    q += [panel("s", 0, -3.3, 0, 2.0, 3.0, "stone_lt", d=0.06)] + arch(0, -3.33, 0, 1.2, 1.9, "dark_wood") + rose_s(0, -3.3, 4.25, 0.5)
    q += [box([0, -2.2, 6.2], [1.0, 1.0, 1.5], W), box([0, -2.2, 7.7], [1.2, 1.2, 0.14], "stone_lt", ol=0), panel("s", 0, -2.7, 6.75, 0.4, 0.75, "shadow"),
          panel("e", -2.2, 0.5, 6.75, 0.4, 0.75, "shadow"), panel("w", -2.2, -0.5, 6.75, 0.4, 0.75, "shadow")] + needle(0, -2.2, 7.84, 0.62, 3.6, RT, n=8)
    for y in (-1.7, 0.6):
        q += framed("e", y, 2.3, 1.3, 0.65, 1.9, "stone_lt") + framed("w", y, -2.3, 1.3, 0.65, 1.9, "stone_lt")
    q += [box([2.9, 1.5, 0], [1.3, 2.2, 2.3], W), part("wedge", [2.95, 1.5, 2.3], RT, sz=[1.6, 2.5, 0.9])]
    return q


def fr_church():
    """The parish church: a steep roof over a tall nave, short transept arms, a round apse, a front with stone
    pilasters and a rose, the clocher on the ridge: a square stage, an open lantern, a tall needle."""
    W = "lime"
    q = [box([0, -0.6, 0], [6.0, 9.6, 5.6], W), box([0, -0.6, 0], [6.12, 9.72, 0.6], "stone_lt", ol=0)]
    q += gable_roof(0, -0.6, 5.6, 6.0, 9.6, 3.4, W, along="y", over=0.35)
    for sx_ in (-1, 1):
        q += [box([sx_ * 3.6, 1.6, 0], [1.6, 3.0, 4.8], W)] + gable_roof(sx_ * 3.3, 1.6, 4.8, 2.2, 3.0, 2.4, W, along="x", over=0.25)
        q += framed("e" if sx_ > 0 else "w", 1.6, sx_ * 4.4, 1.5, 0.85, 2.3, "stone_lt")
    q += [cyl([0, 4.2, 0], 3.0, 5.0, W, n=10), cone([0, 4.2, 5.0], 3.3, 2.8, RT, n=10)]
    fy = -5.4
    q += [box([sx_ * 2.75, fy - 0.08, 0], [0.5, 0.2, 5.6], "stone_lt", ol=0) for sx_ in (-1, 1)] + [box([0, fy - 0.08, 5.42], [6.2, 0.24, 0.22], "stone_lt", ol=0)]
    q += [panel("s", 0, fy, 0, 2.6, 3.7, "stone_lt", d=0.06)] + arch(0, fy - 0.03, 0, 1.6, 2.3, "dark_wood") + rose_s(0, fy, 4.6, 0.7)
    cy_ = -4.0
    q += [box([0, cy_, 7.6], [1.9, 1.9, 2.0], W), box([0, cy_, 9.6], [2.15, 2.15, 0.18], "stone_lt", ol=0)]
    q += [panel("s", 0, cy_ - 0.95, 8.3, 0.6, 1.0, "shadow"), panel("e", cy_, 0.95, 8.3, 0.6, 1.0, "shadow"), panel("w", cy_, -0.95, 8.3, 0.6, 1.0, "shadow")]
    q += open_lantern(0, cy_, 9.78, 0.95, 1.9, m="lime", n=8) + needle(0, cy_, 11.68, 1.05, 5.2, RT, n=8)
    for y in (-3.4, -1.0):
        q += framed("e", y, 3.0, 1.7, 0.8, 2.6, "stone_lt") + framed("w", y, -3.0, 1.7, 0.8, 2.6, "stone_lt")
    return q


def fr_cathedral():
    """The great church: a front of stone pilasters under a pediment with a rose, between two towers capped a
    l'imperiale; a tall nave over lean-to aisles, a transept as high as the nave, a fleche over the crossing, a round
    apse."""
    W = "lime"
    q = [box([0, 0.2, 0], [5.4, 10.4, 7.6], W)] + [box([sx_ * 3.6, 0.2, 0], [1.9, 10.4, 4.4], W) for sx_ in (-1, 1)]
    q += [box([0, 0.2, 0], [9.22, 10.52, 0.6], "stone_lt", ol=0)]
    q += gable_roof(0, 0.2, 7.6, 5.4, 10.4, 3.4, W, along="y", over=0.3)
    q += [part("wedge", [3.7, 0.2, 4.4], RT, sz=[2.3, 10.7, 1.3]), part("wedge", [-3.7, 0.2, 4.4], RT, sz=[2.3, 10.7, 1.3], r=180)]
    ty = 1.9
    q += [box([0, ty, 0], [9.6, 3.2, 7.2], W)] + gable_roof(0, ty, 7.2, 9.6, 3.2, 3.0, W, along="x", over=0.3)
    for sx_ in (-1, 1):
        q += framed("e" if sx_ > 0 else "w", ty, sx_ * 4.8, 2.0, 1.0, 3.4, "stone_lt")
        for y in (-3.4, -1.2):
            q += framed("e" if sx_ > 0 else "w", y, sx_ * 4.55, 1.4, 0.75, 2.2, "stone_lt") + [panel("e" if sx_ > 0 else "w", y, sx_ * 2.7, 5.9, 0.7, 1.2, "shadow", d=0.1)]
    q += [cyl([0, ty, 10.3], 0.75, 1.5, "lead", n=8)] + needle(0, ty, 11.8, 0.85, 6.0, RT, n=8)
    q += [cyl([0, 5.4, 0], 2.7, 6.6, W, n=10), cone([0, 5.4, 6.6], 3.0, 3.0, RT, n=10)]
    fy = -5.0
    q += [box([0, fy - 0.35, 0], [5.6, 0.7, 8.4], W), roof([0, fy - 0.35, 8.4], [0.7, 5.8, 1.7], "stone_lt", ridge=1.0, r=90)]
    q += [box([0, fy - 0.72, 8.3], [5.9, 0.12, 0.2], "stone_lt", ol=0), box([0, fy - 0.72, 4.3], [5.6, 0.12, 0.18], "stone_lt", ol=0)]
    q += [box([x, fy - 0.74, 0], [0.42, 0.14, 8.3], "stone_lt", ol=0) for x in (-2.55, -1.25, 1.25, 2.55)]
    q += [panel("s", 0, fy - 0.7, 0, 2.1, 3.7, "stone_lt", d=0.06)] + arch(0, fy - 0.73, 0, 1.5, 2.4, "dark_wood") + rose_s(0, fy - 0.7, 6.3, 0.95)
    for sx_ in (-1, 1):
        tx, tyy = sx_ * 3.7, -6.2
        q += [box([tx, tyy, 0], [2.6, 2.6, 10.4], W), box([tx, tyy, 0], [2.72, 2.72, 0.6], "stone_lt", ol=0), box([tx, tyy, 10.4], [2.9, 2.9, 0.26], "stone_lt")]
        q += [panel("s", tx, tyy - 1.3, 0.6, 0.8, 1.7, "shadow"), panel("s", tx, tyy - 1.3, 4.9, 0.6, 1.5, "shadow"), panel("s", tx, tyy - 1.3, 7.7, 0.8, 1.9, "shadow"),
              panel("e" if sx_ > 0 else "w", tyy, tx + sx_ * 1.3, 7.7, 0.8, 1.9, "shadow"), panel("n", tx, tyy + 1.3, 7.7, 0.8, 1.9, "shadow")]
        q += [cyl([tx, tyy, 10.66], 1.9, 2.4, RT, n=4, rad2=0.62)] + open_lantern(tx, tyy, 13.06, 0.55, 1.0, m="lime", n=8, bell=False)
        q += needle(tx, tyy, 14.06, 0.6, 1.8, RT, n=8)
    return q


# ---- the Dutch
def nl_chapel():
    """A brick preaching house: stepped gables front and back, white bands, tall windows in white frames, the door in
    the owner's colour under a round window, an open bell turret under a pear shaped cap astride the ridge."""
    B = "brick"
    q = [box([0, 0.0, 0], [4.6, 7.6, 4.2], B), box([0, 0.0, 0], [4.72, 7.72, 0.5], "plinth", ol=0)]
    q += [box([0, 0.0, 4.05], [4.8, 7.4, 0.17], "shadow", ol=0), roof([0, 0.0, 4.2], [7.4, 4.9, 2.9], RT, ridge=1.0, r=90)]
    q += step_gable(0, -3.8, 4.2, 4.6, 2.9, B, n=5) + step_gable(0, 3.8, 4.2, 4.6, 2.9, B, n=5)
    q += bands("s", 0, -3.97, 4.6, (2.95, 4.1)) + [panel("s", 0, -3.97, 5.3, 2.6, 0.12, "stone_lt", d=0.06)]
    q += [panel("s", 0, -3.97, 0, 1.7, 2.7, "daub_wh", d=0.06), panel("s", 0, -3.97, 0, 1.2, 2.35, "primary", d=0.14)] + rose_s(0, -3.97, 3.55, 0.48, frame="daub_wh")
    for y in (-2.2, 0.0, 2.2):
        q += framed("e", y, 2.3, 1.2, 0.75, 2.3, "daub_wh", bars=2) + framed("w", y, -2.3, 1.2, 0.75, 2.3, "daub_wh", bars=2)
    q += framed("n", 0, 3.97, 1.4, 1.0, 2.2, "daub_wh", bars=2)
    q += [box([0, 0.0, 6.4], [1.1, 1.1, 1.0], "daub_wh")] + open_lantern(0, 0.0, 7.4, 0.6, 1.3, n=8) + onion(0, 0.0, 8.7, 0.55, top="ball")
    return q


def nl_church():
    """The eight sided preaching church: brick walls with a tall window in a white frame on every side, the roof
    rising to an open lantern under a pear shaped cap and a gilt cock, a porch under a white pediment with the door
    in the owner's colour, the consistory behind under a stepped gable."""
    B = "brick"
    R = 4.3
    ap = R * math.cos(math.pi / 8)
    cy_ = 0.9
    q = [cyl([0, cy_, 0], R, 5.4, B, n=8), cyl([0, cy_, 0], R + 0.08, 0.55, "plinth", n=8, ol=0), cyl([0, cy_, 5.22], R + 0.12, 0.2, "daub_wh", n=8, ol=0)]
    q += [cyl([0, cy_, 5.3], R + 0.3, 0.14, "shadow", n=8, ol=0), cyl([0, cy_, 5.44], R + 0.35, 4.4, RT, n=8, rad2=1.0)]
    q += [cyl([0, cy_, 9.84], 1.05, 0.5, "daub_wh", n=8)] + open_lantern(0, cy_, 10.34, 0.95, 1.9, n=8) + onion(0, cy_, 12.24, 0.9, top="cock")
    for (face, a, wall) in (("e", cy_, ap), ("w", cy_, -ap), ("n", 0, cy_ + ap)):
        q += framed(face, a, wall, 1.4, 1.0, 3.0, "daub_wh", bars=2)
    for k in (45, 135, 225, 315):
        a = math.radians(k)
        px, py = (ap + 0.02) * math.cos(a), cy_ + (ap + 0.02) * math.sin(a)
        q += [box([px, py, 1.32], [0.08, 1.26, 3.2], "daub_wh", r=k, ol=0), box([px + 0.03 * math.cos(a), py + 0.03 * math.sin(a), 1.4], [0.1, 1.0, 3.0], "shadow", r=k, ol=0),
              box([px + 0.05 * math.cos(a), py + 0.05 * math.sin(a), 1.4], [0.1, 0.07, 3.0], "daub_wh", r=k, ol=0)]
    fy = cy_ - ap
    q += [box([0, fy - 1.0, 0], [3.0, 2.0, 3.6], B), roof([0, fy - 1.0, 3.6], [2.2, 3.3, 1.5], RT, ridge=1.0, r=90), roof([0, fy - 2.06, 3.6], [0.1, 3.0, 1.36], "daub_wh", ridge=1.0, r=90, ol=0)]
    q += [panel("s", 0, fy - 2.0, 0, 1.8, 2.9, "daub_wh", d=0.06), panel("s", 0, fy - 2.0, 0, 1.3, 2.5, "primary", d=0.14), box([0, fy - 2.0, 3.5], [3.2, 0.2, 0.16], "daub_wh", ol=0)]
    by = cy_ + ap + 1.2
    q += [box([0, by, 0], [3.4, 2.4, 3.0], B), roof([0, by, 3.0], [2.4, 3.7, 1.6], RT, ridge=1.0, r=90)] + step_gable(0, by + 1.2, 3.0, 3.4, 1.6, B, n=3)
    q += framed("n", 0, by + 1.37, 1.0, 0.9, 1.5, "daub_wh", bars=2)
    return q


def nl_cathedral():
    """The great church: a brick tower banded in white with a clock, crowned by two open lanterns and a pear shaped
    cap with a gilt cock; a tall nave under a stepped gable, each bay of the aisles under its own cross gable."""
    B = "brick"
    q = [box([0, 1.4, 0], [5.4, 10.4, 7.2], B), box([0, 1.4, 0], [9.52, 10.52, 0.6], "plinth", ol=0)]
    q += [box([0, 1.4, 7.05], [5.6, 10.2, 0.17], "shadow", ol=0), roof([0, 1.4, 7.2], [10.2, 5.7, 3.2], RT, ridge=1.0, r=90)]
    q += step_gable(0, 6.6, 7.2, 5.4, 3.2, B, n=6) + framed("n", 0, 6.77, 2.0, 1.6, 4.0, "daub_wh", bars=2)
    for sx_ in (-1, 1):
        for y in (-2.1, 1.4, 4.9):
            q += [box([sx_ * 3.7, y, 0], [2.0, 3.3, 4.8], B), roof([sx_ * 3.5, y, 4.8], [2.4, 3.5, 2.0], RT, ridge=1.0)]
            q += step_gable_x(sx_ * 4.7, y, 4.8, 3.3, 2.0, B, n=4)
            q += framed("e" if sx_ > 0 else "w", y, sx_ * 4.87, 1.3, 0.9, 2.8, "daub_wh", bars=2)
    tx, ty, ts, th = 0.0, -5.75, 3.8, 10.8
    hs = ts / 2
    wall = ty - hs
    q += [box([tx, ty, 0], [ts, ts, th], B), box([tx, ty, 0], [ts + 0.14, ts + 0.14, 0.6], "plinth", ol=0)]
    q += [box([tx, ty, z], [ts + 0.12, ts + 0.12, 0.15], "daub_wh", ol=0) for z in (3.7, 4.0, 7.1, 7.4)]
    for sx_ in (-1, 1):
        q += quoins("s", tx + sx_ * (hs - 0.2), wall, 0.6, th - 0.3, m="daub_wh", n=15)
    q += [panel("s", tx, wall, 0, 2.0, 3.2, "daub_wh", d=0.06), panel("s", tx, wall, 0, 1.4, 2.8, "primary", d=0.14)]
    q += framed("s", tx, wall, 4.5, 0.9, 2.2, "daub_wh", bars=2) + clock_s(tx, wall, 9.0, 0.78)
    q += [panel("e", ty, tx + hs, 8.2, 0.8, 1.7, "shadow"), panel("w", ty, tx - hs, 8.2, 0.8, 1.7, "shadow"), panel("n", tx, ty + hs, 8.2, 0.8, 1.7, "shadow")]
    # the crown: a white balustrade, the bell lantern, a second lantern, the cap
    q += [box([tx, ty, th], [ts + 0.3, ts + 0.3, 0.22], "daub_wh"), box([tx, ty, th + 0.22], [ts + 0.05, ts + 0.05, 0.5], "daub_wh", ol=0), box([tx, ty, th + 0.3], [ts - 0.35, ts - 0.35, 0.44], "shadow", ol=0)]
    q += [sph([tx + sx_ * (hs - 0.05), ty + sy_ * (hs - 0.05), th + 0.85], [0.17, 0.17, 0.14], "daub_wh", n=5, ol=0) for sx_ in (-1, 1) for sy_ in (-1, 1)]
    q += [cyl([tx, ty, th + 0.22], 1.5, 0.6, "daub_wh", n=8)] + open_lantern(tx, ty, th + 0.82, 1.35, 2.4, n=8)
    q += open_lantern(tx, ty, th + 3.22, 0.85, 1.5, n=8, bell=False) + onion(tx, ty, th + 4.72, 0.8, top="cock")
    return q


piece("en_chapel", en_chapel(), Y8)
piece("en_church", en_church(), Y8)
piece("en_cathedral", en_cathedral(), Y8)
piece("fr_chapel", fr_chapel(), Y8)
piece("fr_church", fr_church(), Y8)
piece("fr_cathedral", fr_cathedral(), Y8)
piece("nl_chapel", nl_chapel(), Y8)
piece("nl_church", nl_church(), Y8)
piece("nl_cathedral", nl_cathedral(), Y8)
# (end of the towns pass, piece 10)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 11 (2026-11-26, the main session's models): the great house and the warehouse of the West
# pack's nations. After piece 10 an English, a French or a Dutch town had its own houses and churches round the Spanish
# governor's house (coquina under a low tiled hip, an arcade and a long balcony) and plank warehouses on its quay. Each
# nation now has its great house on the plan's "mansion" plot and its warehouse on the quay's "warehouse" plots
# (TownPlan.SKIN). The English: the King's House, brick in the artisan manner of the 1650s (Bacon's Castle in
# Virginia, St Nicholas Abbey and Drax Hall in Barbados), coped gables, a porch tower, stacks of diagonal shafts; the
# wharf warehouse, a boarded loft over brick with its lucam jettied out over the cart doors. The French: the
# governor's hotel, a corps de logis between two pavilions under tall roofs, a perron, a pediment; the King's
# storehouse, a long stuccoed range under a steep hip with loading lucarnes. The Dutch: the governor's house in the
# manner of a town hall at home, brick with white bands between stepped gables, a double stair to the door, cross
# windows with their lower shutters in the owner's colour; three pakhuizen wall to wall under spout gables, a column
# of loft doors under each hoist.
def coped_gable(cx, cy, z, span, rise, m, along="x", t=0.4, cope="stone_lt", ball=True):
    """A coped gable closing the end of a roof whose ridge runs `along` x or y (span and rise the roof's own, its eaves
    included): the wall stands a hand above the tiles under a stone coping, a kneeler at each foot, a stone ball on
    the point."""
    k = (span + 0.56) / span
    k2 = (span + 0.3) / span
    r = 0 if along == "x" else 90
    q = [roof([cx, cy, z], [t - 0.14, span + 0.56, rise * k], cope, ridge=1.0, r=r, ol=0), roof([cx, cy, z], [t, span + 0.3, rise * k2], m, ridge=1.0, r=r)]
    for sg in (-1, 1):
        o = sg * (span / 2 + 0.14)
        if along == "x":
            q.append(box([cx, cy + o, z - 0.14], [t + 0.08, 0.34, 0.3], cope, ol=0))
        else:
            q.append(box([cx + o, cy, z - 0.14], [0.34, t + 0.08, 0.3], cope, ol=0))
    if ball:
        q += [box([cx, cy, z + rise * k - 0.1], [0.24, 0.24, 0.34], cope, ol=0), sph([cx, cy, z + rise * k + 0.42], [0.19, 0.19, 0.19], cope, n=6, ol=0)]
    return q


def diag_stack(x, y, z0, zb, z1, m, n=3, gap=0.5, along="y"):
    """A stack of the artisan manner: a brick base to zb under a stone weathering, then n square shafts set on the
    diagonal, each under its cap."""
    L = gap * (n - 1) + 0.72
    sz = [0.74, L, zb - z0] if along == "y" else [L, 0.74, zb - z0]
    q = [box([x, y, z0], sz, m), box([x, y, zb - 0.05], [sz[0] + 0.12, sz[1] + 0.12, 0.12], "stone_lt", ol=0)]
    for i in range(n):
        o = (i - (n - 1) / 2.0) * gap
        px, py = (x, y + o) if along == "y" else (x + o, y)
        q += [box([px, py, zb + 0.07], [0.38, 0.38, z1 - zb - 0.07], m, r=45, ol=0), box([px, py, z1], [0.5, 0.5, 0.12], "stone_lt", r=45, ol=0)]
    return q


def mullioned(face, a, wall, z, w, h, lights=3, frame="stone_lt"):
    """A stone window of the old manner: `lights` lights between mullions under one transom."""
    q = [panel(face, a, wall, z - 0.08, w + 0.24, h + 0.18, frame, d=0.07), panel(face, a, wall, z, w, h, "shadow", d=0.11), panel(face, a, wall, z + h * 0.6, w, 0.07, frame, d=0.13)]
    for i in range(1, lights):
        q.append(panel(face, a - w / 2 + w * i / float(lights), wall, z, 0.07, h, frame, d=0.13))
    return q


def kruis(face, a, wall, z, w=0.85, h=1.5, shut="primary", frame="daub_wh"):
    """A Dutch cross window: the upper lights glazed, the lower closed by shutters in the owner's colour."""
    return [panel(face, a, wall, z - 0.07, w + 0.2, h + 0.14, frame, d=0.07), panel(face, a, wall, z + h * 0.5, w, h * 0.5, "shadow", d=0.11),
            panel(face, a, wall, z, w, h * 0.5 - 0.07, shut, d=0.11), panel(face, a, wall, z, 0.07, h, frame, d=0.13)]


def spout_gable(cx, y, z, sx, rise, m, t=0.34, cap="stone_lt"):
    """A spout gable (the warehouse's plain gable) at y over the wall head z, the ridge behind it along y: the brick
    triangle a hand above the tiles, a square spout under a slab on its point, a stone shoulder at each foot."""
    k = (sx + 0.36) / sx
    q = [roof([cx, y, z], [t, sx + 0.36, rise * k], m, ridge=1.0, r=90), box([cx, y, z + rise * k - 0.75], [0.72, t, 1.1], m, ol=0),
         box([cx, y, z + rise * k + 0.35], [0.88, t + 0.1, 0.1], cap, ol=0)]
    for sg in (-1, 1):
        q.append(box([cx + sg * (sx / 2 + 0.02), y, z - 0.06], [0.36, t + 0.08, 0.3], cap, ol=0))
    return q


def epi(x, y, z, h=0.75):
    """The lead finial of a French roof, a gilt ball on it."""
    return [cyl([x, y, z], 0.05, h, "lead", n=5, ol=0), sph([x, y, z + h + 0.07], [0.13, 0.13, 0.11], "gold", n=5, ol=0)]


# ---- the great houses (the plan's "mansion", PD 8.4 x 5.0 m and a balcony)
def en_mansion():
    """The King's House, brick in the artisan manner: two floors between coped end gables, each carrying a stack of
    three diagonal shafts; a porch tower of two floors under its own gable before the door, the flag on it; a gabled
    bay each side of the porch; stone quoins, a string course, mullioned windows."""
    B = "brick_dk"
    cy = 0.5
    F, N = cy - 2.2, cy + 2.2            # the front and the back wall
    P = F - 1.1                          # the porch's front
    q = [box([0, cy, 0], [8.0, 4.4, 5.7], B), box([0, cy, 0], [8.1, 4.5, 0.55], "plinth", ol=0)]
    q += [box([0, cy, 5.54], [7.4, 4.9, 0.18], "shadow", ol=0), roof([0, cy, 5.7], [7.3, 5.0, 2.6], RT, ridge=1.0)]
    for sg in (-1, 1):
        fc = "e" if sg > 0 else "w"
        q += coped_gable(sg * 3.8, cy, 5.7, 5.0, 2.6, B, along="x", ball=False)
        q += diag_stack(sg * 3.72, cy, 7.4, 8.8, 10.5, B)
        q += quoins("s", sg * 3.76, F, 0.55, 5.5, n=9) + quoins("n", sg * 3.76, N, 0.55, 5.5, n=9)
        q += [panel("s", sg * 2.6, F, 2.95, 2.9, 0.16, "stone_lt", d=0.06)]
        # the gabled bay
        x = sg * 2.55
        q += [roof([x, F + 1.2, 5.7], [2.6, 2.8, 1.5], RT, ridge=1.0, r=90)] + coped_gable(x, F + 0.2, 5.7, 2.5, 1.5, B, along="y")
        q += mullioned("s", x, F, 1.0, 1.35, 1.45) + mullioned("s", x, F, 3.6, 1.35, 1.5) + mullioned("s", x, F, 5.85, 0.6, 0.75, lights=2)
        # the ends
        for z in (1.0, 3.6):
            q += mullioned(fc, cy - 1.0, sg * 4.0, z, 0.9, 1.4, lights=2) + mullioned(fc, cy + 1.0, sg * 4.0, z, 0.9, 1.4, lights=2)
        q += mullioned(fc, cy, sg * 4.0, 6.2, 0.6, 0.8, lights=2) + [panel(fc, cy, sg * 4.0, 2.95, 4.4, 0.16, "stone_lt", d=0.06)]
        q += quoins("s", sg * 0.93, P, 0.55, 6.2, n=10)
    # the porch tower
    q += [box([0, F - 0.55, 0], [2.3, 1.1, 6.4], B), box([0, F - 0.55, 0], [2.4, 1.2, 0.55], "plinth", ol=0)]
    q += [roof([0, F + 0.65, 6.4], [3.5, 2.6, 1.5], RT, ridge=1.0, r=90)] + coped_gable(0, P + 0.2, 6.4, 2.3, 1.5, B, along="y", ball=False)
    q += [panel("s", 0, P, 0, 1.75, 2.8, "stone_lt", d=0.07)] + arch(0, P - 0.03, 0.0, 1.15, 2.0, "dark_wood")
    q += mullioned("s", 0, P, 3.6, 1.2, 1.5) + [panel("s", 0, P, 3.05, 2.3, 0.16, "stone_lt", d=0.06), panel("s", 0, P, 6.2, 2.3, 0.16, "stone_lt", d=0.06),
                                               panel("s", 0, P, 6.75, 0.42, 0.42, "stone_lt", d=0.08)]
    q += mullioned("e", F - 0.55, 1.15, 3.7, 0.5, 1.2, lights=1) + mullioned("w", F - 0.55, -1.15, 3.7, 0.5, 1.2, lights=1)
    q += flag(0, P + 0.25, 8.0, h=3.1, w=1.8, fh=1.1)
    # the back
    q += [panel("n", 0, N, 0, 1.0, 2.05, "dark_wood", d=0.14), panel("n", 0, N, 2.95, 8.0, 0.16, "stone_lt", d=0.06)]
    for x in (-2.6, 0.0, 2.6):
        q += mullioned("n", x, N, 3.6, 1.2, 1.5)
    q += mullioned("n", -2.6, N, 1.0, 1.2, 1.45) + mullioned("n", 2.6, N, 1.0, 1.2, 1.45)
    return q


def fr_mansion():
    """The governor's hotel: a corps de logis of three bays standing back between two pavilions, each pavilion under
    its own tall roof with a lucarne and two lead finials; a perron to the door, the window of the great room over it
    behind an iron balcony, a stone pediment with its round eye breaking the eaves; stone corners, shutters and doors
    in the owner's colour, a tall stone stack each side, the flag on the ridge."""
    W = "stucco"
    cy = 0.35
    yc = cy + 0.3
    Fc, Nc = yc - 2.1, yc + 2.1          # the corps de logis: its front and back wall
    Fp, Np = cy - 2.5, cy + 2.5          # the pavilions'
    q = [box([0, yc, 0], [4.0, 4.2, 5.3], W), box([0, yc, 0], [4.0, 4.3, 0.6], "stone_lt", ol=0), box([0, yc, 5.06], [4.0, 4.4, 0.2], "stone_lt", ol=0)]
    q += [box([0, yc, 5.14], [4.0, 4.7, 0.18], "shadow", ol=0), roof([0, yc, 5.3], [6.0, 4.8, 2.1], RT, ridge=1.0)]
    for sg in (-1, 1):
        x = sg * 3.05
        fc = "e" if sg > 0 else "w"
        q += [box([x, cy, 0], [2.3, 5.0, 5.3], W), box([x, cy, 0], [2.4, 5.1, 0.6], "stone_lt", ol=0), box([x, cy, 5.06], [2.5, 5.2, 0.2], "stone_lt", ol=0)]
        q += tile_roof(x, cy, 5.3, 2.3, 5.0, 3.9, ridge=0.3, along="y", over=0.3)
        for s2 in (-1, 1):
            q += quoins("s", x + s2 * 0.94, Fp, 0.6, 5.05, n=8) + quoins("n", x + s2 * 0.94, Np, 0.6, 5.05, n=8) + epi(x, cy + s2 * 0.8, 9.1)
        for z in (1.05, 3.3):
            q += casement("s", x, Fp, z, w=0.75, h=1.5, frame="stone_lt", shut="primary") + casement("n", x, Np, z, w=0.85, h=1.45, frame="stone_lt")
            q += casement(fc, cy - 1.25, sg * 4.2, z, w=0.8, h=1.45, frame="stone_lt", shut="primary") + casement(fc, cy + 1.25, sg * 4.2, z, w=0.8, h=1.45, frame="stone_lt", shut="primary")
        q += dormer(x, Fp + 0.12, 5.75, "s", W=W, w=0.8, h=1.0, hip=True) + dormer(sg * 4.08, cy, 5.75, fc, W=W, w=0.8, h=1.0, hip=True)
        # the corps de logis: a window each side of the door on both floors, the stacks
        q += casement("s", sg * 1.38, Fc, 1.05, w=0.7, h=1.5, frame="stone_lt") + casement("s", sg * 1.38, Fc, 3.3, w=0.7, h=1.45, frame="stone_lt")
        q += casement("n", sg * 1.2, Nc, 3.3, w=0.75, h=1.45, frame="stone_lt") + casement("n", sg * 1.2, Nc, 1.05, w=0.75, h=1.45, frame="stone_lt")
        q += chimney(sg * 1.5, yc + 0.75, 6.3, 9.3, m="stone_lt", sx=0.6, sy=0.95, cap="plinth")
    # the frontispiece: a stone bay a hand proud of the wall from the perron to the pediment, the door, the balcony
    A = Fc - 0.25
    q += [box([0, Fc - 0.1, 0.6], [1.9, 0.3, 4.66], "stone_lt")]
    q += [box([0, Fc - 0.5, 0], [3.3, 1.0, 0.6], "stone_lt"), box([0, Fc - 1.15, 0], [2.1, 0.3, 0.4], "stone_lt", ol=0), box([0, Fc - 1.45, 0], [2.1, 0.3, 0.2], "stone_lt", ol=0)]
    q += [panel("s", 0, A, 0.6, 1.15, 2.1, "primary", d=0.14), panel("s", 0, A, 0.6, 0.07, 2.1, "stone_lt", d=0.16)]
    q += [box([0, A - 0.36, 3.0], [2.2, 0.72, 0.12], "stone_lt", ol=0), box([0, A - 0.69, 3.12], [2.2, 0.06, 0.7], "iron", ol=0), box([-1.07, A - 0.36, 3.12], [0.06, 0.66, 0.7], "iron", ol=0),
          box([1.07, A - 0.36, 3.12], [0.06, 0.66, 0.7], "iron", ol=0)]
    q += [panel("s", 0, A, 3.12, 1.0, 1.7, "primary", d=0.12), panel("s", 0, A, 3.12, 0.07, 1.7, "stone_lt", d=0.14)]
    q += [roof([0, A + 0.15, 5.26], [0.38, 2.5, 1.15], "stone_lt", ridge=1.0, r=90, ol=0), cyl([0, A - 0.02, 5.68], 0.27, 0.08, "shadow", n=10, r=[90, 0, 0], ol=0)]
    q += [panel("n", 0, Nc, 0.0, 0.95, 2.0, "dark_wood", d=0.14)]
    q += flag(0, yc, 7.3, h=3.7, w=1.8, fh=1.1)
    return q


def nl_mansion():
    """The governor's house, a town hall of the home country in small: two floors of brick on a high basement between
    stepped end gables, white bands, a double stair with an iron rail to the door, a stepped gable over the door with
    the arms on it, cross windows whose lower shutters are in the owner's colour, a loft door in each end gable, tall
    stacks on the rear slope, the flag."""
    B = "brick"
    cy = 0.5
    F, N = cy - 2.2, cy + 2.2
    q = [box([0, cy, 0], [8.0, 4.4, 6.0], B), box([0, cy, 0], [8.1, 4.5, 0.95], "plinth", ol=0)]
    q += [box([0, cy, 5.85], [7.5, 4.6, 0.17], "shadow", ol=0), roof([0, cy, 6.0], [7.4, 4.7, 2.7], RT, ridge=1.0)]
    q += bands("s", 0, F, 8.0, (2.05, 3.45, 4.75, 5.8)) + bands("n", 0, N, 8.0, (3.45, 5.8))
    for sg in (-1, 1):
        fc = "e" if sg > 0 else "w"
        q += step_gable_x(sg * 3.83, cy, 6.0, 4.4, 2.7, B, n=6)
        q += bands(fc, cy, sg * 4.0, 4.4, (2.05, 3.45, 4.75, 5.8)) + bands(fc, cy, sg * 4.0, 3.3, (7.45,))
        q += chimney(sg * 2.3, cy + 1.05, 7.2, 9.3, sx=0.5, sy=0.5)
        for x in (sg * 1.95, sg * 3.1):
            q += kruis("s", x, F, 1.6, w=0.8, h=1.5) + casement("s", x, F, 3.95, w=0.8, h=1.25, frame="daub_wh")
            q += casement("n", x, N, 3.95, w=0.8, h=1.25, frame="daub_wh") + casement("n", x, N, 1.6, w=0.8, h=1.4, frame="daub_wh")
        for y in (cy - 1.0, cy + 1.0):
            q += kruis(fc, y, sg * 4.0, 1.6, w=0.8, h=1.5) + casement(fc, y, sg * 4.0, 3.95, w=0.8, h=1.25, frame="daub_wh")
        q += [panel(fc, cy, sg * 4.0, 6.22, 0.9, 1.14, "daub_wh", d=0.07), panel(fc, cy, sg * 4.0, 6.3, 0.7, 1.0, "primary", d=0.12)]
        # the flights of the double stair
        q += [box([sg * 1.5, F - 0.5, 0], [0.6, 1.0, 0.64], "stone_lt", ol=0), box([sg * 2.05, F - 0.5, 0], [0.5, 1.0, 0.32], "stone_lt", ol=0)]
    q += [box([0, F - 0.55, 0], [2.4, 1.1, 0.95], "stone_lt"), box([0, F - 1.07, 0.95], [2.4, 0.06, 0.72], "iron", ol=0)]
    q += [panel("s", 0, F, 0.95, 1.55, 2.5, "stone_lt", d=0.07), panel("s", 0, F, 0.95, 1.05, 2.1, "primary", d=0.14), panel("s", 0, F, 0.95, 0.07, 2.1, "stone_lt", d=0.16)]
    q += casement("s", 0, F, 3.95, w=1.0, h=1.25, frame="daub_wh")
    # the gable over the door, its roof running back into the great roof
    q += [roof([0, F + 1.35, 6.0], [2.5, 2.9, 2.1], RT, ridge=1.0, r=90)] + step_gable(0, F + 0.17, 6.0, 2.6, 2.1, B, n=4)
    q += [panel("s", 0, F, 6.25, 0.9, 1.0, "stone_lt", d=0.07), panel("s", 0, F, 6.33, 0.66, 0.84, "primary", d=0.11), sph([0, F - 0.1, 6.75], [0.16, 0.06, 0.2], "gold", n=6, ol=0)]
    q += flag(0, F + 1.1, 8.05, h=3.3, w=1.8, fh=1.1)
    q += [box([0, N + 0.35, 0], [1.5, 0.7, 0.95], "stone_lt", ol=0), panel("n", 0, N, 0.95, 0.95, 2.0, "dark_wood", d=0.14)] + casement("n", 0, N, 3.95, w=0.9, h=1.25, frame="daub_wh")
    return q


# ---- the warehouses (the plan's "warehouse": 12 x 7.4 m under a roof of 13.2 x 8.6)
def en_warehouse():
    """The wharf warehouse: a brick ground floor under a boarded loft, the lucam (the boarded hoist house) jettied
    out on struts over the cart doors and gabled through the eaves, a tiled roof between boarded gables; the cart
    doors in the owner's colour, casks on the wharf."""
    B = "brick_dk"
    cy = 0.25
    F, N = cy - 3.3, cy + 3.3
    L = F - 0.1                          # the loft's front, a hand proud of the brick
    q = [box([0, cy, 0], [11.6, 6.6, 2.9], B), box([0, cy, 0], [11.7, 6.7, 0.5], "plinth", ol=0), box([0, cy, 2.9], [11.8, 6.8, 2.4], "board"),
         box([0, cy, 2.84], [11.9, 6.9, 0.14], "timber", ol=0)]
    q += gable_roof(0, cy, 5.3, 11.8, 6.8, 2.8, "board", over=0.35)
    # the lucam
    q += [box([0, L - 0.5, 2.75], [2.7, 1.0, 3.55], "board"), box([0, L - 0.5, 2.65], [2.9, 1.1, 0.14], "timber", ol=0)]
    q += [roof([0, L + 0.95, 6.3], [4.0, 3.1, 1.3], RT, ridge=1.0, r=90), roof([0, L - 0.97, 6.3], [0.1, 2.7, 1.13], "board", ridge=1.0, r=90, ol=0)]
    for sg in (-1, 1):
        q.append(box([sg * 1.15, F, 1.7], [0.15, 0.15, 1.35], "timber", r=[42, 0, 0], ol=0))
    q += [panel("s", 0, L - 1.0, 3.0, 1.5, 1.9, "dark_wood", d=0.12), panel("s", 0, L - 1.0, 3.0, 0.06, 1.9, "board", d=0.14), panel("s", 0, L - 1.0, 5.2, 0.9, 0.95, "dark_wood", d=0.12)]
    q += hoist(0, L - 1.0, 6.75)
    # the cart doors, windows, loft shutters
    q += [panel("s", 0, F, 0, 2.6, 2.6, "timber", d=0.07), panel("s", 0, F, 0, 2.2, 2.4, "primary", d=0.14), panel("s", 0, F, 0, 0.07, 2.4, "timber", d=0.16)]
    for sg in (-1, 1):
        fc = "e" if sg > 0 else "w"
        q += casement("s", sg * 2.6, F, 1.1, w=0.9, h=1.0, frame="daub_wh") + casement("s", sg * 4.5, F, 1.1, w=0.9, h=1.0, frame="daub_wh")
        q += [panel("s", sg * 3.55, L, 3.45, 0.95, 1.2, "dark_wood", d=0.1), panel("n", sg * 3.0, N + 0.1, 3.45, 0.95, 1.2, "dark_wood", d=0.1)]
        q += casement("n", sg * 3.0, N, 1.1, w=0.9, h=1.0, frame="daub_wh")
        q += [panel(fc, cy, sg * 5.9, 3.45, 0.95, 1.2, "dark_wood", d=0.1), panel(fc, cy, sg * 5.94, 5.9, 0.7, 0.8, "shadow", d=0.1)]
    q += [panel("e", cy, 5.8, 0, 1.2, 2.1, "dark_wood", d=0.14), panel("n", 0, N, 0, 1.6, 2.2, "dark_wood", d=0.14)]
    q += [cyl([2.0, F - 0.5, 0], 0.3, 0.72, "wood", n=8), cyl([2.66, F - 0.45, 0], 0.3, 0.72, "wood", n=8), cyl([2.3, F - 1.05, 0], 0.3, 0.72, "wood", n=8),
          box([-2.3, F - 0.55, 0], [0.9, 0.7, 0.6], "board"), box([-2.2, F - 0.55, 0.6], [0.6, 0.55, 0.45], "board", ol=0)]
    return q


def fr_warehouse():
    """The King's storehouse: a long stuccoed range on a stone sill under a steep hipped roof with a lead finial at
    each end of the ridge, three arched doors in the owner's colour, stone corners, small barred windows, a loading
    lucarne with its hoist over each outer door."""
    W = "stucco"
    cy = 0.2
    F, N = cy - 3.3, cy + 3.3
    q = [box([0, cy, 0], [11.4, 6.6, 4.3], W), box([0, cy, 0], [11.5, 6.7, 0.55], "stone_lt", ol=0), box([0, cy, 4.08], [11.6, 6.8, 0.2], "stone_lt", ol=0)]
    q += tile_roof(0, cy, 4.3, 11.4, 6.6, 3.9, ridge=0.52, over=0.35)
    for sg in (-1, 1):
        fc = "e" if sg > 0 else "w"
        q += epi(sg * 3.05, cy, 8.1)
        q += quoins("s", sg * 5.48, F, 0.55, 4.05, n=7) + quoins("n", sg * 5.48, N, 0.55, 4.05, n=7)
        q += casement("s", sg * 1.8, F, 1.5, w=0.6, h=0.9, frame="stone_lt") + casement("s", sg * 5.0, F, 1.5, w=0.6, h=0.9, frame="stone_lt")
        q += casement(fc, cy - 1.5, sg * 5.7, 1.5, w=0.7, h=1.0, frame="stone_lt") + casement(fc, cy + 1.5, sg * 5.7, 1.5, w=0.7, h=1.0, frame="stone_lt")
        q += casement("n", sg * 1.8, N, 1.5, w=0.6, h=0.9, frame="stone_lt") + casement("n", sg * 4.4, N, 1.5, w=0.6, h=0.9, frame="stone_lt")
        # the loading lucarne over the outer door
        x = sg * 3.6
        q += [box([x, F + 0.45, 4.3], [1.6, 1.0, 1.55], W), roof([x, F + 1.1, 5.85], [2.5, 2.0, 0.9], RT, ridge=1.0, r=90), roof([x, F - 0.04, 5.85], [0.1, 1.7, 0.76], W, ridge=1.0, r=90, ol=0)]
        q += [panel("s", x, F - 0.05, 4.42, 1.0, 1.3, "primary", d=0.12)] + hoist(x, F - 0.05, 6.1)
    for x in (-3.6, 0.0, 3.6):
        q += [panel("s", x, F, 0, 1.9, 2.75, "stone_lt", d=0.07)] + arch(x, F - 0.03, 0.0, 1.4, 1.9, "primary")
    q += [panel("w", cy, -5.7, 0, 1.1, 2.1, "dark_wood", d=0.14), panel("n", 0, N, 0, 1.5, 2.2, "dark_wood", d=0.14)]
    return q


def nl_warehouse():
    """Three pakhuizen wall to wall on the quay, each with its gable to the water under a spout: red brick, dark brick
    and yellow IJssel brick, the middle one a floor taller; under each hoist a column of loft doors in the owner's
    colour over the wide door, a small window each side on every loft."""
    cy = 0.1
    F, N = cy - 3.4, cy + 3.4
    q = []
    for (x, w, h, B, lofts) in ((-3.88, 3.8, 5.9, "brick", (2.8, 4.4)), (0.0, 3.96, 6.9, "brick_dk", (2.8, 4.35, 5.6)), (3.88, 3.8, 5.5, "ijssel", (2.7, 4.2))):
        q += [box([x, cy, 0], [w, 6.8, h], B), box([x, cy, 0], [w + 0.06, 6.9, 0.45], "plinth", ol=0)]
        q += [box([x, cy, h - 0.15], [w + 0.1, 6.5, 0.17], "shadow", ol=0), roof([x, cy, h], [6.4, w + 0.2, 2.4], RT, ridge=1.0, r=90)]
        q += spout_gable(x, F + 0.17, h, w, 2.4, B) + spout_gable(x, N - 0.17, h, w, 2.4, B)
        q += [panel("s", x, F, 0, 1.9, 2.5, "stone_lt", d=0.07), panel("s", x, F, 0, 1.5, 2.25, "primary", d=0.14), panel("s", x, F, 0, 0.07, 2.25, "stone_lt", d=0.16)]
        for z in lofts + (h + 0.3,):
            q += [panel("s", x, F, z - 0.06, 1.2, 1.3, "stone_lt", d=0.07), panel("s", x, F, z, 0.96, 1.15, "primary", d=0.12)]
        for z in lofts:
            for sg in (-1, 1):
                q += [panel("s", x + sg * 1.3, F, z + 0.15, 0.5, 0.85, "shadow", d=0.1), panel("s", x + sg * 1.3, F, z + 1.0, 0.62, 0.1, "stone_lt", d=0.12)]
        q += hoist(x, F, h + 1.72) + bands("s", x, F, w, (h - 0.12,))
        q += [panel("n", x, N, 0, 1.1, 2.0, "dark_wood", d=0.14), panel("n", x, N, 3.0, 0.9, 1.1, "dark_wood", d=0.12)]
    for sg in (-1, 1):
        fc = "e" if sg > 0 else "w"
        for y in (cy - 1.6, cy + 1.6):
            q += casement(fc, y, sg * 5.78, 3.0, w=0.6, h=0.8, frame="daub_wh")
    return q


piece("en_mansion", en_mansion(), Y8)
piece("fr_mansion", fr_mansion(), Y8)
piece("nl_mansion", nl_mansion(), Y8)
piece("en_warehouse", en_warehouse(), Y8)
piece("fr_warehouse", fr_warehouse(), Y8)
piece("nl_warehouse", nl_warehouse(), Y8)
# (end of the towns pass, piece 11)

# ---------------------------------------------------------------------------------------------------------------------
# The towns pass, piece 12 (2026-11-26, the main session's models): the forts of the West pack's nations. A West fort
# on the chart is not a piece: the plan stands a star trace for it (TownPlan._star: the battle's "fuerza" trace as a
# ring of ramparts, TownRing kind "star"), and the fort piece under it is kept for the ground it takes and not drawn.
# Until this piece the ramparts were coquina in every nation's town and the parade inside them was empty but for a
# flag. Now the ramparts are drawn in the founding nation's manner (TownRing.LOOK_STAR: English dark brick under a
# stone coping, French pale stone over a dark footing, Dutch earth under grass over a brick foot with a white band)
# and a keep stands on the parade, the flag on it: "star_keep" and each nation's (TownPlan.SKIN). A keep is round or
# eight sided, because the star turns to face the town and a piece has one facing: a round tower stands true any way.
# The Spanish: the tower of the Fuerza at Havana, a round coquina tower with a bell lantern under a tiled dome and
# its weathervane. The English: a round tower of dark brick with stone bands and battlements, its stair turret under
# a tiled cap. The French: a round tower of pale stone with a corbelled gallery under a tall pepper-pot roof, a
# lucarne in it, the banner on its finial. The Dutch: an eight sided brick tower with white bands and a white
# balustrade, a smaller stage, an open lantern and a pear shaped lead cap with its gilt cock. One town has no room
# for a star, Port Royal on its spit (TownPlan.CITADEL_OK), and there the fort piece itself is drawn: the English
# one is a square redoubt of dark brick with a round bastion at each corner and a round tower in the middle.
def _rim_part(x, y, z, r, n, keep, d=0.5, h=0.8, m="brick_dk", fill=0.6):
    """Merlons round part of a drum's rim (rim's own figure): of the n places of the whole circle, those whose
    direction (cos, sin) `keep` accepts."""
    q = []
    tw = 2 * r * math.tan(math.pi / n) * fill
    for i in range(n):
        a = 360.0 * i / n
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
        if not keep(ca, sa):
            continue
        rr = (r - d / 2) * math.cos(math.pi / n)
        q.append(box([x + rr * ca, y + rr * sa, z], [d, tw, h], m, r=a))
    return q


# ---- the citadel where no star trace has room (the plan's "fort" as a piece: Port Royal's spit)
def en_fort():
    """The English fort: a square redoubt of dark brick with a round bastion at each corner, stone copings, merlons,
    a gun on each platform, the gate under the arms, and a round tower in the middle with its stair turret under a
    tiled cap and the flag: Fort Cromwell at Port Royal as it was first built, a round tower in a redoubt."""
    B, S = "brick_dk", "ashlar"
    half, zc = 5.2, 3.5
    q = [box([0, 0, 0], [2 * half, 2 * half, zc], B), box([0, 0, 0], [2 * half + 0.16, 2 * half + 0.16, 0.5], "plinth", ol=0),
         box([0, 0, zc], [2 * half + 0.3, 2 * half + 0.3, 0.24], S, ol=0)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * half, sy * half
            q += [cyl([x, y, 0], 3.0, zc, B, n=10, rad2=2.78), cyl([x, y, 0], 3.08, 0.5, "plinth", n=10, rad2=3.03, ol=0),
                  cyl([x, y, zc], 2.92, 0.24, S, n=10, ol=0)]
            q += _rim_part(x, y, zc + 0.24, 2.92, 10, lambda ca, sa, sx=sx, sy=sy: -(ca * sx + sa * sy) < 0.6, d=0.5, h=0.8, m=B)
            q.append(gun(x + sx * 0.9, y + sy * 0.9, zc + 0.05, math.degrees(math.atan2(sy, sx)), 0.66))
    for a, b in (((-half, -half), (half, -half)), ((half, half), (-half, half)), ((-half, half), (-half, -half)), ((half, -half), (half, half))):
        q += merlons(a, b, zc + 0.24, 0.4, w=1.3, gap=0.65, d=0.6, h=0.8, m=B, ends=3.3)
    # the gate in the south curtain: a stone frame to the coping, the arch, the arms
    W = -half - 0.06
    q += [box([0, -half - 0.03, 0], [3.0, 0.1, zc], S, ol=0)] + arch2(0, W, 0, 2.0, 1.5, -1, "black") + shield(0, W, 2.62, -1, 0.5)
    # the round tower
    ty = 0.9
    q += drum(0, ty, zc, 2.45, 2.2, 3.6, m=B, cap=S, n=12)
    q += [cyl([0, ty, zc], 2.53, 0.4, "plinth", n=12, rad2=2.48, ol=0), cyl([0, ty, zc + 1.9], 2.37, 0.13, S, n=12, ol=0)]
    q += [box([0, ty - 2.36, zc], [0.9, 0.14, 1.7], "dark_wood", ol=0), box([0, ty - 2.36, zc + 1.7], [1.14, 0.18, 0.16], S, ol=0)]
    for a in (240, 300):
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
        q.append(box([2.2 * ca, ty + 2.2 * sa, zc + 2.3], [0.14, 0.24, 0.75], "shadow", r=a, ol=0))
    zt = zc + 4.2
    q += [cyl([0.2, ty + 1.15, zt], 0.75, 1.4, B, n=8), cone([0.2, ty + 1.15, zt + 1.4], 0.92, 1.1, RT, n=8),
          sph([0.2, ty + 1.15, zt + 2.52], [0.12, 0.12, 0.13], "gold", n=5, ol=0)]
    q += flag(-0.3, ty - 0.5, zt, h=4.6, w=2.2, fh=1.35)
    return q


# ---- the keeps inside the star forts (one facing each; the foot inside a 3 m radius: the small star's parade is 8 m)
def _tower_door(apo, z=0.0, w=0.9, h=1.7, m="dark_wood", frame="stone_lt"):
    """A door on the south flat of a tower (apo: the flat's distance from the axis) under a stone lintel."""
    return [box([0, -apo - 0.03, z], [w, 0.14, h], m, ol=0), box([0, -apo - 0.03, z + h], [w + 0.26, 0.18, 0.16], frame, ol=0)]


def _tower_slits(apo, z, angs, h=0.75, w=0.24):
    """Slits on a tower's flats at the angles given (degrees; apo: the flats' distance from the axis at that height)."""
    q = []
    for a in angs:
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
        q.append(box([(apo - 0.04) * ca, (apo - 0.04) * sa, z], [0.14, w, h], "shadow", r=a, ol=0))
    return q


def star_keep():
    """The Spanish keep, the tower of the Fuerza at Havana: a round coquina tower with a cordon and merlons, a bell
    lantern on it under a tiled dome, the weathervane on the dome, the flag beside it."""
    c15 = math.cos(math.radians(15))
    q = drum(0, 0, 0, 2.75, 2.5, 5.4, m=CQ, cap=CL, n=12)
    q += [cyl([0, 0, 0], 2.86, 0.5, CD, n=12, rad2=2.8, ol=0), cyl([0, 0, 3.3], 2.68, 0.14, CL, n=12, ol=0)]
    q += _tower_door(2.75 * c15, frame=CL) + _tower_slits(2.57 * c15, 3.8, (240, 300))
    zl = 6.0
    q += [cyl([0, 0, zl], 1.25, 2.3, CL, n=8), cyl([0, 0, zl + 2.3], 1.42, 0.16, CQ, n=8, ol=0), sph([0, 0, zl + 2.46], [1.3, 1.3, 1.15], RT, n=8)]
    q += _tower_slits(1.25 * math.cos(math.radians(22.5)) + 0.02, zl + 0.6, (0, 90, 180, 270), h=1.1, w=0.5)
    q += [cyl([0, 0, zl + 3.5], 0.05, 1.0, "iron", n=4, ol=0), sph([0, 0, zl + 3.66], [0.16, 0.16, 0.16], "gold", n=5, ol=0),
          box([0, 0, zl + 4.3], [0.3, 0.07, 0.5], "gold", ol=0), box([0.2, 0, zl + 4.55], [0.5, 0.06, 0.1], "gold", ol=0)]
    q += flag(1.6, 0.4, zl, h=4.6, w=2.1, fh=1.3)
    return q


def en_keep():
    """The English keep: a round tower of dark brick on a dark footing, two stone bands, a stone cap and battlements,
    a stair turret rising through the roof under a tiled cap, the flag."""
    B, S = "brick_dk", "ashlar"
    c15 = math.cos(math.radians(15))
    q = drum(0, 0, 0, 2.75, 2.5, 6.2, m=B, cap=S, n=12)
    q += [cyl([0, 0, 0], 2.86, 0.5, "plinth", n=12, rad2=2.8, ol=0), cyl([0, 0, 2.2], 2.71, 0.13, S, n=12, ol=0), cyl([0, 0, 4.3], 2.62, 0.13, S, n=12, ol=0)]
    q += _tower_door(2.75 * c15, frame=S) + _tower_slits(2.63 * c15, 2.9, (240, 300)) + _tower_slits(2.55 * c15, 4.9, (270,), h=0.8, w=0.34)
    zt = 6.8
    q += [cyl([0.5, 1.2, zt], 0.85, 1.7, B, n=8), cyl([0.5, 1.2, zt + 1.7], 0.95, 0.14, S, n=8, ol=0), cone([0.5, 1.2, zt + 1.84], 1.05, 1.4, RT, n=8),
          sph([0.5, 1.2, zt + 3.34], [0.12, 0.12, 0.13], "gold", n=5, ol=0)]
    q += flag(-0.8, -0.3, zt, h=5.2, w=2.2, fh=1.35)
    return q


def fr_keep():
    """The French keep: a round tower of pale stone on a dark footing, a gallery corbelled out at its head with its
    watch openings, a tall pepper-pot roof with a lucarne, a lead finial and the banner on it."""
    A, AD, S = "ashlar", "ashlar_dk", "stone_lt"
    c15 = math.cos(math.radians(15))
    q = [cyl([0, 0, 0], 2.6, 5.7, A, n=12, rad2=2.4), cyl([0, 0, 0], 2.74, 0.7, AD, n=12, rad2=2.68, ol=0), cyl([0, 0, 3.0], 2.56, 0.13, S, n=12, ol=0)]
    q += _tower_door(2.6 * c15, frame=S) + _tower_slits(2.47 * c15, 3.6, (240, 300))
    q += [cyl([0, 0, 5.3], 2.42, 0.5, S, n=12, rad2=2.82, ol=0), cyl([0, 0, 5.8], 2.82, 1.05, A, n=12), cyl([0, 0, 6.85], 2.95, 0.15, S, n=12, ol=0)]
    q += _tower_slits(2.82 * c15 + 0.02, 6.05, (210, 240, 270, 300, 330), h=0.5, w=0.42)
    zr = 7.0
    q += [cone([0, 0, zr], 3.02, 3.9, RT, n=12)]
    q += [box([0, -1.75, zr + 0.3], [0.8, 0.7, 0.85], A), roof([0, -1.75, zr + 1.15], [0.8, 0.95, 0.55], RT, ridge=1.0, r=90),
          box([0, -2.12, zr + 0.42], [0.4, 0.06, 0.58], "shadow", ol=0)]
    q += epi(0, 0, zr + 3.8, h=0.5)
    q += flag(0, 0, zr + 3.8, h=2.5, w=1.9, fh=1.15)
    return q


def nl_keep():
    """The Dutch keep: an eight sided brick tower with white bands and white framed windows, the door in the owner's
    colour, a white balustrade round its head, a smaller brick stage, an open lantern with the bell and a pear shaped
    lead cap with a gilt cock; the flag on the gallery."""
    B, W = "brick", "daub_wh"
    c8 = math.cos(math.radians(22.5))
    apo = 2.6 * c8
    q = [cyl([0, 0, 0], 2.6, 5.6, B, n=8), cyl([0, 0, 0], 2.72, 0.45, "plinth", n=8, ol=0)]
    q += [cyl([0, 0, z], 2.66, 0.14, W, n=8, ol=0) for z in (1.75, 3.35, 4.95)]
    q += _tower_door(apo, w=0.9, h=1.55, m="primary", frame=W)
    for a, zz in ((270, 2.15), (270, 3.75), (225, 2.15), (315, 2.15), (225, 3.75), (315, 3.75)):
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
        q += [box([(apo + 0.0) * ca, (apo + 0.0) * sa, zz], [0.12, 0.62, 0.9], W, r=a, ol=0),
              box([(apo + 0.04) * ca, (apo + 0.04) * sa, zz + 0.1], [0.1, 0.42, 0.7], "shadow", r=a, ol=0)]
    q += [cyl([0, 0, 5.6], 2.82, 0.2, W, n=8)] + rim(0, 0, 5.8, 2.82, n=8, d=0.16, h=0.55, m=W, fill=0.94)
    q += [cyl([0, 0, 5.8], 1.75, 1.9, B, n=8), cyl([0, 0, 6.7], 1.8, 0.12, W, n=8, ol=0), cyl([0, 0, 7.7], 1.9, 0.16, W, n=8, ol=0)]
    q += _tower_slits(1.75 * c8 + 0.02, 6.95, (225, 270, 315), h=0.6, w=0.4)
    q += open_lantern(0, 0, 7.86, 1.0, 1.5, n=8) + onion(0, 0, 9.36, 1.05, top="cock")
    q += flag(2.05, 0.5, 5.8, h=4.5, w=2.1, fh=1.3)
    return q


piece("en_fort", en_fort(), [0])
piece("star_keep", star_keep(), [0])
piece("en_keep", en_keep(), [0])
piece("fr_keep", fr_keep(), [0])
piece("nl_keep", nl_keep(), [0])
# (end of the towns pass, piece 12)

for _nm, _yaws in PIECES:
    for _k in (range(_yaws) if isinstance(_yaws, int) else _yaws):
        S["p_%s__y%d" % (_nm, _k)] = {"name": "p_%s y%d" % (_nm, _k), "zex": ZEXP.get(_nm, ZEX), "frame": "auto",
                                      "parts": [{"use": "pc_" + _nm, "p": [0, 0, 0], "r": 45.0 * _k}]}
json.dump({"pieces": PIECES}, open(os.path.join(HERE, "pieces.json"), "w"))

OLD["defs"] = DEFS
OLD["structures"] = S
OLD["tints"] = TINTS
json.dump(OLD, open(SPEC_PATH, "w"), separators=(",", ":"))
print("structures:", len(S), "defs:", len(DEFS))
