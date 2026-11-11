extends SceneTree
## Shots of the auto-resolve card while it runs and of the result card after it (2026-11-11), at 844 x 390 and
## 1280 x 720. Needs a window:  godot --script res://tests/auto_card_shots.gd -- --shots=DIR
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var failures := 0
var shots_dir := ""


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
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [shots_dir, name])


func _main() -> void:
	for sz in [Vector2i(844, 390), Vector2i(1280, 720)]:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		await _pending()
		var n := 0
		var card = null
		while cs._resolver != null and n < 6000:
			await process_frame
			n += 1
			card = cs.dialog_box.find_child("auto_card", true, false)
			if card != null and card.shown.size() >= 2 and n > 20 and not card.has_meta("shot"):
				card.set_meta("shot", 1)
				_shot("running_%dx%d" % [sz.x, sz.y])
				var r: Rect2 = card.get_global_rect()
				_check(Rect2(Vector2.ZERO, Vector2(sz)).encloses(r), "running card on screen at %dx%d (%s in %s)" % [sz.x, sz.y, r, Vector2(sz)])
				_check(cs.find_child("dlg_Fight_it_myself", true, false) != null and Rect2(Vector2.ZERO, Vector2(sz)).encloses(cs.find_child("dlg_Fight_it_myself", true, false).get_global_rect()), "Fight it myself on screen")
		for k in 6:
			await process_frame
		_shot("result_%dx%d" % [sz.x, sz.y])
		_check(cs.dialog_box.find_child("result_cause", true, false) != null, "result cause at %dx%d" % [sz.x, sz.y])
		cs.queue_free()
		for k in 3:
			await process_frame
	# Fight it myself: the auto-resolve is dropped and the battle opens (nothing applied).
	var bid := await _pending()
	for k in 12:
		await process_frame
	_check(cs._resolver != null and cs.find_child("dlg_Fight_it_myself", true, false) != null, "running, with the button")
	_press("dlg_Fight_it_myself")
	for k in 30:
		await process_frame
	_check(cs._resolver == null and cs._auto_card == null, "Fight it myself drops the auto-resolve")
	_check(cs.battle != null and not CState.battle(cs.st, bid).is_empty(), "the battle opens and is still pending")
	quit(1 if failures > 0 else 0)


func _pending() -> int:
	var rome := CData.faction_index("rome")
	var st := CState.new_campaign("Shots", 11, [rome])
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "auto_card_shots")
	root.add_child(cs)
	for k in 4:
		await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	var target := CData.region_index("sicilia_or")
	var a1: Dictionary = CState.armies_of(cs.st, rome)[0]
	var o := CState.owner(cs.st, target)
	if o >= 0 and not CState.at_war(cs.st, rome, o):
		CRules.declare_war(cs.st, rome, o)
	var left := int(a1["r"])
	a1["r"] = target
	if CState.grid_on(cs.st):
		CState.place(a1, CState.ring_cell(target, 0))
	var sg := CRules.start_siege(cs.st, target, a1, left)
	sg["turn"] = int(cs.st["turn"]) - 2
	var b := CRules.start_siege_battle(cs.st, target, "assault")
	b.erase("new")
	b["weather"] = "rain,summer"
	cs.st["phase"] = "battles"
	cs._next_step()
	for k in 4:
		await process_frame
	var bid := int(b["id"])
	_press("auto_%d" % bid)
	return bid


func _press(part: String) -> void:
	for btn in cs.find_children("*", "Button", true, false):
		if (btn as Button).is_visible_in_tree() and str(btn.name).contains(part):
			(btn as Button).pressed.emit()
			return
