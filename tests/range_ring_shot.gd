extends SceneTree
## Range rings of every selected shooter on a paused battle (V1 of the 2026-11-26 view audit): a screenshot for a
## before / after pixel comparison, and the cost of drawing the rings of the whole selection (windowed):
##   godot --path . --resolution 1280x720 -s tests/range_ring_shot.gd -- --out=FILE.png [--seed=7] [--zoom=1.2]
##       [--time] [--uncached]
## --time: prints the milliseconds _draw_range takes for every selected unit (mean of 120 frames, run inside the
## overlay's draw signal); --uncached empties the ring cache before each call (the cost without it).
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
var battle: Battle
var out := "user://range_ring.png"
var seed_value := 7
var zoom := 1.2
var timing := false
var uncached := false
var frame := 0
var us_total := 0
var us_frames := 0
var cost_unit := false


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--seed="): seed_value = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a == "--time": timing = true
		elif a == "--uncached": uncached = true
	battle = Battle.new()
	# A rolling-ground West town: eleven shooting units against pikes (the rings read the ground and the houses).
	var city := {"seed": 12, "level": 1, "walls": 0, "bld": [1, 2, 4], "plan": MapGen.CUL_LATIN, "coast": 1,
		"founder": MapGen.CUL_LATIN, "west": 1}
	var terr := {"kind": Terrain.K_ROLLING, "seed": 710, "forest": 0, "ground": MapGen.PAL_GREEN}
	var atk: Array = []
	for k in 11:
		atk.append([UT.index_of("musketeers" if k % 2 == 0 else "archer"), 40])
	var r := Scenarios.settlement(city, terr, atk, [[UT.index_of("w_pikemen"), 40]], 1, [])
	battle.custom_scenario = r["scenario"]
	battle.seed_value = seed_value
	root.add_child(battle)


func _on_draw() -> void:
	if not cost_unit:
		return
	var ov = battle.overlay
	var t0 := Time.get_ticks_usec()
	for u in ov.selected_units:
		if uncached and "_range_cache" in ov:
			ov._range_cache.clear()
		ov._draw_range(u, 0.0, TAU, Color(1, 1, 1, 0.45), 2.0)
	us_total += Time.get_ticks_usec() - t0
	us_frames += 1


func _process(_d: float) -> bool:
	frame += 1
	if frame == 5:
		battle.paused = true
		battle.hud.visible = false
		if battle.dive_t >= 0.0:
			battle.dive_finish()
	if frame == 30:
		var s = battle.sim
		battle.selection.clear()
		var cx := 0
		var cy := 0
		for u in s.n_units:
			if battle._mine(u) and s.u_state[u] == BattleSim.U_READY and s.t_m_range[s.u_type[u]] > 0:
				battle.selection.append(u)
				cx += s.u_cx[u]
				cy += s.u_cy[u]
		var n := battle.selection.size()
		print("selected shooters: ", n)
		if n > 0:
			battle.selected = battle.selection[0]
			battle._selection_changed()
			battle._cam_to(Vector2(cx / n, cy / n) / 1024.0 * battle.PX_PER_M)
		battle.camera.zoom = Vector2.ONE * zoom
		battle.overlay.draw.connect(_on_draw)
	if frame == 60:
		if timing:
			cost_unit = true
		else:
			get_root().get_texture().get_image().save_png(out)
			print("saved ", out)
			quit()
	if frame == 190 and timing:
		print("range ring cost per frame, ms: %.3f over %d frames, %d units%s" % [us_total / 1000.0 / maxi(us_frames, 1),
			us_frames, battle.selection.size(), " (cache emptied each call)" if uncached else ""])
		quit()
	return false
