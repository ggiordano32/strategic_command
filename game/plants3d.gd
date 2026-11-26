extends Node3D
## The plants of the 3D battle view as models (2026-11-16; docs/design/art_pipeline.md "Plants as models"; the owner: "I think we will
## need to add a pass to the terrain and vegetation after this, especially in towns"). Owned by game/view3d.gd; view only, nothing
## here is read by the sim or hashed. The models are the town resource's pl_* keys (game/town3d.gd, tools/battlekit/export_town.py),
## drawn by game/plant3d.gdshader: a MultiMesh per model key (TRANSFORM_3D, custom data r culture 0, g canopy fades over men, b the
## plant's shade, a its sway).
##   trees       every tree of the tree layer's data3d (same places, same count) as a model in place of its card: the species from
##               the card's kind and shade (`species`), the scale from the crown radius, the yaw and a little height from a hash
##   cover       the tree layer's cover buffer (tufts, scrub, bushes, reeds), High only
##   undergrowth ferns and tufts inside the woods, High only
##   yards       a West town's back yards: banana, young palm, coconut palm behind a house
##   maize       rows in the town's crop fields (West), High only
## Off with Graphics Low, `--no-plants3d` / `?plants3d=0`, `force_off`, or when the resource has no pl_* models: the cards stay.

const Town3D := preload("res://game/town3d.gd")
const Quality := preload("res://game/quality.gd")
const BoardView := preload("res://game/board_view.gd")
const BattleKit := preload("res://game/battlekit.gd")
const BattleLook := preload("res://game/battle_look.gd")
const MapGen := preload("res://sim/mapgen.gd")
const WoodMask := preload("res://game/wood_mask.gd")
const CityDraw := preload("res://game/city_draw.gd")
const CData := preload("res://campaign/cdata.gd")
const SHADER := preload("res://game/plant3d.gdshader")

const SCALE_LO := 0.55
const SCALE_HI := 1.6
const HEIGHT_VAR := 0.10          # +- of the height
## More trees than this: the tiers below (700 until 2026-11-25; since then every map with trees: a town of 436 trees drew their full forms
## at every zoom, 400,000 triangles a frame with the shadow, docs/design/art_pipeline.md "The scene's load (as built, 2026-11-25)").
const LIGHT_OVER := 0
## More trees than LIGHT_OVER: the trees, bushes and cover bushes draw in three tiers by the zoom (cam_size, m of ground across the screen's
## height; the camera is orthogonal, so distance means nothing): FAR the .lo2 forms (about 60 triangles) in FAR_CHUNK_M squares, MID the .lo
## forms (about 230) and NEAR the full forms in square ground chunks of CHUNK_M (each its own MultiMesh with a tight box, so what is off
## screen is culled). One tier shows at a time (a parent's `visible`), with HYST either side of a threshold.
const T1 := 44.0                  # cam_size at or below: NEAR (full forms)
const T2 := 62.0                  # cam_size above: FAR; between: MID
const HYST := 0.08
const CHUNK_M := 32.0
const FAR_CHUNK_M := 160.0        # the far tier's squares (2026-11-25)
const FAR_WHOLE_M := 180.0        # cam_size above: the far tier's one MultiMesh over the map in place of its squares
const COVER_CAP := 1900           # (the tree layer's EXTRA_CAP bounds the buffer itself)
const UNDER_CAP := 700
const UNDER_M2 := 50.0            # one fern or tuft a so many square metres of wood
const YARD_CAP := 90
const MAIZE_CAP := 5000
const MAIZE_ROW := 1.3
const MAIZE_STEP := 1.0
const MAIZE_JITTER := 0.2
const MAIZE_EMPTY := 0.12
const SHADE_VAR := 0.12
## A tree's cell code is kind + 8 * shade + 32 * rotation: the piece of the card sheet by kind and shade (tree_layer._kit_material).
const ROWS_TROPIC := [
	["palm_a", "palm_b", "broad_a", "palm_a"], ["broad_b", "palm_a", "palm_b", "broad_c"],
	["palm_a", "palm_b", "bush_a", "palm_b"], ["palm_b", "palm_a", "palm_b", "palm_a"],
	["bush_a", "bush_b", "bush_a", "bush_b"], ["bush_a", "bush_b", "bush_a", "bush_b"],
	["broad_c", "broad_c", "broad_c", "broad_c"], ["bush_a", "bush_b", "bush_a", "bush_b"]]
const ROWS_ROME := [
	["broad_a", "broad_b", "broad_c", "broad_a"], ["pine_a", "pine_b", "pine_a", "pine_b"],
	["broad_a", "bush_a", "broad_a", "bush_b"], ["pine_a", "pine_a", "pine_b", "pine_b"],
	["bush_a", "bush_b", "bush_a", "bush_b"], ["bush_a", "bush_b", "bush_a", "bush_b"],
	["broad_c", "broad_c", "broad_c", "broad_c"], ["bush_a", "bush_b", "bush_a", "bush_b"]]

static var force_off := false     # (a test's switch)

var view
var mat: ShaderMaterial
var tropic := false
var tiered := false               # more than LIGHT_OVER trees: three tiers by the zoom (low_forms and far_forms say the same)
var low_forms := false
var far_forms := false
var tier := -1                    # the tier showing: 0 far, 1 mid, 2 near (-1 when not tiered)
var build_ms := 0.0
var counts := {}                  # model key -> instances
var tris := 0                     # triangles one pass draws (tiered: with the FAR tier showing)
var tris_mid := 0                 # the same with the MID tier showing
var tris_near := 0                # the same with the NEAR tier showing, every chunk counted
var n_trees := 0
var n_cover := 0
var n_under := 0
var n_yard := 0
var n_maize := 0
var tree_info: Array = []         # per tree of data3d: [key, yaw, scale xz, scale y]
var cover_pts: Array = []         # [x, y] metres of each cover, undergrowth, yard and maize plant (a test's read)
var under_pts: Array = []
var yard_pts: Array = []
var maize_pts: Array = []
var _rows := {}                   # key -> PackedFloat32Array (16 floats an instance)
var _mmis := {}
var _tier_nodes: Array = []       # tier -> Node3D parent (0 far, 1 mid, 2 near; 3 the far tier's whole-map MultiMeshes)
var _whole := false               # the far tier shows as its whole-map MultiMeshes (past FAR_WHOLE_M)
var _chunks: Array = []           # per chunk MultiMesh: [tier, x0, z0, x1, z1, instances, triangles]
var _small_tris := 0              # the triangles of the untiered MultiMeshes (always drawn)
var _sim
var _pal := 0
var _ppm := 10.0


static func enabled() -> bool:
	if force_off or Quality.is_low():
		return false
	if "--no-plants3d" in OS.get_cmdline_user_args():
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "plants3d=0":
					return false
	return Town3D.has("pl_palm_a") and Town3D.has("pl_tuft_a") and Town3D.has("pl_oak")


## True when the map draws the West's plants (the tree layer's rule: the West pack, a West town, or --tropic).
static func is_tropic(sim) -> bool:
	var t: bool = CData.pack == "west" or "--tropic" in OS.get_cmdline_user_args()
	if sim != null and sim.map_info is Dictionary and MapGen.west_kit(sim.map_info.get("city", {})):
		t = true
	return t


## The model of a tree: its kind, shade and radius (m); `orchard` when it stands in the rows beyond the woods.
static func species(kind: int, shade: int, tropic_map: bool, pal: int, r_m: float, orchard: bool) -> String:
	var rows: Array = ROWS_TROPIC if tropic_map else ROWS_ROME
	var nm: String = rows[kind & 7][shade & 3]
	if tropic_map:
		if (nm == "palm_a" or nm == "palm_b") and r_m < 1.7:
			return "pl_palm_c"   # a sapling
		return "pl_" + nm
	match nm:
		"broad_a", "broad_c":
			if kind == 2:
				return "pl_olive"
			return "pl_oak"
		"broad_b":
			return "pl_olive" if pal == MapGen.PAL_ARID or pal == MapGen.PAL_DRY else "pl_oak"
		"pine_a":
			return "pl_pine"
		"pine_b":
			return "pl_cypress"
		"bush_a", "bush_b":
			if kind == 2 and orchard:
				return "pl_olive"   # (the olive orchards' rows)
			return "pl_" + nm
	return "pl_oak"


## Builds the trees, the cover, the undergrowth and the maize. False (and nothing built) when the models are off.
func setup(p_view) -> bool:
	view = p_view
	var t0 := Time.get_ticks_usec()
	if not enabled():
		return false
	var tl = view.battle.trees
	_sim = view.sim
	_ppm = view.ppm
	_pal = int(_sim.ter_info.get("palette", 0))
	tropic = is_tropic(_sim)
	var hi: bool = not Quality.is_low()
	var n_t := 0
	if tl != null:
		n_t = tl.data3d.size() / 16
	tiered = n_t > LIGHT_OVER
	low_forms = tiered
	far_forms = tiered
	_make_material()
	if tl != null:
		_trees(tl)
		if hi:
			_cover(tl)
	if hi:
		_undergrowth()
		_maize()
	_flush()
	if tiered:
		set_zoom(float(view.cam_size))
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return true


func _make_material() -> void:
	mat = ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("kit_tex", Town3D.tex)
	var ones := PackedVector3Array()
	for i in 8:
		ones.append(Vector3.ONE)
	mat.set_shader_parameter("stone_tint", ones)
	mat.set_shader_parameter("pal_r", PackedVector3Array(BattleKit.PAL_R))
	mat.set_shader_parameter("pal_g", PackedVector3Array(BattleKit.PAL_G))
	mat.set_shader_parameter("pal_b", PackedVector3Array(BattleKit.PAL_B))
	BattleLook.apply(mat)
	var spec: Dictionary = view.battle.wx_spec if view.battle != null and view.battle.get("wx_spec") != null else {}
	var w := float(spec.get("wind", 0.0))
	mat.set_shader_parameter("sway_k", 0.012 + 0.11 * w)
	mat.set_shader_parameter("wind_lean", w)
	var tl = view.battle.trees
	if tl != null and tl._occ_tex != null:
		mat.set_shader_parameter("occ", tl._occ_tex)
		mat.set_shader_parameter("occ_scale", Vector2(1.0 / (float(_sim.veg_w) * 4.0), 1.0 / (float(_sim.veg_h) * 4.0)))
	else:
		mat.set_shader_parameter("fade_keep", 1.0)


## A stable hash of integers to 0 .. 1 (the places only: the same plant stands in the same way at every build).
static func hf(a: int, b: int, c: int) -> float:
	var x: int = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	x = ((x ^ (x >> 13)) * 1274126177) & 0x7FFFFFFF
	x = (x ^ (x >> 16)) & 0x7FFFFFFF
	return float(x % 100000) / 100000.0


static func _hp(x: float, y: float, c: int) -> float:
	return hf(int(roundf(x * 8.0)), int(roundf(y * 8.0)), c)


## The row key of a plant: its full model (a tiered map takes the lighter forms per tier in _flush, from the same instances).
func _key(base: String, _lo_ok: bool) -> String:
	return base


## Narrow trees (a cypress is 2 m across and 11 m tall) take a wider crown radius so the scale does not make a giant of them.
const CROWN_OVERRIDE := {"pl_cypress": 1.5}
const MAX_HEIGHT := 15.0          # m: no tree is taller than this (the scale is held under it, never under SCALE_LO)


static func crown_radius(base: String) -> float:
	var bk := base.trim_suffix(".lo2").trim_suffix(".lo")
	if CROWN_OVERRIDE.has(bk):
		return float(CROWN_OVERRIDE[bk])
	var b := Town3D.box(bk)
	return maxf(maxf(b.size.x, b.size.z) * 0.5, 0.05)


## One plant: the foot at (x, z) m on the ground, its yaw, the scale in x / z and in y, the custom data (fade, shade, sway).
func _put(key: String, x: float, z: float, yaw: float, sxz: float, sy: float, fade: float, shade: float, sway: float) -> void:
	var h := BoardView.ground_m(Vector2(x, z) * _ppm)
	var c := cos(yaw)
	var s := sin(yaw)
	var buf: PackedFloat32Array = _rows.get(key, PackedFloat32Array())
	buf.append_array([c * sxz, 0.0, s * sxz, x, 0.0, sy, 0.0, h, -s * sxz, 0.0, c * sxz, z,
		0.0, fade, shade, sway])
	_rows[key] = buf


func _trees(tl) -> void:
	var src: PackedFloat32Array = tl.data3d
	n_trees = src.size() / 16
	tree_info.clear()
	for i in n_trees:
		var o := i * 16
		var x := src[o + 12] / _ppm
		var y := src[o + 13] / _ppm
		var r := src[o + 14] / _ppm
		var code := int(src[o + 15])
		var base := species(code % 8, (code / 8) % 4, tropic, _pal, r, i >= tl._n_inner)
		var key := _key(base, true)
		var sxz := clampf(r / crown_radius(base), SCALE_LO, SCALE_HI)
		sxz = maxf(minf(sxz, MAX_HEIGHT / maxf(Town3D.box(base).size.y, 1.0)), SCALE_LO)
		var yaw := _hp(x, y, 1) * TAU
		var sy := sxz * (1.0 + (_hp(x, y, 2) - 0.5) * 2.0 * HEIGHT_VAR)
		var shade := 1.0 + (_hp(x, y, 3) - 0.5) * 2.0 * SHADE_VAR
		var sway := 1.3 if base.begins_with("pl_palm") or base == "pl_cypress" else 1.0
		_put(key, x, y, yaw, sxz, sy, 1.0, shade, sway)
		tree_info.append([key, yaw, sxz, sy])


func _cover(tl) -> void:
	var src: PackedFloat32Array = tl.cover3d
	var n := mini(src.size() / 16, COVER_CAP)
	var dry := _pal == MapGen.PAL_ARID or _pal == MapGen.PAL_DRY
	cover_pts.clear()
	for i in n:
		var o := i * 16
		var x := src[o + 12] / _ppm
		var y := src[o + 13] / _ppm
		var r := src[o + 14] / _ppm
		var kind := int(src[o + 15]) % 8
		var base := ""
		var sc := 1.0
		var fade := 0.0
		match kind:
			4:
				base = "pl_tuft_a" if _hp(x, y, 11) < 0.5 else "pl_tuft_b"
				sc = clampf(r / 0.9, 0.7, 1.5)
			5:
				base = "pl_reed"
				sc = clampf(r / 0.9, 0.7, 1.6)
			_:
				if dry and _hp(x, y, 12) < 0.34:
					base = "pl_agave"
					sc = clampf(r / 0.9, 0.7, 1.5)
				else:
					base = "pl_bush_a" if _hp(x, y, 13) < 0.5 else "pl_bush_b"
					sc = clampf(r / crown_radius(base), SCALE_LO, SCALE_HI)
		var key := _key(base, base.begins_with("pl_bush"))
		_put(key, x, y, _hp(x, y, 1) * TAU, sc, sc * (1.0 + (_hp(x, y, 2) - 0.5) * 0.2), fade,
			1.0 + (_hp(x, y, 3) - 0.5) * 2.0 * SHADE_VAR, 1.2 if kind == 5 else 0.7)
		cover_pts.append(Vector2(x, y))
	n_cover = n


## Whether the 4 m cell under (x, y) m carries none of the flag bits `bad` (the sim's grid, read only).
func _cell_ok(x: float, y: float, bad: int) -> bool:
	var vw: int = _sim.veg_w
	var vh: int = _sim.veg_h
	var i := int(x / 4.0)
	var j := int(y / 4.0)
	if i < 0 or j < 0 or i >= vw or j >= vh:
		return false
	return (int(_sim.veg[j * vw + i]) & bad) == 0


func _open(x: float, y: float) -> bool:
	var k: int = _sim.obs_kind(int(x * 1024.0), int(y * 1024.0))
	return k == MapGen.C_OPEN or k == MapGen.C_RUBBLE


func _undergrowth() -> void:
	under_pts.clear()
	n_under = 0
	var wm = WoodMask.for_sim(_sim)
	if wm == null or not wm.any_wood:
		return
	var vw: int = _sim.veg_w
	var vh: int = _sim.veg_h
	var bad: int = MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_FIELD | MapGen.V_WATER | MapGen.V_DITCH | MapGen.V_URBAN
	var cand: Array = []
	var per_cell := 16.0 / UNDER_M2
	for j in vh:
		for i in vw:
			var b := int(_sim.veg[j * vw + i])
			if (b & MapGen.V_DENS) == 0 or (b & bad) != 0:
				continue
			if hf(i, j, 21) >= per_cell:
				continue
			var x := i * 4.0 + hf(i, j, 22) * 4.0
			var y := j * 4.0 + hf(i, j, 23) * 4.0
			if wm.at(x, y) <= 0.5 or not _cell_ok(x, y, bad) or not _open(x, y):
				continue
			cand.append([x, y, i, j])
	var keep := 1.0 if cand.size() <= UNDER_CAP else float(UNDER_CAP) / float(cand.size())
	for c in cand:
		if n_under >= UNDER_CAP:
			break
		var x: float = c[0]
		var y: float = c[1]
		if keep < 1.0 and hf(int(c[2]), int(c[3]), 24) >= keep:
			continue
		var base := "pl_fern" if _hp(x, y, 25) < 0.6 else "pl_tuft_b"
		var sc := 0.8 + 0.5 * _hp(x, y, 26)
		_put(base, x, y, _hp(x, y, 1) * TAU, sc, sc, 0.0, 1.0 + (_hp(x, y, 3) - 0.5) * 2.0 * SHADE_VAR, 0.6)
		under_pts.append(Vector2(x, y))
		n_under += 1


## The yards: banana, young palm and coconut palm 1.5 to 3 m behind the houses of a West town (call after the kit is built).
func add_yards(k) -> void:
	yard_pts.clear()
	n_yard = 0
	if mat == null or k == null or k.lay.is_empty() or int(k.lay.get("west", 0)) == 0:
		return
	var bad: int = MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_FIELD | MapGen.V_WATER | MapGen.V_DITCH
	var streets: Array = k.lay.get("streets", [])
	var ag = k.lay.get("agora", null)
	var agr := Vector3(0.0, 0.0, -1.0)   # the plaza: a circle (x, y, radius)
	if ag is Array and (ag as Array).size() >= 3:
		agr = Vector3(float(ag[0]), float(ag[1]), float(ag[2]) + 3.0)
	for i in k.i_piece.size():
		if n_yard >= YARD_CAP:
			break
		if int(k.i_bld[i]) < 0:
			continue
		var nm: String = _piece_name(k, i)
		if not nm.begins_with("house_") and nm != "hut_thatch":
			continue
		var pos: Vector2 = k.i_pos[i]
		var want: Array = []
		var ha := _hp(pos.x, pos.y, 31)
		if ha < 0.25:
			want.append("pl_banana" if _hp(pos.x, pos.y, 32) < 0.55 else "pl_palm_c")
		if _hp(pos.x, pos.y, 33) < 0.10:
			want.append("pl_palm_b")
		if want.is_empty():
			continue
		var e: Vector2 = k.i_e[i]
		var d := Vector2(e.y, -e.x)    # the rear: opposite the front (the door side; found in the shots, the frame turns it from the model's -z)
		# The rear wall: march from the footprint's middle along the rear until the obstacle grid is open ground again.
		var wall := 0.0
		while wall < 14.0 and not _open(pos.x + d.x * wall, pos.y + d.y * wall):
			wall += 0.5
		if wall < 1.0 or wall >= 14.0:
			continue
		for ki in want.size():
			var placed := false
			for att in 10:
				var back := wall + 2.2 + 0.8 * _hp(pos.x, pos.y, 40 + ki * 7 + att)
				var side := (_hp(pos.x, pos.y, 50 + ki * 7 + att) - 0.5) * 5.0
				var p := pos + d * back + e * side
				if not _yard_ok(p, bad, streets, agr):
					continue
				var tooclose := false
				for q in yard_pts:
					if (q as Vector2).distance_to(p) < 3.0:
						tooclose = true
						break
				if tooclose:
					continue
				var base: String = want[ki]
				var sc := 0.9 + 0.3 * _hp(p.x, p.y, 4)
				if base == "pl_palm_b":
					sc = 0.7 + 0.25 * _hp(p.x, p.y, 4)
				_put(_key(base, true), p.x, p.y, _hp(p.x, p.y, 1) * TAU, sc, sc, 0.0, 1.0 + (_hp(p.x, p.y, 3) - 0.5) * 2.0 * SHADE_VAR,
					1.3 if base != "pl_banana" else 1.0)
				yard_pts.append(p)
				n_yard += 1
				placed = true
				break
			if not placed:
				continue
	_flush()


## A kit instance's piece name.
func _piece_name(k, i: int) -> String:
	return str(preload("res://game/battlekit_atlas.gd").NAMES[k.i_piece[i]])


func _yard_ok(p: Vector2, bad: int, streets: Array, agr: Vector3) -> bool:
	if not _cell_ok(p.x, p.y, bad):
		return false
	if agr.z > 0.0 and p.distance_to(Vector2(agr.x, agr.y)) < agr.z:
		return false
	# Not within 2 m of a wall or another building (the obstacle grid), nor on a street's width.
	if not _open(p.x, p.y):
		return false
	for q in 8:
		var a := TAU * q / 8.0
		if not _open(p.x + cos(a) * 2.0, p.y + sin(a) * 2.0):
			return false
	for s in streets:
		var w := float(s[4]) * 0.5 + 2.0
		if _seg_dist(p, Vector2(float(s[0]), float(s[1])), Vector2(float(s[2]), float(s[3]))) < w:
			return false
	return true


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.0001:
		return p.distance_to(a)
	return p.distance_to(a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0))


func _maize() -> void:
	maize_pts.clear()
	n_maize = 0
	if not tropic or _sim.city_on == 0:
		return
	var plan: Dictionary = CityDraw.plan_surround(_sim)
	var fields: Array = plan.get("fields", [])
	var bad: int = MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_WATER | MapGen.V_DITCH | MapGen.V_URBAN
	var cand: Array = []   # [x, y, field]
	var fi := 0
	for f in fields:
		fi += 1
		var fa: Array = f
		if int(fa[5]) != 1:
			continue
		var w: float = fa[2]
		var h: float = fa[3]
		var rot := float(fa[4])
		if h > w:
			rot += PI * 0.5
			var sw := w
			w = h
			h = sw
		var u := Vector2(cos(rot), sin(rot))
		var v := Vector2(-u.y, u.x)
		var ctr := Vector2(float(fa[0]), float(fa[1]))
		var iw := w - 3.0     # (the hedge's blobs round the edge)
		var ih := h - 3.0
		var ri := 0
		var vy := -ih * 0.5
		while vy <= ih * 0.5:
			var ux := -iw * 0.5
			var ci := 0
			while ux <= iw * 0.5:
				var jx := (hf(fi, ri, ci * 3 + 61) - 0.5) * 2.0 * MAIZE_JITTER
				var jy := (hf(fi, ri, ci * 3 + 62) - 0.5) * 2.0 * MAIZE_JITTER
				if hf(fi, ri, ci * 3 + 63) >= MAIZE_EMPTY:
					var p := ctr + u * (ux + jx) + v * (vy + jy)
					if _cell_ok(p.x, p.y, bad) and _open(p.x, p.y):
						cand.append([p.x, p.y, fi * 1000 + ri])
				ux += MAIZE_STEP
				ci += 1
			vy += MAIZE_ROW
			ri += 1
	var keep := 1.0 if cand.size() <= MAIZE_CAP else float(MAIZE_CAP) / float(cand.size())
	var acc := 0.0
	for c in cand:
		if n_maize >= MAIZE_CAP:
			break
		if keep < 1.0:
			acc += keep
			if acc < 1.0:
				continue
			acc -= 1.0
		var x: float = c[0]
		var y: float = c[1]
		var sc := 0.85 + 0.3 * _hp(x, y, 5)
		_put("pl_maize", x, y, _hp(x, y, 1) * TAU, sc, sc, 0.0, 1.0 + (_hp(x, y, 3) - 0.5) * 2.0 * SHADE_VAR, 0.8)
		maize_pts.append(Vector2(x, y))
		n_maize += 1


## Whether a row key draws in tiers: a tiered map's tree or bush with both light forms.
func _tier_key(key: String) -> bool:
	return tiered and Town3D.has(key + ".lo") and Town3D.has(key + ".lo2")


## The rows into MultiMeshes (one per key; an existing one is rewritten; a tiered map's trees and bushes into the tiers' chunks).
func _flush() -> void:
	var fm: Vector2 = view.field_m
	var aabb := AABB(Vector3(-40.0, view.ground_lo - 10.0, -40.0), Vector3(fm.x + 80.0, view.ground_hi - view.ground_lo + 40.0, fm.y + 80.0))
	counts.clear()
	tris = 0
	tris_mid = 0
	tris_near = 0
	_small_tris = 0
	_chunks.clear()
	if tiered and _tier_nodes.is_empty():
		for t in 4:
			var nd := Node3D.new()
			nd.name = ["plants_far", "plants_mid", "plants_near", "plants_far_whole"][t]
			nd.visible = false
			add_child(nd)
			_tier_nodes.append(nd)
	for t in _tier_nodes:
		for c in (t as Node3D).get_children():
			(t as Node3D).remove_child(c)
			c.free()
	for key in _rows:
		var buf: PackedFloat32Array = _rows[key]
		var n := buf.size() / 16
		counts[key] = n
		if _tier_key(key):
			_flush_tiers(key, buf)
			continue
		var mi: MultiMeshInstance3D = _mmis.get(key)
		if mi == null:
			mi = _new_mmi(key, key, aabb)
			add_child(mi)
			_mmis[key] = mi
		mi.multimesh.instance_count = n
		mi.multimesh.buffer = buf
		var tt := n * Town3D.tris(key)
		tris += tt
		tris_mid += tt
		tris_near += tt
		_small_tris += tt


func _new_mmi(key: String, mesh_key: String, aabb: AABB) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = Town3D.mesh(mesh_key)
	mm.custom_aabb = aabb
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	var small: bool = key.begins_with("pl_tuft") or key == "pl_fern" or key == "pl_reed" or key == "pl_maize" or key == "pl_agave"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if small else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.name = "plants3d_" + key
	mi.set_meta("key", key)
	return mi


## One tree or bush key into the three tiers: the far forms as one MultiMesh over the map, the mid and full forms in ground chunks. The
## instances are sorted once by chunk (the same data in every tier).
func _flush_tiers(key: String, buf: PackedFloat32Array) -> void:
	var n := buf.size() / 16
	var forms := [key + ".lo2", key + ".lo", key]
	var shadow_pad := 1.5
	var b := Town3D.box(key)
	var half := maxf(b.size.x, b.size.z) * 0.5
	var ylo: float = view.ground_lo - 2.0
	for t in 3:
		var mk: String = forms[t]
		var tt: int = n * Town3D.tris(mk)
		if t == 0:
			tris += tt
		elif t == 1:
			tris_mid += tt
		else:
			tris_near += tt
		# (the far tier in FAR_CHUNK_M squares since 2026-11-25: one MultiMesh over the map drew every far tree at every zoom; the mid and
		# near tiers in CHUNK_M squares; the instances sorted by square, the same data in every tier)
		if t == 0:
			# (and the whole map's one MultiMesh, shown past FAR_WHOLE_M where every square is in view anyway: one draw, not one a square)
			var mw := _new_mmi(key, mk, AABB(Vector3(-40.0, view.ground_lo - 10.0, -40.0), Vector3(view.field_m.x + 80.0, view.ground_hi - view.ground_lo + 40.0, view.field_m.y + 80.0)))
			mw.multimesh.instance_count = n
			mw.multimesh.buffer = buf
			(_tier_nodes[3] as Node3D).add_child(mw)
		var sq: Array = _sorted(buf, n, FAR_CHUNK_M if t == 0 else CHUNK_M)
		var sorted: PackedFloat32Array = sq[0]
		var cnt: PackedInt32Array = sq[1]
		for c in cnt.size() - 1:
			var a := cnt[c]
			var e := cnt[c + 1]
			if e == a:
				continue
			var x0 := 1e9
			var z0 := 1e9
			var x1 := -1e9
			var z1 := -1e9
			var smax := 0.0
			var symax := 0.0
			for i in range(a, e):
				var x := sorted[i * 16 + 3]
				var z := sorted[i * 16 + 11]
				smax = maxf(smax, Vector2(sorted[i * 16], sorted[i * 16 + 2]).length_squared())
				symax = maxf(symax, sorted[i * 16 + 5])
				x0 = minf(x0, x)
				x1 = maxf(x1, x)
				z0 = minf(z0, z)
				z1 = maxf(z1, z)
			var pad := half * sqrt(smax) + shadow_pad   # (the largest crown of the chunk, and the sway)
			var yhi: float = view.ground_hi + maxf(b.size.y * symax, 2.0) + shadow_pad
			x0 -= pad
			z0 -= pad
			x1 += pad
			z1 += pad
			var mi := _new_mmi(key, mk, AABB(Vector3(x0, ylo, z0), Vector3(x1 - x0, yhi - ylo, z1 - z0)))
			mi.multimesh.instance_count = e - a
			mi.multimesh.buffer = sorted.slice(a * 16, e * 16)
			mi.name = "plants3d_%s_%d_%d" % [key, t, c]
			(_tier_nodes[t] as Node3D).add_child(mi)
			_chunks.append([t, x0, z0, x1, z1, e - a, (e - a) * Town3D.tris(mk)])


## The instances sorted by ground square of `size` metres: [the sorted copy, the squares' starts (one more than the squares)].
func _sorted(buf: PackedFloat32Array, n: int, size: float) -> Array:
	var fm: Vector2 = view.field_m
	var ncx := maxi(int(ceilf(fm.x / size)) + 1, 1)
	var ncz := maxi(int(ceilf(fm.y / size)) + 1, 1)
	var cid := PackedInt32Array()
	cid.resize(n)
	var cnt := PackedInt32Array()
	cnt.resize(ncx * ncz + 1)
	for i in n:
		var cx := clampi(int(buf[i * 16 + 3] / size), 0, ncx - 1)
		var cz := clampi(int(buf[i * 16 + 11] / size), 0, ncz - 1)
		var c := cz * ncx + cx
		cid[i] = c
		cnt[c + 1] += 1
	for c in ncx * ncz:
		cnt[c + 1] += cnt[c]
	var fill := cnt.duplicate()
	var sorted := PackedFloat32Array()
	sorted.resize(n * 16)
	for i in n:
		var d := fill[cid[i]]
		fill[cid[i]] = d + 1
		var o := i * 16
		var q := d * 16
		for k in 16:
			sorted[q + k] = buf[o + k]
	return [sorted, cnt]


## The camera's zoom (view3d.sync_camera: cam_size, m of ground across the screen's height): shows the tier it falls in. Does nothing
## when the tier does not change, or when the map is not tiered.
func set_zoom(cam_size: float) -> void:
	if not tiered or _tier_nodes.size() < 4:
		return
	var t := tier
	if t < 0:
		t = 0 if cam_size > T2 else (1 if cam_size > T1 else 2)
	else:
		if t == 0 and cam_size < T2 * (1.0 - HYST):
			t = 1
		elif t == 2 and cam_size > T1 * (1.0 + HYST):
			t = 1
		if t == 1:
			if cam_size > T2 * (1.0 + HYST):
				t = 0
			elif cam_size < T1 * (1.0 - HYST):
				t = 2
	var whole := t == 0 and cam_size > FAR_WHOLE_M
	if t == tier and whole == _whole:
		return
	tier = t
	_whole = whole
	for i in 3:
		(_tier_nodes[i] as Node3D).visible = (i == t) and not whole
	(_tier_nodes[3] as Node3D).visible = whole


## The triangles one pass draws of the showing tier in the ground rectangle `r` (m), plus the untiered MultiMeshes (always drawn whole):
## a chunk counts when its box meets the rectangle (a debug read: the test and the shot script).
func visible_tris(r: Rect2) -> int:
	if not tiered:
		return tris
	var n := _small_tris
	if _whole:
		return n + tris
	for c in _chunks:
		if int(c[0]) == tier and r.intersects(Rect2(float(c[1]), float(c[2]), float(c[3]) - float(c[1]), float(c[4]) - float(c[2]))):
			n += int(c[6])
	return n


func total() -> int:
	var n := 0
	for k in counts:
		n += int(counts[k])
	return n
