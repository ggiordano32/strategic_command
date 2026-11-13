extends SceneTree
## Auto-resolve early stop measure (2026-11-12; campaign_rules.md "Auto-resolve stops when the battle is decided"):
##   godot --headless --script res://tests/auto_decide_probe.gd -- --out=FILE [--only=name] [--n=N]
## Runs 52 pending battles (40 varied: Rome and West, field, walls 1 and 2, a West town and fort, about 430 to 4,200
## men, even and uneven sides, horse-heavy and foot-only mixes, several weathers; and tests/auto_resolve_probe.gd's 12,
## "p_...") through the auto-resolve's own build and
## sim to the sim's end, and writes one JSON line a case: the series every sim second (per sim side: alive, men in
## unbroken units, unbroken units, routing men, killed, routed off, withdrawn; the wall clock), the full run's
## outcome by campaign side and its units, and where AutoResolve.decide() would have stopped: how, the tick, the wall
## clock, the units then and the early outcome (AutoResolve.early_outcome, the completion rule) by campaign side.
## (The series let other decided tests be tried offline: the candidates and their flips are in campaign_rules.md.)
## tools/auto_decide.py reads the output (--fit: the completion's shares; else full against early). One case a process
## runs in parallel: --only=NAME (c00_ .. c24_, e00_ .. e14_, p_rome_field_1 ..).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const UT := preload("res://sim/unit_types.gd")
const AutoResolve := preload("res://game/campaign/auto_resolve.gd")

const MIX := {
	"rome": ["heavy", "spear", "heavy", "archer", "cav", "javelin", "heavy2", "spear", "cav", "light"],
	"rome_horse": ["cav", "heavy", "cav2", "spear", "cav", "archer", "heavy2", "cav_jav", "javelin", "heavy"],
	"rome_foot": ["heavy", "spear", "heavy2", "archer", "light", "javelin", "heavy", "spear2", "slinger", "warband"],
	"west": ["lancers", "musketeers", "w_pikemen", "musketeers", "rodeleros", "buccaneers", "buccaneers",
		"light_gun", "pistoleers", "cutlass"],
	"west_horse": ["lancers", "musketeers", "lancers", "pistoleers", "dragoons", "w_pikemen", "musketeers",
		"cuirassiers", "rodeleros", "buccaneers"],
	"west_foot": ["native_warriors", "native_bowmen", "native_warriors", "atlatl", "native_warriors2",
		"native_bowmen", "holcan", "w_slingers", "native_warriors", "native_bowmen"],
}

var _cases: Array = []
var _only := ""
var _outfile := ""
var _n := 1000


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_outfile = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			_only = a.get_slice("=", 1)
		elif a.begins_with("--n="):
			_n = int(a.get_slice("=", 1))
	# name, pack, region, walls (-1 field), weather, pct side 0, pct side 1, mix 0, mix 1, campaign seed
	var sizes := [35, 70, 118, 170, 235]
	var odds := [[100, 100], [100, 75], [75, 100], [100, 55], [60, 100]]
	var k := 0
	for si in sizes.size():
		for oi in odds.size():
			var sz: int = sizes[si]
			var od: Array = odds[oi]
			var p0 := sz * int(od[0]) / 100
			var p1 := sz * int(od[1]) / 100
			var sd := 101 + k * 37
			# alternate the setting by k
			match k % 8:
				0: _cases.append(["c%02d_rome_field" % k, "rome", "sicilia_or", -1, "", p0, p1, "rome", "rome_horse", sd])
				1: _cases.append(["c%02d_west_field" % k, "west", "havana", -1, "", p0, p1, "west", "west_foot", sd])
				2: _cases.append(["c%02d_rome_siege2" % k, "rome", "sicilia_or", 2, "", p0, p1, "rome", "rome_foot", sd])
				3: _cases.append(["c%02d_west_town" % k, "west", "havana", 1, "", p0, p1, "west_horse", "west", sd])
				4: _cases.append(["c%02d_rome_latium" % k, "rome", "latium", -1, "rain,summer", p0, p1, "rome_foot", "rome", sd])
				5: _cases.append(["c%02d_west_storm" % k, "west", "portobelo", -1, "storm,summer", p0, p1, "west_horse", "west_foot", sd])
				6: _cases.append(["c%02d_rome_siege1" % k, "rome", "etruria", 1, "", p0, p1, "rome_horse", "rome_foot", sd])
				7: _cases.append(["c%02d_west_fort" % k, "west", "cartagena", 0, "", p0, p1, "west_foot", "west_horse", sd])
			k += 1
	# a few more even fights at mid sizes (the close ones are where flips hide)
	for j in 15:
		var sz: int = [50, 90, 140][j % 3]
		var sd := 9001 + j * 53
		match j % 5:
			0: _cases.append(["e%02d_rome_field" % j, "rome", "numidia", -1, "", sz, sz, "rome_horse", "rome_horse", sd])
			1: _cases.append(["e%02d_west_field" % j, "west", "campeche", -1, "", sz, sz, "west", "west", sd])
			2: _cases.append(["e%02d_rome_siege2" % j, "rome", "sicilia_or", 2, "", sz + 20, sz, "rome", "rome", sd])
			3: _cases.append(["e%02d_west_town" % j, "west", "havana", 1, "", sz + 20, sz, "west", "west_foot", sd])
			4: _cases.append(["e%02d_rome_field2" % j, "rome", "etruria", -1, "", sz, sz, "rome_foot", "rome_foot", sd])
	# tests/auto_resolve_probe.gd's 12 cases (its seed 77, even sides): a held-out check
	for sz in [[1, 35], [2, 118], [3, 235]]:
		_cases.append(["p_rome_field_%d" % sz[0], "rome", "sicilia_or", -1, "", sz[1], sz[1], "rome", "rome", 77])
		_cases.append(["p_rome_siege_w2_%d" % sz[0], "rome", "sicilia_or", 2, "", sz[1], sz[1], "rome", "rome", 77])
		_cases.append(["p_west_town_%d" % sz[0], "west", "havana", 1, "", sz[1], sz[1], "west", "west", 77])
		_cases.append(["p_west_storm_%d" % sz[0], "west", "havana", -1, "storm,summer", sz[1], sz[1], "west", "west", 77])


func _state(c: Array) -> Dictionary:
	var pack: String = c[1]
	CData.use_pack(pack)
	var r := CData.region_index(str(c[2]))
	var walls: int = c[3]
	var st := CState.new_campaign("b", int(c[9]), [], {}, [], pack)
	st["armies"] = []
	st["regions"][r]["owner"] = 1
	st["regions"][r]["gar"] = 0
	CState.set_dip(st, 0, 1, CState.WAR)
	if walls >= 0:
		var got := false
		for sl in st["regions"][r]["slots"]:
			if int(sl[0]) == CData.WALLS:
				sl[1] = walls
				got = true
		if not got:
			st["regions"][r]["slots"].append([CData.WALLS, walls])
	for side in 2:
		var units: Array = []
		for key in MIX[c[7 + side]]:
			var ty := UT.index_of(key)
			if ty < 0:
				continue
			var cnt := maxi(UT.size_of(ty) * int(c[5 + side]) / 100, 4)
			units.append({"t": key, "n": cnt})
		var a := {"id": side + 1, "f": side, "r": r, "units": units, "from": -1, "moved": 1, "busy": 1}
		if CState.grid_on(st):
			CState.place(a, CState.ring_cell(r, 0 if side == 0 else 1))
		(st["armies"] as Array).append(a)
	var b := {"id": 1, "r": r, "turn": 5, "att": [1], "def": [2], "att_f": 0, "def_f": 1, "reinf": [],
		"settlement": 0 if walls < 0 else 1, "kind": "field" if walls < 0 else "assault"}
	if str(c[4]) != "":
		b["weather"] = str(c[4])
	st["battles"] = [b]
	return st


static func sample(sim: BattleSim) -> Array:
	var row: Array = [sim.tick]
	for s in 2:
		var alive := 0
		var rmen := 0
		var runits := 0
		var rout := 0
		var killed := 0
		var roff := 0
		var wd := 0
		for u in sim.n_units:
			if sim.u_side[u] != s or sim.u_char[u] != 0 or sim.u_hand[u] >= 0:
				continue
			alive += sim.u_alive[u]
			killed += sim.u_killed[u]
			roff += sim.u_routed_off[u]
			wd += sim.u_withdrawn[u]
			if sim.t_fixed[sim.u_type[u]] != 0:
				continue
			if sim.u_state[u] == BattleSim.U_READY and sim.u_order[u] != BattleSim.O_WITHDRAW:
				rmen += sim.u_alive[u]
				runits += 1
			elif sim.u_state[u] == BattleSim.U_ROUTING:
				rout += sim.u_alive[u]
		row.append_array([alive, rmen, runits, rout, killed, roff, wd])
	return row


## Per unit [side, state, withdrawing 0/1, alive, killed, routed off, withdrawn, mounted 0/1] (heroes and packs: side -1).
static func units_now(sim: BattleSim) -> Array:
	var out: Array = []
	for u in sim.n_units:
		var sd: int = sim.u_side[u] if sim.u_char[u] == 0 and sim.u_hand[u] < 0 else -1
		out.append([sd, sim.u_state[u], 1 if sim.u_order[u] == BattleSim.O_WITHDRAW else 0, sim.u_alive[u], sim.u_killed[u],
			sim.u_routed_off[u], sim.u_withdrawn[u], 1 if UT.cls(sim.u_otype[u]) == UT.CLS_CAV else 0])
	return out


static func horse(sim: BattleSim, w: int) -> int:
	var al := 0
	var cav := 0
	for u in sim.n_units:
		if sim.u_side[u] == w and sim.u_char[u] == 0 and sim.u_hand[u] < 0 and sim.u_state[u] < BattleSim.U_DESTROYED:
			al += sim.u_alive[u]
			if UT.cls(sim.u_otype[u]) == UT.CLS_CAV:
				cav += sim.u_alive[u]
	return 1 if al > 0 and cav * 100 >= al * AutoResolve.HORSE_SHARE else 0


## An outcome's fates by campaign side (army 1 the attackers; the garrison and army 2 the defenders).
static func camp(oc: Dictionary) -> Array:
	var per := [{"k": 0, "r": 0, "w": 0, "rem": 0}, {"k": 0, "r": 0, "w": 0, "rem": 0}]
	for e in oc["units"]:
		var cs := 0 if int(e["army"]) == 1 else 1
		per[cs]["k"] += int(e["killed"])
		per[cs]["r"] += int(e["routed"])
		per[cs]["w"] += int(e["withdrawn"])
		per[cs]["rem"] += int(e["remaining"])
	return per


func _initialize() -> void:
	var lines: Array = []
	var done := 0
	for c in _cases:
		if _only != "" and not str(c[0]).contains(_only):
			continue
		if done >= _n:
			break
		done += 1
		var st := _state(c)
		var b: Dictionary = st["battles"][0]
		var ar := AutoResolve.new()
		var t0 := Time.get_ticks_usec()
		ar.start(st, b)
		var setup_us := Time.get_ticks_usec() - t0
		var sim: BattleSim = ar.sim
		var series: Array = [sample(sim) + [0]]
		var t1 := Time.get_ticks_usec()
		var stop := {}
		while sim.ended == 0 and sim.tick < AutoResolve.MAX_TICKS:
			sim.step()
			if sim.tick % 10 == 0:
				series.append(sample(sim) + [Time.get_ticks_usec() - t1])
			if stop.is_empty() and sim.ended == 0:
				var w := ar.decide()
				if w >= 0:
					var eo := ar.early_outcome(w)
					stop = {"how": ar.stopped, "tick": sim.tick, "w": w, "us": Time.get_ticks_usec() - t1,
						"units": units_now(sim), "camp": camp(eo), "winner": int(eo["winner"]), "ticks": int(eo["ticks"]),
						"horse": horse(sim, w)}
		var run_us := Time.get_ticks_usec() - t1
		series.append(sample(sim) + [run_us])
		var oc := CBattle.outcome_from_result(ar.built, sim.result(), "auto")
		var line := {"name": c[0], "pack": c[1], "walls": c[3], "men": sim.n, "scale": ar.scale,
			"sim_side": ar.built["sim_side"], "winner": oc["winner"], "sim_winner": sim.winner,
			"decided": sim.decided_tick, "ticks": sim.tick, "setup_us": setup_us, "run_us": run_us,
			"mix": [c[7], c[8]], "camp": camp(oc), "draw": int(oc.get("draw", 0)), "pursue": sim.pursue,
			"units_end": units_now(sim), "stop": stop, "series": series}
		lines.append(JSON.stringify(line))
		print("%s men=%d winner=%d decided=%d ticks=%d run_ms=%d stop=%s@%d" % [c[0], sim.n, int(oc["winner"]),
			sim.decided_tick, sim.tick, run_us / 1000, str(stop.get("how", "-")), int(stop.get("tick", -1))])
		ar.free()
		CData.use_pack("rome")
		if _outfile != "":
			var f := FileAccess.open(_outfile, FileAccess.WRITE)
			f.store_string("\n".join(lines) + "\n")
			f.close()
	quit(0)
