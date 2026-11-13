extends Node3D
## The weather's look at sea (stage D3, S12; docs/design/sea.md "The 3D sea view, stage D3"): the scenario's `weather` string (the
## campaign's season, the custom battle's Sky; the same string the sea sim's rules and the HUD's chip read) through game/weather.gd's
## spec, as the land's game/weather3d.gd and game/weather_layer.gd show it. View only; nothing here writes the sim.
## - the grade, the veil and the lightning: the land's WeatherLayer itself, one CanvasLayer UNDER the HUD and the ship bars (layer -1:
##   over the 3D scene, below the default canvas), its own precipitation left off;
## - the precipitation: one MultiMesh of streaks or flakes (game/weather_precip3d.gdshader), a volume that follows the camera's
##   target, its fall and wind scaled with the zoom so a drop crosses the screen as fast at 3,000 m as at 100 m, the slant from the
##   sim's wind; a quarter of the drops on Graphics Low;
## - the depth fog: the environment's, but CAPPED (MAX_FOG): the sea sim has no sight and the 2D screen draws every ship in every
##   weather, so the 3D screen never hides one (the weather rules only shorten the guns' reach: wx_sight); fog and rain veil the far
##   fleet, they never reveal less or more than the rules allow;
## - fog banks: soft billboards low over the water drifting downwind, each at most BANK_A opaque (a stack of three still shows a ship);
## - the wind on the water: short pale streaks running downwind, in any weather with a wind;
## - the gale: the swell and the hulls' pitch and roll scaled (Swell.wx_k), the water darker with more whitecaps (the water shader's
##   wx_dark / wx_caps), spray off the bows of ships under way, the lightning's flash lifting the water.

const Weather := preload("res://game/weather.gd")
const WeatherLayer := preload("res://game/weather_layer.gd")
const SeaShip := preload("res://game/sea_ship3d.gd")
const Swell := preload("res://game/sea_swell3d.gd")
const Quality := preload("res://game/quality.gd")
const GunSmoke := preload("res://game/gun_smoke.gd")
const SeaFx := preload("res://game/sea_fx3d.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const PRECIP_SHADER := preload("res://game/weather_precip3d.gdshader")
const SMOKE_SHADER := preload("res://game/sea_smoke3d.gdshader")

const RAIN_MAX := 5000
const SNOW_MAX := 6000
const MAX_FOG := 0.6           # the depth fog's opacity never passes this: no ship is hidden
const BANK_A := 0.22           # a fog bank's opacity
const BANKS_MAX := 40
const SPRAY_MAX := 60
const STREAKS_MAX := 150
const STREAK_EVERY := 0.05

var view
var host
var spec: Dictionary = {}
var kind := "clear"
var layer: CanvasLayer = null          # the land's WeatherLayer (grade, veil, lightning)
var precip_mmi: MultiMeshInstance3D
var precip_mat: ShaderMaterial
var precip_n := 0
var bank_mmi: MultiMeshInstance3D
var bank_mat: ShaderMaterial
var _bbuf := PackedFloat32Array()
var streak_mi: MeshInstance3D
var _streak_mesh := ImmediateMesh.new()
var _streak_t := -9.0
var banks_n := 0
var spray_n := 0
var streaks_n := 0
var fog_cap := 0.0
var storm_k := 1.0
var _t := 0.0
var flash := 0.0
var _seed := 1


## True for a string that draws anything (a clear day with no season builds nothing at all).
static func wants(w: String) -> bool:
	return not Weather.is_clear(Weather.spec(w))


## The weather's swell scale (1 on a calm or clear day).
static func swell_k(s: Dictionary) -> float:
	if bool(s["storm"]):
		return 2.0 if float(s["storm_k"]) > 1.0 else 1.6
	match str(s["kind"]):
		"downpour", "blizzard":
			return 1.35
		"rain":
			return 1.15
		"fog":
			return 0.8
	return 1.0


## How much darker the water is under this sky (0..1).
static func dark_of(s: Dictionary) -> float:
	match str(s["kind"]):
		"overcast":
			return 0.25
		"drizzle":
			return 0.3
		"rain":
			return 0.45
		"downpour":
			return 0.7
		"storm":
			return 0.85
		"tempest":
			return 1.0
		"lightsnow", "snow":
			return 0.2
		"blizzard":
			return 0.45
		"fog":
			return 0.15
	return 0.0


func setup(p_view, w: String) -> void:
	view = p_view
	host = view.host
	spec = Weather.spec(w)
	kind = str(spec["kind"])
	_seed = int(host.seed_value) if host.get("seed_value") != null else 1
	var low := Quality.is_low()
	storm_k = swell_k(spec)
	Swell.wx_k = storm_k
	var env: Environment = view.env
	if Weather.is_clear(spec):
		return
	# the screen: grade, veil, lightning (the land's layer, under the HUD, its own rain off: ours is in the world)
	var wl := WeatherLayer.new()
	add_child(wl)
	wl.setup(host, spec, _seed)
	wl.v3d = true
	wl.precip_on = false
	if wl._precip != null:
		wl._precip.visible = false
	wl.layer = -1
	layer = wl
	# the water
	var mat: ShaderMaterial = view.look.water3d_mat
	mat.set_shader_parameter("wx_dark", dark_of(spec))
	mat.set_shader_parameter("wx_caps", (clampf((storm_k - 1.0) * 1.4, 0.0, 1.0) if not low else 0.0))
	# the fog (capped)
	var fog_m: float = spec["fog_m"]
	if fog_m > 0.0:
		fog_cap = clampf(0.8 - fog_m / 1000.0, 0.3, MAX_FOG)
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		var fc: Color = spec["veil"]
		env.fog_light_color = Color(fc.r, fc.g, fc.b)
		env.fog_density = fog_cap
		env.fog_depth_curve = 1.0
	_build_precip(low)
	_build_banks(low)
	if not low and float(spec["wind"]) > 0.0:
		streak_mi = MeshInstance3D.new()
		streak_mi.mesh = _streak_mesh
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.vertex_color_use_as_albedo = true
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		sm.render_priority = 1
		streak_mi.material_override = sm
		streak_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		streak_mi.extra_cull_margin = 8192.0
		add_child(streak_mi)


func _build_precip(low: bool) -> void:
	var rain: float = spec["rain"]
	var snow: float = spec["snow"]
	if rain <= 0.0 and snow <= 0.0:
		return
	var n := int((RAIN_MAX if rain > 0.0 else SNOW_MAX) * maxf(rain, snow) * (0.25 if low else 1.0))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = SeaFx.card_quad()
	mm.instance_count = n
	var buf := PackedFloat32Array()
	buf.resize(n * 12)
	for i in n:
		buf[i * 12] = 1.0
		buf[i * 12 + 5] = 1.0
		buf[i * 12 + 10] = 1.0
	mm.buffer = buf
	mm.custom_aabb = AABB(Vector3(-4000, -1000, -4000), Vector3(12000, 3000, 12000))
	precip_mat = ShaderMaterial.new()
	precip_mat.shader = PRECIP_SHADER
	var is_snow := snow > 0.0
	precip_mat.set_shader_parameter("snow", 1.0 if is_snow else 0.0)
	precip_mat.set_shader_parameter("count", float(n))
	precip_mat.set_shader_parameter("col", Color(1.0, 1.0, 1.0, 0.9) if is_snow else Color(0.82, 0.88, 0.98, 0.4))
	precip_mmi = MultiMeshInstance3D.new()
	precip_mmi.multimesh = mm
	precip_mmi.material_override = precip_mat
	precip_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	precip_mmi.extra_cull_margin = 16384.0
	add_child(precip_mmi)
	precip_n = n


func _build_banks(low: bool) -> void:
	var fog_m: float = spec["fog_m"]
	var want := 0
	if kind == "fog":
		want = BANKS_MAX
	elif fog_m > 0.0:
		want = 10 + int(14.0 * (1.0 - clampf(fog_m / 900.0, 0.0, 1.0)))
	if want <= 0 and not (bool(spec["storm"]) and not low):
		return
	var cap_n := want + SPRAY_MAX
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = SeaFx.card_quad()
	mm.instance_count = cap_n
	mm.custom_aabb = AABB(Vector3(-1000, -60, -1000), Vector3(view.field.x + 2000, 300, view.field.y + 2000))
	mm.visible_instance_count = 0
	bank_mat = ShaderMaterial.new()
	bank_mat.shader = SMOKE_SHADER
	bank_mat.set_shader_parameter("tex", GunSmoke.texture())
	bank_mmi = MultiMeshInstance3D.new()
	bank_mmi.multimesh = mm
	bank_mmi.material_override = bank_mat
	bank_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bank_mmi.extra_cull_margin = 4096.0
	add_child(bank_mmi)
	_bbuf = SeaFx._init_buf(cap_n, 20)
	banks_n = want


func _h(a: int, b: int) -> float:
	return SeaFx._h(a, b)


## Every frame after the camera is placed (SeaView3D.update).
func update(delta: float) -> void:
	_t += delta
	if layer == null:
		return
	var cam: Camera3D = view.cam
	var b := cam.global_transform.basis
	var gt: float = view.fx.gt
	var sim = host.sim
	var wind_to: Vector2 = host._wind_to()
	flash = float(layer.flash)
	view.look.water3d_mat.set_shader_parameter("wx_flash", flash)
	var tgt := Vector3(view.target.x, 0.0, view.target.y)
	var sz: float = view.size
	var e := deg_to_rad(view.tilt)
	if precip_mat != null:
		var k := clampf(sz / 160.0, 1.0, 12.0)
		var is_snow := float(spec["snow"]) > 0.0
		var span: float = sz * (view.vp_size().x / maxf(view.vp_size().y, 1.0))
		var depth_m := sz / maxf(sin(e), 0.3)
		var hh := 80.0
		var wv := wind_to * (4.0 + 26.0 * float(spec["wind"]) * (0.5 + float(sim.w_str) / 100.0)) * k * (0.45 if is_snow else 1.0)
		if float(spec["wind"]) <= 0.0:
			wv = wind_to * 2.0 * k
		precip_mat.set_shader_parameter("centre", tgt)
		precip_mat.set_shader_parameter("box", Vector3(span * 1.25 + 20.0, hh, depth_m * 1.25 + 20.0))
		precip_mat.set_shader_parameter("y0", -2.0)
		precip_mat.set_shader_parameter("t", gt)
		precip_mat.set_shader_parameter("fall", (7.0 if is_snow else 38.0) * k)
		precip_mat.set_shader_parameter("wind", wv)
		precip_mat.set_shader_parameter("size", sz * ((0.0032 if kind == "blizzard" else 0.0025) if is_snow else 0.011))
		precip_mat.set_shader_parameter("cam_r", b.x)
		precip_mat.set_shader_parameter("cam_u", b.y)
	var fog_m: float = spec["fog_m"]
	if fog_m > 0.0:
		var env: Environment = view.env
		var d := cam.transform.origin.distance_to(tgt)
		env.fog_depth_begin = maxf(d - 60.0, 0.0)
		env.fog_depth_end = env.fog_depth_begin + fog_m * 2.0
		env.fog_density = fog_cap
	if bank_mmi != null:
		_update_banks(b, gt, wind_to)
	if streak_mi != null and _t - _streak_t >= STREAK_EVERY:
		_streak_t = _t
		_update_streaks(gt, wind_to)


func _update_banks(b: Basis, gt: float, wind_to: Vector2) -> void:
	var sim = host.sim
	bank_mat.set_shader_parameter("cam_r", b.x)
	bank_mat.set_shader_parameter("cam_u", b.y)
	bank_mat.set_shader_parameter("cam_b", b.z)
	var n := 0
	var fcol := Color(spec["veil"])
	var tintc := Color(fcol.r * 0.5 + 0.5, fcol.g * 0.5 + 0.5, fcol.b * 0.5 + 0.5)
	var w: Vector2 = view.field + Vector2(900, 900)
	for i in banks_n:
		var r1 := _h(_seed, i)
		var r2 := _h(_seed, 100 + i)
		var r3 := _h(_seed, 200 + i)
		var speed := 2.0 + 3.0 * float(sim.w_str) / 100.0
		var p := Vector2(r1 * w.x, r2 * w.y) + wind_to * speed * gt
		p = Vector2(fposmod(p.x, w.x), fposmod(p.y, w.y)) - Vector2(450, 450)
		var rad := 90.0 + 170.0 * r3
		var breathe := 0.8 + 0.2 * sin(gt * 0.15 + r1 * 12.0)
		# (an edge fade where the bank wraps round the field's border)
		var edge := minf(minf(fposmod(p.x + 450.0, w.x), w.x - fposmod(p.x + 450.0, w.x)), minf(fposmod(p.y + 450.0, w.y), w.y - fposmod(p.y + 450.0, w.y)))
		var a := BANK_A * breathe * clampf(edge / 150.0, 0.0, 1.0) * (1.0 if kind == "fog" else 0.7)
		_put(n, Vector3(p.x, 9.0 + 14.0 * r3, p.y), rad, a, 8.0, tintc)
		n += 1
	# spray off the bows of ships under way in a gale (a continuing effect: phases on the game clock)
	spray_n = 0
	if bool(spec["storm"]) and not Quality.is_low():
		for s in mini(sim.n_units, view.ships.size()):
			if sim.u_state[s] != SeaSim.S_SAIL or sim.s_spd[s] < 40:
				continue
			var root: Node3D = view.ships[s]["root"]
			if not root.visible:
				continue
			var dm := SeaShip.dims(sim.s_type[s], view.VIS3)
			var ln: float = dm["ln"]
			for k in 3:
				if n >= _bbuf.size() / 20 or spray_n >= SPRAY_MAX:
					break
				var u := fposmod(gt * 0.9 + float(k) / 3.0 + _h(s, k) * 0.3, 1.0)
				var bow: Vector3 = root.transform * Vector3(ln * (0.5 - 0.03 * k), 0.8, (_h(s, 10 + k) - 0.5) * float(dm["bm"]) * 0.6)
				var q := Vector2(bow.x, bow.z) + wind_to * u * 6.0
				_put(n, Vector3(q.x, bow.y + 4.0 * sin(PI * u) * (1.0 + 0.5 * storm_k), q.y), 1.0 + 2.2 * u, 0.55 * sin(PI * u), float(k % 4), Color(1, 1, 1))
				n += 1
				spray_n += 1
	var mm := bank_mmi.multimesh
	mm.buffer = _bbuf
	mm.visible_instance_count = n


func _put(i: int, p: Vector3, r: float, a: float, code: float, col: Color) -> void:
	var o := i * 20
	_bbuf[o + 3] = p.x
	_bbuf[o + 7] = p.y
	_bbuf[o + 11] = p.z
	_bbuf[o + 12] = col.r
	_bbuf[o + 13] = col.g
	_bbuf[o + 14] = col.b
	_bbuf[o + 15] = 1.0
	_bbuf[o + 16] = r
	_bbuf[o + 17] = a
	_bbuf[o + 18] = code
	_bbuf[o + 19] = 0.0


## The wind on the water: short pale streaks running downwind in a window round the camera's target, their length and width constant on the
## screen, each fading in and out over its own cycle; the more wind, the more of them.
func _update_streaks(gt: float, wind_to: Vector2) -> void:
	var sim = host.sim
	var sz: float = view.size
	var wnd := clampf(sz * 1.5, 200.0, 4200.0)
	var n := mini(STREAKS_MAX, 20 + int(130.0 * float(spec["wind"]) * (0.4 + float(sim.w_str) / 100.0)))
	streaks_n = n
	var ctr: Vector2 = view.target
	var sd := Vector2(-wind_to.y, wind_to.x)
	var mpp: float = view.metres_per_px()
	var ln := mpp * 34.0
	var wd := mpp * 1.4
	var speed := 4.0 + 6.0 * float(sim.w_str) / 100.0
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var wd_dir: Vector2 = view.look._wind_dir()
	var ws: float = view.look._wstr(sim)
	var lt: float = view.look._clock
	var alpha := 0.22 + 0.2 * float(spec["wind"])
	for i in n:
		var cyc := gt * 0.1 + _h(_seed, 300 + i)
		var cid := int(floor(cyc))
		var u := cyc - float(cid)
		var bx := _h(_seed + cid, i) * wnd
		var bz := _h(_seed + cid, 500 + i) * wnd
		var q := Vector2(bx, bz) + wind_to * speed * u * 10.0
		q = ctr + Vector2(fposmod(q.x - ctr.x + wnd * 0.5, wnd), fposmod(q.y - ctr.y + wnd * 0.5, wnd)) - Vector2(wnd * 0.5, wnd * 0.5)
		if q.x < -300.0 or q.y < -300.0 or q.x > view.field.x + 300.0 or q.y > view.field.y + 300.0:
			continue
		var l2 := ln * (0.6 + 0.8 * _h(_seed, 700 + i))
		var a := alpha * sin(PI * u)
		var c := Color(1, 1, 1, a)
		var c0 := Color(1, 1, 1, 0.0)
		var p0 := q - wind_to * l2 * 0.5
		var p1 := q + wind_to * l2 * 0.5
		var y0 := 0.5 + Swell.sample(p0, lt, wd_dir, ws, 1.0).x
		var y1 := 0.5 + Swell.sample(p1, lt, wd_dir, ws, 1.0).x
		var sw := sd * wd * 0.5
		var v0 := Vector3(p0.x + sw.x, y0, p0.y + sw.y)
		var v1 := Vector3(p0.x - sw.x, y0, p0.y - sw.y)
		var v2 := Vector3(q.x - sw.x * 1.4, (y0 + y1) * 0.5, q.y - sw.y * 1.4)
		var v3 := Vector3(q.x + sw.x * 1.4, (y0 + y1) * 0.5, q.y + sw.y * 1.4)
		var v4 := Vector3(p1.x - sw.x, y1, p1.y - sw.y)
		var v5 := Vector3(p1.x + sw.x, y1, p1.y + sw.y)
		for tri in [[v0, v1, v2, c0, c0, c], [v0, v2, v3, c0, c, c], [v3, v2, v4, c, c, c0], [v3, v4, v5, c, c0, c0]]:
			for j in 3:
				verts.append(tri[j])
				cols.append(tri[3 + j])
	_streak_mesh.clear_surfaces()
	if verts.is_empty():
		return
	_streak_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in verts.size():
		_streak_mesh.surface_set_color(cols[i])
		_streak_mesh.surface_add_vertex(verts[i])
	_streak_mesh.surface_end()


## Graphics went Low mid-battle: a quarter of the drops, no streaks, no spray, no extra whitecaps.
func apply_quality() -> void:
	if precip_mmi != null and precip_n > 4:
		var n := maxi(1, precip_n / 4)
		precip_mmi.multimesh.visible_instance_count = n
		precip_mat.set_shader_parameter("count", float(n))
		precip_n = n
	if streak_mi != null:
		streak_mi.visible = false
	view.look.water3d_mat.set_shader_parameter("wx_caps", 0.0)
