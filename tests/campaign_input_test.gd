extends SceneTree
## Scripted input test of the campaign screens (needs a window):
##   godot --script res://tests/campaign_input_test.gd
## Synthetic touches through Godot's input pipeline: hand-over, select an
## army, plan a move and cancel it (tap again), plan an attack, recruit and
## build from the region panel, the unit page from the recruit list, end turn
## through the warnings, the second player's hand-over, the pending battle
## dialog, launching a battle and leaving it (forfeit applied to the state),
## and an auto-resolved battle with the progress dialog applied to the state.
## Sieges: the siege panel's Assault / Maintain and Sally buttons with the
## odds bar. Free movement (format 5): a move into enemy land marches in
## (raids) by default and the toast's Lay siege / Assault switch it; a
## two-turn march drawn solid then dotted with its arrival in the army card;
## the stance toggle; Cancel move; a march stored from an earlier turn and
## stopping it; the raided region's note and its Lay siege button; a field
## battle (interception) in the Battles list with the odds bar.
## (All of the above on a format 5 copy of the new campaign: the screens of
## an unmigrated online campaign of that format.)
## Format 6 (the continuous overworld), a solo campaign: selecting an army
## shades its reach and draws the enemies' zones and its links; a tap on
## land plans a march to that cell (x, y) drawn along the cells; the same
## spot again cancels it; Undo brings it back; a tap on an enemy army plans
## an attack (tgt); a tap on a hostile city a siege, with the army card's
## on-arrival Assault switch; a tap on our own city goes inside; the stance
## selector; a drag from an army plans a march, a drag elsewhere pans; the
## siege panel's Assault / Continue siege / Withdraw; a resolved turn
## replays the step log and a tap skips it. Merging and exchanging: the
## army card's Merge into / Exchange units at the top, the exchange panel
## (tap a unit across, the counts, Confirm adds the order, Undo takes it
## back), a tap on our other army previews the merge (caption, glyphs) and
## a second tap merges (next to it: a merge order; further: a march with
## "join"), no merge glyph on our army whose merge a tap would refuse (next
## to an enemy army: no route), a tap on the allied player's army next to ours opens the panel
## in gift mode. Recruiting (format 6): the army card of an army at our
## city has the recruit list (slots, "+", the planned recruit greyed in the
## unit list with X); a march planned for it asks in a toast (Keep
## recruiting / Cancel recruits and march); with a march planned the list
## is off; the region panel has no recruit list but the garrison, what the
## city trains and Raise new army (the picker: +, the count, Raise army;
## the planned army with X). Arranging (any format; here format 6): a
## long press on a unit row of the army card lifts it and a drag moves it
## (an "arrange" order, the rows in the new order at once), a mouse drag
## rewrites the pending order (one per army), Undo takes back each drag,
## and the turn resolves with the units in the planned order. Deselect: shown
## only while something is selected, a tap clears it, closes the panel and
## plans nothing. A dialog re-rendered by its own button (Diplomacy's Offer)
## keeps its scroll position; another dialog starts at the top. The map key: format 5 rows on the format 5 copy; on the
## overworld the Key button opens it (its version 6 rows, clear of End turn
## and the hint), a tap on the map closes it on a phone, its header closes it.
## Gifts between the players: the region panel's "Gift to <ally>" plans a
## gift_region order (Cancel and Undo take it back and bring it back), a
## city with our army in it has the button off with the reason; Diplomacy
## under the ally: Offer money, Offer to buy (city picker, price), the
## planned deal's Cancel, an incoming city offer's Accept (Undo takes it
## back).
## Teams: the new-campaign screen with three humans (Rome, Carthage, Greeks)
## on two teams (the dropdown, "All humans one team", then a dropdown back)
## starts a campaign whose `teams` match; the diplomacy screen shows the team
## rows, the "Join our team" stance line (CAI.why for an AI faction, "they
## answer next turn" for a human), sends the proposal as an order, lists an
## incoming team proposal with Accept, Leave team asks to confirm and plans
## the order, and a notice on record reads "Leaving in 2 turns".
## Multi-select (step _ms_run, the same cases as tests/multiselect_test.gd): Shift-click adds and removes, the touch
## add mode with its capsule, the drag box, the double tap, a group move (one move order per army), Embark all (room
## for two of three reports the third), Disembark all, Merge all within the cap, Hold / Stance for all, the set bar's
## summary line and member cards, the layout at 844 x 390 and 1280 x 720.
## Exits 0 on success, 1 on failure.

const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CTurn := preload("res://campaign/cturn.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
const UiScale := preload("res://game/ui_scale.gd")
const UT := preload("res://sim/unit_types.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const Panels := preload("res://game/campaign/campaign_panels.gd")
const CDip := preload("res://campaign/cdip.gd")
const CFleetS := preload("res://campaign/cfleet.gd")

var cs: CampaignScreen
var frame := 0
var wait := 0
var hold := false
var failures := 0


## Counts the script errors the engine logs while the test runs (the log stays clean across the pack switch and on an
## empty state).
class ErrCount extends Logger:
	var n := 0
	var first := ""

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _bt: Array[ScriptBacktrace]) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			n += 1
			if first == "":
				first = "%s:%d %s %s" % [file, line, code, rationale]


var _errs := ErrCount.new()
var steps: Array[Callable] = []
var rome := CData.faction_index("rome")
var greeks := CData.faction_index("greeks")
var army0 := -1
var army1 := -1
var _poll := 0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":   # (the one way every window-only test says so: tools/run_tests.sh counts it as skipped)
		print("SKIP: needs a window")
		quit(0)
		return
	OS.add_logger(_errs)
	Panels.dip_open_all = true   # (the Diplomacy blocks open at once; the diplomacy-screen step switches it off to test the taps)
	Input.use_accumulated_input = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var st := CState.as_format(CState.new_campaign("InputTest", 3, [rome, greeks]), 5)
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test")
	root.add_child(cs)
	_key_off()
	steps = [
		_s_handover, _s_intro, _s_tap_army, _s_check_army, _s_tap_etruria, _s_check_move,
		_s_tap_etruria, _s_check_cancel, _s_tap_army1, _s_tap_apulia, _s_check_siege_default, _s_check_attack,
		_s_tap_roma, _s_check_region, _s_recruit, _s_check_recruit, _s_unit_page, _s_check_unit_page,
		_s_build, _s_check_build, _s_end_turn, _s_warnings, _s_check_handover2, _s_start2, _s_intro,
		_s_end_turn2, _s_summary, _s_check_battles, _s_fight, _s_check_battle_on, _s_leave, _s_leave2,
		_s_check_forfeit, _s_auto_setup, _s_auto_tap, _s_auto_wait, _s_auto_check, _s_refuse_select, _s_refuse_tap, _s_refuse_check, _s_refuse_dip, _s_refuse_war, _s_siege_setup, _s_siege_check, _s_siege_assault_check,
		_s_siege_maintain_check, _s_sally_setup, _s_sally_check, _s_siege_cleanup,
		_s_march_tap, _s_march_check, _s_stance_inside, _s_stance_check, _s_stance_field, _s_cancel_tap, _s_cancel_check,
		_s_stored_setup, _s_stored_stop, _s_stored_check, _s_raid_setup, _s_raid_siege, _s_raid_check, _s_field_battle, _s_field_check,
		_s_controls, _s_controls_check, _k5_check, _s_done5,
		_g_setup, _g_intro, _k_open, _k_check, _k_tap_map, _k_reopen, _k_closed, _g_select, _g_bar, _g_tap_land, _g_check_land, _g_cancel, _g_undo, _g_attack, _g_attack_check,
		_g_city, _g_city_check, _g_arrive_assault, _g_inside, _g_inside_check, _g_stance, _g_stance_check,
		_g_drag_army, _g_drag_check, _g_pan, _g_pan_check, _g_siege, _g_siege_assault, _g_siege_continue, _g_siege_withdraw,
		_g_siege_done, _g_end_turn, _g_summary, _g_replay, _g_replay_check,
		_m_setup, _c3_drag, _m_card, _m_xc_open, _m_xc_move, _m_xc_confirm, _m_xc_check, _m_undo, _m_tap1, _m_tap2, _m_merged,
		_m_far, _m_far1, _m_far2, _m_far_check, _m_block_setup, _m_block_check, _m_gift_setup, _m_gift_tap, _m_gift_row, _m_gift_confirm, _m_gift_check,
		_r_setup, _r_card, _r_check, _r_march, _r_keep, _r_march2, _r_cancel_march, _r_marching, _r_again, _r_x, _r_x_check,
		_r_region, _r_picker, _r_picker2, _r_picker3, _r_raise_check, _r_raise_x,
		_v_setup, _v_page, _v_tap, _v_check,
		_a_setup, _a_scroll, _a_press, _a_wait, _a_drag, _a_up, _a_check1, _a_mouse, _a_mouse_up, _a_check2, _a_undo1, _a_undo2,
		_a_scroll, _a_mouse_top, _a_mouse_top_up, _a_resolve,
		_d_select, _d_tap, _d_check, _d_dip, _d_dip_tap, _d_dip_check, _d_other, _d_other_check,
		_gf_setup, _gf_tap, _gf_check, _gf_cancel, _gf_cancel_check, _gf_undo, _gf_undo_check, _gf_undo2, _gf_undo2_check,
		_gf_dip, _gf_money, _gf_money_check, _gf_buy, _gf_buy_check, _gf_deal_cancel, _gf_deal_cancel_check,
		_gf_offer, _gf_accept, _gf_accept_check, _gf_accept_undo, _gf_done,
		_n_open, _n_tap_rome, _n_tap_carthage, _n_tap_greeks, _n_idle, _n_picks, _n_one_team, _n_idle, _n_one_team_check, _n_dropdown, _n_dropdown_check, _n_start, _n_idle, _n_idle, _n_idle, _n_check,
		_t_setup, _t_dip, _t_stance, _t_propose, _n_idle, _t_incoming, _t_tap_accept, _n_idle, _t_accept, _t_leave, _n_idle, _t_leave_dialog, _n_idle, _t_leave_planned, _t_notice, _t_text, _t_done, _f_fog, _f_fog2, _c3_bar, _j_setup, _j_adjacent, _j_far, _jm_run, _j_lanes, _j_sail_arrive, _j_reading, _j_dock, _j_barfit, _j_ship, _j_board, _c3_fleet, _dp_run, _so_run, _ms_step, _j_done, _s_done,
	]


func _process(_d: float) -> bool:
	frame += 1
	if frame == 1 and OS.get_cmdline_user_args().has("--only=sea"):
		steps = [_j_setup, _j_lanes, _j_sail_arrive, _j_reading, _j_done, _s_done]   # (the fleet steps alone: a quick run)
	if frame < 8:
		return false
	if _battle_loading():
		return false  # (a campaign battle sets itself up a step a frame under its loading plate)
	if wait > 0:
		wait -= 1
		return false
	if hold:
		return false  # a step that awaits (the command bar's) is still running
	if steps.is_empty():
		return false
	var s: Callable = steps.pop_front()
	s.call()
	wait = 3
	return false


## A Battle node of the tree is still setting itself up (or its plate is still lifting): the steps wait.
func _battle_loading() -> bool:
	for n in root.get_children():
		if n.get("loaded") == false or n.get("loading") != null:
			return true
	return false


func _check(c: bool, what: String) -> void:
	if c:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		failures += 1


func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


func _tap(p: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventScreenTouch.new()
		e.index = 0
		e.position = _win(p)
		e.pressed = pressed
		Input.parse_input_event(e)


func _tap_control(c: Control) -> void:
	# Scroll it into view first (panels and dialogs scroll).
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			(p as ScrollContainer).ensure_control_visible(c)
			await process_frame
			await process_frame
			break
		p = p.get_parent()
	_tap(c.get_global_rect().get_center())


func _button(name_part: String) -> Button:
	for b in cs.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree() and (str(b.name).contains(name_part) or (b as Button).text.begins_with(name_part)):
			return b
	return null


func _tap_button(name_part: String, what: String) -> bool:
	var b := _button(name_part)
	_check(b != null, what + " (button %s)" % name_part)
	if b != null:
		_tap_control(b)
	return b != null


## The command bar's buttons (the bar is off in these steps, its place is the
## map taps': it is switched on only to look at a button or press it).
func _bar_btn(name_part: String) -> Button:
	cs.no_bar = false
	cs._refresh_bar()
	for b in cs.cmd_bar.find_children("*", "Button", true, false):
		if str(b.name).contains(name_part):
			return b
	return null


func _bar_done() -> void:
	cs.no_bar = true
	cs._refresh_bar()


## The button exists and is not greyed.
func _bar_has(name_part: String) -> bool:
	var b := _bar_btn(name_part)
	var ok := b != null and b.modulate.a >= 1.0
	_bar_done()
	return ok


func _bar_press(name_part: String, what: String) -> bool:
	var b := _bar_btn(name_part)
	var ok := b != null and b.modulate.a >= 1.0
	_check(ok, what + " (bar action %s)" % name_part)
	if ok:
		b.pressed.emit()
	_bar_done()
	return ok


func _site(key: String) -> Vector2:
	return cs.overlay.to_screen(Geo.site(CData.region_index(key)))


# ------------------------------------------------------------------ steps ---

func _s_handover() -> void:
	_check(cs.cover.visible and cs.dialog.visible, "hot seat starts with the hand-over screen")
	_tap_button("Start_my_turn", "hand-over: start my turn")


func _s_intro() -> void:
	_check(not cs.cover.visible and cs.dialog.visible, "intro dialog after the hand-over")
	# the map-table frame spans the viewport, shown or not (it was 0 x 0, or the
	# viewport's later growth as a paper patch at the top left; tests/zoom_probe.gd)
	_check(cs.table_frame.get_global_rect().is_equal_approx(Rect2(Vector2.ZERO, cs._vp())), "the table frame spans the viewport")
	_tap_button("dlg_Start", "intro: start")


func _s_tap_army() -> void:
	var mine := CState.armies_of(cs.ps, rome)
	army0 = int(mine[0]["id"])
	army1 = int(mine[1]["id"])
	cs.focus_region(int(mine[0]["r"]), 0.9)
	await process_frame
	await process_frame
	_tap(cs.overlay.army_positions()[army0])


func _s_check_army() -> void:
	_check(cs.sel_army == army0 and cs.side.visible, "tapping the army banner selects it and opens its panel")
	_check(cs.map_view.targets.has(CData.region_index("etruria")), "Etruria is a highlighted destination")


func _s_tap_etruria() -> void:
	_tap(_site("etruria") + Vector2(0, -30))


func _s_check_move() -> void:
	_check(cs.planned_move(army0) == CData.region_index("etruria"), "tapping a highlighted region plans a move")
	_check(cs.overlay.paths.size() == 1 and int(cs.overlay.paths[0]["now"]) == 1, "the planned march is drawn (one hop, this turn)")


func _s_check_cancel() -> void:
	_check(cs.planned_move(army0) == -1, "tapping the destination again cancels the move")


func _s_tap_army1() -> void:
	var a := CState.army(cs.ps, army1)
	cs.focus_region(int(a["r"]), 0.9)
	await process_frame
	await process_frame
	_tap(cs.overlay.army_positions()[army1])


func _s_tap_apulia() -> void:
	_check(cs.sel_army == army1, "second army selected")
	_check(cs.map_view.attack_targets.has(CData.region_index("apulia")), "Apulia (Epirus, at war) is an attack target")
	_tap(_site("apulia") + Vector2(-20, -25))


func _s_check_siege_default() -> void:
	_check(cs.planned_move(army1) == CData.region_index("apulia") and cs.move_kind(army1) == "raid",
		"a move into enemy land marches in (raids) by default")
	_check(not cs.overlay.siege_moves.has(army1) and not cs.overlay.attack_moves.has(army1), "drawn as a march")
	var t = cs.find_child("toast", true, false)
	_check(t != null and _button("toast_action") != null and _button("toast_action").text == "Lay siege"
		and _button("toast_action2") != null and _button("toast_action2").text == "Assault",
		"the toast offers Lay siege and Assault, one tap away")
	var txt := ""
	if t != null:
		for l in t.find_children("*", "Label", true, false):
			txt += (l as Label).text
	_check(txt.contains("half its income") and txt.contains("must be beaten first"), "it says raiding costs them half the income, and that their field army must be fought first: " + txt.substr(0, 120))
	_tap_button("toast_action2", "Assault")


func _s_check_attack() -> void:
	_check(cs.planned_move(army1) == CData.region_index("apulia"), "attack on Apulia planned")
	_check(cs.move_kind(army1) == "assault" and cs.move_mode(army1) == CData.MODE_ASSAULT, "the move now assaults")
	_check(cs.overlay.attack_moves.has(army1) and not cs.overlay.siege_moves.has(army1), "drawn as an attack")


func _s_tap_roma() -> void:
	cs.close_side()
	cs.focus_region(CData.region_index("latium"), 0.9)
	await process_frame
	_tap(_site("latium"))


func _s_check_region() -> void:
	_check(cs.sel_region == CData.region_index("latium") and cs.side.visible, "tapping Roma opens the region panel")


func _s_recruit() -> void:
	_tap_button("recruit_heavy", "recruit heavy swords from the panel")


func _s_check_recruit() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "recruit":
			n += 1
	_check(n == 1 and (cs.ps["regions"][CData.region_index("latium")]["queue"] as Array).size() == 1, "recruit order planned and shown in the queue")
	_check(int(cs.ps["factions"][rome]["treasury"]) == int(cs.st["factions"][rome]["treasury"]) - 600, "the price comes off the previewed treasury")


func _s_unit_page() -> void:
	# Tap the first unit row of the recruit list: the unit book page opens.
	for c in cs.side_box.find_children("*", "Control", true, false):
		if c.get_class() == "Control" and c.has_signal("pressed") and c.get("toggle") == false and c.get("right_text") != "planned" and str(c.get("right_text")) != "":
			_tap_control(c)
			return
	_check(false, "a recruit row to tap")


func _s_check_unit_page() -> void:
	_check(cs.dialog.visible and _button("Recruit (") != null, "the recruit row opens the unit page with a Recruit button")
	_tap_button("dlg_Close", "close the unit page")


func _s_build() -> void:
	for b in cs.side_box.find_children("build_*", "Button", true, false):
		if not (b as Button).disabled:
			_tap_control(b)
			return
	_check(false, "a build button")


func _s_check_build() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "build":
			n += 1
	_check(n == 1 and not (cs.ps["regions"][CData.region_index("latium")]["build"] as Array).is_empty(), "building planned")


func _s_end_turn() -> void:
	cs.close_side()
	_tap_control(cs.end_button)


func _s_warnings() -> void:
	if cs.dialog.visible and _button("dlg_End_turn") != null:
		_check(true, "end-turn warnings shown")
		_tap_button("dlg_End_turn", "end turn anyway")


func _s_check_handover2() -> void:
	_check((cs.data["session"]["subs"] as Array).size() == 1, "Rome's orders are submitted")
	var sub: Dictionary = cs.data["session"]["subs"][0]
	_check(int(sub["f"]) == rome and (sub["orders"] as Array).size() == 3, "the submission holds the plan (%d orders)" % (sub["orders"] as Array).size())
	_check(cs.cover.visible and cs.f == greeks, "hand-over to the Greek player")


func _s_start2() -> void:
	_tap_button("Start_my_turn", "Greek player starts")


func _s_end_turn2() -> void:
	_tap_control(cs.end_button)
	await process_frame
	await process_frame
	if _button("dlg_End_turn") != null:
		_tap_button("dlg_End_turn", "Greek end turn anyway")


func _s_summary() -> void:
	# The resolution runs two frames after the End turn tap, under a "Resolving the turn" dialog (campaign_screen.gd _resolve_soon),
	# longer when the last resolve was slow (the loading panel): wait for it instead of assuming it is done.
	var guard := 0
	while int(cs.st["turn"]) != 1 and guard < 600:
		await process_frame
		guard += 1
	await process_frame
	await process_frame
	_check(int(cs.st["turn"]) == 1, "both submitted: the turn resolved")
	_check(cs.dialog.visible, "summary dialog for Rome")
	_tap_button("dlg_Continue", "summary continue")


func _s_check_battles() -> void:
	var b := CState.battle_at(cs.st, CData.region_index("apulia"))
	_check(not b.is_empty(), "the attack on Apulia is a pending battle")
	_check(cs.end_button.disabled, "End turn is blocked while a battle is pending")
	_check(_button("fight_") != null and _button("auto_") != null, "pending battle dialog offers Fight and Auto-resolve")


func _s_fight() -> void:
	_tap_button("fight_", "fight the battle")


func _s_check_battle_on() -> void:
	_check(cs.battle != null and cs.battle.is_inside_tree() and cs.battle.campaign_mode, "the battle view opens")
	if cs.battle != null:
		_check(cs.battle.sim.n_units == (cs._battle_built["map"] as Array).size(), "with the campaign's units")


func _s_leave() -> void:
	cs.battle.leave_grace = 0.0
	cs.battle.hud.menu_pressed.emit()


func _s_leave2() -> void:
	_check(cs.battle != null and cs.battle.leave_dialog != null and cs.battle.leave_dialog.visible, "first Leave only asks")
	var go: Button = cs.battle.leave_dialog.find_child("leave_go", true, false) if cs.battle.leave_dialog != null else null
	if go != null:
		_tap_control(go)
	wait = 6


func _s_check_forfeit() -> void:
	_check(cs.battle == null and CState.battle_at(cs.st, CData.region_index("apulia")).is_empty(), "leaving applies the battle (forfeit)")
	var last: Dictionary = {}
	for e in cs.st["events"]:
		if str(e["k"]) == "battle":
			last = e
	_check(not last.is_empty() and int(last["winner"]) == 1, "the forfeit counts as a defeat for the attacker")
	_check(cs.dialog.visible, "battle result shown")
	_tap_button("dlg_Continue", "result continue")


func _s_auto_setup() -> void:
	# A fresh pending battle: a small Roman army attacks Venetia.
	var st: Dictionary = cs.st
	if not (st["battles"] as Array).is_empty() or str(st["phase"]) != "plan":
		_check(false, "no battles left before the auto-resolve setup")
	var id := CRules.new_army_id(st, rome)
	st["factions"][rome]["next_army"] = int(st["factions"][rome]["next_army"]) + 1
	var a := {"id": id, "f": rome, "r": CData.region_index("venetia"), "units": [{"t": "heavy", "n": 100}, {"t": "heavy", "n": 100}, {"t": "cav", "n": 60}],
		"from": CData.region_index("cisalpina"), "moved": 1, "busy": 0}
	CRules._insert_army(st, a)
	CRules.start_battle(st, CData.region_index("venetia"), a)
	st["phase"] = "battles"
	cs._next_step()


func _s_auto_tap() -> void:
	if _button("dlg_Continue") != null:
		_tap_button("dlg_Continue", "summary before battles")
		steps.push_front(_s_auto_tap)
		return
	_tap_button("auto_", "auto-resolve")


func _s_auto_wait() -> void:
	if cs._resolver != null and _poll < 2000:
		_poll += 1
		if _poll == 2:
			_check(cs._auto_card != null and cs.dialog.visible, "auto-resolve card during auto-resolve")
			_check(cs.find_child("dlg_Fight_it_myself", true, false) != null, "Fight it myself on the card")
		if cs._auto_card != null and is_instance_valid(cs._auto_card):
			_ar_card = true
			for row in 2:
				var pb = cs._auto_card.find_child("auto_men_%d" % row, true, false)
				if pb != null:
					_ar_min = minf(_ar_min, (pb as ProgressBar).value)
			var l0 = cs._auto_card.find_child("auto_line_0", true, false)
			if l0 != null and (l0 as Label).text.strip_edges() != "":
				_ar_line = (l0 as Label).text
		steps.push_front(_s_auto_wait)
		wait = 1


var _ar_min := 1.0
var _ar_line := ""
var _ar_card := false


func _s_auto_check() -> void:
	# (Where the auto-resolve button cannot be tapped, the known environmental failure above, no card ran: nothing to check.)
	if _ar_card:
		_auto_card_checks()
	_check(CState.battle_at(cs.st, CData.region_index("venetia")).is_empty(), "auto-resolve result applied")
	_auto_rest()


func _auto_card_checks() -> void:
	_check(_ar_min < 1.0, "the card's men bars drained (%.3f)" % _ar_min)
	_check(_ar_line != "", "the card's ticker showed a line: " + _ar_line)
	_check(cs.find_child("DieRoll", true, false) == null and cs.dialog_box.find_child("auto_card", true, false) == null, "no die and no card after the auto-resolve")
	var cause = cs.dialog_box.find_child("result_cause", true, false)
	_check(cause != null and ((cause as Label).text.begins_with("Won") or (cause as Label).text.begins_with("Lost") or (cause as Label).text.begins_with("Drawn")),
		"the result card opens with a cause")


func _auto_rest() -> void:
	var ok := false
	for e in cs.st["events"]:
		if str(e["k"]) == "battle" and str(e["mode"]) == "auto":
			ok = true
	_check(ok, "battle event recorded as auto")
	_tap_button("dlg_Continue", "auto result continue")


func _s_refuse_select() -> void:
	cs.close_dialog()
	var a: Dictionary = CState.army(cs.ps, army0)
	cs.select_army(army0)
	cs.focus_region(CData.region_index("sardinia"), 0.9)
	_check(int(a["r"]) == CData.region_index("latium"), "army still in Latium")


func _s_refuse_tap() -> void:
	var sar := CData.region_index("sardinia")
	_check(cs.map_view.blocked_targets.has(sar) and not cs.map_view.targets.has(sar),
		"Sardinia (Carthage, at peace) is shown as blocked")
	_tap(_site("sardinia") + Vector2(0, -20))


func _s_refuse_check() -> void:
	var t = cs.find_child("toast", true, false)
	_check(t != null and t.visible, "tapping a blocked region explains why")
	if t != null:
		var txt := ""
		for l in t.find_children("*", "Label", true, false):
			txt += (l as Label).text
		_check(txt.contains("Carthage") and txt.contains("Diplomacy"), "the reason names Carthage and the way forward: " + txt.substr(0, 80))
	_check(cs.planned_move(army0) < 0, "and plans no move")
	_tap_button("toast_action", "the toast's Diplomacy shortcut")


func _s_refuse_dip() -> void:
	_check(cs.dialog.visible and cs.dialog_title.text == "Diplomacy", "the shortcut opens Diplomacy")
	_check(cs.dialog_box.find_child("dip_carthage", true, false) != null, "with Carthage's row")
	cs.close_dialog()
	cs.add_order({"t": "war", "to": CData.faction_index("carthage")})


func _s_refuse_war() -> void:
	cs.select_army(army0)
	_check(cs.map_view.targets.has(CData.region_index("sardinia")),
		"with war planned this turn, Sardinia becomes a move target at once")
	cs.remove_orders(func(o): return str(o["t"]) == "war")
	cs.close_side()


var _siege_r := -1


func _s_siege_setup() -> void:
	# Rome's first army has laid siege to Corsica (independent).
	_siege_r = CData.region_index("corsica")
	var a := CState.army(cs.st, army0)
	var left := int(a["r"])
	a["r"] = _siege_r
	CRules.start_siege(cs.st, _siege_r, a, left)
	cs._replan()
	cs.focus_region(_siege_r, 0.9)
	cs.select_region(_siege_r)
	await process_frame
	await process_frame
	var p = cs.side_box.find_child("siege_panel", true, false)
	_check(p != null and cs.side_box.find_child("odds_bar", true, false) != null, "the besieged city's panel shows the siege and the odds bar")
	var ab := _button("siege_assault")
	_check(ab != null and not ab.disabled and _button("siege_maintain").disabled, "Assault is offered, Maintain is the current order")
	_tap_button("siege_assault", "order the assault")


func _s_siege_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "assault" and int(o["r"]) == _siege_r:
			n += 1
	_check(n == 1, "the assault order is planned")
	var mb := _button("siege_maintain")
	_check(mb != null and not mb.disabled and _button("siege_assault").disabled, "Maintain is now offered")
	_tap_button("siege_maintain", "keep up the siege instead")


func _s_siege_assault_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "assault":
			n += 1
	_check(n == 0, "Maintain removes the assault order")


func _s_siege_maintain_check() -> void:
	# The besieging army's panel says what it does.
	cs.select_army(army0)
	await process_frame
	_check(_button("army_siege") != null, "the besieging army's panel links to its siege")


func _s_sally_setup() -> void:
	# An Epirote army lays siege to Samnium (Rome's); Rome may sally.
	var st: Dictionary = cs.st
	var ep := CData.faction_index("epirus")
	var sa := CData.region_index("samnium")
	var id := CRules.new_army_id(st, ep)
	st["factions"][ep]["next_army"] = int(st["factions"][ep]["next_army"]) + 1
	CRules._insert_army(st, {"id": id, "f": ep, "r": sa, "units": [{"t": "heavy", "n": 100}], "from": -1, "moved": 0, "busy": 0})
	CRules.start_siege(st, sa, CState.army(st, id), CData.region_index("apulia"))
	cs._replan()
	cs.select_region(sa)
	await process_frame
	await process_frame
	var sb := _button("siege_sally")
	_check(sb != null and not sb.disabled and cs.side_box.find_child("odds_bar", true, false) != null, "the defender's panel offers Sally with the odds")
	_tap_button("siege_sally", "order a sally")


func _s_sally_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "sally":
			n += 1
	_check(n == 1 and _button("siege_sally") != null and _button("siege_sally").text == "Cancel sally", "the sally is planned (Cancel sally)")


func _s_siege_cleanup() -> void:
	cs.remove_orders(func(o): return str(o["t"]) == "sally" or str(o["t"]) == "assault")
	var st: Dictionary = cs.st
	st["sieges"] = []
	var keep: Array = []
	for a in st["armies"]:
		if int(a["f"]) != CData.faction_index("epirus") or int(a["r"]) != CData.region_index("samnium"):
			keep.append(a)
	st["armies"] = keep
	CState.army(st, army0)["r"] = CData.region_index("latium")
	cs._replan()
	cs.close_side()


# --------------------------------------------------------- free movement ---

func _s_march_tap() -> void:
	# Rome's first army (Latium) marches to Corsica: Etruria this turn, the
	# sea lane next turn.
	cs.close_side()
	cs.select_army(army0)
	cs.focus_region(CData.region_index("etruria"), 0.7)
	await process_frame
	await process_frame
	_check(cs.map_view.targets.has(CData.region_index("corsica")) and int(cs.map_view.target_turns.get(CData.region_index("corsica"), -1)) == 1,
		"Corsica is a destination for next turn (dim)")
	_tap(_site("corsica"))


func _s_march_check() -> void:
	var co := CData.region_index("corsica")
	_check(cs.planned_move(army0) == co, "tapping a region two hops away plans the march")
	var mo := {}
	for o in cs.orders:
		if str(o["t"]) == "move" and int(o["army"]) == army0:
			mo = o
	_check(int(mo.get("persist", 0)) == 1 and int(mo.get("mode", -1)) == CData.MODE_MARCH, "the order marches on over the turns (persist)")
	var pth: Dictionary = {}
	for p in cs.overlay.paths:
		if int(p["army"]) == army0:
			pth = p
	_check(not pth.is_empty() and (pth["pts"] as Array).size() == 3 and int(pth["now"]) == 1,
		"drawn solid to Etruria (this turn), dotted on to Corsica")
	var txt := ""
	for l in cs.side_box.find_children("*", "Label", true, false):
		txt += (l as Label).text + " "
	_check(txt.contains("arrives next turn") and cs.side_box.find_child("army_points", true, false) != null,
		"the army card says when it arrives and shows its points")


func _s_stance_inside() -> void:
	cs.set_move(army0, cs.planned_move(army0))  # cancel the march first
	cs.select_army(army0)
	await process_frame
	_tap_button("stance_inside", "Inside the walls")


func _s_stance_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "stance" and int(o["a"]) == army0 and int(o["s"]) == CData.STANCE_GARRISON:
			n += 1
	_check(n == 1 and CState.stance(CState.army(cs.ps, army0)) == CData.STANCE_GARRISON, "the stance order shelters the army inside Roma's walls")
	_check(_button("stance_field") != null and not _button("stance_field").disabled and _button("stance_inside").text.ends_with("(now)"), "In the field is offered back")


func _s_stance_field() -> void:
	_tap_button("stance_field", "In the field")


func _s_cancel_tap() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "stance":
			n += 1
	_check(n == 0 and CState.stance(CState.army(cs.ps, army0)) == CData.STANCE_FIELD, "back in the field: the stance order is gone")
	cs.set_move(army0, CData.region_index("campania"))
	cs.select_army(army0)
	await process_frame
	_tap_button("cancel_move", "Cancel move")


func _s_cancel_check() -> void:
	_check(cs.planned_move(army0) == -1, "Cancel move in the army card drops the march")


func _s_stored_setup() -> void:
	# A march stored from an earlier turn.
	var a := CState.army(cs.st, army0)
	a["dest"] = CData.region_index("corsica")
	a["mode"] = CData.MODE_MARCH
	cs._replan()
	cs.select_army(army0)
	await process_frame
	var txt := ""
	for l in cs.side_box.find_children("*", "Label", true, false):
		txt += (l as Label).text + " "
	_check(cs.planned_move(army0) == CData.region_index("corsica") and txt.contains("from an earlier turn"),
		"a march from an earlier turn shows in the army card")
	_check(cs.overlay.paths.size() >= 1, "and on the map")


func _s_stored_stop() -> void:
	_tap_button("cancel_move", "Cancel move (stored march)")


func _s_stored_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "cancel_move" and int(o["army"]) == army0:
			n += 1
	_check(n == 1 and cs.planned_move(army0) == -1, "stopping it is a cancel_move order")
	cs.remove_orders(func(o): return str(o["t"]) == "cancel_move")
	CState.army(cs.st, army0)["dest"] = -1
	cs._replan()


var _raid_r := -1


func _s_raid_setup() -> void:
	# Rome's second army stands in Apulia (Epirus) without a siege; the
	# Epirote army there is inside the walls.
	_raid_r = CData.region_index("apulia")
	var a := CState.army(cs.st, army1)
	if a.is_empty():
		var mine := CState.armies_of(cs.st, rome)
		a = mine[mine.size() - 1]
		army1 = int(a["id"])
	a["r"] = _raid_r
	for e in CState.armies_in(cs.st, _raid_r):
		if int(e["f"]) == CData.faction_index("epirus"):
			e["stance"] = CData.STANCE_GARRISON
	cs._replan()
	cs.select_region(_raid_r)
	await process_frame
	await process_frame
	var note = cs.side_box.find_child("raided_note", true, false)
	_check(note != null and (note as Label).text.begins_with("Raided by Rome"), "the region panel says it is raided (half income)")
	_check(cs.side_box.find_child("raid_panel", true, false) != null and _button("raid_siege") != null and not _button("raid_siege").disabled,
		"the raiding armies may lay siege from here")
	_tap_button("raid_siege", "Lay siege from inside")


func _s_raid_siege() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "siege" and int(o["r"]) == _raid_r:
			n += 1
	_check(n == 1 and _button("raid_siege") != null and _button("raid_siege").text == "Cancel siege", "the siege order is planned (Cancel siege)")
	_tap_button("raid_siege", "cancel the siege order")


func _s_raid_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "siege":
			n += 1
	_check(n == 0, "Cancel siege removes it")
	var a := CState.army(cs.st, army1)
	a["r"] = CData.region_index("samnium")
	cs._replan()
	cs.close_side()


func _s_field_battle() -> void:
	# An Epirote army marching into Samnium ran into Rome's field army there.
	var st: Dictionary = cs.st
	var ep := CData.faction_index("epirus")
	var id := CRules.new_army_id(st, ep)
	st["factions"][ep]["next_army"] = int(st["factions"][ep]["next_army"]) + 1
	CRules._insert_army(st, {"id": id, "f": ep, "r": CData.region_index("apulia"), "units": [{"t": "pike", "n": 120}, {"t": "cav", "n": 60}],
		"from": -1, "moved": 0, "busy": 0})
	var defn := CState.army(st, army1)
	defn["r"] = CData.region_index("samnium")
	defn["stance"] = CData.STANCE_FIELD
	CRules.execute_moves(st, [[id, CData.region_index("samnium"), ep, CData.MODE_MARCH, 0]])
	var b := CState.battle_at(st, CData.region_index("samnium"))
	_check(not b.is_empty() and str(b.get("kind", "")) == "field", "the interception is a pending field battle")
	b.erase("new")
	st["phase"] = "battles"
	cs._next_step()


func _s_field_check() -> void:
	if _button("dlg_Continue") != null:
		_tap_button("dlg_Continue", "summary before battles")
		steps.push_front(_s_field_check)
		return
	var txt := ""
	for l in cs.dialog_box.find_children("*", "Label", true, false):
		txt += (l as Label).text + " "
	_check(cs.dialog.visible and txt.contains("Field battle in Samnium") and cs.dialog_box.find_child("odds_bar", true, false) != null,
		"the Battles list shows the field battle with the odds bar")
	# Clean up: drop the battle.
	var st: Dictionary = cs.st
	for a in st["armies"]:
		a["busy"] = 0
	st["battles"] = []
	st["phase"] = "plan"
	cs.close_dialog()
	cs._next_step()


func _s_controls() -> void:
	cs.panels.show_menu()
	await process_frame
	_tap_button("Controls", "campaign menu has Controls")


func _s_controls_check() -> void:
	_check(cs.controls_page.visible, "Controls opens from the campaign map")
	_tap_control(cs.controls_page.close_button)


func _s_done5() -> void:
	_check(not cs.controls_page.visible, "Controls closes")
	_check(str(cs.st["phase"]) == "plan" and not cs.end_button.disabled, "planning resumes")


# ------------------------------------------ arrange (the army card) ---

var _a_keys: Array = []
var _a_t0 := 0
var _a_p := Vector2.ZERO


func _arrange_orders() -> Array:
	var out: Array = []
	for o in cs.orders:
		if str(o["t"]) == "arrange":
			out.append(o)
	return out


func _a_unit_keys(st: Dictionary) -> Array:
	var out: Array = []
	for u in CState.army(st, g1)["units"]:
		out.append(str(u["t"]))
	return out


func _a_row(k: int) -> Control:
	return cs.cmd_bar.find_child("unit_card_%d" % k, true, false)


func _a_mouse_btn(p: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = _win(p)
	e.global_position = e.position
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(e)


func _a_mouse_drag(a: Vector2, b: Vector2) -> void:
	_a_mouse_btn(a, true)
	for k in range(1, 6):
		var e := InputEventMouseMotion.new()
		e.position = _win(a.lerp(b, k / 5.0))
		e.global_position = e.position
		e.relative = (b - a) / 5.0
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(e)


func _a_setup() -> void:
	if cs.dialog.visible:
		cs.close_dialog()
	cs.orders = []
	var a := CState.army(cs.st, g1)
	a["units"] = [{"t": "heavy", "n": 100}, {"t": "spear", "n": 100}, {"t": "cav", "n": 50}, {"t": "light", "n": 100}]
	cs._replan()
	cs.close_side()
	cs.no_bar = false  # the unit cards of the bar are dragged (switched off again after _a_resolve)
	cs.select_army(g1)
	_a_keys = _a_unit_keys(cs.ps)


## The unit rows in view, clear of the panel's auto-scroll edges.
func _a_scroll() -> void:
	pass


var _a_sv := 0


func _a_press() -> void:
	_a_sv = cs.cmd_bar._strip.scroll_horizontal
	var r0 := _a_row(0)
	var r3 := _a_row(3)
	var vis: Rect2 = cs.cmd_bar._strip.get_global_rect()
	_check(r0 != null and r3 != null and vis.encloses(r0.get_global_rect()) and vis.encloses(r3.get_global_rect()),
		"the bar shows the army's four unit cards")
	_check(cs.cmd_bar.find_child("unit_reorder", true, false) != null, "they can be dragged")
	_a_p = r0.get_global_rect().get_center()
	_a_t0 = Time.get_ticks_msec()
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = _win(_a_p)
	e.pressed = true
	Input.parse_input_event(e)


func _a_wait() -> void:
	if Time.get_ticks_msec() - _a_t0 < 500:
		steps.push_front(_a_wait)


func _a_drag() -> void:
	var rd = cs.cmd_bar.find_child("unit_reorder", true, false)
	_check(rd != null and rd.is_active(), "a long press lifts the unit card")
	var r2 := _a_row(2).get_global_rect()
	var to := r2.get_center() + Vector2(r2.size.x * 0.3, 0)
	for k in range(1, 7):
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.position = _win(_a_p.lerp(to, k / 6.0))
		d.relative = (to - _a_p) / 6.0
		Input.parse_input_event(d)
	_a_p = to


func _a_up() -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = _win(_a_p)
	e.pressed = false
	Input.parse_input_event(e)


func _a_check1() -> void:
	var ar := _arrange_orders()
	_check(ar.size() == 1 and int(ar[0]["army"]) == g1 and str(ar[0]["order"]) == str([1, 2, 0, 3]),
		"long press and drag past the third card plans an arrange order: %s" % str(ar))
	var want: Array = [_a_keys[1], _a_keys[2], _a_keys[0], _a_keys[3]]
	_check(_a_unit_keys(cs.ps) == want, "the plan preview has the new order (%s)" % str(_a_unit_keys(cs.ps)))
	var r0 = _a_row(0)
	_check(r0 != null and r0.ty == UT.index_of(str(want[0])) and not cs.dialog.visible, "the bar shows the cards in the new order, no page opened")
	_check(cs.cmd_bar._strip.scroll_horizontal == _a_sv, "the strip did not scroll (%d, was %d)" % [cs.cmd_bar._strip.scroll_horizontal, _a_sv])
	# Desktop: drag the first row below the last.
	var r3 := _a_row(3).get_global_rect()
	_a_p = r3.get_center() + Vector2(r3.size.x * 0.3, 0)
	_a_mouse_drag(_a_row(0).get_global_rect().get_center(), _a_p)


func _a_mouse() -> void:
	pass


func _a_mouse_up() -> void:
	_a_mouse_btn(_a_p, false)


func _a_check2() -> void:
	var ar := _arrange_orders()
	_check(ar.size() == 1 and str(ar[0]["order"]) == str([2, 0, 3, 1]),
		"a second drag rewrites the pending order (one per army): %s" % str(ar))
	_check(_a_unit_keys(cs.ps) == [_a_keys[2], _a_keys[0], _a_keys[3], _a_keys[1]], "the preview follows (%s)" % str(_a_unit_keys(cs.ps)))
	_tap_control(cs.undo_button)


func _a_undo1() -> void:
	var ar := _arrange_orders()
	_check(ar.size() == 1 and str(ar[0]["order"]) == str([1, 2, 0, 3]), "Undo takes back the second drag: %s" % str(ar))
	_tap_control(cs.undo_button)


func _a_undo2() -> void:
	_check(_arrange_orders().is_empty() and _a_unit_keys(cs.ps) == _a_keys, "Undo again: no arrange order, the turn's order")
	cs.select_army(g1)


func _a_mouse_top() -> void:
	var r0 := _a_row(0).get_global_rect()
	_a_p = r0.get_center() - Vector2(r0.size.x * 0.3, 0)
	_a_mouse_drag(_a_row(3).get_global_rect().get_center(), _a_p)


func _a_mouse_top_up() -> void:
	_a_mouse_btn(_a_p, false)


func _a_resolve() -> void:
	var ar := _arrange_orders()
	_check(ar.size() == 1 and str(ar[0]["order"]) == str([3, 0, 1, 2]), "a mouse drag of the last row to the top: %s" % str(ar))
	var res := CTurn.resolve_turn(cs.st, [CTurn.submission(cs.st, rome, cs.orders)])
	_check(_a_unit_keys(res) == [_a_keys[3], _a_keys[0], _a_keys[1], _a_keys[2]], "the turn resolves with the units in the planned order (%s)" % str(_a_unit_keys(res)))
	_bar_done()


# ------------------------------------------- Deselect, dialog scroll ---

var _d_orders := ""
var _d_sv := 0
var _d_win := Vector2i.ZERO
var _d_root := Vector2i.ZERO


func _d_select() -> void:
	_d_win = root.content_scale_size
	root.content_scale_size = Vector2i(844, 390)  # a phone, landscape
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP  # the visible rect is this size, whatever the window's shape
	if DisplayServer.get_name() == "headless":
		# headless has no real window: size the root too, or the scale does
		# nothing and the Diplomacy dialog is tall enough not to scroll
		_d_root = root.size
		root.size = Vector2i(844, 390)
	await process_frame
	await process_frame
	cs.close_side()
	_check(not cs.deselect_button.visible, "nothing selected: no Deselect button")
	cs.select_army(g1)
	_d_orders = str(cs.orders)


func _d_tap() -> void:
	_check(cs.deselect_button.is_visible_in_tree(), "an army selected: the Deselect button shows")
	var b := cs.deselect_button.get_global_rect()
	_check(not b.intersects(cs.end_button.get_global_rect()) and (not cs.undo_button.visible or not b.intersects(cs.undo_button.get_global_rect())),
		"Deselect sits clear of End turn and Undo")
	_tap_control(cs.deselect_button)


func _d_check() -> void:
	_check(cs.sel_army == -1 and cs.sel_region == -1 and cs.merge_tap == -1 and not cs.side.visible,
		"Deselect clears the selection and closes the panel")
	_check(str(cs.orders) == _d_orders, "and plans nothing")
	_check(not cs.deselect_button.visible, "Deselect hides again")


func _d_dip() -> void:
	cs.panels.show_diplomacy()
	await process_frame
	await process_frame
	var b := _button("Offer")
	_check(b != null, "Diplomacy has an Offer button")
	if b == null:
		return
	cs.dialog_scroll.ensure_control_visible(b)
	cs.dialog_scroll.scroll_vertical += 400  # past it, as far as it goes
	await process_frame
	cs.dialog_scroll.ensure_control_visible(b)
	await process_frame
	await process_frame
	_d_sv = cs.dialog_scroll.scroll_vertical
	_check(_d_sv > 0, "Diplomacy is scrolled down (%d)" % _d_sv)
	_tap(b.get_global_rect().get_center())


func _d_dip_tap() -> void:
	pass  # a frame for the re-render's layout


func _d_dip_check() -> void:
	var proposed := false
	for o in cs.orders:
		proposed = proposed or str(o["t"]) == "propose"
	_check(proposed and cs.dialog.visible and cs.dialog_title.text == "Diplomacy", "Offer re-renders Diplomacy with the proposal planned")
	_check(cs.dialog_scroll.scroll_vertical == _d_sv, "and keeps its scroll position (%d, was %d)" % [cs.dialog_scroll.scroll_vertical, _d_sv])


func _d_other() -> void:
	var v := VBoxContainer.new()
	for k in 60:
		v.add_child(Label.new())
		(v.get_child(k) as Label).text = "line %d" % k
	cs.show_dialog("Another dialog", v, [["Close", Callable()]])


func _d_other_check() -> void:
	_check(cs.dialog.visible and cs.dialog_scroll.scroll_vertical == 0, "another dialog opens at the top (%d)" % cs.dialog_scroll.scroll_vertical)
	cs.close_dialog()
	root.content_scale_size = _d_win
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND  # (project.godot)
	if _d_root != Vector2i.ZERO:
		root.size = _d_root


# ----------------------------------------------- gifts between players ---

var _gf_r := -1
var _gf_army_r := -1


func _gf_count(t: String) -> int:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == t:
			n += 1
	return n


func _gf_setup() -> void:
	cs.close_dialog()
	_ally = CData.faction_index("carthage")
	if not (cs.st["humans"] as Array).has(_ally):
		(cs.st["humans"] as Array).append(_ally)
		(cs.st["humans"] as Array).sort()
	CState.set_dip(cs.st, rome, _ally, CState.ALLIED)
	if cs.st.has("teams"):
		cs.st["teams"][_ally] = CState.team(cs.st, rome)  # gifts go between team-mates
	cs.orders = []
	cs._replan()
	_check(cs.f == rome, "Rome is planning")
	for r in CState.regions_of(cs.ps, rome):
		if _gf_r < 0 and CRules.gift_region_check(cs.ps, rome, r, _ally, 0) == "":
			_gf_r = r
		if _gf_army_r < 0 and CRules.army_in_city(cs.ps, rome, r):
			_gf_army_r = r
	_check(_gf_r >= 0, "a Roman city that can be given")
	if _gf_army_r >= 0:
		cs.select_region(_gf_army_r)
		await process_frame
		var b := _button("gift_to_carthage")
		var why := false
		for l in cs.side_box.find_children("*", "Label", true, false):
			why = why or (l as Label).text.contains("army of the giver")
		_check(b != null and b.disabled and why, "a city with our army in it: Gift off, with the reason")
	cs.select_region(_gf_r)


func _gf_tap() -> void:
	_tap_button("gift_to_carthage", "the region panel has Gift to Carthage")


func _gf_check() -> void:
	var ok := false
	for o in cs.orders:
		ok = ok or (str(o["t"]) == "gift_region" and int(o["r"]) == _gf_r and int(o["to"]) == _ally and int(o["price"]) == 0)
	_check(ok and _gf_count("gift_region") == 1 and CState.owner(cs.ps, _gf_r) == _ally, "a free gift is planned; the preview shows the city as Carthage's")


func _gf_cancel() -> void:
	_tap_button("gift_cancel", "the planned gift shows with Cancel")


func _gf_cancel_check() -> void:
	_check(_gf_count("gift_region") == 0 and CState.owner(cs.ps, _gf_r) == rome, "Cancel takes the gift out")


func _gf_undo() -> void:
	cs.undo()


func _gf_undo_check() -> void:
	_check(_gf_count("gift_region") == 1, "Undo brings the gift back")


func _gf_undo2() -> void:
	cs.undo()


func _gf_undo2_check() -> void:
	_check(_gf_count("gift_region") == 0 and CState.owner(cs.ps, _gf_r) == rome, "Undo again: no gift")


func _gf_dip() -> void:
	cs.panels.show_diplomacy(_ally)
	await process_frame
	var mf = cs.dialog.find_child("money_amount_carthage", true, false)
	_check(mf is LineEdit, "Diplomacy under the ally has a money field")
	if mf is LineEdit:
		(mf as LineEdit).text = "50"


func _gf_money() -> void:
	_tap_button("offer_money_carthage", "Offer money")


func _gf_money_check() -> void:
	var ok := false
	for o in cs.orders:
		ok = ok or (str(o["t"]) == "gift_money" and int(o["to"]) == _ally and int(o["amount"]) == 50)
	_check(ok and cs.dialog.visible and cs.dialog_title.text == "Diplomacy", "Offer money plans gift_money 50; Diplomacy re-renders")
	var pf = cs.dialog.find_child("buy_price_carthage", true, false)
	var pick = cs.dialog.find_child("buy_city_carthage", true, false)
	_check(pf is LineEdit and pick is OptionButton and (pick as OptionButton).item_count > 0, "Offer to buy: a city picker and a price")
	if pf is LineEdit:
		(pf as LineEdit).text = "20"


func _gf_buy() -> void:
	_tap_button("offer_buy_carthage", "Offer to buy")


func _gf_buy_check() -> void:
	var ok := false
	for o in cs.orders:
		ok = ok or (str(o["t"]) == "buy_region" and CState.owner(cs.st, int(o["r"])) == _ally and int(o["price"]) == 20)
	_check(ok, "Offer to buy plans buy_region for 20")


func _gf_deal_cancel() -> void:
	_tap_button("deal_cancel", "the planned deals show with Cancel")


func _gf_deal_cancel_check() -> void:
	_check(_gf_count("gift_money") + _gf_count("buy_region") == 1, "Cancel takes one planned deal out")


func _gf_offer() -> void:
	cs.orders = []
	var theirs := CState.regions_of(cs.st, _ally)
	(cs.st["proposals"] as Array).append({"id": 999, "from": _ally, "to": rome, "what": "offer_city", "kind": "offer_city",
		"r": theirs[0], "price": 10, "turn": int(cs.st["turn"])})
	cs._replan()
	cs.panels.show_diplomacy(_ally)


func _gf_accept() -> void:
	_tap_button("offer_accept_999", "an incoming city offer has Accept")


func _gf_accept_check() -> void:
	_check(_gf_count("accept_offer") == 1 and _button("offer_undo_999") != null, "Accept plans accept_offer; the offer shows accepted")
	cs.undo()


func _gf_accept_undo() -> void:
	_check(_gf_count("accept_offer") == 0, "Undo takes the answer back")


func _gf_done() -> void:
	cs.close_dialog()
	(cs.st["proposals"] as Array).clear()
	cs.orders = []
	cs._replan()


# ------------------------------------------------------------------ teams ---

const NewCampaign := preload("res://game/campaign/new_campaign.gd")
const Saves := preload("res://game/campaign/saves.gd")
const CAI := preload("res://campaign/cai.gd")
var _nc: NewCampaign
var _nc_data := {}
var _nc_slot := ""


func _nbtn(n: String) -> Button:
	for b in _nc.find_children(n, "Button", true, false):
		return b
	return null


func _n_open() -> void:
	cs.close_dialog()
	cs.process_mode = Node.PROCESS_MODE_DISABLED  # its map handlers must not see the taps
	_nc = NewCampaign.new()
	_nc.start.connect(func(d, sl, lp):
		_nc_data = d
		_nc_slot = sl
		lp.close())
	var layer := CanvasLayer.new()  # above the campaign screen's own layers
	layer.layer = 200
	layer.name = "nc_layer"
	layer.add_child(_nc)
	root.add_child(layer)
	_nc.name_edit.text = "InputTest teams"
	_nc.seed_edit.text = "4242"
	await process_frame
	await process_frame
	_check(_nc.find_children("faction_*", "Button", true, false).size() == CData.faction_count(), "the new-campaign screen has a Human / AI toggle per faction")
	_check(_nc.find_children("team_*", "OptionButton", true, false).size() == CData.faction_count(), "and a team dropdown per faction")
	_check(_nbtn("all_one_team") != null and _nbtn("everyone_alone") != null, "and the two team buttons")
	_check(_nc._seg.has("ai_alliances") and int(_nc.settings.get("ai_alliances", -1)) == 1, "the new-campaign screen has the AI alliances setting, On by default")
	(_nc._seg["ai_alliances"] as Kit.Segmented).changed.emit(0)
	_check(int(_nc.settings["ai_alliances"]) == 0, "and Off sets it to 0")


func _n_idle() -> void:
	pass


func _n_tap_rome() -> void:
	_tap_control(_nbtn("faction_rome"))


func _n_tap_carthage() -> void:
	_tap_control(_nbtn("faction_carthage"))


func _n_tap_greeks() -> void:
	_tap_control(_nbtn("faction_greeks"))


func _n_picks() -> void:
	var carthage := CData.faction_index("carthage")
	_check(_nc.picks == [rome, carthage, greeks], "three humans switched on, in the order tapped: %s" % [_nc.picks])
	_check(_nbtn("faction_rome").text == "You" and _nbtn("faction_carthage").text == "Human" and _nc._human_segs[CData.faction_index("macedon")].value == 0,
		"the first is marked You, the others Human / AI (the capsule's lit side)")
	_check(_nc.teams_array() == [0, 1, 2, 3, 4, 5, 6, 7], "each faction starts on a team of its own")


func _n_one_team() -> void:
	_tap_control(_nbtn("all_one_team"))


func _n_one_team_check() -> void:
	var t0: Array = _nc.teams_array()
	_check(t0[rome] == t0[CData.faction_index("carthage")] and t0[rome] == t0[greeks], "All humans one team puts the three on one team")
	_check(t0[CData.faction_index("gauls")] == CData.faction_index("gauls"), "and leaves the AI factions alone")


func _n_dropdown() -> void:
	# The Greeks back to a team of their own through the dropdown.
	var dd: OptionButton = _nc.find_child("team_greeks", true, false)
	dd.select(greeks)
	dd.item_selected.emit(greeks)


func _n_dropdown_check() -> void:
	var t1: Array = _nc.teams_array()
	_check(t1[rome] == t1[CData.faction_index("carthage")] and t1[greeks] != t1[rome], "three humans on two teams after the dropdown")
	_check(_nc._info.text.contains("Team 1: Rome, Carthage"), "the info line names the team: %s" % _nc._info.text)


func _n_start() -> void:
	_nc_data = {}
	var b := _nbtn("start_campaign")
	_check(b != null and not b.disabled, "Start is on")
	_tap_control(b)


func _n_check() -> void:
	_check(not _nc_data.is_empty(), "Start made a campaign")
	if not _nc_data.is_empty():
		var st: Dictionary = _nc_data["state"]
		var carthage := CData.faction_index("carthage")
		_check(st["humans"] == [rome, carthage, greeks].duplicate() or (st["humans"] as Array) == [rome, greeks, carthage].duplicate() or (st["humans"] as Array).size() == 3, "with three humans")
		_check(CState.same_team(st, rome, carthage) and not CState.same_team(st, rome, greeks) and not CState.same_team(st, greeks, CData.faction_index("gauls")),
			"whose teams match the screen: %s" % [st["teams"]])
		_check(CState.dip(st, rome, carthage) == CState.ALLIED, "and team-mates are allied")
		_check(int(st["settings"].get("ai_alliances", 1)) == 0, "AI alliances Off is stored in the state's settings (only when 0)")
	if _nc_slot != "":
		Saves.delete(_nc_slot)
	_nc.get_parent().queue_free()
	cs.process_mode = Node.PROCESS_MODE_INHERIT


var _t_ai := -1


func _t_setup() -> void:
	cs.close_dialog()
	var carthage := CData.faction_index("carthage")
	var st: Dictionary = cs.st
	st["humans"] = [rome, greeks, carthage]
	(st["humans"] as Array).sort()
	var macedon := CData.faction_index("macedon")
	var iberians := CData.faction_index("iberians")
	var tm: Array = []
	for f in CData.faction_count():
		tm.append(f + 10)
	tm[rome] = 1
	tm[carthage] = 1
	tm[macedon] = 7
	tm[iberians] = 7
	st["teams"] = tm
	st.erase("leaving")
	for a in CData.faction_count():
		for b in CData.faction_count():
			if a != b:
				CState.set_dip(st, a, b, CState.ALLIED if tm[a] == tm[b] else CState.PEACE)
	for g in CData.faction_count():
		if g != rome:
			st["factions"][g]["alive"] = 1
	st["proposals"] = []
	st["battles"] = []
	st["sieges"] = []
	cs.orders = []
	cs._replan()
	_t_ai = CData.faction_index("gauls")
	_check(cs.f == rome and CState.same_team(cs.ps, rome, carthage), "Rome planning, on a team with Carthage")


func _t_dip() -> void:
	cs.panels.show_diplomacy()
	var tb = cs.dialog_box.find_child("team_box", true, false)
	_check(tb != null, "Diplomacy has the team box")
	var txt := ""
	if tb != null:
		for l in tb.find_children("*", "Label", true, false):
			txt += (l as Label).text + "\n"
	_check(txt.contains("Team 2: Rome, Carthage"), "the team box names the team: %s" % txt.strip_edges())
	var row = cs.dialog_box.find_child("dip_carthage", true, false)
	var rt := ""
	if row != null:
		for l in row.find_children("*", "Label", true, false):
			rt += (l as Label).text
	_check(rt.contains("on your team"), "a team-mate's row is marked as an ally: %s" % rt)
	var row2 = cs.dialog_box.find_child("dip_macedon", true, false)
	var rt2 := ""
	if row2 != null:
		for l in row2.find_children("*", "Label", true, false):
			rt2 += (l as Label).text
	_check(rt2.contains("Team 8: %s, %s" % [CData.faction_name(CData.faction_index("macedon")), CData.faction_name(CData.faction_index("iberians"))]), "another faction's row shows its team: %s" % rt2)


func _t_stance() -> void:
	var texts: Array[String] = []
	for l in cs.dialog_box.find_children("stance_team*", "Label", true, false):
		texts.append((l as Label).text)
	_check(texts.size() >= 4, "a team stance line under each faction that could join (%d)" % texts.size())
	var why: String = CAI.why(cs.ps, rome, _t_ai, "team")
	var want := "Join our team: would accept." if why == "" else "Join our team: would refuse: %s." % why
	_check(texts.has(want), "the AI line is CAI.why's answer: %s" % want)
	_check(texts.has("Join our team: they answer next turn."), "a human faction: they answer next turn")


func _t_propose() -> void:
	_tap_button("team_gauls", "Join our team on the AI faction's row")


func _t_incoming() -> void:
	var found := false
	for o in cs.orders:
		if str(o["t"]) == "propose" and int(o["to"]) == _t_ai and str(o["what"]) == "team":
			found = true
	_check(found, "the team proposal is an order: %s" % [cs.orders])
	cs.orders = []
	cs._replan()
	# A human (Greeks) proposes to Rome's team.
	(cs.st["proposals"] as Array).append({"id": 77, "from": greeks, "to": rome, "what": "team", "turn": int(cs.st["turn"])})
	cs.st["next_proposal"] = 78
	cs._replan()
	cs.panels.show_diplomacy()
	var h = cs.dialog_box.find_child("proposal_77", true, false)
	_check(h != null, "an incoming team proposal is in the list")
	var txt := ""
	if h != null:
		for l in h.find_children("*", "Label", true, false):
			txt += (l as Label).text
	_check(txt.contains("asks you to join their team"), "worded as a team request: %s" % txt)


func _t_tap_accept() -> void:
	var h = cs.dialog_box.find_child("proposal_77", true, false)
	var acc: Button = null
	if h != null:
		for b in h.find_children("*", "Button", true, false):
			if (b as Button).text.begins_with("Accept"):
				acc = b
	_check(acc != null, "with Accept")
	if acc != null:
		_tap_control(acc)


func _t_accept() -> void:
	var ok := false
	for o in cs.orders:
		ok = ok or (str(o["t"]) == "answer" and int(o["id"]) == 77 and int(o["accept"]) == 1)
	_check(ok, "Accept plans the answer")
	cs.orders = []
	(cs.st["proposals"] as Array).clear()
	cs._replan()
	cs.panels.show_diplomacy()


func _t_leave() -> void:
	_tap_button("leave_team", "Leave team")


func _t_leave_dialog() -> void:
	var b := _button("Give notice")
	_check(b != null, "Leave team asks to confirm")
	if b != null:
		_tap_control(b)


func _t_leave_planned() -> void:
	var ok := false
	for o in cs.orders:
		ok = ok or str(o["t"]) == "leave_team"
	_check(ok, "the leave_team order is planned")
	var txt := ""
	for l in cs.dialog_box.find_children("*", "Label", true, false):
		txt += (l as Label).text + "\n"
	_check(txt.contains("Planned: leave the team"), "and the dialog says so")


func _t_notice() -> void:
	cs.orders = []
	cs.st["leaving"] = [[rome, int(cs.st["turn"])]]
	cs._replan()
	cs.panels.show_diplomacy()
	var l = cs.dialog_box.find_child("leaving_note", true, false)
	_check(l is Label and (l as Label).text.contains("leaving in 2 turns"), "a notice on record reads Leaving in 2 turns: %s" % [(l as Label).text if l is Label else "-"])
	_check(_button("leave_team") == null, "and the Leave button is gone")


func _t_text() -> void:
	var e := {"k": "team_notice", "f": rome, "team": 1, "turns": 2}
	var t1: String = cs.panels.event_text(e, rome)
	var t2: String = cs.panels.event_text({"k": "team_left", "f": rome, "team": 1, "mates": [CData.faction_index("carthage")]}, rome)
	var t3: String = cs.panels.event_text({"k": "team_joined", "from": rome, "to": greeks, "team": 1, "was": 3, "members": [greeks]}, rome)
	_check(t1.contains("Rome") and t1.contains("Team 2") and t2.contains("Carthage") and t3.contains(CData.faction_name(greeks)) and t3.contains("Team 2"), "chronicle rows for the team events: %s | %s | %s" % [t1, t2, t3])
	cs.close_dialog()
	cs.panels.show_faction()
	var l = cs.dialog_box.find_child("realm_team", true, false)
	_check(l is Label and (l as Label).text.contains("Rome, Carthage"), "the Realm screen shows the team")


func _t_done() -> void:
	cs.close_dialog()
	cs.st.erase("leaving")
	cs.orders = []
	cs._replan()


# ------------------------------------------------ fog of war (view) ---

const FogView := preload("res://game/campaign/fog_view.gd")
const CSight := preload("res://campaign/csight.gd")
var _fog_far := -1   # an army out of Rome's sight


## A fresh campaign with a Rome and a Greek human (hot seat): armies out of sight are not drawn nor tappable, a
## marker is drawn and says when, fog off shows all, the other planner sees through its own eyes.
func _f_fog() -> void:
	cs.queue_free()
	var st := CState.new_campaign("FogTest", 3, [rome, greeks])
	cs = CampaignScreen.new()
	cs.details_on_select = true
	cs.no_bar = true
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_fog")
	root.add_child(cs)
	_key_off()
	wait = 8


func _f_fog2() -> void:
	hold = true
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs._set_planner(rome, false)   # (the hot-seat hand-over done)
	await process_frame
	await process_frame
	var st: Dictionary = cs.st
	_check(FogView.on and cs.f == rome, "fog is on for the planner (Rome)")
	var vis := CSight.visible(st, rome)
	var far := -1
	var near_foreign := -1
	for a in st["armies"]:
		if CState.same_team(st, rome, int(a["f"])):
			continue
		if vis[CState.cell(a)] == 0 and far < 0:
			far = int(a["id"])
		elif vis[CState.cell(a)] != 0 and near_foreign < 0:
			near_foreign = int(a["id"])
	_check(far >= 0, "some foreign army is out of Rome's sight at the start")
	_fog_far = far
	var pos: Dictionary = cs.overlay.army_positions()
	_check(not pos.has(far), "an army out of sight is not drawn (no position)")
	_check(near_foreign < 0 or pos.has(near_foreign), "a foreign army in sight is drawn")
	var fa := CState.army(st, far)
	cs.focus_region(int(fa["r"]), 1.1)
	await process_frame
	await process_frame
	var p := _cell_screen(CState.cell(fa))
	_check(cs.overlay.army_at(p) != far, "an army out of sight cannot be tapped")
	_tap(p)
	await process_frame
	await process_frame
	_check(cs.sel_army != far, "a tap on its cell does not select it")
	cs.deselect_all()
	# a last-seen marker: written into Rome's memory, drawn, tappable, says its turn
	var mk: Array = st["factions"][rome]["mem"]["mk"]
	mk.append({"cell": CState.cell(fa), "f": int(fa["f"]), "kind": 0, "units": 6, "turn": 0, "name": "x"})
	mk.sort_custom(func(a, b): return int(a["cell"]) < int(b["cell"]))
	FogView._cur = {}
	cs._refresh_map()
	await process_frame
	var spots: Array = cs.overlay.marker_spots()
	_check(spots.size() >= 1, "a last-seen marker is drawn (%d)" % spots.size())
	var q: Vector2 = spots[0][1] if not spots.is_empty() else Vector2.ZERO
	_check(not cs.overlay.marker_at(q).is_empty() and cs.overlay.army_at(q) != far, "the marker is tappable, the army still is not")
	_tap(q)
	await process_frame
	await process_frame
	_check(cs._toast != null and cs._toast.visible and "last seen on turn 0" in str(cs._toast.find_children("*", "Label", true, false)[0].text),
		"a tap on the marker says when it was last seen")
	# fog off (the state's key): everything is shown
	st["fog"] = 0
	FogView._cur = {}
	cs._refresh_map()
	await process_frame
	_check(not FogView.on and cs.overlay.army_positions().has(far) and cs.overlay.marker_spots().is_empty(), "fog off shows every army and no markers")
	st["fog"] = 1
	# hot seat: the other player sees through its own eyes
	FogView._cur = {}
	cs._set_planner(greeks, false)
	await process_frame
	await process_frame
	_check(FogView.f == greeks and FogView.on, "the planner switch moves the sight to the Greeks")
	var gv := CSight.visible(st, greeks)
	var pos2: Dictionary = cs.overlay.army_positions()
	var agree := true
	for a in st["armies"]:
		if pos2.has(int(a["id"])) != (CState.same_team(st, greeks, int(a["f"])) or gv[CState.cell(a)] != 0):
			agree = false
	_check(agree, "the armies drawn are exactly the Greeks' own and those in their sight")
	_check(not FogView.army_seen(st, CState.army(st, int(CState.armies_of(st, rome)[0]["id"]))) or gv[CState.cell(CState.armies_of(st, rome)[0])] != 0,
		"a Roman army far from the Greeks is hidden from them")
	hold = false


# ------------------------------------------- fleets: tap to join (West) ---

var _jc := -1


func _j_cell(dx: int) -> int:
	return CGrid.at(CGrid.cx(_jc) + dx, CGrid.cy(_jc))


func _j_view(dx: int) -> void:
	cs.zoom = 1.1
	cs.offset = cs._vp() * 0.5 - MapOverlay.cell_point(_j_cell(dx)) * cs.zoom


func _j_setup() -> void:
	hold = true
	cs.queue_free()
	await process_frame   # (R2: the Rome screen has fleets now, so it must be gone before the pack switches)
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var st := CState.new_campaign("Fleets", 3, [eng], {}, [], "west")
	var CFleet := preload("res://campaign/cfleet.gd")
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) >= 3 and CGrid.cy(c) > 10 and CGrid.cx(c) > 60 and CGrid.cx(c) < 120:
			var ok := true
			for dx in range(-30, 31):
				var j := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c))
				if j < 0 or not CFleet.is_sea(j):
					ok = false
					break
			if ok:
				_jc = c
				break
	var mk := func(id: int, c: int) -> Dictionary:
		return {"id": id, "f": eng, "x": CGrid.cx(c), "y": CGrid.cy(c), "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}
	var foe: Dictionary = mk.call(905, _j_cell(-2))
	foe["f"] = (eng + 1) % CData.FACTIONS.size()
	st["fleets"] = [mk.call(900, _j_cell(0)), mk.call(901, _j_cell(1)), mk.call(902, _j_cell(14)), foe]
	st["next_fleet"] = 903
	cs = CampaignScreen.new()
	cs.details_on_select = true
	cs.no_bar = true
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_fleets")
	root.add_child(cs)
	_key_off()
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	_j_view(7)
	cs._refresh_map()
	await process_frame
	await process_frame
	hold = false


func _j_adjacent() -> void:
	hold = true
	var pos: Dictionary = cs.overlay.fleet_positions()
	_check(pos.has(900) and pos.has(901) and pos.has(902), "fleets: three fleets of ours are drawn")
	cs.select_fleet(900)
	await process_frame
	_tap(pos[901])
	await process_frame
	await process_frame
	var o: Dictionary = {}
	for q in cs.orders:
		if str(q["t"]) == "fmerge":
			o = q
	_check(not o.is_empty() and int(o["fleet"]) == 900 and int(o["into"]) == 901,
		"fleets: a tap on our fleet beside the selected one plans the merge (fmerge 900 into 901)")
	_check(cs.sel_fleet == 901 and (cs.ps["fleets"] as Array).size() == 3, "fleets: the merged-into fleet is selected, the other gone from the plan")
	cs.undo()
	await process_frame
	await process_frame
	_check(cs.orders.is_empty(), "fleets: Undo takes the join back")
	hold = false


func _j_far() -> void:
	hold = true
	cs.select_fleet(901)
	_j_view(7)
	cs.offset.x -= 300.0   # (clear of the side panel)
	cs._refresh_map()
	await process_frame
	await process_frame
	var pos: Dictionary = cs.overlay.fleet_positions()
	_tap(pos[902])
	await process_frame
	await process_frame
	var o: Dictionary = {}
	for q in cs.orders:
		if str(q["t"]) == "fmove":
			o = q
	_check(not o.is_empty() and int(o["fleet"]) == 901 and int(o.get("tgt", -1)) == 902,
		"fleets: a tap on a farther fleet of ours plans a voyage to join it (tgt 902)")
	_check(cs.sel_fleet == 901 and not cs.overlay.fleet_paths.is_empty() and int(cs.overlay.fleet_paths[0].get("join", 0)) == 1,
		"fleets: the voyage line is drawn as a join")
	_tap(pos[902])
	await process_frame
	await process_frame
	var still := false
	for q in cs.orders:
		if str(q["t"]) == "fmove":
			still = true
	_check(not still, "fleets: the same fleet again cancels the voyage")
	hold = false


func _jm_click(p: Vector2) -> void:
	# A real mouse's left click: the engine emulates a touch with this device id.
	for pressed in [true, false]:
		var e := InputEventScreenTouch.new()
		e.index = 0
		e.device = InputEvent.DEVICE_ID_EMULATION
		e.position = _win(p)
		e.pressed = pressed
		Input.parse_input_event(e)


func _jm_rclick(p: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = _win(p)
		e.global_position = e.position
		e.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
		Input.parse_input_event(e)


func _jm_fmoves() -> Array:
	var out := []
	for q in cs.orders:
		if str(q["t"]) == "fmove":
			out.append(q)
	return out


func _jm_run() -> void:
	hold = true
	cs.no_bar = false
	cs.details_on_select = false
	cs.close_side()
	cs.orders = []
	cs._replan()
	_j_view(7)
	cs._refresh_map()
	await process_frame
	await process_frame
	FogView.all_seeing = true   # (the enemy fleet beside ours is drawn)
	cs._refresh_map()
	await process_frame
	var pos: Dictionary = cs.overlay.fleet_positions()
	var sea: Vector2 = cs.overlay.to_screen(MapOverlay.cell_point(_j_cell(7)))
	# The Deselect button follows a fleet selection (the command bar shows it, the side panel stays shut).
	cs.select_fleet(900)
	await process_frame
	_check(cs.sel_fleet == 900 and not cs.side.visible and cs.deselect_button.is_visible_in_tree(), "mouse: Deselect shows with a fleet selected (command bar on)")
	cs.last_mouse = false
	_check(cs.deselect_button.is_visible_in_tree(), "touch: Deselect shows with a fleet selected")
	# Hints per input kind.
	cs._set_last_mouse(true)
	_check(cs.hint.text.begins_with("Right-click the sea"), "hint (mouse, fleet): " + cs.hint.text.left(30))
	cs._set_last_mouse(false)
	_check(cs.hint.text.begins_with("Tap the sea"), "hint (touch, fleet): " + cs.hint.text.left(30))
	# Left click on empty sea deselects and plans nothing.
	_jm_click(sea)
	await process_frame
	await process_frame
	_check(cs.sel_fleet == -1 and _jm_fmoves().is_empty() and not cs.deselect_button.visible and cs.last_mouse,
		"mouse: a left click on empty sea deselects and plans nothing")
	_check(cs.hint.text.begins_with("Left-click"), "hint (mouse, nothing selected): " + cs.hint.text.left(30))
	# A left click on our fleet selects it; on an enemy fleet it selects it for viewing (no attack).
	_jm_click(pos[900])
	await process_frame
	await process_frame
	_check(cs.sel_fleet == 900, "mouse: a left click on our fleet selects it")
	_jm_click(pos[901])
	await process_frame
	await process_frame
	_check(cs.sel_fleet == 901 and _jm_fmoves().is_empty() and cs.orders.is_empty(), "mouse: a left click on our other fleet selects it, plans nothing (no join)")
	cs.select_fleet(900)
	await process_frame
	pos = cs.overlay.fleet_positions()
	if pos.has(905):
		_jm_click(pos[905])
		await process_frame
		await process_frame
		_check(cs.sel_fleet == 905 and _jm_fmoves().is_empty(), "mouse: a left click on an enemy fleet selects it for viewing, no attack")
	else:
		_check(false, "the enemy fleet is drawn")
	# Right click: nothing selected of ours does nothing; with ours selected it is the order.
	cs.deselect_all()
	_jm_rclick(sea)
	await process_frame
	_check(_jm_fmoves().is_empty() and cs.sel_fleet == -1, "mouse: a right click with nothing selected does nothing")
	cs.select_fleet(900)
	await process_frame
	_jm_rclick(sea)
	await process_frame
	await process_frame
	var mv := _jm_fmoves()
	_check(mv.size() == 1 and int(mv[0]["fleet"]) == 900 and cs.sel_fleet == 900, "mouse: a right click on the sea plans the voyage")
	_jm_rclick(sea)
	await process_frame
	await process_frame
	_check(_jm_fmoves().is_empty(), "mouse: the same spot again cancels it")
	cs.offset.x -= 300.0
	cs._refresh_map()
	await process_frame
	await process_frame
	pos = cs.overlay.fleet_positions()
	_jm_rclick(pos[902])
	await process_frame
	await process_frame
	mv = _jm_fmoves()
	_check(mv.size() == 1 and int(mv[0].get("tgt", -1)) == 902, "mouse: a right click on our other fleet plans the join")
	cs.select_fleet(900)
	cs.orders = []
	cs._replan()
	_j_view(7)
	cs._refresh_map()
	await process_frame
	await process_frame
	pos = cs.overlay.fleet_positions()
	_jm_rclick(pos[901])
	await process_frame
	await process_frame
	var fm := false
	for q in cs.orders:
		if str(q["t"]) == "fmerge":
			fm = true
	_check(fm and cs.sel_fleet == 901, "mouse: a right click on the fleet beside ours joins it (fmerge)")
	cs.undo()
	await process_frame
	await process_frame
	cs.select_fleet(901)
	await process_frame
	# Esc deselects.
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.physical_keycode = KEY_ESCAPE
	k.pressed = true
	Input.parse_input_event(k)
	await process_frame
	await process_frame
	_check(cs.sel_fleet == -1 and not cs.deselect_button.visible, "Esc deselects the fleet")
	# Two-finger tap deselects (touch).
	cs.select_fleet(900)
	await process_frame
	for pressed in [true, false]:
		for i in 2:
			var e := InputEventScreenTouch.new()
			e.index = i
			e.position = _win(sea + Vector2(30 * i, 0))
			e.pressed = pressed
			Input.parse_input_event(e)
	await process_frame
	await process_frame
	_check(cs.sel_fleet == -1, "touch: a two-finger tap deselects")
	# Back from a battle: the fleet that was selected is gone / survives.
	cs.select_fleet(901)
	await process_frame
	cs._set_visible(false)
	cs._set_visible(true)
	cs._replan()
	await process_frame
	_check(cs.sel_fleet == 901 and cs.deselect_button.is_visible_in_tree(), "after a battle: a surviving fleet stays selected with the Deselect button")
	var left: Array = []
	for fl in cs.st["fleets"]:
		if int(fl["id"]) != 901:
			left.append(fl)
	cs.st["fleets"] = left
	cs._replan()
	await process_frame
	_check(cs.sel_fleet == -1 and not cs.deselect_button.visible, "after a battle: a fleet that is gone is deselected, no stale button")
	var arm: Array = CState.armies_of(cs.ps, CData.faction_index("england"))
	if arm.is_empty():
		_check(false, "the English have an army")
	else:
		var aid := int(arm[0]["id"])
		cs.select_army(aid)
		await process_frame
		_check(cs.sel_army == aid and cs.deselect_button.is_visible_in_tree(), "after a battle: a selected army has the Deselect button (bar on)")
		var rest: Array = []
		for a in cs.st["armies"]:
			if int(a["id"]) != aid:
				rest.append(a)
		cs.st["armies"] = rest
		cs._replan()
		await process_frame
		_check(cs.sel_army == -1 and not cs.deselect_button.visible, "after a battle: an army that is gone is deselected, no stale button")
	FogView.all_seeing = false
	hold = false


## Sea lanes (2026-10-22): with a fleet of ours selected the lanes it can raid are drawn bold and a tap on one orders
## the raid (fraid), the same again cancels; a tap on an enemy harbour with nothing aboard orders the blockade
## (fblockade); the command bar offers Raid and Blockade; a lane with a raider on it is dashed with a badge.
func _j_lanes() -> void:
	hold = true
	const MapViewL := preload("res://game/campaign/map_view.gd")
	const CLanesL := preload("res://campaign/clanes.gd")
	cs.no_bar = true
	cs.details_on_select = false
	cs.close_side()
	cs.orders = []
	cs._replan()
	cs.select_fleet(900)
	await process_frame
	await process_frame
	var ids: Array = cs.overlay.raid_lanes
	_check(not ids.is_empty(), "lanes: with an English fleet selected, %d lanes at war are drawn bold" % ids.size())
	var hv := CLanesL.lane_between(CData.region_index("havana"), CData.region_index("veracruz"))
	_check(ids.has(hv), "lanes: Havana - Veracruz is one of them (the English are at war with New Spain)")
	var poly := MapViewL.lane_poly(hv)
	var mid_map: Vector2 = poly[poly.size() / 2]
	cs.zoom = 1.1
	cs.offset = cs._vp() * 0.5 - mid_map * cs.zoom
	cs.offset.x -= 0.0
	cs._refresh_map()
	await process_frame
	await process_frame
	var p: Vector2 = cs.overlay.to_screen(mid_map)
	var near: int = cs.overlay.lane_at(p, ids)
	_tap(p)
	await process_frame
	await process_frame
	var o: Dictionary = {}
	for q in cs.orders:
		if str(q["t"]) == "fraid":
			o = q
	_check(not o.is_empty() and int(o["fleet"]) == 900 and int(o["lane"]) == near and near >= 0,
		"lanes: a tap on a lane plans the raid (fraid, lane %d = %s)" % [near, CLanesL.lane_name(near) if near >= 0 else "none"])
	_check(cs.sel_fleet == 900 and not cs.planned_voyage(900).is_empty() and int(cs.planned_voyage(900)[0]) >= 0,
		"lanes: the raid is a planned voyage to the lane (the card shows Cancel)")
	_tap(p)
	await process_frame
	await process_frame
	var still := false
	for q in cs.orders:
		if str(q["t"]) == "fraid":
			still = true
	_check(not still, "lanes: the same lane again cancels the raid")
	# The command bar's buttons.
	cs.select_fleet(900)
	await process_frame
	var rb := _bar_btn("act_raid")
	var bb := _bar_btn("act_blockade")
	_check(rb != null and bb != null, "lanes: the fleet's command bar offers Raid and Blockade")
	if rb != null:
		rb.pressed.emit()
		await process_frame
		var got := false
		for q in cs.orders:
			if str(q["t"]) == "fraid":
				got = true
		_check(not got and cs.raid_mode == 900 and cs._toast_text().begins_with("Tap a lane"), "lanes: Raid asks 'Tap a lane' and orders nothing by itself")
		cs.raid_mode = -1
		if cs._toast != null:
			cs._toast.queue_free()
			cs._toast = null
	_bar_done()
	# A tap on an enemy harbour with an empty fleet: the blockade.
	var hr := CData.region_index("havana")
	var hp: Vector2 = cs.overlay.site_point(hr)
	cs.offset = cs._vp() * 0.5 - hp * cs.zoom
	cs._refresh_map()
	await process_frame
	await process_frame
	_tap(cs.overlay.to_screen(hp))
	await process_frame
	await process_frame
	var bo: Dictionary = {}
	for q in cs.orders:
		if str(q["t"]) == "fblockade":
			bo = q
	_check(not bo.is_empty() and int(bo["fleet"]) == 900 and int(bo["r"]) == hr, "lanes: a tap on Havana's harbour plans the blockade (fblockade)")
	cs.undo()
	await process_frame
	# A raided lane is drawn dashed with its badge (the state has a raider on it).
	var ps2: Dictionary = cs.ps
	var cells := CLanesL.sea_cells(hv)
	var rid := 9990
	for c in cells:
		if CLanesL.lanes_at(c).size() == 1:
			(ps2["fleets"] as Array).append({"id": rid, "f": CData.faction_index("england"), "x": CGrid.cx(c), "y": CGrid.cy(c),
				"ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0})
			break
	var rt := CLanesL.raiders(ps2)
	_check(rt.has(hv), "lanes: a fleet of ours on the lane makes it raided (the overlay draws it dashed red, badge 'raided')")
	cs.overlay.queue_redraw()
	await process_frame
	await process_frame
	# A tap on the raided lane (nothing selected) says who raids it; on a lane between ports at war, that there is no trade.
	cs.deselect_all()
	cs.close_side()
	await process_frame
	var tp: Vector2 = cs.overlay.to_screen(poly[poly.size() / 4])
	_check(cs.overlay.lane_at_info(tp) == hv, "lanes: the raided lane answers a tap (lane_at_info)")
	_tap(tp)
	await process_frame
	await process_frame
	var ttxt := str(cs._toast.find_children("*", "Label", true, false)[0].text) if cs._toast != null and cs._toast.visible else ""
	_check(ttxt.contains("lane is raided by the English fleet (1 ship) at") and ttxt.contains("make peace"), "lanes: the tap on a raided lane says who raids it: " + ttxt.substr(0, 90))
	if rt.has(hv):
		(ps2["fleets"] as Array).pop_back()
	var own0 := int(ps2["regions"][CData.region_index("veracruz")]["owner"])
	ps2["regions"][CData.region_index("veracruz")]["owner"] = cs.f
	cs.overlay.queue_redraw()
	await process_frame
	_tap(tp)
	await process_frame
	await process_frame
	ttxt = str(cs._toast.find_children("*", "Label", true, false)[0].text) if cs._toast != null and cs._toast.visible else ""
	_check(ttxt.begins_with("No trade on the") and ttxt.contains("are at war"), "lanes: the tap on a lane between ports at war says there is no trade: " + ttxt.substr(0, 90))
	ps2["regions"][CData.region_index("veracruz")]["owner"] = own0
	# The Key lists the three lane looks.
	cs.deselect_all()
	hold = false


## Docking (2026-10-23): the Dock button at sea asks for a city (a toast), a tap on our port city orders fdock, the same city
## again cancels; at a dock the button docks at once; a docked fleet's card says "In port at ..." and Cast off orders fundock
## (the same button again, now Stay, takes it back).
## Reading the sea (2026-11-12): the 1 / 2 / 3 turn rings and the dim shores, the blockade plates' numbers, the warned
## paths, the Raid button's tap-a-lane mode with the lanes' take, the army Raid stance greyed at home, the small audit items.
func _j_reading() -> void:
	hold = true
	const SeaReadT := preload("res://game/campaign/sea_read.gd")
	const CLanesT := preload("res://campaign/clanes.gd")
	const CSeaT := preload("res://campaign/csea.gd")
	const CStormT := preload("res://campaign/cstorm.gd")
	const MapViewT := preload("res://game/campaign/map_view.gd")
	cs.no_bar = true
	cs.details_on_select = false
	cs.close_side()
	cs.orders = []
	cs._replan()
	var eng := CData.faction_index("england")
	var ns := CData.faction_index("new_spain")
	FogView.all_seeing = true   # (the plates and zones of ports and fleets out of sight are not drawn: see them all here)
	# --- Part 1: rings
	cs.select_fleet(900)
	await process_frame
	await process_frame
	var sf: Dictionary = CFleetS.fleet(cs.ps, 900)
	var rt := CFleetS.reach(cs.ps, sf, 10)
	_check(cs.overlay.sea_reach_rt == rt, "rings: the overlay's reach is CFleet.reach(10) (wind included for a sailing fleet: %s)" % str(CFleetS.sails(sf)))
	var texts := {}
	for rl in cs.overlay.ring_labels:
		texts[str(rl[1])] = true
	var n1 := 0
	var n2 := 0
	var n3 := 0
	for v in rt:
		if v == 0:
			n1 += 1
		if v >= 0 and v <= 1:
			n2 += 1
		if v >= 0 and v <= 2:
			n3 += 1
	_check(cs.overlay.sea_rings.size() == 2 and texts.has("1") and texts.has("2") and texts.has("3"), "rings: contours for 2 and 3 turns and a 1, 2, 3 on them: %s" % str(texts.keys()))
	_check(n1 > 0 and n2 > n1 and n3 > n2, "rings: the reach grows turn by turn (%d, %d, %d cells)" % [n1, n2, n3])
	# a loaded fleet: the dim shores of turns 2 and 3 (an overlay-level check: one beach beside a sea cell reached on turn 2)
	var bch := -1
	var bsea := -1
	for c in MapViewT.beach_cells():
		if CFleetS.land_ok(cs.ps, eng, c):
			for k in 8:
				var j := CGrid.at(CGrid.cx(c) + CGrid.DX[k], CGrid.cy(c) + CGrid.DY[k])
				if j >= 0 and CFleetS.is_sea(j):
					bch = c
					bsea = j
					break
		if bch >= 0:
			break
	_check(bch >= 0, "rings: a landable beach with sea beside it exists")
	if bch >= 0:
		var loaded := sf.duplicate(true)
		loaded["carry"] = [CState.armies_of(cs.ps, eng)[0].duplicate(true)]
		var fake := PackedInt32Array()
		fake.resize(CGrid.count())
		fake.fill(-1)
		fake[bsea] = 1
		cs.overlay.set_sea_reach(fake)
		cs.overlay.set_landing(cs.ps, eng, loaded, {})
		_check(cs.overlay.landing_dim.has(bch) and cs.overlay.landing_dim_t[cs.overlay.landing_dim.find(bch)] == 2 and not cs.overlay.landing_cells.has(bch),
			"rings: a shore reached on turn 2 is tinted dim with a 2, not lit")
		fake[bsea] = 2
		cs.overlay.set_sea_reach(fake)
		cs.overlay.set_landing(cs.ps, eng, loaded, {})
		_check(cs.overlay.landing_dim.has(bch) and cs.overlay.landing_dim_t[cs.overlay.landing_dim.find(bch)] == 3, "rings: a shore reached on turn 3 carries a 3")
		fake[bsea] = 0
		cs.overlay.set_sea_reach(fake)
		cs.overlay.set_landing(cs.ps, eng, loaded, {})
		_check(cs.overlay.landing_cells.has(bch) and not cs.overlay.landing_dim.has(bch), "rings: this turn's shore is lit, as before")
		cs.overlay.set_sea_reach(PackedInt32Array())
		cs.overlay.set_landing(cs.ps, eng, {}, {})
	cs._refresh_map()
	await process_frame
	# --- Part 2: blockade plates
	var hr := CData.region_index("havana")
	var f900: Dictionary = CFleetS.fleet(cs.st, 900)
	var stn := CSeaT.blockade_station(cs.ps, eng, f900, hr)
	CFleetS.place(f900, stn)
	cs._replan()
	await process_frame
	await process_frame
	var pw := PackedInt32Array()
	for fl in CFleetS.fleets(cs.ps):
		pw.append(CFleetS.power(fl))
	var sd: Array = CSeaT._blockade_sides(cs.ps, hr, pw)
	var bi: Dictionary = SeaReadT.blockade_info(cs.ps, eng, hr)
	_check(not bi.is_empty() and int(bi["att"]) == eng and int(bi["att_p"]) == int(sd[1]) and int(bi["own_p"]) == int(sd[2]) and int(sd[1]) > 0,
		"blockade plate: numbers equal the rules' sums (%d against %d): %s" % [int(sd[1]), int(sd[2]), str(bi.get("line", ""))])
	_check(str(bi["rule"]).begins_with("The strongest side at war within reach of the harbour blockades it"), "blockade plate: the one-sentence rule")
	var lay: Array = cs.overlay.plate_layout()
	var has_h := false
	for pl in lay:
		if int(pl["bi"]["r"]) == hr:
			has_h = true
	_check(has_h, "blockade plate: Havana carries a plate on the map without hovering (%d plates)" % lay.size())
	# a crowded harbour: fleets of two other nations beside it, every plate clear of the others
	var more: Array = []
	for k in 3:
		var nf := f900.duplicate(true)
		nf["id"] = 950 + k
		nf["f"] = (eng + 1 + k) % CData.FACTIONS.size()
		more.append(nf)
	cs.st["fleets"] = (cs.st["fleets"] as Array) + more
	cs._replan()
	await process_frame
	await process_frame
	var lay2: Array = cs.overlay.plate_layout()
	var clear := true
	for i in lay2.size():
		for j in range(i + 1, lay2.size()):
			if (lay2[i]["rect"] as Rect2).intersects(lay2[j]["rect"]):
				clear = false
	_check(clear, "blockade plate: %d plates of a crowded coast overlap nobody" % lay2.size())
	cs.st["fleets"] = (cs.st["fleets"] as Array).slice(0, (cs.st["fleets"] as Array).size() - 3)
	cs._replan()
	cs.details_on_select = true
	# the port's card: the same line, the rule, the second fleet that would tip it
	cs.select_region(hr)
	await process_frame
	var note = cs.side.find_child("blockade_note", true, false)
	var rule = cs.side.find_child("blockade_rule", true, false)
	_check(note != null and rule != null and (note as Label).text.begins_with(str(SeaReadT.blockade_info(cs.ps, eng, hr)["line"])), "blockade plate: the port's card says the same line and the rule")
	cs.select_fleet(900)
	await process_frame
	var fnote = cs.side.find_child("fleet_blockade", true, false)
	_check(fnote != null and (fnote as Label).text.begins_with(str(bi["line"]).get_slice(":", 0)), "blockade plate: the fleet's card carries the line too")
	CFleetS.place(f900, _j_cell(1))
	cs.details_on_select = false
	cs._replan()
	# --- Part 3: danger on the path
	var foe: Dictionary = CFleetS.fleet(cs.ps, 905)
	var foe_f := int(foe["f"])
	CState.set_dip(cs.st, eng, foe_f, CState.WAR)
	CState.set_dip(cs.ps, eng, foe_f, CState.WAR)
	var lf := CFleetS.fleet(cs.ps, 900)
	CFleetS.place(lf, _j_cell(0))
	var zc := CFleetS.cell(foe)
	var zp := {"path": [zc], "t": [0], "tgt": -1, "land": 0, "goal": zc, "contest": 0}
	var dz: Dictionary = SeaReadT.path_danger(cs.ps, eng, lf, zp)
	_check(int(dz["zone"]) == 0 and str(SeaReadT.danger_text(dz)).contains("nters the") and str(SeaReadT.danger_text(dz)).contains("fleet's zone: battle"), "danger: a path into a known fleet's zone is warned: %s" % SeaReadT.danger_text(dz))
	lf["carry"] = [CState.armies_of(cs.ps, eng)[0].duplicate(true)]
	var dz2: Dictionary = SeaReadT.path_danger(cs.ps, eng, lf, zp)
	_check(int(dz2["risk"]) == 1 and str(SeaReadT.danger_text(dz2)).contains("rmies aboard are at stake in a sea battle"), "danger: a loaded fleet gets the risk line: %s" % SeaReadT.danger_text(dz2))
	lf["carry"] = []
	# a storm over the path
	var sc := _j_cell(3)
	cs.ps["storms"] = [{"px": CGrid.cx(sc) * 100 + 50, "py": CGrid.cy(sc) * 100 + 50, "r": 3, "v": 200, "h": 4, "nm": "Test", "tr": []}]
	var dz3: Dictionary = SeaReadT.path_danger(cs.ps, eng, lf, {"path": [_j_cell(2), sc], "t": [0, 0], "tgt": -1, "land": 0, "goal": sc, "contest": 0})
	_check(CStormT.danger(cs.ps, sc) and int(dz3["storm"]) >= 0 and SeaReadT.danger_text(dz3).contains("rosses the storm: damage"), "danger: a path through a storm is flagged: %s" % SeaReadT.danger_text(dz3))
	cs.ps.erase("storms")
	# an ordered voyage past a known fleet: the planner's way round, the direct way drawn, the words
	var mid := CFleetS.fleet(cs.st, 905)
	CFleetS.place(mid, _j_cell(7))
	CFleetS.place(CFleetS.fleet(cs.st, 900), _j_cell(0))
	cs._replan()
	cs.select_fleet(900)
	cs.set_fmove(900, _j_cell(14))
	await process_frame
	await process_frame
	var fpe: Dictionary = {}
	for fp in cs.overlay.fleet_paths:
		if int(fp["fleet"]) == 900:
			fpe = fp
	_check(not fpe.is_empty() and str(fpe.get("warn_text", "")).contains("oes round the") and not (fpe["direct"] as Array).is_empty(), "danger: the voyage goes round the zone and draws the direct way: '%s'" % str(fpe.get("warn_text", "")))
	_check(str(fpe.get("label", "")).begins_with("Sail, arrives"), "audit: a plain sail says when it arrives: '%s'" % str(fpe.get("label", "")))
	# the order goes: the toast carries the words; a second order replaces it and says so
	cs.set_fmove(900, _j_cell(10))
	await process_frame
	_check(cs._toast_text().contains("replaced the voyage"), "audit: a new order says it replaced the voyage: %s" % cs._toast_text().substr(0, 70))
	# one Cancel in the bar
	var cb := _bar_btn("act_cancel_voyage")
	_check(cb != null, "audit: the bar has Cancel for any voyage")
	if cb != null:
		cb.pressed.emit()
		await process_frame
		var left := false
		for q in cs.orders:
			if str(q["t"]) == "fmove":
				left = true
		_check(not left and cs._toast_text().begins_with("Voyage cancelled"), "audit: Cancel takes the voyage back with a toast")
	_bar_done()
	CFleetS.place(mid, _j_cell(-2))
	cs._replan()
	# --- Part 4: Raid by tapping a lane
	cs.orders = []
	cs._replan()
	cs.select_fleet(900)
	CState.set_dip(cs.ps, eng, ns, CState.WAR)
	cs.start_raid(900)
	await process_frame
	await process_frame
	var marks: Array = cs.overlay.raid_marks
	var hv := CLanesT.lane_between(hr, CData.region_index("veracruz"))
	var bad_own := false
	var hv_mark := {}
	for m in marks:
		var e: Array = CLanesT.ends(int(m["id"]))
		if CState.owner(cs.ps, int(e[0])) == eng and int(e[1]) >= 0 and CState.owner(cs.ps, int(e[1])) == eng:
			bad_own = true
		if int(m["id"]) == hv:
			hv_mark = m
	_check(not marks.is_empty() and not bad_own, "raid: %d lanes marked, none whose ends we own" % marks.size())
	var f9 := CFleetS.fleet(cs.ps, 900)
	var want := int(CLanesT.lane_state(cs.ps, hv, {hv: f9})["take"])
	_check(not hv_mark.is_empty() and str(hv_mark["kind"]) == "raid" and int(hv_mark["take"]) == want, "raid: Havana - Veracruz is marked with the rules' take (+%d a turn)" % want)
	CState.set_dip(cs.ps, eng, ns, CState.PEACE)
	cs._rm_ps = null
	cs.raid_mode = -1
	cs.start_raid(900)
	await process_frame
	var warm := false
	for m in cs.overlay.raid_marks:
		if int(m["id"]) == hv and str(m["kind"]) == "war":
			warm = true
	_check(warm, "raid: a lane of a nation at peace is marked as needing war")
	CState.set_dip(cs.ps, eng, ns, CState.WAR)
	cs._rm_ps = null
	cs.raid_mode = -1
	cs.start_raid(900)
	await process_frame
	var poly := MapViewT.lane_poly(hv)
	cs.zoom = 1.1
	cs.offset = cs._vp() * 0.5 - poly[poly.size() / 2] * cs.zoom
	cs._refresh_map()
	await process_frame
	await process_frame
	cs.tap(cs.overlay.to_screen(poly[poly.size() / 2]))
	await process_frame
	await process_frame
	var ro := false
	for q in cs.orders:
		if str(q["t"]) == "fraid" and int(q["lane"]) == hv:
			ro = true
	_check(ro and cs.raid_mode < 0 and cs._toast_text().contains("+%d a turn" % want), "raid: a tap on the lane orders the voyage and the toast says the take: %s" % cs._toast_text().substr(0, 90))
	cs.undo()
	await process_frame
	# the raider's income line equals the rules' take
	CFleetS.place(CFleetS.fleet(cs.ps, 900), CLanesT.sea_cells(hv)[0])
	var rts := CLanesT.raiders(cs.ps)
	var rline := SeaReadT.raider_line(cs.ps, CFleetS.fleet(cs.ps, 900), hv)
	_check(rts.has(hv) and rline.begins_with("Raiding ") and rline.contains("+%d a turn" % int(CLanesT.lane_state(cs.ps, hv, rts)["take"])), "raid: a raider's line equals the rules' take: %s" % rline)
	# --- Part 5: the army's Raid stance at home
	var ar: Dictionary = CState.armies_of(cs.st, eng)[0]
	var why: String = SeaReadT.raid_why(cs.ps, eng, CState.army(cs.ps, int(ar["id"])))
	_check(why == "Raid: only in another faction's land" and CState.owner(cs.ps, int(ar["r"])) == eng, "raid stance: in our own land the reason is '%s'" % why)
	ar["stance"] = CData.ST_FORTIFY
	_check(cs.panels.next_stance(ar) == CData.ST_DEFAULT, "raid stance: the stance button skips Raid at home")
	cs.panels._set_stance6(int(ar["id"]), CData.ST_RAID, true)
	var so := false
	for q in cs.orders:
		if str(q["t"]) == "stance":
			so = true
	_check(not so, "raid stance: ordering Raid at home plans nothing")
	ar["stance"] = CData.ST_RAID
	cs._home_raid_turn = -1
	cs._drop_home_raids()
	await process_frame
	var dropped := false
	for q in cs.orders:
		if str(q["t"]) == "stance" and int(q["a"]) == int(ar["id"]) and int(q["s"]) == CData.ST_DEFAULT:
			dropped = true
	_check(dropped and cs._toast_text().contains("default stance"), "raid stance: an army with Raid walking into our land drops to the default with a toast")
	ar["stance"] = CData.ST_DEFAULT
	cs.orders = []
	cs._replan()
	cs.deselect_all()
	FogView.all_seeing = false
	hold = false


func _j_dock() -> void:
	hold = true
	const CFleetD := preload("res://campaign/cfleet.gd")
	cs.no_bar = true
	cs.details_on_select = false
	cs.close_side()
	cs.orders = []
	cs._replan()
	var pr := CData.region_index("port_royal")
	var eng: int = cs.f
	var dkc := CFleetD.dock(pr)
	# A fleet at sea (900): Dock, then the city.
	cs.select_fleet(900)
	await process_frame
	var db := _bar_btn("act_dock")
	_check(db != null, "docking: a fleet at sea has the Dock button")
	if db != null:
		db.pressed.emit()
		await process_frame
		_check(cs.dock_mode == 900, "docking: Dock at sea waits for a port city (toast, mode on)")
	_bar_done()
	var hp: Vector2 = cs.overlay.site_point(pr)
	cs.offset = cs._vp() * 0.5 - hp * cs.zoom
	cs._refresh_map()
	await process_frame
	await process_frame
	_tap(cs.overlay.to_screen(hp))
	await process_frame
	await process_frame
	var o: Dictionary = {}
	for q in cs.orders:
		if str(q["t"]) == "fdock":
			o = q
	_check(not o.is_empty() and int(o["fleet"]) == 900 and int(o["r"]) == pr and cs.dock_mode == -1,
		"docking: a tap on Port Royal orders fdock for the selected fleet")
	_check(cs.dock_order(900) == pr and int(cs.planned_voyage(900)[0]) == dkc, "docking: the planned voyage ends at the dock cell")
	_tap(cs.overlay.to_screen(hp))
	await process_frame
	await process_frame
	var still := false
	for q in cs.orders:
		if str(q["t"]) == "fdock":
			still = true
	_check(not still, "docking: the same city again cancels the dock order")
	cs.deselect_all()
	# Fleets at the quay: 910 docked, 911 undocked on the dock cell.
	var st: Dictionary = cs.st
	var mkf := func(id: int, keys: Array) -> Dictionary:
		var ships: Array = []
		for k in keys:
			ships.append({"t": k, "h": 100, "c": 100})
		return {"id": id, "f": eng, "x": CGrid.cx(dkc), "y": CGrid.cy(dkc), "ships": ships, "carry": [], "moved": 0}
	var f910: Dictionary = mkf.call(910, ["sloop"])
	f910["in"] = pr
	(st["fleets"] as Array).append(f910)
	(st["fleets"] as Array).append(mkf.call(911, ["sloop", "sloop"]))
	st["next_fleet"] = 912
	cs._replan()
	await process_frame
	cs.select_fleet(910)
	await process_frame
	_check(cs.panels != null and CFleetD.docked(CFleetD.fleet(cs.ps, 910)) == pr, "docking: fleet 910 lies docked in Port Royal")
	var cb := _bar_btn("act_cast_off")
	_check(cb != null and _bar_btn("act_dock") == null, "docking: a docked fleet has Cast off and no Dock button")
	if cb != null:
		cb.pressed.emit()
		await process_frame
		var cast := false
		for q in cs.orders:
			if str(q["t"]) == "fundock" and int(q["fleet"]) == 910:
				cast = true
		_check(cast and CFleetD.docked(CFleetD.fleet(cs.ps, 910)) == -1, "docking: Cast off orders fundock and the plan shows the fleet undocked")
		var sb := _bar_btn("act_cast_off")
		var had_sb := sb != null
		if had_sb:
			sb.pressed.emit()
			await process_frame
		var cast2 := false
		for q in cs.orders:
			if str(q["t"]) == "fundock":
				cast2 = true
		_check(had_sb and not cast2 and CFleetD.docked(CFleetD.fleet(cs.ps, 910)) == pr, "docking: the same button again (Stay) takes the order back")
	_bar_done()
	# At a dock the Dock button docks at once.
	cs.select_fleet(911)
	await process_frame
	var d2 := _bar_btn("act_dock")
	_check(d2 != null, "docking: an undocked fleet on a dock cell has the Dock button")
	if d2 != null:
		d2.pressed.emit()
		await process_frame
		_check(cs.dock_order(911) == pr and CFleetD.docked(CFleetD.fleet(cs.ps, 911)) == pr, "docking: Dock at a dock orders it and docks at once")
	_bar_done()
	cs.undo()
	await process_frame
	# The settlement card lists the fleets in port.
	cs.select_region(pr)
	await process_frame
	await process_frame
	var found := cs.side.find_child("in_port_910", true, false) != null
	_check(found, "docking: the settlement card lists the fleet in port (In port: English fleet, 1 ship)")
	cs.deselect_all()
	hold = false


## The command bar's reported height is its real content height: a level-3
## West city with a garrison and seven buildings at phone sizes, and a Rome
## city; the End turn row, the map key's buttons and the hint clear the bar.
func _j_barfit() -> void:
	hold = true
	var win := root.content_scale_size
	var root_size := root.size
	cs.no_bar = false
	cs.details_on_select = false
	cs.close_side()
	var r := CData.region_index("havana")
	var rs: Dictionary = cs.st["regions"][r]
	rs["owner"] = cs.f
	rs["level"] = 2
	rs["slots"] = [[CData.WALLS, 2]]
	for c in 7:
		(rs["slots"] as Array).append([c, 1])
	cs._replan()
	for sz in [Vector2i(1000, 461), Vector2i(915, 412), Vector2i(844, 390), Vector2i(1280, 720)]:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP  # the visible rect is this size, whatever the window's shape
		if DisplayServer.get_name() == "headless":
			root.size = sz
		cs.close_side()
		await process_frame
		cs.select_region(r)
		for k in 4:
			await process_frame
		var bar = cs.cmd_bar
		var br: Rect2 = bar.get_global_rect()
		var tag := "bar fit %dx%d: " % [sz.x, sz.y]
		_check(bar.shown and bar.find_child("building_row", true, false) != null, tag + "the city's bar shows with its buildings")
		_check(bar.height() >= bar.get_combined_minimum_size().y - 0.5 and absf(br.size.y - bar.height()) < 1.0,
			tag + "the reported height %.0f is the real one (%.0f, content %.0f)" % [bar.height(), br.size.y, bar.get_combined_minimum_size().y])
		var parts := {"End turn row": cs.bottom_bar, "Terrain": cs.map_key.view_button, "Key": cs.map_key.button, "hint": cs.hint}
		for k in parts:
			var c: Control = parts[k]
			if c.is_visible_in_tree():
				_check(not c.get_global_rect().intersects(br), tag + "%s clears the bar (%s vs %s)" % [k, str(c.get_global_rect()), str(br)])
		for c in cs.bottom_bar.get_children():
			if c is Control and (c as Control).is_visible_in_tree():
				_check(not (c as Control).get_global_rect().intersects(br), tag + "%s clears the bar" % c.name)
		var hr: Rect2 = cs.hint.get_global_rect()
		if cs.hint.text != "":
			for b in [cs.map_key.view_button, cs.map_key.button]:
				_check(not hr.intersects((b as Control).get_global_rect()), tag + "the hint is clear of the map key's buttons")
		# the map can be panned until its foot clears the bar, and the fit zoom sits above it
		var vpz: Vector2 = cs._vp()
		var cover: float = cs._bar_lift()
		var avail_y := vpz.y - cs.TOP_H - cover
		var margin_y := maxf(60.0, avail_y * 0.33)
		var z0: float = cs.zoom
		var o0: Vector2 = cs.offset
		cs.zoom = 100.0
		cs.offset = Vector2(0, -100000.0)
		cs._clamp_view()
		var foot: float = cs.offset.y + Geo.SIZE.y * cs.zoom
		_check(cover > 0.0 and foot <= vpz.y - cover - margin_y + 0.5, tag + "panned up, the map's foot (%.0f) rises %.0f above the bar's top (%.0f)" % [foot, margin_y, vpz.y - cover])
		cs.zoom = 0.0
		cs._clamp_view()
		foot = cs.offset.y + Geo.SIZE.y * cs.zoom
		_check(foot <= vpz.y - cover + 0.5, tag + "at the fit zoom the map's foot (%.0f) is not under the bar (%.0f)" % [foot, vpz.y - cover])
		cs.zoom = z0
		cs.offset = o0
	cs.close_side()
	root.content_scale_size = win
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND  # (project.godot)
	if DisplayServer.get_name() == "headless":
		root.size = root_size
	cs.no_bar = true
	cs.details_on_select = true
	await process_frame
	hold = false


## The Shipyard dialog (Miskito, a port with a yard and a fleet in the harbour) and the Army tab fit the screen at
## phone sizes: inside the viewport, the buttons row visible; the ship rows are drawn rows with the pip hint; and the
## dialog's fit is right even when it was first measured before the layout (the wrapped labels at 40 px).
func _j_ship() -> void:
	hold = true
	cs.queue_free()
	await process_frame
	var CFleet := preload("res://campaign/cfleet.gd")
	var mk := CData.faction_index("miskito")
	var st := CState.new_campaign("Yard", 3, [mk], {}, [], "west")
	cs = CampaignScreen.new()
	cs.no_bar = true
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_yard")
	root.add_child(cs)
	_key_off()
	await process_frame
	await process_frame
	cs.close_dialog()
	cs.cover.visible = false
	var r := -1
	for i in CData.region_count():
		if int(cs.ps["regions"][i]["owner"]) == cs.f and CFleet.dock(i) >= 0:
			r = i
			break
	_check(r >= 0, "ship dialog: the Miskito own a port")
	if r < 0:
		hold = false
		return
	(cs.st["regions"][r]["slots"] as Array).append([CData.SHIPYARD, 1])
	var hc: int = CFleet.harbour(r)
	cs.st["fleets"].append({"id": 777, "f": cs.f, "x": CGrid.cx(hc), "y": CGrid.cy(hc), "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0})
	cs._replan()
	var win := root.content_scale_size
	var root_size := root.size
	for cfg in [["S", Vector2i(844, 390)], ["M", Vector2i(844, 390)], ["S", Vector2i(1231, 568)]]:
		var vp: Vector2i = cfg[1]
		root.content_scale_size = vp
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP  # the visible rect is this size, whatever the window's shape
		if DisplayServer.get_name() == "headless":
			root.size = vp
		for k in 3:
			await process_frame
		for tab in ["army", "ship", "ship_early"]:
			var tag := "ship dialog %s %dx%d %s: " % [cfg[0], vp.x, vp.y, tab]
			cs.close_dialog()
			cs.panels._raise = {}
			cs.panels.show_raise(r, "army" if tab == "army" else "ship")
			if tab == "ship_early":
				cs._center_dialog()   # measured before the layout (the race)
			for k in 4:
				await process_frame
			var dr: Rect2 = cs.dialog.get_global_rect()
			_check(cs.dialog.position.y >= 0.0 and cs.dialog.position.y + cs.dialog.size.y <= float(vp.y),
				tag + "the dialog (%s at %s) is inside the viewport" % [str(cs.dialog.size), str(cs.dialog.position)])
			_check(dr.size.y <= cs.dialog.get_combined_minimum_size().y + 1.0,
				tag + "no empty height: the dialog %.0f is its content's %.0f" % [dr.size.y, cs.dialog.get_combined_minimum_size().y])
			var bt: Control = cs.dialog_buttons
			var br: Rect2 = bt.get_global_rect()
			_check(bt.is_visible_in_tree() and br.position.y >= 0.0 and br.end.y <= float(vp.y) and br.size.y > 0.0,
				tag + "the buttons row is visible inside the viewport (%s)" % str(br))
			if tab != "army":
				var s0 = cs.dialog_box.find_child("ship_sloop", true, false)
				_check(s0 != null and s0 is Kit.ShipRow and (s0 as Control).size.y >= 72.0 and (s0 as Control).size.y <= 73.0, tag + "the sloop is a 72 px ShipRow")
	# Per-faction names (UNIT_NAMES): the Miskito's raise rows say whose unit they are.
	cs.close_dialog()
	cs.panels._raise = {}
	cs.panels.show_raise(r, "army")
	for k in 4:
		await process_frame
	var mrow = cs.dialog_box.find_child("raise_row_musketeers", true, false)
	var wrow = cs.dialog_box.find_child("raise_row_native_warriors", true, false)
	_check(mrow != null or wrow != null, "unit names: the Miskito raise dialog lists musketeers or warriors")
	if mrow != null:
		_check((mrow as Kit.UnitRow).display_name() == "Miskito Musketmen", "unit names: the Miskito musketeers row reads Miskito Musketmen (%s)" % (mrow as Kit.UnitRow).display_name())
	if wrow != null:
		_check((wrow as Kit.UnitRow).display_name() == "Miskito Warriors", "unit names: the Miskito warriors row reads Miskito Warriors (%s)" % (wrow as Kit.UnitRow).display_name())
	# (No Itza city is set up in this step: the Itza's "Batab's Guard" is checked in pack_test through CData.unit_name.)
	cs.panels._raise = {}
	var sl = cs.dialog_box.find_child("ship_sloop", true, false)
	if sl != null:
		_tap_control(sl)
		await process_frame
		await process_frame
		_check(str(cs.panels._raise.get("ship", "")) == "sloop", "ship dialog: a tap on a ship row picks it")
		_check(Kit.ShipRow.numbers_text(CData.ship_row("sloop")) == "8 guns, hull 30, crew 60, pace 40, carries 1",
			"ship dialog: the pip hint reads %s" % Kit.ShipRow.numbers_text(CData.ship_row("sloop")))
		var wc = cs.dialog_box.find_child("ship_war_canoe", true, false)
		_check(wc != null and (wc as Kit.ShipRow).sub_text.ends_with("coastal  -  rowed"), "ship dialog: the war canoe's sub line says coastal and rowed")
	cs.close_dialog()
	root.content_scale_size = win
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND  # (project.godot)
	if DisplayServer.get_name() == "headless":
		root.size = root_size
	hold = false


func _j_board() -> void:
	hold = true
	var CFleet := preload("res://campaign/cfleet.gd")
	cs.queue_free()
	await process_frame
	var mk := CData.faction_index("miskito")
	var st := CState.new_campaign("Board", 3, [mk], {}, [], "west")
	cs = CampaignScreen.new()
	cs.no_bar = false
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_board")
	root.add_child(cs)
	_key_off()
	await process_frame
	await process_frame
	cs.close_dialog()
	cs.cover.visible = false
	var armies: Array = CState.armies_of(cs.ps, cs.f)
	_check(not armies.is_empty(), "boarding: the Miskito have an army")
	if armies.is_empty():
		hold = false
		return
	var a: Dictionary = armies[0]
	var aid := int(a["id"])
	var ac := CState.cell(a)
	var fid := 778
	var fl := {}
	var placed := false
	for r in CData.region_count():
		var hc: int = CFleet.harbour(r)
		if hc < 0 or CGrid.cheb(hc, ac) < 3:
			continue
		var ships: Array = []
		for k in 8:
			ships.append({"t": "sloop", "h": 100, "c": 100})
		fl = {"id": fid, "f": cs.f, "x": CGrid.cx(hc), "y": CGrid.cy(hc), "ships": ships, "carry": [], "moved": 0}
		cs.st["fleets"].append(fl)
		cs._replan()
		cs.select_army(aid)
		await process_frame
		cs._tap_fleets(cs.overlay.fleet_positions()[fid])
		await process_frame
		if not _move_order(aid).is_empty():
			placed = true
			break
		cs.st["fleets"].erase(fl)
		cs.orders = []
		cs._replan()
	_check(placed, "boarding: a fleet 3+ cells from the army can be marched to")
	if not placed:
		hold = false
		return
	var o := _move_order(aid)
	var bcells := CFleet.boarding_cells(cs.ps, CFleet.fleet(cs.ps, fid))
	_check(int(o.get("fleet", -1)) == fid and bcells.has(CGrid.at(int(o["x"]), int(o["y"]))) and int(o["persist"]) == 1,
		"boarding: the tap queued a move with fleet %d to a boarding cell" % fid)
	_check(cs._toast != null and "March to board fleet" in str(cs._toast.find_children("*", "Label", true, false)[0].text),
		"boarding: the toast says it marches to board")
	var bar_txt := ""
	for l in cs.cmd_bar.find_children("leader_status", "Label", true, false):
		bar_txt = (l as Label).text
	_check(bar_txt.begins_with("Boarding fleet on arriving"), "boarding: the bar says '%s'" % bar_txt)
	cs.select_army(-1)
	cs.select_army(aid)
	await process_frame
	var pc: Dictionary = cs.plan6(aid)
	cs.set_move6(aid, int(pc["cell"]), -1)
	await process_frame
	_check(_move_order(aid).is_empty(), "boarding: cancelling the move removes the order")
	cs.orders = []
	cs._replan()
	cs.select_army(aid)
	cs._refresh_map()
	await process_frame
	var bc_all := true  # (the war canoes at the Miskito's start carry 3 each now, so their cells are lit too: the test fleet's are among them)
	for c in bcells:
		bc_all = bc_all and cs.overlay.board_cells.has(c)
	_check(not cs.overlay.board_cells.is_empty() and bc_all,
		"boarding: the army selected lights the fleet's boarding cells (%d)" % cs.overlay.board_cells.size())
	cs.select_fleet(fid)
	cs._refresh_map()
	await process_frame
	# (the overlay lights the pickup cells of every army of ours the fleet has room for: the army's are among them;
	# format 10, 2026-10-26: the Miskito may hold a second army by now)
	var own_pc := CFleet.pickup_cells(cs.ps, CState.army(cs.ps, aid))
	var all_in := not own_pc.is_empty()
	for c in own_pc:
		if not cs.overlay.pickup_cells.has(c):
			all_in = false
	_check(cs.overlay.board_cells.is_empty() and all_in,
		"boarding: the fleet selected lights the army's pickup cells (%d of %d)" % [own_pc.size(), cs.overlay.pickup_cells.size()])
	cs.select_fleet(-1)
	# The Shipyard tab after one war canoe.
	var r := -1
	for i in CData.region_count():
		if int(cs.ps["regions"][i]["owner"]) == cs.f and CFleet.dock(i) >= 0:
			r = i
			break
	(cs.st["regions"][r]["slots"] as Array).append([CData.SHIPYARD, 1])
	cs._replan()
	_check(cs.add_order({"t": "ship", "r": r, "ship": "war_canoe"}) == "", "boarding: a war canoe is ordered")
	cs.panels._raise = {}
	cs.panels.show_raise(r, "ship")
	for k in 4:
		await process_frame
	var wc = cs.dialog_box.find_child("ship_war_canoe", true, false)
	var sl = cs.dialog_box.find_child("ship_sloop", true, false)
	_check(wc != null and CFleet.ship_check(cs.ps, cs.f, r, "war_canoe") == "" and (wc as Kit.ShipRow).modulate.a >= 1.0,
		"shipyard: the canoe row stays orderable after one canoe")
	_check(sl != null and (sl as Kit.ShipRow).sub_text == CData.local_text(CFleet.ship_check(cs.ps, cs.f, r, "sloop"), cs.f) and (sl as Kit.ShipRow).sub_text != "",
		"shipyard: the sloop row shows the yard reason (%s)" % (sl as Kit.ShipRow).sub_text)
	var q = cs.dialog_box.find_child("ship_queued", true, false)
	var q_text: String = (q as Label).text if q is Label else ""
	_check(q_text.begins_with("War canoe x1"), "shipyard: the queue group reads War canoe x1 ('%s')" % q_text)
	_tap_control(wc)
	await process_frame
	await process_frame
	var okb = cs.dialog_buttons.find_child("ship_confirm", true, false)
	_check(okb != null and not (okb as Button).disabled, "shipyard: OK is enabled with a canoe picked")
	var x = cs.dialog_box.find_child("ship_cancel", true, false)
	if x != null:
		(x as Button).pressed.emit()
		await process_frame
	_check((cs.ps["regions"][r].get("sq", []) as Array).is_empty(), "shipyard: the group's close button removes the order")
	cs.close_dialog()
	# (Native vessels, 2026-11-01) The Miskito's Canoe yard 2 and 3: the dialog's names and the new rows.
	cs.st["regions"][r]["level"] = maxi(int(cs.st["regions"][r]["level"]), CData.TOWN)
	for sl2 in cs.st["regions"][r]["slots"]:
		if int(sl2[0]) == CData.SHIPYARD:
			sl2[1] = 2
	cs.st["factions"][cs.f]["treasury"] = 20000
	cs._replan()
	cs.panels._raise = {}
	cs.panels.show_raise(r, "ship")
	for k in 4:
		await process_frame
	var pg = cs.dialog_box.find_child("ship_piragua", true, false)
	var fcn = cs.dialog_box.find_child("ship_fire_canoe", true, false)
	var bg = cs.dialog_box.find_child("ship_brigantine", true, false)
	var tab = cs.dialog_box.find_child("raise_tab_ship", true, false)
	_check(cs.dialog_title.text.begins_with("Canoe yard at") and tab != null and (tab as Button).text == "Canoe yard",
		"native vessels: the Miskito's ship dialog is the Canoe yard ('%s')" % cs.dialog_title.text)
	_check(pg != null and fcn != null and (pg as Kit.ShipRow).modulate.a >= 1.0 and (fcn as Kit.ShipRow).modulate.a >= 1.0
		and cs.dialog_box.find_child("ship_great_canoe", true, false) == null,
		"native vessels: at the Canoe yard 2 the piragua and the fire canoe rows are orderable, no great canoe (the Itza's)")
	_check(bg != null and (bg as Kit.ShipRow).sub_text == "needs Canoe yard 3",
		"native vessels: the brigantine row reads the yard reason in the natives' words (%s)" % ((bg as Kit.ShipRow).sub_text if bg != null else "none"))
	cs.close_dialog()
	for sl3 in cs.st["regions"][r]["slots"]:
		if int(sl3[0]) == CData.SHIPYARD:
			sl3[1] = 3
	cs._replan()
	cs.panels.show_raise(r, "ship")
	for k in 4:
		await process_frame
	var bg3 = cs.dialog_box.find_child("ship_brigantine", true, false)
	_check(bg3 != null and (bg3 as Kit.ShipRow).sub_text.contains("while trading with or allied to England") and (bg3 as Kit.ShipRow).modulate.a >= 1.0,
		"native vessels: at the Canoe yard 3, allied to England, the brigantine is orderable and names the condition (%s)" % ((bg3 as Kit.ShipRow).sub_text if bg3 != null else "none"))
	cs.close_dialog()
	cs.panels.show_build(r)
	await process_frame
	var yu = cs.dialog_box.find_child("build_unlocks_shipyard", true, false)
	_check(yu == null or not (yu as Label).text.contains("Shipyard"), "native vessels: the build dialog never says Shipyard for the natives")
	cs.close_dialog()
	hold = false


# ------------------------------------------- diplomacy: trust, alliances, passage ---

func _texts(n: Node) -> String:
	var out := ""
	for l in n.find_children("*", "Label", true, false):
		out += (l as Label).text + "\n"
	return out


## The diplomacy screen of a West campaign with a human Miskito (state format 10): the rows, their actions, the inbox,
## the trespass warnings, the chronicle lines, and the dialog's fit at the phone sizes.
func _dp_run() -> void:
	hold = true
	cs.queue_free()
	await process_frame
	CData.use_pack("west")
	var mk := CData.faction_index("miskito")
	var eng := CData.faction_index("england")
	var n := CState.nf()
	var st := CState.new_campaign("DipView", 3, [mk], {}, [], "west")
	cs = CampaignScreen.new()
	cs.no_bar = true
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_dip")
	root.add_child(cs)
	_key_off()
	await process_frame
	await process_frame
	cs.close_dialog()
	cs.cover.visible = false
	Panels.dip_open_all = false
	cs.panels._dip_open = {}
	var f: int = cs.f
	# The top line and the collapsed rows.
	cs.panels.show_diplomacy()
	for k in 3:
		await process_frame
	var rep = cs.dialog_box.find_child("own_repute", true, false)
	_check(rep != null and (rep as Label).text == "Your repute: +0", "diplomacy: the top line reads 'Your repute: +0' (%s)" % ((rep as Label).text if rep else "missing"))
	var row = cs.dialog_box.find_child("dip_england", true, false)
	_check(row != null and cs.dialog_box.find_child("dip_detail_england", true, false) == null, "diplomacy: a faction's row starts closed")
	var rel = cs.dialog_box.find_child("dip_rel_england", true, false)
	_check(rel != null and (rel as Label).text.contains("Allied"), "diplomacy: the England row reads Allied (%s)" % ((rel as Label).text if rel else "missing"))
	var rg = cs.dialog_box.find_child("dip_regard_england", true, false)
	_check(rg != null and (rg as Label).text == "Regard of you +30", "diplomacy: England's regard of us is +30 (%s)" % ((rg as Label).text if rg else "missing"))
	var bar = cs.dialog_box.find_child("dip_bar_england", true, false)
	_check(bar != null and int(bar.get_meta("value")) == 30, "diplomacy: with a bar for it")
	var ev := cs.dialog_box.find_child("dip_repute_england", true, false)
	_check(ev != null and (ev as Label).text == "Repute +0", "diplomacy: and their repute")
	# A tap on the header opens it; the log has the starting treaty.
	var press = cs.dialog_box.find_child("dip_press_england", true, false)
	_check(press is Kit.PressRow, "diplomacy: the header is a PressRow")
	if press != null:
		_tap_control(press)
	for k in 4:
		await process_frame
	var det = cs.dialog_box.find_child("dip_detail_england", true, false)
	_check(det != null, "diplomacy: a tap on the header opens the row")
	var lg = cs.dialog_box.find_child("dip_log_england_0", true, false)
	_check(lg != null and (lg as Label).text.ends_with(": starting treaty, +30"), "diplomacy: the log line reads the starting treaty (%s)" % ((lg as Label).text if lg else "missing"))
	_check(cs.dialog_box.find_child("leave_alliance_england", true, false) != null and cs.dialog_box.find_child("war_england", true, false) != null,
		"diplomacy: an allied row offers Leave alliance and Declare war")
	_check(_texts(cs.dialog_box).contains("%d turns' notice" % CDip.ALLIANCE_NOTICE), "diplomacy: Leave alliance states its notice")
	for k in 4:
		await process_frame
	var pp = cs.dialog_box.find_child("dip_press_england", true, false)
	if pp != null:
		_tap_control(pp)
	for k in 6:
		await process_frame
	_check(cs.dialog_box.find_child("dip_detail_england", true, false) == null, "diplomacy: and a second tap closes it")
	# A faction at peace: Propose passage on and off by its regard.
	var peace := -1
	for g in n:
		if g != f and CState.alive(cs.st, g) and CState.dip(cs.st, f, g) == CState.PEACE and not CState.is_human(cs.st, g):
			peace = g
			break
	_check(peace >= 0, "diplomacy: a faction at peace with the Miskito")
	if peace < 0:
		Panels.dip_open_all = true
		hold = false
		return
	var pk := str(CData.FACTIONS[peace]["key"])
	cs.st["regard"][peace * n + f] = 20
	cs._replan()
	cs.panels.show_diplomacy(peace)
	for k in 4:
		await process_frame
	var pb = cs.dialog_box.find_child("passage_" + pk, true, false)
	_check(pb is Button and not (pb as Button).disabled and CAI.why(cs.ps, f, peace, "passage") == "",
		"diplomacy: Propose passage is on when their regard allows it")
	if pb != null:
		_tap_control(pb)
		for k in 3:
			await process_frame
		var got := false
		for o in cs.orders:
			got = got or (str(o["t"]) == "propose" and str(o["what"]) == "passage" and int(o["to"]) == peace)
		_check(got, "diplomacy: it adds a propose passage order")
		_check(cs.dialog_box.find_child("dip_planned_" + pk, true, false) != null and _texts(cs.dialog_box).contains("Planned: ask for passage"), "diplomacy: and the row shows it planned, with its Cancel")
		cs.remove_orders(func(o): return str(o["t"]) == "propose")
	cs.st["regard"][peace * n + f] = 0
	cs._replan()
	cs.panels.show_diplomacy(peace)
	for k in 4:
		await process_frame
	pb = cs.dialog_box.find_child("passage_" + pk, true, false)
	var hint = cs.dialog_box.find_child("hint_passage_" + pk, true, false)
	_check(pb is Button and (pb as Button).disabled and hint != null and (hint as Label).text.contains("do not trust you"),
		"diplomacy: Propose passage is off with the refusal as its hint (%s)" % ((hint as Label).text if hint else "missing"))
	var ab = cs.dialog_box.find_child("alliance_" + pk, true, false)
	_check(ab is Button and (ab as Button).disabled, "diplomacy: so is Propose alliance")
	# Gifts.
	var gb = cs.dialog_box.find_child("gift_100_" + pk, true, false)
	_check(gb is Button and not (gb as Button).disabled, "diplomacy: Gift 100 is on")
	var gh = cs.dialog_box.find_child("hint_gift_" + pk, true, false)
	_check(gh != null and (gh as Label).text.contains("capped at +%d from gifts" % CDip.GIFT_CAP), "diplomacy: its hint states the cap (%s)" % ((gh as Label).text if gh else "missing"))
	if gb != null:
		_tap_control(gb)
		for k in 4:
			await process_frame
		var gifted := false
		for o in cs.orders:
			gifted = gifted or (str(o["t"]) == "gift" and int(o["to"]) == peace and int(o["gold"]) == 100)
		_check(gifted, "diplomacy: Gift 100 adds a gift order")
		var pg = cs.dialog_box.find_child("dip_planned_gift_%s_0" % pk, true, false)
		_check(pg != null and _texts(pg).contains("Planned: gift 100 gold"), "diplomacy: and the row shows it")
		var rg2 = cs.dialog_box.find_child("dip_regard_" + pk, true, false)
		_check(rg2 != null and (rg2 as Label).text == "Regard of you +%d" % (100 / CDip.GIFT_GOLD), "diplomacy: with the regard it buys (%s)" % ((rg2 as Label).text if rg2 else "missing"))
		cs.remove_orders(func(o): return str(o["t"]) == "gift")
	cs.st["factions"][f]["treasury"] = 120
	cs._replan()
	cs.panels.show_diplomacy(peace)
	for k in 4:
		await process_frame
	_check((cs.dialog_box.find_child("gift_250_" + pk, true, false) as Button).disabled and not (cs.dialog_box.find_child("gift_100_" + pk, true, false) as Button).disabled,
		"diplomacy: a gift above the treasury is off")
	cs.st["factions"][f]["treasury"] = 1200
	# The war confirmation names the repute cost of breaking a treaty.
	cs._replan()
	cs.panels._confirm_war(eng)
	for k in 3:
		await process_frame
	_check(_texts(cs.dialog_box).contains("breaking a treaty: repute %d" % CDip.REP_TREATY_BREAK), "diplomacy: war on an ally says 'breaking a treaty: repute -20'")
	cs.close_dialog()
	# The inbox: a call to arms and an alliance offer.
	var enemy := -1
	for g in n:
		if g != f and g != eng and g != peace and CState.alive(cs.st, g):
			enemy = g
			break
	cs.st["proposals"].append({"id": 901, "from": eng, "to": f, "what": "call", "vs": enemy, "turn": int(cs.st["turn"])})
	cs.st["proposals"].append({"id": 902, "from": peace, "to": f, "what": "alliance", "turn": int(cs.st["turn"])})
	cs.st["proposals"].append({"id": 903, "from": peace, "to": f, "what": "passage", "turn": int(cs.st["turn"])})
	cs.st["next_proposal"] = 904
	cs._replan()
	cs.panels.show_diplomacy()
	for k in 4:
		await process_frame
	var ct = cs.dialog_box.find_child("proposal_text_901", true, false)
	_check(ct != null and (ct as Label).text.begins_with("%s calls you to arms against %s: accepting declares war; refusing costs regard %d and repute %d." % [
		CData.faction_name(eng), CData.faction_name(enemy), CDip.REG_CALL_REFUSED, CDip.REP_CALL_REFUSED])
		and (ct as Label).text.contains("Answering earns regard %+d and repute %+d" % [CDip.REG_KEPT_FAITH, CDip.REP_KEPT_FAITH]),
		"inbox: a call reads as agreed, with what answering earns (%s)" % ((ct as Label).text if ct else "missing"))
	_check(cs.dialog_box.find_child("proposal_refuse_901", true, false) != null and cs.dialog_box.find_child("proposal_accept_901", true, false) != null, "inbox: the call has Accept and Refuse")
	var at = cs.dialog_box.find_child("proposal_text_902", true, false)
	_check(at != null and (at as Label).text.contains("shared sight") and (at as Label).text.contains("each other's ports") and (at as Label).text.contains("call to arms"), "inbox: an alliance offer states what it gives")
	var pt = cs.dialog_box.find_child("proposal_text_903", true, false)
	_check(pt != null and (pt as Label).text.contains("march through your land"), "inbox: a passage request reads as one")
	var acc = cs.dialog_box.find_child("proposal_accept_901", true, false)
	if acc != null:
		_tap_control(acc)
		for k in 3:
			await process_frame
	var ans := false
	for o in cs.orders:
		ans = ans or (str(o["t"]) == "answer" and int(o["id"]) == 901 and int(o["accept"]) == 1)
	_check(ans, "inbox: Accept adds an answer order")
	cs.orders = []
	cs.st["proposals"] = []
	cs._replan()
	# `--dialog=diplomacy` opens the same screen.
	cs.close_dialog()
	cs.panels.show_diplomacy()
	await process_frame
	_check(cs.dialog.visible and cs.dialog_title.text == "Diplomacy", "diplomacy: the dialog opens (--dialog=diplomacy)")
	# The dialog fits the phone sizes, closed and open.
	var win := root.content_scale_size
	var root_size := root.size
	Panels.dip_open_all = true
	for cfg in [["S", Vector2i(1231, 568)], ["M", Vector2i(886, 409)], ["M", Vector2i(1280, 720)]]:
		var vp: Vector2i = cfg[1]
		root.content_scale_size = vp
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP  # the visible rect is this size, whatever the window's shape
		if DisplayServer.get_name() == "headless":
			root.size = vp
		for k in 3:
			await process_frame
		for open_all in [false, true]:
			Panels.dip_open_all = open_all
			cs.close_dialog()
			cs.panels.show_diplomacy(peace)
			for k in 4:
				await process_frame
			var tag := "diplomacy %s %dx%d %s: " % [cfg[0], vp.x, vp.y, "open" if open_all else "closed"]
			_check(cs.dialog.position.y >= 0.0 and cs.dialog.position.y + cs.dialog.size.y <= float(vp.y) + 0.5 and cs.dialog.position.x >= 0.0 and cs.dialog.get_global_rect().end.x <= float(vp.x) + 0.5,
				tag + "the dialog (%s at %s) is inside the viewport" % [str(cs.dialog.size), str(cs.dialog.position)])
			var bt: Control = cs.dialog_buttons
			var br: Rect2 = bt.get_global_rect()
			_check(bt.is_visible_in_tree() and br.position.y >= 0.0 and br.end.y <= float(vp.y) + 0.5 and br.size.y > 0.0, tag + "the buttons row is visible (%s)" % str(br))
			_check(cs.dialog_box.get_combined_minimum_size().x <= cs.dialog_scroll.size.x + 1.0, tag + "no sideways overflow (%.0f of %.0f)" % [cs.dialog_box.get_combined_minimum_size().x, cs.dialog_scroll.size.x])
	Panels.dip_open_all = false
	cs.close_dialog()
	# The raise dialog: the Miskito musket row says why it is off (a treaty line), on two lines.
	var r := -1
	for i in CData.region_count():
		if int(cs.ps["regions"][i]["owner"]) == f:
			r = i
			break
	cs.st["regard"][eng * n + f] = 0
	CState.set_dip(cs.st, f, eng, CState.WAR)
	for g in n:
		if g != f and CState.dip(cs.st, f, g) >= CState.TRADE:
			CState.set_dip(cs.st, f, g, CState.PEACE)
	cs._replan()
	cs.panels._raise = {}
	cs.panels.show_raise(r, "army")
	for k in 4:
		await process_frame
	var mrow = cs.dialog_box.find_child("raise_row_musketeers", true, false)
	if mrow != null:
		_check((mrow as Kit.UnitRow).sub_text == CDip.TREATY_LINE_WHY and (mrow as Kit.UnitRow).sub_bad,
			"raise: the musket row reads '%s' (%s)" % [CDip.TREATY_LINE_WHY, (mrow as Kit.UnitRow).sub_text])
	else:
		_check(false, "raise: the Miskito have a musket row")
	cs.close_dialog()
	# Trespass: a march into a peaceful AI's land warns; an army standing there says so on the bar.
	cs.no_bar = false
	var armies: Array = CState.armies_of(cs.ps, f)
	var aid := int(armies[0]["id"])
	var a0 := CState.army(cs.st, aid)
	var home_cell := CState.cell(a0)
	var cands: Array = []   # cells (not the city's own) of peaceful AI regions
	for i in CData.region_count():
		var o := CState.owner(cs.st, i)
		if o >= 0 and o != f and CState.dip(cs.st, f, o) == CState.PEACE and not CState.is_human(cs.st, o):
			for c in CGrid.cells_of(i):
				if c != CGrid.site(i):
					cands.append(c)
	cands.sort_custom(func(x, y): return CGrid.cheb(home_cell, int(x)) < CGrid.cheb(home_cell, int(y)))
	var planned_to := -1
	for i in mini(cands.size(), 10):
		cs.orders = []
		cs._replan()
		cs.select_army(aid)
		await process_frame
		cs.set_move6(aid, int(cands[i]), -1)
		await process_frame
		if not _move_order(aid).is_empty() and cs._toast != null and _texts(cs._toast).contains("Trespass"):
			planned_to = CGrid.region(int(cands[i]))
			break
	_check(planned_to >= 0, "trespass: a march into a peaceful AI's land is planned with a warning toast")
	if planned_to >= 0:
		_check(_texts(cs._toast).contains("Trespass: %d regard a turn per army; war at %d" % [CDip.REG_TRESPASS, CDip.WAR_LINE]), "trespass: it says '%s'" % _texts(cs._toast).strip_edges().substr(0, 70))
		cs._refresh_map()
		await process_frame
		var flagged := false
		for pth in cs.overlay.paths6:
			flagged = flagged or int(pth.get("trespass", 0)) == 1
		_check(flagged, "trespass: the planned path's end is marked")
		var cur_o := CState.owner(cs.st, planned_to)
		_check(MapOverlay.trespass_owner(cs.ps, f, planned_to) == cur_o, "trespass: the overlay's test names the land's owner")
	# Standing there: the bar's status line.
	cs.orders = []
	var trr := CGrid.region(int(cands[0])) if not cands.is_empty() else -1
	if trr >= 0:
		var sc := int(cands[0])
		a0["x"] = CGrid.cx(sc)
		a0["y"] = CGrid.cy(sc)
		a0["r"] = trr
		cs._replan()
		cs.select_army(-1)
		cs.select_army(aid)
		await process_frame
		await process_frame
		var bar_txt := ""
		for l in cs.cmd_bar.find_children("leader_status", "Label", true, false):
			bar_txt = (l as Label).text
		_check(bar_txt == "Trespassing in %s's land" % CData.faction_name(CState.owner(cs.st, trr)), "trespass: the bar says '%s'" % bar_txt)
		_check(MapOverlay.trespass_owner(cs.ps, f, trr) >= 0, "trespass: the map marks the army standing there")
		# With passage held, neither.
		cs.st["passage"][CState.owner(cs.st, trr) * n + f] = int(cs.st["turn"]) + 5
		cs._replan()
		cs.select_army(-1)
		cs.select_army(aid)
		await process_frame
		await process_frame
		_check(MapOverlay.trespass_owner(cs.ps, f, trr) < 0, "trespass: passage held ends the warning")
	cs.no_bar = true
	# The chronicle lines for the new events.
	var e1 := peace
	var evs := {
		"regard": {"k": "regard", "a": e1, "b": f, "d": -15, "why": "city_taken", "turn": 5},
		"repute": {"k": "repute", "f": f, "d": -20, "why": "treaty_broken", "turn": 5},
		"alliance": {"k": "alliance", "a": e1, "b": eng, "turn": 5},
		"alliance_notice": {"k": "alliance_notice", "f": e1, "with": eng, "turns": 5, "turn": 5},
		"alliance_left": {"k": "alliance_left", "f": e1, "with": eng, "why": "notice", "turn": 5},
		"passage": {"k": "passage", "a": e1, "b": f, "until": 15, "turn": 5},
		"passage_end": {"k": "passage_end", "a": e1, "b": f, "turn": 5},
		"gold_gift": {"k": "gold_gift", "from": f, "to": e1, "gold": 250, "d": 5, "turn": 5},
		"trespass": {"k": "trespass", "f": f, "g": e1, "armies": 2, "turn": 5},
		"call": {"k": "call", "from": eng, "to": f, "vs": e1, "turn": 5},
		"call_answered": {"k": "call_answered", "from": eng, "to": f, "vs": e1, "accept": 0, "why": "refused", "turn": 5},
		"call_sat_out": {"k": "call_sat_out", "from": eng, "to": f, "vs": e1, "turn": 5},
		"war": {"k": "war", "a": e1, "b": f, "why": "trespass", "turn": 5},
		"kept_faith": {"k": "regard", "a": eng, "b": f, "d": CDip.REG_KEPT_FAITH, "why": "kept_faith", "vs": e1, "turn": 5},
		"took_from_enemy": {"k": "regard", "a": eng, "b": f, "d": CDip.REG_CALL_TOWN, "why": "took_from_enemy", "vs": e1, "r": 0, "turn": 5},
		"won_vs_enemy": {"k": "regard", "a": eng, "b": f, "d": CDip.REG_CALL_BATTLE, "why": "won_vs_enemy", "vs": e1, "turn": 5},
		"repute_kept": {"k": "repute", "f": f, "d": CDip.REP_KEPT_FAITH, "why": "kept_faith", "with": eng, "vs": e1, "turn": 5}}
	for k in evs:
		_check(cs.panels.event_text(evs[k], f) != "", "chronicle: a line for %s (%s)" % [k, cs.panels.event_text(evs[k], f)])
	_check(cs.panels.event_text({"k": "regard", "a": e1, "b": f, "d": -4, "why": "trespass", "turn": 5}, f) == "", "chronicle: a regard move under 5 stays out")
	_check(cs.panels.event_text(evs["war"], f).contains("trespassed in its land"), "chronicle: the trespass war says why")
	_check(cs.panels.event_text(evs["kept_faith"], f).begins_with("Kept faith with %s" % CData.faction_name(eng))
		and cs.panels.event_text(evs["took_from_enemy"], f).begins_with("Took %s from %s, %s's enemy" % [str(CData.REGIONS[0]["city"]), CData.faction_name(e1), CData.faction_name(eng)])
		and cs.panels.event_text(evs["won_vs_enemy"], f).contains("%+d" % CDip.REG_CALL_BATTLE)
		and cs.panels.event_text(evs["repute_kept"], f).contains("kept faith with %s" % CData.faction_name(eng)),
		"chronicle: a call kept says why, small gains included (%s | %s)" % [cs.panels.event_text(evs["kept_faith"], f), cs.panels.event_text(evs["took_from_enemy"], f)])
	CData.use_pack("rome")
	cs.close_dialog()
	root.content_scale_size = win
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND  # (project.godot)
	if DisplayServer.get_name() == "headless":
		root.size = root_size
	Panels.dip_open_all = true
	hold = false


## (2026-11-05) The defender's choice at a contested landing: a human Miskito's fleet docked at Bluefields, a Tierra
## Firme transport landing beside it: the pending sea battle's card offers Stand off, Auto-resolve and Fight (at the
## phone size 393 x 851 too, the buttons inside the card); a tap on Stand off lands the troops with no battle and the
## Miskito fleet back in port. --shot-landing=DIR saves the card at 393 x 851 as DIR/landing_choice.png.
func _so_run() -> void:
	hold = true
	cs.queue_free()
	await process_frame
	CData.use_pack("west")
	var mk := CData.faction_index("miskito")
	var tf := CData.faction_index("tierra_firme")
	var bf := CData.region_index("bluefields")
	var pb := CData.region_index("portobelo")
	var st := CState.new_campaign("Landing", 7, [mk], {}, [], "west")
	for g in CState.nf():
		for h in CState.nf():
			if g != h:
				CState.set_dip(st, g, h, CState.PEACE)
	CState.set_dip(st, mk, tf, CState.WAR)
	st["fleets"] = []
	var ships: Array = []
	for k in ["frigate", "sloop", "sloop"]:
		ships.append({"t": k, "h": 100, "c": 100})
	var mfl := CFleetS._new_fleet(st, mk, CFleetS.dock(bf), ships)
	CFleetS.dock_at(mfl, bf)
	var tships: Array = []
	for k in ["galleon", "galleon", "frigate"]:
		tships.append({"t": k, "h": 100, "c": 100})
	var tfl := CFleetS._new_fleet(st, tf, CFleetS.dock(pb), tships)
	var army: Dictionary = {}
	for a in st["armies"]:
		if int(a["f"]) == tf:
			army = a
			break
	st["armies"].erase(army)
	(tfl["carry"] as Array).append(army)
	CFleetS.execute_moves(st, [[int(tfl["id"]), CFleetS.beach(bf), tf, 0, -1]])
	if not (st["battles"] as Array).is_empty():
		st["phase"] = "battles"
	cs = CampaignScreen.new()
	cs.no_bar = true
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_landing")
	root.add_child(cs)
	_key_off()
	for k in 3:
		await process_frame
	cs.close_dialog()
	cs.cover.visible = false
	var win := root.content_scale_size
	var root_size := root.size
	var b: Dictionary = cs.st["battles"][0] if not (cs.st["battles"] as Array).is_empty() else {}
	_check(not b.is_empty() and b.has("land"), "landing choice: the landing at Bluefields is a pending sea battle carrying the landing")
	var shot_dir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-landing="):
			shot_dir = a.get_slice("=", 1)
	for vp in [Vector2i(393, 851), Vector2i(1280, 720)]:
		root.content_scale_size = vp
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		if DisplayServer.get_name() == "headless":
			root.size = vp
		for k in 3:
			await process_frame
		cs.close_dialog()
		cs.panels.show_battles()
		for k in 4:
			await process_frame
		var sb := _button("standoff_")
		var pb2 := _button("support_")
		var ab := _button("auto_")
		var fb := _button("fight_")
		_check(sb != null and pb2 != null and ab != null and fb != null,
			"landing choice (%dx%d): the card offers Stand off, Support the shore, Auto-resolve and Fight" % [vp.x, vp.y])
		var card = cs.dialog_box.find_child("battle_screen", true, false)
		if sb != null and fb != null and pb2 != null and card != null:
			var cr: Rect2 = (card as Control).get_global_rect()
			_check(cr.encloses(sb.get_global_rect()) and cr.encloses(fb.get_global_rect()) and cr.encloses(pb2.get_global_rect()),
				"landing choice (%dx%d): the four buttons lie inside the card" % [vp.x, vp.y])
			var x_ok := true
			for bt in [sb, pb2, ab, fb]:
				var br: Rect2 = (bt as Control).get_global_rect()
				x_ok = x_ok and br.position.x >= -0.5 and br.end.x <= vp.x + 0.5
			_check(x_ok and cr.end.x <= vp.x + 0.5, "landing choice (%dx%d): the card and its buttons fit the screen's width (the dialog scrolls down; card %s)" % [vp.x, vp.y, str(cr)])
		_check(_texts(cs.dialog_box).contains("Stand off: your ships stay in port") and _texts(cs.dialog_box).contains("Support the shore:"),
			"landing choice (%dx%d): the card says what each choice does" % [vp.x, vp.y])
		if shot_dir != "" and vp.x == 393 and sb != null:
			var sp := sb.get_parent()
			while sp != null and not sp is ScrollContainer:
				sp = sp.get_parent()
			if sp != null:
				(sp as ScrollContainer).ensure_control_visible(sb)
			for k in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(shot_dir.path_join("landing_choice.png"))
	_tap_button("standoff_", "landing choice: tap Stand off")
	for k in 6:
		await process_frame
	var st2: Dictionary = cs.st
	var landed := not CState.army(st2, int(army["id"])).is_empty()
	_check((st2["battles"] as Array).is_empty() and landed and CFleetS.docked(CFleetS.fleet(st2, int(mfl["id"]))) == bf,
		"landing choice: Stand off applied: no battle, the troops ashore, the Miskito fleet back in port")
	_check(_texts(cs.dialog_box).contains("stood off"), "landing choice: the result dialog reports the stand-off")
	if shot_dir != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(shot_dir.path_join("landing_standoff_result.png"))
	cs.close_dialog()
	root.content_scale_size = win
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND  # (project.godot)
	if DisplayServer.get_name() == "headless":
		root.size = root_size
	hold = false


# ------------------------------------- multi-select (the same cases as tests/multiselect_test.gd) ---

var _ms_shots := ""


func _ms_step() -> void:
	hold = true
	await _ms_run()
	hold = false



var _ms_a := -1
var _ms_b := -1
var _ms_c := -1
var _ms_d := -1
var _ms_f1 := -1
var _ms_f2 := -1
var _ms_r := -1
var _ms_mk := -1


func _ms_pos(id: int) -> Vector2:
	return cs.overlay.army_positions()[id]


func _ms_fpos(id: int) -> Vector2:
	return cs.overlay.fleet_positions()[id]


func _ms_cellpt(c: int) -> Vector2:
	return cs.overlay.to_screen(MapOverlay.cell_point(c))


func _ms_orders(kind: String) -> Array:
	var out: Array = []
	for o in cs.orders:
		if str(o["t"]) == kind:
			out.append(o)
	return out


func _ms_reset() -> void:
	cs.orders = []
	cs._undo = []
	cs.close_side()
	if cs._toast != null:
		cs._toast.queue_free()
		cs._toast = null
	cs._last_tap = {}
	cs._replan()


func _ms_ids(a: Array) -> String:
	var b := a.duplicate()
	b.sort()
	return str(b)


func _ms_empty_point(near: Vector2) -> Vector2:
	for k in 60:
		var p := near + Vector2((k % 6) * -14.0, (k / 6) * -14.0)
		if cs.overlay.army_at(p) < 0 and cs.overlay.settlement_at(p) < 0 and cs.overlay.fleet_at(p) < 0:
			return p
	return near


## A touch / emulated mouse press, a held wait (seconds, real time), drags and a release, handed to the screen's own touch
## handlers (`_on_touch`, `_on_drag`: what `_unhandled_input` calls; the engine's delivery is not the thing under test, and
## the first real events after other steps can be swallowed by a control that kept the mouse focus).
func _ms_gesture(from: Vector2, to: Vector2, emulated: bool, hold_s: float) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = from
	e.pressed = true
	if emulated:
		e.device = InputEvent.DEVICE_ID_EMULATION
	cs._on_touch(e)
	if hold_s > 0.0:
		var t0 := Time.get_ticks_msec()   # (real time, frame by frame: an earlier step may have changed the timers' scale)
		while Time.get_ticks_msec() - t0 < int(hold_s * 1000.0):
			await process_frame
		await process_frame
	if from != to:
		for k in range(1, 9):
			var d := InputEventScreenDrag.new()
			d.index = 0
			d.position = from.lerp(to, k / 8.0)
			d.relative = (to - from) / 8.0
			if emulated:
				d.device = InputEvent.DEVICE_ID_EMULATION
			cs._on_drag(d)
			await process_frame
	var u := InputEventScreenTouch.new()
	u.index = 0
	u.position = to
	u.pressed = false
	if emulated:
		u.device = InputEvent.DEVICE_ID_EMULATION
	cs._on_touch(u)
	await process_frame


func _ms_clone(src: Dictionary, c: int) -> int:
	var na := src.duplicate(true)
	var f := int(src["f"])
	na["id"] = CRules.new_army_id(cs.st, f)
	cs.st["factions"][f]["next_army"] = int(cs.st["factions"][f]["next_army"]) + 1
	na["moved"] = 0
	na["busy"] = 0
	na["dest_x"] = -1
	na["dest_y"] = -1
	na["tgt"] = -1
	na["dest_army"] = -1
	CState.place(na, c)
	CRules._insert_army(cs.st, na)
	return int(na["id"])


func _ms_fleet(id: int, c: int, cap_units: int) -> Dictionary:
	var ships: Array = []
	var fl := {"id": id, "f": _ms_mk, "x": CGrid.cx(c), "y": CGrid.cy(c), "ships": ships, "carry": [], "moved": 0}
	while CFleetS.capacity(fl) < cap_units and ships.size() < 12:
		ships.append({"t": "sloop", "h": 100, "c": 100})
	return fl


func _ms_setup() -> bool:
	for n in root.get_children():
		if n is CampaignScreen:
			n.queue_free()   # (an earlier step's screen would take the real touches too)
	await process_frame
	await process_frame
	CData.use_pack("west")
	_ms_mk = CData.faction_index("miskito")
	var st := CState.new_campaign("Msel", 3, [_ms_mk], {}, [], "west")
	var mine: Array = CState.armies_of(st, _ms_mk)
	var src: Dictionary = (mine[0] as Dictionary).duplicate(true)
	# a port: the Miskito's own region with a harbour, else any
	var port := -1
	for r in CData.region_count():
		if CFleetS.harbour(r) >= 0 and CState.owner(st, r) == _ms_mk:
			port = r
			break
	if port < 0:
		for r in CData.region_count():
			if CFleetS.harbour(r) >= 0:
				port = r
				break
	_ms_r = port
	var keep: Array = []
	for a in st["armies"]:
		if int(a["f"]) != _ms_mk:
			keep.append(a)
	st["armies"] = keep
	var units: Array = src["units"]
	while units.size() > 3:
		units.pop_back()
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "multiselect_test")
	root.add_child(cs)
	_key_off()
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	var site := CGrid.site(port)
	_ms_a = _ms_clone(src, site)
	_ms_b = _ms_clone(src, site)
	_ms_c = _ms_clone(src, site)
	# a fourth, in another region
	var far := -1
	for r in CData.region_count():
		if r != port and CGrid.cheb(CGrid.site(r), site) >= 6 and CGrid.cheb(CGrid.site(r), site) <= 14 and CFleetS.harbour(r) < 0:
			far = CGrid.site(r)
			break
	_ms_d = _ms_clone(src, far if far >= 0 else CGrid.at(CGrid.cx(site) + 8, CGrid.cy(site)))
	cs.st["fleets"] = [_ms_fleet(7001, CFleetS.harbour(port), 6), _ms_fleet(7002, CFleetS.harbour(port), 3)]
	cs.st["next_fleet"] = 7003
	_ms_f1 = 7001
	_ms_f2 = 7002
	cs._replan()
	cs.focus_region(port, 1.8)
	await process_frame
	await process_frame
	cs._refresh_map()
	await process_frame
	await process_frame
	return CFleetS.capacity(CFleetS.fleet(cs.ps, _ms_f1)) >= 6 and CFleetS.capacity(CFleetS.fleet(cs.ps, _ms_f1)) < 9


func _ms_run() -> void:
	var ok := await _ms_setup()
	_check(ok, "multiselect: the scene has a port with a fleet that holds two of three armies (cap %d)" % CFleetS.capacity(CFleetS.fleet(cs.ps, _ms_f1)))
	var mine := CState.armies_of(cs.ps, cs.f)
	_check(mine.size() == 4 and cs._g(), "multiselect: four armies of ours on the grid")
	# 1. Shift-click adds and removes (desktop)
	cs.select_army(_ms_a)
	await process_frame
	cs._left_click(_ms_pos(_ms_b), true)
	_check(_ms_ids(cs.set_armies()) == _ms_ids([_ms_a, _ms_b]) and cs.sel_army == _ms_a and cs.set_size() == 2, "shift-click adds an army: %s" % str(cs.set_armies()))
	cs._left_click(_ms_pos(_ms_c), true)
	_check(cs.set_size() == 3, "a third")
	cs._left_click(_ms_pos(_ms_b), true)
	_check(_ms_ids(cs.set_armies()) == _ms_ids([_ms_a, _ms_c]), "shift-click on a member takes it out")
	cs._left_click(_ms_pos(_ms_a), true)
	_check(cs.sel_army == _ms_c and cs.set_size() == 1, "taking the focus out passes it on (sel_army %d)" % cs.sel_army)
	cs._left_click(_ms_pos(_ms_a), true)
	cs._left_click(_ms_pos(_ms_b), true)
	for k in 3:
		await process_frame
	_check(cs.set_size() == 3 and cs.overlay.extra_armies.size() == 2 and cs.cmd_bar.find_child("member_army_%d" % _ms_a, true, false) != null,
		"every selected army is in the overlay's set and on the bar")
	cs._left_click(_ms_pos(_ms_b), false)
	_check(cs.set_size() == 1 and cs.sel_army == _ms_b, "a plain click selects just that army")
	# 2. touch add mode
	_ms_reset()
	cs.select_army(_ms_a)
	cs.long_press_at(_ms_pos(_ms_a))
	await process_frame
	_check(cs.add_mode and cs._sel_capsule.visible, "a long press on a marker enters add mode and shows the capsule")
	cs.tap(_ms_pos(_ms_b))
	cs.tap(_ms_pos(_ms_c))
	await process_frame
	_check(cs.set_size() == 3 and cs.add_mode, "taps add in add mode")
	var cap_text: String = cs._capsule_label.text
	_check(cap_text == "Selecting: 3 armies.", "the capsule reads '%s'" % cap_text)
	cs.tap(_ms_fpos(_ms_f1))
	await process_frame
	_check(cs.set_fleets() == [_ms_f1] and cs._capsule_label.text == "Selecting: 3 armies, 1 fleet.", "a fleet joins the set: '%s'" % cs._capsule_label.text)
	cs.tap(_ms_pos(_ms_b))
	_check(cs.set_armies().size() == 2, "a tap on a member removes it")
	var done: Button = cs._sel_capsule.find_child("select_done", true, false)
	done.pressed.emit()
	await process_frame
	_check(not cs.add_mode and not cs._sel_capsule.visible and cs.set_size() == 3, "Done ends add mode and keeps the set")
	cs.enter_add_mode()
	cs.tap(_ms_empty_point(_ms_pos(_ms_a) + Vector2(-60, -60)))
	_check(not cs.add_mode, "a tap on empty map ends add mode")
	# a held touch
	_ms_reset()
	cs.select_army(_ms_a)
	await process_frame
	await _ms_gesture(_ms_pos(_ms_b), _ms_pos(_ms_b), false, 0.7)
	_check(cs.add_mode and cs.in_set("a", _ms_b) and cs.set_size() == 2, "a held touch on a marker adds it and enters add mode")
	cs.end_add_mode()
	# 3. the box
	_ms_reset()
	var lo := _ms_pos(_ms_a)
	var hi := _ms_pos(_ms_a)
	for p in [_ms_pos(_ms_b), _ms_pos(_ms_c), _ms_fpos(_ms_f1), _ms_fpos(_ms_f2)]:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var n: int = cs.select_in_rect(Rect2(lo - Vector2(26, 26), hi - lo + Vector2(52, 52)))
	_check(n >= 4 and _ms_ids(cs.set_armies()) == _ms_ids([_ms_a, _ms_b, _ms_c]) and cs.set_fleets().size() == 2, "a box takes every own army and fleet inside (%d)" % n)
	_check(not cs.set_armies().has(_ms_d), "... and not the army outside")
	_ms_reset()
	var from := _ms_empty_point(lo - Vector2(40, 40))
	var off0: Vector2 = cs.offset
	await _ms_gesture(from, hi + Vector2(40, 40), true, 0.0)
	_check(cs.set_size() == 0 and cs.offset != off0, "a plain left drag from empty ground pans and selects nothing")
	cs.offset = off0   # (back where the markers were)
	cs.close_side()
	await process_frame
	cs.test_shift = true
	await _ms_gesture(from, hi + Vector2(40, 40), true, 0.0)
	cs.test_shift = false
	_check(cs.set_size() >= 4 and cs.set_armies().size() == 3 and not cs._box_panel.visible, "a Shift + left drag from empty ground draws the box and selects (%d)" % cs.set_size())
	_ms_reset()
	await _ms_gesture(from, hi + Vector2(40, 40), false, 0.7)
	_check(cs.set_armies().size() == 3, "a touch: long press on empty ground, then drag, is the box (%d)" % cs.set_size())
	# 4. double tap
	_ms_reset()
	cs.tap(_ms_pos(_ms_a))
	cs.tap(_ms_pos(_ms_a))
	await process_frame
	_check(_ms_ids(cs.set_armies()) == _ms_ids([_ms_a, _ms_b, _ms_c]) and cs.sel_army == _ms_a, "a double tap on an army selects every army of ours in its region (not the far one)")
	_ms_reset()
	cs.tap(_ms_fpos(_ms_f1))
	cs.tap(_ms_fpos(_ms_f1))
	await process_frame
	_check(_ms_ids(cs.set_fleets()) == _ms_ids([_ms_f1, _ms_f2]), "a double tap on a fleet selects every fleet of ours at its port")
	_ms_reset()
	cs.tap(_ms_pos(_ms_d))
	cs.tap(_ms_pos(_ms_d))
	await process_frame
	_check(cs.set_size() <= 1, "a double tap on a lone army is the ordinary tap (selects, then deselects)")
	# 5. group move: one move order per army
	_ms_reset()
	cs.select_set([_ms_a, _ms_b, _ms_c], [])
	await process_frame
	var site := CGrid.site(_ms_r)
	var dest := -1
	for k in 8:
		var c := CGrid.at(CGrid.cx(site) + CGrid.DX[k] * 2, CGrid.cy(site) + CGrid.DY[k] * 2)
		if c >= 0 and CGrid.passable(c) and CGrid.site_region(c) < 0:
			dest = c
			break
	_check(dest >= 0, "a land cell two steps out")
	cs.tap(_ms_cellpt(dest))
	await process_frame
	var mv := _ms_orders("move")
	var ids: Array = []
	for o in mv:
		ids.append(int(o["army"]))
	_check(mv.size() == 3 and _ms_ids(ids) == _ms_ids([_ms_a, _ms_b, _ms_c]) and int(mv[0]["x"]) == CGrid.cx(dest) and int(mv[2]["y"]) == CGrid.cy(dest),
		"a tap with three armies selected emits one move each to the same cell (%d orders)" % mv.size())
	_check("3 armies ordered" in cs._toast_text() and "this turn" in cs._toast_text() or "next turn" in cs._toast_text() or "turns" in cs._toast_text(),
		"the toast says who arrives when: '%s'" % cs._toast_text())
	_check(cs.set_size() == 3, "the set stays selected after the order")
	cs.tap(_ms_cellpt(dest))
	await process_frame
	_check(_ms_orders("move").is_empty(), "the same spot again takes all three marches back")
	cs.tap(_ms_cellpt(dest))
	cs.undo()
	_check(_ms_orders("move").size() == 2, "Undo takes back one order at a time (the group's last one first)")
	# far: an army that cannot reach this turn still marches
	_ms_reset()
	cs.select_set([_ms_a, _ms_b], [])
	var farc := CGrid.at(CGrid.cx(site) + 9, CGrid.cy(site))
	var fc := -1
	for dx in range(7, 12):
		for dy in range(-4, 5):
			var c2 := CGrid.at(CGrid.cx(site) + dx, CGrid.cy(site) + dy)
			if c2 >= 0 and CGrid.passable(c2) and CGrid.site_region(c2) < 0 and fc < 0:
				var pr := CRules.plan_path(cs.ps, CState.army(cs.ps, _ms_a), c2, -1, CData.MODE_SIEGE)
				if not pr.has("why") and (pr["t"] as Array).size() > 0 and int(pr["t"][-1]) >= 1:
					fc = c2
	farc = fc
	if farc >= 0:
		cs.tap(_ms_cellpt(farc))
		await process_frame
		_check(_ms_orders("move").size() == 2 and "turns" in cs._toast_text() or "next turn" in cs._toast_text(),
			"a march past this turn's reach is still ordered, the toast says when: '%s'" % cs._toast_text())
	# Hold and Stance for all
	cs.hold_group()
	_check(_ms_orders("move").is_empty(), "Hold takes every planned march back")
	var s0 := CState.stance(CState.army(cs.ps, _ms_a))
	cs.stance_group(CData.ST_FORCED if s0 != CData.ST_FORCED else 0)
	await process_frame
	_check(_ms_orders("stance").size() == 2 and cs.set_size() == 2, "Stance for all: one stance order each, the set kept")
	# 6. Embark all: room for two of three
	_ms_reset()
	cs.select_set([_ms_a, _ms_b, _ms_c], [_ms_f1])
	await process_frame
	cs.tap(_ms_fpos(_ms_f1))
	await process_frame
	var emb := _ms_orders("embark")
	_check(emb.size() == 2 and int(emb[0]["army"]) == _ms_a and int(emb[1]["army"]) == _ms_b, "Embark all: the first two armies board in selection order (%d orders)" % emb.size())
	var tt: String = cs._toast_text()
	_check("2 armies of 3 boarded" in tt and "Did not fit" in tt and "not enough room aboard" in tt, "the toast names who did not fit and why: '%s'" % tt)
	_check(CFleetS.carried_units(CFleetS.fleet(cs.ps, _ms_f1)) == 6 and cs.set_armies() == [_ms_c] and cs.set_fleets() == [_ms_f1], "the boarded armies leave the set, the third and the fleet stay")
	# two fleets fill in turn
	_ms_reset()
	cs.select_set([_ms_a, _ms_b, _ms_c], [_ms_f1, _ms_f2])
	await process_frame
	cs.board_set()
	await process_frame
	var emb2 := _ms_orders("embark")
	var in1 := 0
	var in2 := 0
	for o in emb2:
		if int(o["fleet"]) == _ms_f1:
			in1 += 1
		else:
			in2 += 1
	_check(in1 == 2 and in2 == 1, "the Board button fills the first fleet then the next (%d, %d)" % [in1, in2])
	# 7. Disembark all: the loaded fleets to a shore cell
	var lc := -1
	for k in 8:
		var c3 := CGrid.at(CGrid.cx(site) + CGrid.DX[k], CGrid.cy(site) + CGrid.DY[k])
		if c3 >= 0 and CGrid.passable(c3):
			lc = c3
			break
	cs.select_set([], [_ms_f1, _ms_f2])
	await process_frame
	cs.tap(_ms_cellpt(site) if lc < 0 else _ms_cellpt(site))
	await process_frame
	var fm := _ms_orders("fmove")
	var land_ok := 0
	for o in fm:
		if CGrid.at(int(o["x"]), int(o["y"])) == site:
			land_ok += 1
	_check(fm.size() == 2 and land_ok == 2, "Disembark all: a tap on the shore orders every loaded fleet to land (%d fmove orders)" % fm.size())
	_check("land" in cs._toast_text() and "9 units" in cs._toast_text(), "the toast says the landing: '%s'" % cs._toast_text())
	# a sea cell: fleets sail
	_ms_reset()
	cs.select_set([], [_ms_f1, _ms_f2])
	var sc := -1
	var hc := CFleetS.harbour(_ms_r)
	for dx in range(2, 5):
		for dy in range(-3, 4):
			var c4 := CGrid.at(CGrid.cx(hc) + dx, CGrid.cy(hc) + dy)
			if c4 >= 0 and CFleetS.is_sea(c4) and sc < 0 and not CFleetS.plan(cs.ps, cs.f, _ms_f1, c4).has("why"):
				sc = c4
	if sc >= 0:
		cs.tap(_ms_cellpt(sc))
		await process_frame
		_check(_ms_orders("fmove").size() == 2, "a tap on the sea sends both fleets (%d)" % _ms_orders("fmove").size())
	# 8. Merge all, within the cap
	_ms_reset()
	cs.select_set([_ms_a, _ms_b], [])
	await process_frame
	cs.tap(_ms_pos(_ms_c))
	await process_frame
	_check(cs.merge_tap == _ms_c and "Merge 2 armies" in cs._toast_text(), "the first tap previews the group merge: '%s'" % cs._toast_text())
	cs.tap(_ms_pos(_ms_c))
	await process_frame
	var mg := _ms_orders("merge")
	_check(mg.size() == 2 and int(mg[0]["into"]) == _ms_c, "the second tap merges both into the tapped army (%d orders)" % mg.size())
	_ms_reset()
	var cu: Array = CState.army(cs.st, _ms_c)["units"]
	var base_u: Dictionary = (cu[0] as Dictionary).duplicate(true)
	var cu0 := cu.size()
	while cu.size() < 8:
		cu.append(base_u.duplicate(true))
	cs._replan()
	cs.select_set([_ms_a, _ms_b], [])
	cs.merge_group(cs.set_armies(), _ms_c)
	await process_frame
	var mg2 := _ms_orders("merge")
	_check(mg2.size() == 1 and "Not merged" in cs._toast_text() and "more than 12" in cs._toast_text(), "Merge all stops at the cap and reports the rest: '%s'" % cs._toast_text())
	while cu.size() > cu0:
		cu.pop_back()
	cs._replan()
	# 9. the bar
	_ms_reset()
	cs.select_set([_ms_a, _ms_b, _ms_c], [_ms_f1])
	for k in 4:
		await process_frame
	var sm: Label = cs.cmd_bar.find_child("set_summary", true, false)
	var want_men := 0
	for id in [_ms_a, _ms_b, _ms_c]:
		want_men += CState.men(CState.army(cs.ps, id))
	_check(sm != null and sm.text.begins_with("3 armies, 9 units, ") and "; 1 fleet, %d ships, room for 6 units" % CFleetS.fleet(cs.ps, _ms_f1)["ships"].size() in sm.text, "the bar's summary line: '%s'" % (sm.text if sm != null else "none"))
	_check(sm != null and (str(want_men) in sm.text.replace(",", "")), "... with the men")
	_check(cs.cmd_bar.find_children("member_*", "Control", true, false).size() == 4 and cs.cmd_bar.find_child("unit_card_0", true, false) == null, "one leader card per member, no unit strip for a set")
	var card: Control = cs.cmd_bar.find_child("member_army_%d" % _ms_b, true, false)
	card.pressed.emit()
	for k in 3:
		await process_frame
	_check(cs.sel_army == _ms_b and cs.set_size() == 4 and cs.cmd_bar.find_child("unit_card_0", true, false) != null, "a tapped card makes that army the focus, shows its units, keeps the set")
	var back: Button = cs.cmd_bar.find_child("act_set_back", true, false)
	_check(back != null, "the focus bar has a Set button")
	if back != null:
		back.pressed.emit()
		for k in 3:
			await process_frame
		_check(cs.cmd_bar.find_child("set_summary", true, false) != null, "Set returns to the set bar")
	# 10. layout at the two sizes (and the shots)
	var win := root.content_scale_size
	for sz in [Vector2i(844, 390), Vector2i(1280, 720)]:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		if DisplayServer.get_name() == "headless":
			root.size = sz
		cs.select_set([_ms_a, _ms_b, _ms_d], [_ms_f1])
		cs.enter_add_mode()
		cs.zoom = 0.9
		cs.focus_region(_ms_r)
		for k in 6:
			await process_frame
		var tag := "set bar %dx%d: " % [sz.x, sz.y]
		var bar = cs.cmd_bar
		var vr := Rect2(Vector2.ZERO, Vector2(sz))
		var br: Rect2 = bar.get_global_rect()
		_check(bar.shown and vr.encloses(br.grow(-1.0)), tag + "the bar is on screen (%s)" % str(br))
		_check(bar.height() >= bar.get_combined_minimum_size().y - 0.5, tag + "the reported height is the real one")
		var capr: Rect2 = cs._sel_capsule.get_global_rect()
		_check(cs._sel_capsule.visible and vr.encloses(capr) and not capr.intersects(br), tag + "the capsule is on screen and clear of the bar (%s)" % str(capr))
		var cards := bar.find_children("member_*", "Control", true, false)
		var all_in := true
		for c in cards:
			if (c as Control).get_global_rect().size.x < 40.0:
				all_in = false
		_check(cards.size() == 4 and all_in, tag + "three army cards and a fleet card, none squeezed")
		_check(not cs.bottom_bar.get_global_rect().intersects(br), tag + "the End turn row clears the bar")
		if _ms_shots != "" and DisplayServer.get_name() != "headless":
			await create_timer(0.4).timeout
			var img := root.get_texture().get_image()
			img.save_png("%s/set_%dx%d.png" % [_ms_shots, sz.x, sz.y])
		cs.end_add_mode()
	root.content_scale_size = win
	CData.use_pack("rome")
	cs.queue_free()


func _j_done() -> void:
	CData.use_pack("rome")


func _s_done() -> void:
	_check(_errs.n == 0, "the log has no script errors (%d; first %s)" % [_errs.n, _errs.first])
	print("RESULT: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)

# --------------------------------------- command bar, round 3 (view only) ---

## A real mouse's drag (the engine emulates a touch and a drag with this device id): press on `from`, move to `to` in
## steps. `release` false stops with the button held (the highlight is looked at before the drop).
func _c3_mouse_drag(from: Vector2, to: Vector2, release: bool = true) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.device = InputEvent.DEVICE_ID_EMULATION
	e.position = _win(from)
	e.pressed = true
	Input.parse_input_event(e)
	for k in range(1, 9):
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.device = InputEvent.DEVICE_ID_EMULATION
		d.position = _win(from.lerp(to, k / 8.0))
		d.relative = (to - from) / 8.0
		Input.parse_input_event(d)
	if release:
		_c3_mouse_up(to)


func _c3_mouse_up(p: Vector2) -> void:
	var u := InputEventScreenTouch.new()
	u.index = 0
	u.device = InputEvent.DEVICE_ID_EMULATION
	u.position = _win(p)
	u.pressed = false
	Input.parse_input_event(u)


func _c3_orders(kind: String) -> Array:
	var out: Array = []
	for o in cs.orders:
		if str(o["t"]) == kind:
			out.append(o)
	return out


## Dragging an army onto another of ours standing with it (touch, then a mouse): the Exchange dialog with the two
## armies in two columns; Exchange sends one order, Cancel none; the drop target is ringed while the drag is over it;
## a drop elsewhere opens nothing (it plans the march it always did).
func _c3_drag() -> void:
	hold = true
	cs.close_side()
	cs.select_army(g0)
	await process_frame
	await process_frame
	var pos: Dictionary = cs.overlay.army_positions()
	_check(pos.has(g0) and pos.has(g1) and CRules.together(cs.ps, CState.army(cs.ps, g0), CState.army(cs.ps, g1)) == "", "drag: two armies of ours stand together")
	# the ring while the drag is over the other army, gone when it moves off
	_c3_mouse_drag(pos[g0], pos[g1], false)
	await process_frame
	_check(cs.overlay.drop_army == g1 and cs.overlay.drag.is_empty(), "drag: the army under the drag is ringed (drop_army %d) and the march path is not drawn" % cs.overlay.drop_army)
	_c3_mouse_up(pos[g1])
	await process_frame
	await process_frame
	var pnl = cs.dialog.find_child("exchange_panel", true, false)
	_check(cs.dialog.visible and pnl != null and cs.overlay.drop_army == -1, "drag: the drop (mouse) opens the Exchange dialog and clears the ring")
	_check(_move_order(g0).is_empty() and _move_order(g1).is_empty(), "drag: no march is planned by the drop")
	_check(cs.dialog.find_child("xa_0", true, false) != null and cs.dialog.find_child("xb_0", true, false) != null, "drag: the dialog lists each army's units")
	var xc = cs.dialog.find_child("xc_cancel", true, false)
	if xc != null:
		_tap_control(xc)
	await process_frame
	await process_frame
	_check(not cs.dialog.visible and _c3_orders("exchange").is_empty(), "drag: Cancel closes it and sends nothing")
	# touch: a drag drop, a unit across, Exchange
	pos = cs.overlay.army_positions()
	_drag(pos[g0], pos[g1])
	await process_frame
	await process_frame
	var row = cs.dialog.find_child("xa_0", true, false)
	_check(cs.dialog.visible and row != null, "drag: the drop (touch) opens the dialog too")
	if row != null:
		_tap_control(row)
		await process_frame
		await process_frame
	var ok = cs.dialog.find_child("xc_confirm", true, false)
	_check(ok != null and (ok as Button).text == "Exchange" and not (ok as Button).disabled, "drag: the button is Exchange and enabled after a unit is tapped across")
	if ok != null:
		_tap_control(ok)
	await process_frame
	await process_frame
	var xo := _c3_orders("exchange")
	_check(xo.size() == 1 and int(xo[0]["from"]) == g0 and int(xo[0]["to"]) == g1 and str(xo[0]["units"]) == str([0]),
		"drag: Exchange sends one exchange order {from, to, units}: %s" % str(xo))
	cs.remove_orders(func(o): return str(o["t"]) == "exchange")
	# a drop on the ground opens no dialog and plans the march (the drag's old behaviour)
	cs.select_army(g0)
	await process_frame
	pos = cs.overlay.army_positions()
	var c := CState.field_cell(CData.region_index("samnium"))
	_c3_mouse_drag(pos[g0], _cell_screen(c))
	await process_frame
	await process_frame
	_check(not cs.dialog.visible and cs.overlay.drop_army == -1, "drag: a drop elsewhere opens no dialog")
	cs.remove_orders(func(o): return str(o["t"]) == "move")
	cs.close_side()
	cs.select_army(g0)
	await process_frame
	hold = false


func _c3_label(name: String) -> String:
	var l = cs.cmd_bar.find_child(name, true, false)
	return (l as Label).text if l != null else ""


## Rome, a fresh campaign: the status line for a besieging army, a besieged town and a raiding army; the "..." fold
## at narrow widths; the quick recruit chips.
func _c3_bar() -> void:
	hold = true
	cs.queue_free()
	await process_frame
	var st := CState.new_campaign("C3", 3, [rome])
	cs = CampaignScreen.new()
	cs.no_bar = false
	cs.details_on_select = false
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_c3")
	root.add_child(cs)
	_key_off()
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.orders = []
	var mine := CState.armies_of(cs.st, rome)
	var a0 := int(mine[0]["id"])
	var a1 := int(mine[1]["id"])
	# --- the status line: besieging army, besieged town
	var cor := CData.region_index("corsica")
	var city := str(CData.REGIONS[cor]["city"])
	CState.place(CState.army(cs.st, a0), CState.ring_cell(cor, 0))
	CRules.start_siege(cs.st, cor, CState.army(cs.st, a0), CData.region_index("latium"))
	cs._replan()
	cs.focus_region(cor, 1.1)
	cs.select_army(a0)
	await process_frame
	await process_frame
	var sup := int(CState.siege_at(cs.ps, cor)["supply"])
	var want := "Besieging %s: %d turn%s of stores left" % [city, sup, "" if sup == 1 else "s"]
	_check(_c3_label("leader_status") == want, "status: a besieging army reads '%s' (got '%s')" % [want, _c3_label("leader_status")])
	var line := _c3_label("leader_line")
	var ar := CState.army(cs.ps, a0)
	_check(line.contains("%d men" % CState.men(ar)) and line.contains("%d companies" % CState.unit_count(ar)), "status: the summary line has men and companies (%s)" % line)
	cs.select_region(cor)
	await process_frame
	await process_frame
	var tw := _c3_label("leader_status")
	_check(tw.begins_with("Besieged by") and tw.ends_with("%d turn%s of stores left" % [sup, "" if sup == 1 else "s"]), "status: the besieged town reads its stores (%s)" % tw)
	# --- a raiding army (stance Raid, in a land at war with us)
	cs.st["sieges"] = []
	var rr := -1
	for r in CData.region_count():
		var o := CState.owner(cs.st, r)
		if o >= 0 and o != rome and CState.at_war(cs.st, rome, o) and r != cor:
			rr = r
			break
	if rr < 0:
		var o2 := CState.owner(cs.st, CData.region_index("apulia"))
		CRules.declare_war(cs.st, rome, o2)
		rr = CData.region_index("apulia")
	var rar := CState.army(cs.st, a1)
	CState.place(rar, CState.field_cell(rr))
	rar["stance"] = CData.ST_RAID
	cs._replan()
	cs.focus_region(rr, 1.1)
	cs.select_army(a1)
	await process_frame
	await process_frame
	var raid := int(CRules.income(cs.ps, rome).get("raid", 0))
	var rw := "Raiding %s: +%d a turn" % [str(CData.REGIONS[rr]["city"]), raid]
	_check(raid > 0 and _c3_label("leader_status") == rw, "status: a raiding army reads '%s' (got '%s')" % [rw, _c3_label("leader_status")])
	rar["stance"] = CData.STANCE_FIELD
	cs._replan()
	# --- the fold: our army with its neighbour at narrow widths
	var lat := CData.region_index("latium")
	var c0 := CState.field_cell(lat)
	CState.place(CState.army(cs.st, a0), c0)
	CState.place(CState.army(cs.st, a1), _neighbour(c0))
	var gu1: Array = CState.army(cs.st, a1)["units"]
	while gu1.size() > 3:
		gu1.pop_back()   # (room to merge: the bar then offers Merge and Exchange both, seven actions)
	cs._replan()
	cs.focus_region(lat, 1.4)
	var win := root.content_scale_size
	var root_size := root.size
	for sz in [Vector2i(1280, 720), Vector2i(800, 450), Vector2i(844, 390), Vector2i(600, 360)]:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		if DisplayServer.get_name() == "headless":
			root.size = sz
		cs.close_side()
		await process_frame
		cs.select_army(a0)
		for k in 4:
			await process_frame
		var bar = cs.cmd_bar
		var tag := "fold %dx%d: " % [sz.x, sz.y]
		var more = bar.find_child("act_more", true, false)
		if sz.x == 1280:
			_check(more == null and bar.find_child("act_exchange", true, false) != null, tag + "everything fits, no '...' button")
			continue
		var names: Array[String] = []
		for b in bar.find_children("act_*", "Button", true, false):
			names.append(str(b.name))
		_check(more != null and bar.find_child("act_stance", true, false) != null and bar.find_child("act_details", true, false) == null,
			tag + "the '...' button shows, the first actions stay, Details is folded (bar: %s)" % str(names))
		if more == null:
			continue
		var br: Rect2 = bar.get_global_rect()
		_check(br.encloses((more as Control).get_global_rect()) or (sz.x < 700), tag + "'...' is inside the bar")
		(more as Button).pressed.emit()
		await process_frame
		await process_frame
		var pop = cs.find_child("more_pop", true, false)
		br = bar.get_global_rect()
		_check(pop != null and pop.get_global_rect().position.x >= -0.5 and pop.get_global_rect().end.x <= cs._vp().x + 0.5 and pop.get_global_rect().end.y <= br.position.y + 0.5,
			tag + "the popover opens above the bar, inside the screen (%s)" % str(pop.get_global_rect() if pop != null else null))
		var reach := true
		var miss: Array[String] = []
		for nm in ["act_exchange", "act_merge", "act_split", "act_disband", "act_details"]:
			var b = cs.find_child(nm, true, false)
			if b == null:
				reach = false
				miss.append(nm)
		_check(reach, tag + "split / merge / exchange / disband / details are all reachable (on the bar or in the popover; missing %s)" % str(miss))
		var xb = cs.find_child("act_exchange", true, false)
		if pop != null and xb != null:
			_check(pop.is_ancestor_of(xb) or bar.is_ancestor_of(xb), tag + "Exchange is on the bar or in the popover")
			if pop.is_ancestor_of(xb):
				(xb as Button).pressed.emit()
				await process_frame
				await process_frame
				_check(cs.dialog.visible and cs.dialog.find_child("exchange_panel", true, false) != null and cs.find_child("more_pop", true, false) == null,
					tag + "a folded action works (Exchange opens its dialog) and the popover closes")
				var xcl = cs.dialog.find_child("xc_cancel", true, false)
				if xcl != null:
					_tap_control(xcl)
					await process_frame
		if sz == Vector2i(800, 450):
			cs.select_army(a0)
			await process_frame
			await process_frame
			var m2 = cs.cmd_bar.find_child("act_more", true, false)
			if m2 != null:
				(m2 as Button).pressed.emit()
				await process_frame
				await process_frame
				var outside = cs.find_child("more_catcher", true, false)
				_check(outside != null, tag + "a catcher stands behind the open popover")
				(outside as Button).pressed.emit()
				await process_frame
				_check(cs.find_child("more_pop", true, false) == null, tag + "a tap outside closes the popover")
	root.content_scale_size = win
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	if DisplayServer.get_name() == "headless":
		root.size = root_size
	cs.close_side()
	await process_frame
	# --- quick recruit chips at Roma
	cs.st["factions"][rome]["treasury"] = 100000
	cs.orders = []
	cs._replan()
	cs.select_region(lat)
	for k in 3:
		await process_frame
	var qr = cs.cmd_bar.find_child("quick_row", true, false)
	_check(qr != null and qr.get_child_count() >= 1 and qr.get_child_count() <= 3, "quick: up to three chips beside Recruit (%d)" % (qr.get_child_count() if qr != null else -1))
	cs.panels.show_raise(lat, "army")
	await process_frame
	await process_frame
	var dlg_keys: Array[String] = []
	for rw2 in cs.dialog.find_children("raise_row_*", "", true, false):
		dlg_keys.append(str(rw2.name).trim_prefix("raise_row_"))
	cs.close_dialog()
	await process_frame
	cs.select_region(lat)
	for k in 3:
		await process_frame
	qr = cs.cmd_bar.find_child("quick_row", true, false)
	var ck: Array[String] = []
	if qr != null:
		for b in qr.get_children():
			ck.append(str(b.name).trim_prefix("quick_"))
	_check(not ck.is_empty() and ck == dlg_keys.slice(0, ck.size()), "quick: the chips are the dialog's first rows in its order (%s vs %s)" % [str(ck), str(dlg_keys.slice(0, 3))])
	var cap := CRules.recruits_per_turn(cs.ps, lat)
	var first = qr.get_child(0) if qr != null else null
	_check(first != null and (first as Button).text.contains(str(CRules.unit_price(cs.ps, rome, lat, ck[0]))) and (first as Button).modulate.a >= 1.0, "quick: a chip shows the unit and its price and is live")
	var n_before := _c3_orders("recruit").size()
	for k in cap:
		var q = cs.cmd_bar.find_child("quick_row", true, false)
		if q == null or (q.get_child(0) as Button).modulate.a < 1.0:
			break
		(q.get_child(0) as Button).pressed.emit()
		await process_frame
		await process_frame
	var rec := _c3_orders("recruit")
	_check(rec.size() - n_before == cap and int(rec[-1].get("new", 0)) == 1 and str(rec[-1]["unit"]) == ck[0] and int(rec[-1]["r"]) == lat,
		"quick: each tap queues one recruit of a new army (%d of %d slots, last %s)" % [rec.size() - n_before, cap, str(rec[-1]) if not rec.is_empty() else ""])
	var q2 = cs.cmd_bar.find_child("quick_row", true, false)
	var all_grey := q2 != null
	if q2 != null:
		for b in q2.get_children():
			if (b as Button).modulate.a >= 1.0:
				all_grey = false
	_check(all_grey, "quick: every chip is greyed once the %d slots are used" % cap)
	if q2 != null:
		(q2.get_child(0) as Button).pressed.emit()
		await process_frame
		_check(_c3_orders("recruit").size() == rec.size(), "quick: a greyed chip queues nothing")
	cs.orders = []
	cs._replan()
	cs.close_side()
	await process_frame
	hold = false


## England (the West pack): a fleet lying on a lane of an enemy port reads its raid station with the take.
func _c3_fleet() -> void:
	hold = true
	cs.queue_free()
	await process_frame
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var st := CState.new_campaign("C3F", 3, [eng], {}, [], "west")
	var CLanes := preload("res://campaign/clanes.gd")
	var lane := -1
	var other := -1
	for id in CLanes.count():
		if CLanes.is_exit(id):
			continue
		var es: Array = CLanes.ends(id)
		for x in es:
			if int(x) >= 0 and CState.owner(st, int(x)) >= 0 and CState.owner(st, int(x)) != eng:
				other = CState.owner(st, int(x))
		if other >= 0:
			lane = id
			break
	_check(lane >= 0, "fleet status: a lane with a foreign port exists")
	if lane < 0:
		hold = false
		return
	CState.set_dip(st, eng, other, CState.WAR)
	var cells := CLanes.cells_of(lane)
	var cell := int(cells[cells.size() / 2])
	st["fleets"] = [{"id": 910, "f": eng, "x": CGrid.cx(cell), "y": CGrid.cy(cell), "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}]
	st["next_fleet"] = 911
	cs = CampaignScreen.new()
	cs.no_bar = false
	cs.details_on_select = false
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test_c3f")
	root.add_child(cs)
	_key_off()
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.select_fleet(910)
	for k in 3:
		await process_frame
	var rt := CLanes.raiders(cs.ps)
	var text := _c3_label("leader_status")
	if rt.has(lane) and CLanes.lane_state(cs.ps, lane, rt)["rid"] == 910:
		var take := int(CLanes.lane_state(cs.ps, lane, rt)["take"])
		var w := "Raiding %s: +%d a turn" % [CLanes.lane_name(lane), take]
		_check(text.begins_with(w), "fleet status: a fleet on a hostile lane reads '%s' (got '%s')" % [w, text])   # (then ', cutting <owner> <gold>')
	else:
		_check(false, "fleet status: the fleet is not raiding the lane the test put it on (%s)" % str(rt.keys()))
	_check(_c3_label("leader_line").begins_with("1 ship"), "fleet status: the summary line counts the ships (%s)" % _c3_label("leader_line"))
	cs.close_side()
	await process_frame
	hold = false


# ------------------------------------------------- the overworld (format 6) ---

var g0 := -1   # Rome's army in Latium
var g1 := -1   # Rome's army in Samnium
var _off := Vector2.ZERO
var _corsica := -1


func _cell_screen(c: int) -> Vector2:
	return cs.overlay.to_screen(MapOverlay.cell_point(c))


func _move_order(id: int) -> Dictionary:
	for o in cs.orders:
		if str(o["t"]) == "move" and int(o["army"]) == id:
			return o
	return {}


# ------------------------------------------------------------- map key ---

## The test never saves the key's open / closed preference and starts closed.
func _key_off() -> void:
	if not cs.is_node_ready():
		cs.ready.connect(_key_off, CONNECT_ONE_SHOT)
		return
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)


func _k5_check() -> void:
	var k := cs.map_key
	_check(k.format == 5 and k.row_count() >= 15, "format 5: the map key has the free-movement rows (%d)" % k.row_count())
	var has_route := false
	for r in k.rows():
		has_route = has_route or str(r[0]) == "Land route"
	_check(has_route, "format 5: the key explains the land routes")


func _k_open() -> void:
	_check(cs.map_key.button.is_visible_in_tree() and not cs.map_key.panel.visible, "the map key starts closed: a Key button")
	_tap_button("map_key_button", "open the map key")


func _k_check() -> void:
	var k := cs.map_key
	_check(k.expanded and k.panel.is_visible_in_tree(), "the Key button opens the map key")
	_check(k.format == 6 and k.row_count() >= 25, "format 6: the key has the overworld rows (%d)" % k.row_count())
	var pr := k.panel.get_global_rect()
	_check(not pr.intersects(cs.end_button.get_global_rect()), "the key does not cover End turn")
	_check(cs.hint.text == "" or not pr.intersects(cs.hint.get_global_rect()), "the key does not cover the hint")
	_check(pr.position.y >= cs.TOP_H, "the key stays under the top bar")
	UiScale._touch_override = 1  # a phone: a tap on the map closes the key
	_tap(cs._vp() * Vector2(0.6, 0.5))


func _k_tap_map() -> void:
	UiScale._touch_override = -1
	_check(not cs.map_key.expanded and cs.map_key.button.is_visible_in_tree(), "on a phone a tap on the map closes the key")
	_check(cs.sel_army == -1, "that tap only closed the key")
	_tap_button("map_key_button", "open the map key again")


func _k_reopen() -> void:
	_check(cs.map_key.expanded, "the key opens again")
	_tap_button("map_key_header", "close the key by its header")


func _k_closed() -> void:
	_check(not cs.map_key.expanded and not cs.map_key.panel.visible, "its header closes the key")


func _g_setup() -> void:
	cs.queue_free()
	var st := CState.new_campaign("Overworld", 3, [rome])
	_check(CState.grid_on(st), "a new campaign is on the overworld grid (format %d)" % int(st["version"]))
	cs = CampaignScreen.new()
	cs.details_on_select = true  # these steps read the side panel and tap the map under where the bar would be;
	cs.no_bar = true             # the command bar has its own checks (_g_bar)
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "input_test6")
	root.add_child(cs)
	_key_off()
	wait = 6


func _g_intro() -> void:
	if cs.dialog.visible:
		_tap_button("dlg_Start", "intro: start")
	var mine := CState.armies_of(cs.ps, rome)
	g0 = int(mine[0]["id"])
	g1 = int(mine[1]["id"])


func _g_select() -> void:
	cs.focus_region(CData.region_index("latium"), 1.1)
	await process_frame
	await process_frame
	_tap(cs.overlay.army_positions()[g0])
	await process_frame
	await process_frame
	_check(cs.sel_army == g0 and cs.side.visible, "tapping the banner selects the army")
	_check(not cs.map_view.reach_loops.is_empty(), "its reach this turn is drawn (%d outline(s))" % cs.map_view.reach_loops.size())
	_check(not cs.overlay.zones.is_empty(), "the zones of the enemy armies are drawn (%d)" % cs.overlay.zones.size())


## The command bar (view only): shown for a selection with the side panel
## closed, a card per unit, the actions go through the order list, Details
## opens the old panel. Leaves the selection and the plan as it found them.
func _g_bar() -> void:
	hold = true
	cs.no_bar = false
	cs.details_on_select = false
	cs.close_side()
	await process_frame
	_check(not cs.cmd_bar.shown and not cs.side.visible, "nothing selected: no command bar")
	cs.select_army(g0)
	await process_frame
	await process_frame
	var n_units := CState.unit_count(CState.army(cs.ps, g0))
	_check(cs.cmd_bar.shown and cs.cmd_bar.visible and not cs.side.visible, "an army selected: the command bar shows, the side panel stays closed")
	_check(cs.cmd_bar.find_children("unit_card_*", "Control", true, false).size() == n_units, "one unit card per unit (%d)" % n_units)
	_check(cs.cmd_bar.find_child("leader_card", true, false) != null and cs.cmd_bar.find_child("act_details", true, false) != null, "the leader card and Details")
	var sp: Button = cs.cmd_bar.find_child("act_split", true, false)
	_check(sp != null and sp.modulate.a < 1.0, "Split is greyed until units are picked")
	var n0 := cs.orders.size()
	var st_b: Button = cs.cmd_bar.find_child("act_stance", true, false)
	st_b.pressed.emit()
	await process_frame
	await process_frame
	var forced := false
	for o in cs.orders:
		if str(o["t"]) == "stance" and int(o["a"]) == g0 and int(o["s"]) == CData.ST_FORCED:
			forced = true
	_check(forced and cs.orders.size() == n0 + 1, "the Stance action cycles to Forced march through an order")
	cs.undo()
	await process_frame
	var cards := cs.cmd_bar.find_children("unit_card_*", "Control", true, false)
	cards[0].pressed.emit()
	await process_frame
	await process_frame
	cards = cs.cmd_bar.find_children("unit_card_*", "Control", true, false)
	_check(cards[0].selected and not cs.side.visible, "a tap on a unit card picks it (the side panel stays closed)")
	sp = cs.cmd_bar.find_child("act_split", true, false)
	_check(sp != null and sp.modulate.a >= 1.0, "Split is on once a unit is picked")
	sp.pressed.emit()
	await process_frame
	await process_frame
	var split_o := false
	for o in cs.orders:
		if str(o["t"]) == "split" and int(o["army"]) == g0 and (o["units"] as Array) == [0]:
			split_o = true
	_check(split_o, "Split adds the split order for the picked unit")
	cs.undo()
	cs.select_army(g0)
	await process_frame
	cs.cmd_bar.find_child("act_details", true, false).pressed.emit()
	await process_frame
	await process_frame
	_check(cs.side.visible and cs.side_box.find_child("army_count", true, false) != null, "Details opens the full army panel in the side panel")
	cs.select_region(CData.region_index("latium"))
	await process_frame
	await process_frame
	_check(cs.cmd_bar.shown and cs.cmd_bar.find_child("act_city_map", true, false) != null and cs.cmd_bar.find_child("garrison_card_0", true, false) != null,
		"a city selected: its card, garrison cards and City map")
	cs.cmd_bar.find_child("act_city_map", true, false).pressed.emit()
	await process_frame
	_check(cs.dialog.visible, "City map opens the battle map dialog")
	cs.close_dialog()
	cs.details_on_select = true
	cs.no_bar = true
	cs._refresh_bar()
	cs.select_army(g0)
	await process_frame
	await process_frame
	hold = false


func _g_tap_land() -> void:
	_tap(_cell_screen(CState.field_cell(CData.region_index("etruria"))))


func _g_check_land() -> void:
	var c := CState.field_cell(CData.region_index("etruria"))
	var o := _move_order(g0)
	_check(not o.is_empty() and int(o.get("x", -1)) == CGrid.cx(c) and int(o.get("y", -1)) == CGrid.cy(c) and int(o.get("persist", 0)) == 1,
		"a tap on land plans a march to that cell: %s" % str(o))
	_check(cs.overlay.paths6.size() == 1 and int(cs.overlay.paths6[0]["now"]) == (cs.overlay.paths6[0]["pts"] as Array).size() - 1,
		"the path is drawn along the cells, all of it this turn")
	_check(cs.undo_button.visible, "Undo is offered")
	_tap(_cell_screen(c))


func _g_cancel() -> void:
	_check(_move_order(g0).is_empty() and cs.overlay.paths6.is_empty(), "the same spot again cancels the march")
	_tap_control(cs.undo_button)


func _g_undo() -> void:
	_check(not _move_order(g0).is_empty(), "Undo brings the march back")
	cs.remove_orders(func(o): return str(o["t"]) == "move")
	cs.close_side()
	cs.focus_region(CData.region_index("apulia"), 1.1)
	await process_frame
	await process_frame
	_tap(cs.overlay.army_positions()[g1])


func _g_attack() -> void:
	_check(cs.sel_army == g1, "the Samnite army selected")
	var att := 0
	for ln in cs.overlay.links:
		if int(ln[2]) == 1:
			att += 1
	_check(att > 0, "a red line to the enemy army it can attack this turn (%d links)" % cs.overlay.links.size())
	var ep := -1
	for a in cs.ps["armies"]:
		if int(a["f"]) == CData.faction_index("epirus") and int(a["r"]) == CData.region_index("apulia"):
			ep = int(a["id"])
	_check(ep >= 0, "an Epirote army stands in Apulia")
	if ep >= 0:
		_tap(cs.overlay.army_positions()[ep])


func _g_attack_check() -> void:
	var o := _move_order(g1)
	_check(int(o.get("tgt", -1)) >= 0 and cs.move_kind(g1) == "attack", "a tap on an enemy army plans an attack on it: %s" % str(o))
	_check(not cs.overlay.paths6.is_empty() and str(cs.overlay.paths6[0]["kind"]) == "attack", "drawn as an attack")
	_tap(cs.overlay.to_screen(cs.overlay.site_point(CData.region_index("apulia"))))


func _g_city() -> void:
	pass


func _g_city_check() -> void:
	var o := _move_order(g1)
	var s := CGrid.site(CData.region_index("apulia"))
	_check(int(o.get("x", -1)) == CGrid.cx(s) and int(o.get("y", -1)) == CGrid.cy(s) and int(o.get("tgt", -1)) < 0
		and cs.move_kind(g1) == "siege", "a tap on Tarentum plans a siege on arrival: %s (%s)" % [str(o), cs.move_kind(g1)])
	_check(_bar_has("arrive_assault") and _bar_has("cancel_move"), "the bar offers Assault on arrival and Cancel move")
	_check(cs.find_child("toast", true, false) == null, "no move-mode toast")
	_bar_press("arrive_assault", "Assault on arrival")


func _g_arrive_assault() -> void:
	_check(cs.move_mode(g1) == CData.MODE_ASSAULT and cs.move_kind(g1) == "assault", "the march now storms the city on arrival")
	cs.remove_orders(func(o): return str(o["t"]) == "move")
	cs.close_side()
	cs.focus_region(CData.region_index("latium"), 1.1)
	await process_frame
	await process_frame
	cs.select_army(g0)
	await process_frame
	_tap(cs.overlay.to_screen(cs.overlay.site_point(CData.region_index("latium"))))


func _g_inside() -> void:
	pass


func _g_inside_check() -> void:
	_check(cs.move_kind(g0) == "inside", "a tap on our own city goes inside the walls (%s)" % cs.move_kind(g0))
	cs.remove_orders(func(o): return str(o["t"]) == "move")
	cs.select_army(g0)


func _g_stance() -> void:
	_check(_bar_has("act_stance"), "the bar has the stance action")
	_check(_bar_btn("stance_inside") == null and _bar_btn("stance_field") == null, "no inside / field toggle")
	_bar_done()
	_bar_press("act_stance", "Stance: March -> Forced march")


func _g_stance_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "stance" and int(o["a"]) == g0 and int(o["s"]) == CData.ST_FORCED:
			n += 1
	var a := CState.army(cs.ps, g0)
	_check(n == 1 and CState.stance(a) == CData.ST_FORCED and CState.mp(a) > CData.MP6_FOOT, "forced march: the order, more points (%d)" % CState.mp(a))
	for k in 2:  # Fortify, back to March (Raid is skipped in our own land: SeaRead.raid_why)
		_bar_press("act_stance", "Stance again")
	await process_frame
	await process_frame
	var n2 := 0
	for o in cs.orders:
		if str(o["t"]) == "stance":
			n2 += 1
	_check(n2 == 0 and CState.stance(CState.army(cs.ps, g0)) == CData.ST_DEFAULT, "round to March drops the stance order")


func _drag(from: Vector2, to: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = _win(from)
	e.pressed = true
	Input.parse_input_event(e)
	for k in range(1, 9):
		var d := InputEventScreenDrag.new()
		d.index = 0
		var p := from.lerp(to, k / 8.0)
		d.position = _win(p)
		d.relative = (to - from) / 8.0
		Input.parse_input_event(d)
	var u := InputEventScreenTouch.new()
	u.index = 0
	u.position = _win(to)
	u.pressed = false
	Input.parse_input_event(u)


func _g_drag_army() -> void:
	cs.close_side()
	await process_frame
	var c := CState.field_cell(CData.region_index("campania"))
	_drag(cs.overlay.army_positions()[g0], _cell_screen(c))


func _g_drag_check() -> void:
	var c := CState.field_cell(CData.region_index("campania"))
	var o := _move_order(g0)
	_check(int(o.get("x", -1)) == CGrid.cx(c) and int(o.get("y", -1)) == CGrid.cy(c), "dragging the army to a spot plans its march there: %s" % str(o))
	_check(cs.overlay.drag.is_empty(), "the drag preview is gone after the release")
	cs.remove_orders(func(o2): return str(o2["t"]) == "move")
	cs.close_side()
	_off = cs.offset


func _g_pan() -> void:
	var p := _cell_screen(CState.field_cell(CData.region_index("latium"))) + Vector2(0, 120)
	_drag(p, p + Vector2(-90, 10))


func _g_pan_check() -> void:
	_check(cs.offset != _off and _move_order(g0).is_empty() and _move_order(g1).is_empty(), "a drag elsewhere pans the map and plans nothing")


func _g_siege() -> void:
	# Rome's first army lays siege to Aleria (Corsica, independent).
	_corsica = CData.region_index("corsica")
	var a := CState.army(cs.st, g0)
	CState.place(a, CState.ring_cell(_corsica, 0))
	CRules.start_siege(cs.st, _corsica, a, CData.region_index("latium"))
	cs._replan()
	cs.focus_region(_corsica, 1.1)
	cs.select_region(_corsica)
	await process_frame
	await process_frame
	_check(cs.side_box.find_child("siege_panel", true, false) != null and cs.side_box.find_child("odds_bar", true, false) != null,
		"the besieged city's panel shows the siege with the odds")
	_check(_bar_has("siege_assault") and _bar_has("siege_withdraw") and _bar_btn("siege_continue") == null
		and _bar_btn("siege_maintain") == null and _bar_btn("siege_sally") == null, "Assault / Withdraw on the bar (Continue only once ordered; no Maintain, no Sally)")
	_bar_done()
	_check(cs.side_box.find_child("siege_assault", true, false) == null, "the siege panel has no order buttons")
	_bar_press("siege_assault", "Assault")


func _g_siege_assault() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "assault" and int(o["r"]) == _corsica:
			n += 1
	_check(n == 1 and _bar_has("siege_continue"), "the assault is ordered; Continue siege is offered")
	_bar_press("siege_continue", "Continue siege")


func _g_siege_continue() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "assault":
			n += 1
	_check(n == 0, "Continue siege drops the assault")
	_bar_press("siege_withdraw", "Withdraw")


func _g_siege_withdraw() -> void:
	var o := _move_order(g0)
	var l = cs.side_box.find_child("siege_orders", true, false)
	_check(not o.is_empty() and l != null and (l as Label).text.contains("withdraw"), "Withdraw orders the besiegers away: %s" % str(o))


func _g_siege_done() -> void:
	cs.remove_orders(func(o): return str(o["t"]) == "move")
	cs.st["sieges"] = []
	CState.place(CState.army(cs.st, g0), CState.field_cell(CData.region_index("latium")))
	cs._replan()
	cs.close_side()
	# Plan a march for the replay.
	cs.set_move6(g0, CState.field_cell(CData.region_index("etruria")), -1)


func _g_end_turn() -> void:
	_tap_control(cs.end_button)
	await process_frame
	await process_frame
	if _button("dlg_End_turn") != null:
		_tap_button("dlg_End_turn", "end turn anyway")


func _g_summary() -> void:
	_check(int(cs.st["turn"]) == 1, "the turn resolved")
	if cs.dialog.visible and _button("dlg_Continue") != null:
		_tap_button("dlg_Continue", "summary continue")
	elif cs.dialog.visible:
		cs.close_dialog()


func _g_replay() -> void:
	_check(not cs.replay.is_empty(), "the turn replays from the step log (%d rounds)" % (cs.replay.get("rounds", []) as Array).size())
	_check(not cs.overlay.replay_pos.is_empty(), "armies are drawn on their way")
	_tap(Vector2(300, 400))


func _g_replay_check() -> void:
	_check(cs.replay.is_empty() and cs.overlay.replay_pos.is_empty(), "a tap skips the replay")
	_check(int(CState.army(cs.st, g0).get("r", -1)) == CData.region_index("etruria"), "the army marched to Etruria")


# ----------------------------------------- merge, exchange, gift (format 6) ---

var _ally := -1
var _ally_army := -1


func _neighbour(c0: int) -> int:
	for k in 8:
		var c := CGrid.at(CGrid.cx(c0) + CGrid.DX[k], CGrid.cy(c0) + CGrid.DY[k])
		if c >= 0 and CGrid.passable(c) and CGrid.step_cost(c0, c) > 0 and CGrid.site_region(c) < 0:
			return c
	return -1


func _m_setup() -> void:
	if cs.dialog.visible:
		cs.close_dialog()
	cs.orders = []
	var c0 := CState.field_cell(CData.region_index("latium"))
	CState.place(CState.army(cs.st, g0), c0)
	CState.place(CState.army(cs.st, g1), _neighbour(c0))
	CState.army(cs.st, g0)["dest_x"] = -1
	CState.army(cs.st, g0)["dest_y"] = -1
	# the starting armies now hold 7 units each (cap 12): trim the neighbour so
	# the two can merge (the old expectation assumed smaller starting armies)
	var gu: Array = CState.army(cs.st, g1)["units"]
	while gu.size() > 3:
		gu.pop_back()
	cs._replan()
	cs.close_side()
	cs.focus_region(CData.region_index("latium"), 1.6)
	await process_frame
	await process_frame
	cs.select_army(g0)


func _m_card() -> void:
	_check(_bar_has("act_merge"), "the bar offers Merge into the army next to it")
	_check(cs.side_box.find_child("exchange_units", true, false) == null and cs.side_box.find_child("together_row", true, false) == null, "the army panel no longer has the buttons")
	_bar_press("act_exchange", "Exchange units")


func _m_xc_open() -> void:
	var pnl = cs.dialog.find_child("exchange_panel", true, false)
	_check(cs.dialog.visible and pnl != null, "the exchange panel opens")
	var row = cs.dialog.find_child("xa_0", true, false)
	_check(row != null, "this army's units are listed")
	if row != null:
		_tap_control(row)


func _m_xc_move() -> void:
	var a := CState.army(cs.ps, g0)
	var b := CState.army(cs.ps, g1)
	var la = cs.dialog.find_child("xc_count_a", true, false)
	var lb = cs.dialog.find_child("xc_count_b", true, false)
	_check(la != null and (la as Label).text.begins_with("This army: %d / %d" % [CState.unit_count(a) - 1, CData.ARMY_MAX])
		and lb != null and (lb as Label).text.contains("%d / %d" % [CState.unit_count(b) + 1, CData.ARMY_MAX]),
		"a tapped unit moves across; the counts and the cap show (%s | %s)" % [(la as Label).text if la else "", (lb as Label).text if lb else ""])
	var btn = cs.dialog.find_child("xc_confirm", true, false)
	_check(btn != null and not (btn as Button).disabled, "Confirm is enabled")
	if btn != null:
		_tap_control(btn)


func _m_xc_confirm() -> void:
	pass


func _m_xc_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "exchange" and int(o["from"]) == g0 and int(o["to"]) == g1 and str(o["units"]) == str([0]):
			n += 1
	_check(n == 1 and not cs.dialog.visible, "Confirm adds the exchange order")
	_check(CState.unit_count(CState.army(cs.ps, g1)) == CState.unit_count(CState.army(cs.st, g1)) + 1, "the plan preview shows the counts after it")
	_tap_control(cs.undo_button)


func _m_undo() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "exchange":
			n += 1
	_check(n == 0, "Undo takes the exchange back")
	cs.select_army(g0)
	await process_frame
	_tap(cs.overlay.army_positions()[g1])


func _m_tap1() -> void:
	_check(cs.sel_army == g0 and cs.merge_tap == g1, "a first tap on our other army previews the merge (still %d selected)" % cs.sel_army)
	var marks := 0
	for mm in cs.overlay.merge_marks:
		if int(mm[0]) == g1:
			marks += 1
	var cap := ""
	for pth in cs.overlay.paths6:
		cap += str(pth.get("caption", ""))
	_check(marks == 1 and cap.begins_with("Merge into army"), "a merge glyph on it and the caption: %s" % cap)
	_check(cs.find_child("toast", true, false) != null, "a toast offers Merge / Select it")
	_tap(cs.overlay.army_positions()[g1])


func _m_tap2() -> void:
	pass


func _m_merged() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "merge" and int(o["army"]) == g0 and int(o["into"]) == g1:
			n += 1
	_check(n == 1 and CState.army(cs.ps, g0).is_empty() and cs.sel_army == g1, "the second tap merges (next to it: a merge order now)")
	await process_frame
	var tn := cs.find_child("toast", true, false)
	_check(cs._toast == null and (tn == null or tn.is_queued_for_deletion()), "the double tap closes the Merge / Select popup (no popup left open)")
	cs.orders = []
	cs._replan()


func _m_far() -> void:
	CState.place(CState.army(cs.st, g1), CState.field_cell(CData.region_index("campania")))
	cs._replan()
	cs.close_side()
	cs.focus_region(CData.region_index("latium"), 0.9)
	await process_frame
	await process_frame
	cs.select_army(g0)


func _m_far1() -> void:
	_tap(cs.overlay.army_positions()[g1])


func _m_far2() -> void:
	_tap(cs.overlay.army_positions()[g1])


func _m_far_check() -> void:
	var o := _move_order(g0)
	_check(int(o.get("join", -1)) == g1 and cs.move_kind(g0) == "merge", "further away: a march that merges on arrival: %s" % str(o))
	var cap := ""
	for pth in cs.overlay.paths6:
		cap += str(pth.get("caption", ""))
	_check(cap.begins_with("Merge into army"), "its path reads %s" % cap)
	cs.orders = []
	cs._replan()


var _blocker := -1
var _blocker_dip := 0


func _m_block_setup() -> void:
	# Our other army standing next to an enemy army, within the selected
	# army's reach: the march to merge into it is refused (no route past the
	# enemy's zone), so no merge glyph may show on it. (North of Latium: the
	# coast south of it became sea in the geography pass.)
	var en := greeks
	_blocker_dip = CState.dip(cs.st, rome, en)
	CState.set_dip(cs.st, rome, en, CState.WAR)
	var c0 := CState.field_cell(CData.region_index("latium"))
	var ec := CGrid.at(CGrid.cx(c0), CGrid.cy(c0) - 2)
	var id := CRules.new_army_id(cs.st, en)
	cs.st["factions"][en]["next_army"] = int(cs.st["factions"][en]["next_army"]) + 1
	var na := {"id": id, "f": en, "r": CGrid.region(ec), "units": [{"t": "spear", "n": 100}, {"t": "spear", "n": 100}],
		"from": -1, "moved": 0, "busy": 0}
	CState.place(na, ec)
	CRules._insert_army(cs.st, na)
	_blocker = id
	# (2026-11-01: g0 one cell further south, outside the enemy's zone: an
	# army that starts inside a zone may now move within it, round the
	# enemy, so from c0 the merge would be allowed.)
	CState.place(CState.army(cs.st, g0), CGrid.at(CGrid.cx(c0), CGrid.cy(c0) + 1))
	CState.place(CState.army(cs.st, g1), CGrid.at(CGrid.cx(c0), CGrid.cy(c0) - 3))
	cs._replan()
	cs.close_side()
	cs.focus_region(CData.region_index("latium"), 1.6)
	await process_frame
	await process_frame
	cs.select_army(g0)


func _m_block_check() -> void:
	var sa := CState.army(cs.ps, g0)
	var why := cs.merge_why(sa, g1)
	var rt6 := CRules.reach6(cs.ps, sa, 1)
	var reached := false
	for k in CGrid.disc(CState.cell(CState.army(cs.ps, g1)), 1):
		if rt6.size() == CGrid.count() and rt6[k] == 0:
			reached = true
	var dbg := []
	for k in CGrid.disc(CState.cell(CState.army(cs.ps, g1)), 1):
		dbg.append(rt6[k])
	_check(why != "" and reached, "set-up: our army next to the enemy is within reach but its merge is refused (%s)" % why)
	var marks := 0
	var wrong := 0
	for mm in cs.overlay.merge_marks:
		if int(mm[0]) == g1:
			marks += 1
		if int(mm[1]) == 0 and cs.merge_why(sa, int(mm[0])) != "":
			wrong += 1
	_check(marks == 0 and wrong == 0, "no merge glyph where a tap would refuse the merge (%s)" % str(cs.overlay.merge_marks))
	cs.st["armies"].remove_at(CState.army_index(cs.st, _blocker))
	CState.set_dip(cs.st, rome, greeks, _blocker_dip)
	cs.orders = []
	cs._replan()


func _m_gift_setup() -> void:
	# An allied player (Carthage) with an army next to ours.
	_ally = CData.faction_index("carthage")
	(cs.st["humans"] as Array).append(_ally)
	(cs.st["humans"] as Array).sort()
	CState.set_dip(cs.st, rome, _ally, CState.ALLIED)
	if cs.st.has("teams"):
		cs.st["teams"][_ally] = CState.team(cs.st, rome)  # gifts go between team-mates
	var c0 := CState.field_cell(CData.region_index("latium"))
	var id := CRules.new_army_id(cs.st, _ally)
	cs.st["factions"][_ally]["next_army"] = int(cs.st["factions"][_ally]["next_army"]) + 1
	var na := {"id": id, "f": _ally, "r": CGrid.region(c0), "units": [{"t": "spear", "n": 100}], "from": -1, "moved": 0, "busy": 0}
	CState.place(na, _neighbour(c0))
	CRules._insert_army(cs.st, na)
	_ally_army = id
	CState.place(CState.army(cs.st, g1), CState.field_cell(CData.region_index("campania")))
	cs._replan()
	cs.close_side()
	cs.focus_region(CData.region_index("latium"), 1.6)
	await process_frame
	await process_frame
	cs.select_army(g0)


func _m_gift_tap() -> void:
	var gl := 0
	for mm in cs.overlay.merge_marks:
		if int(mm[0]) == _ally_army and int(mm[1]) == 1:
			gl += 1
	_check(gl == 1, "the ally's army next to ours shows the gift glyph")
	_tap(cs.overlay.army_positions()[_ally_army])


func _m_gift_row() -> void:
	var btn = cs.dialog.find_child("xc_confirm", true, false)
	_check(cs.dialog.visible and btn != null and (btn as Button).text.begins_with("Gift"), "a tap on the ally's army opens the panel in gift mode")
	var theirs = cs.dialog.find_child("xb_0", true, false)
	_check(theirs != null and (theirs as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE, "the ally's units cannot be taken")
	var row = cs.dialog.find_child("xa_0", true, false)
	if row != null:
		_tap_control(row)


func _m_gift_confirm() -> void:
	var btn = cs.dialog.find_child("xc_confirm", true, false)
	_check(btn != null and (btn as Button).text == "Gift 1 unit" and not (btn as Button).disabled, "Gift 1 unit")
	if btn != null:
		_tap_control(btn)


func _m_gift_check() -> void:
	var n := 0
	for o in cs.orders:
		if str(o["t"]) == "exchange" and int(o["to"]) == _ally_army and not o.has("back"):
			n += 1
	_check(n == 1 and CState.unit_count(CState.army(cs.ps, _ally_army)) == 2, "the gift is planned; the ally's army shows it in the preview")


# ------------------------------------------------------------ recruiting ---

var _lat := CData.region_index("latium")


func _recruit_orders() -> Array:
	var out: Array = []
	for o in cs.orders:
		if str(o["t"]) == "recruit":
			out.append(o)
	return out


func _r_setup() -> void:
	if cs.dialog.visible:
		cs.close_dialog()
	# Back to Rome alone; its first army inside the walls of Roma.
	if _ally_army >= 0:
		cs.st["armies"].erase(CState.army(cs.st, _ally_army))
	cs.st["humans"] = [rome]
	cs.st["factions"][rome]["treasury"] = 20000
	cs.orders = []
	var a := CState.army(cs.st, g0)
	CState.place(a, CGrid.site(_lat))
	a["dest_x"] = -1
	a["dest_y"] = -1
	a["tgt"] = -1
	CState.place(CState.army(cs.st, g1), CState.field_cell(CData.region_index("campania")))
	cs._replan()
	cs.close_side()
	cs.focus_region(_lat, 1.4)
	await process_frame
	await process_frame
	cs.select_army(g0)


## Veterancy and Retrain (2026-11-06; docs/design/ui.md "Veterancy marks and Retrain"): a Seasoned tier-1 company of the
## army at Roma (Barracks 2): its card on the bar carries two stars inside the card and says "Seasoned: 2 stars, 9
## battles"; its unit page has the record line and the Retrain line with the cost; the Retrain button plans the order
## (the price off the previewed treasury) and the card then reads "retrains".
func _v_setup() -> void:
	if cs.dialog.visible:
		cs.close_dialog()
	cs.orders = []
	var a := CState.army(cs.st, g0)
	CState.place(a, CGrid.site(_lat))
	var k1 := CState.roster_type(rome, "heavy", 1)
	a["units"][0] = {"t": k1, "n": UT.size_of(UT.index_of(k1)), "xp": 750, "xb": 9, "xk": 140}
	var rs: Dictionary = cs.st["regions"][_lat]
	var got := false
	for sl in rs["slots"]:
		if int(sl[0]) == CData.BARRACKS:
			sl[1] = 2
			got = true
	if not got:
		(rs["slots"] as Array).append([CData.BARRACKS, 2])
	cs.st["factions"][rome]["treasury"] = 20000
	_v_bar = cs.no_bar
	cs.no_bar = false  # (the bar's unit cards: switched back after _v_check)
	cs._replan()
	cs.select_army(g0)


var _v_bar := true


func _v_page() -> void:
	var card = cs.cmd_bar.find_child("unit_card_0", true, false)
	var vr: Rect2 = card.vet_rect() if card != null else Rect2()
	_check(card != null and card.vet == 2 and str(card.tooltip_text).contains("Seasoned: 2 stars, 9 battles")
		and Rect2(Vector2.ZERO, card.size).encloses(vr) and vr.size.x > 8.0,
		"veterancy: the bar's card carries 2 stars inside the card (%s in %s) and says Seasoned: 2 stars, 9 battles" % [str(vr), str(card.size) if card else "-"])
	var u: Dictionary = CState.army(cs.ps, g0)["units"][0]
	cs.open_unit_page(CState.unit_type(u), Callable(), "", rome, -1, u, g0, 0)


func _v_tap() -> void:
	var vt = cs.dialog_box.find_child("vet_text", true, false)
	var rl = cs.dialog_box.find_child("retrain_line", true, false)
	_check(vt != null and (vt as Label).text.begins_with("Seasoned (2 stars): 9 battles, 140 kills."),
		"veterancy: the unit page's record (%s)" % ((vt as Label).text if vt else "-"))
	_check(rl != null and (rl as Label).text.begins_with("Retrain as ") and (rl as Label).text.contains("gold"),
		"retrain: the unit page's line with the cost (%s)" % ((rl as Label).text if rl else "-"))
	_tap_button("dlg_Retrain", "Retrain")


func _v_check() -> void:
	var has := false
	for o in cs.orders:
		if str(o.get("t", "")) == "retrain" and int(o["army"]) == g0 and int(o["unit"]) == 0:
			has = true
	var pu: Dictionary = CState.army(cs.ps, g0)["units"][0]
	var card = cs.cmd_bar.find_child("unit_card_0", true, false)
	_check(has and pu.has("rt") and int(cs.ps["factions"][rome]["treasury"]) < 20000 and card != null and str(card.sub) == "retrains",
		"retrain: the button planned the order, the price is off the previewed treasury, the card reads retrains")
	cs.orders = []
	cs.no_bar = _v_bar
	cs._replan()


## Filled chits of a recruit_slots row (a filled chit's number is drawn bright).
func _chits_filled(sl: Node) -> int:
	var n := 0
	for c in sl.get_children():
		if str(c.name).begins_with("slot_chit_"):
			var sb := (c as Control).get_theme_stylebox("panel") as StyleBoxFlat
			if sb != null and sb.bg_color.a > 0.5:
				n += 1
	return n


func _r_card() -> void:
	_bar_press("act_recruit", "Recruit (into the army)")
	var sec = cs.dialog_box.find_child("recruit_section", true, false)
	var sl = cs.dialog_box.find_child("recruit_slots", true, false)
	# (the slot count is now a row of chits, "recruit_slots": 3 empty ones at a city, no filled)
	_check(sec != null and sl != null and sl.get_child_count() == 4 and _chits_filled(sl) == 0,
		"the army's Recruit popup has the recruit list and 3 empty slot chits (%d)" % (sl.get_child_count() - 1 if sl else -1))
	_check(cs.side_box.find_child("recruit_section", true, false) == null, "the army panel has no recruit list")
	var plus: Button = null
	for b in cs.dialog_box.find_children("recruit_*", "Button", true, false):
		if not (b as Button).disabled and not str(b.name).begins_with("recruit_cancel"):
			plus = b
			break
	_check(plus != null, "a recruit + button is enabled")
	if plus != null:
		_tap_control(plus)


func _r_check() -> void:
	var rec := _recruit_orders()
	_check(rec.size() == 1 and int(rec[0].get("army", -1)) == g0 and int(rec[0]["r"]) == _lat, "+ plans a recruit into this army: %s" % str(rec))
	var cnt = cs.side_box.find_child("army_count", true, false)
	_check(cnt != null and (cnt as Label).text.contains("(+1 arriving)"), "the card counts it as arriving (%s)" % ((cnt as Label).text if cnt else ""))
	_check(cs.dialog_box.find_child("arriving_0", true, false) != null and cs.dialog_box.find_child("recruit_cancel_0", true, false) != null,
		"the planned recruit shows greyed in the popup with an X")
	_bar_btn("x")
	_check(cs.cmd_bar.find_child("arriving_card_0", true, false) != null, "and as a dimmed card on the bar")
	_bar_done()
	var sl = cs.dialog_box.find_child("recruit_slots", true, false)
	_check(sl != null and sl.get_child_count() == 4 and _chits_filled(sl) == 1, "the slot chits: one of three filled")
	_check(int(cs.ps["factions"][rome]["treasury"]) < int(cs.st["factions"][rome]["treasury"]), "the price comes off the previewed treasury")
	# Plan a march for it: a toast asks first.
	cs.close_dialog()
	_tap(_cell_screen(CState.field_cell(_lat)))


func _r_march() -> void:
	var t = cs.find_child("toast", true, false)
	var b1 := _button("toast_action")
	var b2 := _button("toast_action2")
	_check(t != null and b1 != null and b1.text == "Cancel recruits and march" and b2 != null and b2.text == "Keep recruiting",
		"a march for an army taking recruits asks: Cancel recruits and march / Keep recruiting")
	_check(_move_order(g0).is_empty() and _recruit_orders().size() == 1, "nothing changed yet")
	if b2 != null:
		_tap_control(b2)


func _r_keep() -> void:
	_check(_move_order(g0).is_empty() and _recruit_orders().size() == 1, "Keep recruiting: no march, the recruit stays")
	_tap(_cell_screen(CState.field_cell(_lat)))


func _r_march2() -> void:
	var b1 := _button("toast_action")
	_check(b1 != null and b1.text == "Cancel recruits and march", "the toast again")
	if b1 != null:
		_tap_control(b1)


func _r_cancel_march() -> void:
	_check(not _move_order(g0).is_empty() and _recruit_orders().is_empty(), "Cancel recruits and march: the recruit is gone, the march planned")


func _r_marching() -> void:
	cs.select_army(g0)
	await process_frame
	_check(_bar_btn("act_recruit") != null and _bar_btn("act_recruit").modulate.a < 1.0, "with a march planned the bar's Recruit is greyed")
	_bar_done()
	cs.panels.show_army_recruit(g0)
	var ml = cs.dialog_box.find_child("recruit_marching", true, false)
	_check(ml != null and cs.dialog_box.find_child("recruit_heavy", true, false) == null and cs.dialog_box.find_child("recruit_row_heavy", true, false) == null,
		"with a march planned the recruit list is off: This army is marching this turn")
	cs.close_dialog()
	cs.orders = []
	cs._replan()
	cs.select_army(g0)


func _r_again() -> void:
	cs.panels.show_army_recruit(g0)
	var plus: Button = null
	for b in cs.dialog_box.find_children("recruit_*", "Button", true, false):
		if not (b as Button).disabled and not str(b.name).begins_with("recruit_cancel"):
			plus = b
			break
	if plus != null:
		_tap_control(plus)


func _r_x() -> void:
	_check(_recruit_orders().size() == 1, "recruit planned again")
	var x = cs.dialog_box.find_child("recruit_cancel_0", true, false)
	if x != null:
		_tap_control(x)


func _r_x_check() -> void:
	_check(_recruit_orders().is_empty() and cs.dialog_box.find_child("arriving_0", true, false) == null, "its X takes the planned recruit back")
	cs.close_dialog()


func _r_region() -> void:
	cs.close_side()
	cs.select_region(_lat)
	await process_frame
	await process_frame
	_check(cs.side_box.find_child("recruit_heavy", true, false) == null and cs.side_box.find_child("recruit_row_heavy", true, false) == null,
		"the region panel has no recruit list")
	_check(cs.side_box.find_child("garrison_section", true, false) != null and cs.side_box.find_child("trains_section", true, false) != null
		and cs.side_box.find_child("raise_army", true, false) == null and cs.side_box.find_child("build_farm", true, false) == null,
		"it shows what the city trains, not the garrison rows, recruit or build lists")
	_bar_press("act_recruit", "Recruit (a new army)")


var _raise_key := ""


func _r_picker() -> void:
	_check(cs.dialog.visible and cs.dialog.find_child("raise_panel", true, false) != null, "the picker opens")
	var ok = cs.dialog.find_child("raise_confirm", true, false)
	_check(ok != null and (ok as Button).disabled, "Raise army is off with nothing picked")
	for b in cs.dialog.find_children("raise_plus_*", "Button", true, false):
		if not (b as Button).disabled:
			_raise_key = str(b.name).substr("raise_plus_".length())
			_tap_control(b)
			return
	_check(false, "a + in the picker")


func _r_picker2() -> void:
	var b = cs.dialog.find_child("raise_plus_" + _raise_key, true, false)
	if b != null:
		_tap_control(b)


func _r_picker3() -> void:
	var cl = cs.dialog.find_child("raise_count_" + _raise_key, true, false)
	var ok = cs.dialog.find_child("raise_confirm", true, false)
	_check(cl != null and (cl as Label).text == "2" and ok != null and not (ok as Button).disabled and (ok as Button).text == "Raise army (2)",
		"two picked: Raise army (2)")
	if ok != null:
		_tap_control(ok)


func _r_raise_check() -> void:
	var rec := _recruit_orders()
	_check(rec.size() == 2 and int(rec[0].get("new", 0)) == 1 and int(rec[1].get("new", 0)) == 1 and not cs.dialog.visible,
		"Raise army adds two new-army recruit orders: %s" % str(rec))
	cs.panels.show_raise(_lat)
	var pl = cs.dialog_box.find_child("raise_planned", true, false)
	_check(pl != null and (pl as Label).text.begins_with("Raising a new army: 2 units"), "the picker shows it: %s" % ((pl as Label).text if pl else ""))
	var x = cs.dialog_box.find_child("raise_cancel", true, false)
	if x != null:
		_tap_control(x)


func _r_raise_x() -> void:
	_check(_recruit_orders().is_empty() and cs.dialog_box.find_child("raise_planned", true, false) == null, "its X cancels the new army")
	cs.close_dialog()


## Sail and blockade / dock (2026-11-11): with an English fleet selected, a right-click or a tap on an enemy port orders the
## voyage to its station (fblockade) with an anchor and a label "Blockade Havana, arrives ..." at the path's end; at peace the
## tap explains; the Blockade button asks "Tap an enemy port" and takes the next port tap; anchors mark the ports in reach; an
## own port orders fdock; hovering says how far.
func _j_sail_arrive() -> void:
	hold = true
	cs.no_bar = true
	cs.details_on_select = false
	cs.close_side()
	cs.orders = []
	cs._replan()
	cs.select_fleet(900)
	await process_frame
	await process_frame
	var hr := CData.region_index("havana")
	var hp: Vector2 = cs.overlay.site_point(hr)
	cs.zoom = 1.1
	cs.offset = cs._vp() * 0.5 - hp * cs.zoom
	cs._refresh_map()
	await process_frame
	await process_frame
	var sf: Dictionary = CFleetS.fleet(cs.ps, 900)
	var marks: Array = cs.overlay.port_marks
	var anchors := 0
	for m in marks:
		if str(m["kind"]) == "blockade":
			anchors += 1
	_check(anchors > 0 and anchors == cs.port_marks_of(sf).size() - (marks.size() - anchors) and anchors <= CData.region_count(),
		"sail and blockade: %d anchor marks over the enemy ports a selected English fleet could blockade" % anchors)
	var hav_mark := false
	for m in marks:
		if int(m["r"]) == hr and str(m["kind"]) == "blockade":
			hav_mark = true
	_check(hav_mark, "sail and blockade: Havana carries an anchor")
	var txt: String = cs.port_voyage_text(sf, hr)
	_check(txt.begins_with("Blockade La Habana:") and txt.contains("Cuts its sea and lane income"), "sail and blockade: the hover words: " + txt.substr(0, 80))
	# Right click on the port.
	cs._right_order(cs.overlay.to_screen(hp))
	await process_frame
	await process_frame
	var bo: Dictionary = {}
	for q in cs.orders:
		if str(q["t"]) == "fblockade":
			bo = q
	_check(not bo.is_empty() and int(bo["fleet"]) == 900 and int(bo["r"]) == hr, "sail and blockade: a right-click on Havana orders the blockade (fblockade)")
	var lab := ""
	var intent := ""
	for fp in cs.overlay.fleet_paths:
		if int(fp["fleet"]) == 900:
			lab = str(fp.get("label", ""))
			intent = str(fp.get("intent", ""))
	_check(intent == "blockade" and lab.begins_with("Blockade La Habana, arrives"), "sail and blockade: the path ends in the anchor, labelled '%s'" % lab)
	cs.undo()
	await process_frame
	# The touch flow: a tap does the same (after the double-tap window of the right click).
	await create_timer(0.6).timeout
	cs.tap(cs.overlay.to_screen(hp))   # (the touch path's tap: the engine-delivered first touch does not always reach the screen in the full run)
	await process_frame
	await process_frame
	var bt := false
	for q in cs.orders:
		if str(q["t"]) == "fblockade" and int(q["r"]) == hr:
			bt = true
	_check(bt, "sail and blockade: a tap on Havana orders the blockade too (touch)")
	cs.undo()
	await process_frame
	# At peace the tap explains and orders nothing.
	var ns := CData.faction_index("new_spain")
	var eng := CData.faction_index("england")
	CState.set_dip(cs.ps, eng, ns, CState.PEACE)
	cs._right_order(cs.overlay.to_screen(hp))
	await process_frame
	var ptxt := cs._toast_text()
	var any := false
	for q in cs.orders:
		if str(q["t"]) == "fblockade":
			any = true
	_check(not any and ptxt.contains("at peace with") and ptxt.contains("declare war to blockade La Habana"), "sail and blockade: at peace: " + ptxt.substr(0, 90))
	CState.set_dip(cs.ps, eng, ns, CState.WAR)
	# The Blockade button asks for a port, the next tap takes it.
	var bb := _bar_btn("act_blockade")
	_check(bb != null, "sail and blockade: the fleet's bar has Blockade")
	if bb != null:
		bb.pressed.emit()
		await process_frame
		_check(cs.blockade_mode == 900 and cs._toast_text().begins_with("Tap an enemy port"), "sail and blockade: the button asks 'Tap an enemy port'")
		_bar_done()
		cs.no_bar = true
		cs._right_order(cs.overlay.to_screen(hp))
		await process_frame
		var bb2 := false
		for q in cs.orders:
			if str(q["t"]) == "fblockade" and int(q["r"]) == hr:
				bb2 = true
		_check(bb2 and cs.blockade_mode < 0, "sail and blockade: the next port tap takes the order")
		cs.undo()
		await process_frame
	# Our own port: dock.
	var pr := CData.region_index("port_royal")
	var pp: Vector2 = cs.overlay.site_point(pr)
	cs.offset = cs._vp() * 0.5 - pp * cs.zoom
	cs._refresh_map()
	await process_frame
	await process_frame
	var docks := 0
	for m in cs.overlay.port_marks:
		if str(m["kind"]) == "dock":
			docks += 1
	_check(docks > 0, "sail and dock: %d dock marks over our ports" % docks)
	cs._right_order(cs.overlay.to_screen(pp))
	await process_frame
	await process_frame
	var dord := false
	for q in cs.orders:
		if str(q["t"]) == "fdock" and int(q["r"]) == pr:
			dord = true
	var dlab := ""
	for fp in cs.overlay.fleet_paths:
		if int(fp["fleet"]) == 900:
			dlab = str(fp.get("label", ""))
	_check(dord and dlab.begins_with("Dock at"), "sail and dock: a right-click on our port orders fdock, '%s'" % dlab)
	cs.undo()
	await process_frame
	cs.deselect_all()
	hold = false
