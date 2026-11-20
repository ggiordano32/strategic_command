extends SceneTree
## The 3D figures' shots (docs/design/art_pipeline.md "3D figures: the pilot"; needs a window): the same scene with the cards and with the models.
##   godot --path . --resolution 1280x720 -s tests/figures3d_shot.gd -- --out=DIR --tag=sprite|model [--soldiers=model] [--battle-look=diorama --quality=high]
##     [--size=1280x720] [--only=close,normal,wide,yaw,mixed,states,seq,guns] [--unit=N] [--step=N] [--guns=key,key]
##   guns   (alone, a different scene: a field gun battery and a mortar battery with their crews, about 100 px a man) DIR/<tag>_guns_<battery>_<state>.png:
##          standing, firing (the frame with the blast), hauled (walking), wrecked
## A real 3D battle on 80 x 60 m of rolling ground (never stepped: the view's clock only): two musketeer units facing each other (side 0 faces
## south, side 1 east), the Spanish pikemen, lancers and buccaneers beside them (cards in both runs). Shots, each DIR/<tag>_<name>.png:
##   close   a man about 120 px tall;  normal   about 30 px (the game's normal zoom);  wide   about 14 px, a whole line
##   yaw0 / yaw22 / yaw30 / yaw60   the camera turned (the cards' direction snaps in 45 degree steps, the models do not)
##   mixed   all five units, models beside cards;  states   frames of standing / walking / firing / fighting / dying (DIR/<tag>_st_<state>_<k>.png)
##   seq     20 frames of a line marching then firing (DIR/<tag>_seq_<k>.png)
const Battle := preload("res://game/battle.gd")
const Terrain := preload("res://sim/terrain.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

var out := "user://"
var tag := "sprite"
var size := Vector2i(1280, 720)
var only: Array = []
var gun_keys: Array = []
var b
var step := -118
var U := 1   # the unit the shots look at: side 1's musketeers, who face north, toward the camera


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1).trim_suffix("/") + "/"
		elif a.begins_with("--tag="):
			tag = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			only = Array(a.get_slice("=", 1).split(","))
		elif a.begins_with("--guns="):
			gun_keys = Array(a.get_slice("=", 1).split(","))   # the batteries' unit keys (default light_gun,mortar)
		elif a.begins_with("--unit="):
			U = int(a.get_slice("=", 1))      # (3: the lancers)
		elif a.begins_with("--step="):
			step = int(a.get_slice("=", 1))   # the walk's step a tick along y (a unit that faces the other way: 118; a run: 300)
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
	b._acc = 0.0
	b.soldiers.upload()
	await _f(2)


func _save(name: String) -> void:
	root.get_texture().get_image().save_png(out + tag + "_" + name + ".png")


func _want(n: String) -> bool:
	return only.is_empty() or n in only


func _look(unit: int, z: float, dx := 0.0, dy := 0.0) -> void:
	b.camera.zoom = Vector2(z, z)
	b._cam_to((Vector2(b.sim.u_cx[unit], b.sim.u_cy[unit]) / 1024.0 + Vector2(dx, dy)) * Battle.PX_PER_M)
	b.camera.force_update_scroll()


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
	if "guns" in only:
		await _guns()
		quit(0)
		return
	var mu := UT.index_of("musketeers")
	var units: Array = [
		Scenarios.unit(0, mu, 24, 30, 22, Scenarios.FACE_DOWN, 8),
		Scenarios.unit(1, mu, 24, 30, 36, Scenarios.FACE_UP, 8),
		Scenarios.unit(0, UT.index_of("w_pikemen"), 24, 50, 22, Scenarios.FACE_DOWN, 8),
		Scenarios.unit(0, UT.index_of("lancers"), 12, 66, 22, Scenarios.FACE_DOWN, 6),
		Scenarios.unit(0, UT.index_of("buccaneers"), 16, 10, 22, Scenarios.FACE_DOWN, 8)]
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(40)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	b.sim.prev_x = b.sim.pos_x.duplicate()
	b.sim.prev_y = b.sim.pos_y.duplicate()
	for u in b.sim.n_units:
		b.sim.u_ftarget[u] = -1
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._fit_camera()
	b.sim.tick = 1000
	await _tick(20)
	print("SHOT path=%s figures=%s" % [b.view3d.path_name(), str(b.view3d.get("figures") != null)])
	if _want("close"):
		_look(U, 8.0)
		await _tick(1)
		_save("close")
	if _want("normal"):
		_look(U, 2.0)
		await _tick(1)
		_save("normal")
	if _want("wide"):
		_look(U, 0.9, 10.0, 0.0)
		await _tick(1)
		_save("wide")
	if _want("yaw"):
		for yd in [0, 22, 30, 60]:
			BoardView.set_view(deg_to_rad(float(yd)), BoardView.elev_deg)
			_look(U, 3.0)
			await _tick(2)
			_save("yaw%d" % yd)
		BoardView.set_view(0.0, BoardView.elev_deg)
	if _want("mixed"):
		_look(U, 3.0, 20.0, -6.0)
		await _tick(2)
		_save("mixed")
	if _want("states"):
		await _states()
	if _want("seq"):
		await _seq()
	quit(0)


## Frames at 0.1 s of five states of the first musketeer unit, at about 100 px a man.
func _states() -> void:
	_look(U, 6.5)
	var sim = b.sim
	var snap := func(name: String) -> void:
		for k in 8:
			await _tick(1)
			_save("st_%s_%d" % [name, k])
	await snap.call("stand")
	# walking: his man moved a step since the last tick, along his facing (south)
	if absi(step) > 200:
		sim.u_run[U] = 1      # (a mount's gallop)
	for k in 8:
		for i in sim.n:
			if sim.unit_of[i] == U:
				sim.pos_y[i] += step
				sim.prev_y[i] = sim.pos_y[i] - step
		sim.u_cy[U] += step
		await _tick(1)
		_save("st_walk_%d" % k)
	for i in sim.n:
		sim.prev_x[i] = sim.pos_x[i]
		sim.prev_y[i] = sim.pos_y[i]
	sim.u_run[U] = 0
	sim.u_ftarget[U] = 0
	await snap.call("fire")
	sim.u_ftarget[U] = -1
	for i in sim.n:
		if sim.unit_of[i] == U and sim.state[i] == 0:
			sim.state[i] = 1
	await snap.call("fight")
	for i in sim.n:
		if sim.unit_of[i] == U:
			sim.state[i] = 0
	await _tick(4)
	# half the unit dies
	var base: int = sim.u_slot_base[U]
	var killed := 0
	for s in sim.u_alive[U]:
		if s % 2 == 0:
			sim.state[sim.slot_soldier[base + s]] = 4
			killed += 1
	sim.u_alive[U] -= killed
	await snap.call("die")


## 20 frames: the line (side 0's musketeers) marches east a few steps, then halts and fires at the other line.
func _seq() -> void:
	var sim = b.sim
	_look(U, 3.5, 4.0, 0.0)
	for i in sim.n:
		if sim.unit_of[i] == U:
			sim.facing[i] = 0
	await _tick(2)
	for k in 20:
		if k < 10:
			for i in sim.n:
				if sim.unit_of[i] == U:
					sim.pos_x[i] += 118
					sim.prev_x[i] = sim.pos_x[i] - 118
			sim.u_cx[U] += 118
		else:
			for i in sim.n:
				sim.prev_x[i] = sim.pos_x[i]
			sim.u_ftarget[U] = 0
		await _tick(1)
		_save("seq_%02d" % k)


## The batteries: field guns (light guns) and mortars, crews with them, a clean scene of their own.
func _guns() -> void:
	var names: Array = gun_keys if not gun_keys.is_empty() else ["light_gun", "mortar"]
	var tys: Array = []
	for nm in names:
		tys.append(UT.index_of(nm))
	var units: Array = []
	for c in tys.size():
		units.append(Scenarios.unit(0, tys[c], UT.size_of(tys[c]), 30 + c * 30, 30, Scenarios.FACE_DOWN))
	b = Battle.new()
	b.custom_scenario = {"width_m": 40 + 30 * tys.size(), "height_m": 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_ROLLING, "relief_m": 1}}
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _f(40)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	var sim = b.sim
	sim.prev_x = sim.pos_x.duplicate()
	sim.prev_y = sim.pos_y.duplicate()
	for u in sim.n_units:
		sim.u_ftarget[u] = -1
		sim.u_gtarget[u] = -1
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._fit_camera()
	sim.tick = 1000
	await _tick(20)
	print("SHOT path=%s figures=%s" % [b.view3d.path_name(), str(b.view3d.get("figures") != null)])
	for u in tys.size():
		var need: int = UT.stat(sim.u_type[u], "m_reload") * UT.stat(sim.u_type[u], "crew")
		var cx := 0.0
		var cy := 0.0
		var n := 0
		for e in sim.n_eng:
			if sim.e_unit[e] == u:
				cx += float(sim.e_x[e])
				cy += float(sim.e_y[e])
				n += 1
		if n == 0:      # (a unit with no engines, e.g. --guns=elephant: its men's centre)
			for i in sim.n:
				if sim.unit_of[i] == u:
					cx += float(sim.pos_x[i])
					cy += float(sim.pos_y[i])
					n += 1
		_look_at(Vector2(cx, cy) / float(maxi(n, 1)) / 1024.0, 6.5)
		var set_state := func(what: String) -> void:
			sim.u_ftarget[u] = 0 if what in ["fire", "loaded"] else -1
			for e in sim.n_eng:
				if sim.e_unit[e] == u:
					sim.e_state[e] = 1 if what == "wreck" else 0
					sim.e_px[e] = sim.e_x[e] - 60 if what == "walk" else sim.e_x[e]
					sim.e_py[e] = sim.e_y[e]
					sim.e_reload[e] = 0 if what == "fire" else need
		for what in ["stand", "fire", "walk", "wreck"]:
			set_state.call(what)
			if what == "wreck":
				for i in sim.n:
					if sim.unit_of[i] == u:
						sim.state[i] = 0
			for k in (3 if what == "walk" else 1):
				await _tick(1)
				_save("guns_%s_%s%s" % [names[u], what, "_%d" % k if what == "walk" else ""])
		set_state.call("stand")
		await _tick(1)


func _look_at(p: Vector2, z: float) -> void:
	b.camera.zoom = Vector2(z, z)
	b._cam_to(p * Battle.PX_PER_M)
	b.camera.force_update_scroll()
