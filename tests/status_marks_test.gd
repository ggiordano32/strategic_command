extends SceneTree
## Unit status marks (docs/design/ui.md "Unit status marks"; game/status_marks.gd), in the 3D view (a window):
##   godot --path . --resolution 844x390 -s tests/status_marks_test.gd [-- --shots=DIR] [--bench]
## A scripted field: poisoned bowmen shoot a unit of each side, a strong spear unit melees a weak one and a weak ours a
## strong one. Checks: a poisoned unit shows the drop on its marker and (ours) its card, with the count in the plate's
## sentence; the unit losing a scripted melee shows the losing mark and its opponent the winning one within 10 s of
## contact; the marks follow the fog rule (a unit we do not see draws none); no flicker (a 60 s even melee changes a
## unit's state at most once in 3 s); the marks never write the sim (a run with the tracker hashes like one without);
## the zoomed-out view keeps only the losing mark; a long press on a mark row opens the plate and not the book.
## --bench: frame ms on battle_2000 in 3D with the marks off and on. Exits 0 / 1.

const Battle := preload("res://game/battle.gd")
const Overlay := preload("res://game/overlay.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const StatusMarks := preload("res://game/status_marks.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const UP := 768
const DOWN := 256

var ok := true
var b: Battle
var _shots := ""
var _bench := false
var _tag := ""


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	Input.use_accumulated_input = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	BoardView.force = "3d"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.substr(8)
		if a.begins_with("--tag="):
			_tag = a.substr(6)
		if a == "--bench":
			_bench = true
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _scenario() -> Dictionary:
	var bow := UT.index_of("native_bowmen")
	var war := UT.index_of("native_warriors")
	var spear := UT.index_of("spear")
	var pa := UT.ammo_index("poison_arrows")
	var us: Array = []
	us.append(Scenarios.unit(0, bow, UT.size_of(bow), 60, 200, UP))    # 0 ours, poison arrows at 1
	us[0]["ak"] = pa
	us.append(Scenarios.unit(1, war, 60, 60, 140, DOWN))                # 1 theirs: poisoned
	us.append(Scenarios.unit(1, bow, UT.size_of(bow), 160, 140, DOWN))  # 2 theirs, poison arrows at 3
	us[2]["ak"] = pa
	us.append(Scenarios.unit(0, war, 60, 160, 200, UP))                 # 3 ours: poisoned
	us.append(Scenarios.unit(0, spear, 100, 260, 200, UP))              # 4 ours, strong: wins
	us.append(Scenarios.unit(1, war, 30, 260, 150, DOWN))               # 5 theirs, weak
	us.append(Scenarios.unit(0, war, 30, 360, 200, UP))                 # 6 ours, weak: loses
	us.append(Scenarios.unit(1, spear, 100, 360, 150, DOWN))            # 7 theirs, strong
	var orders: Array = [Scenarios.attack(0, 0, 1, 0), Scenarios.attack(0, 2, 3, 0),
		Scenarios.attack(0, 4, 5, 1), Scenarios.attack(0, 5, 4, 1), Scenarios.attack(0, 6, 7, 1), Scenarios.attack(0, 7, 6, 1)]
	orders.append({"tick": 0, "type": BattleSim.ORDER_AMMO, "unit": 0, "on": 1})
	orders.append({"tick": 0, "type": BattleSim.ORDER_AMMO, "unit": 2, "on": 1})
	var sc := Scenarios._test(us, orders)
	sc["width_m"] = 460
	sc["height_m"] = 300
	return sc


func _open(sc: Dictionary) -> void:
	if b != null:
		b.queue_free()
		await _f(2)
	b = Battle.new()
	b.custom_scenario = sc
	b.player_side = 0
	b.seed_value = 5
	b.dive = false
	root.add_child(b)
	await _f(6)
	b._set_paused(true)


func _shot(name: String) -> void:
	if _shots == "":
		return
	await _f(3)
	root.get_texture().get_image().save_png("%s/%s_%s.png" % [_shots, name, _tag])


func _step(secs: int) -> void:
	for t in secs * 10:
		b.sim.step()
		b.overlay.marks.update(b.sim)


func _run() -> void:
	await _f(3)
	if _bench:
		await _run_bench()
		quit(0)
		return
	await _open(_scenario())
	var sim: BattleSim = b.sim
	var mk: StatusMarks = b.overlay.marks
	_check(b.view3d != null and BoardView.v3d, "the 3D view is up")
	# --- the melee tide, second by second; contact is the first second a unit fights
	var contact := -1
	var win_at := -1
	var lose_at := -1
	var flips := {4: [], 5: [], 6: [], 7: []}
	var last := {4: 0, 5: 0, 6: 0, 7: 0}
	for t in 600:
		sim.step()
		mk.update(sim)
		var s: int = sim.tick / 10
		if contact < 0 and sim.u_fighting[4] > 0 and sim.u_fighting[6] > 0:
			contact = s
		for u in [4, 5, 6, 7]:
			if mk.tide[u] != last[u]:
				flips[u].append(s)
				last[u] = mk.tide[u]
		if contact >= 0 and win_at < 0 and mk.tide[4] > 0 and mk.tide[5] < 0:
			win_at = s
		if contact >= 0 and lose_at < 0 and mk.tide[6] < 0 and mk.tide[7] > 0:
			lose_at = s
		if win_at >= 0 and lose_at >= 0 and sim.u_poisoned[1] > 0 and sim.u_poisoned[3] > 0:
			break
	print("contact at %d s, win mark at %d, lose mark at %d; flips %s" % [contact, win_at, lose_at, str(flips)])
	_check(contact >= 0, "the two melees made contact")
	_check(win_at >= 0 and win_at - contact <= 10, "the strong unit shows winning and its opponent losing within 10 s of contact (%d s)" % (win_at - contact))
	_check(lose_at >= 0 and lose_at - contact <= 10, "the weak unit of ours shows losing and its opponent winning within 10 s of contact (%d s)" % (lose_at - contact))
	_check(sim.u_poisoned[1] > 0 and sim.u_poisoned[3] > 0, "the poisoned arrows told: %d men of theirs, %d of ours" % [sim.u_poisoned[1], sim.u_poisoned[3]])
	var ov = b.overlay
	ov.queue_redraw()
	await _f(4)
	b.hud.update_cards(sim)
	ov.queue_redraw()
	await _f(2)
	_check(mk.marks_of(sim, 1).has("poison") and mk.marks_of(sim, 3).has("poison"), "both poisoned units carry the drop")
	print("default zoom ", b.camera.zoom)
	_check(ov.marks_drawn >= 3, "the markers draw their marks (%d)" % ov.marks_drawn)
	var f3 = b.hud._faces[3]
	_check(f3.marks.has("poison"), "our poisoned unit's card carries the drop")
	var ln: Array = mk.lines_of(sim, 3)
	_check(not ln.is_empty() and str(ln[0]).begins_with("Poisoned: %d men" % sim.u_poisoned[3]), "the plate says it: \"%s\"" % (ln[0] if not ln.is_empty() else ""))
	_check(b.hud._faces[4].marks.has("win") and b.hud._faces[6].marks.has("lose") or b.hud._faces[6].marks.has("lose!"),
		"the cards show the winning and the losing mark")
	var l6: Array = mk.lines_of(sim, 6)
	print("plate 6: ", l6)
	_check(not l6.is_empty() and str(l6[-1]).begins_with("Losing the melee: "), "the losing plate reads \"Losing the melee: ...\"")
	_check(mk.marks_of(sim, 0).size() <= StatusMarks.MAX_MARKS, "at most three marks a unit")
	# --- a burning unit: the flame, last but the tide's mark
	sim.u_burn[6] = 20
	_check(mk.marks_of(sim, 6).has("burn") and mk.marks_of(sim, 6).find("burn") > 0 and str(mk.marks_of(sim, 6)[0]).begins_with("lose"),
		"a burning unit shows the flame after the losing mark (%s)" % str(mk.marks_of(sim, 6)))
	sim.u_burn[6] = 0
	# --- the zoomed-out view keeps only the losing mark
	b.camera.zoom = Vector2.ONE * 0.15
	await _f(3)
	_check(ov.marks_shown(7).is_empty() == (not mk.marks_of(sim, 7).any(func(m): return str(m).begins_with("lose"))) and ov.marks_shown(3).is_empty() and ov.marks_shown(6).size() == 1,
		"zoomed far out only the losing mark stays")
	b.camera.zoom = Vector2.ONE * 1.1
	b._cam_to(Vector2(310, 185) * Battle.PX_PER_M)
	ov.queue_redraw()
	await _f(4)
	await _shot("status_marks_melee")
	b.camera.zoom = Vector2.ONE * 0.6
	b._cam_to(Vector2(210, 175) * Battle.PX_PER_M)
	ov.queue_redraw()
	await _f(4)
	await _shot("status_marks_field")
	# --- the fog rule: a unit we do not see draws no marks
	b.camera.zoom = Vector2.ONE * 1.0
	await _f(3)
	var before: int = ov.marks_drawn
	sim.vis_on = 1
	for u in sim.n_units:
		sim.u_seen[u] = 1
	ov.queue_redraw()
	await _f(2)
	var seen_n: int = ov.marks_drawn
	var shown_hidden: int = ov.marks_shown(1).size() + ov.marks_shown(7).size()
	sim.u_seen[1] = 0
	sim.u_seen[7] = 0
	ov.queue_redraw()
	await _f(2)
	var hid_n: int = ov.marks_drawn
	_check(hid_n == seen_n - shown_hidden and shown_hidden > 0, "a unit we do not see draws no marks (%d with them seen, %d with units 1 and 7 hidden: %d marks fewer)" % [seen_n, hid_n, seen_n - hid_n])
	sim.vis_on = 0
	_check(before >= 0, "fog check ran")
	# --- the plate: a long press on the row of marks
	b.camera.zoom = Vector2.ONE * 2.0
	b._cam_to(Vector2(sim.u_cx[3], sim.u_cy[3]) / 1024.0 * Battle.PX_PER_M)
	await _f(4)
	var mr := maxf(ov.MARKER_MIN_R, ov.MARKER_SCREEN_R / b.camera.zoom.x)
	var row := BoardView.to_board(Vector2(sim.u_cx[3], sim.u_cy[3]) / 1024.0 * Battle.PX_PER_M) - Vector2(0, Overlay.marker_dy(mr) + ov.mark_row_dy(mr))
	_check(ov.mark_unit_at(row, mr) == 3, "a point on unit 3's mark row finds unit 3")
	_check(ov.mark_unit_at(row + Vector2(0, 300), mr) < 0, "a point far from any row finds none")
	ov.inspect_marks(3)
	ov.queue_redraw()
	await _f(3)
	await _shot("status_marks_plate")
	ov._mark_plate_u = -1
	# --- melee and missile deaths apart: a strong spear unit wins its melee while bowmen shoot it from the side
	var bowm := UT.index_of("native_bowmen")
	var war := UT.index_of("native_warriors")
	var mix := Scenarios._test([
		Scenarios.unit(0, war, 200, 260, 200, UP), Scenarios.unit(1, war, 30, 260, 150, DOWN),
		Scenarios.unit(1, bowm, UT.size_of(bowm), 330, 170, DOWN), Scenarios.unit(1, bowm, UT.size_of(bowm), 340, 190, DOWN),
		Scenarios.unit(1, bowm, UT.size_of(bowm), 190, 180, DOWN)],
		[Scenarios.attack(0, 0, 1, 1), Scenarios.attack(0, 1, 0, 1), Scenarios.attack(0, 2, 0, 0), Scenarios.attack(0, 3, 0, 0),
		Scenarios.attack(0, 4, 0, 0)])
	mix["width_m"] = 460
	mix["height_m"] = 300
	await _open(mix)
	var m3: StatusMarks = b.overlay.marks
	var alive_at := {}   # sim second -> men alive of unit 0
	var seen_both := -1
	var seen_lose := false
	var sums_ok := true
	var max_m := 0
	var max_me := 0
	var last_sums := ""
	for t in 600:
		b.sim.step()
		m3.update(b.sim)
		max_m = maxi(max_m, m3.last_own_m[0])
		max_me = maxi(max_me, m3.last_own[0])
		if b.sim.tick % 10 == 0:
			var n: int = b.sim.tick / 10
			alive_at[n] = b.sim.u_alive[0]
			if alive_at.has(n - StatusMarks.WIN_SEC):
				var delta: int = alive_at[n - StatusMarks.WIN_SEC] - alive_at[n]
				var tot: int = m3.last_own[0] + m3.last_own_m[0] + m3.last_own_o[0]
				if tot != delta:
					sums_ok = false
					last_sums = "second %d: plate %d + %d + %d vs alive delta %d" % [n, m3.last_own[0], m3.last_own_m[0], m3.last_own_o[0], delta]
			var mm: Array = m3.marks_of(b.sim, 0)
			if mm.has("lose") or mm.has("lose!"):
				seen_lose = true
			if seen_both < 0 and mm.has("win") and mm.has("fire"):
				seen_both = n
	var fm: Array = m3.marks_of(b.sim, 0)
	print("mixed: marks of unit 0 at the end ", fm, " first win+fire at ", seen_both, " s; plate ", m3.lines_of(b.sim, 0), " ", last_sums)
	_check(seen_both > 0 and not seen_lose, "a unit winning its melee while shot from afar shows winning plus under fire, never losing (both at %d s)" % seen_both)
	_check(sums_ok, "the plate's melee, missile and other deaths add up to the alive delta over the window (%s)" % last_sums)
	_check(max_m > 0 and max_me > 0, "missile deaths are told from melee deaths (at most %d missile and %d melee in a window)" % [max_m, max_me])
	# --- priority with four states, at most three marks
	var sm := b.sim
	var tk: StatusMarks = m3
	sm.poi_on = 1
	sm.u_poisoned[0] = 4
	sm.u_burn[0] = 10
	tk.tide[0] = -1; tk.fire[0] = -1
	sm.u_morale[0] = 900
	_check(str(tk.marks_of(sm, 0)) == '["lose", "fire", "poison"]', "priority, four states: losing, under fire, poisoned, burning keep the first three (%s)" % str(tk.marks_of(sm, 0)))
	tk.tide[0] = 1
	_check(str(tk.marks_of(sm, 0)) == '["fire", "poison", "burn"]', "priority: under fire, poisoned, burning beat winning (%s)" % str(tk.marks_of(sm, 0)))
	tk.fire[0] = 1
	_check(str(tk.marks_of(sm, 0)) == '["poison", "burn", "win"]', "priority: poisoned, burning, winning beat a won exchange of fire (%s)" % str(tk.marks_of(sm, 0)))
	sm.u_burn[0] = 0
	_check(str(tk.marks_of(sm, 0)) == '["poison", "win", "fire+"]', "priority: all of them last (%s)" % str(tk.marks_of(sm, 0)))
	tk.tide[0] = 0; tk.fire[0] = -1
	for ml in tk.lines_of(sm, 0):
		print("plate: ", ml)
	_check(str(tk.lines_of(sm, 0)[0]).begins_with("Under fire: %d men lost to missiles, %d of theirs." % [tk.last_own_m[0], tk.last_opp_m[0]]), "the fire plate names its numbers")
	# --- desktop hover: rest on the row 0.4 s: the plate, it follows, it closes when the pointer leaves
	var ov3 = b.overlay
	ov3.marks_on = true
	b.camera.zoom = Vector2.ONE * 2.0
	b._cam_to(Vector2(sm.u_cx[0], sm.u_cy[0]) / 1024.0 * Battle.PX_PER_M)
	await _f(4)
	tk.tide[0] = 1; tk.fire[0] = -1
	var mr3 := maxf(ov3.MARKER_MIN_R, ov3.MARKER_SCREEN_R / b.camera.zoom.x)
	var rowp: Vector2 = b.get_canvas_transform() * (b.marker_board(0, mr3) - Vector2(0, ov3.mark_row_dy(mr3)))
	b._last_touch = true   # (the frame loop's own hover pass, on the real pointer, stays out of the way; the checks call it)
	b._mark_hover_update(rowp, 1000)
	_check(ov3.mark_hover_u < 0, "hover: no plate at once")
	b._mark_hover_update(rowp, 1200)
	_check(ov3.mark_hover_u < 0, "hover: none at 0.2 s")
	b._mark_hover_update(rowp, 1450)
	_check(ov3.mark_hover_u == 0, "hover: the plate after 0.4 s on the row")
	ov3.queue_redraw()
	await _f(2)
	await _shot("status_marks_hover")
	b._mark_hover_update(rowp + Vector2(300, 200), 1500)
	_check(ov3.mark_hover_u < 0, "hover: the plate closes when the pointer leaves")
	# the card's marks
	b.hud.update_cards(sm)
	await _f(3)
	var cf = b.hud._faces[0]
	cf.queue_redraw()
	await _f(3)
	_check(not cf.last_mslots.is_empty(), "hover: our card shows marks (%d)" % cf.last_mslots.size())
	if not cf.last_mslots.is_empty():
		var cp: Vector2 = cf.get_global_rect().position + (cf.last_mslots[0][1] as Vector2)
		_check(b.hud.card_mark_unit_at(cp) == 0, "hover: a point on a card mark finds its unit")
		b._mark_hover_update(cp, 2000)
		b._mark_hover_update(cp, 2500)
		_check(ov3.mark_hover_u == 0, "hover: resting on the card's mark shows the plate")
		b._mark_hover_update(Vector2(2, 2), 2600)
		_check(ov3.mark_hover_u < 0, "hover: it closes when the pointer leaves the card")
	# --- no flicker: a 60 s even melee
	var even := Scenarios._test([
		Scenarios.unit(0, UT.index_of("spear"), 200, 150, 200, UP), Scenarios.unit(1, UT.index_of("spear"), 200, 150, 150, DOWN)],
		[Scenarios.attack(0, 0, 1, 1), Scenarios.attack(0, 1, 0, 1)])
	await _open(even)
	var m2: StatusMarks = b.overlay.marks
	var times: Array = [[], []]
	var lastt := [0, 0]
	var fight_s := 0
	for t in 700:
		b.sim.step()
		m2.update(b.sim)
		if b.sim.u_fighting[0] > 0:
			fight_s += 1
		for u in 2:
			if m2.tide[u] != lastt[u]:
				times[u].append(b.sim.tick / 10)
				lastt[u] = m2.tide[u]
	var gap_ok := true
	for u in 2:
		for i in range(1, times[u].size()):
			if int(times[u][i]) - int(times[u][i - 1]) < StatusMarks.HOLD_SEC:
				gap_ok = false
	print("even melee: fought %.0f s, changes unit 0 %s, unit 1 %s" % [fight_s / 10.0, str(times[0]), str(times[1])])
	_check(fight_s >= 450 and gap_ok, "an even 60 s melee: at most one state change per 3 s (fought %.0f s, %d + %d changes)" % [fight_s / 10.0, times[0].size(), times[1].size()])
	# --- the view never writes the sim: the same run with and without the tracker hashes alike
	var sc := _scenario()
	var h1 := BattleSim.new()
	h1.setup(sc, 5)
	var h2 := BattleSim.new()
	h2.setup(sc, 5)
	var trk := StatusMarks.new()
	for t in 900:
		h1.step()
		h2.step()
		trk.update(h2)
		trk.marks_of(h2, t % h2.n_units)
		trk.lines_of(h2, t % h2.n_units)
	_check(h1.state_hash() == h2.state_hash(), "a run with the marks sampled hashes like one without (%08x)" % h1.state_hash())
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _run_bench() -> void:
	var res := {false: [], true: []}
	b = Battle.new()
	b.scenario_id = "battle_2000"
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _f(30)
	b._set_paused(false)
	b.speed_q = 4
	await _f(60)
	for rnd in 3:
		for on in [false, true]:
			b.overlay.marks_on = on
			await _f(20)
			var t0 := Time.get_ticks_usec()
			await _f(240)
			res[on].append((Time.get_ticks_usec() - t0) / 240000.0)
	var us := 0
	for i in 200:
		b.overlay.marks._sec = -1
		var t1 := Time.get_ticks_usec()
		b.overlay.marks.reset(b.sim)
		b.overlay.marks.update(b.sim)
		us += Time.get_ticks_usec() - t1
	print("battle_2000 n_units %d: frame ms marks off %s, on %s; sample %.0f us" % [b.sim.n_units, str(res[false]), str(res[true]), us / 200.0])
