extends SceneTree
## The melee sets in a fight (docs/design/art_pipeline.md "Melee sets (as built, 2026-11-15)"; needs a window):
##   godot --path . -s tests/side_set_shot.gd -- --out=DIR --pair=pikes|muskets [--size=1280x720] [--side=0] [--frames=40] [--sub=2]
##     [--zoom=6] [--men=48] [--yaw=0] [--tilt=38] --soldiers=gpu --quality=high --anim-pilot=1
## pikes: a pike block attacked in the rear (the turned men draw the short sword, the others keep their levelled pikes); muskets: a line out
## of powder and a line of heavy swords meeting it (bayonets). The sim runs until some men are on a melee set (SideView.swapped), then `--frames` ticks are shot
## (`--sub` shots a tick): DIR/f_<k>.png; `--side=0` is the same fight without the swap.
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const SpriteOb := preload("res://game/sprite_ob.gd")

var out := "user://"
var pair := "pikes"
var size := Vector2i(1280, 720)
var start := 12
var frames := 40
var sub := 2
var zoom := 6.0
var men := 24
var broken := false
var yaw := 0.0
var tilt := 38.0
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
		elif a.begins_with("--yaw="):
			yaw = float(a.get_slice("=", 1))
		elif a.begins_with("--tilt="):
			tilt = float(a.get_slice("=", 1))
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
	var ka := "w_pikemen"
	var kb := "heavy"
	var files := 12
	var orders: Array = [{"tick": 0, "type": 2, "unit": 1, "target": 0, "run": 1}]
	var units: Array = [
		Scenarios.unit(0, UT.index_of(ka), men, 46, 30, Scenarios.FACE_RIGHT, files),
		Scenarios.unit(1, UT.index_of(kb), men / 2, 36, 30, Scenarios.FACE_RIGHT, 12)]   # (behind the block, facing it)
	if pair == "muskets":
		ka = "musketeers"
		kb = "heavy"
		files = 18
		orders = [{"tick": 0, "type": 2, "unit": 1, "target": 0, "run": 0}, {"tick": 0, "type": 2, "unit": 0, "target": 1, "run": 0}]
		units = [
			Scenarios.unit(0, UT.index_of(ka), men, 41, 30, Scenarios.FACE_RIGHT, files),
			Scenarios.unit(1, UT.index_of(kb), men, 47, 30, Scenarios.FACE_LEFT, files)]
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 60, "ai_sides": [], "units": units, "orders": orders, "terrain": {"kind": Terrain.K_FLAT}}
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _f(8)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	if pair == "muskets":
		b.sim.u_ammo[0] = 0   # (the line has fired its last round: a melee with the bayonet and the butt)
		b.sim.u_skirm[0] = 0
		for i in b.sim.n:
			if b.sim.unit_of[i] == 0:
				b.sim.ammo[i] = 0
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._fit_camera()
	BoardView.set_view(deg_to_rad(yaw), tilt)
	b.camera.zoom = Vector2(zoom, zoom)   # (past the game's own zoom limit: a close look)
	b.camera.force_update_scroll()
	b._cam_to(Vector2(41.0 if pair == "pikes" else 44.0, 28.5) * Battle.PX_PER_M)
	await _f(4)
	print("phase ", b.sim.phase, " set ", SpriteOb.anim, " duel ", SpriteOb.duel, " side ", SpriteOb.side)
	var waited := 0
	while b.soldiers._side.swapped < (6 if pair == "pikes" else 10) and waited < 900:
		_tick()
		waited += 1
		if waited % 8 == 7:
			await _f(1)
	print("melee sets after ", waited, " ticks: ", b.soldiers._side.swapped, " men on them")
	if pair == "muskets":
		var c := Vector2.ZERO
		var cn := 0
		for i in b.sim.n:
			if b.sim.state[i] == 1:
				c += Vector2(b.sim.pos_x[i], b.sim.pos_y[i]) / 1024.0
				cn += 1
		if cn > 0:
			b._cam_to(c / float(cn) * Battle.PX_PER_M)   # (the camera on the fighting men)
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
