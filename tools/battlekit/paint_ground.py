"""The ground's tiles, painted (2026-11-16; docs/design/art_pipeline.md "The ground pass"): seamless 512 px tiles for the 3D battle
view's ground shader, in the way a diorama's ground is made: flock and static grass, sieved earth with grit, cobbles set in sand,
flagstones, raked furrows, cork-bark rock, beach sand, a wood's leaf litter. Plain Python (numpy + PIL), no Blender:

    python3 tools/battlekit/paint_ground.py [--out assets/battlekit/ground2] [--size 512] [--sheet PNG]

Every tile wraps (periodic noise, wrapped stamps), is painted near the mid tone of its kind (the shader tints it by the palette)
and is meant to cover 6 to 8 m, so it is sharp at the closest zoom (32 px a metre); the shader hides the repeat with its own
large noise. `--sheet` also writes a contact sheet of all tiles, each drawn 2 x 2 to show the wrap."""
import argparse
import math
import os

import numpy as np
from PIL import Image


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "battlekit", "ground2"))
    ap.add_argument("--size", type=int, default=512)
    ap.add_argument("--sheet", default="")
    a = ap.parse_args()
    S = a.size
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / float(S)

    def rng(seed):
        return np.random.default_rng(seed)

    def pnoise(scale, seed):
        """Periodic smooth value noise, 0..1: `scale` cells across the tile."""
        g = rng(seed).uniform(0, 1, (scale, scale)).astype(np.float32)
        fx, fy = xx * scale, yy * scale
        ix, iy = np.floor(fx).astype(int) % scale, np.floor(fy).astype(int) % scale
        jx, jy = (ix + 1) % scale, (iy + 1) % scale
        tx, ty = fx - np.floor(fx), fy - np.floor(fy)
        tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
        return (g[iy, ix] * (1 - tx) + g[iy, jx] * tx) * (1 - ty) + (g[jy, ix] * (1 - tx) + g[jy, jx] * tx) * ty

    def fbm(seed, scales=(4, 9, 19, 41), weights=(0.45, 0.28, 0.17, 0.10)):
        n = np.zeros((S, S), np.float32)
        for k, (sc, w) in enumerate(zip(scales, weights)):
            n += pnoise(sc, seed + k * 7) * w
        return n

    def grain(seed, amp, blur=0):
        g = rng(seed).normal(0, 1, (S, S)).astype(np.float32)
        for _ in range(blur):
            g = (g + np.roll(g, 1, 0) + np.roll(g, -1, 0) + np.roll(g, 1, 1) + np.roll(g, -1, 1)) / 5.0 * 1.6
        return g * amp

    def streak(seed, amp, ln=6, axis=0):
        """Short fibres: white noise smeared along one axis."""
        g = rng(seed).normal(0, 1, (S, S)).astype(np.float32)
        acc = np.zeros_like(g)
        for k in range(ln):
            acc += np.roll(g, k, axis)
        return acc / math.sqrt(ln) * amp

    def wrapd(px, py):
        """Wrapped offsets from a point (0..1) to every pixel."""
        dx = (xx - px + 0.5) % 1.0 - 0.5
        dy = (yy - py + 0.5) % 1.0 - 0.5
        return dx, dy

    def stamps(img, seed, n, rmin, rmax, cols, shade=0.25, squash=(0.6, 1.0), soft=0.0):
        """Small rounded stones or leaves: n ellipses, each a colour of `cols`, lit from the upper left, a dark rim low right."""
        r = rng(seed)
        for _ in range(n):
            px, py = r.uniform(0, 1), r.uniform(0, 1)
            rad = r.uniform(rmin, rmax) / S
            sq = r.uniform(*squash)
            ang = r.uniform(0, math.pi)
            col = np.array(cols[int(r.integers(0, len(cols)))], np.float32) * r.uniform(0.88, 1.12)
            x0, x1 = int((px - rad * 1.3) * S) - 1, int((px + rad * 1.3) * S) + 2
            y0, y1 = int((py - rad * 1.3) * S) - 1, int((py + rad * 1.3) * S) + 2
            ix = np.arange(x0, x1) % S
            iy = np.arange(y0, y1) % S
            gx = (np.arange(x0, x1) + 0.5) / S - px
            gy = (np.arange(y0, y1) + 0.5) / S - py
            GX, GY = np.meshgrid(gx, gy)
            u = GX * math.cos(ang) + GY * math.sin(ang)
            v = (-GX * math.sin(ang) + GY * math.cos(ang)) / sq
            d = np.sqrt(u * u + v * v) / rad
            m = np.clip((1.0 - d) / max(soft, 0.12), 0, 1)
            lit = 1.0 + shade * np.clip((-GX - GY) / (rad * 1.4), -1, 1) * (0.5 + 0.5 * d)
            sub = img[np.ix_(iy, ix)]
            sub[:] = sub * (1 - m[..., None]) + (col[None, None, :] * lit[..., None]) * m[..., None]
            img[np.ix_(iy, ix)] = sub
        return img

    def voronoi(cells, seed, jitter=0.85):
        """Wrapped Voronoi on a jittered grid: the nearest point's id, the distance to it and to the next (in cells)."""
        r = rng(seed)
        ptx = (np.arange(cells)[None, :] + 0.5 + r.uniform(-0.5, 0.5, (cells, cells)) * jitter)
        pty = (np.arange(cells)[:, None] + 0.5 + r.uniform(-0.5, 0.5, (cells, cells)) * jitter)
        fx, fy = xx * cells, yy * cells
        cx, cy = np.floor(fx).astype(int), np.floor(fy).astype(int)
        f1 = np.full((S, S), 9.0, np.float32)
        f2 = np.full((S, S), 9.0, np.float32)
        idc = np.zeros((S, S), np.int32)
        for oy in (-1, 0, 1):
            for ox in (-1, 0, 1):
                nx, ny = (cx + ox), (cy + oy)
                wx, wy = nx % cells, ny % cells
                dx = ptx[wy, wx] + (nx - wx) - fx
                dy = pty[wy, wx] + (ny - wy) - fy
                d = np.sqrt(dx * dx + dy * dy)
                closer = d < f1
                f2 = np.where(closer, f1, np.minimum(f2, d))
                idc = np.where(closer, wy * cells + wx, idc)
                f1 = np.where(closer, d, f1)
        return idc, f1, f2

    def col3(c):
        o = np.empty((S, S, 3), np.float32)
        o[:] = c
        return o

    tiles = {}

    # --- grass: flock and static grass, three greens of fibre, a little straw, the earth showing in gaps
    g = col3((0.33, 0.46, 0.21))
    g *= (0.91 + 0.18 * fbm(11, (7, 15, 31, 63)))[..., None]
    fib = streak(13, 1.0, 5, 0) * 0.6 + streak(14, 1.0, 3, 1) * 0.4
    g[fib > 0.75] = g[fib > 0.75] * np.array((1.22, 1.20, 0.95), np.float32)            # light blades
    g[fib < -0.8] = g[fib < -0.8] * np.array((0.72, 0.80, 0.70), np.float32)             # the shade between them
    straw = (grain(15, 1.0, 1) > 1.25) & (pnoise(7, 16) > 0.5)
    g[straw] = (0.62, 0.58, 0.30)
    gap = fbm(17, (9, 21, 43), (0.5, 0.3, 0.2)) + grain(18, 0.05)
    gm = np.clip((0.30 - gap) / 0.05, 0, 1)[..., None] * 0.30   # (small and faint: a strong patch shows the repeat)
    g = g * (1 - gm) + col3((0.36, 0.29, 0.17)) * gm
    tiles["grass"] = g + grain(19, 0.018)[..., None]

    # --- dry grass (the arid and dry palettes): straw and ochre flock, more earth
    d = col3((0.60, 0.54, 0.31))
    d *= (0.91 + 0.18 * fbm(21, (7, 15, 31, 63)))[..., None]
    fib = streak(23, 1.0, 6, 0) * 0.6 + streak(24, 1.0, 3, 1) * 0.4
    d[fib > 0.75] = d[fib > 0.75] * np.array((1.16, 1.14, 1.0), np.float32)
    d[fib < -0.8] = d[fib < -0.8] * np.array((0.74, 0.76, 0.72), np.float32)
    green = (pnoise(13, 25) > 0.66) & (grain(26, 1.0, 1) > 0.4)
    d[green] = d[green] * np.array((0.72, 0.92, 0.66), np.float32)
    gap = fbm(27, (8, 19, 41), (0.5, 0.3, 0.2)) + grain(28, 0.05)
    gm = np.clip((0.34 - gap) / 0.05, 0, 1)[..., None] * 0.35
    d = d * (1 - gm) + col3((0.50, 0.40, 0.25)) * gm
    tiles["dry"] = d + grain(29, 0.018)[..., None]

    # --- dirt: sieved earth trodden hard, grit and small stones
    e = col3((0.66, 0.56, 0.40))
    e *= (0.94 + 0.12 * fbm(31, (7, 15, 31, 63)))[..., None]
    e += grain(32, 0.035, 1)[..., None]
    e = stamps(e, 33, 520, 1.2, 3.2, [(0.76, 0.70, 0.58), (0.56, 0.50, 0.42), (0.70, 0.62, 0.48), (0.48, 0.42, 0.34)], shade=0.3)
    e = stamps(e, 34, 26, 4.0, 8.0, [(0.72, 0.67, 0.57), (0.58, 0.54, 0.47)], shade=0.35)
    dark = fbm(35, (5, 11), (0.6, 0.4))
    e *= (1.0 - 0.04 * np.clip((dark - 0.55) / 0.2, 0, 1))[..., None]
    tiles["dirt"] = e

    # --- cobble: river stones set in sand, each its own tone, rounded under the light
    idc, f1, f2 = voronoi(15, 41)
    r_ = rng(42)
    tone = r_.uniform(0.80, 1.18, 15 * 15).astype(np.float32)[idc]
    hue = r_.uniform(-1, 1, 15 * 15).astype(np.float32)[idc]
    c = col3((0.60, 0.565, 0.50)) * tone[..., None]
    c[..., 0] += hue * 0.02
    c[..., 2] -= hue * 0.02
    edge = f2 - f1
    dome = np.clip(edge / 0.5, 0, 1) ** 0.6
    c *= (0.62 + 0.46 * dome)[..., None]
    c *= (1.0 + 0.06 * (pnoise(31, 43) - 0.5))[..., None]
    joint = np.clip(1.0 - edge / 0.09, 0, 1)
    c = c * (1 - joint[..., None]) + col3((0.42, 0.36, 0.26)) * (0.85 + 0.3 * pnoise(47, 44))[..., None] * joint[..., None]
    tiles["cobble"] = c + grain(45, 0.02)[..., None]

    # --- flag: dressed flagstones in courses of unequal height, chipped arrises, sand in the joints
    f = col3((0.70, 0.66, 0.58))
    r_ = rng(51)
    rows = [0.0]
    while rows[-1] < 0.999:
        rows.append(min(1.0, rows[-1] + r_.choice([1 / 8, 1 / 8, 3 / 16, 1 / 16 + 1 / 8])))
    jmask = np.zeros((S, S), np.float32)
    for k in range(len(rows) - 1):
        y0, y1 = int(rows[k] * S), int(rows[k + 1] * S)
        x = r_.uniform(0, 0.2)
        xs = [x]
        while xs[-1] < x + 1.0 - 1e-6:
            xs.append(min(x + 1.0, xs[-1] + r_.choice([0.14, 0.18, 0.22, 0.27])))
        for q in range(len(xs) - 1):
            a0, a1 = int(xs[q] * S), int(xs[q + 1] * S)
            cols_ = np.arange(a0, a1) % S
            t = np.array((0.70, 0.66, 0.58), np.float32) * r_.uniform(0.86, 1.12) + np.array((1.0, 0.1, -1.0), np.float32) * r_.uniform(-0.012, 0.012)
            f[y0:y1, cols_] = t
            f[y0:y0 + 2, cols_] *= 1.10
            f[y1 - 3:y1, cols_] *= 0.80
            jmask[y0:y1, np.array([a1 - 1, a1 - 2]) % S] = 1.0
            f[y0:y1, np.array([a0, a0 + 1]) % S] *= 1.06
        jmask[y1 - 2:y1, :] = 1.0
    f *= (0.93 + 0.14 * fbm(53, (6, 15, 33), (0.5, 0.3, 0.2)))[..., None]
    f += grain(54, 0.02, 1)[..., None]
    f = f * (1 - jmask[..., None]) + col3((0.44, 0.38, 0.28)) * jmask[..., None]
    chips = (grain(55, 1.0, 1) > 1.9)
    f[chips] *= 0.82
    tiles["flag"] = f

    # --- sand: a beach raked by the wind, shell and weed in it
    s = col3((0.82, 0.74, 0.54))
    rip = np.sin((yy * 26 + (pnoise(5, 61) - 0.5) * 3.0 + (pnoise(13, 66) - 0.5) * 1.2) * 2 * math.pi)
    s *= (0.975 + 0.025 * rip * pnoise(4, 67))[..., None]
    s *= (0.93 + 0.14 * fbm(62))[..., None]
    s += grain(63, 0.03)[..., None]
    s = stamps(s, 64, 90, 0.9, 2.0, [(0.95, 0.93, 0.86), (0.88, 0.80, 0.70)], shade=0.2)
    s = stamps(s, 65, 40, 1.0, 2.6, [(0.30, 0.27, 0.17), (0.40, 0.33, 0.20)], shade=0.1, squash=(0.3, 0.6))
    tiles["sand"] = s

    # --- plough: raked furrows, the ridges catching the light, clods
    wob = (pnoise(4, 71) - 0.5) * 0.6 + (pnoise(11, 72) - 0.5) * 0.25
    ph = (yy * 16 + wob)
    ridge = 0.5 + 0.5 * np.sin(ph * 2 * math.pi)
    p = col3((0.42, 0.30, 0.19))
    p *= (0.62 + 0.62 * ridge ** 1.4)[..., None]
    p *= (0.9 + 0.2 * fbm(73, (7, 17, 37), (0.5, 0.3, 0.2)))[..., None]
    p += grain(74, 0.03, 1)[..., None]
    p = stamps(p, 75, 420, 1.3, 3.4, [(0.50, 0.37, 0.24), (0.34, 0.24, 0.15), (0.44, 0.33, 0.22)], shade=0.35)
    tiles["plough"] = p

    # --- rock: carved cork and plaster, broken into facets, each its own tone and lit on its upper left, lichen in the hollows
    idc, f1, f2 = voronoi(9, 85, 1.0)
    r_ = rng(82)
    tone = r_.uniform(0.80, 1.16, 81).astype(np.float32)[idc]
    slope = r_.uniform(-1, 1, 81).astype(np.float32)[idc]
    k = col3((0.53, 0.51, 0.47)) * tone[..., None]
    k *= (1.0 + 0.10 * slope * (xx + yy - 1.0) * 6.0 % 1.0 * 0.0 + 0.07 * slope)[..., None]
    k *= (0.88 + 0.24 * fbm(84, (9, 19, 39, 77)))[..., None]
    edge = f2 - f1
    k *= (0.72 + 0.28 * np.clip(edge / 0.16, 0, 1))[..., None]
    crack = np.clip(1.0 - edge / 0.03, 0, 1)
    k *= (1.0 - 0.45 * crack)[..., None]
    lich = (fbm(86, (9, 19, 39), (0.5, 0.3, 0.2)) > 0.62) & (grain(87, 1.0, 1) > 0.1)
    k[lich] = k[lich] * 0.65 + np.array((0.62, 0.64, 0.42), np.float32) * 0.35
    tiles["rock"] = k + grain(88, 0.025, 1)[..., None]

    # --- litter: a wood's floor, fallen leaves over dark earth, twigs
    L = col3((0.27, 0.215, 0.14))
    L *= (0.85 + 0.3 * fbm(91))[..., None]
    L = stamps(L, 92, 2400, 3.0, 7.0, [(0.50, 0.36, 0.16), (0.42, 0.27, 0.12), (0.58, 0.46, 0.20), (0.30, 0.34, 0.14), (0.36, 0.22, 0.10), (0.24, 0.30, 0.12)],
               shade=0.22, squash=(0.35, 0.7))
    r_ = rng(93)
    for _ in range(70):
        px, py, ang, ln = r_.uniform(0, 1), r_.uniform(0, 1), r_.uniform(0, math.pi), r_.uniform(0.02, 0.06)
        dx, dy = wrapd(px, py)
        u = dx * math.cos(ang) + dy * math.sin(ang)
        v = -dx * math.sin(ang) + dy * math.cos(ang)
        m = (np.abs(u) < ln) & (np.abs(v) < 1.1 / S)
        L[m] = (0.20, 0.14, 0.09)
    tiles["litter"] = L + grain(94, 0.02)[..., None]

    os.makedirs(a.out, exist_ok=True)
    for n, t in tiles.items():
        im = Image.fromarray((np.clip(t, 0, 1) * 255.0 + 0.5).astype(np.uint8), "RGB")
        im.save(os.path.join(a.out, n + ".png"), optimize=True)
        print("GROUND %s mean=(%.3f, %.3f, %.3f) %d bytes" % (n, *np.clip(t, 0, 1).reshape(-1, 3).mean(0), os.path.getsize(os.path.join(a.out, n + ".png"))))
    if a.sheet:
        names = list(tiles)
        q = S // 2
        sheet = Image.new("RGB", (len(names) * (S + 8), S + 8), (20, 20, 20))
        for k, n in enumerate(names):
            im = Image.fromarray((np.clip(tiles[n], 0, 1) * 255.0 + 0.5).astype(np.uint8), "RGB").resize((q, q), Image.LANCZOS)
            for oy in (0, 1):
                for ox in (0, 1):
                    sheet.paste(im, (k * (S + 8) + 4 + ox * q, 4 + oy * q))
        sheet.save(a.sheet)


main()
