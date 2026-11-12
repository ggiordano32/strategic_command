extends SceneTree
## Shots of a wooded field battle (organic wood edges, 2026-11-12), and the wood's drawn-edge measurements.
##   godot --path . --resolution 1280x720 -s tests/wood_shots.gd -- --seed=5 --forest=40 [--map] [--zoom=1.0] [--at=X,Y] --out=FILE.png
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UiScale := preload("res://game/ui_scale.gd")

var battle: Battle
var frame := 0
var out := ""
var seed_v := 5
var forest := 40
var map := false
var zoom := 1.0
var at := Vector2(-1, -1)
var kind := Terrain.K_ROLLING
var bench := false
var scn := ""


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	BoardView.force = "3d"
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--seed="): seed_v = int(v)
		elif a.begins_with("--forest="): forest = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--kind="): kind = int(v)
		elif a.begins_with("--at="): at = Vector2(float(v.get_slice(",", 0)), float(v.get_slice(",", 1)))
		elif a == "--map": map = true
		elif a == "--bench": bench = true
		elif a.begins_with("--scn="): scn = v
	var sc := Scenarios.make("bench_2000" if scn == "" else scn)
	if scn == "":
		sc["terrain"] = {"kind": kind, "seed": seed_v, "forest": forest, "ground": MapGen.PAL_GREEN}
	battle = Battle.new()
	battle.custom_scenario = sc
	battle.seed_value = 7
	battle.dive = false
	root.add_child(battle)


func _process(_d: float) -> bool:
	frame += 1
	if frame == 6:
		battle._set_paused(true)
		battle.hud.visible = false
		if map:
			battle._map_set(true)
		else:
			BoardView.set_view(0.0, 40.0)
		if at.x >= 0.0:
			battle.camera.zoom = Vector2.ONE * zoom
			battle._cam_to(at * Battle.PX_PER_M)
		battle.view3d.sync_camera()
	elif bench and frame == 20:
		_bench.call_deferred()
	elif not bench and frame == 30:
		root.get_texture().get_image().save_png(out)
		var s = battle.sim
		print("field ", s.field_w / 1024, "x", s.field_h / 1024, " veg ", s.veg_w, "x", s.veg_h)
		quit(0)
	return false


func _bench() -> void:
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	for i in 30:
		await process_frame
	var t0 := Time.get_ticks_usec()
	var gpu := 0.0
	for i in 240:
		await process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	print("BENCH frame ms %.3f gpu ms %.3f" % [(Time.get_ticks_usec() - t0) / 240000.0, gpu / 240.0])
	quit(0)
