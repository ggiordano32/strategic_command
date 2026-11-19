extends SceneTree
## The turn summary's "Standing lost" notice (needs a window):
##   godot --script res://tests/regard_notice_test.gd [-- --shots=DIR]
## game/campaign/regard_notice.gd: a regard fall for the human shows with the faction, the number, the standing and the
## reason; a 1-point fade does not; a fade across a floor does and names its cost; a slow fade of 5 over four
## summaries does; a repute fall shows; no seat (-1) shows nothing; the notice fits 390 x 844, 844 x 390 and 1280 x 720
## (at most 4 lines, then "and N more", which opens the rest); the Diplomacy button opens that faction's card, Close goes on.
## Exits 0 on success, 1 on failure.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CDip := preload("res://campaign/cdip.gd")
const Notice := preload("res://game/campaign/regard_notice.gd")
const Tips := preload("res://game/campaign/tips.gd")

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


func _set_regard(st: Dictionary, g: int, f: int, v: int) -> void:
	st["regard"][g * CState.nf() + f] = v


func _ev(st: Dictionary, a: int, b: int, d: int, why: String) -> void:
	st["events"].append({"k": "regard", "a": a, "b": b, "d": d, "why": why, "turn": int(st["turn"])})


func _why(w: String) -> String:
	return w.replace("_", " ")


func _snap(st: Dictionary, f: int, over: Dictionary) -> Dictionary:
	var r: Array = Notice.snapshot(st, f)
	for k in over:
		r[int(k)] = int(over[k])
	return {"reg": r, "turn": 0}


func _main() -> void:
	Tips.in_tests = true
	Tips.reset()
	CState.new_campaign("pack", 1, [], {}, [], "west")
	var FR := CData.faction_index("france")
	var B := CData.faction_index("brethren")
	var SP := CData.faction_index("new_spain")
	var EN := CData.faction_index("england")
	var st := CState.new_campaign("rn", 4242, [FR], {}, [], "west")
	st["turn"] = 5
	st["events"] = []
	var why := func(w: String): return _why(w)
	# a regard fall of 2 (a trespass), the pirates now at -10
	_set_regard(st, B, FR, -10)
	_ev(st, B, FR, -2, "trespass")
	var res := Notice.build(st, FR, -1, [])
	_check(res[0].size() == 1 and int(res[0][0]["g"]) == B and int(res[0][0]["d"]) == -2, "an event fall (-2) shows, for the Brethren")
	var txt := Notice.line(res[0][0], why, why)
	_check(txt.contains("-2") and txt.contains("Wary") and txt.contains("-10") and txt.contains("trespass"), "the line says the change, the standing, the reason: " + txt)
	# a 1-point fade, no floor: nothing
	var st2 := CState.copy(st)
	st2["events"] = []
	_set_regard(st2, B, FR, 4)
	res = Notice.build(st2, FR, -1, [_snap(st2, FR, {B: 5})])
	_check(res[0].is_empty(), "a fade of 1 (5 to 4) shows nothing")
	# a fade across the trade floor shows, with its cost
	_set_regard(st2, B, FR, -1)
	res = Notice.build(st2, FR, -1, [_snap(st2, FR, {B: 0})])
	_check(res[0].size() == 1 and str(res[0][0]["cost"]).contains("trade"), "a fade across 0 shows and says they will no longer trade")
	_check(Notice.line(res[0][0], why, why).contains("fade"), "and names the fade as the reason")
	# the slow rule: 9 down to 4 over four summaries
	_set_regard(st2, B, FR, 4)
	var h: Array = [_snap(st2, FR, {B: 9}), _snap(st2, FR, {B: 8}), _snap(st2, FR, {B: 6}), _snap(st2, FR, {B: 5})]
	res = Notice.build(st2, FR, -1, h)
	_check(res[0].size() == 1, "falls adding up to 5 over four summaries show")
	# a threshold crossing by an event names its cost; a gain elsewhere is only counted
	var st3 := CState.copy(st2)
	_set_regard(st3, SP, FR, 20)
	_set_regard(st3, EN, FR, 12)
	_ev(st3, SP, FR, -6, "city_taken")
	res = Notice.build(st3, FR, -1, [_snap(st3, FR, {SP: 26, EN: 10})])
	var sp_row := {}
	for r in res[0]:
		if int(r["g"]) == SP:
			sp_row = r
	_check(not sp_row.is_empty() and str(sp_row["cost"]).contains("ally"), "26 to 20 crosses the alliance floor and says what it costs")
	_check(int(res[1]) == 1, "one faction rose and is only counted")
	# repute
	var st4 := CState.copy(st2)
	st4["events"] = [{"k": "repute", "f": FR, "d": -5, "why": "call_refused", "turn": 5}]
	st4["repute"][FR] = -5
	res = Notice.build(st4, FR, -1, [])
	_check(res[0].size() == 1 and int(res[0][0]["g"]) == -1 and Notice.line(res[0][0], why, why).contains("repute"), "a repute fall shows")
	_check(Notice.build(st, -1, -1, [])[0].is_empty(), "no seat (an AI faction) shows nothing")
	# the screen
	var five := [B, SP, EN, CData.faction_index("dutch"), CData.faction_index("itza")]
	var ss := CState.copy(st2)
	ss["events"] = []
	for g in five:
		_set_regard(ss, g, FR, -12)
		_ev(ss, g, FR, -4 - int(g) % 3, "trespass")
	for sz in SIZES:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		Tips.reset()
		cs = CampaignScreen.new()
		cs.open({"state": CState.copy(ss), "session": {"subs": [], "plans": {}, "seen": {}}}, "regard_notice_test")
		root.add_child(cs)
		await _frames(12)
		var tag := "%dx%d" % [sz.x, sz.y]
		var n: Control = cs.find_child("regard_notice", true, false)
		_check(n != null, "the notice is in the summary at %s" % tag)
		if n == null:
			cs.queue_free()
			await _frames(3)
			continue
		var rows := 0
		for c in n.get_children():
			if str(c.name).begins_with("regard_row_"):
				rows += 1
		_check(rows == 4 and n.find_child("regard_more", true, false) != null, "four lines and 'and 1 more' at %s" % tag)
		var r4 := cs.dialog_scroll.get_global_rect().grow(2.0)
		_check(r4.encloses(n.get_child(1).get_global_rect()) or sz.x < 500, "the first line is inside the dialog at %s" % tag)
		var wide: Rect2 = n.get_global_rect()
		_check(wide.end.x <= float(sz.x) + 1.0, "the notice does not run off the right edge at %s" % tag)
		_check(cs.find_child("regard_open_0", true, false).size.y >= 38.0, "thumb-sized Diplomacy button")
		_shot("notice_" + tag)
		cs.find_child("regard_more", true, false).pressed.emit()
		await _frames(6)
		n = cs.find_child("regard_notice", true, false)
		_check(n != null and n.find_child("regard_row_4", true, false) != null, "'and 1 more' shows the fifth line at %s" % tag)
		var first_text: String = (n.find_child("regard_text_0", true, false) as Label).text
		cs.find_child("regard_open_0", true, false).pressed.emit()
		await _frames(8)
		_check(cs.dialog_title.text == "Diplomacy", "the Diplomacy button opens the screen")
		var g0 := -1
		for g in five:
			if first_text.begins_with(CData.faction_name(g)):
				g0 = g
		_check(g0 >= 0 and cs.find_child("dip_detail_%s" % str(CData.FACTIONS[g0]["key"]), true, false) != null, "opened on that faction (%s), its log shown" % CData.faction_name(g0))
		_shot("diplomacy_" + tag)
		cs.find_child("dlg_Close", true, false).pressed.emit()
		await _frames(4)
		_check(not cs.dialog.visible, "Close closes (nothing else was waiting)")
		cs.queue_free()
		await _frames(3)
	# a fade-only seat: nothing in the screen
	root.content_scale_size = SIZES[0]
	Tips.reset()
	cs = CampaignScreen.new()
	cs.open({"state": CState.copy(st2), "session": {"subs": [], "plans": {}, "seen": {}}}, "regard_notice_test")
	root.add_child(cs)
	await _frames(12)
	_check(cs.find_child("regard_notice", true, false) == null or Notice.build(cs.ps, FR, -1, [])[0].is_empty() == false, "a quiet turn: no notice unless something fell")
	cs.queue_free()
	await _frames(3)
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	Tips.reset()
	quit(1 if failures > 0 else 0)
