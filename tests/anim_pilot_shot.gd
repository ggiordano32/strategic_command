extends SceneTree
## The animation pilot's shots (docs/design/art_pipeline.md "The animation pilot"; needs a window):
##   godot --path . -s tests/anim_pilot_shot.gd -- --out=DIR [--anim-pilot=0|1] [--size=1280x720] [--soldiers=cpu|gpu] [--quality=high|low]
##     [--types=principes,musketeers,archer] (unit rows, three to a shot at 1280 x 720)
## A real 3D battle with six units of the pilot's sets (the Roman principes, the West musketeers, the archers; two rows, the
## first facing the camera, the second facing east) shown in four states: standing, suppressed (the unit-level crouch), fighting
## and dying (half of each unit killed), each as a shot (DIR/<state>.png, taken 1.5 s in) and ten frames at 0.1 s steps
## (DIR/<state>_<k>.png, k 0..9). View only: the sim is set up by hand (suppression, states, deaths) and never stepped; only its tick
## advances, as the view's clock. `--anim-pilot=0` draws today's frames for the comparison (tools/sprites/preview/anim_sheet.py).
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

var out := "user://"
var types: Array = ["principes", "musketeers", "archer"]
var size := Vector2i(1280, 720)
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


func _tick(n: int) -> void:
	b.sim.tick += n
	b._acc = 0.0   # (the battle sets the interpolation from this every frame)
	b.soldiers.upload()
	await _f(2)


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(out + name + ".png")


## 15 ticks (1.5 s) to settle then the shot, then ten frames a tick apart.
func _state(name: String) -> void:
	await _tick(1)
	await _f(1)
	_save(name + "_0")
	for k in range(1, 10):
		await _tick(1)
		_save(name + "_%d" % k)
	if name != "dying":
		await _tick(10)
	_save(name)
	print("saved ", name)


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
	var tys: Array = types.map(func(k): return UT.index_of(k))
	var units: Array = []
	for row in 2:
		for c in tys.size():
			units.append(Scenarios.unit(row, tys[c], 12, 24 + c * 8, 24 + row * 9, Scenarios.FACE_DOWN if row == 0 else Scenarios.FACE_RIGHT, 6))
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(8)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	b.sim.sup_on = 1
	b.sim.prev_x = b.sim.pos_x.duplicate()   # (men standing still: the view reads a move from prev to pos)
	b.sim.prev_y = b.sim.pos_y.duplicate()
	var cx := 0.0
	var cy := 0.0
	for u in b.sim.n_units:
		cx += b.sim.u_cx[u]
		cy += b.sim.u_cy[u]
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._fit_camera()
	var z := 5.0 if not (size.x < 1000) else 3.2
	b._zoom_at(b.get_viewport_rect().size * 0.5, z / b.camera.zoom.x)
	b._cam_to(Vector2(cx, cy) / float(b.sim.n_units) / 1024.0 * Battle.PX_PER_M)
	await _tick(20)
	await _state("standing")
	for u in b.sim.n_units:
		b.sim.u_sus[u] = 1 if u % tys.size() != tys.size() - 1 else 2   # suppressed, and the archers pinned
	await _state("suppressed")
	for u in b.sim.n_units:
		b.sim.u_sus[u] = 0
	await _tick(8)
	for i in b.sim.n:
		if b.sim.state[i] == 0:
			b.sim.state[i] = 1
	for u in b.sim.n_units:
		b.sim.u_ftarget[u] = 0 if u % tys.size() != 0 else -1   # (the shooters hold a target)
	await _state("fighting")
	for i in b.sim.n:
		if b.sim.state[i] == 1:
			b.sim.state[i] = 0
	await _tick(8)
	# half of each unit dies this tick
	for u in b.sim.n_units:
		var base: int = b.sim.u_slot_base[u]
		var killed := 0
		for s in b.sim.u_alive[u]:
			if s % 2 == 0:
				var i: int = b.sim.slot_soldier[base + s]
				b.sim.state[i] = 4
				killed += 1
		b.sim.u_alive[u] -= killed
	await _state("dying")
	quit(0)
