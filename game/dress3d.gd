extends Node3D
## Dressing for the West's towns and forts in the 3D battle view (2026-11-16; docs/design/art_pipeline.md "Dressing the West's towns").
## View only: scenery the sim does not know, so nothing here may stand where it would mislead about where men can go. The models
## are the town resource's twelve small pieces (game/town3d.gd), a MultiMesh per model with the town models' material:
##   yards    one item behind about one house in three (houses only): yd_oven, yd_beds, yd_coop, yd_line or yd_trough by a hash of the
##            lot; its footprint (the model's box plus MARGIN) clear of buildings, walls, streets, roads, the plaza, fields, water, the
##            ditch, the yard plants and the other dressing; yd_fence along the back of a yard with beds or a coop
##   plaza    the plaza's centre piece in place of the well (view3d skips the kit's well when `well_replaced`): well, pz_rollo or
##            pz_cross by a hash of the town (pz_fountain only where the sim blocks its whole footprint: never so far), and up to
##            four pz_bench against the kerb inside, away from the streets
##   forts    ft_shot piles on the parade inside the ring, ft_gun on the bastions' tops (the sharpest salients, two each, on the walk
##            1.4 m behind the parapet), both hidden over rubble
## Everything is a function of the map (hashes of places: no random numbers, no clock), so every client sees the same. Off with
## Graphics Low, `--no-dress3d` / `?dress3d=0`, `force_off`, and whenever the town models are off.

const BoardView := preload("res://game/board_view.gd")
const BattleKit := preload("res://game/battlekit.gd")
const CityDraw := preload("res://game/city_draw.gd")
const Fort3D := preload("res://game/fort3d.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Plants3D := preload("res://game/plants3d.gd")
const Quality := preload("res://game/quality.gd")
const Town3D := preload("res://game/town3d.gd")

const KEYS: Array[String] = ["pz_cross", "pz_fountain", "pz_rollo", "pz_bench", "yd_oven", "yd_beds", "yd_coop", "yd_line",
	"yd_trough", "yd_fence", "ft_gun", "ft_shot"]
const YARD_MODELS: Array[String] = ["yd_oven", "yd_beds", "yd_coop", "yd_line", "yd_trough"]
const CAP := 120                  # items a town
const MARGIN := 0.5               # the footprint's margin round the model's box
const YARD_SHARE := 0.34          # about one house in three
const BAD := MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_FIELD | MapGen.V_WATER | MapGen.V_DITCH
const STREET_CLEAR := 2.0         # a street's half width plus this (the yard plants' rule)
const PLAZA_CLEAR := 1.5          # beyond the plaza's square
const PLAZA_SPLIT := [40, 70]     # well below 40, pz_rollo below 70, else pz_cross (of 100)
const FOUNTAIN_LEVEL := 3         # a fountain only in the largest towns
const BENCH_MAX := 4
const KERB := 1.1                 # the plaza's paved kerb, inside its square (the benches stand on the paving inside it)
const BENCH_STREET := 4.0         # no street enters within this of a bench
const SHOT_CLEAR_GATE := 8.0
const SHOT_CLEAR_STAIR := 3.0
const GUN_CLEAR_STAIR := 4.0
const GUN_BACK := 1.4             # behind the parapet's inner edge
const GUNS_PER_BASTION := 2
const CUL := 4.0                  # the West kit's palette (battlekit.gd W_CUL)

## A test's switch: true draws nothing.
static var force_off := false

var view
var mat: ShaderMaterial
var items: Array = []             # [model, pos (m), front (unit: where the model's -z points), kind, culture, hidden]
var counts: Dictionary = {}       # model -> instances drawn
var tris := 0                     # triangles one pass draws
var build_ms := 0.0
var _kit
var _sim
var _mmis: Dictionary = {}
var _rev := -1
var _shadows := true


static func enabled() -> bool:
	if force_off or Quality.is_low() or not Town3D.ok():
		return false
	if "--no-dress3d" in OS.get_cmdline_user_args():
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "dress3d=0":
					return false
	for k in KEYS:
		if not Town3D.has(k):
			return false
	return Town3D.has("well")


## A stable hash of integers to 0 .. 1 (the places only).
static func hf(a: int, b: int, c: int) -> float:
	return Plants3D.hf(a, b, c)


static func _hp(p: Vector2, c: int) -> float:
	return hf(int(roundf(p.x * 8.0)), int(roundf(p.y * 8.0)), c)


## The model's local point (u along its x, v along its z) as a map point: the model's -z points along `front`.
static func world_pt(pos: Vector2, front: Vector2, u: float, v: float) -> Vector2:
	return pos + Vector2(-front.y, front.x) * u - front * v


## The footprint of `model` (its box grown by `margin`) as four map points.
static func footprint(model: String, pos: Vector2, front: Vector2, margin := MARGIN) -> PackedVector2Array:
	var b := Town3D.box(model)
	var x0 := b.position.x - margin
	var x1 := b.position.x + b.size.x + margin
	var z0 := b.position.z - margin
	var z1 := b.position.z + b.size.z + margin
	return PackedVector2Array([world_pt(pos, front, x0, z0), world_pt(pos, front, x1, z0), world_pt(pos, front, x1, z1),
		world_pt(pos, front, x0, z1)])


# ---------------------------------------------------------------- the town's reads (the sim's grids, read only) ----

func _cell_ok(p: Vector2, bad: int) -> bool:
	var i := int(p.x / 4.0)
	var j := int(p.y / 4.0)
	if i < 0 or j < 0 or i >= _sim.veg_w or j >= _sim.veg_h:
		return false
	return (int(_sim.veg[j * _sim.veg_w + i]) & bad) == 0


func _open(p: Vector2) -> bool:
	var kd: int = _sim.obs_kind(int(p.x * 1024.0), int(p.y * 1024.0))
	return kd == MapGen.C_OPEN or kd == MapGen.C_RUBBLE


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	return p.distance_to(a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0))


## Sample points over a footprint (a grid a metre apart over the four corners' span, corners and edges included).
static func _samples(fp: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var a: Vector2 = fp[0]
	var u: Vector2 = fp[1] - fp[0]
	var v: Vector2 = fp[3] - fp[0]
	var nu := maxi(ceili(u.length()), 1)
	var nv := maxi(ceili(v.length()), 1)
	for i in nu + 1:
		for j in nv + 1:
			out.append(a + u * (float(i) / float(nu)) + v * (float(j) / float(nv)))
	return out


## Whether the point is inside a convex quad (a footprint), grown by `grow`.
static func _in_quad(p: Vector2, fp: PackedVector2Array, grow: float) -> bool:
	var c := (fp[0] + fp[1] + fp[2] + fp[3]) * 0.25
	var u: Vector2 = fp[1] - fp[0]
	var v: Vector2 = fp[3] - fp[0]
	var hu := u.length() * 0.5 + grow
	var hv := v.length() * 0.5 + grow
	var d := p - c
	return absf(d.dot(u.normalized())) <= hu and absf(d.dot(v.normalized())) <= hv


## Whether two footprints overlap (separating axes on their own sides).
static func _quads_hit(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for q in [a, b]:
		for s in 2:
			var ax: Vector2 = ((q[1] - q[0]) if s == 0 else (q[3] - q[0])).normalized()
			var a0 := 1e9
			var a1 := -1e9
			var b0 := 1e9
			var b1 := -1e9
			for p in a:
				a0 = minf(a0, p.dot(ax))
				a1 = maxf(a1, p.dot(ax))
			for p in b:
				b0 = minf(b0, p.dot(ax))
				b1 = maxf(b1, p.dot(ax))
			if a1 < b0 or b1 < a0:
				return false
	return true


## The map's own legality for a footprint: every sample on open ground (no building, wall or obstacle), clear of the flagged ground
## cells, the plaza's square, the streets, the yard plants and the dressing already placed.
func _legal(model: String, pos: Vector2, front: Vector2, tile: Dictionary) -> bool:
	var fp := footprint(model, pos, front)
	var smp := _samples(fp)
	for p in smp:
		if not _cell_ok(p, BAD) or not _open(p):
			return false
		if tile["plaza_r"] > 0.0:
			var pc: Vector2 = tile["plaza"]
			var r: float = tile["plaza_r"] + PLAZA_CLEAR
			if absf(p.x - pc.x) < r and absf(p.y - pc.y) < r:
				return false
	for s in tile["streets"]:
		var a := Vector2(float(s[0]), float(s[1]))
		var b := Vector2(float(s[2]), float(s[3]))
		if _seg_dist(pos, a, b) > float(s[4]) * 0.5 + STREET_CLEAR + 6.0:
			continue   # (too far for any sample of the footprint)
		for p in smp:
			if _seg_dist(p, a, b) < float(s[4]) * 0.5 + STREET_CLEAR:
				return false
	for q in tile["plants"]:
		if (q as Vector2).distance_squared_to(pos) < 64.0 and _in_quad(q, fp, 1.2):
			return false
	for it in items:
		if _quads_hit(fp, footprint(str(it[0]), it[1], it[2], 0.3)):
			return false
	return true


func _tile(k) -> Dictionary:
	var ag = k.lay.get("agora", null)
	var plaza := Vector2.ZERO
	var pr := -1.0
	if ag is Array and (ag as Array).size() >= 3:
		plaza = Vector2(float(ag[0]), float(ag[1]))
		pr = float(ag[2])
	var plants: Array = []
	if view.plants != null:
		plants = view.plants.yard_pts
	return {"streets": k.lay.get("streets", []), "plaza": plaza, "plaza_r": pr, "plants": plants}


# ------------------------------------------------------------------------------------------- the plaza ----

## The nation hook: the plaza piece of a town (`""` keeps the well). The Spanish rule (no national prefix yet in game/town3d.gd):
## a stable hash of the town, well 40 %, pz_rollo 30 %, pz_cross 30 %, and pz_fountain in the largest towns where the sim blocks its
## whole footprint. Refine here when the national sets are wired.
static func _plaza_piece(lay: Dictionary, centre: Vector2, sim) -> String:
	if int(lay.get("level", 0)) >= FOUNTAIN_LEVEL and sim != null and fountain_fits(sim, centre):
		return "pz_fountain"
	# (the cross and the column of the king's justice are a Spanish town's: a town another nation built keeps its well;
	# added at the merge, 2026-11-16, now that Town3D.nation_prefix exists)
	if Town3D.nation_prefix(lay) != "":
		return "well"
	var h := int(hf(int(centre.x), int(centre.y), 77) * 100.0)
	if h < PLAZA_SPLIT[0]:
		return "well"
	if h < PLAZA_SPLIT[1]:
		return "pz_rollo"
	return "pz_cross"


## Whether the sim blocks every cell the fountain's box covers (it would stand on ground nobody can enter).
static func fountain_fits(sim, centre: Vector2) -> bool:
	var b := Town3D.box("pz_fountain")
	var x := b.position.x
	while x <= b.position.x + b.size.x + 0.01:
		var z := b.position.z
		while z <= b.position.z + b.size.z + 0.01:
			var kd: int = sim.obs_kind(int((centre.x + x) * 1024.0), int((centre.y + z) * 1024.0))
			if kd == MapGen.C_OPEN or kd == MapGen.C_RUBBLE:
				return false
			z += 1.0
		x += 1.0
	return true


## The plaza's centre piece for a kit: the model name ("well" when it keeps the well), or "" when nothing is dressed.
static func plaza_model(k, sim) -> String:
	if not enabled() or k == null or k.lay.is_empty() or int(k.lay.get("west", 0)) == 0:
		return ""
	var ag = k.lay.get("agora", null)
	if not (ag is Array) or (ag as Array).size() < 3:
		return ""
	return _plaza_piece(k.lay, Vector2(float(ag[0]), float(ag[1])), sim)


## Whether instance `i` of the kit is the plaza's well and the dressing draws another piece there (view3d leaves it out).
static func well_replaced(k, i: int, sim) -> bool:
	if not enabled() or k == null or k.lay.is_empty() or int(k.lay.get("west", 0)) == 0:
		return false
	var ag = k.lay.get("agora", null)
	if not (ag is Array) or (ag as Array).size() < 3:
		return false
	var c := Vector2(float(ag[0]), float(ag[1]))
	if (k.i_pos[i] as Vector2).distance_to(c) > 1.0:
		return false
	var m := plaza_model(k, sim)
	return m != "" and m != "well"


func _plaza(k) -> void:
	var tl := _tile(k)
	if tl["plaza_r"] <= 0.0:
		return
	var c: Vector2 = tl["plaza"]
	var m := plaza_model(k, _sim)
	if m != "" and m != "well":
		var fr: Vector2 = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][int(hf(int(c.x), int(c.y), 78) * 4.0) & 3]
		_add(m, c, fr, "plaza", CUL)
	# Benches against the kerb, inside, one a side at most, off the streets' mouths.
	var hs: float = tl["plaza_r"]
	var nb := 0
	var order: Array = [0, 1, 2, 3]
	var rot := int(hf(int(c.x), int(c.y), 79) * 4.0) & 3
	for qi in 4:
		if nb >= BENCH_MAX or items.size() >= CAP:
			break
		var side: int = (order[qi] + rot) & 3
		var inward: Vector2 = [Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0)][side]
		var along := Vector2(-inward.y, inward.x)
		var done := false
		for step in int((hs - 4.0) / 1.25) + 1:
			var off: float = ((step + 1) / 2) * 2.5 * (1.0 if step % 2 == 1 else -1.0)
			var pos: Vector2 = c - inward * (hs - KERB - 0.4) + along * off
			if _bench_ok(pos, inward, tl, k):
				_add("pz_bench", pos, inward, "bench", CUL)
				nb += 1
				done = true
				break
		if done:
			continue


func _bench_ok(pos: Vector2, front: Vector2, tl: Dictionary, k) -> bool:
	var fp := footprint("pz_bench", pos, front, 0.3)
	for p in _samples(fp):
		if not _cell_ok(p, MapGen.V_WATER | MapGen.V_DITCH) or not _open(p):
			return false
		for s in tl["streets"]:
			if _seg_dist(p, Vector2(float(s[0]), float(s[1])), Vector2(float(s[2]), float(s[3]))) < float(s[4]) * 0.5 + BENCH_STREET:
				return false
	for i in k.i_piece.size():
		if str(preload("res://game/battlekit_atlas.gd").NAMES[k.i_piece[i]]) == "stall" and (k.i_pos[i] as Vector2).distance_to(pos) < 5.0:
			return false
	for it in items:
		if _quads_hit(fp, footprint(str(it[0]), it[1], it[2], 0.3)):
			return false
	return true


# -------------------------------------------------------------------------------------------- the yards ----

func _yards(k) -> void:
	var tl := _tile(k)
	var atlas := preload("res://game/battlekit_atlas.gd")
	for i in k.i_piece.size():
		if items.size() >= CAP:
			break
		if int(k.i_bld[i]) < 0:
			continue
		var nm := str(atlas.NAMES[k.i_piece[i]])
		if not nm.begins_with("house_"):
			continue
		var pos: Vector2 = k.i_pos[i]
		if _hp(pos, 61) >= YARD_SHARE:
			continue
		var model: String = YARD_MODELS[int(_hp(pos, 62) * float(YARD_MODELS.size())) % YARD_MODELS.size()]
		var e: Vector2 = k.i_e[i]
		var d := Vector2(e.y, -e.x)   # the rear (as the yard plants take it)
		var wall := 0.0
		while wall < 14.0 and not _open(pos + d * wall):
			wall += 0.5
		if wall < 1.0 or wall >= 14.0:
			continue
		var b := Town3D.box(model)
		var turn := int(_hp(pos, 63) * 4.0) & 3
		var front := -d
		if model != "yd_oven" and model != "yd_coop":
			front = [d, Vector2(-d.y, d.x), -d, Vector2(d.y, -d.x)][turn]
		var cul := float(view.town_palette(nm, int(k.i_cul[i]), true, pos))
		var placed := false
		var depth_front := -b.position.z if front == -d else 0.5 * maxf(b.size.x, b.size.z)
		for att in 49:
			# (the model's front edge 0.8 m from the wall and further back, sideways 0, +-1.4, +-2.8, +-4.2 each depth)
			var back := wall + 0.8 + depth_front + 0.8 * float(att / 7)
			var sd := (att % 7 + 1) / 2
			var side := 1.4 * float(sd) * (1.0 if att % 2 == 0 else -1.0)
			var p := pos + d * back + e * side
			if _legal(model, p, front, tl):
				_add(model, p, front, "yard", cul)
				placed = true
				if model == "yd_beds" or model == "yd_coop":
					_fence(p, d, e, model, front, tl, cul)
				break
		if not placed:
			continue


## One or two fence segments along the back of a yard item (across the rear direction `d`).
func _fence(p: Vector2, d: Vector2, e: Vector2, model: String, front: Vector2, tl: Dictionary, cul: float) -> void:
	var b := Town3D.box(model)
	var half := 0.5 * (b.size.z if (front == d or front == -d) else b.size.x)
	var n := 1 + (int(_hp(p, 64) * 2.0) & 1)
	var fb := Town3D.box("yd_fence")
	for q in n:
		if items.size() >= CAP:
			return
		var off := (float(q) - float(n - 1) * 0.5) * (fb.size.x + 0.2)
		var fp := p + d * (half + 0.9) + e * off
		if _legal("yd_fence", fp, d, tl):
			_add("yd_fence", fp, d, "fence", cul)


# -------------------------------------------------------------------------------------------------- forts ----

func _forts(k) -> void:
	if k.fort_marks().is_empty() or k._rings.is_empty():
		return
	var ring: PackedVector2Array = BattleKit._ring_pts(k._rings[0][0])
	var nv := ring.size()
	if nv < 3:
		return
	var t: float = float(k._rings[0][1])
	var pp := clampf(float(int(k.lay.get("pp", 2))), 1.0, 4.0)
	var gates: Array = k.lay.get("gates", [])
	var stairs: Array = []
	for f in CityDraw.stair_flights(k.lay):
		var s0: Vector2 = f[0]
		var iw: Vector2 = f[1]
		stairs.append(s0 + iw * float(f[2]))
		stairs.append(s0 + iw * float(f[4]))
	# Shot piles on the parade: edge midpoints in a hashed order, 1.5 to 3 m from the inner wall foot.
	var want := 2 + (int(hf(int(ring[0].x), int(ring[0].y), 91) * 3.0) % 3)
	var cand: Array = []
	for i in nv:
		for fr in [0.3, 0.5, 0.7]:
			cand.append([i, fr, hf(i, int(fr * 10.0), 92 + nv)])
	cand.sort_custom(func(a, b): return float(a[2]) < float(b[2]))
	var got := 0
	var shots: Array = []
	var used_edges: Array = []
	var pool: Array = cand + cand   # (twice: the first round takes one pile to a side, the second any that still fit)
	for ci in pool.size():
		var c: Array = pool[ci]
		if got >= want or items.size() >= CAP:
			break
		if ci < cand.size() and int(c[0]) in used_edges:
			continue
		var a: Vector2 = ring[int(c[0])]
		var bpt: Vector2 = ring[(int(c[0]) + 1) % nv]
		var dd := (bpt - a)
		if dd.length() < 12.0:
			continue
		dd = dd.normalized()
		var inn := Vector2(-dd.y, dd.x)   # (inward: the ring runs so that the inner side is +(-d.y, d.x))
		if not Geometry2D.is_point_in_polygon(a.lerp(bpt, float(c[1])) + inn * (t * 0.5 + 2.0), ring):
			inn = -inn
		var off := t * 0.5 + 1.5 + 1.5 * hf(int(c[0]), int(c[1] * 10.0), 93)
		var p: Vector2 = a.lerp(bpt, float(c[1])) + inn * off
		if not Geometry2D.is_point_in_polygon(p, ring):
			continue
		var ok := true
		for g in gates:
			for q in [Vector2(float(g["x"]), float(g["y"])), Vector2(float(g["ix"]), float(g["iy"]))]:
				if p.distance_to(q) < SHOT_CLEAR_GATE:
					ok = false
		for s in stairs:
			if p.distance_to(s) < SHOT_CLEAR_STAIR + 1.5:
				ok = false
		for q in shots:
			if p.distance_to(q) < 10.0:
				ok = false
		if not ok:
			continue
		var fr_v := -inn   # (its -z toward the wall)
		var fp := footprint("ft_shot", p, fr_v)
		var open := true
		for sp in _samples(fp):
			if not _open(sp) or not Geometry2D.is_point_in_polygon(sp, ring):
				open = false
				break
		if not open:
			continue
		_add("ft_shot", p, fr_v, "shot", CUL)
		shots.append(p)
		used_edges.append(int(c[0]))
		got += 1
	# Guns on the sharpest salients' tops: on the walk, GUN_BACK behind the parapet, muzzle out along each face's normal.
	var sal: Array = k._fort_salients()
	var turn_max := 0.0
	for s in sal:
		turn_max = maxf(turn_max, float(s[2]))
	for s in sal:
		if float(s[2]) < turn_max - 0.3:
			continue   # (the sharpest tips only: the bastions' and corner towers' tops)
		var vtx: Vector2 = s[4]
		var vi := -1
		for i in nv:
			if ring[i].distance_to(vtx) < 1.5:
				vi = i
		if vi < 0:
			continue
		var dr: float = float(s[3])
		var outv: Vector2 = s[1]
		var placed := 0
		if dr > 0.0:
			# A drum: its middle embrasures (the walk's polygon: BattleKit.DRUM_SIDES flats), the gun on the platform behind each.
			var sec := TAU / float(BattleKit.DRUM_SIDES)
			var ne := clampi(roundi(dr * 0.75), 4, 6)
			var a_out := atan2(outv.y, outv.x)
			for q in [ne / 2 - 1, ne / 2]:
				var ang := a_out + (float(q) - float(ne - 1) * 0.5) * sec * 2.0
				var side_i := int(floor(ang / sec))
				var mid := (float(side_i) + 0.5) * sec
				var u := Vector2(cos(mid), sin(mid))
				var gp: Vector2 = vtx + u * (dr - BattleKit.DRUM_MERLON_T - GUN_BACK)
				if _gun_ok(gp, u, stairs):
					_add("ft_gun", gp, u, "gun", CUL)
					placed += 1
		else:
			for side in 2:
				if placed >= GUNS_PER_BASTION or items.size() >= CAP:
					break
				var nb_i := (vi + nv - 1) % nv if side == 0 else (vi + 1) % nv
				var along_f := (ring[nb_i] - vtx).normalized()   # (away from the vertex along the face)
				var outn := Vector2(-along_f.y, along_f.x)       # (the face's outward normal: the side the tip looks to)
				if outn.dot(outv) < 0.0:
					outn = -outn
				var gp2: Vector2 = vtx + along_f * 4.5 + outn * (t * 0.5 - pp - GUN_BACK)
				if _gun_ok(gp2, outn, stairs):
					_add("ft_gun", gp2, outn, "gun", CUL)
					placed += 1


func _gun_ok(gp: Vector2, out: Vector2, stairs: Array) -> bool:
	for s in stairs:
		if gp.distance_to(s) < GUN_CLEAR_STAIR:
			return false
	for it in items:
		if str(it[0]) == "ft_gun" and gp.distance_to(it[1]) < 2.5:
			return false
	# (on the walk or a tower's platform, and its breech and muzzle ends on the wall too)
	for q in [0.0, 1.0, -0.9]:
		var kd: int = _sim.obs_kind(int((gp.x + out.x * q) * 1024.0), int((gp.y + out.y * q) * 1024.0))
		if kd != MapGen.C_WALK and kd != MapGen.C_TOWER:
			return false
	return true


# ------------------------------------------------------------------------------------------------ the node ----

func _add(model: String, pos: Vector2, front: Vector2, kind: String, cul: float) -> void:
	if items.size() >= CAP:
		return
	items.append([model, pos, front, kind, cul, false])


## Builds the dressing of a view; returns the node (already a child of the view) or null when nothing is dressed.
static func make(p_view) -> Node3D:
	if not enabled() or p_view.kits.is_empty() or p_view.battle == null or p_view.battle.city == null:
		return null
	var d = (preload("res://game/dress3d.gd")).new()
	p_view.add_child(d)
	if d.setup(p_view):
		return d
	d.queue_free()
	return null


func setup(p_view) -> bool:
	view = p_view
	var t0 := Time.get_ticks_usec()
	_sim = view.sim
	_kit = view.battle.city.kit
	if _kit == null or _kit.lay.is_empty() or int(_kit.lay.get("west", 0)) == 0:
		return false
	_plaza(_kit)
	_yards(_kit)
	_forts(_kit)
	if items.is_empty():
		return false
	mat = ShaderMaterial.new()
	mat.shader = Town3D.SHADER
	view.copy_params(((view.kits[0][1] as MultiMeshInstance3D).material_override as ShaderMaterial), mat)
	mat.set_shader_parameter("kit_tex", Town3D.tex)
	var fm: Vector2 = view.field_m
	var box := AABB(Vector3(-30.0, -30.0, -30.0), Vector3(fm.x + 60.0, 160.0, fm.y + 60.0))
	_shadows = view.shadows
	var sh := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for key in KEYS:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Town3D.mesh(key)
		mm.instance_count = 0
		mm.custom_aabb = box
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = sh
		mi.name = "dress3d_" + key
		add_child(mi)
		_mmis[key] = mi
		counts[key] = 0
	view.mesh_mats.append(mat)
	_write()
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return true


func _process(_dt: float) -> void:
	if _kit == null or mat == null:
		return
	if view.shadows != _shadows:
		_shadows = view.shadows
		for key in _mmis:
			(_mmis[key] as MultiMeshInstance3D).cast_shadow = \
				GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if int(_kit.ob_rev) != _rev:
		_write()


## Whether an item stands over rubble (its middle, or for a gun its muzzle too; the rubble is the sim's, read only).
func _over_rubble(it: Array) -> bool:
	var kind: String = it[3]
	if kind != "shot" and kind != "gun":
		return false
	var pos: Vector2 = it[1]
	if Fort3D._rubble_at(_sim, pos):
		return true
	if kind == "gun" and Fort3D._rubble_at(_sim, pos + (it[2] as Vector2) * 1.5):
		return true
	if kind == "shot":
		for p in footprint(str(it[0]), pos, it[2], 0.0):
			if Fort3D._rubble_at(_sim, p):
				return true
	return false


## The rows: every item not over rubble (again when the kit's rows changed).
func _write() -> void:
	_rev = int(_kit.ob_rev)
	var rows := {}
	tris = 0
	var hm := float(_kit.fort_marks().get("hm", 6.0))
	for key in KEYS:
		rows[key] = PackedFloat32Array()
	for it in items:
		it[5] = _over_rubble(it)
		if it[5]:
			continue
		var model: String = it[0]
		var pos: Vector2 = it[1]
		var f: Vector2 = it[2]
		var bx := Vector3(-f.y, 0.0, f.x)
		var bz := Vector3(-f.x, 0.0, -f.y)
		var g := BoardView.ground_m(pos * view.ppm)
		if it[3] == "gun":
			g += hm   # (on the walk, as Fort3D stands a garita)
		var rb: PackedFloat32Array = rows[model]
		rb.append_array(PackedFloat32Array([bx.x, 0.0, bz.x, pos.x, bx.y, 1.0, bz.y, g,
			bx.z, 0.0, bz.z, pos.y, float(it[4]), 0.0, 0.0, 0.0]))
		rows[model] = rb
		tris += Town3D.tris(model)
	for key in KEYS:
		var buf: PackedFloat32Array = rows[key]
		var mm: MultiMesh = (_mmis[key] as MultiMeshInstance3D).multimesh
		mm.instance_count = buf.size() / 16
		if buf.size() > 0:
			mm.buffer = buf
		counts[key] = buf.size() / 16
