"""The sea battle's ship models for the 3D view (the second pass, 2026-11-12; docs/design/art_pipeline.md "Ship models, the second
pass: a class at a glance"). Runs inside Blender (for its mathutils; no Blender object is made): every row of sim/sea_types.gd gets a
hull of its own built from a class plan: the half breadths, the sheer, the stepped decks (forecastle, waist, half deck, quarterdeck,
poop) with their bulkheads, the raked stern with its windows, galleries and lanterns, the head (stem, beakhead or head rails, the
figurehead, the bowsprit), the wales and painted strakes, the gunports with their lids triced up and the guns run out, channels and
deadeyes, catheads and anchors, the deck's hatches, boats, capstan and wheel. The look is the owner's reference kits (the OcCre
models in strategic_command_reference/Ships): planked warm wood, black wales, ochre gun stripes, a carved and painted frieze in the
faction's colour, gilt at the stern. Each class reads by role from the fit of a whole battle:

  sloop             a low flush racing hull, one cabin trunk, a long bowsprit, 4 small guns
  brigantine        a low quarterdeck, a faction stripe along the rail, 6 guns, a boat on deck
  frigate           long and lean: one ochre gun stripe from end to end, low forecastle and quarterdeck, quarter galleries
  galleon           short, fat and tall: the high narrow stern castle in three steps, the long low beakhead, checker friezes, two tiers
  ship of the line  a wall: three ochre gun stripes on black (the chequer), a broad stern with two rows of lights, three lanterns
  fire ship         an old tarred hulk, her ports triced open, the deck heaped with barrels and faggots, grapnels over the side
  war canoe / piragua / great canoe / fire canoe   dugouts: the carved prow; the washstrakes and stern platform; the two tall posts
                    and the canopy; the heap of brush and fire pots
  lembos / trireme / quinquereme / Punic quinquereme   galleys: the open pirate boat; the outrigger, eye and ram; Rome's towers and
                    the crow's post; Carthage's horse-head stern and crescent standards
  corbita           the round Roman merchantman: the swan's neck at the stern, a deckhouse, steering oars, the cargo hatch

Masts, yards and sails are NOT in the model (the rig is dynamic: game/sea_ship3d.gd), nor a galley's oars and corvus.

Per model: one mesh in the ship's frame as the game wants it (x forward, y up, z to starboard, metres, waterline y 0), the corners
carry an atlas UV, the mask class in UV2.x (1.0 none, 0.7 the faction's colour, 0.4 gilding the treasure galleon's gold replaces) and a
baked ambient occlusion in UV2.y (rays against the model itself, mathutils BVH). One shared albedo atlas of painted swatches, painted
here with numpy (8 x 4 swatches of 64 px).

    ~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_ships.py -- [--out DIR] [--only a,b]
    godot --headless --path . --script res://tools/battlekit/ships3d_res.gd [-- --frames=DIR]
"""
import bpy
import json
import math
import os
import sys

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
VIS = 2.0
# row: key -> (len, beam, kind) from sim/sea_types.gd (metres at 1 x)
ROWS = {
    "sloop": (20, 6, "sloop"), "brigantine": (26, 7, "brigantine"), "frigate": (40, 10, "frigate"), "galleon": (44, 13, "galleon"),
    "ship_of_the_line": (54, 15, "line"), "fire_ship": (22, 6, "fireship"),
    "war_canoe": (13, 3, "canoe"), "piragua": (18, 3, "canoe"), "great_canoe": (24, 3, "canoe"), "fire_canoe": (13, 3, "canoe"),
    "lembos": (20, 4, "galley"), "trireme": (37, 6, "galley"), "quinquereme": (45, 7, "galley"), "quinquereme_p": (45, 7, "galley"),
    "corbita": (28, 9, "round"),
}
COLS, RWS, SW = 8, 4, 64
REGS = ["hull_lo", "hull", "deck", "mask", "dark", "gold", "pale", "window", "bronze", "canoe", "bone", "wood_dk", "wale", "ochre",
        "red", "frieze", "grate", "tar", "white", "panel", "straw", "mahog", "green", "rope", "frieze2", "iron"]
REG = {n: i for i, n in enumerate(REGS)}
MASK_FACTION, MASK_GILT, MASK_NONE = 0.7, 0.4, 1.0
F, G, N_ = MASK_FACTION, MASK_GILT, MASK_NONE


def clamp(v, a, b):
    return max(a, min(b, v))


def lerp(a, b, t):
    return a + (b - a) * t


def table(tab, u):
    """Piecewise through [(u, v), ...], eased a little at the knots."""
    if u <= tab[0][0]:
        return tab[0][1]
    for i in range(len(tab) - 1):
        if tab[i][0] <= u <= tab[i + 1][0]:
            t = (u - tab[i][0]) / max(tab[i + 1][0] - tab[i][0], 1e-9)
            t = t * t * (3 - 2 * t) * 0.35 + t * 0.65
            return lerp(tab[i][1], tab[i + 1][1], t)
    return tab[-1][1]


def dims(key):
    ln, bm, kind = ROWS[key]
    ln *= VIS
    bm *= VIS
    return ln, bm, clamp(bm * 0.28, 0.9, 3.6), clamp(ln * 0.46, 8.0, 27.0)


class M:
    """A mesh in the ship's frame: corners (position, atlas uv, mask) and triangles; normals smoothed over shared corners."""

    def __init__(self):
        self.p, self.uv, self.mk, self.f = [], [], [], []

    def v(self, pos, reg, u, w, mask=MASK_NONE):
        c, r = REG[reg] % COLS, REG[reg] // COLS
        uu = u % 1.0 if u > 1.0 else clamp(u, 0, 1)
        ww = w % 1.0 if w > 1.0 else clamp(w, 0, 1)
        self.p.append(Vector(pos))
        self.uv.append(((c + 0.05 + 0.90 * uu) / COLS, (r + 0.05 + 0.90 * ww) / RWS))
        self.mk.append(mask)
        return len(self.p) - 1

    def tri(self, a, b, c):
        self.f.append((a, b, c))

    def quad(self, a, b, c, d):
        self.f.append((a, b, c))
        self.f.append((a, c, d))

    def face(self, pts, reg, mask=MASK_NONE, uvs=None, out=None):
        """A flat quad of four points with its own corners; `out` a point the face looks away from (winding)."""
        uvs = uvs or [(0, 0), (1, 0), (1, 1), (0, 1)]
        ids = [self.v(q, reg, uvs[k][0], uvs[k][1], mask) for k, q in enumerate(pts)]
        if out is not None:
            a, b, c = [self.p[i] for i in ids[:3]]
            n = (b - a).cross(c - a)
            cen = sum((self.p[i] for i in ids), Vector((0, 0, 0))) / 4.0
            if n.dot(cen - Vector(out)) < 0:
                ids = ids[::-1]
        self.quad(*ids)

    def strip(self, pa, pb, reg, mask=MASK_NONE, flip=False, rep=1.0):
        """Quads between two polylines of equal length (pa the lower / inner edge). `rep` repeats the swatch along the run: each
        segment then has its own corners (a repeat cannot share a corner across the wrap)."""
        n = len(pa)
        if rep <= 1.0:
            ia = [self.v(q, reg, k / max(n - 1, 1), 0.0, mask) for k, q in enumerate(pa)]
            ib = [self.v(q, reg, k / max(n - 1, 1), 1.0, mask) for k, q in enumerate(pb)]
            for k in range(n - 1):
                if flip:
                    self.quad(ia[k], ib[k], ib[k + 1], ia[k + 1])
                else:
                    self.quad(ia[k], ia[k + 1], ib[k + 1], ib[k])
            return
        # by arc length, so the pattern keeps its pitch where the stations crowd
        ls = [0.0]
        for k in range(n - 1):
            ls.append(ls[-1] + (Vector(pa[k + 1]) - Vector(pa[k])).length)
        tot = max(ls[-1], 1e-6)
        for k in range(n - 1):
            t0, t1 = rep * ls[k] / tot, rep * ls[k + 1] / tot
            cell = math.floor(t0 + 1e-6)
            cuts = [t0] + [c for c in range(int(cell) + 1, int(math.ceil(t1 - 1e-6)))] + [t1]
            for q in range(len(cuts) - 1):
                c0, c1 = cuts[q], cuts[q + 1]
                if c1 - c0 < 1e-6:
                    continue
                f0, f1 = (c0 - t0) / max(t1 - t0, 1e-9), (c1 - t0) / max(t1 - t0, 1e-9)
                base = math.floor(c0 + 1e-6)
                a0 = Vector(pa[k]).lerp(Vector(pa[k + 1]), f0)
                a1 = Vector(pa[k]).lerp(Vector(pa[k + 1]), f1)
                b0 = Vector(pb[k]).lerp(Vector(pb[k + 1]), f0)
                b1 = Vector(pb[k]).lerp(Vector(pb[k + 1]), f1)
                u0, u1 = clamp(c0 - base, 0, 1), clamp(c1 - base, 0, 1)
                i0 = self.v(a0, reg, u0, 0.0, mask)
                i1 = self.v(a1, reg, u1, 0.0, mask)
                i2 = self.v(b1, reg, u1, 1.0, mask)
                i3 = self.v(b0, reg, u0, 1.0, mask)
                if flip:
                    self.quad(i0, i3, i2, i1)
                else:
                    self.quad(i0, i1, i2, i3)

    def box(self, ctr, sz, reg="pale", mask=MASK_NONE, taper=1.0, top=None, tx=1.0):
        """An axis box (sz = length x, height y, breadth z); `taper` narrows the top's breadth, `tx` its length; `top` its top's swatch."""
        hx, hy, hz = sz[0] / 2, sz[1] / 2, sz[2] / 2
        x0, x1, y0, y1, z0, z1 = ctr[0] - hx, ctr[0] + hx, ctr[1] - hy, ctr[1] + hy, ctr[2] - hz, ctr[2] + hz
        tz, thx = hz * taper, hx * tx
        t = [[ctr[0] - thx, y1, ctr[2] - tz], [ctr[0] + thx, y1, ctr[2] - tz], [ctr[0] + thx, y1, ctr[2] + tz], [ctr[0] - thx, y1, ctr[2] + tz]]
        b = [[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]]
        self.face(t, top or reg, mask if top is None else MASK_NONE, out=ctr)
        self.face([b[3], b[2], t[2], t[3]], reg, mask, out=ctr)
        self.face([b[1], b[0], t[0], t[1]], reg, mask, out=ctr)
        self.face([b[2], b[1], t[1], t[2]], reg, mask, out=ctr)
        self.face([b[0], b[3], t[3], t[0]], reg, mask, out=ctr)

    def bar(self, p0, p1, w, reg="wood_dk", mask=MASK_NONE, sides=5, w1=None):
        a, b = Vector(p0), Vector(p1)
        d = (b - a)
        if d.length < 1e-6:
            return
        d.normalize()
        up = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
        s = d.cross(up).normalized()
        t = d.cross(s).normalized()
        w1 = w if w1 is None else w1
        ring = []
        for k in range(sides):
            ang = 2 * math.pi * k / sides
            dv = s * math.cos(ang) + t * math.sin(ang)
            ring.append((a + dv * w / 2, b + dv * w1 / 2))
        ia = [self.v(r[0], reg, k / sides, 0.0, mask) for k, r in enumerate(ring)] + [self.v(ring[0][0], reg, 1.0, 0.0, mask)]
        ib = [self.v(r[1], reg, k / sides, 1.0, mask) for k, r in enumerate(ring)] + [self.v(ring[0][1], reg, 1.0, 1.0, mask)]
        for k in range(sides):
            self.quad(ia[k + 1], ia[k], ib[k], ib[k + 1])
        ca = self.v(a, reg, 0.5, 0.5, mask)
        cb = self.v(b, reg, 0.5, 0.5, mask)
        for k in range(sides):
            self.tri(ca, ia[k], ia[k + 1])
            self.tri(cb, ib[k + 1], ib[k])

    def chain(self, pts, w, reg="wood_dk", mask=MASK_NONE, sides=5, w1=None):
        """Bars along a polyline, tapering from w to w1."""
        n = len(pts) - 1
        w1 = w if w1 is None else w1
        for k in range(n):
            self.bar(pts[k], pts[k + 1], lerp(w, w1, k / n), reg, mask, sides, lerp(w, w1, (k + 1) / n))

    def cone(self, base, tip, rad, reg="bronze", mask=MASK_NONE, sides=6):
        self.bar(base, tip, rad * 2, reg, mask, sides, 0.02)

    def barrel(self, at, r, h, lying=False):
        a = Vector(at)
        b = a + (Vector((0, h, 0)) if not lying else Vector((h, 0, 0)))
        if lying:
            a, b = a + Vector((0, r, 0)), b + Vector((0, r, 0))
        mid = (a + b) / 2
        self.bar(a, mid, r * 1.7, "wood_dk", sides=7, w1=r * 2.0)
        self.bar(mid, b, r * 2.0, "wood_dk", sides=7, w1=r * 1.7)

    def finish(self):
        """Triangles' normals (area weighted, smoothed over shared corners) and the baked AO."""
        n = len(self.p)
        nrm = [Vector((0, 0, 0)) for _ in range(n)]
        for a, b, c in self.f:
            fn = (self.p[b] - self.p[a]).cross(self.p[c] - self.p[a])
            for i in (a, b, c):
                nrm[i] += fn
        nrm = [q.normalized() if q.length > 1e-9 else Vector((0, 1, 0)) for q in nrm]
        bvh = BVHTree.FromPolygons([tuple(q) for q in self.p], self.f)
        ao = []
        rng = np.random.default_rng(7)
        dirs = []
        for _ in range(12):
            v = rng.normal(size=3)
            v = v / np.linalg.norm(v)
            v[1] = abs(v[1]) * 0.8 + 0.2   # (the sky is above: only what shades a corner from above darkens it)
            dirs.append(Vector(v / np.linalg.norm(v)))
        for i in range(n):
            hits = 0
            for d in dirs:
                o = self.p[i] + d * 0.12
                if bvh.ray_cast(o, d, 4.0)[0] is not None:
                    hits += 1
            ao.append(1.0 - hits / len(dirs))
        return nrm, ao


# ---------------------------------------------------------------------------------------------------------------------------------
# The class plans. u runs 0 (stern) .. 1 (bow). Deck heights in units of the row's freeboard `fb`.
PLAN_FINE = [(0, 0.50), (0.06, 0.74), (0.2, 0.96), (0.5, 1.0), (0.72, 0.88), (0.88, 0.52), (0.97, 0.18), (1.0, 0.03)]
PLAN_SHIP = [(0, 0.62), (0.06, 0.84), (0.18, 0.98), (0.55, 1.0), (0.78, 0.9), (0.9, 0.62), (0.97, 0.26), (1.0, 0.04)]
PLAN_BLUFF = [(0, 0.60), (0.05, 0.86), (0.16, 1.0), (0.62, 1.0), (0.82, 0.93), (0.92, 0.7), (0.98, 0.32), (1.0, 0.05)]
PLAN_GALLEY = [(0, 0.34), (0.05, 0.66), (0.16, 0.96), (0.66, 1.0), (0.84, 0.82), (0.94, 0.46), (1.0, 0.05)]
PLAN_CANOE = [(0, 0.10), (0.06, 0.5), (0.22, 0.94), (0.6, 1.0), (0.82, 0.72), (0.94, 0.32), (1.0, 0.05)]
PLAN_ROUND = [(0, 0.42), (0.06, 0.8), (0.2, 1.0), (0.7, 1.0), (0.86, 0.84), (0.95, 0.5), (1.0, 0.06)]

SPEC = {
    "sloop": dict(plan=PLAN_FINE, hf=0.1, railf=1.0, sheer=(0.34, 0.5), tumble=0.98, rake=0.34, flare=0.5, bul=0.55,
                  strakes=[(0, 0.34, "wale", N_), (0.34, 0.8, "hull", N_), (0.8, 0.93, "mask", F), (0.93, 1, "wood_dk", N_)],
                  decks=[], castle=("hull", N_), inner="wood_dk", cap="wood_dk",
                  guns=[(0.56, 2, 0.34, 0.62, 0.5)], sprit=(0.36, 12), lights=0),
    "brigantine": dict(plan=PLAN_FINE, hf=0.105, railf=1.0, sheer=(0.3, 0.42), tumble=0.97, rake=0.3, flare=0.42, bul=0.7,
                       strakes=[(0, 0.3, "wale", N_), (0.3, 0.74, "hull", N_), (0.74, 0.9, "frieze2", F), (0.9, 1, "wale", N_)],
                       decks=[(0.0, 0.3, 1.3)], castle=("hull", N_), inner="wood_dk", cap="wood_dk",
                       guns=[(0.5, 3, 0.3, 0.72, 0.55)], sprit=(0.3, 16), lights=3),
    "fireship": dict(plan=PLAN_FINE, hf=0.105, railf=1.0, sheer=(0.26, 0.4), tumble=0.97, rake=0.26, flare=0.4, bul=0.7,
                     strakes=[(0, 0.4, "tar", N_), (0.4, 0.86, "tar", N_), (0.86, 1, "mask", F)],
                     decks=[(0.0, 0.26, 1.2)], castle=("tar", N_), inner="tar", cap="tar",
                     guns=[(0.5, 3, 0.3, 0.72, 0.6)], gun_barrels=False, sprit=(0.26, 14), lights=0),
    "frigate": dict(plan=PLAN_SHIP, hf=0.1, railf=1.0, sheer=(0.16, 0.2), tumble=0.92, rake=0.22, flare=0.32, bul=0.85,
                    strakes=[(0, 0.3, "wale", N_), (0.3, 0.68, "ochre", N_), (0.68, 0.84, "wale", N_), (0.84, 1, "mask", F)],
                    decks=[(0.0, 0.34, 2.2), (0.78, 0.985, 2.2)], castle=("wale", N_), inner="red", cap="wood_dk",
                    guns=[(0.49, 11, 0.13, 0.86, 0.5)], updeck=[(0.06, 0.3, 3), (0.8, 0.93, 2)], sprit=(0.26, 22), lights=5,
                    quarter=True, head=True, boats=1),
    "galleon": dict(plan=PLAN_BLUFF, hf=0.112, tum2=0.2, railf=1.0, sheer=(0.3, 0.16), tumble=0.86, rake=0.5, flare=0.2, bul=0.9,
                    strakes=[(0, 0.24, "wale", N_), (0.24, 0.62, "mahog", N_), (0.62, 0.72, "wale", N_), (0.72, 1, "hull", N_)],
                    decks=[(0.0, 0.5, 3.0), (0.0, 0.31, 6.0), (0.0, 0.15, 8.8), (0.76, 0.95, 3.6)], castle=("hull", G), inner="wood_dk",
                    cap="gold", guns=[(0.43, 6, 0.18, 0.8, 0.55), (0.86, 5, 0.2, 0.74, 0.5)], sprit=(0.3, 26), lights=5,
                    beak=True, frieze=True, lantern=1, gallery=True, boats=1),
    "line": dict(plan=PLAN_SHIP, hf=0.13, railf=1.0, sheer=(0.1, 0.12), tumble=0.88, rake=0.16, flare=0.24, bul=0.9,
                 strakes=[(0, 0.17, "wale", N_), (0.17, 0.35, "ochre", N_), (0.35, 0.45, "wale", N_), (0.45, 0.63, "ochre", N_),
                          (0.63, 0.73, "wale", N_), (0.73, 0.9, "ochre", N_), (0.9, 1, "wale", N_)],
                 decks=[(0.0, 0.38, 2.3), (0.0, 0.17, 4.6), (0.78, 0.985, 2.3)], castle=("wale", N_), inner="red", cap="mask",
                 guns=[(0.26, 13, 0.1, 0.88, 0.5), (0.54, 13, 0.1, 0.88, 0.5), (0.815, 12, 0.12, 0.86, 0.45)],
                 updeck=[(0.05, 0.33, 4), (0.8, 0.94, 2)], sprit=(0.24, 24), lights=7, light_rows=2, quarter=True, head=True, lantern=3,
                 gallery=True, boats=2),
    "round": dict(plan=PLAN_ROUND, hf=0.11, railf=1.0, sheer=(0.5, 0.42), tumble=0.95, rake=-0.1, flare=0.5, bul=0.7,
                  strakes=[(0, 0.3, "wale", N_), (0.3, 0.72, "hull", N_), (0.72, 0.84, "mask", F), (0.84, 1, "wood_dk", N_)],
                  decks=[(0.0, 0.26, 1.7)], castle=("hull", N_), inner="wood_dk", cap="wood_dk", guns=[], sprit=None, lights=0),
    "galley": dict(plan=PLAN_GALLEY, railf=0.78, sheer=(0.3, 0.22), tumble=0.98, rake=-0.3, flare=0.3, bul=0.45,
                   strakes=[(0, 0.4, "wale", N_), (0.4, 0.82, "hull", N_), (0.82, 1, "mask", F)],
                   decks=[], castle=("hull", N_), inner="wood_dk", cap="wood_dk", guns=[], sprit=None, lights=0),
    "canoe": dict(plan=PLAN_CANOE, railf=0.7, sheer=(1.1, 1.4), tumble=0.96, rake=-0.6, flare=0.9, bul=0.0,
                  strakes=[(0, 1.0, "canoe", N_)], decks=[], castle=("canoe", N_), inner="canoe", cap="canoe", guns=[], sprit=None,
                  lights=0),
}
MASTS = {1: [0.12], 2: [0.22, -0.12], 3: [0.3, 0.02, -0.25]}   # game/sea_ship3d.gd masts_at (fractions of the length from the middle)
NMAST = {"sloop": 1, "brigantine": 2, "fireship": 2, "frigate": 3, "galleon": 3, "line": 3}


class Hull:
    """The lofted hull of one row: the answers every detail asks (where is the side at (u, y); how high is the deck at u)."""

    def __init__(self, key):
        self.key = key
        self.ln, self.bm, self.fb, self.mh = dims(key)
        self.kind = ROWS[key][2]
        self.sp = dict(SPEC[self.kind])
        self.draft = 0.5 if self.kind == "canoe" else min(1.6, self.bm * 0.2)
        sp = self.sp
        if "hf" in sp:
            self.fb = sp["hf"] * self.ln   # the class's own height: the game's freeboard is capped for the procedural hulls
            self.draft = min(2.4, self.bm * 0.2)
        if key == "war_canoe":
            sp["sheer"] = (0.9, 1.9)
        elif key == "great_canoe":
            sp["sheer"] = (1.7, 1.9)
        elif key == "piragua":
            sp["sheer"] = (0.7, 1.0)
            sp["railf"] = 0.95
            sp["strakes"] = [(0, 0.62, "canoe", N_), (0.62, 0.84, "mask", F), (0.84, 1.0, "pale", N_)]
        elif key == "fire_canoe":
            sp["sheer"] = (0.6, 0.9)
        elif key == "lembos":
            sp["railf"] = 0.7
        elif key in ("quinquereme", "quinquereme_p"):
            sp["railf"] = 0.92
        self.bul = sp["bul"]

    def x(self, u):
        return (u - 0.5) * self.ln

    def half(self, u):
        return table(self.sp["plan"], u) * self.bm / 2.0

    def rail0(self, u):
        """The main rail's height (the sheer line, no castles)."""
        sa, sf = self.sp["sheer"]
        a = max(0.0, (0.45 - u) / 0.45)
        f = max(0.0, (u - 0.45) / 0.55)
        return self.fb * self.sp["railf"] * (1.0 + sa * a * a + sf * f * f)

    def deck0(self, u):
        return self.rail0(u) - self.bul

    def deck(self, u):
        """The highest deck at u."""
        hh = 0.0
        for (u0, u1, dh) in self.sp["decks"]:
            if u0 - 1e-6 <= u <= u1 + 1e-6:
                hh = max(hh, dh)
        return self.deck0(u) + hh

    def deck_below(self, u, dh):
        hh = 0.0
        for (u0, u1, d2) in self.sp["decks"]:
            if u0 - 1e-6 <= u <= u1 + 1e-6 and d2 < dh - 1e-6:
                hh = max(hh, d2)
        return self.deck0(u) + hh

    def rail(self, u):
        d = self.deck(u)
        return max(self.rail0(u), d + (self.bul * 0.9 if d > self.deck0(u) + 1e-6 else 0.0))

    def keel(self, u):
        """The keel's depth (the stem sweeps up at the bow; a galley's and a canoe's ends both rise)."""
        d = -self.draft
        if u > 0.86:
            d *= 1.0 - ((u - 0.86) / 0.14) ** 2 * 0.98
        if self.kind in ("galley", "canoe", "round") and u < 0.12:
            d *= 1.0 - ((0.12 - u) / 0.12) ** 2 * 0.9
        return d

    def zf(self, u, y):
        """The half breadth's factor at height y (the section's shape: bilge, the widest strake, the tumblehome)."""
        r0 = self.rail0(u)
        k = self.keel(u)
        tb = self.sp["tumble"]
        if self.kind == "canoe":
            kn = [(k, 0.2), (k * 0.4, 0.7), (0.0, 0.95), (r0, 1.0)]
        else:
            kn = [(k, 0.1), (k * 0.55, 0.62), (0.0, 0.92), (r0 * 0.3, 1.0), (r0, tb)]
        if y >= r0:
            return max(0.3, tb - (y - r0) / self.fb * self.sp.get("tum2", 0.085))
        return table(kn, y) if y > k else kn[0][1]

    def xo(self, u, y):
        """The ends' overhang: the stern's rake and the bow's flare, by height."""
        o = 0.0
        yy = max(0.0, y + self.draft * 0.3)
        if u < 0.14:
            o -= (1.0 - u / 0.14) ** 1.5 * self.sp["rake"] * yy
        if u > 0.8:
            o += ((u - 0.8) / 0.2) ** 2 * self.sp["flare"] * yy
        return o

    def pt(self, u, y, sd=1.0, out=0.0):
        """The point of the hull's side at (u, y), side sd (+1 starboard), pushed out by `out` metres."""
        return (self.x(u) + self.xo(u, y), y, (self.half(u) * self.zf(u, y) + out) * sd)

    def inn(self, u, y, sd=1.0):
        """The bulwark's inner face."""
        return (self.x(u) + self.xo(u, y), y, max(0.0, self.half(u) * self.zf(u, y) - 0.28) * sd)

    def stations(self, n=38, u0=0.0, u1=1.0):
        us = {round(u0 + (u1 - u0) * i / n, 5) for i in range(n + 1)}
        for (a, b, _) in self.sp["decks"]:
            for e in (a, b):
                for d in (-0.004, 0.004):
                    if u0 < e + d < u1:
                        us.add(round(e + d, 5))
        return sorted(us)


def side_band(m, h, us, y0f, y1f, reg, mask=MASK_NONE, out=0.0, rep=1.0):
    """A band along both sides between two height functions of u (the hull's skin at out 0, a moulding proud of it otherwise)."""
    for sd in (1.0, -1.0):
        pa = [h.pt(u, y0f(u), sd, out) for u in us]
        pb = [h.pt(u, y1f(u), sd, out) for u in us]
        m.strip(pa, pb, reg, mask, flip=(sd < 0), rep=rep)
        if out > 0.0:   # the moulding's upper and lower returns, so it reads as a batten from above and below
            m.strip(pb, [h.pt(u, y1f(u), sd, 0.0) for u in us], reg, mask, flip=(sd < 0), rep=rep)
            m.strip([h.pt(u, y0f(u), sd, 0.0) for u in us], pa, reg, mask, flip=(sd < 0), rep=rep)


def shell(m, h):
    """The hull's skin: the bottom, the painted strakes, the castles' sides, the keel."""
    sp = h.sp
    us = h.stations()
    lo = "canoe" if h.kind == "canoe" else ("tar" if h.kind == "fireship" else "hull_lo")
    side_band(m, h, us, lambda u: h.keel(u), lambda u: h.keel(u) * 0.55, lo)
    side_band(m, h, us, lambda u: h.keel(u) * 0.55, lambda u: 0.0, lo)
    for (a, b, reg, mask) in sp["strakes"]:
        rep = 1.0
        if reg in ("frieze", "frieze2"):
            rep = max(4.0, round(h.ln / 3.0))
        elif reg in ("hull", "mahog", "ochre", "tar", "canoe", "hull_lo"):
            rep = max(2.0, round(h.ln / 14.0))
        side_band(m, h, us, lambda u, a=a: h.rail0(u) * a, lambda u, b=b: h.rail0(u) * b, reg, mask, rep=rep)
    creg, cmask = sp["castle"]
    runs, cur = [], []
    for u in us:
        if h.rail(u) > h.rail0(u) + 0.02:
            cur.append(u)
        elif cur:
            runs.append(cur)
            cur = []
    if cur:
        runs.append(cur)
    for run in runs:
        if len(run) >= 2:
            side_band(m, h, run, lambda u: h.rail0(u), lambda u: h.rail(u), creg, cmask)
    for sd in (1.0, -1.0):
        pa = [(h.x(u) + h.xo(u, h.keel(u)), h.keel(u), 0.0) for u in us]
        pb = [h.pt(u, h.keel(u), sd) for u in us]
        m.strip(pa, pb, lo, flip=(sd > 0))
    return us


def decks(m, h, us):
    """The decks with their planking, the bulwarks' inner faces, the rail caps, the bulkheads at the breaks."""
    sp = h.sp
    if h.kind == "canoe":
        ui = [u for u in us if 0.05 <= u <= 0.95]
        fl = lambda u: min(0.25, h.rail0(u) * 0.3)
        m.strip([h.inn(u, fl(u), -1.0) for u in ui], [h.inn(u, fl(u), 1.0) for u in ui], "wood_dk")
        for sd in (1.0, -1.0):
            m.strip([h.inn(u, fl(u), sd) for u in ui], [h.pt(u, h.rail0(u), sd) for u in ui], "canoe", flip=(sd > 0))
        return
    ui = [u for u in us if 0.012 <= u <= 0.985]
    levels = [(0.0, 1.0, 0.0)] + list(sp["decks"])
    for (u0, u1, dh) in levels:
        run = [u for u in ui if u0 - 1e-6 <= u <= u1 + 1e-6]
        if len(run) < 2:
            continue
        yd = lambda u, dh=dh: h.deck0(u) + dh
        m.strip([h.inn(u, yd(u), 1.0) for u in run], [h.inn(u, yd(u), -1.0) for u in run], "deck", flip=True,
                rep=max(2.0, round((run[-1] - run[0]) * h.ln / 7.0)))
        if dh <= 0.0:
            continue
        # the bulkhead at each open end of a raised deck, its door, the break's rail
        for ue, fwd in ((u1, 1.0), (u0, -1.0)):
            if ue <= 0.02 or ue >= 0.98:
                continue
            yb = h.deck_below(ue + fwd * 0.01, dh)
            yt = yd(ue)
            if yt - yb < 0.15:
                continue
            a2, b2, c2, d2 = h.pt(ue, yb, 1.0), h.pt(ue, yb, -1.0), h.pt(ue, yt, -1.0), h.pt(ue, yt, 1.0)
            m.face([a2, b2, c2, d2], "panel", uvs=[(0, 0), (0.999, 0), (0.999, 1), (0, 1)])
            xm = a2[0] + fwd * 0.05
            dt = min(yt - 0.15, yb + 1.9)
            for zc in (-h.half(ue) * 0.45, h.half(ue) * 0.45):
                m.face([(xm, yb, zc + 0.5), (xm, yb, zc - 0.5), (xm, dt, zc - 0.5), (xm, dt, zc + 0.5)], "dark")
            d = h.inn(ue, yt, 1.0)
            c = h.inn(ue, yt, -1.0)
            rr = "gold" if sp["cap"] == "gold" else "wood_dk"
            mk = MASK_GILT if rr == "gold" else MASK_NONE
            m.bar((d[0], yt + 0.75, d[2]), (c[0], yt + 0.75, c[2]), 0.2, rr, mk, sides=4)
            nb = max(3, int(abs(d[2] - c[2]) / 1.4))
            for k in range(nb + 1):
                z = lerp(d[2], c[2], k / nb)
                m.bar((d[0], yt, z), (d[0], yt + 0.75, z), 0.14, rr, mk, sides=4)
    cap = sp["cap"]
    mk = MASK_GILT if cap == "gold" else (MASK_FACTION if cap == "mask" else MASK_NONE)
    for sd in (1.0, -1.0):
        pa = [h.inn(u, h.deck(u), sd) for u in ui]
        pb = [h.inn(u, h.rail(u), sd) for u in ui]
        m.strip(pa, pb, sp["inner"], flip=(sd > 0))
        pc = [h.pt(u, h.rail(u), sd, 0.06) for u in ui]
        m.strip(pb, pc, cap, mk, flip=(sd > 0))


def transom(m, h, us):
    """The stern's flat: the section at u 0 closed, panelled; the lights, galleries, taffrail, lanterns and rudder by class."""
    sp = h.sp
    kind = h.kind
    u = us[0]
    ys = [h.keel(u), h.keel(u) * 0.55, 0.0] + [h.rail0(u) * f for f in (0.3, 0.6, 1.0)]
    if h.rail(u) > h.rail0(u) + 0.02:
        ys += [lerp(h.rail0(u), h.rail(u), 0.5), h.rail(u)]
    reg = "canoe" if kind == "canoe" else ("tar" if kind == "fireship" else ("hull" if kind in ("galley", "round", "sloop") else "panel"))
    ytop = ys[-1]
    for k in range(len(ys) - 1):
        a = h.pt(u, ys[k], 1.0)
        b = h.pt(u, ys[k], -1.0)
        c = h.pt(u, ys[k + 1], -1.0)
        d = h.pt(u, ys[k + 1], 1.0)
        rg = "hull_lo" if ys[k + 1] <= 0.01 and kind not in ("canoe", "fireship") else reg
        v0, v1 = clamp(ys[k] / max(ytop, 1), 0, 1), clamp(ys[k + 1] / max(ytop, 1), 0, 1)
        m.face([b, a, d, c], rg, uvs=[(0, v0), (0.999, v0), (0.999, v1), (0, v1)])
    if kind in ("canoe", "galley", "round"):
        return
    xs = lambda y: h.x(u) + h.xo(u, y)
    hw = lambda y: h.half(u) * h.zf(u, y)
    m.box((xs(-0.4) - 0.45, (h.keel(u) + h.rail0(u) * 0.35) / 2.0, 0), (0.9, h.rail0(u) * 0.35 - h.keel(u), 0.3), "wood_dk")   # the rudder
    nl = sp.get("lights", 0)
    rows = sp.get("light_rows", 1)
    if nl > 0:
        y_a = h.rail0(u) * (0.7 if kind != "line" else 0.52)
        y_b = h.rail(u) - 1.2
        for r in range(rows):
            yc = y_a if rows == 1 else lerp(y_a, y_b, r / (rows - 1))
            w = hw(yc) * 2.0 * 0.86
            lw = w / nl
            for k in range(nl):
                zc = -w / 2 + lw * (k + 0.5)
                m.box((xs(yc) - 0.1, yc, zc), (0.22, 1.05 if kind != "brigantine" else 0.8, lw * 0.72), "window")
            m.box((xs(yc - 0.75) - 0.14, yc - 0.75, 0), (0.3, 0.22, w * 1.08), "gold", MASK_GILT)
    if sp.get("gallery"):
        yg = h.rail0(u) * (1.0 if kind == "galleon" else 0.66) + (0.9 if kind == "galleon" else 0.0)
        wg = hw(yg) * 2.0 * 1.02
        m.box((xs(yg) - 0.55, yg, 0), (1.1, 0.24, wg), "pale", top="deck")
        m.box((xs(yg) - 1.05, yg + 0.45, 0), (0.16, 0.7, wg), "frieze" if kind == "galleon" else "gold", MASK_FACTION if kind == "galleon" else MASK_GILT)
        for sd in (1.0, -1.0):
            m.box((xs(yg) - 0.55, yg + 0.45, sd * wg / 2), (1.1, 0.7, 0.16), "gold", MASK_GILT)
    if sp.get("quarter"):
        for sd in (1.0, -1.0):
            for r in range(rows):
                yq = h.rail0(u) * (0.74 if rows == 1 else lerp(0.56, 0.9, r))
                p = h.pt(0.035, yq, sd)
                m.box((p[0] + 0.4, yq, p[2] + sd * 0.25), (h.ln * 0.055, 1.25, 0.9), "panel", taper=0.8, top="wale")
                m.box((p[0] + 0.4, yq + 0.05, p[2] + sd * 0.72), (h.ln * 0.04, 0.8, 0.12), "window")
    yt = h.rail(u)
    wt = hw(yt) * 2.0
    arch = [(xs(yt) - 0.05, yt + 0.1, -wt / 2), (xs(yt) - 0.1, yt + 0.55, -wt / 4), (xs(yt) - 0.12, yt + 0.75, 0), (xs(yt) - 0.1, yt + 0.55, wt / 4),
            (xs(yt) - 0.05, yt + 0.1, wt / 2)]
    if kind in ("galleon", "line", "frigate"):
        m.chain(arch, 0.36, "gold", MASK_GILT, sides=4)
    elif kind == "brigantine":
        m.chain(arch, 0.24, "wood_dk", sides=4)
    nlan = sp.get("lantern", 0)
    for k in range(nlan):
        zc = 0.0 if nlan == 1 else lerp(-wt * 0.36, wt * 0.36, k / (nlan - 1))
        big = 1.5 if kind == "galleon" else 1.0
        yb = yt + (0.75 if abs(zc) < 0.1 else 0.3)
        m.bar((xs(yt) - 0.2, yb, zc), (xs(yt) - 0.75, yb + 0.9 * big, zc), 0.14, "iron", sides=4)
        m.box((xs(yt) - 0.8, yb + 1.35 * big, zc), (0.62 * big, 0.9 * big, 0.62 * big), "window", taper=0.75, tx=0.75, top="gold")
        m.cone((xs(yt) - 0.8, yb + 1.8 * big, zc), (xs(yt) - 0.8, yb + 2.3 * big, zc), 0.3 * big, "gold", MASK_GILT, sides=5)


def head(m, h, us):
    """The bow: the stem, the bowsprit, the beakhead or the head rails and figurehead, catheads and anchors."""
    sp = h.sp
    kind = h.kind
    xb = h.x(1.0)
    r1 = h.rail0(0.97)
    stem = [(h.x(0.9) + h.xo(0.9, h.keel(0.9)), h.keel(0.9), 0), (h.x(0.97) + h.xo(0.97, h.keel(0.97)), h.keel(0.97), 0),
            (xb + h.xo(1.0, 0.0), 0.0, 0), (xb + h.xo(1.0, r1 * 0.6) + 0.1, r1 * 0.6, 0), (xb + h.xo(1.0, r1) + 0.25, r1 + 0.3, 0)]
    m.chain(stem, max(0.45, h.bm * 0.045), "wale" if kind != "fireship" else "tar", sides=4)
    tip_x = xb + h.xo(1.0, r1)
    if sp["sprit"]:
        bl, steeve = sp["sprit"]
        bl *= h.ln
        ang = math.radians(steeve)
        b0 = (h.x(0.9), h.deck(0.9) + 0.5, 0)
        b1 = (b0[0] + bl * 1.25 * math.cos(ang), b0[1] + bl * 1.25 * math.sin(ang), 0)
        m.bar(b0, b1, max(0.42, h.bm * 0.05), "pale", sides=6, w1=max(0.25, h.bm * 0.028))
        m.bar((tip_x + 0.2, r1 * 0.2, 0), (lerp(b0[0], b1[0], 0.7), lerp(b0[1], b1[1], 0.7), 0), 0.1, "rope", sides=3)
        if kind in ("galleon", "frigate", "line"):
            q = (lerp(b0[0], b1[0], 0.62), lerp(b0[1], b1[1], 0.62) - 0.5, 0)
            m.bar((q[0], q[1], -h.bm * 0.42), (q[0], q[1], h.bm * 0.42), 0.3, "pale", sides=5)
            m.bar((q[0], q[1] - 0.25, -h.bm * 0.36), (q[0], q[1] - 0.25, h.bm * 0.36), 0.5, "white", sides=5)
    if sp.get("beak"):
        yb = h.deck0(0.94) + 0.2
        L = h.ln * 0.15
        bw = h.half(0.95) * 1.5
        pts_s = [(tip_x - 0.6, yb, bw / 2), (tip_x + L, yb + 0.9, 0.22)]
        pts_p = [(tip_x - 0.6, yb, -bw / 2), (tip_x + L, yb + 0.9, -0.22)]
        m.face([pts_p[0], pts_s[0], pts_s[1], pts_p[1]], "grate", uvs=[(0, 0), (0.999, 0), (0.999, 0.999), (0, 0.999)])
        for sd, pp in ((1.0, pts_s), (-1.0, pts_p)):
            m.strip([pp[0], pp[1]], [(pp[0][0], pp[0][1] + 0.95, pp[0][2]), (pp[1][0], pp[1][1] + 0.7, pp[1][2])], "frieze", MASK_FACTION,
                    flip=(sd < 0), rep=4.0)
            m.bar((pp[0][0], pp[0][1] + 0.95, pp[0][2]), (pp[1][0], pp[1][1] + 0.7, pp[1][2]), 0.2, "gold", MASK_GILT, sides=4)
            m.bar((pp[0][0] + 0.3, yb - 1.4, pp[0][2] * 0.5), (pp[1][0], pp[1][1], pp[1][2]), 0.3, "wale", sides=4)
        m.cone((tip_x + L - 0.2, yb + 1.0, 0), (tip_x + L + 1.5, yb + 1.9, 0), 0.42, "gold", MASK_GILT, sides=5)
    elif sp.get("head"):
        yk = r1 * 0.72
        fx = tip_x + h.ln * 0.055
        m.chain([(tip_x - 0.2, r1 * 0.25, 0), (tip_x + h.ln * 0.03, r1 * 0.5, 0), (fx, yk, 0)], 0.5, "wale", sides=4)
        m.cone((fx - 0.3, yk - 0.1, 0), (fx + 0.9, yk + 1.3, 0), 0.5, "gold", MASK_GILT, sides=5)
        for sd in (1.0, -1.0):
            p = h.pt(0.94, r1 * 0.86, sd, 0.05)
            q = h.pt(0.94, r1 * 0.56, sd, 0.05)
            m.chain([p, ((p[0] + fx) / 2, r1 * 0.74, p[2] * 0.42), (fx - 0.1, yk + 0.25, sd * 0.2)], 0.2, "mask", MASK_FACTION, sides=4)
            m.chain([q, ((q[0] + fx) / 2, r1 * 0.5, q[2] * 0.4), (fx - 0.2, yk - 0.1, sd * 0.15)], 0.2, "wale", sides=4)
    else:
        m.cone((tip_x + 0.1, r1 + 0.1, 0), (tip_x + 0.9, r1 + 0.6, 0), 0.26, "gold" if kind == "brigantine" else "wood_dk",
               MASK_GILT if kind == "brigantine" else MASK_NONE, sides=4)
    if kind != "sloop":
        for sd in (1.0, -1.0):
            p = h.pt(0.89, h.rail(0.89), sd)
            e = (p[0] + 0.5, p[1] + 0.25, p[2] + sd * 1.2)
            m.bar((p[0] - 0.2, p[1] + 0.1, p[2] - sd * 0.5), e, 0.34, "wood_dk", sides=4)
            ay = e[1] - 1.6
            za = e[2] - sd * 0.25
            m.bar(e, (e[0], ay, za), 0.14, "iron", sides=4)
            m.bar((e[0] - 0.75, ay + 0.3, za), (e[0] + 0.75, ay + 0.3, za), 0.14, "iron", sides=4)
            m.bar((e[0], ay + 1.5, za - 0.6), (e[0], ay + 1.5, za + 0.6), 0.18, "wood_dk", sides=4)


def gunports(m, h):
    """The gun tiers: a port, its lid triced up, the gun run out; the upper deck's carriage guns."""
    sp = h.sp
    for (yf, n, u0, u1, szf) in sp["guns"]:
        pw = clamp(h.bm * 0.035, 0.42, 0.62) * (szf / 0.5)
        ph = pw * 1.9
        for k in range(n):
            u = u0 + (u1 - u0) * (k + 0.5) / n
            yc = h.rail0(u) * yf
            for sd in (1.0, -1.0):
                a = h.pt(u, yc - ph / 2, sd, 0.03)
                c = h.pt(u, yc + ph / 2, sd, 0.03)
                m.face([(a[0] - pw, a[1], a[2]), (a[0] + pw, a[1], a[2]), (c[0] + pw, c[1], c[2]), (c[0] - pw, c[1], c[2])], "dark")
                lid_y = c[1] + ph * 0.42
                lid_z = c[2] + sd * ph * 0.85
                m.face([(c[0] - pw, c[1], c[2]), (c[0] + pw, c[1], c[2]), (c[0] + pw, lid_y, lid_z), (c[0] - pw, lid_y, lid_z)], "red")
                if sp.get("gun_barrels", True):
                    z0 = (a[2] + c[2]) / 2
                    m.bar((a[0], yc, z0 - sd * 0.5), (a[0], yc - 0.05, z0 + sd * 1.25), pw * 0.95, "iron", sides=6, w1=pw * 0.7)
    for (u0, u1, n) in sp.get("updeck", []):
        for k in range(n):
            u = u0 + (u1 - u0) * (k + 0.5) / n
            yd = h.deck(u)
            for sd in (1.0, -1.0):
                p = h.inn(u, yd, sd)
                zc = p[2] - sd * 0.9
                m.box((p[0], yd + 0.3, zc), (0.9, 0.45, 1.3), "red", tx=0.9)
                m.bar((p[0], yd + 0.72, zc - sd * 0.7), (p[0], yd + 0.72, p[2] + sd * 0.9), 0.5, "iron", sides=6, w1=0.36)


def channels(m, h):
    """The channels with their deadeyes abreast each mast (the shrouds' feet; the shrouds are the rig's)."""
    nm = NMAST.get(h.kind, 0)
    if nm == 0:
        return
    for f in MASTS[nm]:
        u = 0.5 + f - 0.02
        cl = clamp(h.ln * 0.06, 2.2, 5.2)
        for sd in (1.0, -1.0):
            y = h.rail0(u) - 0.12
            p = h.pt(u, y, sd)
            m.box((p[0], y, p[2] + sd * 0.42), (cl, 0.16, 0.9), "wale" if h.kind != "fireship" else "tar")
            nd = 4 if h.ln > 60 else 3
            for k in range(nd):
                xx = p[0] - cl * 0.36 + cl * 0.72 * k / (nd - 1)
                m.box((xx, y + 0.34, p[2] + sd * 0.72), (0.34, 0.5, 0.2), "bone")
                m.bar((xx, y - 0.08, p[2] + sd * 0.72), (xx - 0.1, y - 1.1, p[2] + sd * 0.1), 0.1, "iron", sides=3)


def mouldings(m, h, us):
    """The proud battens along the sides: the main wale, the sheer rail, the galleon's friezes between gilt rails."""
    sp = h.sp
    kind = h.kind
    if kind == "canoe":
        return
    ui = [u for u in us if 0.01 <= u <= 0.97]
    wr = "tar" if kind == "fireship" else "wale"
    w0 = 0.26 if kind in ("galley", "round") else 0.3
    side_band(m, h, ui, lambda u: h.rail0(u) * w0 - 0.2, lambda u: h.rail0(u) * w0 + 0.2, wr, out=0.09)
    if kind in ("galleon", "round"):
        side_band(m, h, ui, lambda u: h.rail0(u) * 0.66 - 0.14, lambda u: h.rail0(u) * 0.66 + 0.14, wr, out=0.08)
    cap = sp["cap"]
    mk = MASK_GILT if cap == "gold" else (MASK_FACTION if cap == "mask" else MASK_NONE)
    side_band(m, h, ui, lambda u: h.rail0(u) - 0.16, lambda u: h.rail0(u) + 0.06, cap if cap != "wood_dk" else wr, mk, out=0.08)
    if sp.get("frieze"):
        for (u0, u1, dh) in sp["decks"]:
            run = [u for u in ui if u0 + 0.004 <= u <= u1 - 0.004]
            if len(run) < 2:
                continue
            yb = lambda u, dh=dh: h.deck0(u) + dh - 0.15
            rep = max(3.0, round((u1 - u0) * h.ln / 2.4))
            side_band(m, h, run, yb, lambda u: yb(u) + 0.95, "frieze", MASK_FACTION, out=0.05, rep=rep)
            side_band(m, h, run, lambda u: yb(u) - 0.14, lambda u: yb(u) + 0.02, "gold", MASK_GILT, out=0.1)
            side_band(m, h, run, lambda u: yb(u) + 0.93, lambda u: yb(u) + 1.09, "gold", MASK_GILT, out=0.1)


def furniture(m, h):
    """What stands on deck: hatches and gratings, the boats on their skids, capstan, wheel, binnacle, the belfry, ladders."""
    kind = h.kind
    sp = h.sp
    dk = h.deck
    X = h.x
    if kind == "sloop":
        m.box((X(0.26), dk(0.26) + 0.42, 0), (h.ln * 0.2, 0.85, h.bm * 0.42), "pale", taper=0.9, top="mask")   # the cabin trunk
        for sd in (1.0, -1.0):
            m.box((X(0.26), dk(0.26) + 0.5, sd * h.bm * 0.205), (h.ln * 0.14, 0.4, 0.1), "window")
        m.box((X(0.52), dk(0.52) + 0.14, 0), (h.ln * 0.1, 0.28, h.bm * 0.3), "grate")
        m.bar((X(0.1), dk(0.1) + 0.9, 0), (X(0.02) - 0.6, dk(0.1) + 1.0, 0), 0.2, "wood_dk", sides=4)   # the tiller
        m.box((X(0.8), dk(0.8) + 0.3, 0), (0.8, 0.6, h.bm * 0.3), "wood_dk")   # the windlass
        return
    # hatches down the centreline
    for uh, wl in ((0.47, 0.11), (0.6, 0.08)):
        if kind in ("brigantine", "fireship") and uh > 0.5:
            continue
        m.box((X(uh), dk(uh) + 0.16, 0), (h.ln * wl, 0.32, h.bm * 0.26), "grate")
    if kind == "fireship":
        for k in range(9):
            u = 0.32 + 0.045 * k
            z = ((k * 5) % 3 - 1) * h.bm * 0.17
            if k % 3 == 0:
                m.barrel((X(u), dk(u), z), 1.0, 2.4, lying=True)
            else:
                m.barrel((X(u), dk(u), z), 0.95, 2.1)
        for k in range(5):
            u = 0.36 + 0.07 * k
            m.box((X(u), dk(u) + 1.0, ((k % 2) - 0.5) * h.bm * 0.5), (3.0, 1.9, 1.8), "straw", taper=0.7)
        m.box((X(0.5), dk(0.5) + 2.6, 0), (h.ln * 0.2, 1.0, h.bm * 0.5), "red", tx=0.8, taper=0.6)
        for sd in (1.0, -1.0):
            for u in (0.4, 0.62):
                p = h.pt(u, h.rail(u), sd)
                m.bar((p[0], p[1] + 0.1, p[2]), (p[0], p[1] - 2.0, p[2] + sd * 0.8), 0.12, "iron", sides=3)
                for a in (-0.5, 0.5):
                    m.bar((p[0], p[1] - 2.0, p[2] + sd * 0.8), (p[0] + a, p[1] - 1.5, p[2] + sd * 1.2), 0.12, "iron", sides=3)
        return
    nb = 1 if kind == "brigantine" else sp.get("boats", 0)
    for b in range(nb):
        ub = 0.56 if nb == 1 else 0.56
        zb = 0.0 if nb == 1 else (b - 0.5) * h.bm * 0.36
        bl = clamp(h.ln * 0.13, 5.0, 11.0)
        bw = bl * 0.3
        yb = dk(ub) + 0.75
        for sd in (1.0, -1.0):
            pts = [(X(ub) - bl / 2, yb + 0.5, zb + sd * bw * 0.3), (X(ub) - bl * 0.25, yb + 0.45, zb + sd * bw * 0.5),
                   (X(ub) + bl * 0.2, yb + 0.45, zb + sd * bw * 0.5), (X(ub) + bl / 2, yb + 0.6, zb)]
            keel = [(X(ub) - bl / 2, yb - 0.1, zb), (X(ub) - bl * 0.25, yb - 0.2, zb), (X(ub) + bl * 0.2, yb - 0.2, zb), (X(ub) + bl / 2, yb + 0.1, zb)]
            m.strip(keel, pts, "white", flip=(sd < 0))
        m.box((X(ub) - bl * 0.05, yb + 0.3, zb), (bl * 0.75, 0.1, bw * 0.84), "pale")
        for q in (-0.3, 0.25):
            m.box((X(ub) + bl * q, dk(ub) + 0.35, zb), (0.3, 0.7, bw * 1.3), "wood_dk")
    uc = 0.4 if kind != "galleon" else 0.63
    m.bar((X(uc), dk(uc), 0), (X(uc), dk(uc) + 1.1, 0), 1.0, "wood_dk", sides=8, w1=0.8)
    m.bar((X(uc), dk(uc) + 1.1, 0), (X(uc), dk(uc) + 1.3, 0), 1.3, "pale", sides=8)
    if kind in ("frigate", "line", "brigantine"):
        uw = 0.2 if kind != "brigantine" else 0.12
        m.box((X(uw), dk(uw) + 0.75, 0), (0.25, 1.5, 0.3), "wood_dk")
        m.bar((X(uw) + 0.2, dk(uw) + 1.2, -0.16), (X(uw) + 0.2, dk(uw) + 1.2, 0.16), 1.5, "pale", sides=8)
        m.box((X(uw) + 1.2, dk(uw) + 0.5, 0), (0.6, 1.0, 0.7), "pale", top="gold")
    if kind in ("frigate", "line", "galleon"):
        ub = [d for d in sp["decks"] if d[0] > 0.5][0][0] - 0.012
        yb = h.deck(ub + 0.03)
        post = "red" if kind != "galleon" else "wood_dk"
        for sd in (1.0, -1.0):
            m.bar((X(ub), yb, sd * 0.5), (X(ub), yb + 1.6, sd * 0.5), 0.22, post, sides=4)
        m.box((X(ub), yb + 1.7, 0), (0.5, 0.25, 1.5), post)
        m.cone((X(ub), yb + 1.5, 0), (X(ub), yb + 0.95, 0), 0.32, "bronze", sides=6)
        ua = max(d[1] for d in sp["decks"] if d[0] < 0.01) + 0.012
        y0, y1 = h.deck0(ua), h.deck(ua - 0.02)
        for sd in (1.0, -1.0):
            z = sd * h.half(ua) * 0.72
            m.face([(X(ua) + (y1 - y0) * 0.8, y0, z - 0.45), (X(ua) + (y1 - y0) * 0.8, y0, z + 0.45), (X(ua), y1, z + 0.45), (X(ua), y1, z - 0.45)],
                   "grate", uvs=[(0, 0), (0.999, 0), (0.999, 0.999), (0, 0.999)])
    if kind == "galleon":
        for k in range(4):
            u = 0.54 + 0.06 * k
            yy = h.rail(u) + 0.05
            m.bar(h.inn(u, yy, 1.0), h.inn(u, yy, -1.0), 0.22, "wood_dk", sides=4)


def round_fit(m, h):
    """The corbita: the deckhouse aft, the cargo hatch and bales, the steering oars, the swan's neck, the artemon's spar."""
    X = h.x
    dk = h.deck
    ud = 0.15
    m.box((X(ud), dk(ud) + 0.95, 0), (h.ln * 0.18, 1.9, h.bm * 0.6), "pale", taper=0.92, top="mask")
    m.face([(X(ud) + h.ln * 0.092, dk(ud), 0.55), (X(ud) + h.ln * 0.092, dk(ud), -0.55), (X(ud) + h.ln * 0.092, dk(ud) + 1.5, -0.55),
            (X(ud) + h.ln * 0.092, dk(ud) + 1.5, 0.55)], "dark")
    m.box((X(0.52), dk(0.52) + 0.22, 0), (h.ln * 0.22, 0.45, h.bm * 0.4), "grate")
    for k in range(4):
        m.box((X(0.44 + 0.05 * k), dk(0.5) + 0.9, (k % 2 - 0.5) * 1.6), (1.5, 0.9, 1.3), "straw")
    for sd in (1.0, -1.0):
        p = h.pt(0.08, h.rail(0.08), sd)
        m.bar((p[0] + 0.6, p[1] + 1.2, p[2] + sd * 0.3), (p[0] - 1.4, -1.0, p[2] + sd * 1.0), 0.26, "wood_dk", sides=4)
        m.box((p[0] - 1.5, -0.6, p[2] + sd * 1.0), (0.5, 2.0, 0.14), "wood_dk")
    r0 = h.rail(0.0)
    xs = X(0.0) + h.xo(0.0, r0)
    neck = [(xs + 0.3, r0 - 0.2, 0), (xs - 1.2, r0 + 1.6, 0), (xs - 1.5, r0 + 3.4, 0), (xs - 0.6, r0 + 4.6, 0), (xs + 0.6, r0 + 4.7, 0),
            (xs + 1.1, r0 + 4.0, 0)]
    m.chain(neck, 0.6, "gold", MASK_GILT, sides=5, w1=0.3)
    r1 = h.rail0(1.0)
    xb = X(1.0) + h.xo(1.0, r1)
    m.chain([(xb - 0.3, r1 - 0.3, 0), (xb + 0.9, r1 + 1.2, 0), (xb + 0.8, r1 + 2.3, 0)], 0.5, "wale", sides=4, w1=0.3)
    m.bar((X(0.86), dk(0.86) + 0.4, 0), (X(1.0) + h.ln * 0.14, dk(0.86) + h.ln * 0.1, 0), 0.4, "pale", sides=5, w1=0.24)


def canoe_fit(m, h):
    key = h.key
    X = h.x
    r = h.rail0
    xb, xs = X(1.0) + h.xo(1.0, r(1.0)), X(0.0) + h.xo(0.0, r(0.0))
    nth = {"war_canoe": 5, "piragua": 6, "great_canoe": 8, "fire_canoe": 3}[key]
    for k in range(nth):
        u = 0.2 + 0.6 * (k + 0.5) / nth
        if key == "fire_canoe" and 0.3 < u < 0.8:
            continue
        m.box((X(u), r(u) * 0.72, 0), (0.3, 0.12, h.half(u) * 1.9), "wood_dk")
    if key == "war_canoe":
        m.box((xb - 0.2, r(1.0) + 0.9, 0), (1.1, 2.4, 0.34), "mask", MASK_FACTION, tx=0.5)
        m.cone((xb - 0.2, r(1.0) + 2.0, 0), (xb + 0.7, r(1.0) + 2.9, 0), 0.22, "bone", sides=4)
        m.box((xs + 0.2, r(0.0) + 0.4, 0), (0.7, 1.3, 0.3), "canoe", tx=0.6)
        for k in range(4):
            u = 0.3 + 0.13 * k
            for sd in (1.0, -1.0):
                p = h.pt(u, r(u) * 0.8, sd, 0.06)
                m.bar(p, (p[0], p[1], p[2] + sd * 0.08), 1.0, "mask" if k % 2 == 0 else "bone", MASK_FACTION if k % 2 == 0 else MASK_NONE, sides=7)
    elif key == "piragua":
        m.box((X(0.16), r(0.16) + 0.02, 0), (h.ln * 0.16, 0.14, h.half(0.16) * 1.9), "deck")
        for sd in (1.0, -1.0):
            for u in (0.1, 0.22):
                m.bar((X(u), r(u), sd * h.half(u) * 0.8), (X(u), r(u) + 1.7, sd * h.half(u) * 0.8), 0.14, "pale", sides=4)
        m.box((X(0.16), r(0.16) + 1.8, 0), (h.ln * 0.17, 0.16, h.half(0.16) * 2.1), "straw", taper=0.9)
        for k in range(3):
            m.box((X(0.46 + 0.09 * k), r(0.5) * 0.75, 0), (1.5, 0.8, h.half(0.5) * 1.2), "straw" if k != 1 else "wood_dk")
        m.bar((X(0.06), r(0.06) + 0.6, 0.3), (xs - 2.4, -0.6, 0.9), 0.2, "wood_dk", sides=4)
        m.box((xb - 0.1, r(1.0) + 0.3, 0), (0.7, 0.9, 0.3), "pale", tx=0.6)
    elif key == "great_canoe":
        for ue, sg, x0 in ((1.0, 1.0, xb), (0.0, -1.0, xs)):
            m.chain([(x0 - sg * 0.4, r(ue) - 0.2, 0), (x0 + sg * 0.3, r(ue) + 1.6, 0), (x0 + sg * 0.1, r(ue) + 3.2, 0)], 0.5, "mask", MASK_FACTION,
                    sides=4, w1=0.3)
            m.box((x0 + sg * 0.1, r(ue) + 3.5, 0), (0.25, 0.9, 1.6), "bone", taper=0.3)
        for sd in (1.0, -1.0):
            for u in (0.4, 0.6):
                m.bar((X(u), r(u), sd * h.half(u) * 0.85), (X(u), r(u) + 2.0, sd * h.half(u) * 0.7), 0.14, "pale", sides=4)
        m.box((X(0.5), r(0.5) + 2.1, 0), (h.ln * 0.24, 0.2, h.half(0.5) * 2.2), "green", taper=0.85)
        us = [0.14 + 0.72 * k / 16 for k in range(17)]
        side_band(m, h, us, lambda u: r(u) * 0.62, lambda u: r(u) * 0.86, "frieze2", MASK_FACTION, out=0.04, rep=9.0)
    else:
        for k in range(5):
            u = 0.34 + 0.085 * k
            m.box((X(u), r(u) * 0.8 + 0.55 + 0.25 * (k % 2), 0), (1.7, 1.3 + 0.4 * (k % 2), h.half(u) * 1.7), "straw", taper=0.7, tx=0.8)
        for k in range(3):
            m.barrel((X(0.4 + 0.12 * k), r(0.5) * 0.8 + 1.4, (k - 1) * 0.3), 0.36, 0.7)
        m.box((xb - 0.1, r(1.0) + 0.2, 0), (0.6, 0.7, 0.3), "tar", tx=0.6)


def galley_fit(m, h, us):
    key = h.key
    X = h.x
    ln, bm = h.ln, h.bm
    xb = X(1.0)
    r = h.rail0
    big = ROWS[key][0] >= 37
    ui = [u for u in us if 0.08 <= u <= 0.9]
    if key == "lembos":
        # the lembos's oar rail: a light batten the tholes stand on
        for sd in (1.0, -1.0):
            m.strip([h.pt(u, r(u) * 0.86, sd, 0.0) for u in ui], [h.pt(u, r(u) * 0.9, sd, 0.85) for u in ui], "wood_dk", flip=(sd < 0))
            m.strip([h.pt(u, r(u) * 0.9, sd, 0.85) for u in ui], [h.pt(u, r(u) * 1.0, sd, 0.85) for u in ui], "mask", MASK_FACTION, flip=(sd < 0))
            m.strip([h.pt(u, r(u) * 1.0, sd, 0.85) for u in ui], [h.pt(u, r(u) * 1.0, sd, 0.0) for u in ui], "wood_dk", flip=(sd < 0))
    if key != "lembos":
        ow = 0.95 if big else 0.6
        for sd in (1.0, -1.0):
            a = [h.pt(u, r(u) * 0.5, sd, 0.0) for u in ui]
            b = [h.pt(u, r(u) * 0.52, sd, ow) for u in ui]
            c = [h.pt(u, r(u) * 0.9, sd, ow) for u in ui]
            d = [h.pt(u, r(u) * 0.96, sd, 0.0) for u in ui]
            m.strip(a, b, "wood_dk", flip=(sd < 0))
            m.strip(b, c, "hull", flip=(sd < 0), rep=max(2.0, round(ln / 14.0)))
            m.strip(c, d, "mask", MASK_FACTION, flip=(sd < 0))
            pairs = {"trireme": 12, "quinquereme": 14, "quinquereme_p": 14}[key]
            for k in range(pairs):
                u = 0.12 + 0.74 * (k + 0.5) / pairs
                p = h.pt(u, r(u) * 0.7, sd, ow + 0.02)
                m.face([(p[0] - 0.3, p[1] - 0.22, p[2]), (p[0] + 0.3, p[1] - 0.22, p[2]), (p[0] + 0.3, p[1] + 0.22, p[2]), (p[0] - 0.3, p[1] + 0.22, p[2])], "dark")
        ud = [u for u in us if 0.1 <= u <= 0.88]
        yd = lambda u: r(u) + 0.25
        for sd in (1.0, -1.0):
            m.strip([(X(u), yd(u), sd * 0.9) for u in ud], [h.pt(u, yd(u), sd, -0.1) for u in ud], "deck", flip=(sd < 0), rep=max(2.0, round(ln / 7.0)))
        m.strip([(X(u), yd(u) - 0.5, 0.9) for u in ud], [(X(u), yd(u) - 0.5, -0.9) for u in ud], "dark")
    else:
        for k in range(7):
            u = 0.2 + 0.085 * k
            m.box((X(u), r(u) * 0.7, 0), (0.3, 0.14, h.half(u) * 1.85), "wood_dk")
        m.strip([h.inn(u, r(u) * 0.35, 1.0) for u in ui], [h.inn(u, r(u) * 0.35, -1.0) for u in ui], "wood_dk", flip=True)
        m.box((X(0.86), r(0.86) - 0.05, 0), (ln * 0.12, 0.12, h.half(0.86) * 1.7), "deck")
    r0 = h.rail(0.0)
    x0 = X(0.0) + h.xo(0.0, r0)
    post = [(x0 + 0.6, r0 - 0.4, 0), (x0 - 0.5, r0 + 1.4, 0), (x0 - 0.5, r0 + 3.0, 0), (x0 + 0.5, r0 + 4.2, 0), (x0 + 2.0, r0 + 4.7, 0)]
    if key == "quinquereme_p":
        m.chain(post[:4], 0.7, "hull", sides=5, w1=0.5)
        m.box((x0 + 0.9, r0 + 4.5, 0), (1.5, 0.75, 0.45), "gold", MASK_GILT, tx=0.6)
        m.cone((x0 + 1.5, r0 + 4.5, 0), (x0 + 2.4, r0 + 4.0, 0), 0.3, "gold", MASK_GILT, sides=4)
        m.bar((X(0.1), r(0.1) + 0.3, 0.8), (X(0.1), r(0.1) + 4.2, 0.8), 0.16, "pale", sides=4)
        m.bar((X(0.1), r(0.1) + 4.2, 0.75), (X(0.1), r(0.1) + 4.2, 0.85), 1.0, "gold", MASK_GILT, sides=8)
        m.chain([(X(0.1) - 0.6, r(0.1) + 3.5, 0.8), (X(0.1), r(0.1) + 3.2, 0.8), (X(0.1) + 0.6, r(0.1) + 3.5, 0.8)], 0.18, "gold", MASK_GILT, sides=4)
    else:
        m.chain(post, 0.7 if big else 0.5, "hull", sides=5, w1=0.3)
        for a in (-0.5, -0.25, 0.0, 0.25, 0.5):
            m.bar(post[3], (post[4][0] + 0.4, post[4][1] + a * 1.4, a * 1.5), 0.18, "gold" if key != "lembos" else "wood_dk",
                  MASK_GILT if key != "lembos" else MASK_NONE, sides=4)
    for sd in (1.0, -1.0):
        p = h.pt(0.07, r(0.07), sd)
        m.bar((p[0] + 0.8, p[1] + 1.0, p[2] + sd * 0.1), (p[0] - 1.6, -1.2, p[2] + sd * 0.9), 0.24, "wood_dk", sides=4)
        m.box((p[0] - 1.7, -0.8, p[2] + sd * 0.9), (0.5, 2.2, 0.14), "wood_dk")
    if key != "lembos":
        ua = 0.1
        for sd in (1.0, -1.0):
            m.bar((X(ua) - ln * 0.04, r(ua) + 0.3, sd * h.half(ua) * 0.7), (X(ua) - ln * 0.04, r(ua) + 2.0, sd * h.half(ua) * 0.6), 0.14, "pale", sides=4)
            m.bar((X(ua) + ln * 0.04, r(ua) + 0.3, sd * h.half(ua) * 0.8), (X(ua) + ln * 0.04, r(ua) + 2.0, sd * h.half(ua) * 0.65), 0.14, "pale", sides=4)
        m.box((X(ua), r(ua) + 2.15, 0), (ln * 0.1, 0.3, h.half(ua) * 1.5), "mask", MASK_FACTION, taper=0.7)
    rw = 0.5 + bm * 0.05
    m.bar((xb - 1.2, 0.1, 0), (xb + bm * 0.42 + 1.0, -0.15, 0), rw * 2.0, "bronze", sides=6, w1=rw * 1.2)
    for a in (-0.35, 0.0, 0.35):
        m.box((xb + bm * 0.42 + 1.2, -0.15 + a, 0), (0.7, 0.16, rw * 1.6), "bronze", tx=0.3)
    m.cone((xb - 0.4, r(1.0) * 0.55, 0), (xb + 1.3, r(1.0) * 0.5, 0), 0.26, "bronze", sides=5)
    r1 = h.rail(1.0)
    x1 = xb + h.xo(1.0, r1)
    m.chain([(x1 - 0.3, r1 - 0.3, 0), (x1 + 0.5, r1 + 1.3, 0), (x1 + 0.2, r1 + 2.5, 0), (x1 - 0.7, r1 + 3.0, 0)], 0.6 if big else 0.42, "hull", sides=5, w1=0.3)
    for sd in (1.0, -1.0):
        p = h.pt(0.93, r(0.93) * 0.74, sd, 0.05)
        m.box(p, (1.3, 0.8, 0.08), "bone", tx=0.7)
        m.box((p[0] + 0.1, p[1], p[2] + sd * 0.05), (0.42, 0.42, 0.08), "dark")
    if key == "quinquereme":
        # The fighting towers (the finish pass, 2026-11-13: they read as plain boxes): a timber frame over pale boarding, slits and
        # a door, a jettied parapet on brackets, small merlons in the colours, a painted frieze under it.
        for ut, s in ((0.74, 1.0), (0.3, 0.85)):
            yb = r(ut) + 0.25
            tw, th = 6.4 * s, 6.6 * s
            tz = tw * 0.95
            xc = X(ut)
            m.box((xc, yb + th / 2, 0), (tw, th, tz), "pale", taper=0.92, tx=0.92, top="deck")
            for dx in (-1, 1):       # the corner posts
                for dz in (-1, 1):
                    m.bar((xc + dx * tw * 0.5, yb, dz * tz * 0.5), (xc + dx * tw * 0.465, yb + th, dz * tz * 0.465), 0.34 * s, "wood_dk", sides=4)
            for fy in (0.03, 0.4):   # the sill and a rail round the body
                k = 1.0 - 0.08 * fy
                m.box((xc, yb + th * fy, 0), (tw * k + 0.16, 0.26 * s, tz * k + 0.16), "wood_dk")
            for dz in (-1, 1):       # two slits on each side, one fore and aft
                for dx in (-0.22, 0.22):
                    m.box((xc + dx * tw, yb + th * 0.24, dz * tz * 0.492), (0.34 * s, 1.3 * s, 0.1), "dark")
            for dx in (-1, 1):
                m.box((xc + dx * tw * 0.492, yb + th * 0.24, 0), (0.1, 1.3 * s, 0.34 * s), "dark")
            m.box((xc - tw * 0.493, yb + th * 0.14, tz * 0.2), (0.1, th * 0.26, 1.0 * s), "wood_dk")   # the door, aft
            m.box((xc, yb + th * 0.62, 0), (tw * 0.95, th * 0.2, tz * 0.95), "frieze", MASK_FACTION)
            for dx in (-1, 0, 1):    # the brackets under the jetty
                for dz in (-1, 1):
                    m.bar((xc + dx * tw * 0.36, yb + th * 0.76, dz * tz * 0.45), (xc + dx * tw * 0.36, yb + th * 0.9, dz * tz * 0.56), 0.2 * s, "wood_dk", sides=4)
            for dz in (-1, 0, 1):
                for dx in (-1, 1):
                    m.bar((xc + dx * tw * 0.45, yb + th * 0.76, dz * tz * 0.36), (xc + dx * tw * 0.56, yb + th * 0.9, dz * tz * 0.36), 0.2 * s, "wood_dk", sides=4)
            m.box((xc, yb + th * 0.93, 0), (tw * 1.14, 0.3 * s, tz * 1.14), "wood_dk")
            m.box((xc, yb + th + 0.25 * s, 0), (tw * 1.12, 0.8 * s, tz * 1.12), "pale", top="deck")
            m.box((xc, yb + th + 0.25 * s, 0), (tw * 1.13, 0.3 * s, tz * 1.13), "mask", MASK_FACTION)
            for dx in (-1, -0.34, 0.34, 1):
                for dz in (-1, -0.34, 0.34, 1):
                    if abs(dx) < 1 and abs(dz) < 1:
                        continue
                    m.box((xc + dx * tw * 0.5, yb + th + 1.0 * s, dz * tz * 0.5), (0.8 * s, 0.75 * s, 0.8 * s), "mask", MASK_FACTION)
        m.bar((X(0.9), r(0.9) + 0.2, 0), (X(0.9), r(0.9) + 5.0, 0), 0.42, "wood_dk", sides=5)
    elif key == "trireme":
        m.box((X(0.86), r(0.86) + 0.85, 0), (ln * 0.07, 1.2, bm * 0.42), "pale", taper=0.85, top="deck")
    elif key == "quinquereme_p":
        m.box((X(0.86), r(0.86) + 0.8, 0), (ln * 0.08, 1.1, bm * 0.5), "pale", taper=0.85, top="deck")
        for k in range(9):
            u = 0.2 + 0.07 * k
            for sd in (1.0, -1.0):
                p = h.pt(u, r(u) + 0.75, sd, 1.02)
                m.bar(p, (p[0], p[1], p[2] + sd * 0.1), 1.3, "bone" if k % 2 else "mask", MASK_NONE if k % 2 else MASK_FACTION, sides=8)


def build(key):
    h = Hull(key)
    m = M()
    us = shell(m, h)
    decks(m, h, us)
    transom(m, h, us)
    mouldings(m, h, us)
    if h.kind == "canoe":
        canoe_fit(m, h)
    elif h.kind == "galley":
        galley_fit(m, h, us)
    elif h.kind == "round":
        round_fit(m, h)
    else:
        head(m, h, us)
        gunports(m, h)
        channels(m, h)
        furniture(m, h)
    # the freeboard the game steps the masts and flies the flags from: the main deck amidships
    return m, (h.ln, h.bm, (h.deck0(0.5) + 0.2) if "hf" in h.sp else h.fb, h.mh)


# ---------------------------------------------------------------------------------------------------------------------------------
def paint_atlas(path):
    """The swatches, painted as a miniature is: a base coat, a dark wash in the seams, a dry-brushed highlight on the edges."""
    rng = np.random.default_rng(11)
    S = SW
    img = np.zeros((S * RWS, S * COLS, 4), np.float32)
    img[..., 3] = 1.0
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / S

    def planks(base, vert=False, n=7, jitter=0.07, joint=0.0, seam=0.55, hi=0.12):
        t = np.zeros((S, S, 3), np.float32)
        for k in range(n):
            a, b = int(k * S / n), int((k + 1) * S / n)
            tone = 1.0 + rng.uniform(-jitter, jitter)
            t[a:b] = np.array(base) * tone
            t[a:b] += rng.normal(0, 0.02, (b - a, 1, 1)) + rng.normal(0, 0.012, (b - a, S, 1))
            t[a:a + 1] *= seam   # the wash in the seam
            if b - a > 3:
                t[a + 1:a + 2] *= 1.0 + hi   # the dry-brushed edge
            if joint > 0:
                x = int(rng.uniform(0.1, 0.9) * S)
                t[a:b, x:x + 1] *= 0.7
        return np.clip(t.swapaxes(0, 1) if vert else t, 0, 1)

    def flat(col, noise=0.02):
        return np.clip(np.full((S, S, 3), col, np.float32) + rng.normal(0, noise, (S, S, 1)), 0, 1)

    def put(reg, arr):
        c, r = REG[reg] % COLS, REG[reg] // COLS
        img[r * S:(r + 1) * S, c * S:(c + 1) * S, :3] = arr

    put("hull_lo", planks((0.33, 0.17, 0.11), n=8))                      # the oiled bottom planking
    put("mahog", planks((0.50, 0.22, 0.13), n=8, joint=1))               # the Santa Maria's red-brown sides
    put("hull", planks((0.70, 0.46, 0.22), n=8, joint=1))                # varnished oak topsides
    put("ochre", planks((0.88, 0.66, 0.20), n=6, jitter=0.04, joint=1))  # the gun stripe
    put("wale", planks((0.09, 0.08, 0.08), n=4, jitter=0.03, seam=0.7, hi=0.5))
    put("tar", planks((0.16, 0.14, 0.13), n=7, jitter=0.12, seam=0.6, hi=0.3))
    put("deck", planks((0.80, 0.68, 0.46), vert=True, n=9, joint=1, seam=0.5))
    put("mask", planks((0.60, 0.60, 0.60), n=5, jitter=0.03, seam=0.75, hi=0.1))
    put("dark", flat((0.045, 0.04, 0.04), 0.008))
    g = flat((0.93, 0.70, 0.20), 0.015)
    put("gold", np.clip(g * (0.86 + 0.14 * np.sin(xx * 38.0) * np.sin(yy * 9.0 + 1.0))[..., None], 0, 1))
    put("pale", planks((0.74, 0.60, 0.40), n=6, jitter=0.05))
    win = flat((0.98, 0.86, 0.45), 0.01) * (0.86 + 0.14 * (1.0 - yy))[..., None]
    for k in range(0, S, S // 4):
        win[:, k:k + 2] = (0.16, 0.10, 0.06)
    for k in range(0, S, S // 3):
        win[k:k + 2, :] = (0.16, 0.10, 0.06)
    win[:3] = win[-3:] = (0.12, 0.08, 0.05)
    win[:, :3] = win[:, -3:] = (0.12, 0.08, 0.05)
    put("window", win)
    put("bronze", np.clip(flat((0.70, 0.46, 0.20), 0.03) * (0.85 + 0.3 * yy)[..., None], 0, 1))
    put("canoe", planks((0.46, 0.29, 0.15), n=5, jitter=0.1))
    put("bone", flat((0.93, 0.90, 0.80), 0.015))
    put("wood_dk", planks((0.30, 0.20, 0.12), n=5))
    put("red", planks((0.62, 0.12, 0.10), n=5, jitter=0.04, seam=0.7))
    put("white", planks((0.90, 0.88, 0.80), n=6, jitter=0.03, seam=0.8))
    put("green", planks((0.30, 0.42, 0.18), n=9, jitter=0.15, seam=0.6))
    put("straw", planks((0.78, 0.66, 0.34), vert=True, n=12, jitter=0.16, seam=0.6))
    put("rope", flat((0.62, 0.52, 0.36), 0.04))
    put("iron", np.clip(flat((0.13, 0.13, 0.14), 0.015) * (0.8 + 0.5 * yy)[..., None], 0, 1))
    fr = np.full((S, S, 3), 0.26, np.float32)                 # the carved frieze: diamonds, light on dark, in greys
    fr[(np.abs(xx - 0.5) + np.abs(yy - 0.5)) < 0.42] = 0.86
    fr[(np.abs(xx - 0.5) + np.abs(yy - 0.5)) < 0.16] = 0.30
    fr[:4] = fr[-4:] = 0.74
    put("frieze", fr)
    f2 = np.full((S, S, 3), 0.80, np.float32)                 # the second frieze: saw teeth along a stripe
    f2[np.abs(yy - 0.5) < (0.5 - np.abs(xx - 0.5)) * 0.8] = 0.34
    f2[:5] = f2[-5:] = 0.5
    put("frieze2", f2)
    gr = np.full((S, S, 3), (0.70, 0.56, 0.36), np.float32)   # the grating: dark holes in a pale lattice
    gr[((xx * 8 % 1.0) > 0.42) & ((yy * 8 % 1.0) > 0.42)] = (0.10, 0.07, 0.05)
    put("grate", gr)
    pn = planks((0.34, 0.20, 0.12), n=4, jitter=0.05)         # the panelled stern and bulkheads: framed panels, a gilt bead
    fx = (xx * 3 % 1.0)
    frame = (fx < 0.09) | (fx > 0.91) | (yy < 0.12) | (yy > 0.88)
    pn[frame] = (0.20, 0.12, 0.07)
    pn[(((fx > 0.14) & (fx < 0.19)) | ((fx > 0.81) & (fx < 0.86))) & (yy > 0.18) & (yy < 0.82)] = (0.86, 0.66, 0.22)
    put("panel", pn)
    im = bpy.data.images.new("ships3d", S * COLS, S * RWS, alpha=True)
    im.colorspace_settings.name = "Non-Color"
    im.pixels[:] = img[::-1].ravel()   # (Blender's rows run bottom up)
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()


def export(key, out):
    m, (ln, bm, fb, mh) = build(key)
    nrm, ao = m.finish()
    V, Nn, UV, C, A = [], [], [], [], []
    for i, p in enumerate(m.p):
        V += [round(p.x, 3), round(p.y, 3), round(p.z, 3)]
        Nn += [round(nrm[i].x, 3), round(nrm[i].y, 3), round(nrm[i].z, 3)]
        UV += [round(m.uv[i][0], 4), round(m.uv[i][1], 4)]
        C.append(m.mk[i])
        wet = 0.75 if p.y < -0.05 else 1.0   # the bottom wet and dark below the waterline
        A.append(round((0.5 + 0.5 * ao[i]) * wet, 3))
    I = []
    for a, b, c in m.f:
        I += [a, c, b]   # (Godot winds front faces clockwise)
    info = {"name": key, "len": round(ln, 3), "beam": round(bm, 3), "fb": round(fb, 3), "tris": len(I) // 3, "verts": len(V) // 3,
            "v": V, "n": Nn, "uv": UV, "c": C, "ao": A, "i": I}
    with open(os.path.join(out, key + ".json"), "w") as f:
        json.dump(info, f, separators=(",", ":"))
    return info


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = os.path.join(HERE, "_frames_ships")
    only = list(ROWS)
    i = 0
    while i < len(argv):
        if argv[i] == "--out":
            out = os.path.abspath(argv[i + 1])
            i += 1
        elif argv[i] == "--only":
            only = argv[i + 1].split(",")
            i += 1
        i += 1
    os.makedirs(out, exist_ok=True)
    paint_atlas(os.path.join(out, "ships3d_albedo.png"))
    tot = 0
    for k in only:
        info = export(k, out)
        tot += info["tris"]
        print("SHIP3D %s tris=%d verts=%d" % (k, info["tris"], info["verts"]))
    print("SHIP3D total tris=%d" % tot)


main()
