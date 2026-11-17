extends SceneTree
## The Brethren's sheet and the sack-or-hold question on screen (needs a window):
##   godot --script res://tests/brethren_ui_test.gd [-- --shots=DIR]
## Turn 1 as the Brethren: "A new campaign" then Start opens "The Articles of the Brethren" once; Understood closes it, the
## game menu entry opens it again; both fit 390 x 844, 844 x 390 and 1280 x 720 without scrolling and with their buttons on
## screen. A won port: the Sack or hold dialog (both buttons on screen), Hold gives the town, Sack leaves it. Exits 0 / 1.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const Tips := preload("res://game/campaign/tips.gd")
const Brief := preload("res://game/campaign/faction_brief.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var failures := 0
var shots_dir := ""
const SIZES := [Vector2i(390, 844), Vector2i(844, 390), Vector2i(1280, 720)]


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)


func _process(_d: float) -> bool:
	frame += 1
	if frame >= 8 and not started:
		started = true
		_main()
	return false


func _check(c: bool, what: String) -> void:
	if c:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		failures += 1


func _shot(name: String) -> void:
	if shots_dir != "":
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots_dir, name])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _open(st: Dictionary) -> void:
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "brethren_ui_test")
	root.add_child(cs)
	await _frames(12)


func _fits(sz: Vector2i, node: Control, what: String) -> void:
	var r := node.get_global_rect()
	_check(Rect2(Vector2.ZERO, Vector2(sz)).grow(1.0).encloses(r), "%s on screen at %dx%d (%s)" % [what, sz.x, sz.y, r])


func _main() -> void:
	CState.new_campaign("pack", 1, [], {}, [], "west")
	var B := CData.faction_index("brethren")
	Tips.in_tests = true
	Tips.reset()
	var st0 := CState.new_campaign("brethren", 56954, [B], {}, [], "west")
	for sz in SIZES:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		Tips.reset()
		await _open(CState.copy(st0))
		var tag := "%dx%d" % [sz.x, sz.y]
		var go: Button = cs.find_child("dlg_Continue", true, false)   # (the West's start has news: the summary, not the intro card)
		if go == null:
			go = cs.find_child("dlg_Start", true, false)
		_check(go != null, "turn 1: the opening card at %s" % tag)
		_check(Brief.due(cs.st, B), "the sheet is due before it is dismissed")
		if go == null:
			continue
		go.pressed.emit()
		await _frames(8)
		var sheet: Control = cs.find_child("brief_sheet", true, false)
		_check(sheet != null, "Start opens the sheet at %s" % tag)
		if sheet != null:
			_shot("articles_" + tag)
			_fits(sz, sheet, "the sheet")
			_fits(sz, cs.find_child("dlg_Understood", true, false), "Understood")
			_fits(sz, cs.find_child("dlg_Diplomacy", true, false), "Diplomacy")
			_check(sheet.size.y <= cs.dialog_scroll.size.y + 2.0, "no scrolling: sheet %d high in a %d scroll area at %s" % [int(sheet.size.y), int(cs.dialog_scroll.size.y), tag])
			_check(cs.find_child("dlg_Understood", true, false).size.y >= 40.0, "thumb-sized buttons (%d px high)" % int(cs.find_child("dlg_Understood", true, false).size.y))
			var grid: GridContainer = cs.find_child("brief_lines", true, false)
			_check(grid.get_child_count() == 8 and grid.columns == (2 if sz.x > sz.y * 1.3 else 1), "eight lines, %d column(s)" % grid.columns)
		_check(not Brief.due(cs.st, B), "seen: not due again")
		cs.find_child("dlg_Understood", true, false).pressed.emit()
		await _frames(4)
		_check(cs.find_child("brief_sheet", true, false) == null or not cs.dialog.visible, "Understood closes it")
		# re-open from the game menu
		cs.game_menu.open()
		await _frames(4)
		var entry: Control = cs.game_menu.find_child("menu_brief", true, false)
		_check(entry != null, "the game menu has the entry")
		if entry != null:
			(entry as Button).pressed.emit()
			await _frames(6)
			_check(cs.find_child("brief_sheet", true, false) != null and cs.dialog.visible, "the menu entry re-opens the sheet at %s" % tag)
		cs.queue_free()
		await _frames(3)
	# the question after a won port
	for sz in SIZES:
		root.content_scale_size = sz
		await _frames(2)
		var s := CState.copy(st0)
		var r := CData.region_index("santiago_caballeros")
		var a := CState.army(s, 500001)
		CState.place(a, CState.ring_cell(r, 0))
		var b := CRules.start_battle(s, r, a)
		s["phase"] = "battles"
		var oc: Dictionary = {}
		for i in 40:
			var t := CState.copy(s)
			var c := CBattle.formula(t, CState.battle(t, int(b["id"])))
			if int(c["winner"]) == 0 and int(c.get("fort_holds", 0)) == 0:
				oc = c
				break
			CState.rand(s, 1000)
		Tips.mark(Brief.flag(B))
		await _open(s)
		cs.close_dialog()
		cs._apply_battle(int(b["id"]), oc)
		await _frames(6)
		var tag2 := "%dx%d" % [sz.x, sz.y]
		_check(cs.find_child("dlg_Sack", true, false) != null and cs.find_child("dlg_Hold", true, false) != null, "the Sack or hold question at %s" % tag2)
		_shot("sack_or_hold_" + tag2)
		_fits(sz, cs.find_child("dlg_Sack", true, false), "Sack")
		_fits(sz, cs.find_child("dlg_Hold", true, false), "Hold")
		_check(cs.find_child("sack_text", true, false) != null and cs.find_child("hold_text", true, false) != null, "both consequences are written")
		if sz == SIZES[0]:
			cs.find_child("dlg_Hold", true, false).pressed.emit()
			await _frames(6)
			_check(CState.owner(cs.st, r) == B, "Hold: the town is theirs")
		elif sz == SIZES[1]:
			cs.find_child("dlg_Sack", true, false).pressed.emit()
			await _frames(6)
			_check(CState.owner(cs.st, r) != B, "Sack: the town stays")
		cs.queue_free()
		await _frames(3)
	Tips.reset()
	quit(1 if failures > 0 else 0)
