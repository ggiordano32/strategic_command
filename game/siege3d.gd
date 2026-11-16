extends Node3D
## The siege equipment in the 3D battle view as models (docs/design/art_pipeline.md "Siege equipment as models (as built,
## 2026-11-15)"; the owner: "the siege pieces need a model, they look like a brown rectangle right now. Same with all siege attack
## equipment"). View only: it reads the sim (q_*, ws_*, the carriers' facing) and writes nothing. The pieces of
## assets/battlekit_ob/camp3d.res (tools/battlekit/export_camp.py "siege equipment"; the camp's swatch atlas and shader, game/camp3d.gd)
## placed where game/siege_gear_ob.gd puts its boxes (the box code is the truth for positions):
## - a mantlet's panel line: lengths of 2 m end to end along the line, stretched to fit, about one in three the dressed one (a stable
##   hash of the piece and the index); wreck lengths when wrecked; carried 0.8 m ahead of its bearers and 0.25 m up;
## - ladders and poles: the set lying (siege_ladders / siege_poles), on the shoulders (the set's underside 1.45 m up, 1.5 m back),
##   planted: each foot (sim.set_ladder_foot) to its top at the walk + 0.9 m (poles + 1.6 m), leaning LADDER_LEAN_M toward the wall,
##   the nearer of the two lengths stretched along the line, the ladder's -y face to the wall;
## - the ram (carried 2 m back), the wagon and its living horses (the box code's places), the tower: base, storeys stacked and
##   stretched from 1.3 m to the walk's height, the top at the walk (its pennon in the owning side's colour), the bridge turned up
##   (rolling) or down on the walk (planted: at the sim's centre and facing the wall); a wreck model for every wrecked piece.
## One MultiMesh per model (two for the tower's top: one per side), transforms written as one buffer when the pieces' signature
## changed (no mesh is rebuilt). Without the models, or with `--no-siege3d` / `?siege3d=0`, `enabled()` is false and the view
## draws the boxes (siege_gear_ob.gd build_mesh) as before. Nothing here is in the sim's hash or snapshot.

const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const Camp3D := preload("res://game/camp3d.gd")
const CData := preload("res://campaign/cdata.gd")
const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const UT := preload("res://sim/unit_types.gd")

const SHADER_PATH := "res://game/camp3d.gdshader"
const KEYS: Array[String] = [
	"siege_mantlet", "siege_mantlet_b", "siege_mantlet_wreck",
	"siege_ladder", "siege_ladder_long", "siege_ladders", "siege_ladders_wreck",
	"siege_pole", "siege_pole_long", "siege_poles", "siege_poles_wreck",
	"siege_ram", "siege_ram_wreck",
	"siege_tower_base", "siege_tower_storey", "siege_tower_top", "siege_tower_bridge", "siege_tower_wreck",
	"siege_wagon", "siege_wagon_wreck", "siege_horse"]
const TOP := "siege_tower_top"
const LADDER_LEAN_M := 1.2         # (the box code's: SiegeGearOb.LADDER_LEAN_M)
const CARRY_SET_UP := 1.45
const TOWER_HALF := 3.0
## The planted tower's bridge. A shot against the real wall (a wall 10 m thick, its walk 4 m with merlons 1.2 m high along the outer edge;
## the sim plants the tower's front BRIDGE_GAP_M outside the wall's face: BattleSim.ladder_foot) showed that a bridge down on the walk's
## height (4 degrees down, 3.6 m) cuts through the merlons. So it is stretched along its length and pitched up to rest its far end on the
## merlons' top, BRIDGE_REST_M in from the face: a ramp the men cross onto the parapet. Rolling it stands up at 80 degrees.
const BRIDGE_GAP_M := 1.2
const BRIDGE_REST_M := 0.5
const MERLON_H_M := 1.2
const BRIDGE_L := 3.6              # the model's length (its bounds)
const BRIDGE_UP_DEG := 80.0

## A test's switch: true draws the boxes (the fallback) whatever the models are.
static var force_off := false

var view
## The sim the view reads now (a co-op joiner's session rebinds it after the build).
var sim:
	get:
		return view.sim if view != null and is_instance_valid(view) else null
var active := false
var mmis: Dictionary = {}            # id -> MultiMeshInstance3D (a model key; the tower's top "key#side")
var counts: Dictionary = {}          # model key -> instances drawn (both sides' tops summed)
var updates := 0                     # rewrites of the transforms (a test's counter)
var mats: Array = []                 # per side (the camp's shader, the side's colour on the pennon)
var side_cols: Array = [Color(0.35, 0.6, 1.0), Color(1.0, 0.36, 0.28)]
var _bufs: Dictionary = {}           # id -> PackedFloat32Array, being filled
var _sig := -1
var _tick := -99
var _angle: Callable


static func enabled() -> bool:
	if force_off:
		return false
	var args := OS.get_cmdline_user_args()
	if "--no-siege3d" in args:
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "siege3d=0":
					return false
	if not Camp3D.models_ok():
		return false
	for k in KEYS:
		if not Camp3D.has_piece(k):
			return false
	return true


func setup(p_view) -> bool:
	view = p_view
	if not enabled() or view.battle == null or view.battle.overlay == null:
		return false
	_angle = Callable(view.battle.overlay, "_gear_angle")
	_pick_colours()
	for s in 2:
		var mat := ShaderMaterial.new()
		mat.shader = load(SHADER_PATH)
		mat.set_shader_parameter("albedo_tex", Camp3D._tex)
		var c: Color = side_cols[s]
		mat.set_shader_parameter("faction", Vector3(c.r, c.g, c.b))
		mats.append(mat)
	_weather()
	var fm: Vector2 = view.field_m
	var box := AABB(Vector3(-30.0, -30.0, -30.0), Vector3(fm.x + 60.0, 120.0, fm.y + 60.0))
	var sh := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if view.shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for k in KEYS:
		var ids: Array = [k + "#0", k + "#1"] if k == TOP else [k]
		for id in ids:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = Camp3D.piece_mesh(k)
			mm.instance_count = 0
			mm.custom_aabb = box
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = mats[int(str(id).get_slice("#", 1))] if k == TOP else mats[0]
			mi.cast_shadow = sh
			mi.name = "siege3d_" + str(id).replace("#", "_")
			add_child(mi)
			mmis[id] = mi
		counts[k] = 0
	active = true
	return true


func set_shadows(on: bool) -> void:
	for id in mmis:
		(mmis[id] as MultiMeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Each side's colour on the tower's pennon: its biggest campaign faction (else the soldier layer's palette row), as the camp's.
func _pick_colours() -> void:
	var battle = view.battle
	var s = sim
	var uf: Array = battle.unit_faction
	var rows: PackedInt32Array = battle.soldiers._pal_rows if battle.soldiers != null else PackedInt32Array()
	for sd in 2:
		var best_n := 0
		for u in s.n_units:
			if (s.u_side[u] & 1) != sd or s.u_alive[u] <= 0 or s.u_state[u] >= BattleSim.U_DESTROYED:
				continue
			var f := int(uf[u]) if u < uf.size() else -1
			var col := Color(0, 0, 0, 0)
			if f >= 0 and f < CData.FACTIONS.size():
				col = CData.faction_color(f)
			elif u < rows.size() and rows[u] >= 0 and rows[u] < SpriteAtlas.PALETTE_KEYS.size():
				col = SpriteAtlas.PALETTES[rows[u]][0]
			else:
				continue
			if int(s.u_alive[u]) > best_n:
				best_n = int(s.u_alive[u])
				side_cols[sd] = col


func _weather() -> void:
	var spec: Dictionary = view.battle.wx_spec if view.battle.wx_spec is Dictionary else {}
	var fire := 1.0 if float(spec.get("rain", 0.0)) < 0.5 else 0.0
	var glow := clampf((1.0 - float(spec.get("lamp_k", 1.0))) * 1.3, 0.0, 1.0)
	for m in mats:
		m.set_shader_parameter("fire", fire)
		m.set_shader_parameter("glow", glow)


## The transforms again when a piece moved, turned or changed state (a native hash of the sim's gear arrays, checked once a tick);
## `force` rewrites them anyway. Returns true when it rewrote.
func update(force := false) -> bool:
	var s = sim
	if not active or s == null:
		return false
	if not force and s.tick == _tick:
		return false
	_tick = s.tick
	var sg := hash([s.q_x, s.q_y, s.q_state, s.q_face, s.q_unit, s.u_face, s.u_alive, s.q_seg, s.q_len, s.q_hn, s.q_side, s.q_tier, s.wall_h, s.n_eq])
	if not force and sg == _sig:
		return false
	_sig = sg
	updates += 1
	_rebuild()
	return true


## Forget the tick gate (a test that changes the sim's arrays by hand without stepping it).
func invalidate() -> void:
	_tick = -99


func _rebuild() -> void:
	var s = sim
	for id in mmis:
		_bufs[id] = PackedFloat32Array()
	for q in s.n_eq:
		if BattleSim.EQ_FW[s.q_kind[q]] != 0:
			continue
		var ang: float = _angle.call(q)
		if is_nan(ang):
			continue
		_piece(q, ang)
	for k in KEYS:
		counts[k] = 0
	for id in mmis:
		var mm: MultiMesh = (mmis[id] as MultiMeshInstance3D).multimesh
		var buf: PackedFloat32Array = _bufs[id]
		var n := buf.size() / 12
		if mm.instance_count != n:
			mm.instance_count = n
		if n > 0:
			mm.buffer = buf
		counts[str(id).get_slice("#", 0)] = int(counts[str(id).get_slice("#", 0)]) + n


func total() -> int:
	var n := 0
	for k in counts:
		n += int(counts[k])
	return n


func _put(id: String, xf: Transform3D) -> void:
	var b := xf.basis
	var o := xf.origin
	var buf: PackedFloat32Array = _bufs[id]
	buf.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z]))
	_bufs[id] = buf


## The ground's height (m) at a map point in metres.
func _g(p: Vector2) -> float:
	return float(BoardView.ground_m(p * float(view.ppm)))


func _at(p: Vector2, h: float, b: Basis) -> Transform3D:
	return Transform3D(b, Vector3(p.x, _g(p) + h, p.y))


func _walk_m() -> float:
	return maxf(float(sim.wall_h) / 1024.0, 5.0)


func _piece(q: int, ang: float) -> void:
	var s = sim
	var k: int = s.q_kind[q]
	var st: int = s.q_state[q]
	var at := Vector2(s.q_x[q], s.q_y[q]) / 1024.0
	var f := Vector2(cos(ang), sin(ang))
	var b := Basis(Vector3.UP, -ang)
	var wrecked := st == BattleSim.Q_WRECKED
	if k == BattleSim.EQ_WAGON:
		_wagon(q, at, f, b, wrecked)
	elif BattleSim.EQ_EXPOSED[k] != 0:
		_tower(q, at, f, ang, st)
	elif BattleSim.EQ_SCREEN[k] != 0:
		_mantlet(q, at, st)
	elif k == BattleSim.EQ_RAM:
		var c := at - f * 2.0 if st == BattleSim.Q_CARRIED else at
		_put("siege_ram_wreck" if wrecked else "siege_ram", _at(c, 0.0, b))
	elif st == BattleSim.Q_PLANTED:
		_planted(q)
	else:
		var poles: bool = k == BattleSim.EQ_POLES
		var key := ("siege_poles" if poles else "siege_ladders") + ("_wreck" if wrecked else "")
		if st == BattleSim.Q_CARRIED:
			_put(key, _at(at - f * 1.5, CARRY_SET_UP, b))
		else:
			_put(key, _at(at, 0.0, b))


## A ladder or pole planted: its foot at `foot`, leaning toward the wall (`inw`, a unit vector on the ground), its top `top_h` up. The
## model lies along x with its top at +x and its -y face toward the wall; the nearer of the two lengths, stretched to fit.
func _planted_one(base: String, foot: Vector3, inw: Vector3, top_h: float) -> void:
	var top := foot + inw * LADDER_LEAN_M + Vector3(0, top_h, 0)
	var ln := (top - foot).length()
	var l0 := 6.0 if base == "siege_ladder" else 7.2
	var l1 := 9.0 if base == "siege_ladder" else 10.0
	var key := base
	var l := l0
	if absf(ln - l1) < absf(ln - l0):
		key = base + "_long"
		l = l1
	var x := (top - foot).normalized()
	var z := Vector3.UP.cross(x).normalized()
	var y := z.cross(x).normalized()
	if y.dot(inw) > 0.0:
		y = -y
		z = -z
	_put(key, Transform3D(Basis(x * (ln / l), y, z), (foot + top) * 0.5))


func _planted(q: int) -> void:
	var s = sim
	var dir: float = s.ws_dir[s.q_seg[q]] * TAU / 1024.0
	var inw := Vector3(-cos(dir), 0.0, -sin(dir))
	var poles: bool = s.q_kind[q] == BattleSim.EQ_POLES
	for k in BattleSim.EQ_LANES[s.q_kind[q]]:
		var fo: Vector2i = s.set_ladder_foot(q, k)
		var p := Vector2(fo.x, fo.y) / 1024.0
		_planted_one("siege_pole" if poles else "siege_ladder", Vector3(p.x, _g(p), p.y), inw,
			_walk_m() + (1.6 if poles else 0.9))


func _mantlet(q: int, at: Vector2, st: int) -> void:
	var s = sim
	var wrecked := st == BattleSim.Q_WRECKED
	var a: float
	var c := at
	var lift := 0.0
	if st != BattleSim.Q_CARRIED:
		a = s.q_face[q] * TAU / 1024.0
	else:
		var u: int = s.q_unit[q]
		a = (s.u_face[u] if u >= 0 else 0) * TAU / 1024.0
		c = at + Vector2(cos(a), sin(a)) * 0.8
		lift = 0.25
	var sd := Vector2(-sin(a), cos(a))
	var ln: int = s.q_len[q] if s.q_len[q] > 0 else BattleSim.EQ_SCREEN_W[s.q_kind[q]]
	var length := float(ln) / 1024.0
	var n := maxi(1, int(round(length / 2.0)))
	var sc := length / (2.0 * n)
	var b := Basis(Vector3.UP, -a)
	for i in n:
		var key := "siege_mantlet_wreck" if wrecked else ("siege_mantlet_b" if (q * 7 + i * 5) % 3 == 1 else "siege_mantlet")
		var p := c + sd * ((-length / 2.0) + (i + 0.5) * 2.0 * sc)
		_put(key, _at(p, lift, b * Basis.from_scale(Vector3(1, 1, sc))))


func _wagon(q: int, at: Vector2, f: Vector2, b: Basis, wrecked: bool) -> void:
	_put("siege_wagon_wreck" if wrecked else "siege_wagon", _at(at, 0.0, b))
	if wrecked:
		return
	var sd := Vector2(-f.y, f.x)
	var horses := UT.wagon_stat(sim.q_tier[q], "horses")
	for hh in horses:
		if hh < int(sim.q_hn[q]):
			_put("siege_horse", _at(at + f * 3.9 + sd * (0.0 if horses == 1 else (hh - 0.5) * 1.05), 0.0, b))


func _tower(q: int, at: Vector2, f: Vector2, ang: float, st: int) -> void:
	var s = sim
	var wrecked := st == BattleSim.Q_WRECKED
	var planted := st == BattleSim.Q_PLANTED
	if planted:
		var dir: float = s.ws_dir[s.q_seg[q]] * TAU / 1024.0
		var qc: Vector2i = s.eq_centre(q)
		at = Vector2(qc.x, qc.y) / 1024.0
		ang = atan2(-sin(dir), -cos(dir))
		f = Vector2(cos(ang), sin(ang))
	elif st == BattleSim.Q_CARRIED:
		at = at + f
	var b := Basis(Vector3.UP, -ang)
	if wrecked:
		_put("siege_tower_wreck", _at(at, 0.0, b))
		return
	var walk := _walk_m()
	var g := _g(at)
	var o := Vector3(at.x, g, at.y)
	_put("siege_tower_base", Transform3D(b, o))
	var n := maxi(1, int(round((walk - 1.3) / 2.0)))
	var sc := (walk - 1.3) / (2.0 * n)
	for i in n:
		_put("siege_tower_storey", Transform3D(b * Basis.from_scale(Vector3(1, sc, 1)), o + Vector3(0, 1.3 + 2.0 * sc * i, 0)))
	_put(TOP + "#" + str(int(s.q_side[q]) & 1), Transform3D(b, o + Vector3(0, walk, 0)))
	var rise := MERLON_H_M + 0.04
	var reach := BRIDGE_GAP_M + BRIDGE_REST_M
	var ang_b := deg_to_rad(BRIDGE_UP_DEG)
	var sx := 1.0
	if planted:
		ang_b = atan2(rise, reach)
		sx = Vector2(reach, rise).length() / BRIDGE_L
	_put("siege_tower_bridge", Transform3D(b * Basis(Vector3(0, 0, 1), ang_b) * Basis.from_scale(Vector3(sx, 1, 1)),
		o + b * Vector3(TOWER_HALF + 0.02, walk + 0.08, 0)))
