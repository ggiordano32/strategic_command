extends SceneTree
## The animation set's gallop (docs/design/art_pipeline.md "The animation pilot"; needs a window):
##   godot --path . -s tests/anim_charge_shot.gd -- --out=DIR [--size=1280x720] [--soldiers=gpu --quality=high] [--anim-pilot=0|1]
## Four mounted units (shock cavalry, lancers, camels, elephants) side by side, standing, then charging east at a run: the view
## reads the unit's run flag and the men's movement (positions are advanced by hand, the sim is never stepped). DIR/charge_0..9.png
## are ten frames at 0.1 s steps, DIR/charge.png the shot at 1 s, DIR/stand.png the units standing.
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

var out := "user://"
var size := Vector2i(1280, 720)
var types: Array = ["cav", "lancers", "camel", "elephant"]
var b


func _initialize() -> void:
	load("res://game/figures3d.gd").force_off = true   # (checks the painted cards: the figures are the default since 2026-11-22)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1).trim_suffix("/") + "/"
		elif a.begins_with("--types="):
			types = Array(a.get_slice("=", 1).split(","))
		elif a.begins_with("--size="):
			var v: String = a.get_slice("=", 1)
			size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _tick(n: int, dx: int) -> void:
	b.sim.tick += n
	b._acc = 0.0
	for i in b.sim.n:
		if b.sim.state[i] == 0:
			b.sim.prev_x[i] = b.sim.pos_x[i]
			b.sim.prev_y[i] = b.sim.pos_y[i]
			b.sim.pos_x[i] += dx * n
	for u in b.sim.n_units:
		b.sim.u_cx[u] += dx * n
	var my := 0.0
	for u in b.sim.n_units:
		my += b.sim.u_cy[u]
	b._cam_to(Vector2(b.sim.u_cx[0], my / float(b.sim.n_units)) / 1024.0 * Battle.PX_PER_M)
	b.soldiers.upload()
	await _f(2)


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
	var units: Array = []
	for c in types.size():
		var ty: int = UT.index_of(types[c])
		units.append(Scenarios.unit(0, ty, mini(UT.size_of(ty), 12), 14, 14 + c * 9, Scenarios.FACE_RIGHT, 4))
	b = Battle.new()
	b.custom_scenario = {"width_m": 100, "height_m": 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(8)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	b.sim.prev_x = b.sim.pos_x.duplicate()
	b.sim.prev_y = b.sim.pos_y.duplicate()
	b.soldiers.upload()
	b._fit_camera()
	b._zoom_at(b.get_viewport_rect().size * 0.5, (3.2 if phone else 4.4) / b.camera.zoom.x)
	await _tick(20, 0)
	await _tick(1, 0)
	root.get_texture().get_image().save_png(out + "stand.png")
	for u in b.sim.n_units:
		b.sim.u_run[u] = 1
	for k in 10:
		await _tick(1, 700)
		root.get_texture().get_image().save_png(out + "charge_%d.png" % k)
	await _tick(10, 700)
	root.get_texture().get_image().save_png(out + "charge.png")
	print("saved charge")
	quit(0)
