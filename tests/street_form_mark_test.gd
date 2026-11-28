extends SceneTree
## The "Forming" status mark (docs/design/battle_sim.md "Shot forms across the street when charged", the view's mark; view only:
## game/status_marks.gd marks_of / lines_of read BattleSim.street_forming). The sim's street-form set piece (tests/determinism_test.gd
## _check_street_form: 60 musketeers halted in cover_town's street mouth, 120 heavy foot charging from 60 m, 60 pikemen standing up the
## street) is stepped by hand, the tracker updated every tick, marks_of asked for every unit every tick. Over two seeds:
##  (a) before the charge order and before the latch no unit shows "form", and the musketeers are in cover;
##  (b) while street_forming(0) is true the musketeers show "form" with its sentence, and never otherwise: the mark equals the accessor
##      (for a READY unit with men: a routed or destroyed unit shows no marks) at every tick; it shows at least once, and ends again after the latch (the line goes back to cover, or is gone);
##  (c) the heavy foot and the pikemen (units 1 and 2) never show it, nor does a unit that is not READY;
##  (d) the mark costs nothing to the sim: the hashes of a run that asks for the marks equal those of a run that never asks;
##  (e) the field marker's own path (Overlay.marks_shown, what _draw_status_marks draws): a latched own unit's marker shows "form" (the
##      far-out view keeps only the losing mark), an enemy unit latched by hand but hidden by fog shows nothing, and does when seen.
##  The card's word is in tests/street_form_card_test.gd (a window).
##   godot --headless --path . -s tests/street_form_mark_test.gd
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const StatusMarks := preload("res://game/status_marks.gd")
const UT := preload("res://sim/unit_types.gd")
const Battle := preload("res://game/battle.gd")
const FM := preload("res://sim/fixed_math.gd")
const SEEDS := [11, 22]
const TICKS := 1500
const ORDER_AT := 50
const GAP := 60
const PIKES := 100

var fails := 0


func _chk(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)


func _sc() -> Dictionary:
	var sc := Scenarios.cover_town(UT.index_of("musketeers"), UT.index_of("heavy"), 60, 120)
	var d: Dictionary = sc["units"][0]
	var a: Dictionary = sc["units"][1]
	var dx := int(a["x_m"]) - int(d["x_m"])
	var dy := int(a["y_m"]) - int(d["y_m"])
	var l := maxi(FM.isqrt(dx * dx + dy * dy), 1)
	a["x_m"] = int(d["x_m"]) + dx * GAP / l
	a["y_m"] = int(d["y_m"]) + dy * GAP / l
	sc["units"].append(Scenarios.unit(1, UT.index_of("w_pikemen"), 60, int(d["x_m"]) + dx * PIKES / l,
		int(d["y_m"]) + dy * PIKES / l, int(a["facing"])))
	sc["orders"] = [{"tick": 0, "type": BattleSim.ORDER_HALT, "unit": 0}]
	return sc


func _run(p_seed: int, ask: bool) -> Dictionary:
	var sc := _sc()
	var sim := BattleSim.new()
	sim.setup(sc, p_seed)
	var marks := StatusMarks.new()
	marks.reset(sim)
	var hashes := PackedInt64Array()
	var r := {"first": -1, "last": -1, "shows": 0, "mismatch": 0, "early": 0, "others": 0, "line_ok": 1, "cover_before": 0, "ended": 0}
	for k in TICKS:
		if sim.tick == ORDER_AT - 1:
			sim.queue_order({"tick": ORDER_AT, "type": BattleSim.ORDER_ATTACK, "unit": 1, "target": 0})
		sim.step()
		hashes.append(sim.state_hash())
		if not ask:
			continue
		marks.update(sim)
		var t: int = sim.tick
		for u in sim.n_units:
			var ms: Array = marks.marks_of(sim, u)
			var has := ms.has("form")
			if u == 0:
				if has != (sim.street_forming(0) and sim.u_state[0] == BattleSim.U_READY and sim.u_alive[0] > 0):
					r["mismatch"] += 1
				if has:
					r["shows"] += 1
					if r["first"] < 0:
						r["first"] = t
					r["last"] = t
					var lines: Array = marks.lines_of(sim, 0)
					var found := false
					for ln in lines:
						if str(ln).begins_with("Forming a line across the street"):
							found = true
					if not found:
						r["line_ok"] = 0
				elif r["first"] >= 0:
					r["ended"] = 1
				if t < ORDER_AT and has:
					r["early"] += 1
				if t == ORDER_AT and sim.u_cvb[0] >= 0:
					r["cover_before"] = 1
			elif has:
				r["others"] += 1
	r["hashes"] = hashes
	return r


func _initialize() -> void:
	_main.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _marker() -> void:
	var sc := _sc()
	var b = Battle.new()
	b.custom_scenario = sc
	b.player_side = 0
	b.seed_value = 11
	b.dive = false
	root.add_child(b)
	await _frames(10)
	b._set_paused(true)
	var s = b.sim
	var ov = b.overlay
	ov.marks_on = true
	s.queue_order({"tick": s.tick + 1, "type": BattleSim.ORDER_ATTACK, "unit": 1, "target": 0})
	var latch := -1
	for i in 1500:
		s.step()
		if s.street_forming(0):
			latch = s.tick
			break
	_chk(latch > 0, "marker: the musketeers latched")
	ov.zoom = 2.0
	_chk(ov.marks_shown(0).has("form"), "marker: a latched own unit's marker shows form (%s)" % str(ov.marks_shown(0)))
	ov.zoom = 0.05
	_chk(not ov.marks_shown(0).has("form"), "marker: far out only the losing mark stays (%s)" % str(ov.marks_shown(0)))
	ov.zoom = 2.0
	_chk(not ov.marks_shown(1).has("form"), "marker: an unlatched enemy shows no form")
	# an enemy latched by hand (a throwaway sim): hidden by fog it shows nothing, seen it shows form
	s.sf_on = 1
	s.u_sform[1] = s.tick + 100
	s.vis_on = 1
	s.u_seen[1] = 0
	_chk(s.hidden_from(1, 0) and ov.marks_shown(1).is_empty(), "marker: a latched enemy hidden by fog shows nothing (%s)" % str(ov.marks_shown(1)))
	s.u_seen[1] = 1
	_chk(ov.marks_shown(1).has("form"), "marker: the same enemy seen shows form (%s)" % str(ov.marks_shown(1)))
	b.queue_free()


func _main() -> void:
	for sd in SEEDS:
		var a := _run(sd, true)
		var b := _run(sd, false)
		print("seed %d: form shows %d ticks (first %d, last %d), mismatch %d, others %d, ended %d" % [
			sd, a["shows"], a["first"], a["last"], a["mismatch"], a["others"], a["ended"]])
		_chk(a["cover_before"] == 1, "seed %d: the musketeers were in cover at the order" % sd)
		_chk(a["early"] == 0, "seed %d: the mark showed before the charge order" % sd)
		_chk(a["first"] > ORDER_AT, "seed %d: the mark never showed (wanted: while the line forms)" % sd)
		_chk(a["mismatch"] == 0, "seed %d: the mark differed from street_forming(0) on %d ticks" % [sd, a["mismatch"]])
		_chk(a["line_ok"] == 1, "seed %d: the plate's sentence was missing while forming" % sd)
		_chk(a["others"] == 0, "seed %d: another unit showed the mark %d times" % [sd, a["others"]])
		_chk(a["ended"] == 1, "seed %d: the mark never ended" % sd)
		_chk(a["hashes"] == b["hashes"], "seed %d: asking for the marks changed the sim's hashes" % sd)
	await _marker()
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(1 if fails > 0 else 0)
