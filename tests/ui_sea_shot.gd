extends SceneTree
## Sea battle HUD shots in matching states (for the sea UI side-by-side): idle, one, several, order, paused, menu (leave), book, result.
##   godot --path . --resolution WxH -s tests/ui_sea_shot.gd -- --w=844 --h=390 --shots=DIR [--view=3d|2d] [--nontouch]
const SeaBattle := preload("res://game/sea_battle.gd")
const Checks := preload("res://tests/sea_checks.gd")
const Shot := preload("res://tests/sea_shot.gd")
const UiScale := preload("res://game/ui_scale.gd")
var b
func _f(n: int) -> void:
	for i in n:
		await process_frame
func _initialize() -> void:
	_run.call_deferred()
func _snap(shots: String, tag: String, name: String) -> void:
	root.get_texture().get_image().save_png("%s/%s_%s.png" % [shots, tag, name])
func _run() -> void:
	var w := 844
	var h := 390
	var shots := ""
	var view := "3d"
	var nontouch := false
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
	b = SeaBattle.new()
	var scn := Shot.line_scenario()
	scn["ai_sides"] = [0, 1]
	b.scenario = scn
	b.seed_value = 7
	b.view_3d = view == "3d"
	b.speed_q = 0
	root.add_child(b)
	await _f(8)
	for i in 120:
		b.sim.step()
	b._snap_prev()
	if b.v3 != null:
		b.v3.sync_camera()
	b._frame_fleet()
	DirAccess.make_dir_recursive_absolute(shots)
	var tag := "sea%s_%dx%d" % [view, w, h]
	await _f(20)
	_snap(shots, tag, "idle")
	var mine: Array[int] = []
	for s in b.sim.n_units:
		if b.sim.u_side[s] == b.player_side:
			mine.append(s)
	b.selection.clear()
	b.selection.append(mine[0])
	b._refresh_bar()
	await _f(12)
	_snap(shots, tag, "one")
	b.selection.clear()
	b.selection.append_array(mine)
	b._refresh_bar()
	await _f(12)
	_snap(shots, tag, "several")
	var p: Vector2 = b._pos(mine[0]) + Vector2(0, -300)
	b._tap(b.world_to_screen(p))
	await _f(12)
	_snap(shots, tag, "order")
	b._open_book()
	await _f(16)
	_snap(shots, tag, "book")
	if b.book.has_method("close"):
		b.book.call("close")
	else:
		b.book.hide()
	await _f(6)
	b._ask_leave()
	await _f(10)
	_snap(shots, tag, "menu")
	b._leave_dlg.queue_free()
	b._leave_dlg = null
	b.speed_q = 0
	b.sim.ai_sides[0] = 1
	for i in 40000:
		if b.sim.decided_tick >= 0:
			break
		b.sim.step()
	b._snap_prev()
	print("decided ", b.sim.decided_tick, " winner ", b.sim.winner)
	b.speed_q = 4
	await _f(260)
	_snap(shots, tag, "result")
	quit(0)
