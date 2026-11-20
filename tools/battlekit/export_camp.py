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

    def bar(self, p0, p1, w, reg="wood_dk", mask=MASK_NONE, sides=5, w1=None, caps=True):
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
        if not caps:
            return
        ca = self.v(a, reg, 0.5, 0.5, mask)
        cb = self.v(b, reg, 0.5, 0.5, mask)
        for k in range(sides):
            self.tri(ca, ia[k], ia[k + 1])
            self.tri(cb, ib[k + 1], ib[k])

    def spike(self, p0, p1, w, reg="pale", mask=MASK_NONE, sides=4):
        """A cone from a ring of width w at p0 to a point at p1, no base: `sides` triangles."""
        a, b = Vector(p0), Vector(p1)
        d = b - a
        if d.length < 1e-6:
            return
        d.normalize()
        up = Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
        s = d.cross(up).normalized()
        t = d.cross(s).normalized()
        ring = [self.v(a + (s * math.cos(2 * math.pi * k / sides) + t * math.sin(2 * math.pi * k / sides)) * w / 2, reg, k / sides, 0.0, mask)
                for k in range(sides)]
        ring.append(self.v(a + s * w / 2, reg, 1.0, 0.0, mask))
        apex = self.v(b, reg, 0.5, 1.0, mask)
        for k in range(sides):
            self.tri(ring[k + 1], ring[k], apex)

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
    for k in range(0, n, 2):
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


def firepit(m, at=(0, 0, 0), r=0.55, fh=0.9, stones=7):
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


def post(m, a, b, w=0.12, reg="wood", point=0.3, sides=3, tip="pale"):
    """A sharpened post for the breastwork: `sides` flat sides up to b, a pointed top, no base (it stands in the bank). 3 sides = 3 x 3 triangles."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    m.bar(a, b, w, reg, sides=sides, caps=False)
    m.spike(b, b + d * point, w, tip, sides=sides)


def bank2(m, L, prof, regs, ends=True):
    """An earth bank along x in one quad a profile segment (`regs` the swatch of each), no seam cuts; the ends only where `ends`."""
    ns = len(prof) - 1
    for j in range(ns):
        (z0, y0), (z1, y1) = prof[j], prof[j + 1]
        quad(m, [(-L / 2, y0, z0), (-L / 2, y1, z1), (L / 2, y1, z1), (L / 2, y0, z0)], regs[j % len(regs)],
             uvs=[(0, j / ns), (0, (j + 1) / ns), (1, (j + 1) / ns), (1, j / ns)])
    if ends:
        for e in (1, -1):
            x = e * L / 2
            c = (x, 0.0, (prof[0][0] + prof[-1][0]) / 2)
            for j in range(ns):
                p = [c, (x, prof[j][1], prof[j][0]), (x, prof[j + 1][1], prof[j + 1][0])]
                tri(m, p if e < 0 else p[::-1], regs[j % len(regs)])


def teeth(m, L, y0, y1, n, z, reg, both=True, jit=None, mask=N_):
    """A palisade card: a strip from y0 to y1 along x with a pointed top for each of n posts (the Low pieces' stakes), 2 + n triangles a side."""
    sx = L / n
    quad(m, [(-L / 2, y0, z), (L / 2, y0, z), (L / 2, y1, z), (-L / 2, y1, z)], reg, both=both, uvs=[(0, 0), (1, 0), (1, 0.7), (0, 0.7)])
    for k in range(n):
        x = -L / 2 + sx * (k + 0.5)
        hh = (jit[k] if jit else 0.0)
        tri(m, [(x - sx / 2, y1, z), (x + sx / 2, y1, z), (x, y1 + 0.34 + hh, z)], reg, both=both, uvs=[(0, 0.7), (1, 0.7), (0.5, 1)])


def ember_disc(m, at, r, n=8):
    """A glowing patch of embers: a flat fan in the flame swatch's orange (the ember swatch's dark patches read as hexagons), n triangles."""
    x, y, z = at
    ctr = m.v((x, y + 0.03, z), "flame", 0.5, 0.3, FIRE)
    ring = [m.v((x + r * math.cos(2 * math.pi * k / n), y, z + r * math.sin(2 * math.pi * k / n)), "flame", 0.5, 0.15, FIRE) for k in range(n)]
    for k in range(n):
        m.tri(ctr, ring[(k + 1) % n], ring[k])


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
def cask_lo(m, at, r, h, sides=5, lying=False, yaw=0.0, top=True, belly=True):
    """A cask for the breastwork: two tapered halves (a belly), `sides` sided, flat shaded, one lid; no bottom."""
    x, y, z = at
    if not belly:   # one tapered bar
        a, b = (x, y, z), (x, y + h, z)
        if lying:
            c, s_ = math.cos(yaw), math.sin(yaw)
            a, b = (x - c * h / 2, y + r, z - s_ * h / 2), (x + c * h / 2, y + r, z + s_ * h / 2)
        m.bar(a, b, r * 2.0, "cask", sides=sides, w1=r * 1.7, caps=False)
        if top and not lying:
            lathe(m, (x, y, z), [(r * 0.85, h), (0.0, h - 0.02)], sides, "wood")
        return
    if not lying:
        mid = (x, y + h * 0.5, z)
        m.bar((x, y, z), mid, r * 1.64, "cask", sides=sides, w1=r * 2.0, caps=False)
        m.bar(mid, (x, y + h, z), r * 2.0, "cask", sides=sides, w1=r * 1.64, caps=False)
        if top:
            lathe(m, (x, y, z), [(r * 0.82, h), (0.0, h - 0.02)], sides, "wood")
        return
    c, s_ = math.cos(yaw), math.sin(yaw)
    a, b = V3(x - c * h / 2, y + r, z - s_ * h / 2), V3(x + c * h / 2, y + r, z + s_ * h / 2)
    mid = (a + b) / 2
    m.bar(a, mid, r * 1.64, "cask", sides=sides, w1=r * 2.0, caps=False)
    m.bar(mid, b, r * 2.0, "cask", sides=sides, w1=r * 1.64, caps=False)


def b_work_rome(m):     # (2026-11-20: 918 -> 209 triangles: three-sided posts without bases, the turf courses banded into the bank's profile)
    L = LEN_WORK
    bank2(m, L, [(-1.1, 0), (-0.55, 0.58), (-0.3, 1.0), (0.3, 1.0), (0.52, 0.72), (0.62, 0.58), (0.9, 0.34), (1.0, 0.2), (1.3, 0)],
          ["turf", "turf", "earth", "turf", "pale", "turf", "pale", "turf"])
    rng = np.random.default_rng(21)
    n = 11
    for k in range(n):
        x = -L / 2 + L * (k + 0.5) / n + rng.uniform(-0.05, 0.05)
        post(m, (x, 0.75, 0.05), (x + rng.uniform(-0.05, 0.05), 2.05 + rng.uniform(-0.1, 0.12), 0.32 + rng.uniform(-0.04, 0.06)), 0.17, "pale", 0.34)
    m.bar((-L / 2, 1.5, 0.22), (L / 2, 1.5, 0.22), 0.1, "wood", sides=3, caps=False)
    for k in range(4):   # the pila muralia lashed in crosses on the outer slope
        x = -L / 2 + L * (k + 0.5) / 4
        post(m, (x - 0.35, 0.4, 0.75), (x + 0.3, 1.15, 1.25), 0.12, "wood", 0.22)
        post(m, (x + 0.35, 0.4, 0.75), (x - 0.3, 1.15, 1.25), 0.12, "wood", 0.22)


def b_work_rome_lo(m):  # Low: the bank and one card of pointed stakes
    L = LEN_WORK
    bank2(m, L, [(-1.1, 0), (-0.3, 1.0), (0.3, 1.0), (0.95, 0.3), (1.3, 0)], ["turf", "earth", "turf", "pale"], ends=False)
    teeth(m, L, 0.95, 2.0, 11, 0.2, "pale")


def b_work_wattle(m):
    L = LEN_WORK
    bank2(m, L, [(-1.0, 0), (-0.55, 0.6), (0.25, 0.7), (0.7, 0.35), (1.2, 0)], ["earth"])
    rng = np.random.default_rng(22)
    n = 8
    for k in range(n):
        x = -L / 2 + L * (k + 0.5) / n
        post(m, (x, 0.5, 0.1), (x + rng.uniform(-0.04, 0.04), 1.75 + rng.uniform(-0.08, 0.1), 0.1), 0.13, "bark", 0.26, sides=4, tip="pale")
    for y0, y1, z in ((0.68, 1.1, 0.19), (1.1, 1.55, 0.16)):   # the weave in two bands, one proud of the other
        quad(m, [(-L / 2, y0, z), (L / 2, y0, z), (L / 2, y1, z), (-L / 2, y1, z)], "wicker", both=True, uvs=[(0, 0), (1, 0), (1, 1), (0, 1)])
    m.bar((-L / 2, 1.12, 0.2), (L / 2, 1.12, 0.2), 0.05, "rope", sides=3, caps=False)


def b_work_wattle_lo(m):
    L = LEN_WORK
    bank2(m, L, [(-1.0, 0), (-0.55, 0.6), (0.7, 0.7), (1.2, 0)], ["earth"], ends=False)
    teeth(m, L, 0.7, 1.5, 8, 0.12, "wicker")


def b_work_euro(m):
    L = LEN_WORK
    bank2(m, L, [(-0.9, 0), (-0.5, 0.5), (0.5, 0.55), (1.0, 0.25), (1.5, 0)], ["earth"])
    n = 5
    rng = np.random.default_rng(23)
    for k in range(n):   # gabions: wicker baskets filled with earth
        x = -L / 2 + L * (k + 0.5) / n
        h = 0.95 + rng.uniform(-0.05, 0.08)
        lathe(m, (x, 0.5, 0.05), [(0.46, 0), (0.47, h)], 6, "wicker", rep=2)
        lathe(m, (x, 0.5 + h, 0.05), [(0.47, 0), (0.0, 0.14)], 6, "earth")
    for k in range(2):   # fascines on the outer slope
        m.bar((-L / 2 + 0.05, 0.42 - k * 0.2, 0.75 + k * 0.32), (L / 2 - 0.05, 0.42 - k * 0.2, 0.75 + k * 0.32), 0.3, "thatch", sides=4, caps=False)
    for k in range(4):   # chevaux de frise before it
        x = -L / 2 + L * (k + 0.5) / 4
        post(m, (x, 0.0, 1.55), (x + 0.1, 0.75, 2.2), 0.08, "wood_dk", 0.2)
        post(m, (x + 0.3, 0.0, 2.15), (x + 0.2, 0.75, 1.5), 0.08, "wood_dk", 0.2)
    m.bar((-L / 2, 0.36, 1.85), (L / 2, 0.36, 1.85), 0.13, "wood_dk", sides=3, caps=False)


def b_work_euro_lo(m):
    L = LEN_WORK
    bank2(m, L, [(-0.9, 0), (-0.45, 0.52), (0.5, 0.55), (1.5, 0)], ["earth"], ends=False)
    for k in range(5):
        x = -L / 2 + L * (k + 0.5) / 5
        lathe(m, (x, 0.5, 0.05), [(0.46, 0), (0.47, 0.98)], 4, "wicker", a0=math.pi / 4)
        lathe(m, (x, 1.48, 0.05), [(0.47, 0), (0.0, 0.14)], 4, "earth", a0=math.pi / 4)
    m.bar((-L / 2 + 0.05, 0.4, 0.9), (L / 2 - 0.05, 0.4, 0.9), 0.3, "thatch", sides=3, caps=False)


def b_work_pirate(m):
    L = LEN_WORK
    cask_lo(m, (-2.05, 0, 0.1), 0.38, 0.95)
    cask_lo(m, (-1.3, 0, 0.0), 0.38, 0.95)
    cask_lo(m, (-1.68, 0.95, 0.05), 0.34, 0.85)
    m.box((-0.35, 0.25, 0.1), (1.1, 0.5, 0.6), "wood_dk")
    m.box((-0.35, 0.78, 0.1), (0.9, 0.55, 0.65), "wood")
    m.box((0.75, 0.42, 0.05), (0.85, 0.85, 0.8), "wood")
    cask_lo(m, (1.75, 0, 0.1), 0.42, 1.05, lying=True, yaw=0.15)
    cask_lo(m, (1.75, 0.8, 0.05), 0.34, 0.9, lying=True, yaw=-0.1)
    m.bar((-2.5, 1.35, 0.42), (2.5, 1.15, 0.5), 0.17, "wood_dk", sides=4, caps=False)     # a spar lashed across
    quad(m, [(-2.4, 0.05, 0.56), (0.3, 0.05, 0.6), (0.3, 1.2, 0.47), (-2.4, 1.3, 0.45)], "sail", both=True)   # a sail hung on it
    for k in range(3):
        x = 0.8 + k * 0.6
        post(m, (x, 0, 0.75), (x + 0.1, 1.25, 1.15), 0.1, "wood", 0.22)
    lathe(m, (2.25, 0, 0.25), [(0.3, 0), (0.2, 0.5)], 5, "sail")   # a sack


def b_work_pirate_lo(m):
    cask_lo(m, (-2.0, 0, 0.1), 0.38, 0.95, sides=4, belly=False)
    cask_lo(m, (-1.3, 0, 0.0), 0.38, 0.95, sides=4, belly=False)
    m.box((-0.35, 0.5, 0.1), (1.1, 1.0, 0.6), "wood_dk")
    m.box((0.75, 0.42, 0.05), (0.85, 0.85, 0.8), "wood")
    cask_lo(m, (1.75, 0, 0.1), 0.42, 1.05, sides=4, lying=True, yaw=0.15, belly=False)
    m.bar((-2.5, 1.35, 0.42), (2.5, 1.15, 0.5), 0.17, "wood_dk", sides=3, caps=False)
    quad(m, [(-2.4, 0.05, 0.56), (0.3, 0.05, 0.6), (0.3, 1.2, 0.47), (-2.4, 1.3, 0.45)], "sail", both=True)


def b_work_native(m):
    L = LEN_WORK
    rng = np.random.default_rng(25)
    n = 15
    for k in range(n):
        x = -L / 2 + L * (k + 0.5) / n
        h = 2.25 + rng.uniform(-0.25, 0.3)
        post(m, (x, 0, rng.uniform(-0.04, 0.04)), (x + rng.uniform(-0.04, 0.04), h, rng.uniform(-0.03, 0.05)), 0.34, "bark", 0.34, sides=4)
    for y in (0.7, 1.6):
        m.bar((-L / 2, y, 0.19), (L / 2, y, 0.19), 0.1, "rope", sides=3, caps=False)
        m.bar((-L / 2, y, -0.19), (L / 2, y, -0.19), 0.09, "wood_dk", sides=3, caps=False)
    m.bar((-L / 2 + 0.1, 0.18, -0.55), (L / 2 - 0.1, 0.18, -0.55), 0.34, "bark", sides=4, caps=False)   # a firing step of logs behind


def b_work_native_lo(m):
    L = LEN_WORK
    rng = np.random.default_rng(25)
    teeth(m, L, 0.0, 2.1, 15, 0.0, "bark", jit=[rng.uniform(-0.2, 0.25) for _ in range(15)])
    quad(m, [(-L / 2, 0.65, 0.01), (L / 2, 0.65, 0.01), (L / 2, 0.78, 0.01), (-L / 2, 0.78, 0.01)], "rope", both=True)


def b_work_burnt(m):
    L = LEN_WORK
    bank2(m, L, [(-1.0, 0), (-0.5, 0.3), (0.4, 0.32), (1.1, 0)], ["ash"])
    rng = np.random.default_rng(26)
    for k in range(9):
        x = -L / 2 + L * (k + 0.5) / 9 + rng.uniform(-0.1, 0.1)
        h = rng.uniform(0.35, 1.1)
        m.bar((x, 0.2, 0.1), (x + rng.uniform(-0.2, 0.2), 0.2 + h, 0.1 + rng.uniform(-0.2, 0.2)), 0.16, "char", sides=3, w1=0.05, caps=False)
    m.bar((-1.6, 0.36, 0.5), (0.4, 0.3, 0.9), 0.16, "char", sides=3, caps=False)
    ember_disc(m, (0.9, 0.3, 0.0), 0.3, 6)


def b_work_burnt_lo(m):
    L = LEN_WORK
    bank2(m, L, [(-1.0, 0), (-0.5, 0.3), (0.4, 0.32), (1.1, 0)], ["ash"], ends=False)
    rng = np.random.default_rng(26)
    teeth(m, L, 0.2, 0.5, 7, 0.1, "char", jit=[rng.uniform(-0.15, 0.5) for _ in range(7)])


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
            m.bar((-0.8, 0.13 + r * 0.24, -0.45 + (k + r * 0.5) * 0.3), (0.8, 0.13 + r * 0.24, -0.45 + (k + r * 0.5) * 0.3), 0.26, "bark", sides=4)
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


# ---------------------------------------------------------------------------------------------------------------------------------
# siege equipment (2026-11-15; docs/design/art_pipeline.md "Siege equipment as models"): the pieces a unit carries, pushes or plants.
# The same frame as the camp's pieces: x to the piece's front (toward the enemy or the wall), y up, z to the right, metres, the
# ground y 0, the middle at the origin. Pieces whose size is the sim's (a mantlet's line, a ladder's reach, the tower's height) are
# modules the view repeats, stacks or stretches a little (game/siege3d.gd; each builder says how).
def slab(m, a, b, wdir, w, t, reg="wood", mask=N_):
    """A plank from a to b: `w` wide along wdir, `t` thick, the swatch's grain along its length."""
    a, b, wd = Vector(a), Vector(b), Vector(wdir).normalized()
    ax = (b - a).normalized()
    td = ax.cross(wd).normalized()
    hw, ht = wd * (w / 2), td * (t / 2)
    ca = [a - hw - ht, a + hw - ht, a + hw + ht, a - hw + ht]
    cb = [q + (b - a) for q in ca]
    ctr = (a + b) / 2
    g = [(0, 0), (0, 1), (1, 1), (1, 0)]
    for k in range(4):
        j = (k + 1) % 4
        m.face([ca[k], ca[j], cb[j], cb[k]], reg, mask, uvs=g, out=ctr)
    m.face(ca, reg, mask, out=ctr)
    m.face(cb, reg, mask, out=ctr)


def drum(m, ctr, r, w, reg="wood_dk", sides=12):
    """A solid plank wheel standing in the x-y plane (the axle along z), an iron hub."""
    x, y, z = ctr
    m.bar((x, y, z - w / 2), (x, y, z + w / 2), 2 * r, reg, sides=sides)
    m.bar((x, y, z - w * 0.8), (x, y, z + w * 0.8), r * 0.5, "iron", sides=6)


def put(m, sub, at=(0, 0, 0), yaw=0.0, pitch=0.0, roll=0.0):
    """Another mesh's corners into m: rolled about x, pitched about z (the front lifts), yawed about y, then moved."""
    from mathutils import Matrix
    mat = Matrix.Translation(Vector(at)) @ Matrix.Rotation(yaw, 4, "Y") @ Matrix.Rotation(pitch, 4, "Z") @ Matrix.Rotation(roll, 4, "X")
    o = len(m.p)
    for q in sub.p:
        m.p.append(mat @ q)
    m.uv += sub.uv
    m.mk += sub.mk
    for a, b, c in sub.f:
        m.f.append((a + o, b + o, c + o))


def panel(m, p0, p1, y0, y1, reg="wood", out=(0, 0, 0), rep=1, back=None, mask=N_, rows=1):
    """An upright wall from the ground point p0 to p1 (x, z), y0 to y1, the swatch `rep` times along it, facing away from `out`;
    `back` the swatch of its other face (None: one face only)."""
    if rows > 1:
        for r in range(rows):
            panel(m, p0, p1, lerp(y0, y1, r / rows), lerp(y0, y1, (r + 1) / rows), reg, out, rep, back, mask)
        return
    for k in range(rep):
        a = (lerp(p0[0], p1[0], k / rep), lerp(p0[1], p1[1], k / rep))
        b = (lerp(p0[0], p1[0], (k + 1) / rep), lerp(p0[1], p1[1], (k + 1) / rep))
        pts = [(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], y1, b[1]), (a[0], y1, a[1])]
        m.face(pts, reg, mask, uvs=_win(np.random.default_rng(_seed(pts))) if reg == "hide" else None, out=out)
        if back is not None:
            cen = Vector(((a[0] + b[0]) / 2, (y0 + y1) / 2, (a[1] + b[1]) / 2))
            n = (Vector(pts[1]) - Vector(pts[0])).cross(Vector(pts[2]) - Vector(pts[0])).normalized()
            if n.dot(cen - Vector(out)) < 0:
                n = -n
            m.face([Vector(q) - n * 0.03 for q in pts], back, out=cen + n)


def _win(rng, size=0.42):
    """A random window of a swatch (four uvs, turned or flipped at random): a mottled swatch laid many times shows no repeat."""
    u0, v0 = rng.uniform(0, 1 - size), rng.uniform(0, 1 - size)
    uv = [(u0, v0), (u0 + size, v0), (u0 + size, v0 + size), (u0, v0 + size)]
    k = int(rng.integers(0, 4))
    uv = uv[k:] + uv[:k]
    return uv[::-1] if rng.uniform() < 0.5 else uv


def _seed(pts):
    return int(abs(sum(q[0] * 7.13 + q[1] * 13.7 + q[2] * 17.9 for q in pts)) * 1000) % (2 ** 31)


def tiled(m, pts, reg, nu=2, nv=2, both=False, mask=N_):
    """A quad (wound as given) cut nu x nv, each tile a random window of the swatch: a big hide keeps small blotches and no repeat."""
    p = [Vector(q) for q in pts]
    rng = np.random.default_rng(_seed(p))

    def at(u, v):
        return p[0].lerp(p[1], u).lerp(p[3].lerp(p[2], u), v)
    for i in range(nu):
        for j in range(nv):
            q = [at(i / nu, j / nv), at((i + 1) / nu, j / nv), at((i + 1) / nu, (j + 1) / nv), at(i / nu, (j + 1) / nv)]
            quad(m, q, reg, mask, both=both, uvs=_win(rng))


def deck(m, x0, x1, z0, z1, y, reg="wood", rep=2, under="wood_dk"):
    """A plank floor, its boards along x; `under` its lower face."""
    for k in range(rep):
        xa, xb = lerp(x0, x1, k / rep), lerp(x0, x1, (k + 1) / rep)
        pts = [(xa, y, z0), (xb, y, z0), (xb, y, z1), (xa, y, z1)]
        m.face(pts, reg, out=((xa + xb) / 2, y - 1.0, (z0 + z1) / 2))
        if under is not None:
            m.face([(q[0], y - 0.07, q[2]) for q in pts], under, out=((xa + xb) / 2, y + 1.0, (z0 + z1) / 2))


def ladder(m, L, w=0.9, y=0.06, hooks=True, step=0.4):
    """A scaling ladder lying along x, its top at +x, the rails w apart; the iron hooks at the top turn toward -y (the wall's side:
    planted, the view lays the ladder's -y face on the wall)."""
    for s in (1, -1):
        m.bar((-L / 2, y, s * w / 2), (L / 2, y, s * w / 2), 0.095, "wood", sides=5, w1=0.08)
        if hooks:
            m.chain([(L / 2 - 0.04, y, s * w / 2), (L / 2 + 0.14, y + 0.1, s * w / 2), (L / 2 + 0.3, y + 0.03, s * w / 2),
                     (L / 2 + 0.33, y - 0.05, s * w / 2)], 0.05, "iron", sides=3)
    n = int((L - 0.5) / step) + 1
    for k in range(n):
        x = -L / 2 + 0.3 + k * step
        m.bar((x, y, -w / 2), (x, y, w / 2), 0.055, "pale", sides=3)


def pole(m, L, y=0.1):
    """A notched scaling pole lying along x, its top at +x: a trimmed trunk, cleats lashed across it for the feet, a fork at the top."""
    m.bar((-L / 2, y, 0), (L / 2, y, 0), 0.21, "bark", sides=6, w1=0.13)
    n = int((L - 0.9) / 0.42) + 1
    for k in range(n):
        x = -L / 2 + 0.55 + k * 0.42
        m.bar((x, y + 0.03, -0.25), (x, y + 0.03, 0.25), 0.06, "pale", sides=3)
    for s in (1, -1):
        m.bar((L / 2 - 0.12, y, 0), (L / 2 + 0.3, y, s * 0.2), 0.09, "bark", sides=4, w1=0.045)
    for x in (-L / 2 + 0.2, 0.0, L / 2 - 0.4):
        m.bar((x - 0.05, y, 0), (x + 0.05, y, 0), 0.24, "rope", sides=6)


def rubble(m, rng, n, hx, hz, regs=("char", "wood_dk", "char"), lo=0.6, hi=2.2, w=0.16, lift=0.5, char_min=0.0):
    """Broken, burnt timbers thrown in a heap within +-hx, +-hz: n lying and leaning lengths."""
    for k in range(n):
        x, z = rng.uniform(-hx, hx), rng.uniform(-hz, hz)
        a = rng.uniform(0, 2 * math.pi)
        L = rng.uniform(lo, hi)
        t = rng.uniform(0.0, lift)
        p0 = (x - math.cos(a) * L / 2, 0.06, z - math.sin(a) * L / 2)
        p1 = (x + math.cos(a) * L / 2, 0.06 + t, z + math.sin(a) * L / 2)
        rg = regs[k % len(regs)]
        ww = max(w, char_min) if rg == "char" else w   # (a thin char bar is a black hairline from the camera)
        if k % 3 == 0:
            slab(m, p0, p1, (-math.sin(a), 0, math.cos(a)), ww * 2.2, ww * 0.45, rg)
        else:
            m.bar(p0, p1, ww, rg, sides=4, w1=ww * 0.8)


def _mantlet(m, seed, dressed):
    """One 2 m length of a mantlet's plank screen (the view sets as many end to end along z as the sim's panel line is long,
    stretching them a little to fit): planks leaning back on two ledgers, a prop and a ground skid behind."""
    rng = np.random.default_rng(seed)
    n, W, lean = 5, 2.0, 0.2
    for k in range(n):
        z = -W / 2 + W * (k + 0.5) / n
        h = 1.9 + rng.uniform(-0.11, 0.06)
        slab(m, (0.0, 0.03, z), (-lean * h / 1.9, h, z), (0, 0, 1), W / n * 0.94, 0.075, ("wood", "wood", "wood_dk", "wood", "wood")[(k + seed) % 5])
    for y in (0.5, 1.42):
        m.box((-lean * y / 1.9 - 0.09, y, 0), (0.11, 0.12, W), "wood_dk")
    m.bar((-lean * 1.5 / 1.9 - 0.12, 1.5, 0.0), (-1.3, 0.06, 0.0), 0.1, "wood_dk", sides=4)
    m.box((-0.62, 0.06, 0.0), (1.5, 0.11, 0.13), "wood_dk")
    m.bar((-0.2, 0.75, 0.0), (-0.85, 0.1, 0.0), 0.07, "wood", sides=4)
    if dressed:
        # a wet hide nailed over the top, and what the garrison has already sent
        x1 = -lean * 1.93 / 1.9 + 0.05
        x0 = -lean * 1.05 / 1.9 + 0.05
        tiled(m, [(x0, 1.05, -0.78), (x0, 1.05, 0.2), (x1, 1.93, 0.2), (x1, 1.93, -0.78)], "hide", 3, 3, both=True)
        for (y, z, dz, dy) in ((1.3, 0.62, 0.1, 0.16), (0.82, -0.3, -0.07, 0.22), (1.55, -0.55, 0.05, 0.1)):
            xf = -lean * y / 1.9 + 0.05
            m.bar((xf - 0.06, y, z), (xf + 0.5, y + dy, z + dz), 0.028, "pale", sides=3)
            tri(m, [(xf + 0.36, y + dy * 0.75, z + dz * 0.8), (xf + 0.52, y + dy + 0.07, z + dz), (xf + 0.52, y + dy - 0.05, z + dz)], "white", both=True)


def b_siege_mantlet(m):
    _mantlet(m, 3, False)


def b_siege_mantlet_b(m):       # the second length: a hide over the top, arrows standing in it (the view mixes the two)
    _mantlet(m, 8, True)


def b_siege_mantlet_wreck(m):   # 2 m of a mantlet stove in: planks down, one stump standing
    rng = np.random.default_rng(12)
    slab(m, (0.0, 0.03, -0.6), (-0.1, 0.7, -0.62), (0, 0, 1), 0.38, 0.075, "wood")
    slab(m, (0.0, 0.03, 0.55), (-0.05, 0.42, 0.5), (0, 0, 1), 0.38, 0.075, "wood_dk")
    rubble(m, rng, 7, 0.7, 0.9, regs=("wood", "wood_dk", "wood", "char"), lo=0.7, hi=1.7, w=0.13, lift=0.25)
    m.box((-0.5, 0.06, 0.1), (1.3, 0.11, 0.13), "wood_dk")


def b_siege_ladder(m):          # one scaling ladder, 6 m: planted, the view leans it on the wall and stretches it to the walk
    ladder(m, 6.0)


def b_siege_ladder_long(m):     # ... and 9 m, for the higher walls (the view takes the nearer length)
    ladder(m, 9.0)


def b_siege_ladders(m):         # the set of five as it lies and as it is carried: two piles lashed with rope
    rng = np.random.default_rng(31)
    for z, lay in ((-0.47, 0), (-0.47, 1), (-0.47, 2), (0.47, 0), (0.47, 1)):
        sub = M()
        ladder(sub, 6.0)
        put(m, sub, (rng.uniform(-0.12, 0.12), 0.115 * lay, z + rng.uniform(-0.04, 0.04)), yaw=rng.uniform(-0.02, 0.02))
    for x in (-1.9, 1.7):
        for z, top in ((-0.47, 0.43), (0.47, 0.31)):
            m.chain([(x, 0.02, z - 0.52), (x, top, z - 0.52), (x, top, z + 0.52), (x, 0.02, z + 0.52)], 0.05, "rope", sides=3)


def b_siege_ladders_wreck(m):
    rng = np.random.default_rng(5)
    for (x, z, yaw, L) in ((-1.2, -0.3, 0.3, 2.6), (1.3, 0.35, -0.5, 2.2), (0.2, 0.1, 1.2, 1.6)):
        sub = M()
        ladder(sub, L, hooks=False)
        put(m, sub, (x, 0.0, z), yaw=yaw, roll=rng.uniform(-0.15, 0.15))
    rubble(m, rng, 6, 2.4, 0.8, lo=0.5, hi=1.4, w=0.09, lift=0.15)


def b_siege_pole(m):            # one notched scaling pole, 7.2 m (planted: leaned and stretched as the ladders)
    pole(m, 7.2)


def b_siege_pole_long(m):
    pole(m, 10.0)


def b_siege_poles(m):           # the set of two, lying or on the shoulders
    for z, yaw in ((-0.32, 0.015), (0.32, -0.02)):
        sub = M()
        pole(sub, 7.2)
        put(m, sub, (0.0, 0.0, z), yaw=yaw)
    for x in (-2.2, 2.0):
        m.chain([(x, 0.03, -0.62), (x, 0.26, -0.5), (x, 0.26, 0.5), (x, 0.03, 0.62)], 0.05, "rope", sides=3)


def b_siege_poles_wreck(m):
    rng = np.random.default_rng(9)
    for (x, z, yaw, L) in ((-1.5, -0.25, 0.25, 3.0), (1.6, 0.3, -0.4, 2.4)):
        sub = M()
        pole(sub, L)
        put(m, sub, (x, 0.0, z), yaw=yaw)
    rubble(m, rng, 5, 2.6, 0.7, regs=("bark", "char", "bark"), lo=0.5, hi=1.3, w=0.1, lift=0.12)


def b_siege_ram(m):             # the covered ram: a wheeled frame, a pitched roof of wet hides, the beam slung under the ridge
    for s in (1, -1):
        m.box((0, 0.66, s * 1.25), (6.5, 0.22, 0.22), "wood_dk")
        m.box((0, 1.6, s * 1.32), (6.6, 0.14, 0.16), "wood_dk")
        for x in (-2.9, 0.0, 2.9):
            m.box((x, 1.15, s * 1.25), (0.18, 0.86, 0.18), "wood")
        for x in (-2.1, 2.1):
            drum(m, (x, 0.47, s * 1.55), 0.47, 0.22)
        # the side boards: two planks, the men's legs and the beam showing between and under them
        slab(m, (-3.1, 1.32, s * 1.36), (3.1, 1.32, s * 1.36), (0, 1, 0), 0.34, 0.06, "wood")
        slab(m, (-3.1, 0.93, s * 1.36), (3.1, 0.93, s * 1.36), (0, 1, 0), 0.3, 0.06, "wood")
    for x in (-2.1, 2.1):
        m.bar((x, 0.47, -1.5), (x, 0.47, 1.5), 0.14, "wood", sides=5)
    for x in (-3.14, 0.0, 3.14):
        m.box((x, 0.66, 0), (0.2, 0.2, 2.5), "wood_dk")
    # the roof: hides in overlapping lengths on rafters, open at the gables
    ridge, eave, ez = 2.8, 1.52, 1.56
    xs = [-3.35, -1.65, 0.0, 1.65, 3.35]
    for s in (1, -1):
        for k in range(4):
            lift = 0.02 * (k % 2)
            pts = [(xs[k] - 0.04, eave + lift, s * ez), (xs[k + 1] + 0.04, eave + lift, s * ez), (xs[k + 1] + 0.04, ridge + lift, s * 0.02),
                   (xs[k] - 0.04, ridge + lift, s * 0.02)]
            tiled(m, pts if s > 0 else pts[::-1], "hide", 3, 3, both=True)
        for x in xs:
            m.bar((x, eave + 0.03, s * (ez + 0.03)), (x, ridge + 0.05, 0.0), 0.085, "wood_dk", sides=4)
    m.bar((-3.5, ridge + 0.06, 0), (3.5, ridge + 0.06, 0), 0.17, "wood", sides=5)
    # the beam: a trunk hooped with iron, the ram's head at the front
    m.bar((-3.0, 1.0, 0), (4.25, 1.0, 0), 0.44, "wood_dk", sides=8, w1=0.4)
    for x in (-2.4, -0.6, 1.2, 2.8, 3.9):
        m.bar((x, 1.0, 0), (x + 0.1, 1.0, 0), 0.5, "iron", sides=8)
    m.bar((4.2, 1.0, 0), (4.6, 1.0, 0), 0.52, "iron", sides=8, w1=0.5)
    m.bar((4.6, 1.0, 0), (4.9, 0.98, 0), 0.5, "iron", sides=8, w1=0.2)
    for x in (-1.7, 1.7):
        for s in (1, -1):
            m.bar((x, ridge, 0), (x + s * 0.06, 1.2, s * 0.16), 0.045, "rope", sides=3)


def b_siege_ram_wreck(m):
    rng = np.random.default_rng(17)
    m.box((0.2, 0.2, 1.1), (6.2, 0.22, 0.22), "char")
    m.bar((-3.0, 0.2, -1.5), (3.1, 0.2, -0.9), 0.22, "char", sides=4)
    m.bar((-2.6, 0.28, 0.5), (4.0, 0.28, -0.4), 0.44, "wood_dk", sides=8, w1=0.4)       # the beam, down
    m.bar((3.95, 0.28, -0.39), (4.45, 0.27, -0.46), 0.52, "iron", sides=8, w1=0.3)
    tiled(m, [(-3.2, 0.12, 0.2), (0.6, 0.12, 0.3), (0.5, 0.75, 1.5), (-3.1, 0.6, 1.45)], "hide", 8, 4, both=True)      # a roof slope fallen in
    tiled(m, [(0.9, 0.1, -1.6), (3.2, 0.1, -1.5), (3.0, 0.5, -0.3), (1.0, 0.42, -0.35)], "hide", 5, 3, both=True)
    lathe(m, (-1.9, 0.02, -1.75), [(0.0, 0.22), (0.47, 0.22), (0.47, 0.0)], 12, "wood_dk")                     # a wheel on its side
    drum(m, (2.2, 0.42, 1.6), 0.47, 0.22)
    rubble(m, rng, 9, 2.8, 1.3, lo=0.8, hi=2.4, w=0.13, lift=0.8)


def _breast(m, p0, p1, y, out, n=3):
    """A plank breastwork with gaps for the archers along a deck's edge."""
    panel(m, p0, p1, y, y + 0.5, "wood", out=out, rep=3, back="wood_dk")
    for k in range(n):
        t0, t1 = (k + 0.14) / n, (k + 0.86) / n
        a = (lerp(p0[0], p1[0], t0), lerp(p0[1], p1[1], t0))
        b = (lerp(p0[0], p1[0], t1), lerp(p0[1], p1[1], t1))
        panel(m, a, b, y + 0.5, y + 1.0, "pale", out=out, rep=1, back="wood")


TOWER_H = 3.0   # the siege tower's half side (BattleSim.EQ_DEPTH2 of the tower, metres)


def b_siege_tower_base(m):      # the tower's wheeled frame, 0 to 1.3 m: the storeys stand on it
    H = TOWER_H
    for s in (1, -1):
        m.box((0, 1.14, s * (H - 0.17)), (2 * H, 0.32, 0.34), "wood_dk")
        m.box((s * (H - 0.17), 1.14, 0), (0.34, 0.32, 2 * H - 0.68), "wood_dk")
        for x in (-1.75, 1.75):
            drum(m, (x, 0.72, s * (H - 0.6)), 0.72, 0.36)
        panel(m, (-0.4, s * (H + 0.02)), (H, s * (H + 0.02)), 0.5, 1.0, "wood", out=(0, 0.8, 0), rep=2, back="wood_dk")
    for x in (-1.75, 1.75):
        m.bar((x, 0.72, -H + 0.3), (x, 0.72, H - 0.3), 0.2, "wood", sides=5)
    m.box((0, 1.14, 0), (2 * H - 0.6, 0.26, 0.3), "wood_dk")
    panel(m, (H + 0.03, -H), (H + 0.03, H), 0.28, 1.3, "hide", out=(0, 0.8, 0), rep=10, back="leather", rows=2)   # the apron before the wheels


def b_siege_tower_storey(m):    # one storey, 2 m: the view stacks them from the base to the walk's height (stretched a little to fit)
    H, T = TOWER_H, 2.0
    for sx in (1, -1):
        for sz in (1, -1):
            m.box((sx * (H - 0.15), T / 2, sz * (H - 0.15)), (0.3, T, 0.3), "wood_dk")
    for s in (1, -1):
        m.box((0, T - 0.13, s * (H - 0.15)), (2 * H - 0.6, 0.26, 0.26), "wood_dk")
        m.box((s * (H - 0.15), T - 0.13, 0), (0.26, 0.26, 2 * H - 0.6), "wood_dk")
    deck(m, -H + 0.3, H - 0.3, -H + 0.3, H - 0.3, T - 0.02)
    # the front: planks under wet hides
    panel(m, (H - 0.03, -H + 0.3), (H - 0.03, H - 0.3), 0.0, T - 0.26, "wood", out=(0, 1, 0), rep=3, back="wood_dk")
    tiled(m, [(H + 0.03, 0.12, 2.62), (H + 0.03, 0.12, 0.1), (H + 0.03, 1.72, 0.14), (H + 0.03, 1.66, 2.6)], "hide", 4, 3)
    tiled(m, [(H + 0.045, 0.3, -0.25), (H + 0.045, 0.3, -2.6), (H + 0.045, 1.76, -2.55), (H + 0.045, 1.7, -0.2)], "hide", 4, 3)
    # the sides: planks, a loophole, a cross brace outside
    for s in (1, -1):
        panel(m, (-H + 0.3, s * (H - 0.03)), (H - 0.3, s * (H - 0.03)), 0.0, T - 0.26, "wood", out=(0, 1, 0), rep=3, back="wood_dk")
        m.face([(-0.14, 0.85, s * (H + 0.0)), (0.14, 0.85, s * (H + 0.0)), (0.14, 1.5, s * (H + 0.0)), (-0.14, 1.5, s * (H + 0.0))], "dark", out=(0, 1, 0))
        m.bar((-H + 0.32, 0.1, s * (H + 0.07)), (H - 0.32, T - 0.36, s * (H + 0.07)), 0.13, "wood_dk", sides=4)
        m.bar((-H + 0.32, T - 0.36, s * (H + 0.07)), (H - 0.32, 0.1, s * (H + 0.07)), 0.13, "wood_dk", sides=4)
    # the rear is open: the ladder to the next floor
    sub = M()
    ladder(sub, 2.3, w=0.7, y=0.0, hooks=False, step=0.33)
    put(m, sub, (-H + 0.6, T / 2 - 0.06, -1.5), pitch=math.radians(72))


def b_siege_tower_top(m):       # the bridge deck at the walk's height (the piece's y 0) and the fighting top over it, 2.6 m up
    H, T = TOWER_H, 2.6
    deck(m, -H + 0.05, H - 0.05, -H + 0.05, H - 0.05, 0.03)
    for sx in (1, -1):
        for sz in (1, -1):
            m.box((sx * (H - 0.15), T / 2, sz * (H - 0.15)), (0.3, T, 0.3), "wood_dk")
    # the front: jambs either side of the drawbridge's opening, a lintel
    for s in (1, -1):
        a, b = (H - 0.03, s * 2.12), (H - 0.03, s * (H - 0.3))
        panel(m, a, b, 0.0, T - 0.26, "hide", out=(0, 1, 0), rep=1, back="wood_dk", rows=4)
        m.box((0, T - 0.13, s * (H - 0.15)), (2 * H - 0.6, 0.26, 0.26), "wood_dk")
        # the sides: a plank breast, a hide curtain over the forward half
        panel(m, (-H + 0.3, s * (H - 0.03)), (H - 0.3, s * (H - 0.03)), 0.0, 1.15, "wood", out=(0, 1, 0), rep=3, back="wood_dk")
        panel(m, (0.1, s * (H - 0.03)), (H - 0.3, s * (H - 0.03)), 1.15, T - 0.26, "leather", out=(0, 1, 0), rep=1, back="hide")
    m.box((H - 0.15, T - 0.13, 0), (0.28, 0.26, 2 * H - 0.6), "wood_dk")
    m.box((-H + 0.15, T - 0.13, 0), (0.26, 0.26, 2 * H - 0.6), "wood_dk")
    m.bar((-H + 0.15, 1.0, -H + 0.3), (-H + 0.15, 1.0, H - 0.3), 0.1, "wood", sides=4)
    # the fighting top: a floor, a breastwork with gaps on three sides, a rail behind
    deck(m, -H, H, -H, H, T + 0.03)
    _breast(m, (H - 0.02, -H), (H - 0.02, H), T + 0.03, (0, T + 0.5, 0))
    for s in (1, -1):
        _breast(m, (-H, s * (H - 0.02)), (H, s * (H - 0.02)), T + 0.03, (0, T + 0.5, 0))
    for z in (-H + 0.1, 0.0, H - 0.1):
        m.bar((-H + 0.08, T, z), (-H + 0.08, T + 0.95, z), 0.09, "wood_dk", sides=4)
    m.bar((-H + 0.08, T + 0.92, -H + 0.1), (-H + 0.08, T + 0.92, H - 0.1), 0.08, "wood", sides=4)
    sub = M()
    ladder(sub, 2.9, w=0.7, y=0.0, hooks=False, step=0.33)
    put(m, sub, (-H + 0.75, T / 2 + 0.05, 1.6), pitch=math.radians(70))
    banner(m, (-H + 0.25, T + 0.03, -H + 0.25), 2.5, 1.4, 0.6, tails=1)                 # the side's colours over it


def b_siege_tower_bridge(m):    # the drawbridge: its hinge along z at the origin, lying toward +x (the view turns it up, or down on the walk)
    W, L, n = 4.2, 3.5, 6
    for k in range(n):
        z = -W / 2 + W * (k + 0.5) / n
        slab(m, (0, 0, z), (L, 0, z), (0, 0, 1), W / n * 0.95, 0.09, "wood")
    for x in (0.25, L / 2, L - 0.3):
        m.box((x, -0.085, 0), (0.16, 0.08, W), "wood_dk")
    m.box((L - 0.04, 0.0, 0), (0.1, 0.14, W), "iron")
    for z in (-1.5, 1.5):
        m.bar((L - 0.04, 0.0, z), (L + 0.1, -0.34, z), 0.1, "iron", sides=4, w1=0.02)


def b_siege_tower_wreck(m):
    rng = np.random.default_rng(41)
    H = TOWER_H
    for (x, z, h, lx, lz) in ((H - 0.2, H - 0.2, 2.3, -0.3, 0.1), (-H + 0.2, H - 0.25, 1.3, 0.2, -0.3), (-H + 0.25, -H + 0.2, 2.9, 0.5, 0.4), (H - 0.3, -H + 0.3, 0.8, 0.0, 0.2)):
        m.bar((x, 0.0, z), (x + lx, h, z + lz), 0.3, "char", sides=4, w1=0.22)
    for s in (1, -1):
        m.box((0, 0.2, s * (H - 0.2)), (2 * H, 0.3, 0.32), "char")
    quad(m, [(-2.4, 0.5, -2.2), (1.8, 0.35, -2.5), (2.2, 1.3, 0.6), (-2.0, 0.9, 0.9)], "wood_dk", both=True)      # a floor, fallen in
    tiled(m, [(0.4, 0.15, 0.2), (2.9, 0.15, 0.4), (2.8, 0.9, 2.7), (0.6, 0.6, 2.6)], "hide", 6, 6, both=True)
    lathe(m, (-1.2, 0.02, 2.2), [(0.0, 0.36), (0.72, 0.36), (0.72, 0.0)], 12, "wood_dk")
    drum(m, (1.75, 0.6, -H + 0.5), 0.72, 0.36)
    rubble(m, rng, 14, 2.6, 2.6, lo=1.2, hi=3.6, w=0.2, lift=1.4)


def b_siege_wagon(m):           # the ammunition wagon: a four-wheeled tilt wagon, casks and sheaves under the canvas, a pole for the team
    m.box((0, 0.98, 0), (4.4, 0.14, 2.0), "wood")
    for s in (1, -1):
        slab(m, (-2.2, 1.27, s * 1.0), (2.2, 1.27, s * 1.0), (0, 1, 0), 0.46, 0.06, "wood")
        wheel(m, (-1.35, 0.64, s * 1.18), 0.64, 0.1)
        wheel(m, (1.35, 0.5, s * 1.18), 0.5, 0.09)
    slab(m, (2.2, 1.27, -1.0), (2.2, 1.27, 1.0), (0, 1, 0), 0.46, 0.06, "wood_dk")
    for x, y in ((-1.35, 0.64), (1.35, 0.5)):
        m.bar((x, y, -1.2), (x, y, 1.2), 0.12, "wood_dk", sides=5)
        m.box((x, (y + 0.92) / 2 + 0.03, 0), (0.2, 0.92 - y, 1.5), "wood_dk")
    # the tilt: canvas over five hoops, open at the tail
    hoops = []
    for k in range(5):
        x = -2.05 + 4.0 * k / 4
        ring = [(x, 1.05 + 1.12 * math.sin(t), 1.02 * math.cos(t)) for t in [math.pi * q / 8 for q in range(9)]]
        hoops.append(ring)
        m.chain(ring, 0.055, "wood_dk", sides=3)
    for k in range(4):
        m.strip(hoops[k], hoops[k + 1], "canvas" if k % 2 == 0 else "sail")
        m.strip(hoops[k], hoops[k + 1], "sail", flip=True)
    cask(m, (-1.5, 1.05, 0.35), 0.3, 0.7)
    cask(m, (-1.55, 1.05, -0.38), 0.3, 0.7)
    m.box((-0.6, 1.3, 0.0), (0.9, 0.5, 1.3), "wood_dk")
    # the pole, the swingletree, the driver's board
    m.bar((2.2, 0.85, 0), (5.1, 1.0, 0), 0.1, "wood", sides=4)
    m.bar((2.75, 0.9, -0.95), (2.75, 0.9, 0.95), 0.08, "wood_dk", sides=4)
    m.box((2.05, 1.58, 0), (0.4, 0.07, 1.7), "pale")


def b_siege_wagon_wreck(m):
    rng = np.random.default_rng(23)
    sub = M()
    sub.box((0, 0.0, 0), (4.4, 0.14, 2.0), "char")
    for s in (1, -1):
        slab(sub, (-2.2, 0.29, s * 1.0), (2.2, 0.29, s * 1.0), (0, 1, 0), 0.46, 0.06, "wood_dk")
    for k in range(3):
        x = -1.8 + 1.7 * k
        sub.chain([(x, 0.07 + 1.12 * math.sin(t), 1.02 * math.cos(t)) for t in [math.pi * q / 6 for q in range(7 - 2 * (k % 2))]], 0.055, "char", sides=3)
    put(m, sub, (0.0, 0.62, 0.0), roll=0.3, pitch=-0.06)
    wheel(m, (-1.35, 0.64, -1.2), 0.64, 0.1)
    lathe(m, (1.6, 0.02, 1.9), [(0.0, 0.1), (0.5, 0.1), (0.5, 0.0)], 10, "wood_dk")
    cask(m, (0.9, 0.0, -1.7), 0.3, 0.7, lying=True, yaw=0.6)
    cask(m, (-0.4, 0.0, 1.7), 0.3, 0.7)
    quad(m, [(-1.9, 0.5, 0.3), (0.2, 0.75, 0.2), (0.4, 0.1, 1.5), (-1.8, 0.08, 1.4)], "sail", both=True)
    rubble(m, rng, 6, 2.2, 1.3, lo=0.6, hi=1.6, w=0.1, lift=0.3)


def b_siege_horse(m):           # a draught horse in its collar, standing at the wagon's pole (a carved toy of a horse, as the pieces are)
    m.bar((-0.72, 1.22, 0), (0.0, 1.2, 0), 0.6, "clay", sides=8, w1=0.66)
    m.bar((0.0, 1.2, 0), (0.62, 1.28, 0), 0.66, "clay", sides=8, w1=0.56)
    m.bar((0.48, 1.3, 0), (0.92, 1.76, 0), 0.5, "clay", sides=7, w1=0.3)
    m.bar((0.84, 1.8, 0), (1.36, 1.56, 0), 0.32, "clay", sides=6, w1=0.18)
    for s in (1, -1):
        m.bar((0.9, 1.9, s * 0.09), (0.86, 2.05, s * 0.11), 0.07, "clay", sides=3, w1=0.02)
        m.chain([(0.48, 1.05, s * 0.2), (0.5, 0.52, s * 0.2), (0.46, 0.0, s * 0.2)], 0.19, "clay", sides=5, w1=0.11)
        m.chain([(-0.62, 1.1, s * 0.2), (-0.72, 0.55, s * 0.2), (-0.66, 0.0, s * 0.2)], 0.21, "clay", sides=5, w1=0.11)
        m.bar((0.46, 0.0, s * 0.2), (0.48, 0.1, s * 0.2), 0.15, "dark", sides=5)
        m.bar((-0.66, 0.0, s * 0.2), (-0.65, 0.1, s * 0.2), 0.15, "dark", sides=5)
        m.bar((0.55, 1.25, s * 0.33), (-1.0, 0.95, s * 0.42), 0.035, "black", sides=3)                 # the traces
    slab(m, (0.46, 1.56, 0), (0.9, 1.98, 0), (0, 0, 1), 0.07, 0.2, "dark")                             # the mane
    m.chain([(-0.74, 1.4, 0), (-0.95, 1.2, 0), (-1.0, 0.6, 0)], 0.13, "dark", sides=4, w1=0.05)       # the tail
    m.bar((0.5, 1.3, 0), (0.62, 1.42, 0), 0.74, "black", sides=8, w1=0.6)                               # the collar
    m.bar((0.56, 1.36, 0), (0.6, 1.4, 0), 0.8, "gold", sides=8)


# ---------------------------------------------------------------------------------------------------------------------------------
# gates, their lintels and the lived-in dressing (2026-11-20; docs/design/art_pipeline.md "The lived-in camp"). A gate leaf is modelled once:
# its hinge at the origin, the leaf along +x (LEAF_L), y up, the outer face +z; the view places two, turns them about their hinges
# (shut, swung inward, fallen) and scales x to the opening. A lintel / watch platform spans the opening (LEN_GATE along x, its outer face +z).
LEAF_L = 5.0
LEAF_H = 2.4
LEN_GATE = 10.0


def _boards(m, regs, n, L=LEAF_L, H=LEAF_H, t=0.14, seed=31, tx=1.0, jit=0.1, y0=0.04):
    """Upright planks side by side across the leaf, each a little taller or shorter than the next."""
    rng = np.random.default_rng(seed)
    for k in range(n):
        w = L / n - 0.03
        h = H + rng.uniform(-jit, jit * 0.5)
        m.box((L * (k + 0.5) / n, y0 + h / 2, 0), (w, h, t), regs[k % len(regs)], tx=tx)


def _studs(m, xs, ys, z, reg="iron", r=0.07):
    for x in xs:
        for y in ys:
            lathe(m, (x, y, z), [(r, 0.0), (r * 0.9, 0.03), (0.0, 0.06)], 5, reg)


def b_leaf_rome(m):             # planked, braced, strapped with iron: the legion's gate
    _boards(m, ["wood", "wood"], 9, tx=0.55, seed=31)
    for y in (0.55, 1.85):
        m.box((LEAF_L / 2, y, 0.11), (LEAF_L, 0.24, 0.09), "wood_dk")
        m.box((LEAF_L / 2, y, -0.11), (LEAF_L, 0.2, 0.08), "wood_dk")
        m.box((1.0, y + 0.0, 0.165), (2.0, 0.12, 0.04), "iron", taper=0.8, tx=0.9)       # the hinge strap, tapering
        _studs(m, (0.35, 1.7, 3.1, 4.5), (y,), 0.185)
    m.bar((0.2, 0.55, 0.17), (LEAF_L - 0.2, 1.85, 0.17), 0.13, "wood_dk", sides=4)
    m.bar((0.2, 0.55, -0.17), (LEAF_L - 0.2, 1.85, -0.17), 0.12, "wood_dk", sides=4)
    lathe(m, (LEAF_L - 0.45, 1.2, 0.17), [(0.12, 0), (0.15, 0.04), (0.0, 0.1)], 6, "gold")   # a bronze boss at the meeting stile
    lathe(m, (LEAF_L - 0.6, 0.95, 0.16), [(0.06, 0), (0.1, 0.06), (0.0, 0.1)], 5, "iron")


def _leaf_painted(m, seed, punic):
    _boards(m, ["wood", "wood"], 8, tx=0.6, seed=seed)
    for y in (0.5, 1.9):
        m.box((LEAF_L / 2, y, 0.11), (LEAF_L, 0.2, 0.09), "wood_dk")
        m.box((LEAF_L / 2, y, -0.11), (LEAF_L, 0.18, 0.08), "wood_dk")
    m.box((LEAF_L / 2, 1.2, 0.095), (LEAF_L - 0.1, 0.46, 0.05), "mask", F)                 # the painted band in the army's colour
    m.box((LEAF_L / 2, 1.2 + 0.31, 0.1), (LEAF_L - 0.1, 0.05, 0.04), "gold")
    m.box((LEAF_L / 2, 1.2 - 0.31, 0.1), (LEAF_L - 0.1, 0.05, 0.04), "gold")
    m.bar((0.25, 0.5, 0.15), (LEAF_L - 0.25, 1.9, 0.15), 0.12, "wood_dk", sides=4)
    if punic:
        for k in (0.3, 0.7):   # two bronze discs and a studded rim
            lathe(m, (LEAF_L * k, 1.2, 0.13), [(0.0, 0.0), (0.3, 0.02), (0.34, 0.07), (0.0, 0.1)], 8, "gold")
        _studs(m, (0.5, 1.3, 2.5, 3.7, 4.5), (0.5, 1.9), 0.17, "gold", 0.06)
    else:
        for k in (0.5,):
            lathe(m, (LEAF_L * k, 1.2, 0.13), [(0.0, 0.0), (0.36, 0.02), (0.4, 0.07), (0.0, 0.12)], 8, "shield", F)
        _studs(m, (0.5, 4.5), (0.5, 1.9), 0.17, "iron", 0.06)


def b_leaf_hellene(m):          # planked, a painted band across both leaves, a round boss
    _leaf_painted(m, 32, False)


def b_leaf_punic(m):            # the same, with two bronze discs and gilt studs
    _leaf_painted(m, 33, True)


def b_leaf_tribal(m):           # a wattle hurdle on a frame of poles, lashed
    for x in (0.12, LEAF_L / 2, LEAF_L - 0.12):
        m.bar((x, 0.0, 0), (x, LEAF_H + 0.15, 0), 0.2, "bark", sides=5, w1=0.15)
    for y in (0.2, 1.2, 2.2):
        m.bar((0.0, y, 0.0), (LEAF_L, y, 0.0), 0.12, "bark", sides=4)
    for y0, y1 in ((0.2, 1.2), (1.2, 2.2)):
        quad(m, [(0.1, y0, 0.06), (LEAF_L - 0.1, y0, 0.06), (LEAF_L - 0.1, y1, 0.06), (0.1, y1, 0.06)], "wicker", both=True,
             uvs=[(0, 0), (1, 0), (1, 1), (0, 1)])
    m.bar((0.2, 0.25, 0.1), (LEAF_L - 0.2, 2.15, 0.1), 0.1, "bark", sides=4)
    for x in (0.12, LEAF_L / 2, LEAF_L - 0.12):
        for y in (0.2, 1.2, 2.2):
            lathe(m, (x, y, 0), [(0.15, -0.06), (0.17, 0.0), (0.15, 0.06)], 5, "rope")
    stake(m, (LEAF_L - 0.12, LEAF_H + 0.1, 0), (LEAF_L - 0.12, LEAF_H + 0.55, 0), 0.1, "bark", 0.3)
    lathe(m, (LEAF_L * 0.5, 2.5, 0.0), [(0.0, -0.1), (0.14, 0.0), (0.13, 0.12), (0.0, 0.22)], 6, "bone")   # a skull on the middle pole
    m.box((LEAF_L * 0.5 + 0.06, 2.55, 0.1), (0.04, 0.05, 0.04), "dark")
    m.box((LEAF_L * 0.5 - 0.06, 2.55, 0.1), (0.04, 0.05, 0.04), "dark")


def b_leaf_euro(m):             # a barred field gate with a chevaux-de-frise look: pointed stakes angled out from the top beam
    for y in (0.35, 1.2, 2.05):
        m.box((LEAF_L / 2, y, 0.0), (LEAF_L, 0.2, 0.16), "wood")
    for k in range(13):
        x = 0.12 + (LEAF_L - 0.24) * k / 12
        m.box((x, 1.2, 0.0), (0.13, 2.0, 0.12), "wood" if k % 4 else "wood_dk")
    m.bar((0.1, 0.35, 0.1), (LEAF_L - 0.1, 2.05, 0.1), 0.13, "wood_dk", sides=4)
    m.bar((0.1, 2.05, -0.1), (LEAF_L - 0.1, 0.35, -0.1), 0.11, "wood_dk", sides=4)
    for k in range(7):     # the stakes through the top rail, pointing out and up
        x = 0.25 + (LEAF_L - 0.5) * k / 6
        stake(m, (x, 1.85, -0.2), (x + 0.05, 2.7, 0.55), 0.09, "wood_dk", 0.3)
    m.box((LEAF_L / 2, 2.05, 0.1), (LEAF_L, 0.07, 0.03), "mask", F)
    for y in (0.35, 2.05):   # iron hinge straps
        m.box((0.7, y, 0.1), (1.4, 0.1, 0.04), "iron", taper=0.8, tx=0.9)
    lathe(m, (LEAF_L - 0.1, 1.2, 0.12), [(0.05, 0), (0.07, 0.15), (0.0, 0.18)], 5, "iron")   # the latch


def b_leaf_pirate(m):           # ship's timbers lashed across spars, a chain and a hook
    rng = np.random.default_rng(34)
    for k in range(6):
        y = 0.2 + k * 0.4
        x0 = rng.uniform(0.0, 0.25)
        x1 = LEAF_L - rng.uniform(0.0, 0.25)
        m.box(((x0 + x1) / 2, y, 0.0), (x1 - x0, 0.37, 0.14), "wood_dk" if k % 2 else "wood")
    for x in (0.35, LEAF_L - 0.35):
        m.bar((x, 0.0, 0.14), (x + 0.05, LEAF_H + 0.12, 0.14), 0.2, "wood_dk", sides=5, w1=0.15)
    m.bar((0.3, 0.3, 0.2), (LEAF_L - 0.3, 2.1, 0.2), 0.14, "wood_dk", sides=4)
    for y in (0.5, 1.8):
        m.bar((0.0, y, 0.25), (LEAF_L, y + 0.05, 0.25), 0.05, "iron", sides=3)
    _studs(m, (0.35, LEAF_L - 0.35), (0.5, 1.2, 1.9), 0.27, "iron", 0.07)
    m.chain([(LEAF_L - 0.6, 1.9, 0.25), (LEAF_L - 0.55, 1.55, 0.27), (LEAF_L - 0.62, 1.2, 0.25), (LEAF_L - 0.5, 0.95, 0.27)], 0.07, "iron", sides=3)
    lathe(m, (LEAF_L * 0.5, 1.2, 0.22), [(0.0, 0.0), (0.2, 0.0), (0.2, 0.05), (0.0, 0.07)], 7, "black")      # a painted blot, the mark of the brethren
    lathe(m, (LEAF_L * 0.5, 1.2, 0.27), [(0.0, 0.0), (0.12, 0.0), (0.12, 0.02), (0.0, 0.03)], 7, "bone")


def b_leaf_native(m):           # lashed poles side by side, ringed in red and white, two rope bindings
    rng = np.random.default_rng(35)
    n = 11
    for k in range(n):
        x = LEAF_L * (k + 0.5) / n
        h = LEAF_H + rng.uniform(-0.2, 0.25)
        stake(m, (x, 0, rng.uniform(-0.03, 0.03)), (x + rng.uniform(-0.03, 0.03), h, rng.uniform(-0.03, 0.03)), 0.34, "bark", 0.34)
    for y in (0.6, 1.6):
        m.bar((0.0, y, 0.2), (LEAF_L, y, 0.2), 0.1, "rope", sides=4)
        m.bar((0.0, y, -0.2), (LEAF_L, y, -0.2), 0.09, "wood_dk", sides=4)
    for k, reg in ((3, "red"), (5, "white"), (7, "red")):
        x = LEAF_L * (k + 0.5) / n
        lathe(m, (x, 1.15, 0), [(0.19, 0), (0.2, 0.18)], 7, reg)
    m.bar((0.1, 0.5, 0.26), (LEAF_L - 0.1, 1.9, 0.26), 0.1, "bark", sides=4)


def b_leaf_burnt(m):            # a gate leaf burnt: charred boards, most of them short, one tall stump
    rng = np.random.default_rng(36)
    n = 9
    for k in range(n):
        w = LEAF_L / n - 0.03
        h = rng.uniform(0.3, 1.6) if k % 3 else rng.uniform(1.8, 2.3)
        m.box((LEAF_L * (k + 0.5) / n, 0.04 + h / 2, 0), (w, h, 0.13), "char", tx=0.5)
    m.box((LEAF_L / 2, 0.45, 0.1), (LEAF_L, 0.2, 0.08), "char")
    for k in range(5):
        x = rng.uniform(0.4, LEAF_L - 0.4)
        lathe(m, (x, 0.02, rng.uniform(-0.5, 0.5)), [(0.0, 0.0), (rng.uniform(0.3, 0.5), 0.0), (0.0, 0.03)], 6, "ash")


def b_gate_wreck(m):            # the opening's wreck: splintered stumps at the posts, planks and chars lying across, ash
    rng = np.random.default_rng(37)
    for s in (1, -1):
        for k in range(3):
            x = s * (LEN_GATE / 2 - 0.35 - k * 0.38)
            h = rng.uniform(0.5, 1.5)
            m.bar((x, 0.0, rng.uniform(-0.1, 0.1)), (x + rng.uniform(-0.1, 0.1), h, 0.0), 0.2, "wood_dk", sides=5, w1=0.12)
            m.cone((x, h, 0.0), (x + 0.05, h + 0.35, 0.05), 0.08, "pale", sides=4)
    rubble(m, rng, 15, 3.8, 1.0, regs=("wood", "wood_dk", "char"), lo=0.8, hi=2.4, w=0.14, lift=0.3, char_min=0.3)
    for k in range(5):
        lathe(m, (rng.uniform(-4, 4), 0.02, rng.uniform(-0.9, 0.9)), [(0.0, 0.0), (rng.uniform(0.5, 0.9), 0.0), (0.0, 0.03)], 7, "ash")


def b_gate_flames(m):           # a gate burning: tongues all across the opening, embers at their feet (the camp's fire class)
    rng = np.random.default_rng(38)
    for k in range(9):
        x = -4.0 + 8.0 * k / 8
        h = rng.uniform(1.4, 2.4)
        zz = rng.uniform(-0.2, 0.2)
        ember_disc(m, (x, 0.02, zz), 0.36, 8)   # (was a dark-patched ember dome: six-sided and dark read as hexagons)
        flame(m, (x, 0.1, zz), h, 0.5, 3)


def _lintel_beam(m, y=3.05, reg="wood_dk", t=0.34):
    m.box((0, y, 0), (LEN_GATE + 0.6, t, t), reg)


def _supports(m, y, reg="wood_dk", w=0.16):
    for e in (-1, 1):
        m.bar((e * LEN_GATE / 2, 0.0, 0.0), (e * LEN_GATE / 2, y, 0.0), w, reg, sides=5)


def b_top_rome(m):              # a lintel carrying a watch platform: planks, a rail, shields hung on it, a roof of nothing
    _lintel_beam(m)
    m.box((0, 2.75, 0), (LEN_GATE + 0.4, 0.2, 0.5), "wood_dk")
    deck(m, -LEN_GATE / 2 - 0.2, LEN_GATE / 2 + 0.2, -1.0, 0.9, 3.28, "wood", rep=8)
    m.bar((-LEN_GATE / 2 - 0.2, 4.1, 0.9), (LEN_GATE / 2 + 0.2, 4.1, 0.9), 0.1, "wood", sides=4)
    for k in range(10):
        x = -LEN_GATE / 2 + 0.2 + (LEN_GATE - 0.4) * k / 9
        m.bar((x, 3.28, 0.9), (x, 4.1, 0.9), 0.1, "wood_dk", sides=4)
    for k in range(9):
        x = -LEN_GATE / 2 + 0.6 + (LEN_GATE - 1.2) * k / 8
        m.box((x, 3.62, 0.98), (0.78, 0.62, 0.05), "shield", F)
    for e in (-1, 1):
        m.bar((e * (LEN_GATE / 2 - 0.1), 3.28, -1.0), (e * (LEN_GATE / 2 - 0.1), 4.4, -1.0), 0.1, "wood_dk", sides=4)
        m.bar((e * (LEN_GATE / 2 - 0.1), 4.1, -1.0), (e * (LEN_GATE / 2 - 0.1), 4.1, 0.9), 0.08, "wood", sides=4)
    m.box((0, 2.9, 0.25), (3.0, 0.35, 0.05), "mask", F)                 # the colour of the cohort over the way in


def b_top_euro(m):              # a lintel, a board in the army's colours, pointed stakes angled out along the top
    _supports(m, 3.0)
    _lintel_beam(m, 3.0, "wood")
    m.box((0, 3.45, 0.0), (LEN_GATE + 0.4, 0.5, 0.18), "wood_dk")
    m.box((0, 3.45, 0.11), (LEN_GATE - 0.6, 0.34, 0.05), "mask", F)
    for k in range(8):
        x = -LEN_GATE / 2 + 0.1 + (LEN_GATE - 0.2) * k / 7
        stake(m, (x, 3.6, -0.05), (x, 4.25, 0.5), 0.09, "wood_dk", 0.28)
    for e in (-1, 1):
        lantern(m, (e * 2.2, 2.35, 0.0), 0.2)
        m.bar((e * 2.2, 3.0, 0), (e * 2.2, 2.65, 0), 0.04, "iron", sides=3)
    lathe(m, (0, 3.45, 0.18), [(0.0, 0.0), (0.4, 0.0), (0.42, 0.05), (0.0, 0.09)], 8, "gold")


def b_top_band(m):              # hellene and punic: a painted lintel, a ridge cap, gilt rounds at the ends
    _supports(m, 3.0)
    _lintel_beam(m, 3.0, "wood")
    m.box((0, 3.0, 0.19), (LEN_GATE - 0.4, 0.3, 0.05), "mask", F)
    m.box((0, 3.24, 0.0), (LEN_GATE + 0.7, 0.14, 0.5), "wood_dk")
    for e in (-1, 1):
        lathe(m, (e * (LEN_GATE / 2 + 0.3), 3.0, 0.0), [(0.0, -0.1), (0.3, -0.05), (0.3, 0.05), (0.0, 0.1)], 8, "gold")
        m.bar((e * (LEN_GATE / 2 - 0.4), 2.75, 0.0), (e * (LEN_GATE / 2 - 1.0), 3.0, 0.0), 0.12, "wood_dk", sides=4)
    for k in range(7):
        x = -LEN_GATE / 2 + 0.7 + (LEN_GATE - 1.4) * k / 6
        m.bar((x, 3.2, 0.0), (x, 3.45, 0.0), 0.1, "gold", sides=4, w1=0.03)


def b_top_tribal(m):            # a lashed pole across the way, trophies hung from it: skulls, torcs, a horse tail
    _supports(m, 3.1, "bark", 0.2)
    m.bar((-LEN_GATE / 2 - 0.3, 3.1, 0), (LEN_GATE / 2 + 0.3, 3.1, 0), 0.3, "bark", sides=6, w1=0.26)
    for e in (-1, 1):
        m.bar((e * (LEN_GATE / 2 - 0.2), 2.8, 0.0), (e * (LEN_GATE / 2 - 1.1), 3.1, 0.0), 0.14, "bark", sides=4)
    rng = np.random.default_rng(39)
    for k in range(8):
        x = -LEN_GATE / 2 + 0.8 + (LEN_GATE - 1.6) * k / 7
        m.bar((x, 3.0, 0.0), (x, 2.5 + rng.uniform(-0.1, 0.2), 0.0), 0.03, "rope", sides=3)
        if k % 3 == 0:
            lathe(m, (x, 2.4, 0.0), [(0.0, -0.1), (0.14, 0.0), (0.13, 0.12), (0.0, 0.22)], 6, "bone")
        elif k % 3 == 1:
            lathe(m, (x, 2.5, 0.0), [(0.0, 0.0), (0.2, 0.0), (0.22, 0.04), (0.0, 0.06)], 8, "gold")
        else:
            m.bar((x, 2.7, 0.0), (x + 0.05, 2.2, 0.03), 0.16, "hide", sides=5, w1=0.06)
    m.bar((-LEN_GATE / 2 - 0.3, 3.18, 0.1), (LEN_GATE / 2 + 0.3, 3.18, 0.1), 0.07, "rope", sides=3)


def b_top_pirate(m):            # a spar across, the black flag hung from it, a lantern, a skull above the middle
    _supports(m, 3.2)
    m.bar((-LEN_GATE / 2 - 0.4, 3.2, 0), (LEN_GATE / 2 + 0.4, 3.25, 0), 0.26, "wood_dk", sides=6, w1=0.18)
    for e in (-1, 1):
        m.bar((e * (LEN_GATE / 2 - 0.2), 2.8, 0.0), (e * (LEN_GATE / 2 - 1.2), 3.2, 0.0), 0.14, "wood_dk", sides=4)
    quad(m, [(-1.6, 3.15, 0.1), (1.6, 3.15, 0.1), (1.6, 1.9, 0.1), (-1.6, 1.9, 0.1)], "black", both=True)       # the flag
    lathe(m, (0, 2.8, 0.14), [(0.0, 0.0), (0.4, 0.0), (0.42, 0.04), (0.0, 0.07)], 8, "bone")
    lathe(m, (0, 3.9, 0.0), [(0.0, -0.16), (0.16, -0.02), (0.15, 0.1), (0.0, 0.2)], 6, "bone")
    m.bar((0, 3.2, 0.0), (0, 3.75, 0.0), 0.07, "wood_dk", sides=4)
    lantern(m, (3.0, 2.35, 0.0), 0.19)
    m.bar((3.0, 3.2, 0.0), (3.0, 2.7, 0.0), 0.03, "iron", sides=3)
    m.bar((-LEN_GATE / 2 - 0.4, 3.0, 0.0), (-LEN_GATE / 2 - 0.4, 2.0, 0.0), 0.05, "rope", sides=3)


def b_top_native(m):            # a lashed pole with feather strings and red and white rings
    _supports(m, 3.15, "bark", 0.2)
    m.bar((-LEN_GATE / 2 - 0.3, 3.15, 0), (LEN_GATE / 2 + 0.3, 3.15, 0), 0.3, "bark", sides=6)
    for x, r in ((-3.6, "red"), (-1.8, "white"), (0.0, "red"), (1.8, "white"), (3.6, "red")):
        lathe(m, (x, 3.15 - 0.0, 0), [(0.0, -0.1), (0.17, -0.1), (0.17, 0.1), (0.0, 0.1)], 7, r)
    for k in range(9):
        x = -LEN_GATE / 2 + 0.6 + (LEN_GATE - 1.2) * k / 8
        m.bar((x, 3.05, 0.0), (x, 2.5, 0.02), 0.03, "rope", sides=3)
        for j in range(3):
            tri(m, [(x - 0.1, 2.5 + j * 0.1, 0.03), (x + 0.1, 2.5 + j * 0.1, 0.03), (x, 2.0 + j * 0.1, 0.05)], "feather", both=True)
    for e in (-1, 1):
        m.bar((e * (LEN_GATE / 2 - 0.1), 2.8, 0.0), (e * (LEN_GATE / 2 - 1.0), 3.15, 0.0), 0.14, "bark", sides=4)


# the firing step along the inside of the palisade (a module like the work: along x LEN_WORK, +z toward the enemy, the step on the inner side)
def b_step_plank(m):
    L = LEN_WORK
    for x in (-L * 0.4, 0.0, L * 0.4):
        m.box((x, 0.17, -1.5), (0.2, 0.34, 1.1), "wood_dk", top=None)
    m.box((0, 0.37, -1.5), (L, 0.07, 1.0), "wood_dk")
    m.box((0, 0.2, -2.02), (L, 0.4, 0.05), "wood_dk")


def b_step_earth(m):            # an earth step faced with wattle and stakes
    L = LEN_WORK
    m.box((0, 0.2, -1.5), (L, 0.4, 1.0), "earth", taper=0.8)
    quad(m, [(-L / 2, 0.0, -2.08), (L / 2, 0.0, -2.08), (L / 2, 0.55, -2.08), (-L / 2, 0.55, -2.08)], "wicker", both=True,
         uvs=[(0, 0), (1, 0), (1, 0.4), (0, 0.4)])
    for k in range(4):
        x = -L / 2 + L * (k + 0.5) / 4
        m.bar((x, 0.0, -2.1), (x, 0.7, -2.1), 0.08, "bark", sides=3)


def b_ladder_in(m):             # a ladder leaned on the palisade's inner face: its top 0.95 toward -x of the origin (the view stands it 0.33 m inside
    # the line, so the top meets the palisade), its foot at +0.3
    for s_ in (1, -1):
        m.bar((-0.95, 2.1, s_ * 0.3), (0.3, 0.0, s_ * 0.3), 0.1, "wood", sides=4, w1=0.08)
    for k in range(6):
        t = (k + 0.7) / 6.6
        m.bar((-0.95 + 1.25 * t, 2.1 * (1 - t), -0.3), (-0.95 + 1.25 * t, 2.1 * (1 - t), 0.3), 0.06, "pale", sides=3)


def b_stakes_bundle(m):         # a sheaf of sharpened stakes tied and leaned: for the next ditch, the next palisade
    rng = np.random.default_rng(41)
    for k in range(6):
        a = 2 * math.pi * k / 6
        r = rng.uniform(0.0, 0.22)
        x, z = r * math.cos(a), r * math.sin(a)
        stake(m, (x + 0.5, 0.0, z), (x + 0.1 + rng.uniform(-0.05, 0.05), 2.0 + rng.uniform(-0.1, 0.15), z * 0.4), 0.13, "wood", 0.3)
    for y in (0.5, 1.2):
        m.bar((0.5 - y * 0.2 - 0.3, y, -0.3), (0.5 - y * 0.2 + 0.3, y, 0.3), 0.04, "rope", sides=3)
        lathe(m, (0.5 - y * 0.2, y, 0.0), [(0.3, -0.04), (0.32, 0.0), (0.3, 0.04)], 7, "rope")


def b_butt(m):                  # a water butt on a stand, a bucket and a dipper by it
    lathe(m, (0, 0.0, 0), [(0.3, 0.3), (0.5, 0.3), (0.6, 0.7), (0.5, 1.1), (0.3, 1.1)], 9, "cask", rep=3)
    lathe(m, (0, 1.1, 0), [(0.5, 0), (0.0, 0.0)], 9, "dark")
    for y in (0.5, 0.95):
        lathe(m, (0, y, 0), [(0.57 if y < 0.8 else 0.52, 0), (0.58 if y < 0.8 else 0.53, 0.06)], 9, "iron")
    for s in (1, -1):
        m.box((0.0, 0.15, s * 0.42), (1.0, 0.3, 0.12), "wood_dk")
    lathe(m, (0.85, 0.0, 0.3), [(0.18, 0), (0.22, 0.28), (0.2, 0.3)], 7, "wood_dk")
    m.bar((0.85, 0.28, 0.3), (1.05, 0.5, 0.45), 0.03, "iron", sides=3)


LIVED = {
    "leaf_rome": b_leaf_rome, "leaf_hellene": b_leaf_hellene, "leaf_punic": b_leaf_punic, "leaf_tribal": b_leaf_tribal,
    "leaf_euro": b_leaf_euro, "leaf_pirate": b_leaf_pirate, "leaf_native": b_leaf_native, "leaf_burnt": b_leaf_burnt,
    "gate_wreck": b_gate_wreck, "gate_flames": b_gate_flames,
    "top_rome": b_top_rome, "top_euro": b_top_euro, "top_band": b_top_band, "top_tribal": b_top_tribal, "top_pirate": b_top_pirate,
    "top_native": b_top_native,
    "step_plank": b_step_plank, "step_earth": b_step_earth, "ladder_in": b_ladder_in, "stakes_bundle": b_stakes_bundle, "butt": b_butt,
}


SIEGE = {
    "siege_mantlet": b_siege_mantlet, "siege_mantlet_b": b_siege_mantlet_b, "siege_mantlet_wreck": b_siege_mantlet_wreck,
    "siege_ladder": b_siege_ladder, "siege_ladder_long": b_siege_ladder_long, "siege_ladders": b_siege_ladders,
    "siege_ladders_wreck": b_siege_ladders_wreck,
    "siege_pole": b_siege_pole, "siege_pole_long": b_siege_pole_long, "siege_poles": b_siege_poles, "siege_poles_wreck": b_siege_poles_wreck,
    "siege_ram": b_siege_ram, "siege_ram_wreck": b_siege_ram_wreck,
    "siege_tower_base": b_siege_tower_base, "siege_tower_storey": b_siege_tower_storey, "siege_tower_top": b_siege_tower_top,
    "siege_tower_bridge": b_siege_tower_bridge, "siege_tower_wreck": b_siege_tower_wreck,
    "siege_wagon": b_siege_wagon, "siege_wagon_wreck": b_siege_wagon_wreck, "siege_horse": b_siege_horse,
}


PIECES = {
    "work_rome": b_work_rome, "work_wattle": b_work_wattle, "work_euro": b_work_euro, "work_pirate": b_work_pirate,
    "work_native": b_work_native, "work_burnt": b_work_burnt,
    "work_rome_lo": b_work_rome_lo, "work_wattle_lo": b_work_wattle_lo, "work_euro_lo": b_work_euro_lo, "work_pirate_lo": b_work_pirate_lo,
    "work_native_lo": b_work_native_lo, "work_burnt_lo": b_work_burnt_lo,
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
PIECES.update(SIEGE)
PIECES.update(LIVED)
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
# (2026-11-20) the gate's leaves and lintel, the firing step, the lived-in dressing: per theme
for _k, (_leaf, _top, _step) in {"rome": ("leaf_rome", "top_rome", "step_plank"), "hellene": ("leaf_hellene", "top_band", "step_earth"),
                                 "punic": ("leaf_punic", "top_band", "step_earth"), "tribal": ("leaf_tribal", "top_tribal", "step_earth"),
                                 "euro": ("leaf_euro", "top_euro", "step_plank"), "pirate": ("leaf_pirate", "top_pirate", "step_plank"),
                                 "native": ("leaf_native", "top_native", "")}.items():
    THEMES[_k].update({"leaf": _leaf, "top": _top, "step": _step, "leaf_burnt": "leaf_burnt", "wreck": "gate_wreck", "flames": "gate_flames",
                       "ladder": "ladder_in", "bundle": "stakes_bundle", "butt": "butt"})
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
    put("earth", mottle((0.34, 0.28, 0.20), 0.16, 8))
    tf = mottle((0.31, 0.37, 0.20), 0.2, 8)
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
        json.dump({"themes": THEMES, "factions": FACTIONS, "len_work": LEN_WORK, "leaf_l": LEAF_L, "len_gate": LEN_GATE}, f)
    tot = 0
    for k in only:
        info = export(k, out)
        tot += info["tris"]
        print("CAMP3D %s tris=%d verts=%d box=%s" % (k, info["tris"], info["verts"], info["box"]))
    print("CAMP3D total tris=%d" % tot)


if __name__ == "__main__":   # (export_town.py loads this file as a module for its mesh class and helpers)
    main()
