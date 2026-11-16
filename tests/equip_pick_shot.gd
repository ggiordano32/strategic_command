extends SceneTree
## Stills of the pick-up badges (windowed, view only): a siege with a foot unit selected at a phone's landscape size.
##   godot --path . --resolution 1182x545 -s tests/equip_pick_shot.gd -- --view=top|3d --phase=deploy|battle --out=FILE.png [--zoom=2.2]
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const BoardView := preload("res://game/board_view.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UiScale := preload("res://game/ui_scale.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")

var view := "top"
var phase := "deploy"
var out := "user://equip_pick.png"
var zoom := 0.0


func _initialize() -> void:
	UiScale.load_settings()
	UiScale._touch_override = 1
	ConfirmOrders.force = "off"
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--view="): view = v
		elif a.begins_with("--phase="): phase = v
		elif a.begins_with("--out="): out = v
		elif a.begins_with("--zoom="): zoom = float(v)
	BoardView.force = view
	_run.call_deferred()


func _run() -> void:
	var sc := Scenarios.siege_test(3, 2, 2, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_RING, 0,
		{"ladders": 2, "ram": 1, "towers": 1, "poles": 1, "mantlets": 2})
	if phase == "deploy":
		sc["deploy_time"] = 600
	var b := Battle.new()
	b.custom_scenario = sc
	b.seed_value = 1
	b.dive = false
	root.add_child(b)
	while not b.loaded:
		await process_frame
	for i in 12:
		await process_frame
	b._set_paused(true)
	var sim = b.sim
	var u := -1
	for k in sim.n_units:
		if sim.u_side[k] == b.player_side and sim.u_cls[k] == 0 and sim.u_state[k] == BattleSim.U_READY:
			u = k
			break
	b._select(u)
	# The camera on the mantlets and the ladders between (about 4.5 screen px a metre: the whole siege line shows).
	var pm := Vector2.ZERO
	var nm := 0
	var pl := Vector2.ZERO
	var nl := 0
	for q in sim.n_eq:
		var qp := Vector2(sim.q_x[q], sim.q_y[q]) / 1024.0
		if sim.q_kind[q] == BattleSim.EQ_MANTLET:
			pm += qp
			nm += 1
		else:
			pl += qp
			nl += 1
	var c := (pm / float(maxi(nm, 1)) + pl / float(maxi(nl, 1))) * 0.5
	b.camera.zoom = Vector2.ONE * (zoom if zoom > 0.0 else 4.5 / Battle.PX_PER_M)
	b._cam_to(c * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	for i in 40:
		await process_frame
	root.get_texture().get_image().save_png(out)
	print("saved ", out, " badges ", b.overlay.equip_badges)
	quit(0)
