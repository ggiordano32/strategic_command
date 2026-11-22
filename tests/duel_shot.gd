extends SceneTree
## Fighting on the sim's beat: shots of two units fighting at close zoom (docs/design/art_pipeline.md "Fighting on the sim's beat";
## needs a window):
##   godot --path . -s tests/duel_shot.gd -- --out=DIR --pair=infantry|muskets [--size=1280x720] [--duel=0] [--start=60] [--frames=40]
##     [--sub=2] [--zoom=6] [--broken] [--stills=a,b] --soldiers=gpu --quality=high --anim-pilot=1
## A real battle (the sim steps, paused between the shots): two units 10 m apart fight; `--start` ticks run first, then `--frames` ticks are
## shot, `--sub` shots a tick (the view's interpolation at 0, 1/sub ..): DIR/f_<k>.png. `--duel=0` is today's looped attack; `--broken` holds both units disordered (u_disorder 60): not a formed line.
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const SpriteOb := preload("res://game/sprite_ob.gd")

var out := "user://"
var pair := "infantry"
var size := Vector2i(1280, 720)
var start := 60
var frames := 40
var sub := 2
var zoom := 6.0
var men := 24
var broken := false
var b


func _initialize() -> void:
	load("res://game/figures3d.gd").force_off = true   # (checks the painted cards: the figures are the default since 2026-11-22)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1).trim_suffix("/") + "/"
		elif a.begins_with("--pair="):
			pair = a.get_slice("=", 1)
		elif a.begins_with("--start="):
			start = int(a.get_slice("=", 1))
		elif a.begins_with("--frames="):
			frames = int(a.get_slice("=", 1))
		elif a.begins_with("--sub="):
			sub = int(a.get_slice("=", 1))
		elif a.begins_with("--zoom="):
			zoom = float(a.get_slice("=", 1))
		elif a == "--broken":
			broken = true
		elif a.begins_with("--men="):
			men = int(a.get_slice("=", 1))
		elif a.begins_with("--size="):
			var v: String = a.get_slice("=", 1)
			size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _tick() -> void:
	if broken:
		for u in b.sim.n_units:
			b.sim.u_disorder[u] = 60   # (both lines broken: their men turn to their own enemy)
	b._do_tick()
	b.soldiers.upload()
	b._view_tick()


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
	var ka := "principes"
	var kb := "hoplites"
	var files := 12
	if pair == "muskets":
		ka = "musketeers"
		kb = "native_warriors"
	var gap := 2
	var orders: Array = [{"tick": 0, "type": 2, "unit": 0, "target": 1, "run": 0}, {"tick": 0, "type": 2, "unit": 1, "target": 0, "run": 0}]
	if pair == "muskets":
		gap = 1   # the warriors charge (run) onto a line that fires and holds
		orders = [{"tick": 0, "type": 2, "unit": 1, "target": 0, "run": 1}]
	var units: Array = [
		Scenarios.unit(0, UT.index_of(ka), men, 41 - gap, 30, Scenarios.FACE_RIGHT, files),
		Scenarios.unit(1, UT.index_of(kb), men, 41 + gap, 30, Scenarios.FACE_LEFT, files)]
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 60, "ai_sides": [], "units": units, "orders": orders, "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _f(8)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	if pair == "muskets":
		b.sim.u_ammo[0] = 0   # (the line has fired its last round: a melee with the butt and the bayonet)
		for i in b.sim.n:
			if b.sim.unit_of[i] == 0:
				b.sim.ammo[i] = 0
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._fit_camera()
	b.camera.zoom = Vector2(zoom, zoom)   # (past the game's own zoom limit: a close look)
	b.camera.force_update_scroll()
	b._cam_to(Vector2(41.0, 35.0 if pair == "muskets" else 30.0) * Battle.PX_PER_M)
	await _f(4)
	print("phase ", b.sim.phase, " set ", SpriteOb.anim, " duel ", SpriteOb.duel)
	for t in start:
		_tick()
		if t % 8 == 7:
			await _f(1)
	var k := 0
	for t in frames:
		_tick()
		for s in sub:
			b._acc = 0.1 * float(s) / float(sub)
			await _f(2)
			root.get_texture().get_image().save_png(out + "f_%d.png" % k)
			k += 1
	var fighting := 0
	var dead := 0
	for i in b.sim.n:
		if b.sim.state[i] == 1:
			fighting += 1
		elif b.sim.state[i] == 4:
			dead += 1
	print("shot ", k, " frames; fighting ", fighting, " dead ", dead)
	quit(0)
