extends RefCounted
## Campaign battles <-> the battle sim.
##
## build(): a pending battle as a BattleSim scenario: both sides' armies at
## their current headcounts and tiers, the garrison on the defending side,
## supporting armies from the map edge they come from; past a side's
## BATTLE_SIDE_MAX field units the rest are reserves the sim brings up
## during the battle (field_split; docs/DESIGN.md "Reinforcements"). A battle at a
## settlement (every battle under the current campaign rules) is fought on
## the settlement's own map (sim/mapgen.gd): from its fixed city_seed, level,
## wall level, buildings, the region's terrain kind, ground palette and
## woods, so a city always looks the same at a given stage; the garrison's
## missile troops start on the walls (Scenarios.settlement). A field battle
## (settlement 0) gets the region's terrain and woods with a seed from
## campaign seed + region + turn. The human side (if any) is sim side 0, at
## the bottom.
##
## AI profiles: the scenario carries "ai_skill" / "ai_style" per sim side
## (sim/ai_profile.gd): an AI-commanded side gets its lead faction's battle
## skill and personality (campaign/cai_profile.gd battle_skill / style;
## independents the battle skill setting), a side of the players (or one
## they command) Average / Balanced.
##
## Command seam: "unit_faction" lists the campaign faction of every sim
## unit and "controller" the human faction that commands it in a live
## battle (controllers()): a human faction's units its own (so two humans
## on one side each command their own armies), units of AI factions on a
## side with humans the lowest human of that side friendly to them (else
## the side's lowest human: the sim's battle AI commands whole sides
## only), units on a side without humans -1 (the battle AI). A solo battle
## ignores it: the player commands every unit of the player side.
##
## outcome_from_result(): BattleSim.result() mapped back onto campaign units
## (crules.gd apply_outcome input).
##
## formula(): battles between AI factions only, without the sim: side
## strengths from men x value per man (unit price / size), modified for the
## garrison's walls and the defender's ground; attacker wins with probability
## Sa^k / (Sa^k + Sd^k), k by pack (WIN_EXP; refitted 2026-10-22 to what
## fought AI-vs-AI battles produce, tests/campaign_battles.gd --only=fit);
## losses from the strength ratio. A field
## battle of a siege (sally, relief: settlement 0) counts the garrison on the
## owner's side without its walls and gives nobody the ground.
##
## odds(): the same formula as a prediction for any two groups of armies
## (the view's balance-of-power bar): strengths, the attacker's chance,
## expected losses per side and a band from decisive loss to decisive win.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const UT := preload("res://sim/unit_types.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const CP := preload("res://campaign/cai_profile.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CChars := preload("res://campaign/cchars.gd")
const FM := preload("res://sim/fixed_math.gd")
const CSeaBattle := preload("res://campaign/cseabattle.gd")
const CTown := preload("res://campaign/ctown.gd")
const AP := preload("res://sim/ai_profile.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CWeather := preload("res://campaign/cweather.gd")

const FRONT := 100       # m from the centre line to each side's front
const SECOND_LINE := 45  # m behind the first
const SCREEN := 15       # missile screen ahead of the line
const MAX_LINE := 12     # units in the first line before a second line forms
const EDGE_BAND := 110   # m added on a side of the field where reinforcements arrive
const EDGE_IN := 45      # m from the map edge to an arriving column's front
## Ambush (2026-11-01, is_ambush): the caught army's column of march: files of foot / horse, m between units,
## m of ground at each end, the attackers' line this far from the axis (their front; Scenarios.AMBUSH_OFF is the
## nearest they may be put).
const AMB_FILES_FOOT := 4
const AMB_FILES_CAV := 3
const AMB_GAP := 12
const AMB_END := 120
const LADDER_TURNS := 1  # an assault after a siege of this many turns brings ladders ...
const RAM_TURNS := 2     # ... and of this many a ram
const LADDER_SETS := [2, 3]  # ... sets of ladders after LADDER_TURNS, RAM_TURNS turns
const MANTLET_TURNS := 3    # the second mantlet step (4) after this many turns (2 after RAM_TURNS)
const TOWER_TURNS := [2, 3]  # ... a siege tower after this many turns, two after that many (3 / 4 until 2026-10-09: supplies ran out first) ...
const TOWER_WALLS := 2       # ... against walls of at least this level (BattleSim.EQ_WALLS)
const MANTLETS := [2, 4]     # ... mantlets after RAM_TURNS, MANTLET_TURNS turns (walls any level)
## Native siege (2026-10-29): sets of scaling poles a native assault on walls brings (CData.POLE_FACTIONS while
## the faction holds a CData.POLE_NEEDS building, the War lodge 2): cut on the march, so on arrival too, beside
## the ladders and the ram a siege builds.
const POLE_SETS := 2
## The walls term of the formula (docs/CAMPAIGN.md "The formula"): the whole
## defending side of a settlement battle (garrison and the armies inside)
## counts this % by wall level (rows) and the attackers' kit (columns: 0 an
## assault on arrival, artillery only; 1 ladders / a ram, one or two siege
## turns; 2 the full kit of three turns or more). A prediction of the sim,
## not a bonus. Refitted 2026-10-22 (the sieges changed: balance pass T, the
## plan maps, forts with an inside, the open-town AI, Rome walls 1-2), per
## pack, to the equal-force fought rows (tools/balance west_walls /
## rome_walls, 16 seeds a town) through the ground bonus and WIN_EXP:
## attacker won West walls 0 / 1 / 2 (16 Spanish towns, ladders + ram =
## kit 1) 52.7 / 39.8 / 33.6 %, Rome walls 1 / 2 / 3 (six plan towns, the
## full kit = kit 2) 58.3 / 34.4 / 25.0 % and, measured the same way, Rome
## walls 0 43.8 %. Below 100 where the sim's defenders do worse than the ground
## bonus alone gives them (open towns, low walls). The columns not measured
## keep the old table's relation to the fitted one (Rome walls 3, kit 0 / 1:
## x 262 / 158 and 178 / 158); West walls 3 is the walls 2 row + 4 as in Rome.
## (2026-11-07, Targeting the works: Rome walls 1 / 2 / 3 refit to the fought 52.1 / 19.8 / 10.4 % (walls take 12-15 %
## of a gate's blow, the attackers with two / three stone batteries; tests/campaign_battles.gd FIT_FOUGHT), walls 3's
## kit 0 / 1 columns scaled with it; were 87 / 96 / [167, 114, 101].)
const WALLS_PCT := [[93, 93, 93], [89, 89, 89], [106, 106, 106], [189, 129, 114]]
const WALLS_PCT_WEST := [[92, 92, 92], [99, 99, 98], [103, 103, 101], [107, 107, 105]]
## The natives against walls (refit 2026-11-05, tests/campaign_battles.gd --only=fit, the native rows): an assault by
## a native army (its lead faction's key here: CData.POLE_FACTIONS) on a ring of walls (any town but a West fort
## town, whose battle is the open town round the fort) counts the defending side's strength this % more, by wall
## level (index 0-3; a standing breach a level lower), on top of WALLS_PCT_WEST. Fitted to the native walls measure
## (tools/balance native_walls_itza / native_walls_miskito: the six walled native towns, walls 1-2, 16 seeds, the
## natives with scaling poles against the West set at about equal price).
const NATIVE_WALLS_PCT := {"itza": [100, 100, 136, 136], "miskito": [100, 127, 126, 126]}
## The strength-ratio curve: the attackers win with Sa^k / (Sa^k + Sd^k),
## k by pack (index 0 Rome, 1 West; was 3 for both). Fought equal-composition
## field battles at strength ratios 0.7 / 0.85 / 1.0 / 1.15 / 1.4 (48 seeds a
## cell, four regions): attacker won Rome 0 / 19 / 44 / 92 / 100 %, West
## 2 / 17 / 33 / 61 / 81 %. The lowest k that keeps the 0.7 / 1.0 / 1.4
## cells within 5 points; the random mixed armies of --only=calib sit between
## this and the old cube (see docs/CAMPAIGN.md "The formula").
const WIN_EXP := [10, 7]
## ... and in a field battle the defenders count this % of their strength
## (the sim's equal armies favour the side that does not march into them;
## the same fought rows): Rome 101, West 110. Settlement battles have the
## ground bonus and the walls instead.
const FIELD_DEF_PCT := [101, 110]
## Men killed (% of a side) in a formula battle: the winner kills' price is
## WIN_KILL_PM per mille of q (loser / winner strength, per mille), the loser
## loses LOSE_KILL less LOSE_KILL_SLOPE per mille of q (+-5 by the RNG). The
## fought battles kill 50-65 % of both sides at equal strength (the winner
## 35 % against a loser with 0.7 of its strength): attackers' losses over
## defenders' losses fitted within 20 % per cell.
const WIN_KILL_PM := 55
const LOSE_KILL := 72
const LOSE_KILL_SLOPE := 12
## Test switch (tests/campaign_test.gd golden campaigns): the formula as it
## was before the fit (the garrison alone +15 % a wall level, fortified 125 %).
static var old_walls := false
const DEFAULT_TIME_LIMIT := 900  # s: the sim's own battle time limit (settings "time_limit")
const WIN_ROUT := 5      # formula: % routed on the winning side ...
const LOSE_ROUT := 20    # ... and on the losing side
## An assault with no way through stone walls (capture_block "walls"; 2026-11-05): the formula's repulse, % of the
## attackers / the defenders killed, none routed (the sim's attackers stand under the walls' shot till the time limit).
const NO_WAY_KILL_ATT := 12
const NO_WAY_KILL_DEF := 2


## Seeds for region r's battle on turn t (battle and terrain).
static func battle_seed(st: Dictionary, r: int, salt: int = 0) -> int:
	var h := int(st["seed"]) * 1000003 + r * 7919 + int(st["turn"]) * 104729 + salt * 15485863
	h = (h ^ (h >> 13)) * 0x5bd1e995
	return (h ^ (h >> 15)) & 0x7FFFFFFF


## Scenario for pending battle b. human_f: faction whose side is sim side 0
## and player-controlled (-1: both sides AI, auto-resolve).
static func build(st: Dictionary, b: Dictionary, human_f: int = -1, scale_pct: int = 100) -> Dictionary:
	if b.has("sea"):
		return CSeaBattle.build(st, b, human_f)  # (N3a) a sea battle: sim/sea_sim.gd
	var res := _build0(st, b, human_f, scale_pct)
	# The region's index, for the view's water palette (game/water_look.gd): BattleSim.setup reads no such key and
	# nothing hashes it (the co-op scenario hash covers the whole dictionary, which both peers build alike).
	res["scenario"]["region"] = int(b["r"])
	var wx := CWeather.of(b)
	if wx != "":
		res["scenario"]["weather"] = wx  # (the pending battle's weather: sim/wx.gd's rules, the look)
	# Heroes and agents: the fit characters of the armies in the battle go in
	# as the scenario's "chars" (per sim side [{key, name}]); "char_ids" says
	# which campaign character each of a side's entries is (outcome_from_result).
	var cl := chars_for(st, CRules.battle_armies(st, b), res["sim_side"])
	if not cl.is_empty():
		res["scenario"]["chars"] = cl["scn"]
		res["char_ids"] = cl["ids"]
	return res


## The characters of campaign sides `arm` ([attacker armies, defender armies])
## for sim sides sim_side: {scn: [[{key, name}] per sim side], ids: [[char id]
## per sim side]}, {} when there are none.
static func chars_for(st: Dictionary, arm: Array, sim_side: Array) -> Dictionary:
	var scn: Array = [[], []]
	var ids: Array = [[], []]
	var any := false
	for cs in 2:
		var ss: int = sim_side[cs]
		for c in CChars.side_list(st, arm[cs]):
			(scn[ss] as Array).append({"key": str(c["kind"]), "name": str(c["name"])})
			(ids[ss] as Array).append(int(c["id"]))
			any = true
	return {"scn": scn, "ids": ids} if any else {}


static func _build0(st: Dictionary, b: Dictionary, human_f: int = -1, scale_pct: int = 100) -> Dictionary:
	var r := int(b["r"])
	var arm := CRules.battle_armies(st, b)
	# Version 5 interceptions ("field"): armies only, the garrison stays in.
	var gar := CRules.garrison(st, r) if str(b.get("kind", "")) != "field" else []
	# Campaign side (0 attackers, 1 defenders) -> sim side.
	var def_on_0 := human_f >= 0 and _side_has(st, arm[1], int(b["def_f"]), human_f)
	var sim_side := [1, 0] if def_on_0 else [0, 1]
	var entries := [[], []]  # per campaign side: {army, unit, t, n, f}
	# Reinforcements (docs/DESIGN.md "Reinforcements"): past a side's
	# BATTLE_SIDE_MAX field units, the rest wait as reserves (in join order).
	var split := field_split(st, b, arm)
	var reserves := [[], []]
	for s in 2:
		var fk: Dictionary = split[s]["field"]
		for a in arm[s]:
			for k in CState.unit_count(a):
				if fk.has("%d:%d" % [int(a["id"]), k]):
					entries[s].append(_entry(a, k))
		for q in split[s]["queue"]:
			var ra := CState.army(st, int(q[0]))
			var re := _entry(ra, int(q[1]))
			re["reserve"] = 1
			re["label"] = "%s army" % str(CData.FACTIONS[int(ra["f"])]["adj"])
			reserves[s].append(re)
	for k in gar.size():
		var g: Dictionary = gar[k]
		if int(g["n"]) > 0:
			entries[1].append({"army": -1, "unit": k, "t": str(g["t"]), "n": int(g["n"]), "f": int(b["def_f"])})
	if int(b.get("settlement", 1)) != 0:
		return _build_settlement(st, b, human_f, scale_pct, entries, sim_side, gar, reserves)
	# Version 5: reinforcements arrive from the map edge facing the region
	# they come from (b["edge"]: compass sectors), turned so the lead
	# attacker's approach is the attackers' own edge.
	var edges := _edge_groups(b, entries)
	var layouts := [_layout(entries[0]), _layout(entries[1])]
	# An ambush (is_ambush): the defenders as a column of march along the axis, the attackers on its sides.
	var amb := is_ambush(st, b)
	var col := {}
	var att_lays: Array = []
	var att_north := false
	if amb:
		col = _column(entries[1])
		col["west"] = _column_west(st, b)
		var app := _approach(b)
		att_north = app == 7 or app == 0 or app == 1
		var halves: Array = [entries[0]]
		if app == 2 or app == 6:
			halves = _split_halves(entries[0])
		var wmax := 0
		var lmax := 1
		for h in halves:
			var lh := _layout(h)
			att_lays.append(lh)
			wmax = maxi(wmax, int(lh["width"]))
			lmax = maxi(lmax, int(lh["lines"]))
		layouts[0] = {"placed": [], "width": wmax, "lines": lmax}
		layouts[1] = {"placed": [], "width": int(col["len"]) - 80, "lines": 1}
	var width := 560
	for s in 2:
		width = maxi(width, int(layouts[s]["width"]) + 160)
	var two_lines := int(layouts[0]["lines"]) > 1 or int(layouts[1]["lines"]) > 1
	var height := 640 if two_lines else 560
	var side_edges := false
	var end_edges := false
	for g in edges:
		var ed := int(g["edge"])
		if ed == 1 or ed == 3:
			side_edges = true
		else:
			end_edges = true
		width = maxi(width, int(g["lay"]["width"]) + 160)
	# Reserves wait at their army's edge (its b["edge"] sector; else their
	# side's own end), laid out as a group per edge.
	var rgroups := _reserve_groups(b, reserves)
	for g in rgroups:
		var ed2 := int(g["edge"])
		if ed2 == 1 or ed2 == 3:
			side_edges = true
		width = maxi(width, int(g["lay"]["width"]) + 160)
	if side_edges:
		width += 2 * EDGE_BAND
	if end_edges:
		height += 2 * EDGE_BAND
	if not amb:
		width = mini(width, 960 + 2 * EDGE_BAND)
	width -= width % 4
	var units: Array = []
	var map: Array = []
	var ufac: Array = []
	var placed_all: Array = []  # [campaign side, x, y, face, entry, files (optional)]
	if amb:
		_place_ambush(col, att_lays, att_north, width, height, placed_all)
	for cs in 2:
		var ss: int = sim_side[cs]
		for p in layouts[cs]["placed"]:
			var x := width / 2 + int(p["x"])
			var y := height / 2 + FRONT + int(p["back"])
			var face := Scenarios.FACE_UP
			if ss == 1:
				x = width - x
				y = height - y
				face = Scenarios.FACE_DOWN
			placed_all.append([cs, x, y, face, p["e"]])
	for g in edges:
		_place_edge(g, width, height, placed_all)
	var n_before := placed_all.size()
	for g in rgroups:
		_place_edge(g, width, height, placed_all)
	if placed_all.size() > n_before:
		# The sim brings a side's reserves up in unit order: queue order.
		var tail := placed_all.slice(n_before)
		tail.sort_custom(func(p, q): return int(p[4]["q"]) < int(q[4]["q"]))
		placed_all = placed_all.slice(0, n_before)
		placed_all.append_array(tail)
	for pa in placed_all:
		var cs: int = pa[0]
		var ss: int = sim_side[cs]
		var e: Dictionary = pa[4]
		var ty := UT.index_of(str(e["t"]))
		var x: int = pa[1]
		var y: int = pa[2]
		var face: int = pa[3]
		var cnt := int(e["n"])
		if scale_pct != 100:
			cnt = maxi(cnt * scale_pct / 100, mini(cnt, 8))
			if UT.cls(ty) == UT.CLS_ART:
				cnt = int(e["n"])  # engines and crews are not scaled
		var su := Scenarios.unit(ss, ty, cnt, x, y, face, int(pa[5]) if pa.size() > 5 else -1)
		if int(e.get("morale", 100)) != 100:
			su["morale_pct"] = int(e["morale"])  # version 6: caught on a forced march
		_unit_extras(su, e)
		_reserve_extras(su, e)
		units.append(su)
		map.append({"side": cs, "army": int(e["army"]), "unit": int(e["unit"]), "n": int(e["n"]), "sim_n": cnt})
		ufac.append(int(e["f"]))
	# Roads, rivers and hills: a battle on a hill / ridge cell gets that
	# ground (else the region's terrain, as before).
	var kind := int(CData.REGIONS[r]["terrain"])
	if b.has("x"):
		var ov := CGrid.terrain_override(CGrid.at(int(b["x"]), int(b["y"])))
		if ov >= 0:
			kind = ov
	var terrain := {"kind": kind, "seed": battle_seed(st, r, 1),
		"forest": int(CData.REGIONS[r]["forest"]), "ground": int(CData.REGIONS[r]["ground"])}
	var ai: Array = [0, 1] if human_f < 0 else [1]
	var controller := controllers(st, b, map, ufac)
	var prof := _ai_profiles(st, b, sim_side, ai)
	var scn := {"width_m": width, "height_m": height, "ai_sides": ai, "ai_skill": prof[0],
		"ai_style": prof[1], "units": units, "terrain": terrain}
	if prof[2] != [CData.PLAYS_ALL, CData.PLAYS_ALL]:
		scn["ai_plays"] = prof[2]
	if prof[3] != [0, 0]:
		scn["ai_stand"] = prof[3]
	var cross := river_crossing(st, b)
	if cross >= 0:
		# The sim ignores this key for now (the crossing map is the next
		# build): the battle plays as before.
		scn["river"] = {"id": cross, "kind": int(CGrid.crossing(cross)[2]), "seed": crossing_seed(cross),
			"bank": int(sim_side[1])}
	if amb:
		scn["ambush"] = int(sim_side[1])  # the sim side caught on the march (BattleSim._setup_deploy, field_zones)
	_field_works(st, b, arm, scn, sim_side)
	_deployment(st, scn, human_f)
	_time_limit(st, scn)
	return {"scenario": scn,
		"seed": battle_seed(st, r, 2), "map": map, "sim_side": sim_side, "garrison": gar,
		"unit_faction": ufac, "controller": controller, "battle": int(b["id"]), "region": r}


## The human faction commanding each unit in a live battle (see "Command
## seam" above): map[u]["side"] is the unit's campaign side, ufac[u] its
## faction.
static func controllers(st: Dictionary, b: Dictionary, map: Array, ufac: Array) -> Array:
	var facs := CRules.battle_factions(st, b)
	var hum := [[], []]
	for s in 2:
		for f in facs[s]:
			if CState.is_human(st, int(f)):
				hum[s].append(int(f))
		(hum[s] as Array).sort()
	var out: Array = []
	for u in ufac.size():
		var f := int(ufac[u])
		var cs := int(map[u]["side"]) if u < map.size() else -1
		if CState.is_human(st, f):
			out.append(f)
			continue
		var c := -1
		if cs >= 0 and cs <= 1 and not (hum[cs] as Array).is_empty():
			c = int(hum[cs][0])
			for h in hum[cs]:
				if CState.friendly(st, f, int(h)):
					c = int(h)
					break
		out.append(c)
	return out


## Roads, rivers and hills (2026-10-09): the river crossing field battle b
## is fought over, -1 none. The attackers came across it when (1) the
## cheapest way from the lead attacker's cell to the battle cell (the
## defender's), at most 4 steps, takes a crossing's step (the defender holds
## the far bank of the crossing in front of it), or (2) the lead attacker
## stands on one end of a crossing whose other end lies on its approach
## (b["app"], the bearing of the cell it stepped from) farther from the
## defender (its last step was the crossing). Pure: the same on every client.
static func river_crossing(st: Dictionary, b: Dictionary) -> int:
	if int(b.get("settlement", 1)) != 0 or not b.has("x") or (b.get("att", []) as Array).is_empty():
		return -1
	var bc := CGrid.at(int(b["x"]), int(b["y"]))
	var lead := CState.army(st, int(b["att"][0]))
	if bc < 0 or lead.is_empty():
		return -1
	var ac := CState.cell(lead)
	if ac == bc:
		return -1
	var pth := CGrid.find_path(ac, bc, CGrid.m(1000), CGrid.m(1000), PackedByteArray(), PackedInt32Array(), false, 1, CGrid.m2(200))
	if not pth.is_empty() and (pth["path"] as Array).size() <= CGrid.m(4):
		var prev := ac
		for c in pth["path"]:
			var x := CGrid.crossing_at(prev, int(c))
			if x >= 0:
				return x
			prev = int(c)
	var app := int(b.get("app", -1))
	if app >= 0:
		for pr in CGrid.crossings_from(ac):
			var o := int(pr[1])
			if CGrid.sector(bc, o) == app and CGrid.cheb(o, bc) > CGrid.cheb(ac, bc):
				return int(pr[0])
	return -1


## The frozen seed of crossing id's battle map (the crossing alone: the
## same map every time).
static func crossing_seed(id: int) -> int:
	var h := (id + 1) * 0x9E3779B1 + 0x5F356495
	h = (h ^ (h >> 16)) * 0x45D9F3B
	return (h ^ (h >> 16)) & 0x7FFFFFFF


## Field works of a field battle (docs/CAMPAIGN.md "Field works"): each
## side's stakes lines and caltrop fields by its lead faction's best
## Workshop (Scenarios.works_allowance), and a defender standing fortified
## (any of its armies in the fortify stance) gets its camp ("fortified":
## the ditch and palisade on the battle map, matching the formula's
## FORTIFY_DEF_PCT) and the fortified army's own works on top.
static func _field_works(st: Dictionary, b: Dictionary, arm: Array, scn: Dictionary, sim_side: Array) -> void:
	var wk := works_of(st, b, arm)
	var stakes := [0, 0]
	var caltrops := [0, 0]
	for cs in 2:
		stakes[int(sim_side[cs])] = int(wk["w"][cs][0])
		caltrops[int(sim_side[cs])] = int(wk["w"][cs][1])
	if stakes[0] + stakes[1] > 0:
		scn["stakes"] = stakes
	if caltrops[0] + caltrops[1] > 0:
		scn["caltrops"] = caltrops
	if bool(wk["fort"]):
		scn["fortified"] = int(sim_side[1])


## Field works of field battle b per campaign side (0 attackers, 1
## defenders): {"fort": the defenders stand fortified, "w": [[stakes lines,
## caltrop fields] x 2]}; arm: CRules.battle_armies (computed if empty).
static func works_of(st: Dictionary, b: Dictionary, arm: Array = []) -> Dictionary:
	if arm.is_empty():
		arm = CRules.battle_armies(st, b)
	var fort := false
	for a in arm[1]:
		if CState.stance(a) == CData.ST_FORTIFY:
			fort = true
	var w: Array = []
	for cs in 2:
		var f := int(b["att_f"]) if cs == 0 else int(b["def_f"])
		w.append(Scenarios.works_allowance(workshop_level(st, f), fort and cs == 1))
	return {"fort": fort, "w": w}


## Faction f's best Workshop level over its regions (0 none; -1 f: none).
static func workshop_level(st: Dictionary, f: int) -> int:
	if f < 0:
		return 0
	var best := 0
	for r in CState.regions_of(st, f):
		best = maxi(best, CState.building(st, r, CData.WORKSHOP))
	return best


## An ambush (2026-11-01): a field battle (not a settlement's, not a river crossing) whose lead defending army is
## caught on the march: it is on a forced march (ST_FORCED), or it moved into this region this turn ("moved" set
## and "from" a region other than this one; both are cleared at the end of the turn, so they are exact for the
## turn's battles). Pure function of the state.
static func is_ambush(st: Dictionary, b: Dictionary) -> bool:
	if str(b.get("kind", "")) != "field" or int(b.get("settlement", 1)) != 0:
		return false
	var defs: Array = b.get("def", [])
	if defs.is_empty() or river_crossing(st, b) >= 0:
		return false
	var a := CState.army(st, int(defs[0]))
	if a.is_empty():
		return false
	if CState.stance(a) == CData.ST_FORCED:
		return true
	return int(a.get("moved", 0)) != 0 and int(a.get("from", -1)) >= 0 and int(a["from"]) != int(a["r"])


## True when the caught army's column heads west (it came from a region to the east of this one), else east.
static func _column_west(st: Dictionary, b: Dictionary) -> bool:
	var a := CState.army(st, int((b["def"] as Array)[0]))
	var from := int(a.get("from", -1))
	if from < 0 or from == int(a["r"]):
		return false
	var sc := CData.sector(int(a["r"]), from)
	return sc == 1 or sc == 2 or sc == 3


## The defenders as a column of march (van first): a cavalry unit, the skirmishers, the line infantry, the wagons,
## the artillery and the general, the rear guard (the last line unit, the rest of the cavalry). [{e, files, depth}]
## and "len" (m, with the AMB_END ground at each end).
static func _column(entries: Array) -> Dictionary:
	var cav: Array = []
	var skir: Array = []
	var line: Array = []
	var train: Array = []
	for e in entries:
		var ty := UT.index_of(str(e["t"]))
		if UT.stat(ty, "wagon") >= 0 or UT.stat(ty, "cmd_r") > 0 or UT.cls(ty) == UT.CLS_ART:
			train.append(e)
		elif UT.cls(ty) == UT.CLS_CAV:
			cav.append(e)
		elif UT.cls(ty) == UT.CLS_MISSILE:
			skir.append(e)
		else:
			line.append(e)
	var order: Array = []
	var van_n := (cav.size() + 1) / 2
	for k in van_n:
		order.append(cav[k])
	order.append_array(skir)
	var rear: Array = []
	if line.size() > 1:
		rear.append(line.pop_back())
	order.append_array(line)
	order.append_array(train)
	order.append_array(rear)
	for k in range(van_n, cav.size()):
		order.append(cav[k])
	var out: Array = []
	var total := 0
	for e in order:
		var ty := UT.index_of(str(e["t"]))
		var n := int(e["n"])
		var files := Scenarios.unit(0, ty, n, 0, 0, 0)["files"] as int
		if UT.stat(ty, "wagon") < 0 and UT.stat(ty, "cmd_r") <= 0 and UT.cls(ty) != UT.CLS_ART:
			files = AMB_FILES_CAV if UT.cls(ty) == UT.CLS_CAV else AMB_FILES_FOOT
		files = clampi(files, 1, maxi(n, 1))
		var depth := (n + files - 1) / files * UT.stat(ty, "rank_sp") / 1024 + 1
		out.append({"e": e, "files": files, "depth": depth})
		total += depth + AMB_GAP
	return {"units": out, "len": maxi(total - AMB_GAP, 0) + 2 * AMB_END}


## Entries split into two lines for an ambush from the east or west: the cavalry and skirmishers all in the second
## (south) line, the rest alternately by half in index order (first half north, second half south).
static func _split_halves(entries: Array) -> Array:
	var body: Array = []
	var far: Array = []
	for e in entries:
		var c := UT.cls(UT.index_of(str(e["t"])))
		if c == UT.CLS_CAV or c == UT.CLS_MISSILE:
			far.append(e)
		else:
			body.append(e)
	var north: Array = []
	var south: Array = far.duplicate()
	for k in body.size():
		if k < (body.size() + 1) / 2:
			north.append(body[k])
		else:
			south.append(body[k])
	return [north, south]


## Place an ambush: the column along y = height / 2 (campaign side 1), the attackers' lines 100 m off the axis
## facing it (north of the column for a northern approach, else south; two lines, one each side, when att_lays
## has two). Appends [campaign side, x, y, face, entry, files] to placed_all.
static func _place_ambush(col: Dictionary, att_lays: Array, att_north: bool, width: int, height: int,
		placed_all: Array) -> void:
	# Attackers first (the south line first, so the edge groups read the attackers as standing south).
	if att_lays.size() == 2:
		_place_attack_line(att_lays[1], false, width, height, placed_all)
		_place_attack_line(att_lays[0], true, width, height, placed_all)
	else:
		_place_attack_line(att_lays[0], att_north, width, height, placed_all)
	var west: bool = col.get("west", false)
	var half_len := int(col["len"]) / 2
	var cur := width / 2 + half_len - AMB_END if not west else width / 2 - half_len + AMB_END
	for cu in col["units"]:
		var d := int(cu["depth"])
		var x := cur - d / 2 if not west else cur + d / 2
		placed_all.append([1, x, height / 2, Scenarios.FACE_LEFT if west else Scenarios.FACE_RIGHT, cu["e"], int(cu["files"])])
		cur = cur - d - AMB_GAP if not west else cur + d + AMB_GAP


static func _place_attack_line(lay: Dictionary, north: bool, width: int, height: int, placed_all: Array) -> void:
	for p in lay["placed"]:
		var x := width / 2 + int(p["x"])
		var y := height / 2 + FRONT + int(p["back"])
		var face := Scenarios.FACE_UP
		if north:
			x = width - x
			y = height - y
			face = Scenarios.FACE_DOWN
		placed_all.append([0, x, y, face, p["e"]])


## A battle fought by players (human_f >= 0) gets the campaign's deployment
## phase (settings "deploy_time", seconds; absent = none: older campaigns
## and every auto-resolved battle). Field battles get their zones here
## (each side's half, flank arrivals boxed); settlement scenarios carry
## theirs.
static func _deployment(st: Dictionary, scn: Dictionary, human_f: int) -> void:
	var dt := int((st.get("settings", {}) as Dictionary).get("deploy_time", 0))
	if human_f < 0 or dt == 0:  # -1: unlimited (waits for every player's Ready)
		return
	scn["deploy_time"] = dt
	if not scn.has("deploy_zones"):
		scn["deploy_zones"] = Scenarios.field_zones(scn)


## The campaign's battle time limit (settings "time_limit", seconds; absent
## = the sim's 15 minutes: older campaigns hash as before).
static func _time_limit(st: Dictionary, scn: Dictionary) -> void:
	var tl := int((st.get("settings", {}) as Dictionary).get("time_limit", 0))
	if tl > 0 and tl != DEFAULT_TIME_LIMIT:
		scn["time_limit"] = tl


## Turns region r has been besieged for (the current turn less the siege's
## first), -1 if it is not besieged. No state of its own: siege entries
## keep the turn they began (docs/CAMPAIGN.md "Siege equipment").
static func siege_turns(st: Dictionary, r: int) -> int:
	var sg := CState.siege_at(st, r)
	if sg.is_empty():
		return -1
	return maxi(int(st["turn"]) - int(sg["turn"]), 0)


## A battle in which the attackers storm a settlement (2026-11-14, docs/design/campaign_rules.md "A storm on arrival is
## an assault (as built, 2026-11-14)"): a siege's assault (kind "assault") or a storm on arrival (a settlement battle
## with no kind: CRules._assault6, start_battle). Every wall rule reads this: siege_equipment (the poles on arrival),
## capture_block (the fort and the stone walls) and so the formula, the shown odds and the sim's setup. Sallies,
## reliefs, field and sea battles are not.
static func stormed(b: Dictionary) -> bool:
	if b.has("sea") or int(b.get("settlement", 1)) == 0:
		return false
	var k := str(b.get("kind", ""))
	return k == "assault" or k == ""


## The attackers' siege equipment for battle b (Scenarios.settlement
## "equip"): an assault after a siege of a full turn or more brings two
## sets of ladders, of two turns or more three, a ram and two mantlets (four
## after three turns), and against walls 2-3 of three turns or more a siege
## tower, of three two; a storm on arrival nothing but the armies' own
## artillery and the natives' scaling poles (poles_of); any other battle
## nothing.
static func siege_equipment(st: Dictionary, b: Dictionary) -> Dictionary:
	if not stormed(b):
		return {}
	var np := poles_of(st, int(b.get("att_f", -1)), int(b["r"]))
	var sg := CState.siege_at(st, int(b["r"]))
	if sg.is_empty() or str(b.get("kind", "")) == "":
		return {"poles": np} if np > 0 else {}
	var n := maxi(int(b.get("turn", st["turn"])) - int(sg["turn"]), 0)
	var out := {}
	if np > 0:
		out["poles"] = np
	if n >= LADDER_TURNS:
		out["ladders"] = int(LADDER_SETS[1 if n >= RAM_TURNS else 0])
	if n >= RAM_TURNS:
		out["ram"] = 1
		out["mantlets"] = int(MANTLETS[1 if n >= MANTLET_TURNS else 0])
	var nt := towers_after(n)
	if nt > 0 and CState.walls(st, int(b["r"])) >= TOWER_WALLS:
		out["towers"] = nt
	return out


## Sets of scaling poles faction f's assault on region r brings (native siege): POLE_SETS for a faction of
## CData.POLE_FACTIONS holding a CData.POLE_NEEDS building (the War lodge 2) in any region, against walls; else 0.
static func poles_of(st: Dictionary, f: int, r: int) -> int:
	if f < 0 or CData.POLE_FACTIONS.is_empty() or CState.walls(st, r) <= 0:
		return 0
	if not CData.POLE_FACTIONS.has(str(CData.FACTIONS[f]["key"])):
		return 0
	var c := int(CData.POLE_NEEDS[0])
	var lv := int(CData.POLE_NEEDS[1])
	for r2 in CState.regions_of(st, f):
		if CState.building(st, r2, c) >= lv:
			return POLE_SETS
	return 0


## Siege towers an assault after a siege of n turns brings (walls 2-3).
static func towers_after(n: int) -> int:
	var nt := 0
	for t in TOWER_TURNS:
		if n >= int(t):
			nt += 1
	return nt


## One line for the siege panel on what an assault on besieged region r
## brings this turn and when more comes ("" for an open town or no siege).
static func equipment_text(st: Dictionary, r: int) -> String:
	var t := _equipment_text(st, r)
	if t != "":
		var np := poles_of(st, int(CState.siege_at(st, r).get("f", -1)), r)
		if np > 0:
			t += " Scaling poles: %d sets (from the war lodge)." % np
	return t


static func _equipment_text(st: Dictionary, r: int) -> String:
	var n := siege_turns(st, r)
	if n < 0 or CState.walls(st, r) <= 0:
		return ""
	if CState.walls(st, r) >= TOWER_WALLS and n >= int(TOWER_TURNS[0]):
		var nt := towers_after(n)
		var more := "" if nt >= TOWER_TURNS.size() else "; a second next turn"
		return "Siege equipment: %d sets of ladders, a ram, %d mantlets and %s%s." % [int(LADDER_SETS[1]),
			int(MANTLETS[1 if n >= MANTLET_TURNS else 0]), "a siege tower" if nt == 1 else "%d siege towers" % nt, more]
	if n >= RAM_TURNS:
		var nm := int(MANTLETS[1 if n >= MANTLET_TURNS else 0])
		if CState.walls(st, r) >= TOWER_WALLS:
			var dt := int(TOWER_TURNS[0]) - n
			return "Siege equipment: %d sets of ladders, a ram and %d mantlets; a siege tower %s." % [int(LADDER_SETS[1]),
				nm, "next turn" if dt == 1 else "in %d turns" % dt]
		return "Siege equipment: %d sets of ladders, a ram and %d mantlets%s." % [int(LADDER_SETS[1]), nm,
			"; %d mantlets next turn" % int(MANTLETS[1]) if n + 1 == MANTLET_TURNS else ""]
	if n >= LADDER_TURNS:
		return "Siege equipment: %d sets of ladders; a ram and %d mantlets next turn." % [int(LADDER_SETS[0]), int(MANTLETS[0])]
	return "Siege equipment: none yet (artillery only); ladders next turn, a ram and mantlets in %d turns." % RAM_TURNS


## [ai_skill per sim side, ai_style per sim side, ai_plays per sim side, ai_stand per sim side] for
## battle b: an AI side its lead faction's (attacker / defender; its plays
## CData.plays_of), the players' sides Average / Balanced / every play (the
## key is left out of the scenario when every side has every play); ai_stand
## 1 for an AI side whose faction's campaign knob NO_RETREAT_STAND is on and
## whose armies fell back once this turn already (half its men or more:
## CRules.no_retreat "fell"; 2026-11-12), else 0 (left out when both 0).
static func _ai_profiles(st: Dictionary, b: Dictionary, sim_side: Array, ai: Array) -> Array:
	var sk := [CP.AVERAGE, CP.AVERAGE]
	var sy := [CP.BALANCED, CP.BALANCED]
	var pl := [CData.PLAYS_ALL, CData.PLAYS_ALL]
	var sd := [0, 0]
	var arm: Array = CRules.battle_armies(st, b)
	for cs in 2:
		var ss := int(sim_side[cs])
		if not ai.has(ss):
			continue
		var f := int(b["att_f"]) if cs == 0 else int(b["def_f"])
		if f >= 0 and CState.is_human(st, f):
			continue
		sk[ss] = CP.battle_skill(st, f)
		sy[ss] = CP.style(st, f)
		pl[ss] = CData.plays_of(f)
		if f >= 0 and CP.of(st, f)[CP.NO_RETREAT_STAND] != 0:
			var men := 0
			var fell := 0
			for a in arm[cs]:
				men += CState.men(a)
				if CRules.fell_this_turn(st, a, b):
					fell += CState.men(a)
			if men > 0 and fell * 2 >= men:
				sd[ss] = 1
	return [sk, sy, pl, sd]


## Reinforcing armies with an edge (b["edge"], version 5) taken out of
## `entries` into groups {side, edge (0 the attackers' end, 1 the
## attackers' left, 2 the defenders' end, 3 the attackers' right, as seen
## by the attackers facing the enemy), corner (-1, 0, 1: along that edge),
## entries, lay}. Sectors relative to the attackers' approach (the sector
## the lead attacker came from; south if unknown): 0 = behind the
## attackers, 4 = behind the defenders, 2 / 6 the attackers' left / right
## flanks (compass clockwise, the attackers facing the enemy), odd =
## corners (put on the nearer end edge, toward that flank: corner -1 left,
## +1 right).
static func _edge_groups(b: Dictionary, entries: Array) -> Array:
	var out: Array = []
	var list: Array = b.get("edge", [])
	if list.is_empty() or int(b.get("settlement", 1)) != 0:
		return out
	var approach := _approach(b)
	var groups := {}
	var order: Array = []
	for pr in list:
		var sc := int(pr[1])
		if sc < 0:
			continue
		var ec := _sector_edge(posmod(sc - approach, 8))
		var edge: int = ec[0]
		var corner: int = ec[1]
		var aid := int(pr[0])
		for cs in 2:
			var keep: Array = []
			var mine: Array = []
			for e in entries[cs]:
				if int(e["army"]) == aid:
					mine.append(e)
				else:
					keep.append(e)
			if mine.is_empty():
				continue
			entries[cs] = keep
			var key := "%d_%d_%d" % [cs, edge, corner]
			if not groups.has(key):
				groups[key] = {"side": cs, "edge": edge, "corner": corner, "entries": []}
				order.append(key)
			(groups[key]["entries"] as Array).append_array(mine)
	for key in order:
		var g: Dictionary = groups[key]
		g["lay"] = _layout(g["entries"])
		out.append(g)
	return out


## The sector the lead attacker of battle b came from (south if unknown).
static func _approach(b: Dictionary) -> int:
	if int(b.get("app", -1)) >= 0:
		return int(b["app"])  # version 6: the lead attacker's bearing
	var r := int(b["r"])
	for pr in b.get("from", []):
		if (b["att"] as Array).has(int(pr[0])) and int(pr[1]) >= 0:
			var sc := CData.sector(r, int(pr[1]))
			if sc >= 0:
				return sc
	return 4  # unknown: attackers from the south


## [edge, corner] (see _edge_groups) of a sector rel relative to the approach.
static func _sector_edge(rel: int) -> Array:
	match rel:
		1:
			return [0, -1]
		2:
			return [1, 0]
		3:
			return [2, -1]
		4:
			return [2, 0]
		5:
			return [2, 1]
		6:
			return [3, 0]
		7:
			return [0, 1]
	return [0, 0]


## Reinforcements (docs/DESIGN.md "Reinforcements"): which units of battle
## b take the field. Per campaign side {field: {"army:unit": 1} for the
## first BATTLE_SIDE_MAX units with men, queue: [[army id, unit], ...] the
## rest (the reserves, in the order they arrive)}, both in join order: the
## side's armies as they joined (b "att" / "def", then "reinf"; any other
## after them in arm order), each army's units in index order. arm:
## CRules.battle_armies (computed if empty).
static func field_split(st: Dictionary, b: Dictionary, arm: Array = []) -> Array:
	if arm.is_empty():
		arm = CRules.battle_armies(st, b)
	var out: Array = []
	for s in 2:
		var ids: Array = []
		for id in (b["att"] if s == 0 else b["def"]):
			ids.append(int(id))
		for id in b.get("reinf", []):
			ids.append(int(id))
		var order: Array = []
		for id in ids:
			for a in arm[s]:
				if int(a["id"]) == id and not order.has(a):
					order.append(a)
		for a in arm[s]:
			if not order.has(a):
				order.append(a)
		var field := {}
		var queue: Array = []
		for a in order:
			for k in CState.unit_count(a):
				if int(a["units"][k]["n"]) <= 0:
					continue
				if field.size() < CData.BATTLE_SIDE_MAX:
					field["%d:%d" % [int(a["id"]), k]] = 1
				else:
					queue.append([int(a["id"]), k])
		out.append({"field": field, "queue": queue})
	return out


## A battle entry for unit k of army a: {army, unit, t, n, f} and its
## extras (forced-march morale, special ammunition, the kinds its wagons
## carry).
static func _entry(a: Dictionary, k: int) -> Dictionary:
	var u: Dictionary = a["units"][k]
	var ent := {"army": int(a["id"]), "unit": k, "t": str(u["t"]), "n": int(u["n"]), "f": int(a["f"])}
	if CState.stance(a) == CData.ST_FORCED:
		ent["morale"] = CData.FORCED_MORALE_PCT
	if u.has("ak"):
		ent["ak"] = str(u["ak"])  # its special ammunition kind
	if u.has("xp") and CState.vet_level(u) > 0:
		ent["vet"] = CState.vet_level(u)  # its veterancy level (the sim's "vet": a unit parameter like the tier)
	if UT.stat(UT.index_of(str(u["t"])), "wagon") >= 0:
		# The special kinds its army's missile troops carry: its wagons carry
		# stock of them (scenario "aks").
		var aks: Array = []
		for u0 in a["units"]:
			var ak0 := str(u0.get("ak", ""))
			if ak0 != "" and not aks.has(ak0):
				aks.append(ak0)
		if not aks.is_empty():
			ent["aks"] = aks
	return ent


## Reserve entries (per campaign side, in queue order) grouped by where they
## wait: their army's b["edge"] sector (as _edge_groups), else their side's
## own end (edge 0 the attackers', 2 the defenders'). Each entry gets "q",
## its place in its side's queue.
static func _reserve_groups(b: Dictionary, reserves: Array) -> Array:
	var out: Array = []
	var approach := _approach(b)
	var sec := {}
	for pr in b.get("edge", []):
		if int(pr[1]) >= 0:
			sec[int(pr[0])] = int(pr[1])
	var groups := {}
	var order: Array = []
	for cs in 2:
		var qi := 0
		for e in reserves[cs]:
			e["q"] = qi
			qi += 1
			var ec: Array = [0, 0] if cs == 0 else [2, 0]
			if sec.has(int(e["army"])):
				ec = _sector_edge(posmod(int(sec[int(e["army"])]) - approach, 8))
			var key := "%d_%d_%d" % [cs, int(ec[0]), int(ec[1])]
			if not groups.has(key):
				groups[key] = {"side": cs, "edge": int(ec[0]), "corner": int(ec[1]), "entries": []}
				order.append(key)
			(groups[key]["entries"] as Array).append(e)
	for key in order:
		var g: Dictionary = groups[key]
		g["lay"] = _layout(g["entries"])
		out.append(g)
	return out


## A reserve entry's scenario unit: marked "reserve" (the sim keeps it off
## the field until it arrives) with its army's name ("label", view only).
static func _reserve_extras(su: Dictionary, e: Dictionary) -> void:
	if int(e.get("reserve", 0)) != 0:
		su["reserve"] = 1
		su["label"] = str(e.get("label", ""))


## Place an edge group on the field (sim coordinates; the attackers' end is
## where sim side sim_side[0] stands): a line facing inwards EDGE_IN m from
## that edge. Appends [campaign side, x, y, face, entry] to placed_all.
static func _place_edge(g: Dictionary, width: int, height: int, placed_all: Array) -> void:
	# Where the attackers stand: find any attacker entry already placed.
	var att_bottom := true
	for pa in placed_all:
		if int(pa[0]) == 0:
			att_bottom = int(pa[2]) > height / 2
			break
	var edge := int(g["edge"])
	var corner := int(g["corner"])
	# Screen edge: 0 bottom, 1 left, 2 top, 3 right.
	var scr := edge
	if att_bottom:
		scr = [0, 1, 2, 3][edge]
	else:
		scr = [2, 3, 0, 1][edge]
	var lay: Dictionary = g["lay"]
	var shift := corner * width / 4 * (1 if att_bottom else -1)
	for p in lay["placed"]:
		var e: Dictionary = p["e"]
		var along := int(p["x"])
		var back := int(p["back"])
		var x := 0
		var y := 0
		var face := Scenarios.FACE_UP
		match scr:
			0:
				x = width / 2 + along + shift
				y = height - EDGE_IN + back
				face = Scenarios.FACE_UP
			2:
				x = width / 2 - along + shift
				y = EDGE_IN - back
				face = Scenarios.FACE_DOWN
			1:
				x = EDGE_IN - back
				y = height / 2 + along
				face = Scenarios.FACE_RIGHT
			3:
				x = width - EDGE_IN + back
				y = height / 2 - along
				face = Scenarios.FACE_LEFT
		x = clampi(x, 12, width - 12)
		y = clampi(y, 12, height - 12)
		placed_all.append([int(g["side"]), x, y, face, e])


## Settlement battle: the city's map, attackers before its main gate, the
## defenders (garrison and armies) inside (Scenarios.settlement).
static func _build_settlement(st: Dictionary, b: Dictionary, human_f: int, scale_pct: int,
		entries: Array, sim_side: Array, gar: Array, reserves: Array = [[], []]) -> Dictionary:
	var r := int(b["r"])
	var lists := [[], []]
	for cs in 2:
		for e in entries[cs]:
			var ty := UT.index_of(str(e["t"]))
			var cnt := int(e["n"])
			if scale_pct != 100 and UT.cls(ty) != UT.CLS_ART:
				cnt = maxi(cnt * scale_pct / 100, mini(cnt, 8))
			lists[cs].append([ty, cnt])
	var rd: Dictionary = CData.REGIONS[r]
	var cseed := CState.city_seed(st, r)
	var city := city_dict(st, r)
	var terr := {"kind": int(rd["terrain"]), "seed": (cseed ^ 0x2545F491) & 0x7FFFFFFF,
		"forest": int(rd["forest"]), "ground": int(rd["ground"])}
	var ai: Array = [0, 1] if human_f < 0 else [1]
	var res := Scenarios.settlement(city, terr, lists[0], lists[1], int(sim_side[1]), ai, siege_equipment(st, b))
	var sunits: Array = res["scenario"]["units"]
	for k in mini(sunits.size(), (res["order"] as Array).size()):
		var o0: Array = res["order"][k]
		_unit_extras(sunits[k], entries[int(o0[0])][int(o0[1])])
	_settlement_reserves(res, reserves, entries, lists, scale_pct)
	var shore := _shore_ships(st, b, sim_side, res["scenario"])
	# The city's tower engines carry the owner's special kind for them (heavy
	# bolts), as a unit of the owner recruited there would.
	var tak := UT.ammo_index(CRules.ammo_for(st, CState.owner(st, r), r, "tower_bolt"))
	if tak >= 0:
		res["scenario"]["tower_ak"] = tak
	if CState.breach(st, r) > 0 and CState.walls(st, r) > 0:
		res["scenario"]["breaches"] = CState.breach(st, r)  # (the walls' breaches not yet mended: BattleSim._preset_breaches)
	var prof := _ai_profiles(st, b, sim_side, ai)
	res["scenario"]["ai_skill"] = prof[0]
	res["scenario"]["ai_style"] = prof[1]
	if prof[2] != [CData.PLAYS_ALL, CData.PLAYS_ALL]:
		res["scenario"]["ai_plays"] = prof[2]
	if prof[3] != [0, 0]:
		res["scenario"]["ai_stand"] = prof[3]
	_deployment(st, res["scenario"], human_f)
	_time_limit(st, res["scenario"])
	var map: Array = []
	var ufac: Array = []
	for o in res["order"]:
		var cs: int = o[0]
		var e: Dictionary = entries[cs][int(o[1])]
		var row := {"side": cs, "army": int(e["army"]), "unit": int(e["unit"]), "n": int(e["n"]),
			"sim_n": int(lists[cs][int(o[1])][1])}
		if (o as Array).size() > 2:
			row["part_of"] = map.size() - 1  # (a West fort's guard: part of the entry's sally company before it)
		map.append(row)
		ufac.append(int(e["f"]))
	var controller := controllers(st, b, map, ufac)
	var out := {"scenario": res["scenario"], "seed": battle_seed(st, r, 2), "map": map, "sim_side": sim_side,
		"garrison": gar, "unit_faction": ufac, "controller": controller, "battle": int(b["id"]), "region": r,
		"owner": int(st["regions"][r]["owner"])}
	if not shore.is_empty():
		out["shore"] = shore
	return out


## (2026-11-05, support the shore) Battle b's supporting ships (CFleet.shore_list) as the scenario's "ships" (each
## with its controller, as an army unit's: controllers()) on their sides; returns the map back to them [[fleet,
## ship index, ship key, campaign side]] in the same order (outcome_from_result), [] none.
static func _shore_ships(st: Dictionary, b: Dictionary, sim_side: Array, scn: Dictionary) -> Array:
	if not b.has("shore"):
		return []
	var ships: Array = []
	var smap: Array = []
	var cm: Array = []
	var cf: Array = []
	for x in CFleet.shore_list(st, b):
		var cs := int(x["cs"])
		ships.append(CFleet.shore_entry(x, int(sim_side[cs])))
		smap.append([int(x["fl"]["id"]), int(x["k"]), str(x["ship"]["t"]), cs])
		cm.append({"side": cs})
		cf.append(int(x["fl"]["f"]))
	if ships.is_empty():
		return []
	var ctl := controllers(st, b, cm, cf)
	for i in ships.size():
		ships[i]["ctl"] = int(ctl[i])
		ships[i]["f"] = int(cf[i])  # (view only: the hull's colours)
	scn["ships"] = ships
	return smap


## Reinforcements of a settlement battle (docs/DESIGN.md "Reinforcements"):
## the attackers' reserves wait at the attackers' map edge (laid out as a
## line behind their army, its rear EDGE_IN m from the edge), the
## defenders' on the plaza (the agora) inside the walls, a few metres apart,
## facing the main gate. Appended after the settlement's own units (each
## side's in queue order), with their entries added to `entries` and `lists`
## and to res "order" as [side, index].
static func _settlement_reserves(res: Dictionary, reserves: Array, entries: Array, lists: Array, scale_pct: int) -> void:
	if reserves[0].is_empty() and reserves[1].is_empty():
		return
	var sc: Dictionary = res["scenario"]
	var lay: Dictionary = res["layout"]
	var w := int(sc["width_m"])
	var h := int(sc["height_m"])
	var c: Dictionary = sc["terrain"]["city"]
	var def_side := int(c["def"])
	var att_side := 1 - def_side
	var sgn := 1 if def_side == 1 else -1
	var units: Array = sc["units"]
	if not reserves[0].is_empty():
		var al := _layout(reserves[0])
		var hw := int(al["width"]) / 2 + 8
		var ax := clampi(int(lay["att_x"]), hw, maxi(w - hw, hw))
		var deep := 0
		for p in al["placed"]:
			deep = maxi(deep, int(p["back"]))
		var placed: Array = (al["placed"] as Array).duplicate()
		placed.sort_custom(func(p, q): return int(p["e"]["q"]) < int(q["e"]["q"]))
		for p in placed:
			var e: Dictionary = p["e"]
			var y := (h - EDGE_IN - deep + int(p["back"])) if def_side == 1 else (EDGE_IN + deep - int(p["back"]))
			_settlement_reserve(units, res, entries, lists, scale_pct, 0, e, att_side,
				clampi(ax + int(p["x"]) * sgn, 12, w - 12), clampi(y, 12, h - 12),
				Scenarios.FACE_UP if def_side == 1 else Scenarios.FACE_DOWN)
	if not reserves[1].is_empty():
		var pl: Array = lay.get("agora", lay["plaza"])
		var mx := int(pl[0])
		var my := int(pl[1])
		var gx := mx
		var gy := my + 40
		for gd in lay.get("gates", []):
			if int(gd.get("cit", 0)) == 0:
				gx = int(gd["x"])  # (the main gate: the first outer one)
				gy = int(gd["y"])
				break
		var face := FM.atan2_a(gy - my, gx - mx)
		for k in reserves[1].size():
			var e2: Dictionary = reserves[1][k]
			var off: int = ((k % 3) - 1) * 14
			_settlement_reserve(units, res, entries, lists, scale_pct, 1, e2, def_side,
				clampi(mx + off, 12, w - 12), clampi(my + ((k / 3) % 2) * 10, 12, h - 12), face)


static func _settlement_reserve(units: Array, res: Dictionary, entries: Array, lists: Array, scale_pct: int,
		cs: int, e: Dictionary, side: int, x: int, y: int, face: int) -> void:
	var ty := UT.index_of(str(e["t"]))
	var cnt := int(e["n"])
	if scale_pct != 100 and UT.cls(ty) != UT.CLS_ART:
		cnt = maxi(cnt * scale_pct / 100, mini(cnt, 8))
	var su := Scenarios.unit(side, ty, cnt, x, y, face)
	if int(e.get("morale", 100)) != 100:
		su["morale_pct"] = int(e["morale"])
	_unit_extras(su, e)
	_reserve_extras(su, e)
	units.append(su)
	(res["order"] as Array).append([cs, (entries[cs] as Array).size()])
	(entries[cs] as Array).append(e)
	(lists[cs] as Array).append([ty, cnt])


## Scenario unit su from campaign entry e: its special ammunition kind
## (scenario "ak", a UnitTypes.AMMO row).
static func _unit_extras(su: Dictionary, e: Dictionary) -> void:
	if int(e.get("vet", 0)) > 0:
		su["vet"] = int(e["vet"])
	if e.has("ak"):
		var k := UT.ammo_index(str(e["ak"]))
		if k >= 0:
			su["ak"] = k
	if e.has("aks"):
		var ks: Array = []
		for a in e["aks"]:
			var k2 := UT.ammo_index(str(a))
			if k2 >= 0:
				ks.append(k2)
		su["aks"] = ks


## Settlement r's city dictionary for the battle map (integers only):
## geometry (seed, level, walls, bld, plan = the founder's culture, coast =
## a port) and view-only dressing (founder, owner = the current owner's
## culture, banner = owner faction, bstyle = culture that built each entry
## of bld at its current level, hstyle = culture of the houses that came
## with each settlement level; west = 1 in the West pack: an open town of
## the Caribbean, MapGen.is_west). def (the defending sim side) is set by
## Scenarios.settlement unless given (>= 0).
static func city_dict(st: Dictionary, r: int, def_side: int = -1) -> Dictionary:
	var bld := city_buildings(st, r)
	var bstyle: Array = []
	for c in bld:
		bstyle.append(CState.builder_culture(st, r, int(c), CState.building(st, r, int(c))))
	var hstyle: Array = []
	for lv in 3:
		hstyle.append(CState.builder_culture(st, r, -1, lv) if lv > 0 else CData.region_culture(r))
	var d := {"seed": CState.city_seed(st, r), "level": int(st["regions"][r]["level"]),
		"walls": CState.walls(st, r), "bld": bld, "plan": CData.region_culture(r),
		"coast": 1 if CData.is_port(r) else 0, "founder": CData.region_culture(r),
		"owner": CState.owner_culture(st, r), "banner": CState.owner(st, r), "bstyle": bstyle,
		"hstyle": hstyle}
	if CData.pack == "west":
		d["west"] = 1  # (a West open town on the battle map: MapGen.is_west, phase W)
	# The town on the overworld map is the town fought in (the shared town plan, campaign/ctown.gd): the plan
	# turned into the battle map's frame; sim/mapgen.gd builds the settlement from it.
	var tp := CTown.battle_plan(st, r)
	if not tp.is_empty():
		d["tp"] = tp
	if def_side >= 0:
		d["def"] = def_side
	return d


## "Greek city on a coastal hill, held by Rome" (region panel caption).
static func city_caption(st: Dictionary, r: int) -> String:
	var rd: Dictionary = CData.REGIONS[r]
	# The site comes from the terrain kind and the city seed (MapGen.site_of).
	var txt := MapGen.describe(CData.region_culture(r), int(st["regions"][r]["level"]), int(rd["terrain"]),
		CState.city_seed(st, r), 1 if CData.is_port(r) else 0)
	var o := CState.owner(st, r)
	return txt + (", held by %s" % CData.faction_name(o) if o >= 0 else ", independent")


## Building chains standing in region r (sorted; the city map shows them).
static func city_buildings(st: Dictionary, r: int) -> Array:
	var out: Array = []
	for sl in st["regions"][r]["slots"]:
		if int(sl[1]) > 0:
			out.append(int(sl[0]))
	out.sort()
	return out


## Scenario terrain + city for a preview of settlement r's battle map as it
## stands (the region panel's "View battle map"), defenders at the top.
static func city_preview_terrain(st: Dictionary, r: int) -> Dictionary:
	var rd: Dictionary = CData.REGIONS[r]
	var cseed := CState.city_seed(st, r)
	return {"kind": int(rd["terrain"]), "seed": (cseed ^ 0x2545F491) & 0x7FFFFFFF,
		"forest": int(rd["forest"]), "ground": int(rd["ground"]),
		"city": city_dict(st, r, 1)}


static func _side_has(st: Dictionary, armies: Array, lead: int, f: int) -> bool:
	if lead >= 0 and CState.friendly(st, lead, f):
		return true
	for a in armies:
		if CState.friendly(st, int(a["f"]), f):
			return true
	return false


## Lay out one side's units (side 0 coordinates: x from the centre, "back"
## metres behind the front line). Main line: cavalry on the wings, bolt
## throwers at the line ends, infantry inside with pikes in the centre;
## missile troops 15 m ahead; stone throwers 25 m behind; past MAX_LINE
## units the rest of the infantry forms a second line.
static func _layout(entries: Array) -> Dictionary:
	var inf: Array = []
	var pikes: Array = []
	var cav: Array = []
	var screen: Array = []
	var bolts: Array = []
	var rear: Array = []
	for e in entries:
		var ty := UT.index_of(str(e["t"]))
		if UT.stat(ty, "cmd_r") > 0:
			rear.append(e)  # the general behind the centre
			continue
		match UT.cls(ty):
			UT.CLS_PIKE:
				pikes.append(e)
			UT.CLS_CAV:
				cav.append(e)
			UT.CLS_MISSILE:
				screen.append(e)
			UT.CLS_ART:
				if UT.base_of(ty) == UT.STONE:
					rear.append(e)
				else:
					bolts.append(e)
			_:
				inf.append(e)
	# Infantry: pikes in the middle, the rest split to either side.
	var centre: Array = []
	var left_n := inf.size() / 2
	for k in left_n:
		centre.append(inf[k])
	centre.append_array(pikes)
	for k in range(left_n, inf.size()):
		centre.append(inf[k])
	var room := maxi(MAX_LINE - cav.size() - bolts.size(), 2)
	var second: Array = []
	while centre.size() > room:
		second.append(centre.pop_back())
	var line: Array = []
	for k in (cav.size() + 1) / 2:
		line.append(cav[k])
	for k in (bolts.size() + 1) / 2:
		line.append(bolts[k])
	line.append_array(centre)
	for k in range((bolts.size() + 1) / 2, bolts.size()):
		line.append(bolts[k])
	for k in range((cav.size() + 1) / 2, cav.size()):
		line.append(cav[k])
	var placed: Array = []
	var width := 0
	width = maxi(width, _row(line, 0, 4, placed))
	width = maxi(width, _row(screen, -SCREEN, 6, placed))
	width = maxi(width, _row(second, SECOND_LINE, 6, placed))
	width = maxi(width, _row(rear, SECOND_LINE + 25 if not second.is_empty() else 25, 8, placed))
	return {"placed": placed, "width": width, "lines": 2 if not second.is_empty() else 1}


static func _row(row: Array, back: int, gap: int, placed: Array) -> int:
	if row.is_empty():
		return 0
	var total := -gap
	for e in row:
		total += Scenarios._width_m(UT.index_of(str(e["t"])), int(e["n"])) + gap
	var x := -total / 2
	for e in row:
		var w := Scenarios._width_m(UT.index_of(str(e["t"])), int(e["n"]))
		placed.append({"e": e, "x": x + w / 2, "back": back})
		x += w + gap
	return total


## A result row's "kills_by" ([[type index, n], ...]) as [[type key, n], ...]
## (n scaled by num / den), most first.
static func _kills_by_keys(r: Dictionary, num: int, den: int) -> Array:
	var out: Array = []
	for kb in r.get("kills_by", []):
		var n := int(kb[1]) * num / den
		if n > 0:
			out.append([str(UT.TYPES[int(kb[0])]["key"]), n])
	return out


## Add the kills_by list b into a (same type key: the counts sum), sorted by
## count (most first) then key.
static func _merge_kills_by(a: Array, b: Array) -> Array:
	var out: Array = []
	for src in [a, b]:
		for kb in src:
			var hit := false
			for o in out:
				if o[0] == kb[0]:
					o[1] = int(o[1]) + int(kb[1])
					hit = true
			if not hit:
				out.append([kb[0], int(kb[1])])
	out.sort_custom(func(x, y): return int(x[1]) > int(y[1]) or (int(x[1]) == int(y[1]) and str(x[0]) < str(y[0])))
	return out


## Result row r with the rows of its parts (a West fort's guard) added:
## killed, routed_off, withdrawn, remaining, kills and kills_by summed.
static func _merged_row(r: Dictionary, prs: Array) -> Dictionary:
	var out := r.duplicate(true)
	for p in prs:
		for f in ["killed", "routed_off", "withdrawn", "remaining", "kills"]:
			out[f] = int(out.get(f, 0)) + int(p.get(f, 0))
		var kb: Array = out.get("kills_by", [])
		for e in p.get("kills_by", []):
			var hit := false
			for o in kb:
				if int(o[0]) == int(e[0]):
					o[1] = int(o[1]) + int(e[1])
					hit = true
			if not hit:
				kb.append([int(e[0]), int(e[1])])
		out["kills_by"] = kb
	return out


## BattleSim.result() -> campaign outcome for crules.apply_outcome(). Each
## unit row: army, unit, killed, routed, withdrawn, remaining; a fought
## battle's rows (mode other than "auto") also carry "kills" (enemies its
## men killed) and "kills_by" ([[enemy type key, n], ...], most first),
## which the rules ignore and the battle screen shows.
static func outcome_from_result(built: Dictionary, res: Dictionary, mode: String) -> Dictionary:
	var map: Array = built["map"]
	var sim_side: Array = built["sim_side"]
	var units: Array = []
	var gar: Array = built["garrison"]
	var gar_full := 0
	var gar_back := 0
	for g in gar:
		gar_full += int(g["full"])
	var by_k := {}  # sim unit -> its outcome row (a war dog pack's kills go to its handlers)
	var chars: Array = []
	var char_seen := [0, 0]
	# A West fort's guard (map "part_of"): one entry with its sally company,
	# its men's fates added to that row's.
	var parts := {}
	for r in res["units"]:
		var kp := int(r.get("unit", -1))
		if int(r.get("char", 0)) == 0 and kp >= 0 and kp < map.size() and int(map[kp].get("part_of", -1)) >= 0:
			var km := int(map[kp]["part_of"])
			if not parts.has(km):
				parts[km] = []
			(parts[km] as Array).append(r)
	for r0 in res["units"]:
		var r: Dictionary = r0
		var kr := int(r.get("unit", -1))
		if int(r.get("char", 0)) == 0 and kr >= 0 and kr < map.size():
			if int(map[kr].get("part_of", -1)) >= 0:
				continue
			if parts.has(kr):
				r = _merged_row(r, parts[kr])
		if int(r.get("char", 0)) != 0:
			# A hero or agent (a one-man unit past the army units): the side's
			# n-th row is the side's n-th entry of the scenario's "chars".
			var cs_i := clampi(int(r.get("side", 0)), 0, 1)
			var cids: Array = (built.get("char_ids", [[], []]) as Array)[cs_i]
			if char_seen[cs_i] < cids.size():
				chars.append({"id": int(cids[char_seen[cs_i]]), "alive": int(r.get("alive", 1))})
			char_seen[cs_i] += 1
			continue
		var k := int(r["unit"])
		if k >= map.size():
			var hk := int(r.get("pack_of", -1))
			if mode != "auto" and by_k.has(hk) and (by_k[hk] as Dictionary).has("kills"):
				by_k[hk]["kills"] = int(by_k[hk]["kills"]) + int(r.get("kills", 0))
				by_k[hk]["kills_by"] = _merge_kills_by(by_k[hk].get("kills_by", []), _kills_by_keys(r, 1, 1))
			continue
		var m: Dictionary = map[k]
		var e := {"army": int(m["army"]), "unit": int(m["unit"]), "killed": int(r["killed"]),
			"routed": int(r["routed_off"]), "withdrawn": int(r["withdrawn"]), "remaining": int(r["remaining"])}
		var cn := int(m.get("n", 0))
		var sn := int(m.get("sim_n", cn))
		if sn > 0 and cn != sn:
			# Scaled-down battle (fast auto-resolve): scale the fates back up.
			e["killed"] = int(e["killed"]) * cn / sn
			e["routed"] = int(e["routed"]) * cn / sn
			e["withdrawn"] = int(e["withdrawn"]) * cn / sn
			e["remaining"] = maxi(cn - int(e["killed"]) - int(e["routed"]) - int(e["withdrawn"]), 0)
		if int(r.get("reserve", 0)) != 0:
			e["absent"] = 1  # (a reinforcement that never reached the field: no veterancy for it)
		if mode != "auto":
			# A fought battle: the enemies each unit's men killed (optional
			# key; auto-resolved battles leave it out).
			e["kills"] = int(r.get("kills", 0)) * cn / sn if sn > 0 and cn != sn else int(r.get("kills", 0))
			e["kills_by"] = _kills_by_keys(r, cn if sn > 0 and cn != sn else 1, sn if sn > 0 and cn != sn else 1)
		units.append(e)
		by_k[k] = e
		if int(m["army"]) < 0:
			gar_back += int(e["remaining"]) + int(e["withdrawn"]) + int(e["routed"]) * CData.ROUT_RETURN / 100
	var w := int(res["winner"])
	var winner := 1
	if w == int(sim_side[0]):
		winner = 0
	var out := {"winner": winner, "mode": mode, "units": units,
		"garrison_pct": (gar_back * 100 / gar_full) if gar_full > 0 else 0,
		"sim_winner": w, "ticks": int(res["tick"])}
	if w != int(sim_side[0]) and w != int(sim_side[1]):
		out["draw"] = 1  # mutual destruction or time out
	var fr: Dictionary = res.get("fort", {})
	if int(fr.get("held", 0)) != 0 and winner == 0:
		out["fort_holds"] = 1  # (West slice 2c: the town taken, its fort holding)
	if not chars.is_empty():
		out["chars"] = chars
	# Prisoners each campaign side's army took (its sim side total "prisoners").
	var pris := [0, 0]
	for cs in 2:
		for sd in res.get("sides", []):
			if int(sd.get("side", -1)) == int(sim_side[cs]):
				pris[cs] = int(sd.get("prisoners", 0))
	if pris[0] > 0 or pris[1] > 0:
		out["prisoners"] = pris
	if int(res.get("breaches", 0)) > 0:
		out["breaches"] = int(res["breaches"])  # (wall stretches down at the end: the region's "breach")
	if built.has("shore"):
		_shore_outcome(built, res, out)
	return out


## (2026-11-05) The supporting ships' fates (BattleSim result "ships", each with its scenario index "src") as the
## outcome's "shore" [[fleet, ship index, ship key, crew lost, gun deck hit %, shots, men landed, kills, silenced,
## side]] (CFleet.apply_shore); "shore_none" when the map had no water for them.
static func _shore_outcome(built: Dictionary, res: Dictionary, out: Dictionary) -> void:
	var smap: Array = built["shore"]
	var rows: Array = []
	for r in res.get("ships", []):
		var i := int(r.get("src", -1))
		if i < 0 or i >= smap.size():
			continue
		var m: Array = smap[i]
		rows.append([int(m[0]), int(m[1]), str(m[2]), int(r["killed"]) + int(r["party_killed"]), int(r["hits"]),
			int(r["shots"]), int(r["landed"]), int(r["kills"]) + int(r["party_kills"]), int(r["silenced"]), int(m[3])])
	out["shore"] = rows
	if int(res.get("ships_none", 0)) != 0:
		out["shore_none"] = 1


## Strength of each side of battle b for the formula and the AI:
## [attackers, defenders].
static func side_strengths(st: Dictionary, b: Dictionary) -> Array:
	if b.has("sea"):
		var sd := CSeaBattle.sides(st, b)
		return [CSeaBattle.CFleet._side_power(st, sd[0], false), CSeaBattle.CFleet._side_power(st, sd[1], true)]
	var arm := CRules.battle_armies(st, b)
	var gs := -1 if str(b.get("kind", "")) == "field" else 1  # version 5 field battles: no garrison
	var s := strengths(st, arm[0], arm[1], int(b["r"]), int(b.get("settlement", 1)) != 0, gs, kit_of(st, b))
	if b.has("shore"):
		# (2026-11-05) Ships supporting the shore: their guns and landing parties, at most SHORE_CAP_PCT % of the side.
		var t := CFleet.shore_strength(st, b)
		for k in 2:
			s[k] += mini(int(t[k]), int(s[k]) * CFleet.SHORE_CAP_PCT / 100)
	return s


## The attackers' kit for battle b (a WALLS_PCT column): 0 none (an assault
## on arrival, any battle but an assault), 1 ladders and / or a ram, 2 the
## full kit of a siege of TOWER_TURNS[0] turns or more.
static func kit_of(st: Dictionary, b: Dictionary) -> int:
	var eq := siege_equipment(st, b)
	if eq.is_empty():
		return 0
	return 2 if int(eq.get("mantlets", 0)) >= int(MANTLETS[1]) else 1


## WALLS_PCT for region r's walls against kit k.
static func walls_pct(st: Dictionary, r: int, k: int) -> int:
	var tab: Array = WALLS_PCT_WEST if _pack_ix() == 1 else WALLS_PCT
	var w := clampi(CState.walls(st, r), 0, 3)
	var p := int(tab[w][clampi(k, 0, 2)])
	if CState.breach(st, r) > 0 and w > 0:
		# (Breached walls: a level lower while a breach stands, never more than whole: Rome's fitted walls 1 are
		# under its walls 0.)
		p = mini(p, int(tab[w - 1][clampi(k, 0, 2)]))
	return p


## NATIVE_WALLS_PCT for an assault by faction f on region r's walls (100 for anyone else, an open town or a West
## fort town).
static func native_walls_pct(st: Dictionary, f: int, r: int) -> int:
	if f < 0 or f >= CData.FACTIONS.size():
		return 100
	var key := str(CData.FACTIONS[f]["key"])
	if not NATIVE_WALLS_PCT.has(key):
		return 100
	var w := clampi(CState.walls(st, r), 0, 3)
	if CState.breach(st, r) > 0 and w > 0:
		w -= 1
	if w <= 0 or fort_town(st, r):
		return 100
	return int(NATIVE_WALLS_PCT[key][w])


## The active pack's column in the per-pack constants (0 Rome, 1 West).
static func _pack_ix() -> int:
	return 1 if CData.pack == "west" else 0


## Formula strengths [attackers, defenders] of two groups of armies in
## region r. A settlement battle: the garrison (with its walls) joins the
## defenders, who also get the ground. A field battle: the garrison (without
## walls) joins side gar_side (0, 1, or -1: not there); no ground bonus.
## gar_side -2: 1 for a settlement battle, -1 for a field battle. A
## settlement battle's defending side (garrison and armies) counts
## WALLS_PCT of its strength for the walls against the attackers' kit
## (0: an assault on arrival).
static func strengths(st: Dictionary, attackers: Array, defenders: Array, r: int, settlement: bool,
		gar_side: int = -2, kit: int = 0) -> Array:
	var s := [0, 0]
	for a in attackers:
		s[0] += CState.strength(a) * (100 + CChars.pct(st, a)) / 100 * _stance_pct(a, false) / 100
	for a in defenders:
		s[1] += CState.strength(a) * (100 + CChars.pct(st, a)) / 100 * _stance_pct(a, not settlement) / 100
	var gs := gar_side
	if gs == -2:
		gs = 1 if settlement else -1
	if settlement:
		if old_walls:
			if gs >= 0:
				s[gs] += garrison_men_strength(st, r) * (100 + 15 * CState.walls(st, r)) / 100
			s[1] = s[1] * (100 + ground_bonus(r)) / 100
			return s
		if gs >= 0:
			s[gs] += garrison_men_strength(st, r) * garrison_kit_pct(st, r, kit) / 100
		s[1] = s[1] * (100 + ground_bonus(r)) / 100 * walls_pct(st, r, kit) / 100
		if not attackers.is_empty():
			s[1] = s[1] * native_walls_pct(st, int(attackers[0]["f"]), r) / 100
			s[1] = s[1] * palisade_bare_pct(st, int(attackers[0]["f"]), r, kit) / 100
	elif gs >= 0:
		s[gs] += garrison_men_strength(st, r)
	if not settlement and not old_walls:
		s[1] = s[1] * int(FIELD_DEF_PCT[_pack_ix()]) / 100
	return s


## Version 6 stances in the formula: a fortified army defending in the
## field counts FORTIFY_DEF_PCT %, an army caught on a forced march
## FORCED_DEF_PCT % (stance values 2-4 exist only in version 6 states).
static func _stance_pct(a: Dictionary, field_def: bool) -> int:
	match CState.stance(a):
		CData.ST_FORCED:
			return CData.FORCED_DEF_PCT
		CData.ST_FORTIFY:
			return (125 if old_walls else CData.FORTIFY_DEF_PCT) if field_def else 100
	return 100


## Garrison strength with its walls as an assault after a full siege meets
## them (WALLS_PCT, kit 2; the campaign AI's defence and threat estimates).
static func garrison_strength(st: Dictionary, r: int) -> int:
	if old_walls:
		return garrison_men_strength(st, r) * (100 + 15 * CState.walls(st, r)) / 100
	return garrison_men_strength(st, r) * garrison_kit_pct(st, r, 2) / 100 * walls_pct(st, r, 2) / 100


## (Walls with teeth, C3, 2026-11-15) The garrison alone behind stone walls fights below its price
## against a siege's kit (ladders, ram, tower: kit 1-2): fitted to the walls cells (tests/campaign_battles.gd
## --only=walls, the town's own garrison at 1 : 1): Rome walls 2 with the full kit the sim's attackers won 94 % where
## the formula said 18 %; the West's native stone ring 61 % against 30 %. Armies inside count in full (the equal-army
## rows of the fit are unchanged); a fort town is left to the fort rule; 100 without CData.TEETH_FIT.
const GARRISON_KIT_PCT := [65, 85]  # (Rome, West)


## (Walls with teeth, third pass, C3) A bare storm of a West palisade (kit 0: no ladders, ram or tower) by attackers
## who are not natives (CData.POLE_FACTIONS): their foot hack the timber gate slowly (BattleSim.GATE_HACK_PALISADE),
## so the defenders count this % more. Fitted to the walls cells (Europeans with no kit, the palisade's garrison at
## 1 : 1 and 2 : 1: fought 6 and 100 %); the natives' clubs and axes break it as before (fought 100 % at 2 : 1).
const PALISADE_BARE_PCT := 135


static func palisade_bare_pct(st: Dictionary, f: int, r: int, kit: int) -> int:
	if CData.TEETH_FIT == 0 or kit != 0 or not CRules.palisade(r, CState.walls(st, r)):
		return 100
	if f >= 0 and CData.POLE_FACTIONS.has(str(CData.FACTIONS[f]["key"])):
		return 100
	return PALISADE_BARE_PCT


static func garrison_kit_pct(st: Dictionary, r: int, kit: int) -> int:
	if CData.TEETH_FIT == 0 or kit <= 0 or CState.walls(st, r) < 2 or fort_town(st, r):
		return 100
	return int(GARRISON_KIT_PCT[_pack_ix()])


## Garrison strength in the open (no walls). A pure function of the
## region's owner, level, walls and garrison strength, so it is memoised.
static func garrison_men_strength(st: Dictionary, r: int) -> int:
	var rs: Dictionary = st["regions"][r]
	var key := "%d:%d:%d:%d:%d" % [r, int(rs["owner"]), int(rs["level"]), CState.walls(st, r), int(rs["gar"])]
	if _gar_memo.has(key):
		return int(_gar_memo[key])
	var g := 0
	for u in CRules.garrison(st, r):
		var ty := UT.index_of(str(u["t"]))
		g += int(u["n"]) * UT.price_of(ty) / maxi(UT.size_of(ty), 1)
	if _gar_memo.size() > 20000:
		_gar_memo.clear()
	_gar_memo[key] = g
	return g


static var _gar_memo := {}


## The pack changed (CData.use_pack_script): drop the memo built from it.
static func pack_reset() -> void:
	_gar_memo = {}


## The formula's prediction for attackers against defenders in region r
## (see strengths() for settlement and gar_side): {att, def (strengths),
## share (attackers' % of the total), win (attacker's chance, %), win_pm
## (per mille), att_loss, def_loss (expected % of men lost for good:
## killed, and the routed who do not come back), band 0 decisive loss,
## 1 loss, 2 even, 3 win, 4 decisive win (for the attackers)}.
static func odds(st: Dictionary, attackers: Array, defenders: Array, r: int, settlement: bool,
		gar_side: int = -2) -> Dictionary:
	var s := strengths(st, attackers, defenders, r, settlement, gar_side)
	return odds_of(s[0], s[1])


## odds() for battle b as it stands.
static func battle_odds(st: Dictionary, b: Dictionary) -> Dictionary:
	var s := side_strengths(st, b)
	return odds_of(s[0], s[1])


## The shown odds (as built 2026-11-02, docs/design/campaign_rules.md "The shown odds are the auto-resolve's own"):
## what the view shows for battle b, a pending battle or one a plan would start (preview_battle). A battle with a
## player in it auto-resolves through the battle sim (game/campaign/auto_resolve.gd), which the formula predicts
## (side_strengths with the assault's own kit, WIN_EXP): battle_odds plus
##   "shown": the attackers' chance as a whole %, SHOWN_MIN..SHOWN_MAX: the formula keeps a roll (win_chance tops
##     out at 999 per mille) and the sim can go either way, so never 100 % or 0 %;
##   "no_way" / "block": what keeps the attackers from taking the town whatever the strengths (capture_block's
##     sentence and kind, "" when nothing does). "walls": they cannot get in, the defenders win: "shown" is
##     SHOWN_MIN and the band 0. "fort": the battle can be won ("shown" is its chance) but the fort holds and the
##     town is not taken: "take" (the chance of taking it) is SHOWN_MIN; else "take" is "shown".
## The AI's odds (odds / odds_of, "win") are not changed by this.
const SHOWN_MIN := 1
const SHOWN_MAX := 99


static func shown_odds(st: Dictionary, b: Dictionary) -> Dictionary:
	return with_shown(battle_odds(st, b), capture_block(st, b))


## odds dictionary od (odds / odds_of / battle_odds) with "shown", "take", "no_way" and "block" (shown_odds); a
## field battle the view previews (a sally, a relief, an army in the field) passes no block.
static func with_shown(od: Dictionary, block: Dictionary = {}) -> Dictionary:
	od["shown"] = clampi((int(od["win_pm"]) + 5) / 10, SHOWN_MIN, SHOWN_MAX)
	od["no_way"] = str(block.get("why", ""))
	od["block"] = str(block.get("k", ""))
	if od["block"] == "walls":
		od["shown"] = SHOWN_MIN
		od["band"] = 0
	od["take"] = SHOWN_MIN if od["block"] == "fort" else int(od["shown"])
	return od


## The battle a plan would start: armies `attackers` storming region r this turn (the garrison and `defenders`
## behind the walls, the kit the siege has built by now and the poles the attackers' faction brings), as
## start_siege_battle would store it. Not stored; for shown_odds.
static func preview_battle(st: Dictionary, attackers: Array, defenders: Array, r: int) -> Dictionary:
	var ids := [[], []]
	for side in 2:
		for a in (attackers if side == 0 else defenders):
			ids[side].append(int(a["id"]))
	var fa := -1
	var sg := CState.siege_at(st, r)
	for a in attackers:
		if fa < 0 or (not sg.is_empty() and int(a["f"]) == int(sg["f"])):
			fa = int(a["f"])
	return {"id": -1, "r": r, "turn": int(st["turn"]), "att": ids[0], "def": ids[1], "att_f": fa,
		"def_f": CState.owner(st, r), "reinf": [], "settlement": 1, "kind": "assault"}


## What the battle sim's rules keep the attackers of assault b from taking the town, whatever the strengths
## (shown_odds, and since 2026-11-05 the formula itself, AI against AI: docs/design/campaign_rules.md "The formula
## knows the fort and the walls, and the natives' weights refit"): {} when nothing does, else {"k": "fort" |
## "walls", "why": the sentence the view shows}.
##  - "fort": a West town of the European plan at walls 1-2 (MapGen.is_west: its walls are a fort with an inside,
##    the town round it open) whose attackers would not storm the fort (fort_storm: the battle AI's choice,
##    sim/siege_ai.gd _fort_need: a way in of their own, guns, a ram or batterer, ladders or scaling poles, and the
##    strength edge that kit needs). The battle AI then takes the town and leaves the fort be; a won battle ends
##    with the fort holding (fort_holds): the settlement does not change hands and the siege goes on
##    (CRules.apply_outcome).
##  - "walls": a ring of stone walls (level 2+, any other town; gates foot cannot hack, BattleSim.gate_hackable),
##    no breach standing, no ladders, poles, ram or tower, and no attacking unit that opens a gate on its own
##    (_opens_gate): the attackers cannot get in, and the sim gives the battle at its time limit to the defenders.
static func capture_block(st: Dictionary, b: Dictionary) -> Dictionary:
	if not stormed(b):
		return {}
	var r := int(b["r"])
	var w := CState.walls(st, r)
	if w <= 0:
		return {}
	var eq := siege_equipment(st, b)
	var arm := CRules.battle_armies(st, b)
	var fa := int(b.get("att_f", -1))
	var native := fa >= 0 and CData.POLE_FACTIONS.has(str(CData.FACTIONS[fa]["key"]))
	var poles := "; scaling poles with a War lodge 2" if native and int(eq.get("poles", 0)) == 0 else ""
	if fort_town(st, r):
		var fs := fort_storm(st, b)
		if int(fs["ok"]) != 0:
			return {}
		var city := str(CData.REGIONS[r]["city"])
		if int(fs["need"]) <= 0:
			return {"k": "fort", "why": ("The fort will hold: with no poles, ladders, ram or guns the attackers take the town "
				+ "round it and leave the fort be, so even their victory does not take %s (the siege goes on). Bring poles, a ram "
				+ "or guns (ladders come after a turn of siege, a ram after two%s), or starve it out.") % [city, poles]}
		return {"k": "fort", "why": ("The fort will likely hold: with %s the attackers storm it only at %d %% of %s "
			+ "strength (they have %d %%), else they take the town round it and leave the fort be, so even their victory does "
			+ "not take %s (the siege goes on). Bring more men, poles, a ram or guns, or starve it out.") % [str(fs["kit_text"]),
			int(fs["need"]), "the fort's garrison's" if int(fs["share"]) < 100 else "the defenders'", int(fs["have"]), city]}
	if not walls_shut(st, r, eq, arm[0]):
		return {}
	return {"k": "walls", "why": ("No way through the walls: stone walls, and the attackers have no poles, ladders, ram, siege "
		+ "guns (stone throwers, culverins or heavier; bolt throwers, scorpions and falconets cannot break the gate), grenades "
		+ "or fire to get past them; the defenders win when time runs out. Ladders come after a turn of siege, a ram after two%s.") % poles}


## capture_block's "walls" (and the campaign AI's storm odds, cai.gd _odds_on / _storm_win): region r's walls are a
## stone ring (level 2+, not a West fort town) with no breach standing, and armies `att` with siege equipment `eq`
## (siege_equipment) have no ladders, poles, ram or tower and no unit that opens a gate on its own (_opens_gate).
static func walls_shut(st: Dictionary, r: int, eq: Dictionary, att: Array) -> bool:
	if CState.walls(st, r) < shut_from(st, r) or CState.breach(st, r) > 0 or fort_town(st, r):
		return false
	for k in ["ladders", "poles", "ram", "towers"]:
		if int(eq.get(k, 0)) > 0:
			return false
	for a in att:
		for u in a["units"]:
			if int(u["n"]) > 0 and _opens_gate(u):
				return false
	return true


## The lowest walls level region r's walls are shut at (walls_shut): 2 (stone); with CData.TEETH_KIT 1. The battle
## sim's walls-1 gate (BattleSim.GATE_HACK_BY_WALLS 3) is below gate_hackable's 5, so swords cannot open it: Rome's
## walls 1 wants ladders, poles, a ram, a tower or a gate-breaker (_opens_gate). A West palisade (a walls-1 town that
## is not a fort town: the natives' timber ring) is excepted: its gate (BattleSim.GATE_HACK_PALISADE, city_timber)
## is hacked slowly, so it is stormable bare, at a cost. A fort town never reaches walls_shut (the fort rule).
static func shut_from(st: Dictionary, r: int) -> int:
	if CData.TEETH_KIT == 0:
		return 2
	if CData.pack == "west" and CState.walls(st, r) == 1:
		return 2  # (the palisade)
	return 1


## The battle AI's measure of a side for the fort (sim/siege_ai.gd _fort_choice): men x the row's "cost".
const FORT_STORM_ODDS := 250   # (sim/siege_ai.gd FORT_STORM_ODDS: the slice 2c edge, Easy's for every kit)
const FORT_SHARE_PCT := 35     # the fort's garrison, % of the defenders' men x cost (sim/siege_ai.gd FORT_STORM_PCT: the fort-first garrison)


## Poles and a ram storm the fort (as built 2026-11-05; docs/AI.md 60): whether the battle AI attacking fort town
## assault b storms the fort, as the campaign sees it (sim/siege_ai.gd _fort_need and fort_press, the attackers' own
## knobs: their lead faction's battle skill and style, a player's side Average / Balanced as the auto-resolve fights
## it): {"kit": "guns" | "ram" | "climb" | "" (their best way in: guns of their own; a ram, or a gate batterer or fire
## missiles against a walls-1 fort's timber gate (AP.S_FORT_BATTER); ladders or scaling poles), "kit_text", "need"
## (the edge that kit needs, % of the defenders' men x cost: AP.S_FORT_GUN_PCT / S_FORT_RAM_PCT / S_FORT_POLES_PCT;
## 0 no way in), "have" (the attackers' men x cost in % of the fort's garrison: FORT_SHARE_PCT % of the defenders'
## men x cost, garrison and armies), "ok" 1 when they storm it: a way in and have >= need. The battle AI weighs the
## storm again when the town round the fort falls, against the fort's garrison alone (fort_press), and goes on with it:
## measured (2026-11-05, 16 natives' cells at 8 seeds) every won battle with poles or a ram took the fort, so the
## campaign counts the fort's share. Without AP.S_FORT_PRESS (Easy) the town's fall ends the battle first, so only guns
## at the slice 2c edge of all the defenders count (the rule of 2026-11-02).
static func fort_storm(st: Dictionary, b: Dictionary) -> Dictionary:
	var r := int(b["r"])
	var eq := siege_equipment(st, b)
	var arm := CRules.battle_armies(st, b)
	var fa := int(b.get("att_f", -1))
	var sk := CP.AVERAGE
	var sy := CP.BALANCED
	if fa >= 0 and not CState.is_human(st, fa):
		sk = CP.battle_skill(st, fa)
		sy = CP.style(st, fa)
	var kn := AP.row(sk, sy)
	var guns := false
	var ram := int(eq.get("ram", 0)) > 0
	var climb := int(eq.get("ladders", 0)) > 0 or int(eq.get("poles", 0)) > 0
	var w := CState.walls(st, r)
	for a in arm[0]:
		for u in a["units"]:
			var ty := UT.index_of(str(u["t"]))
			if int(u["n"]) <= 0 or ty < 0:
				continue
			if UT.cls(ty) == UT.CLS_ART and UT.stat(ty, "m_gun") != 0:
				guns = true
			elif kn[AP.S_FORT_BATTER] != 0 and (UT.stat(ty, "batter") > 0 or (w == 1 and _fire_unit(u))):
				ram = true
	var need := 0
	var kit := ""
	var share := FORT_SHARE_PCT
	if kn[AP.S_FORT_PRESS] == 0:
		share = 100
		if guns:
			need = FORT_STORM_ODDS
			kit = "guns"
	else:
		if guns:
			need = kn[AP.S_FORT_GUN_PCT]
			kit = "guns"
		if ram and (need == 0 or kn[AP.S_FORT_RAM_PCT] < need):
			need = kn[AP.S_FORT_RAM_PCT]
			kit = "ram"
		if climb and (need == 0 or kn[AP.S_FORT_POLES_PCT] < need):
			need = kn[AP.S_FORT_POLES_PCT]
			kit = "climb"
	var own := 0
	var dfn := 0
	for a in arm[0]:
		own += _cost_men(a["units"])
	for a in arm[1]:
		dfn += _cost_men(a["units"])
	dfn += _cost_men(CRules.garrison(st, r))
	dfn = dfn * share / 100
	var have := own * 100 / maxi(dfn, 1)
	var texts := {"guns": "guns", "ram": "a ram", "climb": "only poles or ladders", "": ""}
	return {"kit": kit, "kit_text": str(texts[kit]), "need": need, "have": have, "share": share,
		"ok": 1 if need > 0 and own * 100 >= dfn * need else 0}


static func _cost_men(units: Array) -> int:
	var t := 0
	for u in units:
		var ty := UT.index_of(str(u["t"]))
		if ty >= 0:
			t += int(u["n"]) * UT.stat(ty, "cost")
	return t


## Region r's walls are a West fort with an inside (the town round it open): the West pack, walls 1-2, a town of
## the European plan (MapGen.is_west: not a native founder's; the battle map's own test).
static func fort_town(st: Dictionary, r: int) -> bool:
	return MapGen.is_west({"west": 1 if CData.pack == "west" else 0, "walls": CState.walls(st, r),
		"founder": CData.region_culture(r)}) and CState.walls(st, r) >= 1


## Campaign unit u can open a shut stone gate by itself in the sim (capture_block "walls"; walls 2-3, the only ones
## walls_shut tests): wall-breaking artillery (wall_gun: stone throwers, mortars, culverins, fort, heavy, naval and
## ship guns; since 2026-11-14 not bolt throwers, scorpions or falconets, whose bolts and light shot do not bring a
## stone gate down in the battle's time: measured, a West army with only falconets got into a stone ring 0 of 24 times
## at equal strength), a gate batterer, grenades, or a fire missile (its standard kind or the special kind it carries,
## "ak"; fire burns a stone wall's gate too, slower: BattleSim.GATE_FIRE_CHIP).
static func _opens_gate(u: Dictionary) -> bool:
	var ty := UT.index_of(str(u["t"]))
	if ty < 0:
		return false
	if UT.cls(ty) == UT.CLS_ART:
		return wall_gun(ty)
	if UT.stat(ty, "batter") > 0 or UT.stat(ty, "grenades") > 0:
		return true
	var mk := UT.stat(ty, "m_ak")
	if mk >= 0 and mk == UT.ammo_index("grenade"):
		return true
	return _fire_unit(u)


## Unit type ty is wall-breaking artillery (docs/AI.md 75; the campaign AI's siege guns, cai.gd gun_units): artillery,
## not a wagon, doing at least a stone's work to a wall: a lobbing engine (m_kind 2: stone throwers, mortars) or a flat
## gun of m_obj 300 or more (culverins, fort, heavy, naval and ship guns); not bolt throwers, scorpions or falconets.
static func wall_gun(ty: int) -> bool:
	return ty >= 0 and UT.cls(ty) == UT.CLS_ART and UT.stat(ty, "wagon") < 0 \
			and (UT.stat(ty, "m_kind") == 2 or UT.stat(ty, "m_obj") >= 300)


## Campaign unit u shoots fire: its standard missile kind or the special kind it carries ("ak").
static func _fire_unit(u: Dictionary) -> bool:
	var ty := UT.index_of(str(u["t"]))
	if ty < 0:
		return false
	var mk := UT.stat(ty, "m_ak")
	if mk >= 0 and UT.ammo_stat(mk, "fire") > 0:
		return true
	var ak := UT.ammo_index(str(u.get("ak", "")))
	return ak >= 0 and UT.ammo_stat(ak, "fire") > 0


## The text of capture_block for assault b ("" when nothing blocks it).
static func no_way_in(st: Dictionary, b: Dictionary) -> String:
	return str(capture_block(st, b).get("why", ""))


static func odds_of(sa: int, sd: int) -> Dictionary:
	var p := win_chance(sa, sd)
	var q_att_wins := clampi(sd * 1000 / maxi(sa, 1), 0, 3000)
	var q_def_wins := clampi(sa * 1000 / maxi(sd, 1), 0, 3000)
	var att_loss := (p * _win_loss_pm(q_att_wins) + (1000 - p) * _lose_loss_pm(q_def_wins)) / 10000
	var def_loss := (p * _lose_loss_pm(q_att_wins) + (1000 - p) * _win_loss_pm(q_def_wins)) / 10000
	var band := 2
	if p < 150:
		band = 0
	elif p < 400:
		band = 1
	elif p > 850:
		band = 4
	elif p > 600:
		band = 3
	return {"att": sa, "def": sd, "share": sa * 100 / maxi(sa + sd, 1), "win": (p + 5) / 10, "win_pm": p,
		"att_loss": att_loss, "def_loss": def_loss, "band": band}


## Men lost for good by the winner (per mille): killed + the routed who do
## not come back (formula()).
static func _win_loss_pm(q: int) -> int:
	return _win_kill(q) * 10 + WIN_ROUT * (100 - CData.ROUT_RETURN) / 10


static func _lose_loss_pm(q: int) -> int:
	return clampi(_lose_kill(q), 35, 80) * 10 + LOSE_ROUT * (100 - CData.ROUT_RETURN) / 10


## % killed on the winning side at q = loser / winner strength (per mille).
static func _win_kill(q: int) -> int:
	if old_walls:
		return clampi(q * 32 / 1000, 4, 45)
	return clampi(q * WIN_KILL_PM / 1000, 4, 70)


## % killed on the losing side before the clamp to 35-80 and the RNG's +-5.
static func _lose_kill(q: int) -> int:
	if old_walls:
		return 66 - q * 12 / 1000
	return LOSE_KILL - q * LOSE_KILL_SLOPE / 1000


## Defender's % bonus from the region's ground.
static func ground_bonus(r: int) -> int:
	var k := int(CData.REGIONS[r]["terrain"])
	if k == Terrain.K_HILL or k == Terrain.K_RIDGE:
		return 15
	if k == Terrain.K_VALLEY or k == Terrain.K_ROLLING:
		return 10
	return 5


## Attacker's chance to win battle b in per mille (formula model):
## Sa^k / (Sa^k + Sd^k) with k = WIN_EXP of the pack (3 before 2026-10-22),
## from the ratio in per mille so it cannot overflow.
static func win_chance(sa: int, sd: int) -> int:
	if old_walls:
		var a := sa / 20
		var d := sd / 20
		var a3 := a * a * a
		var d3 := d * d * d
		if a3 + d3 <= 0:
			return 500
		return int(1000 * a3 / (a3 + d3))
	if sa <= 0 and sd <= 0:
		return 500
	var x := clampi(sa * 1000 / maxi(sd, 1), 0, 4000)  # Sa / Sd, per mille
	var ak := 1000  # (x / 1000)^k, per mille
	for i in int(WIN_EXP[_pack_ix()]):
		ak = ak * x / 1000
	return 1000 * ak / (ak + 1000)


## Formula outcome for battle b (uses and advances the state's RNG).
static func formula(st: Dictionary, b: Dictionary) -> Dictionary:
	if b.has("sea"):
		return CSeaBattle.formula_outcome()  # (N3a) the fleets' formula, applied by CFleet.apply_sea
	var s := side_strengths(st, b)
	var p := win_chance(s[0], s[1])
	var winner := 0 if CState.rand(st, 1000) < p else 1
	# The sim's hard rules (2026-11-05, capture_block): no way through stone walls, the defenders hold them till the
	# time limit (a repulse: NO_WAY_KILL_ATT / NO_WAY_KILL_DEF % killed); a fort the attackers would not storm holds
	# when they win (fort_holds below). (Same RNG draws either way.)
	var block := "" if old_walls else str(capture_block(st, b).get("k", ""))
	var sw: int = maxi(s[winner], 1)
	var sl: int = s[1 - winner]
	# q = loser / winner strength in per mille.
	var q := clampi(sl * 1000 / sw, 0, 3000)
	var win_kill := _win_kill(q)                               # % killed on the winning side
	var lose_kill := clampi(_lose_kill(q) + CState.rand(st, 11) - 5, 35, 80)
	var rout_w := WIN_ROUT
	var rout_l := LOSE_ROUT
	if block == "walls":
		winner = 1
		win_kill = NO_WAY_KILL_DEF
		lose_kill = NO_WAY_KILL_ATT
		rout_w = 0
		rout_l = 0
	var arm := CRules.battle_armies(st, b)
	var units: Array = []
	for side in 2:
		var kill := win_kill if side == winner else lose_kill
		var rout := rout_w if side == winner else rout_l
		for a in arm[side]:
			for k in CState.unit_count(a):
				var n := int(a["units"][k]["n"])
				var kd := n * kill / 100
				var rt := n * rout / 100
				units.append({"army": int(a["id"]), "unit": k, "killed": kd, "routed": rt,
					"withdrawn": 0, "remaining": n - kd - rt})
	var gar := int(st["regions"][int(b["r"])]["gar"])
	var gpct := 0
	if str(b.get("kind", "")) == "field":
		gpct = gar  # the garrison was not in it
	elif winner == 1:
		gpct = gar * (100 - win_kill) / 100
	elif int(b.get("settlement", 1)) == 0:
		gpct = gar * (100 - lose_kill) / 100  # beaten in the field, back behind the walls
	var out := {"winner": winner, "mode": "formula", "units": units, "garrison_pct": gpct}
	if block == "fort" and winner == 0:
		out["fort_holds"] = 1  # (the town taken, its fort holding: the siege goes on, as the sim's fort_holds)
	if b.has("shore"):
		# (2026-11-05) The supporting ships: every landing party ashore, losing its side's share killed; no guns
		# silenced, no shots counted (the formula fights no battle).
		var rows: Array = []
		for x in CFleet.shore_list(st, b):
			var e := CFleet.shore_entry(x, 0)
			var cs := int(x["cs"])
			var men := int(e["men"])
			rows.append([int(x["fl"]["id"]), int(x["k"]), str(x["ship"]["t"]), men * (win_kill if cs == winner else lose_kill) / 100,
				0, 0, men, 0, 0, cs])
		out["shore"] = rows
	return out


## A battle the player left before it was decided: losses so far stand, the
## player's men still on the field withdraw, and the other side wins (sim
## side 0 is the player's).
static func outcome_forfeit(built: Dictionary, res: Dictionary) -> Dictionary:
	var r2 := res.duplicate(true)
	r2["winner"] = 1
	for u in r2["units"]:
		if int(u["side"]) == 0:
			u["withdrawn"] = int(u["withdrawn"]) + int(u["remaining"])
			u["remaining"] = 0
	var out := outcome_from_result(built, r2, "fought")
	out["forfeit"] = 1
	return out
