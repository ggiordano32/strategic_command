extends SceneTree
## A West town's stake palisade broken in the 3D view (windowed): a stretch is struck through the sim's own damage path
## (`_destr_hit`) until it collapses, and a picture is saved before and after.
##   godot --path . --resolution 1280x720 -s tests/broken_works_shot.gd -- --out=DIR [--seed=12] [--zoom=5.0] [--n=2]
## Saves DIR/stakes_intact.png and DIR/stakes_broken.png (n: how many neighbouring stretches are broken).
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const BoardView := preload("res://game/board_view.gd")
const UT := preload("res://sim/unit_types.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024

var out := "user://"
var sd := 12
var zoom := 5.0
var nbrk := 2
var gate := false
var mode_fort := 21
var b


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v.trim_suffix("/") + "/"
		elif a.begins_with("--seed="): sd = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--n="): nbrk = int(v)
		elif a == "--gate": gate = true
	BoardView.force = "3d"
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	await _frames(4)
	var sc := Scenarios.west_town(mode_fort, 1, 1, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN) if gate else Scenarios.west_town(sd, 1, 2, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	sc["units"] = [Scenarios.unit(0, UT.index_of("light_gun"), 4, 20, 20, 0), Scenarios.unit(1, UT.index_of("buccaneers"), 10, 30, 30, 0)]
	b = Battle.new()
	b.custom_scenario = sc
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	await _frames(40)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	var s = b.sim
	if gate:
		await _gate_run()
		return
	var recs: Array = []
	for bd in s.map_info["city"].get("buildings", []):
		if int(bd[4]) == MapGen.B_STAKES:
			recs.append(bd)
	print("SHOT stake records ", recs.size())
	if recs.size() < 3:
		quit(1)
		return
	var mid := recs.size() / 2
	var r: Array = recs[mid]
	var c := Vector2(float(int(r[0]) + int(r[2])) * 0.5, float(int(r[1]) + int(r[3])) * 0.5)
	BoardView.set_view(0.0, BoardView.elev_deg)
	await _shot("intact", c)
	var broke := 0
	for q in range(mid, mini(mid + nbrk, recs.size())):
		var rr: Array = recs[q]
		var x: int = (int(rr[0]) + int(rr[2])) * M / 2
		var y: int = (int(rr[1]) + int(rr[3])) * M / 2
		var guard := 0
		while s._destr_at(x, y) <= -2 and guard < 400:
			s._destr_hit(x, y, 400, 0, 100)
			guard += 1
		broke += 1
	b._view_tick()   # (what the battle does after a tick: the kit sees the sim's rubble)
	print("SHOT broke ", broke, " rub_n ", s.rub_n)
	await _shot("broken", c)
	BoardView.force = ""
	quit(0)


func _shot(tag: String, c: Vector2) -> void:
	var s = b.sim
	b._acc = 0.0
	b.camera.zoom = Vector2(zoom, zoom)
	b._cam_to(c * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	await _frames(10)
	var f := "%s%s.png" % [out, tag if tag.begins_with("gate") else "stakes_" + tag]
	root.get_texture().get_image().save_png(f)
	print("SHOT saved ", f, " rub_n ", s.rub_n)


## The fort's main gate struck through `_works_strike` (an attacker's shot on the gate's cell) until it breaks.
func _gate_run() -> void:
	var s = b.sim
	print("SHOT gates ", s.n_gates)
	var g := 0
	var c := Vector2(float(s.g_x[g]), float(s.g_y[g])) / float(M)
	if s.g_state[g] != BattleSim.GATE_CLOSED:
		s.g_state[g] = BattleSim.GATE_CLOSED
		s._gate_cells(g)
		b._view_tick()
	BoardView.set_view(deg_to_rad(15.0), BoardView.elev_deg)
	await _shot("gate_shut", c)
	var by := 1 if s.city_def == 0 else 0
	var guard := 0
	while s.g_state[g] == BattleSim.GATE_CLOSED and guard < 400:
		s._works_strike(s.g_x[g], s.g_y[g], 400, by, 100)
		guard += 1
	b._view_tick()
	print("SHOT gate state ", s.g_state[g])
	await _shot("gate_broken", c)
	BoardView.force = ""
	quit(0)
