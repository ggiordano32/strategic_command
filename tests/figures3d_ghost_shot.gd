extends SceneTree
## The soldiers' ghost, cards against figures (docs/design/art_pipeline.md "The figures' ghost"; needs a window):
##   godot --path . --resolution 1280x720 -s tests/figures3d_ghost_shot.gd -- --soldiers=gpu --quality=high --scene=house|woods|probe --mode=cards|figs --z=3 --out=DIR
## Own musketeers behind a house (west_town) or in a wood, a second unit in the open; a picture with the ghost shown and one without.
## DIR/ghost_<scene>_<mode>_z<z>_on.png and _off.png.
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Figures3D := preload("res://game/figures3d.gd")
const Terrain := preload("res://sim/terrain.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

var b
var scene := "house"
var mode := "figs"
var zoom := 3.0
var out := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--scene="): scene = v
		elif a.begins_with("--mode="): mode = v
		elif a.begins_with("--z="): zoom = float(v)
		elif a.begins_with("--out="): out = v
	BoardView.force = "3d"
	Figures3D.force_on = mode == "figs"
	Figures3D.force_off = mode != "figs"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _place(u: int, x: float, y: float) -> void:
	var sim = b.sim
	var n := 0
	for i in sim.n:
		if sim.unit_of[i] == u and sim.state[i] != BattleSim.S_DEAD and sim.state[i] != BattleSim.S_OFF:
			sim.pos_x[i] = int((x + float(n % 8 - 4) * 1.4) * 1024.0)
			sim.pos_y[i] = int((y - float(n / 8) * 1.4) * 1024.0)
			sim.prev_x[i] = sim.pos_x[i]
			sim.prev_y[i] = sim.pos_y[i]
			n += 1
	sim.u_cx[u] = int(x * 1024.0)
	sim.u_cy[u] = int(y * 1024.0)


func _vis(on: bool) -> void:
	var v = b.view3d
	if v.ghost_mmi != null:
		v.ghost_mmi.visible = on
	if v.figures != null:
		for k in v.figures.ghosts:
			(v.figures.ghosts[k] as MultiMeshInstance3D).visible = on


func _run() -> void:
	await _f(3)
	b = Battle.new()
	b.seed_value = 7
	b.dive = false
	if scene == "woods":
		var mu := UT.index_of("musketeers")
		var units: Array = []
		for k in 4:
			units.append(Scenarios.unit(k % 2, mu, 24, 60 + (k / 2) * 40 + (k % 2) * 80, 100 if k % 2 == 0 else 20, Scenarios.FACE_DOWN if k % 2 == 0 else Scenarios.FACE_UP, 12))
		b.custom_scenario = {"width_m": 220, "height_m": 140, "ai_sides": [1], "units": units, "orders": [], "terrain": {"kind": Terrain.K_FLAT, "woods": [[110, 60, 40, 24, 3]]}}
	else:
		b.scenario_id = "skirmish" if scene == "probe" else "west_town"
	root.add_child(b)
	await _f(30)
	if scene == "probe":
		# the webcheck's probe (game/view3d.gd _ghost_probe) on the skirmish: "GHOST_PROBE units=N worst_frac=F ..."
		await b.view3d._ghost_probe()
		quit(0)
		return
	var sim = b.sim
	b._set_paused(true)
	var mine: Array = []
	var theirs := -1
	for k in sim.n_units:
		var fig_unit := b.view3d.figures == null
		if b.view3d.figures != null:
			for key in b.view3d.figures.sets:
				fig_unit = fig_unit or (b.soldiers._unit_look[k] & 63) == int(b.view3d.figures.sets[key][0])
		if sim.u_alive[k] >= 10 and sim.u_cls[k] != 5 and (fig_unit or sim.u_side[k] != b.player_side):
			if sim.u_side[k] == b.player_side and mine.size() < 2:
				mine.append(k)
			elif sim.u_side[k] != b.player_side and theirs < 0:
				theirs = k
	var cx := 110.0
	var cy := 60.0
	var hh := 8.0
	if scene == "house":
		var bl: Array = (sim.map_info["city"] as Dictionary).get("buildings", [])
		var r: Array = bl[mini(3, bl.size() - 1)]
		cx = float(int(r[0]) + int(r[2])) * 0.5
		cy = float(int(r[1]) + int(r[3])) * 0.5
		hh = float(int(r[3]) - int(r[1])) * 0.5
		_place(mine[0], cx - 5.0, cy - hh + 0.5)
		_place(mine[1], cx + 12.0, cy + hh + 9.0)
	else:
		_place(mine[0], cx, cy)
		_place(mine[1], cx + 24.0, cy + hh + 14.0)
	_place(theirs, cx + 60.0, cy - hh)
	BoardView.set_view(0.0, 28.0)
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._view_tick()
	b._fit_camera()
	b._zoom_at(b.get_viewport_rect().size * 0.5, zoom / b.camera.zoom.x)
	b._cam_to(Vector2(cx + 6.0, cy + 3.0) * Battle.PX_PER_M)
	b.hud.visible = false
	await _f(20)
	b.soldiers.upload()
	for on in [true, false]:
		_vis(on)
		await _f(6)
		var path := "%s/ghost_%s_%s_z%s_%s.png" % [out, scene, mode, str(zoom), "on" if on else "off"]
		root.get_texture().get_image().save_png(path)
		print("SHOT ", path, " figs=", b.view3d.figures != null)
	quit(0)
