extends SceneTree
## The sea battle's Orders overlay, line abreast without crossing courses, and the status sentence's fit
## (game/sea_battle.gd, docs/design/ui.md "The sea battle HUD in line with the land's (as built, 2026-11-26)"):
##   godot --headless --path . -s tests/sea_orders_test.gd [-- --sea-view=3d] [--shots=DIR]
## The Orders button (the land's) is in the top bar and with the O key lights show_orders; the overlay's labels cover each order
## kind (sail with its place in a line, engage, board, fire, flee, heading, grappled); six ships on scattered starts ordered abreast
## take places whose courses cross nowhere (the selection-ordered or across-ordered places crossed); the status sentence of a
## three-ship selection fits in the screen and in at most two lines at 412 x 915 and 915 x 412. --shots=DIR (windowed) writes pictures.

const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const Checks := preload("res://tests/sea_checks.gd")

var sb: SeaBattle = null
var v3d := false
var shots_dir := ""
var _ok := true
var _frame := 0
var _step := 0
var _mine: Array[int] = []
var _enemy := -1
var _w := Vector2(1300, 900)


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--sea-view=3d":
			v3d = true
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)
	var u: Array = []
	for i in 6:
		u.append({"side": 0, "t": "frigate" if i % 2 == 0 else "sloop", "q": 92, "bq": 130})
	u.append({"side": 1, "t": "galleon", "q": 95, "bq": 126, "crew": 70})
	u.append({"side": 1, "t": "frigate", "q": 95, "bq": 126})
	var scn := {"sea": 1, "wind_deg": 90, "wind_str": 80, "ai_sides": [0, 1], "layout": "ns", "units": u}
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


func _shot(tag: String) -> void:
	if shots_dir != "" and DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_png("%s/%s_%s.png" % [shots_dir, tag, "3d" if v3d else "2d"])


func _seg_cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var d1 := (b - a).cross(c - a)
	var d2 := (b - a).cross(d - a)
	var d3 := (d - c).cross(a - c)
	var d4 := (d - c).cross(b - c)
	return d1 * d2 < 0.0 and d3 * d4 < 0.0


func _crossings(slots: PackedVector2Array) -> int:
	var n := 0
	for i in _mine.size():
		for j in range(i + 1, _mine.size()):
			if _seg_cross(sb._pos(_mine[i]), slots[i], sb._pos(_mine[j]), slots[j]):
				n += 1
	return n


## Six starts spread over the field in no tidy order: the first seeded scatter whose across-ordered places cross.
func _scatter() -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var fw: float = sb.sim.field_w
	var fh: float = sb.sim.field_h
	for k in 400:
		for i in 6:
			sb.sim.s_x[_mine[i]] = int(rng.randf_range(fw * 0.2, fw * 0.5) * 1024.0)
			sb.sim.s_y[_mine[i]] = int(rng.randf_range(fh * 0.2, fh * 0.8) * 1024.0)
		sb._snap_prev()
		sb.form_uncross = false
		var n := _crossings(sb.formation_slots(_mine, _w, "abreast"))
		sb.form_uncross = true
		if n > 0:
			return true
	return false


func _process(_d: float) -> bool:
	_frame += 1
	if _frame < (40 if _step == 0 else 6):
		return false
	_frame = 0
	match _step:
		0:
			_setup()
			_part_abreast()
		1:
			_shot("abreast_before")
			sb.form_uncross = true
			sb._ghost_set(_w)
		2:
			_shot("abreast_after")
			sb._ghost_clear()
			sb.test_touch = false
			_part_overlay()
		3:
			_part_overlay_checks()
			_shot("overlay")
			_resize(Vector2i(412, 915))
			_sentence_setup()
		4:
			_sentence_check(Vector2i(412, 915), "portrait")
			_resize(Vector2i(915, 412))
		5:
			_sentence_check(Vector2i(915, 412), "landscape")
			print("RESULT: ", "PASS" if _ok else "FAIL")
			quit(0 if _ok else 1)
			return true
	_step += 1
	return false


func _setup() -> void:
	for s in sb.sim.n_units:
		if sb.sim.u_side[s] == sb.player_side:
			_mine.append(s)
		elif _enemy < 0:
			_enemy = s
	_resize(Vector2i(1280, 720))
	print("field ", sb.sim.field_w, " x ", sb.sim.field_h)
	_check(_scatter(), "found six scattered starts whose across-ordered places cross")
	if v3d:
		sb.v3.target = Vector2(sb.sim.field_w, sb.sim.field_h) * 0.5


func _part_abreast() -> void:
	sb.selection = _mine.duplicate()
	sb.formation = "abreast"
	var hash0: int = sb.sim.state_hash()
	sb.form_uncross = false
	var before := sb.formation_slots(_mine, _w, "abreast")
	var nb := _crossings(before)
	sb.form_uncross = true
	var after := sb.formation_slots(_mine, _w, "abreast")
	var na := _crossings(after)
	_check(nb > 0, "the across-ordered places cross on these starts (%d crossing pairs: the test is a real one)" % nb)
	_check(na == 0, "line abreast from six scattered starts: no two courses cross (%d)" % na)
	var seen := {}
	for p in after:
		seen[str(p)] = true
	_check(seen.size() == 6, "six different places")
	var plan: Array = sb.formation_plan(_mine, _w, "abreast")
	var rs := Array(plan[1] as PackedInt32Array)
	rs.sort()
	_check(rs == [1, 2, 3, 4, 5, 6], "the ranks are 1 to 6 (%s)" % str(rs))
	for kind in ["ahead", "asis"]:
		_check(sb.formation_slots(_mine, _w, kind).size() == 6, "%s still gives six places" % kind)
	sb.test_touch = true
	sb.form_uncross = false
	sb._ghost_set(_w)
	_check(sb.sim.state_hash() == hash0, "the ghost is view only: the state hash is unchanged")


func _part_overlay() -> void:
	sb.form_uncross = true
	var b := sb.hud.orders_button
	_check(b.visible and b.text == "Orders", "the Orders button is in the sea's top bar")
	_check(not sb.show_orders, "the overlay is off at first")
	var ke := InputEventKey.new()
	ke.keycode = KEY_O
	ke.pressed = true
	sb._unhandled_input(ke)
	_check(sb.show_orders and b.button_pressed and b.text == "Orders: on", "the O key lights the overlay and the button")
	b.button_pressed = false
	_check(not sb.show_orders, "the button turns it off")
	b.button_pressed = true
	_check(sb.show_orders, "the button turns it on")
	sb.selection = [_mine[0], _mine[1], _mine[2]]
	sb._sail_to(Vector2(1300, 900), [_mine[0], _mine[1], _mine[2]] as Array[int])
	sb.order({"tick": sb.sim.tick, "type": SeaSim.O_TARGET, "unit": _mine[3], "target": _enemy})
	sb.order({"tick": sb.sim.tick, "type": SeaSim.O_BOARD, "unit": _mine[4], "target": _enemy + 1})
	sb.order({"tick": sb.sim.tick, "type": SeaSim.O_FLEE, "unit": _mine[5]})
	sb.sim.step()
	sb.sim.step()
	sb._snap_prev()
	sb.selection = [_mine[3]]


func _part_overlay_checks() -> void:
	var texts: Array = []
	for l in sb.order_labels():
		texts.append(str(l[1]))
	print(str(texts))
	var joined := " | ".join(texts)
	_check(joined.contains("Sail, abreast 1/3") and joined.contains("abreast 2/3") and joined.contains("abreast 3/3"), "a sail order in a line names her place (1/3, 2/3, 3/3)")
	_check(joined.contains(": Engage "), "an engage order is labelled with its target")
	_check(joined.contains(": Board "), "a boarding order is labelled with its target")
	_check(joined.contains(": Flee"), "a flee order is labelled")
	_check(texts.size() == 6, "one label for each of the six ships with an order (%d)" % texts.size())
	# a plain sail order drops the line's place; a fire ship's and a grapple's labels come from the same list
	sb.order({"tick": sb.sim.tick, "type": SeaSim.O_SAIL, "unit": _mine[0], "x": 900, "y": 900})
	sb.sim.step()
	var again := ""
	for l in sb.order_labels():
		if int(l[2]) == _mine[0]:
			again = str(l[1])
	_check(again.ends_with(": Sail"), "a new plain sail order has no place in a line (%s)" % again)
	sb.sim.s_grap[_mine[1]] = _enemy
	var gl := ""
	for l in sb.order_labels():
		if int(l[2]) == _mine[1]:
			gl = str(l[1])
	_check(gl.contains("boarding") or gl.contains("repelling"), "a grappled ship's label says so (%s)" % gl)
	sb.sim.s_grap[_mine[1]] = -1
	sb.sim.s_mode[_mine[2]] = SeaSim.M_HEAD
	sb.sim.s_tx[_mine[2]] = 256
	var hl := ""
	for l in sb.order_labels():
		if int(l[2]) == _mine[2]:
			hl = str(l[1])
	_check(hl.ends_with(": Heading"), "a held heading is labelled (%s)" % hl)
	sb._snap_prev()


func _sentence_setup() -> void:
	sb.selection = [_mine[0], _mine[1], _mine[2]]
	sb._refresh_bar()
	sb._refresh_hud()


func _sentence_check(sz: Vector2i, tag: String) -> void:
	sb._refresh_hud()
	sb._layout_toasts()
	var vp := Rect2(Vector2.ZERO, Vector2(sz))
	var info: Rect2 = sb._info.get_global_rect()
	var lines: int = sb._info.get_line_count()
	_check(sb._info.visible and vp.encloses(info), "%s: the status sentence is on screen (%s)" % [tag, str(info)])
	_check(lines <= 2, "%s: the status sentence is %d line(s), at most two (%s)" % [tag, lines, sb._info.text])
	var cards: Rect2 = sb.hud.cards_bar.get_global_rect()
	_check(not info.intersects(cards), "%s: the sentence is clear of the cards" % tag)
	var topr: Rect2 = sb.hud._top.get_global_rect()
	for c in sb.hud._top.get_children():
		if (c as Control).visible:
			print("  top ", c.name, " ", (c as Control).size.x, " ", (c as Control).get_global_rect().position.x)
	_check(topr.position.x >= -0.5 and topr.end.x <= sz.x + 0.5, "%s: the top bar's buttons are all on screen (%s)" % [tag, str(topr)])
	_shot("sentence_" + tag)
