#!/usr/bin/env python3
"""The figure pass (2026-11-13): bodies with a shape. The first figures were boxes on a rig, so every man read as the same
block from a distance. This writes tools/sprites/figures_v2.json, which build.py merges over spec.json at load (pass --v1
to build.py for the old figures): bodies lofted through sections (a chest, a waist, shoulders; round tapering limbs with a
calf; a draped cloak) in three builds, and for every humanoid set and rider its kit refitted to the body by rule: a box
that wrapped the trunk becomes a shell following the body's own profile, a coat's skirt a bell, a sleeve or greave a round
limb; the hand-made fits are in HAND below.

    python3 tools/sprites/gen_figures_v2.py
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
SPEC = json.load(open(os.path.join(HERE, "spec.json")))
OLD = {p["n"]: p for p in SPEC["bodies"]["humanoid"]}

HEAVY = dict(cw=0.275, sw=0.30, cd=0.17, ww=0.2, wd=0.14, ru=0.088, rf=0.072, rt=0.1, rs=0.082, skirt=0.72, flare=1.15)
COAT = dict(cw=0.225, sw=0.25, cd=0.14, ww=0.17, wd=0.118, ru=0.07, rf=0.058, rt=0.085, rs=0.066, skirt=0.72, flare=1.15)
LIGHT = dict(cw=0.215, sw=0.255, cd=0.125, ww=0.152, wd=0.104, ru=0.062, rf=0.05, rt=0.078, rs=0.06, skirt=0.78, flare=1.22)
BUILDS = {"heavy": HEAVY, "coat": COAT, "light": LIGHT}
BUILD_OF = {
    "heavy": ["heavy_swords", "spearmen", "pikemen", "legionaries", "triarii", "hoplites", "w_pikemen", "rodeleros", "holcan",
              "shock_cavalry", "equites", "lancers"],
    "coat": ["musketeers", "grenadiers", "marines", "sea_captain", "privateer", "colonial_militia", "coureurs", "buccaneers",
             "missionary", "pistoleers", "dragoons", "mounted_arquebusiers"],
}


def build_of(uid):
    for k, us in BUILD_OF.items():
        if uid in us:
            return k
    return "light"


def trunk(B):
    """The trunk's sections bottom to top: [z, half depth, half width, x offset]."""
    hw, hd = B["ww"] * 1.08, B["wd"] * 1.12
    return [[B["skirt"], hd * B["flare"], hw * B["flare"], 0.0], [0.88, hd, hw, 0.0], [1.02, B["wd"], B["ww"], 0.0],
            [1.2, B["cd"] * 0.94, B["cw"] * 0.93, 0.0], [1.34, B["cd"], B["cw"], 0.01], [1.45, B["cd"] * 0.82, B["sw"], 0.0],
            [1.5, 0.085, 0.12, 0.0]]


def prof(B, z):
    t = trunk(B)
    if z <= t[0][0]:
        k = (t[0][0] - z) / 0.3       # below the hem: the flare carries on down
        return [t[0][1] * (1 + 0.35 * k), t[0][2] * (1 + 0.3 * k), 0.0]
    for a, b in zip(t, t[1:]):
        if z <= b[0]:
            f = (z - a[0]) / (b[0] - a[0])
            return [a[i] + (b[i] - a[i]) * f for i in (1, 2, 3)]
    return [t[-1][1], t[-1][2], 0.0]


def body(B):
    t = trunk(B)
    sw, cd = B["sw"], B["cd"]
    return [
        {"n": "skirt", "shape": "loft", "bone": "hips", "mat": "primary", "pattern": 1, "pos": [0, 0, 0], "sec": [s[:3] for s in t[:3]]},
        {"n": "belt", "shape": "loft", "bone": "hips", "mat": "leather", "pos": [0, 0, 0],
         "sec": [[0.98, B["wd"] + 0.012, B["ww"] + 0.012], [1.06, B["wd"] + 0.012, B["ww"] + 0.012]]},
        {"n": "torso", "shape": "loft", "bone": "spine", "mat": "primary", "pos": [0, 0, 0], "sec": t[2:]},
        # the cloak: a drape from the shoulders down the back (it was a slab across the shoulders and a board behind)
        {"n": "cloak", "shape": "loft", "bone": "spine", "mat": "primary", "pattern": 1, "pos": [0, 0, 0],
         "sec": [[1.38, 0.06, sw * 0.86, -cd * 0.8], [1.47, 0.08, sw * 0.74, -cd * 0.5], [1.52, 0.07, 0.13, -0.05]]},
        # (a cape to the hips, narrower than the shoulders: the colours from behind, with the armour's sides, the skirt and
        # the legs still showing; a full-length, full-width cloak read as a red board from the rear)
        {"n": "cloak_back", "shape": "loft", "bone": "spine", "mat": "primary", "pattern": 1, "pos": [0, 0, 0],
         "sec": [[0.9, 0.035, sw * 0.66, -cd - 0.095], [1.12, 0.045, sw * 0.82, -cd - 0.075], [1.36, 0.05, sw * 0.8, -cd * 0.95],
                 [1.46, 0.05, sw * 0.5, -cd * 0.55]]},
        OLD["neck"], OLD["head"],
        # (the limbs keep the rig's own lines, so what a hand holds stays in it)
        {"n": "upper_arm.L", "shape": "arm", "bone": "upper_arm.L", "mat": "skin", "a": [0, 0.27, 1.43], "b": [0.1, 0.31, 1.14],
         "r": [B["ru"], B["ru"] * 0.8], "mirror": 1},
        {"n": "forearm.L", "shape": "arm", "bone": "forearm.L", "mat": "skin", "a": [0.1, 0.31, 1.14], "b": [0.38, 0.28, 1.12],
         "r": [B["rf"], B["rf"] * 0.72], "belly": 0.12, "at": 0.3, "mirror": 1},
        dict(OLD["hand.L"], r=max(0.055, B["rf"] * 0.95)),
        {"n": "thigh.L", "shape": "arm", "bone": "thigh.L", "mat": "skin", "a": [0, 0.11, 0.94], "b": [0.02, 0.12, 0.5],
         "r": [B["rt"], B["rt"] * 0.72], "mirror": 1},
        {"n": "shin.L", "shape": "arm", "bone": "shin.L", "mat": "leather", "a": [0.02, 0.12, 0.5], "b": [0, 0.12, 0.08],
         "r": [B["rs"] * 0.9, B["rs"] * 0.6], "belly": 0.28, "at": 0.3, "mirror": 1},
        OLD["foot.L"],
    ]


LIMB_KIT = ("sleeve", "greave", "trouser", "breech_leg", "hose", "legging", "boot_top", "vambrace", "bracer")


def refit(p, B):
    """A kit part refitted to the body, or None to leave it as it is."""
    sh, bone = p["shape"], p.get("bone", "")
    if p.get("rot") and any(abs(x) > 1 for x in p["rot"]):
        return None
    if sh == "box" and bone in ("spine", "hips") and abs(p["pos"][1]) < 0.03:
        sx, sy, sz = p["size"]
        x, _, z = p["pos"]
        if sy < 0.4 or sx < 0.1:
            return None
        z0, z1 = z - sz / 2, z + sz / 2
        if x < -0.1 and sx <= 0.26:
            # hung behind (a coat's tail, a cape's fall): a thin drape on the back
            secs = []
            for zz in ([z0, (z0 + z1) / 2, z1] if sz > 0.2 else [z0, z1]):
                d, w, _ = prof(B, zz)
                secs.append([round(zz, 3), 0.04, round(min(w * 0.95, sy / 2), 3), round(-d - 0.05 - 0.1 * max(0.0, 1.0 - zz), 3)])
            return dict({k: v for k, v in p.items() if k not in ("size", "bevel", "rot")}, shape="loft", pos=[0, 0, 0], sec=secs)
        if abs(x) > 0.1:
            return None
        base_w = 0.25 if bone == "spine" else 0.22
        base_d = 0.15 if bone == "spine" else 0.16
        mw = max(0.0, sy / 2 - base_w) * 0.6 + 0.014
        md = max(0.0, sx / 2 - base_d) * 0.6 + 0.014
        zs = [z0, z1] if sz <= 0.14 else sorted(set([z0, z1] + [s[0] for s in trunk(B) if z0 + 0.03 < s[0] < z1 - 0.03]))
        if z0 < B["skirt"] - 0.02 and sz > 0.3:
            zs = sorted(set(zs + [(z0 + B["skirt"]) / 2]))
        secs = []
        for zz in zs:
            d, w, cx = prof(B, zz)
            secs.append([round(zz, 3), round(d + md, 3), round(w + mw, 3), round(cx + x * 0.5, 3)])
        return dict({k: v for k, v in p.items() if k not in ("size", "bevel", "rot")}, shape="loft", pos=[0, 0, 0], sec=secs)
    if sh == "limb" and bone.split(".")[0] in ("upper_arm", "forearm", "thigh", "shin") and p["n"].startswith(LIMB_KIT):
        t = p["t"]
        t = max(t) if isinstance(t, list) else t
        return dict({k: v for k, v in p.items() if k not in ("t", "bevel")}, shape="arm", r=[round(t * 0.56, 3), round(t * 0.47, 3)])
    return None


def fit_parts(parts, B, hand):
    rep = {}
    for p in parts:
        if p["n"] in hand:
            rep[p["n"]] = hand[p["n"]]
            continue
        q = refit(p, B)
        if q is not None:
            rep[p["n"]] = q
    for k, v in hand.items():
        rep.setdefault(k, v)
    return rep


H = HEAVY
HAND = {
    "legionaries": {"skip": ["cloak", "cloak_back"], "replace": {
        "mail_cape": {"n": "mail_cape", "shape": "loft", "bone": "spine", "mat": "metal", "pos": [0, 0, 0],
                      "sec": [[1.39, 0.16, H["sw"] + 0.075], [1.47, 0.14, H["sw"] + 0.06], [1.52, 0.1, 0.16]]},
        "mail_skirt": {"n": "mail_skirt", "shape": "loft", "bone": "hips", "mat": "metal", "pos": [0, 0, 0],
                       "sec": [[0.84, H["wd"] * 1.12 + 0.05, H["ww"] * 1.08 + 0.055], [1.03, H["wd"] + 0.032, H["ww"] + 0.032]]}},
        "add": [
            # the colours from every side (the mail took them off his back): sleeves, a scarf, a horsehair crest
            {"n": "tunic_sleeve.L", "shape": "arm", "bone": "upper_arm.L", "mat": "primary", "a": [0, 0.275, 1.45],
             "b": [0.06, 0.3, 1.27], "r": [0.115, 0.105], "mirror": 1},
            {"n": "focale", "shape": "loft", "bone": "spine", "mat": "primary", "pos": [0, 0, 0],
             "sec": [[1.485, 0.12, 0.17], [1.53, 0.115, 0.15], [1.56, 0.09, 0.11]]},
            {"n": "crest", "shape": "loft", "bone": "head", "mat": "primary", "pos": [0, 0, 0],
             "sec": [[1.84, 0.2, 0.035, -0.03], [1.93, 0.24, 0.045, -0.04], [2.0, 0.17, 0.03, -0.05]], "verts": 6}],
        "skirt": 0.64},
    "musketeers": {"skip": ["cloak", "cloak_back"], "replace": {"coat_tail": None}},
}

out = {"_doc": "Generated by tools/sprites/gen_figures_v2.py: do not edit. Merged over spec.json by build.py (bodies added; per unit: body, skip, parts replaced by name (null drops one), parts added; rider / riders likewise).",
       "bodies": {}, "units": {}}
n_fit = 0
for uid, u in SPEC["units"].items():
    bk = build_of(uid)
    hand = HAND.get(uid, {})
    B = dict(BUILDS[bk])
    if "skirt" in hand:
        B["skirt"] = hand["skirt"]
    bname = "humanoid_" + bk + ("_" + uid if "skirt" in hand else "")
    o = {}
    if u.get("body") == "humanoid":
        out["bodies"].setdefault(bname, body(B))
        o["body"] = bname
        rep = fit_parts(u.get("parts", []), B, hand.get("replace", {}))
        if rep:
            o["replace"] = rep
        if hand.get("skip"):
            o["skip"] = hand["skip"]
        if hand.get("add"):
            o["add"] = hand["add"]
    if u.get("rider", {}).get("body") == "humanoid":
        out["bodies"].setdefault(bname, body(B))
        o["rider"] = {"body": bname, "replace": fit_parts(u.get("rider_parts", []), B, {})}
    rs = []
    for r in u.get("riders", []):
        if r.get("body") == "humanoid":
            out["bodies"].setdefault(bname, body(B))
            rs.append({"body": bname, "replace": fit_parts(r.get("parts", []), B, {})})
        else:
            rs.append({})
    if any(rs):
        o["riders"] = rs
    if o:
        out["units"][uid] = o
        n_fit += len(o.get("replace", {}))
# ---- the horse (2026-11-14, the owner: "Can you take a crack at remodeling the horse?"): the first horse was a bevelled box with
# two spheres and box limbs. This one is lofted: a barrel deep at the girth and tucked at the flank, round quarters, a sloped
# shoulder, a deep narrow neck with a crest, a wedge head, round tapering legs with knees and hocks (the hock sits back, so
# the hind leg has its angle), a tail that leaves the dock and falls. Same bones, so every pose stands.
import math


def xloft(n, bone, mat, secs, verts=10, **kw):
    """A loft along the body (x): secs [x, half height, half width, centre z]."""
    d = {"n": n, "shape": "loft", "bone": bone, "mat": mat, "pos": [0, 0, 0], "rot": [0, 90, 0], "verts": verts,
         "sec": [[x, hh, hw, -cz] for x, hh, hw, cz in secs]}
    d.update(kw)
    return d


def aloft(n, bone, mat, a, b, secs, verts=8, y=0.0, **kw):
    """A loft from a towards b in the x-z plane: secs [fraction along, half depth, half width, offset towards the underside]."""
    dx, dz = b[0] - a[0], b[1] - a[1]
    L = math.hypot(dx, dz)
    d = {"n": n, "shape": "loft", "bone": bone, "mat": mat, "pos": [a[0], y, a[1]], "rot": [0, round(math.degrees(math.atan2(dx, dz)), 2), 0],
         "verts": verts, "sec": [[round(t * L, 4), hd, hw, off] for t, hd, hw, off in secs]}
    d.update(kw)
    return d


def horse_rig():
    return {"bones": [
        ["root", "", [0, 0, 0], [0, 0, 0.25]], ["body", "root", [-0.7, 0, 1.28], [0.7, 0, 1.28]],
        ["neck", "body", [0.7, 0, 1.38], [1.0, 0, 1.82]], ["head", "neck", [1.0, 0, 1.82], [1.4, 0, 1.58]],
        ["tail", "body", [-0.8, 0, 1.45], [-1.02, 0, 0.92]],
        ["leg.FL", "body", [0.56, 0.17, 1.05], [0.58, 0.17, 0.55]], ["shin.FL", "leg.FL", [0.58, 0.17, 0.55], [0.56, 0.17, 0.06]],
        ["leg.FR", "body", [0.56, -0.17, 1.05], [0.58, -0.17, 0.55]], ["shin.FR", "leg.FR", [0.58, -0.17, 0.55], [0.56, -0.17, 0.06]],
        ["leg.BL", "body", [-0.54, 0.17, 1.08], [-0.7, 0.17, 0.6]], ["shin.BL", "leg.BL", [-0.7, 0.17, 0.6], [-0.6, 0.17, 0.06]],
        ["leg.BR", "body", [-0.54, -0.17, 1.08], [-0.7, -0.17, 0.6]], ["shin.BR", "leg.BR", [-0.7, -0.17, 0.6], [-0.6, -0.17, 0.06]]]}


def horse_body():
    H, D = "horse", "horse_dark"
    P = []
    P.append(xloft("barrel", "body", H, [
        [-0.84, 0.10, 0.10, 1.40], [-0.76, 0.24, 0.23, 1.34], [-0.58, 0.34, 0.34, 1.29], [-0.34, 0.31, 0.33, 1.27],
        [-0.10, 0.28, 0.30, 1.27], [0.16, 0.31, 0.31, 1.24], [0.40, 0.34, 0.31, 1.25], [0.60, 0.33, 0.28, 1.29],
        [0.74, 0.25, 0.21, 1.33], [0.82, 0.13, 0.12, 1.36]]))
    # the quarters and the shoulder: round muscle over the top of each leg
    P.append({"n": "haunch.L", "shape": "sphere", "bone": "body", "mat": H, "pos": [-0.54, 0.2, 1.24], "r": 0.27, "scale": [1.05, 0.55, 1.1], "mirror": 1})
    P.append({"n": "shoulder.L", "shape": "sphere", "bone": "body", "mat": H, "pos": [0.54, 0.19, 1.22], "r": 0.23, "scale": [0.9, 0.5, 1.2], "mirror": 1})
    # neck: deep at the shoulder, narrow, a crest along the top
    P.append(aloft("neck", "neck", H, [0.56, 1.30], [1.02, 1.88], [
        [0.0, 0.30, 0.17, 0.02], [0.3, 0.22, 0.13, -0.01], [0.65, 0.16, 0.10, -0.03], [1.0, 0.13, 0.09, -0.01]]))
    P.append(aloft("mane", "neck", D, [0.50, 1.52], [0.95, 2.02], [
        [0.0, 0.05, 0.035, -0.02], [0.3, 0.085, 0.045, -0.03], [0.7, 0.08, 0.045, -0.03], [1.0, 0.045, 0.035, 0.0]], verts=6))
    # head: a wedge from the poll to the muzzle, the jaw deep, the nose fine
    P.append(aloft("head", "head", H, [0.97, 1.88], [1.46, 1.52], [
        [0.0, 0.135, 0.115, 0.0], [0.22, 0.17, 0.12, 0.02], [0.6, 0.12, 0.095, 0.0], [0.88, 0.10, 0.085, 0.0], [1.0, 0.07, 0.07, 0.0]]))
    P.append({"n": "muzzle", "shape": "sphere", "bone": "head", "mat": D, "pos": [1.43, 0, 1.535], "r": 0.1, "scale": [1.0, 0.85, 0.85], "verts": 8})
    P.append({"n": "forelock", "shape": "limb", "bone": "head", "mat": D, "a": [0.98, 0, 1.97], "b": [1.14, 0, 1.87], "t": [0.07, 0.04]})
    P.append({"n": "ear.L", "shape": "cone", "bone": "head", "mat": H, "a": [0.99, 0.075, 1.93], "b": [0.97, 0.1, 2.09], "r": 0.045, "mirror": 1})
    # tail: out from the dock, then falling
    P.append({"n": "dock", "shape": "arm", "bone": "tail", "mat": D, "a": [-0.78, 0, 1.44], "b": [-0.92, 0, 1.36], "r": [0.06, 0.06]})
    P.append({"n": "tail", "shape": "arm", "bone": "tail", "mat": D, "a": [-0.9, 0, 1.38], "b": [-1.04, 0, 0.72], "r": [0.055, 0.035], "belly": 1.0, "at": 0.55})
    # legs
    P.append({"n": "leg.FL", "shape": "arm", "bone": "leg.FL", "mat": H, "a": [0.56, 0.17, 1.16], "b": [0.58, 0.17, 0.55], "r": [0.125, 0.062], "belly": 0.12, "at": 0.3, "mirror": 1})
    P.append({"n": "knee.FL", "shape": "sphere", "bone": "shin.FL", "mat": H, "pos": [0.585, 0.17, 0.55], "r": 0.075, "verts": 6, "mirror": 1})
    P.append({"n": "shin.FL", "shape": "arm", "bone": "shin.FL", "mat": H, "a": [0.58, 0.17, 0.55], "b": [0.565, 0.17, 0.12], "r": [0.055, 0.058], "mirror": 1})
    P.append({"n": "hoof.FL", "shape": "loft", "bone": "shin.FL", "mat": D, "pos": [0.575, 0.17, 0.0], "sec": [[0.0, 0.085, 0.075], [0.13, 0.062, 0.06]], "verts": 6, "mirror": 1})
    P.append({"n": "leg.BL", "shape": "arm", "bone": "leg.BL", "mat": H, "a": [-0.52, 0.17, 1.16], "b": [-0.7, 0.17, 0.6], "r": [0.16, 0.068], "belly": 0.18, "at": 0.3, "mirror": 1})
    P.append({"n": "hock.BL", "shape": "sphere", "bone": "shin.BL", "mat": H, "pos": [-0.705, 0.17, 0.6], "r": 0.08, "verts": 6, "mirror": 1})
    P.append({"n": "shin.BL", "shape": "arm", "bone": "shin.BL", "mat": H, "a": [-0.7, 0.17, 0.6], "b": [-0.61, 0.17, 0.12], "r": [0.06, 0.06], "mirror": 1})
    P.append({"n": "hoof.BL", "shape": "loft", "bone": "shin.BL", "mat": D, "pos": [-0.595, 0.17, 0.0], "sec": [[0.0, 0.085, 0.075], [0.13, 0.062, 0.06]], "verts": 6, "mirror": 1})
    # the saddle cloth lies over the back and down the sides (it was a flat board wider than the horse)
    P.append(xloft("cloth_trim", "body", "secondary", [
        [-0.40, 0.17, 0.335, 1.455], [-0.10, 0.16, 0.315, 1.44], [0.18, 0.17, 0.32, 1.43], [0.30, 0.18, 0.325, 1.435]]))
    P.append(xloft("cloth", "body", "primary", [
        [-0.35, 0.155, 0.34, 1.485], [-0.10, 0.145, 0.32, 1.47], [0.16, 0.155, 0.325, 1.46], [0.25, 0.165, 0.33, 1.465]], pattern=1))
    P.append({"n": "bridle", "shape": "limb", "bone": "head", "mat": "secondary", "a": [1.16, 0, 1.86], "b": [1.24, 0, 1.63], "t": [0.04, 0.22]})
    P.append({"n": "browband", "shape": "limb", "bone": "head", "mat": "secondary", "a": [1.02, 0, 1.97], "b": [1.06, 0, 1.78], "t": [0.035, 0.23]})
    return P


out["bodies"]["horse"] = horse_body()
out["rigs"] = {"horse": horse_rig()}
# the draught horse's harness was fitted to the old box body (straps 0.06 m outside the barrel, the belly band on top of the back,
# the collar lost in a narrower neck): refitted to the lofted barrel (half width 0.28 at the shoulder, 0.30-0.34 behind it)
out["units"]["draft_horse"] = {"body": "horse", "replace": {
    "collar": {"n": "collar", "shape": "box", "bone": "neck", "mat": "leather", "pos": [0.72, 0, 1.5], "rot": [0, 33, 0], "size": [0.2, 0.34, 0.5], "bevel": 0.07},
    "strap.L": {"n": "strap.L", "shape": "limb", "bone": "body", "mat": "dark", "a": [0.6, 0.29, 1.38], "b": [-0.6, 0.335, 1.34], "t": 0.045, "mirror": 1},
    "belly": {"n": "belly", "shape": "box", "bone": "body", "mat": "dark", "pos": [0.3, 0, 1.57], "size": [0.08, 0.64, 0.04]},
    "trace.L": {"n": "trace.L", "shape": "limb", "bone": "body", "mat": "leather", "a": [0.62, 0.27, 1.36], "b": [-1.25, 0.34, 1.0], "t": 0.04, "mirror": 1}}}


# Melee variants (2026-11-14, the unit doctrine: "put their pike on their back and pull a short sword"): the set a man shows
# when his main weapon cannot be used. Modelled by the main session.
def short_sword(length=0.62):
    x0 = 0.36
    return [
        {"n": "ss_blade", "shape": "limb", "bone": "forearm.R", "mat": "metal", "a": [x0, -0.29, 1.08], "b": [x0 + length, -0.29, 1.1], "t": [0.03, 0.075]},
        {"n": "ss_point", "shape": "cone", "bone": "forearm.R", "mat": "metal", "a": [x0 + length - 0.02, -0.29, 1.1], "b": [x0 + length + 0.14, -0.29, 1.1], "r": 0.04},
        {"n": "ss_guard", "shape": "limb", "bone": "forearm.R", "mat": "accent", "a": [x0 + 0.02, -0.43, 1.08], "b": [x0 + 0.04, -0.15, 1.08], "t": [0.045, 0.035]},
        {"n": "ss_scabbard", "shape": "limb", "bone": "hips", "mat": "leather", "a": [0.0, 0.27, 0.95], "b": [-0.42, 0.35, 0.78], "t": [0.045, 0.075]}]


def slung(parts_names, butt, tip, head=0.37, t=0.055, hy=0.0):
    """A pole slung across the back on the spine: butt low by the right hip, the head up and back over the left shoulder."""
    bx, by, bz = butt
    tx, ty, tz = tip
    L = ((tx - bx) ** 2 + (ty - by) ** 2 + (tz - bz) ** 2) ** 0.5
    d = [(tx - bx) / L, (ty - by) / L, (tz - bz) / L]
    at = lambda s: [round(bx + d[0] * s, 3), round(by + d[1] * s, 3), round(bz + d[2] * s, 3)]
    return [
        {"n": parts_names[0], "shape": "limb", "bone": "spine", "mat": "wood", "a": at(0), "b": at(L - head), "t": t},
        {"n": parts_names[1], "shape": "cone", "bone": "spine", "mat": "metal", "a": at(L - head - 0.02), "b": at(L), "r": 0.06},
        {"n": parts_names[1] + "_sling", "shape": "limb", "bone": "spine", "mat": "leather", "a": [0.14, 0.2, 1.5], "b": [0.12, -0.2, 1.02], "t": [0.05, 0.09]}]


BAYONET = [{"n": "m_bayonet", "shape": "cone", "bone": "spine", "mat": "metal", "a": [1.4, -0.02, 1.244], "b": [1.9, -0.015, 1.28], "r": 0.04},
           {"n": "m_bayonet_plug", "shape": "limb", "bone": "spine", "mat": "wood", "a": [1.34, -0.02, 1.24], "b": [1.46, -0.02, 1.248], "t": 0.07}]

def kit(uid, names, rider=False):
    return [dict(p) for p in SPEC["units"][uid]["rider_parts" if rider else "parts"] if p["n"] in names]


M_PARTS = ["m_stock", "m_butt", "m_barrel", "m_lock", "m_muzzle", "m_flash", "m_flash2"]
SLUNG_MUSKET = kit("grenadiers", ["sling_stock", "sling_barrel", "sling_butt"])
CUTLASS = kit("cutlass", ["cutlass_a", "cutlass_b", "cutlass_tip", "cutlass_shell"])
HANGER = [p for p in short_sword(0.6) if p["n"] != "ss_scabbard"]
CAV_SWORD = [
    {"n": "cs_blade", "shape": "limb", "bone": "forearm.R", "mat": "metal", "a": [0.36, -0.29, 1.08], "b": [1.2, -0.29, 1.1], "t": [0.03, 0.065]},
    {"n": "cs_point", "shape": "cone", "bone": "forearm.R", "mat": "metal", "a": [1.18, -0.29, 1.1], "b": [1.36, -0.29, 1.1], "r": 0.035},
    {"n": "cs_guard", "shape": "limb", "bone": "forearm.R", "mat": "accent", "a": [0.38, -0.43, 1.08], "b": [0.4, -0.15, 1.08], "t": [0.045, 0.035]}]

out["variants"] = {
    "marines_side": {"of": "marines", "name": "Marines (cutlass drawn)", "pose": "", "drop": M_PARTS, "add": SLUNG_MUSKET + CUTLASS},
    "grenadiers_side": {"of": "grenadiers", "name": "Grenadiers (hanger drawn)", "pose": "", "drop": ["gren", "gren_neck", "gren_ember"], "add": HANGER},
    "colonial_militia_club": {"of": "colonial_militia", "name": "Colonial militia (clubbed musket)", "pose": "club", "drop": ["m_flash", "m_flash2"]},
    "pistoleers_side": {"of": "pistoleers", "name": "Pistoleers (sword drawn)", "rider_pose": "",
                        "rider_drop": ["pistol_grip.R", "pistol_barrel.R", "pistol_flash.R", "pistol_grip.L", "pistol_barrel.L", "pistol_flash.L"],
                        "rider_add": CAV_SWORD},
    "musketeers_bay": {"of": "musketeers", "name": "Musketeers (bayonets fixed)", "pose": "bayonet",
                       "drop": ["m_flash", "m_flash2", "m_muzzle"], "add": BAYONET, "render_box": [-1.5, 2.75, -1.5, 1.5]},
    "w_pikemen_side": {"of": "w_pikemen", "name": "West Pikemen (sword drawn)",
                       "drop": ["pike", "pikehead", "pike_langets", "pike_butt"],
                       "add": slung(["pike", "pikehead"], [0.42, -0.25, 0.72], [-3.5, 0.2, 3.5]) + short_sword(),
                       "render_box": [-3.75, 2.0, -1.5, 1.5]},
    "pikemen_side": {"of": "pikemen", "name": "Pikemen (sword drawn)",
                     "drop": ["spear", "spearhead", "butt"],
                     "add": slung(["spear", "spearhead"], [0.42, -0.25, 0.72], [-4.1, 0.2, 3.95], t=0.06) + short_sword(0.55),
                     "render_box": [-4.25, 2.0, -1.5, 1.5]},
}
for _v in out["variants"].values():
    _v["skip_actions"] = ["rest", "crouch"]   # (no idle poses: a man on a melee set is fighting; the extra pages stay within two pages)
with open(os.path.join(HERE, "figures_v2.json"), "w") as f:
    json.dump(out, f, indent=1)
print("figures_v2.json:", len(out["bodies"]), "bodies,", len(out["units"]), "units,", n_fit, "kit parts refitted")
