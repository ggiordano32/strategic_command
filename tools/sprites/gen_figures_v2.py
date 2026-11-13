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
with open(os.path.join(HERE, "figures_v2.json"), "w") as f:
    json.dump(out, f, indent=1)
print("figures_v2.json:", len(out["bodies"]), "bodies,", len(out["units"]), "units,", n_fit, "kit parts refitted")
