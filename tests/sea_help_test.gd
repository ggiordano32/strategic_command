extends SceneTree
## The sea battle screen's help (game/sea_book.gd, game/sea_battle.gd), headless
## or with a window (screenshots with --out=DIR):
##   godot --headless --script res://tests/sea_help_test.gd
##   godot --resolution 1280x720 --script res://tests/sea_help_test.gd -- --out=/some/dir
## Every order button has a tooltip, a long press opens the help card, a tap
## closes it, a sail / shot change shows the hint, the status line gives the
## speed share, the Ship book opens (pausing solo) and lists every ship row.
## Douse (2026-10-22): no Douse button while she is sound; set alight, the bar
## shows it with its tip, a press douses her (the telemetry counter), and the
## Fire page explains fires, the magazine and Douse.

const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const SeaBook := preload("res://game/sea_book.gd")
const Checks := preload("res://tests/sea_checks.gd")

var sb: Node2D
var _ok := true
var _frame := 0
var _step := 0
var out := ""


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var scn := Checks.scenario("boarding")
	scn["ai_sides"] = [0, 1]
	(scn["units"] as Array).append({"side": 0, "t": "fire_ship"})
	sb = SeaBattle.new()
	sb.scenario = scn
	sb.seed_value = 3
	root.add_child(sb)


func _shot(name: String) -> void:
	if out != "":
		root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func _btn(nm: String) -> Button:
	return sb.find_child(nm, true, false) as Button


func _process(_d: float) -> bool:
	_frame += 1
	if _frame < 6:
		return false
	match _step:
		0:
			var h = sb.hud
			var all_tip := true
			for n in ["sail", "form", "hold", "shot", "atwill", "board", "flee"]:
				var c = h.chip(n)
				if c == null or c.tip_title.strip_edges() == "" or c.tip_body.strip_edges() == "" or c.tip_body.contains("!"):
					all_tip = false
					print("  no tip: ", n)
			_check(all_tip, "every sea chip has a title and a tip")
			_check(h.chip("shot").tip_body.contains("%d m" % int(sb.sim.shot_range(sb.selection[0], ST.SHOT_CHAIN))),
				"the Shot chip's tip quotes the sim's chain range: " + h.chip("shot").tip_body)
			_check(sb._info.text.contains("(100 %)") or sb._info.text.contains("(75 %)") or sb._info.text.contains("(0 %)"),
				"the status line gives the speed share first: " + sb._info.text)
			h.toggle_set.emit("sail", 1)   # (a row of the Sail chip: battle sail)
			_check(sb._hint_lbl.visible and sb._hint_lbl.text.contains("75 %"), "a sail change shows the hint: " + sb._hint_lbl.text)
			_shot("1_tooltip_bar")
			# The long press of a chip: the land's explanation popover (the title, the state, the tip, the rows, the Ship book link).
			_check(not h.chip("douse").visible, "no Douse chip while she is not burning")
			h._open_explain(h.chip("shot"))
			_check(h.explain_panel.visible and h.explain_panel.find_child("ex_title", true, false) != null and h.explain_panel.find_child("ex_book", true, false) != null
				and (h.explain_panel.find_child("ex_book", true, false) as Button).text == "Ship book", "the long press opens the chip's explanation with the Ship book link")
			_step = 1
			_frame = 0
		1:
			if _frame < 6:
				return false
			_shot("2_help_card")
			sb.hud._close_explain()
			_check(not sb.hud.explain_panel.visible, "the explanation closes")
			# Douse: set her alight (paused, so the fire holds); the bar shows the chip with its tip.
			sb.speed_q = 0
			sb.sim.s_burn[sb.selection[0]] = 300
			_step = 20
			_frame = 0
		20:
			if _frame < 4:
				return false
			var dc = sb.hud.chip("douse")
			_check(dc.visible and dc.tip_body.begins_with("Douse: all hands to the buckets."), "burning, the bar shows the Douse chip with its tip: " + dc.tip_body.left(50))
			sb.hud.sea_chip.emit("douse")
			sb.sim.step()
			_check(sb.sim.s_douse[sb.selection[0]] == 1 and int(sb.input_counts.get("douse", 0)) == 1,
				"a press douses her (s_douse %d, telemetry douse %d)" % [sb.sim.s_douse[sb.selection[0]], int(sb.input_counts.get("douse", 0))])
			_shot("1b_douse_bar")
			sb.speed_q = 4
			_step = 21
			_frame = 0
		21:
			if _frame < 4:
				return false
			sb.speed_q = 4
			sb._open_book()
			_check(sb.book.visible and sb.speed_q == 0, "the Ship book opens and pauses a solo battle")
			_step = 3
			_frame = 0
		3:
			var page := _frame / 8
			if _frame % 8 != 0:
				return false
			if page > 0:
				_shot("3_book_%d" % (page - 1))
			if page < sb.book.PAGES.size():
				sb.book.show_page(page)
				if sb.book.PAGES[page] == "Fighting":
					var ft := ""
					for c in sb.book.find_children("*", "Label", true, false):
						ft += (c as Label).text + "\n"
					_check(ft.contains("Chain for a ship you mean to board") and ft.contains("cannot fire beyond that") and not ft.contains("thin her crew with grape"),
						"the boarding advice: chain to board, round to sink, grape point-blank only (no grape first)")
				if sb.book.PAGES[page] == "Galleys":
					var gt := ""
					for c in sb.book.find_children("*", "Label", true, false):
						gt += (c as Label).text + "\n"
					_check(gt.contains("ignores the wind") and gt.contains("Dash") and gt.contains("Ramming") and gt.contains("corvus") and gt.contains("Missiles"),
						"the Galleys page: the stroke and the dash meter, ramming, the corvus, missiles, the wind ignored")
				if sb.book.PAGES[page] == "Fire":
					var txt := ""
					for c in sb.book.find_children("*", "Label", true, false):
						txt += (c as Label).text + "\n"
					_check(txt.contains("Douse") and txt.contains("magazine") and txt.contains("0.5 %") and txt.contains("Don't lie alongside"),
						"the Fire page explains the start, the magazine, Douse and keeping clear")
				return false
			sb.book.show_page(sb.book.PAGES.find("Ships"))
			_check(sb.book.find_children("sea_book_ship_*", "", true, false).size() == ST.ROWS.size(), "the Ships page lists every row (%d)" % ST.ROWS.size())
			var shp := ""
			for c in sb.book.find_children("*", "Label", true, false):
				shp += (c as Label).text + "\n"
			_check(shp.contains("Trireme") and shp.contains("Corbita") and shp.contains("Ram 100") and shp.contains("and the corvus") and shp.contains("A merchantman"),
				"the Ships page describes the galleys (ram, corvus, marines) and the merchantman without range 0 text")
			var gh := SeaBook.order_help("sea_full", ST.index_of("trireme"))
			_check(str(gh["title"]) == "Dash" and str(SeaBook.order_help("sea_stop", ST.index_of("trireme"))["title"]) == "Rest"
				and str(SeaBook.order_help("sea_full", ST.index_of("frigate"))["title"]) == "Full sail", "a galley's sail buttons are her stroke; a sailing ship's are unchanged")
			sb.book.close()
			_check(not sb.book.visible and sb.speed_q == 4, "closing the book resumes the speed")
			# The Key (owner 2026-10-22: "what the different coloured lines mean"): a bar button, a panel with a row and a
			# drawn sample for every kind in SeaKey.KINDS, the drawing code uses only those kinds, open / closed is remembered.
			var kb: Button = sb.hud.key_button
			_check(kb != null and kb.tooltip_text != "", "the top bar has a Key button with a tip")
			var SK := preload("res://game/sea_key.gd")
			var was := SK.load_pref()
			sb._set_key(true)
			var kp: Control = sb.find_child("sea_key_panel", true, false)
			_check(kp != null and kp.visible and SK.load_pref(), "the Key opens and is remembered open")
			var missing: Array = []
			for id in SK.ids():
				var row: Node = kp.find_child("sea_key_row_" + str(id), true, false)
				if row == null or row.find_children("*", "Control", true, false).is_empty():
					missing.append(id)
			_check(missing.is_empty(), "the Key has a row with a sample for every kind (%d kinds; missing %s)" % [SK.ids().size(), missing])
			# The Key's "Ship bars" section (2026-11-16): a row, a glyph-and-bar sample and a short plain line for each of the five.
			var SM := preload("res://game/sea_marks.gd")
			var bmiss: Array = []
			var blong: Array = []
			for bd in SK.BARS:
				var brow: Node = kp.find_child("sea_key_bar_" + str(bd[0]), true, false)
				if brow == null or brow.find_children("*", "Control", true, false).is_empty():
					bmiss.append(bd[0])
				if str(bd[2]).length() >= 60 or str(bd[1]) == "" or not SM.BAR_KINDS.has(str(bd[0])):
					blong.append(bd[0])
			_check(SK.BARS.size() == 5 and bmiss.is_empty() and blong.is_empty() and kp.find_child("sea_key_bars_head", true, false) != null,
				"the Key lists the five ship bars (hull, rigging, crew, guns, morale) with a line under 60 characters (missing %s, bad %s)" % [bmiss, blong])
			sb._open_book()
			sb.book.show_page(sb.book.PAGES.find("Ship bars"))
			var bk := 0
			for bd in SK.BARS:
				if sb.book.find_child("sea_book_bar_" + str(bd[0]), true, false) != null:
					bk += 1
			_check(bk == 5, "the Ship book's Ship bars page has the same five rows (%d)" % bk)
			sb.book.close()
			var src := FileAccess.get_file_as_string("res://game/sea_battle.gd")
			var used := {}
			for m in RegEx.create_from_string("SeaKey\\.col\\(\"([a-z]+)\"").search_all(src):
				used[m.get_string(1)] = true
			var stray: Array = []
			for k in used:
				if not SK.ids().has(k):
					stray.append(k)
			_check(not used.is_empty() and stray.is_empty(), "the drawing uses only Key kinds (%s; stray %s)" % [used.keys(), stray])
			var distinct := {}
			for id in ["attack", "board", "fire", "flee", "arcs", "wind"]:
				distinct[SK.col(id).to_html()] = true
			_check(distinct.size() == 6, "attack, boarding, fire ship, flee, guns and wind have six different colours")
			sb._set_key(false)
			_check(not kp.visible and not SK.load_pref(), "the Key closes and is remembered closed")
			SK.save_pref(was)
			_check(SK.hinted, "the first sea battle of the session pointed at the Key")
			print("RESULT: ", "PASS" if _ok else "FAIL")
			quit(0 if _ok else 1)
			return true
	return false
