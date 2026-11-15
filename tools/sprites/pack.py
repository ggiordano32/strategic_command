#!/usr/bin/env python3
"""Sprite pipeline: pack the frames rendered by build.py into the game's
atlas (step 1b: assets/sprites/atlas_shade.png + atlas_mask.png, see
pack_atlas) and write the manifest and the generated game tables
(game/sprite_atlas.gd, game/sprite_frames.gdshaderinc); the iso test goes
to tools/sprites/iso/. The per-sheet notes below hold for the atlas too. Python 3 standard library only (its own PNG
reader / writer on zlib).

    python3 tools/sprites/pack.py [--frames tools/sprites/_frames]
        [--out assets/sprites] [--contact /path/contact.png]

Per frame: alpha is made hard (>= 50% covered = opaque) and a 1 px dark
outline (spec "outline") is added outside the silhouette (4-neighbours).
Per action, all its frames are cropped to their union box (+1 px for the
outline) so they share one size and one anchor. Per unit two sheets with the
same layout (one row per action, 2 px transparent gutters):

  <unit>_shade.png  RGBA: lit albedo, team parts lit white (multiply by the
                    palette colour), outline dark;
  <unit>_mask.png   RGBA: R primary, G secondary, B accent weights (0-255),
                    A = 255 - 128 * check (cloth check pattern weight); 0,0,0,255
                    outside the figure and on the outline (never alpha 0, so
                    no importer's alpha-border fix can touch it).

Recolour (see tools/sprites/preview/recolor.gdshader):
  pat  = (1 - mask.a) * 2
  team = mask.r * mix(primary, pattern, pat * pattern_k)
         + mask.g * secondary + mask.b * accent
  rgb  = shade.rgb * ((1 - mask.r - mask.g - mask.b) + team)

`--contact` also writes an upscaled preview PNG (all units x palettes x
actions on grass, recoloured here in Python) for a quick look without Godot.
"""

import json
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SPEC = json.load(open(os.path.join(HERE, "spec.json")))


def _register_variants():
    """The melee sets (figures_v2.json "variants", merged into the units by build.py): here they only need their name, pose and the
    actions' unit lists, exactly as build.py's merge makes them."""
    import copy
    v2 = json.load(open(os.path.join(HERE, "figures_v2.json"))).get("variants", {})
    for vid, o in v2.items():
        u = copy.deepcopy(SPEC["units"][o["of"]])
        for k in ("pose", "name"):
            if k in o:
                u[k] = o[k]
        if o.get("pose") == "":
            u.pop("pose", None)
        SPEC["units"][vid] = u
        for act, info in SPEC["actions"].items():
            if "units" in info and o["of"] in info["units"] and vid not in info["units"] and act not in o.get("skip_actions", []):
                info["units"].append(vid)


_register_variants()
GUTTER = 2


# ---------------------------------------------------------------- PNG I/O

def png_read(path):
    """-> (w, h, bytearray RGBA). 8-bit RGB / RGBA / grey(+alpha), no
    interlace (what Blender writes)."""
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", path
    pos = 8
    idat = b""
    w = h = ctype = 0
    while pos < len(data):
        ln, typ = struct.unpack(">I4s", data[pos:pos + 8])
        chunk = data[pos + 8:pos + 8 + ln]
        pos += 12 + ln
        if typ == b"IHDR":
            w, h, depth, ctype, _c, _f, inter = struct.unpack(">IIBBBBB", chunk)
            assert depth == 8 and inter == 0, (path, depth, inter)
        elif typ == b"IDAT":
            idat += chunk
        elif typ == b"IEND":
            break
    ch = {6: 4, 2: 3, 4: 2, 0: 1}[ctype]
    raw = zlib.decompress(idat)
    stride = w * ch
    out = bytearray(h * stride)
    prev = bytearray(stride)
    p = 0
    for y in range(h):
        f = raw[p]; p += 1
        line = bytearray(raw[p:p + stride]); p += stride
        if f == 1:
            for i in range(ch, stride):
                line[i] = (line[i] + line[i - ch]) & 255
        elif f == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif f == 3:
            for i in range(stride):
                a = line[i - ch] if i >= ch else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 255
        elif f == 4:
            for i in range(stride):
                a = line[i - ch] if i >= ch else 0
                b = prev[i]
                c = prev[i - ch] if i >= ch else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 255
        out[y * stride:(y + 1) * stride] = line
        prev = line
    if ch == 4:
        return w, h, out
    rgba = bytearray(w * h * 4)
    for i in range(w * h):
        if ch == 3:
            rgba[i * 4:i * 4 + 3] = out[i * 3:i * 3 + 3]; rgba[i * 4 + 3] = 255
        elif ch == 2:
            g = out[i * 2]; rgba[i * 4:i * 4 + 4] = bytes((g, g, g, out[i * 2 + 1]))
        else:
            g = out[i]; rgba[i * 4:i * 4 + 4] = bytes((g, g, g, 255))
    return w, h, rgba


def png_write(path, w, h, rgba):
    stride = w * 4
    raw = bytearray()
    prev = bytes(stride)
    for y in range(h):
        line = rgba[y * stride:(y + 1) * stride]
        # filter Sub for rows (good for flat sprite colours), Up otherwise
        sub = bytearray(stride)
        for i in range(stride):
            sub[i] = (line[i] - (line[i - 4] if i >= 4 else 0)) & 255
        up = bytearray((line[i] - prev[i]) & 255 for i in range(stride))
        if sum(min(b, 256 - b) for b in up) < sum(min(b, 256 - b) for b in sub):
            raw += b"\x02" + up
        else:
            raw += b"\x01" + sub
        prev = line
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    open(path, "wb").write(png)


# ---------------------------------------------------------------- images

class Img:
    def __init__(self, w, h, px=None, fill=(0, 0, 0, 0)):
        self.w, self.h = w, h
        self.px = px if px is not None else bytearray(bytes(fill) * (w * h))

    @staticmethod
    def load(path):
        w, h, px = png_read(path)
        return Img(w, h, px)

    def get(self, x, y):
        i = (y * self.w + x) * 4
        return self.px[i:i + 4]

    def put(self, x, y, c):
        i = (y * self.w + x) * 4
        self.px[i:i + 4] = bytes(c)

    def crop(self, x0, y0, w, h, fill=(0, 0, 0, 0)):
        o = Img(w, h, fill=fill)
        for y in range(h):
            for x in range(w):
                sx, sy = x0 + x, y0 + y
                if 0 <= sx < self.w and 0 <= sy < self.h:
                    o.put(x, y, self.get(sx, sy))
        return o

    def blit(self, src, dx, dy):
        for y in range(src.h):
            i = ((dy + y) * self.w + dx) * 4
            self.px[i:i + src.w * 4] = src.px[y * src.w * 4:(y + 1) * src.w * 4]

    def save(self, path):
        png_write(path, self.w, self.h, self.px)


def alpha_box(img, thr=128):
    xs, ys = [], []
    for y in range(img.h):
        for x in range(img.w):
            if img.px[(y * img.w + x) * 4 + 3] >= thr:
                xs.append(x); ys.append(y)
    if not xs:
        return None
    return min(xs), min(ys), max(xs), max(ys)


# ---------------------------------------------------------------- painted (pass 4)

PAINTED = True            # --no-painted switches the paint off (today's sheets)
PAINT = {
    "contrast": 1.10, "saturation": 1.10,   # the shade lifted off the board
    "line": 0.55,          # interior black-line: the local colour x this
    "edge": 1.35,          # edge highlight: the local colour x this, warmed
    "warm": (1.05, 1.0, 0.90),
    "varnish": 0.25, "varnish_metal": 0.65,   # the lobe's gain; metal parts also get a white lift
    "lobe_lo": 0.90,       # n.h where the varnish starts (1 = the mirror direction)
    "team_head": 0.08,     # team parts (shade white, multiplied by the faction) lose this much so the highlights have headroom
    "crease": 0.30,        # a lit facet next to a facet this much less lit: its edge is highlighted
}
_LT = (-0.55, 0.60, 0.75)  # toward the key light in camera space (build.py: travel_cam reversed)
_ln = sum(c * c for c in _LT) ** 0.5
LIGHT = tuple(c / _ln for c in _LT)
_hv = (LIGHT[0], LIGHT[1], LIGHT[2] + 1.0)   # half vector with the view (0, 0, 1)
_hn = sum(c * c for c in _hv) ** 0.5
HALF = tuple(c / _hn for c in _hv)


def paint_frame(shade_px, mask_px, nrm, idp, w, h, solid):
    """The painter's pass on one cropped frame (in place on shade_px, an
    RGBA bytearray). nrm, idp: the camera-space normal and the id / metal /
    depth passes (RGBA, hard). solid: bool per pixel. Terms: contrast and
    saturation, the varnish lobe, interior black-lines where the part id
    steps (on the farther part), edge highlights on the near side of a step,
    on the top of the silhouette and on lit creases."""
    P = PAINT
    kc, ks = P["contrast"], P["saturation"]
    wr, wg, wb = P["warm"]
    n = w * h
    # per pixel: id (0 = unknown), depth, normal . light, n . half
    pid = [0] * n
    dep = [0] * n
    nl = [0.0] * n
    spec = [0.0] * n
    lo = P["lobe_lo"]
    for i in range(n):
        if not solid[i]:
            continue
        a = idp[i * 4 + 3]
        if a < 128:
            continue
        pid[i] = idp[i * 4] or 1
        dep[i] = idp[i * 4 + 2]
        nx = nrm[i * 4] / 127.5 - 1.0
        ny = nrm[i * 4 + 1] / 127.5 - 1.0
        nz = nrm[i * 4 + 2] / 127.5 - 1.0
        nl[i] = nx * LIGHT[0] + ny * LIGHT[1] + nz * LIGHT[2]
        d = nx * HALF[0] + ny * HALF[1] + nz * HALF[2]
        if d > lo:
            t = (d - lo) / (1.0 - lo)
            spec[i] = t * t
    out = bytearray(shade_px)
    for y in range(h):
        for x in range(w):
            i = y * w + x
            if not solid[i]:
                continue
            r, g, b = shade_px[i * 4], shade_px[i * 4 + 1], shade_px[i * 4 + 2]
            tw = (mask_px[i * 4] + mask_px[i * 4 + 1] + mask_px[i * 4 + 2]) / 255.0
            # (d) contrast and saturation
            lum = 0.299 * r + 0.587 * g + 0.114 * b
            r = lum + (r - lum) * ks
            g = lum + (g - lum) * ks
            b = lum + (b - lum) * ks
            r = (r - 127.5) * kc + 127.5
            g = (g - 127.5) * kc + 127.5
            b = (b - 127.5) * kc + 127.5
            if tw > 0.0:
                f = 1.0 - P["team_head"] * min(tw, 1.0)
                r *= f; g *= f; b *= f
            ident = pid[i]
            if ident:
                metal = idp[i * 4 + 1] > 127
                # (c) varnish
                sp = spec[i]
                if sp > 0.0:
                    if metal:
                        gain = 1.0 + P["varnish_metal"] * sp
                        lift = 40.0 * sp
                    else:
                        gain = 1.0 + P["varnish"] * sp
                        lift = 0.0
                    r = r * gain + lift; g = g * gain + lift; b = b * gain + lift
                # neighbours: left, right, up, down
                line = False
                edge = False
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    nx_, ny_ = x + dx, y + dy
                    if nx_ < 0 or nx_ >= w or ny_ < 0 or ny_ >= h:
                        outside = True
                        j = -1
                    else:
                        j = ny_ * w + nx_
                        outside = not solid[j]
                    if outside:
                        if dy == -1:
                            edge = True      # the top of the silhouette
                        continue
                    q = pid[j]
                    if not q:
                        continue
                    if q != ident:
                        dd = dep[i] - dep[j]
                        if dd > 0 or (dd == 0 and ident < q):
                            line = True      # this part is the one behind
                        elif (dx < 0 or dy < 0) and nl[i] > 0.2:
                            edge = True      # the near part's left / top rim, facing the key
                    elif nl[i] > 0.55 and nl[j] < nl[i] - P["crease"] and (dx <= 0 or dy <= 0):
                        edge = True          # a lit facet beside a darker one (a bevel's rim)
                if line:
                    f = P["line"]
                    r *= f; g *= f; b *= f
                elif edge:
                    f = P["edge"]
                    r *= f * wr; g *= f * wg; b *= f * wb
            out[i * 4] = 0 if r < 0 else (255 if r > 255 else int(r + 0.5))
            out[i * 4 + 1] = 0 if g < 0 else (255 if g > 255 else int(g + 0.5))
            out[i * 4 + 2] = 0 if b < 0 else (255 if b > 255 else int(b + 0.5))
    return out


def finish_frame(shade, mask, pat, outline, nrm=None, idp=None):
    """Hard alpha, 1 px outline; mask alpha carries the pattern. With the
    pass 4 passes (nrm, idp) and PAINTED, the shade is painted first."""
    w, h = shade.w, shade.h
    solid = [shade.px[i * 4 + 3] >= 128 for i in range(w * h)]
    s = Img(w, h)
    m = Img(w, h, fill=(0, 0, 0, 255))
    for y in range(h):
        for x in range(w):
            i = y * w + x
            if solid[i]:
                r, g, b, _a = shade.px[i * 4:i * 4 + 4]
                s.put(x, y, (r, g, b, 255))
                mr, mg, mb, _ = mask.px[i * 4:i * 4 + 4]
                tot = mr + mg + mb
                if tot > 255:  # AA blends may overshoot slightly
                    mr, mg, mb = (mr * 255 // tot, mg * 255 // tot, mb * 255 // tot)
                p = pat.px[i * 4]
                m.put(x, y, (mr, mg, mb, 255 - (p * 128 + 127) // 255))
            else:
                edge = ((x > 0 and solid[i - 1]) or (x < w - 1 and solid[i + 1])
                        or (y > 0 and solid[i - w]) or (y < h - 1 and solid[i + w]))
                if edge:
                    s.put(x, y, outline + (255,))
                else:
                    s.put(x, y, outline + (0,))  # dark rgb: mip fringes stay dark
    if PAINTED and nrm is not None and idp is not None:
        s.px = paint_frame(s.px, m.px, nrm.px, idp.px, w, h, solid)
    return s, m


# ---------------------------------------------------------------- packing

def pack_rows(rows, out_dir, name):
    """rows: list of (key, [ (shade, mask) ... ], anchor_in_frame).
    -> manifest entries and writes <name>_shade.png / _mask.png."""
    W = max(GUTTER + len(fr) * (fr[0][0].w + GUTTER) for _k, fr, _a in rows)
    H = GUTTER + sum(fr[0][0].h + GUTTER for _k, fr, _a in rows)
    oc = tuple(int(round(c * 255)) for c in SPEC["outline"])
    sheet_s = Img(W, H, fill=oc + (0,))
    sheet_m = Img(W, H, fill=(0, 0, 0, 255))
    entries = {}
    y = GUTTER
    for key, frames, anchor in rows:
        fw, fh = frames[0][0].w, frames[0][0].h
        rects = []
        x = GUTTER
        for s, m in frames:
            sheet_s.blit(s, x, y)
            sheet_m.blit(m, x, y)
            rects.append([x, y, fw, fh])
            x += fw + GUTTER
        entries[key] = {"frames": rects, "anchor": [round(anchor[0], 2), round(anchor[1], 2)]}
        y += fh + GUTTER
    sheet_s.save(os.path.join(out_dir, name + "_shade.png"))
    sheet_m.save(os.path.join(out_dir, name + "_mask.png"))
    return entries, [W, H]


def pack_atlas(strips, out_dir, align, gutter, oc, min_w=512, pages_out=None, tag=""):
    """One shade + one mask atlas for every unit's actions (the game's).
    A strip = one action's frames side by side; strips go on shelves,
    tallest first. Every frame starts on a multiple of `align` px with at
    least `gutter` px of empty border, so mip levels up to log2(align)
    never mix two frames. -> ({(uid, act): rects, anchor, step}, [W, H])."""
    def up(v):
        return (v + align - 1) // align * align
    W = min_w
    while True:
        order = sorted(range(len(strips)), key=lambda i: (-strips[i][2][0][0].h, i))
        pos = {}
        x, y, shelf_h = gutter, gutter, 0
        ok = True
        for i in order:
            fr = strips[i][2]
            fw, fh = fr[0][0].w, fr[0][0].h
            step = up(fw + gutter)
            sw = step * len(fr)
            if x + sw > W:
                x, y = gutter, up(y + shelf_h + gutter)
                shelf_h = 0
                if sw + gutter > W:
                    ok = False
                    break
            x = up(x)
            y = up(y)
            pos[i] = (x, y, step)
            x += sw
            shelf_h = max(shelf_h, fh)
        if ok:
            break
        W *= 2
    H = up(y + shelf_h + gutter)
    sheet_s = Img(W, H, fill=oc + (0,))
    sheet_m = Img(W, H, fill=(0, 0, 0, 255))
    placed = {}
    for i, (uid, act, frames, anchor) in enumerate(strips):
        x0, y0, step = pos[i]
        rects = []
        for k, (sh, mk) in enumerate(frames):
            sheet_s.blit(sh, x0 + k * step, y0)
            sheet_m.blit(mk, x0 + k * step, y0)
            rects.append([x0 + k * step, y0, sh.w, sh.h])
        placed[(uid, act)] = {"rects": rects, "anchor": [round(anchor[0], 2), round(anchor[1], 2)], "step": step}
    if pages_out is not None:
        # the oblique sheets: no side over 4096 (a context's MAX_TEXTURE_SIZE); frame rects stay in the stacked sheet
        pages_out.extend(split_pages(sheet_s, sheet_m, [r for v in placed.values() for r in v["rects"]], out_dir, tag))
    else:
        sheet_s.save(os.path.join(out_dir, "atlas_shade.png"))
        sheet_m.save(os.path.join(out_dir, "atlas_mask.png"))
    return placed, [W, H]


MAX_SIDE = 4096


def split_pages(sheet_s, sheet_m, rects, out_dir, tag=""):
    """Cuts the stacked sheet pair at rows no frame crosses into pages of at most MAX_SIDE rows (two pages: the gap nearest
    the middle; more: greedily the lowest gap that fits), so no texture is taller than MAX_SIDE; writes
    atlas_<shade|mask><tag>.png (page 0) and atlas_<kind><tag>_1.png ... Frame rects are not changed: they stay in the
    stacked sheet's px, a frame at y >= a page's `y` lives in that page at y - `y`.
    -> [{"shade", "mask", "y", "size"}, ...]"""
    W, H = sheet_s.w, sheet_s.h
    assert W <= MAX_SIDE, "sheet wider than %d" % MAX_SIDE
    iv = sorted((r[1], r[1] + r[3]) for r in rects)
    gaps = []          # (start, end) of the empty row bands between frames
    top = 0
    for a, b in iv:
        if a > top:
            gaps.append((top, a))
        top = max(top, b)
    mids = [(a + b) // 2 for a, b in gaps]
    if H <= MAX_SIDE:
        cuts = [0, H]
    elif H <= 2 * MAX_SIDE:
        best = None
        for m in mids:
            if m <= MAX_SIDE and H - m <= MAX_SIDE:
                if best is None or abs(m - H / 2) < abs(best - H / 2):
                    best = m
        if best is None:
            sys.exit("no cut puts both pages within %d" % MAX_SIDE)
        cuts = [0, best, H]
    else:
        cuts = [0]
        while H - cuts[-1] > MAX_SIDE:
            fit = [m for m in mids if cuts[-1] < m <= cuts[-1] + MAX_SIDE]
            if not fit:
                sys.exit("no cut fits a page of %d rows" % MAX_SIDE)
            cuts.append(max(fit))
        cuts.append(H)
    pages = []
    for k in range(len(cuts) - 1):
        y0, y1 = cuts[k], cuts[k + 1]
        suf = tag + ("" if k == 0 else "_%d" % k)
        names = {}
        for kind, im in (("shade", sheet_s), ("mask", sheet_m)):
            part = Img(W, y1 - y0, px=bytearray(im.px[y0 * W * 4:y1 * W * 4]))
            names[kind] = "atlas_%s%s.png" % (kind, suf)
            part.save(os.path.join(out_dir, names[kind]))
        pages.append({"shade": names["shade"], "mask": names["mask"], "y": y0, "size": [W, y1 - y0]})
    return pages


TD_ACTIONS = {k: v for k, v in SPEC["actions"].items() if not v.get("ob_only")}   # the top-down sheet: no pilot actions
OB_BASE = {k: v for k, v in SPEC["actions"].items() if not v.get("ob_only")}   # the base oblique pages: today's six actions
OB_EXTRA = {k: v for k, v in SPEC["actions"].items() if v.get("ob_only")}      # the animation pages (assets/sprites_anim)


def _has(act, uid):
    """Actions with a "units" list in the spec exist for those units only;
    the others point their table rows at the walk."""
    us = SPEC["actions"][act].get("units")
    return us is None or uid in us


def _aux(base):
    """The pass 4 frames (normal, part id) next to a frame, or None."""
    if not PAINTED:
        return None
    pn, pi = base + "nrm.png", base + "id.png"
    if not (os.path.exists(pn) and os.path.exists(pi)):
        return None
    return Img.load(pn), Img.load(pi)


def _aux_crop(ax, x0, y0, w, h):
    if ax is None:
        return (None, None)
    return (ax[0].crop(x0, y0, w, h), ax[1].crop(x0, y0, w, h))


def load_action(d, prefix, n, oc):
    """Load frames <prefix>_<i>_*.png, crop to their union box (+1 px),
    finish them. -> (list of (shade, mask), crop origin)."""
    raw = []
    box = None
    for i in range(n):
        base = os.path.join(d, "%s_%d_" % (prefix, i))
        sh, mk, pt = (Img.load(base + p + ".png") for p in ("shade", "mask", "pat"))
        raw.append((sh, mk, pt, _aux(base)))
        b = alpha_box(sh)
        if b:
            box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]),
                                         max(box[2], b[2]), max(box[3], b[3]))
    if box is None:
        box = (0, 0, 0, 0)
    x0, y0 = box[0] - 1, box[1] - 1
    w, h = box[2] - box[0] + 3, box[3] - box[1] + 3
    frames = []
    for sh, mk, pt, ax in raw:
        frames.append(finish_frame(sh.crop(x0, y0, w, h), mk.crop(x0, y0, w, h),
                                   pt.crop(x0, y0, w, h), oc, *_aux_crop(ax, x0, y0, w, h)))
    return frames, (x0, y0)


def main():
    if "--oblique" in sys.argv:
        if "--repack" in sys.argv:
            return repack_oblique(sys.argv[1:])
        return main_oblique(sys.argv[1:])
    global PAINTED
    args = sys.argv[1:]
    if "--no-painted" in args:
        PAINTED = False
    frames_dir = os.path.join(HERE, "_frames")
    out_dir = os.path.join(ROOT, "assets", "sprites")
    contact = None
    c_units = c_pals = None
    i = 0
    while i < len(args):
        if args[i] == "--frames":
            frames_dir = os.path.abspath(args[i + 1]); i += 1
        elif args[i] == "--out":
            out_dir = os.path.abspath(args[i + 1]); i += 1
        elif args[i] == "--contact":
            contact = os.path.abspath(args[i + 1]); i += 1
        elif args[i] == "--contact-units":
            c_units = args[i + 1].split(","); i += 1
        elif args[i] == "--contact-palettes":
            c_pals = args[i + 1].split(","); i += 1
        i += 1
    os.makedirs(out_dir, exist_ok=True)
    old_ignore = os.path.join(out_dir, ".gdignore")
    if os.path.exists(old_ignore):
        os.remove(old_ignore)   # step 1b: the game imports the atlas
    for fn in os.listdir(out_dir):
        # step 1a's per-unit sheets and iso sheets no longer live here
        if fn.endswith(".png") and not fn.startswith("atlas_"):
            os.remove(os.path.join(out_dir, fn))
            imp = os.path.join(out_dir, fn + ".import")
            if os.path.exists(imp):
                os.remove(imp)
    iso_dir = os.path.join(HERE, "iso")
    os.makedirs(iso_dir, exist_ok=True)
    open(os.path.join(iso_dir, ".gdignore"), "w").close()
    oc = tuple(int(round(c * 255)) for c in SPEC["outline"])
    ppm = SPEC["px_per_m"]
    atl = SPEC["atlas"]
    man = {
        "version": 2,
        "px_per_m": ppm,
        "m_per_px": round(1.0 / ppm, 6),
        "doc": "Frames: [x, y, w, h] px in the atlas; anchor: px from a frame's top-left to the unit's origin (the man's feet; top view: x forward = image right, the man's left = image up). Top view sprites face +x (right); rotate by facing. Mask: R primary, G secondary, B accent, A = 255 - 128 * check pattern. Recolour: see tools/sprites/pack.py. atlas.table: per sprite set (1 = sets[0]) per action (idle, walk, attack, death, sidestep, backstep) two vec4: (x0, y0, w, h) of frame 0 and (anchor x, anchor y, step, frames); frame k is at x0 + k * step.",
        "outline": SPEC["outline"],
        "palettes": SPEC["palettes"],
        "units": {},
    }
    strips = []   # (uid, act, frames, anchor)
    props = atl.get("props", [])
    atl = dict(atl, sets=[k for k in atl["sets"] if k not in atl.get("melee_sets", [])])   # the melee sets are oblique only (set ids unchanged: they are last)
    for uid in atl["sets"] + props:
        u = SPEC["units"][uid]
        d = os.path.join(frames_dir, uid)
        if not os.path.isdir(d):
            sys.exit("not rendered: " + uid + " (run build.py)")
        info = json.load(open(os.path.join(d, "info.json")))
        for act, a in TD_ACTIONS.items():
            if not _has(act, uid):
                continue
            frames, (x0, y0) = load_action(d, act, a["frames"], oc)
            strips.append((uid, act, frames, (info["anchor"][0] - x0, info["anchor"][1] - y0)))
    placed, size = pack_atlas(strips, out_dir, atl["align"], atl["gutter"], oc)
    table = []
    for uid in atl["sets"]:
        acts = {}
        for act, a in TD_ACTIONS.items():
            p = placed[(uid, act if _has(act, uid) else "walk")]   # no own frames: the walk
            acts[act] = {"frames": p["rects"], "anchor": p["anchor"], "fps": a["fps"], "loop": a["loop"]}
            r0 = p["rects"][0]
            table.append([r0[0], r0[1], r0[2], r0[3]])
            table.append([p["anchor"][0], p["anchor"][1], p["step"], len(p["rects"])])
        man["units"][uid] = {"name": SPEC["units"][uid]["name"], "view": "top",
                             "set": atl["sets"].index(uid) + 1,
                             "shade": "atlas_shade.png", "mask": "atlas_mask.png",
                             "sheet_size": size, "actions": acts}
    # Props (step 1d): drawn by the overlay straight from the shade sheet
    # (no team parts), not in the shaders' table.
    prop_tab = {}
    for uid in props:
        acts = {}
        rows = []
        for act, a in TD_ACTIONS.items():
            p = placed[(uid, act if _has(act, uid) else "walk")]
            acts[act] = {"frames": p["rects"], "anchor": p["anchor"], "fps": a["fps"], "loop": a["loop"]}
            r0 = p["rects"][0]
            rows.append([r0[0], r0[1], r0[2], r0[3]])
            rows.append([p["anchor"][0], p["anchor"][1], p["step"], len(p["rects"])])
        prop_tab[uid] = rows
        man["units"][uid] = {"name": SPEC["units"][uid]["name"], "view": "top", "set": 0, "prop": 1,
                             "shade": "atlas_shade.png", "mask": "atlas_mask.png",
                             "sheet_size": size, "actions": acts}
    man["atlas"] = {"shade": "atlas_shade.png", "mask": "atlas_mask.png", "size": size,
                    "sets": atl["sets"], "props": props, "actions": list(TD_ACTIONS.keys()),
                    "fps": [a["fps"] for a in TD_ACTIONS.values()],
                    "palettes": list(SPEC["palettes"].keys()), "table": table, "prop_table": prop_tab}
    assert len(atl["sets"]) <= 63, "sprite sets are a 6-bit field (soldiers.gdshaderinc)"
    assert len(SPEC["palettes"]) <= 16, "palettes are a 4-bit field (soldiers.gdshaderinc)"
    print("atlas %dx%d: %d sets + %d props x %d actions" % (size[0], size[1], len(atl["sets"]), len(props), len(TD_ACTIONS)))
    write_game_tables(man["atlas"], SPEC["palettes"])
    iso = SPEC.get("iso")
    if iso:
        d = os.path.join(frames_dir, "iso_" + iso["unit"])
        if os.path.isdir(d):
            info = json.load(open(os.path.join(d, "info.json")))
            n = TD_ACTIONS[iso["action"]]["frames"]
            # one shared crop for all directions: load each, union the boxes
            allf = []
            box = None
            for k in range(iso["directions"]):
                for j in range(n):
                    b = alpha_box(Img.load(os.path.join(d, "d%d_%d_shade.png" % (k, j))))
                    if b:
                        box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]),
                                                     max(box[2], b[2]), max(box[3], b[3]))
            x0, y0 = box[0] - 1, box[1] - 1
            w, h = box[2] - box[0] + 3, box[3] - box[1] + 3
            rows = []
            for k in range(iso["directions"]):
                frames = []
                for j in range(n):
                    base = os.path.join(d, "d%d_%d_" % (k, j))
                    sh, mk, pt = (Img.load(base + p + ".png").crop(x0, y0, w, h)
                                  for p in ("shade", "mask", "pat"))
                    frames.append(finish_frame(sh, mk, pt, oc))
                rows.append(("d%d" % k, frames, (info["anchor"][0] - x0, info["anchor"][1] - y0)))
            name = "iso_" + iso["unit"]
            entries, size = pack_rows(rows, iso_dir, name)
            fps = TD_ACTIONS[iso["action"]]["fps"]
            for e in entries.values():
                e.update({"fps": fps, "loop": 1})
            man["iso"] = {"unit": iso["unit"], "view": "iso",
                          "elevation_deg": iso["elevation_deg"], "action": iso["action"],
                          "dir_doc": info["dir_doc"],
                          "shade": "res://tools/sprites/iso/" + name + "_shade.png",
                          "mask": "res://tools/sprites/iso/" + name + "_mask.png",
                          "sheet_size": size, "directions": entries}
            print("packed %s: sheet %dx%d" % (name, size[0], size[1]))
    with open(os.path.join(out_dir, "manifest.json"), "w") as f:
        json.dump(man, f, indent=1)
    total = sum(os.path.getsize(os.path.join(out_dir, f)) for f in os.listdir(out_dir) if not f.endswith(".import"))
    print("assets/sprites total: %.1f KB" % (total / 1024.0))
    if contact:
        write_contact(man, out_dir, contact, only_units=c_units, only_pals=c_pals)


# ---------------------------------------------------------------- oblique (pass 3)

OB_DIRS = ["S", "SW", "W", "NW", "N", "NE", "E", "SE"]   # sprite direction 0..7 (build.py OB_DIRS)
OB_MIRROR = {"SE": "SW", "E": "W", "NE": "NW"}            # --mirror: rendered 5, the rest drawn flipped


def _ob_action(job):
    """One action of one unit: load its frames in every rendered direction,
    crop to the union box of all of them (+1 px), finish them. Run in a pool.
    -> (uid, act, {dir: [(shade, mask)]}, anchor in the crop)"""
    uid, act, d, nframes, dirs, oc = job
    raw = {}
    box = None
    for dn in dirs:
        k = OB_DIRS.index(dn)
        lst = []
        for i in range(nframes):
            base = os.path.join(d, "%s_d%d_%d_" % (act, k, i))
            sh, mk, pt = (Img.load(base + p + ".png") for p in ("shade", "mask", "pat"))
            lst.append((sh, mk, pt, _aux(base)))
            b = alpha_box(sh)
            if b:
                box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]),
                                             max(box[2], b[2]), max(box[3], b[3]))
        raw[dn] = lst
    info = json.load(open(os.path.join(d, "info.json")))
    ax, ay = int(info["anchor"][0]), int(info["anchor"][1])
    if box is None:
        box = (ax, ay, ax, ay)
    # the anchor (the feet) is always inside the frame, even for a model that floats above its origin
    box = (min(box[0], ax), min(box[1], ay), max(box[2], ax), max(box[3], ay))
    x0, y0 = box[0] - 1, box[1] - 1
    w, h = box[2] - box[0] + 3, box[3] - box[1] + 3
    out = {}
    for dn, lst in raw.items():
        out[dn] = [finish_frame(sh.crop(x0, y0, w, h), mk.crop(x0, y0, w, h), pt.crop(x0, y0, w, h), oc,
                                *_aux_crop(ax_, x0, y0, w, h))
                   for sh, mk, pt, ax_ in lst]
    return uid, act, out, (info["anchor"][0] - x0, info["anchor"][1] - y0)


OB_VERSION = 2   # 2: the sheets are pages (atlas.pages), frame rects in the stacked sheet's px; 1 was one 4096 x 5784 sheet


def repack_oblique(args):
    """python3 tools/sprites/pack.py --oblique --repack [--out assets/sprites_ob]

    Version 1 -> 2 without rendering: cuts the existing single sheet pair (atlas_shade.png / atlas_mask.png, the
    frames' pixels untouched) into pages of at most 4096 per side, rewrites the manifest and the generated tables."""
    out_dir = os.path.join(ROOT, "assets", "sprites_ob")
    for i, a in enumerate(args):
        if a == "--out":
            out_dir = os.path.abspath(args[i + 1])
    mp = os.path.join(out_dir, "manifest.json")
    man = json.load(open(mp))
    if man.get("version") != 1:
        sys.exit("--repack takes a version 1 manifest (found %s)" % man.get("version"))
    at = man["atlas"]
    sheet_s = Img.load(os.path.join(out_dir, at["shade"]))
    sheet_m = Img.load(os.path.join(out_dir, at["mask"]))
    assert [sheet_s.w, sheet_s.h] == at["size"] == [sheet_m.w, sheet_m.h]
    rects = []
    for u in man["units"].values():
        for a in u["actions"].values():
            for fr in a["frames"].values():
                rects.extend(fr)
    pages = split_pages(sheet_s, sheet_m, rects, out_dir)
    man["version"] = OB_VERSION
    _man_pages(man, pages)
    with open(mp, "w") as f:
        json.dump(man, f, indent=1)
    write_game_tables_ob(at, SPEC["palettes"], bool(man["mirror"]))
    print("repacked %s into %d pages: %s" % (at["size"], len(pages), [p["size"] for p in pages]))


def _man_pages(man, pages):
    """The page list in the atlas block; the units keep no sheet names (pages are an atlas matter)."""
    at = man["atlas"]
    at.pop("shade", None)
    at.pop("mask", None)
    at["pages"] = pages
    at["split"] = pages[1]["y"] if len(pages) > 1 else 1 << 20
    for u in man["units"].values():
        u.pop("shade", None)
        u.pop("mask", None)


def main_oblique(args):
    """python3 tools/sprites/pack.py --oblique [--frames tools/sprites/_frames_ob]
    [--out assets/sprites_ob] [--mirror] [--jobs 8]

    Packs the oblique frames (build.py --oblique) into assets/sprites_ob/:
    atlas_shade.png, atlas_mask.png, manifest.json (frames per direction, one
    anchor per action: every direction of an action shares one crop) and the
    generated game/sprite_atlas_ob.gd and game/sprite_frames_ob.gdshaderinc.
    --mirror keeps only S, SW, W, NW, N rendered: SE, E, NE list the frames of
    SW, W, NW and the manifest says "mirror": true (the view draws them flipped)."""
    import multiprocessing
    global PAINTED
    if "--no-painted" in args:
        PAINTED = False
    frames_dir = os.path.join(HERE, "_frames_ob")
    out_dir = os.path.join(ROOT, "assets", "sprites_ob")
    anim_dir = os.path.join(ROOT, "assets", "sprites_anim")
    mirror = False
    keep_steps = False
    only = None
    jobs_n = 8
    i = 0
    while i < len(args):
        if args[i] == "--frames":
            frames_dir = os.path.abspath(args[i + 1]); i += 1
        elif args[i] == "--out":
            out_dir = os.path.abspath(args[i + 1]); i += 1
        elif args[i] == "--anim-out":
            anim_dir = os.path.abspath(args[i + 1]); i += 1
        elif args[i] == "--mirror":
            mirror = True
        elif args[i] == "--steps":      # keep sidestep / backstep as their own frames (default: they play the walk)
            keep_steps = True
        elif args[i] == "--units":      # a subset (a test pack: the tables are then partial)
            only = args[i + 1].split(","); i += 1
        elif args[i] == "--jobs":
            jobs_n = int(args[i + 1]); i += 1
        i += 1
    os.makedirs(out_dir, exist_ok=True)
    oc = tuple(int(round(c * 255)) for c in SPEC["outline"])
    ppm = SPEC["px_per_m"]
    atl = SPEC["atlas"]
    ob = SPEC["oblique"]
    rendered = [d for d in OB_DIRS if not (mirror and d in OB_MIRROR)]
    jobs = []
    for uid in atl["sets"] + atl.get("props", []):
        if only and uid not in only:
            continue
        d = os.path.join(frames_dir, uid)
        if not os.path.isdir(d):
            sys.exit("not rendered: " + uid + " (run build.py --oblique)")
        for act, a in SPEC["actions"].items():
            if act in OB_EXTRA and uid in atl.get("props", []):
                continue     # (a prop is no sprite set: the shaders' tables never ask for it)
            if _has(act, uid) and (keep_steps or act not in ("sidestep", "backstep")):
                jobs.append((uid, act, d, a["frames"], rendered, oc))
    with multiprocessing.Pool(jobs_n) as pool:
        res = pool.map(_ob_action, jobs, chunksize=1)
    strips = []
    astrips = []
    for uid, act, byd, anchor in res:
        for dn in rendered:
            (astrips if act in OB_EXTRA else strips).append((uid, (act, dn), byd[dn], anchor))
    pages = []
    placed, size = pack_atlas(strips, out_dir, atl["align"], atl["gutter"], oc, min_w=4096, pages_out=pages)
    man = {
        "version": OB_VERSION,
        "view": "oblique",
        "elevation_deg": ob["elevation_deg"],
        "px_per_m": ppm,
        "m_per_px": round(1.0 / ppm, 6),
        "directions": OB_DIRS,
        "mirror": mirror,
        "doc": "Oblique sheets (tabletop pass 3): the camera looks north from the south at elevation_deg, orthographic, px_per_m on the ground plane (the ground's vertical scale on screen is sin(elevation)). Each action lists its frames per direction of the unit's facing: S = facing the camera, then clockwise on the compass as seen on screen: SW, W, NW, N, NE, E, SE. Frames: [x, y, w, h] px in the atlas (the pages stacked: atlas.size, page 1 starts at atlas.split, see atlas.pages); anchor: px from a frame's top-left to the unit's origin (the man's feet on the ground); every direction of an action shares one frame size and anchor. mirror true: only S, SW, W, NW, N are rendered and SE, E, NE list the frames of SW, W, NW, to be drawn flipped horizontally. Mask: R primary, G secondary, B accent, A = 255 - 128 * check pattern. atlas.table: per sprite set (1 = sets[0]), per action, per direction (the order of `directions`) two vec4: (x0, y0, w, h) of frame 0 and (anchor x, anchor y, step, frames); frame k is at x0 + k * step.",
        "outline": SPEC["outline"],
        "palettes": SPEC["palettes"],
        "units": {},
    }
    table = []
    def entry(uid, act):
        a = SPEC["actions"][act]
        src = act if (uid, (act, rendered[0])) in placed else "walk"   # not rendered / packed: the walk
        frames = {}
        for dn in OB_DIRS:
            p = placed[(uid, (src, OB_MIRROR.get(dn, dn) if mirror else dn))]
            frames[dn] = p["rects"]
        p0 = placed[(uid, (src, rendered[0]))]
        return {"frames": frames, "anchor": p0["anchor"], "fps": a["fps"], "loop": a["loop"],
                "step": p0["step"]}, src
    props = atl.get("props", [])
    prop_tab = {}
    for uid in atl["sets"] + props:
        if only and uid not in only:
            continue
        acts = {}
        rows = []
        for act in OB_BASE:
            e, src = entry(uid, act)
            acts[act] = e
            for dn in OB_DIRS:
                r0 = e["frames"][dn][0]
                rows.append([r0[0], r0[1], r0[2], r0[3]])
                rows.append([e["anchor"][0], e["anchor"][1], e["step"], len(e["frames"][dn])])
        if uid in props:
            prop_tab[uid] = rows
            man["units"][uid] = {"name": SPEC["units"][uid]["name"], "view": "oblique", "set": 0, "prop": 1,
                                 "sheet_size": size, "actions": acts}
        else:
            table += rows
            man["units"][uid] = {"name": SPEC["units"][uid]["name"], "view": "oblique",
                                 "set": atl["sets"].index(uid) + 1,
                                 "sheet_size": size, "actions": acts}
    man["atlas"] = {"size": size,
                    "sets": atl["sets"], "props": props, "actions": list(OB_BASE.keys()),
                    "fps": [a["fps"] for a in OB_BASE.values()],
                    "palettes": list(SPEC["palettes"].keys()), "directions": OB_DIRS,
                    "table": table, "prop_table": prop_tab}
    _man_pages(man, pages)
    # a table of this size makes the manifest large: keep it, the tools read it; the game reads the .gd
    with open(os.path.join(out_dir, "manifest.json"), "w") as f:
        json.dump(man, f, indent=1)
    write_game_tables_ob(man["atlas"], SPEC["palettes"], mirror)
    _anim_pack(astrips, anim_dir, atl, ppm, ob, rendered, mirror, oc, size)
    total = sum(os.path.getsize(os.path.join(out_dir, f)) for f in os.listdir(out_dir) if not f.endswith(".import"))
    print("atlas_ob %dx%d: %d sets + %d props x %d actions x %d directions (%d rendered)" % (
        size[0], size[1], len(atl["sets"]), len(props), len(OB_BASE), len(OB_DIRS), len(rendered)))
    print("assets/sprites_ob total: %.1f KB" % (total / 1024.0))


def _anim_pack(astrips, anim_dir, atl, ppm, ob, rendered, mirror, oc, base_size):
    """assets/sprites_anim: the animation actions (spec.json "ob_only": rest, crouch, attack2, fall, gallop) of the sets that
    have them, on pages of their own (never over 4096 a side; loaded only when the animation set is on, game/sprite_ob.gd).
    manifest.json: version 1, atlas.pages (rows stacked from 0), per unit its own actions (frames per direction, anchor,
    step, fps) and `pose`; no alias rows: a set without an action simply lacks it."""
    if not astrips:
        return
    os.makedirs(anim_dir, exist_ok=True)
    for f in os.listdir(anim_dir):
        if f.startswith("atlas_") and f.endswith(".png"):
            os.remove(os.path.join(anim_dir, f))
    pages = []
    placed, size = pack_atlas(astrips, anim_dir, atl["align"], atl["gutter"], oc, min_w=4096, pages_out=pages)
    units = {}
    for (uid, (act, dn)), p in placed.items():
        if dn != rendered[0]:
            continue
        a = SPEC["actions"][act]
        frames = {}
        for d in OB_DIRS:
            frames[d] = placed[(uid, (act, OB_MIRROR.get(d, d) if mirror else d))]["rects"]
        u = units.setdefault(uid, {"set": atl["sets"].index(uid) + 1, "pose": SPEC["units"][uid].get("pose", ""), "actions": {}})
        u["actions"][act] = {"frames": frames, "anchor": p["anchor"], "fps": a["fps"], "loop": a["loop"], "step": p["step"]}
    man = {"version": 1, "view": "oblique-anim", "px_per_m": ppm, "elevation_deg": ob["elevation_deg"], "directions": OB_DIRS,
           "mirror": mirror, "doc": "The animation actions of the oblique sheets (art_pipeline.md The animation pilot): the frames' layout is that of assets/sprites_ob/manifest.json, in pages of their own: rects are in these pages stacked from row 0 (atlas.pages[k].y is page k's first row); the view puts them after the base pages.",
           "atlas": {"size": size, "pages": pages, "actions": list(OB_EXTRA.keys()), "base_actions": list(OB_BASE.keys())},
           "units": dict(sorted(units.items(), key=lambda kv: kv[1]["set"]))}
    with open(os.path.join(anim_dir, "manifest.json"), "w") as f:
        json.dump(man, f, indent=1)
    total = sum(os.path.getsize(os.path.join(anim_dir, f)) for f in os.listdir(anim_dir) if not f.endswith(".import"))
    print("anim pages: %s (stacked %dx%d), %d units, assets/sprites_anim total %.1f KB" % (
        [p["size"] for p in pages], size[0], size[1], len(units), total / 1024.0))


def write_game_tables_ob(atlas, palettes, mirror):
    """game/sprite_atlas_ob.gd and game/sprite_frames_ob.gdshaderinc: the oblique
    twins of the two generated top-down files (never touching them). Entry k =
    (((set - 1) * ACTIONS + action) * 8 + direction) * 2 + j."""
    tab = atlas["table"]
    W, H = atlas["size"]
    na = len(atlas["fps"])
    g = ["extends RefCounted",
         "## GENERATED by tools/sprites/pack.py --oblique from tools/sprites/spec.json: do not edit.",
         "## The oblique soldier atlas (assets/sprites_ob/atlas_*.png, 40 degrees elevation): per sprite set s (1..%d)," % len(atlas["sets"]),
         "## action a (0 idle, 1 walk, 2 attack, 3 death, 4 sidestep, 5 backstep; the animation actions are assets/sprites_anim) and direction d",
         "## (0 S facing the camera, 1 SW, 2 W, 3 NW, 4 N, 5 NE, 6 E, 7 SE: clockwise on screen) two entries at",
         "## (((s - 1) * %d + a) * 8 + d) * 2: (x0, y0, w, h) of frame 0 in px, (anchor x, anchor y, step, frames);" % na,
         "## frame k is at x0 + k * step. MIRRORED: true when SE, E, NE repeat SW, W, NW and must be drawn flipped.",
         "",
         "## The sheet is two texture pages (no side over 4096): SIZE is the pages stacked, SPLIT_Y the row where page 1",
         "## starts (frame rects are in the stacked px; a frame at y >= SPLIT_Y is in page 1 at y - SPLIT_Y).",
         "const SIZE := Vector2i(%d, %d)" % (W, H),
         "const SPLIT_Y := %d" % atlas["split"],
         "const MIRRORED := %s" % ("true" if mirror else "false"),
         "const DIRS := 8",
         "const ACTIONS := %d" % na,
         "const ELEVATION_DEG := 40",
         "const SETS: Array[String] = [%s]" % ", ".join('"%s"' % k for k in atlas["sets"]),
         "const FPS: Array[int] = [%s]" % ", ".join(str(v) for v in atlas["fps"]),
         "const TABLE: Array[Vector4] = ["]
    for r in tab:
        g.append("\tVector4(%s)," % ", ".join(_f(v) for v in r))
    g.append("]")
    g.append("## Props (cart, wagon, draft horse): per action per direction the same two entries as TABLE.")
    g.append("const PROPS: Dictionary = {")
    for k, rows in atlas.get("prop_table", {}).items():
        g.append("\t\"%s\": [%s]," % (k, ", ".join("Vector4(%s)" % ", ".join(_f(v) for v in r) for r in rows)))
    g.append("}")
    g.append("const PALETTE_KEYS: Array[String] = [%s]" % ", ".join('"%s"' % k for k in atlas["palettes"]))
    g.append("## Per palette: primary, secondary, accent, pattern colour (sRGB), pattern_k.")
    g.append("const PALETTES: Array = [")
    for k in atlas["palettes"]:
        p = palettes[k]
        cols = ", ".join("Color(%s)" % ", ".join(_f(c) for c in p[n]) for n in ("primary", "secondary", "accent", "pattern"))
        g.append("\t[%s, %d],  # %s" % (cols, p["pattern_k"], p["name"]))
    g.append("]")
    open(os.path.join(ROOT, "game", "sprite_atlas_ob.gd"), "w").write("\n".join(g) + "\n")
    n = len(tab)
    per = 2 * na * 8
    h = ["// GENERATED by tools/sprites/pack.py --oblique from tools/sprites/spec.json: do not edit.",
         "// The oblique soldier atlas frame table (see game/sprite_atlas_ob.gd): entry k =",
         "// (((set - 1) * %d + action) * 8 + direction) * 2 + j; j 0: (x0, y0, w, h), 1: (anchor x," % na,
         "// anchor y, step, frames). Names end in _ob so a shader may include both tables.",
         "const vec2 ATLAS_SIZE_OB = vec2(%s, %s);   // the pages stacked" % (_f(W), _f(H)),
         "const float ATLAS_SPLIT_OB = %s;   // the row where page 1 starts" % _f(atlas["split"]),
         "const int ATLAS_ENTRIES_OB = %d;" % n,
         "const int ACTIONS_OB = %d;" % na,
         "const int DIRS_OB = 8;",
         "const bool MIRRORED_OB = %s;" % ("true" if mirror else "false"),
         "",
         "#ifdef CPU_FED",
         "vec4 frame_entry_ob(int k) {"]
    nsets = n // per
    for si in range(nsets):
        h.append("\tif (k < %d) {" % ((si + 1) * per))
        for j in range(per):
            k = si * per + j
            vals = ", ".join(_f(v) for v in tab[k])
            if j < per - 1:
                h.append("\t\tif (k == %d) { return vec4(%s); }" % (k, vals))
            else:
                h.append("\t\treturn vec4(%s);" % vals)
        h.append("\t}")
    h.append("\treturn vec4(0.0);")
    h.append("}")
    h.append("#else")
    h.append("uniform vec4 frame_tab_ob[%d];" % n)
    h.append("")
    h.append("vec4 frame_entry_ob(int k) {")
    h.append("\treturn frame_tab_ob[k];")
    h.append("}")
    h.append("#endif")
    open(os.path.join(ROOT, "game", "sprite_frames_ob.gdshaderinc"), "w").write("\n".join(h) + "\n")
    print("wrote game/sprite_atlas_ob.gd, game/sprite_frames_ob.gdshaderinc")


# ---------------------------------------------------------------- game tables

def _f(v):
    return ("%.4f" % v).rstrip("0").rstrip(".") + ("" if "." in ("%.4f" % v).rstrip("0").rstrip(".") else ".0")


def write_game_tables(atlas, palettes):
    """game/sprite_atlas.gd (constants for soldier_layer.gd: the frame table
    for the texture path's uniform array, the palettes) and
    game/sprite_frames.gdshaderinc (the same table as constants for the
    CPU-fed path, which may not index a uniform array in the vertex stage).
    Generated: edit spec.json and re-run pack.py."""
    tab = atlas["table"]
    W, H = atlas["size"]
    g = ["extends RefCounted",
         "## GENERATED by tools/sprites/pack.py from tools/sprites/spec.json: do not edit.",
         "## The soldier atlas (assets/sprites/atlas_*.png): per sprite set s (1..%d) and" % len(atlas["sets"]),
         "## action a (0 idle, 1 walk, 2 attack, 3 death, 4 sidestep, 5 backstep; sets without them repeat the walk)",
         "## two entries at ((s - 1) * %d + a) * 2:" % len(atlas["fps"]),
         "## (x0, y0, w, h) of frame 0 in px, (anchor x, anchor y, step, frames);",
         "## frame k is at x0 + k * step. Palettes in campaign/cdata.gd FACTIONS order.",
         "",
         "const SIZE := Vector2i(%d, %d)" % (W, H),
         "const SETS: Array[String] = [%s]" % ", ".join('"%s"' % k for k in atlas["sets"]),
         "const FPS: Array[int] = [%s]" % ", ".join(str(v) for v in atlas["fps"]),
         "const TABLE: Array[Vector4] = ["]
    for r in tab:
        g.append("\tVector4(%s)," % ", ".join(_f(v) for v in r))
    g.append("]")
    g.append("## Props (game/overlay.gd draws them from the shade sheet): per action the same")
    g.append("## two entries as TABLE, actions in order.")
    g.append("const PROPS: Dictionary = {")
    for k, rows in atlas.get("prop_table", {}).items():
        g.append("\t\"%s\": [%s]," % (k, ", ".join("Vector4(%s)" % ", ".join(_f(v) for v in r) for r in rows)))
    g.append("}")
    g.append("const PALETTE_KEYS: Array[String] = [%s]" % ", ".join('"%s"' % k for k in atlas["palettes"]))
    g.append("## Per palette: primary, secondary, accent, pattern colour (sRGB), pattern_k.")
    g.append("const PALETTES: Array = [")
    for k in atlas["palettes"]:
        p = palettes[k]
        cols = ", ".join("Color(%s)" % ", ".join(_f(c) for c in p[n]) for n in ("primary", "secondary", "accent", "pattern"))
        g.append("\t[%s, %d],  # %s" % (cols, p["pattern_k"], p["name"]))
    g.append("]")
    open(os.path.join(ROOT, "game", "sprite_atlas.gd"), "w").write("\n".join(g) + "\n")
    n = len(tab)
    h = ["// GENERATED by tools/sprites/pack.py from tools/sprites/spec.json: do not edit.",
         "// The soldier atlas frame table (see game/sprite_atlas.gd): entry k =",
         "// ((set - 1) * %d + action) * 2 + j; j 0: (x0, y0, w, h), 1: (anchor x," % len(atlas["fps"]),
         "// anchor y, step, frames). The texture path reads it from a uniform array",
         "// (soldier_layer.gd fills frame_tab from sprite_atlas.gd TABLE), the",
         "// CPU-fed path from these constants: the same numbers.",
         "const vec2 ATLAS_SIZE = vec2(%s, %s);" % (_f(W), _f(H)),
         "const int ATLAS_ENTRIES = %d;" % n,
         "const int ACTIONS = %d;" % len(atlas["fps"]),
         "",
         "float action_fps(int a) {"]
    for a, fps in enumerate(atlas["fps"][:-1]):
        h.append("\tif (a == %d) { return %s; }" % (a, _f(fps)))
    h.append("\treturn %s;" % _f(atlas["fps"][-1]))
    h.append("}")
    h.append("")
    h.append("#ifdef CPU_FED")
    h.append("vec4 frame_entry(int k) {")
    # a two-level if chain (by set, then entry): at most ~12 compares
    per = 2 * len(atlas["fps"])
    nsets = n // per
    for si in range(nsets):
        h.append("\tif (k < %d) {" % ((si + 1) * per))
        for j in range(per):
            k = si * per + j
            vals = ", ".join(_f(v) for v in tab[k])
            if j < per - 1:
                h.append("\t\tif (k == %d) { return vec4(%s); }" % (k, vals))
            else:
                h.append("\t\treturn vec4(%s);" % vals)
        h.append("\t}")
    h.append("\treturn vec4(0.0);")
    h.append("}")
    h.append("#else")
    h.append("uniform vec4 frame_tab[%d];" % n)
    h.append("")
    h.append("vec4 frame_entry(int k) {")
    h.append("\treturn frame_tab[k];")
    h.append("}")
    h.append("#endif")
    open(os.path.join(ROOT, "game", "sprite_frames.gdshaderinc"), "w").write("\n".join(h) + "\n")
    print("wrote game/sprite_atlas.gd, game/sprite_frames.gdshaderinc")


# ---------------------------------------------------------------- contact

def recolor(s, m, pal):
    r, g, b, a = s
    if a == 0:
        return None
    mr, mg, mb, ma = (v / 255.0 for v in m)
    pat = (1.0 - ma) * 2.0 * pal["pattern_k"]
    prim = [pal["primary"][k] * (1 - pat) + pal["pattern"][k] * pat for k in range(3)]
    rest = max(0.0, 1.0 - mr - mg - mb)
    out = []
    for k, v in enumerate((r, g, b)):
        t = rest + mr * prim[k] + mg * pal["secondary"][k] + mb * pal["accent"][k]
        out.append(max(0, min(255, int(v * t))))
    return out


def _file(out_dir, f):
    return os.path.join(ROOT, f[6:]) if f.startswith("res://") else os.path.join(out_dir, f)


def write_contact(man, out_dir, path, scale=3, only_units=None, only_pals=None):
    grass = (96, 132, 66)
    tiles = []  # (img, x, y)
    rows = []
    for uid, u in man["units"].items():
        if only_units and uid not in only_units:
            continue
        sh = Img.load(_file(out_dir, u["shade"]))
        mk = Img.load(_file(out_dir, u["mask"]))
        row = []
        for pk, pal in man["palettes"].items():
            if only_pals and pk not in only_pals:
                continue
            for act in ("idle", "walk", "attack", "death"):
                fr = u["actions"][act]["frames"]
                f = fr[len(fr) // 2] if act != "death" else fr[-1]
                row.append((sh, mk, f, pal))
        rows.append(row)
    if "iso" in man and not only_units:
        u = man["iso"]
        sh = Img.load(_file(out_dir, u["shade"]))
        mk = Img.load(_file(out_dir, u["mask"]))
        row = []
        for k in range(len(u["directions"])):
            row.append((sh, mk, u["directions"]["d%d" % k]["frames"][1], man["palettes"]["rome"]))
        rows.append(row)
    pad = 6
    W = max(sum(f[2] + pad for _s, _m, f, _p in row) for row in rows) + pad
    H = sum(max(f[3] for _s, _m, f, _p in row) + pad for row in rows) + pad
    img = Img(W * scale, H * scale, fill=grass + (255,))
    y = pad
    for row in rows:
        x = pad
        for sh, mk, f, pal in row:
            fx, fy, fw, fh = f
            for yy in range(fh):
                for xx in range(fw):
                    c = recolor(sh.get(fx + xx, fy + yy), mk.get(fx + xx, fy + yy), pal)
                    if c is None:
                        continue
                    for dy in range(scale):
                        for dx in range(scale):
                            img.put((x + xx) * scale + dx, (y + yy) * scale + dy, c + [255])
            x += fw + pad
        y += max(f[3] for _s, _m, f, _p in row) + pad
    img.save(path)
    print("contact sheet:", path)


if __name__ == "__main__":
    main()
