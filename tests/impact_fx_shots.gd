extends SceneTree
## Pictures of the impact effects (docs/design/art_pipeline.md "Impact effects (as built, 2026-11-26)"; needs a window):
##   godot --path . --resolution 1280x720 -s tests/impact_fx_shots.gd -- --out=PREFIX [--old] [--quality=high]
## A river-crossing field; for each case a record (or a sim landing) is planted on its own spot and shot from the game's usual camera
## height (zoom 6) and close (zoom 16) at two ages. --old plants what the old layer drew for the palisade (pale stone chips).
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const MapGen := preload("res://sim/mapgen.gd")
const BattleSim := preload("res://sim/battle_sim.gd")

var out := ""
var old := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a == "--old":
			old = true
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


## The first spot from x on, 6 to 40 m back from the bank, with no wood in the 3 x 3 veg cells round it (the trees would hide the strike).
func _clear_spot(sim, x0: float, bank_y: float) -> Vector2:
	for dx in 200:
		var x := x0 + 4.0 * dx
		var y := bank_y - 8.0
		while y > bank_y - 60.0:
			var ok := true
			for oj in range(-1, 2):
				for oi in range(-1, 2):
					var i := (int(x) >> 2) + oi
					var j := (int(y) >> 2) + oj
					if i < 0 or j < 0 or i >= sim.veg_w or j >= sim.veg_h or (sim.veg[j * sim.veg_w + i] & 3) != 0:
						ok = false
			if ok:
				return Vector2(x, y)
			y -= 4.0
	return Vector2(x0, bank_y - 12.0)


func _run() -> void:
	UiScale._dpr_override = 1.0
	UiScale._touch_override = 0
	var size := Vector2i(1280, 720)
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	UiScale.apply(root)
	var b = Battle.new()
	b.custom_scenario = Scenarios.crossing(0, 5, false, [])
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _f(6)
	b._set_paused(true)
	var sim = b.sim
	var imp = b.view3d.fx.imp
	b.hud.visible = false
	var g: Dictionary = sim.riv
	var slot := 0
	var last_x := 0.0
	for zoom in [6.0, 16.0]:
		for cs in ["grass", "sand", "mud", "street", "water", "bounce_earth", "bounce_water", "palisade"]:
			var x := 40.0 + 20.0 * slot
			slot += 1
			var cy: float = MapGen.river_cy(g, int(x)) / 100.0
			var hw := float(int(g["hw"]))
			var land := _clear_spot(sim, maxf(x, last_x + 30.0), cy - hw)
			last_x = land.x
			var wat := Vector2(x + 7.0, cy)
			var pos := land
			var d := Vector2(1, 0.4).normalized()
			if imp.has_method("_ground_colours"):
				sim.ter_info["palette"] = 1 if cs == "sand" else 3
				imp._mud = 0.9 if cs == "mud" else 0.0
				imp._ground_colours(sim)
			match cs:
				"grass", "sand", "mud":
					imp.add_record(imp.IK_EARTH, 1, sim.tick, land, 0.0, d, 11)
				"street":
					imp.add_record(imp.IK_EARTH, 1, sim.tick, land, 0.0, d, 11)
					if imp.get("_igk") != null:
						imp._igk[imp._ihead - 1] = 1
				"water":
					pos = wat
					imp.add_record(imp.IK_WATER, 1, sim.tick, wat, 0.0, Vector2(0, 1), 11)
				"bounce_earth":
					var run := 10.0
					sim._fx_add(int(land.x * 1024.0), int(land.y * 1024.0), 0, -4096, BattleSim.FXK_BALL, int(run * 1024.0), 0)
					pos = land + Vector2(0, -4.0)
				"bounce_water":
					var dw := 0.0
					while dw < 30.0 and not imp._water_at(sim, land + Vector2(0, dw)):
						dw += 0.5
					var run := (dw + 1.5) / 0.4
					sim._fx_add(int(land.x * 1024.0), int(land.y * 1024.0), 0, 4096, BattleSim.FXK_BALL, int(run * 1024.0), 0)
					pos = land + Vector2(0, dw)
				"palisade":
					imp.add_record(imp.IK_STONE if old else imp.IK_WOOD, 0, sim.tick, land, 1.4, Vector2(0, 1), 11)
			BoardView.set_view(0.0, 45.0)
			b._fit_camera()
			b._cam_to(pos * Battle.PX_PER_M)
			b._zoom_at(b.get_viewport_rect().size * 0.5, zoom / b.camera.zoom.x)
			var done := 0
			for n in [3, 9]:
				if cs == "bounce_water" or cs == "bounce_earth":
					n += 3
				while done < n:
					sim.step()
					done += 1
				b.soldiers.upload()
				b.soldiers.set_alpha(1.0)
				b._view_tick()
				b._cam_to(pos * Battle.PX_PER_M)
				await _f(5)
				var path := "%s_%s_z%d_t%d.png" % [out, cs, int(zoom), n]
				root.get_texture().get_image().save_png(path)
	print("SHOTS_DONE")
	quit()
