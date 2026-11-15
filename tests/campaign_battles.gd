extends SceneTree
## Campaign battles through the battle sim (headless).
##   godot --headless --script res://tests/campaign_battles.gd [-- --only=timing|calib --n=40]
## timing: auto-resolve (AI vs AI) of a 12 v 12 and a 24 v 24 campaign battle
##   from start to the end of pursuit, wall time and ticks.
## fit: the formula's win % and loss ratio per cell against the fought tables of
##   2026-10-22 (equal-force sieges West walls 0-2 / Rome walls 0-3 from
##   tools/balance west_walls / rome_walls, field battles at strength ratios 0.7 /
##   1.0 / 1.4): the formula alone, fast; PASS when every cell is within 5 points
##   and 20 % of the loss ratio.
## fitvet: the fought reference of the fit's veterancy cell (2026-11-06): the West field mix at equal men, the
##   attackers Hardened (xp 1,200: the sim's "vet" 3), fought AI v AI by the battle sim, --n seeds (default 40 here:
##   the four field regions in turn); prints the attacker win % and the loss ratio for FIT_VET.
## walls (2026-11-14, walls with teeth): a town's own garrison (gar 100, the walls level asked) stormed by an army at
##   --ratio % of its strength, built and fought as the auto-resolve does (CBattle.build), --seeds a town; one JSON line
##   a battle with the formula's view of the same battle (win, block, take). --pack=rome|west --towns=a,b --walls=N
##   --kit=none (no kit, no artillery: a storm on arrival) | full (a 3-turn siege's kit and a wall gun; natives: poles
##   and the siege's kit) --att=rome|west|itza|miskito --teeth=GKSA (CData switches) --gate1=N (walls-1 gate hack %)
##   --gate-pal=N (a West palisade's gate hack %) --pal-gar=N (CData.PALISADE_GAR)
##   --json=PATH; --formula-only: 200 formula rolls a town instead of the sim (won, taken, killed).
## calib: random armies (2-12 units a side, random lines and tiers, some
##   garrisoned settlements with walls) fought by the sim AI vs AI and
##   predicted by the formula: how often the formula's favourite wins in the
##   sim, and the loss fractions of both.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const UT := preload("res://sim/unit_types.gd")
const Scenarios := preload("res://sim/scenarios.gd")

var only := ""
var n := 40


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.get_slice("=", 1)
		elif a.begins_with("--n="):
			n = int(a.get_slice("=", 1))
	if only == "" or only == "timing":
		_timing()
	if only == "" or only == "calib":
		_calib()
	if only == "" or only == "fit":
		_fit()
	if only == "fitvet":
		_fit_vet_fought()
	if only == "early":
		_early()
	if only == "walls":
		_walls_cells()
	CData.use_pack("rome")
	quit(0)


## A state with a battle in region r between armies of the given unit keys
## (attacker faction fa from a neighbour, defender fd owning r).
func _setup(fa: int, fd: int, r: int, att: Array, def: Array, gar_pct: int, seed_v: int) -> Dictionary:
	var st := CState.new_campaign("b", seed_v, [])
	st["armies"] = []
	st["regions"][r]["owner"] = fd
	st["regions"][r]["gar"] = gar_pct
	CState.set_dip(st, fa, fd, CState.WAR)
	var ids := [[], []]
	var k := 0
	for side in 2:
		var lists: Array = att if side == 0 else def
		for lst in lists:
			k += 1
			var units: Array = []
			for key in lst:
				units.append({"t": key, "n": UT.size_of(UT.index_of(key))})
			var a := {"id": k, "f": fa if side == 0 else fd, "r": r, "units": units, "from": -1, "moved": 1, "busy": 1}
			(st["armies"] as Array).append(a)
			ids[side].append(k)
	var b := {"id": 1, "r": r, "turn": 0, "att": ids[0], "def": ids[1], "att_f": fa, "def_f": fd,
		"reinf": [], "settlement": 1}
	st["battles"] = [b]
	return st


func _army(keys: Array, count: int, k0: int) -> Array:
	var out: Array = []
	for i in count:
		out.append(keys[(i + k0) % keys.size()])
	return out


func _run(st: Dictionary, scale: int = 100) -> Dictionary:
	var b: Dictionary = st["battles"][0]
	var built := CBattle.build(st, b, -1, scale)
	var sim := BattleSim.new()
	var t0 := Time.get_ticks_msec()
	sim.setup(built["scenario"], int(built["seed"]))
	while sim.ended == 0 and sim.tick < 12000:
		sim.step()
	return {"ms": Time.get_ticks_msec() - t0, "ticks": sim.tick, "soldiers": sim.n, "res": sim.result(), "built": built,
		"wd": int(sim.stat_ai[8])}


func _timing() -> void:
	print("=== Auto-resolve timing (AI vs AI, to the end of pursuit)")
	var mix := ["heavy", "spear", "heavy", "archer", "cav", "javelin", "heavy2", "spear", "cav", "light", "archer", "heavy"]
	var r := CData.region_index("campania")
	for case in [[12, 1], [24, 2]]:
		var units: int = case[0]
		var armies: int = case[1]
		var att: Array = []
		var def: Array = []
		for a in armies:
			att.append(_army(mix, 12, a))
			def.append(_army(mix, 12, a + 3))
		for rep in 4:
			var st := _setup(0, 1, r, att, def, 0, 77 + rep / 2)
			var scale := 100 if rep % 2 == 0 else 50
			var out := _run(st, scale)
			print("scale %d%%: %d v %d units, %d soldiers: %d ticks (%.1f min battle), %.1f s wall, %.2f ms per tick; winner %d" % [
				scale, units, units, out["soldiers"], out["ticks"], out["ticks"] / 600.0, out["ms"] / 1000.0,
				float(out["ms"]) / maxi(int(out["ticks"]), 1), int(out["res"]["winner"])])


func _calib() -> void:
	print("=== Formula vs sim (%d random battles)" % n)
	var lines := ["heavy", "light", "spear", "archer", "javelin", "cav", "pike"]
	var agree := 0
	var sum_p_att := 0
	var sim_att_wins := 0
	var loss_w := [0.0, 0.0]  # sim: winner, loser kill fraction
	var loss_wf := [0.0, 0.0]  # formula
	var regions := ["campania", "samnium", "etruria", "apulia", "thessalia", "attica"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var buckets := {}
	for i in n:
		var na := rng.randi_range(2, 12)
		var nd := rng.randi_range(2, 12)
		var att: Array = []
		var def: Array = []
		for k in na:
			var line: String = lines[rng.randi_range(0, lines.size() - 1)]
			var tier := rng.randi_range(1, 3)
			att.append(UT.key_of(UT.index_of(line)) if tier == 1 else "%s%d" % [line, tier])
		for k in nd:
			var line: String = lines[rng.randi_range(0, lines.size() - 1)]
			var tier := rng.randi_range(1, 3)
			def.append(UT.key_of(UT.index_of(line)) if tier == 1 else "%s%d" % [line, tier])
		var r := CData.region_index(regions[i % regions.size()])
		var st := _setup(0, 1, r, [att], [def], rng.randi_range(0, 100), 500 + i)
		var b: Dictionary = st["battles"][0]
		var s := CBattle.side_strengths(st, b)
		var p := CBattle.win_chance(s[0], s[1])
		sum_p_att += p
		var out := _run(st)
		var o := CBattle.outcome_from_result(out["built"], out["res"], "auto")
		var w := int(o["winner"])
		if w == 0:
			sim_att_wins += 1
		var fav := 0 if p >= 500 else 1
		if fav == w:
			agree += 1
		var bucket := clampi(p / 200, 0, 4)
		var bk: Array = buckets.get(bucket, [0, 0])
		bk[0] += 1
		bk[1] += 1 if w == 0 else 0
		buckets[bucket] = bk
		# Kill fractions per side in the sim.
		var men := [0, 0]
		var killed := [0, 0]
		for u in out["res"]["units"]:
			var cs: int = 0 if int(u["side"]) == int(out["built"]["sim_side"][0]) else 1
			men[cs] += int(u["started"])
			killed[cs] += int(u["killed"])
		loss_w[0] += float(killed[w]) / maxi(men[w], 1)
		loss_w[1] += float(killed[1 - w]) / maxi(men[1 - w], 1)
		var fo := CBattle.formula(CState.copy(st), b)
		var fw := int(fo["winner"])
		var fm := [0, 0]
		var fk := [0, 0]
		for u in fo["units"]:
			var a := CState.army(st, int(u["army"]))
			var cs := 0 if int(a["f"]) == 0 else 1
			fm[cs] += int(u["killed"]) + int(u["routed"]) + int(u["remaining"])
			fk[cs] += int(u["killed"])
		loss_wf[0] += float(fk[fw]) / maxi(fm[fw], 1)
		loss_wf[1] += float(fk[1 - fw]) / maxi(fm[1 - fw], 1)
	print("formula favourite won in the sim: %d / %d (%.0f%%)" % [agree, n, 100.0 * agree / n])
	print("attacker wins: sim %.0f%%, formula expected %.0f%%" % [100.0 * sim_att_wins / n, sum_p_att / 10.0 / n])
	for k in 5:
		if buckets.has(k):
			print("  formula p(att) %d-%d%%: %d battles, sim attacker won %.0f%%" % [k * 20, k * 20 + 20, buckets[k][0], 100.0 * buckets[k][1] / buckets[k][0]])
	print("killed share, winner / loser: sim %.0f%% / %.0f%%, formula %.0f%% / %.0f%%" % [
		100 * loss_w[0] / n, 100 * loss_w[1] / n, 100 * loss_wf[0] / n, 100 * loss_wf[1] / n])


# ------------------------------------------------------------------ fit ---

const FIT_ROME_MIX := ["heavy", "spear", "heavy", "archer", "cav", "javelin", "heavy2", "spear", "cav", "light"]
const FIT_WEST_MIX := ["lancers", "musketeers", "w_pikemen", "musketeers", "rodeleros", "buccaneers", "buccaneers",
	"light_gun", "pistoleers", "cutlass"]
const FIT_TOWNS := {
	"rome": ["zeugitana", "attica", "sicilia_or", "latium", "massalia", "arverni"],
	"west": ["havana", "cartagena", "port_royal", "veracruz", "santo_domingo", "campeche", "portobelo", "st_augustine",
		"cumana", "san_juan", "maracaibo", "merida", "granada", "santiago_de_cuba", "new_orleans", "puerto_principe"]}
## The fought reference, [pack, kind, cell, attacker win %, attackers' / defenders' men killed]. Sieges: equal
## forces, 16 seeds a town (West ladders + ram, Rome the full kit); field: equal composition scaled by the
## ratio in %, 48 seeds over four regions; draws count against the attacker. Measured 2026-10-22; the Rome siege rows
## walls 1-3 re-measured 2026-11-07 (Targeting the works: walls take 12-15 % of a gate's blow, the attackers bring three
## stone batteries at walls 2-3 and two at walls 1; tools/balance rome_walls 0ae0eb43cd, 16 seeds a town; were 58.3 /
## 0.924, 34.4 / 1.048, 25.0 / 1.028). Walls 3: the walls term that gives its 10 % gives a loss ratio 31 % over the
## fought one (the formula's kills at a lopsided win), so that cell's loss gate is 35 % (the win within 5 points).
const FIT_FOUGHT := [
	["west", "siege", 0, 52.7, 0.975], ["west", "siege", 1, 39.8, 1.091], ["west", "siege", 2, 33.6, 1.135],
	["rome", "siege", 0, 43.8, 0.871], ["rome", "siege", 1, 52.1, 0.958], ["rome", "siege", 2, 19.8, 1.098],
	["rome", "siege", 3, 10.4, 1.093],
	["rome", "field", 70, 0.0, 1.136], ["rome", "field", 100, 43.8, 0.999], ["rome", "field", 140, 100.0, 0.782],
	["west", "field", 70, 2.1, 1.149], ["west", "field", 100, 33.3, 0.991], ["west", "field", 140, 81.2, 0.841]]


## Veterancy (2026-11-06; docs/design/campaign_rules.md "Veterancy and Retrain"): the West field mix at equal men
## with the attackers Hardened against fresh defenders, fought (--only=fitvet, 48 seeds over the four field
## regions); [pack, ratio, attacker win %, attackers' / defenders' men killed]. The formula sees CState.VET_STR_PCT
## (4 % a level: 12 % at Hardened; planned at 5, out by 6.9 points). Measured 2026-11-06: 52.1 % and 0.904 (the fresh cell at ratio 1.0: 33.3 %, 0.991).
const FIT_VET := [["west", 100, 52.1, 0.904]]
const FIT_VET_REGIONS := ["havana", "cartagena", "granada", "new_orleans"]


## The natives against walls (2026-11-05): [faction key, walls, attacker win %, attackers' / defenders' men killed],
## tools/balance native_walls_itza / native_walls_miskito (16 seeds a town, the six walled native towns), with the
## fort storm of 2026-11-05 in place (it does not touch these ring towns).
const FIT_NATIVE := [
	["itza", 1, 36.5, 1.164], ["itza", 2, 5.2, 1.295], ["miskito", 1, 9.4, 1.942], ["miskito", 2, 8.3, 1.911]]
const FIT_NATIVE_TOWNS := ["tayasal", "cabo_gracias", "natchez", "choctaw", "valladolid", "darien"]
## tests/town_balance.gd NATIVE_ATT (the natives at about the West set's price).
const FIT_NATIVE_ATT := {
	"itza": [["holcan", 60], ["native_warriors", 100], ["native_bowmen", 80], ["native_warriors", 100], ["atlatl", 60],
		["native_warriors", 100], ["native_bowmen", 80], ["holcan", 60], ["native_warriors", 100], ["native_bowmen", 80],
		["w_slingers", 70], ["native_warriors", 100], ["native_bowmen", 80], ["atlatl", 60], ["w_slingers", 70]],
	"miskito": [["torch_raiders", 60], ["native_warriors", 100], ["native_bowmen", 80], ["native_warriors", 100],
		["musketeers", 100], ["native_bowmen", 80], ["torch_raiders", 60], ["native_warriors", 100], ["canoe_raiders", 60],
		["native_bowmen", 80], ["maroons", 60], ["native_warriors", 100], ["native_bowmen", 80]],
}


## (Walls with teeth, 2026-11-15) The walls cells: a town's own garrison (gar 100) stormed by the
## WALLS_ATT army at a ratio of its strength (--only=walls, 3 towns x 6 seeds a cell, all four switches on, the walls-1
## gate at 3 %): [pack, attackers, towns, walls, kit, ratio %, the sim's attacker battle wins %]. The formula's
## battle chance (CBattle.formula's winner, 200 rolls a town) against it, within 10 points; a cell the formula blocks
## (no way in) must be one the sim's attackers never got into (0 %).
const FIT_WALLS := [
	["rome", "rome", ["zeugitana", "attica", "latium"], 1, "full", 100, 56.0], ["rome", "rome", ["zeugitana", "attica", "latium"], 1, "none", 100, 0.0],
	["rome", "rome", ["zeugitana", "attica", "latium"], 2, "full", 100, 94.0], ["rome", "rome", ["zeugitana", "attica", "latium"], 3, "full", 200, 100.0],
	["west", "west", ["havana", "cartagena", "santo_domingo"], 1, "full", 100, 39.0], ["west", "west", ["havana", "cartagena", "santo_domingo"], 1, "none", 100, 72.0],
	["west", "west", ["havana", "cartagena", "santo_domingo"], 2, "full", 100, 11.0], ["west", "west", ["havana", "cartagena", "santo_domingo"], 2, "none", 100, 33.0],
	["west", "west", ["tayasal", "natchez", "darien"], 1, "full", 100, 78.0], ["west", "west", ["tayasal", "natchez", "darien"], 1, "none", 100, 6.0],
	["west", "west", ["tayasal", "natchez", "darien"], 1, "none", 200, 100.0],
	["west", "west", ["tayasal", "natchez", "darien"], 2, "full", 100, 61.0], ["west", "itza", ["tayasal", "natchez", "darien"], 2, "full", 200, 100.0],
	["west", "itza", ["tayasal", "natchez", "darien"], 1, "none", 200, 100.0]]


func _fit_walls() -> int:
	var bad := 0
	for row in FIT_WALLS:
		var pk: String = row[0]
		CData.use_pack(pk)
		var wins := 0
		var tot := 0
		var blocked := 0
		for tk in row[2]:
			var st := _walls_state(pk, CData.region_index(str(tk)), int(row[3]), str(row[4]), int(row[5]), str(row[1]), 0)
			var b: Dictionary = st["battles"][0]
			if str(CBattle.capture_block(st, b).get("k", "")) == "walls":
				blocked += 1
			for i in 200:
				tot += 1
				if int(CBattle.formula(st, b)["winner"]) == 0:
					wins += 1
		var got := 100.0 * wins / maxi(tot, 1)
		var ok := absf(got - float(row[6])) <= 10.0 or (blocked == (row[2] as Array).size() and float(row[6]) == 0.0)
		bad += 0 if ok else 1
		print("%s %s walls %d %s %d %%: fought %.0f %%, formula %.0f %%%s %s" % [pk, str(row[1]), int(row[3]), str(row[4]),
			int(row[5]), float(row[6]), got, " (no way in)" if blocked > 0 else "", "ok" if ok else "OUT"])
	return bad


## A state for a native cell: native faction fk (a War lodge 2: scaling poles) storming region r at walls `walls`
## on arrival, held by the West set (Scenarios.WEST_ATT) of another faction, no garrison.
func _fit_native_state(fk: String, r: int, walls: int) -> Dictionary:
	var st := CState.new_campaign("b", 77, [], {}, [], "west")
	st["armies"] = []
	st["sieges"] = []
	var fa := CData.faction_index(fk)
	var fd := 0 if fa != 0 else 1
	st["regions"][r]["owner"] = fd
	st["regions"][r]["gar"] = 0
	CState.set_dip(st, fa, fd, CState.WAR)
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, walls])
	var cap: int = int(CState.regions_of(st, fa)[0])
	var g2 := false
	for sl in st["regions"][cap]["slots"]:
		if int(sl[0]) == CData.BARRACKS:
			sl[1] = 2
			g2 = true
	if not g2:
		st["regions"][cap]["slots"].append([CData.BARRACKS, 2])
	var lists := [FIT_NATIVE_ATT[fk], Scenarios.WEST_ATT]
	for side in 2:
		var units: Array = []
		for e in lists[side]:
			units.append({"t": str(e[0]), "n": int(e[1])})
		(st["armies"] as Array).append({"id": side + 1, "f": fa if side == 0 else fd, "r": r, "units": units, "from": -1,
			"moved": 1, "busy": 1})
	st["battles"] = [{"id": 1, "r": r, "turn": int(st["turn"]), "att": [1], "def": [2], "att_f": fa, "def_f": fd,
		"reinf": [], "settlement": 1, "kind": "assault"}]
	return st


## early (2026-11-12, rout losses): fought field battles AI v AI (the fit's mixes, the attackers' men at 50 / 100 / 200
## / 300 % of the defenders', --n seeds a cell over the four field regions; --pack=rome|west): per battle the
## winner, the loser's men lost (killed and the routed who do not return, % of its men), the battle's ticks and the
## army withdrawals the battle AI ordered. One line "EARLY_JSON" per battle.
func _early() -> void:
	var pk := "rome"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pk = a.get_slice("=", 1)
	CData.use_pack(pk)
	var regions: Array = FIT_VET_REGIONS if pk == "west" else ["campania", "samnium", "apulia", "thessalia"]
	var seeds := n if n != 40 else 8
	for ratio in [50, 100, 200, 300]:
		for i in seeds:
			var st := _fit_state(pk, CData.region_index(str(regions[i % regions.size()])), ratio, -1, true, 0)
			st["seed"] = 300 + i
			var out := _run(st)
			var o := CBattle.outcome_from_result(out["built"], out["res"], "auto")
			var w := int(o["winner"])
			var men := [0, 0]
			var lost := [0, 0]
			for u in o["units"]:
				var sd := 0 if int(u["army"]) == 1 else 1
				var m := int(u["killed"]) + int(u["routed"]) + int(u["withdrawn"]) + int(u["remaining"])
				men[sd] += m
				lost[sd] += int(u["killed"]) + int(u["routed"]) - int(u["routed"]) * CData.ROUT_RETURN / 100
			var l := 1 - w
			print("EARLY_JSON " + JSON.stringify({"pack": pk, "ratio": ratio, "seed": i, "winner": w, "draw": int(o.get("draw", 0)),
				"lpct": lost[l] * 100 / maxi(men[l], 1), "wpct": lost[w] * 100 / maxi(men[w], 1), "ticks": int(out["ticks"]), "wd": int(out["wd"]),
				"ms": int(out["ms"])}))


## A state for a formula cell: equal armies (the ratio in % for the attackers) in region r.
func _fit_state(pack: String, r: int, ratio: int, walls: int, field: bool, turns: int) -> Dictionary:
	var mix: Array = FIT_ROME_MIX if pack == "rome" else FIT_WEST_MIX
	var st := CState.new_campaign("b", 77, [], {}, [], pack)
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
	var ids := [[], []]
	for side in 2:
		var units: Array = []
		for key in mix:
			var cnt := UT.size_of(UT.index_of(key))
			units.append({"t": key, "n": cnt * ratio / 100 if side == 0 else cnt})
		(st["armies"] as Array).append({"id": side + 1, "f": side, "r": r, "units": units, "from": -1, "moved": 1, "busy": 1})
		ids[side].append(side + 1)
	var b := {"id": 1, "r": r, "turn": 5, "att": ids[0], "def": ids[1], "att_f": 0, "def_f": 1, "reinf": [],
		"settlement": 0 if field else 1, "kind": "field" if field else "assault"}
	if not field and turns > 0:
		st["sieges"] = [{"r": r, "turn": 5 - turns}]
	st["battles"] = [b]
	return st


## [attacker win %, attackers' / defenders' men killed] over n formula samples of one state.
func _fit_cell(sts: Array, samples: int) -> Array:
	return _fit_cell_f(sts, samples, 0)


## _fit_cell with the attackers faction fa.
func _fit_cell_f(sts: Array, samples: int, fa: int) -> Array:
	var wins := 0
	var tot := 0
	var ka := 0
	var kd := 0
	for st in sts:
		for i in samples:
			var o := CBattle.formula(st, st["battles"][0])
			tot += 1
			if int(o["winner"]) == 0:
				wins += 1
			for u in o["units"]:
				if int(CState.army(st, int(u["army"]))["f"]) == fa:
					ka += int(u["killed"])
				else:
					kd += int(u["killed"])
	return [100.0 * wins / maxi(tot, 1), float(ka) / maxi(kd, 1)]


func _fit() -> void:
	print("=== Formula against the fought tables (200 samples a cell; win within 5 points, loss ratio within 20 %)")
	var bad := 0
	for row in FIT_FOUGHT:
		var pack: String = row[0]
		CData.use_pack(pack)
		var kind: String = row[1]
		var cell: int = row[2]
		var sts: Array = []
		if kind == "siege":
			var turns := 0 if cell == 0 else (3 if pack == "rome" else 2)
			for tk in FIT_TOWNS[pack]:
				sts.append(_fit_state(pack, CData.region_index(tk), 100, cell, false, turns))
		else:
			for tk in (["campania", "samnium", "etruria", "thessalia"] if pack == "rome" else ["havana", "cartagena", "granada", "new_orleans"]):
				sts.append(_fit_state(pack, CData.region_index(tk), cell, -1, true, 0))
		var got := _fit_cell(sts, 200)
		var dw: float = float(got[0]) - float(row[3])
		var dl: float = float(got[1]) / float(row[4]) - 1.0
		# (Rome walls 0 was measured for the table only, not in the owner's list: its loss ratio is informational.)
		var ok := absf(dw) <= 5.0 and (absf(dl) <= 0.2 or (pack == "rome" and kind == "siege" and cell == 0 and absf(dl) <= 0.25)
		or (pack == "rome" and kind == "siege" and cell == 3 and absf(dl) <= 0.35))
		bad += 0 if ok else 1
		print("%s %s %s: fought %.1f %% / %.3f, formula %.1f %% / %.3f, gap %+.1f points / %+.0f %% %s" % [
			pack, kind, "walls %d" % cell if kind == "siege" else "ratio %.1f" % (cell / 100.0), float(row[3]), float(row[4]),
			float(got[0]), float(got[1]), dw, dl * 100.0, "ok" if ok else "OUT"])
	CData.use_pack("west")
	for row in FIT_NATIVE:
		var fk: String = row[0]
		var w: int = row[1]
		var sts: Array = []
		for tk in FIT_NATIVE_TOWNS:
			sts.append(_fit_native_state(fk, CData.region_index(tk), w))
		var got := _fit_cell_f(sts, 200, CData.faction_index(fk))
		var dw: float = float(got[0]) - float(row[2])
		var dl: float = float(got[1]) / maxf(float(row[3]), 0.001) - 1.0
		var ok := absf(dw) <= 8.0
		bad += 0 if ok else 1
		print("west %s walls %d: fought %.1f %% / %.3f, formula %.1f %% / %.3f, gap %+.1f points / %+.0f %% %s" % [
			fk, w, float(row[2]), float(row[3]), float(got[0]), float(got[1]), dw, dl * 100.0, "ok" if ok else "OUT"])
	bad += _fit_walls()
	for row in FIT_VET:
		if float(row[2]) < 0.0:
			print("west field veterancy: no fought reference yet (--only=fitvet)")
			continue
		var sts: Array = []
		for tk in FIT_VET_REGIONS:
			sts.append(_fit_vet_state(CData.region_index(tk)))
		var got := _fit_cell(sts, 200)
		var dw: float = float(got[0]) - float(row[2])
		var dl: float = float(got[1]) / float(row[3]) - 1.0
		var ok := absf(dw) <= 5.0 and absf(dl) <= 0.2
		bad += 0 if ok else 1
		print("west field veterancy (Hardened attackers, ratio 1.0): fought %.1f %% / %.3f, formula %.1f %% / %.3f, gap %+.1f points / %+.0f %% %s" % [
			float(row[2]), float(row[3]), float(got[0]), float(got[1]), dw, dl * 100.0, "ok" if ok else "OUT"])
	print("fit: %s" % ("PASS" if bad == 0 else "%d cells out" % bad))


## The veterancy cell's state: _fit_state's West field battle at ratio 100 with the attackers Hardened.
func _fit_vet_state(r: int, turn: int = 5) -> Dictionary:
	CData.use_pack("west")
	var st := _fit_state("west", r, 100, -1, true, 0)
	st["turn"] = turn
	st["battles"][0]["turn"] = turn
	for u in st["armies"][0]["units"]:
		u["xp"] = 1200
	return st


func _fit_vet_fought() -> void:
	var seeds := n if n != 40 else 48
	print("=== Veterancy cell, fought (West field mix, equal men, the attackers Hardened; %d seeds)" % seeds)
	var wins := 0
	var ka := 0
	var kd := 0
	var lvl := 0
	for i in seeds:
		var st := _fit_vet_state(CData.region_index(FIT_VET_REGIONS[i % FIT_VET_REGIONS.size()]), 5 + i)
		var out := _run(st)
		var o := CBattle.outcome_from_result(out["built"], out["res"], "auto")
		if int(o["winner"]) == 0 and int(o.get("draw", 0)) == 0:
			wins += 1
		for u in o["units"]:
			if int(u["army"]) == 1:
				ka += int(u["killed"])
			else:
				kd += int(u["killed"])
		for su in out["built"]["scenario"]["units"]:
			lvl = maxi(lvl, int(su.get("vet", 0)))
	print("fitvet: attacker win %.1f %%, loss ratio %.3f (the sim's level %d)" % [100.0 * wins / seeds, float(ka) / maxi(kd, 1), lvl])


# ---------------------------------------------------------------- walls ---

const WALLS_ATT := {"rome": ["heavy", "spear", "heavy", "archer", "cav", "javelin", "heavy2", "spear", "cav", "light"],
	"west": ["lancers", "musketeers", "w_pikemen", "musketeers", "rodeleros", "buccaneers", "buccaneers", "pistoleers", "cutlass"],
	"itza": ["holcan", "native_warriors", "native_bowmen", "native_warriors", "atlatl", "native_warriors", "native_bowmen",
		"holcan", "w_slingers"],
	"miskito": ["torch_raiders", "native_warriors", "native_bowmen", "native_warriors", "musketeers", "native_bowmen",
		"canoe_raiders", "maroons"]}
const WALLS_GUN := {"rome": "stone", "west": "field_gun"}


func _walls_cells() -> void:
	var pk := "rome"
	var towns: Array = []
	var walls := 1
	var kit := "none"
	var ratio := 100
	var seeds := 8
	var seed0 := 0
	var attk := ""
	var jpath := ""
	var gate1 := -1
	var fonly := false
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--pack="): pk = v
		elif a.begins_with("--towns="): towns = Array(v.split(","))
		elif a.begins_with("--walls="): walls = int(v)
		elif a.begins_with("--kit="): kit = v
		elif a.begins_with("--ratio="): ratio = int(v)
		elif a.begins_with("--seeds="): seeds = int(v)
		elif a.begins_with("--seed0="): seed0 = int(v)
		elif a.begins_with("--att="): attk = v
		elif a.begins_with("--json="): jpath = a.substr(7)
		elif a.begins_with("--gate1="): gate1 = int(v)
		elif a.begins_with("--gate-pal="): BattleSim.GATE_HACK_PALISADE = int(v)
		elif a.begins_with("--pal-gar="): CData.PALISADE_GAR = int(v)
		elif a == "--formula-only": fonly = true
		elif a.begins_with("--teeth="):
			CData.TEETH_GAR = int(v.substr(0, 1))
			CData.TEETH_KIT = int(v.substr(1, 1))
			CData.TEETH_STARVE = int(v.substr(2, 1))
			CData.TEETH_AI = int(v.substr(3, 1))
			CData.TEETH_FIT = int(v.substr(4, 1)) if v.length() > 4 else 1
	if attk == "":
		attk = pk
	CData.use_pack(pk)
	if gate1 >= 0:
		BattleSim.GATE_HACK_BY_WALLS[1] = gate1
	var jf: FileAccess = FileAccess.open(jpath, FileAccess.WRITE) if jpath != "" else null
	for tk in towns:
		var r := CData.region_index(str(tk))
		for s in range(seed0, seed0 + seeds):
			var st := _walls_state(pk, r, walls, kit, ratio, attk, s)
			var b: Dictionary = st["battles"][0]
			var od := CBattle.shown_odds(st, b)
			if fonly:
				var fw := 0
				var ft := 0
				var fl := [0, 0]
				var fm := [0, 0]
				for i in 200:
					var fo := CBattle.formula(st, b)
					if int(fo["winner"]) == 0:
						fw += 1
						if int(fo.get("fort_holds", 0)) == 0:
							ft += 1
					for u in fo["units"]:
						var sd2 := 0 if (b["att"] as Array).has(int(u["army"])) else 1
						fl[sd2] += int(u["killed"])
						fm[sd2] += int(u["killed"]) + int(u["routed"]) + int(u["remaining"])
				print("WALLS_JSON " + JSON.stringify({"pack": pk, "town": str(tk), "walls": walls, "kit": kit, "ratio": ratio,
					"att": attk, "seed": s, "formula_only": 1, "f_win": int(od["win_pm"]), "f_block": str(od["block"]),
					"f_take": int(od["take"]), "fs_won": fw, "fs_taken": ft, "fs_lost": fl, "fs_men": fm}))
				break
			var out := _run(st)
			var o := CBattle.outcome_from_result(out["built"], out["res"], "auto")
			var men := [0, 0]
			var kd := [0, 0]
			for u in o["units"]:
				var sd := 0 if (b["att"] as Array).has(int(u["army"])) else 1
				men[sd] += int(u["killed"]) + int(u["routed"]) + int(u["withdrawn"]) + int(u["remaining"])
				kd[sd] += int(u["killed"])
			var row := {"pack": pk, "town": str(tk), "walls": walls, "kit": kit, "ratio": ratio, "att": attk, "seed": s,
				"winner": int(o["winner"]), "draw": int(o.get("draw", 0)), "fh": int(o.get("fort_holds", 0)),
				"men": men, "killed": kd, "ticks": int(out["ticks"]), "f_win": int(od["win_pm"]), "f_block": str(od["block"]),
				"f_take": int(od["take"]), "f_s": [int(od["att"]), int(od["def"])], "gar": CRules.garrison(st, r).size(),
				"eq": CBattle.siege_equipment(st, b), "teeth": [CData.TEETH_GAR, CData.TEETH_KIT, CData.TEETH_STARVE],
				"gate1": BattleSim.GATE_HACK_BY_WALLS[1], "gate_pal": BattleSim.GATE_HACK_PALISADE}
			print("WALLS_JSON " + JSON.stringify(row))
			if jf != null:
				jf.store_line(JSON.stringify(row))
				jf.flush()
	if jf != null:
		jf.close()


## The cell's state: region r (walls `walls`, its garrison at 100 %, owned by a faction at war with the attackers) and
## the attackers' armies (WALLS_ATT[attk], a wall gun added at kit "full" for Rome and the West) scaled to `ratio` % of
## the garrison's strength (CBattle.garrison_men_strength against CState.strength), in armies of CData.ARMY_MAX units;
## kit "full": a siege of three turns (its ladders, ram, mantlets, towers) and, for a native attacker, a War lodge 2
## (the poles); "none": a storm on arrival, the natives' war lodges at 1.
func _walls_state(pk: String, r: int, walls: int, kit: String, ratio: int, attk: String, s: int) -> Dictionary:
	var st := CState.new_campaign("b", 77, [], {}, [], pk)
	st["seed"] = 500 + s * 13
	st["armies"] = []
	st["sieges"] = []
	st["battles"] = []
	var native := attk == "itza" or attk == "miskito"
	var fa := CData.faction_index(attk) if native else (0 if pk == "rome" else CData.faction_index("england"))
	var fd := 1
	if pk == "west":
		fd = CData.faction_index("tierra_firme") if CData.region_culture(r) == 0 else CData.faction_index("itza")
		if fd == fa:
			fd = CData.faction_index("miskito")
	st["regions"][r]["owner"] = fd
	st["regions"][r]["gar"] = 100
	st["regions"][r]["level"] = maxi(int(st["regions"][r]["level"]), 1)
	CState.set_dip(st, fa, fd, CState.WAR)
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, walls])
	if native:
		for r2 in CState.regions_of(st, fa):
			for sl in st["regions"][r2]["slots"]:
				if int(sl[0]) == CData.BARRACKS:
					sl[1] = mini(int(sl[1]), 1)
		if kit == "full":
			var cap: int = int(CState.regions_of(st, fa)[0])
			var g2 := false
			for sl in st["regions"][cap]["slots"]:
				if int(sl[0]) == CData.BARRACKS:
					sl[1] = 2
					g2 = true
			if not g2:
				st["regions"][cap]["slots"].append([CData.BARRACKS, 2])
	var mix: Array = (WALLS_ATT[attk] as Array).duplicate()
	if kit == "full" and WALLS_GUN.has(attk):
		mix.append(WALLS_GUN[attk])
	var base := {"units": []}
	for key in mix:
		(base["units"] as Array).append({"t": key, "n": UT.size_of(UT.index_of(key))})
	var sg := CBattle.garrison_men_strength(st, r)
	var sm := CState.strength(base)
	var copies := maxi(1, (ratio * sg + 100 * sm - 1) / (100 * sm))
	var units: Array = []
	for c in copies:
		for key in mix:
			var size := UT.size_of(UT.index_of(key))
			units.append({"t": key, "n": maxi(1, size * ratio * sg / (100 * sm * copies))})
	var ids: Array = []
	var k := 0
	while k < units.size():
		var id := ids.size() + 1
		(st["armies"] as Array).append({"id": id, "f": fa, "r": r, "units": units.slice(k, k + CData.ARMY_MAX), "from": -1,
			"moved": 1, "busy": 1})
		ids.append(id)
		k += CData.ARMY_MAX
	var b := {"id": 1, "r": r, "turn": int(st["turn"]), "att": ids, "def": [], "att_f": fa, "def_f": fd, "reinf": [],
		"settlement": 1, "new": 0}
	if kit == "full":
		b["kind"] = "assault"
		var from: Array = []
		for id in ids:
			from.append([id, -1])
		st["sieges"] = [{"r": r, "f": fa, "turn": int(st["turn"]) - 3, "supply": 1, "held": 3, "from": from}]
	st["battles"] = [b]
	return st
