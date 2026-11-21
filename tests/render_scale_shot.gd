extends SceneTree
## Render scale shots (docs/design/art_pipeline.md "3D resolution"; needs a window): the same battle frame at several 3D scales, HUD on.
##   godot --path . --resolution 1280x720 -s tests/render_scale_shot.gd -- --out=DIR [--scales=100,75,60,50] [--soldiers=model] [--zooms=close,mid,far]
##     [--size=1280x720] [--tag=name] [--bench] (--bench: fps over 120 frames of a 1,400-man battle at each scale, vsync off)
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const RenderScale := preload("res://game/render_scale.gd")

var out := "user://"
var tag := "rs"
var size := Vector2i(1280, 720)
var scales: Array = [100, 75, 60, 50]
var zooms: Array = ["close", "far"]
var bench := false
var b


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1).trim_suffix("/") + "/"
		elif a.begins_with("--tag="):
			tag = a.get_slice("=", 1)
		elif a.begins_with("--scales="):
			scales = Array(a.get_slice("=", 1).split(","))
		elif a.begins_with("--zooms="):
			zooms = Array(a.get_slice("=", 1).split(","))
		elif a == "--bench":
			bench = true
		elif a.begins_with("--size="):
			var v: String = a.get_slice("=", 1)
			size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	DisplayServer.window_set_size(size)
	root.size = size
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	var mu := UT.index_of("musketeers")
	var units: Array = []
	if bench:
		for k in 8:
			units.append(Scenarios.unit(0, mu, 90, 20 + k * 22, 40, Scenarios.FACE_DOWN, 8))
			units.append(Scenarios.unit(1, mu, 90, 20 + k * 22, 80, Scenarios.FACE_UP, 8))
	else:
		units = [
			Scenarios.unit(0, mu, 24, 30, 22, Scenarios.FACE_DOWN, 8),
			Scenarios.unit(1, mu, 24, 30, 36, Scenarios.FACE_UP, 8),
			Scenarios.unit(0, UT.index_of("w_pikemen"), 24, 50, 22, Scenarios.FACE_DOWN, 8),
			Scenarios.unit(0, UT.index_of("lancers"), 12, 66, 22, Scenarios.FACE_DOWN, 6)]
	b = Battle.new()
	b.custom_scenario = {"width_m": 220 if bench else 80, "height_m": 120 if bench else 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(40)
	b._set_paused(true)
	b._fit_camera()
	print("RS_SOLDIERS ", b.sim.n)
	for s in scales:
		RenderScale.apply_scale(int(s) / 100.0, root)
		if bench:
			RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
			await _f(20)
			var gsum := 0.0
			var t0 := Time.get_ticks_usec()
			for i in 120:
				await _f(1)
				gsum += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
			var dt := (Time.get_ticks_usec() - t0) / 1e6
			print("RS_BENCH scale=%s size=%s fps=%.1f gpu_ms=%.2f" % [s, str(root.size), 120.0 / dt, gsum / 120.0])
			continue
		for z in zooms:
			var zz := 8.0 if z == "close" else (3.0 if z == "mid" else 1.2)
			b.camera.zoom = Vector2(zz, zz)
			b._cam_to((Vector2(b.sim.u_cx[1], b.sim.u_cy[1]) / 1024.0) * Battle.PX_PER_M)
			b.camera.force_update_scroll()
			await _f(4)
			root.get_texture().get_image().save_png("%s%s_%s_%s.png" % [out, tag, z, s])
	quit(0)
