extends SceneTree
## Multi-select in the sea battle (game/sea_battle.gd; docs/design/sea.md "Multi-select and formations in the sea battle"):
##   godot --headless --script res://tests/sea_select_test.gd [-- --sea-view=2d] [--shots=DIR]
## Shift / Ctrl click adds and removes, the long press on a ship is add mode with its capsule (timed in real frames, the touches
## handed to the screen's own handler), Done and a tap on open water end it, the Shift box (a plain drag pans and selects nothing),
## the double tap on a ship and on a card, the card tap and its gold rim, the summary line, the three formations' slots for three
## ships (geometry against the tap and the leader's course, then the orders the screen queues), the group engage / flee / sails
## going once per ship, Esc, a frame of selection leaving the sim's state_hash alone, and the layout at 844 x 390 and 1280 x 720.
## --shots=DIR (a windowed run) writes the set shots.

const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const AbilityChip := preload("res://game/ability_chip.gd")
const Checks := preload("res://tests/sea_checks.gd")

var sb: SeaBattle = null
var v3d := false
var shots_dir := ""
var _ok := true
var _frame := 0
var _step := 0
var _mine: Array[int] = []
var _enemy := -1
var _wait_until := 0.0
var _hold_hash := 0


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--sea-view=2d":
			v3d = false
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)
	var scn := Checks.scenario("sloops_galleon")
	scn["ai_sides"] = [0, 1]
	sb = SeaBattle.new()
	sb.scenario = scn
	sb.seed_value = 5
	sb.view_3d = v3d
	sb.force_2d = not v3d
	sb.speed_q = 0
	root.add_child(sb)


func _resize(sz: Vector2i) -> void:
	root.content_scale_size = sz
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if DisplayServer.get_name() == "headless":
		root.size = sz


func _cam() -> Vector2:
	return sb.v3.target if v3d else sb.camera.position


func _scr(s: int) -> Vector2:
	return sb.v3.project(sb._pos(s), 3.0) if v3d else sb.world_to_screen(sb._pos(s))


func _w2s(w: Vector2) -> Vector2:
	return sb.v3.project(w) if v3d else sb.world_to_screen(w)


func _s2w(p: Vector2) -> Vector2:
	return sb.v3.world_at(p) if v3d else sb._world(p)


func _touch(p: Vector2, pressed: bool, idx := 0) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = p
	e.pressed = pressed
	sb._unhandled_input(e)


func _drag(p: Vector2, rel: Vector2, idx := 0) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = p
	e.relative = rel
	sb._unhandled_input(e)


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	sb._unhandled_input(e)


func _tap_at(p: Vector2) -> void:
	sb._last_tap_t = -10.0
	_touch(p, true)
	_touch(p, false)


func _card_click(s: int, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.shift_pressed = shift
	sb.hud.card_mod_add = shift
	sb._on_card(s)


func _sorted(a: Array) -> Array:
	var b := a.duplicate()
	b.sort()
	return b


func _orders(typ: int) -> Array:
	var out: Array = []
	for o in sb.sim.pending_orders:
		if int(o["type"]) == typ:
			out.append(o)
	return out


func _units(os: Array) -> Array:
	var u: Array = []
	for o in os:
		u.append(int(o["unit"]))
	u.sort()
	return u


## A point of open water on the screen, clear of every ship, towards the field's middle.
func _open_point() -> Vector2:
	var vp := sb.get_viewport_rect().size
	for k in 40:
		var p := Vector2(vp.x * (0.45 + 0.02 * (k % 7)), vp.y * (0.3 + 0.03 * (k / 7)))
		var clear := sb.v3.ship_at(p) == -1 if v3d else sb._ship_at(sb._world(p)) == -1
		if clear and p.x > 160.0:
			return p
	return Vector2(vp.x * 0.5, vp.y * 0.4)


func _process(_d: float) -> bool:
	_frame += 1
	if _frame < (45 if _step == 0 else 5):
		return false
	match _step:
		0:
			_setup()
			_part_shift()
			_part_addmode_start()
			_step = 1
		1:
			if sb._clock < _wait_until:
				return false
			_part_addmode_end()
			_part_box()
			_part_double_cards()
			_part_formations()
			_part_group_orders()
			_part_esc_hash()
			_resize(Vector2i(1280, 720))
			_step = 2
			_frame = 0
		2:
			if _frame < 6:
				return false
			_layout_setup()
			_step = 3
			_frame = 0
		3:
			if _frame < 4:
				return false
			_layout_check(Vector2i(1280, 720))
			_resize(Vector2i(844, 390))
			_step = 4
			_frame = 0
		4:
			if _frame < 6:
				return false
			_layout_setup()
			_step = 5
			_frame = 0
		5:
			if _frame < 4:
				return false
			_layout_check(Vector2i(844, 390))
			print("RESULT: ", "PASS" if _ok else "FAIL")
			quit(0 if _ok else 1)
			return true
	return false


func _setup() -> void:
	for s in sb.sim.n_units:
		if sb.sim.u_side[s] == sb.player_side:
			_mine.append(s)
		else:
			_enemy = s
	_check(_mine.size() == 3 and _enemy >= 0 and (sb.v3 != null) == v3d, "the scene: three ships of ours, an enemy (%s view)" % ("3D" if v3d else "2D"))
	_check(sb.selection == [_mine[0]], "one ship selected at the start")
	_hold_hash = sb.sim.state_hash()


func _part_shift() -> void:
	sb.test_shift = true
	sb._last_tap_t = -10.0
	sb._tap(_scr(_mine[1]))
	_check(sb.selection == [_mine[0], _mine[1]], "Shift click adds a ship (%s)" % str(sb.selection))
	sb._last_tap_t = -10.0
	sb._tap(_scr(_mine[1]))
	_check(sb.selection == [_mine[0]], "Shift click on a selected ship removes it")
	sb.test_shift = false
	sb.test_ctrl = true
	sb._last_tap_t = -10.0
	sb._tap(_scr(_mine[2]))
	_check(sb.selection == [_mine[0], _mine[2]], "Ctrl click adds a ship too")
	sb.test_ctrl = false
	sb._last_tap_t = -10.0
	sb._tap(_scr(_mine[1]))
	_check(sb.selection == [_mine[1]], "a plain tap replaces the selection")
	_check(sb.sim.pending_orders.is_empty(), "selecting queued no order")


func _part_addmode_start() -> void:
	sb.selection = [_mine[0]]
	sb._refresh_bar()
	_check(not sb.add_mode and not sb.hud.add_button.button_pressed, "no add mode, the Add button is not lit at first")
	_touch(_scr(_mine[1]), true)
	_wait_until = sb._clock + sb.LONG_ADD + 0.12


func _part_addmode_end() -> void:
	_check(sb.add_mode and sb.selection == [_mine[0], _mine[1]], "a 480 ms long press on a ship enters add mode and adds her (%s)" % str(sb.selection))
	sb._update_selection_marks()
	_check(sb.hud.add_button.button_pressed and sb.selected_live().size() == 2, "the Add button is lit with two ships picked")
	_touch(_scr(_mine[1]), false)
	_check(sb.selection == [_mine[0], _mine[1]] and sb.add_mode, "the release of the long press is not a tap")
	_tap_at(_scr(_mine[2]))
	_check(_sorted(sb.selection) == _sorted(_mine), "in add mode a tap on a ship adds her")
	sb._update_selection_marks()
	_check(sb.hud.add_button.button_pressed and sb.selected_live().size() == 3, "three ships picked")
	_tap_at(_scr(_mine[2]))
	_check(_sorted(sb.selection) == _sorted([_mine[0], _mine[1]]), "... and a second tap removes her")
	var n0 := sb.sim.pending_orders.size()
	_tap_at(_open_point())
	_check(not sb.add_mode and not sb.hud.add_button.button_pressed and sb.sim.pending_orders.size() == n0, "a tap on open water ends add mode and gives no order")
	_check(sb.selection.size() == 2, "... and keeps the set")
	# Done
	sb.set_add_mode(true)
	sb._update_selection_marks()
	_check(sb.hud.add_button.button_pressed, "the Add button is lit in add mode")
	sb.hud.add_button.button_pressed = false   # (a tap on it: the land's Add toggle)
	_check(not sb.add_mode and not sb.hud.add_button.button_pressed, "Add pressed again ends add mode")
	sb.hud.add_button.button_pressed = true
	_check(sb.add_mode, "Add pressed starts add mode")
	sb.set_add_mode(false)


func _part_box() -> void:
	sb.selection = [_mine[2]]
	var pts: Array[Vector2] = []
	for s in _mine:
		pts.append(_scr(s))
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	var a := r.position - Vector2(30, 30)
	var b := r.end + Vector2(30, 30)
	# A plain drag from open water pans and selects nothing.
	var c0: Vector2 = _cam()
	sb.test_shift = false
	_touch(a, true)
	_drag(a + Vector2(30, 0), Vector2(30, 0))
	_drag(b, b - a - Vector2(30, 0))
	_check(not sb._boxing and sb._dragging, "a plain left drag does not box")
	_touch(b, false)
	_check(sb.selection == [_mine[2]] and _cam().distance_to(c0) > 0.5, "... it pans (%s -> %s, sel %s)" % [str(c0), str(_cam()), str(sb.selection)]) #  the view and changes no selection")
	# Shift + drag boxes: points re-projected after the pan.
	pts.clear()
	for s in _mine:
		pts.append(_scr(s))
	r = Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	a = r.position - Vector2(30, 30)
	b = r.end + Vector2(30, 30)
	sb.test_shift = true
	_touch(a, true)
	_check(sb._press_shift, "the press with Shift held is remembered")
	_drag(a + Vector2(30, 20), Vector2(30, 20))
	_check(sb._boxing, "Shift + left drag draws the box at once")
	_drag(b, b - a - Vector2(30, 20))
	_touch(b, false)
	sb.test_shift = false
	_check(_sorted(sb.selection) == _sorted(_mine), "the box takes the ships inside it (%s)" % str(sb.selection))
	# A box with Ctrl held adds to the set.
	sb.selection = [_mine[0]]
	sb._box_a = a if v3d else sb._world(a)
	sb._box_b = b if v3d else sb._world(b)
	sb.test_ctrl = true
	sb._box_select()
	sb.test_ctrl = false
	_check(_sorted(sb.selection) == _sorted(_mine) and sb.selection[0] == _mine[0], "a box with Ctrl held adds to the set (the focus stays first)")
	sb._boxing = false
	sb._dragging = false


func _part_double_cards() -> void:
	sb.selection = [_mine[0]]
	sb._last_tap_t = -10.0
	sb._tap(_scr(_mine[1]))
	sb._tap(_scr(_mine[1]))
	_check(_sorted(sb.selection) == _sorted(_mine), "a double tap on a ship takes the fleet")
	# the cards
	sb.selection = []
	sb._last_card = -1
	_card_click(_mine[1])
	_check(sb.selection == [_mine[1]], "a tap on a card selects that ship")
	sb._update_selection_marks()
	_check(sb.hud._faces[_mine[1]].selected and not sb.hud._faces[_mine[0]].selected, "the selected card wears the gold brackets, the others do not")
	_card_click(_mine[0], true)
	_check(sb.selection == [_mine[1], _mine[0]], "Shift on a card adds her")
	sb._update_selection_marks()
	_check(sb.hud._faces[_mine[0]].selected, "... and her card is marked")
	_card_click(_mine[0], true)
	_check(sb.selection == [_mine[1]], "Shift on a selected card removes her")
	sb.set_add_mode(true)
	sb._last_card = -1
	_card_click(_mine[2])
	_check(sb.selection == [_mine[1], _mine[2]], "in add mode a card tap adds her")
	sb.set_add_mode(false)
	sb.selection = [_mine[0]]
	sb._last_card = -1
	_card_click(_mine[2])
	_card_click(_mine[2])
	_check(_sorted(sb.selection) == _sorted(_mine), "a double tap on a card takes the fleet")
	sb._update_selection_marks()
	sb._refresh_hud()
	_check(sb._info.text.begins_with("3 ships selected"), "the status sentence: \"%s\"" % sb._info.text.left(40))
	sb.selection = [_mine[0]]
	sb._update_selection_marks()


func _part_formations() -> void:
	sb.selection = [_mine[2], _mine[0], _mine[1]]
	sb._refresh_bar()
	_check(sb.hud.chip("form").visible, "the Formation chip shows with three ships selected")
	sb.selection = [_mine[0]]
	sb._refresh_bar()
	_check(not sb.hud.chip("form").visible, "... and not with one")
	sb.selection = [_mine[2], _mine[0], _mine[1]]
	var vp := sb.get_viewport_rect().size
	var w := _s2w(_open_point())
	var c := Vector2.ZERO
	for s in _mine:
		c += sb._pos(s)
	c /= 3.0
	var m: Array[int] = [_mine[2], _mine[0], _mine[1]]
	# Line abreast: across the way, 70 m apart, centred on the tap.
	var ab := sb.formation_slots(m, w, "abreast")
	var dir := (w - c).normalized()
	var across := Vector2(-dir.y, dir.x)
	_check(absf((ab[1] - w).length()) < 0.01 and ab[0].distance_to(ab[1]) > 69.99 and ab[0].distance_to(ab[1]) < 70.01 and ab[1].distance_to(ab[2]) < 70.01
		and absf((ab[2] - ab[0]).normalized().dot(across)) > 0.9999, "line abreast: the middle ship on the tap, 70 m apart, square to the way")
	# Line ahead: the nearest ship leads on the tap, the rest astern along her course, 90 m apart.
	var ah := sb.formation_slots(m, w, "ahead")
	var lead := -1
	var bd := 1e9
	for i in 3:
		var d := sb._pos(m[i]).distance_to(w)
		if d < bd:
			bd = d
			lead = i
	var ld := (w - sb._pos(m[lead])).normalized()
	var order_idx: Array = [0, 1, 2]
	order_idx.sort_custom(func(x: int, y: int) -> bool: return sb._pos(m[x]).distance_to(w) < sb._pos(m[y]).distance_to(w))
	var gok := ah[lead].distance_to(w) < 0.01
	for r in 3:
		gok = gok and ah[order_idx[r]].distance_to(w - ld * 90.0 * r) < 0.01
	_check(gok, "line ahead: the nearest ship (%d) leads on the tap, the others 90 and 180 m astern on her course" % m[lead])
	# As they are: every ship keeps her offset from the centre.
	var ai := sb.formation_slots(m, w, "asis")
	gok = true
	for i in 3:
		gok = gok and (ai[i] - w).distance_to(sb._pos(m[i]) - c) < 0.01
	_check(gok, "as they are: each ship keeps her offset from the group's centre")
	# The orders the screen queues: one sail order each, to its slot, for each formation (the capsule buttons choose).
	for f in sb.FORMS:
		sb.selection = [_mine[2], _mine[0], _mine[1]]
		sb._refresh_bar()
		var fi: int = sb.FORMS.find(f)
		_check(sb.hud.extra_rows["form"][fi][0] == f[0], "the %s row of the Formation chip" % f[0])
		sb.hud.toggle_set.emit("form", fi)
		_check(sb.formation == f[2], "%s is chosen and remembered" % f[0])
		sb.selection = [_mine[2], _mine[0], _mine[1]]
		sb._refresh_bar()
		sb.sim.pending_orders.clear()
		var sp := _open_point()
		sb._last_tap_t = -10.0
		sb._tap(sp)
		var os := _orders(SeaSim.O_SAIL)
		var w2 := _s2w(sp)
		var slots := sb.formation_slots(m, w2, str(f[2]))
		var good := os.size() == 3 and _units(os) == _sorted(_mine)
		for o in os:
			var i := m.find(int(o["unit"]))
			good = good and absf(float(o["x"]) - slots[i].x) <= 1.0 and absf(float(o["y"]) - slots[i].y) <= 1.0
		_check(good, "%s: a tap on the sea queues one sail order per ship, each to its slot" % f[0])
	_check(sb.formation == "asis", "the last choice stays for the battle")
	sb.formation = "abreast"
	sb.selection = [_mine[0]]
	sb.sim.pending_orders.clear()
	sb._last_tap_t = -10.0
	sb._tap(_open_point())
	_check(_orders(SeaSim.O_SAIL).size() == 1, "one ship: one sail order")
	_check(vp.x > 0.0, "(viewport %s)" % str(vp))


func _part_group_orders() -> void:
	sb.selection = [_mine[0], _mine[1], _mine[2]]
	sb._refresh_bar()
	sb.sim.pending_orders.clear()
	sb._last_tap_t = -10.0
	sb._tap(_scr(_enemy))
	var os := _orders(SeaSim.O_TARGET)
	_check(os.size() == 3 and _units(os) == _sorted(_mine), "a tap on an enemy: one engage order per selected ship (%d)" % os.size())
	for nm in [["flee", SeaSim.O_FLEE, -1], ["hold", SeaSim.O_HOLD, -1], ["sail", SeaSim.O_SAILS, 2], ["shot", SeaSim.O_SHOT, 0], ["atwill", SeaSim.O_FIRE, 1]]:
		sb.sim.pending_orders.clear()
		if int(nm[2]) < 0:
			sb.hud.sea_chip.emit(str(nm[0]))   # (a single-action chip)
		else:
			sb.hud.toggle_set.emit(str(nm[0]), int(nm[2]))   # (a row of the chip's options)
		var o2 := _orders(int(nm[1]))
		_check(o2.size() == 3 and _units(o2) == _sorted(_mine), "the %s chip: one order per selected ship (%d)" % [nm[0], o2.size()])
	sb.sim.pending_orders.clear()
	sb.arm = "board"
	sb._last_tap_t = -10.0
	sb._tap(_scr(_enemy))
	var ob := _orders(SeaSim.O_BOARD)
	_check(ob.size() == 3 and _units(ob) == _sorted(_mine), "Board armed, a tap on an enemy: one board order per ship")


func _part_esc_hash() -> void:
	sb.set_add_mode(true)
	sb.selection = [_mine[0], _mine[1]]
	_key(KEY_ESCAPE)
	_check(sb.selection.is_empty() and not sb.add_mode, "Esc clears the selection and ends add mode")
	_check(sb.sim.state_hash() == _hold_hash, "selection leaves the sim's state_hash unchanged")


func _layout_setup() -> void:
	sb.selection = [_mine[0], _mine[1], _mine[2]]
	sb.formation = "ahead"
	sb.set_add_mode(true)
	sb._refresh_bar()
	sb._update_selection_marks()
	sb._show_hint("A hint for the layout check, long enough to wrap on a phone: tap the sea to sail there, tap an enemy to engage her.")
	sb._refresh_hud()


## The HUD's layout: nothing off the screen, the chips and the cards clear of each other, the status sentence and the hint clear
## of the cards and the chips (toasts above the bar's top), the touch targets at the land's minimum.
func _layout_check(sz: Vector2i) -> void:
	var tag := "%dx%d" % [sz.x, sz.y]
	var vp := Rect2(Vector2.ZERO, Vector2(sz))
	var h = sb.hud
	var cards: Rect2 = h.cards_bar.get_global_rect()
	var chips: Rect2 = h.chips_box.get_global_rect()
	var info: Rect2 = sb._info.get_global_rect()
	var hint: Rect2 = sb._hint_lbl.get_global_rect()
	_check(vp.encloses(cards) and vp.encloses(chips), "%s: the card strip and the command bar are on screen" % tag)
	_check(not cards.intersects(chips), "%s: the chips are clear of the cards" % tag)
	_check(vp.encloses(info) and not info.intersects(cards) and not info.intersects(chips), "%s: the status sentence is clear of the cards and chips (%s, cards %s)" % [tag, str(info), str(cards)])
	_check(sb._hint_lbl.visible and vp.encloses(hint) and not hint.intersects(cards) and not hint.intersects(chips) and not hint.intersects(info), "%s: the hint is clear of the cards, chips and sentence" % tag)
	var small := ""
	for c in h.chips_box.get_children():
		if c is AbilityChip and (c as Control).visible and ((c as Control).size.y < 34.0 or (c as Control).size.x < 36.0):
			small += str((c as Control).name) + " "
	_check(small == "", "%s: every chip at least 36 x 34 px (%s)" % [tag, small])
	_check(h.add_button.size.y >= 36.0 and h.pause_button.size.y >= 36.0 and h.menu_button.size.y >= 36.0 and h.book_button.size.y >= 36.0, "%s: the top bar's buttons are touch sized" % tag)
	if shots_dir != "" and DisplayServer.get_name() != "headless":
		var img := root.get_texture().get_image()
		img.save_png("%s/select_%s_%s.png" % [shots_dir, "3d" if v3d else "2d", tag])
