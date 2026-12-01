extends SceneTree
## Sack or hold, chosen when the attack is confirmed (docs/design/ui.md "Sack or hold, chosen on the attack card (as built,
## 2026-11-25)"):  godot --path . --resolution 412x915 -s tests/sack_confirm_test.gd [-- --shots=DIR]   (also runs headless)
## The pending-battle card of a human Brethren assault on a port has Sack / Hold buttons preset to the default (Hold); the
## choice is the screen's own memory (sack_pick), no state key. A fought battle's victory dialog opens with it preselected
## (and the dialog's answer still decides), an auto-resolved one uses it without asking; the card is absent where the
## victory question would not be asked (a standing policy, a non-pirate). Exits 0 / 1.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const CSea := preload("res://campaign/csea.gd")
const Tips := preload("res://game/campaign/tips.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var failures := 0
var shots_dir := ""
const SIZES := [Vector2i(412, 915), Vector2i(1280, 720)]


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
	print("%s %s" % ["PASS" if c else "FAIL", what])
	if not c:
		failures += 1


func _shot(name: String) -> void:
	if shots_dir != "":
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots_dir, name])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _open(st: Dictionary) -> void:
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "sack_confirm_test")
	root.add_child(cs)
	await _frames(12)
	cs.close_dialog()


## A West state with the Brethren's army (id: its faction's index * 100000 + 1) attacking Cibao: [state, battle id, a winning outcome].
func _won(st0: Dictionary, _B: int) -> Array:
	var s := CState.copy(st0)
	var r := CData.region_index("santiago_caballeros")
	var a := CState.army(s, CData.faction_index("brethren") * 100000 + 1)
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
	return [s, int(b["id"]), oc]


func _main() -> void:
	CState.new_campaign("pack", 1, [], {}, [], "west")
	var B := CData.faction_index("brethren")
	Tips.in_tests = true
	Tips.mark("brief_brethren")
	var st0 := CState.new_campaign("brethren", 56954, [B], {}, [], "west")
	var r := CData.region_index("santiago_caballeros")
	for sz in SIZES:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		await _frames(2)
		var tag := "%dx%d" % [sz.x, sz.y]
		var w := _won(st0, B)
		var s: Dictionary = w[0]
		var bid: int = w[1]
		var oc: Dictionary = w[2]
		_check(not oc.is_empty(), "a winning outcome found (%s)" % tag)
		# The card: shown, preset to Hold, fits, picks recorded.
		await _open(CState.copy(s))
		cs.panels.show_battles()
		await _frames(6)
		var card: Control = cs.find_child("sack_card", true, false)
		_check(card != null, "the attack card has the Sack / Hold choice (%s)" % tag)
		if card == null:
			cs.queue_free()
			continue
		var sb: Button = cs.find_child("sack_btn", true, false)
		var hb: Button = cs.find_child("hold_btn", true, false)
		_check(hb.button_pressed and not sb.button_pressed, "preset to the present default: Hold")
		_check(int(cs.sack_pick.get(bid, 0)) == 2, "the view's memory holds Hold (2)")
		cs.dialog_scroll.scroll_vertical = 100000   # (the buttons are at the foot of the card)
		if cs._toast != null:
			cs._toast.queue_free()
			cs._toast = null
		await _frames(3)
		_shot("confirm_" + tag)
		var vp := Rect2(Vector2.ZERO, Vector2(sz)).grow(1.0)
		_check(vp.encloses(sb.get_global_rect()) and vp.encloses(hb.get_global_rect()), "both buttons on screen (%s)" % tag)
		sb.button_pressed = true
		await _frames(2)
		_check(sb.button_pressed and int(cs.sack_pick[bid]) == 1, "Sack picked: memory holds 1")
		# Fought battle: the victory question opens with Sack preselected, and its answer decides.
		cs.close_dialog()
		cs._apply_battle(bid, oc.duplicate())
		await _frames(6)
		_check(cs.find_child("sack_pre", true, false) != null, "the victory dialog says what was chosen")
		_check(cs.find_child("sack_preselected", true, false) != null and cs.find_child("sack_preselected", true, false).text == "Sack", "Sack is preselected there")
		if cs._toast != null:
			cs._toast.queue_free()
			cs._toast = null
		_shot("victory_" + tag)
		cs.find_child("sack_preselected", true, false).pressed.emit()
		await _frames(6)
		_check(CState.owner(cs.st, r) != B, "fought, Sack: the town stays its owner's")
		cs.queue_free()
		await _frames(3)
		# Auto-resolved with Sack and with Hold: no question, the choice applies.
		for v in [1, 2]:
			await _open(CState.copy(s))
			cs.sack_pick[bid] = v
			cs._apply_battle(bid, oc.duplicate(), true)
			await _frames(6)
			_check(cs.find_child("dlg_Sack", true, false) == null, "auto-resolve %s asks nothing (%s)" % ["Sack" if v == 1 else "Hold", tag])
			_check((CState.owner(cs.st, r) != B) == (v == 1), "auto-resolve %s: the town %s" % ["Sack" if v == 1 else "Hold", "stays" if v == 1 else "is theirs"])
			_check(not cs.sack_pick.has(bid), "the memory is cleared once applied")
			cs.queue_free()
			await _frames(3)
		# Auto-resolve with no card shown (the "always auto-resolve" setting skips it): asked as before.
		await _open(CState.copy(s))
		_check(int(cs.sack_pick.get(bid, 0)) == 2, "the card opened with the battle list: Hold is the memory already")
		cs.sack_pick.clear()
		cs._apply_battle(bid, oc.duplicate(), true)
		await _frames(6)
		_check(cs.find_child("dlg_Sack", true, false) != null and cs.find_child("sack_pre", true, false) == null, "auto-resolve with no choice made: the question as before")
		cs.queue_free()
		await _frames(3)
		# Where the victory question is not asked, the card is not shown.
		var s2 := CState.copy(s)
		s2["factions"][B]["sack_pol"] = 1
		await _open(s2)
		cs.panels.show_battles()
		await _frames(6)
		_check(cs.find_child("sack_card", true, false) == null, "a standing policy: no card")
		cs.queue_free()
		await _frames(3)
	Tips.reset()
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)
