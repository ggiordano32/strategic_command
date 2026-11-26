extends SceneTree
## The sea battle HUD in line with the land's (2026-11-13, docs/design/ui.md "The sea battle HUD in line with the land's"),
## headless: godot --headless --path . --script res://tests/sea_hud_test.gd [-- --sea-view=2d]
## The top bar (wood band, rule, Withdraw, Ships, Keys, Pause, speed, menu), pause and the speed slider, the cards (the land's
## CardFace with a ship face), the chips (sail, formation, shot, fire, board, hold, flee), the group buttons and Add, the
## menu, the Keys page with sea rows, the Go bar and the Undo toast on touch (a click on a desktop orders at once), the status
## marks and their plate, the weather chip and plate, the result card's table, the control groups, the toasts.

const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const SeaMarks := preload("res://game/sea_marks.gd")
const ST := preload("res://sim/sea_types.gd")
const Checks := preload("res://tests/sea_checks.gd")

var sb: SeaBattle = null
var h = null
var v3d := false
var _ok := true
var _mine: Array[int] = []
var _enemy: Array[int] = []
var _exited := 0


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	v3d = not ("--sea-view=2d" in OS.get_cmdline_user_args())
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _new(key: String, weather := "", deploy := 0) -> void:
	if sb != null:
		sb.queue_free()
		await _f(3)
	var scn := Checks.scenario(key)
	scn["ai_sides"] = [0, 1]
	if weather != "":
		scn["weather"] = weather
	if deploy > 0:
		scn["deploy_time"] = deploy
	sb = SeaBattle.new()
	sb.scenario = scn
	sb.seed_value = 5
	sb.view_3d = v3d
	sb.force_2d = not v3d
	sb.speed_q = 4
	sb.exit_requested.connect(func(): _exited += 1)
	root.add_child(sb)
	await _f(6)
	h = sb.hud
	_mine.clear()
	_enemy.clear()
	for s in sb.sim.n_units:
		if sb.sim.u_side[s] == sb.player_side:
			_mine.append(s)
		else:
			_enemy.append(s)


func _key(code: Key, ctrl := false, shift := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	e.ctrl_pressed = ctrl
	e.shift_pressed = shift
	sb._unhandled_input(e)


func _scr(w: Vector2) -> Vector2:
	return sb.v3.project(w, 0.0) if v3d else sb.world_to_screen(w)


func _open_water() -> Vector2:
	var c := Vector2.ZERO
	for s in _mine:
		c += sb._pos(s)
	c /= _mine.size()
	return _scr(c + Vector2(0, -250))


func _orders(typ: int) -> Array:
	var out: Array = []
	for o in sb.sim.pending_orders:
		if int(o["type"]) == typ:
			out.append(o)
	return out


func _run() -> void:
	await _new("sloops_galleon")
	# ---- 1. The top bar: the land's
	_check(h.bar_rule != null and h.bar_rule.get_parent() == h._root, "the top bar has the land's gold rule")
	_check(h.withdraw_sea_button.visible and h.withdraw_sea_button.text == "Withdraw", "Withdraw is on the bar")
	_check(h.book_button.visible and h.book_button.text == "Ships", "Units is Ships")
	_check(h.controls_button.visible and h.controls_button.text == "Keys" and h.menu_button.visible and h.pause_button.visible and h.speed_button.visible, "Keys, the menu, Pause and the speed button are on the bar")
	_check(h.orders_button.visible and not h.paths_button.visible, "Orders is on the bar at sea (2026-11-26), Paths is not")
	_check(h.map_button.visible == v3d and (h.follow_button != null) == v3d, "the map and follow chits are the 3D view's")
	_check(h.rose != null and h.rose.get_parent() == h._left and h.wx_chip.visible, "the wind rose and the weather chip sit top left")
	h.withdraw_sea_button.pressed.emit()
	_check(h.confirm_panel.visible, "Withdraw asks first")
	h.confirm_ok.pressed.emit()
	_check(_exited == 1, "confirming Withdraw leaves the battle")
	h.close_confirm()
	# ---- 2. Pause and speed
	sb.speed_q = 4
	await _f(2)
	_check(h.pause_button.text == "Pause" and h.speed_button.text == "1x", "Pause and 1x while it runs")
	h.pause_pressed.emit()
	await _f(2)
	_check(sb.speed_q == 0 and h.pause_button.text == "Play", "Pause stops the battle and the button says Play")
	h.pause_pressed.emit()
	await _f(2)
	_check(sb.speed_q == 4, "Play resumes at the speed it had")
	h.speed_chosen.emit(8, true)
	await _f(2)
	_check(sb.speed_q == 8 and h.speed_button.text == "2x", "the slider gives 2x (button %s)" % h.speed_button.text)
	h.pause_pressed.emit()
	h.pause_pressed.emit()
	_check(sb.speed_q == 8, "Pause then Play returns to 2x")
	_key(KEY_EQUAL)
	_check(sb.speed_q == 16, "+ steps the speed up")
	_key(KEY_MINUS)
	_check(sb.speed_q == 8, "- steps it down")
	_key(KEY_SPACE)
	_check(sb.speed_q == 0, "Space pauses")
	_key(KEY_SPACE)
	_key(KEY_1)
	_check(sb.speed_q == 4, "a digit 1 to 3 that is no group's sets the speed")
	# ---- 3. The cards: the land's CardFace with a ship face
	_check(h._cards.size() == _mine.size(), "one card per ship of ours (%d)" % h._cards.size())
	var f = h._faces[_mine[0]]
	_check(f.get_script() != null and f.alive == sb.sim.s_crew[_mine[0]] and f.hull_pm == 1000 and f.name_text != "", "a ship's card: crew count, hull bar, name (%s)" % f.name_text)
	sb.sim.s_hull[_mine[0]] = sb.sim.s_hull0[_mine[0]] / 2
	sb.sim.s_crew[_mine[0]] -= 10
	sb._refresh_hud()
	await _f(2)
	f = h._faces[_mine[0]]
	_check(f.hull_pm == 500 and f.alive == sb.sim.s_crew[_mine[0]], "the card follows hull and crew")
	sb.sim.s_hull[_mine[0]] = sb.sim.s_hull0[_mine[0]]
	sb.sim.s_crew[_mine[0]] += 10
	_check(h._faces[_mine[0]].icon >= 40 and h._faces[_mine[0]].icon <= 45, "the card's marker is a ship class glyph (%d)" % h._faces[_mine[0]].icon)
	# ---- 4. The command bar: chips in clusters
	sb.selection = [_mine[0]]
	sb._refresh_bar()
	await _f(2)
	var keys := ["sail", "hold", "shot", "atwill", "board", "flee"]
	var vis := true
	for k in keys:
		vis = vis and h.chip(k).visible
	_check(vis and not h.chip("form").visible and not h.chip("douse").visible, "one ship: Sail, Hold, Shot, Fire, Board, Flee; no Formation, no Douse")
	_check(h.cluster_of(h.chip("sail")) == "Move" and h.cluster_of(h.chip("shot")) == "Shoot" and h.cluster_of(h.chip("board")) == "Fight", "the chips sit in the land's clusters")
	h.toggle_set.emit("sail", 0)
	sb.sim.step()
	_check(sb.sim.s_sail[_mine[0]] == 0, "the Sail chip's Heave to row gives the order")
	sb._refresh_bar()
	await _f(2)
	_check(h.chip("sail").state_word == "Heave to", "the chip then reads Heave to (%s)" % h.chip("sail").state_word)
	h._open_options(h.chip("sail"))
	_check(h.opt_panel.visible and h.opt_box.get_child_count() == 3, "tapping the chip opens its options")
	h._close_options()
	sb.selection = [_mine[0], _mine[1]]
	sb._refresh_bar()
	_check(h.chip("form").visible, "two ships: the Formation chip")
	sb.hud.chip("board").pressed.emit()
	_check(sb.arm == "board" and h.chip("board").state_word == "tap an enemy", "Board arms the next tap on an enemy")
	sb.arm = ""
	sb._refresh_bar()
	# ---- 5. The group buttons and Add
	sb.selection.clear()
	h.group_pressed.emit("all")
	_check(sb.selection.size() == _mine.size(), "All selects every ship")
	h.deselect_pressed.emit()
	_check(sb.selection.is_empty(), "None clears the selection")
	h.group_pressed.emit("line")
	var heavy := 0
	for s in _mine:
		if sb.sim.s_type[s] >= 0 and ST.stat(sb.sim.s_type[s], "guns") >= 12 and ST.stat(sb.sim.s_type[s], "oars") == 0:
			heavy += 1
	_check(sb.selection.size() == heavy, "Big selects the heavy ships (%d of %d)" % [sb.selection.size(), heavy])
	h.add_button.button_pressed = true
	_check(sb.add_mode, "Add starts add mode")
	h.add_button.button_pressed = false
	_check(not sb.add_mode, "Add again ends it")
	# ---- 6. The menu
	sb.speed_q = 4
	h.menu_button_pressed.emit()
	await _f(3)
	_check(sb.menu != null and sb.menu.visible and sb.speed_q == 0, "the menu opens and pauses a solo battle")
	_check(sb.menu.find_child("menu_resume", true, false) != null and sb.menu.find_child("menu_key", true, false) != null
		and sb.menu.find_child("menu_controls", true, false) != null and sb.menu.find_child("menu_leave", true, false) != null, "the menu has Resume, Controls, Key and Leave the battle")
	sb.menu.close()
	_check(sb.speed_q == 4, "closing it resumes")
	sb.menu_key()
	_check(sb._key_panel.visible, "the menu's Key entry opens the Key panel")
	sb._set_key(false)
	# ---- 7. The Keys page with sea rows
	h.controls_pressed.emit()
	await _f(3)
	var ctext := ""
	for l in h.controls.find_children("*", "Label", true, false):
		ctext += (l as Label).text + "\n"
	_check(h.controls.visible and ctext.contains("Sea battle") and ctext.contains("Select a ship") and ctext.contains("Control groups") and not ctext.contains("Campaign map")
		and not ctext.contains("Select the line"), "the Keys page lists the sea's inputs only")
	_check(sb.speed_q == 0, "the Keys page pauses a solo battle")
	h.controls.close()
	_check(sb.speed_q == 4, "closing it resumes")
	# ---- 8. The Go bar and Undo on touch; the click on a desktop is at once
	await _f(2)
	sb.selection = [_mine[0], _mine[1]]
	sb._refresh_bar()
	sb.sim.pending_orders.clear()
	sb.test_touch = false
	sb._last_tap_t = -10.0
	sb._tap(_open_water())
	_check(not sb._ghost_on and _orders(SeaSim.O_SAIL).size() == 2, "a click on a desktop orders at once (no touch screen)")
	sb.sim.pending_orders.clear()
	sb.test_touch = true
	sb._last_tap_t = -10.0
	sb._tap(_open_water())
	await _f(3)
	_check(sb._ghost_on and h.place_bar.visible and _orders(SeaSim.O_SAIL).is_empty(), "a tap on a touch screen places a ghost and the Go bar, no order yet")
	_check(not h.place_run.visible and not h.place_wp.visible and h.place_go.visible and h.place_x.visible, "the bar is Go and X")
	h.place_cancel_pressed.emit()
	_check(not sb._ghost_on and not h.place_bar.visible, "X drops the ghost, nothing ordered")
	_check(_orders(SeaSim.O_SAIL).is_empty(), "... no order")
	sb._last_tap_t = -10.0
	sb._tap(_open_water())
	await _f(2)
	h.place_go_pressed.emit()
	sb.sim.step()
	await _f(3)
	_check(not sb._ghost_on and sb.sim.s_mode[_mine[0]] == SeaSim.M_GOTO and sb.sim.s_mode[_mine[1]] == SeaSim.M_GOTO, "Go sends the order to every ship")
	_check(h.undo_wanted() and h.undo_toast.visible and h.undo_toast_label.text.contains("Sail"), "the Undo toast names the order (%s)" % h.undo_toast_label.text)
	h.undo_pressed.emit()
	sb.sim.step()
	_check(sb.sim.s_mode[_mine[0]] != SeaSim.M_GOTO or sb.sim.s_tx[_mine[0]] != 0, "Undo gives the old orders back (mode %d)" % sb.sim.s_mode[_mine[0]])
	# the engage tap orders at once even on touch
	sb.sim.pending_orders.clear()
	sb.selection = [_mine[0]]
	sb._refresh_bar()
	sb._last_tap_t = -10.0
	sb._tap(_scr(sb._pos(_enemy[0])))
	_check(_orders(SeaSim.O_TARGET).size() == 1 and not sb._ghost_on, "a tap on an enemy engages her at once (no ghost)")
	sb.test_touch = false
	# ---- 9. Status marks
	var mk := SeaMarks.new()
	mk.reset(sb.sim)
	var s0 := _mine[0]
	var hull0: int = sb.sim.s_hull[s0]
	var t0: int = sb.sim.tick
	for i in 12:
		sb.sim.tick = t0 + i * 10
		sb.sim.s_hull[s0] = hull0 - hull0 * 5 / 100 * i
		mk.update(sb.sim)
	_check(mk.marks_of(sb.sim, s0).has("flood"), "a hull falling 5 % a second shows the taking-water mark (%s)" % str(mk.marks_of(sb.sim, s0)))
	sb.sim.s_hull[s0] = hull0
	sb.sim.tick = t0
	sb.sim.s_burn[s0] = 200
	_check(mk.marks_of(sb.sim, s0).has("burn"), "a burning ship shows the flame")
	sb.sim.s_burn[s0] = 0
	sb.sim.u_state[_enemy[0]] = SeaSim.S_STRUCK
	_check(mk.marks_of(sb.sim, _enemy[0]).has("struck") and not mk.lines_of(sb.sim, _enemy[0]).is_empty(), "a struck ship shows the lowered flag, with its sentence")
	sb.sim.u_state[_enemy[0]] = SeaSim.S_SAIL
	var a := _mine[1]
	var d2 := _enemy[0]
	var mk2 := SeaMarks.new()
	mk2.reset(sb.sim)
	var ca: int = sb.sim.s_crew[a]
	var cb: int = sb.sim.s_crew[d2]
	sb.sim.s_grap[a] = d2
	sb.sim.s_grap[d2] = a
	for i in 8:
		sb.sim.tick = t0 + i * 10
		sb.sim.s_crew[a] = ca - 6 * i
		sb.sim.s_crew[d2] = cb - 1 * i
		mk2.update(sb.sim)
	_check(mk2.marks_of(sb.sim, a).has("lose") or mk2.marks_of(sb.sim, a).has("lose!"), "a crew losing the boarding fight shows the down triangle (%s)" % str(mk2.marks_of(sb.sim, a)))
	_check(mk2.marks_of(sb.sim, d2).has("win"), "... and her opponent the up triangle (%s)" % str(mk2.marks_of(sb.sim, d2)))
	sb.sim.s_grap[a] = -1
	sb.sim.s_grap[d2] = -1
	sb.sim.s_crew[a] = ca
	sb.sim.s_crew[d2] = cb
	sb.sim.tick = t0
	sb.marks.flood[s0] = 200
	sb._show_plate(s0, 30.0)
	# (checked at once: _show_plate fills the plate in the call. The injected flood lives only until the marks' next update from the
	# sim, which a window's frame clock runs within two frames and a headless run mostly does not: after the wait the plate closed
	# because the ship had no mark any more, a race of the test, not of the plate. 2026-11-25)
	_check(sb._plate.visible and sb._plate.find_child("sea_plate_line_0", true, false) != null, "the plate shows a ship's mark sentence")
	await _f(2)
	sb._close_plate()
	_check(not sb._plate.visible, "... and closes")
	var f2 = h._faces[s0]
	sb.sim.tick = t0
	sb.marks.reset(sb.sim)
	sb.sim.s_burn[s0] = 200
	sb._refresh_hud()
	await _f(2)
	_check(f2.marks.has("burn"), "the card carries the marks (%s)" % str(f2.marks))
	sb.sim.s_burn[s0] = 0
	# ---- 10. The weather chip and plate
	await _new("sloops_galleon", "downpour,summer")
	_check(h.wx_chip.visible and h.wx_sea, "the weather chip is on the bar (a downpour)")
	h.set_weather_open(true)
	var wl: String = ""
	for l in h.wx_box.get_children():
		if l is Label:
			wl += (l as Label).text + "\n"
	_check(h.wx_panel.visible and wl.contains("Ships' guns reload") and wl.contains("no tacking") and not wl.contains("Mud slows"), "the plate tells the sea's rules plainly: guns, the wind, no tacking (%d chars)" % wl.length())
	_check(wl.contains("Wind from the") and wl.contains("55 %"), "... and the wind's speed rule")
	h.set_weather_open(false)
	await _new("sloops_galleon")
	_check(h.wx_chip.visible, "a battle with no weather still has the chip (clear: no effect, the wind's rules in the plate)")
	# ---- 10b. The ship bars (2026-11-16): a glyph on every bar, over the ship and on the card; one colour a quantity; morale; the plate
	await _new("sloops_galleon")
	var m0: int = _mine[0]
	var m1: int = _mine[1]
	sb.speed_q = 0
	sb.sim.s_hull[m0] = sb.sim.s_hull0[m0] / 5
	sb.sim.s_crew[m0] = sb.sim.s_crew0[m0] / 4
	sb.sim.s_rig[m0] = sb.sim.s_rig0[m0] / 2
	sb.sim.s_mor[m0] = 50
	sb.sim.s_rl[m0 * 2] = 60000
	sb.sim.s_hit_t[m1] = sb.sim.tick
	sb.selection = [m0]
	sb._refresh_bar()
	await _f(4)
	var cf = h._faces[m0]
	var kinds := {}
	for br in cf.bar_rects:
		kinds[str(br[0])] = true
	_check(kinds.has("hull") and kinds.has("rig") and kinds.has("crew") and kinds.has("guns") and kinds.has("mor"),
		"the card draws a bar (with its glyph) for hull, rigging, crew, guns and morale (%s)" % str(kinds.keys()))
	var gcount := 0
	for br in cf.bar_rects:
		if str(br[0]) == "guns":
			gcount += 1
	_check(gcount == 2 and cf.hull_pm == 200 and cf.mor == 500 and absf(cf.rig - 0.5) < 0.02 and not bool(cf.loaded[0]) and bool(cf.loaded[1]),
		"two gun bars (port reloading, starboard loaded), hull 20 %%, morale 50 %% (%d, %d)" % [cf.hull_pm, cf.mor])
	_check(SeaMarks.bar_col("hull", 0.9) != SeaMarks.bar_col("hull", 0.4) and SeaMarks.bar_col("hull", 0.4) != SeaMarks.bar_col("hull", 0.1)
		and SeaMarks.bar_col("hull", 0.1).r > 0.9 and SeaMarks.bar_col("rig") != SeaMarks.bar_col("hull", 0.9)
		and SeaMarks.bar_col("guns", 1.0, true) != SeaMarks.bar_col("guns", 1.0, false), "one colour a quantity: hull green, amber, red; rigging cloth; guns gold or brown")
	_check(cf.under_fire == false and h._faces[m1].under_fire, "the card's orange edge shows for the ship hit in the last 3 s and not for the others")
	sb.sim.s_hit_t[m1] = sb.sim.tick - 31
	sb._refresh_hud()
	await _f(2)
	_check(not h._faces[m1].under_fire, "... and goes 3 s after the hit")
	if v3d:
		await _f(3)
		var seen := {}
		var phone_k := minf(844.0 / 800.0, 390.0 / 400.0)   # the stretch of a phone screen: logical px to screen px
		var small := 0
		for e in sb.bar_log:
			seen["%d:%s" % [e[0], e[1]]] = true
			var br: Rect2 = e[2]
			var gl: Rect2 = e[3]
			if gl.size.x * phone_k < 10.0 or br.size.y * phone_k < (5.0 if str(e[1]) == "hull" else 4.0):
				small += 1
		var all_hull := true
		for s in sb.sim.n_units:
			if sb.sim.u_state[s] == SeaSim.S_SAIL and not seen.has("%d:hull" % s):
				all_hull = false
		_check(not sb.bar_log.is_empty() and all_hull and seen.has("%d:crew" % m0) and small == 0,
			"over the ships: a hull bar and glyph for every ship, a crew bar and glyph on the picked one, none under 5 / 4 / 10 px at 844 x 390 (%d bars, %d small)" % [sb.bar_log.size(), small])
	# the plate for a card's bar
	var bar: Array = []
	var rc: Rect2 = cf.get_global_rect()
	for br in cf.bar_rects:
		if str(br[0]) == "hull":
			bar = h.card_bar_at(rc.position + (br[2] as Rect2).get_center())
	_check(bar.size() == 4 and bar[0] == m0 and bar[1] == "hull", "the pointer on a card's hull bar finds it")
	sb._show_bar_plate(bar, 4.5)
	await _f(2)
	var pl: Label = sb._plate.find_child("sea_plate_line_0", true, false)
	_check(sb._plate.visible and pl != null and pl.text.begins_with("Hull ") and pl.text.contains("she sinks at nothing"), "the plate says what the hull bar is: %s" % (pl.text if pl != null else "none"))
	sb._close_plate()
	sb._show_bar_plate(h.card_bar_at(rc.position + ((cf.bar_rects[cf.bar_rects.size() - 1] as Array)[2] as Rect2).get_center()), 4.5)
	await _f(2)
	_check(sb._plate.visible and sb._plate_bar.size() == 4, "a bar of the card's foot has its plate too (%s)" % str(sb._plate_bar.slice(0, 3)))
	sb._close_plate()
	_check(SeaMarks.bar_line(sb.sim, m0, "mor").contains("Morale 50") and SeaMarks.bar_line(sb.sim, m0, "guns", 0).contains("reloading")
		and SeaMarks.bar_line(sb.sim, m0, "guns", 1).contains("loaded") and SeaMarks.bar_line(sb.sim, m0, "crew").contains("hands"), "each bar has its one line, with the numbers")
	# ---- 11. The result card
	sb.sim.ai_sides[0] = 1
	var n := 0
	while sb.sim.ended == 0 and sb.sim.tick < 9300 and n < 9300:
		sb.sim.step()
		n += 1
	sb._decided_at = 0.0
	sb._show_end()
	await _f(3)
	var fates: Array = h.result_grid.find_children("result_fate_*", "Label", true, false)
	_check(h.result_panel.visible and fates.size() == sb.sim.n_units, "the result card has a row for each ship (%d of %d)" % [fates.size(), sb.sim.n_units])
	var words := {}
	for l in fates:
		words[(l as Label).text] = true
	_check(words.size() >= 1 and (words.has("Sunk") or words.has("Taken") or words.has("Afloat") or words.has("Struck") or words.has("Fled")), "each row has a fate (%s)" % str(words.keys()))
	_check(h.result_title.text in ["Victory", "Defeat"] and h.result_menu_button.text == "Continue" and sb._cont_btn == h.result_menu_button, "the banner and Continue")
	var ex0 := _exited
	h.result_menu_button.pressed.emit()
	_check(_exited == ex0 + 1, "Continue leaves the battle")
	# ---- 13. Control groups
	await _new("sloops_galleon")
	sb.selection = [_mine[0], _mine[1]]
	sb._refresh_bar()
	_key(KEY_1, true)
	_check(sb._groups.has(1) and sb._groups[1] == [_mine[0], _mine[1]], "Ctrl+1 saves the selection as group 1")
	await _f(2)
	_check(h.group_chips[1].visible, "a chip for group 1 on the bar")
	_check(h._faces[_mine[0]].group_text == "1", "the card carries the group's number")
	sb.selection = []
	sb._refresh_bar()
	var sp: int = sb.speed_q
	_key(KEY_1)
	_check(sb.selection == [_mine[0], _mine[1]] and sb.speed_q == sp, "the digit 1 recalls the group (and does not touch the speed)")
	sb.selection = [_mine[2]]
	_key(KEY_1, false, true)
	_check(sb._groups[1].has(_mine[2]), "Shift+1 adds the selection")
	h.group_edit.emit(1, "clear")
	_check(not sb._groups.has(1), "the chip's Clear removes the group")
	sb.selection = [_mine[0]]
	sb._refresh_bar()
	h.group_new_pressed.emit()
	_check(sb._groups.has(1), "+ makes the next group from the selection")
	# ---- 12. Toasts
	sb._show_hint("A hint")
	sb._refresh_hud()
	await _f(2)
	var cards: Rect2 = h.cards_bar.get_global_rect()
	var info: Rect2 = sb._info.get_global_rect()
	_check(not info.intersects(cards) and not sb._hint_lbl.get_global_rect().intersects(cards), "the status sentence and the hint are clear of the cards")
	# ---- deployment: the land's bar
	await _new("sloops_galleon", "", 40)
	await _f(3)
	_check(sb.deploying() and h.deploy_panel.visible and h.deploy_label.text.contains("Deployment") and h.ready_button.visible, "the deployment bar is the land's panel")
	_check(h.form_seg != null and h.form_seg.buttons().size() == 3, "with the formations in its row")
	h.ready_pressed.emit()
	sb.sim.step()
	await _f(3)
	_check(not sb.deploying() and not h.deploy_panel.visible, "Start battle ends the deployment and the bar goes")
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)
