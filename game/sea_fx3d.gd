extends Node3D
## The sea battle's effects in 3D (stage D3, docs/design/sea.md "The 3D sea view, stage D3"): broadside flashes and smoke, cannon balls
## and their splashes, hits, fire and smoke aboard, the magazine's blast, sinking, flotsam, the flag hauled down, grapnel lines and the
## scuffle at the rails, oar splashes. View only: it reads the sim (ships, the event ring through SeaView3D.on_event) and writes
## nothing back.
##
## Time. Every effect is a function of `gt`, the game clock: the 2D screen's own (frame time scaled by the battle's speed, frozen on
## pause), advanced here in update(). A one-off (a broadside, a splash, a hit, a blast) is a record stamped with the `gt` of its event,
## and everything it shows is computed from `gt - t0` (no per-frame integration): a replay with the same events at the same ticks
## draws the same. A continuing one (fire, a grapple, the foam over a sunk ship, oar splashes) is a function of the sim's state and
## `gt`, no record. Variation is hashed from ticks and indices (`_h`), never a random generator.
##
## Draw. Five pooled MultiMeshes, no node per effect: smoke and haze (game/sea_smoke3d.gdshader, the land's cotton atlas, an instance
## tint), flames (game/sea_flame3d.gdshader), flashes (the land's game/fx_flash3d.gdshader, additive), balls and boxes (the land's
## game/fx_stone3d.gdshader: splash columns, droplets, splinters, flotsam, ropes, masts, hit marks) and discs (the land's
## game/fx_disc3d.gdshader: foam, rings). Counts are capped; a full pool drops the newest. Graphics Low keeps the flashes, smoke
## puffs, splashes and (with the weather) the fog, plus one flame a burning ship; nothing else.

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const SeaShip := preload("res://game/sea_ship3d.gd")
const Swell := preload("res://game/sea_swell3d.gd")
const Oars := preload("res://game/sea_oars3d.gd")
const GunSmoke := preload("res://game/gun_smoke.gd")
const Quality := preload("res://game/quality.gd")
const SMOKE_SHADER := preload("res://game/sea_smoke3d.gdshader")
const FLAME_SHADER := preload("res://game/sea_flame3d.gdshader")
const FLASH_SHADER := preload("res://game/fx_flash3d.gdshader")
const STONE_SHADER := preload("res://game/fx_stone3d.gdshader")
const DISC_SHADER := preload("res://game/fx_disc3d.gdshader")

const SMOKE_MAX := 640
const FLAME_MAX := 240
const FLASH_MAX := 300
const SPH_MAX := 560
const BOX_MAX := 640
const DISC_MAX := 220
const REC_MAX := 90          # records of one kind kept at once (the oldest go first)
const PUFF_REC_MAX := 260    # ... the smoke puffs (a broadside leaves up to 36)
const G := 22.0              # gravity of the little things in flight (m/s2)
const SMOKE_LIFE := 6.0
const BALL_V := 450.0        # a ball's speed (m/s), as the 2D screen's delay
const WOOD := Color(0.42, 0.29, 0.17)
const WOOD_PALE := Color(0.62, 0.5, 0.32)
const CANVAS := Color(0.86, 0.82, 0.7)
const FOAM := Color(0.96, 0.98, 1.0)
const FLASH_MIN_PX := 5.0     # a muzzle flash's halo is at least this many screen px in radius (10 px across) ...
const FLASH_MIN_M := 9.0      # ... but never more than this many metres (a ship is 20 to 60)
const BALL_MIN_PX := 1.5      # a ball in flight is at least this many screen px in radius
const MUZZLE_GAIN := 2.4
const MUZZLE_LIFE := 0.42     # a muzzle flash: a white core in the first 0.14 s, then embers
const HIT_GLOW_S := 0.25      # the struck hull's tint, seconds

var view
var host
var gt := 0.0                          # the game clock (s)
var low := false
var smoke_mmi: MultiMeshInstance3D
var smoke_mat: ShaderMaterial
var flame_mmi: MultiMeshInstance3D
var flame_mat: ShaderMaterial
var flash_mmi: MultiMeshInstance3D
var flash_mat: ShaderMaterial
var sph_mmi: MultiMeshInstance3D
var box_mmi: MultiMeshInstance3D
var disc_mmi: MultiMeshInstance3D
var stone_mat: ShaderMaterial
var disc_mat: ShaderMaterial
var _sm := PackedFloat32Array()        # per instance: 12 transform, 4 colour, 4 custom
var _fl := PackedFloat32Array()        # 12 + 4 custom
var _fh := PackedFloat32Array()        # flash: 12 + 4 custom
var _sp := PackedFloat32Array()        # 12 + 4 colour
var _bx := PackedFloat32Array()
var _dc := PackedFloat32Array()        # 12 + 4 colour + 4 custom
var n_smoke := 0
var n_flame := 0
var n_flash := 0
var n_sph := 0
var n_box := 0
var n_disc := 0
var us_total := 0                      # microseconds spent in update() (benchmarks)
# the records (arrays of dictionaries; every field a function of the event)
var _flashes: Array = []
var _puffs: Array = []
var _balls: Array = []
var _splashes: Array = []
var _hits: Array = []
var _blasts: Array = []
var _flot: Array = []
var _masts: Array = []
var _boats: Array = []
var _decals := {}                      # ship -> Array of {lx, ly, lz, sg, t0, sz}
var _flag_t := {}                      # ship -> gt of the last strike / capture
var _flag_from := {}                   # ship -> the colour of the ensign that was hauled down
var _grap_t := {}                      # ship -> gt its grapple was thrown
var _cv_prev := {}                     # ship -> her corvus was down last frame
var _rig_prev := {}                    # ship -> her last rig share (a mast goes by the board when it crosses 30 %)
var _wind := Vector2.RIGHT             # downwind (unit)
var _drift := Vector2.ZERO             # m/s
var _wd := Vector2.RIGHT
var _ws := 0.5
var _lt := 0.0
var _ppm := 4.0                          # screen px per metre at the view's centre (the floors of the flashes and the balls)
var _hit_t := {}                         # ship -> gt of the last hit that landed on her (the hull tint)
var _cb := Basis.IDENTITY
var _sink_seen := {}
## For the tests: what the frame drew, and the events seen.
var events_seen := 0
var kind_counts := {}


func setup(p_view) -> void:
	view = p_view
	host = view.host
	low = Quality.is_low()
	var tex := GunSmoke.texture()
	var big := AABB(Vector3(-400, -40, -400), Vector3(view.field.x + 800, 260, view.field.y + 800))
	smoke_mat = ShaderMaterial.new()
	smoke_mat.shader = SMOKE_SHADER
	smoke_mat.set_shader_parameter("tex", tex)
	smoke_mmi = _mmi(card_quad(), SMOKE_MAX, true, true, smoke_mat, big)
	flame_mat = ShaderMaterial.new()
	flame_mat.shader = FLAME_SHADER
	flame_mmi = _mmi(card_quad(), FLAME_MAX, false, true, flame_mat, big)
	flash_mat = ShaderMaterial.new()
	flash_mat.shader = FLASH_SHADER
	flash_mat.set_shader_parameter("tex", tex)
	flash_mmi = _mmi(card_quad(), FLASH_MAX, false, true, flash_mat, big)
	stone_mat = ShaderMaterial.new()
	stone_mat.shader = STONE_SHADER
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 8
	sm.rings = 4
	sph_mmi = _mmi(sm, SPH_MAX, true, false, stone_mat, big)
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	box_mmi = _mmi(bm, BOX_MAX, true, false, stone_mat, big)
	var dq := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	dq.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	dq.custom_aabb = AABB(Vector3(-300, -1, -300), Vector3(600, 2, 600))
	disc_mat = ShaderMaterial.new()
	disc_mat.shader = DISC_SHADER
	disc_mmi = _mmi(dq, DISC_MAX, true, true, disc_mat, big)
	_sm = _init_buf(SMOKE_MAX, 20)
	_fl = _init_buf(FLAME_MAX, 16)
	_fh = _init_buf(FLASH_MAX, 16)
	_sp = _init_buf(SPH_MAX, 16)
	_bx = _init_buf(BOX_MAX, 16)
	_dc = _init_buf(DISC_MAX, 20)
	set_key(view.lamp.transform.basis.z)


## The billboards' unit quad (centred, UV 0..1).
static func card_quad() -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0), Vector3(-1, 1, 0)])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.custom_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 120, 120))
	return am


func _mmi(mesh: Mesh, n: int, colors: bool, custom: bool, mat: ShaderMaterial, aabb: AABB) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = n
	mm.custom_aabb = aabb
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 4096.0
	add_child(mi)
	return mi


static func _init_buf(n: int, stride: int) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(n * stride)
	for i in n:
		buf[i * stride] = 1.0
		buf[i * stride + 5] = 1.0
		buf[i * stride + 10] = 1.0
	return buf


## The lamp's direction for the lit balls and boxes (SeaView3D.set_lamp).
func set_key(dir: Vector3) -> void:
	if stone_mat != null:
		stone_mat.set_shader_parameter("key_dir", dir)


## The sim was replaced (a co-op session started or restored a snapshot): nothing of the old one is drawn.
func reset() -> void:
	_flashes.clear()
	_puffs.clear()
	_balls.clear()
	_splashes.clear()
	_hits.clear()
	_blasts.clear()
	_flot.clear()
	_masts.clear()
	_boats.clear()
	_decals.clear()
	_flag_t.clear()
	_flag_from.clear()
	_grap_t.clear()
	_rig_prev.clear()
	_cv_prev.clear()
	_sink_seen.clear()
	_hit_t.clear()


# ------------------------------------------------------------------------------------------------ helpers

## A hash of two integers in 0..1 (the variation of an effect: a function of the tick and the index, not a random generator).
static func _h(a: int, b: int) -> float:
	var x: int = (a * 374761393 + b * 668265263 + 144665) & 0x7fffffff
	x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff
	x = x ^ (x >> 16)
	return float(x & 0xffff) / 65535.0


func _lift(p: Vector2) -> float:
	if not view.bob_on:
		return 0.0
	return Swell.sample(p, _lt, _wd, _ws, smoothstep(8.0, 120.0, view.look.sdf_at(p))).x


func _ship_pt(s: int, local: Vector3) -> Vector3:
	var root: Node3D = view.ships[s]["root"]
	return root.transform * local


func _dims(s: int) -> Dictionary:
	return SeaShip.dims(host.sim.s_type[s], view.VIS3)


func _rec(arr: Array, r: Dictionary, cap := REC_MAX) -> void:
	arr.append(r)
	if is_same(arr, _puffs):
		cap = PUFF_REC_MAX
	if arr.size() > cap:
		arr.remove_at(0)


func _count(k: String) -> void:
	kind_counts[k] = int(kind_counts.get(k, 0)) + 1


func _smoke(p: Vector3, r: float, a: float, code: float, col: Color) -> void:
	if n_smoke >= SMOKE_MAX or a <= 0.01:
		return
	var o := n_smoke * 20
	_sm[o + 3] = p.x
	_sm[o + 7] = p.y
	_sm[o + 11] = p.z
	_sm[o + 12] = col.r
	_sm[o + 13] = col.g
	_sm[o + 14] = col.b
	_sm[o + 15] = 1.0
	_sm[o + 16] = r
	_sm[o + 17] = a
	_sm[o + 18] = code
	_sm[o + 19] = 0.0
	n_smoke += 1


func _flame(p: Vector3, w: float, a: float, seed_f: float, lean: float) -> void:
	if n_flame >= FLAME_MAX or a <= 0.01:
		return
	var o := n_flame * 16
	_fl[o + 3] = p.x
	_fl[o + 7] = p.y
	_fl[o + 11] = p.z
	_fl[o + 12] = w
	_fl[o + 13] = a
	_fl[o + 14] = seed_f
	_fl[o + 15] = lean
	n_flame += 1


## A flash layer (0 the orange halo, 1 the glow, 2 the white core) of radius r.
func _flash(p: Vector3, r: float, a: float, layer: float) -> void:
	if n_flash >= FLASH_MAX or a <= 0.01:
		return
	var o := n_flash * 16
	_fh[o + 3] = p.x
	_fh[o + 7] = p.y
	_fh[o + 11] = p.z
	_fh[o + 12] = r
	_fh[o + 13] = a
	_fh[o + 14] = 0.0
	_fh[o + 15] = layer
	n_flash += 1


func _ball(c: Vector3, r: float, col: Color, sy := 1.0) -> void:
	if n_sph >= SPH_MAX or col.a <= 0.01:
		return
	var o := n_sph * 16
	_sp[o] = r
	_sp[o + 1] = 0.0
	_sp[o + 2] = 0.0
	_sp[o + 3] = c.x
	_sp[o + 4] = 0.0
	_sp[o + 5] = r * sy
	_sp[o + 6] = 0.0
	_sp[o + 7] = c.y
	_sp[o + 8] = 0.0
	_sp[o + 9] = 0.0
	_sp[o + 10] = r
	_sp[o + 11] = c.z
	_sp[o + 12] = col.r
	_sp[o + 13] = col.g
	_sp[o + 14] = col.b
	_sp[o + 15] = col.a
	n_sph += 1


## A box of full size `sz` (x along the basis's x ...) at c, turned by `b`.
func _box(c: Vector3, b: Basis, sz: Vector3, col: Color) -> void:
	if n_box >= BOX_MAX or col.a <= 0.01:
		return
	var o := n_box * 16
	var bx := b.x * sz.x
	var by := b.y * sz.y
	var bz := b.z * sz.z
	_bx[o] = bx.x
	_bx[o + 1] = by.x
	_bx[o + 2] = bz.x
	_bx[o + 3] = c.x
	_bx[o + 4] = bx.y
	_bx[o + 5] = by.y
	_bx[o + 6] = bz.y
	_bx[o + 7] = c.y
	_bx[o + 8] = bx.z
	_bx[o + 9] = by.z
	_bx[o + 10] = bz.z
	_bx[o + 11] = c.z
	_bx[o + 12] = col.r
	_bx[o + 13] = col.g
	_bx[o + 14] = col.b
	_bx[o + 15] = col.a
	n_box += 1


## A rope or a thin bar from a to b, `w` thick.
func _bar(a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.05:
		return
	var z := d / l
	var x := z.cross(Vector3.UP)
	if x.length_squared() < 1e-4:
		x = z.cross(Vector3.RIGHT)
	x = x.normalized()
	var y := z.cross(x).normalized()
	_box((a + b) * 0.5, Basis(x, y, z), Vector3(w, w, l), col)


## A flat disc (ring: a ring) of radius r on the water at c, painted `col` (alpha its fade).
func _disc(c: Vector3, r: float, col: Color, ring := false) -> void:
	if n_disc >= DISC_MAX or col.a <= 0.01 or r <= 0.01:
		return
	var o := n_disc * 20
	_dc[o] = r
	_dc[o + 3] = c.x
	_dc[o + 5] = 1.0
	_dc[o + 7] = c.y
	_dc[o + 10] = r
	_dc[o + 11] = c.z
	_dc[o + 12] = col.r
	_dc[o + 13] = col.g
	_dc[o + 14] = col.b
	_dc[o + 15] = col.a
	_dc[o + 16] = 1.0 if ring else 0.0
	n_disc += 1


# ------------------------------------------------------------------------------------------------ the events

## One sim event (SeaBattle._events forwards each as it reads the ring). a, b, c, d, e as in SeaSim's EV_* table.
func on_event(k: int, a: int, b: int, c: int, d: int, e: int) -> void:
	events_seen += 1
	var sim = host.sim
	match k:
		SeaSim.EV_BROADSIDE:
			_broadside(a, b, c, d, e)
		SeaSim.EV_BLAST:
			_blast(a)
		SeaSim.EV_SINK:
			_sink(a)
		SeaSim.EV_STRIKE:
			_flag_t[a] = gt
			_flag_from[a] = host._ship_col(a)
			_count("strike")
		SeaSim.EV_TAKEN:
			if c >= 0:
				_flag_t[c] = gt
				_flag_from[c] = Color(0.97, 0.97, 0.97)
				_count("taken")
		SeaSim.EV_GRAPPLE:
			_grap_t[a] = gt
			if c >= 0:
				_grap_t[c] = gt
			_count("grapple")
		SeaSim.EV_DECK_SHOT:
			var o: int = sim.s_grap[a]
			if o >= 0:
				var m: Vector3 = _rail_mid(a, o)
				_rec(_flashes, {"p": m + Vector3(0, 0.5, 0), "t0": gt, "r": 1.3})
				_rec(_puffs, {"p": m + Vector3(0, 1.5, 0), "dir": Vector2.ZERO, "t0": gt, "life": 2.6, "r0": 0.9, "r1": 3.4,
					"roll": 0.0, "rise": 1.0, "a": 0.5, "col": Color(0.95, 0.95, 0.95), "code": float(int(_h(sim.tick, a) * 4.0))})
		SeaSim.EV_ABANDON:
			_rec(_boats, {"s": a, "p": host._pos(a), "head": host._head(a), "t0": gt})
			_count("boat")
		SeaSim.EV_FS_CONTACT:
			if c >= 0:
				var cp: Vector2 = host._pos(c)
				_spawn_burst(Vector3(cp.x, 6.0, cp.y), 1.0)
				_count("fs_contact")
		SeaSim.EV_LIT:
			var lp: Vector2 = host._pos(a)
			_spawn_burst(Vector3(lp.x, 5.0, lp.y), 0.8)
			_count("lit")
		SeaSim.EV_FIRE:
			var fp: Vector2 = host._pos(a)
			_spawn_burst(Vector3(fp.x, 5.0, fp.y), 0.5)
			_count("fire")
		SeaSim.EV_RAM:
			if c >= 0:
				var rp: Vector2 = host._pos(c)
				_rec(_splashes, {"p": rp, "t0": gt, "sk": 3.0})
				_count("ram")
		SeaSim.EV_GROUND:
			var gp: Vector2 = host._pos(a)
			_rec(_splashes, {"p": gp, "t0": gt, "sk": 2.5})
			_count("ground")


## A burst of fire and smoke (a ship catching, a fire ship sent in, her contact): flash, a smoke puff and a few glowing flecks.
func _spawn_burst(p: Vector3, k: float) -> void:
	_rec(_flashes, {"p": p, "t0": gt, "r": 5.0 * k + 2.0})
	_rec(_puffs, {"p": p + Vector3(0, 1.0, 0), "dir": Vector2.ZERO, "t0": gt, "life": 5.0, "r0": 2.0 * k + 1.0, "r1": 8.0 * k + 3.0,
		"roll": 0.0, "rise": 3.0, "a": 0.6, "col": Color(0.2, 0.17, 0.15), "code": 1.0})


func _rail_mid(a: int, o: int) -> Vector3:
	var pa: Vector2 = host._draw_pos(a)
	var pb: Vector2 = host._draw_pos(o)
	var m := (pa + pb) * 0.5
	var fb: float = _dims(a)["fb"]
	return Vector3(m.x, fb + 0.8, m.y)


## A broadside: a flash and two puffs a gun port along the firing side, the balls to their impacts, the splashes where the misses land
## and the hits on the target's hull.
func _broadside(s: int, side: int, t: int, hits: int, shot: int) -> void:
	var sim = host.sim
	_count("broadside")
	var p: Vector2 = host._pos(s)
	var hd: float = host._head(s)
	var fwd := Vector2(cos(hd), sin(hd))
	var sd := Vector2(-fwd.y, fwd.x) * (1.0 if side == 1 else -1.0)
	var ty: int = sim.s_type[s]
	var dm := _dims(s)
	var ln: float = dm["ln"]
	var bm: float = dm["bm"]
	var fb: float = dm["fb"]
	var guns: int = ST.stat(ty, "guns")
	var n := clampi(guns / 2 + 1, 1, 12)
	var sk: int = sim.tick * 31 + s
	var cpos: Vector3 = view.cam.global_position
	var near_side := (Vector2(cpos.x, cpos.z) - p).dot(sd) > 0.0
	var ports: Array = []
	for i in n:
		var f := (float(i) + 0.5) / n - 0.5
		var at2 := p + fwd * f * ln * 0.7 + sd * (bm * 0.5 + 0.7)
		var wp := Vector3(at2.x, fb * 0.72 + 0.5, at2.y)
		if not near_side:
			# the firing side is turned away from the camera: the flash and smoke come from the rail over the deck, where it is seen
			var at4 := p + fwd * f * ln * 0.7 + sd * (bm * 0.12)
			wp = Vector3(at4.x, fb + 1.0, at4.y)
		ports.append(wp)
		var ripple := _h(sk, i) * 0.12
		_rec(_flashes, {"p": wp + Vector3(sd.x, 0, sd.y) * 1.6, "t0": gt + ripple, "r": 3.0 + guns * 0.05, "d": MUZZLE_LIFE})
		for j in 3:
			# the smoke starts thin and a little late, so the flash is seen through it (the white smoke buried the 0.2 s flash)
			_rec(_puffs, {"p": wp, "dir": sd, "t0": gt + ripple + 0.08 + j * 0.07, "life": SMOKE_LIFE - j * 1.0, "r0": 4.0 + guns * 0.05 - j * 0.6,
				"r1": 17.0 + guns * 0.2 + j * 3.0, "roll": 20.0 - j * 7.0, "rise": 1.2 + j * 0.6, "a": 0.82, "ramp": 0.6,
				"col": Color(1, 1, 1), "code": float(int(_h(sk, i * 3 + j) * 4.0))})
	if t < 0 or t >= sim.n_units:
		return
	var tp: Vector2 = host._pos(t)
	var d := p.distance_to(tp)
	var dt := d / BALL_V
	var tl: float = float(ST.stat(sim.s_type[t], "len")) * view.VIS3
	var nh := clampi(hits, 0, 10)
	var nm := clampi(guns - hits, 0, 10)
	var flight := maxf(dt, 0.12)
	var col := Color(0.1, 0.1, 0.1) if shot == ST.SHOT_ROUND else (Color(0.32, 0.27, 0.22) if shot == ST.SHOT_CHAIN else Color(0.28, 0.2, 0.16))
	var tdm := _dims(t)
	for j in nm:
		var r: Vector2 = Vector2(sin(j * 2.3 + sk * 0.7), cos(j * 1.7 + sk * 0.3)) * (tl * 0.6 + 10.0 + (j % 4) * 6.0)
		var at3: Vector2 = tp + r
		var port: Vector3 = ports[j % ports.size()]
		if j < 8:
			_rec(_balls, {"a": port, "b": Vector3(at3.x, 0.3, at3.y), "t0": gt + j * 0.03, "fl": flight, "col": col, "chain": shot == ST.SHOT_CHAIN, "k": j})
		_rec(_splashes, {"p": at3, "t0": gt + j * 0.03 + flight, "sk": 1.2 if shot == ST.SHOT_ROUND else 0.85})
	# the sign of the side the shot comes from, in the target's frame (the hull side that is struck)
	var ht: float = host._head(t)
	var perp := Vector2(-sin(ht), cos(ht))
	var sg := 1.0 if (p - tp).dot(perp) >= 0.0 else -1.0
	for j in nh:
		var lx := (_h(sk, 100 + j) - 0.5) * 0.7 * float(tdm["ln"])
		var ly: float = float(tdm["fb"]) * (0.45 + 0.4 * _h(sk, 200 + j))
		if shot == ST.SHOT_CHAIN:
			ly = float(tdm["fb"]) + float(tdm["mh"]) * (0.35 + 0.4 * _h(sk, 200 + j))
		var u := absf(lx) / (float(tdm["ln"]) * 0.5)
		var lz := sg * float(tdm["bm"]) * 0.5 * (1.0 - 0.55 * u * u) * (0.0 if shot == ST.SHOT_CHAIN else 1.0)
		var tlocal := Vector3(lx, ly, lz)
		var port: Vector3 = ports[j % ports.size()]
		if nm + j < 8 + 4:
			_rec(_balls, {"a": port, "b": _ship_pt(t, tlocal), "t0": gt + j * 0.03, "fl": flight, "col": col, "chain": shot == ST.SHOT_CHAIN, "k": nm + j})
		_rec(_hits, {"s": t, "l": tlocal, "sg": sg, "shot": shot, "t0": gt + j * 0.03 + flight, "armed": false, "seed": sk + j})


## The magazine goes: fireball, shock ring, pall and flying wreckage (the ship is already hidden by the view).
func _blast(s: int) -> void:
	var p: Vector2 = host._pos(s)
	_rec(_blasts, {"p": p, "t0": gt, "s": s})
	_count("blast")
	var sk: int = host.sim.tick * 13 + s
	var ln: float = _dims(s)["ln"]
	for j in 14:
		var ang := _h(sk, j) * TAU
		var sp := 8.0 + _h(sk, 50 + j) * 26.0
		_rec(_flot, {"p": Vector3(p.x, 4.0 + _h(sk, 90 + j) * 4.0, p.y), "v": Vector3(cos(ang) * sp, 14.0 + _h(sk, 120 + j) * 22.0, sin(ang) * sp),
			"t0": gt, "sz": Vector3(0.5 + _h(sk, 140 + j) * 0.9, 0.3, 2.0 + _h(sk, 160 + j) * ln * 0.12), "life": 34.0, "seed": j + s * 31})


## A ship goes down: her wreckage is left on the water.
func _sink(s: int) -> void:
	var p: Vector2 = host._pos(s)
	_count("sink")
	var sk: int = host.sim.tick * 17 + s
	var dm := _dims(s)
	var ln: float = dm["ln"]
	for j in 9:
		var ang := _h(sk, j) * TAU
		var rr := _h(sk, 40 + j) * ln * 0.35
		_rec(_flot, {"p": Vector3(p.x + cos(ang) * rr, 1.5, p.y + sin(ang) * rr), "v": Vector3(cos(ang) * 2.0, 3.0 + _h(sk, 70 + j) * 4.0, sin(ang) * 2.0),
			"t0": gt + 1.0 + _h(sk, 80 + j) * 4.0, "sz": Vector3(0.45 + _h(sk, 90 + j) * 0.5, 0.25, 1.5 + _h(sk, 100 + j) * ln * 0.08),
			"life": 40.0, "seed": j + s * 31})
	_rec(_splashes, {"p": p, "t0": gt + 0.5, "sk": 3.0})


# ------------------------------------------------------------------------------------------------ the frame

func update(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var sim = host.sim
	var sq: int = host.speed_q
	if sq > 0:
		gt += delta * maxf(float(sq) / 4.0, 0.0)
	low = Quality.is_low()
	_wind = host._wind_to()
	_drift = _wind * (2.0 + float(sim.w_str) * 0.03)
	_wd = view.look._wind_dir()
	_ws = view.look._wstr(sim)
	_lt = view.look._clock
	_cb = view.cam.global_transform.basis
	_ppm = maxf(view.vp_size().y / maxf(view.size, 1.0), 0.01)
	for m in [smoke_mat, flame_mat, flash_mat]:
		(m as ShaderMaterial).set_shader_parameter("cam_r", _cb.x)
		(m as ShaderMaterial).set_shader_parameter("cam_u", _cb.y)
		(m as ShaderMaterial).set_shader_parameter("cam_b", _cb.z)
	flame_mat.set_shader_parameter("t", gt)
	n_smoke = 0
	n_flame = 0
	n_flash = 0
	n_sph = 0
	n_box = 0
	n_disc = 0
	_watch_rigs()
	_do_flashes()
	_do_puffs()
	_do_balls()
	_do_splashes()
	_do_hits()
	_do_blasts()
	_do_flot()
	_do_masts()
	_do_boats()
	_do_ships()
	_commit()
	_prune()
	us_total += Time.get_ticks_usec() - t0


func _commit() -> void:
	var mm: MultiMesh = smoke_mmi.multimesh
	if n_smoke > 0 or mm.visible_instance_count > 0:
		mm.buffer = _sm
		mm.visible_instance_count = n_smoke
	mm = flame_mmi.multimesh
	if n_flame > 0 or mm.visible_instance_count > 0:
		mm.buffer = _fl
		mm.visible_instance_count = n_flame
	mm = flash_mmi.multimesh
	if n_flash > 0 or mm.visible_instance_count > 0:
		mm.buffer = _fh
		mm.visible_instance_count = n_flash
	mm = sph_mmi.multimesh
	if n_sph > 0 or mm.visible_instance_count > 0:
		mm.buffer = _sp
		mm.visible_instance_count = n_sph
	mm = box_mmi.multimesh
	if n_box > 0 or mm.visible_instance_count > 0:
		mm.buffer = _bx
		mm.visible_instance_count = n_box
	mm = disc_mmi.multimesh
	if n_disc > 0 or mm.visible_instance_count > 0:
		mm.buffer = _dc
		mm.visible_instance_count = n_disc


## Records whose time has run out go (each kind keeps its own life).
func _prune() -> void:
	_flashes = _flashes.filter(func(r): return gt - float(r["t0"]) < float(r.get("d", 0.2)) + 0.05)
	_puffs = _puffs.filter(func(r): return gt - float(r["t0"]) < float(r["life"]))
	_balls = _balls.filter(func(r): return gt - float(r["t0"]) < float(r["fl"]))
	_splashes = _splashes.filter(func(r): return gt - float(r["t0"]) < 4.2)
	_hits = _hits.filter(func(r): return gt - float(r["t0"]) < 2.6)
	_blasts = _blasts.filter(func(r): return gt - float(r["t0"]) < 7.0)
	_flot = _flot.filter(func(r): return gt - float(r["t0"]) < float(r["life"]))
	_masts = _masts.filter(func(r): return gt - float(r["t0"]) < 22.0)
	_boats = _boats.filter(func(r): return gt - float(r["t0"]) < 24.0)


## A mast goes by the board when the sim's rig share crosses 30 % downward (the rig mesh keeps the stump).
func _watch_rigs() -> void:
	var sim = host.sim
	for s in mini(sim.n_units, view.ships.size()):
		var rigf := float(sim.s_rig[s]) / maxi(sim.s_rig0[s], 1)
		if _rig_prev.has(s):
			var prev: float = _rig_prev[s]
			if prev >= 0.3 and rigf < 0.3 and sim.u_state[s] != SeaSim.S_SUNK:
				_mast_down(s)
		_rig_prev[s] = rigf
		# the corvus comes down on the prize's rail: a crash of splinters and dust where it bites
		var o: int = sim.s_grap[s]
		var down: bool = o >= 0 and o < sim.n_units and sim.s_boarder[s] != 0 and ST.stat(sim.s_type[s], "corvus") != 0 \
			and sim.tick - sim.s_cv_t[s] >= SeaSim.CORVUS_COOL
		if down and _cv_prev.has(s) and not bool(_cv_prev[s]):
			var m := _rail_mid(s, o)
			_rec(_flashes, {"p": m, "t0": gt + 0.35, "r": 1.6})
			_rec(_puffs, {"p": m, "dir": Vector2.ZERO, "t0": gt + 0.35, "life": 3.0, "r0": 1.2, "r1": 5.0, "roll": 0.0, "rise": 1.2, "a": 0.6,
				"col": Color(0.7, 0.62, 0.5), "code": 5.0})
			for k in 6:
				_rec(_flot, {"p": m, "v": Vector3((_h(sim.tick, k) - 0.5) * 8.0, 6.0 + _h(sim.tick, 9 + k) * 6.0, (_h(sim.tick, 20 + k) - 0.5) * 8.0),
					"t0": gt + 0.35, "sz": Vector3(0.3, 0.2, 1.0 + _h(sim.tick, 30 + k)), "life": 8.0, "seed": k + s})
			_count("corvus")
		_cv_prev[s] = down


func _mast_down(s: int) -> void:
	var sim = host.sim
	var ty: int = sim.s_type[s]
	var masts := SeaShip.masts_at(ty)
	if masts.is_empty():
		return
	var mi := 1 if masts.size() >= 2 else 0
	var dm := _dims(s)
	var ln: float = dm["ln"]
	var fb: float = dm["fb"]
	var mh: float = float(dm["mh"]) * SeaShip._mast_h(masts.size(), mi)
	var base := _ship_pt(s, Vector3(float(masts[mi]) * ln, fb, 0.0))
	var hd: float = host._head(s)
	var lee := Vector2(-sin(hd), cos(hd)) * (1.0 if _h(sim.tick, s) > 0.5 else -1.0)
	_rec(_masts, {"s": s, "base": base, "dir": lee, "len": mh, "w": maxf(0.6, float(dm["bm"]) * 0.07) * 1.3, "t0": gt})
	_rec(_splashes, {"p": Vector2(base.x, base.z) + lee * mh * 0.8, "t0": gt + 1.35, "sk": 2.4})
	_rec(_puffs, {"p": base + Vector3(0, mh * 0.2, 0), "dir": Vector2.ZERO, "t0": gt, "life": 4.0, "r0": 1.6, "r1": 6.0, "roll": 0.0, "rise": 1.5,
		"a": 0.55, "col": Color(0.55, 0.5, 0.45), "code": 2.0})
	_count("mast")


# ------------------------------------------------------------------------------------------------ the records, drawn

func _do_flashes() -> void:
	var floor_m := minf(FLASH_MIN_PX / _ppm, FLASH_MIN_M)
	for r in _flashes:
		var d: float = float(r.get("d", 0.2))
		var age := gt - float(r["t0"])
		if age < 0.0 or age > d:
			continue
		var p: Vector3 = r["p"]
		var rr: float = maxf(float(r["r"]), floor_m)
		if d > 0.3:
			rr *= MUZZLE_GAIN   # (the flash tile's bright part is a third of its quad)
			# a muzzle flash, every quality: a quick white core, an orange halo that fades as embers (the glow layer only above Low)
			var core := clampf(1.0 - age / 0.14, 0.0, 1.0)
			var ember := pow(clampf(1.0 - age / d, 0.0, 1.0), 1.4)
			_flash(p, rr * (0.9 + 0.5 * ember), 0.55 * ember + 0.45 * core, 0.0)
			if not low:
				_flash(p, rr * 0.55, 0.4 * ember + 0.7 * core, 1.0)
			_flash(p, rr * (0.2 + 0.3 * core), core, 2.0)
			continue
		var f := 1.0 - age / d
		_flash(p, rr * (0.8 + 0.4 * f), 0.34 * f * f, 0.0)
		_flash(p, rr * 0.45, 0.6 * f * f, 1.0)
		_flash(p, rr * 0.16, f * f, 2.0)


func _do_puffs() -> void:
	for r in _puffs:
		var age := gt - float(r["t0"])
		if age < 0.0:
			continue
		var life: float = float(r["life"])
		var f := age / life
		var dir: Vector2 = r["dir"]
		var p: Vector3 = r["p"]
		var roll: float = float(r["roll"]) * (1.0 - exp(-age * 1.4))
		var q := Vector2(p.x, p.z) + dir * roll + _drift * age * 1.4
		var rad := lerpf(float(r["r0"]), float(r["r1"]), 1.0 - (1.0 - f) * (1.0 - f))
		var a := float(r["a"]) * minf(age / float(r.get("ramp", 0.18)), 1.0) * (1.0 - f) * (1.0 - f)
		_smoke(Vector3(q.x, p.y + float(r["rise"]) * age, q.y), rad, a, float(r["code"]), r["col"])


func _do_balls() -> void:
	var rad := clampf(BALL_MIN_PX / _ppm, 0.55, 2.0)
	for r in _balls:
		var age := gt - float(r["t0"])
		var fl: float = float(r["fl"])
		if age < 0.0 or age >= fl:
			continue
		if low and int(r.get("k", 0)) % 3 != 0:
			continue   # (Low: one ball in three)
		var u := age / fl
		var a: Vector3 = r["a"]
		var b: Vector3 = r["b"]
		var dist := a.distance_to(b)
		var arc := clampf(dist * 0.045, 1.0, 9.0)
		var pos := a.lerp(b, u) + Vector3(0, arc * sin(PI * u), 0)
		var pos2 := a.lerp(b, maxf(u - 0.08, 0.0)) + Vector3(0, arc * sin(PI * maxf(u - 0.08, 0.0)), 0)
		var c: Color = r["col"]
		_ball(pos, rad, c)
		if bool(r["chain"]):
			_ball(pos + Vector3(0, 0.9, 0), rad * 0.8, c)
			_bar(pos, pos + Vector3(0, 0.9, 0), 0.12, c)
		_bar(pos2, pos, rad * 0.4, Color(c.r, c.g, c.b, 0.7))


## Splash column, droplets, a spreading foam ring and a little spray, from the impacts' water column (game/impacts3d.gd `_splash`),
## scaled to the toy ships: 4 s in all.
func _do_splashes() -> void:
	for r in _splashes:
		var age := gt - float(r["t0"])
		if age < 0.0:
			continue
		var p2: Vector2 = r["p"]
		var sk: float = float(r["sk"])
		var gy := _lift(p2)
		if age < 1.5:
			var f := age / 1.5
			var rise := sin(PI * minf(f * 1.15, 1.0))
			var hmax := (4.2 + 3.4 * _h(int(p2.x * 7.0), int(p2.y * 5.0))) * sk
			# a column of water: overlapping spheres, fat at the foot and tapering to a ragged crown, a mound of foam at its base
			var nsp := 7 if low else 11
			for j in nsp:
				var jf := float(j) / float(nsp - 1)
				var cy := gy + 0.2 + hmax * rise * jf * 0.9
				var rad := (0.45 + 1.7 * pow(1.0 - jf, 0.9)) * sk * (0.35 + 0.65 * rise)
				var wob := Vector2(cos(j * 2.1 + sk * 3.0 + p2.x), sin(j * 2.1 + sk * 3.0 + p2.y)) * 0.3 * jf * sk
				_ball(Vector3(p2.x + wob.x, cy, p2.y + wob.y), rad, Color(0.74 - 0.05 * jf, 0.87, 0.98, 0.8 * (1.0 - f * f)), 1.35)
			_ball(Vector3(p2.x, gy + 0.3, p2.y), 2.1 * sk * (0.5 + 0.5 * rise), Color(0.8, 0.9, 0.98, 0.75 * (1.0 - f * f)), 0.45)
		if age < 2.4 and not low:
			for j in 6:
				var ang := float(j) * 1.047 + sk
				var vy := 5.0 + 0.8 * float((j * 3) % 5)
				var tf := 2.0 * vy / G
				var tt := minf(age, tf)
				var h := maxf(vy * tt - 0.5 * G * tt * tt, 0.0)
				var out := (1.6 + 0.4 * float(j % 3)) * tt * sk * 0.8
				_ball(Vector3(p2.x + cos(ang) * out, gy + h + 0.2, p2.y + sin(ang) * out), 0.32 * sk, Color(0.9, 0.96, 1.0, clampf((tf + 1.0 - age) / 1.0, 0.0, 1.0)))
		if age < 4.0:
			var f3 := age / 4.0
			_disc(Vector3(p2.x, gy + 0.2, p2.y), (1.5 + 6.5 * f3) * sk, Color(0.82, 0.92, 1.0, 0.55 * (1.0 - f3)), true)
			_smoke(Vector3(p2.x, gy + 1.5 + 2.5 * f3 * sk, p2.y), (1.5 + 2.4 * f3) * sk, 0.28 * (1.0 - f3), 1.0, Color(0.85, 0.93, 1.0))


## Is the hull side of ship s that the sign `sg` names turned toward the camera?
func _side_faces_camera(s: int, sg: float) -> bool:
	var ht: float = host._head(s)
	var perp := Vector2(-sin(ht), cos(ht)) * sg
	var cp: Vector3 = view.cam.global_position
	var sp: Vector2 = host._pos(s)
	return (Vector2(cp.x, cp.z) - sp).dot(perp) > 0.0


## The brightness 0..1 of ship s's hull tint: a hit lights her for HIT_GLOW_S (SeaView3D tints her material with it).
func hit_glow(s: int) -> float:
	if not _hit_t.has(s):
		return 0.0
	return clampf(1.0 - (gt - float(_hit_t[s])) / HIT_GLOW_S, 0.0, 1.0)


## A hit, on every quality: when it lands the hull flares (a short orange tongue and flash, the hull's tint), a dark puff and splinter
## chips fly out (4 on Low, 7 above; canvas and spars for chain), and above Low a mark stays on the strake. The effect sits on the
## struck side when that side faces the camera, else it is raised to the deck line so it shows over the hull.
func _do_hits() -> void:
	var sim = host.sim
	for r in _hits:
		var age := gt - float(r["t0"])
		if age < 0.0:
			continue
		var s: int = r["s"]
		if s >= view.ships.size():
			continue
		if not bool(r["armed"]):
			r["armed"] = true
			var shot: int = r["shot"]
			var lc: Vector3 = r["l"]
			var near_side := _side_faces_camera(s, float(r["sg"]))
			r["near"] = near_side
			var tdm := _dims(s)
			var hp: Vector3 = lc if (near_side or shot == ST.SHOT_CHAIN) else Vector3(lc.x, float(tdm["fb"]) + 1.0, lc.z * 0.25)
			r["wp"] = _ship_pt(s, hp)
			_hit_t[s] = gt
			var wp0: Vector3 = r["wp"]
			_rec(_puffs, {"p": wp0, "dir": Vector2.ZERO, "t0": gt, "life": 3.0, "r0": 3.0, "r1": 9.0, "roll": 0.0, "rise": 1.4, "a": 0.6,
				"col": Color(0.42, 0.34, 0.28) if shot != ST.SHOT_GRAPE else Color(0.55, 0.3, 0.26), "code": float(int(_h(int(r["seed"]), 1) * 4.0))})
			_rec(_flashes, {"p": wp0, "t0": gt, "r": 6.0, "d": 0.3})
			if shot != ST.SHOT_CHAIN and not low:
				var arr: Array = _decals.get(s, [])
				arr.append({"lx": lc.x, "ly": lc.y, "lz": lc.z, "sg": r["sg"], "t0": gt, "sz": 2.0 + _h(int(r["seed"]), 5) * 1.2})
				if arr.size() > 14:
					arr.remove_at(0)
				_decals[s] = arr
			_count("hit")
		if age < 0.4:
			# the strike's flare: a short tongue of fire that shows through the rig (the flame shader is not depth-tested)
			var wf: Vector3 = r["wp"]
			_flame(wf + Vector3(0, 1.0, 0), (1.0 - age / 0.4) * 3.6, 1.0, float(int(r["seed"]) % 17), 0.0)
		if age > 1.6:
			continue
		var wp: Vector3 = r["wp"]
		var seed_i: int = r["seed"]
		var shot2: int = r["shot"]
		var side_w := Vector2(-sin(host._head(s)), cos(host._head(s))) * float(r["sg"])
		var chain: bool = shot2 == ST.SHOT_CHAIN
		var n := 4 if (chain or low) else 7
		for j in n:
			var sp := 3.0 + _h(seed_i, 10 + j) * 6.5
			var lat := (_h(seed_i, 30 + j) - 0.5) * 6.0
			var v := Vector3(side_w.x * sp - side_w.y * lat * 0.4, 8.0 + _h(seed_i, 50 + j) * 11.0, side_w.y * sp + side_w.x * lat * 0.4)
			if chain:
				v = Vector3(v.x * 0.5, 0.5 + _h(seed_i, 50 + j) * 2.0, v.z * 0.5)
			var p := wp + v * age + Vector3(0, -0.5 * G * age * age * (0.25 if chain else 1.0), 0)
			if p.y < 0.2:
				continue
			var spin := age * (5.0 + j) + j
			var bsz := Vector3(1.0, 1.0, 3.5 + _h(seed_i, 70 + j) * 2.5) if not chain else Vector3(4.5, 0.12, 3.5)
			var col := (WOOD if _h(seed_i, 90 + j) > 0.4 else WOOD_PALE) if not chain else CANVAS
			_box(p, Basis(Vector3(1, 0.4, 0.2).normalized(), spin), bsz, Color(col.r, col.g, col.b, clampf((1.6 - age) / 0.5, 0.0, 1.0)))
	# the marks that stay: a dark hole in the strake, a charred rim
	if low:
		return
	for sk in _decals.keys():
		var s2: int = sk
		if s2 >= view.ships.size() or sim.u_state[s2] == SeaSim.S_FLED:
			continue
		var root: Node3D = view.ships[s2]["root"]
		if not root.visible:
			continue
		for d in (_decals[sk] as Array):
			if gt - float(d["t0"]) < 0.0:
				continue
			var sg: float = d["sg"]
			var sz: float = d["sz"]
			var lp := Vector3(float(d["lx"]), float(d["ly"]), float(d["lz"]) + sg * 0.12)
			var wp2: Vector3 = root.transform * lp
			var b: Basis = root.transform.basis
			_box(wp2, b, Vector3(sz * 1.5, sz * 1.25, 0.16), Color(0.14, 0.1, 0.07))
			_box(wp2 + b.z * sg * 0.05, b, Vector3(sz * 0.85, sz * 0.7, 0.2), Color(0.03, 0.02, 0.02))


## The magazine's blast: shock ring on the water, fireball, white-hot core, a pall of dark smoke.
func _do_blasts() -> void:
	for r in _blasts:
		var age := gt - float(r["t0"])
		if age < 0.0:
			continue
		var p2: Vector2 = r["p"]
		var fa := age / 3.0
		var rr := 14.0 + 60.0 * sqrt(minf(fa, 1.0))
		var gy := _lift(p2)
		var fb := maxf(1.0 - fa * 1.5, 0.0)
		var cy := gy + 8.0 + 16.0 * minf(fa, 1.0)
		var c := Vector3(p2.x, cy, p2.y)
		_disc(Vector3(p2.x, gy + 0.3, p2.y), 20.0 + 120.0 * sqrt(minf(age / 4.0, 1.0)), Color(1, 1, 1, 0.7 * maxf(1.0 - age / 2.6, 0.0)), true)
		if fb > 0.0:
			_ball(c, rr * 0.9, Color(1.0, 0.5, 0.12, 0.75 * fb), 0.85)
			_ball(c + Vector3(0, rr * 0.1, 0), rr * 0.6, Color(1.0, 0.78, 0.3, 0.85 * fb), 0.85)
			_ball(c + Vector3(0, rr * 0.2, 0), rr * 0.3, Color(1.0, 1.0, 0.85, 0.95 * maxf(1.0 - fa * 3.0, 0.0)), 0.85)
			_flash(c, rr * 1.7, 0.5 * fb, 0.0)
			_flash(c, rr * 0.8, 0.7 * fb, 1.0)
		if fa > 0.12:
			var g := minf(age / 6.5, 1.0)
			for k in 8:
				var ang := k * 0.9 + float(int(r["s"]))
				var q := p2 + _drift * age * 2.5 + Vector2(cos(ang), sin(ang)) * (12.0 + 34.0 * minf(fa, 1.0))
				_smoke(Vector3(q.x, cy + age * 2.0 + float(k % 3) * 3.0, q.y), 16.0 + 26.0 * minf(fa, 1.0), 0.7 * (1.0 - g) * minf((fa - 0.12) * 4.0, 1.0),
					float(k % 4), Color(0.26, 0.24, 0.23))


## Flotsam and wreckage: thrown on a parabola, then riding the swell and drifting downwind, fading in the last 6 s.
func _do_flot() -> void:
	if low:
		return
	for r in _flot:
		var age := gt - float(r["t0"])
		if age < 0.0:
			continue
		var p0: Vector3 = r["p"]
		var v: Vector3 = r["v"]
		var life: float = float(r["life"])
		var sz: Vector3 = r["sz"]
		var seed_i: int = r["seed"]
		var tland := (v.y + sqrt(v.y * v.y + 2.0 * G * maxf(p0.y, 0.0))) / G
		var pos: Vector3
		var ang := float(seed_i) * 1.7 + minf(age, tland) * 3.0
		if age < tland:
			pos = p0 + v * age + Vector3(0, -0.5 * G * age * age, 0)
		else:
			var xl := p0.x + v.x * tland
			var zl := p0.z + v.z * tland
			var dr := (age - tland) * 0.6 * (0.5 + 0.5 * minf(1.0, (age - tland) * 0.5))
			var q := Vector2(xl, zl) + _drift * dr * 0.6 + Vector2(v.x, v.z) * 0.05 * (1.0 - exp(-(age - tland)))
			pos = Vector3(q.x, _lift(q) + 0.15, q.y)
		var a := clampf((life - age) / 6.0, 0.0, 1.0)
		var bob := Basis(Vector3.UP, ang) * Basis(Vector3.RIGHT, sin(age * 1.3 + seed_i) * 0.12)
		_box(pos, bob, sz, Color(WOOD.r, WOOD.g, WOOD.b, a) if seed_i % 3 != 0 else Color(WOOD_PALE.r, WOOD_PALE.g, WOOD_PALE.b, a))


## A mast falling over the side over 1.5 s (the foot slides out and settles on the water), then floating with its yard and a heap
## of canvas, drifting a little downwind, gone after 22 s.
func _do_masts() -> void:
	if low:
		return
	for r in _masts:
		var age := gt - float(r["t0"])
		if age < 0.0:
			continue
		var base: Vector3 = r["base"]
		var dir: Vector2 = r["dir"]
		var ln: float = r["len"]
		var w: float = r["w"]
		var fall := clampf(age / 1.5, 0.0, 1.0)
		var ang := PI * 0.5 * fall * fall
		var d3 := Vector3(dir.x, 0.0, dir.y)
		var swim := maxf(age - 1.5, 0.0)
		var dr := _drift * swim * 0.35
		var b0 := base + Vector3(dr.x, 0.0, dr.y) + d3 * ln * 0.45 * fall
		b0.y = lerpf(base.y, _lift(Vector2(b0.x, b0.z)) + 0.5, fall * fall)
		var axis := Vector3.UP * cos(ang) + d3 * sin(ang)
		var tip := b0 + axis * ln
		var a := clampf((22.0 - age) / 5.0, 0.0, 1.0)
		_bar(b0, tip, w, Color(WOOD.r, WOOD.g, WOOD.b, a))
		var mid := b0.lerp(tip, 0.62)
		var yard := d3.cross(Vector3.UP) * ln * 0.34
		_bar(mid - yard, mid + yard, w * 0.7, Color(WOOD_PALE.r, WOOD_PALE.g, WOOD_PALE.b, a))
		if fall >= 1.0:
			_box(b0.lerp(tip, 0.5) + Vector3(0, 0.1, 0), Basis(Vector3.UP, atan2(d3.x, d3.z)), Vector3(ln * 0.4, 0.12, ln * 0.45), Color(CANVAS.r, CANVAS.g, CANVAS.b, a))


## The fire ship's crew pulling away in their boat.
func _do_boats() -> void:
	if low:
		return
	for r in _boats:
		var age := gt - float(r["t0"])
		if age < 0.0:
			continue
		var bh := float(r["head"]) + PI * 0.75
		var bf := Vector2(cos(bh), sin(bh))
		var p0: Vector2 = r["p"]
		var bp := p0 + bf * (14.0 + age * 3.4)
		var a := clampf(1.0 - maxf(age - 18.0, 0.0) / 6.0, 0.0, 1.0)
		var y := _lift(bp) + 0.3
		var b := Basis(Vector3.UP, -atan2(bf.y, bf.x))
		_box(Vector3(bp.x, y + 0.4, bp.y), b, Vector3(7.0, 1.0, 2.6), Color(WOOD.r, WOOD.g, WOOD.b, a))
		_box(Vector3(bp.x, y + 0.95, bp.y), b, Vector3(5.5, 0.15, 1.9), Color(WOOD_PALE.r, WOOD_PALE.g, WOOD_PALE.b, a))
		var stroke := sin(age * 5.0) * 0.5
		for sg in [-1.0, 1.0]:
			var side: Vector3 = Vector3(-bf.y, 0.0, bf.x) * float(sg)
			var o: Vector3 = Vector3(bp.x, y + 1.1, bp.y) + side * 1.3
			_bar(o, o + side * 3.2 + Vector3(bf.x, -0.9, bf.y) * stroke * 2.0, 0.18, Color(0.3, 0.2, 0.1, a))


# ------------------------------------------------------------------------------------------------ the ships' own

## The effects of the sim's state: fire and smoke aboard, the foam over a sunk ship, the grapnel lines and the scuffle at the rails,
## the oars' splashes, the sea's spray in a gale.
func _do_ships() -> void:
	var sim = host.sim
	for s in mini(sim.n_units, view.ships.size()):
		var st: int = sim.u_state[s]
		if st == SeaSim.S_FLED:
			continue
		var ty: int = sim.s_type[s]
		var root: Node3D = view.ships[s]["root"]
		if st == SeaSim.S_SUNK:
			_foam(s)
			continue
		if not root.visible:
			continue
		var lv := 0.0
		if sim.s_burn[s] > 0:
			lv = clampf(float(sim.s_burn[s]) / SeaSim.FIRE_MAX, 0.12, 1.0)
		if ST.is_fire(ty) and sim.s_lit[s] >= 0:
			lv = maxf(lv, 0.95)
		if lv > 0.0:
			_fire(s, lv)
		if ST.is_galley(ty) and not low:
			_oar_splashes(s, ty, root)
	_ropes()


## Flames on the deck and in the rig by the fire's strength, embers, and a black column drifting downwind.
func _fire(s: int, lv: float) -> void:
	var sim = host.sim
	var dm := _dims(s)
	var ln: float = dm["ln"]
	var bm: float = dm["bm"]
	var fb: float = dm["fb"]
	var mh: float = dm["mh"]
	var ty: int = sim.s_type[s]
	var fire_ship: bool = ST.is_fire(ty) and sim.s_lit[s] >= 0
	var hd: float = host._head(s)
	var lean := 0.0
	var wl := _wind.rotated(-hd)
	var nf := 2 + int(lv * 7.0)
	if fire_ship:
		nf += 3
	if low:
		nf = 1
	var root: Node3D = view.ships[s]["root"]
	var cam_r := _cb.x
	for k in nf:
		var u := (float(k) + 0.5) / nf - 0.5
		var z := (_h(s, k) - 0.5) * bm * 0.4
		var fl := 1.0 + 0.25 * sin(gt * 9.0 + k * 2.1 + s)
		var w := (1.3 + lv * 2.4) * 0.5 * maxf(ln / 55.0, 1.0) * (1.4 if fire_ship else 1.0) * fl
		var wp: Vector3 = root.transform * Vector3(u * ln * 0.65, fb + 0.6, z)
		var lean_w := Vector3(wl.x, 0.0, wl.y)
		lean = (root.transform.basis * lean_w).dot(cam_r) * w * 1.2
		_flame(wp, w * 1.5, 0.95, float(k) + s * 3.0, lean)
		if not low and k % 2 == 0:
			_flash(wp + Vector3(0, w * 1.6, 0), w * 4.0, 0.12 + 0.1 * lv, 0.0)
	if low:
		_plume(s, lv, root, fb)
		return
	if lv > 0.3:
		var masts := SeaShip.masts_at(ty)
		for mi in mini(masts.size(), 1 + int(lv * 2.5)):
			var mx := float(masts[mi]) * ln
			var top := mh * SeaShip._mast_h(masts.size(), mi)
			for q in 2:
				var wp2: Vector3 = root.transform * Vector3(mx, fb + top * (0.3 + 0.35 * q + 0.1 * _h(s, mi * 7 + q)), 0.0)
				var fl2 := 1.0 + 0.3 * sin(gt * 11.0 + mi * 3.0 + q * 1.7)
				lean = (root.transform.basis * Vector3(wl.x, 0.0, wl.y)).dot(cam_r) * 1.2
				_flame(wp2, (1.4 + lv * 1.8) * 0.6 * maxf(ln / 55.0, 1.0) * fl2, 0.9, 7.0 + mi * 2.0 + q + s, lean)
	# embers: glowing flecks rising and drifting downwind
	var ne := 3 + int(lv * 6.0)
	for k in ne:
		var u := fposmod(gt * (0.55 + 0.3 * _h(s, 300 + k)) + _h(s, 400 + k), 1.0)
		var base: Vector3 = root.transform * Vector3((_h(s, 500 + k) - 0.5) * ln * 0.5, fb + 1.0, (_h(s, 600 + k) - 0.5) * bm * 0.3)
		var q := Vector2(base.x, base.z) + _drift * u * 7.0 + Vector2(sin(gt * 3.0 + k), cos(gt * 2.3 + k)) * 1.2
		_flash(Vector3(q.x, base.y + u * (10.0 + 14.0 * lv), q.y), 0.55, 0.9 * (1.0 - u), 1.0)
	_plume(s, lv, root, fb)


## The smoke column: dark puffs rising from the hull and bending downwind (a continuing effect: the puffs' phases run on gt).
func _plume(s: int, lv: float, root: Node3D, fb: float) -> void:
	var np := 3 + int(lv * 7.0)
	if low:
		np = 3 + int(lv * 3.0)
	var base: Vector3 = root.transform * Vector3(0.0, fb + 2.0, 0.0)
	for k in np:
		var u := fposmod(gt * 0.25 + float(k) / np + _h(s, 700 + k) * 0.08, 1.0)
		var q := Vector2(base.x, base.z) + _drift * u * (14.0 + 20.0 * lv) + Vector2(sin(k * 1.3 + gt * 0.8), cos(k * 0.9 + gt * 0.6)) * 2.0
		var rad := (2.2 + u * (8.0 + lv * 7.0)) * (0.8 + lv * 0.5)
		_smoke(Vector3(q.x, base.y + u * (16.0 + 26.0 * lv), q.y), rad, (0.42 + 0.34 * lv) * sin(PI * u), float(k % 4), Color(0.17, 0.15, 0.14))


## The water over a ship that has gone down: a boil of foam, a ring, and bubbles breaking the surface; a blown ship's is wider.
func _foam(s: int) -> void:
	var sim = host.sim
	var te: int = sim.s_end_t[s]
	if te < 0:
		return
	var age := float(sim.tick - te) * 0.1
	if age > 26.0:
		return
	var dm := _dims(s)
	var ln: float = dm["ln"]
	var blown: bool = sim.s_blown[s] != 0
	var p: Vector2 = host._pos(s)
	var gy := _lift(p) + 0.25
	var k := 1.5 if blown else 1.0
	var a := 0.6 * (1.0 - smoothstep(10.0, 26.0, age))
	_disc(Vector3(p.x, gy, p.y), ln * 0.55 * k * (0.5 + 0.6 * minf(age / 8.0, 1.0)), Color(FOAM.r, FOAM.g, FOAM.b, a))
	if age < 14.0:
		_disc(Vector3(p.x, gy + 0.05, p.y), (ln * 0.4 + age * 1.5) * k, Color(FOAM.r, FOAM.g, FOAM.b, 0.55 * (1.0 - age / 14.0)), true)
	if low:
		return
	if age < 10.0:
		var hd: float = host._head(s)
		var fwd := Vector2(cos(hd), sin(hd))
		var sd := Vector2(-fwd.y, fwd.x)
		for j in 9:
			var u := fposmod(age * 0.55 + float(j) * 0.173, 1.0)
			var q := p + fwd * (_h(s, j) - 0.5) * ln * 0.7 + sd * (_h(s, 30 + j) - 0.5) * float(dm["bm"]) * 0.9
			_disc(Vector3(q.x, gy + 0.1, q.y), 0.6 + 1.6 * u, Color(1, 1, 1, 0.8 * (1.0 - u) * (1.0 - age / 10.0)))
			if u < 0.3:
				_ball(Vector3(q.x, gy + 0.2 + u * 5.0, q.y), 0.3, Color(0.9, 0.96, 1.0, 0.8 * (1.0 - u / 0.3)))


## A galley's blades biting the water: a white blob and a flick of spray at each blade on the pull stroke.
func _oar_splashes(s: int, ty: int, root: Node3D) -> void:
	var sim = host.sim
	var rt := Oars.rate(sim, s)
	if rt <= 0.0:
		return
	var clock: float = view._clock
	var prs := Oars.pairs(ty)
	for k in prs:
		var phase := clock * rt + float(k) * 0.55
		var cs := cos(phase)
		if cs > -0.25:
			continue
		for si in 2:
			var xf := Oars.oar_transform(ty, view.VIS3, rt, clock, k, si)
			var tip: Vector3 = root.transform * (xf.origin + xf.basis.z * 0.97)
			var q := Vector2(tip.x, tip.z)
			var amt := clampf((-cs - 0.25) / 0.75, 0.0, 1.0)
			_disc(Vector3(q.x, _lift(q) + 0.3, q.y), 1.1 + 0.8 * amt, Color(1, 1, 1, 0.55 * amt))
			if amt > 0.7:
				_ball(Vector3(q.x, _lift(q) + 0.6 + (amt - 0.7) * 3.0, q.y), 0.3, Color(0.92, 0.97, 1.0, 0.85))


## The grapnel lines between grappled hulls (thrown over 0.5 s on the event), and the scuffle at the rails: puffs of musket smoke and
## flickers of steel.
func _ropes() -> void:
	var sim = host.sim
	for s in sim.n_units:
		var o: int = sim.s_grap[s]
		if o < 0 or o >= view.ships.size() or s >= view.ships.size():
			continue
		if not (o > s or sim.s_grap[o] != s):
			continue
		if sim.u_state[s] == SeaSim.S_SUNK or sim.u_state[o] == SeaSim.S_SUNK:
			continue
		var pa: Vector2 = host._draw_pos(s)
		var pb: Vector2 = host._draw_pos(o)
		var dab := pb - pa
		var dl := maxf(dab.length(), 0.01)
		var dn := dab / dl
		var da := _dims(s)
		var db := _dims(o)
		var thrown := clampf((gt - float(_grap_t.get(s, -99.0))) / 0.5, 0.0, 1.0)
		var ha := Vector2(cos(host._head(s)), sin(host._head(s)))
		if not low:
			for k in 4:
				var off := (float(k) - 1.5) * 0.28
				var a2 := pa + dn * float(da["bm"]) * 0.45 + ha * off * float(da["ln"]) * 0.5
				var b2 := pb - dn * float(db["bm"]) * 0.45 + ha * off * float(db["ln"]) * 0.5
				var ya := float(da["fb"]) + 1.0
				var yb := float(db["fb"]) + 1.0
				var pa3 := Vector3(a2.x, ya, a2.y)
				var pb3 := pa3.lerp(Vector3(b2.x, yb, b2.y), thrown)
				var prev := pa3
				for seg in 4:
					var u := float(seg + 1) / 4.0
					var q := pa3.lerp(pb3, u)
					q.y -= sin(PI * u) * 1.2 * (1.0 - thrown * 0.6)
					_bar(prev, q, 0.26, Color(0.58, 0.46, 0.3))
					prev = q
				if thrown > 0.95:
					_ball(pb3, 0.45, Color(0.18, 0.17, 0.17))
		var m := (pa + pb) * 0.5
		var my := (float(da["fb"]) + float(db["fb"])) * 0.5 + 1.5
		for k in 4:
			var u := fposmod(gt * 0.8 + float(k) * 0.25 + _h(s, k) * 0.2, 1.0)
			var q := m + Vector2(sin(k * 2.4 + gt * 2.0), cos(k * 1.7 + gt * 1.3)) * (1.8 + float(k % 3) * 1.6) + ha * (float(k) - 1.5) * 3.0
			_smoke(Vector3(q.x, my + u * 5.0, q.y), 1.2 + u * 2.6, 0.55 * sin(PI * u), float(k % 4), Color(0.9, 0.9, 0.9))
		for k in 3:
			var fl := absf(sin(gt * 13.0 + k * 2.3 + s))
			var q2 := m + Vector2(cos(gt * 7.0 + k * 2.4), sin(gt * 9.0 + k * 1.1)) * (2.5 + k * 1.5)
			if fl > 0.55 and not low:
				_flash(Vector3(q2.x, my + 0.5, q2.y), 1.3, fl * 0.8, 1.0)


# ------------------------------------------------------------------------------------------------ the flag

## The ensign's colour and hoist (0 at the foot of the staff .. 1 at its head) for ship s: on a strike or a capture the old colours come
## down over 1.2 s and the new go up over 1.2 s; otherwise `final`, hoisted.
func ensign(s: int, final: Color) -> Array:
	var t0: float = float(_flag_t.get(s, -99.0))
	var age := gt - t0
	if t0 < -90.0 or age >= 2.4 or age < 0.0:
		return [final, 1.0]
	var from: Color = _flag_from.get(s, final)
	if age < 1.2:
		return [from, 1.0 - age / 1.2]
	return [final, (age - 1.2) / 1.2]
