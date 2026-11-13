"""The fortified camp's dressing for the 3D battle view (2026-11-13; docs/design/art_pipeline.md "The fortified camp"). Runs inside
Blender for its mathutils, like export_ships.py (the mesh class M is the same). A fortified army attacked in the field shows its camp:
the breastwork along the sim's rampart sections, posts with fire at the openings, tents, fires and the army's gear, by the army's theme:

  rome      turf bank and stakes; leather papilio tents in rows, the praetorium, the signum, shields stacked on pila, a cooking tripod
  hellene   (macedon, epirus, greeks, syracuse) bank and wattle; white ridge tents with a faction stripe, a pennon, a krater
  punic     (carthage) bank and wattle; striped pavilions, the crescent-and-disc standard, amphorae
  tribal    (gauls, iberians) bank and wattle; hide shelters, the boar standard, a spit
  euro      (new_spain, tierra_firme, england, france, dutch) earth and gabions; white wedge and bell tents, the officer's marquee,
            stacked muskets, powder kegs, an iron brazier, a lantern post, the colours on a staff
  pirate    (brethren) a barricade of casks, chests and spars; sailcloth lean-tos, rum casks, a sea chest, the black flag, a boat
  native    (itza, miskito) a lashed log palisade; palm-thatch shelters with a hammock, a weapon rack, a beached canoe, a feather staff

Per piece: one mesh, x to the piece's front (a tent's door), y up, z to the right, metres, the ground y 0, the middle at the origin.
A breastwork module runs along x (LEN_WORK metres) with the enemy on +z. UV the swatch atlas; UV2.x the class (1.0 none, 0.7 the
army's colour, 0.2 fire: the view lights and flickers it); UV2.y the baked occlusion.

    ~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_camp.py -- [--out DIR] [--only a,b]
    godot --headless --path . --script res://tools/battlekit/camp3d_res.gd [-- --frames=DIR]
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
COLS, RWS, SW = 8, 4, 64
REGS = ["leather", "canvas", "sail", "mask", "stripe", "thatch", "wood", "wood_dk", "bark", "earth", "turf", "stone", "iron", "gold",
        "rope", "flame", "ember", "ash", "dark", "hide", "red", "white", "black", "bone", "wicker", "cask", "clay", "net", "feather",
        "shield", "char", "pale"]
REG = {n: i for i, n in enumerate(REGS)}
MASK_FACTION, MASK_FIRE, MASK_NONE = 0.7, 0.2, 1.0
F, FIRE, N_ = MASK_FACTION, MASK_FIRE, MASK_NONE
LEN_WORK = 5.0


def clamp(v, a, b):
    return max(a, min(b, v))


def lerp(a, b, t):
    return a + (b - a) * t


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

    def box(self, ctr, sz, reg="wood", mask=MASK_NONE, taper=1.0, top=None, tx=1.0):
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

    def cone(self, base, tip, rad, reg="iron", mask=MASK_NONE, sides=6):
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
# helpers
def V3(*a):
    return Vector(a)


def quad(m, pts, reg, mask=N_, both=False, uvs=None):
    """A quad wound as given (counter-clockwise seen from its front); `both` adds the back."""
    uvs = uvs or [(0, 0), (1, 0), (1, 1), (0, 1)]
    ids = [m.v(q, reg, uvs[k][0], uvs[k][1], mask) for k, q in enumerate(pts)]
    m.quad(*ids)
    if both:
        ids = [m.v(q, reg, uvs[k][0], uvs[k][1], mask) for k, q in enumerate(pts)]
        m.quad(*ids[::-1])


def tri(m, pts, reg, mask=N_, both=False, uvs=None):
    uvs = uvs or [(0, 0), (1, 0), (0.5, 1)]
    ids = [m.v(q, reg, uvs[k][0], uvs[k][1], mask) for k, q in enumerate(pts)]
    m.tri(*ids)
    if both:
        ids = [m.v(q, reg, uvs[k][0], uvs[k][1], mask) for k, q in enumerate(pts)]
        m.tri(*ids[::-1])


def lathe(m, ctr, prof, n, reg, mask=N_, rep=1.0, a0=0.0, sx=1.0, sz=1.0):
    """Revolve (radius, height) pairs round the vertical through ctr, outward faces; sx / sz squash it to an oval."""
    cx, cy, cz = ctr
    for j in range(len(prof) - 1):
        (r0, y0), (r1, y1) = prof[j], prof[j + 1]
        for k in range(n):
            t0, t1 = a0 + 2 * math.pi * k / n, a0 + 2 * math.pi * (k + 1) / n
            p = [(cx + r0 * math.cos(t0) * sx, cy + y0, cz + r0 * math.sin(t0) * sz),
                 (cx + r0 * math.cos(t1) * sx, cy + y0, cz + r0 * math.sin(t1) * sz),
                 (cx + r1 * math.cos(t1) * sx, cy + y1, cz + r1 * math.sin(t1) * sz),
                 (cx + r1 * math.cos(t0) * sx, cy + y1, cz + r1 * math.sin(t0) * sz)]
            u0, u1 = rep * k / n, rep * (k + 1) / n
            u0, u1 = u0 % 1.0, (u0 % 1.0) + (u1 - u0)
            v0, v1 = j / (len(prof) - 1), (j + 1) / (len(prof) - 1)
            uv = [(u0, v0), (min(u1, 1.0), v0), (min(u1, 1.0), v1), (u0, v1)]
            if r0 < 1e-6:
                tri(m, [p[0], p[3], p[2]], reg, mask, uvs=[uv[0], uv[3], uv[2]])
            elif r1 < 1e-6:
                tri(m, [p[0], p[2], p[1]], reg, mask, uvs=[uv[0], uv[2], uv[1]])
            else:
                quad(m, [p[0], p[3], p[2], p[1]], reg, mask, uvs=[uv[0], uv[3], uv[2], uv[1]])


def flame(m, at, h, r, n=3):
    """Tongues of fire: crossed tapering blades, the class the view lights."""
    x, y, z = at
    rng = np.random.default_rng(int(abs(x * 31 + z * 17 + h * 101)) + 3)
    for k in range(n):
        a = math.pi * k / n + rng.uniform(-0.2, 0.2)
        dx, dz = math.cos(a) * r, math.sin(a) * r
        hh = h * rng.uniform(0.75, 1.0)
        ox, oz = rng.uniform(-r, r) * 0.25, rng.uniform(-r, r) * 0.25
        tip = (x + ox, y + hh, z + oz)
        mid = y + hh * 0.38
        for s in (1, -1):
            quad(m, [(x - dx, y, z - dz), (x + dx, y, z + dz), (x + dx * 0.8 + ox * 0.5, mid, z + dz * 0.8 + oz * 0.5),
                     (x - dx * 0.8 + ox * 0.5, mid, z - dz * 0.8 + oz * 0.5)][::s], "flame", FIRE, uvs=[(0, 0), (1, 0), (1, 0.4), (0, 0.4)][::s])
            tri(m, [(x - dx * 0.8 + ox * 0.5, mid, z - dz * 0.8 + oz * 0.5), (x + dx * 0.8 + ox * 0.5, mid, z + dz * 0.8 + oz * 0.5), tip][::s],
                "flame", FIRE, uvs=[(0, 0.4), (1, 0.4), (0.5, 1)][::s])


def ridge_tent(m, L, W, H, wall, reg, trim=None, trim_mask=N_, door="dark", guy=True, pole="wood_dk", stripe=None):
    """A ridge tent: the ridge along x, the door in the +x gable. `trim` a band along the eaves, `stripe` the roof's own swatch."""
    hl, hw = L / 2, W / 2
    roof = stripe or reg
    rmask = F if stripe == "stripe" else N_
    for s in (1, -1):
        z = s * hw
        w = [(-hl, 0, z), (hl, 0, z), (hl, wall, z), (-hl, wall, z)]
        quad(m, w if s > 0 else w[::-1], reg, uvs=[(0, 0), (1, 0), (1, 0.3), (0, 0.3)] if s > 0 else [(0, 0.3), (1, 0.3), (1, 0), (0, 0)])
        r = [(-hl, wall, z), (hl, wall, z), (hl, H, 0), (-hl, H, 0)]
        quad(m, r if s > 0 else r[::-1], roof, rmask, uvs=[(0, 0), (1, 0), (1, 1), (0, 1)] if s > 0 else [(0, 1), (1, 1), (1, 0), (0, 0)])
        if trim:
            t = [(-hl - 0.03, wall - 0.22, z + s * 0.03), (hl + 0.03, wall - 0.22, z + s * 0.03), (hl + 0.03, wall + 0.06, z + s * 0.02),
                 (-hl - 0.03, wall + 0.06, z + s * 0.02)]
            quad(m, t if s > 0 else t[::-1], trim, trim_mask, uvs=[(0, 0.35), (1, 0.35), (1, 0.65), (0, 0.65)] if s > 0 else [(0, 0.65), (1, 0.65), (1, 0.35), (0, 0.35)])
    for e in (1, -1):
        x = e * hl
        g = [(x, 0, hw), (x, 0, -hw), (x, wall, -hw), (x, wall, hw)]
        quad(m, g if e > 0 else g[::-1], reg, uvs=[(0, 0), (1, 0), (1, 0.3), (0, 0.3)] if e > 0 else [(0, 0.3), (1, 0.3), (1, 0), (0, 0)])
        t = [(x, wall, hw), (x, wall, -hw), (x, H, 0)]
        tri(m, t if e > 0 else t[::-1], reg, uvs=[(0, 0.3), (1, 0.3), (0.5, 1)] if e > 0 else [(0.5, 1), (1, 0.3), (0, 0.3)])
    if door:
        dw, dh = W * 0.16, H * 0.8
        tri(m, [(hl + 0.02, 0, dw), (hl + 0.02, 0, -dw), (hl + 0.02, dh, 0)], door)
        tri(m, [(hl + 0.05, 0, dw), (hl + 0.25, 0.0, dw * 2.4), (hl + 0.04, dh * 0.9, 0.03)], reg, both=True)   # the flap thrown back
    m.bar((-hl - 0.12, H, 0), (hl + 0.12, H, 0), 0.07, pole)
    for e in (1, -1):
        m.bar((e * (hl + 0.02), 0, 0), (e * (hl + 0.02), H + 0.18, 0), 0.07, pole)
    if guy:
        for e in (1, -1):
            for s in (1, -1):
                m.bar((e * hl, wall, s * hw), (e * (hl + 0.25), 0.0, s * (hw + 0.9)), 0.025, "rope", sides=3)
                m.bar((e * (hl + 0.25), 0, s * (hw + 0.9)), (e * (hl + 0.25), 0.22, s * (hw + 0.95)), 0.05, "wood", sides=3)
            m.bar((e * hl, H, 0), (e * (hl + 1.3), 0, 0), 0.025, "rope", sides=3)


def round_tent(m, R, wall, H, reg, n=10, trim=None, trim_mask=N_, top="gold", stripe=None):
    """A bell tent or pavilion: a wall, a cone, the pole's finial, a door toward +x."""
    lathe(m, (0, 0, 0), [(R, 0), (R, wall)], n, reg, rep=n / 2.0)
    lathe(m, (0, 0, 0), [(R * 1.04, wall), (R * 0.5, lerp(wall, H, 0.55)), (0.04, H)], n, stripe or reg, F if stripe == "stripe" else N_, rep=n / 2.0)
    if trim:
        lathe(m, (0, 0, 0), [(R * 1.06, wall - 0.26), (R * 1.07, wall + 0.05)], n, trim, trim_mask, rep=n / 2.0)
    m.bar((0, H - 0.1, 0), (0, H + 0.35, 0), 0.06, "wood_dk")
    lathe(m, (0, H + 0.35, 0), [(0.0, -0.09), (0.09, 0.0), (0.0, 0.1)], 5, top)
    a = math.pi / n
    quad(m, [(R * math.cos(a) + 0.02, 0, R * math.sin(a) * 0.7), (R * math.cos(a) + 0.02, 0, -R * math.sin(a) * 0.7),
             (R * math.cos(a) + 0.02, wall * 0.95, -R * math.sin(a) * 0.5), (R * math.cos(a) + 0.02, wall * 0.95, R * math.sin(a) * 0.5)], "dark")
    for k in range(n):
        t = 2 * math.pi * (k + 0.5) / n
        m.bar((R * math.cos(t), wall, R * math.sin(t)), ((R + 1.0) * math.cos(t), 0, (R + 1.0) * math.sin(t)), 0.025, "rope", sides=3)


def banner(m, base, h, w, hg, reg="mask", mask=F, pole="wood_dk", fin="gold", hang=False, tails=0):
    """A staff with a cloth: flying toward -x (`hang` False) or hung from a crossbar (a vexillum)."""
    x, y, z = base
    m.bar((x, y, z), (x, y + h, z), 0.06, pole)
    lathe(m, (x, y + h, z), [(0.0, 0.0), (0.07, 0.08), (0.0, 0.26)], 4, fin)
    if hang:
        m.bar((x, y + h - 0.12, z - w / 2 - 0.05), (x, y + h - 0.12, z + w / 2 + 0.05), 0.045, pole)
        quad(m, [(x + 0.03, y + h - 0.14 - hg, z - w / 2), (x + 0.03, y + h - 0.14 - hg, z + w / 2), (x + 0.03, y + h - 0.14, z + w / 2),
                 (x + 0.03, y + h - 0.14, z - w / 2)], reg, mask, both=True)
        quad(m, [(x + 0.035, y + h - 0.2 - hg, z - w / 2), (x + 0.035, y + h - 0.2 - hg, z + w / 2), (x + 0.035, y + h - 0.14 - hg, z + w / 2),
                 (x + 0.035, y + h - 0.14 - hg, z - w / 2)], "gold", both=True)
        return
    n = 4
    top = y + h - 0.08
    for k in range(n):
        u0, u1 = k / n, (k + 1) / n
        z0, z1 = z + 0.16 * math.sin(u0 * 5.0) * u0, z + 0.16 * math.sin(u1 * 5.0) * u1
        d0, d1 = 0.10 * u0 * u0, 0.10 * u1 * u1
        t0 = hg * (1.0 - 0.0 * u0)
        if tails and k == n - 1:
            tri(m, [(x - w * u0, top - d0 - t0, z0), (x - w * u0, top - d0, z0), (x - w * u1, top - d1 - hg * 0.25, z1)], reg, mask, both=True,
                uvs=[(u0, 0), (u0, 1), (u1, 0.75)])
            tri(m, [(x - w * u0, top - d0 - t0, z0), (x - w * u1, top - d1 - hg * 0.75, z1), (x - w * u0, top - d0 - t0 * 0.5, z0)], reg, mask,
                both=True, uvs=[(u0, 0), (u1, 0.25), (u0, 0.5)])
        else:
            quad(m, [(x - w * u0, top - d0 - hg, z0), (x - w * u1, top - d1 - hg, z1), (x - w * u1, top - d1, z1), (x - w * u0, top - d0, z0)],
                 reg, mask, both=True, uvs=[(u0, 0), (u1, 0), (u1, 1), (u0, 1)])


def cask(m, at, r, h, lying=False, yaw=0.0):
    x, y, z = at
    if not lying:
        lathe(m, at, [(r * 0.82, 0), (r, h * 0.5), (r * 0.82, h)], 8, "cask")
        lathe(m, at, [(r * 0.82, h), (0.0, h - 0.02)], 8, "wood")
        return
    c, s = math.cos(yaw), math.sin(yaw)
    a, b = V3(x - c * h / 2, y + r, z - s * h / 2), V3(x + c * h / 2, y + r, z + s * h / 2)
    mid = (a + b) / 2
    m.bar(a, mid, r * 1.64, "cask", sides=8, w1=r * 2.0)
    m.bar(mid, b, r * 2.0, "cask", sides=8, w1=r * 1.64)


def firepit(m, at=(0, 0, 0), r=0.55, fh=0.9, stones=9):
    x, y, z = at
    lathe(m, (x, y + 0.01, z), [(r * 1.5, 0.0), (r * 0.9, 0.02), (0.0, 0.03)], 10, "ash")
    rng = np.random.default_rng(5)
    for k in range(stones):
        t = 2 * math.pi * k / stones + rng.uniform(-0.1, 0.1)
        sr = rng.uniform(0.11, 0.17)
        lathe(m, (x + r * math.cos(t), y, z + r * math.sin(t)), [(sr, 0), (sr * 0.9, sr * 0.7), (0.0, sr * 1.1)], 5, "stone", a0=rng.uniform(0, 1))
    for k in range(4):
        t = math.pi * k / 4 + 0.3
        m.bar((x - r * 0.7 * math.cos(t), y + 0.05, z - r * 0.7 * math.sin(t)), (x + r * 0.5 * math.cos(t), y + 0.22, z + r * 0.5 * math.sin(t)), 0.1, "char", sides=4)
    lathe(m, (x, y + 0.04, z), [(r * 0.62, 0.0), (r * 0.3, 0.1), (0.0, 0.12)], 6, "ember", FIRE)
    flame(m, (x, y + 0.1, z), fh, r * 0.42, 3)


def tripod(m, at, h, spread, w=0.05, reg="wood_dk"):
    x, y, z = at
    for k in range(3):
        t = 2 * math.pi * k / 3 + 0.5
        m.bar((x + spread * math.cos(t), y, z + spread * math.sin(t)), (x - 0.05 * math.cos(t), y + h, z - 0.05 * math.sin(t)), w, reg, sides=4)


def pot(m, at, r, reg="iron"):
    lathe(m, at, [(r * 0.5, 0), (r, r * 0.5), (r * 0.95, r * 0.95), (r * 0.75, r * 1.05)], 7, reg)
    lathe(m, (at[0], at[1] + r * 0.95, at[2]), [(r * 0.75, 0), (0.0, -0.02)], 7, "dark")


def torch(m, at, h, lean=(0, 0), cup="iron", fh=0.55, post="wood_dk", w=0.09):
    x, y, z = at
    tx, tz = x + lean[0], z + lean[1]
    m.bar((x, y, z), (tx, y + h, tz), w, post)
    lathe(m, (tx, y + h, tz), [(0.05, -0.1), (0.13, 0.06), (0.11, 0.1)], 6, cup)
    lathe(m, (tx, y + h + 0.06, tz), [(0.1, 0), (0.0, 0.06)], 6, "ember", FIRE)
    flame(m, (tx, y + h + 0.08, tz), fh, 0.11, 2)


def lantern(m, at, s=0.16):
    x, y, z = at
    m.box((x, y + s * 0.9, z), (s * 0.9, s * 1.5, s * 0.9), "flame", FIRE)
    for a, b in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
        m.bar((x + a * s * 0.47, y, z + b * s * 0.47), (x + a * s * 0.47, y + s * 1.7, z + b * s * 0.47), 0.03, "iron", sides=3)
    lathe(m, (x, y + s * 1.65, z), [(s * 0.8, 0), (s * 0.3, s * 0.45), (0.0, s * 0.6)], 4, "iron", a0=math.pi / 4)
    m.box((x, y - 0.02, z), (s * 1.1, 0.05, s * 1.1), "iron")


def shield(m, at, yaw, w, h, lean=0.3, oval=True, reg="shield", mask=F):
    """A shield leaning back about its foot, its face toward (cos yaw, sin yaw)."""
    x, y, z = at
    fx, fz = math.cos(yaw), math.sin(yaw)
    sx, sz = -fz, fx
    n = 8 if oval else 4
    ring = []
    for k in range(n):
        t = 2 * math.pi * k / n + (0 if oval else math.pi / 4)
        a, b = math.cos(t) * w / 2 * (1.0 if oval else 1.41), math.sin(t) * h / 2 * (1.0 if oval else 1.41)
        yy = h / 2 + b
        back = -lean * yy
        ring.append(((x + sx * a + fx * back, y + yy * math.cos(lean * 0.6), z + sz * a + fz * back), (0.5 + a / w, yy / h)))
    cy = h / 2
    ctr = (x + fx * (-lean * cy + 0.06), y + cy * math.cos(lean * 0.6), z + fz * (-lean * cy + 0.06))
    for k in range(n):
        (p0, u0), (p1, u1) = ring[k], ring[(k + 1) % n]
        tri(m, [p1, p0, ctr], reg, mask, both=True, uvs=[u1, u0, (0.5, 0.5)])
    lathe(m, (ctr[0] + fx * 0.02, ctr[1], ctr[2] + fz * 0.02), [(0.0, -0.07), (0.09, 0.0), (0.0, 0.07)], 5, "gold")


def spear(m, a, b, w=0.035, tip="iron", shaft="wood"):
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    m.bar(a, b, w, shaft, sides=3)
    m.bar(b, b + d * 0.32, w * 2.2, tip, sides=3, w1=0.01)


def musket(m, a, b):
    a, b = Vector(a), Vector(b)
    d = (b - a)
    m.bar(a, a + d * 0.3, 0.09, "wood", sides=4, w1=0.06)
    m.bar(a + d * 0.3, b, 0.045, "iron", sides=4)


def chest(m, at, sz, reg="wood_dk", band="iron", lid=0.0):
    x, y, z = at
    L, H, W = sz
    m.box((x, y + H * 0.35, z), (L, H * 0.7, W), reg)
    m.box((x, y + H * 0.85 + lid, z), (L, H * 0.3, W), reg, taper=0.7)
    for e in (-0.32, 0.32):
        m.box((x + e * L, y + H * 0.5, z), (L * 0.07, H * 1.02, W * 1.03), band, taper=0.82)


def wheel(m, ctr, r, w=0.1, reg="wood_dk", n=10, spokes=True):
    """A cart or gun wheel standing in the x-y plane at ctr: the felloe as a ring of bars, spokes, a hub."""
    x, y, z = ctr
    for k in range(n):
        t0, t1 = 2 * math.pi * k / n, 2 * math.pi * (k + 1) / n
        m.bar((x + r * math.cos(t0), y + r * math.sin(t0), z), (x + r * math.cos(t1), y + r * math.sin(t1), z), w, reg, sides=4)
    if spokes:
        for k in range(n // 2):
            t = 2 * math.pi * k / (n // 2) + 0.3
            m.bar((x - r * math.cos(t), y - r * math.sin(t), z), (x + r * math.cos(t), y + r * math.sin(t), z), w * 0.5, "wood", sides=3)
    m.bar((x, y, z - w * 0.9), (x, y, z + w * 0.9), w * 2.0, "iron", sides=6)


def crate(m, at, s, yaw=0.0):
    m.box((at[0], at[1] + s / 2, at[2]), (s, s, s * 0.9), "wood")


def stake(m, a, b, w=0.12, reg="wood", point=0.3):
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    m.bar(a, b, w, reg, sides=5)
    m.bar(b, b + d * point, w, "pale", sides=5, w1=0.015)


def bank(m, L, prof, reg, top=None, rep=2.0, ends=True):
    """An earth bank along x: `prof` (z, y) pairs from the inner toe over the crest to the outer toe."""
    for j in range(len(prof) - 1):
        (z0, y0), (z1, y1) = prof[j], prof[j + 1]
        r = top if (top and abs(y0 - y1) < 0.05 and y0 > 0.3) else reg
        n = int(rep)
        for k in range(n):
            x0, x1 = -L / 2 + L * k / n, -L / 2 + L * (k + 1) / n
            quad(m, [(x0, y0, z0), (x0, y1, z1), (x1, y1, z1), (x1, y0, z0)], r, uvs=[(0, j / len(prof)), (0, (j + 1) / len(prof)), (1, (j + 1) / len(prof)), (1, j / len(prof))])
    if ends:
        for e in (1, -1):
            x = e * L / 2
            c = (x, 0.0, (prof[0][0] + prof[-1][0]) / 2)
            for j in range(len(prof) - 1):
                p = [c, (x, prof[j][1], prof[j][0]), (x, prof[j + 1][1], prof[j + 1][0])]
                tri(m, p if e < 0 else p[::-1], reg)


# ---------------------------------------------------------------------------------------------------------------------------------
# breastworks (along x, LEN_WORK long, the enemy on +z)
def b_work_rome(m):
    L = LEN_WORK
    bank(m, L, [(-1.1, 0), (-0.75, 0.55), (-0.35, 0.6), (-0.3, 1.0), (0.3, 1.0), (0.55, 0.62), (0.9, 0.3), (1.3, 0)], "turf", "earth")
    rng = np.random.default_rng(21)
    # the cut turves of the outer face: pale courses, so the bank reads as built and not as a dark strip
    for j, (y, z) in enumerate(((0.36, 0.86), (0.66, 0.53))):
        for k in range(5):
            x = -L / 2 + L * (k + 0.5 + 0.5 * (j % 2)) / 5.5
            m.box((x, y, z), (0.78, 0.13, 0.2), "pale")
    n = 11
    for k in range(n):
        x = -L / 2 + L * (k + 0.5) / n + rng.uniform(-0.05, 0.05)
        stake(m, (x, 0.75, 0.05), (x + rng.uniform(-0.05, 0.05), 2.05 + rng.uniform(-0.1, 0.12), 0.32 + rng.uniform(-0.04, 0.06)), 0.15, "pale", 0.34)
    m.bar((-L / 2, 1.5, 0.22), (L / 2, 1.5, 0.22), 0.09, "wood", sides=4)
    for k in range(4):   # the pila muralia lashed in crosses on the outer slope
        x = -L / 2 + L * (k + 0.5) / 4
        stake(m, (x - 0.35, 0.4, 0.75), (x + 0.3, 1.15, 1.25), 0.08, "wood", 0.22)
        stake(m, (x + 0.35, 0.4, 0.75), (x - 0.3, 1.15, 1.25), 0.08, "wood", 0.22)


def b_work_wattle(m):
    L = LEN_WORK
    bank(m, L, [(-1.0, 0), (-0.55, 0.6), (0.25, 0.7), (0.7, 0.35), (1.2, 0)], "earth")
    rng = np.random.default_rng(22)
    n = 8
    for k in range(n):
        x = -L / 2 + L * (k + 0.5) / n
        stake(m, (x, 0.5, 0.1), (x + rng.uniform(-0.04, 0.04), 1.75 + rng.uniform(-0.08, 0.1), 0.1), 0.1, "bark", 0.2)
    quad(m, [(-L / 2, 0.68, 0.17), (L / 2, 0.68, 0.17), (L / 2, 1.55, 0.17), (-L / 2, 1.55, 0.17)], "wicker", both=True, uvs=[(0, 0), (1, 0), (1, 1), (0, 1)])


def b_work_euro(m):
    L = LEN_WORK
    bank(m, L, [(-0.9, 0), (-0.5, 0.5), (0.5, 0.55), (1.0, 0.25), (1.5, 0)], "earth")
    n = 5
    rng = np.random.default_rng(23)
    for k in range(n):   # gabions: wicker baskets filled with earth
        x = -L / 2 + L * (k + 0.5) / n
        h = 0.95 + rng.uniform(-0.05, 0.08)
        lathe(m, (x, 0.5, 0.05), [(0.46, 0), (0.47, h)], 8, "wicker", rep=2)
        lathe(m, (x, 0.5 + h, 0.05), [(0.47, 0), (0.25, 0.1), (0.0, 0.12)], 8, "earth")
        for q in range(4):
            t = math.pi / 4 + math.pi / 2 * q
            m.bar((x + 0.46 * math.cos(t), 0.5, 0.05 + 0.46 * math.sin(t)), (x + 0.46 * math.cos(t), 0.5 + h + 0.18, 0.05 + 0.46 * math.sin(t)), 0.04, "wood", sides=3)
    for k in range(2):   # fascines on the outer slope
        m.bar((-L / 2 + 0.05, 0.42 - k * 0.2, 0.75 + k * 0.32), (L / 2 - 0.05, 0.42 - k * 0.2, 0.75 + k * 0.32), 0.3, "thatch", sides=6)
    for k in range(5):   # chevaux de frise before it
        x = -L / 2 + L * (k + 0.5) / 5
        stake(m, (x, 0.0, 1.55), (x + 0.1, 0.75, 2.2), 0.07, "wood_dk", 0.2)
        stake(m, (x + 0.3, 0.0, 2.15), (x + 0.2, 0.75, 1.5), 0.07, "wood_dk", 0.2)
    m.bar((-L / 2, 0.36, 1.85), (L / 2, 0.36, 1.85), 0.13, "wood_dk", sides=4)


def b_work_pirate(m):
    L = LEN_WORK
    cask(m, (-2.05, 0, 0.1), 0.38, 0.95)
    cask(m, (-1.3, 0, 0.0), 0.38, 0.95)
    cask(m, (-1.68, 0.95, 0.05), 0.34, 0.85)
    chest(m, (-0.35, 0, 0.1), (1.1, 0.7, 0.6))
    m.box((-0.35, 1.0, 0.1), (0.8, 0.55, 0.7), "wood")
    m.box((0.75, 0.42, 0.05), (0.85, 0.85, 0.8), "wood")
    cask(m, (1.75, 0, 0.1), 0.42, 1.05, lying=True, yaw=0.15)
    cask(m, (1.75, 0.8, 0.05), 0.34, 0.9, lying=True, yaw=-0.1)
    m.bar((-2.5, 1.35, 0.42), (2.5, 1.15, 0.5), 0.17, "wood_dk", sides=6)     # a spar lashed across
    quad(m, [(-2.4, 0.05, 0.56), (0.3, 0.05, 0.6), (0.3, 1.2, 0.47), (-2.4, 1.3, 0.45)], "sail", both=True)   # a sail hung on it
    for k in range(3):
        x = 0.8 + k * 0.6
        stake(m, (x, 0, 0.75), (x + 0.1, 1.25, 1.15), 0.09, "wood", 0.22)
    lathe(m, (2.25, 0, 0.25), [(0.3, 0), (0.34, 0.25), (0.2, 0.5)], 6, "sail")   # a sack


def b_work_native(m):
    L = LEN_WORK
    rng = np.random.default_rng(25)
    n = 15
    for k in range(n):
        x = -L / 2 + L * (k + 0.5) / n
        h = 2.25 + rng.uniform(-0.25, 0.3)
        stake(m, (x, 0, rng.uniform(-0.04, 0.04)), (x + rng.uniform(-0.04, 0.04), h, rng.uniform(-0.03, 0.05)), 0.3, "bark", 0.34)
    for y in (0.7, 1.6):
        m.bar((-L / 2, y, 0.17), (L / 2, y, 0.17), 0.1, "rope", sides=4)
        m.bar((-L / 2, y, -0.17), (L / 2, y, -0.17), 0.09, "wood_dk", sides=4)
    for k in range(3):   # a firing step of logs behind
        m.bar((-L / 2 + 0.1, 0.18, -0.55 - k * 0.0), (L / 2 - 0.1, 0.18, -0.55), 0.34, "bark", sides=6)


def b_work_burnt(m):
    L = LEN_WORK
    bank(m, L, [(-1.0, 0), (-0.5, 0.3), (0.4, 0.32), (1.1, 0)], "ash")
    rng = np.random.default_rng(26)
    for k in range(9):
        x = -L / 2 + L * (k + 0.5) / 9 + rng.uniform(-0.1, 0.1)
        h = rng.uniform(0.35, 1.1)
        m.bar((x, 0.2, 0.1), (x + rng.uniform(-0.2, 0.2), 0.2 + h, 0.1 + rng.uniform(-0.2, 0.2)), 0.13, "char", sides=5, w1=0.04)
    m.bar((-1.6, 0.36, 0.5), (0.4, 0.3, 0.9), 0.13, "char", sides=5)
    lathe(m, (0.9, 0.3, 0.0), [(0.3, 0.0), (0.12, 0.05), (0.0, 0.06)], 6, "ember", FIRE)


# posts at an opening (one stands each side of a gap; the fire toward the opening is the view's to mirror)
def b_gate_rome(m):
    m.box((0, 1.6, 0), (0.32, 3.2, 0.32), "wood_dk")
    m.box((0, 3.25, 0), (0.5, 0.12, 0.5), "wood")
    m.bar((0, 2.3, 0), (0.75, 2.75, 0), 0.07, "iron", sides=4)
    lathe(m, (0.78, 2.75, 0), [(0.06, -0.08), (0.17, 0.08), (0.14, 0.12)], 6, "iron")
    lathe(m, (0.78, 2.84, 0), [(0.13, 0), (0.0, 0.07)], 6, "ember", FIRE)
    flame(m, (0.78, 2.86, 0), 0.7, 0.14, 3)
    shield(m, (-0.2, 0.9, 0.0), math.pi, 0.75, 1.15, lean=0.02, oval=False)
    for s in (1, -1):
        stake(m, (0.0, 0, s * 0.5), (0.0, 1.5, s * 0.95), 0.1, "wood", 0.25)


def b_gate_wattle(m):
    stake(m, (0, 0, 0), (0, 2.7, 0), 0.26, "bark", 0.3)
    m.bar((0, 1.9, 0), (0.6, 2.3, 0), 0.06, "wood_dk", sides=4)
    torch(m, (0.6, 2.2, 0), 0.25, fh=0.65, w=0.07)
    shield(m, (-0.16, 0.7, 0), math.pi, 0.8, 0.8, lean=0.02)
    lathe(m, (0, 2.25, 0), [(0.2, 0), (0.22, 0.12), (0.2, 0.24)], 6, "rope")


def b_gate_euro(m):
    m.box((0, 1.25, 0), (0.2, 2.5, 0.2), "wood_dk")
    m.bar((0, 2.4, 0), (0.6, 2.4, 0), 0.05, "iron", sides=4)
    m.bar((0, 1.9, 0), (0.45, 2.4, 0), 0.04, "iron", sides=4)
    lantern(m, (0.6, 1.95, 0), 0.2)
    m.bar((0.6, 2.4, 0), (0.6, 2.3, 0), 0.03, "iron", sides=3)
    # the sentry box beside it: planked, a band and a pointed roof in the colours, an open dark doorway
    m.box((-0.2, 1.0, -1.0), (0.9, 2.0, 0.9), "wood")
    m.box((-0.2, 1.72, -1.0), (0.94, 0.24, 0.94), "mask", F)
    m.box((-0.2, 0.12, -1.0), (0.96, 0.24, 0.96), "wood_dk")
    lathe(m, (-0.2, 2.0, -1.0), [(0.76, 0), (0.0, 0.7)], 4, "mask", F, a0=math.pi / 4)
    lathe(m, (-0.2, 2.7, -1.0), [(0.07, 0), (0.07, 0.1), (0.0, 0.18)], 5, "gold")
    quad(m, [(0.26, 0.24, -0.72), (0.26, 0.24, -1.28), (0.26, 1.55, -1.28), (0.26, 1.55, -0.72)], "dark")


def b_gate_pirate(m):
    m.bar((0, 0, 0), (0.1, 3.0, 0), 0.2, "wood_dk", sides=6, w1=0.14)
    m.bar((0.1, 2.75, 0), (0.75, 2.6, 0), 0.06, "wood_dk", sides=4)
    lantern(m, (0.72, 2.2, 0), 0.19)
    lathe(m, (0.1, 3.1, 0), [(0.0, -0.16), (0.16, -0.02), (0.15, 0.1), (0.0, 0.2)], 6, "bone")   # a skull on the post
    m.box((0.22, 3.08, 0.06), (0.05, 0.06, 0.05), "dark")
    m.box((0.22, 3.08, -0.06), (0.05, 0.06, 0.05), "dark")
    cask(m, (-0.2, 0, 0.55), 0.34, 0.85)
    lathe(m, (0.05, 1.3, 0), [(0.2, 0), (0.25, 0.1), (0.2, 0.2)], 6, "rope")


def b_gate_native(m):
    stake(m, (0, 0, 0), (0, 3.0, 0), 0.34, "bark", 0.3)
    for y, r in ((1.0, "red"), (1.45, "white"), (1.9, "red")):
        lathe(m, (0, y, 0), [(0.2, 0), (0.21, 0.2)], 7, r)
    m.bar((0, 2.3, 0), (0.7, 2.7, 0), 0.08, "bark", sides=4)
    torch(m, (0.7, 2.55, 0), 0.3, fh=0.7, cup="clay", w=0.08)
    for k in range(5):   # feathers
        t = -0.6 + k * 0.3
        tri(m, [(0, 2.95, 0.02), (math.sin(t) * 0.75, 3.0 + math.cos(t) * 0.75, 0.0), (math.sin(t + 0.14) * 0.3, 2.95 + math.cos(t + 0.14) * 0.3, 0)],
            "feather", both=True)


# ---------------------------------------------------------------------------------------------------------------------------------
# tents
def b_tent_papilio(m):          # the legion's eight-man leather tent
    ridge_tent(m, 3.0, 3.0, 1.75, 0.55, "leather")


def b_tent_praetorium(m):       # the general's: larger, a faction valance, an awning on poles before the door
    ridge_tent(m, 5.4, 4.4, 2.9, 1.3, "leather", trim="mask", trim_mask=F)
    quad(m, [(2.7, 1.9, -1.5), (4.3, 1.75, -1.5), (4.3, 1.75, 1.5), (2.7, 1.9, 1.5)], "mask", F, both=True)
    for s in (1, -1):
        m.bar((4.25, 0, s * 1.45), (4.25, 1.95, s * 1.45), 0.08, "wood_dk")
        lathe(m, (4.25, 1.95, s * 1.45), [(0.0, 0), (0.07, 0.07), (0.0, 0.2)], 4, "gold")


def b_tent_hellene(m):          # white linen, a faction stripe along the eaves
    ridge_tent(m, 3.4, 2.8, 2.0, 0.7, "canvas", trim="mask", trim_mask=F)


def b_tent_hellene_big(m):
    round_tent(m, 2.5, 1.5, 3.3, "canvas", n=10, trim="mask", trim_mask=F, stripe="stripe")


def b_tent_punic(m):            # a striped pavilion
    round_tent(m, 1.9, 1.3, 2.7, "stripe", n=8, trim="gold", stripe="stripe")
    # (the wall's stripe swatch carries the faction too)


def b_tent_punic_big(m):
    ridge_tent(m, 5.2, 4.2, 3.0, 1.4, "canvas", trim="gold", stripe="stripe")
    for s in (1, -1):
        lathe(m, (2.65, 0, s * 2.3), [(0.2, 0), (0.34, 0.5), (0.16, 0.9), (0.22, 1.0)], 7, "clay")


def b_tent_tribal(m):           # a hide shelter over bent poles
    lathe(m, (0, 0, 0), [(1.7, 0), (1.55, 0.8), (0.9, 1.5), (0.0, 1.75)], 8, "hide", sx=1.0, sz=0.8)
    quad(m, [(1.66, 0, 0.42), (1.66, 0, -0.42), (1.42, 1.0, -0.3), (1.42, 1.0, 0.3)], "dark")
    for k in range(4):
        t = 0.5 + k * 1.5
        m.bar((1.6 * math.cos(t), 0.3, 1.3 * math.sin(t)), (1.9 * math.cos(t), 0.0, 1.6 * math.sin(t)), 0.2, "stone", sides=5)


def b_tent_tribal_big(m):       # the chief's: a round thatched hut, shields at the door
    lathe(m, (0, 0, 0), [(2.4, 0), (2.4, 1.2)], 10, "wicker", rep=5)
    lathe(m, (0, 0, 0), [(2.9, 0.95), (1.4, 2.5), (0.0, 3.6)], 10, "thatch", rep=5)
    quad(m, [(2.42, 0, 0.5), (2.42, 0, -0.5), (2.42, 1.15, -0.5), (2.42, 1.15, 0.5)], "dark")
    for s in (1, -1):
        shield(m, (2.5, 0, s * 1.0), 0.0, 0.7, 1.2, lean=0.25)


def b_tent_wedge(m):            # the soldiers' canvas wedge tent
    ridge_tent(m, 2.2, 2.0, 1.7, 0.0, "canvas")


def b_tent_bell(m):
    round_tent(m, 1.9, 0.7, 2.9, "canvas", n=10, top="mask")


def b_tent_marquee(m):          # the officers': walls, a scalloped valance in the colours, a table before it
    ridge_tent(m, 5.0, 3.8, 3.0, 1.7, "canvas", trim="stripe", trim_mask=F)
    for e in (1, -1):
        lathe(m, (e * 2.52, 3.18, 0), [(0.0, 0), (0.1, 0.1), (0.0, 0.3)], 4, "gold")
    m.box((3.6, 0.72, 0), (0.9, 0.06, 1.3), "wood")
    for a, b in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
        m.bar((3.6 + a * 0.38, 0, b * 0.58), (3.6 + a * 0.38, 0.72, b * 0.58), 0.05, "wood_dk", sides=4)
    quad(m, [(3.3, 0.76, -0.4), (3.9, 0.76, -0.4), (3.9, 0.76, 0.35), (3.3, 0.76, 0.35)][::-1], "pale")   # the map
    m.box((3.6, 0.25, 1.0), (0.4, 0.5, 0.4), "wood_dk")


def b_tent_sail(m):             # a sail over a spar between crossed oars
    for e in (1, -1):
        m.bar((e * 1.6, 0, -0.7), (e * 1.6, 1.95, 0.25), 0.07, "wood", sides=4)
        m.bar((e * 1.6, 0, 0.9), (e * 1.6, 1.95, 0.05), 0.07, "wood", sides=4)
    m.bar((-2.0, 1.8, 0.15), (2.0, 1.8, 0.15), 0.12, "wood_dk", sides=5)
    quad(m, [(-1.9, 1.8, 0.15), (1.9, 1.8, 0.15), (2.1, 0.05, -2.1), (-2.1, 0.05, -2.1)], "sail", both=True)
    quad(m, [(-1.9, 1.8, 0.15), (1.9, 1.8, 0.15), (1.9, 1.15, 1.05), (-1.9, 1.15, 1.05)][::-1], "sail", both=True)
    lathe(m, (-0.8, 0, -0.6), [(0.34, 0), (0.4, 0.3), (0.22, 0.55)], 6, "sail")
    cask(m, (1.0, 0, -0.5), 0.3, 0.75)
    quad(m, [(-1.5, 0.45, -0.2), (0.3, 0.45, -0.2), (0.3, 0.3, -1.1), (-1.5, 0.3, -1.1)], "net", both=True)   # a hammock


def b_tent_captain(m):          # the captain's: a striped awning off a boat's mast, a chest and a chair
    ridge_tent(m, 4.2, 3.4, 2.7, 1.2, "sail", trim="black", stripe="stripe")
    chest(m, (2.9, 0, 0.9), (0.9, 0.6, 0.55), lid=0.0)
    cask(m, (2.8, 0, -1.0), 0.32, 0.8)


def b_shelter_thatch(m):        # a palm-thatch shelter on four posts, a hammock slung under
    for a, b in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
        m.bar((a * 1.5, 0, b * 1.1), (a * 1.5, 1.7 if b > 0 else 1.45, b * 1.1), 0.12, "bark", sides=5)
    quad(m, [(-1.9, 1.35, -1.6), (1.9, 1.35, -1.6), (1.9, 2.3, 0.0), (-1.9, 2.3, 0.0)][::-1], "thatch", both=True)
    quad(m, [(-1.9, 2.3, 0.0), (1.9, 2.3, 0.0), (1.9, 1.6, 1.6), (-1.9, 1.6, 1.6)][::-1], "thatch", both=True)
    m.bar((-1.95, 2.32, 0), (1.95, 2.32, 0), 0.12, "bark", sides=5)
    for k in range(3):
        u0, u1 = k / 3, (k + 1) / 3
        d0, d1 = 0.5 * math.sin(u0 * math.pi), 0.5 * math.sin(u1 * math.pi)
        quad(m, [(-1.5 + 3.0 * u0, 1.25 - d0, -0.3), (-1.5 + 3.0 * u1, 1.25 - d1, -0.3), (-1.5 + 3.0 * u1, 1.25 - d1, 0.3), (-1.5 + 3.0 * u0, 1.25 - d0, 0.3)],
             "net", both=True, uvs=[(u0, 0), (u1, 0), (u1, 1), (u0, 1)])
    pot(m, (1.0, 0, -0.6), 0.24, "clay")


def b_hut_chief(m):             # the chief's house: an oval thatched roof to the ground, a carved post
    lathe(m, (0, 0, 0), [(2.3, 0), (2.3, 0.9)], 10, "wicker", rep=5, sx=1.25)
    lathe(m, (0, 0, 0), [(2.8, 0.7), (1.5, 2.4), (0.0, 3.5)], 10, "thatch", rep=5, sx=1.25)
    m.box((3.1, 0.75, 0), (1.1, 1.5, 1.3), "wicker", top="thatch")
    quad(m, [(3.66, 0, 0.45), (3.66, 0, -0.45), (3.66, 1.3, -0.45), (3.66, 1.3, 0.45)], "dark")
    stake(m, (3.9, 0, 1.5), (3.9, 2.2, 1.5), 0.26, "bark", 0.2)
    for y, r in ((0.9, "red"), (1.3, "white"), (1.7, "feather")):
        lathe(m, (3.9, y, 1.5), [(0.16, 0), (0.17, 0.18)], 6, r)


# ---------------------------------------------------------------------------------------------------------------------------------
# fires and light
def b_firepit(m):
    firepit(m)


def b_fire_tripod(m):           # a cooking pot hung over the fire
    firepit(m, fh=0.6)
    tripod(m, (0, 0, 0), 1.75, 0.8, 0.06)
    m.bar((0, 1.7, 0), (0, 1.0, 0), 0.025, "iron", sides=3)
    pot(m, (0, 0.62, 0), 0.26, "iron")


def b_fire_spit(m):             # a boar on a spit between two forked stakes
    firepit(m, fh=0.5, r=0.65)
    for s in (1, -1):
        m.bar((0, 0, s * 1.05), (0, 1.0, s * 1.05), 0.08, "bark", sides=4)
        m.bar((0, 0.9, s * 1.05), (0.12, 1.15, s * 1.05), 0.05, "bark", sides=3)
        m.bar((0, 0.9, s * 1.05), (-0.12, 1.15, s * 1.05), 0.05, "bark", sides=3)
    m.bar((0, 1.0, -1.25), (0, 1.0, 1.25), 0.04, "iron", sides=3)
    m.bar((0, 1.0, -0.5), (0, 1.0, 0.0), 0.3, "hide", sides=6, w1=0.42)
    m.bar((0, 1.0, 0.0), (0, 1.0, 0.5), 0.42, "hide", sides=6, w1=0.24)


def b_brazier(m):               # an iron basket on three legs
    tripod(m, (0, 0, 0), 0.75, 0.32, 0.045, "iron")
    lathe(m, (0, 0.7, 0), [(0.14, 0), (0.3, 0.26), (0.32, 0.3)], 7, "iron")
    lathe(m, (0, 0.95, 0), [(0.28, 0), (0.12, 0.08), (0.0, 0.1)], 7, "ember", FIRE)
    flame(m, (0, 0.98, 0), 0.7, 0.2, 3)


def b_torch(m):                 # a torch on a stake, for the lanes
    torch(m, (0, 0, 0), 1.9, lean=(0.12, 0))


def b_lantern_post(m):
    m.bar((0, 0, 0), (0, 2.2, 0), 0.1, "wood_dk", sides=4)
    m.bar((0, 2.15, 0), (0.5, 2.15, 0), 0.05, "iron", sides=4)
    lantern(m, (0.5, 1.72, 0), 0.19)


def b_woodpile(m):
    for r in range(3):
        for k in range(4 - r):
            m.bar((-0.8, 0.13 + r * 0.24, -0.45 + (k + r * 0.5) * 0.3), (0.8, 0.13 + r * 0.24, -0.45 + (k + r * 0.5) * 0.3), 0.26, "bark", sides=6)
    m.bar((1.15, 0, 0.3), (1.2, 0.5, 0.3), 0.4, "bark", sides=6)   # the chopping block and the axe
    m.bar((1.2, 0.5, 0.3), (1.45, 1.1, 0.1), 0.045, "wood", sides=3)
    m.box((1.25, 0.56, 0.28), (0.2, 0.1, 0.05), "iron")


# ---------------------------------------------------------------------------------------------------------------------------------
# standards
def b_std_rome(m):              # the vexillum and the signum side by side
    banner(m, (0, 0, 0.35), 3.4, 0.8, 0.85, hang=True)
    m.bar((0, 0, -0.35), (0, 3.5, -0.35), 0.055, "wood_dk")
    for k, y in enumerate((2.2, 2.55, 2.9)):
        lathe(m, (0, y, -0.35), [(0.0, -0.03), (0.16, 0.0), (0.0, 0.03)], 8, "gold")
    lathe(m, (0, 3.2, -0.35), [(0.22, 0), (0.24, 0.05), (0.0, 0.07)], 8, "gold")
    # the eagle: body, wings spread
    lathe(m, (0, 3.5, -0.35), [(0.0, 0), (0.09, 0.1), (0.05, 0.24), (0.0, 0.3)], 5, "gold")
    for s in (1, -1):
        tri(m, [(0, 3.62, -0.35), (0, 3.95, -0.35 + s * 0.42), (0, 3.56, -0.35 + s * 0.3)], "gold", both=True)


def b_std_hellene(m):           # a pennon with tails on a sarissa, a shield at its foot
    banner(m, (0, 0, 0), 4.2, 1.5, 0.75, tails=1, fin="iron")
    shield(m, (0.25, 0, 0), 0.0, 0.95, 0.95, lean=0.3)


def b_std_punic(m):             # the crescent over the disc
    m.bar((0, 0, 0), (0, 3.3, 0), 0.06, "wood_dk")
    lathe(m, (0, 3.5, 0), [(0.0, -0.2), (0.2, 0.0), (0.0, 0.2)], 10, "gold", sx=0.25)
    for k in range(6):
        t0, t1 = math.pi * (0.1 + 0.8 * k / 6), math.pi * (0.1 + 0.8 * (k + 1) / 6)
        quad(m, [(0, 3.95 - 0.34 * math.sin(t0), 0.34 * math.cos(t0)), (0, 3.95 - 0.34 * math.sin(t1), 0.34 * math.cos(t1)),
                 (0, 4.0 - 0.22 * math.sin(t1), 0.3 * math.cos(t1)), (0, 4.0 - 0.22 * math.sin(t0), 0.3 * math.cos(t0))], "gold", both=True)
    banner(m, (0, 0, 0), 3.0, 0.5, 1.3, hang=True, reg="stripe")


def b_std_tribal(m):            # the boar on a pole, torcs and a horse tail
    m.bar((0, 0, 0), (0, 3.2, 0), 0.07, "bark")
    m.box((0, 3.28, 0), (0.75, 0.3, 0.16), "gold", tx=0.8)
    m.box((0.42, 3.3, 0), (0.22, 0.18, 0.12), "gold")
    for x in (-0.25, 0.25):
        m.bar((x, 3.15, 0), (x, 3.0, 0), 0.05, "gold", sides=3)
    for k in range(4):
        tri(m, [(-0.3 + k * 0.16, 3.42, 0), (-0.22 + k * 0.16, 3.6, 0), (-0.14 + k * 0.16, 3.42, 0)], "gold", both=True)
    banner(m, (0, 0, 0), 2.9, 0.35, 0.9, hang=True)
    m.bar((0, 2.0, 0), (-0.1, 1.2, 0.1), 0.12, "hide", sides=4, w1=0.02)


def b_std_euro(m):              # the colours on a tall staff, a drum at its foot
    banner(m, (0, 0, 0), 5.2, 2.3, 1.5, reg="mask")
    lathe(m, (0.5, 0, 0.3), [(0.3, 0), (0.3, 0.45)], 8, "mask", F)
    lathe(m, (0.5, 0.45, 0.3), [(0.31, 0), (0.0, 0.01)], 8, "bone")
    lathe(m, (0.5, 0.0, 0.3), [(0.32, 0.0), (0.32, 0.06)], 8, "gold")
    lathe(m, (0.5, 0.4, 0.3), [(0.32, 0.0), (0.32, 0.06)], 8, "gold")


def b_std_pirate(m):            # the black flag
    banner(m, (0, 0, 0), 4.6, 2.0, 1.3, reg="black", mask=N_, fin="bone")
    # skull and bones on the cloth (both sides): a pale lozenge and a cross
    for zz in (0.03, -0.03):
        quad(m, [(-1.0, 3.75, zz + 0.05), (-0.75, 3.55, zz + 0.05), (-0.75, 3.95, zz + 0.05), (-1.0, 4.15, zz + 0.05)], "bone", both=True)
        quad(m, [(-1.35, 3.45, zz + 0.07), (-0.45, 3.9, zz + 0.04), (-0.45, 3.98, zz + 0.04), (-1.35, 3.53, zz + 0.07)], "bone", both=True)
        quad(m, [(-1.35, 3.95, zz + 0.07), (-0.45, 3.5, zz + 0.04), (-0.45, 3.58, zz + 0.04), (-1.35, 4.03, zz + 0.07)], "bone", both=True)


def b_std_native(m):            # a feathered staff with a painted disc
    m.bar((0, 0, 0), (0, 3.3, 0), 0.07, "bark")
    lathe(m, (0, 3.2, 0), [(0.0, -0.36), (0.36, 0.0), (0.0, 0.36)], 10, "mask", F, sx=0.12)
    lathe(m, (0.03, 3.2, 0), [(0.0, -0.16), (0.16, 0.0), (0.0, 0.16)], 8, "gold", sx=0.2)
    for k in range(9):
        t = math.pi * (-0.5 + k / 8.0)
        tri(m, [(0, 3.2 + 0.34 * math.cos(t - 0.12), 0.34 * math.sin(t - 0.12)), (0, 3.2 + 1.0 * math.cos(t), 1.0 * math.sin(t)),
                (0, 3.2 + 0.34 * math.cos(t + 0.12), 0.34 * math.sin(t + 0.12))], "feather" if k % 2 == 0 else "red", both=True)
    for k in range(3):
        m.bar((0, 2.5 - k * 0.1, 0), (0.05, 1.7 - k * 0.15, 0.25 - k * 0.2), 0.03, "feather" if k != 1 else "white", sides=3)


# ---------------------------------------------------------------------------------------------------------------------------------
# gear
def b_arms_rome(m):             # scuta leaned on a stand of pila, helmets on the butts
    for k in range(4):
        t = 2 * math.pi * k / 4 + 0.4
        spear(m, (0.5 * math.cos(t), 0, 0.5 * math.sin(t)), (-0.04 * math.cos(t), 1.75, -0.04 * math.sin(t)), 0.035)
    for k in range(4):
        t = 2 * math.pi * k / 4 + 0.4 + math.pi / 4
        shield(m, (0.85 * math.cos(t), 0, 0.85 * math.sin(t)), t, 0.7, 1.15, lean=0.28, oval=False)
    lathe(m, (0.0, 1.45, 0.0), [(0.14, 0), (0.15, 0.1), (0.0, 0.2)], 6, "gold")


def b_arms_hellene(m):          # round shields and long spears
    for k in range(5):
        t = 2 * math.pi * k / 5
        spear(m, (0.45 * math.cos(t), 0, 0.45 * math.sin(t)), (-0.03 * math.cos(t), 2.6, -0.03 * math.sin(t)), 0.035)
    for k in range(3):
        t = 2 * math.pi * k / 3 + 0.5
        shield(m, (0.8 * math.cos(t), 0, 0.8 * math.sin(t)), t, 0.95, 0.95, lean=0.3)


def b_arms_punic(m):            # amphorae in a rack and a shield
    for k in range(4):
        x = -0.6 + k * 0.4
        lathe(m, (x, 0.18, 0), [(0.04, 0), (0.17, 0.3), (0.15, 0.55), (0.06, 0.72), (0.08, 0.85)], 6, "clay")
    m.box((0, 0.35, 0), (1.8, 0.06, 0.5), "wood")
    for a, b in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
        m.bar((a * 0.85, 0, b * 0.22), (a * 0.85, 0.36, b * 0.22), 0.05, "wood_dk", sides=4)
    shield(m, (1.25, 0, 0.1), 0.3, 0.75, 1.1, lean=0.3)


def b_arms_tribal(m):           # long shields, spears thrust in the ground, a carnyx
    for k in range(4):
        spear(m, (-0.6 + k * 0.4, 0, 0.0), (-0.62 + k * 0.42, 2.1, 0.03), 0.035)
    shield(m, (-0.5, 0, 0.3), math.pi / 2, 0.6, 1.25, lean=0.25)
    shield(m, (0.4, 0, 0.3), math.pi / 2 + 0.2, 0.6, 1.25, lean=0.25)
    m.chain([(1.1, 0, 0), (1.1, 1.9, 0), (1.15, 2.2, 0.0), (1.4, 2.35, 0.0)], 0.05, "gold", sides=4, w1=0.12)


def b_arms_euro(m):             # muskets stacked in a cone, a drum and a cartridge box
    for k in range(4):
        t = 2 * math.pi * k / 4 + 0.3
        musket(m, (0.42 * math.cos(t), 0, 0.42 * math.sin(t)), (-0.03 * math.cos(t), 1.45, -0.03 * math.sin(t)))
    m.box((0.8, 0.14, 0.3), (0.4, 0.28, 0.3), "black")
    lathe(m, (-0.7, 0, 0.5), [(0.26, 0), (0.26, 0.4)], 8, "mask", F)
    lathe(m, (-0.7, 0.4, 0.5), [(0.27, 0), (0.0, 0.01)], 8, "bone")


def b_kegs(m):                  # the powder: kegs under a tarpaulin and a few shot
    cask(m, (-0.5, 0, 0), 0.3, 0.7)
    cask(m, (0.15, 0, 0.1), 0.3, 0.7)
    cask(m, (-0.2, 0, -0.55), 0.3, 0.7)
    cask(m, (-0.2, 0.7, -0.1), 0.26, 0.6)
    quad(m, [(-0.95, 0.1, 0.5), (0.6, 0.1, 0.55), (0.3, 0.95, 0.2), (-0.7, 0.95, 0.15)], "sail", both=True)
    for k in range(6):
        r, c = k // 3, k % 3
        lathe(m, (0.85 + c * 0.2 + r * 0.1, r * 0.16, -0.2), [(0.0, 0), (0.1, 0.1), (0.0, 0.2)], 5, "iron")


def b_gun(m):                   # a field gun on its carriage (dressing: the army's own guns are units)
    for s in (1, -1):
        wheel(m, (0, 0.6, s * 0.62), 0.6, 0.1)
    m.bar((0, 0.6, -0.62), (0, 0.6, 0.62), 0.1, "iron", sides=5)
    m.bar((0.35, 0.7, 0), (-1.9, 0.08, 0), 0.3, "mask", F, sides=4, w1=0.2)     # the trail, painted in the army's colour
    m.bar((-0.55, 0.98, 0), (1.45, 1.08, 0), 0.3, "gold", sides=7, w1=0.2)      # a bronze barrel
    m.bar((1.45, 1.08, 0), (1.52, 1.085, 0), 0.26, "gold", sides=7)
    lathe(m, (-0.62, 0.98, 0), [(0.0, -0.11), (0.11, 0.0), (0.0, 0.11)], 5, "gold")


def b_arms_pirate(m):           # rum casks, a sea chest thrown open, cutlasses and a bottle
    cask(m, (-0.6, 0, 0.1), 0.36, 0.9)
    cask(m, (0.15, 0, -0.5), 0.4, 1.0, lying=True, yaw=0.5)
    chest(m, (0.9, 0, 0.4), (0.95, 0.6, 0.55), lid=0.05)
    quad(m, [(0.5, 0.45, 0.2), (1.3, 0.45, 0.2), (1.3, 0.45, 0.6), (0.5, 0.45, 0.6)][::-1], "gold")
    for k in range(2):
        m.bar((-0.2 + k * 0.2, 0, 0.75), (-0.05 + k * 0.2, 0.85, 0.6), 0.05, "iron", sides=3, w1=0.02)
    lathe(m, (-0.6, 0.9, 0.1), [(0.07, 0), (0.07, 0.16), (0.025, 0.24), (0.025, 0.32)], 5, "dark")


def b_boat(m):                  # a ship's boat drawn up, keel up
    n = 7
    pts = []
    for k in range(n + 1):
        u = k / n
        w = 0.85 * math.sin(math.pi * clamp(u * 0.9 + 0.08, 0, 1)) ** 0.7
        pts.append((-2.4 + 4.8 * u, w))
    for k in range(n):
        (x0, w0), (x1, w1) = pts[k], pts[k + 1]
        for s in (1, -1):
            q = [(x0, 0.0, s * w0), (x1, 0.0, s * w1), (x1, 0.5, s * w1 * 0.55), (x0, 0.5, s * w0 * 0.55)]
            quad(m, q if s > 0 else q[::-1], "wood")
            q = [(x0, 0.5, s * w0 * 0.55), (x1, 0.5, s * w1 * 0.55), (x1, 0.75, 0), (x0, 0.75, 0)]
            quad(m, q if s > 0 else q[::-1], "wood_dk")
    m.bar((-2.45, 0.76, 0), (2.45, 0.76, 0), 0.08, "wood_dk", sides=4)
    m.bar((-1.8, 0.02, 1.1), (1.9, 0.06, 1.2), 0.06, "wood", sides=4)   # the oars beside her
    m.box((2.1, 0.06, 1.2), (0.6, 0.03, 0.18), "wood")


def b_rack_native(m):           # spears and bows on a rack, a shield of hide
    for s in (1, -1):
        m.bar((s * 1.0, 0, 0), (s * 1.0, 1.4, 0), 0.09, "bark", sides=4)
    m.bar((-1.15, 1.3, 0), (1.15, 1.3, 0), 0.07, "bark", sides=4)
    for k in range(5):
        x = -0.75 + k * 0.35
        spear(m, (x, 0, 0.45), (x, 2.0, -0.08), 0.03, tip="bone")
    for k in range(2):   # bows: a bent stave and its string
        x = 0.2 + k * 0.5
        m.chain([(x, 0.05, -0.4), (x, 0.55, -0.62), (x, 1.05, -0.62), (x, 1.5, -0.38)], 0.035, "wood", sides=3)
        m.bar((x, 0.05, -0.4), (x, 1.5, -0.38), 0.012, "rope", sides=3)
    shield(m, (-0.6, 0, -0.35), -math.pi / 2, 0.7, 0.9, lean=0.25, reg="hide", mask=N_)


def b_canoe(m):                 # a dugout drawn up on the ground, paddles across her
    n = 8
    for k in range(n):
        u0, u1 = k / n, (k + 1) / n
        w0, w1 = 0.42 * math.sin(math.pi * u0) ** 0.5, 0.42 * math.sin(math.pi * u1) ** 0.5
        x0, x1 = -3.0 + 6.0 * u0, -3.0 + 6.0 * u1
        y0, y1 = 0.12 * abs(u0 - 0.5) ** 2 * 8, 0.12 * abs(u1 - 0.5) ** 2 * 8
        for s in (1, -1):
            q = [(x0, y0, s * w0 * 0.4), (x1, y1, s * w1 * 0.4), (x1, y1 + 0.42, s * w1), (x0, y0 + 0.42, s * w0)]
            quad(m, q[::-1] if s > 0 else q, "bark")
            q = [(x0, y0 + 0.08, s * w0 * 0.3), (x1, y1 + 0.08, s * w1 * 0.3), (x1, y1 + 0.42, s * w1 * 0.9), (x0, y0 + 0.42, s * w0 * 0.9)]
            quad(m, q if s > 0 else q[::-1], "wood_dk")
        quad(m, [(x0, y0 + 0.08, w0 * 0.3), (x1, y1 + 0.08, w1 * 0.3), (x1, y1 + 0.08, -w1 * 0.3), (x0, y0 + 0.08, -w0 * 0.3)][::-1], "wood_dk")
    for k in range(2):
        m.bar((-0.6 + k * 1.0, 0.5, -0.7), (-0.4 + k * 1.0, 0.5, 0.5), 0.04, "wood", sides=3)
        m.box((-0.38 + k * 1.0, 0.5, 0.68), (0.16, 0.03, 0.4), "wood")
    for s in (1, -1):
        m.bar((1.2, 0, s * 0.5), (1.2, 0.3, s * 0.35), 0.14, "bark", sides=4)


def b_drying_rack(m):           # fish and strips of meat drying over a slow fire
    for a, b in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
        m.bar((a * 0.8, 0, b * 0.5), (a * 0.8, 1.15, b * 0.5), 0.07, "bark", sides=4)
    for k in range(5):
        m.bar((-0.9, 1.15, -0.5 + k * 0.25), (0.9, 1.15, -0.5 + k * 0.25), 0.04, "wood", sides=3)
    for k in range(6):
        x = -0.7 + k * 0.28
        tri(m, [(x, 1.13, -0.3 + (k % 3) * 0.25), (x + 0.1, 1.13, -0.3 + (k % 3) * 0.25), (x + 0.05, 0.7, -0.3 + (k % 3) * 0.25)], "red" if k % 2 else "pale", both=True)
    lathe(m, (0, 0.02, 0), [(0.35, 0.0), (0.15, 0.06), (0.0, 0.08)], 6, "ember", FIRE)
    lathe(m, (0, 0.0, 0), [(0.55, 0.0), (0.35, 0.03)], 8, "ash")


def b_supplies(m):              # sacks, a crate and jars: any army's
    for k, (x, z) in enumerate(((-0.5, 0.0), (0.0, 0.2), (-0.25, -0.4))):
        lathe(m, (x, 0, z), [(0.3, 0), (0.36, 0.25), (0.2, 0.52), (0.08, 0.6)], 6, "sail", a0=k)
    crate(m, (0.65, 0, -0.2), 0.6)
    lathe(m, (0.6, 0.0, 0.55), [(0.1, 0), (0.22, 0.28), (0.1, 0.5), (0.13, 0.56)], 6, "clay")


def b_cart(m):                  # a two-wheeled baggage cart, shafts down
    m.box((0, 0.85, 0), (2.2, 0.12, 1.2), "wood")
    for s in (1, -1):
        quad(m, [(-1.1, 0.9, s * 0.6), (1.1, 0.9, s * 0.6), (1.1, 1.35, s * 0.62), (-1.1, 1.35, s * 0.62)], "wood_dk", both=True)
        wheel(m, (-0.1, 0.62, s * 0.76), 0.62, 0.09)
        m.bar((1.1, 0.85, s * 0.45), (2.7, 0.05, s * 0.45), 0.07, "wood", sides=4)
    lathe(m, (-0.3, 0.9, 0.0), [(0.4, 0), (0.45, 0.3), (0.25, 0.6)], 6, "sail")
    cask(m, (0.5, 0.91, 0.1), 0.28, 0.65)


PIECES = {
    "work_rome": b_work_rome, "work_wattle": b_work_wattle, "work_euro": b_work_euro, "work_pirate": b_work_pirate,
    "work_native": b_work_native, "work_burnt": b_work_burnt,
    "gate_rome": b_gate_rome, "gate_wattle": b_gate_wattle, "gate_euro": b_gate_euro, "gate_pirate": b_gate_pirate, "gate_native": b_gate_native,
    "tent_papilio": b_tent_papilio, "tent_praetorium": b_tent_praetorium, "tent_hellene": b_tent_hellene, "tent_hellene_big": b_tent_hellene_big,
    "tent_punic": b_tent_punic, "tent_punic_big": b_tent_punic_big, "tent_tribal": b_tent_tribal, "tent_tribal_big": b_tent_tribal_big,
    "tent_wedge": b_tent_wedge, "tent_bell": b_tent_bell, "tent_marquee": b_tent_marquee, "tent_sail": b_tent_sail, "tent_captain": b_tent_captain,
    "shelter_thatch": b_shelter_thatch, "hut_chief": b_hut_chief,
    "firepit": b_firepit, "fire_tripod": b_fire_tripod, "fire_spit": b_fire_spit, "brazier": b_brazier, "torch": b_torch,
    "lantern_post": b_lantern_post, "woodpile": b_woodpile,
    "std_rome": b_std_rome, "std_hellene": b_std_hellene, "std_punic": b_std_punic, "std_tribal": b_std_tribal, "std_euro": b_std_euro,
    "std_pirate": b_std_pirate, "std_native": b_std_native,
    "arms_rome": b_arms_rome, "arms_hellene": b_arms_hellene, "arms_punic": b_arms_punic, "arms_tribal": b_arms_tribal, "arms_euro": b_arms_euro,
    "kegs": b_kegs, "gun": b_gun, "arms_pirate": b_arms_pirate, "boat": b_boat, "rack_native": b_rack_native, "canoe": b_canoe,
    "drying_rack": b_drying_rack, "supplies": b_supplies, "cart": b_cart,
}
# theme -> role -> pieces (the view's table: game/camp3d.gd reads it from the mesh's metadata)
THEMES = {
    "rome": {"work": "work_rome", "gate": "gate_rome", "tent": ["tent_papilio"], "big": "tent_praetorium", "std": "std_rome",
             "fire": ["fire_tripod", "firepit"], "light": "torch", "gear": ["arms_rome", "supplies", "woodpile", "cart"]},
    "hellene": {"work": "work_wattle", "gate": "gate_wattle", "tent": ["tent_hellene"], "big": "tent_hellene_big", "std": "std_hellene",
                "fire": ["firepit", "fire_tripod"], "light": "torch", "gear": ["arms_hellene", "supplies", "woodpile", "cart"]},
    "punic": {"work": "work_wattle", "gate": "gate_wattle", "tent": ["tent_punic"], "big": "tent_punic_big", "std": "std_punic",
              "fire": ["firepit", "fire_tripod"], "light": "torch", "gear": ["arms_punic", "supplies", "woodpile", "cart"]},
    "tribal": {"work": "work_wattle", "gate": "gate_wattle", "tent": ["tent_tribal"], "big": "tent_tribal_big", "std": "std_tribal",
               "fire": ["fire_spit", "firepit"], "light": "torch", "gear": ["arms_tribal", "woodpile", "supplies", "cart"]},
    "euro": {"work": "work_euro", "gate": "gate_euro", "tent": ["tent_wedge", "tent_bell"], "big": "tent_marquee", "std": "std_euro",
             "fire": ["fire_tripod", "brazier"], "light": "lantern_post", "gear": ["arms_euro", "kegs", "gun", "supplies", "cart"]},
    "pirate": {"work": "work_pirate", "gate": "gate_pirate", "tent": ["tent_sail"], "big": "tent_captain", "std": "std_pirate",
               "fire": ["fire_spit", "firepit"], "light": "lantern_post", "gear": ["arms_pirate", "boat", "kegs", "supplies"]},
    "native": {"work": "work_native", "gate": "gate_native", "tent": ["shelter_thatch"], "big": "hut_chief", "std": "std_native",
               "fire": ["firepit", "drying_rack"], "light": "torch", "gear": ["rack_native", "canoe", "drying_rack", "supplies"]},
}
FACTIONS = {"rome": "rome", "carthage": "punic", "macedon": "hellene", "epirus": "hellene", "greeks": "hellene", "syracuse": "hellene",
            "iberians": "tribal", "gauls": "tribal", "new_spain": "euro", "tierra_firme": "euro", "england": "euro", "france": "euro",
            "dutch": "euro", "brethren": "pirate", "itza": "native", "miskito": "native"}


# ---------------------------------------------------------------------------------------------------------------------------------
def paint_atlas(path):
    """The swatches, painted as a miniature is: a base coat, a dark wash in the seams, a dry-brushed highlight on the edges."""
    rng = np.random.default_rng(13)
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
            t[a:a + 1] *= seam
            if b - a > 3:
                t[a + 1:a + 2] *= 1.0 + hi
            if joint > 0:
                x = int(rng.uniform(0.1, 0.9) * S)
                t[a:b, x:x + 1] *= 0.7
        return np.clip(t.swapaxes(0, 1) if vert else t, 0, 1)

    def flat(col, noise=0.02):
        return np.clip(np.full((S, S, 3), col, np.float32) + rng.normal(0, noise, (S, S, 1)), 0, 1)

    def mottle(col, amp=0.08, scale=6):
        g = rng.normal(0, 1, (scale, scale))
        g = np.kron(g, np.ones((S // scale + 1, S // scale + 1)))[:S, :S]
        for _ in range(3):
            g = (g + np.roll(g, 1, 0) + np.roll(g, -1, 0) + np.roll(g, 1, 1) + np.roll(g, -1, 1)) / 5.0
        return np.clip(np.array(col, np.float32)[None, None, :] * (1.0 + amp * g[..., None]) + rng.normal(0, 0.012, (S, S, 1)), 0, 1)

    def cloth(col, panels=3, seam=0.72, fold=0.07, hem=True):
        """Cloth: panels sewn side by side (seams run up the swatch), soft folds, a darker hem at the foot, a light at the top."""
        t = mottle(col, 0.035, 5)
        t *= (1.0 + fold * np.sin(xx * math.pi * 2 * panels + 0.6) * (0.4 + 0.6 * (1 - yy)))[..., None]
        for k in range(panels + 1):
            x = min(int(k * S / panels), S - 2)
            t[:, x:x + 1] *= seam
            t[:, x + 1:x + 2] *= 1.08
        if hem:
            t[-5:] *= 0.86
            t[:3] *= 1.07
        return np.clip(t, 0, 1)

    def put(reg, arr):
        c, r = REG[reg] % COLS, REG[reg] // COLS
        img[r * S:(r + 1) * S, c * S:(c + 1) * S, :3] = arr[::-1]   # (v runs up the swatch)

    put("leather", cloth((0.52, 0.34, 0.20), panels=4, seam=0.6, fold=0.05))     # goat hide panels
    put("canvas", cloth((0.90, 0.87, 0.78), panels=3, seam=0.8))
    sl = cloth((0.74, 0.68, 0.55), panels=4, seam=0.7, fold=0.1)
    sl[20:34, 36:52] *= 0.86                                                   # a patch
    sl[20:21, 36:52] *= 0.7
    put("sail", sl)
    put("mask", cloth((0.62, 0.62, 0.62), panels=3, seam=0.8, fold=0.06))
    st = cloth((0.60, 0.60, 0.60), panels=4, seam=0.9, fold=0.05, hem=False)
    wh = ((xx * 4.0) % 1.0) < 0.5
    st[wh] = np.clip(st[wh] * 1.5, 0, 0.94)
    put("stripe", st)
    put("thatch", planks((0.72, 0.62, 0.32), vert=True, n=16, jitter=0.2, seam=0.6) * (0.82 + 0.25 * ((yy * 4.0) % 1.0))[..., None])
    put("wood", planks((0.66, 0.47, 0.26), n=6, joint=1))
    put("wood_dk", planks((0.33, 0.22, 0.13), n=5))
    put("bark", planks((0.36, 0.27, 0.18), vert=True, n=10, jitter=0.18, seam=0.6, hi=0.2))
    put("earth", mottle((0.44, 0.33, 0.22), 0.16, 8))
    tf = mottle((0.36, 0.42, 0.20), 0.2, 8)
    for k in range(0, S, S // 4):                                              # cut turves, laid like bricks
        tf[k:k + 2] = tf[k:k + 2] * 0.55 + np.array((0.2, 0.14, 0.09)) * 0.45
    put("turf", tf)
    put("stone", mottle((0.56, 0.54, 0.50), 0.14, 5))
    put("iron", np.clip(flat((0.14, 0.14, 0.15), 0.015) * (0.8 + 0.5 * (1 - yy))[..., None], 0, 1))
    g = flat((0.93, 0.70, 0.20), 0.015)
    put("gold", np.clip(g * (0.86 + 0.14 * np.sin(xx * 38.0) * np.sin(yy * 9.0 + 1.0))[..., None], 0, 1))
    put("rope", np.clip(flat((0.66, 0.56, 0.38), 0.03) * (0.85 + 0.2 * np.sin((xx + yy) * 40.0))[..., None], 0, 1))
    fl = np.zeros((S, S, 3), np.float32)                                       # fire: white-yellow at the root to red at the tip
    t = yy   # 0 at the top row of the array = the swatch's top after the flip in put (so t = 1 - v)
    v = 1.0 - t
    fl[..., 0] = 1.0
    fl[..., 1] = np.clip(0.95 - 0.75 * v, 0, 1)
    fl[..., 2] = np.clip(0.55 - 1.3 * v, 0, 1)
    put("flame", fl)
    em = mottle((0.95, 0.42, 0.10), 0.35, 8)
    em[mottle((0.5, 0.5, 0.5), 0.9, 8)[..., 0] < 0.36] = (0.16, 0.08, 0.06)
    put("ember", em)
    put("ash", mottle((0.34, 0.32, 0.30), 0.18, 8))
    put("dark", flat((0.05, 0.04, 0.04), 0.008))
    put("hide", mottle((0.40, 0.28, 0.18), 0.3, 6) * (0.9 + 0.2 * rng.uniform(0, 1, (S, S, 1))))
    put("red", cloth((0.66, 0.13, 0.10), panels=2, seam=0.85))
    put("white", planks((0.90, 0.88, 0.80), n=6, jitter=0.03, seam=0.8))
    put("black", cloth((0.07, 0.07, 0.08), panels=2, seam=0.8, fold=0.2))
    put("bone", flat((0.93, 0.90, 0.80), 0.015))
    wk = np.full((S, S, 3), (0.60, 0.46, 0.26), np.float32)                    # wattle: withies woven over and under
    wk *= (0.72 + 0.28 * np.abs(np.sin(xx * math.pi * 6 + np.floor(yy * 12) * math.pi)))[..., None]
    wk[(np.floor(yy * 12 * 4) % 4) == 0] *= 0.62
    put("wicker", np.clip(wk + rng.normal(0, 0.02, (S, S, 1)), 0, 1))
    ck = planks((0.52, 0.36, 0.20), vert=True, n=9, jitter=0.08, seam=0.6)     # a cask: staves and iron hoops
    for h in (0.10, 0.30, 0.70, 0.90):
        ck[int(h * S) - 2:int(h * S) + 2] = (0.13, 0.12, 0.12)
    put("cask", ck)
    put("clay", np.clip(mottle((0.70, 0.40, 0.24), 0.08, 5) * (0.85 + 0.25 * (1 - yy))[..., None], 0, 1))
    nt = np.full((S, S, 3), (0.80, 0.72, 0.52), np.float32)
    nt[(((xx + yy) * 9 % 1.0) < 0.3) | (((xx - yy) * 9 % 1.0) < 0.3)] = (0.52, 0.42, 0.26)
    put("net", nt)
    ft = np.zeros((S, S, 3), np.float32)                                       # quetzal green shading to blue at the tip
    ft[..., 0] = 0.10
    ft[..., 1] = 0.62 - 0.2 * (1 - yy)
    ft[..., 2] = 0.30 + 0.35 * (1 - yy)
    ft *= (0.8 + 0.2 * np.abs(np.sin((xx - 0.5) * 30.0)))[..., None]
    put("feather", ft)
    sh = np.full((S, S, 3), 0.62, np.float32)                                  # a shield's face in greys: a rim, a spine, wings
    d = np.sqrt((xx - 0.5) ** 2 + (yy - 0.5) ** 2)
    sh[(np.abs(xx - 0.5) > 0.44) | (np.abs(yy - 0.5) > 0.44)] = 0.9
    sh[np.abs(xx - 0.5) < 0.03] = 0.86
    sh[(np.abs(np.abs(xx - 0.5) - (0.5 - yy) * 0.5 - 0.1) < 0.025) & (yy > 0.2) & (yy < 0.8)] = 0.88
    sh[d < 0.1] = 0.92
    put("shield", sh)
    put("char", planks((0.07, 0.06, 0.06), vert=True, n=8, jitter=0.3, seam=0.6, hi=0.6))
    put("pale", planks((0.84, 0.72, 0.50), n=5, jitter=0.05))
    im = bpy.data.images.new("camp3d", S * COLS, S * RWS, alpha=True)
    im.colorspace_settings.name = "Non-Color"
    im.pixels[:] = img[::-1].ravel()
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()


def export(key, out):
    m = M()
    PIECES[key](m)
    nrm, ao = m.finish()
    V, Nn, UV, C, A = [], [], [], [], []
    lo, hi = Vector((1e9, 1e9, 1e9)), Vector((-1e9, -1e9, -1e9))
    for i, p in enumerate(m.p):
        V += [round(p.x, 3), round(p.y, 3), round(p.z, 3)]
        Nn += [round(nrm[i].x, 3), round(nrm[i].y, 3), round(nrm[i].z, 3)]
        UV += [round(m.uv[i][0], 4), round(m.uv[i][1], 4)]
        C.append(m.mk[i])
        fire = m.mk[i] < 0.3
        ground = 0.72 + 0.28 * clamp(p.y / 0.5, 0, 1)   # the foot of a thing sits in its own shade
        A.append(1.0 if fire else round((0.45 + 0.55 * ao[i]) * ground, 3))
        for a in range(3):
            lo[a], hi[a] = min(lo[a], p[a]), max(hi[a], p[a])
    I = []
    for a, b, c in m.f:
        I += [a, c, b]   # (Godot winds front faces clockwise)
    info = {"name": key, "box": [round(q, 3) for q in (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)], "tris": len(I) // 3, "verts": len(V) // 3,
            "v": V, "n": Nn, "uv": UV, "c": C, "ao": A, "i": I}
    with open(os.path.join(out, key + ".json"), "w") as f:
        json.dump(info, f, separators=(",", ":"))
    return info


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = os.path.join(HERE, "_frames_camp")
    only = list(PIECES)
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
    paint_atlas(os.path.join(out, "camp3d_albedo.png"))
    with open(os.path.join(out, "_themes.txt"), "w") as f:
        json.dump({"themes": THEMES, "factions": FACTIONS, "len_work": LEN_WORK}, f)
    tot = 0
    for k in only:
        info = export(k, out)
        tot += info["tris"]
        print("CAMP3D %s tris=%d verts=%d box=%s" % (k, info["tris"], info["verts"], info["box"]))
    print("CAMP3D total tris=%d" % tot)


main()
