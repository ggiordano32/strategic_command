extends SceneTree
## Shots of the impact effects (docs/design/art_pipeline.md "Impact effects (as built, 2026-11-13)"; needs a window):
##   godot --script res://tests/impact_shot.gd -- --out=PREFIX [--sc=test_pike_shot] [--kind=ball|stone|strike|ball_strike]
##     [--after=3,12,40] [--z=ZOOM] [--weather=rain] [--quality=high|low] [--size=1280x720] [--seed=7] [--bench=SECONDS]
## It steps the sim until a landing of the kind appears in the fx ring, centres the camera on it and shoots it at each age in --after.
## With --bench it instead runs the battle unpaused and prints the frame time (one line "IMPACT_BENCH {...}").
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const BattleSim := preload("res://sim/battle_sim.gd")

var out := ""
var sc := "test_pike_shot"
var kind := "ball"
var after := [3, 12, 40]
var zoom := 6.0
var size := Vector2i(1280, 720)
var seed_v := 7
var bench := 0.0
var skip := 0
var pre := 100
var tilt := 45.0
var yaw := 0.0
var inject := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--sc="): sc = v
		elif a.begins_with("--kind="): kind = v
		elif a.begins_with("--after="):
			after = []
			for s in v.split(","):
				after.append(int(s))
		elif a.begins_with("--z="): zoom = float(v)
		elif a.begins_with("--size="): size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
		elif a.begins_with("--seed="): seed_v = int(v)
		elif a.begins_with("--bench="): bench = float(v)
		elif a.begins_with("--skip="): skip = int(v)
		elif a.begins_with("--pre="): pre = int(v)
		elif a.begins_with("--tilt="): tilt = float(v)
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--inject="): inject = v
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	UiScale._dpr_override = 1.0
	UiScale._touch_override = 0
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	UiScale.apply(root)
	if bench > 0.0:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var b = Battle.new()
	if sc == "guns":
		b.custom_scenario = _guns()
	else:
		b.scenario_id = sc
	b.seed_value = seed_v
	b.dive = false
	root.add_child(b)
	await _f(6)
	b.sim.ai_sides[0] = 1
	b._set_paused(true)
	if bench > 0.0:
		b._fit_camera()
		for t in pre:
			b.sim.step()
		b.soldiers.upload()
		b._view_tick()
		b._set_paused(false)
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 3000:
			await process_frame
		var fr := PackedFloat64Array()
		var last := Time.get_ticks_usec()
		var t1 := Time.get_ticks_msec()
		var imp = b.view3d.fx.imp if b.view3d != null and b.view3d.get("fx") != null else null
		var imp_us0: int = imp.us_total if imp != null else 0
		var nimp := 0
		while Time.get_ticks_msec() - t1 < int(bench * 1000.0):
			await process_frame
			var now := Time.get_ticks_usec()
			fr.append((now - last) / 1000.0)
			last = now
			if imp != null:
				nimp = maxi(nimp, int(imp.n_imp))
		fr.sort()
		var sum := 0.0
		for x in fr:
			sum += x
		print("IMPACT_BENCH ", JSON.stringify({"mean_ms": snappedf(sum / maxf(fr.size(), 1.0), 0.01), "p95_ms": snappedf(fr[int(fr.size() * 0.95)], 0.01), "frames": fr.size(), "imp_cpu_ms_frame": snappedf(float((imp.us_total - imp_us0) if imp != null else 0) / 1000.0 / maxf(fr.size(), 1.0), 0.001), "max_live": nimp, "registered": imp.n_regd if imp != null else -1}))
		print("IMPACT_STATE tick ", b.sim.tick, " over ", b.sim.get("over"), " fx_recent ", Array(b.sim.fx_t).filter(func(t): return t > b.sim.tick - 100).size())
		quit()
		return
	if inject != "":
		await _inject_shots(b)
		quit()
		return
	var want: int = {"ball": BattleSim.FXK_BALL, "stone": BattleSim.FXK_STONE, "strike": BattleSim.FXK_STRIKE, "ball_strike": BattleSim.FXK_BALL_STRIKE}[kind]
	var sim = b.sim
	var seen := 0
	var pos := Vector2.ZERO
	var found := false
	for t in 6000:
		sim.step()
		for k in sim.fx_t.size():
			if sim.fx_t[k] == sim.tick - 1 and sim.fx_k[k] == want:
				if seen >= skip:
					pos = Vector2(sim.fx_x[k], sim.fx_y[k]) / 1024.0
					found = true
					break
				seen += 1
		if found:
			break
	print("found ", found, " at tick ", sim.tick, " pos ", pos)
	if not found:
		quit()
		return
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._view_tick()
	BoardView.set_view(deg_to_rad(yaw), tilt)
	b._fit_camera()
	b._cam_to(pos * Battle.PX_PER_M)
	var c := b.get_viewport_rect().size * 0.5
	b._zoom_at(c, zoom / b.camera.zoom.x)
	b.hud.visible = false
	var done := 0
	for n in after:
		while done < n:
			sim.step()
			done += 1
		b.soldiers.upload()
		b.soldiers.set_alpha(1.0)
		b._view_tick()
		b._cam_to(pos * Battle.PX_PER_M)
		await _f(6)
		var path := "%s_%s_t%d.png" % [out, kind, n]
		root.get_texture().get_image().save_png(path)
		print("saved ", path)
	quit()


## --inject=water|wood|stone: a record planted on the field's middle (a water one needs no water: the record says what it is).
func _inject_shots(b) -> void:
	var sim = b.sim
	for t in 5:
		sim.step()
	var pos := Vector2(sim.field_w, sim.field_h) / 1024.0 * 0.5
	var imp = b.view3d.fx.imp
	var ik: int = {"water": 1, "wood": 3, "stone": 2}[inject]
	var big := "--big" in OS.get_cmdline_user_args()
	imp.add_record(ik, 1 if big else 0, sim.tick, pos, 2.0 if ik != 1 else 0.0, Vector2(0, 1), 5)
	BoardView.set_view(deg_to_rad(yaw), tilt)
	b._fit_camera()
	b._cam_to(pos * Battle.PX_PER_M)
	b._zoom_at(b.get_viewport_rect().size * 0.5, zoom / b.camera.zoom.x)
	b.hud.visible = false
	var done := 0
	for n in after:
		while done < n:
			sim.step()
			done += 1
		b.soldiers.upload()
		b.soldiers.set_alpha(1.0)
		b._view_tick()
		b._cam_to(pos * Battle.PX_PER_M)
		await _f(6)
		var path := "%s_%s_t%d.png" % [out, inject, n]
		root.get_texture().get_image().save_png(path)
		print("saved ", path)


## A battery-heavy field: 8 guns and 8 stone throwers in two lines firing at six blocks of pikes 120-200 m off (--sc=guns).
func _guns() -> Dictionary:
	var us: Array = []
	for i in 16:
		us.append(Scenarios.unit(0, UT.index_of("field_gun"), 12, 30 + i * 22, 300, Scenarios.FACE_UP))
	for i in 6:
		us.append(Scenarios.unit(1, UT.index_of("w_pikemen"), 120, 80 + i * 50, 120, Scenarios.FACE_DOWN))
	return {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "units": us}
