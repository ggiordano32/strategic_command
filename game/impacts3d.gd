extends Node3D
## The 3D battle view's stones, balls, chips, shadows and dust (2026-11-07; docs/design/art_pipeline.md "Men on the walk surface and
## stones with depth"; the owner: "The exploding rocks look good, except they are drawn over the houses, so when they fall between the
## houses and you are viewing from the side, it looks odd as it floats over the houses and hits the floor (which we can't see) and
## disappears" and "The boulders are actually drawn over everything, so landing and rolling in an enemy army is a bit odd"). View only:
## it reads what the overlay's _draw_impacts and _draw_fx drew over the scene (the sim's fx_* ring of landed stones and balls, the
## overlay's aged blasts, dust and chips) and draws it in the 3D scene, as game/fx3d.gd does the smoke, so depth hides it behind a house
## or a line of men:
## - the stones, balls and chips: one MultiMesh of little spheres (game/fx_stone3d.gdshader), a stone at its place on its run, its
##   chips falling to the foot, a sinking one lower and darker;
## - the shadows and the dust rings: one MultiMesh of ground discs (game/fx_disc3d.gdshader): the blob under a stone in the air (the
##   projectile layer's flying stones too) and the ring where one came down;
## - the dust, the blast's flash and smoke: billboards with depth, appended to the smoke's MultiMesh (Fx3D takes `puffs`).
## While this node is alive the overlay draws none of these (Overlay.impacts3d). No node per stone.

const STONE_SHADER := preload("res://game/fx_stone3d.gdshader")
const DISC_SHADER := preload("res://game/fx_disc3d.gdshader")
const CLOD_SHADER := preload("res://game/fx_clod3d.gdshader")
const GroundPalette := preload("res://game/ground_palette.gd")
const BoardView := preload("res://game/board_view.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Overlay := preload("res://game/overlay.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Quality := preload("res://game/quality.gd")

const SPH_MAX := 560
const CLOD_MAX := 240
const DISC_MAX := 360
const PUFF_MAX := 200
const PUFF_STRIDE := 6
const COL_STONE := Color(0.5, 0.47, 0.42)
const COL_IRON := Color(0.17, 0.16, 0.16)
const COL_SMOKE := Color(0.5, 0.5, 0.52)

var view
var ov
var ppm := 10.0
var sph_mmi: MultiMeshInstance3D
var sph_mat: ShaderMaterial
var clod_mmi: MultiMeshInstance3D
var clod_mat: ShaderMaterial
var _clod := PackedFloat32Array()
var disc_mmi: MultiMeshInstance3D
var disc_mat: ShaderMaterial
var _sph := PackedFloat32Array()
var _disc := PackedFloat32Array()
## The puffs of the frame for Fx3D: PUFF_STRIDE floats each (x, y, z m; radius m; alpha; the smoke atlas's code).
var puffs := PackedFloat32Array()
## What the last frame drew (the tests and the build line).
var n_sph := 0
var n_clod := 0
var n_fan := 0
var n_disc := 0
var n_puff := 0
var n_fly := 0
var us_total := 0
## The impact pool (2026-11-13, "Impact effects"): the clods, splashes, splinters and scars of the balls and stones that landed, a fixed
## ring of IMP_MAX records the view fills the first time it sees a sim landing (never state, never read by the sim: a replay or a late
## joiner sees the same from the same ticks).
const IMP_MAX := 24
const IK_EARTH := 0        # a ball or stone on open ground (size: 0 ball, 1 stone)
const IK_WATER := 1        # ... in the water: a white column
const IK_STONE := 2        # a work's stone face: pale chips
const IK_WOOD := 3         # a gate, a palisade or a building: splinters
const GK_EARTH := 0
const GK_STREET := 1
const SCAR_TICKS := 200.0  # a scar fades over 20 s
var _ik := PackedInt32Array()
var _isz := PackedInt32Array()
var _it := PackedInt32Array()
var _isd := PackedInt32Array()
var _ipos := PackedVector3Array()   # x, z m; y the face height m (a strike) or 0
var _igk := PackedByteArray()       # the ground an earth record struck: 0 earth, 1 a street or paving (GK_*)
var _idir := PackedVector2Array()
var _ihead := 0
var _regt := PackedInt32Array()
var _wetk := PackedByteArray()
var n_imp := 0                      # live records drawn the last frame (tests)
var n_regd := 0                     # landings registered since the layer began (tests)
var _low := false
var _on := true   # --impact-fx=0 (a testing aid, and the bench's "before"): the 2026-11-13 effects off
var _low_n := 0
## The weather's reading (View-side: Battle.wx_spec): mud 0-1 darkens the clods and shrinks the dust, cover 0-1 whitens them, wind drifts the dust.
var _mud := 0.0
var _cover := 0.0
var _wind := 0.0
var dust_k := 1.0
## The ground's colours (2026-11-26, from the battle's ground palette, the weather's mud and snow): the thrown soil, the fan of dry
## dirt over it, the paving's chips and dust, and the water's spray (the terrain's own sea colour lightened toward foam).
var _c_soil := Color(0.34, 0.25, 0.16)
var _c_fan := Color(0.5, 0.4, 0.28)
var _c_pave := Color(0.55, 0.52, 0.46)
var _c_spray := Color(0.9, 0.96, 1.0)
var _c_wat := Color(0.2, 0.4, 0.5)


func setup(p_view) -> void:
	view = p_view
	ov = view.battle.overlay
	ppm = view.ppm
	if ov == null:
		return
	var aabb := AABB(Vector3(-60.0, view.ground_lo - 20.0, -60.0), Vector3(view.field_m.x + 120.0, view.ground_hi - view.ground_lo + 80.0, view.field_m.y + 120.0))
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 8
	sm.rings = 4
	sph_mat = ShaderMaterial.new()
	sph_mat.shader = STONE_SHADER
	view.mesh_mats.append(sph_mat)   # (the world lamp's key_dir follows it, View3D.set_lamp)
	_sph = PackedFloat32Array()
	_sph.resize(SPH_MAX * 16)
	sph_mmi = _mmi(sm, SPH_MAX, true, false, sph_mat, aabb)
	var dq := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	dq.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	dq.custom_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 2, 16))
	disc_mat = ShaderMaterial.new()
	disc_mat.shader = DISC_SHADER
	_disc = PackedFloat32Array()
	_disc.resize(DISC_MAX * 20)
	disc_mmi = _mmi(dq, DISC_MAX, true, true, disc_mat, aabb)
	puffs.resize(PUFF_MAX * PUFF_STRIDE)
	var cm := SphereMesh.new()
	cm.radius = 1.0
	cm.height = 2.0
	cm.radial_segments = 7
	cm.rings = 4
	clod_mat = ShaderMaterial.new()
	clod_mat.shader = CLOD_SHADER
	view.mesh_mats.append(clod_mat)
	_clod = PackedFloat32Array()
	_clod.resize(CLOD_MAX * 20)
	clod_mmi = _mmi(cm, CLOD_MAX, true, true, clod_mat, aabb)
	_ik.resize(IMP_MAX)
	_isz.resize(IMP_MAX)
	_it.resize(IMP_MAX)
	_isd.resize(IMP_MAX)
	_ipos.resize(IMP_MAX)
	_idir.resize(IMP_MAX)
	_igk.resize(IMP_MAX)
	_it.fill(-100000)
	_regt.resize(maxi(ov.sim.fx_t.size(), 1))
	_regt.fill(-99999)
	_wetk.resize(_regt.size())
	_low = Quality.is_low()
	_on = not ("--impact-fx=0" in OS.get_cmdline_user_args())
	var ws: Dictionary = view.battle.wx_spec if view.battle != null and view.battle.get("wx_spec") is Dictionary else {}
	if not ws.is_empty():
		_mud = clampf(float(ws.get("mud", 0.0)), 0.0, 1.0)
		_cover = clampf(float(ws.get("cover", 0.0)), 0.0, 1.0)
		_wind = clampf(float(ws.get("wind", 0.0)), 0.0, 1.0)
	dust_k = clampf(1.0 - 0.9 * _mud, 0.0, 1.0) if _on else 1.0
	_ground_colours(ov.sim)
	ov.impacts3d = true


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
	add_child(mi)
	return mi


func _exit_tree() -> void:
	if ov != null and is_instance_valid(ov):
		ov.impacts3d = false


# ------------------------------------------------------------------------------------------------ the writers

func _gm(x: float, z: float) -> float:
	return BoardView.ground_m(Vector2(x * ppm, z * ppm))


## A sphere of radius r (metres; sy the height's share of it) at c, painted `col` (alpha its fade).
func _ball(c: Vector3, r: float, col: Color, sy := 1.0) -> void:
	if n_sph >= SPH_MAX or col.a <= 0.01:
		return
	var o := n_sph * 16
	_sph[o] = r
	_sph[o + 1] = 0.0
	_sph[o + 2] = 0.0
	_sph[o + 3] = c.x
	_sph[o + 4] = 0.0
	_sph[o + 5] = r * sy
	_sph[o + 6] = 0.0
	_sph[o + 7] = c.y
	_sph[o + 8] = 0.0
	_sph[o + 9] = 0.0
	_sph[o + 10] = r
	_sph[o + 11] = c.z
	_sph[o + 12] = col.r
	_sph[o + 13] = col.g
	_sph[o + 14] = col.b
	_sph[o + 15] = col.a
	n_sph += 1


## A ground disc of radius r at c (ring: the ring shape), painted `col`.
func _plate(c: Vector3, r: float, col: Color, ring := false) -> void:
	_shape(c, r, col, 1.0 if ring else 0.0, 0.0, Vector2.RIGHT)


## A ground quad of radius r at c in one of fx_disc3d.gdshader's shapes (0 blob, 1 ring, 2 fan, 3 ragged scar), seed sd, turned so
## its local +x points along dir (a fan's throw).
func _shape(c: Vector3, r: float, col: Color, shape: float, sd: float, dir: Vector2) -> void:
	if n_disc >= DISC_MAX or col.a <= 0.01:
		return
	var o := n_disc * 20
	_disc[o] = r * dir.x
	_disc[o + 1] = 0.0
	_disc[o + 2] = -r * dir.y
	_disc[o + 3] = c.x
	_disc[o + 4] = 0.0
	_disc[o + 5] = 1.0
	_disc[o + 6] = 0.0
	_disc[o + 7] = c.y + 0.08
	_disc[o + 8] = r * dir.y
	_disc[o + 9] = 0.0
	_disc[o + 10] = r * dir.x
	_disc[o + 11] = c.z
	_disc[o + 12] = col.r
	_disc[o + 13] = col.g
	_disc[o + 14] = col.b
	_disc[o + 15] = col.a
	_disc[o + 16] = shape
	_disc[o + 17] = sd
	_disc[o + 18] = 0.0
	_disc[o + 19] = 0.0
	n_disc += 1


## A lumpy clod of radius r at c (fx_clod3d.gdshader), painted `col` (alpha its fade), seed sd.
func _clodb(c: Vector3, r: float, col: Color, sd: float) -> void:
	if n_clod >= CLOD_MAX or col.a <= 0.01:
		return
	var o := n_clod * 20
	_clod[o] = r
	_clod[o + 1] = 0.0
	_clod[o + 2] = 0.0
	_clod[o + 3] = c.x
	_clod[o + 4] = 0.0
	_clod[o + 5] = r
	_clod[o + 6] = 0.0
	_clod[o + 7] = c.y
	_clod[o + 8] = 0.0
	_clod[o + 9] = 0.0
	_clod[o + 10] = r
	_clod[o + 11] = c.z
	_clod[o + 12] = col.r
	_clod[o + 13] = col.g
	_clod[o + 14] = col.b
	_clod[o + 15] = col.a
	_clod[o + 16] = sd
	_clod[o + 17] = 0.0
	_clod[o + 18] = 0.0
	_clod[o + 19] = 0.0
	n_clod += 1


## A billboard puff: code 0-3 a smoke tile, 4-7 a dust tile, 8 a soft glow (fx_smoke3d.gdshader).
func _puff(c: Vector3, r: float, a: float, code: float) -> void:
	if n_puff >= PUFF_MAX or a <= 0.01:
		return
	var o := n_puff * PUFF_STRIDE
	puffs[o] = c.x
	puffs[o + 1] = c.y
	puffs[o + 2] = c.z
	puffs[o + 3] = r
	puffs[o + 4] = a
	puffs[o + 5] = code
	n_puff += 1


# ------------------------------------------------------------------------------------------------ the frame

## Every frame before Fx3D fills its smoke buffer (Fx3D.update).
func update() -> void:
	if ov == null or sph_mmi == null:
		return
	var t0 := Time.get_ticks_usec()
	n_sph = 0
	n_clod = 0
	n_fan = 0
	n_disc = 0
	n_puff = 0
	n_fly = 0
	var sim = ov.sim
	var sl = view.battle.soldiers
	var now := float(sim.tick)
	if sl != null:
		now = float(sim.tick) - 1.0 + float(sl.alpha)
	var vr: Rect2 = ov._view_rect()
	_low_n += 1
	if _low_n % 45 == 0:
		_low = Quality.is_low()
	_landed(sim, now, vr)
	if _on:
		_impacts(now, vr)
	_effects(vr)
	if sl != null:
		_flights(sim, sl, now)
	var m := sph_mmi.multimesh
	if n_sph > 0 or m.visible_instance_count > 0:
		m.buffer = _sph
		m.visible_instance_count = n_sph
	var cl := clod_mmi.multimesh
	if n_clod > 0 or cl.visible_instance_count > 0:
		cl.buffer = _clod
		cl.visible_instance_count = n_clod
	var d := disc_mmi.multimesh
	if n_disc > 0 or d.visible_instance_count > 0:
		d.buffer = _disc
		d.visible_instance_count = n_disc
	us_total += Time.get_ticks_usec() - t0


## The stones in the air (the projectile layer draws them as cards with depth): their shadows on the ground under them.
func _flights(sim, sl, now: float) -> void:
	var hi: int = mini(sl._pr_hi, sim.pr_t1.size())
	for i in hi:
		var t1: int = sim.pr_t1[i]
		if t1 < 0:
			continue
		var t0: int = sim.pr_t0[i]
		if now < float(t0) or now > float(t1) or t1 <= t0 or i >= sl._pr_code.size():
			continue
		if ((int(sl._pr_code[i]) & 15) >> 1) != 3:
			continue
		var f := (now - float(t0)) / float(t1 - t0)
		var sp := Vector2(sim.pr_sx[i], sim.pr_sy[i]) / 1024.0
		var ep := Vector2(sim.pr_x[i], sim.pr_y[i]) / 1024.0
		var g := sp.lerp(ep, f)
		var h := lerpf(float(sl._pr_hs[i]), float(sl._pr_he[i]), f) * 0.1 + 0.28 * sp.distance_to(ep) * 4.0 * f * (1.0 - f)
		_plate(Vector3(g.x, _gm(g.x, g.y), g.y), 0.5 + 0.03 * h, Color(0.0, 0.0, 0.0, 0.42 / (1.0 + 0.06 * h)))
		n_fly += 1


## The landed stones, balls and strikes of the sim's fx ring (Overlay._draw_impacts, drawn here in the scene).
func _landed(sim, now: float, vr: Rect2) -> void:
	var has_k: bool = sim.fx_k.size() == sim.fx_t.size()
	for k in sim.fx_t.size():
		var age: float = now - sim.fx_t[k]
		if age < 0.0 or age > Overlay.FX_ROLL_LIFE:
			continue
		var run_m: float = float(sim.fx_r[k]) / 1024.0 if has_k else 0.0
		var p := Vector2(sim.fx_x[k], sim.fx_y[k]) / 1024.0
		if not vr.grow(run_m * ppm).has_point(p * ppm):
			continue
		var dir := Vector2(sim.fx_dx[k], sim.fx_dy[k]) / 4096.0
		var kind: int = sim.fx_k[k] if has_k else BattleSim.FXK_STONE
		var sd: int = (sim.fx_x[k] >> 10) * 7 + (sim.fx_y[k] >> 10) * 13
		var land_dm := 0
		if sim.obs_on != 0 and (kind == BattleSim.FXK_STONE or kind == BattleSim.FXK_BURST):
			land_dm = SoldierLayer.point_dm(sim, sim.fx_x[k], sim.fx_y[k])
		var wet := false
		if k < _regt.size():
			if _regt[k] != sim.fx_t[k]:
				_regt[k] = sim.fx_t[k]
				_wetk[k] = 1 if (age <= 30.0 and _on and _register(sim, k, p, dir, kind, sd, land_dm)) else 0
				if age > 30.0 and kind != BattleSim.FXK_STRIKE and kind != BattleSim.FXK_BALL_STRIKE and kind != BattleSim.FXK_BURST:
					_wetk[k] = 1 if _water_at(sim, p) else 0
			wet = _wetk[k] != 0
		if wet and (kind == BattleSim.FXK_STONE or kind == BattleSim.FXK_BALL):
			continue   # (it sank: the splash is the whole show)
		if age <= Overlay.FX_TICKS and kind != BattleSim.FXK_STRIKE and kind != BattleSim.FXK_BALL_STRIKE:
			_ring(p, age / Overlay.FX_TICKS, land_dm)
		match kind:
			BattleSim.FXK_STONE:
				if land_dm > 0:
					_shatter(p, dir, float(land_dm) * 0.1, age, sd, false)
				else:
					_stone_run(p, dir, run_m, age, sd, false)
			BattleSim.FXK_BALL:
				_stone_run(p, dir, run_m, age, sd, true)
			BattleSim.FXK_STRIKE:
				_shatter(p, dir, float(sim.fx_h[k]) * 0.1, age, sd, false)
			BattleSim.FXK_BALL_STRIKE:
				_shatter(p, dir, float(sim.fx_h[k]) * 0.1, age, sd, true)


## The dust where a stone or ball came down (f 0-1 of FX_TICKS): a ring and a soft blot on the ground (or the walk it landed on)
## and a few puffs rising.
func _ring(p: Vector2, f: float, land_dm: int) -> void:
	var a := 0.85 * (1.0 - f)
	var y := _gm(p.x, p.y) + float(land_dm) * 0.1
	var dk := 0.35 + 0.65 * dust_k   # (rain and mud: a damp ring, less dust)
	_plate(Vector3(p.x, y, p.y), 0.6 + 1.8 * f, Color(0.55, 0.45, 0.32, a * 0.55))
	_plate(Vector3(p.x, y, p.y), 1.0 + 2.5 * f, Color(0.85, 0.75, 0.55, a * dk), true)
	if _low:
		_puff(Vector3(p.x, y + 0.5 + 0.9 * f, p.y), 0.7 + 1.1 * f, 0.5 * (1.0 - f) * dust_k, 4.0)
		return
	for j in 3:
		var ang := float(j) * 2.1 + p.x
		var o := Vector2(cos(ang), sin(ang)) * (0.5 + 1.6 * f)
		_puff(Vector3(p.x + o.x, y + 0.5 + 0.9 * f, p.y + o.y), (0.7 + 1.1 * f) * (0.6 + 0.4 * dust_k), 0.5 * (1.0 - f) * dust_k, 4.0 + float(j))


## A landed stone's (ball's) run (Overlay._stone_run in the scene).
func _stone_run(p: Vector2, dir: Vector2, run_m: float, age: float, sd: int, ball: bool) -> void:
	var r := maxf(0.4 if ball else 0.45, 1.6 / (ov.zoom * ppm))
	var hop_m := run_m * 0.4 if ball and run_m > 1.25 else 0.0
	var st: Vector3 = Overlay.stone_run_at(run_m, age, ball)
	var rest_t := st.z
	var g := p + dir * st.x
	var gy := _gm(g.x, g.y)
	var hop_t := clampf(hop_m / 3.0, 2.0, 5.0) if hop_m > 0.0 else 0.0
	if ball and hop_t > 0.0 and age >= hop_t and age < hop_t + 6.0:
		var pf := (age - hop_t) / 6.0
		var f0 := p + dir * hop_m
		_puff(Vector3(f0.x, _gm(f0.x, f0.y) + 0.4 + 0.4 * pf, f0.y), 0.4 + 1.0 * pf, 0.45 * (1.0 - pf), 5.0)
	if _on and ball and hop_t > 0.0 and age >= hop_t and age < hop_t + 60.0:
		var f1 := p + dir * hop_m
		_bounce(ov.sim, f1, dir, age - hop_t, sd)
	if rest_t <= 0.0:
		_plate(Vector3(g.x, gy, g.y), r * (1.3 + 0.12 * st.y), Color(0.0, 0.0, 0.0, 0.4 / (1.0 + 0.3 * st.y)))
		_ball(Vector3(g.x, gy + st.y + r, g.y), r, COL_IRON if ball else COL_STONE)
		ov.impact_stats[0] += 1
		return
	var breaks := not ball and posmod(sd, 3) != 0
	if breaks:
		if rest_t > Overlay.FX_BREAK_T:
			return
		ov.impact_stats[1] += 1
		var bf := rest_t / Overlay.FX_BREAK_T
		var a := 0.95 * clampf((1.0 - bf) * 1.6, 0.0, 1.0)
		for j in 3:
			var ang := atan2(dir.y, dir.x) + (float(j) - 1.0) * 1.1 + float(posmod(sd + j * 5, 7)) * 0.12
			var out := Vector2(cos(ang), sin(ang)) * (0.5 + 0.5 * float(j % 2)) * (0.3 + 1.6 * bf)
			var fh := 0.7 * sin(PI * minf(bf * 1.4, 1.0)) * (0.6 + 0.2 * j)
			var q := g + out
			var rr := r * (0.8 - 0.15 * j) * 0.7
			_ball(Vector3(q.x, _gm(q.x, q.y) + fh + rr, q.y), rr, Color(COL_STONE, a), 0.7)
		if rest_t < 3.0:
			_puff(Vector3(g.x, gy + r, g.y), r * (1.6 + rest_t), 0.4 * (1.0 - rest_t / 3.0), 4.0)
		return
	if rest_t > Overlay.FX_SINK_T:
		return
	ov.impact_stats[2] += 1
	var sf := rest_t / Overlay.FX_SINK_T
	var col := (COL_IRON if ball else COL_STONE).lerp(Color(0.33, 0.27, 0.2), sf * 0.7)
	col.a = 0.95 * (1.0 - sf * sf)
	var rs := r * (1.0 - 0.55 * sf)
	_ball(Vector3(g.x, gy - 0.35 * sf + rs, g.y), rs, col)


## A stone that struck a work at h metres up its face (Overlay._shatter in the scene): a burst of pale dust at the face as billboards
## (the wall in front of them hides what is behind it) and chips falling to the foot; a ball drops and rests.
func _shatter(p: Vector2, dir: Vector2, h_m: float, age: float, sd: int, ball: bool) -> void:
	if age > 30.0:
		return
	ov.impact_stats[3] += 1
	var gy := _gm(p.x, p.y)
	var r := maxf(0.45, 1.6 / (ov.zoom * ppm))
	var side := Vector2(-dir.y, dir.x)
	if age < 18.0:
		var f := age / 18.0
		var cy := gy + h_m + 0.8 * f
		var cx := p.x
		var cz := p.y
		if age < 2.0:
			_puff(Vector3(cx, cy, cz), 1.4 * (1.0 + age * 0.6), 0.85 * (1.0 - age / 2.0), 8.0)
		var fa := 1.0 - f * f
		var a1 := p - dir * 1.6 * f
		_puff(Vector3(a1.x, cy, a1.y), 1.6 + 2.6 * f, 0.7 * fa, 4.0)
		var a2 := p + side * 1.6 * f - dir * 0.9 * f
		_puff(Vector3(a2.x, cy, a2.y), 1.2 + 2.0 * f, 0.65 * fa, 6.0)
		var a3 := p - side * 1.4 * f
		_puff(Vector3(a3.x, cy + 1.5 * f, a3.y), 1.0 + 1.8 * f, 0.6 * fa, 7.0)
	var n := 3 if ball else 4
	for j in n:
		var fall_t := sqrt(maxf(2.0 * h_m / Overlay.FX_G, 0.0))
		var tt := minf(age, fall_t)
		var hz := maxf(h_m + 0.15 * tt - 0.5 * Overlay.FX_G * tt * tt, 0.0)
		var sp := 0.25 + 0.1 * float(posmod(sd + j * 3, 4))
		var lat := (float(j) - (n - 1) * 0.5) * 0.18
		var off := (-dir * sp + side * lat * 1.5) * minf(age, fall_t + 2.0)
		var a := 0.95 * clampf((30.0 - age) / 12.0, 0.0, 1.0)
		var rr := r * ((0.3 if ball else 0.62) - 0.08 * (j % 3)) * 0.8
		var q := p + off
		_ball(Vector3(q.x, _gm(q.x, q.y) + hz + rr, q.y), rr, Color(COL_STONE if not ball else Color(0.62, 0.56, 0.47), a), 0.8)
	if ball:
		var bt := sqrt(maxf(2.0 * h_m / Overlay.FX_G, 0.0))
		var hz2 := maxf(h_m - 0.5 * Overlay.FX_G * age * age, 0.0)
		var g := p - dir * 0.6 * minf(age / maxf(bt, 1.0), 1.0)
		var rb := maxf(0.4, 1.6 / (ov.zoom * ppm))
		_ball(Vector3(g.x, _gm(g.x, g.y) + hz2 + rb, g.y), rb, Color(COL_IRON, 0.95 * clampf((30.0 - age) / 10.0, 0.0, 1.0)))


## The overlay's aged effects that are dust and blast (Overlay._draw_fx's Overlay.FX_BLAST, Overlay.FX_DUST, Overlay.FX_RUIN, Overlay.FX_CHIP) as billboards with
## depth; the flames of a fire arrow stay the overlay's.
func _effects(vr: Rect2) -> void:
	for i in ov._fx_kind.size():
		var kind: int = ov._fx_kind[i]
		if kind == Overlay.FX_FIRE:
			continue
		var pp: Vector2 = ov._fx_pos[i]
		if not vr.has_point(pp):
			continue
		var p := pp / ppm
		var a: float = ov._fx_age[i]
		var gy := _gm(p.x, p.y)
		var sd := int(absf(pp.x) * 7.0 + absf(pp.y) * 13.0)
		match kind:
			Overlay.FX_BLAST:
				var rr := maxf(float(ov._fx_rad[i]), ppm * 1.5) / ppm
				if a < 0.15:
					_puff(Vector3(p.x, gy + rr * 0.4, p.y), rr * 0.95, 0.9 * (1.0 - a / 0.15), 8.0)
				if a < 0.5:
					var f := a / 0.5
					_plate(Vector3(p.x, gy, p.y), rr * (0.35 + 0.9 * f), Color(0.8, 0.7, 0.55, 0.85 * (1.0 - f)), true)
					_puff(Vector3(p.x, gy + rr * (0.3 + 0.3 * f), p.y), rr * (0.45 + 1.2 * f), 0.6 * (1.0 - f), 4.0 + float(sd % 4))
				var s := a / 3.0
				for k in 4:
					var ang := float(sd % 5) + k * 1.57
					var o := Vector2(cos(ang) * rr * 0.4 * (0.4 + s) + s, sin(ang) * rr * 0.3)
					_puff(Vector3(p.x + o.x, gy + rr * (0.3 + 1.2 * s), p.y + o.y), rr * (0.45 + 0.5 * s) * 1.1,
						0.55 * clampf(1.0 - s, 0.0, 1.0) * minf(1.0, a * 5.0), float((sd + k) % 4))
			Overlay.FX_RUIN:
				var f := a / 10.0
				var rr2 := float(ov._fx_rad[i]) / ppm
				for k in 3:
					var ang2 := float((sd + k * 5) % 9) * 0.7
					_puff(Vector3(p.x + cos(ang2) * rr2 * 0.35 + 1.5 * f * k, gy + rr2 * (0.3 + 0.3 * f), p.y + sin(ang2) * rr2 * 0.25),
						rr2 * (0.7 + 0.5 * f) * 1.1, 0.5 * (1.0 - f) * minf(1.0, a * 3.0), 4.0 + float(k))
			Overlay.FX_DUST:
				var f := a / 0.8
				_puff(Vector3(p.x, gy + 0.2 + 0.5 * f, p.y), 0.35 + 0.9 * f, 0.5 * (1.0 - f), 4.0 + float(sd % 4))
			Overlay.FX_CHIP:
				var f := a / 1.6
				var r0 := 1.0
				_puff(Vector3(p.x, gy + 0.3 + 0.6 * f, p.y), (0.6 + 1.2 * f) * r0, 0.7 * (1.0 - f), 4.0 + float(sd % 4))
				if a < 0.5:
					for k in 3:
						var ang := float((sd + k * 7) % 11) * 0.57
						var o := Vector2(cos(ang), sin(ang)) * r0 * (0.4 + 2.2 * minf(a * 3.0, 1.0))
						_ball(Vector3(p.x + o.x, gy + 0.3 + 0.5 * (1.0 - minf(a * 3.0, 1.0)), p.y + o.y), 0.12, Color(0.35, 0.3, 0.24, 0.9 * (1.0 - a / 0.5)))


# ------------------------------------------------------------------------------------------------ the impact effects (2026-11-13)

## Is (p, metres) water: the sea (the settlement maps' 4 m cells) or the river's channel outside its ford. Read only.
func _water_at(sim, p: Vector2) -> bool:
	if sim.obs_on != 0 and sim.obs_kind(int(p.x * 1024.0), int(p.y * 1024.0)) == MapGen.C_WATER:
		return true
	if sim.riv_on != 0:
		var g: Dictionary = sim.riv
		var rl: Dictionary = sim.map_info["river"]
		if int(rl["kind"]) == 0 and p.x >= float(int(rl["x0"])) and p.x <= float(int(rl["x1"])):
			return false
		return absf(p.y - MapGen.river_cy(g, int(p.x)) / 100.0) < float(int(g["hw"]))
	if sim.veg_w > 0 and sim.riv_on == 0 and sim.veg.size() >= sim.veg_w * sim.veg_h:
		var i := int(p.x) >> 2
		var j := int(p.y) >> 2
		if i >= 0 and j >= 0 and i < sim.veg_w and j < sim.veg_h:
			return (sim.veg[j * sim.veg_w + i] & MapGen.V_WATER) != 0
	return false


## The obstacle kind a strike at p (shot direction dir) hit. The face point lies on the cell's edge, so only the cell 1 m beyond it was
## read; a thin work (a 2 m stake palisade) read open when the point fell on the far side of its cell, and its strike showed earth or
## nothing. Now the cells 1, 0.5 and 2 m along the shot are read in turn, and a stake palisade's cell (`stk_c`) is timber at once
## (2026-11-26). Read only.
func _face_kind(sim, p: Vector2, dir: Vector2) -> int:
	if sim.obs_on == 0:
		return MapGen.C_OPEN
	for d in [1.0, 0.5, 2.0]:
		var q: Vector2 = p + dir * d
		var qx := int(q.x * 1024.0)
		var qy := int(q.y * 1024.0)
		var k: int = sim.obs_kind(qx, qy)
		if k != MapGen.C_OPEN and k != MapGen.C_RUBBLE and k != MapGen.C_DITCH:
			if not sim.stk_c.is_empty() and qx >= 0 and qy >= 0 and (qx >> 11) < sim.ob_w and (qy >> 11) < sim.ob_h and sim.stk_c[(qy >> 11) * sim.ob_w + (qx >> 11)] != 0:
				return MapGen.C_BUILDING
			return k
	return MapGen.C_OPEN


## The ground's colours from the battle's palette, once (2026-11-26): thrown soil (the palette's grass darkened toward earth; sand on
## the arid and dry palettes), the lighter dry dirt of the fan, paving (the palette's rock), the water's spray (the terrain's sea
## colour toward foam). Mud darkens the soil, snow whitens everything.
func _ground_colours(sim) -> void:
	var pal_i := int(sim.ter_info.get("palette", 0)) if sim != null else 0
	var pal: Dictionary = GroundPalette.get_palette(pal_i)
	var base: Color = pal["base"]
	var soil := base.lerp(Color(0.36, 0.26, 0.17), 0.6) * 0.78
	if pal_i == 1 or pal_i == 2:
		soil = (pal["sand"] as Color) * 0.82
	soil = soil.lerp(Color(0.16, 0.12, 0.08), _mud * 0.6)
	var snow := Color(0.82, 0.85, 0.9)
	_c_soil = soil.lerp(snow, _cover * 0.6)
	_c_soil.a = 1.0
	_c_fan = (soil * 1.35).lerp(snow, _cover * 0.7)
	_c_fan.a = 1.0
	_c_pave = ((pal["rock"] as Color) * 1.05).lerp(snow, _cover * 0.6)
	_c_pave.a = 1.0
	var sea := Color(0.2, 0.4, 0.5)
	var tm = view.get("terrain_mat") if view != null else null
	if tm != null and tm.get_shader_parameter("sea_col") is Vector3:
		var v: Vector3 = tm.get_shader_parameter("sea_col")
		sea = Color(v.x, v.y, v.z)
	_c_wat = sea
	_c_spray = sea.lerp(Color(0.97, 0.99, 1.0), 0.72)
	_c_spray.a = 1.0


## The ground at p (metres): GK_STREET on a road, a plaza or the town's paving (the veg grid's 4 m cells), else GK_EARTH.
func _surface(sim, p: Vector2) -> int:
	if sim.veg_w > 0 and sim.veg.size() >= sim.veg_w * sim.veg_h:
		var i := int(p.x) >> 2
		var j := int(p.y) >> 2
		if p.x >= 0.0 and p.y >= 0.0 and i < sim.veg_w and j < sim.veg_h:
			if (sim.veg[j * sim.veg_w + i] & (MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_URBAN)) != 0:
				return GK_STREET
	return GK_EARTH


## Enters a sim landing into the pool the first time the view sees it. Returns true when it came down in water.
func _register(sim, k: int, p: Vector2, dir: Vector2, kind: int, sd: int, land_dm: int) -> bool:
	if kind == BattleSim.FXK_BURST:
		return false   # (an explosive stone has its blast: Overlay.FX_BLAST)
	var ik := IK_EARTH
	var sz := 1 if kind == BattleSim.FXK_STONE else 0
	var h := 0.0
	var water := false
	match kind:
		BattleSim.FXK_STONE, BattleSim.FXK_BALL:
			if land_dm > 0:
				ik = IK_STONE   # (on a wall's walk: chips)
				h = float(land_dm) * 0.1
			elif _water_at(sim, p):
				ik = IK_WATER
				water = true
		_:
			h = float(sim.fx_h[k]) * 0.1
			sz = 0 if kind == BattleSim.FXK_BALL_STRIKE else 1
			var ok := _face_kind(sim, p, dir)
			if ok == MapGen.C_OPEN or ok == MapGen.C_RUBBLE or ok == MapGen.C_DITCH:
				if kind == BattleSim.FXK_STRIKE:
					return false
				ik = IK_EARTH
			elif MapGen.is_gate(ok) or ok == MapGen.C_BUILDING or ok == MapGen.C_PALI:
				ik = IK_WOOD
			else:
				ik = IK_STONE
	add_record(ik, sz, sim.fx_t[k], p, h, dir, sd)
	return water


## One record into the pool (the oldest goes when it is full): kind IK_*, size 0 ball / 1 stone, the sim tick it landed, where (m), how
## high on a face (m), the shot's direction, a seed. Also the tests' and the shot script's way in.
func add_record(ik: int, sz: int, tick: int, p: Vector2, h: float, dir: Vector2, sd: int) -> void:
	var f := _ihead
	_ihead = (f + 1) % IMP_MAX
	_ik[f] = ik
	_igk[f] = _surface(ov.sim, p) if ik == IK_EARTH else 0
	_isz[f] = sz
	_it[f] = tick
	_isd[f] = sd
	_ipos[f] = Vector3(p.x, p.y, h)
	_idir[f] = dir
	n_regd += 1


func _clod_col(j: int) -> Color:
	var base := Color(0.34, 0.25, 0.16).lerp(Color(0.2, 0.15, 0.1), _mud)
	base = base.lerp(Color(0.8, 0.82, 0.86), _cover * 0.7)
	var v := 1.0 + 0.12 * float(posmod(j * 5, 3) - 1)
	return Color(base.r * v, base.g * v, base.b * v)


## Draws every live record (age in ticks, 10 a second): clods and a scar on open ground, a column in water, chips off a work's face.
func _impacts(now: float, vr: Rect2) -> void:
	var live := 0
	for f in IMP_MAX:
		var age := now - float(_it[f])
		if age < 0.0 or age > SCAR_TICKS + 5.0:
			continue
		var pz := _ipos[f]
		var p := Vector2(pz.x, pz.y)
		if not vr.grow(6.0 * ppm).has_point(p * ppm):
			continue
		live += 1
		var big := _isz[f] == 1
		var sd := _isd[f]
		var dir := _idir[f]
		var gy := _gm(p.x, p.y)
		match _ik[f]:
			IK_EARTH:
				_earth(p, dir, gy, age, sd, 1.0 if big else 0.6, _igk[f] == GK_STREET, true)
			IK_WATER:
				if not _low:
					_splash(p, gy, age, sd, 1.5 if big else 1.0, false)
				else:
					_puff(Vector3(p.x, gy + 0.6 + 0.04 * age, p.y), (1.0 if big else 0.7) * (1.0 + 0.1 * age), 0.55 * clampf(1.0 - age / 14.0, 0.0, 1.0), 1.0)
			IK_STONE, IK_WOOD:
				if not _low:
					_chips(p, gy + pz.z, dir, age, sd, _ik[f] == IK_WOOD, big)
	n_imp = live


## A ball or stone on open ground or paving (sk 1 a stone, 0.6 a ball, about 0.35 a bounce; rec: a record, with the dust puff, the
## wide ring and the full-length scar): a burst of lumpy clods in the ground's own soil, most of them thrown along the shot's
## direction in a cone and the rest in a ring, a fan of dry dirt on the ground in the same direction, a drifting dust puff and a ragged
## scar that fades over 20 s. On paving (street) the clods are pale chips, the fan is grey dust and the scar a pale scuff, not a pit.
func _earth(p: Vector2, dir: Vector2, gy: float, age: float, sd: int, sk: float, street: bool, rec: bool) -> void:
	var soil := _c_pave if street else _c_soil
	if rec and age < 40.0 and dust_k > 0.12:
		var f := age / 40.0
		var drift := (0.02 + 0.12 * _wind) * age
		_puff(Vector3(p.x + drift, gy + 0.5 + 1.4 * f * sk, p.y), (0.8 + 2.4 * f) * sk * (0.5 + 0.5 * dust_k), 0.5 * (1.0 - f) * dust_k, 4.0 + float(posmod(sd, 4)))
	if _low:
		return
	var fs := float(posmod(sd, 628)) * 0.01
	var life := SCAR_TICKS if rec else 70.0
	# the scar: a ragged blot with a darker core (paving: a pale scuff), then fading
	if age < life:
		var fa := clampf((life - age) / (life * 0.6), 0.0, 1.0)
		var grow := minf(age / 4.0, 1.0)
		var r := 1.8 * sk / 0.6 * (0.6 + 0.4 * grow) * (0.55 if not rec else 1.0)
		if street:
			_shape(Vector3(p.x, gy, p.y), r, Color(_c_pave.r * 1.15, _c_pave.g * 1.15, _c_pave.b * 1.15, 0.3 * fa), 3.0, fs, Vector2.RIGHT)
		else:
			_shape(Vector3(p.x, gy, p.y), r, Color(0.09, 0.065, 0.04, 0.5 * fa * (1.0 - 0.3 * _cover)), 3.0, fs, Vector2.RIGHT)
			if rec:
				_shape(Vector3(p.x, gy, p.y), r * 0.5, Color(0.05, 0.035, 0.02, 0.45 * fa), 3.0, fs + 1.7, Vector2.RIGHT)
	# the fan of dirt thrown forward over the ground
	if age < 22.0 and dir.length_squared() > 0.01:
		var ff := age / 22.0
		var fl := (1.6 + 3.4 * minf(age / 6.0, 1.0)) * sk
		var fc := _c_fan if not street else _c_pave
		fc.a = (0.62 if not street else 0.4) * pow(1.0 - ff, 1.3) * (0.5 + 0.5 * dust_k)
		var dn := dir.normalized()
		var cc := p + dn * (0.85 * fl)
		_shape(Vector3(cc.x, _gm(cc.x, cc.y), cc.y), fl, fc, 2.0, fs, dn)
		n_fan += 1
	if age > 60.0:
		return
	# the clods: ballistic, two thirds of them in a cone along the shot, the rest in a ring
	var n := (12 if sk > 0.9 else 9) if rec else 4
	if street:
		n += 3 if rec else 1
	var base := atan2(dir.y, dir.x)
	for j in n:
		var h1 := posmod(sd * 31 + j * 17, 11)
		var cone := j % 3 != 2 and dir.length_squared() > 0.01
		var ang := base + (float(posmod(sd + j * 7, 9)) - 4.0) * 0.17 if cone else float(j) * 2.399 + float(posmod(sd, 13)) * 0.5
		var spd := (0.04 + 0.008 * float(h1)) * (1.45 if cone else 1.0) * (0.7 + 0.3 * sk) * (1.25 if street else 1.0)
		var vy := (0.34 + 0.04 * float(h1)) * (0.8 + 0.35 * sk) * (0.8 if street else 1.0)
		var tf := 2.0 * vy / Overlay.FX_G
		var t := minf(age, tf)
		var h := maxf(vy * t - 0.5 * Overlay.FX_G * t * t, 0.0)
		var q := p + Vector2(cos(ang), sin(ang)) * spd * t * 5.0
		var a := clampf((tf + 28.0 - age) / 20.0, 0.0, 1.0)
		var rr := (0.5 if sk > 0.9 else 0.32) * (0.7 + 0.12 * float(h1 % 4)) * (0.62 if street else 1.0) * (1.0 if rec else 0.6)
		var c := soil * (1.0 + 0.14 * float(posmod(j * 5, 3) - 1))
		c.a = a
		_clodb(Vector3(q.x, _gm(q.x, q.y) + h + rr * 0.55, q.y), rr, c, float(posmod(sd, 97) + j * 13))
	if rec and sk > 0.9 and age < 24.0:
		# the stone's thud: a second, wider ring racing out over the ground
		var f2 := age / 24.0
		_plate(Vector3(p.x, gy, p.y), 1.5 + 4.5 * f2, Color(0.62, 0.52, 0.38, 0.5 * (1.0 - f2) * (0.4 + 0.6 * dust_k)), true)


## A column of water (sk 1.5 a stone, 1 a ball, about 0.45 a bounce; lite: fewer pieces): a narrow jet that shoots up, opens into a
## crown of lobes at its top, breaks and falls back with the lobes sheeting down round it, droplets thrown out, a flat mound of foam
## at its foot and two rings spreading on the surface, in the water's own colours (the terrain's sea colour lightened to foam).
func _splash(p: Vector2, gy: float, age: float, sd: int, sk: float, lite: bool) -> void:
	var wy := gy + 0.05
	var sp := _c_spray
	if age < 17.0:
		var f := age / 17.0
		var u := minf(f / 0.4, 1.0)
		var v := clampf((f - 0.4) / 0.6, 0.0, 1.0)
		var hmax := 3.4 * sk
		var h := hmax * (1.0 - (1.0 - u) * (1.0 - u)) * (1.0 - v * v)
		var al := 0.95 * (1.0 - v * v)
		var ncol := 3 if lite else 6
		var wob0 := float(posmod(sd, 7))
		for j in ncol:
			var jf := float(j) / float(ncol - 1)
			var wob := Vector2(cos(float(j) * 2.1 + wob0), sin(float(j) * 2.1 + wob0)) * 0.1 * jf * sk
			var rj := (0.62 - 0.3 * jf) * sk * (0.4 + 0.6 * minf(f * 5.0, 1.0)) * (1.0 - 0.35 * v)
			var cs := sp.lerp(Color.WHITE, 0.25 * jf)
			cs.a = al
			_ball(Vector3(p.x + wob.x, wy + 0.15 + h * jf * 0.95, p.y + wob.y), rj, cs, 1.25 if jf < 0.9 else 0.9)
		if f > 0.12:
			# the crown: lobes round the jet's top, opening outward and drooping as the jet falls
			var open := clampf((f - 0.12) / 0.5, 0.0, 1.0)
			var ncr := 4 if lite else 7
			var ct := wy + 0.15 + h * 0.95
			for j in ncr:
				var ang := float(j) * (TAU / float(ncr)) + float(posmod(sd, 11)) * 0.4
				var cr := (0.18 + 1.0 * open) * sk * (1.0 + 0.25 * float(posmod(sd + j * 5, 3) - 1))
				var cy := maxf(ct - h * 0.55 * v * (0.7 + 0.3 * float(j % 2)) - 0.45 * sk * open * open, wy + 0.1)
				var cc := sp.lerp(Color.WHITE, 0.3)
				cc.a = al * 0.95
				_ball(Vector3(p.x + cos(ang) * cr, cy, p.y + sin(ang) * cr), 0.3 * sk * (1.0 - 0.3 * v), cc, 0.75)
		var mound := sp
		mound.a = 0.85 * (1.0 - f)
		_ball(Vector3(p.x, wy + 0.1, p.y), (0.6 + 0.9 * minf(f * 2.5, 1.0)) * sk, mound, 0.35)
	if age < 24.0:
		var nd := 4 if lite else 8
		for j in nd:
			var ang := float(j) * (TAU / float(nd)) + float(posmod(sd, 9)) * 0.4
			var vy := (0.26 + 0.03 * float(posmod(sd + j * 3, 5))) * (0.6 + 0.4 * minf(sk, 1.0))
			var tf := 2.0 * vy / Overlay.FX_G
			var t := minf(age, tf)
			var h := maxf(vy * t - 0.5 * Overlay.FX_G * t * t, 0.0)
			var out := (0.06 + 0.012 * float(j % 3)) * t * 5.0 * sk
			var cd := sp
			cd.a = clampf((tf + 6.0 - age) / 6.0, 0.0, 1.0)
			_ball(Vector3(p.x + cos(ang) * out, wy + h + 0.1, p.y + sin(ang) * out), (0.2 if j % 2 == 0 else 0.14) * sk, cd, 1.0)
	if age < 40.0:
		var f3 := age / 40.0
		var ring := sp
		ring.a = 0.7 * (1.0 - f3)
		_plate(Vector3(p.x, gy - 0.02, p.y), (0.8 + 3.2 * f3) * sk, ring, true)
		if age > 5.0 and not lite:
			var f4 := (age - 5.0) / 35.0
			var r2 := sp
			r2.a = 0.45 * (1.0 - f4)
			_plate(Vector3(p.x, gy - 0.02, p.y), (0.5 + 2.4 * f4) * sk, r2, true)
		var foam := sp
		foam.a = 0.5 * (1.0 - f3)
		_puff(Vector3(p.x, wy + 0.9 + 1.4 * f3 * sk, p.y), (0.8 + 1.2 * f3) * sk, foam.a, 1.0)


## A cannon ball's second touch (the sim's hop; `age` ticks since it came down again at p): a small version of the strike on what is
## under it: a column of water, paving chips, or a burst of clods with a short fan.
func _bounce(sim, p: Vector2, dir: Vector2, age: float, sd: int) -> void:
	if age < 0.0 or age > 60.0:
		return
	var gy := _gm(p.x, p.y)
	if _water_at(sim, p):
		if not _low:
			_splash(p, gy, age, sd + 3, 0.45, true)
		return
	_earth(p, dir, gy, age, sd + 5, 0.35, _surface(sim, p) == GK_STREET, false)


## Chips off a work's face: pale stone or brown splinters thrown back and sideways from the point of the strike, falling to the foot.
func _chips(p: Vector2, hy: float, dir: Vector2, age: float, sd: int, wood: bool, big: bool) -> void:
	if age > 40.0:
		return
	var side := Vector2(-dir.y, dir.x)
	var n := 8 if wood else 6
	for j in n:
		var h1 := posmod(sd * 29 + j * 13, 9)
		var lat := (float(j) / float(n - 1) - 0.5) * 2.0
		var back := 0.03 + 0.012 * float(h1)
		var vy := 0.16 + 0.025 * float(h1)
		var gnd := _gm(p.x, p.y)
		var t := age
		var h := hy - gnd + vy * t - 0.5 * Overlay.FX_G * t * t
		if h < 0.0:
			h = 0.0
			t = minf(age, (vy + sqrt(vy * vy + 2.0 * Overlay.FX_G * (hy - gnd))) / Overlay.FX_G)
		var q := p - dir * back * t * 5.0 + side * lat * 0.05 * t * 5.0 * 1.4
		var a := clampf((34.0 - age) / 14.0, 0.0, 1.0)
		var c := Color(0.52, 0.36, 0.2, a) if wood else Color(0.72, 0.69, 0.62, a)
		var rr := (0.2 if wood else 0.24) * (1.4 if big else 1.0) * (0.7 + 0.1 * float(h1 % 4))
		_ball(Vector3(q.x, _gm(q.x, q.y) + h + rr, q.y), rr, c, 0.6 if wood else 0.9)
