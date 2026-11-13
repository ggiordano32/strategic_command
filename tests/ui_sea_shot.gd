extends SceneTree
## The sea battle HUD in matching states (docs/design/ui.md "The sea battle HUD in line with the land's"): idle, one, several,
## order (a touch screen: the ghost and the Go bar), undo (after Go: the Undo toast), options, explain, weather (the plate),
## marks (flames, water, a struck ship; the plate), menu, keys, book, deploy, result.
##   godot --path . --resolution WxH -s tests/ui_sea_shot.gd -- --w=844 --h=390 --shots=DIR [--view=3d|2d] [--nontouch]
const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const Checks := preload("res://tests/sea_checks.gd")
const Shot := preload("res://tests/sea_shot.gd")
const UiScale := preload("res://game/ui_scale.gd")
var b
var w := 844
var h := 390
var shots := ""
var view := "3d"
var nontouch := false


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	_run.call_deferred()


func _snap(tag: String, name: String) -> void:
	root.get_texture().get_image().save_png("%s/%s_%s.png" % [shots, tag, name])


func _new_battle(scn: Dictionary) -> void:
	if b != null:
		b.queue_free()
		await _f(4)
	b = SeaBattle.new()
	scn["ai_sides"] = [0, 1]
	b.scenario = scn
	b.seed_value = 7
	b.view_3d = view == "3d"
	b.force_2d = view != "3d"
	b.speed_q = 0
	root.add_child(b)
	await _f(8)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--w="): w = int(a.get_slice("=", 1))
		if a.begins_with("--h="): h = int(a.get_slice("=", 1))
		if a.begins_with("--shots="): shots = a.get_slice("=", 1)
		if a.begins_with("--view="): view = a.get_slice("=", 1)
		if a == "--nontouch": nontouch = true
	UiScale._dpr_override = 1.0 if nontouch else 3.0
	UiScale._touch_override = 0 if nontouch else 1
	DisplayServer.window_set_size(Vector2i(w, h))
	root.size = Vector2i(w, h)
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	await _new_battle(Shot.line_scenario())
	for i in 120:
		b.sim.step()
	b._snap_prev()
	if b.v3 != null:
		b.v3.sync_camera()
	b._frame_fleet()
	DirAccess.make_dir_recursive_absolute(shots)
	var tag := "sea%s_%dx%d" % [view, w, h]
	await _f(20)
	b.selection.clear()
	b._refresh_bar()
	await _f(8)
	_snap(tag, "idle")
	var mine: Array[int] = []
	for s in b.sim.n_units:
		if b.sim.u_side[s] == b.player_side:
			mine.append(s)
	b.selection.clear()
	b.selection.append(mine[0])
	b._refresh_bar()
	await _f(12)
	_snap(tag, "one")
	b.selection.clear()
	b.selection.append_array(mine)
	b._refresh_bar()
	await _f(12)
	_snap(tag, "several")
	var p: Vector2 = b._pos(mine[0]) + Vector2(0, -300)
	b._tap(b.world_to_screen(p))
	await _f(12)
	_snap(tag, "order")
	b.hud.place_go_pressed.emit()
	b.speed_q = 4
	await _f(10)
	b.speed_q = 0
	await _f(6)
	_snap(tag, "undo")
	b._ghost_clear()
	b.hud._open_options(b.hud.chip("shot"))
	await _f(8)
	_snap(tag, "options")
	b.hud._close_options()
	b.hud._open_explain(b.hud.chip("sail"))
	await _f(8)
	_snap(tag, "explain")
	b.hud._close_explain()
	b.hud.set_weather_open(true)
	await _f(8)
	_snap(tag, "weather")
	b.hud.set_weather_open(false)
	b.selection.clear()
	b._refresh_bar()
	var en: Array[int] = []
	for s in b.sim.n_units:
		if b.sim.u_side[s] != b.player_side:
			en.append(s)
	b.sim.s_burn[mine[0]] = 400
	b.sim.s_hull[mine[1]] = int(b.sim.s_hull0[mine[1]] * 0.4)
	b.sim.u_state[en[0]] = SeaSim.S_STRUCK
	b.marks.flood[mine[1]] = 150
	b.marks.tide[mine[2]] = -1
	b._show_plate(mine[1], 30.0)
	await _f(2)
	b.marks.flood[mine[1]] = 150
	b.marks.tide[mine[2]] = -1
	await _f(8)
	b.marks.flood[mine[1]] = 150
	b.marks.tide[mine[2]] = -1
	_snap(tag, "marks")
	b._close_plate()
	b.sim.s_burn[mine[0]] = 0
	b.sim.u_state[en[0]] = SeaSim.S_SAIL
	b.sim.s_hull[mine[1]] = b.sim.s_hull0[mine[1]]
	b._open_menu()
	await _f(10)
	_snap(tag, "menu")
	b.menu.close()
	await _f(4)
	b._open_controls()
	await _f(10)
	_snap(tag, "keys")
	b.hud.controls.close()
	await _f(4)
	b._open_book()
	await _f(16)
	_snap(tag, "book")
	b.book.close()
	await _f(6)
	var dscn := Shot.line_scenario()
	dscn["deploy_time"] = 60
	await _new_battle(dscn)
	b.selection.clear()
	for s in b.sim.n_units:
		if b.sim.u_side[s] == b.player_side:
			b.selection.append(s)
			break
	b._refresh_bar()
	await _f(20)
	_snap(tag, "deploy")
	await _new_battle(Shot.line_scenario())
	b.sim.ai_sides[0] = 1
	for i in 40000:
		if b.sim.decided_tick >= 0:
			break
		b.sim.step()
	b._snap_prev()
	b.speed_q = 4
	await _f(260)
	_snap(tag, "result")
	quit(0)
