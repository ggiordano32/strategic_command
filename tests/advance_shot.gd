extends SceneTree
## Attack-move pictures (docs/design/battle_sim.md "Attack-move (as built, 2026-11-25)"):
##   godot --path . --resolution 412x915 -s tests/advance_shot.gd -- --w=412 --h=915 --shots=DIR --mode=bar
##   godot --path . --resolution 1280x720 -s tests/advance_shot.gd -- --w=1280 --h=720 --shots=DIR --mode=marker
## bar: a West musketeer unit and a buccaneer unit selected on a phone (touch, 3x), the Attack-move button lit.
## marker: West musketeers on attack-move halted and firing at an enemy line beside their way; the unit selected,
## its way and point drawn in the attack colour with the crossed swords.
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const UiScale := preload("res://game/ui_scale.gd")
const M := 1024
var b


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var w := 412
	var h := 915
	var shots := ""
	var mode := "bar"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--w="): w = int(a.get_slice("=", 1))
		if a.begins_with("--h="): h = int(a.get_slice("=", 1))
		if a.begins_with("--shots="): shots = a.get_slice("=", 1)
		if a.begins_with("--mode="): mode = a.get_slice("=", 1)
	Kit.anim_override = 0
	var touch := mode == "bar"
	UiScale._dpr_override = 3.0 if touch else 1.0
	UiScale._touch_override = 1 if touch else 0
	DisplayServer.window_set_size(Vector2i(w, h))
	root.size = Vector2i(w, h)
	await _frames(6)
	UiScale.apply(root)
	await _frames(4)
	var mus := UT.index_of("musketeers")
	var units := [Scenarios.unit(0, mus, 60, 200, 260, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.index_of("buccaneers"), 24, 150, 270, Scenarios.FACE_UP),
		Scenarios.unit(1, mus, 30, 235, 165, Scenarios.FACE_DOWN)]
	var sc := {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 100000,
		"deploy_time": 0, "equip": [], "terrain": {"kind": 0}, "units": units}
	b = Battle.new()
	b.custom_scenario = sc
	b.player_side = 0
	b.seed_value = 3
	b.speed_q = 4
	root.add_child(b)
	await _frames(8)
	b._set_paused(true)
	var tag := "%s_%dx%d" % [mode, w, h]
	if mode == "bar":
		b.selection.clear()
		b.selection.append(0)
		b.selection.append(1)
		b.selected = 0
		b._selection_changed()
		await _frames(2)
		b._toggle_advance()
		await _frames(6)
		b.hud.update_cards(b.sim)
		await _frames(4)
		var ab: Control = b.hud.advance_button
		var r := ab.get_global_rect()
		print("%s advance lit %s visible %s rect %s bar_w %d two_rows %s in_viewport %s" % [tag, b.advance_mode,
			ab.is_visible_in_tree(), r, w, b.hud.two_rows, r.position.x >= 0 and r.end.x <= w and r.end.y <= h])
		print("%s halt size %s advance size %s run size %s" % [tag, b.hud.halt_button.size, ab.size, b.hud.run_button.size])
	else:
		var sim = b.sim
		sim.queue_order({"tick": sim.tick, "type": BattleSim.ORDER_ADVANCE, "unit": 0, "x": 200 * M, "y": 110 * M,
			"facing": Scenarios.FACE_UP, "width": BattleSim.files_to_width(sim.u_files[0], sim.u_type[0]), "run": 0})
		var t_hold := -1
		for t in 3000:
			sim.step()
			if t_hold < 0 and sim.u_adv[0] == BattleSim.ADV_HOLD:
				t_hold = sim.tick
			if t_hold >= 0 and sim.tick >= t_hold + 80 and sim.u_ftarget[0] >= 0 and sim.pr_count > 0:
				break
		print("%s halted at %d, now %d, adv %d, order %d, target %d, missiles %d" % [tag, t_hold, sim.tick, sim.u_adv[0],
			sim.u_order[0], sim.u_ftarget[0], sim.pr_count])
		b.selection.clear()
		b.selection.append(0)
		b.selected = 0
		b._selection_changed()
		b._cam_to(Vector2((sim.u_cx[0] + sim.u_cx[2]) / 2, (sim.u_cy[0] + 110 * M) / 2) / M * b.PX_PER_M)
		b.camera.zoom = Vector2(0.75, 0.75)
		await _frames(10)
		b.hud.update_cards(b.sim)
		await _frames(6)
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)
		var img := root.get_texture().get_image()
		img.save_png("%s/%s.png" % [shots, tag])
		print("saved %s/%s.png" % [shots, tag])
	quit(0)
