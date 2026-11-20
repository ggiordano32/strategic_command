extends SceneTree
## Pictures of a fortified camp's gate in the 3D view (game/camp3d.gd, the gate's leaves):
##   godot --path . --resolution 1280x720 -s tests/camp_gate_shot.gd -- --out=DIR --faction=england --state=shut|open|filing|broken|burning|burnt
##   [--gate=0] [--zoom=3.0] [--seed=9] [--quality=high] [--low]  Saves DIR/gate_<faction>_<state>.png.
## `filing`: the gate open and a unit's men standing in a column through it; the states are set on the sim's gate tables for the picture only.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CS := preload("res://game/custom/custom_setup.gd")
const CData := preload("res://campaign/cdata.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const UiScale := preload("res://game/ui_scale.gd")

var out := "/tmp"
var fkey := "england"
var state := "shut"
var gate := 0
var seed_v := 9
var zoom := 3.0
var battle: Battle


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("--faction="):
			fkey = a.get_slice("=", 1)
		elif a.begins_with("--state="):
			state = a.get_slice("=", 1)
		elif a.begins_with("--gate="):
			gate = int(a.get_slice("=", 1))
		elif a.begins_with("--seed="):
			seed_v = int(a.get_slice("=", 1))
		elif a.begins_with("--zoom="):
			zoom = float(a.get_slice("=", 1))
	UiScale.load_settings()
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var west: bool = fkey in ["england", "brethren", "itza", "france", "dutch", "new_spain", "tierra_firme", "miskito"]
	CData.use_pack("west" if west else "rome")
	var st := CS.default_setup(seed_v)
	st["map"]["fortified"] = 1
	var bd := CS.build(st)
	battle = Battle.new()
	battle.custom_scenario = bd["scenario"]
	battle.seed_value = int(bd["seed"])
	var fi := CData.faction_index(fkey)
	var uf: Array = []
	for ud in bd["scenario"]["units"]:
		uf.append(fi if int(ud["side"]) == 1 else (0 if fi != 0 else 1))
	battle.unit_faction = uf
	battle.dive = false
	root.add_child(battle)
	await _f(40)
	battle._set_paused(true)
	battle.overlay.visible = false
	battle.hud.visible = false
	battle._fit_camera()
	var sim = battle.sim
	var g := gate
	var c := Vector2(sim.g_x[g], sim.g_y[g]) / 1024.0
	var f := Vector2.from_angle(float(sim.g_dir[g]) * TAU / 1024.0)
	match state:
		"open", "filing":
			sim.g_state[g] = BattleSim.GATE_OPEN
		"broken":
			sim.g_state[g] = BattleSim.GATE_BROKEN
		"burning":
			sim.g_burn[g] = 600
		"burnt":
			sim.g_burn[g] = 1
			battle.view3d.camp._gates_update(true)
			sim.g_burn[g] = 0
			sim.g_state[g] = BattleSim.GATE_BROKEN
	if state == "filing":
		# a unit's men in a column of three through the gate, from outside to inside
		var ub := -1
		for u in sim.n_units:
			if sim.u_side[u] == 1 and sim.u_alive[u] > 20:
				ub = u
				break
		var base: int = sim.u_slot_base[ub]
		var inw := -f
		var lat := Vector2(-f.y, f.x)
		for s2 in sim.u_alive[ub]:
			var i: int = sim.slot_soldier[base + s2]
			var p := c + inw * (-9.0 + float(s2 / 3) * 1.1) + lat * float(s2 % 3 - 1) * 1.4
			var px := int(p.x * 1024.0)
			var py := int(p.y * 1024.0)
			sim.pos_x[i] = px
			sim.pos_y[i] = py
			sim.prev_x[i] = px
			sim.prev_y[i] = py
	battle.view3d.camp.gates_settle()
	battle.camera.zoom = Vector2(zoom, zoom)
	battle._cam_to((c - f * 3.0) * Battle.PX_PER_M)
	await _f(8)
	battle.view3d.camp.gates_settle()
	await _f(4)
	root.get_texture().get_image().save_png("%s/gate_%s_%s.png" % [out, fkey, state])
	print("SHOT done ", state)
	quit()
