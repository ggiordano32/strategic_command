extends SceneTree
## The card's word for a latched unit (docs/design/battle_sim.md "Shot forms across the street when charged", the view's mark; a window):
## the street-form set piece is run to the latch in a real battle screen at 1280x720 (desktop) and 844x390 (phone, touch, dpr 3, the sizes
## of tests/hud_fit_test.gd); the unit's card is drawn and CardFace.last_word, the state word it drew, must be exactly "Forming" or
## "Form." (the short form chosen by width, as "Supp." is), never a clipped string; on a narrow card no word is drawn ("") and the
## card's marks hold the form mark. The legend lists the mark. Exits 0 / 1.
##   godot --path . --resolution 1280x720 -s tests/street_form_card_test.gd
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const UiScale := preload("res://game/ui_scale.gd")
const SIZES := [[1280, 720, false], [844, 390, true]]

var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP: needs a window")
		quit(0)
		return
	for sz in SIZES:
		var w: int = sz[0]
		var h: int = sz[1]
		var phone: bool = sz[2]
		UiScale._dpr_override = 3.0 if phone else 1.0
		UiScale._touch_override = 1 if phone else 0
		DisplayServer.window_set_size(Vector2i(w, h))
		root.size = Vector2i(w, h)
		await _frames(4)
		UiScale.apply(root)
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
		await _frames(20)
		b._set_paused(true)
		var s = b.sim
		s.queue_order({"tick": s.tick + 1, "type": BattleSim.ORDER_ATTACK, "unit": 1, "target": 0})
		b.hud.update_cards(s)
		await _frames(3)
		var cf = b.hud._faces[0]
		cf.queue_redraw()
		await _frames(3)
		var before: String = cf.last_word
		for i in 1500:
			s.step()
			if s.street_forming(0):
				break
		var tag := "%dx%d" % [w, h]
		_check(s.street_forming(0), tag + ": the musketeers latched")
		b.hud.update_cards(s)
		await _frames(3)
		cf.queue_redraw()
		await _frames(3)
		var word: String = cf.last_word
		print(tag, ": card width ", cf.size.x, " word '", word, "' before the charge '", before, "' marks ", cf.marks)
		_check(before != "Forming" and before != "Form.", tag + ": no Forming word before the latch ('%s')" % before)
		_check(cf.marks.has("form"), tag + ": the card's marks hold form")
		var fnt: Font = ThemeDB.fallback_font
		print(tag, ": measured '60 Form.' ", fnt.get_string_size("60 Form.", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x, " '60 Forming' ", fnt.get_string_size("60 Forming", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x)
		print(tag, ": line width ", cf.last_line_w, " available ", cf.last_avail)
		_check(word == "Forming" or word == "Form." or word == "", tag + ": the word is Forming, Form. or none ('%s')" % word)
		_check(word == "" or cf.last_line_w <= cf.last_avail, tag + ": the drawn line fits (%.1f of %.1f)" % [cf.last_line_w, cf.last_avail])
		var legend := false
		for e in b.hud.legend_entries():
			if str(e["key"]) == "mark_forming" and str(e["tip"]).begins_with("Forming: running back into a line across the street"):
				legend = true
		_check(legend, tag + ": the legend lists the Forming mark")
		b.queue_free()
		await _frames(3)
	UiScale._dpr_override = -1.0
	UiScale._touch_override = -1
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)
