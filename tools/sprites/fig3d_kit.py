"""The 3D figures' kit (2026-11-19; docs/design/art_pipeline.md "3D figures: the kit"): hand-modelled low-poly miniatures for the game's
rigid-bone MultiMesh path, written as geometry in the armature's rest space (+X forward, +Y left, Z up, feet at 0, metres), a part per
slot (a bone of the humanoid rig, or a slot of the figure's own: the musket, the bayonet). No Blender in the geometry half of this file
(plain tuples and math); the pose half (`pose`) uses mathutils and is called by export_fig3d.py with the rig's sampled bone matrices.

A figure is built at three details: 0 the hero (seen close), 1 the mid (the game's normal zoom), 2 the far (a whole line).
Every vertex carries a normal (smooth across a form, hard at an edge: the `g` smoothing group), a paint (a fixed colour of COL, or a
class: primary / secondary / accent, the faction's) and a shade (the painter's wash: a multiplier on the paint, 1 = none).
Deterministic: no random.
"""
import math

COL = {
    "skin": (0.93, 0.7, 0.52), "hair": (0.33, 0.2, 0.11), "felt": (0.17, 0.14, 0.13), "buff": (0.7, 0.58, 0.4), "hose": (0.86, 0.84, 0.78),
    "shoe": (0.2, 0.16, 0.14), "linen": (0.95, 0.93, 0.86), "leather": (0.5, 0.33, 0.19), "wood": (0.46, 0.3, 0.17), "flask": (0.68, 0.5, 0.28),
    "ash": (0.74, 0.62, 0.42), "steel": (0.66, 0.68, 0.72), "hide": (0.56, 0.4, 0.25), "canvas": (0.66, 0.6, 0.48),
    "straw": (0.84, 0.72, 0.42), "fur": (0.34, 0.25, 0.17), "drab": (0.5, 0.46, 0.38),
    # (fixed tones, not varied by the man: a people's own)
    "skin_n": (0.74, 0.5, 0.33), "skin_m": (0.45, 0.31, 0.21), "hair_b": (0.11, 0.09, 0.08), "obsidian": (0.1, 0.1, 0.13), "quill": (0.94, 0.93, 0.88),
    "habit": (0.42, 0.3, 0.2), "rope": (0.8, 0.72, 0.52), "boot": (0.22, 0.17, 0.14), "ember": (0.98, 0.5, 0.1), "flame": (1.0, 0.85, 0.35), "cotton": (0.9, 0.87, 0.78),
    "mail": (0.5, 0.52, 0.56), "crest": (0.5, 0.1, 0.08), "stone": (0.64, 0.62, 0.57), "camel": (0.78, 0.62, 0.42), "hide_e": (0.5, 0.47, 0.45),
    "bone": (0.93, 0.9, 0.8), "bronze": (0.66, 0.45, 0.2), "clay": (0.62, 0.36, 0.24), "book": (0.27, 0.12, 0.1), "gun": (0.36, 0.36, 0.4), "brass": (0.82, 0.64, 0.26), "eye": (0.14, 0.1, 0.09), "scab": (0.24, 0.18, 0.14),
}
METAL = ("steel", "gun", "brass", "bronze", "mail")
CLASS = {"primary": 1, "secondary": 2, "accent": 3}
# Variety (a number per vertex, read by the game's shader with the man's index): the paint a man's own tone replaces (PAINT: 1 hair, 2 skin;
# such a vertex is exported white x its shade), + 4 x a group only some men have (V_*), + 32 on the hat (each man's sits a little differently).
PAINT = {"hair": 1, "skin": 2}
V_BEARD, V_MOUSTACHE, V_PLUME = 1, 2, 3
V_ALT = 4       # groups 4, 5, 6: three alternatives, each man shows one (a levy's assorted hats)
V_HAT = 32
V_THIN = 64     # a thin piece (a weapon in the fist, a strap): the miniature look's outline draws a hairline round it (figures3d.gdshader vthin); a figure's own slots get it at the export


# ---------------------------------------------------------------- vectors

def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def mul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def length(a):
    return math.sqrt(dot(a, a))


def norm(a):
    l = length(a)
    return (a[0] / l, a[1] / l, a[2] / l) if l > 1e-12 else (0.0, 0.0, 1.0)


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def mix(x, y, t):
    return x + (y - x) * t


def centroid(ps):
    n = float(len(ps))
    return (sum(p[0] for p in ps) / n, sum(p[1] for p in ps) / n, sum(p[2] for p in ps) / n)


# ---------------------------------------------------------------- the mesh

def thin(fn):
    """A part function whose faces are a thin piece's (V_THIN)."""
    def w(m, *a, **k):
        old = m.var
        m.var = old + V_THIN
        try:
            return fn(m, *a, **k)
        finally:
            m.var = old
    return w


class Mesh:
    """Triangles with a paint, a smoothing group and a shade per corner. `inside`: a point the face must look away from;
    `face`: a direction it must look along (either fixes the winding, counter-clockwise from outside)."""

    def __init__(self):
        self.f = []
        self.var = 0      # the variety value of the faces added from here on (4 x group + V_HAT)

    def tri(self, a, b, c, mat, g=None, sh=1.0, inside=None, face=None):
        n = cross(sub(b, a), sub(c, a))
        if dot(n, n) < 1e-16:
            return
        s = sh if isinstance(sh, (tuple, list)) else (sh, sh, sh)
        flip = False
        if inside is not None:
            flip = dot(n, sub(centroid((a, b, c)), inside)) < 0.0
        elif face is not None:
            flip = dot(n, face) < 0.0
        if flip:
            self.f.append([a, c, b, mat, g, (s[0], s[2], s[1]), self.var])
        else:
            self.f.append([a, b, c, mat, g, tuple(s), self.var])

    def quad(self, a, b, c, d, mat, g=None, sh=1.0, inside=None, face=None):
        s = sh if isinstance(sh, (tuple, list)) else (sh, sh, sh, sh)
        self.tri(a, b, c, mat, g, (s[0], s[1], s[2]), inside, face)
        self.tri(a, c, d, mat, g, (s[0], s[2], s[3]), inside, face)

    def take(self, other, fn=None):
        """Append another mesh, its points through fn (a placement)."""
        for a, b, c, mat, g, s, var in other.f:
            if fn:
                a, b, c = fn(a), fn(b), fn(c)
            self.f.append([a, b, c, mat, g, s, var])

    def verts(self):
        """[(p, n, mat, shade, variety)] three a triangle; normals summed over a smoothing group's faces at a point (area weighted)."""
        acc = {}
        fn = []
        for a, b, c, mat, g, s, var in self.f:
            n = cross(sub(b, a), sub(c, a))
            fn.append(n)
            if g is not None:
                for p in (a, b, c):
                    k = (g, round(p[0], 4), round(p[1], 4), round(p[2], 4))
                    acc[k] = add(acc.get(k, (0.0, 0.0, 0.0)), n)
        out = []
        for i, (a, b, c, mat, g, s, var) in enumerate(self.f):
            for j, p in enumerate((a, b, c)):
                if g is None:
                    n = norm(fn[i])
                else:
                    n = norm(acc[(g, round(p[0], 4), round(p[1], 4), round(p[2], 4))])
                out.append((p, n, mat, s[j], var + PAINT.get(mat, 0)))
        return out


def ring(c, rx, ry, n, ph=0.0, u=(1.0, 0.0, 0.0), v=(0.0, 1.0, 0.0)):
    return [add(c, add(mul(u, rx * math.cos(ph + 2.0 * math.pi * k / n)), mul(v, ry * math.sin(ph + 2.0 * math.pi * k / n)))) for k in range(n)]


def tube(m, rings, mat, g, sh=None, skip=None, cap0=False, cap1=False):
    """Quads between consecutive rings (all the same count). mat: a paint, or f(section, side) -> paint; sh: a shade per ring;
    skip: f(section, side) -> True leaves the face out; cap0 / cap1: a flat fan closing the first / last ring."""
    n = len(rings[0])
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        mid = centroid(r0 + r1)
        s0 = sh[i] if sh else 1.0
        s1 = sh[i + 1] if sh else 1.0
        for j in range(n):
            if skip and skip(i, j):
                continue
            mt = mat(i, j) if callable(mat) else mat
            m.quad(r0[j], r0[(j + 1) % n], r1[(j + 1) % n], r1[j], mt, g, (s0, s0, s1, s1), inside=mid)
    for cap, r, other, s, sec in ((cap0, rings[0], rings[1], sh[0] if sh else 1.0, 0), (cap1, rings[-1], rings[-2], sh[-1] if sh else 1.0, len(rings) - 2)):
        if cap:
            c = centroid(r)
            mt = cap if isinstance(cap, str) else (mat(sec, 0) if callable(mat) else mat)
            for j in range(n):
                m.tri(c, r[j], r[(j + 1) % n], mt, None, s, inside=centroid(other))


def frame(a, b, up=(0.0, 0.0, 1.0)):
    t = norm(sub(b, a))
    u = cross(up, t)
    if dot(u, u) < 1e-8:
        u = cross((1.0, 0.0, 0.0), t)
    u = norm(u)
    return t, u, cross(t, u)


def limb(m, a, b, prof, n, mat, g, up=(0.0, 0.0, 1.0), ph=0.0, sh=None, skip=None, cap0=False, cap1=False):
    """A tube along a -> b: prof rows (f, r) or (f, ru, rv): a ring at a + f (b - a); r 0 is a pole (a rounded end)."""
    t, u, v = frame(a, b, up)
    rings = []
    for row in prof:
        ru = row[1]
        rv = row[2] if len(row) > 2 else row[1]
        rings.append(ring(lerp(a, b, row[0]), ru, rv, n, ph, u, v))
    tube(m, rings, mat, g, sh, skip, cap0, cap1)


def box(m, c, sx, sy, sz, mat, g=None, sh=1.0, top=None):
    """An axis box about c; top: (sx, sy) of its top face (a taper)."""
    tx, ty = top if top else (sx, sy)
    lo = [(c[0] - sx / 2, c[1] - sy / 2, c[2] - sz / 2), (c[0] + sx / 2, c[1] - sy / 2, c[2] - sz / 2),
          (c[0] + sx / 2, c[1] + sy / 2, c[2] - sz / 2), (c[0] - sx / 2, c[1] + sy / 2, c[2] - sz / 2)]
    hi = [(c[0] - tx / 2, c[1] - ty / 2, c[2] + sz / 2), (c[0] + tx / 2, c[1] - ty / 2, c[2] + sz / 2),
          (c[0] + tx / 2, c[1] + ty / 2, c[2] + sz / 2), (c[0] - tx / 2, c[1] + ty / 2, c[2] + sz / 2)]
    tube(m, [lo, hi], mat, g, [sh, sh], cap0=True, cap1=True)


def place(origin, xdir, up=(0.0, 0.0, 1.0)):
    """A placement: local +X along xdir, local +Z as near `up` as it can be, the local origin at `origin`."""
    x = norm(xdir)
    y = cross(up, x)
    if dot(y, y) < 1e-8:
        y = cross((0.0, 1.0, 0.0), x)
    y = norm(y)
    z = cross(x, y)
    return lambda p: add(origin, add(mul(x, p[0]), add(mul(y, p[1]), mul(z, p[2]))))


# ---------------------------------------------------------------- the rig's rest joints (spec.json rigs.humanoid)

SHOULDER = {"L": (0.0, 0.27, 1.42), "R": (0.0, -0.27, 1.42)}
ELBOW = {"L": (0.1, 0.31, 1.14), "R": (0.06, -0.31, 1.14)}
WRIST = {"L": (0.38, 0.28, 1.12), "R": (0.34, -0.29, 1.08)}
HIP = {"L": (0.0, 0.11, 0.92), "R": (0.0, -0.11, 0.92)}
KNEE = {"L": (0.02, 0.12, 0.5), "R": (0.02, -0.12, 0.5)}
ANKLE = {"L": (0.0, 0.12, 0.08), "R": (0.0, -0.12, 0.08)}
SPINE_BASE = (0.0, 0.0, 1.05)
NECK = (0.0, 0.0, 1.5)

# the coat's trunk: z, half depth, half width, forward shift
TORSO = [(1.0, 0.125, 0.18, 0.0), (1.18, 0.14, 0.2, 0.0), (1.34, 0.155, 0.215, 0.012), (1.44, 0.125, 0.225, 0.0), (1.5, 0.07, 0.09, 0.0)]


def torso_at(z):
    for i in range(len(TORSO) - 1):
        a, b = TORSO[i], TORSO[i + 1]
        if z <= b[0] or i == len(TORSO) - 2:
            t = min(max((z - a[0]) / (b[0] - a[0]), 0.0), 1.0)
            return mix(a[1], b[1], t), mix(a[2], b[2], t), mix(a[3], b[3], t)
    return TORSO[-1][1:]


def sides(d, hero, mid, far):
    return (hero, mid, far)[d]


# ---------------------------------------------------------------- the parts of a coated foot soldier of 1650

def coat_trunk(m, d, mat="primary", collar="band", buttons=True):
    """The trunk in a coat of `mat`; collar: "band" the linen falling band, "gorget" a steel collar, None."""
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    rows = [TORSO, [TORSO[0], TORSO[2], TORSO[3], TORSO[4]], [TORSO[0], TORSO[3], TORSO[4]]][d]
    rings = [ring((r[3], 0.0, r[0]), r[1], r[2], n, ph) for r in rows]
    tube(m, rings, mat, "trunk", sh=[0.88] + [1.0] * (len(rows) - 1), cap1=d == 1)
    if d < 2 and collar == "gorget":
        cr = [ring((0.0, 0.0, 1.44), 0.135, 0.2, n, ph), ring((0.0, 0.0, 1.49), 0.1, 0.13, n, ph), ring((0.0, 0.0, 1.53), 0.075, 0.088, n, ph)]
        if d == 1:
            cr = [cr[0], cr[2]]
        tube(m, cr, "steel", "collar", sh=[0.9, 1.0, 0.95][:len(cr)])
    if d < 2 and collar == "band":
        # the falling band: a broad linen collar over the shoulders
        cr = [ring((0.0, 0.0, 1.452), 0.128, 0.2, n, ph), ring((0.0, 0.0, 1.492), 0.092, 0.125, n, ph), ring((0.0, 0.0, 1.515), 0.07, 0.085, n, ph)]
        if d == 1:
            cr = [cr[0], cr[2]]
        tube(m, cr, "linen", "collar", sh=[0.95, 1.0, 0.9][:len(cr)])
    if d == 0 and buttons:
        # the coat's buttons
        for z in (1.1, 1.19, 1.28, 1.37):
            rx, ry, xo = torso_at(z)
            x = xo + rx * math.cos(math.pi / n) + 0.004
            m.quad((x, 0.014, z - 0.014), (x, -0.014, z - 0.014), (x, -0.014, z + 0.014), (x, 0.014, z + 0.014), "brass", None, face=(1.0, 0.0, 0.0))


def bandolier(m, d, charges=True, flip=False):
    """The belt from the left shoulder to the right hip (flip: the other way), round the trunk, and (hero) the wooden charges hung from it in front."""
    if d == 2:
        return
    if flip:
        t = Mesh()
        bandolier(t, d, charges, False)
        for f in t.f:
            a, b, c = [(q[0], -q[1], q[2]) for q in f[:3]]
            m.f.append([a, c, b, f[3], f[4], (f[5][0], f[5][2], f[5][1]), f[6]])
        return
    ns = sides(d, 12, 8, 0)
    k = 0.44 / 0.36
    z0 = 1.47 - k * 0.17
    loop = []
    for i in range(ns):
        phi = 2.0 * math.pi * i / ns
        z = 1.25
        for _ in range(5):
            rx, ry, xo = torso_at(z)
            z = min(max(z0 + k * ry * math.sin(phi), 1.0), 1.47)
        rx, ry, xo = torso_at(z)
        p = (xo + rx * math.cos(phi), ry * math.sin(phi), z)
        nrm = norm((math.cos(phi) / max(rx, 0.01), math.sin(phi) / max(ry, 0.01), 0.25 if z > 1.4 else 0.0))
        loop.append((p, nrm))
    w = 0.032
    edge = []
    for i in range(ns):
        p, nrm = loop[i]
        t = norm(sub(loop[(i + 1) % ns][0], loop[(i - 1) % ns][0]))
        s = norm(cross(t, nrm))
        o = add(p, mul(nrm, 0.014))
        edge.append((add(o, mul(s, w)), add(o, mul(s, -w)), nrm, s))
    for i in range(ns):
        a, b = edge[i], edge[(i + 1) % ns]
        m.quad(a[0], b[0], b[1], a[1], "leather", "band", face=add(a[2], b[2]))
    if d == 0 and charges:
        for phi_deg in (52, 26, 0, -26, -52):
            phi = math.radians(phi_deg)
            z = 1.25
            for _ in range(5):
                rx, ry, xo = torso_at(z)
                z = z0 + k * ry * math.sin(phi)
            rx, ry, xo = torso_at(z)
            top = (xo + (rx + 0.03) * math.cos(phi), (ry + 0.03) * math.sin(phi), z - 0.03)
            limb(m, top, add(top, (0.004, 0.0, -0.1)), [(0.0, 0.024), (1.0, 0.024)], 3, "flask", "chg", up=(1.0, 0.0, 0.0), cap0=True, cap1=True)


def coat_skirt(m, d, mat="primary", turn="secondary", rows=None):
    """The coat below the waist; turn: the paint of the turned-back front corners (None: none)."""
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    rows = rows or [(1.02, 0.13, 0.185, 0.0), (0.86, 0.185, 0.25, -0.012), (0.58, 0.24, 0.305, -0.03)]
    if d > 0 and len(rows) > 2:
        rows = [rows[0], rows[2]]
    rings = [ring((r[3], 0.0, r[0]), r[1], r[2], n, ph) for r in rows]
    last = len(rows) - 2
    turns = (0, n - 2) if d < 2 and turn else ()
    tube(m, rings, mat, "skirt", sh=[1.0] * (len(rows) - 1) + [0.9], skip=lambda i, j: i == last and j in turns)
    r0, r1 = rings[-2], rings[-1]
    mid = centroid(r0 + r1)
    for j in turns:
        # the coat's front corners turned back on the lining: a triangle of the facing colour at each
        f, bk = (j, j + 1) if j == 0 else (n - 1, n - 2)
        m.tri(r0[f], r1[f], r1[bk], turn, "skirt", (1.0, 0.9, 0.9), inside=mid)
        m.tri(r0[f], r1[bk], r0[bk], mat, "skirt", (1.0, 0.9, 1.0), inside=mid)
    if d < 2:
        c = centroid(r1)
        for j in range(n):
            m.tri(c, r1[j], r1[(j + 1) % n], mat, None, 0.4, face=(0.0, 0.0, -1.0))


def sash(m, d):
    if d == 2:
        return
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    rs = [ring((0.0, 0.0, 0.975), 0.142, 0.198, n, ph), ring((0.0, 0.0, 1.008), 0.152, 0.208, n, ph), ring((0.0, 0.0, 1.045), 0.142, 0.198, n, ph)]
    if d == 1:
        rs = [ring((0.0, 0.0, 0.975), 0.15, 0.206, n, ph), ring((0.0, 0.0, 1.045), 0.148, 0.204, n, ph)]
    tube(m, rs, "secondary", "sash")
    if d == 0:
        # the knot on the left hip and its two tails
        box(m, (0.02, 0.22, 1.0), 0.07, 0.05, 0.07, "secondary", "knot", top=(0.05, 0.03))
        for dx, ln in ((0.05, 0.27), (-0.03, 0.21)):
            a = (0.02 + dx * 0.3, 0.235, 0.98)
            b = (0.02 + dx, 0.29, 0.98 - ln)
            limb(m, a, b, [(0.0, 0.022, 0.01), (1.0, 0.036, 0.012)], 4, "secondary", None, up=(0.0, 1.0, 0.0), sh=[0.9, 1.0], cap1=True)


@thin
def sword(m, d):
    """The hanger on the left hip: the scabbard slanting down and back, a brass guard, a dark grip."""
    if d == 2:
        return
    hilt = (0.07, 0.25, 1.0)
    tip = (-0.3, 0.335, 0.5)
    t, u, v = frame(hilt, tip)
    limb(m, hilt, tip, [(0.0, 0.03, 0.014), (0.88, 0.022, 0.011), (1.0, 0.0)] if d == 0 else [(0.0, 0.03, 0.014), (1.0, 0.012, 0.008)], 4, "scab", None, cap0=True)
    g0 = add(hilt, mul(t, -0.02))
    if d == 0:
        limb(m, g0, add(g0, mul(t, -0.016)), [(0.0, 0.065, 0.04), (1.0, 0.065, 0.04)], 4, "brass", None, ph=math.pi / 4, cap0=True, cap1=True)
        limb(m, g0, add(g0, mul(t, -0.15)), [(0.0, 0.018), (0.78, 0.018), (0.8, 0.03), (1.0, 0.02)], 4, "felt", "grip", cap1=True)
    else:
        limb(m, g0, add(g0, mul(t, -0.14)), [(0.0, 0.05, 0.03), (1.0, 0.02)], 4, "brass", None, cap0=True, cap1=True)


def pouch(m, d):
    if d > 0:
        return
    box(m, (-0.01, -0.24, 0.92), 0.13, 0.06, 0.12, "leather", None, top=(0.12, 0.05))
    box(m, (-0.01, -0.262, 0.955), 0.135, 0.02, 0.06, "leather", None, sh=0.8)


def arm_upper(m, d, s, mat="primary", cap=None):
    """The upper arm; cap: the paint of its top (a pauldron, a short sleeve over a bare arm)."""
    n = sides(d, 6, 5, 3)
    a, b = SHOULDER[s], ELBOW[s]
    if cap and d < 2:
        low = mat
        if d == 1:
            limb(m, a, b, [(-0.14, 0.0), (0.0, 0.1), (0.42, 0.094), (0.42, 0.082), (1.05, 0.078)], n, lambda i, j: cap if i < 2 else low, "arm", up=(1.0, 0.0, 0.0), cap1=True)
        else:
            limb(m, a, b, [(-0.16, 0.0), (-0.08, 0.066), (0.1, 0.1), (0.45, 0.096), (0.45, 0.084), (1.0, 0.08), (1.1, 0.0)], n, lambda i, j: cap if i < 3 else low, "arm",
                 up=(1.0, 0.0, 0.0), sh=[1.0, 1.0, 1.0, 0.95, 0.8, 1.0, 1.0])
        return
    if cap:
        mat = cap
    if d == 2:
        limb(m, a, b, [(-0.08, 0.08), (1.02, 0.07)], n, mat, "arm", up=(1.0, 0.0, 0.0))
    elif d == 1:
        limb(m, a, b, [(-0.14, 0.0), (0.0, 0.09), (1.05, 0.078)], n, mat, "arm", up=(1.0, 0.0, 0.0), cap1=True)
    else:
        limb(m, a, b, [(-0.16, 0.0), (-0.08, 0.062), (0.1, 0.094), (1.0, 0.08), (1.1, 0.0)], n, mat, "arm", up=(1.0, 0.0, 0.0))


def arm_fore(m, d, s, mat="primary", cuff="secondary", hand="skin", wide=1.0):
    """The forearm: the sleeve, a turned-back cuff of `cuff` standing proud of it (wide: how proud; a glove's gauntlet is the same shape), the fist."""
    n = sides(d, 6, 5, 3)
    a, b = ELBOW[s], WRIST[s]
    if cuff is None:
        cuff, wide = mat, -0.25
    c0, c1 = 0.07 + 0.024 * wide, 0.07 + 0.03 * wide
    if d == 2:
        limb(m, a, b, [(0.0, 0.07), (0.8, 0.062), (1.14, 0.045)], n, lambda i, j: hand if i == 1 else mat, None)
        return
    if d == 1:
        limb(m, a, b, [(-0.06, 0.07), (0.52, 0.07), (0.52, c0), (0.8, c1)], n, lambda i, j: cuff if i >= 1 else mat, None, cap1=True)
        limb(m, a, b, [(0.8, 0.045), (0.98, 0.054), (1.16, 0.034)], 4, hand, "hand", cap1=True)
        return
    limb(m, a, b, [(-0.1, 0.0), (0.0, 0.078), (0.52, 0.07), (0.52, c0), (0.8, c1), (0.8, 0.045)], n, lambda i, j: cuff if i >= 2 else mat, "farm",
         sh=[1.0, 1.0, 0.92, 0.95, 1.0, 0.7])
    limb(m, a, b, [(0.8, 0.04), (0.9, 0.054), (1.06, 0.054), (1.16, 0.03)], 5, hand, "hand", cap1=True)


def leg_upper(m, d, s, mat="buff", far=False):
    """The breeches (far: drawn at the far detail too, for a figure whose coat does not cover them)."""
    n = sides(d, 6, 5, 3)
    top = (HIP[s][0], HIP[s][1], 0.94)
    if d == 2:
        if far:
            limb(m, top, KNEE[s], [(0.3, 0.1), (1.0, 0.07)], n, mat, "thigh", up=(1.0, 0.0, 0.0))
    elif d == 1:
        limb(m, top, KNEE[s], [(0.35, 0.105), (1.0, 0.07)], n, mat, "thigh", up=(1.0, 0.0, 0.0), sh=[0.85, 0.95])
    else:
        limb(m, top, KNEE[s], [(0.2, 0.105), (0.86, 0.094), (1.0, 0.066)], n, mat, "thigh", up=(1.0, 0.0, 0.0), sh=[0.8, 1.0, 0.85])


def leg_lower(m, d, s, hose="hose", shoe="shoe"):
    """The shin and the foot: stockings and buckled shoes, or hose "skin" (a bare leg) and shoe "skin" (a bare foot) or a plain shoe of another paint."""
    n = sides(d, 6, 5, 3)
    a, b = KNEE[s], ANKLE[s]
    y = a[1]
    if hose != "hose" or shoe != "shoe":
        t = Mesh()
        leg_lower(t, d, s)
        for f in t.f:
            if f[3] == "brass" and shoe != "shoe":
                continue
            f[3] = {"hose": hose, "shoe": shoe}.get(f[3], f[3])
            m.f.append(f)
        return
    if d == 2:
        limb(m, a, b, [(-0.3, 0.07), (1.0, 0.05)], n, "hose", "shin", up=(1.0, 0.0, 0.0))
        tube(m, [[(-0.08, y, 0.09), (-0.08, y + 0.06, 0.0), (-0.08, y - 0.06, 0.0)], [(0.2, y, 0.04), (0.2, y + 0.05, 0.0), (0.2, y - 0.05, 0.0)]], "shoe", None)
        return
    if d == 1:
        limb(m, a, b, [(-0.06, 0.07), (0.3, 0.082), (1.0, 0.052)], n, "hose", "shin", up=(1.0, 0.0, 0.0))
        box(m, (0.06, y, 0.05), 0.3, 0.12, 0.1, "shoe", None, top=(0.2, 0.09))
        return
    limb(m, a, b, [(-0.08, 0.0), (0.0, 0.07), (0.3, 0.084), (0.8, 0.056), (1.0, 0.052)], n, "hose", "shin", up=(1.0, 0.0, 0.0), sh=[1.0, 1.0, 1.0, 0.95, 0.85])
    rs = []
    for x, hw, top in ((-0.09, 0.048, 0.085), (0.03, 0.062, 0.115), (0.13, 0.06, 0.07), (0.215, 0.048, 0.045)):
        rs.append([(x, y + hw, 0.0), (x, y - hw, 0.0), (x, y - hw * 0.8, top), (x, y + hw * 0.8, top)])
    tube(m, rs, "shoe", "shoe", cap0=True, cap1=True)
    m.quad((0.075, y + 0.034, 0.098), (0.075, y - 0.034, 0.098), (0.12, y - 0.034, 0.08), (0.12, y + 0.034, 0.08), "brass", None, face=(0.3, 0.0, 1.0))


def head(m, d):
    """The head of a man of 1650: a long face, a nose, a moustache and a pointed beard, the hair to the collar."""
    if d == 2:
        tube(m, [ring((0.015, 0.0, 1.5), 0.07, 0.07, 4, math.pi / 4), ring((0.02, 0.0, 1.62), 0.11, 0.1, 4, math.pi / 4), ring((0.01, 0.0, 1.78), 0.1, 0.095, 4, math.pi / 4)],
             lambda i, j: "skin" if j == 3 else "hair", "head")
        return
    n = sides(d, 8, 6, 4)
    if d == 0:
        limb(m, (0.0, 0.0, 1.46), (0.005, 0.0, 1.58), [(0.0, 0.06), (1.0, 0.058)], 6, "skin", "neck", up=(1.0, 0.0, 0.0), sh=[0.75, 0.8])
    rows = [(1.535, 0.03, 0.028, 0.068), (1.585, 0.086, 0.074, 0.03), (1.655, 0.108, 0.096, 0.014), (1.73, 0.106, 0.096, 0.008), (1.795, 0.085, 0.08, 0.0)]
    hrows = [(1.8, 0.1, 0.095, -0.005), (1.71, 0.125, 0.115, -0.006), (1.6, 0.13, 0.128, -0.022), (1.49, 0.112, 0.135, -0.045)]
    shs = [0.82, 0.95, 1.0, 0.9, 0.9]
    hsh = [1.0, 1.0, 0.92, 0.8]
    if d == 1:
        rows = [(1.52, 0.045, 0.04, 0.05), rows[1], rows[2], rows[3]]
        shs = [0.82, 0.95, 1.0, 0.9]
        hrows = [hrows[0], hrows[2], hrows[3]]
        hsh = [1.0, 0.95, 0.8]
    rings = [ring((r[3], 0.0, r[0]), r[1], r[2], n) for r in rows]
    tube(m, rings, "skin", "head", sh=shs, cap0=True)
    # the hair: a shell round the back and the sides, open at the face, down to the collar
    hr = [ring((r[3], 0.0, r[0]), r[1], r[2], n) for r in hrows]
    front = (0, n - 1)
    tube(m, hr, "hair", "hair", sh=hsh, skip=lambda i, j: j in front)
    if d == 0:
        ins = (0.09, 0.0, 1.67)
        # the nose
        tip, top, bl, br, un = (0.158, 0.0, 1.652), (0.118, 0.0, 1.72), (0.116, 0.026, 1.642), (0.116, -0.026, 1.642), (0.12, 0.0, 1.634)
        m.tri(top, bl, tip, "skin", None, 1.0, inside=ins)
        m.tri(top, tip, br, "skin", None, 0.94, inside=ins)
        m.tri(bl, un, tip, "skin", None, 0.72, inside=ins)
        m.tri(un, br, tip, "skin", None, 0.72, inside=ins)
        # the eyes: two dark strokes under the brow
        for sg in (1.0, -1.0):
            m.quad((0.1185, sg * 0.03, 1.692), (0.109, sg * 0.056, 1.692), (0.108, sg * 0.056, 1.703), (0.1175, sg * 0.03, 1.703), "eye", None, face=(1.0, sg * 0.3, 0.0))
        # the moustache and the pointed beard (not every man wears them)
        m.var = 4 * V_MOUSTACHE
        m.quad((0.106, 0.052, 1.612), (0.124, 0.0, 1.616), (0.128, 0.0, 1.634), (0.108, 0.05, 1.628), "hair", None, face=(1.0, 0.3, 0.0))
        m.quad((0.106, -0.052, 1.612), (0.124, 0.0, 1.616), (0.128, 0.0, 1.634), (0.108, -0.05, 1.628), "hair", None, face=(1.0, -0.3, 0.0))
        m.var = 4 * V_BEARD
        bt = (0.112, 0.0, 1.49)
        for a, b in (((0.105, 0.026, 1.552), (0.105, -0.026, 1.552)), ((0.105, -0.026, 1.552), (0.066, 0.0, 1.535)), ((0.066, 0.0, 1.535), (0.105, 0.026, 1.552))):
            m.tri(a, b, bt, "hair", None, 0.95, inside=(0.09, 0.0, 1.54))
        m.var = 0
    else:
        m.tri((0.15, 0.0, 1.65), (0.112, 0.034, 1.7), (0.112, -0.034, 1.7), "skin", None, 1.0, face=(1.0, 0.0, 0.4))
        m.var = 4 * V_MOUSTACHE
        m.tri((0.15, 0.0, 1.65), (0.112, -0.034, 1.62), (0.112, 0.034, 1.62), "hair", None, 0.9, face=(0.5, 0.0, -1.0))
        m.var = 0


def tricorne(m, d, plume=True):
    """The cocked hat: a low round crown, the broad brim turned up on three sides to three points (one to the front), bound with
    lace, a plume swept back from the left cock."""
    zc = 1.782
    cx = -0.01
    m.var = V_HAT
    if d == 2:
        pts = []
        for k in range(6):
            th = math.pi * k / 3.0
            u = (1.0 - math.cos(3.0 * th)) / 2.0
            r = mix(0.4, 0.17, u)
            pts.append((cx + r * math.cos(th), r * math.sin(th), mix(1.775, 1.9, u)))
        top = (cx, 0.0, 1.9)
        for k in range(6):
            m.tri(top, pts[k], pts[(k + 1) % 6], "felt", None, 1.0 if k in (0, 5) else 0.85, face=(0.0, 0.0, 1.0))
        m.var = 0
        return
    n = sides(d, 8, 6, 4)
    # the crown, its band in the facing colour
    crown = [ring((cx, 0.0, zc), 0.122, 0.118, n), ring((cx, 0.0, zc + 0.03), 0.12, 0.116, n), ring((cx, 0.0, zc + 0.09), 0.108, 0.104, n),
             ring((cx, 0.0, zc + 0.122), 0.06, 0.058, n)]
    if d == 1:
        crown = [crown[0], crown[2], crown[3]]
        tube(m, crown, "felt", "crown", cap1=True)
    else:
        tube(m, crown, lambda i, j: "secondary" if i == 0 else "felt", "crown", cap1=True)
    N = 12 if d == 0 else 6
    inner, midr, pre, edge = [], [], [], []
    for k in range(N):
        th = 2.0 * math.pi * k / N
        u = (1.0 - math.cos(3.0 * th)) / 2.0
        c, s = math.cos(th), math.sin(th)
        inner.append((cx + 0.118 * c, 0.118 * s, zc + 0.004))
        rm = mix(0.27, 0.205, u)
        pm = (cx + rm * c, rm * s, zc - 0.006 + 0.02 * u)
        re = mix(0.41, 0.18, u)
        pe = (cx + re * c, re * s, mix(zc - 0.012, zc + 0.125, u))
        midr.append(pm)
        edge.append(pe)
        pre.append(lerp(pm, pe, 0.74))
    for k in range(N):
        j = (k + 1) % N
        # the upper side (the gutter and the inside of the cocks), the lace along its edge
        m.quad(inner[k], midr[k], midr[j], inner[j], "felt", "brim_t", 0.8)
        m.quad(midr[k], pre[k], pre[j], midr[j], "felt", "brim_t", (0.8, 1.0, 1.0, 0.8))
        m.quad(pre[k], edge[k], edge[j], pre[j], "secondary", "brim_t")
        # the under side (the outside of the cocks)
        if d == 0:
            m.quad(midr[j], pre[j], pre[k], midr[k], "felt", "brim_u", 0.9)
            m.quad(pre[j], edge[j], edge[k], pre[k], "secondary", "brim_u")
        else:
            m.quad(midr[j], edge[j], edge[k], midr[k], "felt", "brim_u", 0.9)
    if not plume:
        if d == 0:      # a cockade on the left cock instead
            m.quad((0.05, 0.19, zc + 0.05), (0.11, 0.185, zc + 0.05), (0.11, 0.17, zc + 0.11), (0.05, 0.175, zc + 0.11), "secondary", None, face=(0.0, 1.0, 0.3))
        m.var = 0
        return
    # the plume: from the left cock, up and back over the crown, the tip drooping
    pp = [(0.07, 0.15, zc + 0.05), (-0.05, 0.175, zc + 0.19), (-0.2, 0.18, zc + 0.23), (-0.33, 0.165, zc + 0.17), (-0.41, 0.15, zc + 0.07)]
    wd = [0.03, 0.06, 0.068, 0.055, 0.02]
    if d == 1:
        pp = [pp[0], pp[2], pp[4]]
        wd = [0.035, 0.068, 0.025]
    m.var = V_HAT + 4 * V_PLUME
    rs = []
    for i, p in enumerate(pp):
        t = norm(sub(pp[min(i + 1, len(pp) - 1)], pp[max(i - 1, 0)]))
        side = norm(cross(t, (0.0, 0.0, 1.0)))
        upv = cross(side, t)
        w = wd[i]
        rs.append([add(p, mul(side, w)), add(p, mul(upv, w * 0.45)), add(p, mul(side, -w)), add(p, mul(upv, -w * 0.3))])
    tube(m, rs, "accent", "plume", sh=[0.85] + [1.0] * (len(pp) - 1), cap1=d == 0)
    m.var = 0


def musket_local(d, muzzle=1.06):
    """The matchlock in its own frame: the lock at the origin, +X to the muzzle, +Z the barrel's top. Butt at -0.42, muzzle at 1.06
    (a buccaneer's fusil: 1.45)."""
    m = Mesh()
    ex = muzzle - 1.06
    if d == 2:
        tube(m, [[(-0.42, 0.0, -0.13), (-0.42, 0.03, 0.01), (-0.42, -0.03, 0.01)], [(0.0, 0.0, -0.04), (0.0, 0.03, 0.035), (0.0, -0.03, 0.035)],
                 [(muzzle, 0.0, -0.005), (muzzle, 0.022, 0.035), (muzzle, -0.022, 0.035)]], lambda i, j: "wood" if i == 0 else "gun", None, cap0=True, cap1=True)
        return m

    def sec(x, zlo, zhi, w):
        return [(x, w, zlo), (x, -w, zlo), (x, -w, zhi), (x, w, zhi)]
    # the stock: the butt, the wrist, the fore-end under the barrel
    st = [sec(-0.42, -0.145, 0.005, 0.025), sec(-0.3, -0.1, 0.012, 0.027), sec(-0.1, -0.04, 0.015, 0.025), sec(0.06, -0.047, 0.012, 0.027), sec(0.72 + ex, -0.03, 0.008, 0.021)]
    if d == 1:
        st = [st[0], st[2], st[4]]
    tube(m, st, "wood", "stock", cap0=True, cap1=d == 0)
    # the barrel
    nb = 6 if d == 0 else 3
    limb(m, (-0.08, 0.0, 0.03), (muzzle, 0.0, 0.024), [(0.0, 0.025), (1.0, 0.018)], nb, "gun", "barrel", ph=math.pi / 2 if d else 0.0, cap0=d == 0, cap1=True)
    if d == 0:
        # the lock plate and the serpentine on the right side, the trigger guard beneath
        box(m, (0.0, -0.032, -0.005), 0.12, 0.014, 0.05, "steel")
        m.tri((0.02, -0.04, 0.02), (-0.05, -0.04, 0.08), (-0.035, -0.04, 0.02), "steel", None, face=(0.0, -1.0, 0.0))
        m.tri((0.02, -0.04, 0.02), (-0.05, -0.04, 0.08), (-0.035, -0.04, 0.02), "steel", None, face=(0.0, 1.0, 0.0))
    return m


def bayonet_local(d):
    """The plug bayonet in the musket's frame: a wooden grip in the muzzle, a long blade."""
    m = Mesh()
    if d == 2:
        return m
    if d == 0:
        limb(m, (1.03, 0.0, 0.024), (1.16, 0.0, 0.024), [(0.0, 0.021), (1.0, 0.026)], 4, "wood", None, cap1=True)
    limb(m, (1.16 if d == 0 else 1.04, 0.0, 0.024), (1.6, 0.0, 0.026), [(0.0, 0.03, 0.009), (0.75, 0.022, 0.007), (1.0, 0.0)] if d == 0 else [(0.0, 0.03, 0.012), (1.0, 0.0)],
         4 if d == 0 else 3, "steel", None, up=(0.0, 0.0, 1.0), cap0=True)
    return m


def morion(m, d):
    """The Spanish comb morion: a round skull, the brim swept up to a point before and behind, a tall comb, a small plume at the back."""
    m.var = V_HAT
    zc = 1.74
    n = sides(d, 8, 6, 4)
    skull = [ring((0.0, 0.0, zc), 0.136, 0.126, n), ring((0.0, 0.0, zc + 0.075), 0.13, 0.12, n), ring((0.0, 0.0, zc + 0.135), 0.092, 0.085, n),
             ring((0.0, 0.0, zc + 0.16), 0.035, 0.032, n)]
    if d == 1:
        skull = [skull[0], skull[2], skull[3]]
    elif d == 2:
        skull = [skull[0], skull[2]]
    tube(m, skull, "steel", "skull", sh=[0.85] + [1.0] * (len(skull) - 1), cap1=True)
    N = sides(d, 12, 8, 4)
    inner, edge = [], []
    for k in range(N):
        th = 2.0 * math.pi * k / N
        c, sn = math.cos(th), math.sin(th)
        fore = abs(c) ** 1.5
        inner.append((0.134 * c, 0.124 * sn, zc + 0.004))
        re = 0.18 + 0.14 * fore
        edge.append((re * c, (0.18 + 0.02 * fore) * sn, zc - 0.04 + 0.11 * fore * fore))
    for k in range(N):
        j = (k + 1) % N
        m.quad(inner[k], edge[k], edge[j], inner[j], "steel", "brim_t", (0.8, 1.0, 1.0, 0.8))
        if d < 2:
            m.quad(inner[j], edge[j], edge[k], inner[k], "steel", "brim_u", 0.7)
    # the comb: a fin from the brow over the crown to the nape
    prof = [(-0.14, zc + 0.06), (-0.1, zc + 0.2), (0.0, zc + 0.245), (0.1, zc + 0.2), (0.14, zc + 0.06)]
    if d == 2:
        m.tri((prof[0][0], 0.0, prof[0][1]), (prof[4][0], 0.0, prof[4][1]), (0.0, 0.0, prof[2][1]), "steel", None, face=(0.0, 1.0, 0.0))
        m.tri((prof[0][0], 0.0, prof[0][1]), (prof[4][0], 0.0, prof[4][1]), (0.0, 0.0, prof[2][1]), "steel", None, face=(0.0, -1.0, 0.0))
        m.var = 0
        return
    base = zc + 0.1
    for i in range(len(prof) - 1):
        (x0, z0), (x1, z1) = prof[i], prof[i + 1]
        for sg in (1.0, -1.0):
            m.quad((x0, sg * 0.016, min(z0, base)), (x1, sg * 0.016, min(z1, base)), (x1, 0.0, z1), (x0, 0.0, z0), "steel", None, 1.0, face=(0.0, sg, 0.25))
    if d < 2:
        m.var = V_HAT + 4 * V_PLUME
        limb(m, (-0.12, 0.0, zc + 0.1), (-0.3, 0.0, zc + 0.2), [(0.0, 0.02, 0.02), (0.6, 0.05, 0.035), (1.0, 0.015, 0.012)], 4, "secondary", "plume", cap1=True)
    m.var = 0


def bandana(m, d, mat="secondary"):
    """A knotted head cloth: over the skull to the brow, the knot and its two tails behind."""
    m.var = V_HAT
    n = sides(d, 8, 6, 4)
    rs = [ring((0.004, 0.0, 1.7), 0.132, 0.122, n), ring((0.0, 0.0, 1.76), 0.126, 0.116, n), ring((-0.004, 0.0, 1.812), 0.094, 0.088, n)]
    if d == 2:
        rs = [rs[0], rs[2]]
    tube(m, rs, mat, "scarf", sh=[0.85] + [1.0] * (len(rs) - 1), cap1=True)
    if d == 0:
        box(m, (-0.14, 0.02, 1.715), 0.05, 0.06, 0.05, mat, "knot")
        for dy, ln in ((0.05, 0.2), (-0.01, 0.15)):
            limb(m, (-0.15, 0.02 + dy * 0.3, 1.71), (-0.2, 0.02 + dy, 1.71 - ln), [(0.0, 0.02, 0.008), (1.0, 0.03, 0.01)], 4, mat, None, up=(1.0, 0.0, 0.0), sh=[0.9, 1.0], cap1=True)
    m.var = 0


def vest(m, d, mat):
    """An open waistcoat over the trunk: round the back and the sides, open down the front."""
    if d == 2:
        return
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    rows = TORSO[:4] if d == 0 else [TORSO[0], TORSO[2], TORSO[3]]
    rings = [ring((r[3] - 0.004, 0.0, max(r[0], 1.04)), r[1] + 0.014, r[2] + 0.014, n, ph) for r in rows]
    tube(m, rings, mat, "vest", sh=[0.9] + [1.0] * (len(rows) - 1), skip=lambda i, j: j == n - 1)


def pistols(m, d):
    """Two pistols thrust through the sash in front."""
    if d > 0:
        return
    for sg in (1.0, -1.0):
        box(m, (0.158, sg * 0.07, 1.05), 0.045, 0.04, 0.17, "gun")
        box(m, (0.172, sg * 0.07, 1.16), 0.07, 0.042, 0.06, "wood")


@thin
def blade_part(m, d, pts, half, s="R", guard="brass", thick=0.009, mat="steel"):
    """A blade in the fist (rest space, on the forearm of side s): pts its centre line from the fist (offsets from the wrist), half its
    half width at each (0 the point); a shell guard at the fist."""
    w = WRIST[s]
    cs = [add(w, q) for q in pts]
    rs = []
    for i, c in enumerate(cs):
        t = norm(sub(cs[min(i + 1, len(cs) - 1)], cs[max(i - 1, 0)]))
        nr = norm(cross((0.0, 1.0, 0.0), t))
        h = half[i]
        rs.append([add(c, mul(nr, h)), add(c, (0.0, thick if h else 0.0, 0.0)), add(c, mul(nr, -h)), add(c, (0.0, -thick if h else 0.0, 0.0))])
    if d == 2:
        rs = [rs[0], rs[-1]]
    tube(m, rs, mat, None, cap0=True, cap1=bool(half[-1]))
    if d < 2 and guard:
        t0 = norm(sub(cs[1], cs[0]))
        g = add(w, mul(t0, 0.055))
        limb(m, g, add(g, mul(t0, 0.03)), [(0.0, 0.075, 0.06), (1.0, 0.05, 0.04)], 5, guard, "guard", cap0=True, cap1=True)


@thin
def axe_part(m, d, s="L", mat="steel"):
    """A boarding axe in the fist: the haft forward and up, a broad blade below it, a spike behind."""
    if mat != "steel":
        t = Mesh()
        axe_part(t, d, s)
        remap(m, t, {"steel": mat})
        return
    w = WRIST[s]
    a, b = add(w, (-0.12, 0.0, -0.04)), add(w, (0.5, 0.0, 0.2))
    t, u, v = frame(a, b)
    limb(m, a, b, [(0.0, 0.02), (1.0, 0.02)], 4, "wood", "haft", cap0=True, cap1=True)
    if d == 2:
        return
    hc = add(b, mul(t, -0.05))
    dn = norm(cross(t, (0.0, 1.0, 0.0)))
    p0, p1 = add(hc, mul(t, 0.04)), add(hc, mul(t, -0.04))
    e0, e1 = add(add(hc, mul(t, 0.1)), mul(dn, -0.17)), add(add(hc, mul(t, -0.1)), mul(dn, -0.17))
    for sg in (1.0, -1.0):
        m.quad(add(p0, (0.0, sg * 0.012, 0.0)), add(p1, (0.0, sg * 0.012, 0.0)), e1, e0, "steel", None, 1.0, face=(0.0, sg, 0.0))
    m.tri(add(p0, (0.0, 0.012, 0.0)), add(p0, (0.0, -0.012, 0.0)), e0, "steel", None, 0.9, inside=hc)
    m.tri(add(p1, (0.0, 0.012, 0.0)), add(p1, (0.0, -0.012, 0.0)), e1, "steel", None, 0.9, inside=hc)
    limb(m, hc, add(hc, mul(dn, 0.1)), [(0.0, 0.018), (1.0, 0.0)], 3, "steel", None)


def rodela(m, d, k=1.0, boss="steel"):
    """The Spanish round shield on the left forearm, its face forward: the faction's colour, a rim and a ring of the facing colour, a steel boss
    (k: its size; a woven shield: 0.8 and a straw boss)."""
    if k != 1.0 or boss != "steel":
        t = Mesh()
        rodela(t, d)
        c0 = (0.44, 0.27, 1.12)
        for f in t.f:
            for q in range(3):
                f[q] = (f[q][0], c0[1] + (f[q][1] - c0[1]) * k, c0[2] + (f[q][2] - c0[2]) * k)
        remap(m, t, {"steel": boss})
        return
    c = (0.44, 0.27, 1.12)
    N = sides(d, 10, 8, 6)
    u, v = (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)
    rs = [ring((c[0] - 0.02, c[1], c[2]), 0.37, 0.37, N, 0.0, u, v), ring((c[0], c[1], c[2]), 0.37, 0.37, N, 0.0, u, v), ring((c[0] + 0.025, c[1], c[2]), 0.315, 0.315, N, 0.0, u, v),
          ring((c[0] + 0.05, c[1], c[2]), 0.2, 0.2, N, 0.0, u, v), ring((c[0] + 0.058, c[1], c[2]), 0.15, 0.15, N, 0.0, u, v), ring((c[0] + 0.07, c[1], c[2]), 0.085, 0.085, N, 0.0, u, v),
          ring((c[0] + 0.125, c[1], c[2]), 0.02, 0.02, N, 0.0, u, v)]
    paints = ["secondary", "secondary", "primary", "secondary", "primary", "steel"]
    if d == 2:
        rs = [rs[1], rs[2], rs[5]]
        paints = ["secondary", "primary"]
    elif d == 1:
        rs = [rs[1], rs[2], rs[3], rs[4], rs[5], rs[6]]
        paints = paints[1:]
    tube(m, rs, lambda i, j: paints[i], "rodela", cap0="hide" if d < 2 else False, cap1=True)
    if d == 2:
        cc = centroid(rs[0])
        for j in range(N):
            m.tri(cc, rs[0][j], rs[0][(j + 1) % N], "hide", None, 0.7, face=(-1.0, 0.0, 0.0))


def round_hat(m, d, mat="felt", band="secondary", brim=0.22, crown=0.1, grp=0, droop=0.0):
    """A round hat: a low flat-topped crown and a level brim (a sailor's, a farmer's straw, a slouch hat with some droop)."""
    m.var = V_HAT + 4 * grp
    n = sides(d, 8, 6, 4)
    zc = 1.775
    cr = [ring((-0.005, 0.0, zc), 0.124, 0.118, n), ring((-0.005, 0.0, zc + 0.03), 0.122, 0.116, n), ring((-0.005, 0.0, zc + crown), 0.112, 0.106, n)]
    if d > 0 or not band:
        cr = [cr[0], cr[2]]
        tube(m, cr, mat, "crown", cap1=True)
    else:
        tube(m, cr, lambda i, j: band if i == 0 else mat, "crown", cap1=True)
    N = sides(d, 10, 6, 4)
    inner = ring((-0.005, 0.0, zc + 0.004), 0.12, 0.114, N)
    edge = ring((-0.005, 0.0, zc - 0.012 - droop), 0.12 + brim, 0.114 + brim, N)
    for k in range(N):
        j = (k + 1) % N
        m.quad(inner[k], edge[k], edge[j], inner[j], mat, "brim_t", (0.8, 1.0, 1.0, 0.8))
        if d < 2:
            m.quad(inner[j], edge[j], edge[k], inner[k], mat, "brim_u", 0.6)
    m.var = 0


def soft_cap(m, d, mat="secondary", grp=0, tail=None):
    """A close cap: a knitted cap with its tip falling to one side, or (tail: a paint) a fur cap with the animal's tail behind."""
    m.var = V_HAT + 4 * grp
    n = sides(d, 8, 6, 4)
    rs = [ring((0.004, 0.0, 1.7), 0.134, 0.124, n), ring((0.0, 0.0, 1.77), 0.128, 0.118, n), ring((-0.004, 0.0, 1.83), 0.09, 0.085, n)]
    if d == 2:
        rs = [rs[0], rs[2]]
    tube(m, rs, mat, "cap", sh=[0.85] + [1.0] * (len(rs) - 1), cap1=True)
    if d < 2 and tail:
        limb(m, (-0.11, 0.0, 1.76), (-0.2, 0.03, 1.5), [(0.0, 0.035), (0.6, 0.04), (1.0, 0.0)], 4, tail, "tail", up=(1.0, 0.0, 0.0), sh=[1.0, 0.9, 0.7])
    elif d < 2:
        limb(m, (-0.01, 0.02, 1.82), (-0.06, 0.13, 1.76), [(0.0, 0.06), (1.0, 0.0)], 4, mat, "tip", up=(1.0, 0.0, 0.0))
    m.var = 0


def mitre(m, d):
    """The grenadier's cap: a tall stiff front in the facing colour with a brass plate, a fur band, a bag behind in the coat's colour, a tuft on the point."""
    m.var = V_HAT
    n = sides(d, 8, 6, 4)
    rs = [ring((0.0, 0.0, 1.74), 0.13, 0.12, n), ring((0.0, 0.0, 1.8), 0.128, 0.118, n), ring((0.015, 0.0, 1.95), 0.085, 0.09, n), ring((0.03, 0.0, 2.07), 0.02, 0.02, n)]
    if d == 2:
        rs = [rs[0], rs[2], rs[3]]
        tube(m, rs, lambda i, j: "secondary" if j in (0, n - 1) else "primary", "mitre")
    else:
        tube(m, rs, lambda i, j: "fur" if i == 0 else ("secondary" if j in (0, n - 1) or (n == 8 and j in (1, n - 2) and False) else "primary"), "mitre")
        # the plate on the front
        m.quad((0.13, 0.045, 1.83), (0.13, -0.045, 1.83), (0.115, -0.03, 1.93), (0.115, 0.03, 1.93), "brass", None, face=(1.0, 0.0, 0.3))
        box(m, (0.03, 0.0, 2.085), 0.045, 0.045, 0.045, "accent", "tuft")
    m.var = 0


def grenade_part(m, d, s="R"):
    """A grenade in the fist: an iron ball and its fuse."""
    if d == 2:
        return
    w = WRIST[s]
    c = add(w, (0.03, 0.0, 0.075))
    rs = [ring((c[0], c[1], c[2] - 0.05), 0.02, 0.02, 5), ring(c, 0.055, 0.055, 5), ring((c[0], c[1], c[2] + 0.05), 0.02, 0.02, 5)]
    tube(m, rs, "gun", "ball", cap0=True, cap1=True)
    if d == 0:
        box(m, (c[0], c[1], c[2] + 0.07), 0.015, 0.015, 0.04, "brass")


def remap(m, t, mp=None, drop=()):
    """Append mesh t to m with its paints changed by mp; faces whose variety group is in `drop` left out."""
    for f in t.f:
        if ((f[6] // 4) % 8) in drop:
            continue
        f[3] = (mp or {}).get(f[3], f[3])
        m.f.append(f)


def head_of(m, d, skin="skin", hair="hair", shaven=False, bald=False):
    """head() in other tones (a people's fixed ones are not varied by the man), clean shaven, or tonsured (the hair a ring round the skull)."""
    t = Mesh()
    head(t, d)
    if bald:
        t.f = [f for f in t.f if not (f[3] == "hair" and f[4] == "hair")]
        if d < 2:
            n = sides(d, 8, 6, 4)
            tube(t, [ring((0.004, 0.0, 1.68), 0.118, 0.106, n), ring((0.004, 0.0, 1.745), 0.116, 0.104, n)], "hair", "ton", skip=lambda i, j: j in (0, n - 1))
    remap(m, t, {"skin": skin, "hair": hair}, drop=(V_BEARD, V_MOUSTACHE) if shaven else ())


def feathers(m, d, n=9, h=0.3, z=1.72, a0=0.0, a1=360.0, lean=0.3, mats=("accent", "secondary"), band="secondary"):
    """A headband and a ring (or a fan: a0 to a1 degrees, 0 the front, counter-clockwise) of upright feathers."""
    m.var = V_HAT
    ns = sides(d, 8, 6, 4)
    if d < 2:
        tube(m, [ring((0.004, 0.0, z), 0.122, 0.11, ns), ring((0.004, 0.0, z + 0.04), 0.121, 0.109, ns)], band, "hband")
    cnt = n if d < 2 else max(3, n // 2)
    full = (a1 - a0) >= 359.0
    for k in range(cnt):
        th = math.radians(a0 + (a1 - a0) * (k / cnt if full else k / max(cnt - 1, 1)))
        out = (math.cos(th), math.sin(th), 0.0)
        tan = (-math.sin(th), math.cos(th), 0.0)
        base = (0.004 + 0.118 * out[0], 0.106 * out[1], z + 0.03)
        tip = add(add(base, (0.0, 0.0, h)), mul(out, lean * h))
        w = 0.034 if d < 2 else 0.06
        mt = mats[k % len(mats)]
        b0, b1, t0, t1 = add(base, mul(tan, -w * 0.6)), add(base, mul(tan, w * 0.6)), add(tip, mul(tan, w)), add(tip, mul(tan, -w))
        pk = add(tip, (0.0, 0.0, 0.06))
        for sg in (1.0, -1.0):
            m.quad(b0, b1, t0, t1, mt, None, (0.8, 0.8, 1.0, 1.0), face=mul(out, sg))
            if d == 0:
                m.tri(t1, t0, pk, mt, None, 1.0, face=mul(out, sg))
    m.var = 0


def loincloth(m, d, mat="primary", skin="skin_n"):
    """A breechclout: a wrap round the hips, a flap before and behind."""
    coat_skirt(m, d, mat=mat, turn=None, rows=[(1.02, 0.132, 0.187, 0.0), (0.88, 0.152, 0.205, -0.004)])
    if d == 2:
        return
    for x, fx in ((0.15, 1.0), (-0.155, -1.0)):
        a, b, c, e = (x, 0.085, 0.98), (x, -0.085, 0.98), (x + 0.02 * fx, -0.1, 0.6), (x + 0.02 * fx, 0.1, 0.6)
        m.quad(a, b, c, e, mat, None, (1.0, 1.0, 0.85, 0.85), face=(fx, 0.0, 0.0))
        m.quad(a, b, c, e, mat, None, 0.6, face=(-fx, 0.0, 0.0))


def paint_band(m, d, z0, z1, mat="secondary"):
    """A band of paint (or a belt, a necklace) round the trunk between two heights."""
    if d == 2:
        return
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    rs = []
    for z in (z0, z1):
        rx, ry, xo = torso_at(z)
        rs.append(ring((xo, 0.0, z), rx + 0.006, ry + 0.006, n, ph))
    tube(m, rs, mat, "pband")


def armband(m, d, s, mat="secondary"):
    if d == 2:
        return
    limb(m, SHOULDER[s], ELBOW[s], [(0.45, 0.094), (0.58, 0.092)], sides(d, 6, 5, 3), mat, "aband", up=(1.0, 0.0, 0.0))


@thin
def bar_part(m, d, a, b, half, thick, mat, s="R", n=4, teeth=None, cap=True):
    """A straight piece in the fist (offsets from the wrist): a -> b, half its half width at each end, thick its half thickness;
    teeth: a paint for a row of points along both edges (a macuahuitl's obsidian)."""
    w = WRIST[s]
    pa, pb = add(w, a), add(w, b)
    t = norm(sub(pb, pa))
    nr = norm(cross((0.0, 1.0, 0.0), t))
    rs = []
    for c, h in ((pa, half[0]), (pb, half[1])):
        if n == 4:
            rs.append([add(c, mul(nr, h)), add(c, (0.0, thick, 0.0)), add(c, mul(nr, -h)), add(c, (0.0, -thick, 0.0))])
        else:
            rs.append(ring(c, h, thick, n, 0.0, nr, (0.0, 1.0, 0.0)))
    tube(m, rs, mat, None, cap0=cap, cap1=cap)
    if teeth and d == 0:
        ln = length(sub(pb, pa))
        for k in range(5):
            f0 = 0.3 + 0.13 * k
            c0, c1, cm = add(pa, mul(t, ln * f0)), add(pa, mul(t, ln * (f0 + 0.11))), add(pa, mul(t, ln * (f0 + 0.055)))
            h = mix(half[0], half[1], f0)
            for sg in (1.0, -1.0):
                tp = add(cm, mul(nr, sg * (h + 0.035)))
                for fs in (1.0, -1.0):
                    m.tri(add(c0, mul(nr, sg * h * 0.9)), add(c1, mul(nr, sg * h * 0.9)), tp, teeth, None, 1.0, face=(0.0, fs, 0.0))


@thin
def bow_part(m, d):
    """A long bow in the left fist, upright, its string behind it."""
    w = WRIST["L"]
    pts = [(-0.14, 0.0, -0.62), (-0.04, 0.0, -0.34), (0.03, 0.0, 0.0), (-0.04, 0.0, 0.34), (-0.14, 0.0, 0.62)]
    cs = [add(w, q) for q in pts]
    if d == 2:
        cs = [cs[0], cs[2], cs[4]]
    rs = [ring(c, 0.016 if d == 0 else 0.022, 0.016 if d == 0 else 0.022, 3, 0.0, (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)) for c in cs]
    tube(m, rs, "wood", "bow", cap0=True, cap1=True)
    if d < 2:
        a, b = cs[0], cs[-1]
        for sg in (1.0, -1.0):
            m.quad(add(a, (0.0, -0.004, 0.0)), add(a, (0.0, 0.004, 0.0)), add(b, (0.0, 0.004, 0.0)), add(b, (0.0, -0.004, 0.0)), "quill", None, face=(sg, 0.0, 0.0))
            m.quad(add(a, (-0.004, 0.0, 0.0)), add(a, (0.004, 0.0, 0.0)), add(b, (0.004, 0.0, 0.0)), add(b, (-0.004, 0.0, 0.0)), "quill", None, face=(0.0, sg, 0.0))


def on_back(m, d, kind):
    """What a man carries across his back (rest space, on the trunk): "quiver", "javelins" (two spares), "darts" (a bundle), "musket"."""
    if d == 2:
        return
    if kind == "musket":
        m.take(musket_local(d), place(*SLUNG))
        return
    fn = place((-0.2, -0.04, 1.22), (0.0, 0.4, 0.92), (-1.0, 0.0, 0.0))
    t = Mesh()
    if kind == "quiver":
        limb(t, (-0.3, 0.0, 0.0), (0.22, 0.0, 0.0), [(0.0, 0.04), (1.0, 0.05)], 5, "hide", "quiver", cap0=True, cap1=True)
        for dy in (-0.025, 0.0, 0.025):
            box(t, (0.27, dy, 0.0), 0.1, 0.012, 0.05, "quill")
    else:
        for q, dy in enumerate((-0.035, 0.035) if kind == "javelins" else (-0.03, 0.0, 0.03)):
            limb(t, (-0.75, dy, 0.0), (0.55, dy, 0.0), [(0.0, 0.014), (1.0, 0.014)], 3, "wood", None)
            limb(t, (0.55, dy, 0.0), (0.75, dy, 0.0), [(0.0, 0.028, 0.01), (1.0, 0.0)], 3, "obsidian" if kind == "darts" else "steel", None)
        if kind == "darts":
            box(t, (-0.1, 0.0, 0.0), 0.06, 0.1, 0.05, "rope")
    m.take(t, fn)


def cape(m, d, mat="secondary"):
    """A short cape hanging from the shoulders down the back."""
    if d == 2:
        return
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    rows = [(1.47, 0.14, 0.24, -0.01), (1.2, 0.2, 0.3, -0.05), (0.92, 0.23, 0.33, -0.08)]
    rings = [ring((r[3], 0.0, r[0]), r[1], r[2], n, ph) for r in rows]
    half = n // 2
    tube(m, rings, mat, "cape", sh=[1.0, 0.95, 0.85], skip=lambda i, j: not (half // 2 <= j < half // 2 + half))


def hood(m, d, mat="habit"):
    """A cowl thrown back on the shoulders."""
    if d == 2:
        return
    limb(m, (-0.1, 0.0, 1.5), (-0.24, 0.0, 1.3), [(0.0, 0.1, 0.15), (0.6, 0.11, 0.14), (1.0, 0.0)], sides(d, 6, 5, 3), mat, "hood", up=(1.0, 0.0, 0.0), sh=[1.0, 0.9, 0.75])


def pike_local(d, length=5.2):
    """The pike in its own frame: the butt at the origin, +X to the point."""
    m = Mesh()
    n = sides(d, 5, 4, 3)
    head = 0.38
    # (the shaft is cast thicker at the mid and far details: a true 5 cm pole is under a pixel at the game's normal zoom)
    limb(m, (0.0, 0.0, 0.0), (length - head, 0.0, 0.0), [(0.0, 0.02), (0.02, 0.026), (0.5, 0.026), (1.0, 0.02)] if d == 0 else [(0.0, 0.034 + 0.012 * (d - 1)), (1.0, 0.03 + 0.012 * (d - 1))],
         n, "ash", "shaft", cap0=True)
    # the leaf-shaped head, and (hero) the langets down the shaft
    x0 = length - head
    if d == 2:
        limb(m, (x0, 0.0, 0.0), (length, 0.0, 0.0), [(0.0, 0.045), (1.0, 0.0)], 3, "steel", None)
        return m
    limb(m, (x0, 0.0, 0.0), (length, 0.0, 0.0), [(0.0, 0.022, 0.022), (0.25, 0.05, 0.012), (1.0, 0.0)], 4, "steel", None, cap0=True)
    if d == 0:
        limb(m, (x0 - 0.5, 0.0, 0.0), (x0, 0.0, 0.0), [(0.0, 0.03, 0.012), (1.0, 0.03, 0.012)], 4, "steel", None)
    return m


@thin
def sword_part(m, d):
    """A short sword in the right fist (rest space, on the right forearm): the blade forward and a little up."""
    w = WRIST["R"]
    tip = (w[0] + 0.74, w[1], w[2] + 0.1)
    t, u, v = frame(w, tip)
    limb(m, add(w, mul(t, 0.07)), tip, [(0.0, 0.042, 0.012), (0.85, 0.03, 0.009), (1.0, 0.0)], 4, "steel", None, cap0=True)
    if d < 2:
        g = add(w, mul(t, 0.06))
        limb(m, g, add(g, mul(t, 0.018)), [(0.0, 0.085, 0.03), (1.0, 0.085, 0.03)], 4, "brass", None, ph=math.pi / 4, cap0=True, cap1=True)
        limb(m, add(w, mul(t, -0.09)), add(w, mul(t, -0.05)), [(0.0, 0.024), (1.0, 0.03)], 4, "brass", None, cap0=True, cap1=True)


# ---------------------------------------------------------------- the figures

def musketeers(d):
    """{slot: mesh}: the slot a bone of the rig, or the figure's own ("musket", "bayonet": pose() says where they are each frame)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d)
    bandolier(P("spine"), d)
    coat_skirt(P("hips"), d)
    sash(P("hips"), d)
    sword(P("hips"), d)
    pouch(P("hips"), d)
    head(P("head"), d)
    tricorne(P("head"), d)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s)
        arm_fore(P("forearm." + s), d, s)
        leg_upper(P("thigh." + s), d, s)
        leg_lower(P("shin." + s), d, s)
    P("musket").take(musket_local(d))
    P("bayonet").take(bayonet_local(d))
    return {k: v for k, v in parts.items() if v.f}


def w_pikemen(d):
    """The tercio pikeman: comb morion, buff coat with a steel gorget, the faction's sleeves and breeches, a sash, a hanger, a 5 m pike.
    Own slots: "pike" (the base set), "sword" (the melee set: the short sword drawn, the pike left behind)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat="buff", collar="gorget", buttons=False)
    coat_skirt(P("hips"), d, mat="buff", turn=None, rows=[(1.02, 0.135, 0.19, 0.0), (0.86, 0.185, 0.25, -0.01), (0.7, 0.215, 0.28, -0.02)])
    sash(P("hips"), d)
    sword(P("hips"), d)
    head(P("head"), d)
    morion(P("head"), d)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s)
        arm_fore(P("forearm." + s), d, s, cuff="buff", hand="buff", wide=0.5)
        leg_upper(P("thigh." + s), d, s, mat="primary", far=True)
        leg_lower(P("shin." + s), d, s)
    P("pike").take(pike_local(d))
    if d < 2:
        sword_part(P("sword"), d)
    return {k: v for k, v in parts.items() if v.f}


SEAT = [(1.02, 0.135, 0.19, 0.0), (0.84, 0.165, 0.22, -0.005)]     # the seat of the breeches, for a figure without a coat's skirt


def buccaneers(d):
    """The Hispaniola hunter: a knotted head cloth, a rawhide vest over a short-sleeved shirt, bare forearms, crossed belts, a machete, canvas breeches,
    bare shins and hide shoes, a very long fusil (own slot "musket": the musketeer's drill)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat="linen", collar=None, buttons=False)
    vest(P("spine"), d, "hide")
    bandolier(P("spine"), d, charges=False)
    bandolier(P("spine"), d, charges=False, flip=True)
    coat_skirt(P("hips"), d, mat="canvas", turn=None, rows=SEAT)
    sash(P("hips"), d)
    sword(P("hips"), d)
    pouch(P("hips"), d)
    head(P("head"), d)
    bandana(P("head"), d, "primary")
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat="skin", cap="linen")
        arm_fore(P("forearm." + s), d, s, mat="skin", cuff=None)
        leg_upper(P("thigh." + s), d, s, mat="canvas", far=True)
        leg_lower(P("shin." + s), d, s, hose="skin", shoe="hide")
    P("musket").take(musket_local(d, muzzle=1.45))
    return {k: v for k, v in parts.items() if v.f}


def rodeleros(d):
    """The Spanish sword-and-buckler man: comb morion, a steel breast and pauldrons over a buff coat, the faction's sleeves and breeches, the big
    round rodela on the left arm, a long sword in the right fist (both on the rig's own bones: its cut and guard are the rig's)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat="steel", collar="gorget", buttons=False)
    coat_skirt(P("hips"), d, mat="buff", turn=None, rows=[(1.02, 0.135, 0.19, 0.0), (0.86, 0.185, 0.25, -0.01), (0.7, 0.215, 0.28, -0.02)])
    sword(P("hips"), d)
    head(P("head"), d)
    morion(P("head"), d)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, cap="steel")
        arm_fore(P("forearm." + s), d, s, cuff="buff", hand="buff", wide=0.5)
        leg_upper(P("thigh." + s), d, s, mat="primary", far=True)
        leg_lower(P("shin." + s), d, s)
    rodela(P("forearm.L"), d)
    blade_part(P("forearm.R"), d, [(0.07, 0.0, 0.01), (0.5, 0.0, 0.07), (0.95, 0.0, 0.13), (1.08, 0.0, 0.15)], [0.03, 0.026, 0.02, 0.0])
    return {k: v for k, v in parts.items() if v.f}


def cutlass(d):
    """The boarding party: a knotted head cloth, an open waistcoat over a bare chest, a wide sash with two pistols, canvas breeches, bare legs and
    feet, a broad curved cutlass in the right fist and a boarding axe in the left (the rig's bones)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat="skin", collar=None, buttons=False)
    vest(P("spine"), d, "primary")
    coat_skirt(P("hips"), d, mat="canvas", turn=None, rows=SEAT)
    sash(P("hips"), d)
    pistols(P("hips"), d)
    head(P("head"), d)
    bandana(P("head"), d, "secondary")
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat="skin")
        arm_fore(P("forearm." + s), d, s, mat="skin", cuff=None)
        leg_upper(P("thigh." + s), d, s, mat="canvas", far=True)
        leg_lower(P("shin." + s), d, s, hose="skin", shoe="skin")
    blade_part(P("forearm.R"), d, [(0.07, 0.0, 0.01), (0.36, 0.0, 0.05), (0.62, 0.0, 0.14), (0.8, 0.0, 0.27)], [0.036, 0.055, 0.05, 0.0])
    axe_part(P("forearm.L"), d)
    return {k: v for k, v in parts.items() if v.f}


CUTLASS = ([(0.07, 0.0, 0.01), (0.36, 0.0, 0.05), (0.62, 0.0, 0.14), (0.8, 0.0, 0.27)], [0.036, 0.055, 0.05, 0.0])
SLUNG = ((-0.18, -0.02, 1.2), (0.0, 0.42, 0.9), (-1.0, 0.0, 0.0))     # a piece slung across the back (rest space, on the trunk)


def marines(d):
    """The sea soldier: a round hat, a short sea coat with broad cuffs, a white crossbelt and a cartridge box, wide canvas slops, a cutlass at the belt,
    the musket (own slot: the musketeer's drill; slung on the back in the melee set, where the cutlass, own slot, is in the fist)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d)
    bandolier(P("spine"), d, charges=False)
    for f in P("spine").f:
        if f[3] == "leather":
            f[3] = "linen"
    coat_skirt(P("hips"), d, rows=[(1.02, 0.13, 0.185, 0.0), (0.9, 0.17, 0.235, -0.008), (0.78, 0.2, 0.265, -0.015)])
    sword(P("hips"), d)
    pouch(P("hips"), d)
    head(P("head"), d)
    round_hat(P("head"), d)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s)
        arm_fore(P("forearm." + s), d, s, wide=1.2)
        leg_upper(P("thigh." + s), d, s, mat="canvas", far=True)
        leg_lower(P("shin." + s), d, s)
    P("musket").take(musket_local(d))
    if d < 2:
        blade_part(P("cutlass"), d, CUTLASS[0], CUTLASS[1])
    return {k: v for k, v in parts.items() if v.f}


def grenadiers(d):
    """The grenadier: the tall cap, a coat with bright turn-backs and cuffs, a crossbelt and a big pouch of grenades, the musket slung on the back, a
    grenade in the fist (own slot: gone while it flies); the melee set draws the hanger (own slot)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d)
    bandolier(P("spine"), d, charges=False, flip=True)
    P("spine").take(musket_local(min(d, 1) if d < 2 else 2), place(*SLUNG))
    coat_skirt(P("hips"), d)
    sash(P("hips"), d)
    sword(P("hips"), d)
    if d == 0:
        box(P("hips"), (-0.02, 0.26, 0.9), 0.16, 0.07, 0.15, "leather", None, top=(0.15, 0.06))
    head(P("head"), d)
    mitre(P("head"), d)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s)
        arm_fore(P("forearm." + s), d, s)
        leg_upper(P("thigh." + s), d, s)
        leg_lower(P("shin." + s), d, s)
    grenade_part(P("grenade"), d)
    if d < 2:
        sword_part(P("sword"), d)
    return {k: v for k, v in parts.items() if v.f}


def colonial_militia(d):
    """The ragged levy: each man one of three hats (a farmer's straw, a slouch felt, a knitted cap), shirtsleeves and a drab vest, canvas breeches, bare
    shins and feet, a powder horn, a musket (own slot: the musketeer's drill; the melee set clubs it)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat="linen", collar=None, buttons=False)
    vest(P("spine"), d, "drab")
    bandolier(P("spine"), d, charges=False)
    coat_skirt(P("hips"), d, mat="canvas", turn=None, rows=SEAT)
    sash(P("hips"), d)
    pouch(P("hips"), d)
    head(P("head"), d)
    round_hat(P("head"), d, mat="straw", band=None, brim=0.26, crown=0.09, grp=V_ALT)
    if d < 2:
        round_hat(P("head"), d, mat="felt", band="primary", brim=0.24, crown=0.11, grp=V_ALT + 1, droop=0.03)
        soft_cap(P("head"), d, mat="primary", grp=V_ALT + 2)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat="linen")
        arm_fore(P("forearm." + s), d, s, mat="linen", cuff=None)
        leg_upper(P("thigh." + s), d, s, mat="canvas", far=True)
        leg_lower(P("shin." + s), d, s, hose="skin", shoe="skin")
    P("musket").take(musket_local(d))
    return {k: v for k, v in parts.items() if v.f}


def coureurs(d):
    """The forest runner: a fur cap with the tail behind, a fringed hide coat to the knee, a long sash in the faction's colour with knotted tails, a
    powder horn, hide leggings and moccasins, a very long trade musket (own slot: the musketeer's drill)."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat="hide", collar=None, buttons=False)
    bandolier(P("spine"), d, charges=False)
    coat_skirt(P("hips"), d, mat="hide", turn=None)
    if d < 2:
        # the fringe along the hem
        n = sides(d, 8, 6, 4)
        tube(P("hips"), [ring((-0.03, 0.0, 0.585), 0.243, 0.308, n, math.pi / n), ring((-0.03, 0.0, 0.53), 0.25, 0.315, n, math.pi / n)], "canvas", "fringe", sh=[1.0, 0.85])
    sash(P("hips"), d)
    for f in P("hips").f:
        if f[3] == "secondary":
            f[3] = "primary"
    pouch(P("hips"), d)
    head(P("head"), d)
    soft_cap(P("head"), d, mat="fur", tail="fur")
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat="hide")
        arm_fore(P("forearm." + s), d, s, mat="hide", cuff="canvas", wide=0.3)
        leg_upper(P("thigh." + s), d, s, mat="hide")
        leg_lower(P("shin." + s), d, s, hose="hide", shoe="hide")
    P("musket").take(musket_local(d, muzzle=1.4))
    return {k: v for k, v in parts.items() if v.f}


def _body(parts, d, skin, trunk=None, arms=None, legs=None, feet=None, hips=None):
    """The bare body of the lightly clad figures: trunk, arms, thighs, shins and feet in `skin` unless a paint is given."""
    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat=trunk or skin, collar=None, buttons=False)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat=arms or skin)
        arm_fore(P("forearm." + s), d, s, mat=arms or skin, cuff=None, hand=skin)
        leg_upper(P("thigh." + s), d, s, mat=legs or skin, far=True)
        leg_lower(P("shin." + s), d, s, hose=legs or skin, shoe=feet or skin)
    if hips:
        coat_skirt(P("hips"), d, mat=hips, turn=None, rows=SEAT)
    return P


def _native(d, feather_args, skin="skin_n"):
    parts = {}
    P = _body(parts, d, skin)
    loincloth(P("hips"), d)
    paint_band(P("spine"), d, 1.26, 1.31)
    paint_band(P("spine"), d, 1.12, 1.15, "primary")
    armband(P("upper_arm.L"), d, "L")
    head_of(P("head"), d, skin=skin, hair="hair_b", shaven=True)
    if feather_args is not None:
        feathers(P("head"), d, **feather_args)
    return parts, P


def _done(parts):
    return {k: v for k, v in parts.items() if v.f}


MACUAHUITL = ((0.07, 0.0, 0.01), (0.8, 0.0, 0.12))


def native_warriors(d):
    """The Caribbean / Maya warrior: a bare painted torso, a ring of tall feathers, a breechclout, a round woven shield and a macuahuitl."""
    parts, P = _native(d, {"n": 9, "h": 0.3})
    rodela(P("forearm.L"), d, k=0.8, boss="straw")
    bar_part(P("forearm.R"), d, MACUAHUITL[0], MACUAHUITL[1], (0.03, 0.055), 0.016, "wood", teeth="obsidian")
    return _done(parts)


def native_bowmen(d):
    """The bowman: a bare painted torso, a feather headdress, a quiver on the back, a long bow in the left fist (the rig's draw)."""
    parts, P = _native(d, {"n": 7, "h": 0.24})
    on_back(P("spine"), d, "quiver")
    bow_part(P("forearm.L"), d)
    return _done(parts)


def canoe_raiders(d):
    """The river and coast raider: a painted bare torso, a short ring of feathers, a javelin in the throwing hand and two across the back."""
    parts, P = _native(d, {"n": 9, "h": 0.16})
    on_back(P("spine"), d, "javelins")
    bar_part(P("forearm.R"), d, (-0.8, 0.0, -0.04), (0.6, 0.0, 0.03), (0.015, 0.015), 0.015, "wood", n=3)
    bar_part(P("forearm.R"), d, (0.6, 0.0, 0.03), (0.86, 0.0, 0.045), (0.03, 0.002), 0.008, "steel", cap=False)
    return _done(parts)


def atlatl(d):
    """The Itza dart thrower: a light headdress, the carved thrower in the hand with a dart laid in it, a bundle of darts across the back."""
    parts, P = _native(d, {"n": 4, "h": 0.2, "a0": 100.0, "a1": 260.0})
    on_back(P("spine"), d, "darts")
    bar_part(P("forearm.R"), d, (-0.04, 0.0, 0.02), (0.6, 0.0, 0.06), (0.018, 0.012), 0.014, "wood")
    bar_part(P("forearm.R"), d, (-0.7, 0.0, 0.04), (0.72, 0.0, 0.085), (0.012, 0.012), 0.012, "ash", n=3)
    bar_part(P("forearm.R"), d, (0.72, 0.0, 0.085), (0.95, 0.0, 0.095), (0.028, 0.002), 0.008, "obsidian", cap=False)
    return _done(parts)


def w_slingers(d):
    """The native slinger: a plain headband with one feather, a woven sling in the right hand, a net bag of river stones."""
    parts, P = _native(d, {"n": 1, "h": 0.22, "a0": 150.0, "a1": 150.0})
    bar_part(P("forearm.R"), d, (0.02, 0.0, 0.0), (0.62, 0.0, 0.0), (0.008, 0.008), 0.008, "rope", n=3)
    if d < 2:
        w = WRIST["R"]
        box(P("forearm.R"), add(w, (0.66, 0.0, 0.0)), 0.09, 0.07, 0.05, "hide")
        box(P("hips"), (0.0, -0.24, 0.9), 0.14, 0.07, 0.16, "rope", None, top=(0.1, 0.05))
    return _done(parts)


def torch_raiders(d):
    """The Miskito raider: three feathers in a headband, a trade axe in the right hand, a burning torch in the left, two clay fire pots at the belt."""
    parts, P = _native(d, {"n": 3, "h": 0.22, "a0": 140.0, "a1": 220.0})
    axe_part(P("forearm.R"), d, s="R")
    bar_part(P("forearm.L"), d, (0.0, 0.0, -0.12), (0.1, 0.0, 0.42), (0.02, 0.022), 0.02, "wood")
    w = WRIST["L"]
    limb(P("forearm.L"), add(w, (0.1, 0.0, 0.4)), add(w, (0.13, 0.0, 0.72)), [(0.0, 0.05), (0.35, 0.065), (1.0, 0.0)], sides(d, 5, 4, 3),
         lambda i, j: "ember" if i == 0 else "flame", "fire")
    if d < 2:
        for sg in (1.0, -1.0):
            box(P("hips"), (0.02, sg * 0.25, 0.92), 0.1, 0.09, 0.1, "clay", "pot", top=(0.06, 0.05))
    return _done(parts)


def holcan(d):
    """The Maya elite: quilted cotton armour and skirt, a tall fan of feathers on a cotton cap, a long macuahuitl in both hands (the left arm is solved to it)."""
    parts = {}
    P = _body(parts, d, "skin_n", trunk="cotton")
    coat_skirt(P("hips"), d, mat="cotton", turn=None, rows=[(1.02, 0.135, 0.19, 0.0), (0.88, 0.18, 0.245, -0.01), (0.72, 0.21, 0.275, -0.02)])
    paint_band(P("spine"), d, 1.3, 1.34, "primary")
    paint_band(P("spine"), d, 1.14, 1.18, "primary")
    sash(P("hips"), d)
    head_of(P("head"), d, skin="skin_n", hair="hair_b", shaven=True)
    soft_cap(P("head"), d, mat="cotton")
    P("head").f = [f for f in P("head").f if f[4] != "tip"]
    feathers(P("head"), d, n=9, h=0.46, z=1.76, a0=70.0, a1=290.0, lean=0.22, mats=("primary", "accent", "secondary"))
    bar_part(P("forearm.R"), d, (-0.14, 0.0, -0.02), (1.02, 0.0, 0.14), (0.028, 0.06), 0.018, "wood", teeth="obsidian")
    return _done(parts)


def shaman(d):
    """The native shaman: a tall fan of feathers, a bone necklace, a feathered cape, a staff hung with rattles in the right hand and a gourd rattle in the left."""
    parts, P = _native(d, {"n": 11, "h": 0.42, "a0": 60.0, "a1": 300.0, "lean": 0.25, "mats": ("accent", "secondary", "primary")})
    cape(P("spine"), d, "secondary")
    paint_band(P("spine"), d, 1.4, 1.43, "bone")
    w = WRIST["R"]
    bar_part(P("forearm.R"), d, (0.0, 0.0, -0.88), (0.16, -0.01, 0.92), (0.02, 0.018), 0.02, "wood", n=4)
    if d < 2:
        box(P("forearm.R"), add(w, (0.16, -0.01, 0.95)), 0.07, 0.07, 0.09, "bronze")
        for dy in (-0.12, 0.12):
            box(P("forearm.R"), add(w, (0.15, dy, 0.7)), 0.06, 0.06, 0.08, "accent")
        box(P("forearm.L"), add(WRIST["L"], (0.08, 0.0, 0.07)), 0.1, 0.1, 0.11, "accent")
    return _done(parts)


def maroons(d):
    """The escaped-slave guerrilla: a head cloth, cut-off canvas breeches and a rope belt, a machete in the hand; one man in three wears a torn shirt,
    one in three has a captured musket slung on his back."""
    parts = {}
    P = _body(parts, d, "skin_m", hips="canvas", legs=None)
    for s in ("L", "R"):
        P("thigh." + s).f = []
        leg_upper(P("thigh." + s), d, s, mat="canvas", far=True)
    paint_band(P("hips"), d, 1.0, 1.03, "rope")
    head_of(P("head"), d, skin="skin_m", hair="hair_b")
    bandana(P("head"), d, "primary")
    if d < 2:
        sp = P("spine")
        sp.var = 4 * V_ALT
        vest(sp, d, "linen")
        sp.var = 4 * (V_ALT + 1)
        on_back(sp, d, "musket")
        sp.var = 0
    blade_part(P("forearm.R"), d, [(0.07, 0.0, 0.01), (0.4, 0.0, 0.05), (0.72, 0.0, 0.1), (0.84, 0.0, 0.13)], [0.03, 0.04, 0.048, 0.0], guard=None)
    return _done(parts)


def w_crew(d):
    """The gunner: a knotted bandana, shirtsleeves under an open waistcoat and breeches in the faction's colour, a leather apron, a
    pouch; no weapon (the rig's work at the gun)."""
    parts = {}
    P = _body(parts, d, "skin", trunk="linen", arms="linen", legs="primary", feet="shoe", hips="primary")
    vest(P("spine"), d, "primary")
    for s in ("L", "R"):
        P("shin." + s).f = []
        leg_lower(P("shin." + s), d, s)
    if d < 2:
        # the apron: a bib on the chest, a skirt to the knee in front
        n = sides(d, 8, 6, 4)
        ph = math.pi / n
        fr = (n - 1, 0, n - 2)
        rows = [TORSO[0], TORSO[1], (1.36, 0.155, 0.215, 0.012)]
        tube(P("spine"), [ring((r[3] + 0.004, 0.0, r[0]), r[1] + 0.012, r[2] + 0.012, n, ph) for r in rows], "leather", "bib", skip=lambda i, j: j != n - 1)
        rows = [(1.03, 0.14, 0.195, 0.0), (0.84, 0.18, 0.235, 0.0), (0.56, 0.2, 0.25, 0.0)]
        tube(P("hips"), [ring((r[3] + 0.004, 0.0, r[0]), r[1] + 0.012, r[2] + 0.012, n, ph) for r in rows], "leather", "apron", sh=[1.0, 1.0, 0.85], skip=lambda i, j: j not in fr)
    pouch(P("hips"), d)
    head(P("head"), d)
    bandana(P("head"), d, "primary")
    return _done(parts)


def boarding_grenadiers(d):
    """The boarding party's grenade men: the cutlass men's body with a crossbelt and a pouch, the cutlass in the right fist and a grenade in the left
    (own slot: gone while it flies)."""
    parts = cutlass(d)
    parts["forearm.L"].f = [f for f in parts["forearm.L"].f if f[3] not in ("steel", "wood")]
    if "spine" in parts:
        bandolier(parts["spine"], d, charges=False)
    if d == 0:
        box(parts["hips"], (-0.02, 0.26, 0.9), 0.16, 0.07, 0.15, "leather", None, top=(0.15, 0.06))
    g = Mesh()
    grenade_part(g, d, s="L")
    parts["grenade"] = g
    return _done(parts)


def sea_captain(d):
    """The ship's captain ashore: a broad plumed hat, a long laced sea coat with big cuffs and a sash, a crossbelt, two pistols at the belt, tall boots, a
    drawn cutlass."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d)
    bandolier(P("spine"), d, charges=False)
    coat_skirt(P("hips"), d)
    sash(P("hips"), d)
    pistols(P("hips"), d)
    head(P("head"), d)
    round_hat(P("head"), d, brim=0.27, crown=0.1, droop=0.02)
    if d < 2:
        hd = P("head")
        hd.var = V_HAT
        for k, (y, mt) in enumerate(((0.08, "accent"), (-0.04, "secondary"))):
            limb(hd, (0.02, y, 1.82), (-0.34, y + 0.06, 1.9 - 0.05 * k), [(0.0, 0.03, 0.02), (0.5, 0.065, 0.03), (1.0, 0.02, 0.012)], 4, mt, "plume", cap1=True)
        hd.var = 0
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s)
        arm_fore(P("forearm." + s), d, s, wide=1.3)
        leg_upper(P("thigh." + s), d, s)
        leg_lower(P("shin." + s), d, s, hose="boot", shoe="boot")
    blade_part(P("forearm.R"), d, CUTLASS[0], CUTLASS[1])
    return _done(parts)


def privateer(d):
    """The privateer: a cocked hat with a cockade, a coat, a bright sash and neck scarf, boots, a knife in one hand and a pistol in the other."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, collar=None)
    paint_band(P("spine"), d, 1.44, 1.5, "secondary")
    bandolier(P("spine"), d, charges=False)
    coat_skirt(P("hips"), d)
    sash(P("hips"), d)
    head(P("head"), d)
    tricorne(P("head"), d, plume=False)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s)
        arm_fore(P("forearm." + s), d, s)
        leg_upper(P("thigh." + s), d, s)
        leg_lower(P("shin." + s), d, s, hose="boot", shoe="boot")
    blade_part(P("forearm.R"), d, [(0.07, 0.0, 0.01), (0.3, 0.0, 0.04), (0.5, 0.0, 0.07)], [0.028, 0.024, 0.0], guard="felt")
    bar_part(P("forearm.L"), d, (0.0, 0.0, 0.03), (0.36, 0.0, 0.07), (0.022, 0.016), 0.018, "gun")
    return _done(parts)


def missionary(d):
    """The friar: a long brown habit with a cowl and a rope cord, a tonsured head, sandalled feet, a book in one hand and a tall cross held up in the other."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    coat_trunk(P("spine"), d, mat="habit", collar=None, buttons=False)
    hood(P("spine"), d)
    coat_skirt(P("hips"), d, mat="habit", turn=None, rows=[(1.02, 0.135, 0.19, 0.0), (0.6, 0.2, 0.255, -0.01), (0.13, 0.25, 0.3, -0.02)])
    paint_band(P("hips"), d, 0.99, 1.03, "rope")
    if d == 0:
        limb(P("hips"), (0.1, 0.17, 1.0), (0.13, 0.2, 0.6), [(0.0, 0.014), (0.9, 0.014), (1.0, 0.03)], 3, "rope", None, cap1=True)
    head_of(P("head"), d, bald=True)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat="habit")
        arm_fore(P("forearm." + s), d, s, mat="habit", cuff="habit", wide=0.9)
        leg_lower(P("shin." + s), d, s, hose="skin", shoe="hide")
    bar_part(P("forearm.R"), d, (0.0, 0.0, -0.45), (0.1, 0.0, 0.85), (0.02, 0.018), 0.02, "wood")
    bar_part(P("forearm.R"), d, (0.08, -0.2, 0.62), (0.08, 0.2, 0.62), (0.02, 0.02), 0.018, "bronze", n=4)
    if d < 2:
        box(P("forearm.L"), add(WRIST["L"], (0.06, 0.0, 0.05)), 0.07, 0.16, 0.2, "book")
    return _done(parts)


# ---------------------------------------------------------------- the horse and its rider
# A mounted figure is one figure: the horse on the horse rig's bones (body, neck, head, tail, leg.FL ... shin.BR) and the rider on the
# same armature's "r." bones (build.py riders_of: the humanoid rig seated at H_SEAT on the body). The rider's meshes are the foot
# figures' own, in the foot figure's rest space under "r." slots: the pose half folds the seat into his bones' matrices (_mount).
H_SEAT = (-0.08, 0.0, 0.66)
# the barrel from the buttock to the breast: (x, centre z, half width, half height)
BARREL = [(-0.9, 1.27, 0.1, 0.15), (-0.8, 1.25, 0.24, 0.29), (-0.6, 1.235, 0.3, 0.335), (-0.3, 1.2, 0.3, 0.32), (0.0, 1.17, 0.31, 0.33),
          (0.3, 1.18, 0.3, 0.34), (0.52, 1.21, 0.27, 0.36), (0.74, 1.24, 0.2, 0.31), (0.86, 1.27, 0.1, 0.17)]
STIRRUP = {"L": (0.14, 0.4, 1.02), "R": (0.14, -0.4, 1.02)}      # the rider's ankles (the horse's rest space, on its body)


def barrel_at(x):
    for i in range(len(BARREL) - 1):
        a, b = BARREL[i], BARREL[i + 1]
        if x <= b[0] or i == len(BARREL) - 2:
            t = min(max((x - a[0]) / (b[0] - a[0]), 0.0), 1.0)
            return mix(a[1], b[1], t), mix(a[2], b[2], t), mix(a[3], b[3], t)


def _over(x, n, grow, ph=0.0):
    zc, ry, rz = barrel_at(x)
    return ring((x, 0.0, zc), ry + grow, rz + grow, n, ph, (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))


def horse(parts, d, coat="hair", points="hair_b", cloth="primary", trim="secondary", holsters=False, stirrups=True):
    """The cavalry horse with its saddle, saddle cloth and bridle. coat "hair": each man's horse its own colour (the hair's pick: bay,
    black, chestnut, dun, sorrel, grey), the mane, the tail and the hooves dark."""
    def P(slot):
        return parts.setdefault(slot, Mesh())
    n = sides(d, 10, 8, 6)
    rows = [BARREL, [BARREL[i] for i in (0, 1, 2, 4, 6, 7, 8)], [BARREL[i] for i in (0, 2, 4, 6, 8)]][d]
    b = P("body")
    tube(b, [ring((x, 0.0, zc), ry, rz, n, 0.0, (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)) for x, zc, ry, rz in rows], coat, "barrel",
         sh=[0.8] + [1.0] * (len(rows) - 2) + [0.9], cap0=True, cap1=True)
    # the neck, its crest of mane, the head
    na, nb = (0.6, 0.0, 1.28), (1.02, 0.0, 1.84)
    nprof = [(-0.05, 0.19, 0.31), (0.3, 0.15, 0.25), (0.7, 0.105, 0.18), (1.0, 0.09, 0.145)]
    nn = sides(d, 8, 6, 4)
    nk = P("neck")
    limb(nk, na, nb, [nprof, [nprof[0], nprof[2], nprof[3]], [nprof[0], nprof[3]]][d], nn, coat, "neck", ph=math.pi / nn)
    if d < 2:
        limb(nk, (0.42, 0.0, 1.5), (0.915, 0.0, 1.925), [(0.0, 0.035, 0.05), (0.5, 0.045, 0.085), (1.0, 0.04, 0.07)], 4, points, "mane", cap0=True, cap1=True)
    else:
        limb(nk, (0.45, 0.0, 1.5), (0.915, 0.0, 1.925), [(0.0, 0.035, 0.06), (1.0, 0.035, 0.06)], 3, points, None, ph=math.pi / 2)
    ha, hb = (0.98, 0.0, 1.86), (1.46, 0.0, 1.55)
    hprof = [(-0.1, 0.07, 0.09), (0.12, 0.11, 0.15), (0.5, 0.088, 0.12), (0.85, 0.068, 0.088), (1.0, 0.06, 0.08)]
    hd = P("head")
    limb(hd, ha, hb, [hprof, [hprof[0], hprof[1], hprof[3], hprof[4]], [hprof[1], hprof[4]]][d], nn, coat, "hhead", ph=math.pi / nn,
         sh=[[1.0, 1.0, 1.0, 0.8, 0.6], [1.0, 1.0, 0.85, 0.6], [1.0, 0.7]][d], cap0=True, cap1=True)
    if d < 2:
        for sg in (1.0, -1.0):
            limb(hd, (1.0, sg * 0.06, 1.94), (0.99, sg * 0.095, 2.08), [(0.0, 0.034, 0.024), (1.0, 0.0)], 3, coat, None, sh=[0.85, 0.7])
        # the bridle: the headstall behind the ears, the noseband, and (hero) the cheek straps between them
        limb(hd, ha, hb, [(0.15, 0.115, 0.157), (0.2, 0.113, 0.154)], nn, "leather", None, ph=math.pi / nn)
        limb(hd, ha, hb, [(0.62, 0.086, 0.115), (0.68, 0.083, 0.11)], nn, "leather", None, ph=math.pi / nn)
    if d == 0:
        t, u, v = frame(ha, hb)
        for sg in (1.0, -1.0):
            a = add(lerp(ha, hb, 0.17), mul(u, sg * 0.112))
            c = add(lerp(ha, hb, 0.65), mul(u, sg * 0.085))
            limb(hd, a, c, [(0.0, 0.012), (1.0, 0.012)], 3, "leather", None)
            e = add(add(lerp(ha, hb, 0.3), mul(u, sg * 0.101)), mul(v, 0.05))
            hd.quad(add(e, mul(t, -0.02)), add(e, mul(t, 0.02)), add(add(e, mul(t, 0.02)), mul(v, 0.03)), add(add(e, mul(t, -0.02)), mul(v, 0.03)), "eye", None, face=(0.0, sg, 0.0))
    # the tail
    tl = P("tail")
    limb(tl, (-0.86, 0.0, 1.42), (-1.08, 0.0, 0.76), [[(0.0, 0.05), (0.25, 0.09), (0.75, 0.08), (1.0, 0.0)], [(0.0, 0.055), (0.4, 0.09), (1.0, 0.0)], [(0.0, 0.075), (1.0, 0.0)]][d],
         sides(d, 5, 4, 3), points, "tail")
    # the legs: the forearm and the cannon, the thigh and the hock's cannon; the hooves
    ln = sides(d, 6, 4, 3)
    for nm in ("FL", "FR", "BL", "BR"):
        y = 0.17 if nm[1] == "L" else -0.17
        if nm[0] == "F":
            a, k, f = (0.56, y, 1.05), (0.58, y, 0.55), (0.56, y, 0.06)
            up = [(-0.3, 0.12, 0.2), (0.0, 0.115, 0.185), (0.55, 0.08, 0.11), (1.0, 0.058, 0.07)]
        else:
            a, k, f = (-0.54, y, 1.08), (-0.7, y, 0.6), (-0.6, y, 0.06)
            up = [(-0.3, 0.13, 0.24), (0.0, 0.13, 0.235), (0.5, 0.095, 0.15), (1.0, 0.058, 0.075)]
        lg, sn = P("leg." + nm), P("shin." + nm)
        if d == 2:
            limb(lg, a, k, [up[0], up[3]], ln, coat, "leg", up=(1.0, 0.0, 0.0))
            limb(sn, k, f, [(0.0, 0.058, 0.07), (1.12, 0.058, 0.07)], ln, coat, "cannon", up=(1.0, 0.0, 0.0), sh=[1.0, 0.45])
            continue
        limb(lg, a, k, up if d == 0 else [up[0], up[2], up[3]], ln, coat, "leg", up=(1.0, 0.0, 0.0), sh=[1.0, 1.0, 1.0, 0.9] if d == 0 else None)
        limb(sn, k, f, [(0.0, 0.058, 0.07), (0.2, 0.045, 0.055), (0.78, 0.042, 0.05), (0.9, 0.055, 0.064)] if d == 0 else [(0.0, 0.058, 0.07), (0.25, 0.046, 0.056), (0.9, 0.054, 0.062)],
             ln, coat, "cannon", up=(1.0, 0.0, 0.0), sh=[0.9, 1.0, 0.95, 0.8] if d == 0 else [0.9, 1.0, 0.8])
        limb(sn, (f[0], y, 0.11), (f[0] + 0.012, y, 0.0), [(0.0, 0.055, 0.066), (1.0, 0.072, 0.09)], ln, "shoe", None, up=(1.0, 0.0, 0.0), cap0=True, cap1=True)
    # the saddle cloth over the back (the class's colour, its ends trimmed), the saddle, the girth and the stirrups
    keep = -0.6 if d < 2 else -0.4
    xs = [-0.53, -0.46, 0.22, 0.29] if d < 2 else [-0.5, 0.27]
    last = len(xs) - 2
    tube(b, [_over(x, n, 0.014) for x in xs], (lambda i, j: trim if i in (0, last) and last else cloth), "cloth",
         skip=lambda i, j: math.sin(2.0 * math.pi * (j + 0.5) / n) < keep)
    if d < 2:
        limb(b, (-0.36, 0.0, 1.525), (0.16, 0.0, 1.535), [(0.0, 0.15, 0.08), (0.12, 0.17, 0.05), (0.8, 0.16, 0.05), (1.0, 0.11, 0.095)], 6, "leather", "saddle", cap0=True, cap1=True)
    if d == 0:
        tube(b, [_over(0.04, n, 0.02), _over(0.12, n, 0.02)], "leather", "girth")
        for s in ("L", "R") if stirrups else ():
            st = STIRRUP[s]
            sg = 1.0 if s == "L" else -1.0
            limb(b, (0.0, sg * 0.2, 1.5), (st[0] + 0.03, st[1], st[2] - 0.06), [(0.0, 0.014, 0.006), (1.0, 0.014, 0.006)], 4, "leather", None, up=(1.0, 0.0, 0.0))
            box(b, (st[0] + 0.07, st[1], st[2] - 0.095), 0.16, 0.11, 0.02, "steel")
    if d < 2:
        # the reins: from the bit's two rings to the bridle hand, drawn a metre long and stretched by the pose (own slot "reins")
        rn = P("reins")
        for sg in (1.0, -1.0):
            limb(rn, (0.0, sg * 0.075, 0.0), (1.0, sg * 0.012, 0.0), [(0.0, 0.004, 0.011), (1.0, 0.004, 0.011)], 3, "leather", None, ph=math.pi / 2)
    if holsters and d < 2:
        for sg in (1.0, -1.0):
            limb(b, (0.27, sg * 0.2, 1.52), (0.42, sg * 0.25, 1.24), [(0.0, 0.055), (1.0, 0.036)], 5, "leather", "holster", cap0=True, cap1=True, sh=[1.0, 0.8])


def rider_slots(parts):
    """P for a rider's parts: his slots are the horse's armature's "r." bones."""
    def P(slot):
        return parts.setdefault("r." + slot, Mesh())
    return P


SEAT_R = [(1.02, 0.135, 0.19, 0.0), (0.86, 0.17, 0.225, -0.01)]


def coat_tails(m, d, mat="buff"):
    """A rider's coat skirts spread behind him over the horse's back, parted at the vent."""
    if d == 2:
        return
    for sg in (1.0, -1.0):
        a, b, c, e = (-0.1, sg * 0.02, 1.02), (-0.1, sg * 0.19, 1.0), (-0.47, sg * 0.3, 0.9), (-0.5, sg * 0.035, 0.915)
        m.quad(a, b, c, e, mat, "tails", (1.0, 1.0, 0.85, 0.85), face=(0.0, 0.0, 1.0))
        m.quad(b, c, (-0.45, sg * 0.325, 0.76), (-0.06, sg * 0.21, 0.84), mat, "tails", (1.0, 0.85, 0.75, 0.9), face=(0.0, sg, 0.2))
        m.tri(c, e, (-0.49, sg * 0.17, 0.8), mat, "tails", 0.75, face=(-1.0, 0.0, 0.0))


def cuirass(m, d):
    """A steel breast and back over the coat (at the far detail the trunk itself is painted steel)."""
    if d == 2:
        return
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    zs = [1.07, 1.2, 1.34, 1.445] if d == 0 else [1.07, 1.34, 1.445]
    rs = []
    for z in zs:
        rx, ry, xo = torso_at(z)
        rs.append(ring((xo + (0.012 if 1.1 < z < 1.4 else 0.0), 0.0, z), rx + 0.014, ry + 0.012, n, ph))
    tube(m, rs, "steel", "cuirass", sh=[0.85] + [1.0] * (len(zs) - 1))


def hat_plume(m, d, mat="accent", y=0.08, z=1.82, k=1.0):
    """A plume laid back from the hat's band."""
    if d == 2:
        return
    m.var = V_HAT + 4 * V_PLUME
    limb(m, (0.02, y, z), (-0.34 * k, y + 0.06, z + 0.08 * k), [(0.0, 0.03, 0.02), (0.5, 0.065, 0.03), (1.0, 0.02, 0.012)], 4, mat, "plume", cap1=True)
    m.var = 0


def lance_local(d, length=3.5):
    """The lance in its own frame: the butt at the origin, +X to the point, +Z the side its pennon flies to."""
    m = pike_local(d, length)
    xa = length - 0.42
    if d == 2:
        for sg in (1.0, -1.0):
            m.tri((xa, 0.0, 0.03), (xa, 0.0, 0.26), (xa - 0.5, 0.0, 0.14), "primary", None, face=(0.0, sg, 0.0))
        return m
    for sg in (1.0, -1.0):
        y = sg * 0.004
        m.tri((xa, y, 0.14), (xa, y, 0.27), (xa - 0.58, y, 0.25), "primary", None, face=(0.0, sg, 0.0))
        m.tri((xa, y, 0.14), (xa - 0.58, y, 0.25), (xa - 0.36, y, 0.14), "primary", None, face=(0.0, sg, 0.0))
        m.tri((xa, y, 0.14), (xa - 0.36, y, 0.14), (xa - 0.58, y, 0.03), "secondary", None, face=(0.0, sg, 0.0))
        m.tri((xa, y, 0.14), (xa - 0.58, y, 0.03), (xa, y, 0.01), "secondary", None, face=(0.0, sg, 0.0))
    return m


def lancers(d):
    """Colonial horse: a slouch hat with a long plume, a buff coat under a steel cuirass, the faction's sleeves, gauntlets, tall boots, a
    hanger, a 3.5 m lance with the faction's pennon. Own slot: "lance"."""
    parts = {}
    horse(parts, d)
    P = rider_slots(parts)
    coat_trunk(P("spine"), d, mat="steel" if d == 2 else "buff", collar="band", buttons=False)
    cuirass(P("spine"), d)
    coat_skirt(P("hips"), d, mat="buff", turn=None, rows=SEAT_R)
    coat_tails(P("hips"), d)
    sash(P("hips"), d)
    sword(P("hips"), d)
    head(P("head"), d)
    round_hat(P("head"), d, brim=0.25, crown=0.11, droop=0.03)
    hat_plume(P("head"), d)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s)
        arm_fore(P("forearm." + s), d, s, cuff="buff", hand="buff", wide=1.2)
        leg_upper(P("thigh." + s), d, s, mat="buff", far=True)
        leg_lower(P("shin." + s), d, s, hose="boot", shoe="boot")
    parts.setdefault("lance", Mesh()).take(lance_local(d))
    return _done(parts)


def pistol_local(d):
    """A wheel-lock pistol in its own frame: the grip at the origin, +X to the muzzle, +Z its top."""
    m = Mesh()
    if d == 2:
        limb(m, (-0.06, 0.0, -0.08), (0.44, 0.0, 0.03), [(0.0, 0.03), (1.0, 0.02)], 3, "gun", None, cap0=True, cap1=True)
        return m
    n = sides(d, 5, 4, 3)
    limb(m, (0.02, 0.0, 0.03), (0.46, 0.0, 0.03), [(0.0, 0.02), (1.0, 0.016)], n, "gun", "barrel", cap0=True, cap1=True)
    limb(m, (-0.01, 0.0, 0.0), (0.3, 0.0, 0.008), [(0.0, 0.024, 0.026), (1.0, 0.016, 0.018)], 4, "wood", "stock", cap1=True)
    limb(m, (0.02, 0.0, 0.01), (-0.1, 0.0, -0.15), [(0.0, 0.024, 0.028), (1.0, 0.02, 0.024)], 4, "wood", "grip", cap0=True)
    limb(m, (-0.1, 0.0, -0.15), (-0.125, 0.0, -0.185), [(0.0, 0.0), (0.5, 0.034), (1.0, 0.0)], 4, "brass", "ball")
    if d == 0:
        box(m, (0.09, -0.03, 0.02), 0.07, 0.02, 0.05, "steel")
    return m


BROADSWORD = ([(0.07, 0.0, 0.01), (0.5, 0.0, 0.055), (0.93, 0.0, 0.105), (1.02, 0.0, 0.115)], [0.03, 0.028, 0.022, 0.0])


def _horseman(d, trunk="primary", hat="slouch", tails="primary", holsters=False, collar="band", cross=True, sleeves="primary", cuff="secondary",
              hand="skin", wide=1.2, legs="buff", plume="accent"):
    parts = {}
    horse(parts, d, holsters=holsters)
    P = rider_slots(parts)
    coat_trunk(P("spine"), d, mat=trunk, collar=collar, buttons=trunk == "primary")
    if cross:
        bandolier(P("spine"), d, charges=False)
    coat_skirt(P("hips"), d, mat=tails, turn="secondary" if tails == "primary" else None, rows=SEAT_R)
    coat_tails(P("hips"), d, mat=tails)
    sash(P("hips"), d)
    head(P("head"), d)
    if hat == "morion":
        morion(P("head"), d)
    else:
        round_hat(P("head"), d, brim=0.25 if hat == "slouch" else 0.19, crown=0.11, droop=0.03 if hat == "slouch" else 0.0)
        hat_plume(P("head"), d, mat=plume, k=1.0 if hat == "slouch" else 0.7)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat=sleeves)
        arm_fore(P("forearm." + s), d, s, mat=sleeves, cuff=cuff, hand=hand, wide=wide)
        leg_upper(P("thigh." + s), d, s, mat=legs, far=True)
        leg_lower(P("shin." + s), d, s, hose="boot", shoe="boot")
    return parts, P


def pistoleers(d):
    """The reiter: a plumed slouch hat, the faction's long coat spread over the horse's rump, a crossbelt and a sash, tall boots, a pair
    of wheel-lock pistols in saddle holsters. Own slots: "pistol" (in the fist; in its holster for the melee set), "sword" (the melee
    set's broadsword), "reins"."""
    parts, P = _horseman(d, holsters=True)
    sword(P("hips"), d)
    parts.setdefault("pistol", Mesh()).take(pistol_local(d))
    if d < 2:
        blade_part(parts.setdefault("sword", Mesh()), d, BROADSWORD[0], BROADSWORD[1])
        # the second pistol's butt in the near holster
        b = parts["body"]
        limb(b, (0.27, 0.2, 1.52), (0.22, 0.185, 1.62), [(0.0, 0.024, 0.028), (1.0, 0.02, 0.024)], 4, "wood", None)
        limb(b, (0.22, 0.185, 1.62), (0.205, 0.18, 1.655), [(0.0, 0.0), (0.5, 0.034), (1.0, 0.0)], 4, "brass", None)
    return _done(parts)


def dragoons(d):
    """Mounted infantry: a round hat with a plume, the faction's coat with turnbacks and a crossbelt, tall boots, a short musket carried
    across the saddle. Own slots: "musket", "reins"."""
    parts, P = _horseman(d, hat="round", plume="secondary", wide=1.0)
    sword(P("hips"), d)
    parts.setdefault("musket", Mesh()).take(musket_local(d, muzzle=0.92))
    return _done(parts)


def mounted_arquebusiers(d):
    """The Spanish arquebusier on horseback: a comb morion, a buff coat with a sash, the faction's breeches, a long arquebus across the
    saddle. Own slots: "musket", "reins"."""
    parts, P = _horseman(d, trunk="buff", hat="morion", tails="buff", cross=True, sleeves="buff", cuff="buff", hand="buff", wide=0.8, legs="primary")
    sword(P("hips"), d)
    parts.setdefault("musket", Mesh()).take(musket_local(d))
    return _done(parts)


# ---------------------------------------------------------------- the guns
# An engine is a figure too, on its own rig (spec.json cannon_engine / mortar_engine: frame, barrel, wheel.L, wheel.R): the rig's poses
# stand (the recoil, the hauling's bob, the wreck); the muzzle's blast is an own slot shown on the attack's frame 1, as the cards'.
R2 = math.sqrt(2.0)


def beam(m, a, b, hw, hh, mat, sh=1.0, up=(0.0, 0.0, 1.0), end=None, cap=True):
    """A squared timber from a to b: half width hw (across), half height hh (toward `up`); end: (hw, hh) at b (a taper)."""
    e = end or (hw, hh)
    limb(m, a, b, [(0.0, hw * R2, hh * R2), (1.0, e[0] * R2, e[1] * R2)], 4, mat, None, up=up, ph=math.pi / 4, sh=[sh, sh], cap0=cap, cap1=cap)


def gun_barrel(m, d, x0, x1, z, r, mat="bronze", ring="brass"):
    """A muzzle-loader along +X from the breech's face x0 to the muzzle x1 at height z, r its radius at the breech: cascabel, base ring,
    two reinforces, the chase, the muzzle's swell; trunnions a third of the way along."""
    n = sides(d, 10, 7, 5)
    a, b = (x0, 0.0, z), (x1, 0.0, z)
    if d == 2:
        limb(m, a, b, [(0.0, r), (1.0, r * 0.74)], n, mat, "tube", cap0=True, cap1="eye")
        return
    prof = [(-0.085, 0.0), (-0.06, r * 0.36), (-0.03, r * 0.3), (0.0, r * 0.88), (0.015, r * 1.1), (0.05, r * 1.1), (0.06, r), (0.4, r * 0.87), (0.41, r * 0.97), (0.45, r * 0.97),
            (0.46, r * 0.83), (0.9, r * 0.66), (0.93, r * 0.88), (0.985, r * 0.88), (1.0, r * 0.76)]
    rings = (4, 8, 12)
    if d == 1:
        prof = [prof[i] for i in (1, 3, 4, 5, 7, 11, 12, 14)]
        rings = (2, 6)
    limb(m, a, b, prof, n, lambda i, j: ring if i in rings else mat, "tube", cap1="eye")
    xt = x0 + (x1 - x0) * 0.36
    limb(m, (xt, -r - 0.1, z - 0.03), (xt, r + 0.1, z - 0.03), [(0.0, 0.045), (1.0, 0.045)], sides(d, 6, 4, 3), mat, "trun", cap0=True, cap1=True)


def wheel_part(m, d, c, r=0.45, w=0.13, spokes=8):
    """A spoked wheel about the Y axis at c: an iron tyre on wooden felloes, spokes, a hub."""
    def pt(ang, rad, y):
        return (c[0] + rad * math.cos(ang), c[1] + y, c[2] + rad * math.sin(ang))
    n = sides(d, 12, 8, 6)
    ri = r - 0.1
    for k in range(n):
        a0, a1 = 2.0 * math.pi * k / n, 2.0 * math.pi * (k + 1) / n
        am = (a0 + a1) / 2
        m.quad(pt(a0, r, -w / 2), pt(a1, r, -w / 2), pt(a1, r, w / 2), pt(a0, r, w / 2), "gun", "tyre", inside=c)
        if d == 2:
            for sy in (-1.0, 1.0):
                m.tri(pt(0.0, 0.0, sy * w / 2), pt(a0, r, sy * w / 2), pt(a1, r, sy * w / 2), "wood", None, 0.6, face=(0.0, sy, 0.0))
            continue
        for sy in (-1.0, 1.0):
            m.quad(pt(a0, ri, sy * w / 2), pt(a1, ri, sy * w / 2), pt(a1, r, sy * w / 2), pt(a0, r, sy * w / 2), "wood", None, 0.9, face=(0.0, sy, 0.0))
        m.quad(pt(a0, ri, -w / 2), pt(a1, ri, -w / 2), pt(a1, ri, w / 2), pt(a0, ri, w / 2), "wood", None, 0.65, face=(-math.cos(am), 0.0, -math.sin(am)))
    if d == 2:
        return
    ns = spokes if d == 0 else spokes // 2
    for k in range(ns):
        ang = 2.0 * math.pi * (k + 0.5) / ns
        limb(m, pt(ang, 0.06, 0.0), pt(ang, ri + 0.01, 0.0), [(0.0, 0.04, 0.05), (1.0, 0.032, 0.042)], 4 if d == 0 else 3, "wood", None, up=(0.0, 1.0, 0.0), sh=[0.8, 0.95])
    limb(m, (c[0], c[1] - 0.12, c[2]), (c[0], c[1] + 0.12, c[2]), [(0.0, 0.055), (0.25, 0.095), (0.75, 0.095), (1.0, 0.055)], 6, lambda i, j: "wood" if i == 1 else "gun", "hub",
         cap0=True, cap1=True)


def blast_local(a, b, r):
    """The muzzle's flash from a toward b."""
    m = Mesh()
    limb(m, a, b, [(0.0, r * 0.3), (0.3, r), (0.7, r * 0.75), (1.0, 0.0)], 6, lambda i, j: "flame" if i == 0 else "ember", "blast")
    return m


def cannon(d):
    """The field gun: a bronze barrel on a carriage in the faction's paint (two cheeks, a long trail with an iron shoe, a transom), an
    axle and two spoked wheels with iron tyres. Own slot: "blast"."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    f = P("frame")
    for sg in (1.0, -1.0):
        beam(f, (-0.38, sg * 0.27, 0.6), (0.78, sg * 0.27, 0.75), 0.075, 0.13, "primary", end=(0.075, 0.1))
        if d == 0:
            box(f, (0.23, sg * 0.27, 0.9), 0.2, 0.16, 0.03, "gun")
    beam(f, (-0.3, 0.0, 0.57), (-1.66, 0.0, 0.12), 0.17, 0.1, "primary", sh=0.92, end=(0.12, 0.08))
    if d < 2:
        beam(f, (-1.6, 0.0, 0.14), (-1.74, 0.0, 0.09), 0.13, 0.09, "gun")
        beam(f, (-0.34, 0.0, 0.62), (0.55, 0.0, 0.67), 0.2, 0.04, "wood", sh=0.85)
    beam(f, (0.2, -0.64, 0.45), (0.2, 0.64, 0.45), 0.065, 0.065, "wood", sh=0.8)
    gun_barrel(P("barrel"), d, -0.42, 1.4, 0.91, 0.17)
    for s, sg in (("L", 1.0), ("R", -1.0)):
        wheel_part(P("wheel." + s), d, (0.2, sg * 0.7, 0.45))
    parts.setdefault("blast", Mesh()).take(blast_local((1.42, 0.0, 0.9), (2.35, 0.0, 0.92), 0.3))
    return _done(parts)


def mortar(d):
    """The siege mortar: a short fat bronze piece steeply elevated on a timber bed with the faction's rails and iron-banded ends. Own
    slot: "blast"."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    f = P("frame")
    beam(f, (-0.85, 0.0, 0.17), (0.85, 0.0, 0.17), 0.34, 0.15, "wood", sh=0.85)
    for sg in (1.0, -1.0):
        beam(f, (-0.92, sg * 0.38, 0.22), (0.92, sg * 0.38, 0.22), 0.055, 0.2, "primary")
    if d < 2:
        for x in (-0.8, 0.8):
            beam(f, (x, -0.45, 0.2), (x, 0.45, 0.2), 0.04, 0.215, "gun")
    b = P("barrel")
    n = sides(d, 10, 7, 5)
    a0, a1 = (0.12, 0.0, 0.46), (0.5, 0.0, 1.06)
    prof = [(-0.06, 0.0), (0.0, 0.2), (0.1, 0.235), (0.2, 0.205), (0.86, 0.195), (0.9, 0.235), (1.0, 0.22)]
    limb(b, a0, a1, prof if d == 0 else [prof[i] for i in (1, 2, 4, 5, 6)] if d == 1 else [prof[1], prof[6]], n, lambda i, j: "brass" if d < 2 and prof[i][1] > 0.22 else "bronze",
         "tube", cap0=d > 0, cap1="eye")
    if d < 2:
        limb(b, (0.2, -0.33, 0.56), (0.2, 0.33, 0.56), [(0.0, 0.05), (1.0, 0.05)], sides(d, 6, 4, 3), "bronze", "trun", cap0=True, cap1=True)
    parts.setdefault("blast", Mesh()).take(blast_local((0.52, 0.0, 1.09), (0.95, 0.0, 1.77), 0.36))
    return _done(parts)


def naval_gun(d):
    """A ship's demi-cannon landed: a long iron gun on a low timber sledge (two runners, cross pieces and cheeks in the faction's
    paint), a rope breeching, a few shot beside it. Own slot: "blast"."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    f = P("frame")
    for sg in (1.0, -1.0):
        beam(f, (-1.3, sg * 0.36, 0.1), (0.9, sg * 0.36, 0.1), 0.07, 0.1, "wood", sh=0.85)
        beam(f, (0.9, sg * 0.36, 0.1), (1.16, sg * 0.36, 0.2), 0.07, 0.1, "wood", sh=0.85, end=(0.07, 0.05))
        beam(f, (-0.55, sg * 0.26, 0.55), (0.62, sg * 0.26, 0.62), 0.05, 0.19, "primary", end=(0.05, 0.15))
        if d < 2:
            limb(f, (-0.82, sg * 0.1, 0.86), (-0.2, sg * 0.42, 0.26), [(0.0, 0.028), (1.0, 0.028)], 4, "rope", None)
    for x in (-0.95, 0.6):
        beam(f, (x, -0.44, 0.25), (x, 0.44, 0.25), 0.07, 0.05, "primary")
    beam(f, (-0.8, 0.0, 0.34), (0.72, 0.0, 0.38), 0.27, 0.05, "wood", sh=0.8)
    if d == 0:
        for x, y in ((-0.3, 0.72), (-0.1, 0.78), (-0.22, 0.9)):
            limb(f, (x, y, 0.0), (x, y, 0.17), [(0.0, 0.0), (0.5, 0.085), (1.0, 0.0)], 6, "gun", "shot")
    gun_barrel(P("barrel"), d, -0.78, 1.78, 0.88, 0.175, mat="gun", ring="gun")
    parts.setdefault("blast", Mesh()).take(blast_local((1.8, 0.0, 0.88), (2.85, 0.0, 0.9), 0.34))
    return _done(parts)


# ---------------------------------------------------------------- the camel (the Rome pack's desert riders)
C_SEAT = (-0.12, 0.0, 1.33)         # (build.py riders_of: the camel rig's seat, on the hump)
C_BARREL = [(-0.88, 1.55, 0.1, 0.15), (-0.78, 1.5, 0.23, 0.3), (-0.5, 1.46, 0.3, 0.39), (-0.2, 1.43, 0.33, 0.43), (0.1, 1.42, 0.33, 0.43),
            (0.4, 1.45, 0.3, 0.4), (0.62, 1.5, 0.23, 0.32), (0.78, 1.55, 0.11, 0.19)]
C_FEET = {"L": (0.42, 0.34, 1.52), "R": (0.42, -0.34, 1.52)}    # the rider's feet forward of the hump, on the camel's shoulders
C_BIT = (1.4, 0.0, 1.9)             # the halter's ring under the jaw (the camel's rest space, on its head)
C_REINS = (0.2, 0.05, 2.36)         # the rein hand before the saddle


def camel(parts, d, coat="camel", points="hide", cloth="primary", trim="secondary"):
    """The dromedary: a deep barrel on long legs, one hump under a saddle cloth in the faction's colour with a pad saddle on top, a
    long neck carried up and forward, a small head with a rope halter, a thin tufted tail, broad padded feet. Own slot: "reins"."""
    def P(slot):
        return parts.setdefault(slot, Mesh())
    n = sides(d, 10, 8, 6)
    rows = [C_BARREL, [C_BARREL[i] for i in (0, 1, 3, 5, 6, 7)], [C_BARREL[i] for i in (0, 2, 4, 6, 7)]][d]
    b = P("body")
    tube(b, [ring((x, 0.0, zc), ry, rz, n, 0.0, (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)) for x, zc, ry, rz in rows], coat, "barrel",
         sh=[0.8] + [1.0] * (len(rows) - 2) + [0.9], cap0=True, cap1=True)
    hn = sides(d, 8, 6, 5)
    ha, hb = (-0.1, 0.0, 1.68), (-0.14, 0.0, 2.17)
    hump = [(0.0, 0.26, 0.5), (0.4, 0.23, 0.4), (0.75, 0.16, 0.26), (1.0, 0.0)]
    if d < 2:
        limb(b, ha, hb, hump, hn, coat, "hump", up=(1.0, 0.0, 0.0))
    # the cloth over the hump (its hem in the trim), the pad saddle with its two horns
    cl = [(0.3, 0.27, 0.46), (0.42, 0.25, 0.42), (0.76, 0.18, 0.28), (1.02, 0.0)]
    limb(b, ha, hb, cl if d < 2 else [(0.0, 0.27, 0.5), cl[2], cl[3]], hn, (lambda i, j: trim if i == 0 and d < 2 else cloth), "cloth", up=(1.0, 0.0, 0.0))
    if d < 2:
        box(b, (-0.13, 0.0, 2.2), 0.46, 0.36, 0.09, "leather", None, top=(0.4, 0.3))
        for x in (0.12, -0.38):
            limb(b, (x, 0.0, 2.18), (x + (0.04 if x > 0 else -0.04), 0.0, 2.4), [(0.0, 0.035), (0.8, 0.03), (1.0, 0.0)], 4, "wood", "horn")
    if d == 0:
        tube(b, [ring((x, 0.0, barrel_c(x)[0]), barrel_c(x)[1] + 0.015, barrel_c(x)[2] + 0.015, n, 0.0, (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)) for x in (0.02, 0.1)], "rope", "girth")
    # the neck and the head
    nn = sides(d, 8, 6, 4)
    # (the neck leaves the chest low, dips and climbs: two lengths on the one bone)
    nk = P("neck")
    if d < 2:
        limb(nk, (0.52, 0.0, 1.5), (0.95, 0.0, 1.5), [(0.0, 0.17, 0.25), (0.6, 0.13, 0.18), (1.0, 0.11, 0.14)], nn, coat, "neck0", ph=math.pi / nn)
    na, nb = ((0.88, 0.0, 1.47), (1.14, 0.0, 2.06)) if d < 2 else ((0.6, 0.0, 1.5), (1.14, 0.0, 2.06))
    nprof = [(-0.04, 0.11, 0.15) if d < 2 else (-0.04, 0.16, 0.22), (0.3, 0.1, 0.135), (0.7, 0.088, 0.115), (1.0, 0.085, 0.11)]
    limb(nk, na, nb, [nprof, [nprof[0], nprof[2], nprof[3]], [nprof[0], nprof[3]]][d], nn, coat, "neck", ph=math.pi / nn, cap0=True)
    hd = P("head")
    h0, h1 = (1.06, 0.0, 2.04), (1.56, 0.0, 1.9)
    hprof = [(-0.1, 0.07, 0.09), (0.14, 0.115, 0.145), (0.5, 0.1, 0.125), (0.85, 0.082, 0.1), (1.0, 0.07, 0.08)]
    limb(hd, h0, h1, [hprof, [hprof[0], hprof[1], hprof[3], hprof[4]], [hprof[1], hprof[4]]][d], nn, coat, "hhead", ph=math.pi / nn,
         sh=[[1.0, 1.0, 1.0, 0.85, 0.65], [1.0, 1.0, 0.85, 0.65], [1.0, 0.7]][d], cap0=True, cap1=True)
    if d < 2:
        for sg in (1.0, -1.0):
            limb(hd, (1.1, sg * 0.07, 2.12), (1.06, sg * 0.11, 2.2), [(0.0, 0.03, 0.022), (1.0, 0.0)], 3, coat, None, sh=[0.85, 0.7])
        limb(hd, h0, h1, [(0.6, 0.1, 0.122), (0.66, 0.097, 0.118)], nn, "rope", None, ph=math.pi / nn)
    if d == 0:
        t, u, v = frame(h0, h1)
        for sg in (1.0, -1.0):
            e = add(add(lerp(h0, h1, 0.3), mul(u, sg * 0.109)), mul(v, 0.05))
            hd.quad(add(e, mul(t, -0.02)), add(e, mul(t, 0.02)), add(add(e, mul(t, 0.02)), mul(v, 0.03)), add(add(e, mul(t, -0.02)), mul(v, 0.03)), "eye", None, face=(0.0, sg, 0.0))
    tl = P("tail")
    limb(tl, (-0.82, 0.0, 1.66), (-0.96, 0.0, 1.08), [(0.0, 0.04), (0.7, 0.028), (0.82, 0.05), (1.0, 0.0)] if d < 2 else [(0.0, 0.045), (1.0, 0.0)], sides(d, 4, 3, 3),
         (lambda i, j: points if i >= 2 else coat), "tail")
    ln = sides(d, 6, 4, 3)
    for nm in ("FL", "FR", "BL", "BR"):
        y = 0.2 if nm[1] == "L" else -0.2
        if nm[0] == "F":
            a, k, f = (0.5, y, 1.3), (0.52, y, 0.7), (0.5, y, 0.06)
            up = [(-0.3, 0.12, 0.2), (0.0, 0.115, 0.18), (0.55, 0.08, 0.105), (1.0, 0.064, 0.078)]
        else:
            a, k, f = (-0.52, y, 1.32), (-0.55, y, 0.7), (-0.52, y, 0.06)
            up = [(-0.3, 0.13, 0.25), (0.0, 0.13, 0.24), (0.5, 0.092, 0.14), (1.0, 0.064, 0.08)]
        lg, sn = P("leg." + nm), P("shin." + nm)
        limb(lg, a, k, up if d == 0 else [up[0], up[2], up[3]] if d == 1 else [up[0], up[3]], ln, coat, "leg", up=(1.0, 0.0, 0.0))
        if d == 2:
            limb(sn, k, f, [(0.0, 0.064, 0.078), (1.1, 0.066, 0.078)], ln, coat, "cannon", up=(1.0, 0.0, 0.0), sh=[1.0, 0.55])
            continue
        limb(sn, k, f, [(0.0, 0.064, 0.078), (0.2, 0.052, 0.062), (0.85, 0.048, 0.056)], ln, coat, "cannon", up=(1.0, 0.0, 0.0), sh=[0.9, 1.0, 0.9])
        limb(sn, (f[0], y, 0.14), (f[0] + 0.03, y, 0.0), [(0.0, 0.052, 0.058), (1.0, 0.095, 0.11)], ln, points, "pad", up=(1.0, 0.0, 0.0), cap1=True, sh=[0.9, 0.7])
    if d < 2:
        rn = P("reins")
        limb(rn, (0.0, 0.0, 0.0), (1.0, 0.0, 0.0), [(0.0, 0.011), (1.0, 0.011)], 3, "rope", None)
    return parts


def barrel_c(x):
    for i in range(len(C_BARREL) - 1):
        a, b = C_BARREL[i], C_BARREL[i + 1]
        if x <= b[0] or i == len(C_BARREL) - 2:
            t = min(max((x - a[0]) / (b[0] - a[0]), 0.0), 1.0)
            return mix(a[1], b[1], t), mix(a[2], b[2], t), mix(a[3], b[3], t)


def turban(m, d, mat="secondary"):
    """A wound head cloth with its tail down the neck."""
    n = sides(d, 8, 6, 4)
    m.var = V_HAT
    limb(m, (0.0, 0.0, 1.69), (-0.01, 0.0, 1.9), [(0.0, 0.15, 0.14), (0.35, 0.175, 0.165), (0.75, 0.14, 0.13), (1.0, 0.0)] if d < 2 else [(0.0, 0.16, 0.15), (0.5, 0.17, 0.16), (1.0, 0.0)],
         n, mat, "turban")
    if d < 2:
        box(m, (-0.15, 0.0, 1.6), 0.05, 0.16, 0.24, mat, None, 0.85)
    m.var = 0


def camel_riders(d):
    """The desert camel rider: a long tunic in the faction's colour, a turban, a small round shield on the rein arm, a sword in the
    fist. Own slot: "reins"."""
    parts = {}
    camel(parts, d)
    parts, P = _ancient(d, sleeve="primary", shaven=False, mount=parts)
    belt(P("hips"), d)
    turban(P("head"), d)
    rodela(P("forearm.L"), d, 0.72, "bronze")
    sword_part(P("forearm.R"), d)
    return _done(parts)


def camel_archer(d):
    """The camel archer: a tunic in the faction's colour, a cap in the facing colour, a quiver on the back, the bow in the left fist.
    Own slot: "reins"."""
    parts = {}
    camel(parts, d)
    parts, P = _ancient(d, sleeve="primary", shaven=False, mount=parts)
    belt(P("hips"), d)
    soft_cap(P("head"), d, mat="secondary")
    on_back(P("spine"), d, "quiver")
    bow_part(P("forearm.L"), d)
    return _done(parts)


# ---------------------------------------------------------------- the war elephant (the Rome pack)
E_BARREL = [(-1.32, 1.8, 0.2, 0.3), (-1.16, 1.72, 0.5, 0.6), (-0.75, 1.7, 0.66, 0.73), (-0.2, 1.7, 0.72, 0.76), (0.4, 1.72, 0.7, 0.74),
            (0.85, 1.8, 0.6, 0.66), (1.12, 1.92, 0.42, 0.5), (1.26, 2.02, 0.2, 0.3)]
E_SEATS = {"d.": (0.95, 0.0, 1.62), "j0.": (-0.3, 0.27, 2.55), "j1.": (-0.3, -0.27, 2.55)}     # (build.py riders_of: the elephant's crew)
E_KNEES = {"L": (1.3, 0.5, 1.72), "R": (1.3, -0.5, 1.72)}      # the driver's ankles behind the ears (the elephant's rest space, on its body)


def table_at(tb, x):
    for i in range(len(tb) - 1):
        a, b = tb[i], tb[i + 1]
        if x <= b[0] or i == len(tb) - 2:
            t = min(max((x - a[0]) / (b[0] - a[0]), 0.0), 1.0)
            return mix(a[1], b[1], t), mix(a[2], b[2], t), mix(a[3], b[3], t)


def _over_t(tb, x, n, grow):
    zc, ry, rz = table_at(tb, x)
    return ring((x, 0.0, zc), ry + grow, rz + grow, n, 0.0, (0.0, 1.0, 0.0), (0.0, 0.0, 1.0))


def elephant_body(parts, d, coat="hide_e", cloth="primary", trim="secondary"):
    """The forest elephant: a barrel on four pillars, a domed head with a frontlet in the facing colour, the trunk in three lengths,
    two tusks, big ears, a thin tail; a caparison in the faction's colour over its back (trimmed hems) and on it the howdah: a timber
    box with a rim in the trim and shields hung on its sides."""
    def P(slot):
        return parts.setdefault(slot, Mesh())
    n = sides(d, 12, 8, 6)
    rows = [E_BARREL, [E_BARREL[i] for i in (0, 1, 3, 5, 6, 7)], [E_BARREL[i] for i in (0, 2, 4, 6, 7)]][d]
    b = P("body")
    tube(b, [ring((x, 0.0, zc), ry, rz, n, 0.0, (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)) for x, zc, ry, rz in rows], coat, "barrel",
         sh=[0.8] + [1.0] * (len(rows) - 2) + [0.9], cap0=True, cap1=True)
    # the caparison: over the back and down the flanks to below the middle
    xs = [-0.95, -0.87, -0.75, -0.2, 0.4, 0.52, 0.6] if d < 2 else [-0.92, -0.75, -0.2, 0.4, 0.56]
    last = len(xs) - 2
    tube(b, [_over_t(E_BARREL, x, n, 0.03) for x in xs], (lambda i, j: trim if i in (0, last) and d < 2 else cloth), "cloth",
         skip=lambda i, j: math.sin(2.0 * math.pi * (j + 0.5) / n) < -0.45)
    # the howdah
    hx, hz = -0.35, 2.47
    box(b, (hx, 0.0, hz), 1.04, 1.04, 0.1, "wood", None, 0.8)
    for cx, cy, sx, sy in ((hx + 0.48, 0.0, 0.08, 1.04), (hx - 0.48, 0.0, 0.08, 1.04), (hx, 0.48, 1.04, 0.08), (hx, -0.48, 1.04, 0.08)):
        box(b, (cx, cy, hz + 0.3), sx, sy, 0.52, "wood", None, 0.92)
        if d < 2:
            box(b, (cx, cy, hz + 0.585), sx + 0.04, sy + 0.04, 0.06, trim)
    if d < 2:
        for sg in (1.0, -1.0):
            for x in (hx + 0.24, hx - 0.24):
                cyl(b, (x, sg * 0.52, hz + 0.3), (x, sg * 0.56, hz + 0.3), 0.2, sides(d, 8, 6, 5), cloth, "hshield")
                if d == 0:
                    cyl(b, (x, sg * 0.56, hz + 0.3), (x, sg * 0.6, hz + 0.3), 0.06, 5, "bronze", "boss")
    # the head, the frontlet, the tusks
    hn = sides(d, 10, 7, 5)
    h0, h1 = (1.0, 0.0, 2.34), (1.86, 0.0, 2.0)
    hprof = [(-0.12, 0.3, 0.34), (0.2, 0.45, 0.54), (0.55, 0.43, 0.52), (0.85, 0.3, 0.34), (1.0, 0.21, 0.23)]
    hd = P("head")
    limb(hd, h0, h1, [hprof, [hprof[0], hprof[1], hprof[3], hprof[4]], [hprof[1], hprof[4]]][d], hn, coat, "ehead", cap0=True, cap1=True)
    if d < 2:
        limb(hd, h0, h1, [(0.3, 0.34, 0.555), (0.62, 0.32, 0.525)], hn, "accent", "frontlet", skip=lambda i, j: math.sin(2.0 * math.pi * (j + 0.5) / hn) < 0.3)
    for sg in (1.0, -1.0):
        limb(hd, (1.72, sg * 0.2, 1.82), (2.3, sg * 0.27, 1.62), [(0.0, 0.075), (0.6, 0.055), (1.0, 0.0)] if d < 2 else [(0.0, 0.07), (1.0, 0.0)], sides(d, 5, 4, 3), "bone", "tusk")
        if d == 0:
            e = (1.55, sg * 0.39, 2.22)
            hd.quad((e[0] - 0.03, e[1], e[2] - 0.03), (e[0] + 0.03, e[1], e[2] - 0.03), (e[0] + 0.03, e[1], e[2] + 0.03), (e[0] - 0.03, e[1], e[2] + 0.03), "eye", None, face=(0.0, sg, 0.0))
    tn = sides(d, 7, 5, 4)
    tr = [((1.78, 0.0, 2.0), (2.25, 0.0, 1.55), 0.2, 0.165), ((2.25, 0.0, 1.55), (2.55, 0.0, 1.1), 0.165, 0.125), ((2.55, 0.0, 1.1), (2.7, 0.0, 0.6), 0.125, 0.075)]
    for k, (a, c, r0, r1) in enumerate(tr):
        limb(P("trunk%d" % (k + 1)), a, c, [(-0.08, r0), (1.0, r1)], tn, coat, "trunk", up=(0.0, 1.0, 0.0), cap1=k == 2, sh=[1.0, 0.92])
    # the ears: thin sheets hung from the head
    for sl, sg in (("L", 1.0), ("R", -1.0)):
        limb(P("ear." + sl), (1.32, sg * 0.4, 2.2), (0.95, sg * 1.08, 1.85), [(0.0, 0.04, 0.34), (0.45, 0.035, 0.6), (0.85, 0.03, 0.5), (1.0, 0.02, 0.24)] if d < 2 else
             [(0.0, 0.04, 0.34), (0.6, 0.03, 0.56), (1.0, 0.02, 0.24)], 4, coat, "ear", sh=[0.95, 0.85, 0.8, 0.75] if d < 2 else [0.95, 0.85, 0.75], cap1=True)
    tl = P("tail")
    limb(tl, (-1.28, 0.0, 2.0), (-1.5, 0.0, 1.1), [(0.0, 0.07), (0.75, 0.035), (0.86, 0.06), (1.0, 0.0)] if d < 2 else [(0.0, 0.07), (1.0, 0.0)], sides(d, 4, 3, 3),
         (lambda i, j: "hair_b" if i >= 2 else coat), "tail")
    ln = sides(d, 8, 6, 4)
    for nm in ("FL", "FR", "BL", "BR"):
        y = 0.42 if nm[1] == "L" else -0.42
        x = 0.72 if nm[0] == "F" else -0.75
        lg, sn = P("leg." + nm), P("shin." + nm)
        limb(lg, (x, y, 1.55), (x, y, 0.72), [(0.0, 0.27, 0.3), (1.0, 0.21, 0.22)], ln, coat, "leg", up=(1.0, 0.0, 0.0))
        limb(sn, (x, y, 0.76), (x, y, 0.0), [(0.0, 0.21, 0.22), (0.8, 0.19, 0.2), (1.0, 0.22, 0.24)] if d < 2 else [(0.0, 0.21, 0.22), (1.0, 0.21, 0.23)], ln, coat, "foot",
             up=(1.0, 0.0, 0.0), cap1=True, sh=[1.0, 0.9, 0.7] if d < 2 else [1.0, 0.7])
        if d == 0:
            for k in (-1, 0, 1):
                box(sn, (x + 0.2, y + k * 0.1, 0.05), 0.06, 0.07, 0.09, "bone")
    return parts


def elephant(d):
    """The war elephant and its crew: the driver astride the neck in a cap with his goad; two javelin men standing in the howdah,
    crested helmets, a javelin in the throwing hand."""
    parts = {}
    elephant_body(parts, d)
    _, P = _ancient(d, sleeve="primary", mount=parts, pre="d.")
    soft_cap(P("head"), d, mat="secondary")
    bar_part(P("forearm.R"), d, (0.02, 0.0, 0.0), (0.62, 0.0, 0.2), (0.016, 0.016), 0.016, "wood", n=3)
    if d < 2:
        w = WRIST["R"]
        box(P("forearm.R"), add(w, (0.6, 0.0, 0.16)), 0.1, 0.04, 0.04, "steel")
    for pre in ("j0.", "j1."):
        _, P = _ancient(d, trunk="linen", sleeve="primary", rows=TUNIC, mount=parts, pre=pre)
        belt(P("hips"), d)
        helmet(P("head"), d, kind="roman", crest="fore", crest_mat="accent")
        bar_part(P("forearm.R"), d, (-0.8, 0.0, -0.04), (0.6, 0.0, 0.03), (0.015, 0.015), 0.015, "wood", n=3)
        bar_part(P("forearm.R"), d, (0.6, 0.0, 0.03), (0.86, 0.0, 0.045), (0.03, 0.002), 0.008, "steel", cap=False)
    return _done(parts)


# ---------------------------------------------------------------- the torsion engines (the Rome pack)
def cyl(m, a, b, r, n, mat, g=None, cap=True):
    limb(m, a, b, [(0.0, r), (1.0, r)], n, mat, g, cap0=cap, cap1=cap)


def cord_local(r=0.02, mat="linen"):
    """A metre of cord along +X (an own slot stretched between two points by `span_m`)."""
    m = Mesh()
    limb(m, (0.0, 0.0, 0.0), (1.0, 0.0, 0.0), [(0.0, r), (1.0, r)], 3, mat, "cord")
    return m


BT_TIP = (0.15, 0.95, 1.0)      # a bolt thrower's arm tip and its claw (the bolt engine rig's rest space; the scorpion's through `_bt`)
BT_CLAW = (-0.52, 0.0, 1.135)


def _bt(s, zf):
    """The bolt engine's frame space at scale s, its stock at height zf: (point map, thickness factor)."""
    return (lambda p: (p[0] * s, p[1] * s, zf + (p[2] - 1.0) * s)), max(s, 0.72)


def _torsion(d, s, zf, zs, carried):
    """A two-armed torsion bolt thrower: a tripod, a stock with a slide and a claw, the spring frame (two rope skeins between capped
    beams, bronze washers, the top beam in the faction's paint), two arms, a winch with handspikes. Own slots: "bolt", "string.L",
    "string.R" (and, carried: "tripod", "poles")."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    T, k = _bt(s, zf)
    st = P("tripod" if carried else "stand")
    beam(st, (0.0, 0.0, 0.0), (0.0, 0.0, 0.94 * zs), 0.06 * k, 0.06 * k, "wood", up=(1.0, 0.0, 0.0), sh=0.85)
    for fx, fy in ((-0.55, 0.55), (-0.55, -0.55), (0.62, 0.0)):
        beam(st, (0.0, 0.0, 0.7 * zs), (fx * s, fy * s, 0.0), 0.045 * k, 0.045 * k, "wood", sh=0.75, up=(0.0, 0.0, 1.0) if fy == 0.0 else (1.0, 0.0, 0.0))
    f = P("frame")
    beam(f, T((-0.74, 0.0, 0.97)), T((1.0, 0.0, 0.97)), 0.1 * k, 0.085 * k, "wood", end=(0.085 * k, 0.07 * k))
    for sg in ((1.0, -1.0) if d < 2 else ()):
        beam(f, T((-0.98, sg * 0.14, 0.99)), T((-0.6, sg * 0.14, 0.97)), 0.03 * k, 0.11 * k, "wood", sh=0.8)
    box(f, T((0.5, 0.0, 1.29)), 0.2 * s, 0.94 * s, 0.09 * k, "primary")
    if d < 2:
        box(f, T((0.5, 0.0, 0.71)), 0.2 * s, 0.94 * s, 0.09 * k, "wood", None, 0.8)
    for y in ((0.44, -0.44) if d == 2 else (0.44, 0.13, -0.13, -0.44)):
        box(f, T((0.5, y, 1.0)), 0.15 * s, 0.065 * k, 0.5 * s, "wood", None, 0.9)
    n = sides(d, 7, 5, 4)
    for sg in (1.0, -1.0):
        cyl(f, T((0.5, sg * 0.29, 0.75)), T((0.5, sg * 0.29, 1.25)), 0.1 * s, n, "rope", "skein", cap=False)
        if d < 2:
            cyl(f, T((0.5, sg * 0.29, 1.335)), T((0.5, sg * 0.29, 1.39)), 0.13 * s, n, "bronze", "washer")
            cyl(f, T((0.5, sg * 0.29, 0.665)), T((0.5, sg * 0.29, 0.61)), 0.13 * s, n, "bronze", "washer")
        if d == 0:
            beam(f, T((0.5, sg * 0.29 - 0.15, 1.41)), T((0.5, sg * 0.29 + 0.15, 1.41)), 0.022 * k, 0.022 * k, "gun")
    cyl(f, T((-0.84, -0.33, 1.0)), T((-0.84, 0.33, 1.0)), 0.075 * k, sides(d, 6, 5, 4), "wood", "drum")
    if d < 2:
        for sg in (1.0, -1.0):
            beam(f, T((-0.84, sg * 0.3, 0.8)), T((-0.84, sg * 0.3, 1.2)), 0.022 * k, 0.022 * k, "scab", up=(1.0, 0.0, 0.0))
            if d == 0:
                beam(f, T((-1.04, sg * 0.3, 1.0)), T((-0.64, sg * 0.3, 1.0)), 0.022 * k, 0.022 * k, "scab")
    for sl, sg in (("L", 1.0), ("R", -1.0)):
        a = P("arm." + sl)
        beam(a, T((0.5, sg * 0.3, 1.0)), T((BT_TIP[0], sg * BT_TIP[1], BT_TIP[2])), 0.05 * k, 0.055 * k, "ash", end=(0.034 * k, 0.04 * k))
        if d < 2:
            box(a, T((BT_TIP[0], sg * BT_TIP[1], BT_TIP[2])), 0.09 * k, 0.09 * k, 0.1 * k, "gun")
    sl = P("slide")
    beam(sl, T((-0.55, 0.0, 1.075)), T((0.9, 0.0, 1.075)), 0.055 * k, 0.03 * k, "scab", end=(0.045 * k, 0.025 * k))
    box(sl, T((BT_CLAW[0], 0.0, BT_CLAW[2])), 0.13 * k, 0.14 * k, 0.07 * k, "gun")
    b = parts.setdefault("bolt", Mesh())
    zb = 1.135
    limb(b, T((-0.45, 0.0, zb)), T((0.95, 0.0, zb)), [(0.0, 0.024), (1.0, 0.022)], 4 if d < 2 else 3, "ash", "bolt", cap0=True)
    limb(b, T((0.92, 0.0, zb)), T((1.24, 0.0, zb)), [(0.0, 0.055), (1.0, 0.0)], 4 if d < 2 else 3, "steel", "bolt")
    if d < 2:
        c = T((-0.36, 0.0, zb))
        box(b, c, 0.17 * k, 0.15 * k, 0.012, "linen")
        box(b, (c[0], c[1], c[2] + 0.035 * k), 0.17 * k, 0.012, 0.07 * k, "linen")
    parts.setdefault("string.L", Mesh()).take(cord_local())
    parts.setdefault("string.R", Mesh()).take(cord_local())
    if carried:
        po = parts.setdefault("poles", Mesh())
        for sg in (1.0, -1.0):
            beam(po, (-1.15, sg * 0.3, zf - 0.05), (1.1, sg * 0.3, zf - 0.05), 0.03, 0.03, "ash")
            if d < 2:
                beam(po, (0.0, sg * 0.08, zf - 0.12), (-0.5, sg * 0.12, zf - 0.14), 0.035, 0.035, "wood", sh=0.75)
        for x in ((-0.45, 0.42) if d < 2 else ()):
            beam(po, (x, -0.33, zf - 0.09), (x, 0.33, zf - 0.09), 0.025, 0.025, "rope")
    return _done(parts)


def bolt_thrower(d):
    return _torsion(d, 1.0, 1.0, 1.0, False)


def scorpion(d):
    """The bolt thrower at three fifths: set up on its tripod; on the move carried on two poles, the tripod folded under it."""
    return _torsion(d, 0.6, 0.82, 0.82, True)


ON_WINCH = (-1.25, 0.0, 0.67)   # the stone thrower's haul rope: from the drum's top (the frame's space) to the arm
ON_ARM = (-0.85, 0.0, 0.78)


def stone_thrower(d):
    """The onager: a low frame of two long beams on four solid wheels, the skein across it with bronze washers, one arm lying back
    with its sling, two braced uprights carrying the buffer beam (its cushion in the faction's paint), a winch with handspikes.
    Own slots: "stone", "rope"."""
    parts = {}

    def P(slot):
        return parts.setdefault(slot, Mesh())
    f = P("frame")
    n = sides(d, 10, 7, 5)
    for sg in (1.0, -1.0):
        beam(f, (-1.5, sg * 0.55, 0.36), (1.5, sg * 0.55, 0.36), 0.1, 0.12, "wood")
        beam(f, (0.85, sg * 0.55, 0.4), (0.85, sg * 0.55, 1.66), 0.085, 0.085, "wood", up=(1.0, 0.0, 0.0), sh=0.9)
        beam(f, (1.44, sg * 0.55, 0.44), (0.92, sg * 0.55, 1.45), 0.06, 0.06, "wood", sh=0.8)
        for x in (-1.1, 1.1):
            cyl(f, (x, sg * 0.67, 0.28), (x, sg * 0.78, 0.28), 0.28, n, "scab", "wheel")
            if d == 0:
                cyl(f, (x, sg * 0.78, 0.28), (x, sg * 0.82, 0.28), 0.07, 5, "gun", "hub")
        if d < 2:
            cyl(f, (0.3, sg * 0.655, 0.5), (0.3, sg * 0.73, 0.5), 0.24, sides(d, 8, 6, 5), "bronze", "washer")
    for x in (-1.4, 1.36):
        beam(f, (x, -0.66, 0.37), (x, 0.66, 0.37), 0.09, 0.085, "wood", sh=0.85)
    cyl(f, (0.3, -0.5, 0.5), (0.3, 0.5, 0.5), 0.19, sides(d, 8, 6, 4), "rope", "skein", cap=False)
    beam(f, (0.85, -0.68, 1.64), (0.85, 0.68, 1.64), 0.12, 0.11, "wood", sh=0.9)
    box(f, (0.69, 0.0, 1.6), 0.24, 0.86, 0.36, "primary")
    a = P("arm")
    beam(a, (0.36, 0.0, 0.54), (-1.2, 0.0, 0.78), 0.085, 0.09, "ash", end=(0.06, 0.065))
    if d < 2:
        for fr in (0.45, 0.8):
            c = (0.3 - 1.5 * fr, 0.0, 0.55 + 0.23 * fr)
            box(a, c, 0.08, 0.2, 0.21, "gun")
        limb(a, (-1.2, 0.0, 0.78), (-1.5, 0.0, 0.66), [(0.0, 0.025), (1.0, 0.025)], 3, "rope", None)
    box(a, (-1.52, 0.0, 0.63), 0.26, 0.24, 0.07, "leather")
    st = parts.setdefault("stone", Mesh())
    limb(st, (-1.52, 0.0, 0.62), (-1.52, 0.0, 0.92), [(0.0, 0.0), (0.22, 0.12), (0.55, 0.155), (0.85, 0.1), (1.0, 0.0)] if d < 2 else [(0.0, 0.0), (0.5, 0.15), (1.0, 0.0)],
         sides(d, 6, 5, 4), "stone", "shot")
    w = P("winch")
    cyl(w, (-1.25, -0.46, 0.55), (-1.25, 0.46, 0.55), 0.11, sides(d, 7, 5, 4), "wood", "drum")
    if d < 2:
        for sg in (1.0, -1.0):
            beam(w, (-1.25, sg * 0.4, 0.2), (-1.25, sg * 0.4, 0.9), 0.028, 0.028, "scab", up=(1.0, 0.0, 0.0))
            beam(w, (-1.6, sg * 0.4, 0.55), (-0.9, sg * 0.4, 0.55), 0.028, 0.028, "scab")
    parts.setdefault("rope", Mesh()).take(cord_local(0.02, "rope"))
    return _done(parts)


# ---------------------------------------------------------------- the ancients (the Rome pack's foot)
TUNIC = [(1.02, 0.135, 0.19, 0.0), (0.82, 0.19, 0.245, -0.008), (0.62, 0.22, 0.275, -0.014)]
SHIELD_C = (0.44, 0.27, 1.12)       # a shield's centre on the left forearm (rest space), its face to +X


def belt(m, d, mat="leather"):
    if d == 2:
        return
    n = sides(d, 8, 6, 4)
    ph = math.pi / n
    tube(m, [ring((0.0, 0.0, 0.985), 0.148, 0.204, n, ph), ring((0.0, 0.0, 1.035), 0.146, 0.202, n, ph)], mat, "belt")


def leather_cap(m, d, band="secondary"):
    """A close cap of pale leather with a band of the facing colour."""
    soft_cap(m, d, mat="buff")
    if d < 2:
        n = sides(d, 8, 6, 4)
        m.var = V_HAT
        tube(m, [ring((0.004, 0.0, 1.698), 0.14, 0.13, n), ring((0.003, 0.0, 1.735), 0.137, 0.127, n)], band, "band")
        m.var = 0


def helmet(m, d, mat="bronze", kind="roman", crest=None, crest_mat="crest"):
    """kind "roman": a round skull, a neck guard and cheek pieces, the face open; "monte": the republic's taller skull; "corinthian": the
    whole head closed in bronze but the eyes and a slit down the face. crest: "fore" (horsehair fore and aft), "plume" (tall, upright),
    "knob", None."""
    n = sides(d, 8, 6, 4)
    if kind == "corinthian":
        rows = [(1.52, 0.098, 0.09, 0.034), (1.6, 0.13, 0.116, 0.014), (1.7, 0.14, 0.127, 0.0), (1.78, 0.13, 0.119, -0.004), (1.84, 0.086, 0.08, -0.006), (1.866, 0.03, 0.028, -0.006)]
    else:
        top = 1.9 if kind == "monte" else 1.868
        rows = [(1.69, 0.14, 0.128, 0.0), (1.77, 0.131, 0.121, -0.002), (top - 0.04, 0.088, 0.083, -0.004), (top, 0.03, 0.028, -0.004)]
    use = rows if d == 0 else ([rows[0]] + rows[2:] if d == 1 else [rows[0], rows[-3], rows[-1]])
    tube(m, [ring((r[3], 0.0, r[0]), r[1], r[2], n) for r in use], mat, "helm", sh=[0.82] + [1.0] * (len(use) - 1), cap1=True)
    zt = rows[-1][0]
    if kind == "corinthian" and d < 2:
        # the eyes and the slit: dark on the bronze
        for sg in (1.0, -1.0):
            m.quad((0.134, sg * 0.02, 1.662), (0.107, sg * 0.078, 1.662), (0.109, sg * 0.078, 1.7), (0.136, sg * 0.02, 1.7), "eye", None, face=(1.0, sg * 0.4, 0.0))
        m.quad((0.139, -0.012, 1.535), (0.139, 0.012, 1.535), (0.142, 0.012, 1.665), (0.142, -0.012, 1.665), "eye", None, face=(1.0, 0.0, 0.0))
    if kind != "corinthian" and d < 2:
        # the neck guard and the cheek pieces
        bk = [(-0.1, -0.09, 1.692), (-0.138, 0.0, 1.692), (-0.1, 0.09, 1.692)]
        lo = [(-0.16, -0.12, 1.63), (-0.215, 0.0, 1.62), (-0.16, 0.12, 1.63)]
        for k in range(2):
            m.quad(bk[k], bk[k + 1], lo[k + 1], lo[k], mat, "guard", 0.9, face=(-0.4, 0.0, 1.0))
            m.quad(bk[k], bk[k + 1], lo[k + 1], lo[k], mat, None, 0.6, face=(0.4, 0.0, -1.0))
        for sg in (1.0, -1.0):
            y = sg * 0.121
            m.quad((-0.03, y, 1.692), (0.075, y * 0.93, 1.692), (0.07, y * 0.86, 1.575), (0.0, y * 0.95, 1.6), mat, None, 0.92, face=(0.0, sg, 0.0))
    if crest == "fore":
        prof = [(-0.17, zt - 0.1), (-0.15, zt + 0.1), (0.0, zt + 0.14), (0.12, zt + 0.1), (0.15, zt - 0.06)]
        if d == 2:
            for sg in (1.0, -1.0):
                m.tri((prof[0][0], 0.0, prof[0][1]), (prof[4][0], 0.0, prof[4][1]), (0.0, 0.0, prof[2][1]), crest_mat, None, face=(0.0, sg, 0.0))
            return
        for i in range(len(prof) - 1):
            (x0, z0), (x1, z1) = prof[i], prof[i + 1]
            for sg in (1.0, -1.0):
                m.quad((x0, sg * 0.028, z0 - 0.12), (x1, sg * 0.028, z1 - 0.12), (x1, sg * 0.012, z1), (x0, sg * 0.012, z0), crest_mat, None, (0.8, 0.8, 1.0, 1.0), face=(0.0, sg, 0.2))
            m.quad((x0, -0.012, z0), (x1, -0.012, z1), (x1, 0.012, z1), (x0, 0.012, z0), crest_mat, None, 1.0, face=(0.0, 0.0, 1.0))
    elif crest == "plume" and d < 2:
        limb(m, (-0.004, 0.0, zt - 0.01), (-0.05, 0.0, zt + 0.27), [(0.0, 0.02), (0.45, 0.055), (0.85, 0.045), (1.0, 0.0)], 5, crest_mat, "plume")
    elif crest == "plume":
        limb(m, (-0.004, 0.0, zt - 0.01), (-0.05, 0.0, zt + 0.27), [(0.0, 0.04), (1.0, 0.0)], 3, crest_mat, None)
    elif crest == "knob" and d < 2:
        limb(m, (-0.004, 0.0, zt - 0.005), (-0.004, 0.0, zt + 0.045), [(0.0, 0.016), (0.6, 0.028), (1.0, 0.0)], 5, mat, "knob")


def scutum(m, d, kind="rect", hh=0.55, hw=0.36, zc=1.03, face="primary", rim="secondary", boss="steel"):
    """A big shield curved round the man, on the left forearm, its face forward: "rect" the legion's curved rectangle, "oval" the
    republic's oval with a spine; a boss; the back in bare wood."""
    cx, cy = SHIELD_C[0] + 0.03, SHIELD_C[1] - 0.05
    R = 0.52
    cols = sides(d, 6, 4, 2)
    fr = [-1.0, -0.86, 0.86, 1.0] if kind == "rect" else [-1.0, -0.8, -0.4, 0.0, 0.4, 0.8, 1.0]
    if d == 2:
        fr = [-1.0, 1.0] if kind == "rect" else [-1.0, -0.6, 0.6, 1.0]
    elif d == 1 and kind != "rect":
        fr = [-1.0, -0.7, 0.0, 0.7, 1.0]

    def pt(f, j, back=0.0):
        w = hw if kind == "rect" else hw * max(1.0 - f * f, 0.0) ** 0.42 + 0.06 * (abs(f) > 0.99)
        a = math.asin(min(w / R, 0.99)) * (2.0 * j / cols - 1.0)
        return (cx - R * (1.0 - math.cos(a)) - back, cy + R * math.sin(a), zc + hh * f)
    for i in range(len(fr) - 1):
        for j in range(cols):
            edge = d < 2 and (i == 0 or i == len(fr) - 2 or ((j == 0 or j == cols - 1) and kind == "rect"))
            m.quad(pt(fr[i], j), pt(fr[i], j + 1), pt(fr[i + 1], j + 1), pt(fr[i + 1], j), rim if edge else face, "scutum", face=(1.0, 0.0, 0.0))
            m.quad(pt(fr[i], j, 0.02), pt(fr[i], j + 1, 0.02), pt(fr[i + 1], j + 1, 0.02), pt(fr[i + 1], j, 0.02), "wood", None, 0.7, face=(-1.0, 0.0, 0.0))
    if d < 2:
        if kind != "rect":
            beam(m, (cx + 0.004, cy, zc - hh * 0.86), (cx + 0.004, cy, zc + hh * 0.86), 0.028, 0.02, rim, up=(1.0, 0.0, 0.0), cap=False)
        limb(m, (cx - 0.005, cy, zc), (cx + 0.085, cy, zc), [(0.0, 0.11), (0.55, 0.075), (1.0, 0.0)], 6, boss, "boss")
    else:
        box(m, (cx + 0.02, cy, zc), 0.05, 0.14, 0.14, boss)


def spear_local(d, length=2.5, pilum=False):
    """A spear in its own frame (the butt at the origin, +X to the point); pilum: the heavy javelin with its long iron shank."""
    if not pilum:
        return pike_local(d, length)
    m = Mesh()
    n = sides(d, 5, 4, 3)
    limb(m, (0.0, 0.0, 0.0), (1.15, 0.0, 0.0), [(0.0, 0.02 + 0.008 * d), (0.85, 0.022 + 0.008 * d), (1.0, 0.035 + 0.006 * d)], n, "ash", "shaft", cap0=True, cap1=True)
    limb(m, (1.15, 0.0, 0.0), (1.68, 0.0, 0.0), [(0.0, 0.011 + 0.006 * d), (1.0, 0.009 + 0.006 * d)], 3, "gun", None)
    limb(m, (1.68, 0.0, 0.0), (1.8, 0.0, 0.0), [(0.0, 0.028), (1.0, 0.0)], 3, "steel", None, cap0=True)
    return m


def _ancient(d, trunk="primary", skirt="primary", sleeve=None, shin="skin", foot="leather", shaven=True, rows=None, mount=None, pre="r."):
    """The body of a man of the ancient world: a trunk (a tunic, mail, a cuirass), a short skirt, bare arms under a short sleeve or a
    shoulder plate, bare legs (shin: a greave's paint), sandals. mount: the parts of his horse (he is its rider: "r." slots, the
    skirt cut for the saddle)."""
    parts = {} if mount is None else mount

    def P(slot):
        return parts.setdefault((pre if mount is not None else "") + slot, Mesh())
    if mount is not None and rows is None:
        rows = SEAT_R
    coat_trunk(P("spine"), d, mat=trunk, collar=None, buttons=False)
    coat_skirt(P("hips"), d, mat=skirt, turn=None, rows=rows or TUNIC)
    for s in ("L", "R"):
        arm_upper(P("upper_arm." + s), d, s, mat="skin", cap=sleeve or trunk)
        arm_fore(P("forearm." + s), d, s, mat="skin", cuff=None, hand="skin")
        leg_upper(P("thigh." + s), d, s, mat="skin", far=True)
        leg_lower(P("shin." + s), d, s, hose=shin, shoe=foot)
    if shaven:
        head_of(P("head"), d, shaven=True)
    else:
        head(P("head"), d)
    return parts, P


def heavy_swords(d):
    """The imperial legionary: a crested helmet with a neck guard, banded steel over a tunic in the faction's colour, plated shoulders,
    the big curved rectangular shield, a short sword in the fist."""
    parts, P = _ancient(d, trunk="steel", sleeve="steel")
    belt(P("hips"), d)
    helmet(P("head"), d, mat="steel", kind="roman", crest="fore", crest_mat="accent")
    scutum(P("forearm.L"), d, "rect")
    sword_part(P("forearm.R"), d)
    return _done(parts)


def legionaries(d):
    """The republic's legionary: a Montefortino helmet with a crest knob, a mail shirt over the tunic, the big oval scutum with a spine
    and a boss, a pilum (own slot "spear"), the gladius at the hip."""
    parts, P = _ancient(d, trunk="mail", sleeve="mail")
    belt(P("hips"), d)
    sword(P("hips"), d)
    helmet(P("head"), d, kind="monte", crest="knob")
    scutum(P("forearm.L"), d, "oval", hh=0.6)
    parts.setdefault("spear", Mesh()).take(spear_local(d, pilum=True))
    return _done(parts)


def triarii(d):
    """The veteran of the third line: a Montefortino helmet with a tall black plume, mail, greaves, the oval scutum, a long hasta."""
    parts, P = _ancient(d, trunk="mail", sleeve="mail", shin="bronze")
    belt(P("hips"), d)
    sword(P("hips"), d)
    helmet(P("head"), d, kind="monte", crest="plume", crest_mat="hair_b")
    scutum(P("forearm.L"), d, "oval", hh=0.6)
    parts.setdefault("spear", Mesh()).take(spear_local(d, 2.3))
    return _done(parts)


def spearmen(d):
    """The citizen hoplite: a Corinthian helmet with a tall crest, a linen corselet over the faction's tunic, the big round shield, a
    long spear."""
    parts, P = _ancient(d, trunk="linen", sleeve="primary", shaven=False)
    belt(P("hips"), d, "secondary")
    helmet(P("head"), d, kind="corinthian", crest="fore", crest_mat="accent")
    rodela(P("forearm.L"), d, 1.25, "bronze")
    parts.setdefault("spear", Mesh()).take(spear_local(d, 2.5))
    return _done(parts)


def hoplites(d):
    """The heavy hoplite: a bronze muscle cuirass, a Corinthian helmet with a horsehair crest, greaves, the aspis, the dory."""
    parts, P = _ancient(d, trunk="bronze", skirt="linen", sleeve="primary", shin="bronze", shaven=False)
    helmet(P("head"), d, kind="corinthian", crest="fore", crest_mat="crest")
    rodela(P("forearm.L"), d, 1.3, "bronze")
    parts.setdefault("spear", Mesh()).take(spear_local(d, 2.6))
    return _done(parts)


def pikemen(d):
    """The phalangite: the hoplite's helmet and corselet, a smaller shield hung at the left shoulder, the 5.6 m sarissa in both hands. Own slots:
    "pike" (the base set), "sword" (the melee set)."""
    parts, P = _ancient(d, trunk="linen", sleeve="primary", shaven=False)
    belt(P("hips"), d, "secondary")
    sword(P("hips"), d)
    helmet(P("head"), d, kind="corinthian", crest="fore", crest_mat="accent")
    # (the shield hangs at the left shoulder, on the trunk, its face outward: both hands are on the sarissa)
    t = Mesh()
    rodela(t, d, 0.85, "bronze")
    P("spine").take(t, lambda q: (0.03 - (q[1] - SHIELD_C[1]), 0.26 + (q[0] - SHIELD_C[0]), 1.27 + (q[2] - SHIELD_C[2])))
    parts.setdefault("pike", Mesh()).take(pike_local(d, 5.6))
    if d < 2:
        sword_part(parts.setdefault("sword", Mesh()), d)
    return _done(parts)


def shock_cavalry(d):
    """The heavy horseman of the successor kingdoms: a crested bronze helmet, a bronze cuirass over the faction's tunic, a round shield
    on the bridle arm, a 3.6 m lance; no stirrups. Own slots: "lance", "reins"."""
    parts = {}
    horse(parts, d, stirrups=False)
    parts, P = _ancient(d, trunk="bronze", skirt="linen", sleeve="primary", shin="bronze", shaven=False, mount=parts)
    helmet(P("head"), d, kind="roman", crest="fore", crest_mat="accent")
    rodela(P("forearm.L"), d, 0.9, "bronze")
    parts.setdefault("lance", Mesh()).take(pike_local(d, 3.6))
    return _done(parts)


def equites(d):
    """The republic's horseman: a Montefortino helmet with a knob, a mail shirt, a small round parma on the bridle arm, a hasta, the sword
    at the hip; no stirrups. Own slots: "lance", "reins"."""
    parts = {}
    horse(parts, d, stirrups=False)
    parts, P = _ancient(d, trunk="mail", sleeve="mail", mount=parts)
    belt(P("hips"), d)
    sword(P("hips"), d)
    helmet(P("head"), d, kind="monte", crest="knob")
    rodela(P("forearm.L"), d, 0.72, "bronze")
    parts.setdefault("lance", Mesh()).take(pike_local(d, 2.4))
    return _done(parts)


def archers(d):
    """The light bowman: a tunic, a cap in the facing colour, a quiver on the back, the bow in the left fist."""
    parts, P = _ancient(d)
    belt(P("hips"), d)
    soft_cap(P("head"), d, mat="secondary")
    on_back(P("spine"), d, "quiver")
    bow_part(P("forearm.L"), d)
    return _done(parts)


def javelinmen(d):
    """The skirmisher: a tunic, a leather cap, a small round shield, a javelin in the throwing hand and two across the back."""
    parts, P = _ancient(d)
    belt(P("hips"), d)
    leather_cap(P("head"), d)
    rodela(P("forearm.L"), d, 0.75, "bronze")
    on_back(P("spine"), d, "javelins")
    bar_part(P("forearm.R"), d, (-0.8, 0.0, -0.04), (0.6, 0.0, 0.03), (0.015, 0.015), 0.015, "wood", n=3)
    bar_part(P("forearm.R"), d, (0.6, 0.0, 0.03), (0.86, 0.0, 0.045), (0.03, 0.002), 0.008, "steel", cap=False)
    return _done(parts)


def slingers(d):
    """The slinger: a tunic, a leather cap, a sling in the right hand, a bag of stones at the hip."""
    parts, P = _ancient(d)
    belt(P("hips"), d)
    leather_cap(P("head"), d)
    bar_part(P("forearm.R"), d, (0.02, 0.0, 0.0), (0.62, 0.0, 0.0), (0.008, 0.008), 0.008, "rope", n=3)
    if d < 2:
        w = WRIST["R"]
        box(P("forearm.R"), add(w, (0.66, 0.0, 0.0)), 0.09, 0.07, 0.05, "hide")
        box(P("hips"), (0.0, -0.24, 0.9), 0.14, 0.07, 0.16, "canvas", None, top=(0.1, 0.05))
    return _done(parts)


def gastraphetes(d):
    """The belly-bow man: the bowman's body braced behind a stocked bow held in both hands (on the trunk, the hands brought to it)."""
    parts, P = _ancient(d)
    belt(P("hips"), d)
    soft_cap(P("head"), d, mat="secondary")
    on_back(P("spine"), d, "quiver")
    sp = P("spine")
    beam(sp, (0.12, 0.0, 1.18), (0.98, 0.0, 1.2), 0.03, 0.028, "wood")
    for sg in (1.0, -1.0):
        limb(sp, (0.93, 0.0, 1.2), (0.76, sg * 0.5, 1.2), [(0.0, 0.03, 0.02), (1.0, 0.014, 0.012)], 4 if d < 2 else 3, "wood", None, cap1=True)
        if d < 2:
            limb(sp, (0.76, sg * 0.5, 1.2), (0.3, 0.0, 1.215), [(0.0, 0.004), (1.0, 0.004)], 3, "quill", None)
    return _done(parts)


def crew(d):
    """An engine's crewman: a working tunic in the faction's colour with undyed sleeves, a leather belt, a cap with the faction's
    band, a tool pouch; no weapon."""
    parts, P = _ancient(d, sleeve="canvas")
    belt(P("hips"), d)
    leather_cap(P("head"), d, band="primary")
    pouch(P("hips"), d)
    return _done(parts)


FIGURES = {"musketeers": musketeers, "w_pikemen": w_pikemen, "buccaneers": buccaneers, "rodeleros": rodeleros, "cutlass": cutlass, "marines": marines,
           "grenadiers": grenadiers, "colonial_militia": colonial_militia, "coureurs": coureurs, "native_warriors": native_warriors,
           "native_bowmen": native_bowmen, "canoe_raiders": canoe_raiders, "atlatl": atlatl, "w_slingers": w_slingers, "torch_raiders": torch_raiders,
           "holcan": holcan, "shaman": shaman, "maroons": maroons, "w_crew": w_crew, "boarding_grenadiers": boarding_grenadiers, "sea_captain": sea_captain,
           "privateer": privateer, "missionary": missionary, "lancers": lancers, "pistoleers": pistoleers, "dragoons": dragoons,
           "mounted_arquebusiers": mounted_arquebusiers, "cannon": cannon, "mortar": mortar, "naval_gun": naval_gun,
           "heavy_swords": heavy_swords, "legionaries": legionaries, "triarii": triarii, "spearmen": spearmen, "hoplites": hoplites, "pikemen": pikemen,
           "archers": archers, "javelinmen": javelinmen, "slingers": slingers, "gastraphetes": gastraphetes, "crew": crew,
           "shock_cavalry": shock_cavalry, "equites": equites,
           "camel": camel_riders, "camel_archer": camel_archer, "elephant": elephant, "bolt_thrower": bolt_thrower, "scorpion": scorpion, "stone_thrower": stone_thrower}
OWN_SLOTS = {"musketeers": ["musket", "bayonet"], "w_pikemen": ["pike", "sword"], "buccaneers": ["musket"], "marines": ["musket", "cutlass"],
             "grenadiers": ["grenade", "sword"], "colonial_militia": ["musket"], "coureurs": ["musket"], "boarding_grenadiers": ["grenade"], "lancers": ["lance", "reins"],
             "pistoleers": ["pistol", "sword", "reins"], "dragoons": ["musket", "reins"], "mounted_arquebusiers": ["musket", "reins"],
             "cannon": ["blast"], "mortar": ["blast"], "naval_gun": ["blast"],
             "legionaries": ["spear"], "triarii": ["spear"], "spearmen": ["spear"], "hoplites": ["spear"], "pikemen": ["pike", "sword"],
             "shock_cavalry": ["lance", "reins"], "equites": ["lance", "reins"],
             "bolt_thrower": ["bolt", "string.L", "string.R"], "scorpion": ["bolt", "string.L", "string.R", "tripod", "poles"],
             "stone_thrower": ["stone", "rope"], "camel": ["reins"], "camel_archer": ["reins"]}
# The unit's melee twin (figures_v2.json variants): exported as variant 1 of the same mesh and slots.
TWIN = {"musketeers": "musketeers_bay", "w_pikemen": "w_pikemen_side", "marines": "marines_side", "grenadiers": "grenadiers_side",
        "colonial_militia": "colonial_militia_club", "pistoleers": "pistoleers_side", "pikemen": "pikemen_side"}
# The set's kind for the shader's pick rules (soldiers3d.gdshaderinc ob_pilot: 1 a musket's fire and load cycle, 2 a bow's, 0 other).
KIND = {"musketeers": 1, "buccaneers": 1, "marines": 1, "colonial_militia": 1, "coureurs": 1, "native_bowmen": 2, "archers": 2, "camel_archer": 2}
# 1: between a melee's strikes the figure holds its attack's first frame, not its rest (a pike is upright at rest).
GUARD = {"w_pikemen": 1, "lancers": 1, "pikemen": 1, "legionaries": 1, "triarii": 1, "spearmen": 1, "hoplites": 1, "shock_cavalry": 1, "equites": 1}


def build(uid, d):
    return FIGURES[uid](d)


# ---------------------------------------------------------------- the pose half (mathutils; called by export_fig3d.py)
# The rig's keyframed actions (build.py) were drawn for a 40 px card: the piece hangs on the trunk and the hands only come near it.
# A model seen close needs the hands ON the piece, so the figure states its drill here: where the piece is each frame (in the posed
# trunk's space, the hips' or between two of those), where each hand holds it, and (for the firing and the loading) the trunk's and the
# head's own turn; the arms are then solved (two bones, a pole for the elbow) and the legs, the walk and the falls stay the rig's.

def _M():
    import mathutils
    return mathutils


def rot_about(pivot, eul):
    mu = _M()
    R = mu.Euler([math.radians(x) for x in eul], "XYZ").to_matrix().to_4x4()
    return mu.Matrix.Translation(pivot) @ R @ mu.Matrix.Translation([-x for x in pivot])


def place_m(origin, xdir, up):
    mu = _M()
    x = mu.Vector(xdir).normalized()
    y = mu.Vector(up).cross(x)
    if y.length < 1e-4:
        y = mu.Vector((0.0, 1.0, 0.0)).cross(x)
    y.normalize()
    z = x.cross(y)
    M = mu.Matrix.Identity(4)
    for r in range(3):
        M[r][0], M[r][1], M[r][2], M[r][3] = x[r], y[r], z[r], origin[r]
    return M


def ik2(S, T, l1, l2, pole):
    """Two bones from S toward T: the elbow and the wrist (the wrist short of T if it is out of reach)."""
    dv = T - S
    dist = min(max(dv.length, abs(l1 - l2) + 1e-3), (l1 + l2) * 0.999)
    dn = dv.normalized()
    a = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
    h = math.sqrt(max(l1 * l1 - a * a, 0.0))
    p = pole - dn * pole.dot(dn)
    if p.length < 1e-5:
        p = _M().Vector((0.0, 0.0, -1.0))
    p.normalize()
    E = S + dn * a + p * h
    W = E + (S + dn * dist - E).normalized() * l2
    return E, W


def bone_m(rest_head, rest_tail, head, tail, base):
    """The rest-to-posed matrix of a bone drawn from rest_head -> rest_tail now lying head -> tail; `base` (3x3) is the turn it
    starts from (its parent's), so its roll follows the parent."""
    mu = _M()
    r0 = (base @ (mu.Vector(rest_tail) - mu.Vector(rest_head))).normalized()
    r1 = (tail - head).normalized()
    R = (r0.rotation_difference(r1).to_matrix() @ base)
    return mu.Matrix.Translation(head) @ R.to_4x4() @ mu.Matrix.Translation(-mu.Vector(rest_head)), R


def set_trunk(d, eul, head_eul=None):
    """The trunk turned by `eul` from the hips (the rig's own trunk keys dropped); the head carried with it, or given its own turn."""
    old = d["spine"].copy()
    d["spine"] = d["hips"] @ rot_about(SPINE_BASE, eul)
    if head_eul is None:
        d["head"] = d["spine"] @ old.inverted() @ d["head"]
    else:
        d["head"] = d["spine"] @ rot_about(NECK, head_eul)


def set_arm(d, s, T, pole):
    mu = _M()
    base = d["spine"].to_3x3()
    S = d["spine"] @ mu.Vector(SHOULDER[s])
    l1 = (mu.Vector(ELBOW[s]) - mu.Vector(SHOULDER[s])).length
    l2 = (mu.Vector(WRIST[s]) - mu.Vector(ELBOW[s])).length
    E, W = ik2(S, T, l1, l2, base @ mu.Vector(pole))
    d["upper_arm." + s], R = bone_m(SHOULDER[s], ELBOW[s], S, E, base)
    d["forearm." + s], _ = bone_m(ELBOW[s], WRIST[s], E, W, R)
    if "weapon." + s in d:
        d["weapon." + s] = d["forearm." + s]


# the musketeer's drill: (space, lock's point, the barrel's direction, the lock's up)
M_PORT = ("spine", (0.2, -0.1, 1.1), (0.16, 0.52, 0.84), (1.0, 0.0, 0.0))
M_AIM = ("hips", (0.37, -0.135, 1.495), (1.0, 0.03, 0.0), (0.0, 0.0, 1.0))
M_LOAD = ("hips", (0.21, 0.165, 0.47), (0.2, -0.09, 1.0), (1.0, 0.0, 0.0))
M_CHARGE = ("spine", (0.22, -0.17, 1.06), (1.0, 0.14, 0.1), (0.0, 0.0, 1.0))
HOLD_R = (-0.09, 0.0, -0.03)
HOLD_L = (0.36, 0.0, -0.02)
POLE = {"L": (-0.3, 0.5, -1.0), "R": (-0.3, -0.5, -1.0)}


def _gun(d, spec, back=0.0, lift=0.0, mixto=None, t=0.0):
    mu = _M()

    def world(sp):
        S = d[sp[0]]
        return S @ mu.Vector(sp[1]), (S.to_3x3() @ mu.Vector(sp[2])).normalized(), (S.to_3x3() @ mu.Vector(sp[3])).normalized()
    G, D, U = world(spec)
    if mixto:
        G2, D2, U2 = world(mixto)
        G, D, U = G.lerp(G2, t), D.lerp(D2, t).normalized(), U.lerp(U2, t).normalized()
    D = (D + mu.Vector((0.0, 0.0, lift))).normalized()
    return place_m(G - D * back, D, U)


def pose_musketeers(variant, act, i, n, d):
    mu = _M()
    V = mu.Vector
    out = {"musket": None, "bayonet": None}
    falling = act in ("death", "fall")
    hands = {"L": HOLD_L, "R": HOLD_R}
    poles = dict(POLE)
    free_r = None
    if variant == 1:
        back = [0.12, -0.2, -0.26, -0.04][i] if act == "attack" else 0.0
        Mg = _gun(d, M_CHARGE, back=back)
        hands["L"] = (0.3, 0.0, -0.03)
    elif act == "attack":
        set_trunk(d, [(0, 4, -42), (0, -3, -42), (0, 0, -42), (0, 3, -42)][i], [(9, 5, 38), (7, -2, 38), (8, 2, 38), (9, 4, 38)][i])
        Mg = _gun(d, M_AIM, back=[0.0, 0.06, 0.03, 0.0][i], lift=[0.0, 0.1, 0.05, -0.01][i])
        hands["L"] = (0.3, 0.0, -0.035)
        poles["R"] = (-0.2, -1.0, -0.25)
        poles["L"] = (0.0, 0.25, -1.0)
    elif act == "attack2":
        set_trunk(d, [(0, 8, 6), (0, 4, 12), (0, 12, 12), (0, 5, -4)][i], [(0, 16, 6), (0, 4, 0), (0, 14, 0), (0, 8, 8)][i])
        Mg = _gun(d, M_LOAD, mixto=M_PORT, t=[0.0, 0.0, 0.0, 0.55][i])
        hands["L"] = (0.58, 0.0, 0.0)
        if i == 0:
            free_r = d["spine"] @ V((0.19, -0.03, 1.27))        # the hand to a charge on the bandolier
        elif i == 1:
            free_r = Mg @ V((1.3, 0.0, 0.03))                   # the rammer drawn, over the muzzle
        elif i == 2:
            free_r = Mg @ V((1.1, 0.0, 0.03))                    # driven down
    else:
        Mg = _gun(d, M_PORT)
    if falling:
        # the piece goes down with the man and comes to lie flat
        t = i / max(n - 1, 1)
        G = Mg.to_translation()
        D = (Mg.to_3x3() @ V((1.0, 0.0, 0.0)))
        D = V((D.x, D.y, D.z * (1.0 - t))).normalized()
        G = V((G.x, G.y, G.z * (1.0 - t) + 0.05 * t))
        Mg = place_m(G, D, (0.0, 0.0, 1.0))
    else:
        for s in ("L", "R"):
            T = Mg @ V(hands[s])
            if s == "R" and free_r is not None:
                T = free_r
            set_arm(d, s, T, poles[s])
    out["musket"] = Mg
    out["bayonet"] = Mg if variant == 1 else None
    return out


# the pikeman's drill: the butt's point, the shaft's direction
P_ORDER = ("root", (0.17, -0.37, 0.0), (0.02, 0.0, 1.0), (1.0, 0.0, 0.0))
P_ADVANCE = ("spine", (0.13, -0.35, 0.8), (-0.05, 0.02, 1.0), (1.0, 0.0, 0.0))
P_CHARGE = ("hips", (-1.1, -0.15, 1.4), (1.0, 0.02, -0.015), (0.0, 0.0, 1.0))
P_BRACE = ("root", (-0.4, -0.2, 0.03), (1.0, 0.06, 0.4), (0.0, 0.0, 1.0))
HILT = (0.1, 0.275, 1.04)


def pose_w_pikemen(variant, act, i, n, d):
    mu = _M()
    V = mu.Vector
    out = {"pike": None, "sword": None}
    falling = act in ("death", "fall")
    hilt = d["hips"] @ V(HILT)
    if variant == 1:
        # the sword drawn: the rig's own cut and guard; the left hand steadies the scabbard
        if not falling:
            set_arm(d, "L", hilt, POLE["L"])
        out["sword"] = d["forearm.R"]
        return out
    tl = None
    pole_r = (-0.2, -1.0, -0.4)
    if act in ("attack", "attack2"):
        set_trunk(d, [(0, 5, -50), (0, 10, -46), (0, 12, -46), (0, 6, -50)][i], [(0, 0, 46), (0, -4, 42), (0, -5, 42), (0, 0, 46)][i])
        back = [0.25, -0.35, -0.45, 0.0][i] if act == "attack" else [0.1, -0.25, -0.2, 0.0][i]
        Mg = _gun(d, P_CHARGE, back=back, lift=0.0 if act == "attack" else [0.0, 0.03, 0.03, 0.0][i])
        tr, tl = Mg @ V((0.45, 0.0, 0.0)), Mg @ V((1.5, 0.0, 0.0))
        pole_r = (-0.2, -0.6, -1.0)
    elif act == "crouch":
        Mg = _gun(d, P_ORDER, mixto=P_BRACE, t=[0.4, 0.8, 1.0, 1.0][i])
        tr, tl = Mg @ V((0.62, 0.0, 0.0)), Mg @ V((1.2, 0.0, 0.0))
        pole_r = (-0.2, -0.6, -1.0)
    elif act == "walk":
        Mg = _gun(d, P_ADVANCE)
        tr = Mg @ V((0.05, 0.0, 0.0))
        pole_r = (-1.0, -0.4, -0.2)
    else:
        Mg = _gun(d, P_ORDER)
        tr = Mg @ V((1.36, 0.0, 0.0))
    if falling:
        t = i / max(n - 1, 1)
        G = Mg.to_translation()
        D = (Mg.to_3x3() @ V((1.0, 0.0, 0.0)))
        D = V((D.x + 0.9 * t, D.y - 0.25 * t, D.z * (1.0 - t))).normalized()
        Mg = place_m(V((G.x - 1.2 * t, G.y, G.z * (1.0 - t) + 0.04 * t)), D, (0.0, 0.0, 1.0))
    else:
        set_arm(d, "R", tr, pole_r)
        set_arm(d, "L", tl if tl is not None else hilt, POLE["L"] if tl is None else (0.0, 0.3, -1.0))
    out["pike"] = Mg
    return out


def pose_marines(variant, act, i, n, d):
    if variant == 0:
        out = pose_musketeers(0, act, i, n, d)
        out["cutlass"] = None
        return out
    # the cutlass drawn (the rig's cut), the musket slung across the back
    return {"musket": d["spine"] @ place_m(*SLUNG), "cutlass": d["forearm.R"]}


def pose_grenadiers(variant, act, i, n, d):
    if variant == 1:
        return {"grenade": None, "sword": d["forearm.R"]}
    return {"grenade": None if (act == "attack" and i in (1, 2)) else d["forearm.R"], "sword": None}


def pose_holcan(variant, act, i, n, d):
    # the long club is the right fist's; the left hand comes to its haft
    if act not in ("death", "fall"):
        mu = _M()
        w = WRIST["R"]
        set_arm(d, "L", d["forearm.R"] @ mu.Vector((w[0] + 0.2, w[1], w[2] + 0.03)), (0.0, 0.4, -1.0))
    return {}


def pose_boarders(variant, act, i, n, d):
    return {"grenade": None if (act == "attack" and i in (1, 2)) else d["forearm.L"]}


# ---- the mounted drill
def _mount(d, seat=H_SEAT, pre="r."):
    """The rider's bones as a foot figure's: {bone: the foot figure's rest space -> posed} (the seat folded in)."""
    T = _M().Matrix.Translation(seat)
    return {k[len(pre):]: d[k] @ T for k in list(d) if k.startswith(pre)}


def _dismount(d, r, pre="r."):
    for k, m in r.items():
        d[pre + k] = m


def set_leg(d, s, T, pole):
    mu = _M()
    base = d["hips"].to_3x3()
    S = d["hips"] @ mu.Vector(HIP[s])
    l1 = (mu.Vector(KNEE[s]) - mu.Vector(HIP[s])).length
    l2 = (mu.Vector(ANKLE[s]) - mu.Vector(KNEE[s])).length
    Kn, A = ik2(S, T, l1, l2, base @ mu.Vector(pole))
    d["thigh." + s], R = bone_m(HIP[s], KNEE[s], S, Kn, base)
    d["shin." + s], _ = bone_m(KNEE[s], ANKLE[s], Kn, A, R)


BIT = (1.37, 0.0, 1.585)            # between the bit's rings (the horse's rest space, on its head)
REINS = (0.36, 0.04, 1.66)          # the bridle hand over the withers (the horse's rest space, on its body)


def _seat(d, act, i, seat=H_SEAT, feet=STIRRUP, reins=REINS, knees=0.6, hand=True):
    """The rider sat down in his saddle: the feet in the stirrups, the knees out round the barrel; the bridle hand to the reins. Returns
    his bones (foot figure spaces) and whether he sits (False while he is thrown: the rig's fall, his bones as they are)."""
    mu = _M()
    r = _mount(d, seat)
    if act == "death" and i > 0:
        _dismount(d, r)
        return r, False
    for s, sg in (("L", 1.0), ("R", -1.0)):
        set_leg(r, s, d["body"] @ mu.Vector(feet[s]), (1.0, sg * knees, 0.4))
    if hand:
        set_arm(r, "L", d["body"] @ mu.Vector(reins), (-0.4, 0.6, -1.0))
    return r, True


def _reins(d, r, dropped=False, bit=BIT, rest=(0.5, 0.0, 1.6)):
    """The reins' own slot: a metre of strap from the bit (on the horse's head) stretched to the bridle hand (dropped: to the withers,
    while both hands are on the piece)."""
    mu = _M()
    bit = d["head"] @ mu.Vector(bit)
    hand = r["forearm.L"] @ mu.Vector((WRIST["L"][0] + 0.07, WRIST["L"][1], WRIST["L"][2]))
    if dropped:
        hand = d["body"] @ mu.Vector(rest)
    Mr = place_m(bit, hand - bit, d["head"].to_3x3() @ mu.Vector((0.0, 0.0, 1.0)))
    ln = (hand - bit).length
    for k in range(3):
        Mr[k][0] *= ln
    return Mr


# the lance: (space, the butt, the shaft's direction, the pennon's side); the fist `L_HAND` up the shaft
L_ORDER = ("body", (0.22, -0.45, 0.98), (0.05, -0.03, 1.0), (-1.0, 0.0, 0.0))
L_SLOPE = ("r:hips", (-0.52, -0.38, 0.46), (0.8, 0.02, 0.6), (0.0, 0.0, 1.0))
L_COUCH = ("r:hips", (-0.82, -0.29, 1.15), (1.0, 0.03, -0.02), (0.0, 0.0, 1.0))


def _lance(d, r, spec, back=0.0, lift=0.0, mixto=None, t=0.0):
    """_gun for a rider: a space "r:bone" is his own (a foot figure's rest space), any other the horse's; a mix stays in one of them."""
    own = spec[0].startswith("r:")

    def sp(q):
        return ((q[0][2:],) + tuple(q[1:]) if own else q) if q else None
    return _gun(r if own else d, sp(spec), back=back, lift=lift, mixto=sp(mixto), t=t)


def pose_lancers(variant, act, i, n, d):
    mu = _M()
    V = mu.Vector
    r, sat = _seat(d, act, i)
    if not sat:
        # thrown: the lance falls beside the horse
        t = i / max(n - 1, 1)
        return {"lance": place_m(V((-0.6, -0.75 - 0.3 * t, 0.9 * (1.0 - t) + 0.04)), V((1.0, -0.12, 0.3 * (1.0 - t))), (0.0, 0.0, 1.0)), "reins": None}
    if act == "attack":
        Mg = _lance(d, r, L_COUCH, back=[0.1, -0.1, -0.2, -0.04][i])
        hand, pole = 1.0, (-1.0, -0.5, -0.3)
    elif act == "gallop":
        Mg = _lance(d, r, L_SLOPE)
        hand, pole = 0.95, (-1.0, -0.5, -0.4)
    else:
        Mg = _lance(d, r, L_ORDER)
        hand, pole = 0.78, (-0.6, -0.6, -1.0)
    set_arm(r, "R", Mg @ V((hand, 0.0, 0.0)), pole)
    out = {"lance": Mg, "reins": _reins(d, r)}
    _dismount(d, r)
    return out


# the reiter's pistol: (space, the grip, the barrel's direction, its top)
R_READY = ("r:spine", (0.24, -0.3, 1.3), (0.22, 0.0, 1.0), (-1.0, 0.0, 0.0))
R_LEVEL = ("r:spine", (0.5, -0.24, 1.43), (1.0, 0.04, 0.0), (0.0, 0.0, 1.0))
R_HOLSTER = ((0.25, -0.193, 1.56), (0.48, 0.16, -0.86), (1.0, 0.0, 0.3))      # (the horse's rest space, on its body)


def pose_pistoleers(variant, act, i, n, d):
    mu = _M()
    V = mu.Vector
    r, sat = _seat(d, act, i)
    out = {"pistol": None, "sword": None, "reins": _reins(d, r) if sat else None}
    if variant == 1:
        # the broadsword drawn (the rig's cut), the pistol back in its holster
        out["sword"] = r["forearm.R"]
        out["pistol"] = d["body"] @ place_m(*R_HOLSTER)
    elif sat:
        if act == "attack":
            set_trunk(r, [(0, 3, -10), (0, 2, -14), (0, 2, -14), (0, 3, -8)][i], [(0, 0, 8), (0, -2, 12), (0, -2, 12), (0, 0, 6)][i])
            Mg = _lance(d, r, R_LEVEL, back=[0.0, 0.06, 0.03, 0.0][i], lift=[0.0, 0.12, 0.05, 0.0][i], mixto=R_READY, t=[0.3, 0.0, 0.0, 0.55][i])
        else:
            Mg = _lance(d, r, R_READY)
        set_arm(r, "R", Mg @ V((0.0, 0.0, 0.0)), (-0.3, -0.7, -1.0))
        out["pistol"] = Mg
        out["reins"] = _reins(d, r)
    _dismount(d, r)
    return out


# a piece carried on horseback: across the saddle bow under the right hand; the aim over the horse's near ear
D_ACROSS = ("r:hips", (0.2, -0.13, 1.03), (0.36, 0.9, 0.26), (0.0, 0.0, 1.0))
D_AIM = ("r:hips", (0.36, -0.1, 1.5), (1.0, 0.24, 0.0), (0.0, 0.0, 1.0))


def pose_dragoons(variant, act, i, n, d):
    mu = _M()
    V = mu.Vector
    r, sat = _seat(d, act, i)
    if not sat:
        t = i / max(n - 1, 1)
        return {"musket": place_m(V((0.1, 0.7 + 0.3 * t, 0.7 * (1.0 - t) + 0.05)), V((1.0, 0.3, 0.0)), (0.0, 0.3, 1.0)), "reins": None}
    aim = act == "attack"
    if aim:
        set_trunk(r, [(0, 4, -30), (0, 3, -34), (0, 3, -34), (0, 4, -26)][i], [(6, 4, 40), (8, 5, 44), (8, 5, 44), (5, 3, 36)][i])
        Mg = _lance(d, r, D_AIM, back=[0.0, 0.06, 0.03, 0.0][i], lift=[0.0, 0.1, 0.04, 0.0][i], mixto=D_ACROSS, t=[0.25, 0.0, 0.0, 0.45][i])
        set_arm(r, "L", Mg @ V(HOLD_L), POLE["L"])
    else:
        Mg = _lance(d, r, D_ACROSS)
    set_arm(r, "R", Mg @ V(HOLD_R), POLE["R"])
    out = {"musket": Mg, "reins": _reins(d, r, dropped=aim)}
    _dismount(d, r)
    return out


# a spear: grounded upright by the right foot at the halt, carried upright on the march; levelled in the fist to fight (the rig's thrust)
S_ORDER = ("root", (0.2, -0.38, 0.0), (0.03, 0.0, 1.0), (1.0, 0.0, 0.0))
S_CARRY = ("spine", (0.16, -0.37, 0.28), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0))
S_GRIP = {"legionaries": 0.62, "triarii": 0.85}


def pose_spear(uid):
    grip = S_GRIP.get(uid, 0.95)

    def fn(variant, act, i, n, d):
        mu = _M()
        V = mu.Vector
        w = WRIST["R"]
        if act in ("idle", "rest"):
            Mg = _gun(d, S_ORDER)
            set_arm(d, "R", Mg @ V((1.22, 0.0, 0.0)), (-0.6, -0.6, -1.0))
        elif act in ("walk", "sidestep", "backstep"):
            Mg = _gun(d, S_CARRY)
            set_arm(d, "R", Mg @ V((0.92, 0.0, 0.0)), (-0.6, -0.6, -1.0))
        else:
            Mg = d["forearm.R"] @ place_m((w[0] - grip, w[1], w[2] - 0.02), (1.0, 0.0, 0.03), (0.0, 0.0, 1.0))
        return {"spear": Mg}
    return fn


def pose_gastraphetes(variant, act, i, n, d):
    if act not in ("death", "fall"):
        mu = _M()
        set_arm(d, "R", d["spine"] @ mu.Vector((0.3, -0.035, 1.17)), POLE["R"])
        set_arm(d, "L", d["spine"] @ mu.Vector((0.62, 0.04, 1.17)), POLE["L"])
    return {}


def pose_gun(variant, act, i, n, d):
    return {"blast": d["barrel"] if act == "attack" and i == 1 else None}


def pose_camel(archer):
    """The camel's rider: sat on the hump, his feet forward on its shoulders; the rein hand before the saddle (the archer's two hands
    are the rig's: his rein lies on the camel's neck while he shoots)."""
    def fn(variant, act, i, n, d):
        r, sat = _seat(d, act, i, seat=C_SEAT, feet=C_FEET, reins=C_REINS, knees=0.9, hand=not archer)
        if not sat:
            return {"reins": None}
        out = {"reins": _reins(d, r, dropped=archer, bit=C_BIT, rest=(0.3, 0.0, 2.05))}
        _dismount(d, r)
        return out
    return fn


def pose_elephant(variant, act, i, n, d):
    """The elephant's crew on its bones: each man's seat folded in; the driver's legs astride the neck (while he rides)."""
    mu = _M()
    for pre in ("d.", "j0.", "j1."):
        r = _mount(d, E_SEATS[pre], pre)
        if pre == "d." and not (act == "death" and i > 0):
            for s, sg in (("L", 1.0), ("R", -1.0)):
                set_leg(r, s, d["body"] @ mu.Vector(E_KNEES[s]), (1.0, sg * 1.2, 0.3))
        _dismount(d, r, pre)
    return {}


def span_m(a, b, up=(0.0, 0.0, 1.0)):
    """A metre-long piece along +X stretched from a to b."""
    M = place_m(a, b - a, up)
    ln = (b - a).length
    for k in range(3):
        M[k][0] *= ln
    return M


def pose_torsion(s, zf, carried):
    T, _k = _bt(s, zf)

    def fn(variant, act, i, n, d):
        mu = _M()
        tl = d["arm.L"] @ mu.Vector(T(BT_TIP))
        tr = d["arm.R"] @ mu.Vector(T((BT_TIP[0], -BT_TIP[1], BT_TIP[2])))
        drawn = act == "idle" or (act == "attack" and i != 1)
        c = d["slide"] @ mu.Vector(T(BT_CLAW)) if drawn else (tl + tr) / 2
        gone = act == "death" and i > 0
        out = {"bolt": d["slide"] if act == "idle" or (act == "attack" and i == 0) else None,
               "string.L": None if gone else span_m(tl, c), "string.R": None if gone else span_m(tr, c)}
        if carried:
            out["tripod"] = None if act == "walk" else d["stand"]
            out["poles"] = d["frame"] if act == "walk" else None
        return out
    return fn


def pose_onager(variant, act, i, n, d):
    mu = _M()
    hauled = act in ("idle", "walk") or (act == "attack" and i != 1)
    return {"stone": d["arm"] if act == "idle" or (act == "attack" and i in (0, 3)) else None,
            "rope": span_m(d["frame"] @ mu.Vector(ON_WINCH), d["arm"] @ mu.Vector(ON_ARM)) if hauled else None}


POSES = {"musketeers": pose_musketeers, "w_pikemen": pose_w_pikemen, "buccaneers": pose_musketeers, "marines": pose_marines, "grenadiers": pose_grenadiers,
         "colonial_militia": pose_musketeers, "coureurs": pose_musketeers, "holcan": pose_holcan, "boarding_grenadiers": pose_boarders, "lancers": pose_lancers, "pistoleers": pose_pistoleers,
         "dragoons": pose_dragoons, "mounted_arquebusiers": pose_dragoons,
         "cannon": pose_gun, "mortar": pose_gun, "naval_gun": pose_gun,
         "camel": pose_camel(False), "camel_archer": pose_camel(True), "elephant": pose_elephant,
         "bolt_thrower": pose_torsion(1.0, 1.0, False), "scorpion": pose_torsion(0.6, 0.82, True), "stone_thrower": pose_onager,
         "legionaries": pose_spear("legionaries"), "triarii": pose_spear("triarii"), "spearmen": pose_spear("spearmen"), "hoplites": pose_spear("hoplites"),
         "pikemen": pose_w_pikemen, "gastraphetes": pose_gastraphetes, "shock_cavalry": pose_lancers, "equites": pose_lancers}


def pose(uid, variant, act, i, n, d):
    """d: {bone: 4x4 rest-to-posed} (changed in place); returns {own slot: 4x4, or None while it does not show}. A figure with no drill
    of its own (its weapons on the rig's bones) keeps the rig's poses."""
    return POSES[uid](variant, act, i, n, d) if uid in POSES else {}
