extends SceneTree
## Attack-move probe (2026-11-25; docs/design/battle_sim.md "Attack-move (as built, 2026-11-25)"): ORDER_ADVANCE
## against its contract on deterministic set pieces, no AI, 8 seeds. Prints a table per case and PASS / FAIL per
## contract point.
##   godot --headless --path . -s tests/advance_probe.gd -- [--seeds=8] [--only=open_shot,open_melee,none,leash,town,replace]
## Cases:
## open_shot: West musketeers (60) ordered 250 m forward on open ground; an enemy musket line (30, firing at will,
##   standing) 160 m ahead and 30 m off the route (out of range at the start: the time from its entering range to the
##   halt is measured). Beside it the same with ORDER_MOVE. Halt delay, own shots before arrival, losses, arrival.
## open_melee: Rome heavy foot the same way, against 30 archers 120 m ahead and 30 m off the route, facing it: the
##   men's gap when the charge starts (<= 40 m), the march taken up again after the enemy broke, arrival. West pikemen
##   against 12 musketeers beside it, for information (they break under the fire before most seeds' end).
## none: no enemy on the field (one far off, fire held): every man's place tick for tick equal under ORDER_ADVANCE and
##   ORDER_MOVE (musketeers and pikemen) until 10 s after arrival.
## leash: pikemen walking on attack-move; buccaneers (fire held) 30 m ahead on the route run away ahead and aside: the
##   pikes charge, break off at ADV_LEASH from where they left their route and march on; arrival.
## town: buccaneers (24, Take cover) ordered down the West open town's main street past a cross street's corner held
##   by 12 musketeers facing them, who withdraw once the buccaneers have stood 60 s (a firefight at the edge of musket
##   range in the streets kills a man in minutes: the corner is cleared by the probe): halt, cover spots taken, shots,
##   the march on once the corner is clear, arrival; own losses against the same with ORDER_MOVE.
## replace: during open_shot's engagement a move, then (another run) a halt is given: the attack-move is gone and the
##   new order holds within one tick; a fire-at-will toggle in between keeps it.
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const M := 1024
const LIMIT := 6000   # ticks a run (10 min)

var seeds := 8
var only: Array = []
var fails := 0
var results := {}   # case -> Array of row Dictionaries


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--only="):
			only = a.substr(7).split(",")
	for c in ["open_shot", "open_melee", "none", "leash", "town", "replace"]:
		if not only.is_empty() and not only.has(c):
			continue
		call("_case_" + c)
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1


# ------------------------------------------------------------ set pieces ---

func _field(units: Array) -> Dictionary:
	return {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 100000,
		"deploy_time": 0, "equip": [], "terrain": {"kind": Terrain.K_FLAT}, "units": units}


func _sim(sc: Dictionary, sd: int) -> Object:
	var sim := BattleSim.new()
	sim.setup(sc, sd)
	for o in range((sc["units"] as Array).size(), sim.n_units):
		sim.u_state[o] = BattleSim.U_LEFT
	return sim


func _order(typ: int, u: int, x: int, y: int, face: int, sim, run: int = 0) -> Dictionary:
	var w: int = BattleSim.files_to_width(sim.u_files[u], sim.u_type[u])
	return {"tick": sim.tick, "type": typ, "unit": u, "x": x, "y": y, "facing": face, "width": w, "run": run}


func _lost(sim, u: int) -> int:
	return sim.u_count0[u] - sim.u_alive[u]


## Unit u's living men and their charges: [soldier, charges, ...].
func _ammo_men(sim, u: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var b: int = sim.u_slot_base[u]
	for s in sim.u_alive[u]:
		var i: int = sim.slot_soldier[b + s]
		out.append(i)
		out.append(sim.ammo[i])
	return out


## Shots over a step: the charges spent by the men of `amm` still alive after it.
func _shot(sim, amm: PackedInt32Array) -> int:
	var n := 0
	for k in amm.size() / 2:
		var i := amm[k * 2]
		if sim.state[i] != BattleSim.S_DEAD and sim.state[i] != BattleSim.S_OFF and sim.ammo[i] < amm[k * 2 + 1]:
			n += amm[k * 2 + 1] - sim.ammo[i]
	return n


## Run unit 0's order `typ` to (dx, dy) (facing up); returns the measures. `hook` (optional) is called each tick with
## (sim, row) before the step.
func _run(sc: Dictionary, sd: int, typ: int, dest: Vector2i, run: int = 0, hook := Callable()) -> Dictionary:
	var sim = _sim(sc, sd)
	sim.queue_order(_order(typ, 0, dest.x, dest.y, Scenarios.FACE_UP, sim, run))
	var row := {"t_enter": -1, "t_halt": -1, "t_charge": -1, "charge_gap": -1, "shots": 0, "arr": -1, "resumed": -1,
		"t_cover": -1, "leash_d": -1, "broke": -1, "sim": sim}
	var e := 1
	for t in LIMIT:
		if hook.is_valid():
			hook.call(sim, row)
		var amm := _ammo_men(sim, 0)
		var st0: int = sim.u_adv[0]
		var res0: int = sim.stat_adv_resume
		var lsh0: int = sim.stat_adv_leash
		sim.step()
		if int(row["arr"]) < 0:
			row["shots"] = int(row["shots"]) + _shot(sim, amm)
		if sim.u_state[0] != BattleSim.U_READY:
			break
		if int(row["t_enter"]) < 0 and sim.u_state[e] == BattleSim.U_READY and sim._adv_shot(0) >= 0:
			row["t_enter"] = sim.tick
		if int(row["t_halt"]) < 0 and int(row["t_enter"]) >= 0 and st0 == BattleSim.ADV_MARCH and sim.u_adv[0] == BattleSim.ADV_HOLD:
			row["t_halt"] = sim.tick
		if int(row["t_halt"]) >= 0 and int(row["t_cover"]) < 0 and sim.u_adv[0] == BattleSim.ADV_HOLD and sim.u_cvb[0] >= 0:
			row["t_cover"] = sim.tick
		if int(row["t_charge"]) < 0 and sim.u_adv[0] == BattleSim.ADV_CHARGE and st0 != BattleSim.ADV_CHARGE:
			row["t_charge"] = sim.tick
			row["charge_gap"] = sim._men_gap(0, sim.u_target[0]) / M
		if sim.stat_adv_leash > lsh0:
			row["broke"] = sim.tick
			row["leash_d"] = FM.approx_len(sim.u_cx[0] - sim.u_advlx[0], sim.u_cy[0] - sim.u_advly[0]) / M
		if sim.stat_adv_resume > res0 and int(row["resumed"]) < 0 and sim.u_state[e] != BattleSim.U_READY:
			row["resumed"] = sim.tick
		var near: bool = FM.approx_len(sim.u_ax[0] - dest.x, sim.u_ay[0] - dest.y) <= 15 * M
		if int(row["arr"]) < 0 and near and sim.u_order[0] == BattleSim.O_NONE \
				and (typ != BattleSim.ORDER_ADVANCE or sim.u_adv[0] == 0):
			row["arr"] = sim.tick
			break
	row["own_lost"] = _lost(sim, 0)
	row["foe_lost"] = _lost(sim, 1)
	row["foe_state"] = sim.u_state[1]
	return row


func _s(t: int) -> String:
	return "-" if t < 0 else "%.1f" % (t / 10.0)


# ----------------------------------------------------------------- cases ---

func _case_open_shot() -> void:
	print("\n== open_shot: musketeers 250 m forward, an enemy musket line 160 m ahead, 30 m off the route")
	print("seed | enter s | halt s | delay s | shots | lost own/foe | foe | arr s || MOVE: shots | lost own/foe | arr s")
	var mus := UT.index_of("musketeers")
	var ok_delay := true
	var ok_shot := true
	var ok_arr := true
	for sd in range(1, seeds + 1):
		var sc := _field([Scenarios.unit(0, mus, 60, 200, 350, Scenarios.FACE_UP), Scenarios.unit(1, mus, 30, 230, 190, Scenarios.FACE_DOWN)])
		var a := _run(sc, sd, BattleSim.ORDER_ADVANCE, Vector2i(200 * M, 100 * M))
		var m := _run(sc, sd, BattleSim.ORDER_MOVE, Vector2i(200 * M, 100 * M))
		var dl := int(a["t_halt"]) - int(a["t_enter"]) if int(a["t_halt"]) >= 0 and int(a["t_enter"]) >= 0 else -1
		print("%4d | %7s | %6s | %7s | %5d | %3d / %3d | %s | %5s || %5d | %3d / %3d | %5s" % [sd, _s(a["t_enter"]),
			_s(a["t_halt"]), _s(dl), a["shots"], a["own_lost"], a["foe_lost"], _st(a["foe_state"]), _s(a["arr"]),
			m["shots"], m["own_lost"], m["foe_lost"], _s(m["arr"])])
		ok_delay = ok_delay and dl >= 0 and dl <= 20
		ok_shot = ok_shot and int(a["shots"]) > int(m["shots"])
		ok_arr = ok_arr and int(a["arr"]) >= 0
	_check(ok_delay, "open_shot: halts within 2 s of the enemy coming into range (contract 3)")
	_check(ok_shot, "open_shot: fires before arrival, more than the plain move (contract 3)")
	_check(ok_arr, "open_shot: marches on and arrives (contracts 4, 5)")


func _st(s: int) -> String:
	return ["ready", "routing", "gone", "left"][s] if s >= 0 and s <= 3 else str(s)


func _case_open_melee() -> void:
	for key in ["w_pikemen", "heavy"]:
		print("\n== open_melee (%s): 250 m forward, an enemy line (12 musketeers; Rome: 30 archers) 120 m ahead, 30 m off the route facing it" % key)
		print("seed | charge s | gap m | resumed s | lost own/foe | foe | arr s")
		var ty := UT.index_of(key)
		var foe := UT.index_of("musketeers" if key.begins_with("w_") else "archer")
		var nf := 12 if key.begins_with("w_") else 30
		var ok_gap := true
		var ok_res := true
		var ok_arr := true
		for sd in range(1, seeds + 1):
			var sc := _field([Scenarios.unit(0, ty, 60, 200, 350, Scenarios.FACE_UP), Scenarios.unit(1, foe, nf, 230, 230, 512)])
			var a := _run(sc, sd, BattleSim.ORDER_ADVANCE, Vector2i(200 * M, 100 * M))
			print("%4d | %8s | %5d | %9s | %3d / %3d | %s | %5s" % [sd, _s(a["t_charge"]), a["charge_gap"], _s(a["resumed"]),
				a["own_lost"], a["foe_lost"], _st(a["foe_state"]), _s(a["arr"])])
			ok_gap = ok_gap and int(a["t_charge"]) >= 0 and int(a["charge_gap"]) <= 40
			ok_res = ok_res and int(a["resumed"]) >= 0
			ok_arr = ok_arr and int(a["arr"]) >= 0
		if key.begins_with("w_"):
			# (West pikes walking at a musket line facing them are shot to pieces and break before they reach it: a
			# fact of the pike's row, not of the order; shown, the contract measured on the Rome heavy foot.)
			print("(information) open_melee %s: charges at <= 40 m %s" % [key, "yes" if ok_gap else "no"])
			continue
		_check(ok_gap, "open_melee %s: charges the enemy at <= 40 m (contracts 2, 3)" % key)
		_check(ok_res, "open_melee %s: takes up the march once the enemy broke (contract 4)" % key)
		_check(ok_arr, "open_melee %s: arrives (contract 5)" % key)


func _case_none() -> void:
	print("\n== none: no enemy in reach: ORDER_ADVANCE and ORDER_MOVE, every man's place every tick")
	print("seed | type | ticks compared | first difference | arr s")
	var ok := true
	for key in ["musketeers", "w_pikemen"]:
		var ty := UT.index_of(key)
		for sd in range(1, seeds + 1):
			var sc := _field([Scenarios.unit(0, ty, 60, 200, 350, Scenarios.FACE_UP), Scenarios.unit(1, UT.index_of("musketeers"), 4, 20, 20, Scenarios.FACE_DOWN)])
			var sa = _sim(sc, sd)
			var sm = _sim(sc, sd)
			sa.queue_order(_order(BattleSim.ORDER_ADVANCE, 0, 260 * M, 120 * M, Scenarios.FACE_UP, sa))
			sm.queue_order(_order(BattleSim.ORDER_MOVE, 0, 260 * M, 120 * M, Scenarios.FACE_UP, sm))
			sa.queue_order(BattleSim.make_fire_order(0, 1, 0))
			sm.queue_order(BattleSim.make_fire_order(0, 1, 0))
			var diff := -1
			var arr := -1
			var n := 0
			for t in LIMIT:
				sa.step()
				sm.step()
				n += 1
				if sa.pos_x != sm.pos_x or sa.pos_y != sm.pos_y or sa.facing != sm.facing:
					diff = sa.tick
					break
				if arr < 0 and sm.u_order[0] == BattleSim.O_NONE and sm.tick > 20:
					arr = sm.tick
				if arr >= 0 and sm.tick > arr + 100:
					break
			print("%4d | %s | %d | %s | %s (attack-move %s)" % [sd, key, n, "none" if diff < 0 else str(diff), _s(arr),
				"done" if sa.u_adv[0] == 0 else "still on"])
			ok = ok and diff < 0 and arr >= 0 and sa.u_adv[0] == 0
	_check(ok, "none: with no enemy in reach every man's place equals the plain move's, tick for tick (contract 1)")


func _case_leash() -> void:
	print("\n== leash: pikemen walking; buccaneers (fire held) 30 m ahead run off ahead and aside")
	print("seed | charge s | broke s | from route m | marching after | arr s")
	var ok_b := true
	var ok_arr := true
	var ty := UT.index_of("w_pikemen")
	var foe := UT.index_of("buccaneers")
	for sd in range(1, seeds + 1):
		var sc := _field([Scenarios.unit(0, ty, 60, 200, 350, Scenarios.FACE_UP), Scenarios.unit(1, foe, 24, 200, 305, Scenarios.FACE_UP)])
		var hook := func(hs, _row):
			if hs.tick == 0:
				hs.queue_order(BattleSim.make_fire_order(0, 1, 0))
				hs.queue_order(BattleSim.make_move_order(0, 1, 330 * M, 140 * M, Scenarios.FACE_UP, 24 * 1024, 1))
		var a := _run(sc, sd, BattleSim.ORDER_ADVANCE, Vector2i(200 * M, 60 * M), 0, hook)
		var ls = a["sim"]
		print("%4d | %8s | %7s | %12d | %14s | %5s" % [sd, _s(a["t_charge"]), _s(a["broke"]), a["leash_d"],
			"yes" if int(a["broke"]) >= 0 and ls.stat_adv_resume > 0 else "no", _s(a["arr"])])
		ok_b = ok_b and int(a["broke"]) >= 0 and int(a["leash_d"]) >= 80 and int(a["leash_d"]) <= 90
		ok_arr = ok_arr and int(a["arr"]) >= 0
	_check(ok_b, "leash: breaks off at 80 m from where it left its route and marches on (contract 4)")
	_check(ok_arr, "leash: arrives (contract 5)")


func _case_town() -> void:
	print("\n== town: buccaneers (24, Take cover) east down the West open town's main street (y 57 m) from x 100 m to")
	print("   330 m, past the corner of the cross street at x 227 m held by 12 musketeers facing them; once the buccaneers")
	print("   have stood 60 s the musketeers withdraw (the corner clears: out of sight and range); clear: the first tick")
	print("   none of them is in reach (after its last), after: the march on from then; foe lost counts the withdrawn")
	print("seed | halt s | gap m | cover s | shots | clear s | resumed s | after clear s | lost own/foe | arr s || MOVE: lost own/foe | arr s")
	var bucc := UT.index_of("buccaneers")
	var mus := UT.index_of("musketeers")
	var ok_h := true
	var ok_c := true
	var ok_r := true
	var ok_a := true
	var own_a := 0
	var own_m := 0
	for sd in range(1, seeds + 1):
		var sc := Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
		sc["units"] = [Scenarios.unit(0, bucc, 24, 100, 57, 0, 6), Scenarios.unit(1, mus, 12, 227, 57, 512, 4)]
		sc["ai_sides"] = []
		sc["deploy_time"] = 0
		sc["equip"] = []
		sc["orders"] = []
		sc["time_limit"] = 100000
		var a := _run_town(sc, sd, BattleSim.ORDER_ADVANCE)
		var m := _run_town(sc, sd, BattleSim.ORDER_MOVE)
		var ac := int(a["resumed"]) - int(a["t_clear"]) if int(a["resumed"]) >= 0 and int(a["t_clear"]) >= 0 else -1
		print("%4d | %6s | %5d | %7s | %5d | %7s | %9s | %13s | %3d / %3d | %5s || %3d / %3d | %5s" % [sd, _s(a["t_halt"]),
			a["halt_gap"], _s(a["t_cover"]), a["shots"], _s(a["t_clear"]), _s(a["resumed"]), _s(ac), a["own_lost"],
			a["foe_lost"], _s(a["arr"]), m["own_lost"], m["foe_lost"], _s(m["arr"])])
		ok_h = ok_h and int(a["t_halt"]) >= 0 and int(a["shots"]) > 0
		ok_c = ok_c and int(a["t_cover"]) >= 0
		ok_r = ok_r and ac >= 25 and ac <= 35
		ok_a = ok_a and int(a["arr"]) >= 0
		own_a += int(a["own_lost"])
		own_m += int(m["own_lost"])
	print("own losses, all seeds: attack-move %d, move %d" % [own_a, own_m])
	_check(ok_h, "town: halts and fires at the corner (contract 3)")
	_check(ok_c, "town: takes cover spots where it halted (contract 3, Take cover)")
	_check(ok_r, "town: marches on 3 s (+- the 0.5 s check) after the corner's last man left reach (contract 4)")
	_check(ok_a, "town: arrives (contract 5)")
	_check(own_a < own_m, "town: loses fewer men than the plain move")


## The town set piece: unit 0's order (east to x 330 m); the musketeers withdraw 60 s after the buccaneers halted
## (the plain move: 60 s after the attack-move's run halted, or at 90 s).
func _run_town(sc: Dictionary, sd: int, typ: int) -> Dictionary:
	var sim = _sim(sc, sd)
	var dest := Vector2i(330 * M, 57 * M)
	sim.queue_order(_order(typ, 0, dest.x, dest.y, 0, sim))
	sim.queue_order(BattleSim.make_fire_order(0, 0, 1))
	sim.queue_order(BattleSim.make_fire_order(0, 1, 1))
	var row := {"t_halt": -1, "halt_gap": -1, "shots": 0, "arr": -1, "resumed": -1, "t_cover": -1, "t_clear": -1,
		"t_wd": -1}
	for t in LIMIT:
		if int(row["t_wd"]) < 0 and ((int(row["t_halt"]) >= 0 and sim.tick >= int(row["t_halt"]) + 600) \
				or (typ == BattleSim.ORDER_MOVE and sim.tick >= 900)):
			row["t_wd"] = sim.tick
			sim.queue_order({"tick": sim.tick, "type": BattleSim.ORDER_WITHDRAW, "unit": 1})
		var amm := _ammo_men(sim, 0)
		var st0: int = sim.u_adv[0]
		var res0: int = sim.stat_adv_resume
		sim.step()
		if int(row["arr"]) < 0:
			row["shots"] = int(row["shots"]) + _shot(sim, amm)
		if sim.u_state[0] != BattleSim.U_READY:
			break
		if int(row["t_halt"]) < 0 and st0 == BattleSim.ADV_MARCH and sim.u_adv[0] == BattleSim.ADV_HOLD:
			row["t_halt"] = sim.tick
			row["halt_gap"] = sim._men_gap(0, 1) / M
		if int(row["t_halt"]) >= 0 and int(row["t_cover"]) < 0 and sim.u_adv[0] == BattleSim.ADV_HOLD and sim.u_cvb[0] >= 0:
			row["t_cover"] = sim.tick
		if int(row["t_wd"]) >= 0 and int(row["resumed"]) < 0 and sim._adv_shot(0) >= 0:
			row["t_clear"] = sim.tick + 1  # (the last tick the corner's men were in reach, + 1: clear from the next)
		if int(row["t_wd"]) >= 0 and sim.stat_adv_resume > res0 and int(row["resumed"]) < 0:
			row["resumed"] = sim.tick
		if int(row["arr"]) < 0 and FM.approx_len(sim.u_ax[0] - dest.x, sim.u_ay[0] - dest.y) <= 15 * M \
				and sim.u_order[0] == BattleSim.O_NONE and (typ != BattleSim.ORDER_ADVANCE or sim.u_adv[0] == 0):
			row["arr"] = sim.tick
			break
	row["own_lost"] = _lost(sim, 0)
	row["foe_lost"] = _lost(sim, 1)
	return row


func _case_replace() -> void:
	print("\n== replace: orders given during an attack-move's engagement (open_shot's set piece)")
	print("seed | engaged at s | fire-off kept | move: adv after / order | halt: adv after / order")
	var mus := UT.index_of("musketeers")
	var ok := true
	for sd in range(1, seeds + 1):
		var sc := _field([Scenarios.unit(0, mus, 60, 200, 350, Scenarios.FACE_UP), Scenarios.unit(1, mus, 30, 230, 190, Scenarios.FACE_DOWN)])
		var out := []
		var eng := -1
		var kept := false
		for kind in ["move", "halt"]:
			var sim = _sim(sc, sd)
			sim.queue_order(_order(BattleSim.ORDER_ADVANCE, 0, 200 * M, 100 * M, Scenarios.FACE_UP, sim))
			var t_eng := -1
			var done := false
			for t in LIMIT:
				sim.step()
				if t_eng < 0 and sim.u_adv[0] == BattleSim.ADV_HOLD:
					t_eng = sim.tick
					# A fire toggle keeps it; then the order under test.
					sim.queue_order(BattleSim.make_fire_order(sim.tick, 0, 1))
					sim.step()
					kept = sim.u_adv[0] == BattleSim.ADV_HOLD
					if kind == "move":
						sim.queue_order(_order(BattleSim.ORDER_MOVE, 0, 120 * M, 300 * M, Scenarios.FACE_UP, sim))
					else:
						sim.queue_order(BattleSim.make_halt_order(sim.tick, 0))
					sim.step()
					var want: int = BattleSim.O_MOVE if kind == "move" else BattleSim.O_NONE
					var good: bool = sim.u_adv[0] == 0 and sim.u_order[0] == want \
						and (kind != "move" or sim.u_dx[0] == 120 * M)
					out.append("%d / %s" % [sim.u_adv[0], "move" if sim.u_order[0] == BattleSim.O_MOVE else ("none" if sim.u_order[0] == BattleSim.O_NONE else str(sim.u_order[0]))])
					# ... and stays so (the pass does not take it up again).
					for k in 60:
						sim.step()
					good = good and sim.u_adv[0] == 0
					ok = ok and good and kept
					done = true
					eng = t_eng
					break
			if not done:
				out.append("never engaged")
				ok = false
		print("%4d | %12s | %13s | %22s | %s" % [sd, _s(eng), "yes" if kept else "no", out[0], out[1]])
	_check(ok, "replace: a new order replaces an engaged attack-move within one tick; fire at will keeps it (contract 6)")
