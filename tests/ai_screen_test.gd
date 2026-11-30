extends SceneTree
## The AI's missile screen marches on an attack-move (docs/AI.md 95, 2026-11-27): BattleAI._issue_line gives the
## line's missile screen (CLS_MISSILE, not a line gun, shot left, its slot not a cover spot, no part in a play) its
## march to its slot as an ORDER_ADVANCE when the side's switch is on (scenario "ai_adv", else AIProfile.ADV_SCREEN),
## and the sim counts an AI skirmisher's fall-backs on an attack-move as a human's. Fixed set pieces on a flat field,
## every case with "ai_adv" set explicitly; PASS / FAIL per point, then RESULT.
##   godot --headless --path . -s tests/ai_screen_test.gd
## shoots: an AI side (heavy foot, archers) advances on a standing enemy (heavy foot, archers with fire held): on, the
##   archers get an attack-move, halt to shoot and have shot before they reach their slot; off, they have not shot
##   before they reach it and no attack-move was given (adv_used 0).
## back: the AI's javelin men on their attack-move in the advance pressed by enemy horse (foot that close would end the
##   advance: the lines engage at 60 m): the fall-back is counted
##   (stat_skm_fall), the AI gives them no march order (move, attack-move, attack, halt, withdraw) from the fall-back to
##   the clearance, and they take the march up again (stat_skm_resume).
## held: the same with the fall-back the SKIRM_MOVE_MAX-th within the minute (the count set so): SKM_HELD, no march
##   order from the AI until SKIRM_MOVE_WIN has passed since u_pmt, then it is ordered again.
## not_them: a line-gun unit, a screen unit with no ammunition, a screen unit whose slot is a cover spot (woods beside
##   it) and, with the West's plays on (the ambush field), a unit with a part in a play are never given an attack-move.
## same: one battle with ai_adv [1, 1] run twice ends on the same state_hash; a snapshot taken while an AI unit is on its
##   attack-move, restored into a second sim and run on, ends on the same hash.
const BattleSim := preload("res://sim/battle_sim.gd")
const BattleAI := preload("res://sim/battle_ai.gd")
const Plays := preload("res://sim/plays.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024
const MARCH := [1, 2, 3, 7, 30]  # ORDER_MOVE, ATTACK, HALT, WITHDRAW, ADVANCE


## A sim that records every AI order as it is queued, with what the test needs to know at that moment.
class RecSim extends "res://sim/battle_sim.gd":
	var rec: Array = []

	func queue_order(o: Dictionary) -> void:
		if int(o.get("player", 0)) >= 100 and o.has("unit"):
			var u := int(o["unit"])
			var r := {"tick": tick, "unit": u, "type": int(o["type"]), "x": int(o.get("x", -1)),
				"y": int(o.get("y", -1)), "play": Plays.in_play(self, u), "ammo": u_ammo[u],
				"phase": ai_phase[u_side[u]], "cov": -1}
			if int(o["type"]) == ORDER_ADVANCE and cov_on != 0 and t_cover[u_otype[u]] != 0:
				# (a cover troop's order point is its raw slot unless _cover_spot replaced it: the cover spot of that
				# point must be the point itself)
				var plan: Dictionary = BattleAI._plan(self, u_side[u])
				if not plan.is_empty():
					var fx: int = plan["fx"]
					var fy: int = plan["fy"]
					var cs: Vector2i = BattleAI._cover_spot(self, u, r["x"], r["y"], -fy, fx, fx, fy)
					r["cov"] = 1 if cs.x != r["x"] or cs.y != r["y"] else 0
			rec.append(r)
		super.queue_order(o)


var fails := 0


func _init() -> void:
	_case_shoots()
	_case_back(false)
	_case_back(true)
	_case_not_them()
	_case_same()
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _field(units: Array, ai: Array, adv: Array, terrain: Dictionary = {}) -> Dictionary:
	return {"width_m": 400, "height_m": 600, "ai_sides": ai, "ai_adv": adv, "orders": [], "los": 1,
		"time_limit": 100000, "deploy_time": 0, "equip": [],
		"terrain": terrain if not terrain.is_empty() else {"kind": Terrain.K_FLAT}, "units": units}


func _sim(sc: Dictionary, sd: int, rec: bool = true) -> Object:
	var sim: Object = RecSim.new() if rec else BattleSim.new()
	sim.setup(sc, sd)
	return sim


func _ammo(sim, u: int) -> int:
	var n := 0
	var b: int = sim.u_slot_base[u]
	for s in sim.u_alive[u]:
		n += sim.ammo[sim.slot_soldier[b + s]]
	return n


## AI march orders (MARCH) to unit u in the record from index i0 on, in ticks [t0, t1].
func _marches(sim, u: int, t0: int, t1: int) -> int:
	var n := 0
	for r in sim.rec:
		if int(r["unit"]) == u and int(r["tick"]) >= t0 and int(r["tick"]) <= t1 and MARCH.has(int(r["type"])):
			n += 1
	return n


## Side 0 the AI (heavy foot, archers) against a standing human side (heavy foot, archers with fire held).
func _case_shoots() -> void:
	print("\n== shoots: the AI's archers advance on a standing enemy")
	print("adv | seeds | attack-move seen | halts | shots before the slot | reached the slot (s) | adv_used")
	var heavy := UT.index_of("heavy")
	var arch := UT.index_of("archer")
	var ok_on := true
	var ok_off := true
	for adv in [1, 0]:
		for sd in [1, 2]:
			var sc := _field([Scenarios.unit(0, heavy, 80, 200, 520, Scenarios.FACE_UP),
				Scenarios.unit(0, arch, 60, 200, 545, Scenarios.FACE_UP),
				Scenarios.unit(1, heavy, 80, 200, 120, Scenarios.FACE_DOWN),
				Scenarios.unit(1, arch, 60, 200, 95, Scenarios.FACE_DOWN)], [0], [adv, adv])
			var sim = _sim(sc, sd)
			sim.queue_order(BattleSim.make_fire_order(0, 3, 0))
			var a := 1
			var seen := false
			var shots := 0
			var reached := -1
			var moved := false
			var dx := 0
			var dy := 0
			for t in 3000:
				var am := _ammo(sim, a)
				sim.step()
				if sim.winner >= 0 or sim.ai_phase[0] == BattleAI.P_ENGAGE:
					break
				if sim.ai_phase[0] != BattleAI.P_ADVANCE:
					continue
				if sim.u_adv[a] != 0:
					seen = true
				if sim.u_order[a] == BattleSim.O_MOVE:
					moved = true
					dx = sim.u_dx[a]
					dy = sim.u_dy[a]
				if reached < 0:
					shots += maxi(am - _ammo(sim, a), 0)
					if moved and sim.u_order[a] == BattleSim.O_NONE and sim.u_adv[a] == 0 \
							and FM.approx_len(sim.u_ax[a] - dx, sim.u_ay[a] - dy) <= 15 * M:
						reached = sim.tick
			print("%3d | %5d | %16s | %5d | %21d | %20s | %d" % [adv, sd, "yes" if seen else "no", sim.stat_adv_halt,
				shots, ("%.1f" % (reached / 10.0)) if reached >= 0 else "not before engage", sim.adv_used])
			if adv == 1:
				ok_on = ok_on and seen and sim.stat_adv_halt >= 1 and shots > 0
			else:
				ok_off = ok_off and not seen and shots == 0 and sim.adv_used == 0
	_check(ok_on, "shoots: on, the archers get an attack-move, halt and shoot before they reach their slot")
	_check(ok_off, "shoots: off, they shoot nothing before their slot and no attack-move is given (adv_used 0)")


## Side 0 the AI (heavy foot, javelin men) advancing; side 1 (human) a horse unit ordered at the javelin men,
## called back once they fell back (and, `held`, again after the hold), so the fall-back clears.
func _case_back(held: bool) -> void:
	var name := "held" if held else "back"
	print("\n== %s: the AI's javelin men on their attack-move pressed by enemy horse" % name)
	var heavy := UT.index_of("heavy")
	var jav := UT.index_of("javelin")
	var cav := UT.index_of("cav")
	var ok := true
	for sd in [1, 2]:
		var sc := _field([Scenarios.unit(0, heavy, 80, 200, 520, Scenarios.FACE_UP),
			Scenarios.unit(0, jav, 40, 200, 545, Scenarios.FACE_UP),
			Scenarios.unit(1, heavy, 80, 200, 60, Scenarios.FACE_DOWN),
			Scenarios.unit(1, cav, 40, 60, 200, Scenarios.FACE_DOWN)], [0], [1, 1])
		var sim = _sim(sc, sd)
		var j := 1
		var lt := 3
		var pressed := false
		var fall_t := -1
		var clear_t := -1
		var called := false
		var set_count := false
		var held_t := -1
		var held_pmt := -1
		var reorder_t := -1
		var eng_t := -1
		for t in 4000:
			# Press them once they are on their attack-move in the advance.
			if not pressed and sim.u_adv[j] != 0 and sim.ai_phase[0] == BattleAI.P_ADVANCE:
				pressed = true
				sim.queue_order(BattleSim.make_attack_order(sim.tick, lt, j, 1))
			sim.step()
			if sim.winner >= 0:
				break
			if eng_t < 0 and sim.ai_phase[0] == BattleAI.P_ENGAGE:
				eng_t = sim.tick
			var back: bool = (sim.u_pmn[j] & BattleSim.SKM_BACK) != 0
			if fall_t < 0 and back:
				fall_t = sim.tick
				if held and not set_count:
					# (this fall-back made the SKIRM_MOVE_MAX-th within the time: the count set so)
					set_count = true
					sim.u_pmn[j] = BattleSim.SKIRM_MOVE_MAX * BattleSim.SKM_CNT | BattleSim.SKM_BACK
					sim.u_pmt[j] = sim.tick - 100
			if fall_t >= 0 and not called:
				called = true  # (the horse called back: the fall-back can clear)
				sim.queue_order(BattleSim.make_move_order(sim.tick, lt, 320 * M, 60 * M, Scenarios.FACE_DOWN,
					BattleSim.files_to_width(sim.u_files[lt], sim.u_type[lt]), 1))
			if fall_t >= 0 and clear_t < 0 and not back:
				clear_t = sim.tick
			if held and held_t < 0 and (sim.u_pmn[j] & BattleSim.SKM_HELD) != 0:
				held_t = sim.tick
				held_pmt = sim.u_pmt[j]
			if held_t >= 0 and reorder_t < 0 and _marches(sim, j, held_t, sim.tick) > 0:
				reorder_t = sim.tick
			if not held and clear_t >= 0 and sim.stat_skm_resume > 0 and sim.tick > clear_t + 50:
				break
			if held and reorder_t >= 0:
				break
		# (2026-11-30: the window ends at clear_t - 1. The tick counts up at the end of a step and the AI thinks at the
		# start of the next, so its march order after the clearance carries the tick clear_t; with the threat measured
		# to its front (BattleSim._front_dist then, its nearest man, _reach_dist, since), the clearance comes one think earlier and that order fell on the window's
		# last tick, counted as if given during the fall-back.)
		var during := _marches(sim, j, fall_t, clear_t - 1 if clear_t >= 0 else sim.tick) if fall_t >= 0 else -1
		print("seed %d (the lines engage at %s): fall-back at %.1f s, clear at %.1f s, AI march orders between %d, falls %d, resumes %d, held at %s, ordered again at %s (u_pmt %s)" % [
			sd, ("%.1f s" % (eng_t / 10.0)) if eng_t >= 0 else "never", fall_t / 10.0, clear_t / 10.0, during, sim.stat_skm_fall, sim.stat_skm_resume,
			("%.1f s" % (held_t / 10.0)) if held_t >= 0 else "-", ("%.1f s" % (reorder_t / 10.0)) if reorder_t >= 0 else "-",
			("%.1f s" % (held_pmt / 10.0)) if held_pmt >= 0 else "-"])
		if not held:
			ok = ok and sim.stat_skm_fall >= 1 and during == 0 and sim.stat_skm_resume >= 1
		else:
			var quiet := held_t >= 0 and _marches(sim, j, fall_t, held_pmt + BattleSim.SKIRM_MOVE_WIN) == 0
			ok = ok and held_t >= 0 and quiet and reorder_t > held_pmt + BattleSim.SKIRM_MOVE_WIN
	if not held:
		_check(ok, "back: the fall-back is counted, no AI march order until the clearance, the march taken up again")
	else:
		_check(ok, "held: driven back the %d-th time it holds (SKM_HELD), no AI march order within %d ticks of u_pmt, then ordered again" % [
			BattleSim.SKIRM_MOVE_MAX, BattleSim.SKIRM_MOVE_WIN])


## The units _issue_line leaves on a plain move.
func _case_not_them() -> void:
	print("\n== not_them: line guns, no ammunition, a cover slot, a part in a play")
	var mus := UT.index_of("musketeers")
	var bucc := UT.index_of("buccaneers")
	var pike := UT.index_of("w_pikemen")
	var rod := UT.index_of("rodeleros")
	# Line guns and a screen unit with no ammunition (West, open field).
	var sc := _field([Scenarios.unit(0, pike, 120, 200, 520, Scenarios.FACE_UP),
		Scenarios.unit(0, mus, 100, 120, 520, Scenarios.FACE_UP),
		Scenarios.unit(0, bucc, 24, 260, 545, Scenarios.FACE_UP),
		Scenarios.unit(0, bucc, 24, 320, 545, Scenarios.FACE_UP),
		Scenarios.unit(1, rod, 60, 200, 100, Scenarios.FACE_DOWN)], [0], [1, 1])
	var sim = _sim(sc, 1)
	var dry := 3
	var b: int = sim.u_slot_base[dry]
	for s in sim.u_alive[dry]:
		sim.ammo[sim.slot_soldier[b + s]] = 0
	sim.u_ammo[dry] = 0
	var gun_adv := 0
	var dry_adv := 0
	var scr_adv := 0
	for t in 2000:
		sim.step()
		if sim.u_adv[1] != 0:
			gun_adv += 1
		if sim.u_adv[dry] != 0:
			dry_adv += 1
		if sim.u_adv[2] != 0:
			scr_adv += 1
		if sim.winner >= 0 or sim.ai_phase[0] == BattleAI.P_ENGAGE:
			break
	print("line gun ticks on an attack-move %d, the dry unit %d, the screen unit beside them %d (to %.1f s)" % [
		gun_adv, dry_adv, scr_adv, sim.tick / 10.0])
	_check(gun_adv == 0 and dry_adv == 0 and scr_adv > 0,
		"not_them: a line gun and a screen unit with no ammunition never on an attack-move (the screen beside them is)")
	# A cover slot: buccaneers (cover troops) with woods round their slots in the advance.
	var patches: Array = []
	for gy in range(140, 520, 24):
		for gx in range(20, 400, 24):
			patches.append([gx, gy, 4, 4, 2])  # (small copses everywhere: most slots have one within 30 m, not on it)
	var wd := {"kind": Terrain.K_FLAT, "woods": patches}
	var sc2 := _field([Scenarios.unit(0, pike, 120, 200, 520, Scenarios.FACE_UP),
		Scenarios.unit(0, bucc, 24, 160, 545, Scenarios.FACE_UP),
		Scenarios.unit(0, bucc, 24, 240, 545, Scenarios.FACE_UP),
		Scenarios.unit(1, rod, 60, 200, 100, Scenarios.FACE_DOWN)], [0], [1, 1], wd)
	sc2["ai_plays"] = [0, 0]  # (no play: buccaneers in woods would be the ambush's)
	var s2 = _sim(sc2, 1)
	for t in 2500:
		s2.step()
		if s2.winner >= 0 or s2.ai_phase[0] == BattleAI.P_ENGAGE:
			break
	var cov_bad := 0
	var cov_checked := 0
	var plain := 0
	for r in s2.rec:
		if int(r["type"]) == BattleSim.ORDER_ADVANCE and int(r["cov"]) >= 0:
			cov_checked += 1
			if int(r["cov"]) == 1:
				cov_bad += 1
		if int(r["type"]) == BattleSim.ORDER_MOVE and int(r["phase"]) == BattleAI.P_ADVANCE and (int(r["unit"]) == 1 or int(r["unit"]) == 2):
			plain += 1
	print("cover: cov_on %d, slots moved to cover %d, the screen's plain moves in the advance %d, attack-moves %d (to a replaced slot %d)" % [
		s2.cov_on, s2.stat_ai[16], plain, cov_checked, cov_bad])
	_check(s2.cov_on != 0 and s2.stat_ai[16] > 0 and plain > 0 and cov_bad == 0,
		"not_them: a screen unit whose slot is a cover spot is given a plain move, never an attack-move there")
	# A part in a play: the native ambush (West, plays on, Average).
	var sc3: Dictionary = Scenarios.make("ambush_field")
	sc3["ai_adv"] = [1, 1]
	var s3 = _sim(sc3, 1)
	var in_play_seen := 0
	for t in 3000:
		s3.step()
		for u in s3.n_units:
			if Plays.in_play(s3, u):
				in_play_seen += 1
		if s3.winner >= 0:
			break
	var play_bad := 0
	var adv_n := 0
	for r in s3.rec:
		if int(r["type"]) == BattleSim.ORDER_ADVANCE:
			adv_n += 1
			if bool(r["play"]):
				play_bad += 1
	# The same field with no play: the bow bands are the screen and march on an attack-move.
	var sc4: Dictionary = Scenarios.make("ambush_field")
	sc4["ai_adv"] = [1, 1]
	sc4["ai_plays"] = [0, 0]
	var s4 = _sim(sc4, 1)
	for t in 3000:
		s4.step()
		if s4.winner >= 0:
			break
	var bow_adv := 0
	for r in s4.rec:
		if int(r["type"]) == BattleSim.ORDER_ADVANCE and UT.TYPES[s4.u_type[int(r["unit"])]]["key"] == "native_bowmen":
			bow_adv += 1
	print("play: ambush ran %d, unit-ticks in a play %d, attack-moves %d (to a unit in a play %d); with no play the bow bands' attack-moves %d" % [
		Plays._ps(s3, 1, Plays.PS_AMB), in_play_seen, adv_n, play_bad, bow_adv])
	_check(in_play_seen > 0 and play_bad == 0 and bow_adv > 0,
		"not_them: a unit with a part in a play is never given an attack-move (the same bow bands with no play are)")


func _case_same() -> void:
	print("\n== same: determinism and snapshot / restore")
	var sc := _field([Scenarios.unit(0, UT.index_of("heavy"), 80, 200, 520, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.index_of("archer"), 60, 160, 545, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.index_of("javelin"), 40, 240, 545, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.index_of("heavy"), 80, 200, 80, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.index_of("archer"), 60, 200, 55, Scenarios.FACE_DOWN)], [0, 1], [1, 1])
	const N := 3000
	var hs: Array = []
	var snap := PackedByteArray()
	var snap_t := -1
	var snap_step := 0
	for run in 2:
		var sim = _sim(sc, 7, false)
		for t in N:
			sim.step()
			if run == 0 and snap_t < 0 and sim.tick > 100:
				for u in sim.n_units:
					if sim.u_adv[u] != 0 and sim.ai_sides[sim.u_side[u]] != 0:
						snap = sim.snapshot()
						snap_t = sim.tick
						snap_step = t
						break
		hs.append(sim.state_hash())
	var rs_h := 0
	if snap_t >= 0:
		var b = _sim(sc, 7, false)
		if b.restore(snap):
			for k in N - 1 - snap_step:
				b.step()
			rs_h = b.state_hash()
	print("runs end on %d / %d; snapshot at %.1f s (an AI unit on its attack-move), restored and run on: %d" % [
		hs[0], hs[1], snap_t / 10.0, rs_h])
	_check(hs[0] == hs[1], "same: one battle with ai_adv [1, 1] run twice ends on the same state_hash")
	_check(snap_t >= 0 and rs_h == hs[0], "same: a snapshot taken on an AI attack-move, restored and run on, ends on the same hash")
