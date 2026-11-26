extends SceneTree
## Frame cost of the men as cards and as 3D figures (docs/design/art_pipeline.md "3D figures: the pilot"; needs a window):
##   godot --path . --resolution 1280x720 -s tests/figures3d_bench.gd -- --men=1000 [--z=2] [--soldiers=model|gpu] [--battle-look=diorama --quality=high] [--size=844x390]
## `men` musketeers in lines of 60 (half a side each), both sides AI, the battle running; `--z` the camera's zoom (a man is 15 x z px tall) on the
## middle of the field. After 3 s of warm-up, 600 frames: mean and p95 frame time, GPU time, draw calls, primitives, the figures' fill time per tick.
## One line "FIG_BENCH {json}".
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

var men := 1000
var zoom := 2.0
var size := Vector2i(1280, 720)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--men="): men = int(v)
		elif a.begins_with("--z="): zoom = float(v)
		elif a.begins_with("--size="): size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var phone := size.x < 1000 or size.y < 500
	UiScale._dpr_override = 3.0 if phone else 1.0
	UiScale._touch_override = 1 if phone else 0
	DisplayServer.window_set_size(size)
	root.size = size
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	var mu := UT.index_of("musketeers")
	var nu := maxi(men / 60, 2)
	var units: Array = []
	var w := 400
	for k in nu:
		var side := k % 2
		var row := k / 2
		units.append(Scenarios.unit(side, mu, 60, 30 + (row % 6) * 55, (80 if side == 0 else 140) + (row / 6) * 12, Scenarios.FACE_DOWN if side == 0 else Scenarios.FACE_UP, 20))
	var b = Battle.new()
	b.custom_scenario = {"width_m": w, "height_m": 220, "ai_sides": [0, 1], "units": units, "orders": [], "terrain": {"kind": Terrain.K_FLAT}}
	b.seed_value = 3
	b.dive = false
	root.add_child(b)
	await _f(40)
	b.hud.visible = false
	b.sim.ai_sides[0] = 1
	b.sim.ai_sides[1] = 1
	b._set_paused(false)
	b._fit_camera()
	b.camera.zoom = Vector2(zoom, zoom)
	b._cam_to(Vector2(w * 0.5, 110.0) * Battle.PX_PER_M)
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000:
		await process_frame
	var frames := PackedFloat64Array()
	var gpu := 0.0
	var ng := 0
	var draws := 0
	var prims := 0
	var fill := 0
	var nfill := 0
	var last := Time.get_ticks_usec()
	for i in 600:
		await process_frame
		var n := Time.get_ticks_usec()
		frames.append((n - last) / 1000.0)
		last = n
		var g := RenderingServer.viewport_get_measured_render_time_gpu(vp)
		if g > 0.0:
			gpu += g
			ng += 1
		draws = maxi(draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		prims = maxi(prims, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		if b.view3d.figures != null:
			fill += b.view3d.figures.fill_us
			nfill += 1
	var s := frames.duplicate()
	s.sort()
	var tot := 0.0
	for x in s:
		tot += x
	var alive := 0
	for u in b.sim.n_units:
		alive += int(b.sim.u_alive[u])
	var fg = b.view3d.figures
	var res := {"men": alive, "z": zoom, "w": size.x, "h": size.y, "avg_ms": snappedf(tot / s.size(), 0.01), "p95_ms": snappedf(s[int(s.size() * 0.95)], 0.01),
		"gpu_ms": snappedf(gpu / maxf(ng, 1), 0.01), "draws": draws, "prims": prims, "fig": fg != null, "ghosts": fg.ghosts.size() if fg != null else 0, "far": fg != null and fg.far, "verts": fg.verts_drawn() if fg != null else 0, "tris": fg.tris_drawn() if fg != null else 0,
		"fill_us": (fill / maxi(nfill, 1)) if nfill > 0 else 0, "man_px": snappedf(fg.man_px(), 0.1) if fg != null else zoom * 15.0,
		"upload_us": b.soldiers.upload_us}
	print("FIG_BENCH ", JSON.stringify(res))
	quit(0)
