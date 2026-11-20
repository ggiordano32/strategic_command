extends Node3D
## The fortified camp's dressing in the 3D battle view (docs/design/art_pipeline.md "The fortified camp (as built, 2026-11-13)").
## View only: it reads the sim's field works (the rampart sections, BattleSim q_*), the units' boxes and the map, and draws the
## pieces of assets/battlekit_ob/camp3d.res (tools/battlekit/export_camp.py) by the defending army's theme:
## - a breastwork module (work_*) along every rampart section, the enemy side out, scaled along the section to fill it, on the
##   board's ground; a section burnt down shows work_burnt (the sim's q_state, checked every frame);
## - a gate post (gate_*) each side of every opening between the sections of a face, its fire toward the opening;
## - the openings framed (lights, the standard, on High a guard group; `_gate_dress`), a ring scatter and a lane of lights;
## - the free ground: tents in rows along the faces (doors to the middle), fires in front of their doors, the big tent and the
##   standard at the rear, lights along the lanes through the openings, the army's gear beside the tents.
## The layout is a pure function of the sim's start (its seed, the rampart sections, the units' boxes, the map's water and
## obstacles), made once with its own RandomNumberGenerator seeded from the sim's seed: never the sim's RNG, never the clock, so
## both co-op peers and a replay see the same camp. Nothing stands in an opening's lane (LANE_HALF each side of a line from the
## opening to the camp's middle), within BOX_PAD of a unit's start box, on water, an obstacle or a ditch. A tent men have walked
## onto drops flat while they stand on it (a coarse count, four times a second). Fires go out in rain (uniform `fire`), glow more in
## dim weather; on High two of the flash pool's lights stand at the gates' fires. One MultiMesh per piece kind; on Low only the
## works, the gates, the big tent, the standard and every other tent.
## Nothing here is in the sim's hash or snapshot.

const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const Quality := preload("res://game/quality.gd")
const CData := preload("res://campaign/cdata.gd")
const MapGen := preload("res://sim/mapgen.gd")
const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const Ditch3D := preload("res://game/ditch3d.gd")

const MODELS_PATH := "res://assets/battlekit_ob/camp3d.res"
const TEX_PATH := "res://assets/battlekit_ob/camp3d_albedo.png"
const SHADER_PATH := "res://game/camp3d.gdshader"

const M := 1024.0
## One scale for every piece (the kit's houses and the men's drawn size, shots 2026-11-13).
const CAMP_SCALE_DEFAULT := 1.4
## The breastwork's origin stands this far beyond the rampart's centre line (the footprint is 4 m deep: the outer edge is 2 m).
const WORK_OFF_DEFAULT := 1.0
const RIM := 3.0            # free ground starts this far inside the rampart's line (m)
const BOX_PAD := 2.0        # ... and this far from a unit's start box
const LANE_HALF := 5.0      # half the lane through an opening (the gap is 10 m)
const FLAT_Y := 0.05        # a piece men stand on drops to this height scale
const OCC_MEN := 3.0        # men on a footprint that drop it ...
const OCC_BACK := 1.5       # ... and let it up again
const OCC_MS := 250
const LANE_STRAIGHT := 12.0   # the lane runs straight in from its opening this far (m) before it bends to the middle
const LIGHT_RESERVE := 2    # lights of the flash pool the gates' fires keep (High)

static var _done := false
static var _src: ArrayMesh = null
static var _tex: Texture2D = null
static var _info: Dictionary = {}
static var _themes: Dictionary = {}
static var _factions: Dictionary = {}
static var _cache: Dictionary = {}

var view
## The sim the view reads now (a co-op joiner's session rebinds it after the build).
var sim:
	get:
		return view.sim if view != null and is_instance_valid(view) else null
var work_off := WORK_OFF_DEFAULT
var CAMP_SCALE := CAMP_SCALE_DEFAULT
var theme_key := ""
var theme: Dictionary = {}
var faction_col := Color(0.8, 0.2, 0.2)
var side := 0
var low := false
var rect := Rect2()                   # the rampart's line (m)
var centre := Vector2.ZERO
var secs: Array = []                  # per rampart section: {q, c, f, a, len, face}
var faces: Array = []                 # per face (same direction and line): {f, a, base, t0, t1, secs}
var gaps: Array = []                  # per opening: {mid, f, a, w, sa, sb, ta, tb}
var boxes: Array = []                 # the units' start boxes (m): Rect2
var items: Array = []                 # {piece, xf, kind, r, occ, sec}
var mmis: Dictionary = {}             # piece -> MultiMeshInstance3D
var lists: Dictionary = {}            # piece -> Array of item indices
var mat: ShaderMaterial
var ditch: Node3D                     # the camp's dug ditch (game/ditch3d.gd), drawn here while the flat layer gives its ditch up
var fire_on := true
var lights: Array = []
var _rng := RandomNumberGenerator.new()
var _sig := -1
var _burnt: Array = []                # per section: drawn burnt
var _work_n := 0
var _occ_t := 0
var _down := {}
var smoke_pts := PackedVector3Array()   # over the fire pits and spits
var _ready_ok := false
var aabb := AABB()
## For the tests: the counts of what was laid, per piece.
var counts: Dictionary = {}
var rebuilds := 0
## False lays the camp as before the gate-dressing pass (the test's budget reference; `--camp-nofill`).
var fill := true
var _gd := false                      # laying the gate dressing (its items carry "gd": the test checks their lane clearance)


static func models_ok() -> bool:
	if not _done:
		_done = true
		if "--no-camp-models" in OS.get_cmdline_user_args():
			return false
		if ResourceLoader.exists(MODELS_PATH) and ResourceLoader.exists(TEX_PATH):
			_src = load(MODELS_PATH) as ArrayMesh
			_tex = load(TEX_PATH) as Texture2D
			if _src != null and _tex != null and _src.has_meta("models") and _src.has_meta("themes"):
				_info = _src.get_meta("models")
				_themes = _src.get_meta("themes")
				_factions = _src.get_meta("factions")
	return not _info.is_empty()


static func has_piece(k: String) -> bool:
	return models_ok() and _info.has(k)


## The piece's own one-surface mesh (cut out of the source once).
static func piece_mesh(k: String) -> ArrayMesh:
	if _cache.has(k):
		return _cache[k]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _src.surface_get_arrays(int((_info[k] as Array)[0])))
	_cache[k] = am
	return am


static func themes() -> Array:
	models_ok()
	var out := _themes.keys()
	out.sort()
	return out


## A piece's bounds [x0, y0, z0, x1, y1, z1] (m, the unscaled mesh).
static func bounds(k: String) -> Array:
	return (_info[k] as Array)[2]


## Ground height (the 3D y) at a map point in metres.
func _gh(p: Vector2) -> float:
	return BoardView.ground_m(p * view.ppm) if BoardView.oblique else 0.0


func _v3(p: Vector2, h := 0.0) -> Vector3:
	return Vector3(p.x, _gh(p) + h, p.y)


## The unit vector of a facing angle (1024 = a turn), the axis ones exact.
static func _dir(ang: int) -> Vector2:
	var a := float(ang & 1023) * TAU / 1024.0
	return Vector2(snappedf(cos(a), 0.001), snappedf(sin(a), 0.001))


# ------------------------------------------------------------------------------------------------------------- setup

## Build the camp for `p_view` (the 3D view); false (and nothing built) when the battle has no camp or the models are missing.
## `theme_over` forces a theme and `low_over` 0 / 1 the graphics level (tests, shots).
func setup(p_view, theme_over := "", low_over := -1) -> bool:
	view = p_view
	if not models_ok() or sim == null or sim.fw_on == 0 or sim.city_on != 0:
		return false
	low = Quality.is_low() if low_over < 0 else low_over == 1
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--camp-scale="):
			CAMP_SCALE = float(str(a).get_slice("=", 1))
		elif str(a).begins_with("--camp-off="):
			work_off = float(str(a).get_slice("=", 1))
	fill = not ("--camp-nofill" in OS.get_cmdline_user_args())
	_collect()
	if secs.is_empty():
		return false
	_pick_theme(theme_over)
	if theme.is_empty():
		return false
	_geometry()
	_rng.seed = (int(sim.seed_value) * 2654435761 + 0x5CA3F) & 0x7FFFFFFF
	_layout()
	_build()
	_gate_doors()
	_weather()
	_hide_flat(true)
	_build_ditch()
	_ready_ok = true
	print("camp3d: %s theme, %d pieces of %d kinds (%d sections, %d openings, rampart %s, %s)" % [theme_key, items.size(), mmis.size(), secs.size(), gaps.size(), str(rect), "low" if low else "high"])
	return true


func _exit_tree() -> void:
	_hide_flat(false)


## Rampart sections from the sim, in its order.
func _collect() -> void:
	secs.clear()
	for q in sim.n_eq:
		if sim.q_kind[q] != BattleSim.EQ_RAMPART or sim.q_state[q] == BattleSim.Q_STOWED:
			continue
		var f := _dir(sim.q_face[q])
		var a := Vector2(-f.y, f.x)
		var c := Vector2(sim.q_x[q], sim.q_y[q]) / M
		secs.append({"q": q, "c": c, "f": f, "a": a, "len": float(sim.q_len[q]) / M, "t": c.dot(a)})
		side = sim.q_side[q]


## The defending army's theme: the faction with most men on the camp's side (the unit's campaign faction, else the soldier layer's
## palette row), by the pack's default when none is known.
func _pick_theme(over: String) -> void:
	var votes := {}
	var battle = view.battle
	var uf: Array = battle.unit_faction if battle != null else []
	var rows: PackedInt32Array = battle.soldiers._pal_rows if battle != null and battle.soldiers != null else PackedInt32Array()
	var best_key := ""
	var best_f := -1
	var best_n := 0
	for u in sim.n_units:
		if (sim.u_side[u] & 1) != (side & 1) or sim.u_alive[u] <= 0 or sim.u_state[u] >= BattleSim.U_DESTROYED:
			continue
		var f := int(uf[u]) if u < uf.size() else -1
		var key := ""
		if f >= 0 and f < CData.FACTIONS.size():
			key = str(CData.FACTIONS[f]["key"])
		elif u < rows.size() and rows[u] >= 0 and rows[u] < SpriteAtlas.PALETTE_KEYS.size():
			key = str(SpriteAtlas.PALETTE_KEYS[rows[u]])
		if key == "" or not _factions.has(key):
			continue
		votes[key] = int(votes.get(key, 0)) + int(sim.u_alive[u])
		if int(votes[key]) > best_n:
			best_n = int(votes[key])
			best_key = key
			best_f = f
	var tk := over
	if tk == "":
		tk = str(_factions[best_key]) if best_key != "" else ("euro" if CData.pack == "west" else "rome")
	if not _themes.has(tk):
		return
	theme_key = tk
	theme = _themes[tk]
	if best_f >= 0:
		faction_col = CData.faction_color(best_f)
	elif best_key != "":
		faction_col = SpriteAtlas.PALETTES[SpriteAtlas.PALETTE_KEYS.find(best_key)][0]
	else:
		faction_col = Color(0.35, 0.6, 1.0) if (side & 1) == 0 else Color(1.0, 0.36, 0.28)


## Faces, openings, the rampart's rectangle and the units' start boxes.
func _geometry() -> void:
	faces.clear()
	gaps.clear()
	boxes.clear()
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for i in secs.size():
		var s: Dictionary = secs[i]
		var f: Vector2 = s["f"]
		var a: Vector2 = s["a"]
		var c: Vector2 = s["c"]
		for e in [-0.5, 0.5]:
			var p: Vector2 = c + a * (float(s["len"]) * e)
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
		var line := c.y if f.y != 0.0 else c.x
		var fc = null
		for g in faces:
			if (g["f"] as Vector2) == f and absf(float(g["line"]) - line) < 0.5:
				fc = g
				break
		if fc == null:
			fc = {"f": f, "a": a, "line": line, "base": c - a * float(s["t"]), "t0": 1e9, "t1": -1e9, "secs": []}
			faces.append(fc)
		fc["t0"] = minf(fc["t0"], float(s["t"]) - float(s["len"]) * 0.5)
		fc["t1"] = maxf(fc["t1"], float(s["t"]) + float(s["len"]) * 0.5)
		(fc["secs"] as Array).append(i)
	rect = Rect2(lo, hi - lo)
	centre = rect.get_center()
	for g in faces:
		var lst: Array = g["secs"]
		lst.sort_custom(func(x, y): return float(secs[x]["t"]) < float(secs[y]["t"]))
		for k in lst.size() - 1:
			var sa: Dictionary = secs[lst[k]]
			var sb: Dictionary = secs[lst[k + 1]]
			var ta: float = float(sa["t"]) + float(sa["len"]) * 0.5
			var tb: float = float(sb["t"]) - float(sb["len"]) * 0.5
			if tb - ta < 1.0:
				continue
			var base: Vector2 = g["base"]
			var a2: Vector2 = g["a"]
			gaps.append({"mid": base + a2 * ((ta + tb) * 0.5), "f": g["f"], "a": a2, "w": tb - ta, "sa": lst[k], "sb": lst[k + 1],
				"ta": ta, "tb": tb, "base": base})
	for u in sim.n_units:
		if sim.u_state[u] >= BattleSim.U_DESTROYED or sim.u_alive[u] <= 0:
			continue
		var b := Rect2(Vector2(sim.u_minx[u], sim.u_miny[u]) / M, Vector2(sim.u_maxx[u] - sim.u_minx[u], sim.u_maxy[u] - sim.u_miny[u]) / M)
		if b.intersects(rect.grow(BOX_PAD + 6.0)):
			boxes.append(b)
	aabb = AABB(Vector3(rect.position.x - 8.0, view.ground_lo - 3.0, rect.position.y - 8.0),
		Vector3(rect.size.x + 16.0, view.ground_hi - view.ground_lo + 14.0, rect.size.y + 16.0))


# ------------------------------------------------------------------------------------------------------------ layout

## True when a disc of radius r at p (m) is clear: inside the rampart with the rim, off the units' boxes, out of the lanes, off
## water, obstacles and ditches, and off the pieces laid.
func is_free(p: Vector2, r: float, laid := true) -> bool:
	if not rect.grow(-(RIM + r)).has_point(p):
		return false
	for b in boxes:
		var br: Rect2 = (b as Rect2).grow(BOX_PAD + r)
		if br.has_point(p):
			return false
	for g in gaps:
		if lane_dist(p, g) < LANE_HALF + r:
			return false
	if not _ground_ok(p):
		return false
	for e in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		if not _ground_ok(p + e * 0.7):
			return false
	if laid:
		for it in items:
			if (it["p"] as Vector2).distance_to(p) < float(it["r"]) + r + 0.4:
				return false
	return true


## The distance from p to an opening's lane: straight in from the opening for LANE_STRAIGHT m (men file through, the dressing pass), then
## on toward the camp's middle (before the dressing pass the lane was the one line to the middle).
func lane_dist(p: Vector2, g: Dictionary) -> float:
	var mid: Vector2 = g["mid"]
	if not fill:
		return _seg_dist(p, mid, centre)
	var inward: Vector2 = -(g["f"] as Vector2)
	var knee := mid + inward * LANE_STRAIGHT
	return minf(_seg_dist(p, mid, knee), _seg_dist(p, knee, centre))


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _ground_ok(p: Vector2) -> bool:
	var x := int(p.x * M)
	var y := int(p.y * M)
	var nav: int = sim.nav_at(x, y)
	if nav == 0 or (nav & (MapGen.NAV_WALL | MapGen.NAV_DITCH | BattleSim.NAV_WATER)) != 0:
		return false
	if sim.river_at(x, y) != MapGen.R_LAND:
		return false
	return true


## A piece's footprint radius (m, scaled).
func _radius(k: String) -> float:
	var b: Array = bounds(k)
	return maxf(float(b[3]) - float(b[0]), float(b[5]) - float(b[2])) * 0.5 * CAMP_SCALE


## The transform of a piece standing at p (m), its x toward `dir`, on the ground (the lowest of five points under its footprint).
func _stand(k: String, p: Vector2, dir: Vector2, sc := 1.0) -> Transform3D:
	var r := _radius(k) * 0.7
	var h := _gh(p)
	for e in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		h = minf(h, _gh(p + e))
	var x := Vector3(dir.x, 0, dir.y) * (CAMP_SCALE * sc)
	var y := Vector3.UP * (CAMP_SCALE * sc)
	var z := x.normalized().cross(Vector3.UP) * (CAMP_SCALE * sc)
	return Transform3D(Basis(x, y, z), Vector3(p.x, h, p.y))


func _add(k: String, p: Vector2, xf: Transform3D, kind: String, r := 0.0, occ := false, sec := -1) -> int:
	items.append({"piece": k, "p": p, "xf": xf, "kind": kind, "r": r, "occ": occ, "sec": sec})
	return items.size() - 1


func _layout() -> void:
	items.clear()
	_work_layout()
	_gate_layout()
	if fill:
		_gate_dress()
	if low:
		_dress_low()
	else:
		_dress()


## The breastwork: modules along each section, the enemy (+z of the piece) on the section's outward side.
func _work_layout() -> void:
	var wk: String = theme["work"]
	var lw: float = float(_src.get_meta("len_work"))
	_work_n = 0
	for i in secs.size():
		var s: Dictionary = secs[i]
		var n := maxi(1, int(roundf(float(s["len"]) / lw)))
		var f: Vector2 = s["f"]
		var a: Vector2 = s["a"]
		var l: float = float(s["len"]) / n
		var sx := l / lw
		var t0: float = float(s["t"]) - float(s["len"]) * 0.5
		var base: Vector2 = (s["c"] as Vector2) - a * float(s["t"])
		for j in n:
			# The module runs toward -a (so its +z is the outward f in a proper basis).
			var te := t0 + l * (j + 0.5)
			var pm: Vector2 = base + a * te + f * work_off
			var p_hi: Vector2 = base + a * (te + l * 0.5) + f * work_off   # (the module's -x end)
			var p_lo: Vector2 = base + a * (te - l * 0.5) + f * work_off   # (its +x end)
			var slope := (_gh(p_lo) - _gh(p_hi)) / l
			var xd := Vector3(-a.x, 0, -a.y)
			var x := (xd + Vector3.UP * slope) * (sx * CAMP_SCALE)
			var y := Vector3.UP * CAMP_SCALE
			var z := Vector3(f.x, 0, f.y) * CAMP_SCALE
			var xf := Transform3D(Basis(x, y, z), Vector3(pm.x, (_gh(p_lo) + _gh(p_hi)) * 0.5, pm.y))
			_add(wk, pm, xf, "work", 0.0, false, i)
			_work_n += 1


func _gate_layout() -> void:
	var gk: String = theme["gate"]
	for g in gaps:
		var f: Vector2 = g["f"]
		var a: Vector2 = g["a"]
		var base: Vector2 = g["base"]
		for end in 2:
			# The post at the end of the section before the opening (x toward +a) and the start of the one after (toward -a).
			var t: float = float(g["ta"]) if end == 0 else float(g["tb"])
			var d := a if end == 0 else -a
			var p: Vector2 = base + a * t + f * work_off
			var x := Vector3(d.x, 0, d.y) * CAMP_SCALE
			var z := Vector3(f.x, 0, f.y) * CAMP_SCALE
			var xf := Transform3D(Basis(x, Vector3.UP * CAMP_SCALE, z), _v3(p))
			var sec: int = g["sa"] if end == 0 else g["sb"]
			var idx := _add(gk, p, xf, "gate", 0.0, false, sec)
			items[idx]["fire_at"] = _v3(p + d * 0.5, 1.2)


## Lay one piece if its disc is free; true when laid.
func _put(k: String, p: Vector2, dir: Vector2, kind: String, r := -1.0, occ := true) -> bool:
	var rr := _radius(k) if r < 0.0 else r
	if not is_free(p, rr):
		return false
	var idx := _add(k, p, _stand(k, p, dir), kind, rr, occ)
	if _gd:
		items[idx]["gd"] = true
	return true


## Each opening framed (both levels: a light each side just inside the posts, the army's standard beside one of them) and, on High,
## a guard group a few metres inside on the other side of the lane: the arms stand facing the lane, a fire and one or two supplies,
## never nearer the lane than its width plus 2 m. Laid before the tents so they keep the ground.
func _gate_dress() -> void:
	var lk: String = theme["light"]
	var sk: String = theme["std"]
	var gear: Array = theme["gear"]
	var fires: Array = theme["fire"]
	var rs := _radius(sk)
	_gd = true
	for g in gaps:
		var a: Vector2 = g["a"]
		var inward: Vector2 = -(g["f"] as Vector2)
		var mid: Vector2 = g["mid"]
		for sgn in [-1.0, 1.0]:
			for dep in [0.6, 3.0]:  # (behind the fighting walk if men stand on it there: the sim's camp gates, 2026-11-20)
				var lp: Vector2 = mid + a * sgn * (LANE_HALF + 0.9) + inward * (RIM + dep)
				if _put(lk, lp, -a * sgn, "light", 0.4):
					break
		var s0 := 1.0 if _rng.randi() % 2 == 0 else -1.0
		var std_side := 0.0
		for sgn in [s0, -s0]:
			for dep in [3.0, 5.0, 7.0, 9.0]:
				var sp: Vector2 = mid + a * sgn * (LANE_HALF + rs + 0.7) + inward * (RIM + dep + rs)
				if _put(sk, sp, -a * sgn, "std", rs, false):
					std_side = sgn
					break
			if std_side != 0.0:
				break
		if low or gear.is_empty():
			continue
		var gs := -std_side if std_side != 0.0 else s0
		var ak: String = gear[0]
		var ra := _radius(ak)
		var lat := LANE_HALF + 2.0 + ra
		var placed := -1.0
		var ap := Vector2.ZERO
		for dep in [4.5, 7.0, 9.5]:
			ap = mid + a * gs * lat + inward * (RIM + dep)
			if _put(ak, ap, -a * gs, "gear", ra):
				placed = dep
				break
		if placed < 0.0:
			continue
		var fk: String = fires[_rng.randi() % fires.size()]
		var fr := _radius(fk)
		var lat_out: Vector2 = a * gs * (ra + fr + 0.7)
		var d_in: Vector2 = inward * (ra + fr + 0.7)
		for off in [lat_out, d_in, -d_in, lat_out + d_in, lat_out - d_in]:
			if _put(fk, ap + off, Vector2(1, 0), "fire", fr):
				break
		var sup := "supplies" if "supplies" in gear else str(gear[mini(1, gear.size() - 1)])
		var rp := _radius(sup)
		for q in 2:
			var ang := _rng.randf() * TAU
			var off: Vector2 = a * gs * (ra + rp + 0.5 + float(q) * (2.0 * rp + 0.5)) + inward * (0.8 - float(q) * 0.4)
			_put(sup, ap + off, Vector2(cos(ang), sin(ang)), "gear", rp)
	_gd = false


## The ring just inside the breastwork between the openings: a sparse scatter every 15 to 20 m, the lane and the other pieces kept clear,
## `RIM` + 2 m off the line so men on the rampart are not crowded; every third is an arms stand.
func _ring_scatter() -> void:
	var gear: Array = theme["gear"]
	if gear.is_empty():
		return
	var pool: Array = []
	for k in gear:
		if k != gear[0] and not (str(k) in ["boat", "canoe", "cart", "gun"]):
			pool.append(k)
	if pool.is_empty():
		pool = [gear[0]]
	var n := 0
	for g in faces:
		var f: Vector2 = g["f"]
		var a: Vector2 = g["a"]
		var base: Vector2 = g["base"]
		var t: float = float(g["t0"]) + RIM + 4.0 + _rng.randf() * 6.0
		while t <= float(g["t1"]) - RIM - 3.0:
			var k: String = gear[0] if n % 3 == 2 else pool[_rng.randi() % pool.size()]
			var r := _radius(k)
			var p: Vector2 = base + a * t - f * (RIM + 2.0 + r)
			var ang := _rng.randf() * TAU
			var dir := -f if n % 3 == 2 else Vector2(cos(ang), sin(ang))
			if _put(k, p, dir, "gear", r):
				n += 1
			t += 15.0 + _rng.randf() * 5.0


## From each opening toward the camp's middle, a light every 8 to 10 m on alternating sides, after the pair at the posts, stopping
## where the tents begin.
func _lane_lights() -> void:
	var lk: String = theme["light"]
	for g in gaps:
		var inward: Vector2 = -(g["f"] as Vector2)
		var mid: Vector2 = g["mid"]
		var knee := mid + inward * LANE_STRAIGHT
		var l1 := LANE_STRAIGHT
		var l2 := knee.distance_to(centre)
		var dep := RIM + 0.6
		var sgn := 1.0 if _rng.randi() % 2 == 0 else -1.0
		while true:
			dep += 8.0 + _rng.randf() * 2.0
			if dep > l1 + l2:
				break
			var at: Vector2
			var dir: Vector2
			if dep <= l1:
				dir = inward
				at = mid + inward * dep
			else:
				dir = (centre - knee).normalized()
				at = knee + dir * (dep - l1)
			var nrm := Vector2(-dir.y, dir.x)
			var lp: Vector2 = at + nrm * sgn * (LANE_HALF + 0.9)
			var stop := false
			for it in items:
				if it["kind"] == "tent" and (it["p"] as Vector2).distance_to(lp) < float(it["r"]) + 1.6:
					stop = true
					break
			if stop:
				break
			_put(lk, lp, -nrm * sgn, "light", 0.4)
			sgn = -sgn


## Rear direction: away from the enemy's units (the dominant axis).
func _rear() -> Vector2:
	var e := Vector2.ZERO
	var n := 0
	for u in sim.n_units:
		if (sim.u_side[u] & 1) != (side & 1) and sim.u_alive[u] > 0 and sim.u_state[u] < BattleSim.U_DESTROYED:
			e += Vector2(sim.u_cx[u], sim.u_cy[u]) / M
			n += 1
	var d := centre - (e / n if n > 0 else centre + Vector2(0, 1))
	if absf(d.x) > absf(d.y):
		return Vector2(signf(d.x), 0)
	return Vector2(0, signf(d.y) if d.y != 0.0 else 1.0)


func _dress_low() -> void:
	_place_big()
	var n := [0]   # (a lambda captures by value: the count lives in an array)
	_rows(func(k: String, p: Vector2, dir: Vector2, r: float):
		n[0] += 1
		if n[0] % 2 == 0:
			return false
		_add(k, p, _stand(k, p, dir), "tent", r, true)
		return true)


func _dress() -> void:
	_place_big()
	var tents: Array = []
	var fires: Array = theme["fire"]
	var gear: Array = theme["gear"]
	if fill:
		_ring_scatter()
	_rows(func(k: String, p: Vector2, dir: Vector2, r: float):
		_add(k, p, _stand(k, p, dir), "tent", r, true)
		tents.append(items.size() - 1)
		return true)
	# Fires in front of the doors (every third tent), gear beside the tents.
	for ti in tents.size():
		var it: Dictionary = items[tents[ti]]
		var p: Vector2 = it["p"]
		var dir3: Vector3 = (it["xf"] as Transform3D).basis.x
		var dd := Vector2(dir3.x, dir3.z).normalized()
		var r: float = it["r"]
		if ti % 3 == 1:
			var fk: String = fires[_rng.randi() % fires.size()]
			var fr := _radius(fk)
			var fp := p + dd * (r + fr + 0.5)
			if is_free(fp, fr):
				_add(fk, fp, _stand(fk, fp, Vector2(1, 0)), "fire", fr, true)
		if ti % 2 == 0 and not gear.is_empty():
			var gk: String = gear[_rng.randi() % gear.size()]
			var gr := _radius(gk)
			var side_s := -1.0 if _rng.randi() % 2 == 0 else 1.0
			var gp := p + Vector2(-dd.y, dd.x) * side_s * (r + gr + 0.3)
			if is_free(gp, gr):
				var ang := _rng.randf() * TAU
				_add(gk, gp, _stand(gk, gp, Vector2(cos(ang), sin(ang))), "gear", gr, true)
	if fill:
		_lane_lights()
		return
	# Lights along the lanes: at the lane's edge, spaced inward from the rampart.
	var lk: String = theme["light"]
	var lr := 0.4
	for g in gaps:
		var a: Vector2 = g["a"]
		var f: Vector2 = g["f"]
		var mid: Vector2 = g["mid"]
		for sgn in [-1.0, 1.0]:
			for dep in [RIM + 1.0, RIM + 7.0]:
				var lp: Vector2 = mid + a * sgn * (LANE_HALF + 0.9) - f * dep
				if is_free(lp, lr):
					_add(lk, lp, _stand(lk, lp, Vector2(-a.x * sgn, -a.y * sgn)), "light", lr, true)


## The big tent at the free spot farthest to the rear (the middle preferred) with the standard beside it.
func _place_big() -> void:
	var bk: String = theme["big"]
	var sk: String = theme["std"]
	var rb := _radius(bk)
	var rear := _rear()
	var best := Vector2.INF
	var best_s := -1e9
	var step := 2.0
	var x := rect.position.x + RIM + rb
	while x <= rect.end.x - RIM - rb:
		var y := rect.position.y + RIM + rb
		while y <= rect.end.y - RIM - rb:
			var p := Vector2(x, y)
			if is_free(p, rb + 0.3):
				var d := p - centre
				var s := d.dot(rear) - absf(d.dot(Vector2(-rear.y, rear.x))) * 0.35 + _rng.randf() * 1.5
				if s > best_s:
					best_s = s
					best = p
			y += step
		x += step
	if best == Vector2.INF:
		# A small camp: the standard alone where it fits.
		var rs := _radius(sk)
		var bs := Vector2.INF
		var bss := -1e9
		var x2 := rect.position.x + RIM + rs
		while x2 <= rect.end.x - RIM - rs:
			var y2 := rect.position.y + RIM + rs
			while y2 <= rect.end.y - RIM - rs:
				var p2 := Vector2(x2, y2)
				if is_free(p2, rs + 0.3):
					var s2 := (p2 - centre).dot(rear)
					if s2 > bss:
						bss = s2
						bs = p2
				y2 += step
			x2 += step
		if bs != Vector2.INF:
			_add(sk, bs, _stand(sk, bs, -rear), "std", rs)
		return
	var dir := -rear
	_add(bk, best, _stand(bk, best, dir), "big", rb, true)
	var lat := Vector2(-dir.y, dir.x)
	var rs2 := _radius(sk)
	for off in [lat * (rb + rs2 + 1.0), -lat * (rb + rs2 + 1.0), dir * (rb + rs2 + 1.0), -dir * (rb + rs2 + 1.0)]:
		var sp: Vector2 = best + off
		if is_free(sp, rs2 + 0.3):
			_add(sk, sp, _stand(sk, sp, dir), "std", rs2)
			return


## Rows of tents along each face, doors to the camp's middle; `put` places one (k, p, dir, r) and returns whether it did.
func _rows(put: Callable) -> void:
	var tk: Array = theme["tent"]
	for g in faces:
		var f: Vector2 = g["f"]
		var a: Vector2 = g["a"]
		var base: Vector2 = g["base"]
		for row in 2:
			var k: String = tk[_rng.randi() % tk.size()]
			var r := _radius(k)
			var depth := RIM + r + 0.2 + row * (2.0 * r + 0.9)
			var t: float = float(g["t0"]) + RIM + r + _rng.randf() * 1.5
			while t <= float(g["t1"]) - RIM - r:
				var k2: String = tk[_rng.randi() % tk.size()]
				var r2 := _radius(k2)
				var p: Vector2 = base + a * t - f * depth
				var skip := _rng.randf() < 0.1
				if not skip and is_free(p, r2):
					put.call(k2, p, -f, r2)
				t += 2.0 * r2 + 0.5 + _rng.randf() * 1.6


# ------------------------------------------------------------------------------------------------------------ drawing

func _build() -> void:
	mat = ShaderMaterial.new()
	mat.shader = load(SHADER_PATH)
	mat.set_shader_parameter("albedo_tex", _tex)
	mat.set_shader_parameter("faction", Vector3(faction_col.r, faction_col.g, faction_col.b))
	lists.clear()
	counts.clear()
	for i in items.size():
		var k: String = items[i]["piece"]
		if not lists.has(k):
			lists[k] = []
		(lists[k] as Array).append(i)
	_burnt = []
	for i in secs.size():
		_burnt.append(false)
	for k in lists:
		var lst: Array = lists[k]
		var n: int = lst.size()
		counts[k] = n
		_make_mmi(k, n)
		var mm: MultiMesh = (mmis[k] as MultiMeshInstance3D).multimesh
		for j in n:
			mm.set_instance_transform(j, items[lst[j]]["xf"])
	# The burnt module (the same count as the breastwork, none showing).
	if has_piece("work_burnt"):
		_make_mmi("work_burnt", _work_n)
		(mmis["work_burnt"] as MultiMeshInstance3D).multimesh.visible_instance_count = 0
	smoke_pts.clear()
	for it in items:
		if it["kind"] == "fire":
			smoke_pts.append((it["xf"] as Transform3D).origin + Vector3.UP * (0.9 * CAMP_SCALE))
	_sig = -1
	_sections_check()
	_lights_setup()


func _make_mmi(k: String, n: int) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = piece_mesh(k)
	mm.instance_count = n
	mm.custom_aabb = aabb
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if view.shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "camp3d_" + k
	add_child(mi)
	mmis[k] = mi


## The sections' states: a section the sim burnt down shows the burnt module (and its gate posts go).
func _sections_check() -> void:
	var h := 7
	for i in secs.size():
		h = (h * 31 + (1 if sim.q_state[secs[i]["q"]] != BattleSim.Q_FIXED else 0) * 7 + i) & 0x3FFFFFFF
	if h == _sig:
		return
	_sig = h
	rebuilds += 1
	var wk: String = theme["work"]
	var work_mm: MultiMesh = (mmis[wk] as MultiMeshInstance3D).multimesh
	var burnt_mm: MultiMesh = null
	if mmis.has("work_burnt"):
		burnt_mm = (mmis["work_burnt"] as MultiMeshInstance3D).multimesh
	var wi := 0
	var bi := 0
	var wl: Array = lists[wk]
	for j in wl.size():
		var it: Dictionary = items[wl[j]]
		var sec: int = it["sec"]
		var gone: bool = sim.q_state[secs[sec]["q"]] != BattleSim.Q_FIXED
		_burnt[sec] = gone
		if gone:
			if burnt_mm != null:
				burnt_mm.set_instance_transform(bi, it["xf"])
				bi += 1
		else:
			work_mm.set_instance_transform(wi, it["xf"])
			wi += 1
	work_mm.visible_instance_count = wi
	if burnt_mm != null:
		burnt_mm.visible_instance_count = bi
	counts["work_shown"] = wi
	counts["work_burnt"] = bi
	var gk: String = theme["gate"]
	if lists.has(gk):
		var gmm: MultiMesh = (mmis[gk] as MultiMeshInstance3D).multimesh
		var gl: Array = lists[gk]
		for j in gl.size():
			var it: Dictionary = items[gl[j]]
			var xf: Transform3D = it["xf"]
			if _burnt[it["sec"]]:
				xf = Transform3D(Basis().scaled(Vector3.ONE * 0.001), xf.origin)
			gmm.set_instance_transform(j, xf)


## A thin wisp of smoke over each fire pit and spit: written into the flash and smoke layer's puff buffer (game/fx3d.gd) after its own
## puffs, from slot k on; the camp's puffs are two a fire, rising and thinning over six seconds on the view's own clock. Returns the next
## slot. None when the fires are out (rain) or on Low (no fire pieces there).
func puffs(buf: PackedFloat32Array, k: int, kmax: int) -> int:
	if not _ready_ok or not fire_on or smoke_pts.is_empty():
		return k
	var t := float(Time.get_ticks_msec()) * 0.001
	for i in smoke_pts.size():
		for j in 2:
			if k >= kmax:
				return k
			var ph := fposmod(t / 6.0 + float(i) * 0.37 + float(j) * 0.5, 1.0)
			var p := smoke_pts[i] + Vector3(sin(float(i) * 1.7 + ph * 3.0) * 0.5 * ph, 0.6 + ph * 5.0, cos(float(i) * 2.3 + ph * 2.0) * 0.4 * ph)
			var o := k * 16
			buf[o + 3] = p.x
			buf[o + 7] = p.y
			buf[o + 11] = p.z
			buf[o + 12] = 0.5 + ph * 1.3
			buf[o + 13] = 0.2 * sin(ph * PI) * (1.0 - ph * 0.4)
			buf[o + 14] = float((i + j) % 4)
			buf[o + 15] = 0.0
			k += 1
	return k


## Fires out in rain, glow in dim weather.
func _weather() -> void:
	var spec: Dictionary = view.battle.wx_spec if view.battle != null and view.battle.wx_spec is Dictionary else {}
	set_weather(float(spec.get("rain", 0.0)), float(spec.get("lamp_k", 1.0)))


func set_weather(rain: float, lamp_k: float) -> void:
	fire_on = rain < 0.5
	mat.set_shader_parameter("fire", 1.0 if fire_on else 0.0)
	mat.set_shader_parameter("glow", clampf((1.0 - lamp_k) * 1.3, 0.0, 1.0))
	for l in lights:
		if is_instance_valid(l["node"]):
			(l["node"] as Node3D).visible = fire_on


## The camp's ditch as dug earth (game/ditch3d.gd, driven by the sim's ditch pieces whatever their number and facing).
func _build_ditch() -> void:
	ditch = Ditch3D.new()
	add_child(ditch)
	ditch.setup(view, low)


## The flat 2D works layer keeps the stakes and the caltrops (and, in the 2D view, the ditch): its bank and palisade give way to the
## breastwork and its ditch bars to the dug ditch (`hide_ditch`).
func _hide_flat(on: bool) -> void:
	if on and "--camp-keep-flat" in OS.get_cmdline_user_args():
		return   # (a testing aid: the shots that decided the flat bank should go)
	var b = view.battle if view != null and is_instance_valid(view) else null
	if b != null and b.works != null and is_instance_valid(b.works):
		b.works.set_hide_ramparts(on)
		b.works.set_hide_ditch(on)


## Two of the flash pool's lights at gate fires (High only: Low has no pool).
func _lights_setup() -> void:
	lights.clear()
	var fx = view.fx
	if low or fx == null or fx.lights.size() <= LIGHT_RESERVE:
		return
	var gl: Array = []
	for i in items.size():
		if items[i]["kind"] == "gate":
			gl.append(i)
	if gl.is_empty():
		return
	fx.reserve = LIGHT_RESERVE
	var want := mini(LIGHT_RESERVE, gl.size())
	for k in want:
		var pick: int = gl[(k * gl.size()) / want + (0 if k == 0 else gl.size() / (2 * want))]
		var node: OmniLight3D = fx.lights[fx.lights.size() - 1 - k]
		node.position = items[pick]["fire_at"]
		node.omni_range = 11.0
		node.light_energy = 1.1
		node.light_color = Color(1.0, 0.62, 0.3)
		node.visible = fire_on
		lights.append({"node": node, "base": 1.1, "ph": float(k) * 1.9})


# ------------------------------------------------------------------------------------------------------------ per frame

## Every frame (View3D._process): the sections' state, the men on the pieces (four times a second), the fires' lights.
func update() -> void:
	if not _ready_ok:
		return
	_sections_check()
	if ditch != null:
		ditch.refresh()
	_doors_check()
	var now := Time.get_ticks_msec()
	if now - _occ_t >= OCC_MS:
		_occ_t = now
		_occupancy()
	if not lights.is_empty():
		var t := float(now) * 0.001
		for l in lights:
			var n = l["node"]
			if is_instance_valid(n):
				(n as OmniLight3D).light_energy = float(l["base"]) * (0.88 + 0.12 * sin(t * 9.0 + float(l["ph"])) * sin(t * 4.3))
				(n as Node3D).visible = fire_on


## Men on a tent's footprint (the units' boxes' share, a coarse count): the piece drops flat while more than OCC_MEN stand on it.
func occupied(p: Vector2, r: float) -> float:
	var q := Rect2(p - Vector2(r, r) * 0.8, Vector2(r, r) * 1.6)
	var men := 0.0
	for u in sim.n_units:
		if sim.u_state[u] >= BattleSim.U_DESTROYED or sim.u_alive[u] <= 0:
			continue
		var b := Rect2(Vector2(sim.u_minx[u], sim.u_miny[u]) / M, Vector2(sim.u_maxx[u] - sim.u_minx[u], sim.u_maxy[u] - sim.u_miny[u]) / M)
		if not b.intersects(q):
			continue
		var ov := b.intersection(q)
		men += float(sim.u_alive[u]) * ov.get_area() / maxf(b.get_area(), 1.0)
	return men


func _occupancy() -> void:
	for k in lists:
		var lst: Array = lists[k]
		var mm: MultiMesh = (mmis[k] as MultiMeshInstance3D).multimesh
		for j in lst.size():
			var it: Dictionary = items[lst[j]]
			if not it["occ"]:
				continue
			var idx: int = lst[j]
			var men := occupied(it["p"], it["r"])
			var was: bool = _down.has(idx)
			if not was and men > OCC_MEN:
				_down[idx] = true
				var b: Basis = (it["xf"] as Transform3D).basis
				mm.set_instance_transform(j, Transform3D(Basis(b.x, b.y * FLAT_Y, b.z), (it["xf"] as Transform3D).origin))
			elif was and men < OCC_BACK:
				_down.erase(idx)
				mm.set_instance_transform(j, it["xf"])


## For the tests: the number of pieces drawn now (the burnt ones in place of the sections', the flattened ones counted).
func drawn() -> int:
	var n := 0
	for k in mmis:
		var mm: MultiMesh = (mmis[k] as MultiMeshInstance3D).multimesh
		n += mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
	return n


func flat_count() -> int:
	return _down.size()


# ------------------------------------------------------------------------------------------------------------ gate doors

## A plain closed-gate placeholder in each opening that holds one of the sim's camp gates (2026-11-20, sim/battle_sim.gd "the
## camp's gates": BattleSim.camp_gate_state), shown while the gate is shut, gone while it stands open for its side or once
## it is broken. A stand-in until the gate is modelled.
var doors: Array = []                 # {node, g}


func _gate_doors() -> void:
	doors.clear()
	if sim.cg_on == 0:
		return
	var mt := StandardMaterial3D.new()
	mt.albedo_color = Color(0.36, 0.25, 0.15)
	for gp in gaps:
		var mid: Vector2 = gp["mid"]
		var best := -1
		var bd := 4.0
		for g in sim.n_gates:
			var d := (Vector2(sim.g_x[g], sim.g_y[g]) / M).distance_to(mid)
			if d < bd:
				bd = d
				best = g
		if best < 0:
			continue
		var bm := BoxMesh.new()
		bm.size = Vector3(float(gp["w"]), 1.6 * CAMP_SCALE, 0.25)
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = mt
		var f: Vector2 = gp["f"]
		var a: Vector2 = gp["a"]
		var p: Vector2 = mid + f * work_off
		mi.transform = Transform3D(Basis(Vector3(a.x, 0, a.y), Vector3.UP, Vector3(f.x, 0, f.y)), _v3(p, 0.8 * CAMP_SCALE))
		mi.name = "camp3d_door_%d" % best
		add_child(mi)
		doors.append({"node": mi, "g": best})
	_doors_check()


## Each door shows while its gate is shut.
func _doors_check() -> void:
	for d in doors:
		(d["node"] as Node3D).visible = sim.camp_gate_state(int(d["g"])) == 0
