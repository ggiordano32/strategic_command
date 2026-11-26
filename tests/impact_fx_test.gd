extends SceneTree
## The impact effects' shapes (docs/design/art_pipeline.md "Impact effects (as built, 2026-11-26)"; windowed or headless):
##   godot --headless --path . -s tests/impact_fx_test.gd -- --quality=high   (the shapes checked are High's: on Graphics Low, which may
##       be a machine's saved setting, the layer draws puffs and rings only; tools/run_tests.sh passes the flag)
##   godot --path . --resolution 1280x720 -s tests/impact_fx_test.gd -- --bench=12 [--sc=guns4]
## Without --bench it plants records and calls the layer's functions and checks that each shape appears for the right surface, ends,
## and that no pool grows. With --bench it runs 4 field guns against pike blocks unpaused and prints one line "IMPACT_COST {...}"
## (primitives and draw calls in the frame, whole scene, over the frames while impacts are live). View only: nothing here writes the
## sim's hashed state (the checks that plant a map cell restore it).
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const MapGen := preload("res://sim/mapgen.gd")

class FakeSim:
	extends RefCounted
	var obs_on := 1
	var ob_w := 20
	var ob_h := 20
	var veg_w := 0
	var veg_h := 0
	var veg := PackedByteArray()
	var obs := PackedByteArray()
	var stk_c := PackedByteArray()

	func _init() -> void:
		obs.resize(400)
		stk_c.resize(400)

	func set_cell(i: int, j: int, k: int) -> void:
		obs[j * ob_w + i] = k

	func obs_kind(x: int, y: int) -> int:
		if x < 0 or y < 0 or (x >> 11) >= ob_w or (y >> 11) >= ob_h:
			return 0
		return obs[(y >> 11) * ob_w + (x >> 11)]


var bench := 0.0
var fails := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bench="):
			bench = float(a.get_slice("=", 1))
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print(("PASS " if ok else "FAIL ") + msg)
	if not ok:
		fails += 1


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _guns4() -> Dictionary:
	var us: Array = []
	for i in 4:
		us.append(Scenarios.unit(0, UT.index_of("field_gun"), 12, 30 + i * 22, 300, Scenarios.FACE_UP))
	for i in 6:
		us.append(Scenarios.unit(1, UT.index_of("w_pikemen"), 120, 80 + i * 50, 120, Scenarios.FACE_DOWN))
	return {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "units": us}


## The layer's frame at sim tick `tick` (the records' age is the tick minus theirs).
func _frame(b, imp, tick: int) -> void:
	b.sim.tick = tick
	imp.update()


func _run() -> void:
	UiScale._dpr_override = 1.0
	UiScale._touch_override = 0
	var size := Vector2i(1280, 720)
	if bench > 0.0:
		DisplayServer.window_set_size(size)
		root.size = size
		await _f(4)
		UiScale.apply(root)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var b = Battle.new()
	b.custom_scenario = _guns4()
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _f(6)
	b.sim.ai_sides[0] = 1
	if bench > 0.0:
		b._fit_camera()
		for t in 250:
			b.sim.step()
		b.soldiers.upload()
		b._view_tick()
		await _bench(b)
		quit()
		return
	b._set_paused(true)
	var imp = b.view3d.fx.imp if b.view3d != null and b.view3d.get("fx") != null else null
	if imp == null:
		print("FAIL no impacts layer (a 3D view is needed)")
		quit(1)
		return
	var sim = b.sim
	b._fit_camera()
	sim.tick = 1000
	var p := Vector2(sim.field_w, sim.field_h) / 1024.0 * 0.5
	var wat := Vector2(-1, -1)
	for i in 40:
		var cand := Vector2(sim.field_w, sim.field_h) / 1024.0 * Vector2(0.2 + 0.015 * i, 0.5)
		if imp._water_at(sim, cand):
			if wat.x < 0.0:
				wat = cand
		elif imp._water_at(sim, p):
			p = cand
	print("test point ", p, " water point ", wat)
	var d := Vector2(0, 1)
	var ik_earth: int = imp.IK_EARTH
	var gy0: float = BoardView.ground_m(p * 10.0)
	# --- earth: clods, a fan, a ragged scar; the clods and the fan end, the scar ends last
	imp.add_record(ik_earth, 1, 1000, p, 0.0, d, 5)
	_frame(b, imp, 1003)
	var c3: int = imp.n_clod
	_check(c3 >= 9 and imp.n_fan >= 1 and imp.n_disc >= 3, "earth at age 0.3 s: %d clods, %d fan(s), %d ground quads (clods >= 9, a fan, scar + core + fan)" % [c3, imp.n_fan, imp.n_disc])
	var forward := 0
	for j in c3:
		if (imp._clod[j * 20 + 11] - p.y) > 0.3:
			forward += 1
	_check(forward > c3 / 2, "the clods fly along the shot: %d of %d are ahead of the strike (direction +z)" % [forward, c3])
	_frame(b, imp, 1070)
	_check(imp.n_clod == 0 and imp.n_fan == 0 and imp.n_disc >= 1, "earth at 7 s: clods and fan are gone (%d, %d), the scar remains (%d quads)" % [imp.n_clod, imp.n_fan, imp.n_disc])
	_frame(b, imp, 1000 + 206)
	_check(imp.n_disc == 0 and imp.n_clod == 0 and imp.n_sph == 0, "earth at 20.6 s: nothing left (%d quads, %d clods, %d spheres)" % [imp.n_disc, imp.n_clod, imp.n_sph])
	# --- the soil comes from the palette: the clod colour is the palette's earth, not the old fixed brown
	imp.add_record(ik_earth, 0, 2000, p, 0.0, d, 6)
	_frame(b, imp, 2002)
	var cr: float = imp._clod[12]
	var cg: float = imp._clod[13]
	_check(imp.n_clod > 0 and absf(cr - imp._c_soil.r) < 0.25 and cg > 0.0, "ball clods are the ground's soil colour (%.2f %.2f %.2f; soil %s)" % [imp._clod[12], imp._clod[13], imp._clod[14], str(imp._c_soil)])
	# --- a street: pale chips (more, smaller), pale scuff, no dark pit
	var fs0 := FakeSim.new()
	fs0.veg_w = 10
	fs0.veg_h = 10
	fs0.veg.resize(100)
	fs0.veg[3 * 10 + 2] = MapGen.V_ROAD
	fs0.veg[4 * 10 + 2] = MapGen.V_PLAZA
	fs0.veg[5 * 10 + 2] = MapGen.V_DENS
	var surf_r: int = imp._surface(fs0, Vector2(9.0, 13.0))
	var surf_p: int = imp._surface(fs0, Vector2(9.0, 17.0))
	var surf_w: int = imp._surface(fs0, Vector2(9.0, 21.0))
	_check(surf_r == imp.GK_STREET and surf_p == imp.GK_STREET and surf_w == imp.GK_EARTH, "road and plaza cells are a street (%d, %d), a wood's cell is earth (%d)" % [surf_r, surf_p, surf_w])
	imp.n_clod = 0
	imp.n_disc = 0
	imp.n_fan = 0
	imp._earth(p, d, gy0, 3.0, 5, 0.6, true, true)
	var pave_dark := 0
	for j in imp.n_disc:
		if imp._disc[j * 20 + 12] < 0.1:
			pave_dark += 1
	var chip_r: float = imp._clod[12]
	_check(imp.n_clod >= 12 and pave_dark == 0 and absf(chip_r - imp._c_pave.r) < 0.25, "street: %d pale chips (red %.2f, paving %.2f), no dark pit quad (%d)" % [imp.n_clod, chip_r, imp._c_pave.r, pave_dark])
	# --- water: a column with a crown that rises, breaks and falls, a ring on the surface
	var wp := p + Vector2(10, 0)
	imp.add_record(imp.IK_WATER, 1, 4000, wp, 0.0, d, 5)
	var top := 0.0
	var peak := 0.0
	var rings := 0
	var spheres_mid := 0
	for t in range(1, 40):
		_frame(b, imp, 4000 + t)
		var hi := 0.0
		for j in imp.n_sph:
			hi = maxf(hi, imp._sph[j * 16 + 7])
		if t == 3:
			peak = hi
		if t == 7:
			top = hi
			spheres_mid = imp.n_sph
			for j in imp.n_disc:
				if imp._disc[j * 20 + 16] > 0.5:
					rings += 1
	var gy: float = BoardView.ground_m(wp * 10.0)
	_check(top > gy + 2.0 and spheres_mid >= 14, "water at 0.7 s: column + crown + droplets = %d spheres, top %.1f m over the surface" % [spheres_mid, top - gy])
	_check(rings >= 1, "water: a ring on the surface at 0.7 s (%d)" % rings)
	_frame(b, imp, 4000 + 16)
	var low_at_16 := 0.0
	for j in imp.n_sph:
		low_at_16 = maxf(low_at_16, imp._sph[j * 16 + 7])
	_check(low_at_16 < top, "water breaks and falls: highest piece %.1f m at 1.6 s against %.1f at 0.7 s (peak seen early %.1f)" % [low_at_16 - gy, top - gy, peak - gy])
	var spray: Color = imp._c_spray
	_frame(b, imp, 4005)
	var col_ok := false
	for j in imp.n_sph:
		if absf(imp._sph[j * 16 + 14] - spray.b) < 0.2 and imp._sph[j * 16 + 12] < 0.98:
			col_ok = true
	_check(col_ok, "water pieces take the water's own colour (spray %s from the terrain's sea colour %s)" % [str(spray), str(imp._c_wat)])
	_frame(b, imp, 4000 + 45)
	_check(imp.n_sph == 0 and imp.n_disc == 0 and imp.n_puff == 0, "water at 4.5 s: nothing left (%d spheres, %d quads, %d puffs)" % [imp.n_sph, imp.n_disc, imp.n_puff])
	# --- the second touch: a small strike on earth, on water; a street's chips
	sim.tick = 5000
	imp.n_clod = 0
	imp.n_sph = 0
	imp.n_disc = 0
	imp.n_fan = 0
	imp._bounce(sim, p, d, 3.0, 4)
	var sph_b: int = imp.n_sph
	if wat.x >= 0.0:
		imp._bounce(sim, wat, d, 3.0, 4)
		_check(imp.n_sph > sph_b, "a ball's bounce on real water gives a small column (%d spheres more)" % (imp.n_sph - sph_b))
	_check(imp.n_clod >= 3 and imp.n_clod <= 5 and imp.n_fan == 1, "a ball's bounce on earth: %d small clods and a fan" % imp.n_clod)
	imp.n_clod = 0
	imp.n_sph = 0
	imp.n_disc = 0
	imp.n_puff = 0
	imp._splash(wp, gy, 4.0, 4, 0.45, true)
	var bounce_sph: int = imp.n_sph
	imp.n_sph = 0
	imp._splash(wp, gy, 4.0, 4, 1.5, false)
	_check(bounce_sph > 0 and bounce_sph < imp.n_sph, "a bounce in water is a smaller column (%d spheres against a stone's %d)" % [bounce_sph, imp.n_sph])
	imp._bounce(sim, p, d, 61.0, 4)
	# --- the pools do not grow
	var sph0: int = imp.sph_mmi.multimesh.instance_count
	var clod0: int = imp.clod_mmi.multimesh.instance_count
	var disc0: int = imp.disc_mmi.multimesh.instance_count
	var recs: int = imp._ik.size()
	for i in 300:
		imp.add_record(imp.IK_WATER if i % 3 == 0 else ik_earth, i % 2, 6000, p + Vector2(i % 7, i % 5), 0.0, d, i)
	_frame(b, imp, 6003)
	_check(imp._ik.size() == recs and imp.sph_mmi.multimesh.instance_count == sph0 and imp.clod_mmi.multimesh.instance_count == clod0 and imp.disc_mmi.multimesh.instance_count == disc0 and imp.n_clod <= imp.CLOD_MAX and imp.n_sph <= imp.SPH_MAX and imp.n_disc <= imp.DISC_MAX,
		"300 records in a row: the pool stays %d records, %d spheres, %d clods, %d quads (drawn %d, %d, %d)" % [recs, sph0, clod0, disc0, imp.n_sph, imp.n_clod, imp.n_disc])
	# --- a thin work: the strike reads the cells 1, 0.5 and 2 m along the shot; a stake cell and a camp's palisade are timber
	var fs := FakeSim.new()
	fs.set_cell(10, 10, MapGen.C_PALI)
	var k_pali: int = imp._face_kind(fs, Vector2(20.5, 18.2), Vector2(0, 1))
	fs.set_cell(10, 10, MapGen.C_OPEN)
	fs.stk_c[10 * fs.ob_w + 10] = 1
	fs.set_cell(10, 10, MapGen.C_BUILDING)
	var k_stk: int = imp._face_kind(fs, Vector2(20.5, 18.6), Vector2(0, 1))
	var k_far: int = imp._face_kind(fs, Vector2(20.5, 17.2), Vector2(0, 1))
	fs.set_cell(10, 10, MapGen.C_WALL)
	fs.stk_c[10 * fs.ob_w + 10] = 0
	var k_wall: int = imp._face_kind(fs, Vector2(20.5, 19.0), Vector2(0, 1))
	_check(k_pali == MapGen.C_PALI and k_stk == MapGen.C_BUILDING and k_far == MapGen.C_OPEN and k_wall == MapGen.C_WALL,
		"a thin work is found 0.5 to 2.9 m ahead of the point: camp palisade %d (33), stake cell %d (1, timber), too far %d (0), stone wall %d (2)" % [k_pali, k_stk, k_far, k_wall])
	print("RESULT: ", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


func _bench(b) -> void:
	b._set_paused(false)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000:
		await process_frame
	var imp = b.view3d.fx.imp
	var prim := PackedFloat64Array()
	var dc := PackedFloat64Array()
	var live := 0
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < int(bench * 1000.0):
		await process_frame
		var n_imp: int = imp.n_imp
		live = maxi(live, n_imp)
		if n_imp > 0:
			prim.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
			dc.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
	var pm := 0.0
	var pmax := 0.0
	var dm := 0.0
	var dmax := 0.0
	for x in prim:
		pm += x
		pmax = maxf(pmax, x)
	for x in dc:
		dm += x
		dmax = maxf(dmax, x)
	var n := maxf(float(prim.size()), 1.0)
	print("IMPACT_COST ", JSON.stringify({"frames_live": prim.size(), "max_live_records": live, "prims_mean": int(pm / n), "prims_max": int(pmax), "calls_mean": snappedf(dm / n, 0.1), "calls_max": int(dmax), "sph": imp.n_sph, "clod": imp.get("n_clod"), "disc": imp.n_disc}))
