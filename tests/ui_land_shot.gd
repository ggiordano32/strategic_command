extends SceneTree
## Land battle HUD shots in matching states (for the sea UI side-by-side): idle, one, several, order, menu, result; --deploy: deployment.
##   godot --path . --resolution WxH -s tests/ui_land_shot.gd -- --w=844 --h=390 --shots=DIR [--deploy] [--nontouch]
const Battle := preload("res://game/battle.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const UiScale := preload("res://game/ui_scale.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
var b
func _frames(n: int) -> void:
	for i in n:
		await process_frame
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var w := 844
	var h := 390
	var shots := ""
	var deploy := false
	var nontouch := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--w="): w = int(a.get_slice("=", 1))
		if a.begins_with("--h="): h = int(a.get_slice("=", 1))
		if a.begins_with("--shots="): shots = a.get_slice("=", 1)
		if a == "--deploy": deploy = true
		if a == "--nontouch": nontouch = true
	Kit.anim_override = 0
	UiScale._dpr_override = 1.0 if nontouch else 3.0
	UiScale._touch_override = 0 if nontouch else 1
	DisplayServer.window_set_size(Vector2i(w, h))
	root.size = Vector2i(w, h)
	await _frames(6)
	UiScale.apply(root)
	await _frames(4)
	var sc: Dictionary
	if deploy:
		sc = {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
			Scenarios.unit(0, UT.HEAVY, 100, 150, 270, Scenarios.FACE_UP),
			Scenarios.unit(0, UT.PIKE, 100, 100, 270, Scenarios.FACE_UP),
			Scenarios.unit(0, UT.index_of("archers") if UT.index_of("archers") >= 0 else UT.HEAVY, 60, 200, 270, Scenarios.FACE_UP),
			Scenarios.unit(1, UT.HEAVY, 100, 150, 60, Scenarios.FACE_DOWN)],
			"terrain": {"kind": 0}, "deploy_time": 600}
	else:
		var us := [Scenarios.unit(0, UT.HEAVY, 80, 130, 170, 0), Scenarios.unit(0, UT.PIKE, 80, 160, 170, 0),
			Scenarios.unit(0, UT.index_of("spear"), 60, 190, 170, 0),
			Scenarios.unit(1, UT.HEAVY, 80, 140, 60, 512), Scenarios.unit(1, UT.PIKE, 80, 180, 60, 512)]
		sc = Scenarios._test(us, [])
	sc["ai_sides"] = [1]
	b = Battle.new()
	b.custom_scenario = sc
	b.player_side = 0
	b.seed_value = 5
	b.speed_q = 4
	root.add_child(b)
	await _frames(10)
	var tag := "land_%dx%d" % [w, h]
	DirAccess.make_dir_recursive_absolute(shots)
	if deploy:
		b._set_paused(true)
		await _frames(4)
		root.get_texture().get_image().save_png("%s/%s_deploy_idle.png" % [shots, tag])
		var u0 := -1
		for u in b.sim.n_units:
			if b.sim.u_side[u] == 0:
				u0 = u
		b._select(u0)
		await _frames(6)
		root.get_texture().get_image().save_png("%s/%s_deploy_sel.png" % [shots, tag])
		ConfirmOrders.force = "on"
		b._last_touch = true
		b._place_from_tap(Vector2(120, 240) * b.PX_PER_M, false)
		await _frames(6)
		root.get_texture().get_image().save_png("%s/%s_deploy_place.png" % [shots, tag])
		quit(0)
		return
	for i in 120:
		b.sim.step()
	b.soldiers.upload()
	b._set_paused(true)
	await _frames(6)
	root.get_texture().get_image().save_png("%s/%s_idle.png" % [shots, tag])
	var mine: Array[int] = []
	for u in b.sim.n_units:
		if b.sim.u_side[u] == 0:
			mine.append(u)
	b.selection.clear()
	b.selection.append(mine[0])
	b.selected = mine[0]
	b._selection_changed()
	await _frames(6)
	root.get_texture().get_image().save_png("%s/%s_one.png" % [shots, tag])
	b.selection.clear()
	b.selection.append_array(mine)
	b.selected = mine[0]
	b._selection_changed()
	await _frames(6)
	root.get_texture().get_image().save_png("%s/%s_several.png" % [shots, tag])
	ConfirmOrders.force = "on"
	b._last_touch = true
	var c: Vector2 = Vector2(b.sim.u_cx[mine[0]], b.sim.u_cy[mine[0]]) / b.M * b.PX_PER_M
	b._place_from_tap(c + Vector2(0, -300), false)
	await _frames(8)
	root.get_texture().get_image().save_png("%s/%s_order.png" % [shots, tag])
	b._place_clear()
	b._open_menu()
	await _frames(8)
	root.get_texture().get_image().save_png("%s/%s_menu.png" % [shots, tag])
	b.menu.visible = false
	b._set_paused(false)
	b.sim.ai_sides = [0, 1]
	for i in 20000:
		if b.sim.ended != 0:
			break
		b.sim.step()
	print("ended ", b.sim.ended, " winner ", b.sim.winner)
	b.soldiers.upload()
	await _frames(30)
	root.get_texture().get_image().save_png("%s/%s_result.png" % [shots, tag])
	quit(0)
