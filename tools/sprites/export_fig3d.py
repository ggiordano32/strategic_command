"""3D figures, the pilot (2026-11-19; docs/design/art_pipeline.md "3D figures: the pilot"): one unit's figure as a low-poly rigid-bone model
for the game's MultiMesh path, built by build.py's own functions (imported as a module: the parts lists, the rig, the keyframed actions).

    ~/.local/bin/blender -b --factory-startup -P tools/sprites/export_fig3d.py -- --units musketeers --out DIR [--bay musketeers_bay]

Writes DIR/<unit>.json, read by tools/sprites/figures3d_res.gd (-> assets/figures3d/<pack>.res):

  slots   the rigid transforms a vertex can follow: one per bone that carries a part, then one per part whose visibility changes
          (a muzzle flash shown on one frame, a bayonet only the melee set has). A hidden part's slot is a zero matrix (its triangles
          collapse to a point), so no per-vertex animation and no skinning are needed.
  lods    [near, far]: v (x y z a vertex, metres, the armature's rest space: +X forward, +Y left, Z up, feet at 0), n (the face normal:
          flat shaded like the sprites), c (rgb: the part's fixed colour, white for the team classes), s (slot), k (class: 0 fixed,
          1 primary, 2 secondary, 3 accent), m (1 on the metal parts: the paint's varnish). Triangles are not indexed (flat normals).
  acts    one row per (variant, action): first row of `frames`, count, fps, loop. Variant 0 is the unit, 1 the melee set's twin
          (--bay: the same parts and slots with the bayonet fixed, its own poses).
  frames  one row per action frame: nslots x 12 floats, the slot's rest-to-posed 3 x 4 (3 rows of m0 m1 m2 t), sampled from the same
          keyframed actions the sprites are rendered from (build.py keyframe_actions; frame_set + update_dynamic).

A unit of the kit (fig3d_kit.py FIGURES; the musketeers since 2026-11-19, "3D figures: the kit") is not cut down from the sprite's parts: its meshes
are the kit's own at three details (lods: hero, mid, far; smooth normals, a painted shade in c), its slots the rig's bones it uses plus its own (the
musket, the bayonet), and each sampled frame goes through the kit's drill (K.pose: the piece's place, the arms solved to hold it) before it is written.

Dropped (the cut-down path): cords (a bow's string) and a part under MIN_M across (near) is merged away; the cloth check (`pattern`) and the paint's
black-lining / edge highlights are not geometry. Deterministic: no random.
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy      # noqa: E402
import bmesh    # noqa: E402
from mathutils import Matrix, Vector   # noqa: E402
import build as B   # noqa: E402
import fig3d_kit as K   # noqa: E402

MIN_M = 0.02          # near: a part smaller than this in its longest side is dropped
FAR_TRIS = 100
HEROIC_T = 1.3        # limbs and cylinders this much thicker than the rendered figure's (not the musket's)
HEROIC_R = 1.12       # ... and the round parts (head, hands)
NEAR_SIDES = 6        # cylinders, lofts, arms
FAR_SIDES = 4
CLASS = {"primary": 1, "secondary": 2, "accent": 3}
# Per unit: what the low-poly figure leaves out (parts the sprite shows but a 300 triangle man cannot afford, or that sit inside another part)
# and the far set's parts in the order they matter. The muzzle flash is the overlay's (the sprite's flash frame is not used by the game).
DROP_ALWAYS = ("m_flash", "m_muzzle")
RULES = {
    "musketeers": {
        # (the main session's look pass, 2026-11-19: the belt, the cuffs, the collar, the hat's band and trim and the pouch stay:
        # they are the lines of colour a painted figure is read by at 30 px; what goes is what sits inside another part)
        "near_drop": ["neck", "charge0", "charge1", "charge2", "charge3", "charge4", "charge5", "upper_arm.L", "upper_arm.R", "skirt", "sash_tail",
                      "forearm.L", "forearm.R", "sash_knot", "shoulder_pad.L",
                      "shoulder_pad.R", "bandolier_back", "hat_trim"],   # (the cloak stays: it is the faction's colour on every man's back)
        "far": ["torso", "coat_skirt", "shin.L", "shin.R", "head", "hat_brim", "m_barrel", "hat_crown", "sleeve_u.L", "sleeve_u.R"],
    },
}


def args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    a = {"units": ["musketeers"], "out": os.path.expanduser("~/.cache/sc_fig3d/fig"), "bay": {"musketeers": "musketeers_bay"}}
    i = 0
    while i < len(argv):
        if argv[i] == "--units":
            a["units"] = argv[i + 1].split(","); i += 1
        elif argv[i] == "--out":
            a["out"] = os.path.abspath(argv[i + 1]); i += 1
        elif argv[i] == "--bay":
            a["bay"] = {u: v for u, v in (x.split(":") for x in argv[i + 1].split(","))} if ":" in argv[i + 1] else {a["units"][0]: argv[i + 1]}; i += 1
        i += 1
    return a


# ---------------------------------------------------------------- the low-poly part meshes (build.py's builders, fewer sides, no bevels)

_orig_build = B.build_part_mesh
_quality = ["near"]


def lowpoly_part(p):
    """build_part_mesh with the pilot's settings: spheres as a small UV sphere (6 x 4 near, 4 x 2 far), cylinders / lofts / arms at
    NEAR_SIDES (FAR_SIDES), no bevels, a limb's belly kept near only."""
    near = _quality[0] == "near"
    sides = NEAR_SIDES if near else FAR_SIDES
    q = json.loads(json.dumps(p))
    shape = q["shape"]
    # The miniature's heroic scale (the main session's look pass, 2026-11-19): with no outline round it a true-scale limb reads
    # as a wire at 30 px, so limbs, cylinders and the round parts are cast a little thicker than the rendered figure's.
    if shape == "sphere":
        q["r"] = q["r"] * HEROIC_R
    elif shape == "cyl" and not q["n"].startswith("m_"):
        q["r"] = q["r"] * HEROIC_T
    elif shape == "limb":
        t = q.get("t", 0.0)
        q["t"] = [x * HEROIC_T for x in t] if isinstance(t, list) else t * HEROIC_T
    if shape == "sphere":
        bm = bmesh.new()
        big = q["r"] >= 0.12
        bmesh.ops.create_uvsphere(bm, u_segments=(6 if big else 4) if near else 4, v_segments=3 if near else 2, radius=q["r"])
        bmesh.ops.scale(bm, vec=q.get("scale", [1, 1, 1]), verts=bm.verts)
        rot = q.get("rot", [0, 0, 0])
        from mathutils import Euler
        bm.transform(Matrix.Translation(Vector(q["pos"])) @ Euler([math.radians(x) for x in rot], "XYZ").to_matrix().to_4x4())
        me = bpy.data.meshes.new(q["n"])
        bm.to_mesh(me)
        bm.free()
        for poly in me.polygons:
            poly.use_smooth = False
        return me
    if shape in ("cyl", "loft", "arm"):
        q["verts"] = min(int(q.get("verts", 8)), sides) if shape == "cyl" else (sides if shape == "loft" or not near else 5)
    if shape == "arm" and near:
        q["belly"] = 0.0
    if shape == "loft" and near and len(q["sec"]) > 3:
        q["sec"] = [q["sec"][0], q["sec"][len(q["sec"]) // 2], q["sec"][-1]]
    if shape == "loft" and not near and len(q["sec"]) > 3:
        q["sec"] = [q["sec"][0], q["sec"][len(q["sec"]) // 2], q["sec"][-1]]
    if shape in ("box", "limb"):
        q["bevel"] = 0.0
    if shape == "arm" and not near:
        q["belly"] = 0.0
    return _orig_build(q)


B.build_part_mesh = lowpoly_part


# ---------------------------------------------------------------- extraction

def mat_of(ob):
    nm = ob.active_material.name.split(".")[0]
    return nm[2:] if nm.startswith("m_") else nm


def mesh_tris(ob):
    """The object's triangles in the armature's rest space: [(v0, v1, v2, normal)]."""
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.normal_update()
    out = []
    for f in bm.faces:
        vs = [Vector(v.co) for v in f.verts]
        out.append((vs[0], vs[1], vs[2], Vector(f.normal)))
    bm.free()
    return out


def extent(tris):
    xs = [v[i] for t in tris for v in t[:3] for i in range(3)]
    mn = [min(v[i] for t in tris for v in t[:3]) for i in range(3)]
    mx = [max(v[i] for t in tris for v in t[:3]) for i in range(3)]
    return max(mx[i] - mn[i] for i in range(3)), mn, mx


def extract(uid, quality):
    """Build the unit; return {parts, bones, frames, acts, arm info}. parts: name, bone, mat, tris, vis_list_key."""
    _quality[0] = quality
    sc = B.reset_scene()
    arm = B.build_unit(uid)
    if B.DYN:
        print("export_fig3d: %s has %d dynamic cord(s): dropped" % (uid, len(B.DYN)))
    dyn_obs = set(o.name for d in B.DYN for o in d["objs"])
    vis_obs = {ob.name: (show, hide) for ob, show, hide in B.VIS}
    parts = []
    tag = uid + "_"
    for ob in bpy.context.scene.objects:
        if ob.type != "MESH" or ob.name in dyn_obs:
            continue
        tris = mesh_tris(ob)
        parts.append({"name": ob.name[len(tag):] if ob.name.startswith(tag) else ob.name, "obj": ob.name, "bone": ob.parent_bone,
                      "mat": mat_of(ob), "tris": tris, "dyn": ob.name in vis_obs})
    # the actions' frames
    u = B.SPEC["units"][uid]
    rows = []        # per frame: {bone: Matrix 4x4 delta}, {obj: visible}
    acts = []
    bones = [pb.name for pb in arm.pose.bones]
    for act, info in B.SPEC["actions"].items():
        if not B.action_for(act, uid):
            continue
        first = len(rows)
        for i in range(info["frames"]):
            sc.frame_set(B.ACT_START[act] + i)
            B.update_dynamic(act, i)
            bpy.context.view_layer.update()
            dg = bpy.context.evaluated_depsgraph_get()
            ev = arm.evaluated_get(dg)
            d = {}
            for pb in ev.pose.bones:
                d[pb.name] = ev.matrix_world @ pb.matrix @ pb.bone.matrix_local.inverted()
            vis = {}
            for pn in vis_obs:
                vis[pn] = not bpy.data.objects[pn].hide_render
            rows.append((d, vis))
        acts.append({"act": act, "first": first, "count": info["frames"], "fps": info["fps"], "loop": info.get("loop", 1)})
    # check the delta against an object's own evaluated matrix at the last frame (the convention of the bone-parented parts)
    dg = bpy.context.evaluated_depsgraph_get()
    worst = 0.0
    for p in parts[:40]:
        ob = bpy.data.objects[p["obj"]]
        if not ob.data.vertices:
            continue
        v = ob.data.vertices[0].co
        want = ob.evaluated_get(dg).matrix_world @ v
        got = rows[-1][0][p["bone"]] @ v
        worst = max(worst, (want - got).length)
    print("export_fig3d: %s %s: %d parts, %d frames, delta check worst %.2e m" % (uid, quality, len(parts), len(rows), worst))
    return {"parts": parts, "rows": rows, "acts": acts, "bones": bones, "vis_names": list(vis_obs.keys())}


def tri_count(parts):
    return sum(len(p["tris"]) for p in parts)


def prune(parts, near, rules):
    """near: drop parts under MIN_M and the rules' list. far: the rules' parts in order while they fit FAR_TRIS (else the biggest
    by bounding volume first)."""
    keep = []
    for p in parts:
        ext, mn, mx = extent(p["tris"])
        p["ext"] = ext
        p["vol"] = (mx[0] - mn[0] + 0.02) * (mx[1] - mn[1] + 0.02) * (mx[2] - mn[2] + 0.02)
        if p["name"].startswith(DROP_ALWAYS):
            continue
        if near and (ext < MIN_M or p["name"] in rules.get("near_drop", [])):
            continue
        keep.append(p)
    if not near:
        order = rules.get("far") or [p["name"] for p in sorted(keep, key=lambda p: -p["vol"])]
        by = {p["name"]: p for p in keep}
        out = []
        for nm in order:
            if nm in by and tri_count(out) + len(by[nm]["tris"]) <= FAR_TRIS:
                out.append(by[nm])
        return out
    return keep


def build_lod(parts, slot_of):
    v, n, c, s, k, m = [], [], [], [], [], []
    metals = B.METALS
    for p in parts:
        key = p["mat"]
        cls = CLASS.get(key, 0)
        rgb = (1.0, 1.0, 1.0) if cls else B.SPEC["materials"][key]
        sl = slot_of[p["name"]]
        mt = 1 if ("m_" + key) in metals else 0
        for t in p["tris"]:
            for vv in t[:3]:
                v.extend([round(vv.x, 4), round(vv.y, 4), round(vv.z, 4)])
                n.extend([round(t[3].x, 3), round(t[3].y, 3), round(t[3].z, 3)])
                c.extend([round(x, 3) for x in rgb])
                s.append(sl)
                k.append(cls)
                m.append(mt)
    return {"tris": len(s) // 3, "v": v, "n": n, "c": c, "s": s, "k": k, "m": m}


def mat12(M):
    return [round(M[r][c], 5) for r in range(3) for c in range(4)]


def export_unit(uid, bay, out):
    near = extract(uid, "near")
    far_src = extract(uid, "far")
    variants = [near]
    base_names = set(p["name"] for p in near["parts"])
    bay_ex = None
    if bay:
        bay_ex = extract(bay, "near")
        bay_names = set(p["name"] for p in bay_ex["parts"])
    else:
        bay_names = base_names
    # one part list: the unit's parts, plus the twin's own (the bayonet); each part's variants: 1 base, 2 bay (3 both)
    allp = {}
    order = []
    for p in near["parts"]:
        allp[p["name"]] = p
        order.append(p["name"])
    if bay_ex:
        for p in bay_ex["parts"]:
            if p["name"] not in allp:
                allp[p["name"]] = p
                order.append(p["name"])
    mask = {nm: (1 if nm in base_names else 0) | (2 if nm in bay_names else 0) for nm in order}
    # slots: a bone for every bone carrying a part; a part of its own where its visibility varies (dyn, or not in both variants)
    own = [nm for nm in order if allp[nm]["dyn"] or mask[nm] != 3 or (bay_ex and any(q["name"] == nm and q["dyn"] for q in bay_ex["parts"]))]
    bone_list = []
    for bn in near["bones"]:
        if any(allp[nm]["bone"] == bn and nm not in own for nm in order):
            bone_list.append(bn)
    slots = bone_list + ["part:" + nm for nm in own]
    slot_of = {}
    for nm in order:
        slot_of[nm] = slots.index("part:" + nm) if nm in own else slots.index(allp[nm]["bone"])
    # frames and tables
    frames = []
    acts = []
    for vi, ex in enumerate([near] + ([bay_ex] if bay_ex else [])):
        vis_by_part = {}
        for p in ex["parts"]:
            vis_by_part[p["obj"]] = p["name"]
        base = len(frames)
        for a in ex["acts"]:
            acts.append({"variant": vi, "act": a["act"], "first": base + a["first"], "count": a["count"], "fps": a["fps"], "loop": a["loop"]})
        names_here = set(p["name"] for p in ex["parts"])
        bone_of = {p["name"]: p["bone"] for p in ex["parts"]}
        for d, vis in ex["rows"]:
            row = []
            for sname in slots:
                if sname.startswith("part:"):
                    nm = sname[5:]
                    ok = nm in names_here
                    if ok:
                        obj = [p["obj"] for p in ex["parts"] if p["name"] == nm][0]
                        if obj in vis:
                            ok = vis[obj]
                    row.extend(mat12(d[bone_of[nm]]) if ok else [0.0] * 12)
                else:
                    row.extend(mat12(d[sname]))
            frames.append(row)
    # LODs: the near set (pruned) and the far set (the far-quality meshes of the same parts)
    rules = RULES.get(uid, {})
    near_parts = prune([allp[nm] for nm in order], True, rules)
    far_parts_all = {p["name"]: p for p in far_src["parts"]}
    if bay_ex:
        # the twin's own parts at far quality are not rebuilt: use the near mesh of those (they are small cones)
        for nm in order:
            far_parts_all.setdefault(nm, allp[nm])
    far_parts = prune([far_parts_all[nm] for nm in order if nm in far_parts_all], False, rules)
    lods = [build_lod(near_parts, slot_of), build_lod(far_parts, slot_of)]
    ymax = max(v for v in lods[0]["v"][2::3])
    meta = {"unit": uid, "bay": bay or "", "slots": slots, "lods": lods, "acts": acts, "frames": frames, "height": round(ymax, 3),
            "parts": [{"name": nm, "mask": mask[nm], "slot": slot_of[nm]} for nm in order]}
    os.makedirs(out, exist_ok=True)
    json.dump(meta, open(os.path.join(out, uid + ".json"), "w"), separators=(",", ":"))
    print("export_fig3d: %s: near %d triangles (%d parts), far %d (%d parts), %d slots, %d frame rows, height %.2f m" % (
        uid, lods[0]["tris"], len(near_parts), lods[1]["tris"], len(far_parts), len(slots), len(frames), ymax))
    for p in sorted(near_parts, key=lambda p: -len(p["tris"]))[:12]:
        print("   %-18s %3d tris  ext %.3f  %s" % (p["name"], len(p["tris"]), p["ext"], p["bone"]))


def export_kit(uid, bay, out):
    """A figure of the kit (fig3d_kit.py): its own meshes at three details, the rig's sampled actions with the kit's drill over them."""
    exs = [extract(uid, "far")] + ([extract(bay, "far")] if bay else [])
    builds = [K.build(uid, dd) for dd in (0, 1, 2)]
    bones = exs[0]["bones"]
    used = set(sl for b in builds for sl in b)
    own = [sl for sl in K.OWN_SLOTS.get(uid, []) if sl in used]
    slots = [bn for bn in bones if bn in used] + own
    frames = []
    acts = []
    for vi, ex in enumerate(exs):
        base = len(frames)
        for a in ex["acts"]:
            acts.append({"variant": vi, "act": a["act"], "first": base + a["first"], "count": a["count"], "fps": a["fps"], "loop": a["loop"]})
            for i in range(a["count"]):
                d = {k: m.copy() for k, m in ex["rows"][a["first"] + i][0].items()}
                extra = K.pose(uid, vi, a["act"], i, a["count"], d)
                row = []
                for sname in slots:
                    M = extra.get(sname) if sname in own else d[sname]
                    row.extend(mat12(M) if M is not None else [0.0] * 12)
                frames.append(row)
    lods = []
    for b in builds:
        v, n, c, s, k, m, x = [], [], [], [], [], [], []
        for sname in slots:
            if sname not in b:
                continue
            for p, nr, mat, sh, var in b[sname].verts():
                cls = K.CLASS.get(mat, 0)
                rgb = (1.0, 1.0, 1.0) if cls or mat in K.PAINT else K.COL[mat]
                x.append(var + (K.V_THIN if sname in own and var < K.V_THIN else 0))   # (a figure's own pieces are thin ones: weapons, reins, a flash)
                v.extend([round(x, 4) for x in p])
                n.extend([round(x, 3) for x in nr])
                c.extend([round(x * sh, 3) for x in rgb])
                s.append(slots.index(sname))
                k.append(cls)
                m.append(1 if mat in K.METAL else 0)
        lods.append({"tris": len(s) // 3, "v": v, "n": n, "c": c, "s": s, "k": k, "m": m, "x": x})
    ymax = max(lods[0]["v"][2::3])
    meta = {"unit": uid, "bay": bay or "", "slots": slots, "lods": lods, "acts": acts, "frames": frames, "height": round(ymax, 3), "kit": 1, "kind": K.KIND.get(uid, 0), "guard": K.GUARD.get(uid, 0)}
    os.makedirs(out, exist_ok=True)
    json.dump(meta, open(os.path.join(out, uid + ".json"), "w"), separators=(",", ":"))
    print("export_fig3d: %s (kit): %s triangles, %d slots, %d frame rows, height %.2f m" % (uid, " / ".join(str(l["tris"]) for l in lods), len(slots), len(frames), ymax))


def main():
    a = args()
    for uid in a["units"]:
        if uid in K.FIGURES:
            export_kit(uid, a["bay"].get(uid, K.TWIN.get(uid, "")), a["out"])
        else:
            export_unit(uid, a["bay"].get(uid, ""), a["out"])


main()
