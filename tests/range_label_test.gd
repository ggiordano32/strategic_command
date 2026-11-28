extends SceneTree
## The selected missile unit's range label clear of its status marks (2026-11-28, game/overlay.gd _range_label_clear). The label sits
## at the range ring's top, a ground point away from the unit, so on screen it can land over the row of status marks above the marker.
## A selected musket company (cover_town, as tests/street_form_mark_shot.gd stages it) with one, two and three marks (burn and poison
## set on the unit; "form" and "fire+" once the sim latches), the overlay drawn at several zooms from the default to the closest:
##  (a) the label's rectangle and the marks row's rectangle (Overlay.rlabel_rect, rlabel_row) never intersect;
##  (b) with no marks the label is where the ring's top puts it (rlabel_shift 0) at every zoom, and a moved label lies above the row;
##  (c) the rule is not vacuous: with marks the label is moved at some zoom (rlabel_shift > 0).
## A window run (the overlay draws only with a canvas): tools/run_tests.sh --window --only=range_label_test
##   godot --path . --resolution 1280x720 -s tests/range_label_test.gd
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const BoardView := preload("res://game/board_view.gd")
const FM := preload("res://sim/fixed_math.gd")
const ZOOMS := [0.8, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0]

var fails := 0
var shifted := 0
var checks := 0


func _chk(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP range_label_test (needs a window)")
		print("RESULT: PASS (0 of 0, headless)")
		quit(0)
		return
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	await _frames(4)
	var sc := Scenarios.cover_town(UT.index_of("musketeers"), UT.index_of("heavy"), 60, 120)
	var d: Dictionary = sc["units"][0]
	var a: Dictionary = sc["units"][1]
	var dx := int(a["x_m"]) - int(d["x_m"])
	var dy := int(a["y_m"]) - int(d["y_m"])
	var l := maxi(FM.isqrt(dx * dx + dy * dy), 1)
	a["x_m"] = int(d["x_m"]) + dx * 60 / l
	a["y_m"] = int(d["y_m"]) + dy * 60 / l
	sc["orders"] = [{"tick": 0, "type": BattleSim.ORDER_HALT, "unit": 0}]
	sc["ai_sides"] = []
	var b = Battle.new()
	b.custom_scenario = sc
	b.player_side = 0
	b.seed_value = 11
	b.dive = false
	root.add_child(b)
	await _frames(30)
	b._set_paused(true)
	var s = b.sim
	b.selection.clear()
	b.selection.append(0)
	b.selected = 0
	b._selection_changed()
	s.poi_on = 1
	# Stages: [marks on, burn, poison, marks expected]. Before the charge a unit has no marks of its own: burn and poison make one and two;
	# at the latch (as tests/street_form_mark_shot.gd) the sim's own marks are two or three (a negative count: the sim may show more), burn one more.
	var pre := [[false, 0, 0, 0], [true, 1, 0, 1], [true, 1, 1, 2]]
	for st in pre:
		await _stage(b, st)
	s.u_burn[0] = 0
	s.u_poisoned[0] = 0
	s.queue_order({"tick": s.tick + 1, "type": BattleSim.ORDER_ATTACK, "unit": 1, "target": 0})
	for i in 306:
		s.step()
	s.prev_x = s.pos_x.duplicate()
	s.prev_y = s.pos_y.duplicate()
	b._acc = 0.0
	await _stage(b, [true, 0, 0, -2])
	await _stage(b, [true, 1, 0, -3])
	print("range_label_test: ", checks, " layouts, ", shifted, " with the label moved")
	_chk(shifted > 0, "no layout moved the label: the check proves nothing")
	if fails == 0:
		print("PASS range_label_test")
	print("RESULT: %s (%d of 1)" % ["PASS" if fails == 0 else "FAIL", 1 if fails == 0 else 0])
	quit(0 if fails == 0 else 1)


func _stage(b, st: Array) -> void:
	var s = b.sim
	b.overlay.marks_on = st[0]
	s.u_burn[0] = st[1]
	s.u_poisoned[0] = st[2]
	for z in ZOOMS:
		await _zoom(b, z, st[3])


func _zoom(b, z: float, n: int) -> void:
	var s = b.sim
	b.camera.zoom = Vector2(z, z)
	b.overlay.zoom = z
	b._cam_to(Vector2(s.u_cx[0], s.u_cy[0]) / 1024.0 * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	b.overlay.queue_redraw()
	await _frames(3)
	var ov = b.overlay
	var shown: int = ov.marks_shown(0).size()
	var rr: Rect2 = ov.rlabel_rect
	var row: Rect2 = ov.rlabel_row
	checks += 1
	if ov.rlabel_shift > 0.0:
		shifted += 1
	if n == 0:
		_chk(row.size == Vector2.ZERO, "zoom %.1f no marks: a row %s" % [z, row])
		_chk(ov.rlabel_shift == 0.0, "zoom %.1f no marks: the label moved by %.1f" % [z, ov.rlabel_shift])
	else:
		_chk(shown >= absi(n), "zoom %.1f staged %d marks, %d shown" % [z, n, shown])
		_chk(ov.rlabel_shift == 0.0 or rr.end.y <= row.position.y, "zoom %.1f, %d marks: a moved label is not above the row" % [z, shown])
		_chk(not rr.intersects(row), "zoom %.1f, %d marks: label %s meets the marks row %s" % [z, shown, rr, row])
	print("  zoom ", z, " marks ", shown, " label ", rr, " row ", row, " shift ", ov.rlabel_shift)
