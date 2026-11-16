"""The towns' buildings, walls' dressing and accessories as painted models for the 3D battle view (2026-11-15, the Spanish pilot;
docs/design/art_pipeline.md "Town models"). Runs inside Blender for its mathutils; loads export_camp.py as a module for the mesh
class M and its helpers, with its own swatch atlas (town3d_albedo.png: 8 x 8 swatches of 128 px, painted as a miniature is: a base
coat, a dark wash in the joints, a dry-brushed edge) and the kit's mask classes, so the culture's palette colours the roofs, the
plaster and the accents as it does the old kit's pieces.

The frame is the kit's 3D frame (game/kit3d.gd): x the piece's right, y up, the street front at -z, metres, the ground y 0, the
footprint's middle at the origin. Per vertex: the atlas uv; UV2.x the mask class (1.0 none: times the culture's stone tint / 0.7
roof / 0.4 plaster / 0.1 accent); UV2.y the baked occlusion.

    ~/.local/bin/blender -b --factory-startup -P tools/battlekit/export_town.py -- [--out DIR] [--only a,b]
    godot --headless --path . --script res://tools/battlekit/town3d_res.gd [-- --frames=DIR]
"""
import bpy
import importlib.util
import json
import math
import os
import sys

import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
_sp = importlib.util.spec_from_file_location("bk_camp", os.path.join(HERE, "export_camp.py"))
C = importlib.util.module_from_spec(_sp)
_sp.loader.exec_module(C)
M, lerp, clamp, quad, tri, lathe, slab, put = C.M, C.lerp, C.clamp, C.quad, C.tri, C.lathe, C.slab, C.put

COLS, RWS, SW = 8, 8, 128
ROOF, PLASTER, ACCENT, NONE = 0.7, 0.4, 0.1, 1.0
# swatch -> its mask class (the palette's part); the grey swatches are painted about 0.85 so the palette colour comes through whole
REGS = [
    ("plaster", PLASTER), ("plaster_old", PLASTER), ("tile", ROOF), ("tile_ridge", ROOF), ("azotea", NONE), ("stone", NONE),
    ("stone_rough", NONE), ("stone_dk", NONE),
    ("brick", NONE), ("adobe", NONE), ("cobble", NONE), ("wood", NONE), ("wood_dk", NONE), ("wood_grey", NONE), ("door", NONE),
    ("door_p", ACCENT),
    ("window", NONE), ("grille", NONE), ("shutter", ACCENT), ("dark", NONE), ("iron", NONE), ("thatch", NONE), ("canvas", NONE),
    ("awning", ACCENT),
    ("white", NONE), ("earth", NONE), ("rope", NONE), ("cask", NONE), ("clay", NONE), ("vine", NONE), ("bloom", NONE), ("gold", NONE),
    ("bronze", NONE), ("sack", NONE), ("water", NONE), ("floor", NONE), ("coral", NONE), ("render", NONE), ("arch", NONE), ("trim", ACCENT),
    # plants (2026-11-16; the swatches with a cut-out shape carry it in the atlas's alpha: game/plant3d.gdshader)
    ("canopy", NONE), ("canopy_dk", NONE), ("canopy_olive", NONE), ("canopy_pine", NONE), ("frond", NONE), ("banana", NONE), ("blade", NONE),
    ("reed", NONE),
    ("maize", NONE), ("bark", NONE), ("palmbark", NONE), ("agave", NONE),
    # landmarks (2026-11-16): bare rock (a crag, a reef), turf on a made slope
    ("rock", NONE), ("turf", NONE),
    # the other nations' towns (2026-11-16): wooden shingles, slate, a timber frame with its limewashed panels, a leaded casement
    ("shingle", NONE), ("slate", NONE), ("halftimber", NONE), ("casement", NONE),
]
REG = {n: i for i, (n, _c) in enumerate(REGS)}
CLASS = {n: c for n, c in REGS}
# the size in metres one swatch covers where it is laid by the metre (fill): width, height
SIZE = {"tile": (1.2, 1.5), "stone": (2.0, 1.6), "stone_rough": (2.0, 2.0), "stone_dk": (2.0, 1.6), "brick": (2.4, 2.0), "shingle": (1.6, 1.5), "slate": (1.5, 1.5), "halftimber": (2.4, 2.8), "adobe": (1.6, 1.2),
        "cobble": (2.0, 2.0), "wood": (2.4, 1.2), "wood_dk": (2.4, 1.2), "wood_grey": (2.4, 1.2), "thatch": (1.6, 1.6), "floor": (1.6, 1.6),
        "coral": (2.4, 1.8), "render": (3.0, 3.0), "plaster": (3.0, 3.0), "plaster_old": (3.0, 3.0), "azotea": (3.0, 3.0), "earth": (3.0, 3.0),
        "white": (2.0, 2.0), "rock": (3.0, 3.0), "turf": (3.0, 3.0), "canvas": (1.5, 1.5), "awning": (1.0, 1.0), "trim": (2.0, 2.0), "vine": (1.4, 1.4), "bloom": (1.2, 1.2)}
# swatches with no pattern to keep in step: each cell takes a random window of the swatch, so a long wall shows no repeat
LOOSE = {"plaster", "plaster_old", "azotea", "earth", "render", "white", "vine", "bloom", "trim", "rock", "turf"}

# the camp's mesh class reads these module globals when it places a corner in the atlas
C.COLS, C.RWS, C.REG = COLS, RWS, REG
_v0 = M.v


def _v(self, pos, reg, u, w, mask=None):
    return _v0(self, pos, reg, u, w, CLASS[reg] if mask is None or mask == 1.0 else mask)


M.v = _v


# ---------------------------------------------------------------------------------------------------------------------------------
# laying a swatch by the metre on any flat face
def _clip(poly, a, b, c):
    """A convex polygon of (s, t) cut to the half plane a * s + b * t <= c."""
    out = []
    n = len(poly)
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]
        dp, dq = a * p[0] + b * p[1] - c, a * q[0] + b * q[1] - c
        if dp <= 1e-9:
            out.append(p)
        if (dp < -1e-9 and dq > 1e-9) or (dp > 1e-9 and dq < -1e-9):
            t = dp / (dp - dq)
            out.append((p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t))
    return out


def fill(m, pts, reg, out=None, size=None, org=None, udir=None, mask=None):
    """A flat convex face of 3D points covered with the swatch laid by the metre: `size` (w, h) metres a swatch, u along `udir`
    (default the first edge), v across it in the face, from `org` (default the first point). The face is cut along the swatch's
    grid so the pattern runs unbroken; a LOOSE swatch takes a random window a cell. `out` a point the face looks away from."""
    P = [Vector(q) for q in pts]
    P = [q for k, q in enumerate(P) if (q - P[k - 1]).length > 1e-6]
    if len(P) < 3:
        return
    o = Vector(org) if org is not None else P[0]
    nrm = None
    for k in range(1, len(P) - 1):
        nn = (P[k] - P[0]).cross(P[k + 1] - P[0])
        if nn.length > 1e-9:
            nrm = nn.normalized()
            break
    if nrm is None:
        return
    U = Vector(udir) if udir is not None else (P[1] - P[0])
    U = (U - nrm * U.dot(nrm)).normalized()
    Vv = nrm.cross(U).normalized()
    if Vv.y < -1e-6:   # (v runs up a wall and up a roof's slope: a swatch's top is its v 1)
        Vv = -Vv
    cen = sum(P, Vector((0, 0, 0))) / len(P)
    want = nrm if out is None or nrm.dot(cen - Vector(out)) >= 0 else -nrm   # the side the face shows
    sw, sh = size or SIZE.get(reg, (2.0, 2.0))
    st = [((q - o).dot(U), (q - o).dot(Vv)) for q in P]
    s0, s1 = min(q[0] for q in st), max(q[0] for q in st)
    t0, t1 = min(q[1] for q in st), max(q[1] for q in st)
    loose = reg in LOOSE
    rng = np.random.default_rng(C._seed([tuple(q) for q in P])) if loose else None
    for i in range(int(math.floor(s0 / sw + 1e-6)), int(math.ceil(s1 / sw - 1e-6))):
        for j in range(int(math.floor(t0 / sh + 1e-6)), int(math.ceil(t1 / sh - 1e-6))):
            cell = _clip(_clip(_clip(_clip(st, -1, 0, -i * sw), 1, 0, (i + 1) * sw), 0, -1, -j * sh), 0, 1, (j + 1) * sh)
            cell = [q for k, q in enumerate(cell) if abs(q[0] - cell[k - 1][0]) + abs(q[1] - cell[k - 1][1]) > 1e-6]
            if len(cell) < 3:
                continue
            if loose:
                k0, k1 = rng.uniform(0, 0.5), rng.uniform(0, 0.5)
                uvf = lambda s, t: (k0 + 0.5 * (s / sw - i), k1 + 0.5 * (t / sh - j))
            else:
                uvf = lambda s, t: (s / sw - i, t / sh - j)
            ids = [m.v(o + U * s + Vv * t, reg, *[clamp(c, 0.0, 1.0) for c in uvf(s, t)], mask) for s, t in cell]
            nn = Vector((0, 0, 0))   # (the polygon's own normal, over all its corners: a sliver's first corner may be flat)
            for k in range(1, len(ids) - 1):
                nn += (m.p[ids[k]] - m.p[ids[0]]).cross(m.p[ids[k + 1]] - m.p[ids[0]])
            if nn.dot(want) < 0:
                ids = ids[::-1]
            for k in range(1, len(ids) - 1):
                m.tri(ids[0], ids[k], ids[k + 1])


def wall(m, a, b, y0, y1, reg="plaster", out=(0, 3, 0), size=None, mask=None):
    """An upright wall from the ground point a to b (x, z), y0 to y1, the swatch laid by the metre level along it."""
    fill(m, [(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], y1, b[1]), (a[0], y1, a[1])], reg, out=out, size=size, mask=mask)


def flat(m, x0, x1, z0, z1, y, reg, up=True, size=None):
    """A level face (a floor, a roof deck), facing up or down."""
    fill(m, [(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], reg, out=((x0 + x1) / 2, y - (1 if up else -1), (z0 + z1) / 2), size=size,
         udir=(1, 0, 0))


def block(m, x0, x1, y0, y1, z0, z1, reg, top=None, size=None, bottom=False):
    """A box with the swatch laid by the metre on its faces; `top` its top's swatch."""
    ctr = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    wall(m, (x0, z0), (x1, z0), y0, y1, reg, ctr, size)
    wall(m, (x1, z1), (x0, z1), y0, y1, reg, ctr, size)
    wall(m, (x0, z1), (x0, z0), y0, y1, reg, ctr, size)
    wall(m, (x1, z0), (x1, z1), y0, y1, reg, ctr, size)
    flat(m, x0, x1, z0, z1, y1, top or reg, True, size)
    if bottom:
        flat(m, x0, x1, z0, z1, y0, reg, False, size)


def decal(m, ctr, w, h, face, reg, lift=0.04, mask=None):
    """An upright swatch (a door, a window) w x h centred at ctr on a wall whose outward normal is `face` (x, z), set a little proud."""
    n = Vector((face[0], 0.0, face[1])).normalized()
    r = Vector((0, 1, 0)).cross(n).normalized()   # the viewer's right, looking at the wall from outside, is -r
    c = Vector(ctr) + n * lift
    p = [c + r * (w / 2) - Vector((0, h / 2, 0)), c - r * (w / 2) - Vector((0, h / 2, 0)), c - r * (w / 2) + Vector((0, h / 2, 0)),
         c + r * (w / 2) + Vector((0, h / 2, 0))]
    m.face(p, reg, mask, out=c - n)


def box(m, x0, x1, y0, y1, z0, z1, reg, mask=None):
    """A small box with the whole swatch on each face (a sill, a beam end, a step)."""
    m.box(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0), reg, CLASS[reg] if mask is None else mask)
    # (the camp's box leaves the bottom open: add it, a beam end or a balcony's floor is seen from below)
    m.face([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], reg, mask, out=((x0 + x1) / 2, y0 + 1.0, (z0 + z1) / 2))


# ---------------------------------------------------------------------------------------------------------------------------------
# roofs
def roof_hip(m, x0, x1, z0, z1, y, rise, eave=0.45, reg="tile", ridge_reg="tile_ridge", along="x", fascia="wood_dk"):
    """A hipped tile roof over the box x0..x1, z0..z1 at the wall top y: the eaves out `eave`, the ridge along x (or z), caps on the
    ridge and the hips, a fascia under the eaves' edge."""
    ex0, ex1, ez0, ez1 = x0 - eave, x1 + eave, z0 - eave, z1 + eave
    ye = y - eave * 0.35
    w, d = ex1 - ex0, ez1 - ez0
    if along == "x":
        half = d / 2
        r0, r1 = (ex0 + min(half, w / 2), y + rise, (ez0 + ez1) / 2), (ex1 - min(half, w / 2), y + rise, (ez0 + ez1) / 2)
    else:
        half = w / 2
        r0, r1 = ((ex0 + ex1) / 2, y + rise, ez0 + min(half, d / 2)), ((ex0 + ex1) / 2, y + rise, ez1 - min(half, d / 2))
    c = [(ex0, ye, ez0), (ex1, ye, ez0), (ex1, ye, ez1), (ex0, ye, ez1)]
    below = ((ex0 + ex1) / 2, y - 3.0, (ez0 + ez1) / 2)
    if along == "x":
        faces = [([c[0], c[1], r1, r0], (1, 0, 0)), ([c[2], c[3], r0, r1], (-1, 0, 0)), ([c[3], c[0], r0], (0, 0, -1)), ([c[1], c[2], r1], (0, 0, 1))]
    else:
        faces = [([c[0], c[1], r0], (1, 0, 0)), ([c[2], c[3], r1], (-1, 0, 0)), ([c[3], c[0], r0, r1], (0, 0, -1)), ([c[1], c[2], r1, r0], (0, 0, 1))]
    for pts, ud in faces:
        fill(m, pts, reg, out=below, udir=ud, org=pts[0])
    m.bar(r0, r1, 0.3, ridge_reg, CLASS[ridge_reg], sides=5)
    for k, cc in enumerate(c):
        rr = r0 if (k in (0, 3) if along == "x" else k in (0, 1)) else r1
        m.bar(cc, rr, 0.26, ridge_reg, CLASS[ridge_reg], sides=4, w1=0.24)
    for k in range(4):   # the eaves' edge and their underside
        a, b = c[k], c[(k + 1) % 4]
        m.face([(a[0], a[1] - 0.14, a[2]), (b[0], b[1] - 0.14, b[2]), b, a], fascia, out=below)
    fill(m, [(ex0, ye - 0.14, ez0), (ex1, ye - 0.14, ez0), (ex1, ye - 0.14, ez1), (ex0, ye - 0.14, ez1)], "wood_dk",
         out=((ex0 + ex1) / 2, y + 5.0, (ez0 + ez1) / 2), udir=(1, 0, 0))


def roof_gable(m, x0, x1, z0, z1, y, rise, eave=0.45, verge=0.3, reg="tile", ridge_reg="tile_ridge", along="x", gable="plaster", fascia="wood_dk"):
    """A pitched tile roof, its ridge along x (the gables on the x ends) or along z, the gable walls filled in `gable`."""
    below = ((x0 + x1) / 2, y - 3.0, (z0 + z1) / 2)
    if along == "x":
        zc = (z0 + z1) / 2
        ye = y - eave * rise / max((z1 - z0) / 2, 0.01)
        a0, a1 = x0 - verge, x1 + verge
        fill(m, [(a0, ye, z0 - eave), (a1, ye, z0 - eave), (a1, y + rise, zc), (a0, y + rise, zc)], reg, out=below, udir=(1, 0, 0))
        fill(m, [(a1, ye, z1 + eave), (a0, ye, z1 + eave), (a0, y + rise, zc), (a1, y + rise, zc)], reg, out=below, udir=(-1, 0, 0))
        m.bar((a0, y + rise + 0.03, zc), (a1, y + rise + 0.03, zc), 0.3, ridge_reg, CLASS[ridge_reg], sides=5)
        for xx, o in ((x0, x0 + 1.0), (x1, x1 - 1.0)):
            fill(m, [(xx, y, z0), (xx, y, z1), (xx, y + rise, zc)], gable, out=(o, y, zc), udir=(0, 0, 1))
        for zz, s in ((z0 - eave, -1), (z1 + eave, 1)):
            m.face([(a0, ye - 0.14, zz), (a1, ye - 0.14, zz), (a1, ye, zz), (a0, ye, zz)], fascia, out=below)
        for xx in (a0, a1):   # the verge boards
            m.bar((xx, ye - 0.05, z0 - eave), (xx, y + rise - 0.03, zc), 0.14, fascia, sides=4)
            m.bar((xx, ye - 0.05, z1 + eave), (xx, y + rise - 0.03, zc), 0.14, fascia, sides=4)
    else:
        xc = (x0 + x1) / 2
        ye = y - eave * rise / max((x1 - x0) / 2, 0.01)
        a0, a1 = z0 - verge, z1 + verge
        fill(m, [(x0 - eave, ye, a1), (x0 - eave, ye, a0), (xc, y + rise, a0), (xc, y + rise, a1)], reg, out=below, udir=(0, 0, -1))
        fill(m, [(x1 + eave, ye, a0), (x1 + eave, ye, a1), (xc, y + rise, a1), (xc, y + rise, a0)], reg, out=below, udir=(0, 0, 1))
        m.bar((xc, y + rise + 0.03, a0), (xc, y + rise + 0.03, a1), 0.3, ridge_reg, CLASS[ridge_reg], sides=5)
        for zz, o in ((z0, z0 + 1.0), (z1, z1 - 1.0)):
            fill(m, [(x0, y, zz), (x1, y, zz), (xc, y + rise, zz)], gable, out=(xc, y, o), udir=(1, 0, 0))
        for xx in (x0 - eave, x1 + eave):
            m.face([(xx, ye - 0.14, a0), (xx, ye - 0.14, a1), (xx, ye, a1), (xx, ye, a0)], fascia, out=below)
        for zz in (a0, a1):
            m.bar((x0 - eave, ye - 0.05, zz), (xc, y + rise - 0.03, zz), 0.14, fascia, sides=4)
            m.bar((x1 + eave, ye - 0.05, zz), (xc, y + rise - 0.03, zz), 0.14, fascia, sides=4)


# ---------------------------------------------------------------------------------------------------------------------------------
# what stands on and against a wall
FRONT, BACK, LEFT, RIGHT = (0, -1), (0, 1), (-1, 0), (1, 0)


def _on(face, along, y, off=0.0, at=0.0):
    """A point on a wall: `face` its outward normal (x, z), `at` the wall's distance from the middle, `along` the place along it."""
    if face[0] == 0:
        return (along, y, face[1] * (at + off))
    return (face[0] * (at + off), y, along)


def box_on(m, face, at, along, y0, y1, hw, depth, reg, off=0.0):
    """A box against a wall: centred at `along`, reaching hw each way along the wall and `depth` out from it (from `off`)."""
    if face[0] == 0:
        za, zb = face[1] * (at + off), face[1] * (at + off + depth)
        box(m, along - hw, along + hw, y0, y1, min(za, zb), max(za, zb), reg)
    else:
        xa, xb = face[0] * (at + off), face[0] * (at + off + depth)
        box(m, min(xa, xb), max(xa, xb), y0, y1, along - hw, along + hw, reg)


def window(m, face, at, along, y, w=0.9, h=1.3, kind="grille"):
    """A window in a wall: "grille" the turned wooden bars of a Spanish reja standing proud of the wall on a limewashed sill,
    "shutter" an opening between two open shutters in the accent colour, "plain" a framed opening, "dark" a bare hole."""
    c = _on(face, along, y, 0.0, at)
    if kind == "grille":
        decal(m, c, w, h, face, "window", 0.03)
        decal(m, c, w + 0.04, h + 0.04, face, "grille", 0.22)
        n = Vector((face[0], 0, face[1]))
        r = Vector((0, 1, 0)).cross(n)
        for sgn in (-1, 1):
            p0 = Vector(c) + r * (sgn * (w / 2 + 0.02)) + n * 0.02
            p1 = p0 + n * 0.2
            m.face([p0 - Vector((0, h / 2, 0)), p1 - Vector((0, h / 2, 0)), p1 + Vector((0, h / 2, 0)), p0 + Vector((0, h / 2, 0))], "grille",
                   out=Vector(c))
        box_on(m, face, at, along, y - h / 2 - 0.16, y - h / 2 - 0.02, w / 2 + 0.1, 0.3, "white")
        box_on(m, face, at, along, y + h / 2 + 0.02, y + h / 2 + 0.14, w / 2 + 0.12, 0.34, "wood_dk")
        return
    decal(m, c, w, h, face, "dark" if kind == "dark" else "window", 0.03)
    if kind == "shutter":
        n = Vector((face[0], 0, face[1]))
        r = Vector((0, 1, 0)).cross(n)
        for sgn in (-1, 1):
            sc = Vector(c) + r * (sgn * (w * 0.75 + 0.03))
            decal(m, tuple(sc), w / 2, h, face, "shutter", 0.06)
    if kind != "dark":
        box_on(m, face, at, along, y - h / 2 - 0.12, y - h / 2, w / 2 + 0.1, 0.12, "white")


def door(m, face, at, along, w=1.5, h=2.5, reg="door", surround="white", step=True, arch=False):
    """A door in a wall with its surround standing proud (stone or limewash), a step before it."""
    decal(m, _on(face, along, h / 2, 0.0, at), w, h, face, reg, 0.04)
    if surround:
        for sgn in (-1, 1):
            box_on(m, face, at, along + sgn * (w / 2 + 0.14), 0.0, h + 0.05, 0.14, 0.1, surround)
        box_on(m, face, at, along, h + 0.02, h + 0.3, w / 2 + 0.32, 0.14, surround)
        if arch:
            box_on(m, face, at, along, h + 0.3, h + 0.48, w / 2 + 0.16, 0.1, surround)
    if step:
        box_on(m, face, at, along, -0.3, 0.14, w / 2 + 0.3, 0.5, "stone")


def balcony(m, face, at, a0, a1, y, depth=0.95, roofed=False, rail="wood_dk"):
    """A wooden balcony along a wall from a0 to a1 at the floor height y: beam ends under it, a floor, a rail on turned balusters,
    `roofed` posts and a little tile pent roof over it."""
    mid, hw = (a0 + a1) / 2, (a1 - a0) / 2
    box_on(m, face, at, mid, y - 0.1, y, hw, depth, "wood")
    n = int((a1 - a0) / 0.9) + 1
    for k in range(n):
        box_on(m, face, at, a0 + 0.12 + (a1 - a0 - 0.24) * k / max(n - 1, 1), y - 0.3, y - 0.1, 0.07, depth * 0.9, "wood_dk")
    P = lambda al, yy, off: Vector(_on(face, al, yy, off, at))
    top = y + 0.95
    m.bar(P(a0, top, depth), P(a1, top, depth), 0.09, rail, sides=4)
    m.bar(P(a0, top, 0.0), P(a0, top, depth), 0.09, rail, sides=4)
    m.bar(P(a1, top, 0.0), P(a1, top, depth), 0.09, rail, sides=4)
    nb = int((a1 - a0) / 0.28)
    for k in range(nb + 1):
        al = a0 + (a1 - a0) * k / nb
        m.bar(P(al, y, depth), P(al, top, depth), 0.05, rail, sides=3)
    for al in (a0, a1):
        for k in (1, 2):
            m.bar(P(al, y, depth * k / 3), P(al, top, depth * k / 3), 0.05, rail, sides=3)
    if roofed:
        ry = y + 2.25
        for al in (a0, a1, mid):
            m.bar(P(al, top, depth), P(al, ry, depth), 0.09, rail, sides=4)
        e0, e1 = P(a0 - 0.15, ry - 0.05, depth + 0.25), P(a1 + 0.15, ry - 0.05, depth + 0.25)
        w0, w1 = P(a0 - 0.15, ry + 0.45, 0.0), P(a1 + 0.15, ry + 0.45, 0.0)
        ud = (e1 - e0).normalized()
        fill(m, [e0, e1, w1, w0], "tile", out=P(mid, y, depth / 2), udir=tuple(ud))
        m.face([e0 - Vector((0, 0.1, 0)), e1 - Vector((0, 0.1, 0)), e1, e0], "wood_dk", out=P(mid, y, 0.0))
        fill(m, [e0 - Vector((0, 0.1, 0)), e1 - Vector((0, 0.1, 0)), w1 - Vector((0, 0.1, 0)), w0 - Vector((0, 0.1, 0))], "wood_dk",
             out=P(mid, ry + 3.0, depth / 2), udir=tuple(ud))


def vine(m, face, at, a0, a1, y0, y1, seed=1, bloom=True):
    """A climber on a wall (bougainvillea): ragged patches of leaf, some in flower, a little proud of the wall."""
    rng = np.random.default_rng(seed)
    n = Vector((face[0], 0, face[1]))
    r = Vector((0, 1, 0)).cross(n)
    k = int((a1 - a0) * (y1 - y0) / 0.9) + 3
    for i in range(k):
        t = rng.uniform(0, 1)
        al = lerp(a0, a1, rng.uniform(0, 1))
        yy = lerp(y0, y1, t ** 0.7)
        s = rng.uniform(0.45, 0.9) * (1.0 - 0.3 * t)
        c = Vector(_on(face, al, yy, 0.05 + 0.05 * rng.uniform(), at))
        ang = rng.uniform(0, math.pi)
        reg = "bloom" if bloom and rng.uniform() < 0.4 and t > 0.25 else "vine"
        pts = [c + (r * math.cos(ang + q * math.pi / 2.5) + Vector((0, 1, 0)) * math.sin(ang + q * math.pi / 2.5)) * s * (0.75 + 0.25 * ((q * 7 + i) % 3) / 2)
               for q in range(5)]
        ids = [m.v(q, reg, 0.5 + 0.45 * math.cos(j * 1.2566), 0.5 + 0.45 * math.sin(j * 1.2566)) for j, q in enumerate(pts)]
        if (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]]).dot(n) < 0:
            ids = ids[::-1]
        for j in range(1, 4):
            m.tri(ids[0], ids[j], ids[j + 1])
    m.chain([_on(face, (a0 + a1) / 2 + 0.2, 0.0, 0.05, at), _on(face, (a0 + a1) / 2 - 0.1, (y0 + y1) * 0.35, 0.06, at),
             _on(face, (a0 + a1) / 2 + 0.15, y0 + 0.2, 0.06, at)], 0.09, "wood_dk", sides=3, w1=0.04)


def pot(m, at, r=0.26, h=0.55, plant=True):
    """A clay jar by a door, something green in it."""
    lathe(m, at, [(r * 0.6, 0.0), (r, h * 0.45), (r * 0.8, h * 0.85), (r * 0.9, h)], 7, "clay")
    if plant:
        lathe(m, (at[0], at[1] + h, at[2]), [(r * 0.8, 0.0), (r * 1.5, 0.3), (r * 0.9, 0.62), (0.0, 0.8)], 6, "vine")
    else:
        lathe(m, (at[0], at[1] + h, at[2]), [(r * 0.9, 0.0), (0.0, -0.04)], 7, "dark")


def spout(m, face, at, along, y, ln=0.55):
    """A clay water spout through a parapet (a flat roof's drain)."""
    a = Vector(_on(face, along, y, -0.05, at))
    b = Vector(_on(face, along, y - 0.08, ln, at))
    m.bar(a, b, 0.13, "clay", sides=4, w1=0.1)


SKIRT = 1.2   # the foot goes this far on down into the board (a house on a slope never floats)


def shell(m, x0, x1, z0, z1, h, reg="plaster", dado="trim", dado_h=0.85, cornice="white", y0=0.0):
    """A house's four walls from the ground to h: plaster laid by the metre, a painted dado, a limewashed cornice under the eaves."""
    ctr = ((x0 + x1) / 2, h / 2, (z0 + z1) / 2)
    cs = [((x0, z0), (x1, z0)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0)), ((x1, z0), (x1, z1))]
    for a, b in cs:
        wall(m, a, b, y0 - (SKIRT if y0 == 0.0 else 0.0), h, reg, ctr)
    e = 0.035
    if dado and y0 == 0.0:
        for a, b in [((x0 - e, z0 - e), (x1 + e, z0 - e)), ((x1 + e, z1 + e), (x0 - e, z1 + e)), ((x0 - e, z1 + e), (x0 - e, z0 - e)),
                     ((x1 + e, z0 - e), (x1 + e, z1 + e))]:
            wall(m, a, b, -SKIRT, dado_h, dado, ctr)
        flat(m, x0 - e, x1 + e, z0 - e, z1 + e, dado_h, dado, True)
    if cornice:
        c = 0.09
        for a, b in [((x0 - c, z0 - c), (x1 + c, z0 - c)), ((x1 + c, z1 + c), (x0 - c, z1 + c)), ((x0 - c, z1 + c), (x0 - c, z0 - c)),
                     ((x1 + c, z0 - c), (x1 + c, z1 + c))]:
            wall(m, a, b, h - 0.34, h - 0.07, cornice, ctr)
        fill(m, [(x0 - c, h - 0.34, z0 - c), (x1 + c, h - 0.34, z0 - c), (x1 + c, h - 0.34, z1 + c), (x0 - c, h - 0.34, z1 + c)], cornice,
             out=(ctr[0], h + 2.0, ctr[2]), udir=(1, 0, 0))


def parapet(m, x0, x1, z0, z1, y, h=0.7, t=0.3, reg="plaster", cap="white", deck="azotea", finials=True):
    """A flat roof (azotea): its deck, a parapet round it capped in limewash, little finials on the corners."""
    flat(m, x0, x1, z0, z1, y, deck, True)
    ctr = ((x0 + x1) / 2, y, (z0 + z1) / 2)
    for a, b in [((x0, z0), (x1, z0)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0)), ((x1, z0), (x1, z1))]:
        wall(m, a, b, y - 0.05, y + h, reg, ctr)
    xi0, xi1, zi0, zi1 = x0 + t, x1 - t, z0 + t, z1 - t
    for a, b in [((xi0, zi0), (xi1, zi0)), ((xi1, zi1), (xi0, zi1)), ((xi0, zi1), (xi0, zi0)), ((xi1, zi0), (xi1, zi1))]:
        mx, mz = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
        wall(m, a, b, y, y + h, reg, (mx + (mx - ctr[0]) * 5.0, y, mz + (mz - ctr[2]) * 5.0))   # (the inner face looks in)
    c = 0.05
    for (ax0, ax1, az0, az1) in ((x0 - c, x1 + c, z0 - c, z0 + t + c), (x0 - c, x1 + c, z1 - t - c, z1 + c), (x0 - c, x0 + t + c, z0 + t, z1 - t),
                                 (x1 - t - c, x1 + c, z0 + t, z1 - t)):
        box(m, ax0, ax1, y + h, y + h + 0.1, az0, az1, cap)
    if finials:
        for fx, fz in ((x0 + t / 2, z0 + t / 2), (x1 - t / 2, z0 + t / 2), (x1 - t / 2, z1 - t / 2), (x0 + t / 2, z1 - t / 2)):
            lathe(m, (fx, y + h + 0.1, fz), [(0.2, 0.0), (0.2, 0.18), (0.1, 0.3), (0.16, 0.44), (0.0, 0.62)], 5, cap)


# ---------------------------------------------------------------------------------------------------------------------------------
# the Spanish town (new_spain, tierra_firme): limewashed masonry, barrel tile, wooden balconies and window cages, flat azoteas
def casa(m, w, d, storeys=1, roof="hip", seed=0, balc=False, along="x", rise=None, wall_h=None):
    """A town house: w wide on the street (x), d deep. The door and the windows of the front in a row, a reja or shutters at each;
    two storeys take a balcony over the door; a climber or jars by the door as the seed has it."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    h = wall_h or (3.5 if storeys == 1 else 6.3)
    shell(m, x0, x1, z0, z1, h)
    hw, hd = w / 2, d / 2
    bays = max(2, int(w / 2.3))
    xs = [x0 + w * (k + 0.5) / bays for k in range(bays)]
    dk = int(rng.integers(0, bays)) if bays > 2 else int(rng.integers(0, 2))
    kind = "grille" if rng.uniform() < 0.6 else "shutter"
    for k, x in enumerate(xs):
        if k == dk:
            door(m, FRONT, hd, x, 1.5, 2.55, "door" if rng.uniform() < 0.6 else "door_p", arch=storeys > 1)
        else:
            window(m, FRONT, hd, x, 1.75, 0.95, 1.45, kind)
        if storeys > 1:
            if balc and k == dk:
                decal(m, _on(FRONT, x, 3.55 + 1.1, 0.0, hd), 1.2, 2.2, FRONT, "door_p", 0.04)
            else:
                window(m, FRONT, hd, x, 4.65, 0.9, 1.3, "shutter")
    if storeys > 1 and balc:
        b0, b1 = max(x0 + 0.3, xs[dk] - 1.7), min(x1 - 0.3, xs[dk] + 1.7)
        balcony(m, FRONT, hd, b0, b1, 3.5, roofed=rng.uniform() < 0.5)
    for face, half, ln in ((LEFT, hw, d), (RIGHT, hw, d), (BACK, hd, w)):
        n = max(1, int(ln / 3.2))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            if rng.uniform() < 0.75:
                window(m, face, half, al, 1.8, 0.8, 1.2, "shutter" if rng.uniform() < 0.5 else "grille")
            if storeys > 1 and rng.uniform() < 0.8:
                window(m, face, half, al, 4.65, 0.8, 1.2, "shutter")
    if rng.uniform() < 0.5:
        door(m, BACK, hd, rng.uniform(-w / 4, w / 4), 1.1, 2.2, "door", surround=None, step=False)
    if roof == "hip":
        roof_hip(m, x0, x1, z0, z1, h, rise or min(w, d) * 0.3, along=along)
    elif roof == "gable":
        roof_gable(m, x0, x1, z0, z1, h, rise or (d if along == "x" else w) * 0.3, along=along)
    else:
        parapet(m, x0, x1, z0, z1, h)
        for face, half, ln in ((LEFT, hw, d), (RIGHT, hw, d)):
            spout(m, face, half, rng.uniform(-ln / 3, ln / 3), h - 0.05)
    side = LEFT if rng.uniform() < 0.5 else RIGHT
    if rng.uniform() < 0.55:
        vine(m, side, hw, -d / 2 + 0.3, -d / 2 + 0.3 + min(d - 0.6, 3.2), 0.3, h - 0.5, seed=seed + 5)
    if rng.uniform() < 0.7:
        pot(m, (xs[dk] + (1.25 if dk < bays - 1 else -1.25), 0.0, -hd - 0.38))
    if rng.uniform() < 0.4:
        pot(m, (xs[dk] - (1.2 if dk > 0 else -1.6), 0.0, -hd - 0.36), 0.2, 0.45)


def b_house_hip_s(m):
    casa(m, 7.0, 7.0, 1, "hip", seed=3, rise=2.5, wall_h=3.9)


def b_house_hip_m(m):
    casa(m, 9.0, 9.0, 2, "hip", seed=7, balc=True, rise=2.4)


def b_house_gable_s(m):
    casa(m, 8.0, 6.2, 1, "gable", seed=11, rise=2.3, wall_h=3.8)


def b_house_gable_m(m):
    casa(m, 10.0, 7.2, 2, "gable", seed=14, balc=True, rise=2.2)


def b_house_flat_s(m):
    casa(m, 7.6, 6.4, 1, "flat", seed=21, wall_h=3.2)


def b_house_flat_m(m):
    casa(m, 10.6, 7.8, 1, "flat", seed=25, wall_h=3.5)



def b_house_gable_l(m):
    casa(m, 13.0, 8.0, 2, "gable", seed=31, balc=True, rise=2.2)


def spandrel(m, P, arc, e0, e1, spring, top, reg, look):
    """The wall round an arch's head: between the arc's points (along, y), the lines e0 and e1 either side, the spring line and
    `top`; P(along, y) the wall's point; fans from the two upper corners, facing away from `look`."""
    half = len(arc) // 2
    cx = (e0 + e1) / 2
    for corner, pts in (((e0, top), [(e0, spring)] + arc[:half + 1] + [(cx, top)]), ((e1, top), [(cx, top)] + arc[half:] + [(e1, spring)])):
        for k in range(len(pts) - 1):
            tri3 = [corner, pts[k], pts[k + 1]]
            if abs((tri3[1][0] - tri3[0][0]) * (tri3[2][1] - tri3[0][1]) - (tri3[2][0] - tri3[0][0]) * (tri3[1][1] - tri3[0][1])) < 1e-7:
                continue
            ids = [m.v(P(al, yy), reg, 0.1 + 0.5 * (al - e0) / max(e1 - e0, 1e-6), 0.1 + 0.5 * (yy - spring) / max(top - spring, 1e-6)) for al, yy in tri3]
            nn = (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]])
            cen = (m.p[ids[0]] + m.p[ids[1]] + m.p[ids[2]]) / 3
            if nn.dot(cen - Vector(look)) < 0:
                ids = ids[::-1]
            m.tri(*ids)


def arcade(m, face, at, a0, a1, y0, spring, top, n, reg="plaster", t=0.45, pier=0.55, inner="plaster", floor="floor"):
    """An arcade (portales) along a wall line: n round arches on piers from a0 to a1, the screen t thick standing at `at`, its
    face from the spring line up to `top` cut round the arches; the walk behind it floored. The wall behind is the caller's."""
    bay = (a1 - a0) / n
    r = (bay - pier) / 2
    P = lambda al, yy, off: Vector(_on(face, al, yy, off, at))
    outp = P((a0 + a1) / 2, (y0 + top) / 2, -5.0)
    seg = 6
    for k in range(n + 1):   # the piers
        al = a0 + bay * k
        hw = pier / 2 if 0 < k < n else pier / 2
        lo, hi = max(a0, al - hw), min(a1, al + hw)
        if face[0] == 0:
            za, zb = face[1] * (at - t), face[1] * at
            block(m, lo, hi, y0 - (SKIRT if y0 == 0.0 else 0), spring, min(za, zb), max(za, zb), reg, size=(3.0, 3.0))
            box(m, lo - 0.05, hi + 0.05, spring - 0.14, spring, min(za, zb) - 0.05, max(za, zb) + 0.05, "white")
        else:
            xa, xb = face[0] * (at - t), face[0] * at
            block(m, min(xa, xb), max(xa, xb), y0 - (SKIRT if y0 == 0.0 else 0), spring, lo, hi, reg, size=(3.0, 3.0))
            box(m, min(xa, xb) - 0.05, max(xa, xb) + 0.05, spring - 0.14, spring, lo - 0.05, hi + 0.05, "white")
    for k in range(n):       # the arches: the face above each, its soffit, the back
        c = a0 + bay * (k + 0.5)
        arc = [(c - r * math.cos(math.pi * q / seg), spring + r * math.sin(math.pi * q / seg)) for q in range(seg + 1)]
        e0, e1 = a0 + bay * k, a0 + bay * (k + 1)
        for off, look in ((0.0, outp), (-t, P(c, spring, 5.0))):
            spandrel(m, lambda al, yy, off=off: P(al, yy, off), arc, e0, e1, spring, top, reg, look)
        for q in range(seg):
            (u0, v0), (u1, v1) = arc[q], arc[q + 1]
            m.face([P(u0, v0, 0.0), P(u1, v1, 0.0), P(u1, v1, -t), P(u0, v0, -t)], "white", out=P(c, spring + r + 3.0, -t / 2))
    # the top of the screen and the walk's floor
    if face[0] == 0:
        za, zb = face[1] * (at - t), face[1] * at
        flat(m, a0, a1, min(za, zb), max(za, zb), top, reg, True)
    else:
        xa, xb = face[0] * (at - t), face[0] * at
        flat(m, min(xa, xb), max(xa, xb), a0, a1, top, reg, True)


def flag(m, at, h=4.0, w=1.6, hg=1.0, reg="trim"):
    """A staff and a flag in the accent colour (flying toward -x)."""
    C.banner(m, at, h, w, hg, reg=reg, mask=ACCENT, pole="wood_dk", fin="gold", tails=0)


def b_governor(m):              # the governor's house: an arcade on the plaza, a gallery over it, a flat roof behind a parapet, the arms over the door
    w, d, h = 19.0, 13.0, 7.0
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2 + 2.6, d / 2
    shell(m, x0, x1, z0, z1, h)
    # the arcade stands 2.6 m before the front wall; its roof is the gallery's floor
    fz = -z0
    arcade(m, FRONT, d / 2, x0, x1, 0.0, 2.5, 3.55, 7)
    flat(m, x0, x1, -d / 2, z0, 0.12, "floor", True)
    flat(m, x0, x1, -d / 2, z0, 3.55, "floor", True)
    flat(m, x0, x1, -d / 2 + 0.45, z0, 3.42, "wood_dk", False)
    for k in range(8):
        x = x0 + 0.3 + (w - 0.6) * k / 7
        box(m, x - 0.09, x + 0.09, 3.24, 3.42, -d / 2 + 0.45, z0, "wood_dk")
    for sgn in (-1, 1):   # the arcade's ends
        wall(m, (sgn * w / 2, -d / 2), (sgn * w / 2, z0), -SKIRT, 3.55, "plaster", (0, 2, -d / 2 + 1.3))
    # the gallery: posts, a rail, a tile pent roof against the wall
    P = lambda x, y, off: Vector((x, y, -d / 2 + off))
    for k in range(8):
        x = x0 + 0.2 + (w - 0.4) * k / 7
        m.bar(P(x, 3.55, 0.2), P(x, 6.0, 0.2), 0.16, "wood_dk", sides=4)
    m.bar(P(x0 + 0.2, 4.5, 0.2), P(x1 - 0.2, 4.5, 0.2), 0.1, "wood_dk", sides=4)
    nb = int(w / 0.35)
    for k in range(nb + 1):
        x = x0 + 0.2 + (w - 0.4) * k / nb
        m.bar(P(x, 3.55, 0.2), P(x, 4.5, 0.2), 0.05, "wood_dk", sides=3)
    e0, e1 = P(x0 - 0.2, 5.95, -0.25), P(x1 + 0.2, 5.95, -0.25)
    w0, w1 = Vector((x0 - 0.2, 6.75, z0)), Vector((x1 + 0.2, 6.75, z0))
    fill(m, [e0, e1, w1, w0], "tile", out=(0, 3, -d / 2 + 1.3), udir=(1, 0, 0))
    m.face([e0 - Vector((0, 0.12, 0)), e1 - Vector((0, 0.12, 0)), e1, e0], "wood_dk", out=(0, 5, 0))
    fill(m, [e0 - Vector((0, 0.1, 0)), e1 - Vector((0, 0.1, 0)), w1 - Vector((0, 0.1, 0)), w0 - Vector((0, 0.1, 0))], "wood_dk", out=(0, 12, -d / 2 + 1.3),
         udir=(1, 0, 0))
    # the front wall behind: the great door, windows, doors onto the gallery
    xs = [x0 + w * (k + 0.5) / 7 for k in range(7)]
    for k, x in enumerate(xs):
        if k == 3:
            door(m, FRONT, -z0, x, 2.0, 3.0, "door", surround="stone", arch=True)
        else:
            window(m, FRONT, -z0, x, 1.8, 1.0, 1.5, "grille")
        decal(m, (x, 4.7, z0), 1.15, 2.2, FRONT, "door_p", 0.04)
    # the arms over the middle arch, the flag on the roof
    box(m, -0.55, 0.55, 3.75, 4.95, -d / 2 - 0.08, -d / 2 + 0.02, "stone")
    lathe(m, (0.0, 4.35, -d / 2 - 0.1), [(0.0, -0.3), (0.3, -0.1), (0.3, 0.2), (0.0, 0.3)], 6, "gold", sx=1.0, sz=0.2)
    parapet(m, x0, x1, z0, z1, h, h=0.8)
    for face, half, ln in ((LEFT, w / 2, d), (RIGHT, w / 2, d), (BACK, z1, w)):
        n = max(2, int(ln / 3.4))
        for k in range(n):
            al = (-ln / 2 if face != BACK else -w / 2) + ln * (k + 0.5) / n
            if face != BACK:
                al = z0 + (z1 - z0) * (k + 0.5) / n
            window(m, face, half, al, 1.9, 0.9, 1.4, "grille")
            window(m, face, half, al, 4.9, 0.9, 1.4, "shutter")
        if face != BACK:
            spout(m, face, half, 0.0, h - 0.05)
    # a mirador on the roof (the look-out) and the staff
    block(m, x1 - 4.2, x1 - 0.8, h, h + 2.6, z1 - 4.0, z1 - 0.8, "plaster")
    roof_hip(m, x1 - 4.2, x1 - 0.8, z1 - 4.0, z1 - 0.8, h + 2.6, 1.1, eave=0.35)
    for fz_ in (z1 - 4.0,):
        window(m, FRONT, -fz_, x1 - 2.5, h + 1.4, 0.9, 1.2, "shutter")
    window(m, LEFT, -(x1 - 4.2), z1 - 2.4, h + 1.4, 0.9, 1.2, "shutter")
    flag(m, (-w / 2 + 1.2, h + 0.8, z0 + 1.0), 4.2, 2.0, 1.2)
    vine(m, LEFT, w / 2, z0 + 0.5, z0 + 4.5, 0.3, 5.5, seed=77)


def buttress(m, face, at, along, h, w=0.9, depth=1.1, reg="plaster"):
    """A buttress against a wall: a pier whose face slopes back to the wall at its head, a tile cap on the slope."""
    P = lambda al, yy, off: Vector(_on(face, al, yy, off, at))
    a0, a1 = along - w / 2, along + w / 2
    hs = h * 0.72
    look = P(along, h / 2, -3.0)
    m.face([P(a0, -SKIRT, depth), P(a1, -SKIRT, depth), P(a1, hs, depth), P(a0, hs, depth)], reg, uvs=C._win(np.random.default_rng(int(along * 13) % 99)), out=look)
    for al in (a0, a1):
        ids = [m.v(P(al, -SKIRT, 0.0), reg, 0.1, 0.1), m.v(P(al, -SKIRT, depth), reg, 0.4, 0.1), m.v(P(al, hs, depth), reg, 0.4, 0.5), m.v(P(al, h, 0.0), reg, 0.1, 0.6)]
        cen = (P(al, 0, 0) + P(al, hs, depth)) / 2
        nn = (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]])
        if nn.dot(cen - P(along, h / 2, depth / 2)) < 0:
            ids = ids[::-1]
        m.quad(*ids)
    fill(m, [P(a0 - 0.06, hs, depth + 0.06), P(a1 + 0.06, hs, depth + 0.06), P(a1 + 0.06, h + 0.05, 0.0), P(a0 - 0.06, h + 0.05, 0.0)], "tile", out=look,
         udir=tuple((P(a1, 0, 0) - P(a0, 0, 0)).normalized()), size=(1.2, 1.5))


def dome(m, ctr, r, reg="plaster", n=10, lantern=True, cross=True, drum=0.0):
    """A little masonry dome (a media naranja): a low drum, the cap, a lantern and a cross."""
    cx, cy, cz = ctr
    prof = [(r, 0.0), (r, drum)] + [(r * math.cos(a), drum + r * 0.92 * math.sin(a)) for a in [math.pi / 2 * q / 5 for q in range(1, 6)]]
    lathe(m, ctr, prof, n, reg)
    top = cy + drum + r * 0.92
    if lantern:
        lathe(m, (cx, top - 0.05, cz), [(r * 0.2, 0.0), (r * 0.2, r * 0.3), (r * 0.26, r * 0.32), (0.0, r * 0.5)], 6, "white")
        top += r * 0.5
    if cross:
        m.bar((cx, top - 0.05, cz), (cx, top + 1.3, cz), 0.1, "iron", sides=4)
        m.bar((cx - 0.4, top + 0.85, cz), (cx + 0.4, top + 0.85, cz), 0.1, "iron", sides=4)


def b_church(m):                # the parish church: a long nave under tile, buttresses, a bell tower with a small dome, a curved gable over the west door
    L, W, h = 25.0, 9.0, 8.0
    x0, x1, z0, z1 = -L / 2 + 1.5, L / 2 - 1.5, -W / 2, W / 2
    shell(m, x0, x1, z0, z1, h, dado=None)
    roof_gable(m, x0, x1, z0, z1, h, 3.0, eave=0.4, verge=0.0, along="x")
    for k in range(4):
        x = x0 + 3.2 + (x1 - x0 - 6.4) * k / 3
        for face in (FRONT, BACK):
            buttress(m, face, W / 2, x, h - 0.6)
    for k in range(3):
        x = x0 + 3.2 + (x1 - x0 - 6.4) * (k + 0.5) / 3
        for face in (FRONT, BACK):
            decal(m, _on(face, x, 5.6, 0.0, W / 2), 0.9, 2.0, face, "arch", 0.04)
    door(m, FRONT, W / 2, x0 + 3.2 + (x1 - x0 - 6.4) * 0.5, 1.8, 2.9, "door", surround="stone", arch=True)
    # the west front (at -x): a wall risen into a curved gable with the bells' openings, the great door, a round window
    fx = x0 - 0.5
    block(m, fx, x0 + 0.1, -SKIRT, h + 1.0, z0 - 0.4, z1 + 0.4, "plaster")
    prof = [(-W / 2 - 0.4, h + 1.0), (-W / 2 + 0.6, h + 1.3), (-W / 2 + 1.3, h + 2.6), (-1.4, h + 3.0), (-1.0, h + 4.4), (0.0, h + 4.9), (1.0, h + 4.4), (1.4, h + 3.0),
            (W / 2 - 1.3, h + 2.6), (W / 2 - 0.6, h + 1.3), (W / 2 + 0.4, h + 1.0)]
    for k in range(len(prof) - 1):
        (za, ya), (zb, yb) = prof[k], prof[k + 1]
        for xx, look in ((fx, (fx + 3.0, h, 0)), (x0 + 0.1, (fx - 3.0, h, 0))):
            m.face([(xx, h + 1.0, za), (xx, h + 1.0, zb), (xx, yb, zb), (xx, ya, za)], "plaster", uvs=C._win(np.random.default_rng(k)), out=look)
        m.face([(fx - 0.05, ya, za), (fx - 0.05, yb, zb), (x0 + 0.15, yb, zb), (x0 + 0.15, ya, za)], "white", out=(fx, h, 0))
    decal(m, (fx, 1.7, 0.0), 2.4, 3.4, LEFT, "door", 0.05)
    for sgn in (-1, 1):
        box(m, fx - 0.3, fx, -0.2, 4.2, sgn * 1.55 - 0.22, sgn * 1.55 + 0.22, "stone")
    box(m, fx - 0.34, fx, 3.5, 4.1, -2.0, 2.0, "stone")
    lathe(m, (fx - 0.06, 5.9, 0.0), [(0.0, 0.0), (0.75, 0.0), (0.75, 0.05), (0.0, 0.06)], 10, "dark", sx=0.05, sz=1.0) if False else None
    decal(m, (fx, 5.9, 0.0), 1.3, 1.3, LEFT, "dark", 0.05)
    for zz in (-0.0,):
        decal(m, (fx, h + 3.4, zz), 0.9, 1.4, LEFT, "dark", 0.05)
        lathe(m, (fx - 0.12, h + 3.0, zz), [(0.0, 0.62), (0.2, 0.55), (0.3, 0.2), (0.38, 0.0), (0.0, 0.0)], 6, "bronze")
    m.bar((fx - 0.02, h + 4.85, 0.0), (fx - 0.02, h + 6.3, 0.0), 0.1, "iron", sides=4)
    m.bar((fx - 0.02, h + 5.8, -0.42), (fx - 0.02, h + 5.8, 0.42), 0.1, "iron", sides=4)
    box(m, fx - 1.6, fx, -0.3, 0.16, -2.4, 2.4, "stone")
    box(m, fx - 2.2, fx - 1.6, -0.3, 0.08, -2.9, 2.9, "stone")
    # the bell tower on the street side of the west front
    tw, th = 4.6, 14.0
    tx0, tx1, tz0, tz1 = fx - 0.3, fx - 0.3 + tw, z0 - 0.4 - tw + 0.6, z0 - 0.4 + 0.6
    block(m, tx0, tx1, -SKIRT, th, tz0, tz1, "plaster")
    for yb_ in (th - 3.4, th - 0.25):
        for a, b in [((tx0 - 0.1, tz0 - 0.1), (tx1 + 0.1, tz0 - 0.1)), ((tx1 + 0.1, tz1 + 0.1), (tx0 - 0.1, tz1 + 0.1)), ((tx0 - 0.1, tz1 + 0.1), (tx0 - 0.1, tz0 - 0.1)),
                     ((tx1 + 0.1, tz0 - 0.1), (tx1 + 0.1, tz1 + 0.1))]:
            wall(m, a, b, yb_, yb_ + 0.28, "white", ((tx0 + tx1) / 2, th, (tz0 + tz1) / 2))
    tcx, tcz = (tx0 + tx1) / 2, (tz0 + tz1) / 2
    for face, half, al in ((FRONT, -tz0, tcx), (BACK, tz1, tcx), (LEFT, -tx0, tcz), (RIGHT, tx1, tcz)):
        decal(m, _on(face, al, th - 1.7, 0.0, half), 1.3, 2.3, face, "arch", 0.05)
        decal(m, _on(face, al, 5.0, 0.0, half), 0.5, 1.1, face, "dark", 0.04)
    for (bx, bz) in ((tx0 - 0.1, tcz), (tcx, tz0 - 0.1)):
        lathe(m, (bx, th - 2.2, bz), [(0.0, 0.7), (0.22, 0.62), (0.34, 0.22), (0.44, 0.0), (0.0, 0.0)], 6, "bronze")
    dome(m, (tcx, th + 0.03, tcz), tw / 2 - 0.5, "tile", drum=0.5, lantern=True, cross=True)
    for fx_, fz_ in ((tx0 + 0.3, tz0 + 0.3), (tx1 - 0.3, tz0 + 0.3), (tx1 - 0.3, tz1 - 0.3), (tx0 + 0.3, tz1 - 0.3)):
        lathe(m, (fx_, th, fz_), [(0.26, 0.0), (0.26, 0.3), (0.12, 0.5), (0.2, 0.7), (0.0, 1.0)], 5, "white")
    # the apse at the east end, lower, and the sacristy behind
    ah = h - 1.6
    apse = [(x1, z0 + 1.0), (x1 + 1.8, z0 + 2.0), (x1 + 2.5, 0.0), (x1 + 1.8, z1 - 2.0), (x1, z1 - 1.0)]
    for k in range(len(apse) - 1):
        wall(m, apse[k], apse[k + 1], -SKIRT, ah, "plaster", (x1 - 2.0, 3, 0))
        fill(m, [(apse[k][0], ah, apse[k][1]), (apse[k + 1][0], ah, apse[k + 1][1]), (x1, ah + 1.8, 0.0)], "tile", out=(x1, 0, 0),
             udir=(apse[k + 1][0] - apse[k][0], 0, apse[k + 1][1] - apse[k][1]))
    block(m, x1 - 6.0, x1 - 1.0, -SKIRT, 3.6, z1, z1 + 3.2, "plaster")
    fill(m, [(x1 - 6.3, 3.5, z1 + 3.5), (x1 - 0.7, 3.5, z1 + 3.5), (x1 - 0.7, 4.9, z1), (x1 - 6.3, 4.9, z1)], "tile", out=(x1 - 3.5, 0, z1 + 1.5), udir=(1, 0, 0))
    window(m, BACK, z1 + 3.2, x1 - 3.5, 1.9, 0.8, 1.2, "grille")
    vine(m, BACK, W / 2, x0 + 1.0, x0 + 5.0, 0.3, 5.0, seed=91)


def b_tavern(m):                # the tavern: two storeys, a long balcony, the sign on its bracket, casks and a bench at the door
    w, d, h = 11.4, 8.6, 6.2
    casa(m, w, d, 2, "gable", seed=42, balc=False, rise=2.5)
    balcony(m, FRONT, d / 2, -w / 2 + 0.4, w / 2 - 0.4, 3.45, roofed=True)
    m.bar((w / 2 - 0.3, 3.0, -d / 2), (w / 2 - 0.3, 3.0, -d / 2 - 1.5), 0.08, "iron", sides=4)
    box(m, w / 2 - 0.36, w / 2 - 0.24, 2.0, 2.9, -d / 2 - 1.45, -d / 2 - 0.45, "trim")
    C.cask(m, (-w / 2 + 0.9, 0.0, -d / 2 - 0.75), 0.42, 1.0)
    C.cask(m, (-w / 2 + 1.9, 0.0, -d / 2 - 0.7), 0.42, 1.0)
    C.cask(m, (-w / 2 + 1.4, 0.0, -d / 2 - 1.6), 0.36, 0.9, lying=True, yaw=0.3)
    box(m, 1.6, 3.6, 0.38, 0.48, -d / 2 - 0.85, -d / 2 - 0.45, "wood")
    for x in (1.75, 3.45):
        box(m, x - 0.06, x + 0.06, 0.0, 0.38, -d / 2 - 0.82, -d / 2 - 0.48, "wood_dk")


def awning(m, face, at, a0, a1, y, depth=1.6, drop=0.55, reg="awning", posts=True):
    """A cloth awning out from a wall on two posts."""
    P = lambda al, yy, off: Vector(_on(face, al, yy, off, at))
    ud = tuple((P(a1, 0, 0) - P(a0, 0, 0)).normalized())
    fill(m, [P(a0, y - drop, depth), P(a1, y - drop, depth), P(a1, y, 0.02), P(a0, y, 0.02)], reg, out=P((a0 + a1) / 2, 0, depth / 2), udir=ud, size=(1.0, 1.0))
    fill(m, [P(a0, y - drop - 0.01, depth), P(a1, y - drop - 0.01, depth), P(a1, y - 0.01, 0.02), P(a0, y - 0.01, 0.02)], reg,
         out=P((a0 + a1) / 2, y + 4, depth / 2), udir=ud, size=(1.0, 1.0))
    fill(m, [P(a0, y - drop - 0.3, depth), P(a1, y - drop - 0.3, depth), P(a1, y - drop, depth), P(a0, y - drop, depth)], reg, out=P((a0 + a1) / 2, y, 0), udir=ud,
         size=(1.0, 1.0))
    if posts:
        for al in (a0 + 0.08, a1 - 0.08):
            m.bar(P(al, 0.0, depth - 0.05), P(al, y - drop, depth - 0.05), 0.09, "wood_dk", sides=4)


def goods(m, at, seed=0, n=4, spread=1.0):
    """Baskets, jars and sacks set out for sale."""
    rng = np.random.default_rng(seed)
    for k in range(n):
        x, z = at[0] + rng.uniform(-spread, spread), at[2] + rng.uniform(-0.3, 0.3)
        kind = int(rng.integers(0, 3))
        if kind == 0:
            lathe(m, (x, at[1], z), [(0.2, 0.0), (0.3, 0.28)], 7, "rope")
            lathe(m, (x, at[1] + 0.28, z), [(0.3, 0.0), (0.18, 0.12), (0.0, 0.16)], 7, ("gold", "clay", "vine", "bloom")[int(rng.integers(0, 4))])
        elif kind == 1:
            pot(m, (x, at[1], z), 0.2, 0.42, plant=False)
        else:
            lathe(m, (x, at[1], z), [(0.26, 0.0), (0.3, 0.2), (0.2, 0.42), (0.0, 0.5)], 6, "sack", sx=1.0, sz=0.75)


def b_shop(m):                  # a shop: a flat-roofed room open to the street under a striped awning, the goods on a board before it
    w, d, h = 7.4, 7.0, 3.8
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    shell(m, x0, x1, z0, z1, h)
    parapet(m, x0, x1, z0, z1, h, h=0.6)
    decal(m, (-0.9, 1.45, z0), 3.4, 2.5, FRONT, "dark", 0.04)
    for sgn in (-1, 1):
        box(m, -0.9 + sgn * 1.82 - 0.1, -0.9 + sgn * 1.82 + 0.1, 0.0, 2.8, z0 - 0.1, z0, "wood_dk")
    box(m, -2.85, 1.05, 2.72, 2.95, z0 - 0.12, z0, "wood_dk")
    box(m, -2.7, 0.9, 0.85, 0.95, z0 - 0.75, z0 - 0.05, "wood")
    goods(m, (-0.9, 0.95, z0 - 0.4), seed=5, n=5, spread=1.5)
    door(m, FRONT, d / 2, 2.4, 1.2, 2.4, "door_p", step=True)
    awning(m, FRONT, d / 2, -3.0, 1.2, 3.25, depth=1.8)
    window(m, LEFT, w / 2, 0.5, 1.8, 0.8, 1.2, "grille")
    window(m, RIGHT, w / 2, -0.5, 1.8, 0.8, 1.2, "shutter")
    spout(m, RIGHT, w / 2, 1.5, h - 0.05)
    goods(m, (2.4 + 1.1, 0.0, z0 - 0.5), seed=9, n=2, spread=0.3)


def b_store(m):                 # a storehouse (bodega): a broad door for a cart, a loft door under a hoist beam, a hipped tile roof
    w, d, h = 10.0, 8.4, 4.6
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    shell(m, x0, x1, z0, z1, h)
    roof_hip(m, x0, x1, z0, z1, h, 2.2)
    door(m, FRONT, d / 2, -1.2, 2.6, 2.9, "door", surround="stone", arch=True)
    window(m, FRONT, d / 2, 2.9, 1.9, 0.9, 1.3, "grille")
    decal(m, (-1.2, 3.95, z0), 1.1, 1.0, FRONT, "door_p", 0.04)
    m.bar((-1.2, 4.55, z0 + 0.1), (-1.2, 4.55, z0 - 1.3), 0.14, "wood_dk", sides=4)
    m.bar((-1.2, 4.5, z0 - 1.15), (-1.2, 3.2, z0 - 1.15), 0.035, "rope", sides=3)
    lathe(m, (-1.2, 2.75, z0 - 1.15), [(0.0, 0.0), (0.26, 0.1), (0.3, 0.35), (0.0, 0.48)], 6, "sack")
    for face, half, ln in ((LEFT, w / 2, d), (RIGHT, w / 2, d)):
        window(m, face, half, 0.0, 2.2, 0.8, 1.0, "grille")
    C.cask(m, (3.2, 0.0, z0 - 0.7), 0.4, 0.95)
    C.cask(m, (4.1, 0.0, z0 - 0.65), 0.4, 0.95)
    goods(m, (1.4, 0.0, z0 - 0.6), seed=14, n=3, spread=0.5)


def b_warehouse(m):             # the king's warehouse: a long range, three cart doors under round heads, buttresses, a tile roof
    w, d, h = 17.6, 11.0, 5.0
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    shell(m, x0, x1, z0, z1, h)
    roof_gable(m, x0, x1, z0, z1, h, 2.7, along="x")
    for k in range(3):
        x = x0 + w * (k + 0.5) / 3
        door(m, FRONT, d / 2, x, 2.8, 3.1, "door", surround="stone", arch=True)
        decal(m, (x, 4.15, z0), 1.5, 0.7, FRONT, "grille", 0.04)
    for k in range(4):
        x = x0 + 0.5 + (w - 1.0) * k / 3
        buttress(m, FRONT, d / 2, x, h - 0.4, w=0.8, depth=0.9)
        buttress(m, BACK, d / 2, x, h - 0.4, w=0.8, depth=0.9)
    for sgn, face in ((-1, LEFT), (1, RIGHT)):
        decal(m, _on(face, 0.0, h + 1.2, 0.0, w / 2), 0.9, 0.9, face, "dark", 0.04)
        window(m, face, w / 2, -2.5, 2.2, 0.8, 1.0, "grille")
        window(m, face, w / 2, 2.5, 2.2, 0.8, 1.0, "grille")
    C.cask(m, (x0 + 1.6, 0.0, z0 - 0.8), 0.45, 1.05)
    C.cask(m, (x0 + 2.6, 0.0, z0 - 0.75), 0.45, 1.05)
    C.cask(m, (x0 + 2.1, 0.0, z0 - 1.7), 0.4, 1.0, lying=True, yaw=0.2)
    box(m, x1 - 3.0, x1 - 1.9, 0.0, 0.9, z0 - 1.4, z0 - 0.5, "wood")
    box(m, x1 - 2.8, x1 - 2.0, 0.9, 1.6, z0 - 1.3, z0 - 0.6, "wood_grey")


def b_chandler(m):              # the ship chandler: a house with an open shed on posts beside it, cordage, casks, an anchor against the wall
    w, d, h = 6.4, 8.0, 3.9
    ox = -2.3
    sub = M()
    casa(sub, w, d, 1, "hip", seed=52, rise=2.2, wall_h=h)
    put(m, sub, (ox, 0.0, 0.0))
    sx0, sx1, sz0, sz1 = ox + w / 2, ox + w / 2 + 4.4, -d / 2 + 0.6, d / 2 - 1.4
    for x in (sx1 - 0.15,):
        for z in (sz0, (sz0 + sz1) / 2, sz1):
            m.bar((x, 0.0, z), (x, 2.7, z), 0.16, "wood_dk", sides=4)
    fill(m, [(sx1 + 0.3, 2.65, sz0 - 0.3), (sx1 + 0.3, 2.65, sz1 + 0.3), (sx0, 3.55, sz1 + 0.3), (sx0, 3.55, sz0 - 0.3)], "tile", out=(sx0 + 2, 0, 0), udir=(0, 0, 1))
    fill(m, [(sx1 + 0.3, 2.55, sz0 - 0.3), (sx1 + 0.3, 2.55, sz1 + 0.3), (sx0, 3.45, sz1 + 0.3), (sx0, 3.45, sz0 - 0.3)], "wood_dk", out=(sx0 + 2, 9, 0), udir=(0, 0, 1))
    m.bar((sx1 - 0.15, 2.6, sz0), (sx1 - 0.15, 2.6, sz1), 0.14, "wood_dk", sides=4)
    for k in range(3):   # coils of cable, casks of tar and pitch
        lathe(m, (sx0 + 0.9 + 1.1 * k, 0.0, sz0 + 0.9), [(0.5, 0.0), (0.55, 0.12), (0.5, 0.26), (0.24, 0.26), (0.24, 0.0)], 9, "rope")
    C.cask(m, (sx0 + 0.8, 0.0, sz1 - 0.6), 0.4, 0.95)
    C.cask(m, (sx0 + 1.75, 0.0, sz1 - 0.65), 0.4, 0.95)
    C.cask(m, (sx0 + 2.9, 0.0, sz1 - 0.9), 0.36, 0.9, lying=True, yaw=1.2)
    # an anchor leaned on the front wall
    ax, az = ox + 1.6, -d / 2 - 0.25
    m.bar((ax, 0.1, az - 0.5), (ax, 2.3, az + 0.1), 0.1, "iron", sides=4)
    m.bar((ax - 0.75, 2.05, az + 0.05), (ax + 0.75, 2.05, az + 0.05), 0.12, "wood_dk", sides=4)
    m.chain([(ax - 0.75, 0.75, az - 0.3), (ax - 0.5, 0.2, az - 0.45), (ax, 0.08, az - 0.5), (ax + 0.5, 0.2, az - 0.45), (ax + 0.75, 0.75, az - 0.3)], 0.1, "iron", sides=4)


def thatch_hip(m, x0, x1, z0, z1, y, rise, eave=0.6):
    """A palm-thatch roof, shaggy at the eaves."""
    roof_hip(m, x0, x1, z0, z1, y, rise, eave=eave, reg="thatch", ridge_reg="thatch", fascia="thatch")


def b_shack(m):                 # a bohio: board and wattle walls, a steep palm-thatch roof, a hammock post, a fish rack
    w, d, h = 5.6, 5.0, 2.3
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    ctr = (0, 1, 0)
    for a, b in [((x0, z0), (x1, z0)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0)), ((x1, z0), (x1, z1))]:
        wall(m, a, b, -SKIRT, h, "wood_grey", ctr, size=(1.2, 2.4))
    for (x, z) in ((x0, z0), (x1, z0), (x1, z1), (x0, z1)):
        m.bar((x, -0.2, z), (x, h + 0.1, z), 0.18, "wood_dk", sides=5)
    decal(m, (-0.6, 1.0, z0), 1.0, 2.0, FRONT, "dark", 0.04)
    decal(m, (1.5, 1.4, z0), 0.7, 0.7, FRONT, "dark", 0.04)
    thatch_hip(m, x0, x1, z0, z1, h, 2.1)
    m.bar((x1 + 1.4, 0.0, z0 - 0.3), (x1 + 1.4, 1.7, z0 - 0.3), 0.12, "wood_dk", sides=4)
    m.bar((x1 + 1.4, 0.0, z0 + 1.5), (x1 + 1.4, 1.7, z0 + 1.5), 0.12, "wood_dk", sides=4)
    m.bar((x1 + 1.4, 1.65, z0 - 0.4), (x1 + 1.4, 1.65, z0 + 1.6), 0.07, "wood", sides=4)
    for k in range(5):
        tri(m, [(x1 + 1.4, 1.62, z0 - 0.2 + 0.4 * k), (x1 + 1.4, 1.62, z0 - 0.05 + 0.4 * k), (x1 + 1.4, 1.15, z0 - 0.12 + 0.4 * k)], "sack", both=True)
    pot(m, (-1.9, 0.0, z0 - 0.4), 0.24, 0.5, plant=False)


def b_leanto(m):                # an open shed: four posts, a thatch pent roof, firewood and a trough under it
    x0, x1, z0, z1 = -1.7, 1.7, -2.6, 2.6
    for (x, z, hh) in ((x0, z0, 2.5), (x1, z0, 1.9), (x1, z1, 1.9), (x0, z1, 2.5), (x0, 0, 2.5), (x1, 0, 1.9)):
        m.bar((x, -0.3, z), (x, hh, z), 0.14, "wood_dk", sides=4)
    fill(m, [(x1 + 0.4, 1.8, z0 - 0.4), (x1 + 0.4, 1.8, z1 + 0.4), (x0 - 0.3, 2.6, z1 + 0.4), (x0 - 0.3, 2.6, z0 - 0.4)], "thatch", out=(0, 0, 0), udir=(0, 0, 1))
    fill(m, [(x1 + 0.4, 1.7, z0 - 0.4), (x1 + 0.4, 1.7, z1 + 0.4), (x0 - 0.3, 2.5, z1 + 0.4), (x0 - 0.3, 2.5, z0 - 0.4)], "thatch", out=(0, 9, 0), udir=(0, 0, 1))
    rng = np.random.default_rng(3)
    for k in range(9):
        zz = z0 + 0.5 + (k % 5) * 0.32
        yy = 0.12 + 0.22 * (k // 5)
        m.bar((x0 + 0.3, yy, zz + rng.uniform(-0.03, 0.03)), (x0 + 1.5, yy, zz), 0.2, "wood", sides=5)
    box(m, -0.9, 0.9, 0.0, 0.45, 1.2, 1.9, "wood_grey")


def b_magazine(m):              # the powder magazine: thick stone under a vault, buttresses, an iron-bound door, no window
    w, d, h = 5.6, 5.4, 2.6
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    ctr = (0, 1, 0)
    for a, b in [((x0, z0), (x1, z0)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0)), ((x1, z0), (x1, z1))]:
        wall(m, a, b, -SKIRT, h, "coral", ctr)
    n = 6
    ring = lambda x: [(x, h + 1.55 * math.sin(math.pi * q / n), -math.cos(math.pi * q / n) * d / 2) for q in range(n + 1)]
    ra, rb = ring(x0 - 0.1), ring(x1 + 0.1)
    for q in range(n):
        m.face([ra[q], rb[q], rb[q + 1], ra[q + 1]], "render", uvs=C._win(np.random.default_rng(q)), out=(0, 0, 0))
    for x, o in ((x0, x0 + 1), (x1, x1 - 1)):
        r_ = ring(x)
        for q in range(n):
            ids = [m.v((x, h, 0.0), "coral", 0.5, 0.0), m.v(r_[q], "coral", q / n, 0.6), m.v(r_[q + 1], "coral", (q + 1) / n, 0.6)]
            if (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]]).dot(Vector((x - o, 0, 0))) < 0:
                ids = ids[::-1]
            m.tri(*ids)
    for sgn in (-1, 1):
        for z in (z0 + 0.9, z1 - 0.9):
            buttress(m, LEFT if sgn < 0 else RIGHT, w / 2, z, h, w=0.8, depth=0.8, reg="coral")
    decal(m, (0.0, 1.05, z0), 1.2, 2.1, FRONT, "door", 0.05)
    for sgn in (-1, 1):
        box(m, sgn * 0.75 - 0.14, sgn * 0.75 + 0.14, 0.0, 2.3, z0 - 0.12, z0, "stone_dk")
    box(m, -0.95, 0.95, 2.25, 2.55, z0 - 0.14, z0, "stone_dk")


def b_lowwall(m):               # a yard wall, 8.2 m: limewashed rubble under a tile coping
    x0, x1, t, h = -4.1, 4.1, 0.28, 1.15
    ctr = (0, 0.5, 0)
    for a, b in [((x0, -t), (x1, -t)), ((x1, t), (x0, t)), ((x0, t), (x0, -t)), ((x1, -t), (x1, t))]:
        wall(m, a, b, -SKIRT, h, "plaster_old", ctr)
    fill(m, [(x0 - 0.03, h - 0.03, -t - 0.1), (x1 + 0.03, h - 0.03, -t - 0.1), (x1 + 0.03, h + 0.16, 0.0), (x0 - 0.03, h + 0.16, 0.0)], "tile", out=(0, 0, 0), udir=(1, 0, 0),
         size=(1.2, 0.5))
    fill(m, [(x1 + 0.03, h - 0.03, t + 0.1), (x0 - 0.03, h - 0.03, t + 0.1), (x0 - 0.03, h + 0.16, 0.0), (x1 + 0.03, h + 0.16, 0.0)], "tile", out=(0, 0, 0), udir=(-1, 0, 0),
         size=(1.2, 0.5))


def b_stakes(m):                # a stake palisade, 12 m: sharpened logs set close, a rail lashed behind them, earth thrown against the foot
    rng = np.random.default_rng(6)
    n = 30
    for k in range(n):
        x = -6.0 + 12.0 * (k + 0.5) / n
        hh = 2.75 + rng.uniform(-0.15, 0.25)
        zz = rng.uniform(-0.04, 0.04)
        m.bar((x, -SKIRT, zz), (x + rng.uniform(-0.03, 0.03), hh, zz), 0.36, "wood_dk" if k % 4 == 1 else "wood", sides=5, w1=0.32)
        m.bar((x, hh, zz), (x, hh + 0.45, zz), 0.32, "wood_grey", sides=5, w1=0.03)
    m.bar((-6.0, 1.9, 0.26), (6.0, 1.9, 0.26), 0.16, "wood_dk", sides=4)
    for x in (-4.5, -1.5, 1.5, 4.5):
        m.bar((x - 0.12, 1.9, 0.3), (x + 0.12, 1.9, 0.3), 0.26, "rope", sides=5)
    fill(m, [(-6.0, 0.0, 1.2), (6.0, 0.0, 1.2), (6.0, 0.7, 0.2), (-6.0, 0.7, 0.2)], "earth", out=(0, -2, 0), udir=(1, 0, 0))


def b_stall(m):                 # a market stall: four posts, a striped awning, a board of fruit and jars
    x0, x1, z0, z1 = -2.4, 2.4, -1.9, 1.9
    for (x, z, hh) in ((x0, z0, 2.2), (x1, z0, 2.2), (x1, z1, 2.8), (x0, z1, 2.8)):
        m.bar((x, -0.3, z), (x, hh, z), 0.1, "wood_dk", sides=4)
    for dy, look in ((0.0, (0, 0, 0)), (-0.02, (0, 9, 0))):
        fill(m, [(x0 - 0.3, 2.15 + dy, z0 - 0.4), (x1 + 0.3, 2.15 + dy, z0 - 0.4), (x1 + 0.3, 2.9 + dy, z1 + 0.2), (x0 - 0.3, 2.9 + dy, z1 + 0.2)], "awning", out=look,
             udir=(1, 0, 0), size=(1.0, 1.0))
    fill(m, [(x0 - 0.3, 1.9, z0 - 0.4), (x1 + 0.3, 1.9, z0 - 0.4), (x1 + 0.3, 2.15, z0 - 0.4), (x0 - 0.3, 2.15, z0 - 0.4)], "awning", out=(0, 2, 0), udir=(1, 0, 0),
         size=(1.0, 1.0))
    box(m, x0 + 0.2, x1 - 0.2, 0.8, 0.9, z0 + 0.2, z0 + 1.5, "wood")
    for x in (x0 + 0.4, x1 - 0.4):
        box(m, x - 0.06, x + 0.06, 0.0, 0.8, z0 + 0.3, z0 + 1.4, "wood_dk")
    goods(m, (0.0, 0.9, z0 + 0.85), seed=33, n=7, spread=1.8)
    goods(m, (1.2, 0.0, z1 - 0.6), seed=35, n=3, spread=0.8)


def b_well(m):                  # the well: a stone kerb, two posts and a windlass under a little tile roof, the bucket on the kerb
    lathe(m, (0, -0.3, 0), [(1.05, 0.0), (1.05, 1.2), (0.78, 1.2), (0.78, 0.9)], 10, "coral", rep=3)
    lathe(m, (0, 0.55, 0), [(0.78, 0.0), (0.0, 0.0)], 10, "water")
    for sgn in (-1, 1):
        m.bar((sgn * 1.0, 0.0, 0.0), (sgn * 1.0, 3.0, 0.0), 0.16, "wood_dk", sides=4)
    m.bar((-1.15, 2.3, 0.0), (1.3, 2.3, 0.0), 0.2, "wood", sides=6)
    m.chain([(1.3, 2.3, 0.0), (1.5, 2.3, 0.0), (1.5, 2.0, 0.0), (1.7, 2.0, 0.0)], 0.06, "iron", sides=3)
    m.bar((0.1, 2.25, 0.0), (0.1, 1.3, 0.0), 0.035, "rope", sides=3)
    roof_gable(m, -1.25, 1.25, -0.75, 0.75, 3.0, 0.6, eave=0.2, verge=0.15, along="x", gable="wood")
    lathe(m, (0.55, 0.9, -0.5), [(0.16, 0.0), (0.2, 0.32)], 7, "wood")


def b_cart(m):                  # a two-wheeled ox cart, its pole down: a plank bed, stake sides, a load of sacks
    C.wheel(m, (0.0, 0.75, 0.0), 0.75, 0.11) if False else None
    for sgn in (-1, 1):
        sub = M()
        C.wheel(sub, (0.0, 0.0, 0.0), 0.78, 0.11)
        put(m, sub, (sgn * 0.95, 0.78, 0.6), yaw=math.pi / 2)
    m.bar((-0.95, 0.78, 0.6), (0.95, 0.78, 0.6), 0.12, "wood_dk", sides=5)
    box(m, -0.8, 0.8, 0.9, 1.0, -0.7, 2.0, "wood")
    for sgn in (-1, 1):
        for z in (-0.6, 0.2, 1.0, 1.9):
            m.bar((sgn * 0.78, 1.0, z), (sgn * 0.82, 1.6, z), 0.06, "wood_dk", sides=4)
        m.bar((sgn * 0.82, 1.6, -0.65), (sgn * 0.82, 1.6, 1.95), 0.06, "wood_dk", sides=4)
    m.bar((0.0, 0.95, -0.7), (0.0, 0.25, -4.4), 0.11, "wood", sides=4)
    m.bar((-0.75, 0.3, -4.2), (0.75, 0.3, -4.2), 0.1, "wood_dk", sides=4)
    for k in range(4):
        lathe(m, ((k % 2) * 0.7 - 0.35, 1.0 + 0.0, 0.1 + (k // 2) * 0.9), [(0.34, 0.0), (0.38, 0.22), (0.26, 0.45), (0.0, 0.52)], 6, "sack", sx=1.0, sz=1.15)


def b_barrels(m):               # casks waiting on the quay
    C.cask(m, (-1.1, 0.0, -0.9), 0.42, 1.0)
    C.cask(m, (-0.2, 0.0, -0.95), 0.42, 1.0)
    C.cask(m, (-0.7, 0.0, -0.15), 0.42, 1.0)
    C.cask(m, (0.95, 0.0, -0.6), 0.4, 0.95, lying=True, yaw=0.5)
    lathe(m, (-0.2, 1.0, -0.95), [(0.3, 0.0), (0.34, 0.06), (0.3, 0.14), (0.14, 0.14), (0.14, 0.0)], 8, "rope")


def b_crates(m):                # crates and bales stacked
    box(m, -1.05, 0.05, 0.0, 0.95, -1.1, -0.1, "wood")
    box(m, 0.1, 1.05, 0.0, 0.8, -1.0, -0.15, "wood_grey")
    box(m, -0.85, 0.0, 0.95, 1.75, -0.95, -0.2, "wood_grey")
    box(m, -0.9, 0.3, 0.0, 0.6, 0.0, 0.85, "wood")
    lathe(m, (0.6, 0.8, -0.55), [(0.36, 0.0), (0.4, 0.2), (0.28, 0.42), (0.0, 0.5)], 6, "sack")
    lathe(m, (0.7, 0.0, 0.5), [(0.36, 0.0), (0.4, 0.22), (0.28, 0.46), (0.0, 0.54)], 6, "sack", sx=1.0, sz=1.2)


def b_pier(m):                  # a jetty, 12.4 m: boards laid across on stringers and piles, a kerb timber, mooring posts with their
    # turns of cable, a skiff turned over on the boards, a little cargo, a ladder down the side (all inside the old footprint: the
    # view fits and tiles the piece by its box)
    x0, x1, z0, z1 = -6.2, 6.2, -2.0, 2.0
    rng = np.random.default_rng(4417)
    nb = 40
    bw = (x1 - x0) / nb
    for k in range(nb):                                                                       # the boards, ragged at their ends
        xa = x0 + bw * k
        j0, j1, jy = rng.uniform(0.0, 0.14), rng.uniform(0.0, 0.14), rng.uniform(0.0, 0.025)
        box(m, xa + 0.012, xa + bw - 0.012, 0.69, 0.765 + jy, z0 + j0, z1 - j1, "wood_dk" if k in (7, 8, 23, 31) else "wood_grey")
    for z in (z0 + 0.5, 0.0, z1 - 0.5):                                                       # the stringers under them
        box(m, x0 + 0.1, x1 - 0.1, 0.5, 0.69, z - 0.11, z + 0.11, "wood_dk")
    tall = (0, 2, 5)
    for k in range(6):
        x = x0 + 0.5 + (x1 - x0 - 1.0) * k / 5
        for si, z in enumerate((z0 + 0.15, z1 - 0.15)):
            post = k in tall and (si == 0 or k != 2)
            m.bar((x, -SKIRT, z), (x, 1.62 if post else 0.66, z), 0.32, "wood_dk", sides=6)
            if post:
                lathe(m, (x, 1.62, z), [(0.17, 0.0), (0.2, 0.05), (0.0, 0.12)], 6, "wood_grey")
                lathe(m, (x, 1.0, z), [(0.2, 0.0), (0.24, 0.06), (0.24, 0.26), (0.2, 0.32)], 7, "rope")
        box(m, x - 0.11, x + 0.11, 0.3, 0.5, z0, z1, "wood_dk")                               # a cap across each bent
    for z in (z0 + 0.15, z1 - 0.15):
        box(m, x0, x1, 0.2, 0.34, z - 0.08, z + 0.08, "wood_dk")                              # the walings
    for xa, xb in ((x0 + 0.9, -3.3), (-1.9, 0.9), (1.6, 3.2), (4.1, x1 - 0.9)):               # the kerb, open at the ladder and the posts
        box(m, xa, xb, 0.765, 0.9, z0 + 0.03, z0 + 0.19, "wood_dk")
    for xa, xb in ((x0 + 0.9, -1.4), (-0.5, 3.2), (4.1, x1 - 0.9)):
        box(m, xa, xb, 0.765, 0.9, z1 - 0.19, z1 - 0.03, "wood_dk")
    for x in (-2.85, -2.35):                                                                  # the ladder down the side
        m.bar((x, -0.6, z0 - 0.02), (x, 1.25, z0 - 0.02), 0.07, "wood", sides=4)
    for y in (-0.3, 0.0, 0.3, 0.6):
        m.bar((-2.85, y, z0 - 0.02), (-2.35, y, z0 - 0.02), 0.05, "wood", sides=4)
    sk = M()                                                                                  # a skiff keel up on two chocks
    hull(sk, 3.5, 1.3, 0.55, ns=6, na=4, low="wood_grey", up="wood_dk", deck_reg="wood_dk")
    put(m, sk, (-4.1, 0.86, 0.75), roll=math.pi, yaw=0.18)
    for x in (-5.0, -3.2):
        box(m, x - 0.08, x + 0.08, 0.77, 0.9, 0.2, 1.3, "wood_dk")
    m.bar((-5.6, 0.83, -0.2), (-2.7, 0.83, -0.45), 0.06, "wood", sides=4)                     # her oars beside her
    m.bar((-5.5, 0.83, -0.4), (-2.6, 0.83, -0.62), 0.06, "wood", sides=4)
    lathe(m, (x1 - 1.5, 0.78, 0.9), [(0.55, 0.0), (0.6, 0.12), (0.55, 0.24), (0.26, 0.24), (0.26, 0.0)], 9, "rope")   # a coil of cable
    C.cask(m, (2.3, 0.78, 1.1), 0.4, 0.95)                                                    # cargo landed
    C.cask(m, (3.05, 0.78, 0.75), 0.36, 0.85)
    box(m, 0.7, 1.6, 0.78, 1.45, 0.5, 1.35, "wood")
    box(m, 0.85, 1.5, 1.45, 1.95, 0.6, 1.2, "wood_grey")
    lathe(m, (1.95, 0.78, -0.2), [(0.36, 0.0), (0.4, 0.2), (0.28, 0.42), (0.0, 0.5)], 6, "sack", sx=1.0, sz=1.2)
    lathe(m, (1.35, 0.78, -0.35), [(0.34, 0.0), (0.38, 0.2), (0.26, 0.4), (0.0, 0.48)], 6, "sack", sx=1.2, sz=1.0)



def b_fort_garita(m):           # a sentry box (garita) for a fort's salients: a round turret corbelled out from the parapet under a little dome.
    # Its origin is on the wall's outer face (the field at -z) at the walk's height; the turret's middle stands 0.75 m outside the face.
    cz = -0.75
    lathe(m, (0.0, -1.9, cz), [(0.12, 0.0), (0.3, 0.35), (0.62, 0.9), (0.98, 1.5), (1.06, 1.62), (1.06, 1.9)], 10, "render", rep=3)
    lathe(m, (0.0, 0.0, cz), [(1.06, 0.0), (0.96, 0.08), (0.96, 2.25)], 10, "render", rep=3)
    lathe(m, (0.0, 2.25, cz), [(0.96, 0.0), (1.1, 0.06), (1.1, 0.2), (0.98, 0.26)], 10, "white", rep=3)
    lathe(m, (0.0, 2.51, cz), [(0.98, 0.0), (0.9, 0.3), (0.68, 0.58), (0.36, 0.78), (0.0, 0.86)], 10, "render", rep=3)
    lathe(m, (0.0, 3.33, cz), [(0.1, 0.0), (0.1, 0.12), (0.2, 0.26), (0.0, 0.46)], 6, "white")
    for a in (-math.pi / 2, -math.pi / 2 - 1.05, -math.pi / 2 + 1.05):   # the slits toward the field and along the faces
        n = (math.cos(a), math.sin(a))
        c = (0.97 * n[0], 1.35, cz + 0.97 * n[1])
        decal(m, c, 0.2, 0.85, n, "dark", 0.01)
    decal(m, (0.0, 1.0, cz + 0.97), 0.75, 1.9, BACK, "dark", 0.01)             # the way in from the walk


def b_fort_gate(m):             # a fort's gate frontispiece: paired pilasters, a round arch 8 m wide, an entablature, the royal arms in an attic between
    # scrolls. It stands on the wall's outer face (z 0, the field at -z), 0.4 m proud, round the sim's opening (half width 4 m) for a walk 6 m up.
    hw, spring, top = 4.0, 2.0, 6.25
    look = (0, 3, 3.0)
    P = lambda al, yy: Vector((al, yy, -0.4))
    arc = [(-hw * math.cos(math.pi * q / 10), spring + hw * math.sin(math.pi * q / 10)) for q in range(11)]
    spandrel(m, P, arc, -hw, hw, spring, top, "stone", look)
    for q in range(10):          # the arch's soffit back to the wall, and the jambs' reveals
        (u0, v0), (u1, v1) = arc[q], arc[q + 1]
        m.face([(u0, v0, -0.4), (u1, v1, -0.4), (u1, v1, 0.0), (u0, v0, 0.0)], "stone_dk", out=(0, 9, -0.2))
    for sgn in (-1, 1):
        m.face([(sgn * hw, -SKIRT, -0.4), (sgn * hw, spring, -0.4), (sgn * hw, spring, 0.0), (sgn * hw, -SKIRT, 0.0)], "stone_dk", out=(sgn * 9, 1, -0.2))
        block(m, min(sgn * hw, sgn * 6.1), max(sgn * hw, sgn * 6.1), -SKIRT, top, -0.4, 0.0, "stone")
        for px in (4.55, 5.55):  # the pilasters on their plinths
            x = sgn * px
            box(m, x - 0.42, x + 0.42, -0.3, 1.0, -0.75, -0.4, "stone_dk")
            block(m, x - 0.3, x + 0.3, 1.0, top - 0.5, -0.66, -0.4, "white", size=(2.0, 2.0))
            box(m, x - 0.4, x + 0.4, top - 0.5, top - 0.2, -0.74, -0.4, "stone")
    box(m, -6.35, 6.35, top - 0.2, top + 0.2, -0.82, 0.0, "stone")       # the entablature
    box(m, -6.2, 6.2, top + 0.2, top + 0.75, -0.6, 0.0, "white")
    box(m, -6.45, 6.45, top + 0.75, top + 1.0, -0.9, 0.0, "stone")
    # the attic: a panel with the arms, scrolls down to the cornice, balls on the ends
    ay = top + 1.0
    block(m, -2.3, 2.3, ay, ay + 2.6, -0.5, 0.0, "stone")
    box(m, -2.5, 2.5, ay + 2.6, ay + 2.85, -0.62, 0.0, "white")
    for k in range(6):
        t0, t1 = k / 6, (k + 1) / 6
        ya, yb = ay + 2.6 * (1 - t0) ** 1.6, ay + 2.6 * (1 - t1) ** 1.6
        for sgn in (-1, 1):
            xa, xb = sgn * (2.3 + 3.3 * t0), sgn * (2.3 + 3.3 * t1)
            m.face([(xa, ay, -0.42), (xb, ay, -0.42), (xb, yb, -0.42), (xa, ya, -0.42)], "white", out=look)
            m.face([(xa, ya, -0.42), (xb, yb, -0.42), (xb, yb, 0.0), (xa, ya, 0.0)], "stone", out=(sgn * 2.3, ay, -0.2))
    for x in (-6.0, 6.0, 0.0):
        yb_ = ay if x else ay + 2.85
        lathe(m, (x, yb_, -0.35), [(0.22, 0.0), (0.22, 0.25), (0.12, 0.4), (0.34, 0.75), (0.2, 1.05), (0.0, 1.15)], 7, "white")
    # the arms: a shield under a crown, gilded
    sh = [(-0.8, ay + 2.1), (0.8, ay + 2.1), (0.8, ay + 1.1), (0.0, ay + 0.35), (-0.8, ay + 1.1)]
    ids = [m.v((x, y, -0.56), "gold", 0.5 + x * 0.5, (y - ay) / 2.4) for x, y in sh]
    for k in range(1, 4):
        m.tri(ids[0], ids[k + 1], ids[k])
    box(m, -0.62, 0.62, ay + 2.12, ay + 2.42, -0.6, -0.5, "gold")
    for x in (-0.5, 0.0, 0.5):
        lathe(m, (x, ay + 2.42, -0.55), [(0.1, 0.0), (0.0, 0.2)], 4, "gold")
    box(m, -0.5, 0.5, ay + 1.15, ay + 1.9, -0.6, -0.56, "trim")
    # the keystone and the imposts
    box(m, -0.4, 0.4, spring + hw - 0.25, top - 0.05, -0.56, -0.4, "white")
    for sgn in (-1, 1):
        box(m, sgn * hw - 0.5, sgn * hw + 0.5, spring - 0.2, spring + 0.08, -0.56, -0.4, "white")


def b_fort_flag(m):             # the colours on a tall staff, for a bastion or the gate's roof
    box(m, -0.3, 0.3, 0.0, 0.5, -0.3, 0.3, "stone")
    C.banner(m, (0.0, 0.5, 0.0), 8.5, 3.4, 2.1, reg="trim", mask=ACCENT, pole="wood_dk", fin="gold", tails=0)
    m.bar((0.0, 0.5, 0.0), (0.0, 9.0, 0.0), 0.14, "wood_dk", sides=5)



def bell_tower(m, x0, x1, z0, z1, h, belfry=3.4, cap="tile", bells=True):
    """A church's bell tower: a plain shaft, limewashed string courses, a belfry open on four sides with a bell in each of the two
    street faces, a small dome with a lantern and a cross, finials on the corners."""
    block(m, x0, x1, -SKIRT, h, z0, z1, "plaster")
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    for yb in (h - belfry, h - 0.28, h * 0.45):
        for a, b in [((x0 - 0.1, z0 - 0.1), (x1 + 0.1, z0 - 0.1)), ((x1 + 0.1, z1 + 0.1), (x0 - 0.1, z1 + 0.1)), ((x0 - 0.1, z1 + 0.1), (x0 - 0.1, z0 - 0.1)),
                     ((x1 + 0.1, z0 - 0.1), (x1 + 0.1, z1 + 0.1))]:
            wall(m, a, b, yb, yb + 0.26, "white", (cx, h, cz))
    aw = min(1.4, (x1 - x0) * 0.36)
    for face, half, al in ((FRONT, -z0, cx), (BACK, z1, cx), (LEFT, -x0, cz), (RIGHT, x1, cz)):
        decal(m, _on(face, al, h - belfry / 2, 0.0, half), aw, belfry * 0.68, face, "arch", 0.05)
        decal(m, _on(face, al, h * 0.3, 0.0, half), 0.45, 1.0, face, "dark", 0.04)
    if bells:
        for (bx, bz) in ((cx, z0 - 0.1), (x0 - 0.1 if cx < 0 else x1 + 0.1, cz)):
            lathe(m, (bx, h - belfry / 2 - 0.55, bz), [(0.0, 0.7), (0.22, 0.62), (0.34, 0.22), (0.44, 0.0), (0.0, 0.0)], 6, "bronze")
    dome(m, (cx, h + 0.03, cz), (x1 - x0) / 2 - 0.45, cap, drum=0.5, lantern=True, cross=True)
    for fx, fz in ((x0 + 0.3, z0 + 0.3), (x1 - 0.3, z0 + 0.3), (x1 - 0.3, z1 - 0.3), (x0 + 0.3, z1 - 0.3)):
        lathe(m, (fx, h, fz), [(0.26, 0.0), (0.26, 0.3), (0.12, 0.5), (0.2, 0.7), (0.0, 1.0)], 5, "white")


def west_front(m, xa, xb, zf, h, peak, t=0.6, bells=0):
    """A church's front on the plaza (at -z): a wall risen into a curved gable capped in limewash, the great door in a stone
    surround, a round window, `bells` openings with their bells in the gable (an espadana), a cross on the peak."""
    w = xb - xa
    cx = (xa + xb) / 2
    block(m, xa, xb, -SKIRT, h, zf, zf + t, "plaster")
    hw = w / 2
    prof = [(-hw, 0.0), (-hw + 0.5, 0.3), (-hw + 0.9, peak * 0.42), (-hw * 0.42, peak * 0.5), (-hw * 0.34, peak * 0.86), (0.0, peak), (hw * 0.34, peak * 0.86),
            (hw * 0.42, peak * 0.5), (hw - 0.9, peak * 0.42), (hw - 0.5, 0.3), (hw, 0.0)]
    for k in range(len(prof) - 1):
        (ua, va), (ub, vb) = prof[k], prof[k + 1]
        for zz, look in ((zf, (cx, h, zf + 3.0)), (zf + t, (cx, h, zf - 3.0))):
            m.face([(cx + ua, h, zz), (cx + ub, h, zz), (cx + ub, h + vb, zz), (cx + ua, h + va, zz)], "plaster", uvs=C._win(np.random.default_rng(k + 3)), out=look)
        m.face([(cx + ua, h + va, zf - 0.05), (cx + ub, h + vb, zf - 0.05), (cx + ub, h + vb, zf + t + 0.05), (cx + ua, h + va, zf + t + 0.05)], "white",
               out=(cx, h - 2.0, zf + t / 2))
    dw = min(2.6, w * 0.3)
    dh = dw * 1.45
    decal(m, (cx, dh / 2, zf), dw, dh, FRONT, "door", 0.05)
    for sgn in (-1, 1):
        box(m, cx + sgn * (dw / 2 + 0.3) - 0.24, cx + sgn * (dw / 2 + 0.3) + 0.24, -0.2, dh + 0.5, zf - 0.32, zf, "stone")
    box(m, cx - dw / 2 - 0.7, cx + dw / 2 + 0.7, dh + 0.3, dh + 0.85, zf - 0.38, zf, "stone")
    for k in range(4):   # a little broken pediment over the door, a niche in it
        t0, t1 = k / 4, (k + 1) / 4
        for sgn in (-1, 1):
            m.face([(cx + sgn * (dw / 2 + 0.7) * (1 - t0), dh + 0.85, zf - 0.3), (cx + sgn * (dw / 2 + 0.7) * (1 - t1), dh + 0.85, zf - 0.3),
                    (cx + sgn * (dw / 2 + 0.7) * (1 - t1), dh + 0.85 + 1.0 * t1, zf - 0.3), (cx + sgn * (dw / 2 + 0.7) * (1 - t0), dh + 0.85 + 1.0 * t0, zf - 0.3)],
                   "white", out=(cx, dh, zf + 2.0))
    decal(m, (cx, min(h - 1.0, dh + 2.6), zf), 1.25, 1.25, FRONT, "dark", 0.05)
    lathe(m, (cx, min(h - 1.0, dh + 2.6), zf - 0.02), [(0.82, -0.05), (0.82, 0.05)], 10, "white", sx=1.0, sz=0.01) if False else None
    for k in range(bells):
        bx = cx + (k - (bells - 1) / 2) * 1.5
        by = h + peak * (0.5 if bells > 1 and k != (bells - 1) / 2 else 0.6) - 0.3
        decal(m, (bx, by, zf), 0.85, 1.35, FRONT, "dark", 0.05)
        decal(m, (bx, by, zf + t), 0.85, 1.35, BACK, "dark", 0.05)
        lathe(m, (bx, by - 0.5, zf - 0.14), [(0.0, 0.6), (0.2, 0.52), (0.3, 0.2), (0.38, 0.0), (0.0, 0.0)], 6, "bronze")
    m.bar((cx, h + peak - 0.05, zf + t / 2), (cx, h + peak + 1.5, zf + t / 2), 0.1, "iron", sides=4)
    m.bar((cx - 0.45, h + peak + 0.95, zf + t / 2), (cx + 0.45, h + peak + 0.95, zf + t / 2), 0.1, "iron", sides=4)
    box(m, xa - 0.2, xb + 0.2, -0.3, 0.16, zf - 1.3, zf, "stone")
    box(m, xa + 0.4, xb - 0.4, -0.3, 0.08, zf - 1.9, zf - 1.3, "stone")


def iglesia(m, W, L, h, towers=1, tower_w=4.0, tower_h=14.0, crossing=0.0, aisle=0.0, bells=0, peak=4.0):
    """A church of the Spanish Indies, its west front on the plaza at -z and the nave running back along z: a nave under barrel
    tile with buttresses (or lower aisles under lean-to roofs), `towers` bell towers at the front corners, a dome on a drum over
    the crossing when `crossing` is its radius, a polygonal apse at the east end."""
    zf = -L / 2 + 1.9
    zb = L / 2 - 2.3
    nw = W / 2 - aisle - (tower_w * 0.42 if towers and aisle == 0.0 else 0.25)
    z0 = zf + 0.5
    shell(m, -nw, nw, z0, zb, h, dado=None)
    rise = nw * 0.6
    roof_gable(m, -nw, nw, z0, zb, h, rise, eave=0.35, verge=0.0, along="z")
    n = max(2, int((zb - z0) / 4.0))
    zs = [z0 + (zb - z0) * (k + 0.5) / n for k in range(n)]
    if aisle > 0.0:
        ha = h * 0.55
        for sgn, face in ((-1, LEFT), (1, RIGHT)):
            xa, xb = sgn * nw, sgn * (nw + aisle)
            lo, hi = min(xa, xb), max(xa, xb)
            az0, az1 = z0 + (tower_w if towers else 1.0), zb - 0.8
            ctr = ((lo + hi) / 2, 2.0, (az0 + az1) / 2)
            wall(m, (xb, az0), (xb, az1), -SKIRT, ha, "plaster", ctr)
            wall(m, (lo, az0), (hi, az0), -SKIRT, ha + aisle * 0.5, "plaster", ctr)
            wall(m, (lo, az1), (hi, az1), -SKIRT, ha + aisle * 0.5, "plaster", ctr)
            fill(m, [(xb + sgn * 0.35, ha - 0.15, az0 - 0.2), (xb + sgn * 0.35, ha - 0.15, az1 + 0.2), (xa, ha + aisle * 0.5, az1 + 0.2), (xa, ha + aisle * 0.5, az0 - 0.2)], "tile",
                 out=ctr, udir=(0, 0, 1))
            for z in zs:
                if az0 + 0.8 < z < az1 - 0.8:
                    decal(m, _on(face, z, ha * 0.55, 0.0, nw + aisle), 0.8, 1.7, face, "arch", 0.04)
                    decal(m, _on(face, z, h - 1.3, 0.0, nw), 0.7, 1.2, face, "dark", 0.04)
    else:
        for z in zs:
            for face in (LEFT, RIGHT):
                decal(m, _on(face, z, h * 0.66, 0.0, nw), 0.9, 2.0, face, "arch", 0.04)
        for k in range(n + 1):
            z = z0 + (zb - z0) * k / n
            if towers and z < z0 + tower_w + 0.4:
                continue
            for face in (LEFT, RIGHT):
                buttress(m, face, nw, min(max(z, z0 + 0.6), zb - 0.6), h - 0.6)
        door(m, RIGHT, nw, zs[len(zs) // 2] - 1.9, 1.5, 2.6, "door", surround="stone", arch=True, step=True)
    # the front, between the towers or across the whole nave
    if towers == 2:
        west_front(m, -nw + 0.0, nw - 0.0, zf, h + 0.6, peak, bells=bells)
    elif towers == 1:
        west_front(m, -nw - 0.3, nw + 0.3, zf, h + 0.6, peak, bells=bells)
    else:
        west_front(m, -nw - 0.4, nw + 0.4, zf, h + 0.6, peak, bells=bells)
    for k in range(towers):
        sgn = -1 if k == 0 else 1
        xo = sgn * (W / 2)
        xi = sgn * (W / 2 - tower_w)
        bell_tower(m, min(xo, xi), max(xo, xi), zf - 0.35, zf - 0.35 + tower_w, tower_h)
    # the crossing's dome
    if crossing > 0.0:
        cz = zb - crossing - 1.0
        r = crossing
        block(m, -r - 0.3, r + 0.3, h, h + rise + 0.5, cz - r - 0.3, cz + r + 0.3, "plaster")
        lathe(m, (0.0, h + rise + 0.5, cz), [(r, 0.0), (r, 1.7), (r + 0.15, 1.75), (r + 0.15, 1.95)], 8, "plaster", rep=1)
        for q in range(8):
            a = math.pi * 2 * (q + 0.5) / 8
            nrm = (math.cos(a), math.sin(a))
            rr = r * math.cos(math.pi / 8)
            decal(m, (rr * nrm[0], h + rise + 1.35, cz + rr * nrm[1]), 0.5, 1.0, nrm, "dark", 0.03)
        dome(m, (0.0, h + rise + 2.45, cz), r + 0.05, "tile", n=8, lantern=True, cross=True)
    # the apse
    ah = h - 1.4
    aw = nw - 0.8
    apse = [(aw, zb), (aw * 0.7, zb + 1.5), (0.0, zb + 2.2), (-aw * 0.7, zb + 1.5), (-aw, zb)]
    for k in range(len(apse) - 1):
        wall(m, apse[k], apse[k + 1], -SKIRT, ah, "plaster", (0.0, 3.0, zb - 2.0))
        fill(m, [(apse[k][0], ah, apse[k][1]), (apse[k + 1][0], ah, apse[k + 1][1]), (0.0, ah + 1.7, zb)], "tile", out=(0.0, 0.0, zb),
             udir=(apse[k + 1][0] - apse[k][0], 0, apse[k + 1][1] - apse[k][1]))
    decal(m, (0.0, ah * 0.6, zb + 2.2 - 0.02), 0.6, 1.3, BACK, "dark", 0.0) if False else None


def b_cv_chapel(m):             # the town's chapel (a small town's church): a nave, the front risen into an espadana with one bell
    iglesia(m, 6.4, 12.4, 5.0, towers=0, bells=1, peak=4.2)


def b_cv_church(m):             # the parish church: a bell tower on the front's left, a curved gable, buttresses, an apse
    iglesia(m, 9.6, 19.2, 7.6, towers=1, tower_w=3.8, tower_h=14.5, peak=3.6)


def b_cv_cathedral(m):          # the cathedral: two towers, a dome over the crossing
    iglesia(m, 11.8, 19.8, 9.0, towers=2, tower_w=3.6, tower_h=15.2, crossing=2.3, peak=4.0)


def b_cv_twin_cathedral(m):     # the great cathedral: taller twin towers, aisles under lean-to roofs, a larger dome
    iglesia(m, 14.2, 24.2, 10.5, towers=2, tower_w=3.9, tower_h=15.6, crossing=2.7, aisle=2.4, peak=4.2)


def b_cv_mansion(m):            # a great house on the plaza: two storeys, a stone portal with the family's arms, a long balcony
    w, d = 8.4, 5.8
    casa(m, w, d, 2, "hip", seed=64, balc=False, rise=1.9, wall_h=6.0)
    balcony(m, FRONT, d / 2, -w / 2 + 0.5, w / 2 - 0.5, 3.4, roofed=False)
    box(m, -0.4, 0.4, 2.75, 3.3, -d / 2 - 0.12, -d / 2, "stone")
    lathe(m, (0.0, 3.0, -d / 2 - 0.13), [(0.0, -0.22), (0.2, -0.08), (0.2, 0.14), (0.0, 0.22)], 6, "gold", sx=1.0, sz=0.2)



def rampart(m, poly, h, batter=0.9, reg="render", foot="coral", top="stone", cordon=True, closed=True, skip=()):
    """A rampart on the ground polygon `poly` ((x, z) corners, counter-clockwise seen from above with the field outside): faces
    leaning out `batter` at the foot up to 55 % of the height, a pale cordon at the top, the platform paved. `skip` the edges
    (by index) left open (a neighbour stands there)."""
    n = len(poly)
    cx, cz = sum(q[0] for q in poly) / n, sum(q[1] for q in poly) / n
    ctr = (cx, h / 2, cz)

    def out(q, d):
        dx, dz = q[0] - cx, q[1] - cz
        ln = math.hypot(dx, dz) or 1.0
        return (q[0] + dx / ln * d, q[1] + dz / ln * d)
    hb = h * 0.55
    for k in range(n if closed else n - 1):
        if k in skip:
            continue
        a, b = poly[k], poly[(k + 1) % n]
        fa, fb = out(a, batter), out(b, batter)
        ud = (b[0] - a[0], 0.0, b[1] - a[1])
        fill(m, [(fa[0], -SKIRT, fa[1]), (fb[0], -SKIRT, fb[1]), (fb[0], 0.9, fb[1]), (fa[0], 0.9, fa[1])], foot, out=ctr, udir=ud)
        ta, tb = out(a, batter * (1 - 0.9 / hb) if hb > 0.9 else 0.0), out(b, batter * (1 - 0.9 / hb) if hb > 0.9 else 0.0)
        fill(m, [(fa[0], 0.9, fa[1]), (fb[0], 0.9, fb[1]), (b[0], hb, b[1]), (a[0], hb, a[1])], reg, out=ctr, udir=ud)
        fill(m, [(a[0], hb, a[1]), (b[0], hb, b[1]), (b[0], h, b[1]), (a[0], h, a[1])], reg, out=ctr, udir=ud)
        if cordon:
            ca, cb = out(a, 0.2), out(b, 0.2)
            for (y0, y1, d0, d1) in ((h - 0.2, h - 0.03, 0.0, 0.2), (h - 0.03, h + 0.14, 0.2, 0.2), (h + 0.14, h + 0.2, 0.2, 0.0)):
                p0, p1, p2, p3 = out(a, d0), out(b, d0), out(b, d1), out(a, d1)
                m.face([(p0[0], y0, p0[1]), (p1[0], y0, p1[1]), (p2[0], y1, p2[1]), (p3[0], y1, p3[1])], "white", out=ctr)
    fill(m, [(q[0], h, q[1]) for q in poly], top, out=(cx, h - 3.0, cz), udir=(1, 0, 0))


def parapet_run(m, a, b, y, hgt=1.2, thick=1.3, gaps=1, reg="render", inset=None, gap_w=1.3, cap="white"):
    """A thick parapet along the edge a to b (x, z) of a platform at height y, standing `inset` in from the edge, cut by `gaps`
    cannon embrasures; its top splays down outward."""
    A, B = Vector((a[0], y, a[1])), Vector((b[0], y, b[1]))
    d = (B - A)
    ln = d.length
    d.normalize()
    pieces = []
    if gaps <= 0:
        pieces = [(0.0, ln)]
    else:
        step = ln / gaps
        prev = 0.0
        for g in range(gaps):
            c = step * (g + 0.5)
            pieces.append((prev, c - gap_w / 2))
            prev = c + gap_w / 2
        pieces.append((prev, ln))
    for (s0, s1) in pieces:
        if s1 - s0 < 0.2:
            continue
        p0 = A + d * s0 + Vector((0, hgt / 2, 0))
        p1 = A + d * s1 + Vector((0, hgt / 2, 0))
        slab(m, p0, p1, (0, 1, 0), hgt, thick, reg)
        slab(m, p0 + Vector((0, hgt / 2 + 0.05, 0)), p1 + Vector((0, hgt / 2 + 0.05, 0)), (0, 1, 0), 0.1, thick + 0.12, cap)


def b_lm_bast_wall(m):          # the harbour's sea wall, one 8.4 m length (the pieces stand end to end along the shore, the sea at -z):
    # a battered face on the water, a cordon, a thick parapet with an embrasure, the walk behind it, a plain wall to the town
    L, h = 8.5, 4.4
    x0, x1, zs, zl = -L / 2, L / 2, -2.5, 3.1
    ctr = (0, h / 2, 0.3)
    hb = h * 0.55
    # the sea face: a foot of coral stone, the render leaning in above it, upright to the cordon
    fill(m, [(x0, -SKIRT, zs - 0.8), (x1, -SKIRT, zs - 0.8), (x1, 0.9, zs - 0.5), (x0, 0.9, zs - 0.5)], "coral", out=ctr, udir=(1, 0, 0))
    fill(m, [(x0, 0.9, zs - 0.5), (x1, 0.9, zs - 0.5), (x1, hb, zs), (x0, hb, zs)], "render", out=ctr, udir=(1, 0, 0))
    fill(m, [(x0, hb, zs), (x1, hb, zs), (x1, h, zs), (x0, h, zs)], "render", out=ctr, udir=(1, 0, 0))
    for (y0, y1, d0, d1) in ((h - 0.2, h - 0.03, 0.0, 0.2), (h - 0.03, h + 0.14, 0.2, 0.2), (h + 0.14, h + 0.2, 0.2, 0.0)):
        m.face([(x0, y0, zs - d0), (x1, y0, zs - d0), (x1, y1, zs - d1), (x0, y1, zs - d1)], "white", out=ctr)
    wall(m, (x1, zl), (x0, zl), -SKIRT, h, "render", ctr)
    for xx, look in ((x0, (x0 + 2, h / 2, 0)), (x1, (x1 - 2, h / 2, 0))):   # the ends (a neighbour stands a step off)
        fill(m, [(xx, -SKIRT, zs - 0.8), (xx, -SKIRT, zl), (xx, h, zl), (xx, h, zs), (xx, hb, zs)], "render", out=look, udir=(0, 0, 1))
    flat(m, x0, x1, zs, zl, h, "stone", True)
    parapet_run(m, (x0, zs + 0.7), (x1, zs + 0.7), h, gaps=1)
    box(m, x0, x1, h, h + 0.5, zl - 0.35, zl, "render")
    box(m, x0 - 0.02, x1 + 0.02, h + 0.5, h + 0.6, zl - 0.4, zl + 0.05, "white")


def b_lm_baluarte(m):           # a baluarte of the sea wall: a pointed bastion standing into the harbour, embrasures on its two faces, a garita at
    # its salient, a ramp up from the town, the colours on a staff
    h = 5.6
    poly = [(-6.6, 4.6), (-6.6, -0.6), (0.0, -5.0), (6.6, -0.6), (6.6, 4.6)]   # (counter-clockwise from above is +x to -z here: the faces look out)
    rampart(m, poly[::-1], h, batter=0.9)
    for a, b, g in ((poly[1], poly[2], 2), (poly[2], poly[3], 2), (poly[0], poly[1], 1), (poly[3], poly[4], 1)):
        ax, az = a[0] * 0.9, a[1] * 0.9 + 0.1
        bx, bz = b[0] * 0.9, b[1] * 0.9 + 0.1
        parapet_run(m, (ax, az), (bx, bz), h, gaps=g, thick=1.1)
    sub = M()
    b_fort_garita(sub)
    put(m, sub, (0.0, h, -5.0 + 0.15))
    # the ramp from the town, and a low wall round the gorge
    fill(m, [(-2.0, 0.0, 9.6), (2.0, 0.0, 9.6), (2.0, h, 4.6), (-2.0, h, 4.6)], "stone", out=(0, -3, 7), udir=(1, 0, 0))
    for sx in (-2.0, 2.0):
        ids = [m.v((sx, -SKIRT, 9.6), "render", 0.1, 0.1), m.v((sx, -SKIRT, 4.6), "render", 0.6, 0.1), m.v((sx, h, 4.6), "render", 0.6, 0.6), m.v((sx, 0.0, 9.6), "render", 0.1, 0.3)]
        nn = (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]])
        if nn.dot(Vector((sx, 0, 0))) < 0:
            ids = ids[::-1]
        m.quad(*ids)
    for (a, b) in (((-6.6, 4.25), (-2.2, 4.25)), ((2.2, 4.25), (6.6, 4.25))):
        box(m, a[0], b[0], h, h + 0.55, a[1] - 0.35, a[1], "render")
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (4.6, h, 2.6))


# ---------------------------------------------------------------------------------------------------------------------------------
# the West's landmark forts (2026-11-16): the Spanish Main's castillos as the 1650s knew them, on the kit's footprints
# (sim/mapgen.gd TP_FOOT; a model is fitted into the old mesh's bounds by view3d._town_lm_row). The street / the water at -z.
def _area2(poly):
    n = len(poly)
    return sum(poly[k][0] * poly[(k + 1) % n][1] - poly[(k + 1) % n][0] * poly[k][1] for k in range(n))


def offs(poly, d):
    """The ground polygon (x, z) moved out by d (in by a negative d), its corners mitred."""
    n = len(poly)
    sg = 1.0 if _area2(poly) > 0 else -1.0
    res = []
    for k in range(n):
        p0, p1, p2 = poly[k - 1], poly[k], poly[(k + 1) % n]
        e0 = (p1[0] - p0[0], p1[1] - p0[1])
        e1 = (p2[0] - p1[0], p2[1] - p1[1])
        l0, l1 = math.hypot(*e0) or 1.0, math.hypot(*e1) or 1.0
        n0 = (e0[1] / l0 * sg, -e0[0] / l0 * sg)
        n1 = (e1[1] / l1 * sg, -e1[0] / l1 * sg)
        bx, bz = n0[0] + n1[0], n0[1] + n1[1]
        bl = math.hypot(bx, bz)
        if bl < 1e-6:
            bx, bz, c = n0[0], n0[1], 1.0
        else:
            bx, bz = bx / bl, bz / bl
            c = max(bx * n0[0] + bz * n0[1], 0.4)
        res.append((p1[0] + bx * d / c, p1[1] + bz * d / c))
    return res


def scarp(m, poly, h, y0=0.0, batter=1.0, reg="render", foot="coral", foot_h=0.9, cordon=True, skip=(), cord="white"):
    """The faces of a rampart round the trace `poly` (at the cordon), from y0 up h: each leans out `batter` at its foot up to 55 %
    of the height (its own lean, the corners mitred), a foot of bared stone, a cordon. `skip` the edges left open."""
    n = len(poly)
    hb = h * 0.55
    fh = min(foot_h, hb * 0.6)
    base = offs(poly, batter)
    mid = offs(poly, batter * (1.0 - fh / hb))
    ins = offs(poly, -2.0)
    yb = y0 - SKIRT if y0 <= 0.01 else y0
    cs = [poly, offs(poly, 0.2)]
    for k in range(n):
        if k in skip:
            continue
        j = (k + 1) % n
        a, b = poly[k], poly[j]
        look = ((ins[k][0] + ins[j][0]) / 2, y0 + h / 2, (ins[k][1] + ins[j][1]) / 2)
        ud = (b[0] - a[0], 0.0, b[1] - a[1])
        if foot:
            fill(m, [(base[k][0], yb, base[k][1]), (base[j][0], yb, base[j][1]), (mid[j][0], y0 + fh, mid[j][1]), (mid[k][0], y0 + fh, mid[k][1])],
                 foot, out=look, udir=ud)
            fill(m, [(mid[k][0], y0 + fh, mid[k][1]), (mid[j][0], y0 + fh, mid[j][1]), (b[0], y0 + hb, b[1]), (a[0], y0 + hb, a[1])], reg, out=look, udir=ud)
        else:
            fill(m, [(base[k][0], yb, base[k][1]), (base[j][0], yb, base[j][1]), (b[0], y0 + hb, b[1]), (a[0], y0 + hb, a[1])], reg, out=look, udir=ud)
        fill(m, [(a[0], y0 + hb, a[1]), (b[0], y0 + hb, b[1]), (b[0], y0 + h, b[1]), (a[0], y0 + h, a[1])], reg, out=look, udir=ud)
        if cordon:
            for (ya, yc, d0, d1) in ((h - 0.2, h - 0.03, 0, 1), (h - 0.03, h + 0.14, 1, 1), (h + 0.14, h + 0.2, 1, 0)):
                m.face([(cs[d0][k][0], y0 + ya, cs[d0][k][1]), (cs[d0][j][0], y0 + ya, cs[d0][j][1]), (cs[d1][j][0], y0 + yc, cs[d1][j][1]),
                        (cs[d1][k][0], y0 + yc, cs[d1][k][1])], cord, out=look)


def pave(m, polys, y, reg="stone"):
    """Convex ground polygons paved at height y."""
    for q in polys:
        cx, cz = sum(c[0] for c in q) / len(q), sum(c[1] for c in q) / len(q)
        fill(m, [(c[0], y, c[1]) for c in q], reg, out=(cx, y - 3.0, cz), udir=(1, 0, 0))


def gun(m, at=(0, 0, 0), yaw=0.0, ln=2.3, reg="iron"):
    """A gun on its truck carriage, the muzzle toward -z (turned by yaw), standing on `at`."""
    sub = M()
    for sx in (-0.34, 0.34):
        box(sub, sx - 0.07, sx + 0.07, 0.22, 0.62, -0.75, 0.75, "wood_dk")
    box(sub, -0.34, 0.34, 0.2, 0.3, -0.7, 0.7, "wood_dk")
    for sz in (-0.5, 0.5):
        for sx in (-0.45, 0.45):
            sub.bar((sx - 0.05, 0.2, sz), (sx + 0.05, 0.2, sz), 0.4, "wood_dk", sides=6)
    sub.bar((0.0, 0.72, 0.85), (0.0, 0.76, 0.85 - ln), 0.34, reg, sides=6, w1=0.22)
    sub.bar((0.0, 0.76, 0.85 - ln), (0.0, 0.76, 0.75 - ln), 0.3, reg, sides=6)
    put(m, sub, at, yaw=yaw)


def parapets(m, poly, y, edges=None, inset=0.7, every=5.5, thick=1.1, hgt=1.2, reg="render", guns=0, gaps=None, gun_reg="iron", cap="white"):
    """Parapets along the trace's edges at height y, an embrasure about each `every` metres (or `gaps`[edge]); `guns` n: a gun
    behind every n-th embrasure."""
    n = len(poly)
    inn = offs(poly, -inset)
    sg = 1.0 if _area2(poly) > 0 else -1.0
    cnt = 0
    for k in (range(n) if edges is None else edges):
        a, b = inn[k], inn[(k + 1) % n]
        ln = math.hypot(b[0] - a[0], b[1] - a[1])
        if ln < 0.6:
            continue
        g = int(ln / every) if gaps is None else int(gaps.get(k, 0))
        parapet_run(m, a, b, y, hgt=hgt, thick=thick, gaps=g, reg=reg, cap=cap)
        dx, dz = (b[0] - a[0]) / ln, (b[1] - a[1]) / ln
        nx, nz = dz * sg, -dx * sg
        for q in range(g):
            cnt += 1
            if guns and cnt % guns == 0:
                c = (a[0] + dx * ln / g * (q + 0.5), a[1] + dz * ln / g * (q + 0.5))
                gun(m, (c[0] - nx * 1.3, y, c[1] - nz * 1.3), yaw=math.atan2(-nx, -nz), reg=gun_reg)


def garita_on(m, poly, k, y):
    """A garita on corner k of the trace, looking out along the corner."""
    o = offs(poly, 1.0)[k]
    q = poly[k]
    dx, dz = o[0] - q[0], o[1] - q[1]
    sub = M()
    b_fort_garita(sub)
    put(m, sub, (q[0], y, q[1]), yaw=math.atan2(-dx, -dz))


def star_trace(X, Z, s=4.0, f=2.6, g=5.5):
    """A square fort's trace with an arrowhead bastion on each corner: the curtains at +-X / +-Z, a bastion's flanks `s` from the
    corner and `f` long, its salient `g` out along both axes. Returns the trace, the bastions' tops (convex polygons) and the
    salients' indices."""
    tr, tops, sal = [], [], []
    for sx, sz in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
        cc = (sx * X, sz * Z)
        p1, p2 = (sx * (X - s), sz * Z), (sx * (X - s), sz * (Z + f))
        ss = (sx * (X + g), sz * (Z + g))
        q2, q1 = (sx * (X + f), sz * (Z - s)), (sx * X, sz * (Z - s))
        seq = [q1, q2, ss, p2, p1] if sx * sz > 0 else [p1, p2, ss, q2, q1]
        sal.append(len(tr) + 2)
        tr += seq
        tops += [[p1, p2, ss, cc], [cc, ss, q2, q1]]
    return tr, tops, sal


def court(m, X, Z, cx, cz, h, reg="render", floor="earth", y0=0.0):
    """A fort's terreplein between the curtains (+-X, +-Z) and its court (+-cx, +-cz): the walk paved at h, the court's walls
    down to its floor."""
    pave(m, [[(-X, Z), (X, Z), (cx, cz), (-cx, cz)], [(X, -Z), (-X, -Z), (-cx, -cz), (cx, -cz)],
             [(X, Z), (X, -Z), (cx, -cz), (cx, cz)], [(-X, -Z), (-X, Z), (-cx, cz), (-cx, -cz)]], y0 + h)
    wall(m, (-cx, cz), (cx, cz), y0, y0 + h, reg, (0, y0 + 2, cz + 5))
    wall(m, (cx, -cz), (-cx, -cz), y0, y0 + h, reg, (0, y0 + 2, -cz - 5))
    wall(m, (cx, cz), (cx, -cz), y0, y0 + h, reg, (cx + 5, y0 + 2, 0))
    wall(m, (-cx, -cz), (-cx, cz), y0, y0 + h, reg, (-cx - 5, y0 + 2, 0))
    flat(m, -cx, cx, -cz, cz, y0 + 0.12, floor)


def ramp(m, x0, x1, z0, z1, h, y0=0.12, reg="stone", side="render"):
    """A ramp rising along x from (x0, y0) to (x1, y0 + h), between z0 and z1."""
    fill(m, [(x0, y0, z0), (x1, y0 + h, z0), (x1, y0 + h, z1), (x0, y0, z1)], reg, out=((x0 + x1) / 2, y0 - 3, (z0 + z1) / 2), udir=(0, 0, 1))
    for zz, oz in ((z0, z1), (z1, z0)):
        fill(m, [(x0, y0, zz), (x1, y0, zz), (x1, y0 + h, zz)], side, out=((x0 + x1) / 2, y0 + h / 2, oz), udir=(1, 0, 0))


def portal(m, x, zf, w=2.4, h=3.2, depth=1.3, top=4.6, arms=True):
    """A gate standing proud of a curtain's face (the face at z = -zf, the field at -z): a stone block, a round-headed door, the
    arms over it, a plank bridge to it."""
    z1, z0 = -zf, -zf - depth
    block(m, x - w / 2 - 1.0, x + w / 2 + 1.0, -SKIRT, top, z0, z1, "stone")
    box(m, x - w / 2 - 1.2, x + w / 2 + 1.2, top, top + 0.3, z0 - 0.15, z1, "white")
    decal(m, (x, h / 2, z0), w, h, FRONT, "arch", 0.03)
    decal(m, (x, h / 2 - 0.15, z0), w - 0.5, h - 0.5, FRONT, "door", 0.05)
    for sgn in (-1, 1):
        box(m, x + sgn * (w / 2 + 0.3) - 0.2, x + sgn * (w / 2 + 0.3) + 0.2, 0.0, h + 0.3, z0 - 0.16, z0, "white")
    box(m, x - w / 2 - 0.6, x + w / 2 + 0.6, h + 0.3, h + 0.55, z0 - 0.2, z0, "white")
    if arms:
        box(m, x - 0.45, x + 0.45, h + 0.65, top - 0.15, z0 - 0.1, z0, "gold")
        box(m, x - 0.3, x + 0.3, h + 0.8, top - 0.4, z0 - 0.14, z0 - 0.1, "trim")
    C.deck(m, x - w / 2 - 0.1, x + w / 2 + 0.1, z0 - 3.4, z0, 0.22, "wood", rep=2)
    for sgn in (-1, 1):
        m.bar((x + sgn * (w / 2), 0.25, z0 - 3.3), (x + sgn * (w / 2), 1.1, z0 - 3.3), 0.16, "wood_dk", sides=4)
        m.bar((x + sgn * (w / 2), 1.0, z0 - 3.3), (x + sgn * (w / 2), 2.9, z0 - 0.1), 0.05, "iron", sides=3)


def quarters(m, x0, x1, z0, z1, h=3.0, y0=0.12, along="x", roof="tile", reg="plaster", doors=1, face=FRONT):
    """A plain range inside a fort (barracks, the governor's lodging): limewashed walls under a hipped tile roof, doors and
    shuttered windows on one long face."""
    ctr = ((x0 + x1) / 2, y0 + h / 2, (z0 + z1) / 2)
    wall(m, (x0, z0), (x1, z0), y0, y0 + h, reg, ctr)
    wall(m, (x1, z1), (x0, z1), y0, y0 + h, reg, ctr)
    wall(m, (x0, z1), (x0, z0), y0, y0 + h, reg, ctr)
    wall(m, (x1, z0), (x1, z1), y0, y0 + h, reg, ctr)
    if roof == "flat":
        flat(m, x0, x1, z0, z1, y0 + h, "azotea")
        box(m, x0 - 0.1, x1 + 0.1, y0 + h, y0 + h + 0.25, z0 - 0.1, z0 + 0.2, "white")
        box(m, x0 - 0.1, x1 + 0.1, y0 + h, y0 + h + 0.25, z1 - 0.2, z1 + 0.1, "white")
    else:
        roof_hip(m, x0, x1, z0, z1, y0 + h, min(x1 - x0, z1 - z0) * 0.32, eave=0.35, along=along)
    if face[0] == 0:
        zz = z0 if face[1] < 0 else z1
        ln, mid = x1 - x0, (x0 + x1) / 2
        n = max(2, int(ln / 2.4))
        for k in range(n):
            al = x0 + ln * (k + 0.5) / n
            if doors and (k == n // 2 or (doors > 1 and k in (0, n - 1))):
                decal(m, (al, y0 + 1.1, zz), 1.2, 2.2, face, "door", 0.04)
            else:
                decal(m, (al, y0 + 1.6, zz), 0.8, 1.1, face, "shutter", 0.04)
    else:
        xx = x0 if face[0] < 0 else x1
        ln = z1 - z0
        n = max(2, int(ln / 2.4))
        for k in range(n):
            al = z0 + ln * (k + 0.5) / n
            if doors and (k == n // 2 or (doors > 1 and k in (0, n - 1))):
                decal(m, (xx, y0 + 1.1, al), 1.2, 2.2, face, "door", 0.04)
            else:
                decal(m, (xx, y0 + 1.6, al), 0.8, 1.1, face, "shutter", 0.04)


def cubo(m, cx, cz, r, h, n=10, y0=0.0, reg="render", foot="coral", cren=True, cap=None, batter=0.8):
    """A round tower: a flared foot, a cordon, a paved top behind merlons (`cren`) or a parapet with embrasures; `cap` "tile" a
    conical roof."""
    yb = y0 - SKIRT if y0 <= 0.01 else y0
    hb = h * 0.5
    lathe(m, (cx, 0.0, cz), [(r + batter, yb), (r + batter * 0.55, y0 + 0.9)], n, foot or reg, rep=4)
    lathe(m, (cx, 0.0, cz), [(r + batter * 0.55, y0 + 0.9), (r, y0 + hb), (r, y0 + h - 0.2)], n, reg, rep=3)
    lathe(m, (cx, 0.0, cz), [(r, y0 + h - 0.2), (r + 0.2, y0 + h - 0.03), (r + 0.2, y0 + h + 0.14), (r, y0 + h + 0.2)], n, "white", rep=3)
    ring = [(cx + r * math.cos(2 * math.pi * k / n), cz + r * math.sin(2 * math.pi * k / n)) for k in range(n)]
    pave(m, [ring], y0 + h)
    inn = offs(ring, -0.45)
    for k in range(n):
        a, b = inn[k], inn[(k + 1) % n]
        if cap:
            parapet_run(m, a, b, y0 + h, hgt=1.5, thick=0.7, gaps=0, reg=reg)
        elif cren:
            parapet_run(m, a, b, y0 + h, hgt=(1.7 if k % 2 == 0 else 0.8), thick=0.7, gaps=0, reg=reg)
        else:
            parapet_run(m, a, b, y0 + h, hgt=1.2, thick=0.8, gaps=(1 if k % 2 == 0 else 0), reg=reg, gap_w=1.0)
    if cap:
        lathe(m, (cx, y0 + h + 1.5, cz), [(r + 0.45, 0.0), (0.0, r * 1.15)], n, cap, rep=4)
        lathe(m, (cx, y0 + h + 1.5 + r * 1.15, cz), [(0.08, -0.1), (0.08, 0.5), (0.0, 0.6)], 4, "iron")


def b_lm_fuerza(m):             # the Castillo de la Real Fuerza (Havana): a square with four arrowhead bastions round a small court, a
    # round watchtower on one bastion with its bronze weathervane (the Giraldilla, 1630s), the governor's lodging on the far curtain
    X, h = 6.5, 7.4
    tr, tops, sal = star_trace(X, X, s=3.2, f=2.2, g=5.0)
    scarp(m, tr, h, batter=1.1)
    pave(m, tops, h)
    court(m, X, X, 3.4, 3.4, h)
    parapets(m, tr, h, every=4.6, guns=2)
    for k in (sal[2], sal[3], sal[0]):
        garita_on(m, tr, k, h)
    portal(m, 0.0, X + 0.55, w=2.2, h=3.0, depth=1.2, top=4.4)
    # the tower on the back-left bastion
    tx, tz = -X - 1.6, X + 1.6
    cubo(m, tx, tz, 1.9, 5.6, n=10, y0=h, foot=None, cap=None, cren=False, batter=0.25)
    lathe(m, (tx, h + 5.8, tz), [(1.25, 0.0), (1.25, 2.4)], 8, "render", rep=3)
    lathe(m, (tx, h + 8.2, tz), [(1.4, 0.0), (1.4, 0.2), (1.15, 0.5), (0.7, 1.0), (0.0, 1.3)], 8, "white", rep=3)
    for a in range(4):
        n_ = (math.cos(a * math.pi / 2 + 0.4), math.sin(a * math.pi / 2 + 0.4))
        decal(m, (tx + n_[0] * 1.26, h + 7.0, tz + n_[1] * 1.26), 0.6, 1.3, n_, "arch", 0.01)
    m.bar((tx, h + 9.5, tz), (tx, h + 10.5, tz), 0.06, "iron", sides=4)
    box(m, tx - 0.12, tx + 0.12, h + 10.5, h + 11.2, tz - 0.08, tz + 0.08, "bronze")
    box(m, tx - 0.4, tx + 0.1, h + 10.9, h + 11.0, tz - 0.03, tz + 0.03, "bronze")
    # the lodging over the far curtain, a ramp in the court, the colours
    quarters(m, -4.6, 4.6, X - 2.6, X - 0.2, h=3.2, y0=h, doors=1, face=FRONT)
    ramp(m, -3.2, 2.6, 2.3, 3.4, h - 0.12)
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (X + 2.2, h, X + 2.2))


def b_lm_san_marcos(m):         # the Castillo de San Marcos kind (the full square of the 1670s): four bastions, casemates round a parade,
    # a ravelin before the gate, a tall watch turret on the seaward bastion
    X, h = 11.5, 7.0
    tr, tops, sal = star_trace(X, X, s=5.0, f=3.2, g=7.0)
    scarp(m, tr, h, batter=1.3, foot_h=1.4)
    pave(m, tops, h)
    court(m, X, X, 6.4, 6.4, h, floor="earth")
    parapets(m, tr, h, every=5.0, guns=3)
    for k in (sal[1], sal[2], sal[3]):
        garita_on(m, tr, k, h)
    # the watch turret (a garita grown to a bell tower) on the back-right salient
    tx, tz = X + 5.2, X + 5.2
    lathe(m, (tx, h, tz), [(1.5, 0.0), (1.3, 0.3), (1.3, 5.2)], 8, "render", rep=3)
    lathe(m, (tx, h + 5.2, tz), [(1.3, 0.0), (1.5, 0.1), (1.5, 0.3), (1.2, 0.4)], 8, "white", rep=3)
    lathe(m, (tx, h + 5.6, tz), [(1.2, 0.0), (1.05, 0.5), (0.7, 0.95), (0.0, 1.25)], 8, "tile", rep=3)
    for a in range(4):
        n_ = (math.cos(a * math.pi / 2), math.sin(a * math.pi / 2))
        decal(m, (tx + n_[0] * 1.31, h + 4.1, tz + n_[1] * 1.31), 0.55, 1.2, n_, "arch", 0.01)
    portal(m, 0.0, X + 0.7, w=2.6, h=3.3, depth=1.3, top=4.9)
    # the ravelin: a low triangle before the gate, its own parapet
    rv = [(4.0, -X - 4.6), (0.0, -X - 9.4), (-4.0, -X - 4.6)]
    scarp(m, rv, 3.6, batter=0.8, foot_h=0.8)
    pave(m, [rv], 3.6)
    parapets(m, rv, 3.6, edges=(0, 1), every=6.0, hgt=1.0, thick=0.9)
    # the casemate doors round the parade, the well, the ramp, the colours
    for k in range(4):
        al = -4.8 + 3.2 * k
        decal(m, (al, 1.3, 6.4), 1.3, 2.3, FRONT, "door", 0.04)
        decal(m, (6.4, 1.3, al), 1.3, 2.3, LEFT, "door", 0.04)
        decal(m, (-6.4, 1.3, al), 1.3, 2.3, RIGHT, "door", 0.04)
    sub = M()
    b_well(sub)
    put(m, sub, (0.0, 0.12, 0.6))
    ramp(m, -6.0, 3.8, -6.4, -4.9, h - 0.12)
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (-X - 3.0, h, -X - 3.0))


def b_cv_fort(m):               # a town's old fort (a casa fuerte of the conquest's century): a square of curtains between four round
    # towers with merlons, a keep over the gate side, a lodging in the court
    X, h = 7.0, 5.6
    sq = [(X, X), (-X, X), (-X, -X), (X, -X)]
    scarp(m, sq, h, batter=0.8)
    court(m, X, X, 4.4, 4.4, h)
    parapets(m, sq, h, every=4.5, hgt=1.3, thick=0.8, inset=0.55)
    for sx, sz in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
        cubo(m, sx * X, sz * X, 2.7, h + 1.6, n=10, cren=True)
    portal(m, 0.0, X + 0.45, w=2.2, h=3.0, depth=1.0, top=4.3)
    # the keep: a square tower astride the gate curtain
    block(m, -2.6, 2.6, h, h + 5.0, -X + 0.3, -X + 4.2, "render", top="stone", size=(3.0, 3.0))
    box(m, -2.8, 2.8, h + 5.0, h + 5.25, -X + 0.1, -X + 4.4, "white")
    kp = [(2.6, -X + 4.2), (-2.6, -X + 4.2), (-2.6, -X + 0.3), (2.6, -X + 0.3)]
    inn = offs(kp, -0.3)
    for k in range(4):
        a, b = inn[k], inn[(k + 1) % 4]
        ln = math.hypot(b[0] - a[0], b[1] - a[1])
        nm = int(ln / 1.3)
        for q in range(nm):
            if q % 2 == 0:
                t0, t1 = q / nm, (q + 1) / nm
                parapet_run(m, (lerp(a[0], b[0], t0), lerp(a[1], b[1], t0)), (lerp(a[0], b[0], t1), lerp(a[1], b[1], t1)), h + 5.25, hgt=1.0, thick=0.5, gaps=0)
    decal(m, (0.0, h + 3.0, -X + 0.3), 0.9, 1.5, FRONT, "arch", 0.03)
    decal(m, (0.0, h + 3.0, -X + 4.2), 0.9, 1.5, BACK, "arch", 0.03)
    quarters(m, -4.0, 4.0, 1.4, 4.2, h=3.0, doors=1, face=FRONT)
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (0.0, h + 5.25, -X + 2.3))


def b_lm_harbour_fort(m):       # a harbour battery: a half-round gun platform on the water, a tall square tower (torreon) behind it
    # with its beacon, a walled yard and the guard's lodging
    R, h = 10.2, 4.8
    n = 9
    arc = [(R * math.cos(math.pi + math.pi * k / n), R * math.sin(math.pi + math.pi * k / n) + 1.0) for k in range(n + 1)]   # from -x round by -z to +x
    tr = arc + [(R, 9.6), (-R, 9.6)]
    scarp(m, tr, h, batter=1.0)
    pave(m, [arc], h)
    pave(m, [[(-R, 1.0), (R, 1.0), (R, 9.6), (-R, 9.6)]], h)
    parapets(m, tr, h, edges=range(n), gaps={k: 1 for k in range(n)}, guns=2)
    parapets(m, tr, h, edges=(n, n + 1, n + 2), gaps={}, hgt=1.0, thick=0.7, inset=0.5)
    # the torreon
    tw, th = 3.4, 9.5
    block(m, -tw, tw, h, h + th, 2.6, 2.6 + 2 * tw, "render", top="stone", size=(3.0, 3.0))
    box(m, -tw - 0.2, tw + 0.2, h + th, h + th + 0.25, 2.4, 2.8 + 2 * tw, "white")
    kp = [(tw, 2.6 + 2 * tw), (-tw, 2.6 + 2 * tw), (-tw, 2.6), (tw, 2.6)]
    parapets(m, kp, h + th + 0.25, gaps={0: 1, 1: 1, 2: 1, 3: 1}, hgt=1.1, thick=0.6, inset=0.4)
    decal(m, (0.0, h + 1.25, 2.6), 1.3, 2.4, FRONT, "door", 0.04)
    for yy in (4.2, 7.2):
        decal(m, (0.0, h + yy, 2.6), 0.7, 1.3, FRONT, "arch", 0.03)
        decal(m, (tw, h + yy, 2.6 + tw), 0.7, 1.3, RIGHT, "arch", 0.03)
        decal(m, (-tw, h + yy, 2.6 + tw), 0.7, 1.3, LEFT, "arch", 0.03)
    # the beacon: an iron basket on a post at the tower's corner
    bx, bz = tw - 0.9, 2.6 + 0.9
    m.bar((bx, h + th + 0.25, bz), (bx, h + th + 3.2, bz), 0.14, "wood_dk", sides=5)
    lathe(m, (bx, h + th + 3.2, bz), [(0.15, 0.0), (0.42, 0.5), (0.42, 0.6)], 6, "iron")
    garita_on(m, tr, 0, h)
    garita_on(m, tr, n, h)
    # the way up from the land side, the guard's lodging against the tower, the colours
    fill(m, [(-2.0, 0.0, 15.0), (2.0, 0.0, 15.0), (2.0, h, 9.6), (-2.0, h, 9.6)], "stone", out=(0, -3, 12), udir=(1, 0, 0))
    for sx in (-2.0, 2.0):
        fill(m, [(sx, -SKIRT, 15.0), (sx, -SKIRT, 9.6), (sx, h, 9.6), (sx, 0.0, 15.0)], "render", out=(0, 1, 12), udir=(0, 0, 1))
    quarters(m, 4.2, 9.2, 3.6, 8.4, h=2.8, y0=h, along="z", doors=1, face=LEFT)
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (-6.4, h, 6.4))


def b_lm_fort_charles(m):       # Fort Charles (Port Royal): the English fort in red brick, low and broad, two pointed bastions on the
    # water, stone quoins and a stone cordon, a brick guardhouse, a tall staff
    h = 5.0
    tr = [(13.6, 12.6), (-13.6, 12.6), (-13.6, -3.0), (-9.0, -3.0), (-10.4, -12.4), (-3.6, -6.2), (3.6, -6.2), (10.4, -12.4), (9.0, -3.0), (13.6, -3.0)]
    scarp(m, tr, h, batter=0.6, reg="brick", foot="stone_rough", foot_h=1.0, cord="stone")
    pave(m, [[(13.6, 12.6), (-13.6, 12.6), (-13.6, 8.6), (13.6, 8.6)], [(-13.6, 8.6), (-13.6, -3.0), (-9.6, -3.0), (-9.6, 8.6)],
             [(13.6, -3.0), (13.6, 8.6), (9.6, 8.6), (9.6, -3.0)], [(-9.6, -3.0), (9.6, -3.0), (9.6, -2.2), (-9.6, -2.2)],
             [(-9.0, -3.0), (-10.4, -12.4), (-3.6, -6.2)], [(9.0, -3.0), (3.6, -6.2), (10.4, -12.4)],
             [(-9.0, -3.0), (-3.6, -6.2), (3.6, -6.2), (9.0, -3.0)]], h)
    # the parade: the court between the walks
    wall(m, (-9.6, 8.6), (9.6, 8.6), 0.0, h, "brick", (0, 2, 12))
    wall(m, (9.6, -2.2), (-9.6, -2.2), 0.0, h, "brick", (0, 2, -6))
    wall(m, (9.6, 8.6), (9.6, -2.2), 0.0, h, "brick", (13, 2, 3))
    wall(m, (-9.6, -2.2), (-9.6, 8.6), 0.0, h, "brick", (-13, 2, 3))
    flat(m, -9.6, 9.6, -2.2, 8.6, 0.12, "earth")
    parapets(m, tr, h, edges=(2, 3, 4, 5, 6, 7, 8, 9), every=3.6, reg="brick", guns=2, hgt=1.1, thick=1.0, cap="stone")
    parapets(m, tr, h, edges=(0, 1), gaps={}, reg="brick", hgt=1.0, thick=0.7, inset=0.5, cap="stone")
    # the gate on the land side (+z): a brick arch under a stone pediment
    block(m, -2.6, 2.6, -SKIRT, h + 1.4, 12.6, 13.5, "brick", top="stone")
    decal(m, (0.0, 1.6, 13.5), 2.4, 3.2, BACK, "arch", 0.03)
    decal(m, (0.0, 1.45, 13.5), 1.9, 2.7, BACK, "door", 0.05)
    for sgn in (-1, 1):
        box(m, sgn * 2.3 - 0.3, sgn * 2.3 + 0.3, 0.0, h + 1.4, 13.5, 13.7, "stone")
    box(m, -2.9, 2.9, h + 1.4, h + 1.7, 12.5, 13.8, "stone")
    tri(m, [(-2.9, h + 1.7, 13.75), (2.9, h + 1.7, 13.75), (0.0, h + 3.0, 13.75)], "stone", both=True)
    # the guardhouse and the powder house on the parade, the staff
    quarters(m, -8.4, -1.0, 3.6, 7.8, h=3.0, reg="brick", doors=1, face=FRONT)
    quarters(m, 3.0, 8.2, 4.4, 7.8, h=2.6, reg="brick", doors=1, face=FRONT)
    ramp(m, -8.8, -1.4, -2.2, -0.8, h - 0.12, side="brick")
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (0.0, h, -4.4))


def b_lm_ulua(m):               # San Juan de Ulua (Veracruz) as the flota knew it: a walled square on its reef, the long curtain of
    # the mooring rings toward the port, the tall Caballero Alto on one corner and a round tower on the other, two bastions seaward
    X, Z, h = 13.2, 12.4, 7.0
    tr, tops, sal = star_trace(X, Z, s=4.4, f=2.4, g=4.6)
    scarp(m, tr, h, batter=1.2, foot_h=1.6)
    pave(m, tops, h)
    court(m, X, Z, 8.4, 7.6, h)
    parapets(m, tr, h, every=5.2, guns=3)
    garita_on(m, tr, sal[0], h)
    garita_on(m, tr, sal[1], h)
    # the Caballero Alto on the port side's right corner, the old round tower on its left
    cx, cz = X - 0.6, -Z + 0.6
    block(m, cx - 3.4, cx + 3.4, h, h + 8.6, cz - 3.4, cz + 3.4, "render", top="stone", size=(3.0, 3.0))
    box(m, cx - 3.6, cx + 3.6, h + 8.6, h + 8.85, cz - 3.6, cz + 3.6, "white")
    kp = [(cx + 3.4, cz + 3.4), (cx - 3.4, cz + 3.4), (cx - 3.4, cz - 3.4), (cx + 3.4, cz - 3.4)]
    parapets(m, kp, h + 8.85, gaps={0: 1, 1: 1, 2: 1, 3: 1}, hgt=1.1, thick=0.6, inset=0.4, guns=2)
    for yy in (3.0, 6.2):
        decal(m, (cx, h + yy, cz - 3.4), 0.8, 1.4, FRONT, "arch", 0.03)
        decal(m, (cx - 3.4, h + yy, cz), 0.8, 1.4, LEFT, "arch", 0.03)
    cubo(m, -X + 0.4, -Z + 0.4, 3.0, 4.6, n=10, y0=h, foot=None, cren=False, batter=0.3)
    # the wall of the rings: bronze rings along the port curtain, the water gate
    for k in range(7):
        al = -7.8 + 2.6 * k
        if abs(al) > 1.6:
            box(m, al - 0.22, al + 0.22, 1.5, 1.94, -Z - 0.72, -Z - 0.6, "bronze")
            box(m, al - 0.1, al + 0.1, 1.62, 1.82, -Z - 0.74, -Z - 0.58, "dark")
    portal(m, 0.0, Z + 0.75, w=2.4, h=3.0, depth=1.2, top=4.4)
    # the long quarters and the chapel in the court, the ramp, the colours
    quarters(m, -7.6, 7.6, 4.2, 7.4, h=3.2, doors=2, face=FRONT)
    quarters(m, -8.0, -4.8, -6.6, 2.6, h=2.8, along="z", doors=1, face=RIGHT)
    ramp(m, -3.0, 7.6, -7.6, -6.2, h - 0.12)
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (cx, h + 8.85, cz))


def crag(m, poly, h, seed=0, levels=3, inset=2.0, reg="rock", top=None, jag=0.6, step=3.2):
    """A rock (or a made hill) on the ground polygon: rings drawn in and shaken level by level up to a flat top at h, each facet
    its own flat shade. Returns the top's ring (x, z)."""
    rng = np.random.default_rng(seed)
    pts = []
    for k in range(len(poly)):
        a, b = poly[k], poly[(k + 1) % len(poly)]
        nn = max(1, int(round(math.hypot(b[0] - a[0], b[1] - a[1]) / step)))
        for q in range(nn):
            pts.append((lerp(a[0], b[0], q / nn), lerp(a[1], b[1], q / nn)))
    n = len(pts)
    cx, cz = sum(q[0] for q in pts) / n, sum(q[1] for q in pts) / n
    rings = []
    for L in range(levels + 1):
        t = L / levels
        ring = offs(pts, -inset * t ** 0.8)
        y = -SKIRT if L == 0 else h * t ** 0.85
        j = jag * (0.4 if L in (0, levels) else 1.0)
        r3 = []
        for (x, z) in ring:
            yy = y if L in (0, levels) else y + rng.uniform(-0.18, 0.18) * h / levels
            r3.append(Vector((x + rng.uniform(-j, j), yy, z + rng.uniform(-j, j))))
        rings.append(r3)
    ctr = Vector((cx, h * 0.4, cz))

    def facet(a, b, c, rg, up=False):
        uv = C._win(rng, 0.5)
        ids = [m.v(q, rg, uv[k][0], uv[k][1]) for k, q in enumerate((a, b, c))]
        nn = (b - a).cross(c - a)
        want = Vector((0, 1, 0)) if up else ((a + b + c) / 3 - ctr)
        if nn.dot(want) < 0:
            ids = ids[::-1]
        m.tri(*ids)
    for L in range(levels):
        for k in range(n):
            a, b, c, d = rings[L][k], rings[L][(k + 1) % n], rings[L + 1][(k + 1) % n], rings[L + 1][k]
            if (k + L) % 2:
                facet(a, b, c, reg)
                facet(a, c, d, reg)
            else:
                facet(a, b, d, reg)
                facet(b, c, d, reg)
    tr = rings[-1]
    c3 = Vector((sum(q.x for q in tr) / n, h, sum(q.z for q in tr) / n))
    for k in range(n):
        facet(c3, tr[k], tr[(k + 1) % n], top or reg, up=True)
    return [(q.x, q.z) for q in tr]


def boulder(m, at, rx, rz, h, seed=0, n=7, reg="rock", lean=0.0, yaw=0.0, crown=None):
    """A boulder standing at `at`: rings of facets up to a blunt crown, each facet its own flat shade; its foot goes SKIRT under
    the ground. `lean` carries the crown along the stone's own x, `crown` paints the top facets (moss, turf)."""
    rng = np.random.default_rng(seed)
    x0, y0, z0 = at
    cy, sy = math.cos(yaw), math.sin(yaw)
    prof = [(0.94, None), (1.0, 0.2), (0.88, 0.58), (0.52, 0.9)]
    rings = []
    ph = rng.uniform(0, math.tau)
    rad = [rng.uniform(0.82, 1.12) for _ in range(n)]
    for L, (rf, t) in enumerate(prof):
        ring = []
        for k in range(n):
            a = ph + math.tau * k / n + (0.0 if L == 0 else rng.uniform(-0.16, 0.16))
            r = rf * rad[k] * (1.0 if L == 0 else rng.uniform(0.9, 1.08))
            lx, lz = math.cos(a) * rx * r + (lean * t if t else 0.0), math.sin(a) * rz * r
            y = -SKIRT if t is None else h * (t + rng.uniform(-0.07, 0.07))
            ring.append(Vector((x0 + lx * cy - lz * sy, y0 + y, z0 + lx * sy + lz * cy)))
        rings.append(ring)
    ctr = Vector((x0, y0 + h * 0.3, z0))

    def facet(a, b, c, rg):
        uv = C._win(rng, 0.5)
        ids = [m.v(q, rg, uv[k][0], uv[k][1]) for k, q in enumerate((a, b, c))]
        if (b - a).cross(c - a).dot((a + b + c) / 3 - ctr) < 0:
            ids = ids[::-1]
        m.tri(*ids)
    for L in range(len(rings) - 1):
        for k in range(n):
            a, b, c, d = rings[L][k], rings[L][(k + 1) % n], rings[L + 1][(k + 1) % n], rings[L + 1][k]
            if (k + L) % 2:
                facet(a, b, c, reg)
                facet(a, c, d, reg)
            else:
                facet(a, b, d, reg)
                facet(b, c, d, reg)
    tr = rings[-1]
    top = Vector((x0 + (lean * cy), y0 + h, z0 + (lean * sy))) + Vector((rng.uniform(-0.2, 0.2) * rx, 0, rng.uniform(-0.2, 0.2) * rz))
    for k in range(n):
        facet(top, tr[k], tr[(k + 1) % n], crown or reg)


def b_rk_a(m):                  # an outcrop for the field (the kit's rock_a: about 4.6 m across, 2.2 m high): one stone and its chips
    boulder(m, (-0.2, 0, 0.0), 2.15, 1.8, 2.2, seed=11, lean=0.3, yaw=0.3)
    boulder(m, (1.75, 0, 1.2), 0.85, 0.7, 0.75, seed=12, n=6)
    boulder(m, (-1.7, 0, -1.35), 0.55, 0.5, 0.45, seed=13, n=5)


def b_rk_b(m):                  # rock_b (about 6 m): two stones leaning together, scree at their foot
    boulder(m, (-1.0, 0, 0.25), 2.2, 1.9, 2.3, seed=21, lean=0.45, yaw=-0.4)
    boulder(m, (1.45, 0, -0.5), 1.6, 1.35, 1.5, seed=22, lean=-0.3, yaw=0.9)
    boulder(m, (0.9, 0, 1.75), 0.8, 0.65, 0.65, seed=23, n=6)
    boulder(m, (-2.4, 0, -1.6), 0.6, 0.5, 0.45, seed=24, n=5)
    boulder(m, (2.6, 0, 1.0), 0.45, 0.4, 0.35, seed=25, n=5)


def b_rk_c(m):                  # rock_c (about 8 m): a ledge of three big stones and their scree
    boulder(m, (0.2, 0, 0.0), 2.9, 2.3, 2.5, seed=31, n=8, lean=0.5, yaw=0.2)
    boulder(m, (-2.7, 0, 1.1), 1.8, 1.5, 1.7, seed=32, lean=-0.3, yaw=1.2)
    boulder(m, (2.6, 0, -1.2), 1.9, 1.5, 1.9, seed=33, lean=0.25, yaw=-0.7)
    boulder(m, (1.3, 0, 2.3), 1.0, 0.8, 0.8, seed=34, n=6)
    boulder(m, (-1.2, 0, -2.3), 0.8, 0.7, 0.6, seed=35, n=6)
    boulder(m, (-3.6, 0, -1.0), 0.5, 0.45, 0.4, seed=36, n=5)


def gate_at(m, at, yaw, w=2.4, h=3.0, top=4.4):
    """A portal standing at `at` (its curtain's face), turned by yaw (0: the field at -z)."""
    sub = M()
    portal(sub, 0.0, 0.0, w=w, h=h, depth=1.3, top=top)
    put(m, sub, at, yaw=yaw)


def b_lm_morro(m):              # the Castillo de los Tres Reyes del Morro (Havana) on its rock at the harbour's mouth: a horned front
    # to the land, the walls following the rock to a point, a whitewashed watchtower with its beacon at the tip, a low battery on the water
    hr, h = 4.2, 6.2
    P = [(14.5, 16.5), (7.0, 12.0), (-7.0, 12.0), (-14.5, 16.5), (-12.5, 6.0), (-11.0, -6.0), (-5.0, -13.0), (0.0, -15.0), (5.0, -13.0), (11.0, -6.0),
         (12.5, 6.0)]
    crag(m, offs(P, 3.4), hr, seed=3, levels=2, inset=2.2)
    scarp(m, P, h, y0=hr, batter=1.0, foot=None)
    pave(m, [P[1:3] + P[4:], [P[0], P[1], P[10]], [P[3], P[4], P[2]]], hr + h)
    parapets(m, P, hr + h, every=5.0, guns=2)
    garita_on(m, P, 0, hr + h)
    garita_on(m, P, 3, hr + h)
    # the low battery under the point
    LB = [(6.5, -12.5), (-6.5, -12.5), (-4.5, -17.5), (0.0, -19.2), (4.5, -17.5)]
    scarp(m, LB, hr + 2.4, batter=1.0, skip=(0,))
    pave(m, [LB], hr + 2.4)
    parapets(m, LB, hr + 2.4, edges=(1, 2, 3, 4), gaps={1: 1, 2: 1, 3: 1, 4: 1}, guns=1, hgt=1.0, thick=0.9)
    # the watchtower and its beacon
    tx, tz, ty = 0.0, -10.6, hr + h
    cubo(m, tx, tz, 2.3, 7.6, n=10, y0=ty, reg="white", foot=None, cren=False, batter=0.35)
    m.bar((tx, ty + 7.8, tz), (tx, ty + 9.6, tz), 0.16, "wood_dk", sides=5)
    lathe(m, (tx, ty + 9.6, tz), [(0.18, 0.0), (0.5, 0.55), (0.5, 0.7)], 6, "iron")
    decal(m, (tx, ty + 1.1, tz + 2.32), 0.9, 2.0, BACK, "door", 0.02)
    # the quarters, the chapel with its bell gable, the gate in the horned front and the way up to it
    quarters(m, -8.6, 1.0, 5.6, 9.6, h=3.2, y0=hr + h, doors=2, face=FRONT)
    quarters(m, 4.6, 8.8, -2.0, 6.0, h=3.4, y0=hr + h, along="z", doors=1, face=LEFT)
    block(m, 4.9, 8.5, hr + h + 3.4, hr + h + 5.6, -2.0, -1.6, "plaster")
    decal(m, (6.7, hr + h + 4.6, -2.0), 0.8, 1.1, FRONT, "arch", 0.02)
    box(m, 6.64, 6.76, hr + h + 5.6, hr + h + 6.5, -1.86, -1.74, "iron")
    box(m, 6.4, 7.0, hr + h + 6.1, hr + h + 6.22, -1.86, -1.74, "iron")
    gate_at(m, (0.0, hr, 12.0), math.pi)
    fill(m, [(1.7, 0.0, 21.6), (-1.7, 0.0, 21.6), (-1.7, hr + 0.2, 16.6), (1.7, hr + 0.2, 16.6)], "stone", out=(0, -3, 19), udir=(1, 0, 0))
    for sx in (-1.7, 1.7):
        fill(m, [(sx, -SKIRT, 21.6), (sx, -SKIRT, 16.6), (sx, hr + 0.2, 16.6), (sx, 0.0, 21.6)], "rock", out=(0, 1, 19), udir=(0, 0, 1))
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (-11.5, hr + h, 13.2))


def b_lm_morro_sj(m):           # San Felipe del Morro (San Juan) in the 1650s: a high hornwork across the headland, the batteries
    # stepping down the point in three tiers to the old round tower over the channel
    hr = 3.6
    up = [(15.0, 15.5), (8.0, 12.0), (-8.0, 12.0), (-15.0, 15.5), (-13.0, 2.0), (13.0, 2.0)]
    mid = [(12.0, 2.4), (-12.0, 2.4), (-9.5, -7.5), (9.5, -7.5)]
    low = [(9.0, -7.1), (-9.0, -7.1), (-5.5, -13.5), (0.0, -15.5), (5.5, -13.5)]
    hull = [(15.0, 15.5), (-15.0, 15.5), (-13.0, 2.0), (-9.5, -7.5), (-5.5, -13.5), (0.0, -15.5), (5.5, -13.5), (9.5, -7.5), (13.0, 2.0)]
    crag(m, offs(hull, 3.2), hr, seed=7, levels=2, inset=2.0)
    hu, hm, hl = 7.4, 4.6, 2.2
    scarp(m, up, hu, y0=hr, batter=1.1, foot=None)
    pave(m, [[up[1], up[2], up[4], up[5]], [up[0], up[1], up[5]], [up[3], up[4], up[2]]], hr + hu)
    parapets(m, up, hr + hu, edges=(0, 1, 2, 3, 5), every=5.0, guns=2)
    parapets(m, up, hr + hu, edges=(4,), gaps={}, hgt=1.0, thick=0.7, inset=0.5)
    scarp(m, mid, hm, y0=hr, batter=1.0, foot=None, skip=(0,))
    pave(m, [mid], hr + hm)
    parapets(m, mid, hr + hm, edges=(1, 3), every=4.5, guns=1)
    parapets(m, mid, hr + hm, edges=(2,), gaps={}, hgt=1.0, thick=0.7, inset=0.5)
    scarp(m, low, hl, y0=hr, batter=0.8, foot=None, skip=(0,))
    pave(m, [low], hr + hl)
    parapets(m, low, hr + hl, edges=(1, 2, 3, 4), gaps={1: 1, 2: 1, 3: 1, 4: 1}, guns=1, hgt=1.0, thick=0.9)
    cubo(m, 0.0, -11.2, 2.7, 4.8, n=10, y0=hr + hl, foot=None, cren=False, batter=0.3)
    garita_on(m, up, 0, hr + hu)
    garita_on(m, up, 3, hr + hu)
    garita_on(m, mid, 2, hr + hm)
    garita_on(m, mid, 3, hr + hm)
    # the ramps between the tiers, the quarters on the hornwork, its gate and the way up
    ramp(m, -6.5, 2.5, 0.9, 2.3, hu - hm, y0=hr + hm)
    ramp(m, 6.0, -1.5, -8.6, -7.3, hm - hl, y0=hr + hl)
    quarters(m, -9.0, 9.0, 6.4, 10.2, h=3.2, y0=hr + hu, doors=2, face=FRONT)
    gate_at(m, (0.0, hr, 12.0), math.pi, top=4.6)
    fill(m, [(1.7, 0.0, 20.6), (-1.7, 0.0, 20.6), (-1.7, hr + 0.2, 16.6), (1.7, hr + 0.2, 16.6)], "stone", out=(0, -3, 19), udir=(1, 0, 0))
    for sx in (-1.7, 1.7):
        fill(m, [(sx, -SKIRT, 20.6), (sx, -SKIRT, 16.6), (sx, hr + 0.2, 16.6), (sx, 0.0, 20.6)], "rock", out=(0, 1, 19), udir=(0, 0, 1))
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (11.5, hr + hu, 12.6))


def b_lm_san_felipe(m):         # the Castillo de San Felipe de Barajas (Cartagena) on the hill of San Lazaro: the hill itself cut to
    # long leaning revetments, the bonnet of the upper castle, a low battery at its foot, the ramp along its flank and a gate into the hill
    hh = 5.2
    hill = [(13.5, 13.0), (-13.5, 13.0), (-15.5, 0.0), (-12.0, -9.0), (12.0, -9.0), (15.5, 0.0)]
    crag(m, hill, hh, seed=5, levels=2, inset=5.0, reg="turf", jag=0.5)
    T = [(7.0, 7.5), (-7.0, 7.5), (-9.5, 0.5), (-5.5, -4.5), (5.5, -4.5), (9.5, 0.5)]
    ht = 5.6
    scarp(m, T, ht + 1.6, y0=hh - 1.6, batter=2.2, foot=None)
    pave(m, [T], hh + ht)
    parapets(m, T, hh + ht, every=4.4, guns=2)
    for k in (0, 1, 3, 4):
        garita_on(m, T, k, hh + ht)
    LB = [(11.5, -8.0), (-11.5, -8.0), (-9.5, -15.5), (9.5, -15.5)]
    scarp(m, LB, 4.4, batter=1.8, skip=(0,))
    pave(m, [LB], 4.4)
    parapets(m, LB, 4.4, edges=(1, 2, 3), every=4.6, guns=2)
    garita_on(m, LB, 2, 4.4)
    garita_on(m, LB, 3, 4.4)
    # the keep on the bonnet, the cistern's kerb, the colours
    block(m, -2.6, 2.6, hh + ht, hh + ht + 3.2, 1.6, 5.4, "render", top="azotea", size=(3.0, 3.0))
    box(m, -2.8, 2.8, hh + ht + 3.2, hh + ht + 3.45, 1.4, 5.6, "white")
    decal(m, (0.0, hh + ht + 1.15, 1.6), 1.1, 2.1, FRONT, "door", 0.03)
    for sx in (-1.6, 1.6):
        decal(m, (sx, hh + ht + 1.9, 1.6), 0.6, 0.9, FRONT, "shutter", 0.03)
    lathe(m, (-4.6, hh + ht, -1.0), [(0.9, 0.0), (0.9, 0.6), (0.7, 0.6)], 8, "stone", rep=2)
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (0.0, hh + ht + 3.45, 3.5))
    # the ramp along the landward flank up to the gate in the hill
    ramp(m, 15.6, 1.6, 10.3, 13.3, hh + 0.1, y0=0.05)
    gate_at(m, (0.0, hh, 8.7), math.pi, top=4.4)


def b_lm_rock_fort(m):          # the Fort de Rocher (Tortuga): a crag over the harbour, a platform levelled on its top for a few guns,
    # the governor's stone lodging, the last climb by a ladder that is drawn up
    hr = 9.0
    base = [(8.5, 6.5), (2.0, 8.2), (-6.5, 7.0), (-8.6, 0.0), (-6.0, -7.0), (2.5, -7.8), (8.0, -3.5)]
    crag(m, base, hr, seed=9, levels=3, inset=2.7, jag=0.7, step=2.8)
    plat = offs(base, -3.5)
    parapets(m, plat, hr, edges=(3, 4, 5, 6), gaps={4: 1, 5: 1, 6: 1}, hgt=0.9, thick=0.7, inset=0.2, reg="stone_rough", cap="stone", guns=1)
    parapets(m, plat, hr, edges=(0, 1, 2), gaps={}, hgt=0.6, thick=0.6, inset=0.2, reg="stone_rough", cap="stone")
    quarters(m, -3.4, 1.4, 0.4, 3.4, h=2.7, y0=hr, reg="stone_rough", doors=1, face=FRONT)
    sub = M()
    b_fort_flag(sub)
    put(m, sub, (3.0, hr, 1.6))
    # the ladder up the last face, a lower ledge with a cask and the hoist's beam
    for sx in (-0.3, 0.3):
        m.bar((5.9 + sx, -0.2, -6.6), (4.2 + sx, hr + 0.3, -4.3), 0.1, "wood_dk", sides=4)
    for k in range(11):
        t = (k + 0.5) / 11
        m.bar((lerp(5.9, 4.2, t) - 0.3, lerp(-0.2, hr + 0.3, t), lerp(-6.6, -4.3, t)), (lerp(5.9, 4.2, t) + 0.3, lerp(-0.2, hr + 0.3, t), lerp(-6.6, -4.3, t)),
              0.07, "wood", sides=3)
    m.bar((-4.6, hr, -2.6), (-4.6, hr + 2.4, -2.6), 0.16, "wood_dk", sides=4)
    m.bar((-4.6, hr + 2.3, -2.6), (-6.6, hr + 2.9, -4.2), 0.12, "wood_dk", sides=4)
    m.bar((-6.5, hr + 2.85, -4.1), (-6.5, hr + 0.6, -4.1), 0.03, "rope", sides=3)


def b_lm_alcazar(m):            # the Alcazar de Colon (Santo Domingo): the viceroy's palace of coral stone, two storeys, a double loggia of
    # five arches between two plain end blocks on both long faces, a flat roof
    xe, xc, zd, zw = 12.0, 7.2, 4.5, 3.0
    h1, h2 = 4.4, 8.4
    for sgn in (-1, 1):
        xa, xb = (xc, xe) if sgn > 0 else (-xe, -xc)
        block(m, xa, xb, -SKIRT, h2 + 0.55, -zd, zd, "coral", top="azotea")
        mid = (xa + xb) / 2
        for face, at in ((FRONT, zd), (BACK, zd)):
            window(m, face, at, mid, 1.9, 0.9, 1.5, "grille")
            window(m, face, at, mid, h1 + 1.9, 0.9, 1.5, "shutter")
        for al in (-2.0, 2.0):
            window(m, RIGHT if sgn > 0 else LEFT, xe, al, 1.9, 0.9, 1.5, "grille")
            window(m, RIGHT if sgn > 0 else LEFT, xe, al, h1 + 1.9, 0.9, 1.5, "shutter")
    for face, sg in ((FRONT, -1), (BACK, 1)):
        zz = sg * zw
        wall(m, (-xc, zz), (xc, zz), -SKIRT, h2 + 0.6, "coral", (0, 3, 0))
        arcade(m, face, zd - 0.2, -xc, xc, 0.0, 2.7, h1, 5, reg="coral", inner="coral")
        arcade(m, face, zd - 0.2, -xc, xc, h1, h1 + 2.4, h2, 5, reg="coral", inner="coral")
        za, zb = sorted((sg * zw, sg * (zd - 0.2)))
        flat(m, -xc, xc, za, zb, 0.12, "floor")
        flat(m, -xc, xc, za, zb, h1, "floor")
        flat(m, -xc, xc, za, zb, h1 - 0.12, "wood_dk", False)
        box(m, -xc, xc, h2, h2 + 0.6, min(sg * (zd - 0.65), sg * (zd - 0.2)), max(sg * (zd - 0.65), sg * (zd - 0.2)), "coral")
        for k in range(5):
            al = -xc + 2 * xc * (k + 0.5) / 5
            if k == 2:
                decal(m, (al, 1.4, zz), 1.6, 2.8, face, "door", 0.04)
            else:
                decal(m, (al, 1.7, zz), 0.9, 1.4, face, "grille", 0.04)
            decal(m, (al, h1 + 1.2, zz), 1.0, 2.2, face, "door_p", 0.04)
    parapet(m, -xe, xe, -zd, zd, h2 + 0.6, h=0.7, reg="coral", deck="azotea", finials=False)
    flag(m, (xe - 1.2, h2 + 1.3, 0.0), 4.2, 2.0, 1.2)


def b_lm_gallows(m):            # the haven's gallows: a scaffold of planks, the tree with two nooses, a gibbet's iron cage on its own post
    C.deck(m, -1.9, 1.9, -1.4, 1.4, 1.5, "wood", rep=2)
    for sx in (-1.8, 1.8):
        for sz in (-1.3, 1.3):
            m.bar((sx, -0.3, sz), (sx, 1.5, sz), 0.18, "wood_dk", sides=4)
        m.bar((sx, 0.3, -1.3), (sx, 1.4, 1.3), 0.08, "wood_dk", sides=4)
    for k in range(5):
        box(m, -2.3 - 0.32 * k, -1.98 - 0.32 * k, 1.5 - 0.3 * (k + 1), 1.5 - 0.3 * k - 0.22, -0.6, 0.6, "wood")
    for sx in (-1.5, 1.5):
        m.bar((sx, 1.5, 0.7), (sx, 5.7, 0.7), 0.2, "wood_dk", sides=4)
        m.bar((sx, 4.6, 0.7), (sx * 0.45, 5.6, 0.7), 0.12, "wood_dk", sides=4)
    m.bar((-1.9, 5.7, 0.7), (1.9, 5.7, 0.7), 0.2, "wood_dk", sides=4)
    for sx in (-0.6, 0.6):
        m.bar((sx, 5.6, 0.7), (sx, 4.35, 0.7), 0.045, "rope", sides=3)
        lathe(m, (sx, 3.95, 0.7), [(0.16, 0.0), (0.2, 0.2), (0.16, 0.4)], 6, "rope", sz=0.25)
    gx, gz = 2.2, -1.5
    m.bar((gx, -0.3, gz), (gx, 5.0, gz), 0.2, "wood_dk", sides=4)
    m.bar((gx, 4.8, gz), (gx - 1.3, 4.8, gz), 0.14, "wood_dk", sides=4)
    m.bar((gx, 3.9, gz), (gx - 0.9, 4.75, gz), 0.1, "wood_dk", sides=4)
    m.bar((gx - 1.2, 4.75, gz), (gx - 1.2, 4.2, gz), 0.03, "iron", sides=3)
    for k in range(6):
        a = 2 * math.pi * k / 6
        m.bar((gx - 1.2 + 0.26 * math.cos(a), 4.2, gz + 0.26 * math.sin(a)), (gx - 1.2 + 0.26 * math.cos(a), 2.5, gz + 0.26 * math.sin(a)), 0.035, "iron", sides=3)
    for yy in (4.2, 3.35, 2.5):
        lathe(m, (gx - 1.2, yy - 0.03, gz), [(0.27, 0.0), (0.27, 0.06)], 6, "iron")


def b_lm_tavern(m):             # a tavern of the Brethren's haven: a rough stone ground floor, a boarded upper storey jettied over the door
    # under palm thatch, an outside stair, casks, a sign and the black flag
    w, d, h1, h2 = 8.6, 6.2, 2.7, 5.3
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2 + 0.3, d / 2
    ctr = (0, 2, 0)
    for a, b in [((x0, z0), (x1, z0)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0)), ((x1, z0), (x1, z1))]:
        wall(m, a, b, -SKIRT, h1, "stone_rough", ctr)
    zj = z0 - 0.45
    for a, b in [((x0, zj), (x1, zj)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, zj)), ((x1, zj), (x1, z1))]:
        wall(m, a, b, h1, h2, "wood_grey", (0, 4, 0), size=(1.2, 2.6))
    flat(m, x0, x1, zj, z0, h1, "wood_dk", False)
    for k in range(7):
        x = x0 + 0.2 + (w - 0.4) * k / 6
        box(m, x - 0.1, x + 0.1, h1 - 0.22, h1, zj - 0.12, z0 + 0.1, "wood_dk")
    for (x, z) in ((x0, zj), (x1, zj), (x1, z1), (x0, z1)):
        m.bar((x, h1, z), (x, h2, z), 0.2, "wood_dk", sides=4)
    thatch_hip(m, x0 - 0.2, x1 + 0.2, zj - 0.2, z1 + 0.2, h2, 2.7)
    decal(m, (-0.8, 1.1, z0), 1.3, 2.2, FRONT, "door", 0.04)
    decal(m, (2.2, 1.5, z0), 1.0, 1.0, FRONT, "window", 0.04)
    decal(m, (-3.0, 1.5, z0), 1.0, 1.0, FRONT, "window", 0.04)
    for x in (-2.8, 0.0, 2.8):
        decal(m, (x, h1 + 1.4, zj), 0.9, 1.1, FRONT, "shutter", 0.04)
    decal(m, (x0, h1 + 1.4, 0.6), 0.9, 1.1, LEFT, "shutter", 0.04)
    # the stair up the right end to a door in the gable
    for k in range(9):
        zz = z1 - 0.3 - 0.42 * k
        box(m, x1 + 0.05, x1 + 1.15, h1 - 0.3 * k - 0.12, h1 - 0.3 * k, zz - 0.42, zz, "wood")
    box(m, x1 + 0.05, x1 + 1.15, h1 - 0.1, h1, z1 - 0.3, z1 + 0.6, "wood")
    for zz in (z1 + 0.55, z1 - 4.0):
        m.bar((x1 + 1.1, -0.2, zz), (x1 + 1.1, h1 + 0.9 if zz > z1 else 0.9, zz), 0.12, "wood_dk", sides=4)
    m.bar((x1 + 1.1, h1 + 0.9, z1 + 0.55), (x1 + 1.1, 0.9, z1 - 4.0), 0.08, "wood_dk", sides=4)
    decal(m, (x1, h1 + 1.05, z1 - 0.9), 0.9, 2.0, RIGHT, "door", 0.04)
    # the sign, a lantern, casks and a bench, the staff with the black flag
    m.bar((x0 + 0.5, 3.6, zj), (x0 + 0.5, 3.6, zj - 1.5), 0.08, "iron", sides=4)
    box(m, x0 + 0.44, x0 + 0.56, 2.55, 3.5, zj - 1.45, zj - 0.5, "wood_dk")
    box(m, x0 + 0.42, x0 + 0.58, 2.8, 3.25, zj - 1.2, zj - 0.75, "gold")
    box(m, 0.9, 1.1, 2.25, 2.55, z0 - 0.5, z0 - 0.3, "gold")
    m.bar((1.0, 2.55, z0 - 0.4), (1.0, 2.7, z0 - 0.1), 0.04, "iron", sides=3)
    C.cask(m, (3.0, 0.0, z0 - 0.8), 0.45, 1.05)
    C.cask(m, (3.9, 0.0, z0 - 0.7), 0.42, 1.0)
    C.cask(m, (3.4, 0.0, z0 - 1.7), 0.38, 0.9, lying=True, yaw=0.5)
    box(m, -3.9, -1.9, 0.4, 0.5, z0 - 0.9, z0 - 0.5, "wood")
    for x in (-3.75, -2.05):
        box(m, x - 0.06, x + 0.06, 0.0, 0.4, z0 - 0.86, z0 - 0.54, "wood_dk")
    C.banner(m, (x0 + 1.0, h2 + 1.6, 0.6), 4.4, 2.2, 1.4, reg="dark", mask=NONE, pole="wood_dk", fin="iron", tails=0)
    m.bar((x0 + 1.0, h2 + 0.6, 0.6), (x0 + 1.0, h2 + 6.0, 0.6), 0.1, "wood_dk", sides=4)


def hull(m, L=14.0, B=4.6, D=2.7, ns=9, na=6, low="white", up="wood_dk", deck_reg="wood", low2=None):
    """A ship's hull: the keel along x (the bow at +x), the deck at y 0 rising to its ends, the keel D below it."""
    secs = []
    for i in range(ns + 1):
        t = i / ns
        x = -L / 2 + L * t
        wd = (B / 2) * math.sin(math.pi * (0.13 + 0.8 * t)) ** 0.6 * (1.0 if t < 0.8 else 1.0 - 2.6 * (t - 0.8))
        dp = D * (0.6 + 0.4 * math.sin(math.pi * (0.1 + 0.8 * t)))
        sheer = 0.7 * (2 * t - 1) ** 2
        secs.append([Vector((x, sheer - dp * math.sin(math.pi * a / na) ** 0.8, wd * math.cos(math.pi * a / na))) for a in range(na + 1)])
    ctr = Vector((0, -D * 0.4, 0))
    for i in range(ns):
        for a in range(na):
            q = [secs[i][a], secs[i + 1][a], secs[i + 1][a + 1], secs[i][a + 1]]
            rg = up if a in (0, na - 1) else (low if (low2 is None or i < ns // 2) else low2)
            ids = [m.v(q[0], rg, 0.0, 0.0), m.v(q[1], rg, 1.0, 0.0), m.v(q[2], rg, 1.0, 1.0), m.v(q[3], rg, 0.0, 1.0)]
            if (q[1] - q[0]).cross(q[2] - q[0]).dot((q[0] + q[2]) / 2 - ctr) < 0:
                ids = ids[::-1]
            m.quad(*ids)
        q = [secs[i][0], secs[i + 1][0], secs[i + 1][na], secs[i][na]]
        ids = [m.v(q[0], deck_reg, 0.0, 0.0), m.v(q[1], deck_reg, 1.0, 0.0), m.v(q[2], deck_reg, 1.0, 1.0), m.v(q[3], deck_reg, 0.0, 1.0)]
        if (q[1] - q[0]).cross(q[2] - q[0]).y < 0:
            ids = ids[::-1]
        m.quad(*ids)
    for ring, sg in ((secs[0], -1), (secs[-1], 1)):       # the transom and the stem
        c = sum(ring, Vector((0, 0, 0))) / len(ring)
        for a in range(na):
            ids = [m.v(c, up, 0.5, 0.5), m.v(ring[a], up, 0.0, 0.0), m.v(ring[a + 1], up, 1.0, 0.0)]
            if (ring[a] - c).cross(ring[a + 1] - c).x * sg < 0:
                ids = ids[::-1]
            m.tri(*ids)
    m.bar((-L / 2, 0.7 - D * 0.72, 0.0), (L / 2 - 0.2, 0.7 - D * 0.62, 0.0), 0.22, "wood_dk", sides=4)
    m.bar((-L / 2 + 0.2, 0.2 - D, 0.0), (L / 2 - 1.6, 0.2 - D, 0.0), 0.3, "wood_dk", sides=4)
    m.bar((L / 2 - 0.3, 0.5 - D * 0.7, 0.0), (L / 2 + 0.5, 1.4, 0.0), 0.3, "wood_dk", sides=4)


def b_lm_careened(m):           # a ship hove down on the beach to be cleaned: the hull heeled over by her lower masts, tackles to posts
    # on the shore, the bottom half scraped and payed white, the pitch kettle on its fire, planks, casks and an anchor
    sub = M()
    hull(sub, 14.0, 4.6, 2.8, low2="wood_grey")
    for mx, mh in ((-2.4, 6.6), (3.0, 7.4)):
        sub.bar((mx, -0.5, 0.0), (mx, mh, 0.0), 0.46, "wood", sides=6, w1=0.32)
        lathe(sub, (mx, mh - 0.9, 0.0), [(0.6, 0.0), (0.6, 0.14)], 6, "wood_dk")
    box(sub, -0.9, 0.9, 0.15, 0.4, -0.7, 0.7, "wood_dk")                                     # the hatch
    box(sub, -5.6, -3.6, 0.5, 1.5, -1.5, 1.5, "wood")                                       # the quarter deck's break
    roll, up, zc = 0.92, 2.0, -0.6                                                          # (her bottom to the town, her masts down to the water)
    put(m, sub, (0.0, up, zc), roll=roll)
    for mx, mh in ((-2.4, 6.6), (3.0, 7.4)):
        hd = Vector((mx, up + mh * math.cos(roll), zc + mh * math.sin(roll)))
        px, pz = mx + (0.8 if mx > 0 else -0.8), 7.6
        m.bar((px, -0.3, pz), (px, 0.9, pz), 0.24, "wood_dk", sides=5)
        m.bar(hd, (px, 0.75, pz), 0.05, "rope", sides=3)
        m.bar(hd + Vector((0.25, -0.3, -0.2)), (px + 0.2, 0.6, pz - 0.1), 0.05, "rope", sides=3)
    # a staging of planks along the bottom, the pitch kettle on its fire, casks, planks on trestles, an anchor laid out
    C.deck(m, -4.6, 3.6, -3.9, -3.2, 0.9, "wood", rep=3)
    for x in (-4.3, -0.5, 3.3):
        for zz in (-3.85, -3.25):
            m.bar((x, -0.2, zz), (x, 0.9, zz), 0.1, "wood_dk", sides=4)
    lathe(m, (5.6, 0.25, -4.6), [(0.0, 0.0), (0.42, 0.1), (0.55, 0.45), (0.5, 0.6)], 7, "iron")
    for a in range(3):
        an = 2 * math.pi * a / 3
        m.bar((5.6 + 0.6 * math.cos(an), 0.0, -4.6 + 0.6 * math.sin(an)), (5.6 - 0.3 * math.cos(an), 0.22, -4.6 - 0.3 * math.sin(an)), 0.12, "wood_dk", sides=4)
        m.bar((5.6 + 0.7 * math.cos(an), -0.1, -4.6 + 0.7 * math.sin(an)), (5.6, 1.5, -4.6), 0.06, "iron", sides=3)
    C.cask(m, (4.4, 0.0, -5.6), 0.4, 0.95)
    C.cask(m, (-5.4, 0.0, -5.2), 0.42, 1.0)
    C.cask(m, (-6.2, 0.0, -4.4), 0.36, 0.9, lying=True, yaw=0.8)
    for k in range(4):
        box(m, -3.6, 0.6, 0.62 + 0.07 * k, 0.68 + 0.07 * k, -6.2 + 0.05 * k, -5.7 + 0.05 * k, "wood")
    for x in (-3.2, 0.2):
        box(m, x - 0.06, x + 0.06, 0.0, 0.62, -6.25, -5.6, "wood_dk")
    m.bar((1.6, 0.12, -6.6), (3.6, 0.12, -5.4), 0.12, "iron", sides=4)
    m.bar((1.5, 0.12, -6.0), (2.3, 0.12, -7.1), 0.1, "iron", sides=4)
    m.bar((3.3, 0.12, -5.0), (3.9, 0.5, -5.7), 0.08, "wood_dk", sides=4)


def pyramid(m, half, tiers, tier_h, step, reg="stone", batter=0.6, tops=None, cord=None):
    """A stepped pyramid of square tiers; returns the top's height and half width."""
    y = 0.0
    for k in range(tiers):
        hk = half - step * k
        sq = [(hk, hk), (-hk, hk), (-hk, -hk), (hk, -hk)]
        scarp(m, sq, tier_h, y0=y, batter=batter, reg=reg, foot=("stone_rough" if k == 0 else None), cordon=bool(cord), cord=cord or "white")
        pave(m, [sq], y + tier_h, reg=(tops[min(k, len(tops) - 1)] if tops else "stone"))
        y += tier_h
    return y, half - step * (tiers - 1)


def stair_z(m, sw, z_low, z_high, y_high, reg="stone", cheek="stone_rough", rail=0.5):
    """A stair up a pyramid's front (toward -z): a steep flight sw each side of the middle between two cheeks."""
    fill(m, [(sw, 0.0, z_low), (-sw, 0.0, z_low), (-sw, y_high, z_high), (sw, y_high, z_high)], reg, out=(0, -5, (z_low + z_high) / 2 + 3), udir=(1, 0, 0),
         size=(2.0, 0.45))
    for sx in (-1, 1):
        xa, xb = sx * sw, sx * (sw + rail)
        fill(m, [(xa, 0.3, z_low), (xb, 0.3, z_low), (xb, y_high + 0.3, z_high), (xa, y_high + 0.3, z_high)], cheek, out=(0, -5, z_high), udir=(1, 0, 0))
        fill(m, [(xb, -SKIRT, z_low), (xb, -SKIRT, z_high), (xb, y_high + 0.3, z_high), (xb, 0.3, z_low)], cheek, out=(0, 2, z_high), udir=(0, 0, 1))
        fill(m, [(xa, 0.0, z_low), (xa, y_high, z_high), (xa, y_high + 0.3, z_high), (xa, 0.3, z_low)], cheek, out=(sx * (sw + 3), 2, z_high), udir=(0, 0, 1))
        fill(m, [(xa, -SKIRT, z_low), (xb, -SKIRT, z_low), (xb, 0.3, z_low), (xa, 0.3, z_low)], cheek, out=(0, 0, z_high), udir=(1, 0, 0))


def b_cv_maya_pyramid(m):       # an old pyramid of the Maya, long abandoned: six steep tiers of grey stone gone to turf and scrub, the
    # stair up its front, a stone temple with its roof comb on the top
    y, th = pyramid(m, 8.4, 6, 2.2, 1.12, reg="stone_rough", batter=0.55, tops=["turf", "turf", "turf", "stone", "stone", "stone"])
    stair_z(m, 1.5, -11.0, -th, y)
    block(m, -2.2, 2.2, y, y + 2.6, -1.5, 1.7, "stone")
    box(m, -2.45, 2.45, y + 2.6, y + 2.95, -1.75, 1.95, "stone_dk")
    decal(m, (0.0, y + 1.05, -1.5), 1.1, 2.0, FRONT, "dark", 0.03)
    block(m, -1.9, 1.9, y + 2.95, y + 5.3, 0.3, 1.0, "stone")
    for x in (-1.1, 0.0, 1.1):
        decal(m, (x, y + 4.2, 0.3), 0.4, 1.1, FRONT, "dark", 0.03)
    for k, (x, yy, z, r) in enumerate(((-7.8, 2.6, -7.5, 1.1), (7.7, 2.6, 7.6, 1.3), (6.7, 4.8, -6.5, 1.0), (-6.7, 4.8, 6.5, 1.1), (-5.6, 7.0, -5.4, 0.9),
                                       (4.5, 9.2, 4.4, 0.8), (9.6, 0.6, -8.6, 1.3), (-9.6, 0.5, 7.4, 1.5), (-7.9, 2.6, 1.5, 0.9), (7.8, 2.6, -2.5, 0.8))):
        lump(m, (x, yy, z), r, r * 0.75, r, "canopy" if k % 2 else "canopy_dk", seed=400 + k, under=0.9)


def b_cv_itza_temple(m):        # a temple of the Itza (Tayasal, free until 1697): four broad tiers in painted stucco, a wide stair, the
    # god's house under palm thatch on the top, censers at its door, stelae and an altar before the stair
    y, th = pyramid(m, 9.0, 4, 2.4, 1.7, reg="render", batter=0.7, cord="trim")
    stair_z(m, 2.2, -12.2, -th, y, cheek="render", rail=0.7)
    hx, hz = 2.9, 2.2
    block(m, -hx, hx, y, y + 2.7, -hz + 0.6, hz + 0.6, "render", size=(3.0, 3.0))
    box(m, -hx - 0.1, hx + 0.1, y + 1.9, y + 2.2, -hz + 0.5, hz + 0.7, "trim")
    decal(m, (0.0, y + 1.1, -hz + 0.6), 1.3, 2.1, FRONT, "dark", 0.03)
    thatch_hip(m, -hx - 0.3, hx + 0.3, -hz + 0.3, hz + 0.9, y + 2.7, 3.4, eave=0.7)
    for sx in (-2.3, 2.3):
        lathe(m, (sx, y, -hz - 0.4), [(0.3, 0.0), (0.2, 0.3), (0.38, 0.75), (0.3, 0.95)], 6, "clay")
    for sx in (-4.6, 4.6):
        block(m, sx - 0.5, sx + 0.5, -SKIRT, 2.4, -13.6, -13.25, "stone")
    lathe(m, (0.0, -0.3, -14.2), [(1.0, 0.0), (1.0, 0.9), (0.85, 0.9)], 8, "stone", rep=2)
    lathe(m, (0.0, 0.6, -14.2), [(0.85, 0.0), (0.0, 0.0)], 8, "stone_dk", rep=1)


# ---------------------------------------------------------------------------------------------------------------------------------
# the English town (england: Port Royal, Bridgetown): red brick and timber frames as at home, steep roofs of shingle or tile, brick
# stacks, leaded casements, an upper storey jettied over the street. Keys "en_" + the Spanish piece's name, on the same footprints
# and the same roof decks (sim/mapgen.gd DECK_DM); the view takes them where the town's owner is English.
def chimney(m, x, z, y0, y1, w=0.8, reg="brick"):
    block(m, x - w / 2, x + w / 2, y0, y1, z - w / 2, z + w / 2, reg)
    box(m, x - w / 2 - 0.08, x + w / 2 + 0.08, y1, y1 + 0.14, z - w / 2 - 0.08, z + w / 2 + 0.08, "stone")
    box(m, x - w / 4, x + w / 4, y1 + 0.14, y1 + 0.42, z - w / 4, z + w / 4, "clay")


def walls4(m, x0, x1, z0, z1, y0, y1, reg, size=None):
    ctr = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
    for a, b in [((x0, z0), (x1, z0)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0)), ((x1, z0), (x1, z1))]:
        wall(m, a, b, y0, y1, reg, ctr, size)


def casement(m, face, at, along, y, w=0.9, h=1.2, sill="white"):
    decal(m, _on(face, along, y, 0.0, at), w, h, face, "casement", 0.04)
    if sill:
        box_on(m, face, at, along, y - h / 2 - 0.1, y - h / 2, w / 2 + 0.08, 0.1, sill)


def english(m, w, d, storeys=1, roof="gable", seed=0, wall_h=None, along="x", timber=None, big_door=False):
    """An English town house, w on the street (x), d deep: brick, or a timber frame over a brick ground floor with the upper storey
    jettied; a steep roof, its ridge along x or (the gable to the street) along z; a brick stack."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    h = wall_h or (3.3 if storeys == 1 else 6.0)
    h1 = h if storeys == 1 else h / 2
    tim = (rng.uniform() < 0.45) if timber is None else timber
    upr = "halftimber" if tim else "brick"
    jet = 0.35 if (tim and storeys > 1) else 0.0
    usz = (2.4, h - h1) if (tim and storeys > 1) else ((2.4, h - 0.5) if tim else None)
    if storeys == 1:
        walls4(m, x0, x1, z0, z1, -SKIRT, 0.5, "stone_rough" if tim else "brick")
        walls4(m, x0, x1, z0, z1, 0.5, h, upr, usz)
    else:
        walls4(m, x0, x1, z0, z1, -SKIRT, h1, "brick")
        walls4(m, x0, x1, z0 - jet, z1, h1, h, upr, usz)
        if jet:
            flat(m, x0, x1, z0 - jet, z0, h1, "wood_dk", False)
            box(m, x0 - 0.05, x1 + 0.05, h1 - 0.2, h1 + 0.05, z0 - jet - 0.06, z0 - jet + 0.14, "wood_dk")
        else:
            box(m, x0 - 0.06, x1 + 0.06, h1 - 0.12, h1 + 0.08, z0 - 0.06, z0 + 0.02, "white")
    if not tim:                                             # stone quoins on a brick house's street corners
        for xx in (x0, x1):
            for k in range(int(h / 0.6)):
                if k % 2 == 0:
                    box(m, xx - 0.2, xx + 0.2, 0.1 + 0.6 * k, 0.1 + 0.6 * k + 0.4, z0 - 0.05, z0 + 0.05, "white")
    hw, hd = w / 2, d / 2
    bays = max(2, int(w / 2.3))
    xs = [x0 + w * (k + 0.5) / bays for k in range(bays)]
    dk = int(rng.integers(0, bays))
    for k, x in enumerate(xs):
        if k == dk:
            if big_door:
                decal(m, (x, 1.35, z0), 2.2, 2.7, FRONT, "door", 0.04)
                box_on(m, FRONT, hd, x, 2.72, 2.95, 1.3, 0.12, "wood_dk")
            else:
                door(m, FRONT, hd, x, 1.2, 2.2, "door", surround="white")
                tri(m, [(x - 0.95, 2.5, z0 - 0.1), (x + 0.95, 2.5, z0 - 0.1), (x, 2.95, z0 - 0.1)], "white", both=True)
        else:
            casement(m, FRONT, hd, x, 1.7, 0.95, 1.25)
        if storeys > 1:
            casement(m, FRONT, hd + jet, x, h1 + 1.45, 0.95, 1.2, sill=None if tim else "white")
    for face, half, ln in ((LEFT, hw, d), (RIGHT, hw, d), (BACK, hd, w)):
        n = max(1, int(ln / 3.4))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            if rng.uniform() < 0.7:
                casement(m, face, half, al, 1.7, 0.8, 1.1)
            if storeys > 1 and rng.uniform() < 0.75:
                casement(m, face, half, al, h1 + 1.45, 0.8, 1.1, sill=None if tim else "white")
    rz0 = z0 - jet
    if roof == "flat":
        parapet(m, x0, x1, z0, z1, h, h=0.7, reg="brick", cap="stone", deck="stone", finials=False)
        chimney(m, x1 - 0.7, z1 - 0.7, h, h + 1.9)
        return
    rreg = "shingle" if rng.uniform() < 0.6 else "tile"
    span = (z1 - rz0) if along == "x" else w
    rise = span * 0.46
    roof_gable(m, x0, x1, rz0, z1, h, rise, eave=0.35, verge=0.25, reg=rreg, ridge_reg=rreg, along=along, gable=upr)
    if along == "x":
        sx = x1 - 0.5 if rng.uniform() < 0.5 else x0 + 0.5
        chimney(m, sx, (rz0 + z1) / 2 + 0.4, h, h + rise + 1.0)
        if storeys > 1 and w > 9.5:
            for x in (xs[0], xs[-1]):
                dormer(m, x, h + rise * 0.18, rz0 + span / 2 * 0.18, FRONT, wall=upr if not tim else "plaster", roof=rreg)
    else:
        chimney(m, x1 - 0.55, 0.6, h - 0.5, h + rise * 0.3 + 1.7)
        casement(m, FRONT, hd + jet, 0.0, h + rise * 0.38, 0.7, 0.9, sill=None)


def dormer(m, x, y, z, face, w=1.1, h=1.15, depth=2.4, wall="plaster", roof="tile", win="casement"):
    """A dormer on a roof's slope: its front at z (the eave's side `face`), running back into the roof."""
    sg = face[1]
    za, zb = sorted((z, z - sg * depth))
    block(m, x - w / 2, x + w / 2, y, y + h, za, zb, wall)
    decal(m, (x, y + h * 0.5, z), w * 0.72, h * 0.78, face, win, 0.03)
    zf = z + sg * 0.12
    for sx in (-1, 1):
        fill(m, [(x + sx * (w / 2 + 0.12), y + h - 0.06, zf), (x + sx * (w / 2 + 0.12), y + h - 0.06, z - sg * depth), (x, y + h + w * 0.42, z - sg * depth),
                 (x, y + h + w * 0.42, zf)], roof, out=(x, y, z - sg * depth / 2), udir=(0, 0, 1))
    tri(m, [(x - w / 2, y + h, z), (x + w / 2, y + h, z), (x, y + h + w * 0.4, z)], wall, both=True)


def b_en_tavern(m):             # an English tavern: a timber frame jettied over the street, a great sign on its bracket, casks, a settle
    w, d = 11.4, 8.4
    english(m, w, d, 2, "gable", seed=142, timber=True)
    zf = -d / 2 - 0.35
    m.bar((w / 2 - 0.4, 4.4, zf), (w / 2 - 0.4, 4.4, zf - 1.7), 0.09, "iron", sides=4)
    box(m, w / 2 - 0.46, w / 2 - 0.34, 3.2, 4.3, zf - 1.65, zf - 0.55, "wood_dk")
    box(m, w / 2 - 0.48, w / 2 - 0.32, 3.45, 4.05, zf - 1.4, zf - 0.8, "gold")
    C.cask(m, (-w / 2 + 0.9, 0.0, -d / 2 - 0.75), 0.42, 1.0)
    C.cask(m, (-w / 2 + 1.9, 0.0, -d / 2 - 0.7), 0.42, 1.0)
    C.cask(m, (-w / 2 + 1.4, 0.0, -d / 2 - 1.6), 0.36, 0.9, lying=True, yaw=0.3)
    box(m, 1.6, 3.6, 0.38, 0.48, -d / 2 - 0.85, -d / 2 - 0.45, "wood")
    box(m, 1.6, 3.6, 0.48, 1.1, -d / 2 - 0.5, -d / 2 - 0.42, "wood")
    for x in (1.75, 3.45):
        box(m, x - 0.06, x + 0.06, 0.0, 0.38, -d / 2 - 0.82, -d / 2 - 0.48, "wood_dk")


def b_en_shop(m):               # an English shop: brick under a flat lead roof (its deck the Spanish shop's), a bowed shop window, a
    # hanging sign, goods at the door
    w, d, h = 7.4, 7.0, 3.8
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "brick")
    parapet(m, x0, x1, z0, z1, h, h=0.6, reg="brick", cap="stone", deck="stone", finials=False)
    box(m, -3.0, 0.9, 0.7, 2.6, z0 - 0.45, z0, "white")
    decal(m, (-1.05, 1.65, z0 - 0.45), 3.5, 1.6, FRONT, "casement", 0.03)
    box(m, -3.1, 1.0, 2.6, 2.75, z0 - 0.55, z0, "wood_dk")
    door(m, FRONT, d / 2, 2.4, 1.2, 2.3, "door", surround="white")
    m.bar((x1 - 0.3, 3.3, z0), (x1 - 0.3, 3.3, z0 - 1.3), 0.07, "iron", sides=4)
    box(m, x1 - 0.36, x1 - 0.24, 2.4, 3.2, z0 - 1.25, z0 - 0.45, "trim")
    casement(m, LEFT, w / 2, 0.5, 1.8, 0.8, 1.2)
    casement(m, RIGHT, w / 2, -0.5, 1.8, 0.8, 1.2)
    goods(m, (2.4 + 1.1, 0.0, z0 - 0.5), seed=9, n=2, spread=0.3)
    chimney(m, x0 + 0.7, z1 - 0.7, h, h + 1.8)


def en_shed(m, w, d, h, doors, seed=0, hoist=True, reg="wood_grey"):
    """An English storehouse: weatherboards on a brick footing, cart doors, a shingle roof, a hoist over the loft door."""
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, 0.6, "brick")
    walls4(m, x0, x1, z0, z1, 0.6, h, reg, (2.4, 1.2))
    for (x, z) in ((x0, z0), (x1, z0), (x1, z1), (x0, z1)):
        m.bar((x, 0.5, z), (x, h, z), 0.2, "wood_dk", sides=4)
    n = len(doors)
    for x in doors:
        decal(m, (x, 1.45, z0), 2.4, 2.9, FRONT, "door", 0.04)
        box_on(m, FRONT, d / 2, x, 2.92, 3.14, 1.4, 0.12, "wood_dk")
    rise = d * 0.44
    roof_gable(m, x0, x1, z0, z1, h, rise, eave=0.4, verge=0.3, reg="shingle", ridge_reg="shingle", along="x", gable=reg)
    if hoist:
        decal(m, (x1, h + rise * 0.3, 0.0), 1.1, 1.4, RIGHT, "door", 0.04)
        m.bar((x1 - 0.2, h + rise * 0.72, 0.0), (x1 + 1.3, h + rise * 0.72, 0.0), 0.14, "wood_dk", sides=4)
        m.bar((x1 + 1.2, h + rise * 0.7, 0.0), (x1 + 1.2, h * 0.5, 0.0), 0.03, "rope", sides=3)
    for al in (-d / 4, d / 4):
        casement(m, LEFT, w / 2, al, 1.9, 0.8, 1.0, sill=None)


def b_en_store(m):
    en_shed(m, 10.4, 8.6, 4.0, [0.0], seed=1)
    C.cask(m, (3.6, 0.0, -4.9), 0.42, 1.0)
    C.cask(m, (4.4, 0.0, -4.8), 0.4, 0.95)


def b_en_warehouse(m):
    en_shed(m, 17.6, 12.2, 4.6, [-5.4, 0.0, 5.4], seed=2)


def b_en_chandler(m):           # the chandler: a boarded store with an open lean-to of cordage and spars beside it, an anchor at the door
    en_shed(m, 7.6, 8.0, 3.8, [-0.6], seed=3, hoist=False)
    x0 = 3.8
    for z in (-3.6, 3.6):
        m.bar((x0 + 3.2, -0.2, z), (x0 + 3.2, 2.5, z), 0.18, "wood_dk", sides=4)
    fill(m, [(x0, 3.4, -4.1), (x0 + 3.6, 2.5, -4.1), (x0 + 3.6, 2.5, 4.1), (x0, 3.4, 4.1)], "shingle", out=(x0 + 2, 0, 0), udir=(0, 0, 1))
    for k in range(4):
        m.bar((x0 + 0.5 + 0.2 * k, 0.2 + 0.16 * k, -3.4), (x0 + 0.5 + 0.2 * k, 0.2 + 0.16 * k, 3.2), 0.16, "wood", sides=5)
    lathe(m, (x0 + 2.3, 0.0, -2.2), [(0.5, 0.0), (0.5, 0.5), (0.3, 0.5)], 8, "rope", rep=2)
    lathe(m, (x0 + 2.4, 0.0, 0.2), [(0.42, 0.0), (0.42, 0.4), (0.26, 0.4)], 8, "rope", rep=2)
    m.bar((-3.0, 0.1, -4.6), (-1.6, 1.5, -4.2), 0.1, "iron", sides=4)
    m.bar((-3.3, 0.15, -4.3), (-2.6, 0.15, -5.0), 0.09, "iron", sides=4)


def b_en_governor(m):           # the King's House: seven bays of brick with stone quoins and a stone doorcase, a flat lead roof behind a
    # balustrade (its deck the Spanish governor's), a cupola, two stacks, the flag
    w, d, h = 19.0, 12.6, 7.0
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "brick")
    box(m, x0 - 0.06, x1 + 0.06, 3.4, 3.6, z0 - 0.07, z0 + 0.02, "white")
    box(m, x0 - 0.1, x1 + 0.1, h - 0.3, h, z0 - 0.14, z0 + 0.02, "white")
    for xx in (x0, x1):
        for k in range(int(h / 0.6)):
            if k % 2 == 0:
                box(m, xx - 0.25, xx + 0.25, 0.1 + 0.6 * k, 0.5 + 0.6 * k, z0 - 0.06, z0 + 0.06, "white")
    xs = [x0 + w * (k + 0.5) / 7 for k in range(7)]
    for k, x in enumerate(xs):
        if k == 3:
            decal(m, (x, 1.5, z0), 1.7, 3.0, FRONT, "door", 0.05)
            for sgn in (-1, 1):
                box(m, x + sgn * 1.1 - 0.16, x + sgn * 1.1 + 0.16, 0.0, 3.1, z0 - 0.22, z0, "white")
            box(m, x - 1.45, x + 1.45, 3.1, 3.38, z0 - 0.3, z0, "white")
            tri(m, [(x - 1.45, 3.38, z0 - 0.26), (x + 1.45, 3.38, z0 - 0.26), (x, 4.1, z0 - 0.26)], "white", both=True)
            for q in range(3):
                box(m, x - 1.6 - 0.3 * q, x + 1.6 + 0.3 * q, -0.3, 0.42 - 0.14 * q, z0 - 0.5 - 0.3 * q, z0 - 0.2 - 0.3 * q, "stone")
        else:
            casement(m, FRONT, d / 2, x, 1.9, 1.0, 1.5)
        casement(m, FRONT, d / 2, x, 5.2, 1.0, 1.5)
    for face, half, ln in ((LEFT, w / 2, d), (RIGHT, w / 2, d), (BACK, d / 2, w)):
        n = max(2, int(ln / 3.2))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            casement(m, face, half, al, 1.9, 0.9, 1.4)
            casement(m, face, half, al, 5.2, 0.9, 1.4)
    parapet(m, x0, x1, z0, z1, h, h=0.8, reg="brick", cap="stone", deck="stone", finials=True)
    # the cupola, the stacks, the flag
    lathe(m, (0.0, h, 0.6), [(1.5, 0.0), (1.5, 2.1)], 8, "white", rep=4)
    lathe(m, (0.0, h + 2.1, 0.6), [(1.7, 0.0), (1.7, 0.15), (1.3, 0.6), (0.7, 1.15), (0.0, 1.45)], 8, "slate", rep=3)
    for a in range(8):
        n_ = (math.cos(a * math.pi / 4 + math.pi / 8), math.sin(a * math.pi / 4 + math.pi / 8))
        decal(m, (n_[0] * 1.4, h + 1.1, 0.6 + n_[1] * 1.4), 0.6, 1.3, n_, "casement", 0.02)
    lathe(m, (0.0, h + 3.55, 0.6), [(0.1, 0.0), (0.18, 0.2), (0.0, 0.5)], 5, "gold")
    chimney(m, x0 + 1.4, z1 - 1.4, h, h + 2.4, w=1.1)
    chimney(m, x1 - 1.4, z1 - 1.4, h, h + 2.4, w=1.1)
    flag(m, (x0 + 1.2, h + 0.8, z0 + 1.2), 4.4, 2.2, 1.3)


def kirk(m, W, L, h, tower_w=4.0, tower_h=13.0, reg="stone_rough", spire=3.0):
    """An English parish church, its west tower on the plaza at -z: a square tower with battlements and a short leaded spire, the
    door in its foot, a nave under a steep shingle roof with lancet windows, a lower chancel."""
    hw = W / 2
    tw = tower_w / 2
    zt0 = -L / 2
    zn0, zn1 = zt0 + tower_w - 0.3, L / 2 - L * 0.2
    zc1 = L / 2
    walls4(m, -hw, hw, zn0, zn1, -SKIRT, h, reg)
    rise = W * 0.5
    roof_gable(m, -hw, hw, zn0, zn1, h, rise, eave=0.3, verge=0.15, reg="shingle", ridge_reg="shingle", along="z", gable=reg)
    cw = hw * 0.72
    walls4(m, -cw, cw, zn1, zc1, -SKIRT, h * 0.82, reg)
    roof_gable(m, -cw, cw, zn1, zc1, h * 0.82, cw * 2 * 0.5, eave=0.3, verge=0.15, reg="shingle", ridge_reg="shingle", along="z", gable=reg)
    decal(m, (0.0, h * 0.82 * 0.55, zc1), 1.2, h * 0.5, BACK, "arch", 0.03)
    nb = max(2, int((zn1 - zn0) / 3.4))
    for k in range(nb):
        al = zn0 + (zn1 - zn0) * (k + 0.5) / nb
        for face in (LEFT, RIGHT):
            decal(m, _on(face, al, h * 0.55, 0.0, hw), 0.8, h * 0.5, face, "arch", 0.03)
    # the tower
    block(m, -tw, tw, -SKIRT, tower_h, zt0, zt0 + tower_w, reg, top="stone")
    for yy in (tower_h * 0.36, tower_h * 0.7):
        box(m, -tw - 0.08, tw + 0.08, yy, yy + 0.16, zt0 - 0.08, zt0 + tower_w + 0.08, "white")
    box(m, -tw - 0.12, tw + 0.12, tower_h - 0.1, tower_h + 0.12, zt0 - 0.12, zt0 + tower_w + 0.12, "white")
    decal(m, (0.0, 1.5, zt0), 1.7, 3.0, FRONT, "arch", 0.03)
    decal(m, (0.0, 1.3, zt0), 1.25, 2.5, FRONT, "door", 0.05)
    decal(m, (0.0, tower_h * 0.52, zt0), 0.8, 1.7, FRONT, "arch", 0.03)
    for face, at in ((FRONT, -zt0), (LEFT, tw), (RIGHT, tw)):
        c = _on(face, 0.0 if face[0] == 0 else zt0 + tw, tower_h * 0.84, 0.0, at)
        decal(m, c, 0.9, 1.6, face, "arch", 0.03)
    decal(m, (0.0, tower_h * 0.84, zt0 + tower_w), 0.9, 1.6, BACK, "arch", 0.03)
    sq = [(tw, zt0 + tower_w), (-tw, zt0 + tower_w), (-tw, zt0), (tw, zt0)]
    inn = offs(sq, -0.22)
    for k in range(4):
        a, b = inn[k], inn[(k + 1) % 4]
        nm_ = 5
        for q in range(nm_):
            if q % 2 == 0:
                t0, t1 = q / nm_, (q + 1) / nm_
                parapet_run(m, (lerp(a[0], b[0], t0), lerp(a[1], b[1], t0)), (lerp(a[0], b[0], t1), lerp(a[1], b[1], t1)), tower_h + 0.12, hgt=0.9, thick=0.4,
                            gaps=0, reg=reg)
            else:
                t0, t1 = q / nm_, (q + 1) / nm_
                parapet_run(m, (lerp(a[0], b[0], t0), lerp(a[1], b[1], t0)), (lerp(a[0], b[0], t1), lerp(a[1], b[1], t1)), tower_h + 0.12, hgt=0.45, thick=0.4,
                            gaps=0, reg=reg)
    if spire > 0:
        lathe(m, (0.0, tower_h + 0.12, zt0 + tw), [(tw * 0.78, 0.0), (0.0, spire)], 4, "slate", rep=2, a0=math.pi / 4)
        m.bar((0.0, tower_h + spire, zt0 + tw), (0.0, tower_h + spire + 0.9, zt0 + tw), 0.05, "iron", sides=3)
        box(m, -0.3, 0.2, tower_h + spire + 0.7, tower_h + spire + 0.95, zt0 + tw - 0.03, zt0 + tw + 0.03, "gold")


def b_en_cv_chapel(m):
    kirk(m, 7.0, 11.6, 4.0, tower_w=3.2, tower_h=7.6, spire=2.2)


def b_en_cv_church(m):
    kirk(m, 8.6, 18.2, 5.0, tower_w=4.0, tower_h=12.2, spire=3.4)


def b_en_cv_cathedral(m):
    kirk(m, 11.4, 19.0, 6.0, tower_w=4.8, tower_h=13.4, spire=3.6)


def b_en_cv_twin_cathedral(m):
    kirk(m, 13.4, 23.2, 6.6, tower_w=5.4, tower_h=14.6, spire=4.2)


def b_en_church(m):             # (the long parish church of a generated town: the nave along the street, the tower at its left end)
    sub = M()
    kirk(sub, 9.0, 25.0, 5.4, tower_w=4.4, tower_h=12.6, spire=3.4)
    put(m, sub, (0, 0, 0), yaw=-math.pi / 2)


def b_en_cv_mansion(m):
    english(m, 9.0, 6.6, 2, "gable", seed=151, timber=False)


EN = {
    "en_house_hip_s": lambda m: english(m, 7.0, 7.0, 1, "gable", seed=103, along="z", wall_h=3.6),
    "en_house_hip_m": lambda m: english(m, 9.0, 9.0, 2, "gable", seed=107, along="z"),
    "en_house_gable_s": lambda m: english(m, 8.0, 6.2, 1, "gable", seed=111, wall_h=3.5),
    "en_house_gable_m": lambda m: english(m, 10.0, 7.2, 2, "gable", seed=114),
    "en_house_gable_l": lambda m: english(m, 13.0, 8.0, 2, "gable", seed=131),
    "en_house_flat_s": lambda m: english(m, 7.6, 6.4, 1, "flat", seed=121, wall_h=3.2, timber=False),
    "en_house_flat_m": lambda m: english(m, 10.6, 7.8, 1, "flat", seed=125, wall_h=3.5, timber=False),
    "en_house_hip_s.b": lambda m: english(m, 7.0, 7.0, 1, "gable", seed=203, along="z", wall_h=3.6),
    "en_house_hip_s.c": lambda m: english(m, 7.0, 7.0, 1, "gable", seed=204, wall_h=3.6),
    "en_house_hip_m.b": lambda m: english(m, 9.0, 9.0, 2, "gable", seed=207, along="z"),
    "en_house_hip_m.c": lambda m: english(m, 9.0, 9.0, 2, "gable", seed=208),
    "en_house_gable_s.b": lambda m: english(m, 8.0, 6.2, 1, "gable", seed=211, wall_h=3.5),
    "en_house_gable_s.c": lambda m: english(m, 8.0, 6.2, 1, "gable", seed=212, wall_h=3.5),
    "en_house_gable_m.b": lambda m: english(m, 10.0, 7.2, 2, "gable", seed=214),
    "en_house_gable_m.c": lambda m: english(m, 10.0, 7.2, 2, "gable", seed=215),
    "en_house_gable_l.b": lambda m: english(m, 13.0, 8.0, 2, "gable", seed=231),
    "en_house_flat_s.b": lambda m: english(m, 7.6, 6.4, 1, "flat", seed=221, wall_h=3.2, timber=False),
    "en_house_flat_m.b": lambda m: english(m, 10.6, 7.8, 1, "flat", seed=225, wall_h=3.5, timber=False),
    "en_tavern": b_en_tavern, "en_shop": b_en_shop, "en_store": b_en_store, "en_warehouse": b_en_warehouse, "en_chandler": b_en_chandler,
    "en_governor": b_en_governor, "en_church": b_en_church, "en_cv_chapel": b_en_cv_chapel, "en_cv_church": b_en_cv_church,
    "en_cv_cathedral": b_en_cv_cathedral, "en_cv_twin_cathedral": b_en_cv_twin_cathedral, "en_cv_mansion": b_en_cv_mansion,
}


# ---------------------------------------------------------------------------------------------------------------------------------
# the French town (france: Saint-Christophe, Martinique, the coast of Saint-Domingue): colombage on a stone footing or over a stone
# ground floor, tall shuttered windows, steep hipped roofs flared at the eaves in shingle or slate, lucarnes. Keys "fr_" + the name.
def roof_flared(m, x0, x1, z0, z1, y, rise, reg="shingle", along="x", skirt=0.85, eave=0.55):
    """A steep hipped roof kicked out at the eaves (a coyau): a low skirt, the steep roof rising from inside it."""
    lo = skirt * 0.42
    roof_hip(m, x0, x1, z0, z1, y, min(x1 - x0, z1 - z0) / 2 * 0.42, eave=eave, reg=reg, ridge_reg=reg, along=along)
    roof_hip(m, x0 + skirt, x1 - skirt, z0 + skirt, z1 - skirt, y + lo, rise, eave=0.0, reg=reg, ridge_reg=reg, along=along, fascia=reg)


def french(m, w, d, storeys=1, roof="hip", seed=0, wall_h=None, along="x", stone=None, rreg=None):
    """A French colonial house: a timber frame with limewashed panels on a stone footing, or over a ground floor of stone; tall
    windows between shutters; a steep flared roof; a plastered stack."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    h = wall_h or (3.4 if storeys == 1 else 6.2)
    h1 = h if storeys == 1 else h / 2
    st = (rng.uniform() < 0.35) if stone is None else stone
    upr = "plaster" if st else "halftimber"
    usz = None if st else ((2.4, h - h1) if storeys > 1 else (2.4, h - 0.6))
    if storeys == 1:
        walls4(m, x0, x1, z0, z1, -SKIRT, 0.6, "stone_rough")
        walls4(m, x0, x1, z0, z1, 0.6, h, upr, usz)
    else:
        walls4(m, x0, x1, z0, z1, -SKIRT, h1, "stone_rough" if not st else "plaster")
        walls4(m, x0, x1, z0, z1, h1, h, upr, usz)
        box(m, x0 - 0.05, x1 + 0.05, h1 - 0.1, h1 + 0.08, z0 - 0.06, z0 + 0.02, "wood_dk" if not st else "white")
    hw, hd = w / 2, d / 2
    bays = max(2, int(w / 2.4))
    xs = [x0 + w * (k + 0.5) / bays for k in range(bays)]
    dk = int(rng.integers(0, bays))
    for k, x in enumerate(xs):
        if k == dk:
            door(m, FRONT, hd, x, 1.3, 2.4, "door_p", surround="white", arch=st)
        else:
            window(m, FRONT, hd, x, 1.75, 0.9, 1.6, "shutter")
        if storeys > 1:
            window(m, FRONT, hd, x, h1 + 1.5, 0.9, 1.5, "shutter")
    for face, half, ln in ((LEFT, hw, d), (RIGHT, hw, d), (BACK, hd, w)):
        n = max(1, int(ln / 3.4))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            if rng.uniform() < 0.7:
                window(m, face, half, al, 1.75, 0.8, 1.4, "shutter")
            if storeys > 1 and rng.uniform() < 0.75:
                window(m, face, half, al, h1 + 1.5, 0.8, 1.4, "shutter")
    if roof == "flat":
        parapet(m, x0, x1, z0, z1, h, h=0.7, reg=upr if st else "plaster", cap="white", deck="azotea", finials=False)
        chimney(m, x1 - 0.7, z1 - 0.7, h, h + 1.7, reg="plaster")
        return
    rr = rreg or ("shingle" if rng.uniform() < 0.7 else "slate")
    rise = min(w, d) * (0.62 if storeys == 1 else 0.56)
    roof_flared(m, x0, x1, z0, z1, h, rise, reg=rr, along=along)
    cx = (x1 - 1.6) if rng.uniform() < 0.5 else (x0 + 1.6)
    chimney(m, cx, 0.3, h + 0.3, h + rise * 0.55 + 1.6, w=0.85, reg="plaster")
    if storeys > 1 or w > 8.5:
        for x in ((xs[0], xs[-1]) if bays > 2 else (0.0,)):
            dormer(m, x, h + 0.55, z0 + 1.0, FRONT, w=1.0, h=1.1, depth=2.0, wall="plaster", roof=rr, win="window")
    if storeys > 1 and rng.uniform() < 0.6:
        b0, b1 = max(x0 + 0.3, xs[dk] - 1.9), min(x1 - 0.3, xs[dk] + 1.9)
        balcony(m, FRONT, hd, b0, b1, h1 + 0.05, roofed=False)


def b_fr_tavern(m):             # a French auberge: stone below, colombage above, a long gallery, the sign of a bush on a pole, casks
    w, d = 11.4, 8.4
    french(m, w, d, 2, "hip", seed=342, stone=False)
    m.bar((w / 2 - 0.4, 3.4, -d / 2), (w / 2 - 0.4, 4.0, -d / 2 - 1.8), 0.08, "wood_dk", sides=4)
    lump(m, (w / 2 - 0.4, 3.75, -d / 2 - 1.9), 0.4, 0.4, 0.4, "canopy_dk", seed=345, lat=2, lon=6, under=1.0)
    C.cask(m, (-w / 2 + 0.9, 0.0, -d / 2 - 0.75), 0.42, 1.0)
    C.cask(m, (-w / 2 + 1.9, 0.0, -d / 2 - 0.7), 0.42, 1.0)
    C.cask(m, (-w / 2 + 1.4, 0.0, -d / 2 - 1.6), 0.36, 0.9, lying=True, yaw=0.3)
    box(m, 1.6, 3.6, 0.38, 0.48, -d / 2 - 0.85, -d / 2 - 0.45, "wood")
    for x in (1.75, 3.45):
        box(m, x - 0.06, x + 0.06, 0.0, 0.38, -d / 2 - 0.82, -d / 2 - 0.48, "wood_dk")


def b_fr_shop(m):               # a French boutique: a stone room under a terrace (its deck the Spanish shop's), an open shopfront under
    # a pent of shingles, the goods on its board
    w, d, h = 7.4, 7.0, 3.8
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "plaster")
    walls4(m, x0 - 0.03, x1 + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.7, "stone_rough")
    parapet(m, x0, x1, z0, z1, h, h=0.6, reg="plaster", cap="white", deck="azotea", finials=False)
    decal(m, (-0.9, 1.5, z0), 3.4, 2.3, FRONT, "dark", 0.04)
    for sgn in (-1, 1):
        box(m, -0.9 + sgn * 1.82 - 0.1, -0.9 + sgn * 1.82 + 0.1, 0.0, 2.8, z0 - 0.1, z0, "wood_dk")
    box(m, -2.7, 0.9, 0.85, 0.95, z0 - 0.75, z0 - 0.05, "wood")
    goods(m, (-0.9, 0.95, z0 - 0.4), seed=15, n=5, spread=1.5)
    fill(m, [(-3.1, 2.75, z0 - 1.5), (1.3, 2.75, z0 - 1.5), (1.3, 3.35, z0), (-3.1, 3.35, z0)], "shingle", out=(0, 0, z0), udir=(1, 0, 0))
    for x in (-3.0, 1.2):
        m.bar((x, 0.0, z0 - 1.4), (x, 2.75, z0 - 1.4), 0.12, "wood_dk", sides=4)
    door(m, FRONT, d / 2, 2.4, 1.2, 2.4, "door_p", surround="white")
    window(m, LEFT, w / 2, 0.5, 1.8, 0.8, 1.3, "shutter")
    window(m, RIGHT, w / 2, -0.5, 1.8, 0.8, 1.3, "shutter")


def fr_shed(m, w, d, h, doors, hoist=True):
    """A French magasin: stone walls, cart doors under timber lintels, a steep flared roof of shingles."""
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "stone_rough")
    for x in doors:
        decal(m, (x, 1.45, z0), 2.4, 2.9, FRONT, "door", 0.04)
        box_on(m, FRONT, d / 2, x, 2.92, 3.16, 1.45, 0.12, "wood_dk")
    roof_flared(m, x0, x1, z0, z1, h, d * 0.5, reg="shingle")
    if hoist:
        dormer(m, 0.0 if len(doors) != 1 else w / 4, h + 0.5, z0 + 0.9, FRONT, w=1.5, h=1.6, depth=2.4, wall="wood_grey", roof="shingle", win="door")
    for al in (-d / 4, d / 4):
        window(m, LEFT, w / 2, al, 2.0, 0.8, 1.1, "shutter")
        window(m, RIGHT, w / 2, al, 2.0, 0.8, 1.1, "shutter")


def b_fr_store(m):
    fr_shed(m, 10.4, 8.6, 3.8, [-1.2])
    C.cask(m, (3.6, 0.0, -4.9), 0.42, 1.0)
    C.cask(m, (4.4, 0.0, -4.8), 0.4, 0.95)


def b_fr_warehouse(m):
    fr_shed(m, 17.6, 12.2, 4.4, [-5.4, 0.0, 5.4])


def b_fr_chandler(m):
    fr_shed(m, 8.4, 8.0, 3.6, [-0.8], hoist=False)
    x0 = 4.2
    for z in (-3.4, 3.4):
        m.bar((x0 + 2.6, -0.2, z), (x0 + 2.6, 2.4, z), 0.18, "wood_dk", sides=4)
    fill(m, [(x0, 3.2, -3.9), (x0 + 3.0, 2.4, -3.9), (x0 + 3.0, 2.4, 3.9), (x0, 3.2, 3.9)], "shingle", out=(x0 + 2, 0, 0), udir=(0, 0, 1))
    for k in range(4):
        m.bar((x0 + 0.5 + 0.2 * k, 0.2 + 0.16 * k, -3.2), (x0 + 0.5 + 0.2 * k, 0.2 + 0.16 * k, 3.0), 0.16, "wood", sides=5)
    lathe(m, (x0 + 1.9, 0.0, -2.0), [(0.5, 0.0), (0.5, 0.5), (0.3, 0.5)], 8, "rope", rep=2)
    m.bar((-3.2, 0.1, -4.6), (-1.8, 1.5, -4.2), 0.1, "iron", sides=4)
    m.bar((-3.5, 0.15, -4.3), (-2.8, 0.15, -5.0), 0.09, "iron", sides=4)


def pepperpot(m, cx, cz, r, y0, y1, cone=2.6, reg="plaster", roof="slate", n=8):
    """A round turret under a conical cap (a chateau's corner)."""
    lathe(m, (cx, 0.0, cz), [(r, y0), (r, y1)], n, reg, rep=3)
    lathe(m, (cx, y1, cz), [(r + 0.22, 0.0), (r + 0.22, 0.12), (0.0, cone)], n, roof, rep=3)
    lathe(m, (cx, y1 + cone, cz), [(0.06, -0.1), (0.06, 0.5), (0.0, 0.6)], 4, "iron")


def b_fr_governor(m):           # the governor's hotel: dressed stone, tall shuttered windows, a terrace behind a balustrade (its deck the
    # Spanish governor's), a round turret under a slate cap on each front corner, a frontispiece with the arms, the lilies flying
    w, d, h = 18.4, 12.6, 7.0
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "stone")
    box(m, x0 - 0.06, x1 + 0.06, 3.4, 3.6, z0 - 0.07, z0 + 0.02, "white")
    box(m, x0 - 0.1, x1 + 0.1, h - 0.3, h, z0 - 0.14, z0 + 0.02, "white")
    xs = [x0 + w * (k + 0.5) / 7 for k in range(7)]
    for k, x in enumerate(xs):
        if k == 3:
            block(m, x - 1.9, x + 1.9, -SKIRT, h + 1.9, z0 - 0.45, z0, "stone")
            tri(m, [(x - 2.1, h + 1.9, z0 - 0.5), (x + 2.1, h + 1.9, z0 - 0.5), (x, h + 3.1, z0 - 0.5)], "white", both=True)
            box(m, x - 2.1, x + 2.1, h + 1.75, h + 1.95, z0 - 0.55, z0, "white")
            decal(m, (x, 1.6, z0 - 0.45), 1.9, 3.2, FRONT, "arch", 0.03)
            decal(m, (x, 1.4, z0 - 0.45), 1.4, 2.7, FRONT, "door_p", 0.05)
            decal(m, (x, 5.0, z0 - 0.45), 1.1, 2.0, FRONT, "window", 0.04)
            box(m, x - 0.4, x + 0.4, h + 0.5, h + 1.4, z0 - 0.55, z0 - 0.45, "gold")
            for q in range(3):
                box(m, x - 1.9 - 0.3 * q, x + 1.9 + 0.3 * q, -0.3, 0.42 - 0.14 * q, z0 - 0.95 - 0.3 * q, z0 - 0.65 - 0.3 * q, "stone")
        else:
            window(m, FRONT, d / 2, x, 1.95, 1.0, 1.9, "shutter")
            window(m, FRONT, d / 2, x, 5.2, 1.0, 1.8, "shutter")
    for face, half, ln in ((LEFT, w / 2, d), (RIGHT, w / 2, d), (BACK, d / 2, w)):
        n = max(2, int(ln / 3.2))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            window(m, face, half, al, 1.95, 0.9, 1.7, "shutter")
            window(m, face, half, al, 5.2, 0.9, 1.6, "shutter")
    parapet(m, x0, x1, z0, z1, h, h=0.8, reg="stone", cap="white", deck="azotea", finials=True)
    for sx in (-1, 1):
        pepperpot(m, sx * (w / 2 + 0.35), z0 - 0.35, 1.25, -SKIRT, h + 1.6, cone=3.0, reg="stone")
        decal(m, (sx * (w / 2 + 0.35), h + 0.7, z0 - 0.35 - 1.26), 0.5, 1.0, FRONT, "arch", 0.01)
    chimney(m, x0 + 1.4, z1 - 1.2, h, h + 2.6, w=1.1, reg="stone")
    chimney(m, x1 - 1.4, z1 - 1.2, h, h + 2.6, w=1.1, reg="stone")
    C.banner(m, (0.0, h + 0.8, z0 + 1.6), 4.6, 2.2, 1.3, reg="white", mask=NONE, pole="wood_dk", fin="gold", tails=0)   # (the white flag of France)


def eglise(m, W, L, h, fleche=5.0, reg="stone_rough"):
    """A French parish church, its west front on the plaza at -z: a round-headed door under an oculus, a steep slate roof, a
    slender fleche over the front, buttresses, a narrower choir."""
    hw = W / 2
    z0, zn1, z1 = -L / 2, L / 2 - L * 0.22, L / 2
    walls4(m, -hw, hw, z0, zn1, -SKIRT, h, reg)
    rise = W * 0.62
    roof_gable(m, -hw, hw, z0, zn1, h, rise, eave=0.3, verge=0.0, reg="slate", ridge_reg="slate", along="z", gable=reg)
    box(m, -hw - 0.12, hw + 0.12, h - 0.12, h + 0.1, z0 - 0.1, z0 + 0.25, "white")
    cw = hw * 0.74
    walls4(m, -cw, cw, zn1, z1, -SKIRT, h * 0.85, reg)
    roof_hip(m, -cw, cw, zn1 - 0.4, z1, h * 0.85, cw * 1.15, eave=0.3, reg="slate", ridge_reg="slate", along="z")
    decal(m, (0.0, 1.6, z0), 1.9, 3.2, FRONT, "arch", 0.03)
    decal(m, (0.0, 1.4, z0), 1.4, 2.7, FRONT, "door", 0.05)
    decal(m, (0.0, h + rise * 0.22, z0), 1.1, 1.1, FRONT, "window", 0.03)
    nb = max(2, int((zn1 - z0) / 3.4))
    for k in range(nb):
        al = z0 + (zn1 - z0) * (k + 0.5) / nb
        for face in (LEFT, RIGHT):
            decal(m, _on(face, al, h * 0.58, 0.0, hw), 0.8, h * 0.48, face, "arch", 0.03)
    for k in range(nb + 1):
        al = z0 + (zn1 - z0) * k / nb
        for sx in (-1, 1):
            block(m, min(sx * hw, sx * (hw + 0.7)), max(sx * hw, sx * (hw + 0.7)), -SKIRT, h * 0.78, al - 0.3, al + 0.3, reg, top="white")
    # the fleche: a boarded belfry astride the ridge, a slate spire, a cross
    fz = z0 + 1.6
    fy = h + rise - 0.9
    block(m, -0.75, 0.75, fy, fy + 1.9, fz - 0.75, fz + 0.75, "wood_grey", size=(1.2, 2.4))
    for face, c in ((FRONT, (0.0, fy + 1.1, fz - 0.75)), (BACK, (0.0, fy + 1.1, fz + 0.75)), (LEFT, (-0.75, fy + 1.1, fz)), (RIGHT, (0.75, fy + 1.1, fz))):
        decal(m, c, 0.6, 0.9, face, "dark", 0.02)
    lathe(m, (0.0, fy + 1.9, fz), [(1.15, 0.0), (0.55, 0.7), (0.0, fleche)], 4, "slate", rep=2, a0=math.pi / 4)
    m.bar((0.0, fy + 1.9 + fleche - 0.2, fz), (0.0, fy + 1.9 + fleche + 0.9, fz), 0.05, "iron", sides=3)
    box(m, -0.28, 0.28, fy + 1.9 + fleche + 0.45, fy + 1.9 + fleche + 0.52, fz - 0.03, fz + 0.03, "iron")


def b_fr_church(m):
    sub = M()
    eglise(sub, 9.0, 25.0, 5.4, fleche=5.5)
    put(m, sub, (0, 0, 0), yaw=-math.pi / 2)


FR = {
    "fr_house_hip_s": lambda m: french(m, 7.0, 7.0, 1, "hip", seed=303, wall_h=3.5),
    "fr_house_hip_m": lambda m: french(m, 9.0, 9.0, 2, "hip", seed=307),
    "fr_house_gable_s": lambda m: french(m, 8.0, 6.2, 1, "hip", seed=311, wall_h=3.4),
    "fr_house_gable_m": lambda m: french(m, 10.0, 7.2, 2, "hip", seed=314),
    "fr_house_gable_l": lambda m: french(m, 13.0, 8.0, 2, "hip", seed=331),
    "fr_house_flat_s": lambda m: french(m, 7.6, 6.4, 1, "flat", seed=321, wall_h=3.2, stone=True),
    "fr_house_flat_m": lambda m: french(m, 10.6, 7.8, 1, "flat", seed=325, wall_h=3.5, stone=True),
    "fr_house_hip_s.b": lambda m: french(m, 7.0, 7.0, 1, "hip", seed=403, wall_h=3.5),
    "fr_house_hip_s.c": lambda m: french(m, 7.0, 7.0, 1, "hip", seed=404, wall_h=3.5),
    "fr_house_hip_m.b": lambda m: french(m, 9.0, 9.0, 2, "hip", seed=407),
    "fr_house_hip_m.c": lambda m: french(m, 9.0, 9.0, 2, "hip", seed=408),
    "fr_house_gable_s.b": lambda m: french(m, 8.0, 6.2, 1, "hip", seed=411, wall_h=3.4),
    "fr_house_gable_s.c": lambda m: french(m, 8.0, 6.2, 1, "hip", seed=412, wall_h=3.4),
    "fr_house_gable_m.b": lambda m: french(m, 10.0, 7.2, 2, "hip", seed=414),
    "fr_house_gable_m.c": lambda m: french(m, 10.0, 7.2, 2, "hip", seed=415),
    "fr_house_gable_l.b": lambda m: french(m, 13.0, 8.0, 2, "hip", seed=431),
    "fr_house_flat_s.b": lambda m: french(m, 7.6, 6.4, 1, "flat", seed=421, wall_h=3.2, stone=True),
    "fr_house_flat_m.b": lambda m: french(m, 10.6, 7.8, 1, "flat", seed=425, wall_h=3.5, stone=True),
    "fr_tavern": b_fr_tavern, "fr_shop": b_fr_shop, "fr_store": b_fr_store, "fr_warehouse": b_fr_warehouse, "fr_chandler": b_fr_chandler,
    "fr_governor": b_fr_governor, "fr_church": b_fr_church,
    "fr_cv_chapel": lambda m: eglise(m, 7.0, 11.6, 4.0, fleche=3.6),
    "fr_cv_church": lambda m: eglise(m, 8.6, 18.2, 5.0, fleche=5.2),
    "fr_cv_cathedral": lambda m: eglise(m, 11.4, 19.0, 6.0, fleche=6.0),
    "fr_cv_twin_cathedral": lambda m: eglise(m, 13.4, 23.2, 6.6, fleche=6.8),
    "fr_cv_mansion": lambda m: french(m, 9.0, 6.6, 2, "hip", seed=351, stone=True, rreg="slate"),
}


# ---------------------------------------------------------------------------------------------------------------------------------
# the Dutch town (dutch: Curacao, Sint Eustatius, as New Amsterdam): narrow brick houses with their stepped gables to the street,
# stone bands and copings, red pantiles, a hoist beam over the loft door, a stoop, painted doors and shutters. Keys "nl_" + the name.
def step_gable(m, a0, a1, y, rise, plane, axis="x", reg="brick", steps=5, t=0.32, side=-1):
    """A stepped gable standing above y on a wall: along x at z = plane (`axis` "x") or along z at x = plane; `side` the way it
    faces (-1 toward the negative axis). Each step capped in stone, a finial on the top one."""
    sw = (a1 - a0) / (2 * steps - 1)
    sh = (rise + 0.55) / steps
    pa, pb = (plane - 0.03, plane + t - 0.03) if side < 0 else (plane - t + 0.03, plane + 0.03)
    for k in range(steps):
        lo, hi = a0 + k * sw, a1 - k * sw
        ya, yb = y + k * sh, y + (k + 1) * sh
        if axis == "x":
            block(m, lo, hi, ya, yb, pa, pb, reg, top="white")
        else:
            block(m, pa, pb, ya, yb, lo, hi, reg, top="white")
        for (ca, cb) in (((lo, lo + sw), (hi - sw, hi)) if k < steps - 1 else ((lo, hi),)):
            if axis == "x":
                box(m, ca - 0.05, cb + 0.05, yb, yb + 0.09, pa - 0.05, pb + 0.05, "white")
            else:
                box(m, pa - 0.05, pb + 0.05, yb, yb + 0.09, ca - 0.05, cb + 0.05, "white")
    mid = (a0 + a1) / 2
    top = y + steps * sh + 0.09
    c = (mid, top, (pa + pb) / 2) if axis == "x" else ((pa + pb) / 2, top, mid)
    lathe(m, c, [(0.16, 0.0), (0.16, 0.2), (0.08, 0.32), (0.14, 0.5), (0.0, 0.72)], 5, "white")
    return top


def dutch(m, w, d, storeys=1, roof="gable", seed=0, wall_h=None, along="z", plaster=None, hoist=True):
    """A Dutch town house: brick (or limewashed), stone bands, tall casements, a painted door on a stoop; a steep pantile roof
    between stepped gables, to the street (`along` "z") or at the ends (`along` "x")."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    h = wall_h or (3.4 if storeys == 1 else 6.2)
    h1 = h if storeys == 1 else h / 2
    pl = (rng.uniform() < 0.3) if plaster is None else plaster
    reg = "plaster" if pl else "brick"
    walls4(m, x0, x1, z0, z1, -SKIRT, h, reg)
    walls4(m, x0 - 0.03, x1 + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.45, "stone")
    if storeys > 1:
        box(m, x0 - 0.05, x1 + 0.05, h1 - 0.1, h1 + 0.06, z0 - 0.06, z0 + 0.02, "white")
    hw, hd = w / 2, d / 2
    bays = max(2, int(w / 2.4))
    xs = [x0 + w * (k + 0.5) / bays for k in range(bays)]
    dk = int(rng.integers(0, bays))
    for k, x in enumerate(xs):
        if k == dk:
            decal(m, (x, 1.55, z0), 1.15, 2.2, FRONT, "door_p", 0.04)
            decal(m, (x, 2.9, z0), 1.15, 0.45, FRONT, "casement", 0.04)
            for sgn in (-1, 1):
                box(m, x + sgn * 0.7 - 0.1, x + sgn * 0.7 + 0.1, 0.4, 3.2, z0 - 0.1, z0, "white")
            box(m, x - 0.85, x + 0.85, 3.15, 3.32, z0 - 0.14, z0, "white")
            for q in range(2):
                box(m, x - 0.9 - 0.25 * q, x + 0.9 + 0.25 * q, -0.3, 0.42 - 0.2 * q, z0 - 0.45 - 0.3 * q, z0 - 0.1 - 0.3 * q, "stone")
        else:
            casement(m, FRONT, hd, x, 1.95, 1.0, 1.7)
            box_on(m, FRONT, hd, x, 2.8, 2.95, 0.6, 0.06, "white")
        if storeys > 1:
            casement(m, FRONT, hd, x, h1 + 1.5, 0.95, 1.5)
    for face, half, ln in ((LEFT, hw, d), (RIGHT, hw, d), (BACK, hd, w)):
        n = max(1, int(ln / 3.6))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            if rng.uniform() < 0.6:
                window(m, face, half, al, 1.9, 0.8, 1.3, "shutter")
            if storeys > 1 and rng.uniform() < 0.7:
                casement(m, face, half, al, h1 + 1.5, 0.8, 1.2)
    if roof == "flat":
        parapet(m, x0, x1, z0, z1, h, h=0.7, reg=reg, cap="white", deck="stone", finials=False)
        chimney(m, x1 - 0.7, z1 - 0.7, h, h + 1.8)
        return
    if along == "z":
        rise = w * 0.56
        roof_gable(m, x0 + 0.05, x1 - 0.05, z0 + 0.25, z1 - 0.25, h, rise, eave=0.3, verge=0.0, reg="tile", ridge_reg="tile_ridge", along="z", gable=reg)
        top = step_gable(m, x0, x1, h, rise, z0, "x", reg, steps=5 if w < 9.5 else 6, side=-1)
        step_gable(m, x0, x1, h, rise, z1, "x", reg, steps=5 if w < 9.5 else 6, side=1)
        decal(m, (0.0, h + rise * 0.3, z0), 0.9, 1.3, FRONT, "door" if hoist else "casement", 0.04)
        if hoist:
            m.bar((0.0, h + rise * 0.82, z0 + 0.2), (0.0, h + rise * 0.82, z0 - 1.2), 0.14, "wood_dk", sides=4)
            m.bar((0.0, h + rise * 0.8, z0 - 1.1), (0.0, h * 0.55, z0 - 1.1), 0.03, "rope", sides=3)
        chimney(m, x1 - 0.5, 0.5, h - 0.4, h + rise * 0.3 + 1.6)
    else:
        rise = d * 0.56
        roof_gable(m, x0 + 0.25, x1 - 0.25, z0 + 0.05, z1 - 0.05, h, rise, eave=0.3, verge=0.0, reg="tile", ridge_reg="tile_ridge", along="x", gable=reg)
        step_gable(m, z0, z1, h, rise, x0, "z", reg, steps=5, side=-1)
        step_gable(m, z0, z1, h, rise, x1, "z", reg, steps=5, side=1)
        if w > 9.5:
            for x in (xs[0], xs[-1]):
                dormer(m, x, h + rise * 0.16, z0 + d / 2 * 0.2, FRONT, wall=reg if pl else "plaster", roof="tile")
        chimney(m, (x0 + x1) / 2 + w * 0.22, 0.4, h + rise * 0.4, h + rise + 1.0)


def b_nl_tavern(m):             # a Dutch tavern: two storeys of brick between stepped ends, a sign, a bench and casks on the stoop
    w, d = 11.4, 8.4
    dutch(m, w, d, 2, "gable", seed=542, along="x", plaster=False)
    m.bar((w / 2 - 0.6, 3.9, -d / 2), (w / 2 - 0.6, 3.9, -d / 2 - 1.5), 0.08, "iron", sides=4)
    box(m, w / 2 - 0.66, w / 2 - 0.54, 2.8, 3.8, -d / 2 - 1.45, -d / 2 - 0.45, "trim")
    C.cask(m, (-w / 2 + 0.9, 0.0, -d / 2 - 0.75), 0.42, 1.0)
    C.cask(m, (-w / 2 + 1.9, 0.0, -d / 2 - 0.7), 0.42, 1.0)
    box(m, 2.0, 4.0, 0.38, 0.48, -d / 2 - 0.85, -d / 2 - 0.45, "wood")
    for x in (2.15, 3.85):
        box(m, x - 0.06, x + 0.06, 0.0, 0.38, -d / 2 - 0.82, -d / 2 - 0.48, "wood_dk")


def b_nl_shop(m):               # a Dutch shop: brick under a flat roof (its deck the Spanish shop's), a wide window under a striped awning
    w, d, h = 7.4, 7.0, 3.8
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "brick")
    walls4(m, x0 - 0.03, x1 + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.45, "stone")
    parapet(m, x0, x1, z0, z1, h, h=0.6, reg="brick", cap="white", deck="stone", finials=False)
    decal(m, (-0.9, 1.65, z0), 3.3, 1.7, FRONT, "casement", 0.04)
    box(m, -2.7, 0.9, 0.7, 0.8, z0 - 0.3, z0, "white")
    awning(m, FRONT, d / 2, -3.0, 1.2, 3.1, depth=1.6)
    decal(m, (2.4, 1.5, z0), 1.15, 2.2, FRONT, "door_p", 0.04)
    box(m, 1.6, 3.2, -0.3, 0.3, z0 - 0.5, z0, "stone")
    casement(m, LEFT, w / 2, 0.5, 1.8, 0.8, 1.2)
    casement(m, RIGHT, w / 2, -0.5, 1.8, 0.8, 1.2)
    goods(m, (3.4, 0.3, z0 - 0.3), seed=19, n=2, spread=0.3)
    chimney(m, x0 + 0.7, z1 - 0.7, h, h + 1.8)


def pakhuis(m, w, d, h, doors):
    """A Dutch warehouse: brick between stepped end gables, round-headed cart doors banded in stone, loft doors under hoists."""
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "brick")
    walls4(m, x0 - 0.03, x1 + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.45, "stone")
    for x in doors:
        decal(m, (x, 1.6, z0), 2.6, 3.2, FRONT, "arch", 0.03)
        decal(m, (x, 1.45, z0), 2.1, 2.8, FRONT, "door", 0.05)
    rise = d * 0.52
    roof_gable(m, x0 + 0.25, x1 - 0.25, z0 + 0.05, z1 - 0.05, h, rise, eave=0.3, verge=0.0, reg="tile", ridge_reg="tile_ridge", along="x", gable="brick")
    step_gable(m, z0, z1, h, rise, x0, "z", "brick", steps=6, side=-1)
    step_gable(m, z0, z1, h, rise, x1, "z", "brick", steps=6, side=1)
    for x in doors:
        dormer(m, x, h + rise * 0.12, z0 + d / 2 * 0.14, FRONT, w=1.4, h=1.6, depth=2.6, wall="brick", roof="tile", win="door")
        m.bar((x, h + rise * 0.12 + 1.9, z0 + d / 2 * 0.14 + 0.3), (x, h + rise * 0.12 + 1.9, z0 - 1.0), 0.12, "wood_dk", sides=4)
    for al in (-d / 4, d / 4):
        casement(m, LEFT, w / 2, al, 2.0, 0.8, 1.1)
        casement(m, RIGHT, w / 2, al, 2.0, 0.8, 1.1)


def b_nl_store(m):
    pakhuis(m, 10.4, 8.6, 4.0, [0.0])
    C.cask(m, (3.6, 0.0, -4.9), 0.42, 1.0)
    C.cask(m, (4.4, 0.0, -4.8), 0.4, 0.95)


def b_nl_warehouse(m):
    pakhuis(m, 17.6, 12.2, 4.6, [-5.4, 0.0, 5.4])


def b_nl_chandler(m):
    pakhuis(m, 8.4, 8.0, 3.8, [-0.8])
    x0 = 4.2
    for z in (-3.4, 3.4):
        m.bar((x0 + 2.6, -0.2, z), (x0 + 2.6, 2.4, z), 0.18, "wood_dk", sides=4)
    fill(m, [(x0 + 0.3, 3.2, -3.9), (x0 + 3.0, 2.4, -3.9), (x0 + 3.0, 2.4, 3.9), (x0 + 0.3, 3.2, 3.9)], "tile", out=(x0 + 2, 0, 0), udir=(0, 0, 1))
    for k in range(4):
        m.bar((x0 + 0.7 + 0.2 * k, 0.2 + 0.16 * k, -3.2), (x0 + 0.7 + 0.2 * k, 0.2 + 0.16 * k, 3.0), 0.16, "wood", sides=5)
    lathe(m, (x0 + 1.9, 0.0, -2.0), [(0.5, 0.0), (0.5, 0.5), (0.3, 0.5)], 8, "rope", rep=2)
    m.bar((-3.2, 0.1, -4.6), (-1.8, 1.5, -4.2), 0.1, "iron", sides=4)
    m.bar((-3.5, 0.15, -4.3), (-2.8, 0.15, -5.0), 0.09, "iron", sides=4)


def b_nl_governor(m):           # the Company's house: brick banded in stone, a stepped frontispiece over the door risen above the roof,
    # a flat roof behind a parapet (its deck the Spanish governor's), an eight-sided turret with a leaded cap, the flag
    w, d, h = 19.0, 12.6, 7.0
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "brick")
    walls4(m, x0 - 0.03, x1 + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.5, "stone")
    for yy in (3.4, h - 0.25):
        box(m, x0 - 0.06, x1 + 0.06, yy, yy + 0.2, z0 - 0.07, z0 + 0.02, "white")
    xs = [x0 + w * (k + 0.5) / 7 for k in range(7)]
    for k, x in enumerate(xs):
        if k == 3:
            block(m, x - 2.3, x + 2.3, -SKIRT, h, z0 - 0.4, z0, "brick")
            step_gable(m, x - 2.3, x + 2.3, h, 2.6, z0 - 0.37, "x", "brick", steps=4, t=0.4, side=-1)
            decal(m, (x, 1.6, z0 - 0.4), 1.9, 3.2, FRONT, "arch", 0.03)
            decal(m, (x, 1.4, z0 - 0.4), 1.4, 2.7, FRONT, "door_p", 0.05)
            casement(m, FRONT, d / 2 + 0.4, x, 5.2, 1.1, 1.7)
            box(m, x - 0.45, x + 0.45, h + 0.9, h + 1.8, z0 - 0.46, z0 - 0.4, "gold")
            for q in range(3):
                box(m, x - 1.7 - 0.3 * q, x + 1.7 + 0.3 * q, -0.3, 0.42 - 0.14 * q, z0 - 0.9 - 0.3 * q, z0 - 0.6 - 0.3 * q, "stone")
        else:
            casement(m, FRONT, d / 2, x, 1.95, 1.0, 1.7)
            casement(m, FRONT, d / 2, x, 5.2, 1.0, 1.6)
    for face, half, ln in ((LEFT, w / 2, d), (RIGHT, w / 2, d), (BACK, d / 2, w)):
        n = max(2, int(ln / 3.2))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            casement(m, face, half, al, 1.95, 0.9, 1.5)
            casement(m, face, half, al, 5.2, 0.9, 1.5)
    parapet(m, x0, x1, z0, z1, h, h=0.8, reg="brick", cap="white", deck="stone", finials=True)
    lathe(m, (0.0, h, 1.0), [(1.3, 0.0), (1.3, 2.4)], 8, "white", rep=4)
    lathe(m, (0.0, h + 2.4, 1.0), [(1.5, 0.0), (1.5, 0.15), (1.25, 0.5), (1.0, 0.8), (0.45, 1.1), (0.4, 1.5), (0.0, 2.3)], 8, "slate", rep=3)
    for a in range(8):
        n_ = (math.cos(a * math.pi / 4 + math.pi / 8), math.sin(a * math.pi / 4 + math.pi / 8))
        decal(m, (n_[0] * 1.2, h + 1.3, 1.0 + n_[1] * 1.2), 0.55, 1.4, n_, "casement", 0.02)
    lathe(m, (0.0, h + 4.7, 1.0), [(0.1, 0.0), (0.18, 0.2), (0.0, 0.5)], 5, "gold")
    chimney(m, x0 + 1.4, z1 - 1.4, h, h + 2.4, w=1.1)
    chimney(m, x1 - 1.4, z1 - 1.4, h, h + 2.4, w=1.1)
    flag(m, (x0 + 1.2, h + 0.8, z0 + 1.2), 4.4, 2.2, 1.3)


def kerk(m, W, L, h, turret=3.4):
    """A Dutch Reformed church, its stepped front on the plaza at -z: a brick hall with tall round-headed windows, a steep
    pantile roof, an eight-sided turret with a leaded cap on the ridge."""
    hw = W / 2
    z0, z1 = -L / 2, L / 2
    walls4(m, -hw, hw, z0, z1, -SKIRT, h, "brick")
    walls4(m, -hw - 0.03, hw + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.5, "stone")
    rise = W * 0.56
    roof_gable(m, -hw + 0.05, hw - 0.05, z0 + 0.25, z1 - 0.25, h, rise, eave=0.3, verge=0.0, reg="tile", ridge_reg="tile_ridge", along="z", gable="brick")
    step_gable(m, -hw, hw, h, rise, z0, "x", "brick", steps=6, t=0.4, side=-1)
    step_gable(m, -hw, hw, h, rise, z1, "x", "brick", steps=6, t=0.4, side=1)
    decal(m, (0.0, 1.6, z0), 1.9, 3.2, FRONT, "arch", 0.03)
    decal(m, (0.0, 1.4, z0), 1.4, 2.7, FRONT, "door", 0.05)
    decal(m, (0.0, h + rise * 0.25, z0), 1.0, 1.9, FRONT, "arch", 0.03)
    for sx in (-1, 1):
        if hw > 3.6:
            decal(m, (sx * hw * 0.58, h * 0.6, z0), 0.9, h * 0.5, FRONT, "arch", 0.03)
    nb = max(2, int(L / 3.6))
    for k in range(nb):
        al = z0 + L * (k + 0.5) / nb
        for face in (LEFT, RIGHT):
            decal(m, _on(face, al, h * 0.56, 0.0, hw), 1.0, h * 0.62, face, "arch", 0.03)
    fz = z0 + L * 0.3
    fy = h + rise - 0.8
    lathe(m, (0.0, fy, fz), [(0.95, 0.0), (0.95, 2.1)], 8, "white", rep=4)
    lathe(m, (0.0, fy + 2.1, fz), [(1.15, 0.0), (1.15, 0.12), (0.95, 0.45), (0.7, 0.75), (0.3, 1.0), (0.26, 1.4), (0.0, turret)], 8, "slate", rep=3)
    for a in range(4):
        n_ = (math.cos(a * math.pi / 2 + math.pi / 8), math.sin(a * math.pi / 2 + math.pi / 8))
        decal(m, (n_[0] * 0.9, fy + 1.2, fz + n_[1] * 0.9), 0.5, 1.2, n_, "dark", 0.02)
    m.bar((0.0, fy + 2.1 + turret - 0.2, fz), (0.0, fy + 2.1 + turret + 0.8, fz), 0.05, "iron", sides=3)
    box(m, -0.3, 0.2, fy + 2.1 + turret + 0.55, fy + 2.1 + turret + 0.8, fz - 0.03, fz + 0.03, "gold")


def b_nl_church(m):
    sub = M()
    kerk(sub, 9.0, 25.0, 5.6)
    put(m, sub, (0, 0, 0), yaw=-math.pi / 2)


NL = {
    "nl_house_hip_s": lambda m: dutch(m, 7.0, 7.4, 1, "gable", seed=503, wall_h=3.6),
    "nl_house_hip_m": lambda m: dutch(m, 8.6, 9.0, 2, "gable", seed=507),
    "nl_house_gable_s": lambda m: dutch(m, 8.0, 6.2, 1, "gable", seed=511, along="x", wall_h=3.5, hoist=False),
    "nl_house_gable_m": lambda m: dutch(m, 10.0, 7.2, 2, "gable", seed=514, along="x", hoist=False),
    "nl_house_gable_l": lambda m: dutch(m, 13.0, 8.0, 2, "gable", seed=531, along="x", hoist=False),
    "nl_house_flat_s": lambda m: dutch(m, 7.6, 6.4, 1, "flat", seed=521, wall_h=3.2),
    "nl_house_flat_m": lambda m: dutch(m, 10.6, 7.8, 1, "flat", seed=525, wall_h=3.5),
    "nl_house_hip_s.b": lambda m: dutch(m, 7.0, 7.4, 1, "gable", seed=603, wall_h=3.6),
    "nl_house_hip_s.c": lambda m: dutch(m, 7.0, 7.4, 1, "gable", seed=604, wall_h=3.6, plaster=True),
    "nl_house_hip_m.b": lambda m: dutch(m, 8.6, 9.0, 2, "gable", seed=607),
    "nl_house_hip_m.c": lambda m: dutch(m, 8.6, 9.0, 2, "gable", seed=608, plaster=True),
    "nl_house_gable_s.b": lambda m: dutch(m, 8.0, 6.2, 1, "gable", seed=611, along="x", wall_h=3.5, hoist=False),
    "nl_house_gable_s.c": lambda m: dutch(m, 8.0, 6.2, 1, "gable", seed=612, along="x", wall_h=3.5, hoist=False, plaster=True),
    "nl_house_gable_m.b": lambda m: dutch(m, 10.0, 7.2, 2, "gable", seed=614, along="x", hoist=False),
    "nl_house_gable_m.c": lambda m: dutch(m, 10.0, 7.2, 2, "gable", seed=615, along="x", hoist=False, plaster=True),
    "nl_house_gable_l.b": lambda m: dutch(m, 13.0, 8.0, 2, "gable", seed=631, along="x", hoist=False),
    "nl_house_flat_s.b": lambda m: dutch(m, 7.6, 6.4, 1, "flat", seed=621, wall_h=3.2),
    "nl_house_flat_m.b": lambda m: dutch(m, 10.6, 7.8, 1, "flat", seed=625, wall_h=3.5),
    "nl_tavern": b_nl_tavern, "nl_shop": b_nl_shop, "nl_store": b_nl_store, "nl_warehouse": b_nl_warehouse, "nl_chandler": b_nl_chandler,
    "nl_governor": b_nl_governor, "nl_church": b_nl_church,
    "nl_cv_chapel": lambda m: kerk(m, 7.0, 11.6, 4.2, turret=2.6),
    "nl_cv_church": lambda m: kerk(m, 8.6, 18.2, 5.2, turret=3.4),
    "nl_cv_cathedral": lambda m: kerk(m, 11.4, 19.0, 6.2, turret=3.8),
    "nl_cv_twin_cathedral": lambda m: kerk(m, 13.4, 23.2, 6.8, turret=4.2),
    "nl_cv_mansion": lambda m: dutch(m, 9.0, 6.6, 2, "gable", seed=551, along="x", plaster=False, hoist=False),
}


# ---------------------------------------------------------------------------------------------------------------------------------
# the Brethren's haven (brethren: Tortuga, the lairs): nothing built to last. Weathered boards on a few stones, palm thatch, sailcloth
# stretched on spars for a porch, casks and plunder at the door; the few stone houses are somebody else's, taken. Keys "pi_" + name.
def sail_porch(m, a0, a1, z, y=2.5, depth=2.0, seed=0):
    """A porch of old sailcloth on two spars before a front wall at z (the street at -z)."""
    rng = np.random.default_rng(seed)
    sag = 0.25
    ya, yb = y + 0.5, y
    pts = [(a0, ya, z), (a1, ya, z), (a1 + rng.uniform(-0.2, 0.2), yb, z - depth), (a0 + rng.uniform(-0.2, 0.2), yb, z - depth)]
    mid0, mid1 = ((a0 + a1) / 2, ya - sag * 0.4, z - depth * 0.33), ((a0 + a1) / 2, yb - sag, z - depth * 0.8)
    C.tiled(m, [pts[0], pts[1], (pts[1][0], (ya + yb) / 2 - sag * 0.5, z - depth / 2), (pts[0][0], (ya + yb) / 2 - sag * 0.5, z - depth / 2)], "canvas", 2, 1, both=True)
    C.tiled(m, [(pts[0][0], (ya + yb) / 2 - sag * 0.5, z - depth / 2), (pts[1][0], (ya + yb) / 2 - sag * 0.5, z - depth / 2), pts[2], pts[3]], "canvas", 2, 1, both=True)
    for q in (pts[2], pts[3]):
        m.bar((q[0], -0.2, q[2]), (q[0], q[1] + 0.3, q[2]), 0.1, "wood_dk", sides=4)


def haven(m, w, d, storeys=1, roof="thatch", seed=0, wall_h=None, porch=None, stone=None):
    """A house of the haven: boards (or a taken stone house gone shabby), plank shutters, palm thatch or a plank deck with a rope
    rail, a sailcloth porch, casks and a hammock post."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    h = wall_h or (2.9 if storeys == 1 else 5.4)
    h1 = h if storeys == 1 else h / 2
    st = (rng.uniform() < 0.25) if stone is None else stone
    low = "plaster_old" if st else "wood_grey"
    if storeys == 1:
        walls4(m, x0, x1, z0, z1, -SKIRT, h, low, None if st else (1.2, 2.4))
    else:
        walls4(m, x0, x1, z0, z1, -SKIRT, h1, "stone_rough" if not st else "plaster_old")
        walls4(m, x0, x1, z0, z1, h1, h, "wood_grey", (1.2, 2.4))
        box(m, x0 - 0.08, x1 + 0.08, h1 - 0.12, h1 + 0.08, z0 - 0.1, z0 + 0.04, "wood_dk")
    for (x, z) in ((x0, z0), (x1, z0), (x1, z1), (x0, z1)):
        m.bar((x, -0.2, z), (x, h + 0.05, z), 0.2, "wood_dk", sides=4)
    hw, hd = w / 2, d / 2
    bays = max(2, int(w / 2.6))
    xs = [x0 + w * (k + 0.5) / bays for k in range(bays)]
    dk = int(rng.integers(0, bays))
    for k, x in enumerate(xs):
        if k == dk:
            decal(m, (x, 1.05, z0), 1.1, 2.1, FRONT, "door", 0.04)
        else:
            decal(m, (x, 1.55, z0), 0.8, 0.8, FRONT, "dark", 0.04)
            box(m, x + 0.42, x + 0.5, 1.1, 2.0, z0 - 0.5, z0 - 0.02, "wood_dk")       # a plank shutter stood open
        if storeys > 1:
            decal(m, (x, h1 + 1.2, z0), 0.8, 0.8, FRONT, "dark", 0.04)
            box(m, x - 0.5, x - 0.42, h1 + 0.75, h1 + 1.65, z0 - 0.45, z0 - 0.02, "wood_dk")
    for face, half, ln in ((LEFT, hw, d), (RIGHT, hw, d)):
        if rng.uniform() < 0.7:
            decal(m, _on(face, rng.uniform(-ln / 4, ln / 4), 1.55, 0.0, half), 0.7, 0.7, face, "dark", 0.04)
    if roof == "flat":
        flat(m, x0 - 0.1, x1 + 0.1, z0 - 0.1, z1 + 0.1, h, "wood_grey", True, size=(2.4, 1.2))
        flat(m, x0 - 0.1, x1 + 0.1, z0 - 0.1, z1 + 0.1, h - 0.12, "wood_dk", False)
        for a, b in [((x0, z0), (x1, z0)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, z0)), ((x1, z0), (x1, z1))]:
            wall(m, (a[0] * 1.012, a[1] * 1.015), (b[0] * 1.012, b[1] * 1.015), h - 0.12, h, "wood_dk", (0, h, 0))
            n = max(2, int(math.hypot(b[0] - a[0], b[1] - a[1]) / 2.4))
            for q in range(n + 1):
                px, pz = lerp(a[0], b[0], q / n), lerp(a[1], b[1], q / n)
                m.bar((px, h, pz), (px, h + 0.85, pz), 0.08, "wood_dk", sides=4)
            m.bar((a[0], h + 0.8, a[1]), (b[0], h + 0.8, b[1]), 0.04, "rope", sides=3)
        for sx in (-0.3, 0.3):                                 # the ladder up the side
            m.bar((x1 + 0.9, -0.2, z1 - 1.0 + sx), (x1 + 0.15, h + 0.5, z1 - 1.0 + sx), 0.08, "wood_dk", sides=4)
        for q in range(6):
            t = (q + 0.5) / 6
            m.bar((lerp(x1 + 0.9, x1 + 0.15, t), lerp(-0.2, h + 0.5, t), z1 - 1.3), (lerp(x1 + 0.9, x1 + 0.15, t), lerp(-0.2, h + 0.5, t), z1 - 0.7), 0.06, "wood", sides=3)
    else:
        thatch_hip(m, x0 - 0.15, x1 + 0.15, z0 - 0.15, z1 + 0.15, h, min(w, d) * (0.42 if storeys == 1 else 0.36), eave=0.7)
    if porch if porch is not None else rng.uniform() < 0.6:
        a0 = max(x0 + 0.2, xs[dk] - 2.0)
        sail_porch(m, a0, min(x1 - 0.2, a0 + 4.0), z0, y=min(2.5, h - 0.5), depth=1.9, seed=seed + 3)
    cx = xs[dk] + (1.5 if dk < bays - 1 else -1.5)
    C.cask(m, (cx, 0.0, z0 - 0.8), 0.4, 0.95)
    if rng.uniform() < 0.6:
        C.cask(m, (cx + 0.7, 0.0, z0 - 1.3), 0.35, 0.85, lying=True, yaw=rng.uniform(0, 3))
    if rng.uniform() < 0.5:                                    # a hammock between the corner post and a stake
        m.bar((x1 + 1.9, -0.2, z0 + 0.6), (x1 + 1.9, 1.6, z0 + 0.6), 0.1, "wood_dk", sides=4)
        C.tiled(m, [(x1, 1.4, z0 + 0.3), (x1 + 1.9, 1.5, z0 + 0.3), (x1 + 1.9, 1.5, z0 + 0.9), (x1, 1.4, z0 + 0.9)], "sack", 2, 1, both=True)


def b_pi_shop(m):               # the haven's market: a boarded booth under a plank deck (the shop's deck), plunder on a board under sailcloth
    w, d, h = 7.4, 7.0, 3.8
    haven(m, w, d, 1, "flat", seed=742, wall_h=h, porch=False, stone=False)
    z0 = -d / 2
    box(m, -3.0, 0.8, 0.85, 0.95, z0 - 0.8, z0 - 0.05, "wood")
    goods(m, (-1.1, 0.95, z0 - 0.4), seed=25, n=6, spread=1.6)
    sail_porch(m, -3.3, 1.1, z0, y=2.7, depth=1.9, seed=744)
    goods(m, (2.6, 0.0, z0 - 0.7), seed=27, n=3, spread=0.5)


def pi_shed(m, w, d, h, doors, seed=0):
    """A boarded store of the haven: gaping cart doors, a patched thatch roof, spars and a boat's ribs against the wall."""
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "wood_grey", (1.2, 2.4))
    for (x, z) in ((x0, z0), (x1, z0), (x1, z1), (x0, z1), (0.0, z0), (0.0, z1)):
        m.bar((x, -0.2, z), (x, h + 0.05, z), 0.22, "wood_dk", sides=4)
    for x in doors:
        decal(m, (x, 1.4, z0), 2.4, 2.8, FRONT, "dark", 0.04)
        box(m, x + 1.2, x + 1.3, 0.0, 2.8, z0 - 1.1, z0 - 0.02, "wood")           # a leaf stood open
        box_on(m, FRONT, d / 2, x, 2.82, 3.04, 1.4, 0.12, "wood_dk")
    thatch_hip(m, x0 - 0.2, x1 + 0.2, z0 - 0.2, z1 + 0.2, h, d * 0.36, eave=0.8)
    C.tiled(m, [(x0 + w * 0.2, h + d * 0.1, z0 + d * 0.14 - 0.75), (x0 + w * 0.45, h + d * 0.1, z0 + d * 0.14 - 0.75), (x0 + w * 0.45, h + d * 0.22, z0 + d * 0.30 - 0.75),
                (x0 + w * 0.2, h + d * 0.22, z0 + d * 0.30 - 0.75)], "canvas", 2, 1, both=True)   # a sail lashed over a hole
    for k in range(3):
        m.bar((x1 + 0.3 + 0.15 * k, 0.1, z0 + 0.4), (x1 + 0.2, h - 0.3, z1 - 0.6 - 0.5 * k), 0.14, "wood", sides=5)
    C.cask(m, (x0 + 0.8, 0.0, z0 - 0.8), 0.42, 1.0)
    C.cask(m, (x0 + 1.7, 0.0, z0 - 0.7), 0.4, 0.95)


def b_pi_governor(m):           # the admiral of the coast's house: a planter's stone house taken and gone shabby, its terrace the
    # governor's deck with a broken parapet, a gallery of spars and sailcloth, a gun at the door, the black flag
    w, d, h = 18.6, 12.6, 7.0
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    walls4(m, x0, x1, z0, z1, -SKIRT, h, "plaster_old")
    walls4(m, x0 - 0.03, x1 + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.8, "stone_rough")
    flat(m, x0, x1, z0, z1, h, "azotea")
    ctr = (0, h, 0)
    for a, b, hh in [((x0, z0), (-2.0, z0), 0.8), ((3.5, z0), (x1, z0), 0.5), ((x1, z1), (x0, z1), 0.8), ((x0, z1), (x0, z0), 0.8), ((x1, z0), (x1, z1), 0.6)]:
        parapet_run(m, (a[0] * 0.985, a[1] * 0.975), (b[0] * 0.985, b[1] * 0.975), h, hgt=hh, thick=0.32, gaps=0, reg="plaster_old", cap="white")
    xs = [x0 + w * (k + 0.5) / 7 for k in range(7)]
    for k, x in enumerate(xs):
        if k == 3:
            decal(m, (x, 1.5, z0), 1.8, 3.0, FRONT, "arch", 0.03)
            decal(m, (x, 1.3, z0), 1.3, 2.5, FRONT, "door", 0.05)
        else:
            decal(m, (x, 1.9, z0), 0.9, 1.4, FRONT, "dark", 0.04)
            if k % 2:
                box(m, x + 0.47, x + 0.55, 1.2, 2.6, z0 - 0.5, z0 - 0.02, "wood_dk")
        decal(m, (x, 5.0, z0), 0.9, 1.5, FRONT, "dark" if k % 3 else "shutter", 0.04)
    for face, half, ln in ((LEFT, w / 2, d), (RIGHT, w / 2, d), (BACK, d / 2, w)):
        n = max(2, int(ln / 3.4))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            decal(m, _on(face, al, 1.9, 0.0, half), 0.8, 1.3, face, "dark", 0.04)
            decal(m, _on(face, al, 5.0, 0.0, half), 0.8, 1.3, face, "dark", 0.04)
    # the gallery: spars for posts, a plank floor at the upper windows, sailcloth over it
    P = lambda x, y, off: Vector((x, y, z0 - off))
    for k in range(6):
        x = x0 + 0.6 + (w - 1.2) * k / 5
        m.bar(P(x, -0.2, 1.9), P(x, 6.3, 1.9), 0.16, "wood", sides=5)
    C.deck(m, x0 + 0.4, x1 - 0.4, z0 - 2.0, z0, 3.5, "wood", rep=4)
    m.bar(P(x0 + 0.6, 4.4, 1.9), P(x1 - 0.6, 4.4, 1.9), 0.05, "rope", sides=3)
    C.tiled(m, [P(x0 + 0.3, 6.6, 0.0), P(x1 - 0.3, 6.6, 0.0), P(x1 - 0.3, 6.2, 2.1), P(x0 + 0.3, 6.2, 2.1)], "canvas", 5, 1, both=True)
    gun(m, (-3.4, 0.0, z0 - 3.4), yaw=0.25, reg="bronze")
    C.cask(m, (4.6, 0.0, z0 - 2.9), 0.42, 1.0)
    C.cask(m, (5.5, 0.0, z0 - 2.8), 0.4, 0.95)
    C.banner(m, (x1 - 1.4, h + 0.2, z1 - 1.4), 6.4, 3.0, 1.9, reg="dark", mask=NONE, pole="wood_dk", fin="iron", tails=0)
    m.bar((x1 - 1.4, h, z1 - 1.4), (x1 - 1.4, h + 6.6, z1 - 1.4), 0.12, "wood_dk", sides=4)


def pi_hall(m, W, L, h):
    """What stands where a town would have its church: a mission chapel taken for the Brethren's council hall and store: bare stone
    under new thatch, the door boarded wide, the bell on a frame for the alarm, a mast for the black flag."""
    hw = W / 2
    z0, z1 = -L / 2, L / 2
    walls4(m, -hw, hw, z0, z1, -SKIRT, h, "plaster_old")
    walls4(m, -hw - 0.03, hw + 0.03, z0 - 0.03, z1 + 0.03, -SKIRT, 0.9, "stone_rough")
    rise = W * 0.5
    roof_gable(m, -hw, hw, z0, z1, h, rise, eave=0.6, verge=0.3, reg="thatch", ridge_reg="thatch", along="z", gable="plaster_old", fascia="thatch")
    decal(m, (0.0, 1.6, z0), 2.4, 3.2, FRONT, "arch", 0.03)
    decal(m, (0.0, 1.4, z0), 1.9, 2.7, FRONT, "dark", 0.05)
    box(m, 1.0, 1.1, 0.0, 2.7, z0 - 1.0, z0 - 0.02, "wood")
    decal(m, (0.0, h + rise * 0.3, z0), 0.9, 0.9, FRONT, "dark", 0.03)
    nb = max(2, int(L / 4.0))
    for k in range(nb):
        al = z0 + L * (k + 0.5) / nb
        for face in (LEFT, RIGHT):
            decal(m, _on(face, al, h * 0.6, 0.0, hw), 0.7, h * 0.36, face, "arch", 0.03)
    # the alarm bell on its frame, casks, the mast
    bx = -hw - 1.6
    for sz in (-0.6, 0.6):
        m.bar((bx, -0.2, z0 - 1.0 + sz), (bx, 2.6, z0 - 1.0 + sz), 0.14, "wood_dk", sides=4)
    m.bar((bx, 2.6, z0 - 1.7), (bx, 2.6, z0 - 0.3), 0.14, "wood_dk", sides=4)
    lathe(m, (bx, 1.8, z0 - 1.0), [(0.34, 0.0), (0.3, 0.15), (0.2, 0.5), (0.1, 0.62), (0.0, 0.66)], 7, "bronze")
    C.cask(m, (hw + 0.8, 0.0, z0 + 0.6), 0.42, 1.0)
    C.cask(m, (hw + 0.9, 0.0, z0 + 1.6), 0.4, 0.95)
    mx, mz = hw - 0.6, z0 - 1.4
    m.bar((mx, -0.3, mz), (mx, h + rise + 3.2, mz), 0.22, "wood", sides=5, w1=0.12)
    C.banner(m, (mx, h + rise - 0.2, mz), 3.4, 2.6, 1.6, reg="dark", mask=NONE, pole="wood", fin="iron", tails=0)


def b_pi_church(m):
    sub = M()
    pi_hall(sub, 9.0, 24.0, 4.8)
    put(m, sub, (0, 0, 0), yaw=-math.pi / 2)


PI = {
    "pi_house_hip_s": lambda m: haven(m, 7.0, 7.0, 1, "thatch", seed=703),
    "pi_house_hip_m": lambda m: haven(m, 9.0, 9.0, 2, "thatch", seed=707),
    "pi_house_gable_s": lambda m: haven(m, 8.0, 6.2, 1, "thatch", seed=711),
    "pi_house_gable_m": lambda m: haven(m, 10.0, 7.2, 2, "thatch", seed=714),
    "pi_house_gable_l": lambda m: haven(m, 13.0, 8.0, 2, "thatch", seed=731),
    "pi_house_flat_s": lambda m: haven(m, 7.6, 6.4, 1, "flat", seed=721, wall_h=3.2),
    "pi_house_flat_m": lambda m: haven(m, 10.6, 7.8, 1, "flat", seed=725, wall_h=3.5),
    "pi_house_hip_s.b": lambda m: haven(m, 7.0, 7.0, 1, "thatch", seed=803),
    "pi_house_hip_s.c": lambda m: haven(m, 7.0, 7.0, 1, "thatch", seed=804, stone=True),
    "pi_house_hip_m.b": lambda m: haven(m, 9.0, 9.0, 2, "thatch", seed=807),
    "pi_house_hip_m.c": lambda m: haven(m, 9.0, 9.0, 1, "thatch", seed=808, wall_h=3.4),
    "pi_house_gable_s.b": lambda m: haven(m, 8.0, 6.2, 1, "thatch", seed=811),
    "pi_house_gable_s.c": lambda m: haven(m, 8.0, 6.2, 1, "thatch", seed=812, stone=True),
    "pi_house_gable_m.b": lambda m: haven(m, 10.0, 7.2, 2, "thatch", seed=814),
    "pi_house_gable_m.c": lambda m: haven(m, 10.0, 7.2, 1, "thatch", seed=815, wall_h=3.3),
    "pi_house_gable_l.b": lambda m: haven(m, 13.0, 8.0, 1, "thatch", seed=831, wall_h=3.4),
    "pi_house_flat_s.b": lambda m: haven(m, 7.6, 6.4, 1, "flat", seed=821, wall_h=3.2, stone=True),
    "pi_house_flat_m.b": lambda m: haven(m, 10.6, 7.8, 1, "flat", seed=825, wall_h=3.5),
    "pi_tavern": b_lm_tavern, "pi_shop": b_pi_shop,
    "pi_store": lambda m: pi_shed(m, 10.4, 8.6, 3.6, [0.0], seed=1),
    "pi_warehouse": lambda m: pi_shed(m, 17.6, 12.2, 4.2, [-4.6, 4.6], seed=2),
    "pi_chandler": lambda m: pi_shed(m, 8.4, 8.0, 3.4, [-0.8], seed=3),
    "pi_governor": b_pi_governor, "pi_church": b_pi_church,
    "pi_cv_chapel": lambda m: pi_hall(m, 7.0, 11.6, 3.8),
    "pi_cv_church": lambda m: pi_hall(m, 8.6, 18.0, 4.6),
    "pi_cv_cathedral": lambda m: pi_hall(m, 11.0, 19.0, 5.2),
    "pi_cv_twin_cathedral": lambda m: pi_hall(m, 13.0, 23.0, 5.6),
    "pi_cv_mansion": lambda m: haven(m, 9.0, 6.6, 2, "thatch", seed=751, stone=True),
}


# ---------------------------------------------------------------------------------------------------------------------------------
# the native towns of the West: the Itza of Tayasal ("it_": pole-and-thatch houses with rounded ends on low stone platforms, the
# walls limewashed, as the Maya build still) and the Miskito of the coast ("mi_": houses on posts over the wet ground, palm thatch
# to the floor's edge, a dugout drawn up beside). On the oppidum kit's pieces: hut_round, hut_thatch, longhouse.
def oval(lx, lz, r=1.0, n=14):
    return [(lx * r * math.cos(2 * math.pi * k / n), lz * r * math.sin(2 * math.pi * k / n)) for k in range(n)]


def maya_house(m, lx, lz, h=2.1, plat=0.45, doors=1, dado=False, rise=None, n=14):
    """A Maya house, lx by lz half-lengths: an oval stone platform, a limewashed wattle wall, a steep thatch roof to a short ridge."""
    lathe(m, (0, 0, 0), [(1.14, -SKIRT), (1.1, plat)], n, "stone_rough", rep=4, sx=lx, sz=lz)
    pave(m, [oval(lx, lz, 1.1, n)], plat, reg="stone")
    lathe(m, (0, 0, 0), [(0.92, plat), (0.92, plat + h)], n, "plaster", rep=4, sx=lx, sz=lz)
    if dado:
        lathe(m, (0, 0, 0), [(0.93, plat), (0.93, plat + 0.6)], n, "trim", rep=4, sx=lx, sz=lz)
    rise = rise or min(lx, lz) * 1.25
    y0 = plat + h - 0.35
    lathe(m, (0, 0, 0), [(1.16, y0), (0.72, y0 + rise * 0.55), (0.3, y0 + rise * 0.95), (0.0, y0 + rise)], n, "thatch", rep=4, sx=lx, sz=lz)
    lathe(m, (0, 0, 0), [(1.16, y0), (1.12, y0 - 0.12), (0.9, y0 - 0.05)], n, "thatch", rep=4, sx=lx, sz=lz)
    m.bar((-lx * 0.34, y0 + rise * 0.97, 0.0), (lx * 0.34, y0 + rise * 0.97, 0.0), 0.3, "thatch", sides=5)
    for k in range(doors):
        x = 0.0 if doors == 1 else (-lx * 0.5 + lx * k / (doors - 1))
        zz = -lz * 0.92 * math.sqrt(max(0.05, 1 - (x / (lx * 0.92)) ** 2))
        decal(m, (x, plat + 0.9, zz), 0.95, 1.8, FRONT, "dark", 0.05)
        box(m, x - 0.6, x + 0.6, plat + 1.8, plat + 1.95, zz - 0.12, zz + 0.05, "wood_dk")
    for q in range(2):                                        # the step up
        box(m, -0.9 - 0.2 * q, 0.9 + 0.2 * q, -0.3, plat - 0.15 - 0.15 * q, -lz * 1.1 - 0.35 - 0.3 * q, -lz * 1.1 - 0.05 - 0.3 * q, "stone")


def b_it_hut_round(m):
    maya_house(m, 3.1, 2.6)
    pot(m, (2.2, 0.0, -3.2), 0.3, 0.6, plant=False)
    lathe(m, (-2.3, 0.0, -3.3), [(0.42, 0.0), (0.5, 0.12), (0.5, 0.2), (0.3, 0.2)], 8, "stone", rep=2)     # a metate's stone


def b_it_hut_thatch(m):
    maya_house(m, 3.9, 2.7, h=2.2)
    # the cook house: an open lean-to at the end
    for z in (-1.6, 1.6):
        m.bar((5.4, -0.2, z), (5.4, 1.9, z), 0.12, "wood_dk", sides=4)
    fill(m, [(3.3, 2.7, -2.0), (5.7, 1.9, -2.0), (5.7, 1.9, 2.0), (3.3, 2.7, 2.0)], "thatch", out=(4.5, 0, 0), udir=(0, 0, 1))
    lathe(m, (4.7, 0.0, 0.0), [(0.4, 0.0), (0.4, 0.15), (0.2, 0.15)], 6, "stone_dk", rep=2)
    pot(m, (4.7, 0.15, 0.0), 0.26, 0.4, plant=False)
    pot(m, (-2.6, 0.0, -3.4), 0.3, 0.6, plant=False)


def b_it_longhouse(m):          # the council house (popol nah): a long hall on a higher platform with a broad stair, the wall painted
    # in the accent colour below, three doorways, a stela before it
    lx, lz, plat = 7.9, 3.1, 1.0
    maya_house(m, lx, lz, h=2.5, plat=plat, doors=3, dado=True, rise=4.2, n=18)
    stair_z(m, 2.4, -lz * 1.1 - 2.2, -lz * 1.1 + 0.1, plat, cheek="stone_rough", rail=0.45)
    block(m, -6.0, -5.2, -SKIRT, 2.3, -5.6, -5.3, "stone")
    lathe(m, (5.6, -0.3, -5.4), [(0.7, 0.0), (0.7, 0.8), (0.55, 0.8)], 8, "stone", rep=2)


def stilt_house(m, w, d, floor=1.3, wall=1.5, veranda=0.0, seed=0, canoe=True):
    """A Miskito house: a floor of split palm on posts, low walls of cane under a steep palm thatch that comes down past them, a
    notched log for a stair."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    nx, nz = max(2, int(w / 2.6)) + 1, max(2, int(d / 2.6)) + 1
    for i in range(nx):
        for j in range(nz):
            x, z = lerp(x0 + 0.2, x1 - 0.2, i / (nx - 1)), lerp(z0 + 0.2, z1 - 0.2, j / (nz - 1))
            edge = i in (0, nx - 1) or j in (0, nz - 1)
            m.bar((x, -0.3, z), (x, floor + (wall + 0.2 if edge else 0.0), z), 0.2, "wood_dk", sides=5)
    C.deck(m, x0, x1, z0 - veranda, z1, floor, "wood_grey", rep=max(2, int(w / 2.4)))
    zb = z0
    for a, b in [((x0, zb), (x1, zb)), ((x1, z1), (x0, z1)), ((x0, z1), (x0, zb)), ((x1, zb), (x1, z1))]:
        fill(m, [(a[0], floor, a[1]), (b[0], floor, b[1]), (b[0], floor + wall, b[1]), (a[0], floor + wall, a[1])], "thatch", out=(0, floor + 1, (zb + z1) / 2),
             size=(1.6, 1.6))
        fill(m, [(a[0], floor, a[1]), (b[0], floor, b[1]), (b[0], floor + wall, b[1]), (a[0], floor + wall, a[1])], "wood_grey",
             out=(a[0] * 3 + b[0] * 3, floor + 1, a[1] * 3 + b[1] * 3), size=(1.2, 2.4))
    decal(m, (0.0, floor + 0.85, zb), 0.9, 1.6, FRONT, "dark", 0.05)
    thatch_hip(m, x0 - 0.3, x1 + 0.3, z0 - veranda - 0.3, z1 + 0.3, floor + wall + 0.15, min(w, d + veranda) * 0.52, eave=0.75)
    if veranda:
        for x in (x0 + 0.2, x1 - 0.2):
            m.bar((x, -0.3, z0 - veranda + 0.15), (x, floor + wall + 0.1, z0 - veranda + 0.15), 0.16, "wood_dk", sides=5)
    zs = z0 - veranda
    m.bar((0.6, -0.2, zs - 1.5), (0.6, floor + 0.05, zs + 0.1), 0.3, "wood", sides=5)                 # the notched log
    if canoe:
        sub = M()
        hull(sub, 5.2, 0.85, 0.42, ns=6, na=4, low="wood_dk", up="wood_dk", deck_reg="dark")
        put(m, sub, (x1 + 1.3, 0.38, 0.4), yaw=math.pi / 2 + rng.uniform(-0.3, 0.3), roll=0.12)
    m.bar((x0 - 0.9, -0.2, z0 + 0.5), (x0 - 0.9, 2.0, z0 + 0.5), 0.1, "wood_dk", sides=4)             # a rack of drying fish
    m.bar((x0 - 0.9, -0.2, z0 + 2.3), (x0 - 0.9, 2.0, z0 + 2.3), 0.1, "wood_dk", sides=4)
    m.bar((x0 - 0.9, 1.9, z0 + 0.4), (x0 - 0.9, 1.9, z0 + 2.4), 0.06, "wood", sides=3)
    for k in range(5):
        tri(m, [(x0 - 0.9, 1.87, z0 + 0.6 + 0.36 * k), (x0 - 0.9, 1.87, z0 + 0.78 + 0.36 * k), (x0 - 0.9, 1.4, z0 + 0.69 + 0.36 * k)], "sack", both=True)


NATIVE = {
    "it_hut_round": b_it_hut_round, "it_hut_thatch": b_it_hut_thatch, "it_longhouse": b_it_longhouse,
    "it_hut_round.b": lambda m: maya_house(m, 2.9, 2.9, h=2.0, rise=3.9),
    "it_hut_thatch.b": lambda m: maya_house(m, 3.9, 2.8, h=2.2, dado=True),
    "mi_hut_round": lambda m: stilt_house(m, 5.4, 5.0, seed=901),
    "mi_hut_thatch": lambda m: stilt_house(m, 6.4, 4.6, veranda=1.4, seed=903),
    "mi_longhouse": lambda m: stilt_house(m, 14.6, 5.6, floor=1.5, wall=1.7, veranda=1.4, seed=905),
    "mi_hut_round.b": lambda m: stilt_house(m, 5.4, 5.0, floor=1.0, seed=907, canoe=False),
    "mi_hut_thatch.b": lambda m: stilt_house(m, 6.4, 4.6, veranda=1.4, floor=1.6, seed=909, canoe=False),
}


# ---------------------------------------------------------------------------------------------------------------------------------
# dressing (2026-11-16): what stands on a Spanish plaza, in a back yard and on a fort's parade. Origin at the foot, the street at -z.
def b_pz_cross(m):              # the plaza's cross (cruz atrial): three eight-sided steps, a shaft, the arms with their balls
    for k, (r, hh) in enumerate(((1.7, 0.3), (1.25, 0.3), (0.8, 0.35))):
        lathe(m, (0, 0.3 * k - (0.3 if k == 0 else 0.0), 0), [(r, 0.0), (r, hh + (0.3 if k == 0 else 0.0))], 8, "stone", rep=4)
        pave(m, [[(r * math.cos(2 * math.pi * q / 8), r * math.sin(2 * math.pi * q / 8)) for q in range(8)]], 0.3 * k + hh)
    block(m, -0.32, 0.32, 0.9, 1.5, -0.32, 0.32, "stone")
    box(m, -0.4, 0.4, 1.5, 1.62, -0.4, 0.4, "white")
    block(m, -0.16, 0.16, 1.62, 4.3, -0.16, 0.16, "stone", size=(2.0, 2.0))
    block(m, -0.85, 0.85, 3.3, 3.62, -0.16, 0.16, "stone", size=(2.0, 2.0))
    for c in ((-0.85, 3.46, 0.0), (0.85, 3.46, 0.0), (0.0, 4.3, 0.0)):
        lathe(m, (c[0], c[1] - 0.14, c[2]), [(0.0, 0.0), (0.16, 0.08), (0.16, 0.2), (0.0, 0.3)], 6, "white")


def b_pz_fountain(m):           # the plaza's fountain (pila): an eight-sided basin on a step, a baluster and a bowl, water
    lathe(m, (0, -0.3, 0), [(2.5, 0.0), (2.5, 0.5)], 8, "stone", rep=4)
    pave(m, [[(2.5 * math.cos(2 * math.pi * q / 8), 2.5 * math.sin(2 * math.pi * q / 8)) for q in range(8)]], 0.2)
    lathe(m, (0, 0.2, 0), [(1.9, 0.0), (1.95, 0.7), (1.75, 0.7), (1.7, 0.25)], 8, "stone", rep=4)
    lathe(m, (0, 0.2, 0), [(1.95, 0.7), (2.02, 0.7), (2.02, 0.82), (1.72, 0.82), (1.72, 0.7)], 8, "white", rep=4)
    pave(m, [[(1.72 * math.cos(2 * math.pi * q / 8), 1.72 * math.sin(2 * math.pi * q / 8)) for q in range(8)]], 0.78, reg="water")
    lathe(m, (0, 0.6, 0), [(0.32, 0.0), (0.22, 0.4), (0.3, 0.8), (0.16, 1.2), (0.22, 1.5)], 8, "stone", rep=2)
    lathe(m, (0, 2.1, 0), [(0.22, 0.0), (0.8, 0.22), (0.86, 0.3), (0.7, 0.3), (0.0, 0.1)], 8, "white", rep=2)
    lathe(m, (0, 2.3, 0), [(0.12, 0.0), (0.1, 0.4), (0.0, 0.55)], 6, "stone")


def b_pz_rollo(m):              # the rollo (the column of the king's justice): steps, a shaft, a capital with four iron hooks, a ball
    for k, r in enumerate((1.3, 0.9)):
        lathe(m, (0, 0.3 * k - (0.3 if k == 0 else 0.0), 0), [(r, 0.0), (r, 0.3 + (0.3 if k == 0 else 0.0))], 8, "stone", rep=4)
        pave(m, [[(r * math.cos(2 * math.pi * q / 8), r * math.sin(2 * math.pi * q / 8)) for q in range(8)]], 0.3 * (k + 1))
    lathe(m, (0, 0.6, 0), [(0.42, 0.0), (0.42, 0.35), (0.3, 0.45), (0.27, 3.6), (0.4, 3.75), (0.45, 3.95), (0.3, 4.0)], 8, "stone", rep=2)
    for a in range(4):
        d = (math.cos(a * math.pi / 2), math.sin(a * math.pi / 2))
        m.bar((d[0] * 0.3, 4.4, d[1] * 0.3), (d[0] * 0.8, 4.5, d[1] * 0.8), 0.06, "iron", sides=3)
        m.bar((d[0] * 0.8, 4.5, d[1] * 0.8), (d[0] * 0.8, 4.3, d[1] * 0.8), 0.05, "iron", sides=3)
    lathe(m, (0, 4.6, 0), [(0.2, 0.0), (0.32, 0.25), (0.2, 0.5), (0.0, 0.6)], 6, "white")


def b_pz_bench(m):              # a stone bench
    box(m, -1.1, 1.1, 0.42, 0.56, -0.28, 0.28, "white")
    for x in (-0.85, 0.85):
        box(m, x - 0.12, x + 0.12, -0.2, 0.42, -0.24, 0.24, "stone")


def b_yd_oven(m):               # a bread oven: a limewashed dome on a rubble plinth, its mouth, the peel, a stack of firewood
    block(m, -0.95, 0.95, -0.3, 0.75, -0.95, 0.95, "stone_rough")
    lathe(m, (0, 0.75, 0), [(0.9, 0.0), (0.84, 0.35), (0.6, 0.72), (0.25, 0.92), (0.0, 0.96)], 9, "plaster_old", rep=3)
    decal(m, (0.0, 1.05, -0.86), 0.5, 0.5, FRONT, "dark", 0.04)
    m.bar((0.9, 0.05, -1.3), (0.5, 1.4, -0.95), 0.05, "wood", sides=3)
    for k in range(4):
        for j in range(3 - k // 2):
            m.bar((-2.0, 0.1 + 0.2 * k, -0.5 + 0.22 * j + 0.1 * (k % 2)), (-1.2, 0.1 + 0.2 * k, -0.5 + 0.22 * j + 0.1 * (k % 2)), 0.2, "wood_dk", sides=5)


def b_yd_beds(m):               # a kitchen garden: three raised beds of greens between paths, a cane fence on two sides, a hoe
    for k in range(3):
        z = -1.5 + 1.5 * k
        box(m, -2.0, 2.0, -0.1, 0.16, z - 0.5, z + 0.5, "earth")
        for q in range(7):
            x = -1.7 + 0.57 * q
            lump(m, (x, 0.3, z + (0.12 if q % 2 else -0.12)), 0.26, 0.22, 0.26, "canopy" if (q + k) % 3 else "canopy_dk", seed=950 + k * 9 + q, lat=2, lon=5,
                 under=1.0)
    for k in range(9):
        x = -2.3 + 0.575 * k
        m.bar((x, -0.2, 2.5), (x, 1.0, 2.5), 0.06, "wood", sides=3)
        m.bar((2.4, -0.2, -2.1 + 0.575 * k), (2.4, 1.0, -2.1 + 0.575 * k), 0.06, "wood", sides=3)
    for yy in (0.35, 0.8):
        m.bar((-2.3, yy, 2.5), (2.4, yy, 2.5), 0.045, "wood_dk", sides=3)
        m.bar((2.4, yy, -2.1), (2.4, yy, 2.5), 0.045, "wood_dk", sides=3)
    m.bar((-2.4, 0.0, -1.8), (-2.2, 1.5, -2.3), 0.05, "wood", sides=3)


def b_yd_coop(m):               # a hen house and a sty: a little boarded shed under thatch, a run fenced with stakes, a trough
    walls4(m, -1.0, 1.0, 0.2, 1.8, -0.3, 1.2, "wood_grey", (1.2, 1.2))
    fill(m, [(-1.2, 1.15, -0.05), (1.2, 1.15, -0.05), (1.2, 1.7, 2.0), (-1.2, 1.7, 2.0)], "thatch", out=(0, 0, 1), udir=(1, 0, 0))
    decal(m, (0.0, 0.45, 0.2), 0.5, 0.7, FRONT, "dark", 0.03)
    for k in range(8):
        x = -1.6 + 0.46 * k
        m.bar((x, -0.2, -1.9), (x, 0.8, -1.9), 0.07, "wood_dk", sides=3)
    for k in range(5):
        z = -1.9 + 0.5 * k
        for x in (-1.6, 1.62):
            m.bar((x, -0.2, z), (x, 0.8, z), 0.07, "wood_dk", sides=3)
    for a, b in (((-1.6, -1.9), (1.62, -1.9)), ((-1.6, -1.9), (-1.6, 0.2)), ((1.62, -1.9), (1.62, 0.2))):
        m.bar((a[0], 0.55, a[1]), (b[0], 0.55, b[1]), 0.045, "wood", sides=3)
    box(m, -0.5, 0.5, 0.0, 0.2, -1.3, -1.0, "wood_dk")


def b_yd_line(m):               # a washing line: two forked posts, the line, the linen
    for x in (-2.2, 2.2):
        m.bar((x, -0.2, 0.0), (x, 1.9, 0.0), 0.1, "wood_dk", sides=4)
    m.bar((-2.2, 1.85, 0.0), (2.2, 1.85, 0.0), 0.025, "rope", sides=3)
    for k, (x, wd, hh, rg) in enumerate(((-1.5, 0.8, 1.0, "white"), (-0.4, 0.6, 0.7, "canvas"), (0.5, 0.9, 1.1, "white"), (1.5, 0.5, 0.6, "trim"))):
        quad(m, [(x - wd / 2, 1.85 - hh, 0.02 * (k % 2)), (x + wd / 2, 1.85 - hh, -0.02), (x + wd / 2, 1.85, 0.0), (x - wd / 2, 1.85, 0.0)], rg, CLASS[rg], both=True)
    lathe(m, (0.3, 0.0, -0.9), [(0.34, 0.0), (0.42, 0.3), (0.38, 0.32), (0.3, 0.05)], 7, "wood")


def b_yd_trough(m):             # a watering trough of stone and a hitching rail
    box(m, -1.2, 1.2, -0.2, 0.55, -0.4, 0.4, "stone")
    fill(m, [(-1.05, 0.5, -0.28), (1.05, 0.5, -0.28), (1.05, 0.5, 0.28), (-1.05, 0.5, 0.28)], "water", out=(0, -1, 0), udir=(1, 0, 0), size=(2.0, 2.0))
    box(m, -1.05, 1.05, 0.5, 0.56, -0.4, -0.28, "stone")
    box(m, -1.05, 1.05, 0.5, 0.56, 0.28, 0.4, "stone")
    for x in (-1.4, 1.4):
        m.bar((x, -0.2, -1.4), (x, 1.1, -1.4), 0.12, "wood_dk", sides=4)
    m.bar((-1.6, 1.0, -1.4), (1.6, 1.0, -1.4), 0.1, "wood", sides=4)


def b_yd_fence(m):              # a cane fence, 4.2 m: split canes close set on two rails, a stake at each end
    for k in range(15):
        x = -2.0 + 4.0 * k / 14
        m.bar((x, -0.15, 0.0), (x, 1.15 + 0.08 * ((k * 7) % 3), 0.0), 0.07, "wood", sides=3)
    for yy in (0.35, 0.9):
        m.bar((-2.1, yy, 0.03), (2.1, yy, 0.03), 0.05, "wood_dk", sides=3)
    for x in (-2.1, 2.1):
        m.bar((x, -0.3, 0.0), (x, 1.3, 0.0), 0.11, "wood_dk", sides=4)


def b_ft_gun(m):                # a gun on its carriage for a rampart or a parade (the muzzle to -z), the rammer and a bucket by it
    gun(m, (0, 0, 0), 0.0)
    m.bar((0.75, 0.05, -0.9), (0.75, 0.12, 1.1), 0.05, "wood", sides=3)
    lathe(m, (0.75, 0.08, -1.0), [(0.07, 0.0), (0.07, 0.2)], 5, "sack")
    lathe(m, (-0.75, 0.0, 0.5), [(0.16, 0.0), (0.2, 0.3)], 6, "wood_dk")


def b_ft_shot(m):               # the ready shot and powder: a pyramid of balls in its frame, two powder casks under a tarred cloth
    box(m, -0.5, 0.5, 0.0, 0.08, -0.5, 0.5, "wood_dk")
    for lvl in range(3):
        n = 3 - lvl
        for i in range(n):
            for j in range(n):
                cx, cz = (i - (n - 1) / 2) * 0.3, (j - (n - 1) / 2) * 0.3
                lathe(m, (cx, 0.08 + 0.24 * lvl, cz), [(0.0, 0.0), (0.13, 0.07), (0.15, 0.15), (0.13, 0.23), (0.0, 0.3)], 5, "iron")
    C.cask(m, (1.2, 0.0, 0.1), 0.34, 0.8)
    C.cask(m, (1.2, 0.0, -0.7), 0.34, 0.8)
    C.tiled(m, [(0.8, 0.86, -1.1), (1.6, 0.86, -1.1), (1.6, 0.86, 0.5), (0.8, 0.86, 0.5)], "dark", 1, 1, both=True)
    C.tiled(m, [(0.8, 0.86, -1.1), (1.6, 0.86, -1.1), (1.7, 0.4, -1.2), (0.7, 0.4, -1.2)], "dark", 1, 1, both=True)


DRESS = {"pz_cross": b_pz_cross, "pz_fountain": b_pz_fountain, "pz_rollo": b_pz_rollo, "pz_bench": b_pz_bench, "yd_oven": b_yd_oven,
         "yd_beds": b_yd_beds, "yd_coop": b_yd_coop, "yd_line": b_yd_line, "yd_trough": b_yd_trough, "yd_fence": b_yd_fence,
         "ft_gun": b_ft_gun, "ft_shot": b_ft_shot}


# ---------------------------------------------------------------------------------------------------------------------------------
# the Rome pack's cities (2026-11-16): the same kit pieces by culture. "ro_" Roman and Latin (stuccoed houses with a painted dado
# round an atrium, shop fronts on the street, low tiled roofs), "gr_" Greek (limewashed, a porch of posts on the yard, pale tile),
# "pu_" Punic (tall whitewashed cubes with roof terraces), "ce_" Gallic and Iberian (thatch on wattle and dry stone).
def column(m, x, z, y0, h, r=0.32, reg="white", n=8, base=True):
    """A column: a base, a tapering shaft, an echinus and a square abacus."""
    b = 0.2 if base else 0.0
    if base:
        lathe(m, (x, y0, z), [(r * 1.4, 0.0), (r * 1.4, 0.1), (r * 1.08, 0.2)], n, reg)
    lathe(m, (x, y0 + b, z), [(r, 0.0), (r * 0.85, h - b - 0.3)], n, reg, rep=2)
    lathe(m, (x, y0 + h - 0.3, z), [(r * 0.85, 0.0), (r * 1.25, 0.16)], n, reg)
    box(m, x - r * 1.35, x + r * 1.35, y0 + h - 0.14, y0 + h, z - r * 1.35, z + r * 1.35, reg)


def roof_compluvium(m, x0, x1, z0, z1, y, rise=1.25, reg="tile"):
    """An atrium house's roof: four slopes up from the eaves to a ridge round the court, four down inward to the open compluvium."""
    e = 0.4
    ye = y - 0.14
    w, d = x1 - x0, z1 - z0
    ri = min(w, d) * 0.26
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    hx, hz = max(0.7, w / 2 - ri * 1.9), max(0.7, d / 2 - ri * 1.9)
    E = [(x0 - e, z0 - e), (x1 + e, z0 - e), (x1 + e, z1 + e), (x0 - e, z1 + e)]
    R = [(x0 + ri, z0 + ri), (x1 - ri, z0 + ri), (x1 - ri, z1 - ri), (x0 + ri, z1 - ri)]
    H = [(cx - hx, cz - hz), (cx + hx, cz - hz), (cx + hx, cz + hz), (cx - hx, cz + hz)]
    yr, yh = y + rise, y + rise * 0.45
    below = (cx, y - 4.0, cz)
    for k in range(4):
        j = (k + 1) % 4
        ud = (E[j][0] - E[k][0], 0.0, E[j][1] - E[k][1])
        fill(m, [(E[k][0], ye, E[k][1]), (E[j][0], ye, E[j][1]), (R[j][0], yr, R[j][1]), (R[k][0], yr, R[k][1])], reg, out=below, udir=ud)
        fill(m, [(R[k][0], yr, R[k][1]), (R[j][0], yr, R[j][1]), (H[j][0], yh, H[j][1]), (H[k][0], yh, H[k][1])], reg, out=below, udir=ud)
        m.bar((R[k][0], yr + 0.03, R[k][1]), (R[j][0], yr + 0.03, R[j][1]), 0.28, "tile_ridge", CLASS["tile_ridge"], sides=5)
        m.bar((E[k][0], ye, E[k][1]), (R[k][0], yr, R[k][1]), 0.24, "tile_ridge", CLASS["tile_ridge"], sides=4)
        m.face([(E[k][0], ye - 0.14, E[k][1]), (E[j][0], ye - 0.14, E[j][1]), (E[j][0], ye, E[j][1]), (E[k][0], ye, E[k][1])], "wood_dk", out=below)
    fill(m, [(q[0], yh - 0.04, q[1]) for q in H], "dark", out=below, udir=(1, 0, 0), size=(4.0, 4.0))


def domus(m, w, d, storeys=1, roof="hip", seed=0, wall_h=None, shops=None, porch=False, dado="trim", along="x"):
    """A house of the ancient city, w on the street (x), d deep: stuccoed walls (a painted dado for the Romans), a door between
    pilasters, shop fronts or small high windows on the street, shuttered windows above; `roof` "hip", "gable", "atrium" or
    "flat"; `porch` a row of posts under a pent of tiles (the Greeks' pastas)."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    h = wall_h or (3.6 if storeys == 1 else 6.4)
    h1 = h if storeys == 1 else h / 2 + 0.2
    shell(m, x0, x1, z0, z1, h, dado=dado, dado_h=1.0)
    hw, hd = w / 2, d / 2
    bays = max(2, int(w / 2.6))
    xs = [x0 + w * (k + 0.5) / bays for k in range(bays)]
    dk = bays // 2 if shops else int(rng.integers(0, bays))
    sh = (rng.uniform() < 0.5) if shops is None else shops
    for k, x in enumerate(xs):
        if k == dk:
            decal(m, (x, 1.25, z0), 1.3, 2.5, FRONT, "door", 0.04)
            for sgn in (-1, 1):
                box(m, x + sgn * 0.82 - 0.12, x + sgn * 0.82 + 0.12, 0.0, 2.7, z0 - 0.1, z0, "white")
            box(m, x - 1.05, x + 1.05, 2.7, 2.92, z0 - 0.14, z0, "white")
        elif sh and not porch:
            decal(m, (x, 1.2, z0), 1.9, 2.4, FRONT, "dark", 0.04)
            box(m, x - 1.0, x + 0.3, 0.0, 0.9, z0 - 0.35, z0, "stone")                    # the counter with its jars
            lathe(m, (x - 0.6, 0.9, z0 - 0.17), [(0.14, 0.0), (0.18, 0.12), (0.1, 0.24)], 5, "clay")
            box_on(m, FRONT, hd, x, 2.4, 2.6, 1.05, 0.1, "wood_dk")
        else:
            decal(m, (x, 2.55, z0), 0.6, 0.7, FRONT, "dark", 0.04)
            box_on(m, FRONT, hd, x, 2.14, 2.2, 0.38, 0.08, "white")
        if storeys > 1:
            window(m, FRONT, hd, x, h1 + 1.5, 0.8, 1.1, "shutter")
    for face, half, ln in ((LEFT, hw, d), (RIGHT, hw, d), (BACK, hd, w)):
        n = max(1, int(ln / 3.6))
        for k in range(n):
            al = -ln / 2 + ln * (k + 0.5) / n
            if rng.uniform() < 0.6:
                decal(m, _on(face, al, 2.55, 0.0, half), 0.5, 0.6, face, "dark", 0.04)
            if storeys > 1 and rng.uniform() < 0.6:
                window(m, face, half, al, h1 + 1.5, 0.7, 1.0, "shutter")
    if storeys > 1 and not porch and rng.uniform() < 0.55:
        b0, b1 = max(x0 + 0.3, xs[dk] - 2.2), min(x1 - 0.3, xs[dk] + 2.2)
        balcony(m, FRONT, hd, b0, b1, h1 + 0.2, roofed=rng.uniform() < 0.5)
    if porch:
        pz = z0 - 1.9
        np_ = max(3, int(w / 2.4))
        for k in range(np_):
            x = x0 + 0.3 + (w - 0.6) * k / (np_ - 1)
            m.bar((x, -0.2, pz), (x, 2.5, pz), 0.2, "wood", sides=6)
            box(m, x - 0.22, x + 0.22, 2.5, 2.62, pz - 0.22, pz + 0.22, "wood_dk")
        m.bar((x0 + 0.1, 2.7, pz), (x1 - 0.1, 2.7, pz), 0.18, "wood_dk", sides=4)
        fill(m, [(x0 - 0.2, 2.75, pz - 0.35), (x1 + 0.2, 2.75, pz - 0.35), (x1 + 0.2, 3.3, z0), (x0 - 0.2, 3.3, z0)], "tile", out=(0, 0, z0), udir=(1, 0, 0))
        flat(m, x0, x1, pz - 0.2, z0, 0.1, "floor")
    if roof == "flat":
        parapet(m, x0, x1, z0, z1, h, h=0.7)
    elif roof == "atrium":
        roof_compluvium(m, x0, x1, z0, z1, h)
    elif roof == "gable":
        roof_gable(m, x0, x1, z0, z1, h, (d if along == "x" else w) * 0.2, eave=0.4, along=along)
    else:
        roof_hip(m, x0, x1, z0, z1, h, min(w, d) * 0.2, eave=0.4, along=along)
    if rng.uniform() < 0.6:
        lathe(m, (xs[dk] + (1.5 if dk < bays - 1 else -1.5), 0.0, z0 - 0.5), [(0.2, 0.0), (0.34, 0.5), (0.2, 0.95), (0.26, 1.05)], 6, "clay")   # an amphora


def temple(m, W, L, podium=1.7, col_h=5.2, nf=4, greek=False, roof="tile", ns=None, doors=1, acro="gold", porch=1):
    """A temple, its front on -z. Roman (`greek` False): a high podium with a stair between cheeks at the front only, a porch
    of nf columns (`porch` rows deep), the cella's wall behind. Greek: three steps all round, columns all round (nf by ns)."""
    hw, hl = W / 2, L / 2
    r = col_h / 15.0
    if greek:
        podium = 0.9
        for k in range(3):
            o = 0.3 * (2 - k)
            block(m, -hw - o, hw + o, -SKIRT if k == 0 else 0.3 * k, 0.3 * (k + 1), -hl - o, hl + o, "stone", size=(2.0, 0.6))
        zf, zb = -hl + r * 1.6, hl - r * 1.6
    else:
        run = podium * 1.25
        block(m, -hw, hw, -SKIRT, podium, -hl + run, hl, "stone", top="floor")
        box(m, -hw - 0.1, hw + 0.1, podium - 0.24, podium - 0.04, -hl + run - 0.1, hl + 0.1, "white")
        stair_z(m, hw - 1.0, -hl, -hl + run, podium, cheek="stone", rail=1.0)
        zf, zb = -hl + run + r * 1.8, hl - 0.2
    yt = podium + col_h
    xs = [-hw + r * 1.6 + (W - r * 3.2) * k / (nf - 1) for k in range(nf)]
    sp = xs[1] - xs[0]
    for x in xs:
        column(m, x, zf, podium, col_h, r)
    if greek:
        ns = ns or max(3, int(round((zb - zf) / sp)) + 1)
        zs = [zf + (zb - zf) * k / (ns - 1) for k in range(ns)]
        for z in zs[1:]:
            for x in (xs[0], xs[-1]):
                column(m, x, z, podium, col_h, r)
        for x in xs[1:-1]:
            column(m, x, zb, podium, col_h, r)
        c0x, c0z, c1z = hw - sp * 0.95, zf + (zs[1] - zs[0]) * 1.5, zb - (zs[1] - zs[0]) * 1.2
    else:
        for q in range(1, porch + 1):
            for x in (xs[0], xs[-1]):
                column(m, x, zf + sp * q, podium, col_h, r)
        c0x, c0z, c1z = hw - 0.25, zf + sp * (porch + 0.55), zb
    walls4(m, -c0x, c0x, c0z, c1z, podium, yt, "plaster")
    for k in range(doors):
        x = 0.0 if doors == 1 else (-c0x * 0.62 + c0x * 1.24 * k / (doors - 1))
        dw = min(2.0, c0x * 0.5) if doors == 1 else 1.5
        decal(m, (x, podium + col_h * 0.36, c0z), dw, col_h * 0.72, FRONT, "door", 0.04)
        for sgn in (-1, 1):
            box(m, x + sgn * (dw / 2 + 0.12) - 0.12, x + sgn * (dw / 2 + 0.12) + 0.12, podium, podium + col_h * 0.76, c0z - 0.1, c0z, "white")
        box(m, x - dw / 2 - 0.35, x + dw / 2 + 0.35, podium + col_h * 0.74, podium + col_h * 0.8, c0z - 0.16, c0z, "white")
    e0, e1 = (zf - r * 1.5, (zb + r * 1.5) if greek else zb)
    block(m, -hw, hw, yt, yt + col_h * 0.14, e0, e1, "white", size=(2.0, 2.0), bottom=True)
    box(m, -hw - 0.05, hw + 0.05, yt + col_h * 0.07, yt + col_h * 0.14, e0 - 0.05, e1 + 0.05, "trim")       # the painted frieze
    yc = yt + col_h * 0.14
    box(m, -hw - 0.25, hw + 0.25, yc, yc + 0.18, e0 - 0.25, e1 + 0.25, "white")
    rise = W * 0.19
    roof_gable(m, -hw - 0.1, hw + 0.1, e0 - 0.1, e1 + 0.1, yc + 0.18, rise, eave=0.2, verge=0.15, reg=roof, ridge_reg="tile_ridge", along="z", gable="white",
               fascia="white")
    for zz in (e0 - 0.27, e1 + 0.27):
        for sgn in (-1, 1):
            m.bar((sgn * (hw + 0.3), yc + 0.2, zz), (0.0, yc + 0.2 + rise + 0.04, zz), 0.2, "white", sides=4)
        if acro:
            lathe(m, (0.0, yc + 0.2 + rise, zz), [(0.2, 0.0), (0.34, 0.3), (0.12, 0.6), (0.0, 0.85)], 6, acro, sz=0.4)
            for sgn in (-1, 1):
                lathe(m, (sgn * (hw + 0.1), yc + 0.2, zz), [(0.16, 0.0), (0.26, 0.2), (0.0, 0.5)], 5, acro, sz=0.4)
    return podium


def b_ro_cv_temple(m):          # a town's temple: a broad Tuscan front of six columns on a podium, the altar before the stair
    temple(m, 11.2, 7.2, podium=1.5, col_h=4.4, nf=6, porch=0)
    block(m, -0.9, 0.9, -SKIRT, 1.0, -5.2, -4.2, "stone", top="white")


def b_ro_cv_capitol(m):         # the Capitolium: a high podium, a deep porch of six columns, the three doors of the triad
    temple(m, 17.0, 17.4, podium=2.4, col_h=6.6, nf=6, porch=2, doors=3)
    block(m, -1.3, 1.3, -SKIRT, 1.2, -10.6, -9.2, "stone", top="white")


def b_ro_temple(m):             # the great temple of a generated town: eight columns across a broad podium
    temple(m, 21.0, 13.6, podium=2.0, col_h=6.2, nf=8, porch=1, doors=1)


def b_ro_cv_basilica(m):        # the basilica: a long hall on the forum, a portico of columns along its face, a clerestory over the nave
    w, d, h = 13.0, 6.6, 4.6
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2 + 1.6, d / 2
    shell(m, x0, x1, z0, z1, h, dado="trim", dado_h=1.0)
    for k in range(7):
        column(m, x0 + 0.4 + (w - 0.8) * k / 6, -d / 2 + 0.35, 0.0, 3.6, 0.26)
    block(m, x0, x1, 3.6, 4.05, -d / 2 + 0.05, -d / 2 + 0.65, "white", size=(2.0, 2.0), bottom=True)
    fill(m, [(x0 - 0.2, 4.0, -d / 2 - 0.15), (x1 + 0.2, 4.0, -d / 2 - 0.15), (x1 + 0.2, 4.55, z0), (x0 - 0.2, 4.55, z0)], "tile", out=(0, 0, z0), udir=(1, 0, 0))
    flat(m, x0, x1, -d / 2, z0, 0.12, "floor")
    for k in range(5):
        x = x0 + w * (k + 0.5) / 5
        decal(m, (x, 1.45, z0), 1.5, 2.9, FRONT, "arch", 0.03)
        if k != 2:
            decal(m, (x, 1.2, z0), 1.0, 2.2, FRONT, "dark", 0.05)
        else:
            decal(m, (x, 1.3, z0), 1.1, 2.5, FRONT, "door", 0.05)
    fill(m, [(x0 - 0.3, h - 0.1, z0 - 0.3), (x1 + 0.3, h - 0.1, z0 - 0.3), (x1 + 0.3, h + 0.5, z0 + 1.3), (x0 - 0.3, h + 0.5, z0 + 1.3)], "tile", out=(0, 0, 0),
         udir=(1, 0, 0))
    fill(m, [(x1 + 0.3, h - 0.1, z1 + 0.3), (x0 - 0.3, h - 0.1, z1 + 0.3), (x0 - 0.3, h + 0.5, z1 - 1.3), (x1 + 0.3, h + 0.5, z1 - 1.3)], "tile", out=(0, 0, 0),
         udir=(-1, 0, 0))
    walls4(m, x0 + 0.6, x1 - 0.6, z0 + 1.3, z1 - 1.3, h + 0.3, h + 2.2, "plaster")
    for k in range(6):
        x = x0 + 1.2 + (w - 2.4) * k / 5
        decal(m, (x, h + 1.3, z0 + 1.3), 0.7, 1.0, FRONT, "arch", 0.03)
        decal(m, (x, h + 1.3, z1 - 1.3), 0.7, 1.0, BACK, "arch", 0.03)
    roof_gable(m, x0 + 0.6, x1 - 0.6, z0 + 1.3, z1 - 1.3, h + 2.2, 0.9, eave=0.35, verge=0.25, along="x", gable="plaster")


def b_ro_cv_tower_rome(m):      # a watch tower of the city: squared stone in four stages, arched lights in the top one, a low tiled cap
    hw, h = 3.4, 14.4
    block(m, -hw, hw, -SKIRT, h, -hw, hw, "stone", top="stone")
    for yy in (4.2, 8.2, 11.6):
        box(m, -hw - 0.1, hw + 0.1, yy, yy + 0.22, -hw - 0.1, hw + 0.1, "white")
    decal(m, (0.0, 1.4, -hw), 1.4, 2.8, FRONT, "arch", 0.03)
    decal(m, (0.0, 1.25, -hw), 1.0, 2.4, FRONT, "door", 0.05)
    for face, c in ((FRONT, lambda al: (al, 13.0, -hw)), (BACK, lambda al: (al, 13.0, hw)), (LEFT, lambda al: (-hw, 13.0, al)), (RIGHT, lambda al: (hw, 13.0, al))):
        for al in (-1.3, 1.3):
            decal(m, c(al), 0.9, 1.7, face, "arch", 0.03)
        decal(m, c(0.0)[:1] + (6.4,) + c(0.0)[2:], 0.5, 1.1, face, "dark", 0.03)
    box(m, -hw - 0.2, hw + 0.2, h, h + 0.25, -hw - 0.2, hw + 0.2, "white")
    roof_hip(m, -hw, hw, -hw, hw, h + 0.25, 1.5, eave=0.45)


RO = {
    "ro_house_hip_s": lambda m: domus(m, 7.0, 7.0, 1, "hip", seed=1003, wall_h=3.7),
    "ro_house_hip_m": lambda m: domus(m, 9.0, 9.0, 1, "atrium", seed=1007, wall_h=4.0, shops=False),
    "ro_house_gable_s": lambda m: domus(m, 8.0, 6.2, 1, "gable", seed=1011, shops=True),
    "ro_house_gable_m": lambda m: domus(m, 10.0, 7.2, 2, "gable", seed=1014, shops=True),
    "ro_house_gable_l": lambda m: domus(m, 13.0, 8.0, 2, "hip", seed=1031, shops=True),
    "ro_house_flat_s": lambda m: domus(m, 7.6, 6.4, 1, "flat", seed=1021, wall_h=3.2),
    "ro_house_flat_m": lambda m: domus(m, 10.6, 7.8, 1, "flat", seed=1025, wall_h=3.5),
    "ro_house_hip_s.b": lambda m: domus(m, 7.0, 7.0, 1, "hip", seed=1103, wall_h=3.7, shops=True),
    "ro_house_hip_s.c": lambda m: domus(m, 7.0, 7.0, 1, "atrium", seed=1104, wall_h=3.7, shops=False),
    "ro_house_hip_m.b": lambda m: domus(m, 9.0, 9.0, 2, "hip", seed=1107),
    "ro_house_hip_m.c": lambda m: domus(m, 9.0, 9.0, 1, "atrium", seed=1108, wall_h=4.0, shops=True),
    "ro_house_gable_s.b": lambda m: domus(m, 8.0, 6.2, 1, "gable", seed=1111, shops=False),
    "ro_house_gable_m.b": lambda m: domus(m, 10.0, 7.2, 2, "gable", seed=1114, shops=False),
    "ro_house_gable_m.c": lambda m: domus(m, 10.0, 7.2, 2, "hip", seed=1115, shops=True),
    "ro_cv_temple": b_ro_cv_temple, "ro_cv_capitol": b_ro_cv_capitol, "ro_temple": b_ro_temple, "ro_cv_basilica": b_ro_cv_basilica,
    "ro_cv_tower_rome": b_ro_cv_tower_rome,
}


def b_gr_temple(m):             # a Greek temple, its long colonnade to the street: columns all round on three steps, pale tile, painted frieze
    sub = M()
    temple(sub, 13.2, 21.0, col_h=6.0, nf=6, greek=True)
    put(m, sub, (0, 0, 0), yaw=-math.pi / 2)


def b_lm_greek_temple(m):
    sub = M()
    temple(sub, 9.6, 14.6, col_h=5.2, nf=6, greek=True)
    put(m, sub, (0, 0, 0), yaw=-math.pi / 2)


GR = {
    "gr_house_hip_s": lambda m: domus(m, 7.0, 5.4, 1, "hip", seed=1203, wall_h=3.4, porch=True, dado=None),
    "gr_house_hip_m": lambda m: domus(m, 9.0, 7.2, 2, "hip", seed=1207, porch=True, dado=None),
    "gr_house_gable_s": lambda m: domus(m, 8.0, 6.2, 1, "gable", seed=1211, shops=False, dado=None),
    "gr_house_gable_m": lambda m: domus(m, 10.0, 5.6, 2, "gable", seed=1214, porch=True, dado=None),
    "gr_house_gable_l": lambda m: domus(m, 12.4, 5.4, 2, "hip", seed=1231, porch=True, dado=None),   # (with its porch and eaves inside the 13 x 8 lot)
    "gr_house_flat_s": lambda m: domus(m, 7.6, 6.4, 1, "flat", seed=1221, wall_h=3.2, dado=None, shops=False),
    "gr_house_flat_m": lambda m: domus(m, 10.6, 7.8, 1, "flat", seed=1225, wall_h=3.5, dado=None, shops=False),
    "gr_house_hip_s.b": lambda m: domus(m, 7.0, 7.0, 1, "hip", seed=1303, wall_h=3.4, shops=False, dado=None),
    "gr_house_hip_m.b": lambda m: domus(m, 9.0, 9.0, 1, "atrium", seed=1307, wall_h=3.8, shops=False, dado=None),
    "gr_house_gable_s.b": lambda m: domus(m, 8.0, 4.6, 1, "gable", seed=1311, porch=True, dado=None),
    "gr_house_gable_m.b": lambda m: domus(m, 10.0, 7.2, 2, "gable", seed=1314, shops=True, dado=None),
    "gr_cv_temple": lambda m: temple(m, 11.2, 7.0, col_h=4.4, nf=6, greek=True, ns=3),
    "gr_temple": b_gr_temple,
    "gr_cv_tower_rome": b_ro_cv_tower_rome,
}


def punic(m, w, d, storeys=2, seed=0, wall_h=None, deck=None):
    """A Punic house: whitewashed cubes stepped back storey on storey, roof terraces behind low parapets, few small windows,
    a stair up the outside, jars on the roof. `deck`: the height of the flat roof men stand on (a flat lot keeps the kit's)."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    h1 = deck or wall_h or 3.4
    walls4(m, x0, x1, z0, z1, -SKIRT, h1, "plaster")
    parapet(m, x0, x1, z0, z1, h1, h=0.6, finials=False)
    bays = max(2, int(w / 2.8))
    xs = [x0 + w * (k + 0.5) / bays for k in range(bays)]
    dk = int(rng.integers(0, bays))
    for k, x in enumerate(xs):
        if k == dk:
            decal(m, (x, 1.15, z0), 1.1, 2.3, FRONT, "door", 0.04)
            box_on(m, FRONT, d / 2, x, 2.32, 2.5, 0.75, 0.1, "wood_dk")
        else:
            decal(m, (x, 2.3, z0), 0.45, 0.6, FRONT, "dark", 0.04)
    for face, half, ln in ((LEFT, w / 2, d), (RIGHT, w / 2, d)):
        decal(m, _on(face, rng.uniform(-ln / 4, ln / 4), 2.3, 0.0, half), 0.45, 0.6, face, "dark", 0.04)
    if storeys > 1 and deck is None:
        ux0, ux1 = (x0, x0 + w * 0.62) if rng.uniform() < 0.5 else (x1 - w * 0.62, x1)
        uz0, uz1 = z1 - d * 0.66, z1
        h2 = h1 + 2.9
        walls4(m, ux0, ux1, uz0, uz1, h1, h2, "plaster")
        parapet(m, ux0, ux1, uz0, uz1, h2, h=0.5, finials=False)
        decal(m, ((ux0 + ux1) / 2, h1 + 1.1, uz0), 0.9, 2.0, FRONT, "door", 0.04)
        decal(m, ((ux0 + ux1) / 2 + 1.4, h1 + 1.7, uz0), 0.45, 0.6, FRONT, "dark", 0.04)
        if storeys > 2:
            h3 = h2 + 2.6
            walls4(m, ux0 + 0.3, ux1 - 1.0, uz0 + 1.2, uz1 - 0.2, h2, h3, "plaster")
            parapet(m, ux0 + 0.3, ux1 - 1.0, uz0 + 1.2, uz1 - 0.2, h3, h=0.4, finials=False)
            decal(m, ((ux0 + ux1) / 2 - 0.3, h2 + 1.5, uz0 + 1.2), 0.45, 0.6, FRONT, "dark", 0.04)
    elif deck is None or deck >= 3.0:
        rx0 = x1 - 2.4                                         # the stair head's hut on a flat lot's corner
        walls4(m, rx0, x1 - 0.3, z1 - 2.4, z1 - 0.3, h1, h1 + 2.1, "plaster")
        flat(m, rx0 - 0.05, x1 - 0.25, z1 - 2.45, z1 - 0.25, h1 + 2.1, "azotea")
        decal(m, (rx0, h1 + 0.95, z1 - 1.35), 0.8, 1.8, LEFT, "dark", 0.04)
    for k in range(9):                                         # the outside stair along the right wall
        zz = z0 + 0.6 + 0.42 * k
        box(m, x1 + 0.03, x1 + 1.0, -0.3 if k == 0 else h1 * k / 9 - 0.2, h1 * (k + 1) / 9, zz, zz + 0.42, "plaster")
    for q in range(3):
        lathe(m, (x0 + 0.8 + 0.7 * q, h1, z0 + 0.8), [(0.16, 0.0), (0.3, 0.4), (0.18, 0.8), (0.22, 0.88)], 6, "clay")


def roundhouse(m, r=3.0, wall_h=1.7, reg="stone_rough", rise=3.4, n=12):
    """A round house of the Celts: a low wall of dry stone (or wattle and daub), a great cone of thatch, a porch."""
    lathe(m, (0, 0, 0), [(r + 0.06, -SKIRT), (r, wall_h)], n, reg, rep=5)
    lathe(m, (0, 0, 0), [(r + 0.75, wall_h - 0.5), (r * 0.5, wall_h + rise * 0.55), (0.12, wall_h + rise)], n, "thatch", rep=5)
    lathe(m, (0, 0, 0), [(r + 0.75, wall_h - 0.5), (r + 0.68, wall_h - 0.62), (r - 0.1, wall_h - 0.2)], n, "thatch", rep=5)
    lathe(m, (0, wall_h + rise - 0.25, 0), [(0.3, 0.0), (0.22, 0.3), (0.0, 0.34)], 6, "wood_dk")
    for sx in (-0.75, 0.75):
        m.bar((sx, -0.2, -r - 0.9), (sx, 1.9, -r - 0.9), 0.18, "wood_dk", sides=5)
    box(m, -0.95, 0.95, 1.9, 2.06, -r - 1.0, -r + 0.3, "wood_dk")
    fill(m, [(-1.1, 2.1, -r - 1.2), (1.1, 2.1, -r - 1.2), (1.1, 2.5, -r + 0.6), (-1.1, 2.5, -r + 0.6)], "thatch", out=(0, 0, -r), udir=(1, 0, 0))
    decal(m, (0.0, 0.95, -r + 0.02), 1.0, 1.8, FRONT, "dark", 0.05)


def gaul_house(m, w, d, wall_h=1.9, seed=0, hall=False):
    """A Gallic house: posts and wattle daubed with clay, a steep thatch roof down to shoulder height, a carved lintel; `hall`
    the chief's: planked, shields along the wall, a pair of carved door posts with skulls' niches, antlers on the gable."""
    rng = np.random.default_rng(seed)
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    reg = "wood_dk" if hall else "adobe"
    walls4(m, x0, x1, z0, z1, -SKIRT, wall_h, reg, (2.4, 1.2) if hall else None)
    n = max(3, int(w / 2.2)) + 1
    for k in range(n):
        x = lerp(x0, x1, k / (n - 1))
        for z in (z0, z1):
            m.bar((x, -0.2, z), (x, wall_h + 0.05, z), 0.2, "wood_dk", sides=4)
    rise = d * (0.62 if not hall else 0.58)
    roof_gable(m, x0, x1, z0, z1, wall_h, rise, eave=0.8, verge=0.5, reg="thatch", ridge_reg="thatch", along="x", gable=reg, fascia="thatch")
    dx = 0.0 if hall else rng.uniform(-w / 5, w / 5)
    decal(m, (dx, 0.95, z0), 1.2 if hall else 0.95, 1.85, FRONT, "dark", 0.05)
    for sgn in (-1, 1):
        m.bar((dx + sgn * 0.8, -0.2, z0 - 0.12), (dx + sgn * 0.8, 2.3 if hall else 1.95, z0 - 0.12), 0.26 if hall else 0.2, "wood", sides=5)
    box(m, dx - 1.0, dx + 1.0, 1.9 if not hall else 2.25, 2.12 if not hall else 2.5, z0 - 0.24, z0, "wood")
    if hall:
        for k in range(6):
            x = x0 + 1.2 + (w - 2.4) * k / 5
            if abs(x - dx) > 1.6:
                lathe(m, (x, 1.25, z0 - 0.06), [(0.0, -0.02), (0.42, -0.02), (0.42, 0.04), (0.12, 0.1), (0.0, 0.12)], 8, "trim" if k % 2 else "bronze", sz=1.0, sx=1.0)
        for sgn in (-1, 1):
            m.bar((x0 - 0.5, wall_h + rise + 0.1, 0.0), (x0 - 0.9, wall_h + rise + 0.8, sgn * 0.6), 0.07, "white", sides=3)
        lathe(m, (x1 + 1.6, 0.0, z0 + 0.5), [(0.5, 0.0), (0.6, 0.5), (0.45, 0.55), (0.4, 0.15)], 8, "iron")       # the cauldron
    else:
        lathe(m, (x1 + 0.9, 0.0, z0 + 0.6), [(0.34, 0.0), (0.42, 0.3), (0.38, 0.32), (0.3, 0.05)], 7, "wood")
        for k in range(3):
            m.bar((x0 - 0.9, 0.1 + 0.2 * k, z0 + 0.3), (x0 - 0.9, 0.1 + 0.2 * k, z0 + 1.6), 0.2, "wood_dk", sides=5)


def b_ce_cv_temple(m):          # a sanctuary of the Gauls: a square shrine of posts under thatch inside a fence of stakes, the
    # trophies of arms on its gate
    walls4(m, -1.8, 1.8, -0.6, 2.6, -SKIRT, 2.6, "wood_dk", (2.4, 1.2))
    roof_hip(m, -1.8, 1.8, -0.6, 2.6, 2.6, 2.6, eave=1.3, reg="thatch", ridge_reg="thatch", fascia="thatch")
    for (x, z) in ((-3.0, -1.8), (3.0, -1.8), (3.0, 3.8), (-3.0, 3.8)):
        m.bar((x, -0.2, z), (x, 2.2, z), 0.22, "wood", sides=5)
    decal(m, (0.0, 1.05, -0.6), 1.0, 2.0, FRONT, "dark", 0.05)
    P = [(-5.4, -3.4), (5.4, -3.4), (5.4, 3.6), (-5.4, 3.6)]
    for k in range(4):
        a, b = P[k], P[(k + 1) % 4]
        nn = int(math.hypot(b[0] - a[0], b[1] - a[1]) / 0.55)
        for q in range(nn):
            x, z = lerp(a[0], b[0], q / nn), lerp(a[1], b[1], q / nn)
            if k == 0 and abs(x) < 1.2:
                continue
            m.bar((x, -0.3, z), (x, 1.5 + 0.15 * ((q * 5) % 3), z), 0.16, "wood_dk", sides=4, w1=0.05)
    for sx in (-1.3, 1.3):
        m.bar((sx, -0.3, -3.4), (sx, 3.0, -3.4), 0.26, "wood", sides=5)
        lathe(m, (sx, 2.2, -3.52), [(0.0, -0.02), (0.4, -0.02), (0.4, 0.04), (0.0, 0.1)], 8, "bronze")
    m.bar((-1.5, 2.9, -3.4), (1.5, 2.9, -3.4), 0.2, "wood", sides=4)


def b_ce_cv_tower(m):           # a watch tower of timber: four legs braced, a floor under a thatch cap, a ladder
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.bar((sx * 2.3, -0.3, sz * 2.3), (sx * 1.7, 9.6, sz * 1.7), 0.32, "wood", sides=5)
    for yy, hw in ((3.2, 2.12), (6.4, 1.92)):
        for a, b in (((-hw, -hw), (hw, -hw)), ((hw, -hw), (hw, hw)), ((hw, hw), (-hw, hw)), ((-hw, hw), (-hw, -hw))):
            m.bar((a[0], yy, a[1]), (b[0], yy, b[1]), 0.16, "wood_dk", sides=4)
            m.bar((a[0], yy - 3.0, a[1]), (b[0], yy, b[1]), 0.1, "wood_dk", sides=4)
    C.deck(m, -2.2, 2.2, -2.2, 2.2, 8.0, "wood", rep=2)
    walls4(m, -2.2, 2.2, -2.2, 2.2, 8.0, 9.1, "wood_dk", (2.4, 1.2))
    roof_hip(m, -2.2, 2.2, -2.2, 2.2, 10.2, 2.4, eave=0.7, reg="thatch", ridge_reg="thatch", fascia="thatch")
    for sx in (-0.3, 0.3):
        m.bar((sx, -0.2, -3.6), (sx, 8.2, -2.25), 0.09, "wood_dk", sides=4)
    for q in range(14):
        t = (q + 0.5) / 14
        m.bar((-0.3, lerp(-0.2, 8.2, t), lerp(-3.6, -2.25, t)), (0.3, lerp(-0.2, 8.2, t), lerp(-3.6, -2.25, t)), 0.06, "wood", sides=3)


PU = {
    "pu_house_flat_s": lambda m: punic(m, 7.6, 6.4, 1, seed=1421, deck=3.2),
    "pu_house_flat_m": lambda m: punic(m, 10.6, 7.8, 1, seed=1425, deck=3.5),
    "pu_house_flat_s.b": lambda m: punic(m, 7.6, 6.4, 1, seed=1422, deck=3.2),
    "pu_house_flat_m.b": lambda m: punic(m, 10.6, 7.8, 1, seed=1426, deck=3.5),
    "pu_house_hip_s": lambda m: punic(m, 7.0, 7.0, 2, seed=1403),
    "pu_house_hip_m": lambda m: punic(m, 9.0, 9.0, 3, seed=1407),
    "pu_house_gable_s": lambda m: punic(m, 8.0, 6.2, 2, seed=1411),
    "pu_house_gable_m": lambda m: punic(m, 10.0, 7.2, 3, seed=1414),
    "pu_house_gable_l": lambda m: punic(m, 13.0, 8.0, 3, seed=1431),
    "pu_house_hip_s.b": lambda m: punic(m, 7.0, 7.0, 3, seed=1503),
    "pu_house_hip_m.b": lambda m: punic(m, 9.0, 9.0, 2, seed=1507),
    "pu_house_gable_m.b": lambda m: punic(m, 10.0, 7.2, 2, seed=1514),
    "pu_cv_temple": lambda m: temple(m, 11.2, 7.2, podium=1.9, col_h=4.2, nf=4, porch=0, acro=None),
    "pu_temple": lambda m: temple(m, 21.0, 13.6, podium=2.6, col_h=5.6, nf=6, porch=1, acro=None),
    "pu_cv_tower_rome": b_ro_cv_tower_rome,
}
CE = {
    "ce_hut_round": lambda m: roundhouse(m, 2.9),
    "ce_hut_round.b": lambda m: roundhouse(m, 2.7, wall_h=1.5, reg="adobe", rise=3.8),
    "ce_hut_round.c": lambda m: roundhouse(m, 3.1, wall_h=1.9, rise=3.2),
    "ce_hut_thatch": lambda m: gaul_house(m, 7.4, 5.2, seed=1601),
    "ce_hut_thatch.b": lambda m: gaul_house(m, 7.4, 5.2, wall_h=1.7, seed=1602),
    "ce_longhouse": lambda m: gaul_house(m, 15.6, 6.2, wall_h=2.3, seed=1611, hall=True),
    "ce_cv_temple": b_ce_cv_temple, "ce_cv_tower_rome": b_ce_cv_tower,
}


def b_lm_acropolis(m):          # an acropolis: a crag walled round its top, the temple of the city's god, a gate building and a
    # ramp up to it, a small shrine, the bronze goddess with her spear
    hr = 7.0
    base = [(15.0, 17.5), (-14.5, 17.0), (-16.5, 3.0), (-14.0, -13.0), (-3.0, -17.5), (10.0, -15.5), (16.5, -2.0)]
    top = crag(m, base, hr, seed=21, levels=3, inset=3.4, jag=0.7)
    ring = offs(base, -4.2)
    parapets(m, ring, hr, gaps={}, hgt=1.6, thick=0.9, inset=0.0, reg="stone", cap="stone")
    sub = M()
    temple(sub, 8.4, 15.0, col_h=4.8, nf=6, greek=True)
    put(m, sub, (0.5, hr, 3.6), yaw=-math.pi / 2)
    sub = M()
    temple(sub, 5.2, 4.6, col_h=3.4, nf=4, greek=True, ns=2)
    put(m, sub, (-6.0, hr, -6.2), yaw=0.3)
    # the propylon and the ramp on the town's side
    sub = M()
    temple(sub, 6.0, 4.0, col_h=3.8, nf=4, greek=True, ns=2)
    put(m, sub, (5.2, hr, -9.4), yaw=0.0)
    fill(m, [(3.4, 0.0, -18.6), (7.0, 0.0, -18.6), (7.0, hr, -11.8), (3.4, hr, -11.8)], "stone", out=(5, -3, -15), udir=(1, 0, 0))
    for sx in (3.4, 7.0):
        fill(m, [(sx, -SKIRT, -18.6), (sx, -SKIRT, -11.8), (sx, hr, -11.8), (sx, 0.0, -18.6)], "rock", out=(5.2, 1, -15), udir=(0, 0, 1))
    block(m, -1.2, -0.2, hr, hr + 1.2, -3.6, -2.6, "stone")
    m.bar((-0.7, hr + 1.2, -3.1), (-0.7, hr + 3.9, -3.1), 0.5, "bronze", sides=6, w1=0.3)
    lathe(m, (-0.7, hr + 3.9, -3.1), [(0.2, 0.0), (0.26, 0.25), (0.0, 0.55)], 6, "bronze")
    m.bar((-0.2, hr + 1.3, -3.2), (-0.1, hr + 5.2, -3.3), 0.05, "gold", sides=3)


def b_lm_byrsa(m):              # the Byrsa of Carthage: the citadel hill stepped in retaining walls, tall white houses on its
    # terraces, the temple of Eshmun on the summit at the head of its sixty steps
    hh = 4.2
    hill = [(15.0, 17.0), (-15.0, 17.0), (-16.5, 0.0), (-13.5, -15.0), (13.5, -15.0), (16.5, 0.0)]
    crag(m, hill, hh, seed=31, levels=2, inset=3.0, reg="turf", jag=0.4)
    T1 = [(11.5, 13.0), (-11.5, 13.0), (-12.5, -7.0), (12.5, -7.0)]
    scarp(m, T1, 3.4, y0=hh - 0.8, batter=0.7, reg="stone", foot=None, cord="white")
    pave(m, [T1], hh + 2.6)
    T2 = [(7.0, 11.5), (-7.0, 11.5), (-7.0, -1.0), (7.0, -1.0)]
    scarp(m, T2, 3.0, y0=hh + 2.6, batter=0.5, reg="stone", foot=None, cord="white")
    pave(m, [T2], hh + 5.6)
    sub = M()
    temple(sub, 10.0, 9.4, podium=1.4, col_h=4.6, nf=4, porch=1, acro=None)
    put(m, sub, (0.0, hh + 5.6, 5.6))
    stair_z(m, 2.6, -16.4, -1.0, hh + 5.6, cheek="stone", rail=0.7)
    for k, (x, z, w_, d_, st) in enumerate(((-9.6, 3.0, 4.2, 5.0, 3), (9.6, 4.0, 4.2, 5.4, 2), (-9.8, -3.6, 4.0, 4.6, 2), (9.8, -3.2, 4.0, 4.6, 3))):
        sub = M()
        punic(sub, w_, d_, st, seed=1700 + k)
        put(m, sub, (x, hh + 2.6, z))
    for k, (x, z) in enumerate(((-8.5, -11.5), (8.5, -11.5))):
        sub = M()
        punic(sub, 5.0, 4.6, 2, seed=1710 + k)
        put(m, sub, (x, hh * 0.55, z))


def b_lm_cothon(m):             # the cothon (the round war harbour of Carthage): a ring of ship sheds roofed in tile behind a
    # colonnade on the water, the round island with its own sheds and the admiral's tower
    n = 20
    ro, rs, rw, ri = 15.6, 14.8, 10.2, 5.4
    lathe(m, (0, 0, 0), [(ro, -SKIRT), (ro, 4.2)], n, "stone", rep=12)
    lathe(m, (0, 0, 0), [(ro + 0.12, 4.2), (ro + 0.12, 4.45), (ro - 0.3, 4.45)], n, "white", rep=12)
    lathe(m, (0, 0, 0), [(ro - 0.3, 4.45), (rw - 0.3, 3.3)], n, "tile", rep=10)             # the sheds' roof, falling to the water
    lathe(m, (0, 0, 0), [(rw - 0.3, 3.3), (rw - 0.3, 3.0), (rw, 3.0)], n, "white", rep=10)
    lathe(m, (0, 0, 0), [(rw + 0.9, -0.2), (rw + 0.9, 0.35)], n, "stone", rep=10)           # the quay's edge
    ring = lambda r, y: [(r * math.cos(2 * math.pi * k / n), y, r * math.sin(2 * math.pi * k / n)) for k in range(n)]
    for k in range(n):
        a0, a1 = 2 * math.pi * k / n, 2 * math.pi * (k + 1) / n
        am = (a0 + a1) / 2
        column(m, (rw + 0.3) * math.cos(a0), (rw + 0.3) * math.sin(a0), 0.3, 2.7, 0.24, n=6)
        q = [((rw + 0.9) * math.cos(a0), 0.35, (rw + 0.9) * math.sin(a0)), ((rw + 0.9) * math.cos(a1), 0.35, (rw + 0.9) * math.sin(a1)),
             (rs * math.cos(a1), 0.35, rs * math.sin(a1)), (rs * math.cos(a0), 0.35, rs * math.sin(a0))]
        fill(m, q, "floor", out=(0, -3, 0), udir=(math.cos(am), 0, math.sin(am)))
        w_ = [(ri * math.cos(a0), 0.12, ri * math.sin(a0)), (ri * math.cos(a1), 0.12, ri * math.sin(a1)), ((rw + 0.9) * math.cos(a1), 0.12, (rw + 0.9) * math.sin(a1)),
              ((rw + 0.9) * math.cos(a0), 0.12, (rw + 0.9) * math.sin(a0))]
        ids = [m.v(p_, "water", (j % 2), (j // 2)) for j, p_ in enumerate(w_)]
        m.quad(ids[0], ids[1], ids[2], ids[3]) if (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]]).y > 0 else m.quad(ids[3], ids[2], ids[1], ids[0])
        if k % 2 == 0:                                         # a galley's stern showing in every other shed
            m.bar(((rw + 1.6) * math.cos(am), 0.5, (rw + 1.6) * math.sin(am)), ((rs - 0.6) * math.cos(am), 1.0, (rs - 0.6) * math.sin(am)), 1.3, "wood_dk", sides=5, w1=0.9)
    # the channel to the sea on the far side is the plan's; the island
    lathe(m, (0, 0, 0), [(ri, -0.3), (ri, 0.5)], n, "stone", rep=8)
    pave(m, [[(ri * math.cos(2 * math.pi * k / n), ri * math.sin(2 * math.pi * k / n)) for k in range(n)]], 0.5)
    lathe(m, (0, 0.5, 0), [(ri - 0.9, 0.0), (ri - 0.9, 2.6)], n, "plaster", rep=8)
    lathe(m, (0, 3.1, 0), [(ri - 0.5, 0.0), (2.2, 1.0)], n, "tile", rep=8)
    for k in range(n // 2):
        a = 2 * math.pi * (k + 0.5) / (n // 2)
        decal(m, ((ri - 0.9) * math.cos(a), 1.6, (ri - 0.9) * math.sin(a)), 1.2, 2.0, (math.cos(a), math.sin(a)), "arch", 0.02)
    lathe(m, (0, 3.6, 0), [(2.2, 0.0), (2.2, 5.6)], 10, "plaster", rep=5)
    lathe(m, (0, 9.2, 0), [(2.4, 0.0), (2.4, 0.2), (2.0, 0.2), (2.0, 0.9)], 10, "white", rep=5)
    pave(m, [[(2.0 * math.cos(2 * math.pi * k / 10), 2.0 * math.sin(2 * math.pi * k / 10)) for k in range(10)]], 9.6)
    for k in range(4):
        a = math.pi / 2 * k + 0.4
        decal(m, (2.2 * math.cos(a), 7.6, 2.2 * math.sin(a)), 0.7, 1.3, (math.cos(a), math.sin(a)), "arch", 0.02)
    C.banner(m, (0.0, 9.6, 0.0), 4.0, 2.0, 1.2, reg="trim", mask=ACCENT, pole="wood_dk", fin="gold", tails=0)
    # the gate from the town at -z
    block(m, -2.4, 2.4, -SKIRT, 5.6, -ro - 0.8, -ro + 0.6, "stone")
    decal(m, (0.0, 1.9, -ro - 0.8), 2.6, 3.8, FRONT, "arch", 0.03)
    box(m, -2.6, 2.6, 5.6, 5.9, -ro - 1.0, -ro + 0.8, "white")


def b_lm_euryalus(m):           # the Euryalus (Dionysius' fortress above Syracuse): three ditches cut in the rock before a battery of
    # five great towers for the catapults, the keep behind them, long walls running back to the city
    h = 6.4
    for k, z in enumerate((-17.5, -14.6, -11.9)):              # the ditches
        fill(m, [(-13.0 + k, 0.06, z), (13.0 - k, 0.06, z), (13.0 - k, 0.06, z + 1.7), (-13.0 + k, 0.06, z + 1.7)], "dark", out=(0, -3, z), udir=(1, 0, 0),
             size=(4.0, 4.0))
        for zz, dz in ((z - 0.25, 0.25), (z + 1.7, 0.25)):
            block(m, -13.2 + k, 13.2 - k, -0.2, 0.35, zz, zz + dz, "rock")
    keep = [(11.0, 8.0), (-11.0, 8.0), (-13.0, -4.6), (13.0, -4.6)]
    scarp(m, keep, h, batter=0.6, reg="stone", foot="rock", cordon=False)
    pave(m, [keep], h)
    parapets(m, keep, h, edges=(0, 1, 3), gaps={}, hgt=1.5, thick=0.8, inset=0.5, reg="stone", cap="stone")
    for k in range(5):                                         # the five towers
        x = -10.4 + 5.2 * k
        block(m, x - 2.1, x + 2.1, -SKIRT, h + 4.4, -8.8, -4.4, "stone", top="floor")
        box(m, x - 2.25, x + 2.25, h + 4.4, h + 4.6, -8.95, -4.25, "white")
        sq = [(x + 2.1, -4.4), (x - 2.1, -4.4), (x - 2.1, -8.8), (x + 2.1, -8.8)]
        inn = offs(sq, -0.25)
        for e in range(4):
            a, b = inn[e], inn[(e + 1) % 4]
            for q in range(3):
                if q != 1 or e != 2:
                    t0, t1 = q / 3 + 0.04, (q + 1) / 3 - 0.04
                    parapet_run(m, (lerp(a[0], b[0], t0), lerp(a[1], b[1], t0)), (lerp(a[0], b[0], t1), lerp(a[1], b[1], t1)), h + 4.6, hgt=1.0, thick=0.45, gaps=0,
                                reg="stone", cap="stone")
        decal(m, (x, h + 2.6, -8.8), 1.0, 1.2, FRONT, "dark", 0.03)
        # a catapult's frame on the top
        m.bar((x - 0.5, h + 4.6, -7.4), (x + 0.5, h + 4.6, -7.4), 0.14, "wood_dk", sides=4)
        m.bar((x, h + 4.7, -7.6), (x, h + 5.6, -5.6), 0.12, "wood", sides=4)
        m.bar((x - 0.5, h + 4.6, -7.4), (x, h + 5.3, -6.2), 0.08, "wood_dk", sides=4)
        m.bar((x + 0.5, h + 4.6, -7.4), (x, h + 5.3, -6.2), 0.08, "wood_dk", sides=4)
    # the long walls back to the city and the gate between them
    for sx in (-1, 1):
        wl = [(sx * 11.0, 8.0), (sx * 11.0, 18.6), (sx * 8.6, 18.6), (sx * 8.6, 8.0)]
        scarp(m, wl if sx < 0 else wl[::-1], 4.8, batter=0.4, reg="stone", foot="rock", cordon=False)
        pave(m, [wl], 4.8)
        parapets(m, wl if sx < 0 else wl[::-1], 4.8, edges=(0,) if sx < 0 else (3,), gaps={}, hgt=1.3, thick=0.6, inset=0.4, reg="stone", cap="stone")
    block(m, -2.6, 2.6, -SKIRT, 5.4, 17.4, 18.8, "stone")
    decal(m, (0.0, 1.8, 18.8), 2.6, 3.6, BACK, "arch", 0.03)
    for sx in (-1, 1):
        block(m, min(sx * 2.6, sx * 8.6), max(sx * 2.6, sx * 8.6), -SKIRT, 4.8, 17.6, 18.6, "stone")
    ramp(m, -9.0, -1.0, 6.4, 7.8, h - 0.12, reg="stone", side="stone")


def _turned(fn):
    """The piece turned half round: a landmark's -z is the side the plan turns to the town, so a harbour fort built here with the
    water at -z shows the town its gate."""
    def g(m):
        sub = M()
        fn(sub)
        put(m, sub, (0, 0, 0), yaw=math.pi)
    return g


# ---------------------------------------------------------------------------------------------------------------------------------
# Wall towers and gate fronts (2026-11-16; the Rome pack's rings and the palisades). The wall itself is the kit's procedural strip.
# A tower's origin is the middle of its deck, y 0 the wall walk (the men's floor: the sim's height), its body going down 9 m and a
# skirt more, so a lower wall only buries more of it; made for a tower of the sim's radius 7 (the view scales x and z by r / 7).
# A gate front's origin is on the wall's outer face at the middle of the opening, the ground at y 0, the field at -z; made for the
# 8 m opening under a walk 7 m up (the view scales y by the walk / 7, x by the opening / 8); the leaves and the passage are the kit's.
TW_DEEP = 9.0 + SKIRT + 0.2


def ring4(m, ho, hi, y0, y1, reg):
    """A square ring between the half-sides hi and ho."""
    box(m, -ho, ho, y0, y1, -ho, -hi, reg)
    box(m, -ho, ho, y0, y1, hi, ho, reg)
    box(m, -ho, -hi, y0, y1, -hi, hi, reg)
    box(m, hi, ho, y0, y1, -hi, hi, reg)


def merlon(m, x0, x1, z0, z1, y, h, style, reg, cap):
    if style == "step":                                       # the stepped merlon of the Phoenician coast
        cx, cz, wx, wz = (x0 + x1) / 2, (z0 + z1) / 2, (x1 - x0) / 2, (z1 - z0) / 2
        lx, lz = wx >= wz, wz > wx
        for k, f in enumerate((1.0, 0.64, 0.3)):
            box(m, cx - wx * (f if lx else 1.0), cx + wx * (f if lx else 1.0), y + h * k / 3, y + h * (k + 1) / 3,
                cz - wz * (f if lz else 1.0), cz + wz * (f if lz else 1.0), reg)
        return
    box(m, x0, x1, y, y + h, z0, z1, reg)
    box(m, x0 - 0.07, x1 + 0.07, y + h, y + h + 0.14, z0 - 0.07, z1 + 0.07, cap)


def tower_sq(m, hs=6.1, style="ro"):
    """A square wall tower: ashlar faces, a string course under the deck, loopholes, a breast wall and merlons round the platform."""
    pu = style == "pu"
    th, sill, mh, mw, nm = 0.75, 0.6, 1.3 if not pu else 1.5, 1.5, 5
    walls4(m, -hs, hs, -hs, hs, -TW_DEEP, 0.0, "stone")
    flat(m, -hs + th, hs - th, -hs + th, hs - th, -0.01, "stone", True, size=(3.0, 3.0))   # (the walk's own stone: the view tints it with the wall)
    if pu:                                                    # limewashed above a band of blue under the deck
        walls4(m, -hs - 0.03, hs + 0.03, -hs - 0.03, hs + 0.03, -1.9, -0.45, "white")
        ring4(m, hs + 0.07, hs - 0.02, -2.2, -1.9, "water")
        ring4(m, hs + 0.14, hs - 0.02, -0.45, -0.12, "white")
    else:
        ring4(m, hs + 0.13, hs - 0.02, -0.45, -0.14, "stone_dk")
        ring4(m, hs + 0.08, hs - 0.02, -5.4, -5.15, "stone_dk")
    for face in (FRONT, BACK, LEFT, RIGHT):
        for al in ((-2.5, 2.5) if not pu else (-3.2, 0.0, 3.2)):
            if pu:
                decal(m, _on(face, al, -3.6, 0.0, hs), 0.3, 1.3, face, "dark", 0.04)
            else:
                decal(m, _on(face, al, -2.9, 0.0, hs), 1.1, 1.55, face, "arch", 0.04)
    wreg = "white" if pu else "stone"
    ring4(m, hs, hs - th, 0.0, sill, wreg)
    gap = (2 * hs - nm * mw) / (nm - 1)
    for k in range(nm):
        a0 = -hs + k * (mw + gap)
        corner = k in (0, nm - 1)
        for sz in (-1, 1):
            z0, z1 = (hs - (mw if corner else th), hs) if sz > 0 else (-hs, -hs + (mw if corner else th))
            merlon(m, a0, a0 + mw, z0, z1, sill, mh, "step" if pu and not corner else "flat", wreg, "white" if pu else "stone_dk")
            if not corner:
                x0, x1 = (hs - th, hs) if sz > 0 else (-hs, -hs + th)
                merlon(m, x0, x1, a0, a0 + mw, sill, mh, "step" if pu else "flat", wreg, "white" if pu else "stone_dk")


def tower_rd(m, R=5.9, style="gr"):
    """A round wall tower: a drum drawing in a little to its top, a string course, loopholes; the Greeks' with merlons, the Gauls'
    of rough stone laced with timber under a breastwork of planks."""
    ce = style == "ce"
    reg = "stone_rough" if ce else "stone"
    n, th, sill = 16, 0.7, 0.6
    D = TW_DEEP
    for k in range(n):                                        # the drum's faces, the stone laid by the metre in level courses
        t0, t1 = math.tau * k / n, math.tau * (k + 1) / n
        rb = R + 0.5
        fill(m, [(rb * math.cos(t0), -D, rb * math.sin(t0)), (rb * math.cos(t1), -D, rb * math.sin(t1)),
                 (R * math.cos(t1), -0.5, R * math.sin(t1)), (R * math.cos(t0), -0.5, R * math.sin(t0))], reg, out=(0, -D / 2, 0))
        wall(m, (R * math.cos(t0), R * math.sin(t0)), (R * math.cos(t1), R * math.sin(t1)), -0.1, 0.0, reg, (0, 0, 0))
    lathe(m, (0, -D, 0), [(R, D - 0.5), (R + 0.14, D - 0.45), (R + 0.14, D - 0.16), (R, D - 0.1)], n, "wood_dk" if ce else "stone_dk", rep=n)
    fill(m, [((R - th + 0.05) * math.cos(math.tau * k / n), -0.01, (R - th + 0.05) * math.sin(math.tau * k / n)) for k in range(n)], "stone",
         out=(0, -5, 0), size=(3.0, 3.0))
    if ce:
        lathe(m, (0, 0, 0), [(R, 0.0), (R, 1.35), (R - 0.22, 1.35), (R - 0.22, 0.0)], n, "wood", rep=8)
        for k in range(n):
            a = math.tau * (k + 0.5) / n
            m.bar((math.cos(a) * (R - 0.1), -0.1, math.sin(a) * (R - 0.1)), (math.cos(a) * (R - 0.1), 1.6, math.sin(a) * (R - 0.1)), 0.2, "wood_dk", sides=4)
        for j, y in enumerate((-1.6, -3.2, -4.8)):            # the beam ends of the lacing
            for k in range(n):
                a = math.tau * (k + 0.5 * (j % 2)) / n
                rr = R + 0.5 * (-y / D)
                decal(m, (math.cos(a) * rr, y, math.sin(a) * rr), 0.3, 0.3, (math.cos(a), math.sin(a)), "wood_dk", 0.05)
        return
    for k in range(n):                                        # the breast wall
        t0, t1 = math.tau * k / n, math.tau * (k + 1) / n
        ri = R - th
        wall(m, (R * math.cos(t0), R * math.sin(t0)), (R * math.cos(t1), R * math.sin(t1)), 0.0, sill, reg, (0, 0, 0))
        wall(m, (ri * math.cos(t0), ri * math.sin(t0)), (ri * math.cos(t1), ri * math.sin(t1)), 0.0, sill, reg, (R * 3 * math.cos(t0), 0, R * 3 * math.sin(t0)))
        fill(m, [(R * math.cos(t0), sill, R * math.sin(t0)), (R * math.cos(t1), sill, R * math.sin(t1)),
                 (ri * math.cos(t1), sill, ri * math.sin(t1)), (ri * math.cos(t0), sill, ri * math.sin(t0))], reg, out=(0, -5, 0))
    mer = M()
    merlon(mer, R - th - 0.02, R - 0.04, -0.62, 0.62, sill, 1.3, "flat", reg, "stone_dk")
    nm = 12
    for k in range(nm):
        put(m, mer, (0, 0, 0), yaw=math.tau * k / nm)
    for k in range(6):
        a = math.tau * (k + 0.5) / 6
        rr = R + 0.5 * 2.8 / D
        decal(m, (math.cos(a) * rr, -2.8, math.sin(a) * rr), 0.3, 1.3, (math.cos(a), math.sin(a)), "dark", 0.05)


def arch_front(m, hw, spring, rise, zf, ytop, ring=0.6, reg="stone", vregs=("stone", "stone_dk"), nv=13, key="stone_dk"):
    """A gate's arch on the plane z = -zf: a segmental arch over the opening 2 hw wide springing at `spring` and rising `rise`,
    its ring of voussoirs a little proud, the spandrels filled up to ytop, the soffit back to the wall's face (z 0)."""
    R = (hw * hw + rise * rise) / (2 * rise)
    cy = spring + rise - R
    a0 = math.asin(min(1.0, hw / R))

    def pt(t, r):
        return (r * math.sin(t), cy + r * math.cos(t))
    zv = -zf - 0.06
    for k in range(nv):
        t0, t1 = -a0 + 2 * a0 * k / nv, -a0 + 2 * a0 * (k + 1) / nv
        i0, i1, e0, e1 = pt(t0, R), pt(t1, R), pt(t0, R + ring), pt(t1, R + ring)
        fill(m, [(i0[0], i0[1], zv), (i1[0], i1[1], zv), (e1[0], e1[1], zv), (e0[0], e0[1], zv)], vregs[k % len(vregs)], out=(0, cy + R, 3.0))
        fill(m, [(i0[0], i0[1], zv), (i1[0], i1[1], zv), (i1[0], i1[1], 0.0), (i0[0], i0[1], 0.0)], reg, out=(i0[0], i0[1] + 3.0, zv / 2))
        fill(m, [(e0[0], e0[1], -zf), (e1[0], e1[1], -zf), (e1[0], ytop, -zf), (e0[0], ytop, -zf)], reg, out=(0, ytop, 3.0))
    if key:
        box(m, -0.42, 0.42, spring + rise - 0.05, spring + rise + ring + 0.22, -zf - 0.2, -zf, key)


def gate_ro(m):                 # a Roman gate front: an arch between engaged columns on pedestals, a cornice, the attic and its tablet
    hw, top = 4.0, 6.9
    for sx in (-1, 1):
        box(m, min(sx * hw, sx * (hw + 1.35)), max(sx * hw, sx * (hw + 1.35)), -SKIRT, 5.6, -0.5, 0.0, "stone")
        box(m, sx * (hw + 0.68) - 0.55, sx * (hw + 0.68) + 0.55, -SKIRT, 0.9, -1.2, -0.5, "stone_dk")
        column(m, sx * (hw + 0.68), -0.85, 0.9, 4.3, r=0.34, reg="render")
        box(m, sx * (hw + 0.68) - 0.5, sx * (hw + 0.68) + 0.5, 5.2, 5.6, -1.25, -0.5, "render")
    arch_front(m, hw, 2.6, 2.0, 0.38, 5.6)
    box(m, -hw - 1.5, hw + 1.5, 5.6, 5.95, -0.72, 0.0, "render")
    box(m, -hw - 1.35, hw + 1.35, 5.95, top, -0.5, 0.0, "stone")
    decal(m, (0.0, 6.42, -0.5), 3.8, 0.62, FRONT, "render", 0.05)
    box(m, -hw - 1.45, hw + 1.45, top - 0.14, top, -0.6, 0.0, "stone_dk")


def gate_gr(m):                 # a Greek gate front: the jambs corbelled in under one great lintel, the relieving triangle over it
    hw, top = 4.0, 6.9
    for sx in (-1, 1):
        box(m, min(sx * hw, sx * (hw + 1.4)), max(sx * hw, sx * (hw + 1.4)), -SKIRT, top - 0.2, -0.45, 0.0, "stone")
        for k in range(4):
            xa, xb = sx * (hw - 0.35 * (k + 1)), sx * (hw - 0.35 * k)
            box(m, min(xa, xb), max(xa, xb), 2.8 + 0.45 * k, 4.6, -0.45, 0.0, "stone")
    box(m, -hw - 0.9, hw + 0.9, 4.6, 5.5, -0.58, 0.0, "white")
    box(m, -hw, hw, 5.5, top - 0.2, -0.45, 0.0, "stone")
    fill(m, [(-1.7, 5.5, -0.47), (1.7, 5.5, -0.47), (0.0, 6.55, -0.47)], "dark", out=(0, 6.0, 3.0))
    box(m, -hw - 1.5, hw + 1.5, top - 0.2, top, -0.56, 0.0, "stone_dk")
    for sx in (-1, 1):                                                                        # a bronze shield hung on each pier
        sh = M()
        lathe(sh, (0, 0, 0), [(0.62, 0.0), (0.55, 0.1), (0.0, 0.2)], 10, "bronze")
        put(m, sh, (sx * (hw + 0.7), 3.9, -0.45), roll=-math.pi / 2)


def gate_pu(m):                 # a Punic gate front: a plain arch, the wall limewashed above a blue band, a gorge cornice, the disc of the sun
    hw, top = 4.0, 6.9
    for sx in (-1, 1):
        box(m, min(sx * hw, sx * (hw + 1.35)), max(sx * hw, sx * (hw + 1.35)), -SKIRT, 5.3, -0.48, 0.0, "stone")
    arch_front(m, hw, 1.9, 2.8, 0.38, 5.3, ring=0.55, vregs=("stone", "white"), key=None)
    box(m, -hw - 1.4, hw + 1.4, 5.3, 5.55, -0.52, 0.0, "water")
    box(m, -hw - 1.35, hw + 1.35, 5.55, 6.4, -0.46, 0.0, "white")
    x0, x1 = -hw - 1.35, hw + 1.35
    fill(m, [(x0, 6.4, -0.46), (x1, 6.4, -0.46), (x1 + 0.3, top, -0.95), (x0 - 0.3, top, -0.95)], "white", out=(0, 6.0, 3.0))   # the gorge
    fill(m, [(x0 - 0.3, top, -0.95), (x1 + 0.3, top, -0.95), (x1 + 0.3, top, 0.0), (x0 - 0.3, top, 0.0)], "white", out=(0, 0.0, -0.4))
    for sx in (-1, 1):
        xe = x1 if sx > 0 else x0
        fill(m, [(xe, 6.4, -0.46), (xe + sx * 0.3, top, -0.95), (xe + sx * 0.3, top, 0.0), (xe, 6.4, 0.0)], "white", out=(0, 6.6, -0.4))
    sun = M()
    lathe(sun, (0, 0, 0), [(0.5, 0.0), (0.46, 0.07), (0.0, 0.1)], 12, "gold")
    put(m, sun, (0.0, 5.98, -0.46), roll=-math.pi / 2)


def gate_ce(m):                 # a Gallic gate front: rough stone laced with timber, the opening framed in great posts under a beam and a breastwork of planks
    hw, top = 4.0, 6.9
    for sx in (-1, 1):
        box(m, min(sx * hw, sx * (hw + 1.4)), max(sx * hw, sx * (hw + 1.4)), -SKIRT, 5.0, -0.4, 0.0, "stone_rough")
        for j, y in enumerate((1.0, 2.3, 3.6)):
            for i in range(2):
                decal(m, (sx * (hw + 0.4 + 0.6 * i + 0.3 * (j % 2)), y, -0.4), 0.3, 0.3, FRONT, "wood_dk", 0.05)
        m.bar((sx * (hw - 0.3), -SKIRT, -0.5), (sx * (hw - 0.3), 5.0, -0.5), 0.6, "wood_dk", sides=6)
        m.bar((sx * (hw - 0.3), 3.3, -0.5), (sx * (hw - 1.9), 4.75, -0.5), 0.3, "wood_dk", sides=4)
    box(m, -hw - 1.5, hw + 1.5, 4.6, 5.15, -0.8, 0.0, "wood_dk")
    box(m, -hw - 1.4, hw + 1.4, 5.15, top, -0.3, 0.0, "wood_grey")
    for y in (5.5, 6.5):
        box(m, -hw - 1.45, hw + 1.45, y, y + 0.16, -0.38, -0.3, "wood_dk")
    for k in range(5):                                                                        # shields hung along the breastwork
        sh = M()
        lathe(sh, (0, 0, 0), [(0.5, 0.0), (0.44, 0.08), (0.12, 0.12), (0.0, 0.2)], 8, ("clay", "bronze", "white")[k % 3])
        put(m, sh, (-3.6 + 1.8 * k, 6.05, -0.38), roll=-math.pi / 2)


def gate_pal(m):                # a palisade's gate front: great posts sharpened at the top, two beams across, planks between them, raking braces
    hw = 4.0
    for sx in (-1, 1):
        for x, h, t in ((hw + 0.75, 7.7, 0.75), (hw - 0.05, 6.9, 0.6)):
            m.bar((sx * x, -SKIRT, -0.3), (sx * x, h, -0.3), t, "wood", sides=7)
            lathe(m, (sx * x, h, -0.3), [(t * 0.5, 0.0), (0.0, 0.7)], 7, "wood")
        m.bar((sx * (hw - 0.1), 3.4, -0.35), (sx * (hw - 1.8), 4.8, -0.35), 0.3, "wood_dk", sides=4)
    box(m, -hw - 1.3, hw + 1.3, 4.6, 5.1, -0.65, -0.05, "wood_dk")
    box(m, -hw - 1.3, hw + 1.3, 6.2, 6.6, -0.6, -0.05, "wood_dk")
    box(m, -hw + 0.2, hw - 0.2, 5.1, 6.2, -0.4, -0.2, "wood")
    for k in range(9):
        x = -3.4 + 0.85 * k
        lathe(m, (x, 6.6, -0.32), [(0.16, 0.0), (0.16, 0.5), (0.0, 0.95)], 5, "wood")


def _pv_wall(style, walk=7.0, sq=True, gate=None):
    """A preview only (SC_PREVIEW=1; never packed for the game): a stretch of wall 10 m thick with its gate front between two towers."""
    def f(m):
        box(m, -24, 24, -SKIRT, walk, 0.0, 10.0, "stone" if style != "pal" else "wood")
        decal(m, (0.0, 2.3 * walk / 7, 0.0), 8.0, 4.6 * walk / 7, FRONT, "door", 0.03)
        g = M()
        gate(g)
        put(m, g, (0, 0, 0))
        for sx in (-1, 1):
            t = M()
            if sq:
                tower_sq(t, hs=5.2, style=style)
            else:
                tower_rd(t, R=5.2, style=style)
            put(m, t, (sx * 10.0, walk, 4.0))
    return f


PIECES_MORE = {
    "house_gable_l": b_house_gable_l, "governor": b_governor, "church": b_church, "tavern": b_tavern, "shop": b_shop, "store": b_store,
    "warehouse": b_warehouse, "chandler": b_chandler, "shack": b_shack, "leanto": b_leanto, "magazine": b_magazine, "lowwall": b_lowwall,
    "stakes": b_stakes, "stall": b_stall, "well": b_well, "cart": b_cart, "barrels": b_barrels, "crates": b_crates, "pier": b_pier,
    "fort_garita": b_fort_garita, "fort_gate": b_fort_gate, "fort_flag": b_fort_flag,
    "rk_a": b_rk_a, "rk_b": b_rk_b, "rk_c": b_rk_c,
    "tw_sq_ro": lambda m: tower_sq(m, style="ro"), "tw_sq_pu": lambda m: tower_sq(m, style="pu"),
    "tw_rd_gr": lambda m: tower_rd(m, style="gr"), "tw_rd_ce": lambda m: tower_rd(m, style="ce"),
    "gt_ro": gate_ro, "gt_gr": gate_gr, "gt_pu": gate_pu, "gt_ce": gate_ce, "gt_pal": gate_pal,
    "cv_chapel": b_cv_chapel, "cv_church": b_cv_church, "cv_cathedral": b_cv_cathedral, "cv_twin_cathedral": b_cv_twin_cathedral,
    "cv_mansion": b_cv_mansion, "lm_bast_wall": b_lm_bast_wall, "lm_baluarte": b_lm_baluarte,
    "lm_fuerza": b_lm_fuerza, "lm_san_marcos": b_lm_san_marcos, "cv_fort": b_cv_fort, "lm_harbour_fort": _turned(b_lm_harbour_fort),
    "lm_fort_charles": _turned(b_lm_fort_charles), "lm_ulua": b_lm_ulua, "lm_morro": _turned(b_lm_morro), "lm_morro_sj": _turned(b_lm_morro_sj),
    "lm_san_felipe": _turned(b_lm_san_felipe), "lm_rock_fort": b_lm_rock_fort, "lm_alcazar": b_lm_alcazar,
    "lm_gallows": b_lm_gallows, "lm_tavern": b_lm_tavern, "lm_careened": b_lm_careened, "cv_maya_pyramid": b_cv_maya_pyramid,
    "cv_itza_temple": b_cv_itza_temple,
}


PIECES = {
    "house_hip_s": b_house_hip_s, "house_hip_m": b_house_hip_m, "house_gable_s": b_house_gable_s, "house_gable_m": b_house_gable_m,
    "house_flat_s": b_house_flat_s, "house_flat_m": b_house_flat_m,
}
PIECES.update(PIECES_MORE)
if os.environ.get("SC_PREVIEW"):
    PIECES.update({"pv_ro": _pv_wall("ro", gate=gate_ro), "pv_pu": _pv_wall("pu", gate=gate_pu), "pv_gr": _pv_wall("gr", sq=False, gate=gate_gr),
                   "pv_ce": _pv_wall("ce", sq=False, gate=gate_ce)})
# Variants of a house (the view picks among `name`, `name.b`, `name.c` by a stable hash of the lot, so a street is not one house
# repeated): the same kind and deck height, another seed (the door's bay, cages or shutters, a balcony, a climber, the jars) and a
# little off the size.
VARIANTS = {
    "house_hip_s.b": lambda m: casa(m, 6.6, 7.2, 1, "hip", seed=103, rise=2.3, wall_h=3.7),
    "house_hip_s.c": lambda m: casa(m, 7.2, 6.8, 1, "hip", seed=104, rise=2.6, wall_h=4.0, along="z"),
    "house_hip_m.b": lambda m: casa(m, 9.0, 8.6, 2, "hip", seed=107, balc=False, rise=2.3),
    "house_hip_m.c": lambda m: casa(m, 8.6, 9.0, 2, "hip", seed=108, balc=True, rise=2.5, along="z"),
    "house_gable_s.b": lambda m: casa(m, 8.2, 6.0, 1, "gable", seed=111, rise=2.1, wall_h=3.6),
    "house_gable_s.c": lambda m: casa(m, 7.6, 6.4, 1, "gable", seed=112, rise=2.4, wall_h=4.0),
    "house_gable_m.b": lambda m: casa(m, 10.0, 7.0, 2, "gable", seed=114, balc=False, rise=2.3),
    "house_gable_m.c": lambda m: casa(m, 9.6, 7.4, 2, "gable", seed=115, balc=True, rise=2.1),
    "house_gable_l.b": lambda m: casa(m, 13.0, 7.8, 2, "gable", seed=131, balc=False, rise=2.3),
    "house_flat_s.b": lambda m: casa(m, 7.6, 6.4, 1, "flat", seed=121, wall_h=3.2),
    "house_flat_s.c": lambda m: casa(m, 7.2, 6.6, 1, "flat", seed=122, wall_h=3.2),
    "house_flat_m.b": lambda m: casa(m, 10.6, 7.8, 1, "flat", seed=125, wall_h=3.5),
    "house_flat_m.c": lambda m: casa(m, 10.2, 8.0, 1, "flat", seed=126, wall_h=3.5),
}
PIECES.update(VARIANTS)
PIECES.update(EN)
PIECES.update(FR)
PIECES.update(NL)
PIECES.update(PI)
PIECES.update(NATIVE)
PIECES.update(DRESS)
PIECES.update(RO)
PIECES.update(GR)
PIECES["lm_greek_temple"] = b_lm_greek_temple
PIECES.update(PU)
# the kit calls any long lot a "longhouse": in a city it is a row of shops (Roman), a stoa (Greek), a tall tenement (Punic)
PIECES.update({
    "ro_longhouse": lambda m: domus(m, 15.8, 6.4, 1, "gable", seed=1041, shops=True, wall_h=3.8),
    "ro_longhouse.b": lambda m: domus(m, 15.8, 6.4, 2, "hip", seed=1042, shops=True),
    "gr_longhouse": lambda m: domus(m, 15.8, 4.8, 1, "gable", seed=1241, porch=True, dado=None, wall_h=3.6),
    "gr_longhouse.b": lambda m: domus(m, 15.8, 6.4, 1, "hip", seed=1242, shops=True, dado=None, wall_h=3.6),
    "pu_longhouse": lambda m: punic(m, 15.6, 6.4, 3, seed=1441),
    "pu_longhouse.b": lambda m: punic(m, 15.6, 6.4, 2, seed=1442),
})
PIECES.update(CE)
PIECES.update({"lm_acropolis": b_lm_acropolis, "lm_byrsa": b_lm_byrsa, "lm_cothon": b_lm_cothon, "lm_euryalus": b_lm_euryalus})


# ---------------------------------------------------------------------------------------------------------------------------------
# plants (2026-11-16): model trees as a diorama's are made (a wire armature, clump foliage, flock), palms with cut-out fronds,
# tufts of static grass. Origin at the foot; a tree's `box` gives the view its crown's radius. Keys "pl_*".
DETAIL = 1.0   # 1.0 the full plant, 0.5 its light form (name + ".lo": a wood of many hundreds), 0.25 its far form (name + ".lo2":
               # a wood of thousands, about 40 triangles a tree: a three-sided trunk, three coarse lumps or six flat fronds)


def _far():
    return DETAIL < 0.5


def lump(m, ctr, rx, ry, rz, reg="canopy", seed=0, lat=4, lon=9, wob=0.11, under=0.55):
    """A lump of clump foliage: a low rough ball, shaded round (its corners' normals point from its middle), its underside
    drawn in to `under` of its height so it sits on its branch."""
    rng = np.random.default_rng(seed)
    c = Vector(ctr)
    if DETAIL < 1.0:
        lat, lon = 3, 6
    if _far():
        lat, lon = 3, 5
    if not hasattr(m, "nfix"):
        m.nfix = {}
    rings = []
    for a in range(lat + 1):
        th = math.pi * a / lat
        ring = []
        for b in range(lon):
            ph = 2 * math.pi * (b + 0.5 * (a % 2)) / lon
            k = 1.0 + rng.uniform(-wob, wob)
            y = math.cos(th)
            y = y if y > 0 else y * under
            ring.append(c + Vector((rx * math.sin(th) * math.cos(ph) * k, ry * y * k, rz * math.sin(th) * math.sin(ph) * k)))
        rings.append(ring)
    for a in range(lat):
        for b in range(lon):
            p = [rings[a][b], rings[a][(b + 1) % lon], rings[a + 1][(b + 1) % lon], rings[a + 1][b]]
            uv = C._win(rng, 0.5)
            ids = [m.v(q, reg, uv[k][0], uv[k][1]) for k, q in enumerate(p)]
            for q, idx in zip(p, ids):
                d = (q - c)
                m.nfix[idx] = Vector((d.x / rx, d.y / ry + 0.25, d.z / rz)).normalized()
            if _far() and a in (0, lat - 1):               # the far form closes its top and its underside with one triangle a side
                t = (ids[0], ids[2], ids[3]) if a == 0 else (ids[0], ids[1], ids[2])
                if (m.p[t[1]] - m.p[t[0]]).cross(m.p[t[2]] - m.p[t[0]]).dot(m.p[t[0]] + m.p[t[1]] + m.p[t[2]] - c * 3) < 0:
                    t = t[::-1]
                m.tri(*t)
                continue
            flip = (m.p[ids[1]] - m.p[ids[0]]).cross(m.p[ids[2]] - m.p[ids[0]]).dot(p[0] + p[2] - c * 2) < 0
            if flip:
                ids = ids[::-1]
            if a == 0:
                m.tri(ids[0], ids[2], ids[3]) if (p[0] - p[1]).length < 1e-4 else m.quad(*ids)
            else:
                m.quad(*ids)


def frond(m, base, az, length, rise=0.5, droop=0.9, width=1.0, reg="frond", seg=4, twist=0.0):
    """A palm frond from `base` toward the azimuth `az`: it rises, arches and droops; a strip folded a little along its midrib,
    the swatch's cut-out giving the leaflets."""
    b = Vector(base)
    d = Vector((math.cos(az), 0.0, math.sin(az)))
    s_ = Vector((-math.sin(az), 0.0, math.cos(az)))
    if DETAIL < 1.0:
        seg = 2
    flat = _far()
    pts = []
    for k in range(seg + 1):
        t = k / seg
        out = length * (t - 0.12 * t * t)
        up = length * (rise * math.sin(t * math.pi * 0.62) - droop * t * t * 0.55)
        pts.append(b + d * out + Vector((0, up, 0)))
    for k in range(seg):
        t0, t1 = k / seg, (k + 1) / seg
        w0 = width * (0.5 + 0.5 * math.sin(math.pi * min(t0 * 0.9 + 0.1, 1.0))) * 0.5
        w1 = width * (0.5 + 0.5 * math.sin(math.pi * min(t1 * 0.9 + 0.1, 1.0))) * 0.5
        sag0, sag1 = w0 * 0.3, w1 * 0.3
        if flat:                                             # the far form: one flat quad a segment, edge to edge
            a0, a1 = pts[k], pts[k + 1]
            m.quad(m.v(a0 - s_ * w0, reg, 0.0, t0), m.v(a0 + s_ * w0, reg, 1.0, t0), m.v(a1 + s_ * w1, reg, 1.0, t1), m.v(a1 - s_ * w1, reg, 0.0, t1))
            continue
        for sgn in (-1, 1):
            a0, a1 = pts[k], pts[k + 1]
            e0 = a0 + s_ * (sgn * w0) - Vector((0, sag0, 0))
            e1 = a1 + s_ * (sgn * w1) - Vector((0, sag1, 0))
            u_mid, u_edge = 0.5, (0.5 + 0.5 * sgn)
            ids = [m.v(a0, reg, u_mid, t0), m.v(e0, reg, u_edge, t0), m.v(e1, reg, u_edge, t1), m.v(a1, reg, u_mid, t1)]
            m.quad(*ids)


def cross_card(m, at, w, h, reg, n=2, yaw=0.0, lean=0.0):
    """Cut-out cards crossed on a spot (a tuft, a reed clump): n upright quads through one axis."""
    b = Vector(at)
    for k in range(n):
        a = yaw + math.pi * k / n
        r = Vector((math.cos(a), 0.0, math.sin(a))) * (w / 2)
        t = Vector((math.sin(a) * lean, 1.0, -math.cos(a) * lean)) * h
        ids = [m.v(b - r, reg, 0.0, 0.0), m.v(b + r, reg, 1.0, 0.0), m.v(b + r + t, reg, 1.0, 1.0), m.v(b - r + t, reg, 0.0, 1.0)]
        m.quad(*ids)


def b_pl_palm_a(m):             # a royal palm: a tall pale column swelling a little, a green crownshaft, a round head of fronds
    h = 9.0
    if _far():
        m.bar((0, -0.4, 0), (0.02, h, 0.0), 0.62, "palmbark", sides=3, w1=0.34)
    else:
        m.chain([(0, -0.4, 0), (0.03, 2.5, 0.0), (0.0, 5.5, 0.02), (0.02, h - 1.3, 0.0)], 0.62, "palmbark", sides=7, w1=0.4)
        m.bar((0.02, h - 1.3, 0.0), (0.02, h, 0.0), 0.4, "canopy", sides=7, w1=0.26)
    rng = np.random.default_rng(3)
    nf = 11 if DETAIL >= 1.0 else (6 if _far() else 7)
    for k in range(nf):
        az = 2 * math.pi * k / nf + rng.uniform(-0.15, 0.15)
        frond(m, (0.02, h - 0.1, 0.0), az, rng.uniform(3.6, 4.4), rise=(0.75 if k % 3 == 0 else 0.42), droop=rng.uniform(0.7, 1.1), width=1.3 if not _far() else 1.7)
    if not _far():
        frond(m, (0.02, h, 0.0), 0.4, 2.6, rise=1.5, droop=0.2, width=0.9)


def b_pl_palm_b(m):             # a coconut palm: a slim grey trunk leaning and curving up, long drooping fronds, a cluster of nuts
    pts = [(0, -0.4, 0), (0.5, 2.0, 0.1), (1.2, 4.2, 0.25), (1.6, 6.3, 0.3), (1.75, 8.0, 0.3)]
    if _far():
        m.chain([pts[0], pts[2], pts[4]], 0.5, "palmbark", sides=3, w1=0.3)
    else:
        m.chain(pts, 0.5, "palmbark", sides=6, w1=0.3)
    top = pts[-1]
    rng = np.random.default_rng(5)
    nf = 10 if DETAIL >= 1.0 else (6 if _far() else 7)
    for k in range(nf):
        az = 2 * math.pi * k / nf + rng.uniform(-0.2, 0.2)
        frond(m, top, az, rng.uniform(3.8, 4.8), rise=(0.6 if k % 2 == 0 else 0.3), droop=rng.uniform(1.0, 1.5), width=1.25 if not _far() else 1.65)
    for k in range(0 if _far() else 4):
        a = 2 * math.pi * k / 4 + 0.4
        lump(m, (top[0] + 0.3 * math.cos(a), top[1] - 0.45, top[2] + 0.3 * math.sin(a)), 0.2, 0.22, 0.2, "wood_dk", seed=k, lat=2, lon=5, wob=0.05, under=1.0)


def b_pl_palm_c(m):             # a young palm or palmetto: a short stout stem, a spray of fronds from the ground up
    m.bar((0, -0.3, 0), (0.05, 1.3, 0.0), 0.55, "palmbark", sides=3 if _far() else 6, w1=0.4)
    rng = np.random.default_rng(7)
    nf = 6 if _far() else 9
    for k in range(nf):
        az = 2 * math.pi * k / nf + rng.uniform(-0.2, 0.2)
        frond(m, (0.05, 1.3, 0.0), az, rng.uniform(2.0, 2.8), rise=(0.9 if k % 2 == 0 else 0.5), droop=rng.uniform(0.5, 0.9), width=1.0 if not _far() else 1.3)


def _tree(m, seed, h, trunk_r, crowns, reg="canopy", lean=0.0, roots=0, bark="bark"):
    """A broadleaf on a wire armature: a trunk, a limb to each crown lump, the lumps (x, y, z, rx, ry, rz)."""
    rng = np.random.default_rng(seed)
    fork = h * 0.42
    if _far():                                  # the far form: a three-sided bole run up into the crown, three lumps grown to fill it
        if len(crowns) > 3:
            crowns = [crowns[0], crowns[1], crowns[-1]]
            crowns = [(x, y, z, rx * 1.22, ry * 1.15, rz * 1.22) for (x, y, z, rx, ry, rz) in crowns]
        top = min(c_[1] for c_ in crowns)
        m.bar((0, -0.4, 0), (lean, top, 0.0), trunk_r * 2.2, bark, sides=3, w1=trunk_r * 0.9)
        for k, (x, y, z, rx, ry, rz) in enumerate(crowns):
            lump(m, (x, y, z), rx, ry, rz, reg if k % 3 else (reg if reg != "canopy" else "canopy_dk"), seed=seed * 7 + k)
        return
    m.chain([(0, -0.4, 0), (lean * 0.4, fork * 0.6, 0.0), (lean, fork, 0.0)], trunk_r * 2, bark, sides=6, w1=trunk_r * 1.4)
    for k in range(roots):
        a = 2 * math.pi * k / roots + 0.3
        m.bar((math.cos(a) * trunk_r * 0.6, 1.3, math.sin(a) * trunk_r * 0.6), (math.cos(a) * trunk_r * 2.6, -0.3, math.sin(a) * trunk_r * 2.6), trunk_r * 0.9, bark,
              sides=4, w1=trunk_r * 0.35)
    for k, (x, y, z, rx, ry, rz) in enumerate(crowns):
        m.bar((lean, fork, 0.0), (x * 0.8, y - ry * 0.35, z * 0.8), trunk_r * 0.9, bark, sides=4, w1=trunk_r * 0.4)
        lump(m, (x, y, z), rx, ry, rz, reg if k % 3 else (reg if reg != "canopy" else "canopy_dk"), seed=seed * 7 + k)


def b_pl_broad_a(m):            # a ceiba: a stout buttressed trunk, level limbs, a broad flat-topped crown
    _tree(m, 11, 11.0, 0.55, [(-2.6, 8.6, 0.4, 2.6, 1.5, 2.4), (2.4, 9.0, -0.6, 2.8, 1.6, 2.6), (0.2, 9.8, 2.3, 2.5, 1.5, 2.4), (-0.3, 9.5, -2.5, 2.4, 1.4, 2.3),
                                (0.0, 10.4, 0.0, 2.6, 1.5, 2.6)], roots=5)


def b_pl_broad_b(m):            # a mango or sea grape: a short trunk, a dense round head
    _tree(m, 13, 7.0, 0.36, [(-1.3, 4.6, 0.3, 2.0, 1.7, 1.9), (1.4, 4.9, -0.4, 2.1, 1.8, 2.0), (0.1, 5.2, 1.5, 1.9, 1.6, 1.9), (0.0, 6.2, -0.2, 2.2, 1.8, 2.1)])


def b_pl_broad_c(m):            # a tall forest tree: a clean bole, a narrow head of three lumps
    _tree(m, 17, 12.0, 0.34, [(0.5, 8.6, 0.2, 1.9, 1.7, 1.8), (-0.6, 10.2, -0.3, 2.0, 1.8, 1.9), (0.2, 11.8, 0.3, 1.6, 1.6, 1.6)], lean=0.3)


def b_pl_bush_a(m):             # a bush: two low lumps
    lump(m, (-0.4, 0.75, 0.1), 1.0, 0.85, 0.95, "canopy", seed=21, under=0.9)
    lump(m, (0.55, 0.6, -0.2), 0.8, 0.7, 0.8, "canopy_dk", seed=22, under=0.9)


def b_pl_bush_b(m):             # a flowering shrub (hibiscus, bougainvillea gone wild)
    lump(m, (0.0, 0.8, 0.0), 1.05, 0.9, 1.0, "canopy", seed=25, under=0.9)
    lump(m, (0.5, 1.15, 0.3), 0.55, 0.45, 0.5, "bloom", seed=26, lat=2, lon=6, under=0.9)
    if not _far():
        lump(m, (-0.55, 1.0, -0.3), 0.5, 0.4, 0.5, "bloom", seed=27, lat=2, lon=6, under=0.9)


def b_pl_banana(m):             # a banana plant: a soft green stem, great torn leaves, one hanging
    m.bar((0, -0.3, 0), (0.05, 1.9, 0.0), 0.36, "canopy", sides=6, w1=0.2)
    rng = np.random.default_rng(31)
    for k in range(7):
        az = 2 * math.pi * k / 7 + rng.uniform(-0.2, 0.2)
        frond(m, (0.05, 1.8, 0.0), az, rng.uniform(1.9, 2.6), rise=(1.0 if k % 2 == 0 else 0.55), droop=rng.uniform(0.5, 1.1), width=1.15, reg="banana", seg=3)


def b_pl_agave(m):              # an agave: a rosette of stiff blue-green blades
    rng = np.random.default_rng(35)
    for k in range(11):
        az = 2 * math.pi * k / 11
        up = 0.9 if k % 2 == 0 else 0.45
        tip = (math.cos(az) * (1.1 - up * 0.5), up * 1.1 + 0.1, math.sin(az) * (1.1 - up * 0.5))
        m.bar((math.cos(az) * 0.12, 0.05, math.sin(az) * 0.12), tip, 0.26, "agave", sides=3, w1=0.02)


def b_pl_tuft_a(m):             # a tuft of static grass
    cross_card(m, (0, -0.03, 0), 0.9, 0.6, "blade", n=3)


def b_pl_tuft_b(m):             # a taller, leaning tuft
    cross_card(m, (0, -0.03, 0), 0.8, 0.9, "blade", n=2, yaw=0.5, lean=0.15)
    cross_card(m, (0.25, -0.03, 0.1), 0.6, 0.5, "blade", n=2, yaw=1.3)


def b_pl_reed(m):               # reeds at the water's edge
    cross_card(m, (0, -0.05, 0), 1.3, 1.9, "reed", n=3)
    cross_card(m, (0.5, -0.05, 0.3), 1.0, 1.5, "reed", n=2, yaw=0.7)


def b_pl_maize(m):              # a hill of maize (a field's rows are these)
    cross_card(m, (0, -0.03, 0), 1.1, 2.0, "maize", n=3)


def b_pl_fern(m):               # undergrowth in a wood: a low spray of fronds
    rng = np.random.default_rng(41)
    for k in range(7):
        az = 2 * math.pi * k / 7 + rng.uniform(-0.2, 0.2)
        frond(m, (0, 0.05, 0), az, rng.uniform(0.8, 1.2), rise=0.8, droop=0.9, width=0.5, seg=2)


def b_pl_pine(m):               # a stone pine (the Mediterranean's umbrella pine): a bare leaning trunk, a flat dark parasol
    _tree(m, 51, 11.0, 0.34, [(-1.7, 9.4, 0.2, 2.3, 1.0, 2.1), (1.8, 9.6, -0.3, 2.4, 1.0, 2.2), (0.1, 10.0, 1.6, 2.2, 1.0, 2.1), (0.0, 10.3, -1.2, 2.5, 1.1, 2.3)],
          reg="canopy_pine", lean=0.5)


def b_pl_cypress(m):            # a cypress: a dark spire
    if _far():
        m.bar((0, -0.4, 0), (0, 1.3, 0), 0.34, "bark", sides=3, w1=0.26)
        lathe(m, (0.0, 1.0, 0.0), [(0.0, 0.0), (1.0, 1.8), (0.75, 6.0), (0.0, 9.6)], 5, "canopy_pine", rep=3)
        return
    m.bar((0, -0.4, 0), (0, 1.3, 0), 0.34, "bark", sides=5, w1=0.26)
    lathe(m, (0.0, 1.0, 0.0), [(0.0, 0.0), (0.75, 0.5), (1.0, 2.0), (0.95, 4.2), (0.7, 6.4), (0.4, 8.2), (0.0, 9.6)], 8 if DETAIL >= 1.0 else 6, "canopy_pine", rep=3)


def b_pl_olive(m):              # an olive: a twisted grey trunk forked low, a silver-green head
    _tree(m, 71, 5.0, 0.4, [(-1.2, 3.2, 0.2, 1.7, 1.2, 1.6), (1.3, 3.5, -0.3, 1.8, 1.3, 1.7), (0.1, 4.0, 1.0, 1.6, 1.2, 1.5), (0.0, 4.3, -0.6, 1.5, 1.1, 1.5)],
          reg="canopy_olive", lean=0.35)


def b_pl_oak(m):                # an oak or plane: a thick trunk, a wide rounded head
    _tree(m, 81, 9.0, 0.48, [(-2.0, 6.0, 0.3, 2.4, 1.9, 2.3), (2.1, 6.3, -0.5, 2.5, 2.0, 2.4), (0.2, 6.8, 2.0, 2.3, 1.9, 2.2), (-0.2, 6.6, -2.1, 2.2, 1.8, 2.2),
                               (0.0, 8.0, 0.0, 2.7, 2.0, 2.6)], reg="canopy_dk")


def _lo(fn, detail=0.5):
    def g(m):
        global DETAIL
        DETAIL = detail
        try:
            fn(m)
        finally:
            DETAIL = 1.0
    return g


PLANTS = {
    "pl_palm_a": b_pl_palm_a, "pl_palm_b": b_pl_palm_b, "pl_palm_c": b_pl_palm_c, "pl_broad_a": b_pl_broad_a, "pl_broad_b": b_pl_broad_b,
    "pl_broad_c": b_pl_broad_c, "pl_bush_a": b_pl_bush_a, "pl_bush_b": b_pl_bush_b, "pl_banana": b_pl_banana, "pl_agave": b_pl_agave,
    "pl_tuft_a": b_pl_tuft_a, "pl_tuft_b": b_pl_tuft_b, "pl_reed": b_pl_reed, "pl_maize": b_pl_maize, "pl_fern": b_pl_fern,
    "pl_pine": b_pl_pine, "pl_cypress": b_pl_cypress, "pl_olive": b_pl_olive, "pl_oak": b_pl_oak,
}
# the trees' light forms (fewer fronds and segments, coarser lumps: about a third of the triangles)
PLANTS.update({k + ".lo": _lo(v) for k, v in list(PLANTS.items()) if k in ("pl_palm_a", "pl_palm_b", "pl_palm_c", "pl_broad_a", "pl_broad_b", "pl_broad_c",
                                                                           "pl_banana", "pl_pine", "pl_cypress", "pl_olive", "pl_oak", "pl_bush_a", "pl_bush_b")})
# their far forms (2026-11-16: a wooded field of 2,500 trees was 679k triangles a pass in light forms)
PLANTS.update({k + ".lo2": _lo(v, 0.25) for k, v in list(PLANTS.items()) if k in ("pl_palm_a", "pl_palm_b", "pl_palm_c", "pl_broad_a", "pl_broad_b", "pl_broad_c",
                                                                                  "pl_pine", "pl_cypress", "pl_olive", "pl_oak", "pl_bush_a", "pl_bush_b")})
PIECES.update(PLANTS)


# ---------------------------------------------------------------------------------------------------------------------------------
def paint_atlas(path):
    """The swatches, painted as a miniature is: a base coat, a dark wash in the joints, a dry-brushed highlight on the edges. In a
    swatch's array the row 0 is its top (v = 1)."""
    S = SW
    rng = np.random.default_rng(11)
    img = np.zeros((S * RWS, S * COLS, 4), np.float32)
    img[..., 3] = 1.0
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / float(S)

    def noise(scale, seed):
        """Smooth value noise, 0..1: a coarse random grid drawn up to the swatch."""
        r = np.random.default_rng(seed)
        g = r.uniform(0, 1, (scale + 2, scale + 2)).astype(np.float32)
        fx, fy = xx * scale, yy * scale
        ix, iy = np.floor(fx).astype(int), np.floor(fy).astype(int)
        tx, ty = fx - ix, fy - iy
        tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
        return (g[iy, ix] * (1 - tx) + g[iy, ix + 1] * tx) * (1 - ty) + (g[iy + 1, ix] * (1 - tx) + g[iy + 1, ix + 1] * tx) * ty

    def grain(amp, seed):
        return np.random.default_rng(seed).normal(0, amp, (S, S, 1)).astype(np.float32)

    def coat(col, blot=0.08, fine=0.02, seed=1, scale=5):
        a = np.empty((S, S, 3), np.float32)
        a[:] = col
        a *= (1.0 - blot + 2 * blot * noise(scale, seed))[..., None]
        a *= (1.0 - blot * 0.5 + blot * noise(scale * 3, seed + 1))[..., None]
        return a + grain(fine, seed + 2)

    def courses(col, rows, per_row, mortar, seed, jit=0.07, wash=0.55, round_=0.0, stagger=True):
        """Blocks in courses: each its own tone, the joints washed dark, the upper left edges dry-brushed."""
        r = np.random.default_rng(seed)
        a = np.empty((S, S, 3), np.float32)
        a[:] = mortar
        hrow = S / rows
        for j in range(rows):
            y0, y1 = int(round(j * hrow)), int(round((j + 1) * hrow))
            off = (0.5 if (j % 2 and stagger) else 0.0) + (r.uniform(-0.1, 0.1) if round_ else 0.0)
            wb = S / per_row
            for i in range(-1, per_row + 1):
                x0, x1 = int(round((i + off) * wb)), int(round((i + 1 + off) * wb))
                xa, xb = max(x0 + 1, 0), min(x1 - 1, S)
                if xb <= xa:
                    continue
                tone = np.array(col, np.float32) * (1.0 + r.uniform(-jit, jit)) + r.uniform(-jit, jit, 3) * 0.25
                a[y0 + 1:y1 - 1, xa:xb] = tone
                a[y0 + 1:y0 + 2, xa:xb] = tone * 1.12            # the lit top edge
                a[y1 - 2:y1 - 1, xa:xb] = tone * (1.0 - 0.22)     # the shade under it
                if xa == x0 + 1:
                    a[y0 + 1:y1 - 1, xa:xa + 1] = tone * 1.07
        a *= (0.94 + 0.12 * noise(6, seed + 9))[..., None]
        return a + grain(0.018, seed + 3)

    def planks(col, n, vert=False, seed=1, jit=0.07, seam=0.5):
        r = np.random.default_rng(seed)
        t = (xx if vert else yy)
        k = np.floor(t * n).astype(int)
        f = t * n - k
        tones = (1.0 + r.uniform(-jit, jit, n + 1)).astype(np.float32)
        a = np.empty((S, S, 3), np.float32)
        a[:] = col
        a *= tones[k][..., None]
        streak = noise(3, seed + 4) if False else None
        g = np.random.default_rng(seed + 5).normal(0, 1, (S, 1) if not vert else (1, S)).astype(np.float32)
        gr = (np.repeat(g, S, axis=1) if not vert else np.repeat(g, S, axis=0)) * 0.0
        a *= (1.0 + gr)[..., None]
        # the grain: fine streaks along the plank
        st = np.random.default_rng(seed + 6).normal(0, 0.035, (S, S)).astype(np.float32)
        st = (st + np.roll(st, 1, 1 if not vert else 0) + np.roll(st, 2, 1 if not vert else 0) + np.roll(st, 3, 1 if not vert else 0)) / 2.0
        a *= (1.0 + st)[..., None]
        a[f < 0.07] *= seam
        a[(f >= 0.07) & (f < 0.14)] *= 1.1
        return a

    def put(reg, arr, alpha=None):
        c, r = REG[reg] % COLS, REG[reg] // COLS
        # (v runs up a swatch, as the camp's atlas: a painting's top row is its v 1. Until 2026-11-16 the rows went in unturned and
        # every decal stood on its head: the arches' round heads were at the bottom.)
        img[r * S:(r + 1) * S, c * S:(c + 1) * S, :3] = np.clip(arr, 0, 1)[::-1]
        if alpha is not None:
            img[r * S:(r + 1) * S, c * S:(c + 1) * S, 3] = np.clip(alpha, 0, 1)[::-1]

    G = (0.85, 0.85, 0.85)   # the palette's parts are painted in this grey
    # --- the palette's parts
    pl = coat(G, blot=0.018, fine=0.012, seed=3, scale=7)
    put("plaster", pl)
    po = coat(G, blot=0.06, fine=0.015, seed=5, scale=5)
    patch = noise(3, 41) * 0.45 + noise(11, 42) * 0.3 + noise(23, 43) * 0.25 + 0.25 * np.clip((yy - 0.6) / 0.4, 0, 1)   # more low down
    po[patch > 0.72] = courses((0.62, 0.53, 0.44), 9, 6, (0.45, 0.38, 0.31), seed=6, jit=0.12, round_=1.0)[patch > 0.72]   # the render fallen from the rubble
    po[(patch > 0.69) & (patch <= 0.72)] *= 0.84
    put("plaster_old", po)
    # barrel tile: four pans across, three courses up (the swatch 1.2 m x 1.5 m), each tile a little off its neighbours' tone
    tl = np.empty((S, S, 3), np.float32)
    r_ = np.random.default_rng(8)
    cols_, rows_ = 4, 3
    cx = (xx * cols_) % 1.0
    cyl = np.sin(cx * math.pi)                                                            # a cover tile's back: bright on its crown
    tone = 0.62 + 0.38 * cyl
    ky = np.floor(yy * rows_).astype(int)
    fy = yy * rows_ - ky
    tones = (1.0 + r_.uniform(-0.1, 0.1, (rows_, cols_))).astype(np.float32)
    tl[:] = G
    tl *= (tone * tones[ky, np.floor(xx * cols_).astype(int)])[..., None]
    tl *= (1.0 - 0.38 * np.clip((0.14 - fy) / 0.14, 0, 1))[..., None]                        # the shade under the course above's lip
    tl *= (1.0 + 0.12 * np.clip((fy - 0.9) / 0.1, 0, 1))[..., None]                         # the course's own lip, low on it
    tl *= (0.93 + 0.14 * noise(7, 12))[..., None]
    put("tile", tl + grain(0.015, 13))
    tr = np.empty((S, S, 3), np.float32)
    tr[:] = G
    kk = (yy * 4) % 1.0
    tr *= (0.72 + 0.28 * np.sin(xx * math.pi))[..., None] * (1.0 - 0.35 * (kk > 0.88))[..., None] * (1.0 + 0.1 * (kk < 0.1))[..., None]
    put("tile_ridge", tr + grain(0.015, 14))
    put("shutter", (lambda a: a)(planks(G, 9, seed=15, jit=0.03, seam=0.55) * (1.0 - 0.25 * ((xx < 0.08) | (xx > 0.92) | (yy < 0.05) | (yy > 0.95)))[..., None]))
    aw = coat(G, blot=0.03, seed=17)
    aw[((xx * 5) % 1.0) < 0.5] *= 0.62
    aw *= (0.9 + 0.1 * np.cos(yy * math.pi * 6))[..., None]
    put("awning", aw)
    put("trim", coat((0.78, 0.78, 0.78), blot=0.02, fine=0.014, seed=19, scale=8))
    dp = planks(G, 6, vert=True, seed=23, jit=0.04, seam=0.6)
    # --- doors: two leaves of upright planks, iron straps and studs, a dark frame
    def door_of(a, strap, stud):
        a = a.copy()
        a[:, int(S * 0.49):int(S * 0.51)] *= 0.35
        for fyv in (0.16, 0.5, 0.84):
            y0 = int(S * fyv)
            a[y0 - 2:y0 + 2] = strap
            for fxv in np.linspace(0.08, 0.92, 9):
                a[y0 - 1:y0 + 1, int(S * fxv) - 1:int(S * fxv) + 1] = stud
        a[:, :3] *= 0.5
        a[:, -3:] *= 0.5
        a[:3] *= 0.5
        return a
    put("door_p", door_of(dp, (0.2, 0.2, 0.2), (0.5, 0.5, 0.5)))
    put("door", door_of(planks((0.36, 0.24, 0.14), 6, vert=True, seed=24, jit=0.08, seam=0.5), (0.1, 0.1, 0.11), (0.3, 0.3, 0.32)))
    # --- windows
    wn = np.empty((S, S, 3), np.float32)
    wn[:] = (0.07, 0.065, 0.075)
    wn += (0.05 * (1 - yy))[..., None] * np.array((0.6, 0.7, 1.0), np.float32)           # a little sky in the dark
    fr = (xx < 0.1) | (xx > 0.9) | (yy < 0.08) | (yy > 0.92)
    wn[fr] = planks((0.36, 0.25, 0.15), 3, seed=27)[fr]
    wn[(np.abs(xx - 0.5) < 0.035) & ~fr] = (0.30, 0.21, 0.13)
    wn[(np.abs(yy - 0.42) < 0.03) & ~fr] = (0.30, 0.21, 0.13)
    put("window", wn)
    gr = np.empty((S, S, 3), np.float32)
    gr[:] = (0.09, 0.08, 0.085)
    bars = ((xx * 7) % 1.0)
    turned = 0.5 + 0.5 * np.cos(yy * math.pi * 10)                                         # a turned spindle swells and narrows
    gr[np.abs(bars - 0.5) < (0.16 + 0.1 * turned)] = (0.40, 0.28, 0.16)
    gr[np.abs(bars - 0.5) < 0.07] = (0.52, 0.37, 0.22)
    rail = (yy < 0.09) | (yy > 0.91) | (np.abs(yy - 0.5) < 0.035)
    gr[rail] = (0.33, 0.23, 0.13)
    gr[(yy < 0.03)] = (0.46, 0.33, 0.2)
    put("grille", gr + grain(0.01, 29))
    put("dark", coat((0.075, 0.07, 0.075), blot=0.1, fine=0.004, seed=31))
    # --- stone, brick, earth
    put("stone", courses((0.80, 0.74, 0.60), 4, 3, (0.52, 0.47, 0.38), seed=33))
    put("stone_dk", courses((0.52, 0.49, 0.44), 4, 3, (0.30, 0.28, 0.25), seed=35))
    put("stone_rough", courses((0.68, 0.62, 0.50), 7, 5, (0.44, 0.39, 0.31), seed=37, jit=0.13, round_=1.0))
    put("coral", courses((0.84, 0.79, 0.66), 5, 4, (0.60, 0.55, 0.45), seed=39, jit=0.09, round_=1.0) * (0.9 + 0.2 * noise(14, 40))[..., None])
    rd = coat((0.87, 0.82, 0.69), blot=0.07, fine=0.014, seed=43, scale=4)
    # (no bared stone in it: laid in random windows, a patch of courses cut by a window's edge read as marks on the wall; a wall's
    # foot takes the coral swatch itself)
    rd *= (0.95 + 0.1 * noise(11, 44))[..., None]
    rd *= (1.0 - 0.16 * np.clip((noise(2, 47) - 0.55) / 0.3, 0, 1) * (0.4 + 0.6 * yy))[..., None]   # weather streaks, darker low down
    put("render", rd)
    rk = coat((0.47, 0.45, 0.41), blot=0.16, fine=0.03, seed=301, scale=4)
    crk = np.abs(noise(5, 302) - 0.5) + 0.35 * np.abs(noise(11, 303) - 0.5)
    rk[crk < 0.035] *= 0.55                                                               # cracks
    rk[(crk >= 0.035) & (crk < 0.06)] *= 1.14                                             # their lit lips
    rk *= (0.9 + 0.2 * noise(17, 304))[..., None]
    put("rock", rk)
    tf = coat((0.33, 0.43, 0.20), blot=0.14, fine=0.035, seed=311, scale=5)
    tf[noise(19, 312) > 0.7] *= np.array((1.12, 1.06, 0.8), np.float32)                   # dry tufts
    tf[noise(13, 313) < 0.22] *= 0.8
    put("turf", tf)
    put("brick", courses((0.56, 0.28, 0.21), 16, 8, (0.63, 0.56, 0.48), seed=49, jit=0.11))   # (darker 2026-11-16: Fort Charles read pink; 16 courses to 2 m)
    put("shingle", courses((0.44, 0.38, 0.31), 7, 9, (0.22, 0.19, 0.15), seed=331, jit=0.13))
    put("slate", courses((0.33, 0.36, 0.42), 7, 7, (0.17, 0.19, 0.23), seed=335, jit=0.1))
    ht = coat((0.87, 0.85, 0.78), blot=0.03, fine=0.012, seed=341, scale=6)
    tb = (0.24, 0.17, 0.11)
    fr_ = (xx < 0.035) | (xx > 0.965) | (np.abs(xx - 0.5) < 0.035) | (yy < 0.04) | (yy > 0.96) | (np.abs(yy - 0.5) < 0.03)
    fr_ |= (np.abs((xx - 0.035) / 0.465 - (yy - 0.5) / 0.46) < 0.07) & (xx < 0.5) & (yy > 0.5)     # a brace in the lower left panel
    fr_ |= (np.abs((0.965 - xx) / 0.465 - (yy - 0.5) / 0.46) < 0.07) & (xx > 0.5) & (yy > 0.5)     # and its fellow
    ht[fr_] = (np.array(tb, np.float32) * (0.85 + 0.3 * noise(9, 343))[..., None])[fr_]
    put("halftimber", ht)
    cm = np.empty((S, S, 3), np.float32)
    cm[:] = (0.10, 0.12, 0.15)
    cm += (0.06 * (1 - yy))[..., None] * np.array((0.6, 0.8, 1.0), np.float32)
    lat = (np.abs(((xx + yy) * 7) % 1.0 - 0.5) < 0.06) | (np.abs(((xx - yy) * 7) % 1.0 - 0.5) < 0.06)
    cm[lat] = (0.30, 0.31, 0.33)
    wf = (xx < 0.09) | (xx > 0.91) | (yy < 0.07) | (yy > 0.93) | (np.abs(xx - 0.5) < 0.04)
    cm[wf] = (0.88, 0.86, 0.80)
    put("casement", cm)
    put("adobe", courses((0.70, 0.56, 0.40), 5, 3, (0.56, 0.44, 0.31), seed=51, jit=0.05))
    put("cobble", courses((0.58, 0.55, 0.50), 8, 8, (0.34, 0.31, 0.27), seed=53, jit=0.14, round_=1.0))
    put("floor", courses((0.72, 0.45, 0.31), 5, 5, (0.50, 0.36, 0.27), seed=55, jit=0.07, stagger=False))
    put("azotea", coat((0.72, 0.63, 0.50), blot=0.03, fine=0.022, seed=57, scale=9))
    put("earth", coat((0.56, 0.46, 0.33), blot=0.04, fine=0.025, seed=59, scale=9))
    put("white", coat((0.93, 0.92, 0.87), blot=0.015, fine=0.01, seed=61, scale=7))
    # --- wood, iron, cloth
    put("wood", planks((0.55, 0.38, 0.23), 5, seed=63))
    put("wood_dk", planks((0.31, 0.21, 0.13), 4, seed=65))
    put("wood_grey", planks((0.52, 0.49, 0.44), 5, seed=67, jit=0.1))
    put("iron", coat((0.16, 0.16, 0.18), blot=0.1, fine=0.01, seed=69) * (0.85 + 0.35 * (1 - yy))[..., None])
    th = planks((0.68, 0.59, 0.36), 22, vert=True, seed=71, jit=0.16, seam=0.62)
    th *= (0.78 + 0.3 * ((yy * 4) % 1.0))[..., None]
    put("thatch", th)
    cv = coat((0.89, 0.85, 0.73), blot=0.04, fine=0.012, seed=73)
    cv *= (0.93 + 0.07 * np.cos(xx * math.pi * 8))[..., None]
    put("canvas", cv)
    put("rope", coat((0.66, 0.56, 0.38), blot=0.05, seed=75) * (0.85 + 0.2 * np.sin((xx + yy) * 60.0))[..., None])
    ck = planks((0.52, 0.36, 0.20), 9, vert=True, seed=77, jit=0.08, seam=0.6)
    for hh in (0.10, 0.30, 0.70, 0.90):
        ck[int(hh * S) - 3:int(hh * S) + 3] = (0.13, 0.12, 0.12)
    put("cask", ck)
    put("clay", coat((0.72, 0.42, 0.26), blot=0.06, seed=79) * (0.85 + 0.25 * (1 - yy))[..., None])
    put("sack", coat((0.72, 0.64, 0.46), blot=0.06, fine=0.03, seed=81))
    put("gold", coat((0.93, 0.72, 0.22), blot=0.05, seed=83))
    put("bronze", coat((0.52, 0.40, 0.20), blot=0.08, seed=85) * (0.8 + 0.4 * (1 - yy))[..., None])
    put("water", coat((0.18, 0.34, 0.40), blot=0.1, seed=87))
    # --- growing things: leaves as dabs, light on dark
    lf = np.empty((S, S, 3), np.float32)
    lf[:] = (0.13, 0.24, 0.10)
    n1, n2 = noise(18, 89), noise(26, 90)
    lf[n1 > 0.45] = (0.22, 0.40, 0.16)
    lf[(n1 > 0.62) & (n2 > 0.4)] = (0.36, 0.55, 0.22)
    put("vine", lf + grain(0.02, 91))
    bl = lf.copy()
    bl[n2 > 0.5] = (0.72, 0.16, 0.44)
    bl[(n2 > 0.66)] = (0.90, 0.34, 0.60)
    put("bloom", bl + grain(0.02, 93))
    # --- an arched opening in a stone surround (a portal, an arcade's bay)
    ar = courses((0.82, 0.77, 0.64), 6, 3, (0.56, 0.51, 0.42), seed=95)
    inside = (np.abs(xx - 0.5) < 0.36) & ((yy > 0.42) | (((xx - 0.5) / 0.36) ** 2 + ((0.42 - yy) / 0.34) ** 2 < 1.0))
    ar[inside] = (0.08, 0.07, 0.08)
    put("arch", ar)
    # --- plants. In a cut-out swatch the row 0 is the leaf's tip (v = 1) and the last row its stalk (v = 0).
    def dabs(c0, c1, c2, seed, dark=(0.10, 0.17, 0.08)):
        a = np.empty((S, S, 3), np.float32)
        a[:] = dark
        n1, n2, n3 = noise(38, seed), noise(57, seed + 1), noise(23, seed + 2)
        a[:] = np.array(c0, np.float32) * 0.8
        a[n1 > 0.40] = c0
        a[(n1 > 0.50) & (n2 > 0.42)] = c1
        a[(n2 > 0.64) & (n3 > 0.45)] = c2
        a[(n1 < 0.24) & (n3 < 0.5)] = dark
        return a * (0.92 + 0.16 * noise(6, seed + 3))[..., None] + grain(0.02, seed + 4)
    put("canopy", dabs((0.20, 0.38, 0.14), (0.30, 0.50, 0.18), (0.46, 0.62, 0.24), 201))
    put("canopy_dk", dabs((0.14, 0.30, 0.13), (0.20, 0.40, 0.16), (0.32, 0.50, 0.20), 211, dark=(0.07, 0.13, 0.07)))
    put("canopy_olive", dabs((0.25, 0.33, 0.23), (0.35, 0.43, 0.31), (0.50, 0.56, 0.42), 221, dark=(0.12, 0.16, 0.11)))   # (deeper 2026-11-16: in the field it read near white)
    pn = dabs((0.12, 0.27, 0.16), (0.17, 0.34, 0.19), (0.26, 0.44, 0.24), 231, dark=(0.06, 0.12, 0.08))
    pn *= (0.86 + 0.28 * np.abs(np.sin((xx + yy * 0.4) * 60.0)))[..., None]                 # needles lie one way
    put("canopy_pine", pn)
    w_ = 1.0 - yy                                                                          # 0 at the stalk, 1 at the tip
    ax = np.abs(xx - 0.5)
    half = 0.47 * np.clip(np.sin(math.pi * np.clip(w_ * 0.93 + 0.05, 0, 1)), 0, 1) ** 0.55
    leaflet = ((w_ * 17.0 + ax * 7.0) % 1.0) < 0.6
    al = ((ax < half) & leaflet) | (ax < 0.035)
    fr = np.empty((S, S, 3), np.float32)
    fr[:] = (0.20, 0.40, 0.14)
    fr *= (0.82 + 0.5 * ax / 0.5)[..., None] * (0.9 + 0.2 * w_)[..., None]
    fr[ax < 0.035] = (0.52, 0.56, 0.26)
    put("frond", fr + grain(0.015, 241), al.astype(np.float32))
    half = 0.44 * np.clip(np.sin(math.pi * np.clip(w_ * 0.9 + 0.08, 0, 1)), 0, 1) ** 0.7
    tear = (((w_ * 9.0 + ax * 1.5) % 1.0) < 0.07) & (ax > half * 0.45)
    al = ((ax < half) & ~tear) | ((ax < 0.04) & (w_ < 0.9))
    bn = np.empty((S, S, 3), np.float32)
    bn[:] = (0.34, 0.56, 0.20)
    bn *= (0.86 + 0.2 * (((w_ * 26.0 + ax * 4.0) % 1.0) < 0.5))[..., None]
    bn[ax < 0.04] = (0.62, 0.70, 0.34)
    put("banana", bn + grain(0.015, 243), al.astype(np.float32))

    def blades(seed, n, tall, wide, col0, col1, heads=None, wbase=0.03):
        r = np.random.default_rng(seed)
        a = np.empty((S, S, 3), np.float32)
        a[:] = col0
        al_ = np.zeros((S, S), np.float32)
        for _ in range(n):
            x0 = 0.5 + r.uniform(-0.1, 0.1)
            x1 = 0.5 + r.uniform(-wide, wide)
            h = r.uniform(tall * 0.6, tall)
            bend = r.uniform(-0.12, 0.12)
            wb = wbase * r.uniform(0.7, 1.2)
            t = np.clip(w_ / h, 0, 1)
            cx_ = x0 + (x1 - x0) * t + bend * np.sin(t * math.pi)
            mk = (np.abs(xx - cx_) < wb * (1.02 - t)) & (w_ < h)
            al_[mk] = 1.0
            tone = r.uniform(0.85, 1.15)
            a[mk] = (np.array(col0, np.float32) * (1 - t[mk])[..., None] + np.array(col1, np.float32) * t[mk][..., None]) * tone
            if heads is not None and r.uniform() < 0.6:
                hd = ((xx - x1 - bend * 0.0) / 0.022) ** 2 + ((w_ - h) / 0.07) ** 2 < 1.0
                al_[hd] = 1.0
                a[hd] = heads
        return a + grain(0.012, seed + 1), al_
    put("blade", *blades(251, 13, 0.95, 0.42, (0.22, 0.40, 0.14), (0.56, 0.62, 0.26)))
    put("reed", *blades(261, 9, 0.98, 0.3, (0.30, 0.42, 0.18), (0.62, 0.60, 0.30), heads=(0.40, 0.27, 0.14), wbase=0.02))
    put("maize", *blades(271, 7, 0.98, 0.46, (0.30, 0.48, 0.16), (0.50, 0.62, 0.22), heads=(0.80, 0.70, 0.36), wbase=0.05))
    bk = planks((0.36, 0.31, 0.25), 14, vert=True, seed=281, jit=0.14, seam=0.6)
    put("bark", bk * (0.9 + 0.2 * noise(9, 282))[..., None])
    pb = coat((0.52, 0.47, 0.38), blot=0.06, seed=291)
    pb *= (0.80 + 0.2 * (((yy * 14.0) % 1.0) > 0.18))[..., None]                                # the scars of fallen fronds, ring on ring
    put("palmbark", pb)
    ag = np.empty((S, S, 3), np.float32)
    ag[:] = (0.34, 0.50, 0.42)
    ag *= (0.8 + 0.3 * (1.0 - yy))[..., None] * (0.9 + 0.2 * np.abs(xx - 0.5) / 0.5)[..., None]
    put("agave", ag + grain(0.012, 295))
    im = bpy.data.images.new("town3d", S * COLS, S * RWS, alpha=True)
    im.colorspace_settings.name = "Non-Color"
    im.pixels[:] = img[::-1].ravel()
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()


def export(key, out):
    m = M()
    PIECES[key](m)
    nrm, ao = m.finish()
    for i, nv in getattr(m, "nfix", {}).items():
        nrm[i] = nv
    V, Nn, UV, Cc, A = [], [], [], [], []
    lo, hi = Vector((1e9, 1e9, 1e9)), Vector((-1e9, -1e9, -1e9))
    for i, p in enumerate(m.p):
        V += [round(p.x, 3), round(p.y, 3), round(p.z, 3)]
        Nn += [round(nrm[i].x, 3), round(nrm[i].y, 3), round(nrm[i].z, 3)]
        UV += [round(m.uv[i][0], 4), round(m.uv[i][1], 4)]
        Cc.append(m.mk[i])
        ground = 0.74 + 0.26 * clamp(p.y / 0.6, 0, 1)   # the foot of a thing sits in its own shade
        A.append(round((0.5 + 0.5 * ao[i]) * ground, 3))
        for a in range(3):
            lo[a], hi[a] = min(lo[a], p[a]), max(hi[a], p[a])
    I = []
    for a, b, c in m.f:
        I += [a, c, b]   # (Godot winds front faces clockwise)
    info = {"name": key, "box": [round(q, 3) for q in (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)], "tris": len(I) // 3, "verts": len(V) // 3,
            "v": V, "n": Nn, "uv": UV, "c": Cc, "ao": A, "i": I}
    with open(os.path.join(out, key + ".json"), "w") as f:
        json.dump(info, f, separators=(",", ":"))
    return info


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = os.path.join(HERE, "_frames_town")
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
    paint_atlas(os.path.join(out, "town3d_albedo.png"))
    tot = 0
    for k in only:
        info = export(k, out)
        tot += info["tris"]
        print("TOWN3D %s tris=%d verts=%d box=%s" % (k, info["tris"], info["verts"], info["box"]))
    print("TOWN3D total tris=%d" % tot)


if __name__ == "__main__":
    main()
