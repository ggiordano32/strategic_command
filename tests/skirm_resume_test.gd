extends SceneTree
## Skirmishers resume a move and keep firing (2026-11-26; docs/design/battle_sim.md "Skirmishers resume a move and
## keep firing (as built, 2026-11-26)"): the contract on fixed set pieces, flat open field, 3 seeds. PASS / FAIL per
## point, then RESULT.
##   godot --headless --path . -s tests/skirm_resume_test.gd -- [--seeds=3]
## none: buccaneers (24) march 200 m, the one enemy far off with its fire held: every tick's state_hash equal with
##   SKIRM_MOVE_ON 0 and 1, nothing kept (smv_used 0).
## resume: buccaneers ordered 260 m forward onto rodeleros (side 1, the AI): they fall back, keep the move, shoot while
##   away from it (halted or after a fall-back), never march with an enemy they would shoot in reach, take the move up
##   again; never more than SKIRM_MOVE_MAX fall-backs and resumes of one unit within 60 s; a unit that held has its
##   card's line (SKM_HELD, order none); a snapshot taken while a move is kept runs on to the same hash.
## ai: the same with the buccaneers' side the AI too, "ai_adv" [0, 0] (plain moves): nothing kept (smv_used 0).
## ai_adv: the same with "ai_adv" [1, 1] (the AI's missile screen on an attack-move, docs/AI.md 95) and a pike block
##   behind the buccaneers (their line): a fall-back on the AI's attack-move is counted (stat_skm_fall).
## amove: the same march as an attack-move: falls back with the attack-move kept (u_adv), takes it up again or holds.
## clear: a new move order clears what was kept.
## hold: a unit whose fall-back is its SKIRM_MOVE_MAX-th within the time (the count set so) holds once clear: SKM_HELD,
##   no move kept, order none (the card's line), and stays so.
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024
const LIMIT := 2400

var seeds := 3
var fails := 0


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
	_case_none()
	_case_resume(false, false)
	_case_resume(true, false)
	_case_resume(true, false, 1)
	_case_resume(false, true)
	_case_clear()
	_case_hold()
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _field(units: Array, ai: Array, adv: int = 0) -> Dictionary:
	return {"width_m": 400, "height_m": 500, "ai_sides": ai, "ai_adv": [adv, adv], "orders": [], "los": 1, "time_limit": 100000,
		"deploy_time": 0, "equip": [], "terrain": {"kind": Terrain.K_FLAT}, "units": units}


func _sim(sc: Dictionary, sd: int) -> Object:
	var sim := BattleSim.new()
	sim.setup(sc, sd)
	for o in range((sc["units"] as Array).size(), sim.n_units):
		sim.u_state[o] = BattleSim.U_LEFT
	return sim


func _move(sim, u: int, x_m: int, y_m: int, typ: int) -> Dictionary:
	return {"tick": sim.tick, "type": typ, "unit": u, "x": x_m * M, "y": y_m * M, "facing": Scenarios.FACE_UP,
		"width": BattleSim.files_to_width(sim.u_files[u], sim.u_type[u]), "run": 0}


func _case_none() -> void:
	print("\n== none: a skirmisher's move with no enemy near")
	var bucc := UT.index_of("buccaneers")
	var mus := UT.index_of("musketeers")
	var ok := true
	for sd in range(1, seeds + 1):
		var hs: Array = []
		for on in [1, 0]:
			BattleSim.SKIRM_MOVE_ON = on
			var sc := _field([Scenarios.unit(0, bucc, 24, 200, 450, Scenarios.FACE_UP),
				Scenarios.unit(1, mus, 12, 30, 20, Scenarios.FACE_UP)], [])
			var sim = _sim(sc, sd)
			sim.queue_order(BattleSim.make_fire_order(0, 1, 0))
			sim.queue_order(_move(sim, 0, 200, 250, BattleSim.ORDER_MOVE))
			var h := PackedInt64Array()
			for t in 2000:
				sim.step()
				h.append(sim.state_hash())
			hs.append(h)
			ok = ok and sim.smv_used == 0
		BattleSim.SKIRM_MOVE_ON = 1
		ok = ok and hs[0] == hs[1]
		print("seed %d: %s" % [sd, "equal" if hs[0] == hs[1] else "DIFFER"])
	_check(ok, "none: tick for tick the move with the rule off, nothing kept")


## Buccaneers (4 units) ordered onto rodeleros (3 units, the AI); `ai`: the buccaneers' side the AI as well (their
## move given all the same); `amove`: the march as an attack-move.
func _case_resume(ai: bool, amove: bool, adv: int = 0) -> void:
	var name := ("ai_adv" if adv != 0 else "ai") if ai else ("amove" if amove else "resume")
	print("\n== %s: 4 buccaneer units ordered 260 m forward onto 3 rodeleros units (the AI)" % name)
	print("seed | falls | resumes | halts | holds | shots away | mute marches | most cycles in 60 s | won")
	var bucc := UT.index_of("buccaneers")
	var rod := UT.index_of("rodeleros")
	var ok_kept := true
	var ok_shot := true
	var ok_mute := true
	var ok_loop := true
	var ok_card := true
	var ok_snap := true
	var ok_ai := true
	var ok_adv := true
	var any_res := 0
	var adv_falls := 0
	for sd in range(1, seeds + 1):
		var units := []
		for k in 4:
			units.append(Scenarios.unit(0, bucc, 24, 110 + k * 60, 440, Scenarios.FACE_UP))
		for k in 3:
			units.append(Scenarios.unit(1, rod, 40, 140 + k * 60, 170, Scenarios.FACE_DOWN))
		if adv != 0:
			# (a line behind them, so the AI's missile troops are a screen: with no line they close on the enemy,
			# BattleAI._mis_close, which ends an attack-move)
			units.append(Scenarios.unit(0, UT.index_of("w_pikemen"), 120, 200, 480, Scenarios.FACE_UP))
		var sc := _field(units, [0, 1] if ai else [1], adv)
		var sim = _sim(sc, sd)
		for u in 4:
			sim.queue_order(_move(sim, u, 110 + u * 60, 180, BattleSim.ORDER_ADVANCE if amove else BattleSim.ORDER_MOVE))
		var shots_away := 0
		var mute := 0
		var run_mute := PackedInt32Array([0, 0, 0, 0])
		var cyc: Array = [[], [], [], []]  # per unit: ticks of its resumes after a fall-back
		var snap_done := false
		for t in LIMIT:
			if sim.winner >= 0:
				break
			var pm0: PackedInt32Array = sim.u_pmn.duplicate()
			var am := PackedInt32Array()
			for u in 4:
				am.append(_ammo(sim, u))
			sim.step()
			for u in 4:
				var pm: int = sim.u_pmn[u]
				var away := (pm & (BattleSim.SKM_BACK | BattleSim.SKM_HALT)) != 0
				if (pm0[u] & BattleSim.SKM_BACK) != 0 and (pm & BattleSim.SKM_BACK) == 0 \
						and (pm & BattleSim.SKM_HELD) == 0:
					cyc[u].append(sim.tick)
				if away or (sim.u_pmx[u] >= 0 and sim.u_order[u] != BattleSim.O_MOVE) or sim.u_adv[u] == BattleSim.ADV_HOLD:
					shots_away += maxi(am[u] - _ammo(sim, u), 0)
				if not amove and not away and sim.u_pmx[u] >= 0 and sim.u_order[u] == BattleSim.O_MOVE \
						and sim.u_bound[u] == 0 and sim.u_ammo[u] > 0 and sim._adv_shot(u) >= 0:
					run_mute[u] += 1  # (a kept march with an enemy it would shoot in reach: halts at its next think)
					if run_mute[u] == BattleSim.FIRE_THINK + 1:
						mute += 1
				else:
					run_mute[u] = 0
				if (pm & BattleSim.SKM_HELD) != 0 and sim.u_order[u] == BattleSim.O_NONE and sim.u_pmx[u] >= 0:
					ok_card = false
			if not snap_done and sim.smv_used != 0 and sim.tick % 50 == 0:
				snap_done = true
				var b = _sim(sc, sd)
				var c = _sim(sc, sd)
				if not b.restore(sim.snapshot()) or not c.restore(sim.snapshot()):
					ok_snap = false
				else:
					for k in 300:
						b.step()
						c.step()
					ok_snap = ok_snap and b.state_hash() == c.state_hash() and b.u_pmn == c.u_pmn and b.smv_used == 1
		var most := 0
		for u in 4:
			var a: Array = cyc[u]
			for i in a.size():
				var n := 0
				for j in range(i, a.size()):
					if int(a[j]) - int(a[i]) <= 600:
						n += 1
				most = maxi(most, n)
		print("%4d | %5d | %7d | %5d | %5d | %10d | %12d | %19d | %s" % [sd, sim.stat_skm_fall, sim.stat_skm_resume,
			sim.stat_skm_halt, sim.stat_skm_hold, shots_away, mute, most, "yes" if sim.winner == 0 else "no"])
		any_res += sim.stat_skm_resume
		if ai:
			if adv == 0:
				ok_ai = ok_ai and sim.smv_used == 0
			else:
				adv_falls += sim.stat_skm_fall
			continue
		ok_kept = ok_kept and sim.stat_skm_fall > 0
		ok_shot = ok_shot and shots_away > 0
		ok_mute = ok_mute and mute == 0
		ok_loop = ok_loop and most <= BattleSim.SKIRM_MOVE_MAX
		if amove:
			ok_adv = ok_adv and sim.stat_adv_halt > 0
	if ai:
		if adv == 0:
			_check(ok_ai, "ai: an AI side's plain moves keep nothing (as before)")
		else:
			_check(adv_falls >= 1, "ai_adv: an AI skirmisher's fall-back on its attack-move is counted (%d over the seeds)" % adv_falls)
		return
	_check(ok_kept, "%s: the buccaneers fall back with their move kept" % name)
	_check(any_res > 0, "%s: a kept move taken up again" % name)
	_check(ok_shot, "%s: they shoot while away from their move" % name)
	if not amove:
		_check(ok_mute, "%s: no kept march walks on with an enemy in reach past its next think" % name)
	else:
		_check(ok_adv, "%s: the attack-move halts to shoot" % name)
	_check(ok_loop, "%s: never more than %d fall-backs and resumes of a unit within 60 s" % [name, BattleSim.SKIRM_MOVE_MAX])
	_check(ok_card, "%s: a unit that held keeps nothing (its card's line)" % name)
	_check(ok_snap, "%s: a snapshot with a move kept runs on to the same hash" % name)


func _ammo(sim, u: int) -> int:
	var n := 0
	var b: int = sim.u_slot_base[u]
	for s in sim.u_alive[u]:
		n += sim.ammo[sim.slot_soldier[b + s]]
	return n


func _case_clear() -> void:
	print("\n== clear: a new move order clears the kept move")
	var bucc := UT.index_of("buccaneers")
	var rod := UT.index_of("rodeleros")
	var ok := true
	var seen := false
	for sd in range(1, seeds + 1):
		var sc := _field([Scenarios.unit(0, bucc, 24, 200, 440, Scenarios.FACE_UP),
			Scenarios.unit(1, rod, 40, 200, 300, Scenarios.FACE_DOWN)], [1])
		var sim = _sim(sc, sd)
		sim.queue_order(_move(sim, 0, 200, 150, BattleSim.ORDER_MOVE))
		for t in LIMIT:
			sim.step()
			if sim.u_pmx[0] >= 0:
				seen = true
				var old_x: int = sim.u_pmx[0]
				var old_y: int = sim.u_pmy[0]
				sim.queue_order(_move(sim, 0, 60, 440, BattleSim.ORDER_MOVE))
				sim.step()
				# (Cleared; a fall-back the same tick keeps the new move, counted afresh.)
				ok = ok and (sim.u_pmx[0] < 0 or (sim.u_pmx[0] != old_x or sim.u_pmy[0] != old_y)) \
					and sim.u_pmn[0] / BattleSim.SKM_CNT <= 1
				break
	_check(seen and ok, "clear: a move order given while a move is kept clears it")


func _case_hold() -> void:
	print("\n== hold: the SKIRM_MOVE_MAX-th fall-back within 60 s and it holds")
	var bucc := UT.index_of("buccaneers")
	var rod := UT.index_of("rodeleros")
	var ok := true
	for sd in range(1, seeds + 1):
		var sc := _field([Scenarios.unit(0, bucc, 24, 200, 440, Scenarios.FACE_UP),
			Scenarios.unit(1, rod, 40, 200, 300, Scenarios.FACE_DOWN)], [])
		var sim = _sim(sc, sd)
		sim.queue_order(_move(sim, 0, 200, 150, BattleSim.ORDER_MOVE))
		var set_t := -1
		var held_t := -1
		for t in LIMIT:
			sim.step()
			if set_t < 0 and (sim.u_pmn[0] & BattleSim.SKM_BACK) != 0:
				set_t = sim.tick  # (its first fall-back: counted as the third within the time)
				sim.u_pmn[0] = BattleSim.SKIRM_MOVE_MAX * BattleSim.SKM_CNT | BattleSim.SKM_BACK
				sim.u_pmt[0] = sim.tick
				sim.queue_order(BattleSim.make_fire_order(sim.tick, 0, 0))  # (fire held: nothing keeps it standing)
				sim.queue_order({"tick": sim.tick, "type": BattleSim.ORDER_HALT, "unit": 1})
			if set_t >= 0 and held_t < 0 and (sim.u_pmn[0] & BattleSim.SKM_HELD) != 0:
				held_t = sim.tick
			if held_t >= 0 and sim.tick > held_t + 300:
				break
		var good: bool = held_t >= 0 and sim.u_pmx[0] < 0 and sim.u_order[0] == BattleSim.O_NONE \
			and (sim.u_pmn[0] & BattleSim.SKM_HELD) != 0 and sim.stat_skm_resume == 0
		print("seed %d: fell back %.1f s, held %.1f s, %s" % [sd, set_t / 10.0, held_t / 10.0, "holding" if good else "NOT HOLDING"])
		ok = ok and good
	_check(ok, "hold: it gives the move up, holds and its card can say so")
