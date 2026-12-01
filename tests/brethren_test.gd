extends SceneTree
## The Brethren's rules of 2026-11-16 (docs/design/campaign_rules.md "The Brethren, as built, 2026-11-16"):
##   godot --headless --script res://tests/brethren_test.gd
## Sack or hold is the player's choice (the outcome's "sack", the standing policy, the default: hold when it can), both
## clients reach one state hash, crews refill aboard a docked fleet (own port, patron's port) and not at sea or in a
## neutral / enemy port, France and Spain start at war so the marque pays +50 % against Spanish towns, and the sheet of
## "how the Brethren play" (faction_brief.gd) and the trade hint: due once, numbers from the rules; the AI Brethren
## propose trade agreements (docs/AI.md 92), never to a nation at war with them nor to their war rule's prey.
## Exits 0 on success, 1 on failure.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CRules := preload("res://campaign/crules.gd")
const CSea := preload("res://campaign/csea.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const Brief := preload("res://game/campaign/faction_brief.gd")
const Tips := preload("res://game/campaign/tips.gd")
const CAI := preload("res://campaign/cai.gd")
const CP := preload("res://campaign/cai_profile.gd")

var failures := 0


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _init() -> void:
	CState.new_campaign("pack", 1, [], {}, [], "west")  # (makes the West pack the active data: faction indices follow it)
	var B := CData.faction_index("brethren")
	var st0 := CState.new_campaign("brethren", 56954, [B], {}, [], "west")
	var FR := CData.faction_index("france")
	var SP := CData.faction_index("new_spain")
	_start(st0, B, FR, SP)
	_sack_hold(st0, B)
	_refill(st0, B)
	_brief(st0, B, FR)
	_sack_free(st0, B, FR)
	_haven(st0, B, FR)
	_ai_trade(B)
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func _start(st: Dictionary, B: int, FR: int, SP: int) -> void:
	print("start: France and Spain at war")
	_check(CState.dip(st, FR, SP) == CState.WAR, "France and Spain are at war on turn 1")
	_check(CSea.plunder_pct(st, B, SP) == 100 + CSea.k("MARQUE_BONUS_PCT", 50), "the French marque pays +50 %% against Spain (%d)" % CSea.plunder_pct(st, B, SP))
	_check(CSea.plunder_pct(st, B, CData.faction_index("england")) == 100, "no bonus against England (not France's enemy)")


## A won assault by the human Brethren's army (id: its faction's index * 100000 + 1) on region r (made a battle in a copy of st): [state, battle id, outcome].
func _won(st: Dictionary, B: int, r: int) -> Array:
	var s := CState.copy(st)
	var a := CState.army(s, CData.faction_index("brethren") * 100000 + 1)
	CState.place(a, CState.ring_cell(r, 0))
	var o := CState.owner(s, r)
	if o >= 0 and CState.dip(s, B, o) != CState.WAR:
		CRules.declare_war(s, B, o, "")
	var b := CRules.start_battle(s, r, a)
	s["phase"] = "battles"
	var oc: Dictionary = {}
	for i in 40:
		var t := CState.copy(s)
		var c := CBattle.formula(t, CState.battle(t, int(b["id"])))
		if int(c["winner"]) == 0 and int(c.get("fort_holds", 0)) == 0:
			oc = c
			break
		s["rng"] = int(s.get("rng", 0)) + 1 if s.has("rng") else 0
	return [s, int(b["id"]), oc]


func _sack_hold(st0: Dictionary, B: int) -> void:
	print("sack or hold")
	var r := CData.region_index("santiago_caballeros")
	var w := _won(st0, B, r)
	var s: Dictionary = w[0]
	var bid: int = w[1]
	var oc: Dictionary = w[2]
	_check(not oc.is_empty(), "a won assault on Cibao (region %d) found" % r)
	if oc.is_empty():
		return
	var bt := CState.battle(s, bid)
	var due := CSea.sack_choice(s, bt, oc, B)
	_check(not due.is_empty() and int(due["r"]) == r, "the human Brethren are asked after winning the port")
	_check(int(due.get("gold", 0)) == (int(CSea._rules()._base_income(s, r)) * (CSea.k("SACK_TURNS_FREE", 8) if CState.owner(s, r) < 0 else CSea.k("SACK_TURNS", 3))) * CSea.plunder_pct(s, B, CState.owner(s, r)) / 100,
		"the question shows the sack's gold now (%s)" % str(due.get("gold")))
	_check(int(due.get("income", 0)) == int(CSea._rules()._base_income(s, r)) * CSea.k("PIRATE_LAND_PCT", 75) / 100, "and what holding pays a turn (%s)" % str(due.get("income")))
	var g0 := int(s["factions"][B]["treasury"])
	# Sack
	var oc1 := oc.duplicate()
	oc1["sack"] = 1
	var s1 := CTurn.apply_battle(s, bid, oc1)
	_check(CState.owner(s1, r) == CState.owner(s, r) and CState.owner(s1, r) != B, "choice Sack: the town stays its owner's (%d)" % CState.owner(s1, r))
	_check(int(s1["factions"][B]["treasury"]) - g0 == int(due["gold"]), "choice Sack: the gold is paid (%d)" % (int(s1["factions"][B]["treasury"]) - g0))
	# Hold
	var oc2 := oc.duplicate()
	oc2["sack"] = 2
	var s2 := CTurn.apply_battle(s, bid, oc2)
	_check(CState.owner(s2, r) == B, "choice Hold: the town is theirs")
	_check(int(s2["factions"][B]["treasury"]) == g0, "choice Hold: no lump of gold")
	var inc_before := int(CRules.income(s2, B)["total"])
	var s2b := CState.copy(s2)
	_check(int(CRules.income(s2b, B)["total"]) >= inc_before and CState.regions_of(s2, B).has(r), "choice Hold: its income is in the realm's (%d a turn)" % inc_before)
	var s2n := CTurn.resolve_turn(s2, [CTurn.submission(s2, B, [])])
	_check(int(s2n["factions"][B]["income"]) >= int(due["income"]), "choice Hold: the town pays income next turn (realm income %d, the town %d)" % [int(s2n["factions"][B]["income"]), int(due["income"])])
	# Default (no answer)
	var s3 := CTurn.apply_battle(s, bid, oc)
	_check(CState.owner(s3, r) == B, "no choice (auto-resolve, a timed-out turn): hold, as holding is legal")
	# Standing policy
	var s4 := CState.copy(s)
	s4["factions"][B]["sack_pol"] = 1
	_check(CSea.sack_choice(s4, CState.battle(s4, bid), oc, B).is_empty(), "a standing policy of Sack asks nothing")
	var s4a := CTurn.apply_battle(s4, bid, oc)
	_check(CState.owner(s4a, r) != B, "standing policy Sack and no answer: sacked")
	# Legal: a patron's port cannot be held
	_check(CSea.can_hold(s, r, B), "holding Cibao is legal")
	var fr_r := CData.region_index("leogane")
	_check(fr_r >= 0 and not CSea.can_hold(s, fr_r, B), "holding the patron's own port is not legal (then it is a sack)")
	# AI keeps auto: 2 regions -> sacks, as before
	var ai := CState.new_campaign("ai", 56954, [CData.faction_index("france")], {}, [], "west")
	_check(CSea.sacks(ai, r, B), "the AI Brethren keep the auto policy (2 regions: sack)")
	# Same inputs, same hash (two clients; the outcome through JSON as the upload does)
	var oc2j: Dictionary = CState.normalise(JSON.parse_string(JSON.stringify(oc2)))
	var ha := CState.hash_text(CTurn.apply_battle(CState.copy(s), bid, oc2))
	var hb := CState.hash_text(CTurn.apply_battle(CState.normalise(JSON.parse_string(CState.to_json(s))), bid, oc2j))
	_check(ha == hb, "two clients given the same outcome (Hold) reach one state hash")
	var h1a := CState.hash_text(CTurn.apply_battle(CState.copy(s), bid, oc1))
	var h1b := CState.hash_text(CTurn.apply_battle(CState.normalise(JSON.parse_string(CState.to_json(s))), bid, CState.normalise(JSON.parse_string(JSON.stringify(oc1)))))
	_check(h1a == h1b and h1a != ha, "the same for Sack, and Sack and Hold differ")
	# A Spanish town sacked pays the marque's bonus
	var sp_r := CData.region_index("puerto_principe")
	if sp_r >= 0:
		var w2 := _won(st0, B, sp_r)
		var ss: Dictionary = w2[0]
		var oc3: Dictionary = w2[2]
		if not oc3.is_empty():
			var d2 := CSea.sack_choice(ss, CState.battle(ss, int(w2[1])), oc3, B)
			var raw := CSea.sack_gold(ss, sp_r)
			_check(not d2.is_empty() and int(d2["gold"]) == (int(raw[0]) + int(raw[1])) * 150 / 100, "a sack of a Spanish town pays +50 %% (%s of %d)" % [str(d2.get("gold")), int(raw[0]) + int(raw[1])])
			var gp := int(ss["factions"][B]["treasury"])
			oc3["sack"] = 1
			var ss2 := CTurn.apply_battle(ss, int(w2[1]), oc3)
			_check(int(ss2["factions"][B]["treasury"]) - gp == int(d2["gold"]), "and it is paid")


func _fleet_with_crew(st: Dictionary, B: int) -> Dictionary:
	var a := CState.army(st, CData.faction_index("brethren") * 100000 + 1)
	var fl: Dictionary = CFleet.fleets_of(st, B)[0]
	(st["armies"] as Array).remove_at(CState.army_index(st, CData.faction_index("brethren") * 100000 + 1))
	for u in a["units"]:
		u["n"] = int(u["n"]) / 2
	(fl["carry"] as Array).append(a)
	return fl


func _men_aboard(fl: Dictionary) -> int:
	var n := 0
	for c in fl["carry"]:
		n += CState.men(c)
	return n


func _refill(st0: Dictionary, B: int) -> void:
	print("crews refill in a haven")
	var pdp := CData.region_index("port_de_paix")
	var leo := CData.region_index("leogane")
	var cib := CData.region_index("santiago_caballeros")
	var spain_r := CData.region_index("puerto_principe")
	for case in [["own port", pdp, true], ["the patron's port", leo, true], ["at sea", -1, false], ["a neutral port", cib, false], ["an enemy port", spain_r, false]]:
		var s := CState.copy(st0)
		var fl := _fleet_with_crew(s, B)
		if int(case[1]) >= 0:
			fl["in"] = int(case[1])
		else:
			fl.erase("in")
		var before := _men_aboard(fl)
		CRules._refill_aboard(s)
		var gained := _men_aboard(fl) - before
		_check((gained > 0) == bool(case[2]), "aboard a fleet %s: %s (%+d men)" % [case[0], "refills" if bool(case[2]) else "does not refill", gained])
	# the rate: as in friendly land (full size x 8 % at a level-0 port)
	var s2 := CState.copy(st0)
	var fl2 := _fleet_with_crew(s2, B)
	fl2["in"] = pdp
	var a2: Dictionary = fl2["carry"][0]
	var u0: Dictionary = a2["units"][0]
	var n0 := int(u0["n"])
	CRules._refill_aboard(s2)
	var full := int(CRules.UT.size_of(CState.unit_type(u0)))
	_check(int(u0["n"]) - n0 == maxi(full * (CData.REPLENISH_BASE + CData.REPLENISH_PER_LEVEL * CState.building(s2, pdp, int(CData.LINE_CHAIN[CRules.UT.line_of(CState.unit_type(u0))]))) / 100, 1), "the rate is the land rate (%d men a turn for a unit of %d)" % [int(u0["n"]) - n0, full])


func _brief(st: Dictionary, B: int, FR: int) -> void:
	print("the sheet and the trade hint")
	Tips.in_tests = true
	_check(Brief.has(B) and not Brief.has(FR), "an entry for the Brethren, none for France")
	var ln := Brief.lines(st, B)
	_check(ln.size() >= 6 and ln.size() <= 8, "%d lines" % ln.size())
	var ok_len := true
	for row in ln:
		if str(row[1]).length() > 140:
			ok_len = false
		_check(not str(row[1]).contains("{"), "no token left: " + str(row[1]).substr(0, 40))
	_check(ok_len, "every line is short")
	var all := "\n".join(ln.map(func(r): return str(r[1])))
	_check(all.contains("A haven raises %d companies a turn" % CSea.k("HAVEN_RECRUITS", 2)), "the haven's recruiting is on the sheet, read from the rules")
	var inc := int(CRules.income(st, B)["total"])
	_check(all.contains("earn %d a turn" % inc) and all.contains("cost %d" % CRules.upkeep(st, B)), "income %d and upkeep %d are the rules' own" % [inc, CRules.upkeep(st, B)])
	_check(all.contains("%d%% of its income" % CSea.k("PIRATE_LAND_PCT", 75)) and all.contains("fill %d%%" % CData.REPLENISH_BASE), "hold and refill percentages from the data")
	_check(all.contains("%d%% more" % CSea.k("MARQUE_BONUS_PCT", 50)) and all.contains("takes %d%% of the owner's purse" % CSea.k("SACK_TREASURY_PCT", 15)), "marque bonus and purse share from the data")
	_check(all.contains("takes %d%% of its income" % CData.RAID_PCT) and all.contains("%d%% of its trade" % (CData.LANE_RAID_PCT * CData.LANE_RAID_TAKE / 100)), "raid and lane shares from the data")
	_check(all.contains("France") and all.contains("Spain"), "the patron and its enemy are named")
	var tr_ok := false
	for row in ln:
		if str(row[2]) == "diplomacy" and str(row[1]).contains("%d gold" % Brief.trade_pay(st, B, CData.faction_index("france"))):
			tr_ok = true
	_check(tr_ok, "the trade line names what a treaty pays and carries the Diplomacy button")
	_check(Brief.due(st, B), "due on turn 1 for a human Brethren seat")
	Brief.mark_seen(B)
	_check(not Brief.due(st, B), "not again once seen (a per-device flag, not campaign state)")
	Tips.reset()
	_check(Brief.due(st, B), "due again after the tips are reset")
	var ai := CState.new_campaign("ai", 56954, [FR], {}, [], "west")
	_check(not Brief.due(ai, B), "not for an AI-run faction")
	_check(not Brief.due(st, FR), "not for a faction with no entry")
	var story := CState.new_campaign("s", 5, [B], {}, [], "west")
	story["story"] = {}
	_check(not Brief.due(story, B), "not in a story campaign")
	# the hint
	var h := Brief.trade_hint(st, B)
	_check(h.contains("France") and h.contains("Trade treaties are open"), "the trade hint for the Brethren on turn 1: " + h)
	var mis := CData.faction_index("miskito")
	var ms := CState.new_campaign("m", 56954, [mis], {}, [], "west")
	_check(Brief.trade_hint(ms, mis) == "", "no hint for a faction that already trades (the Miskito)")
	var spn := CData.faction_index("new_spain")
	var ss := CState.new_campaign("sp", 56954, [spn], {}, [], "west")
	_check(Brief.trade_hint(ss, spn) == "", "no hint for a faction in profit (Spain)")
	var late := CState.copy(st)
	late["turn"] = 6
	_check(Brief.trade_hint(late, B) == "", "none after turn 5")
	Tips.reset()


## (2026-11-19) An independent town's sack pays SACK_TURNS_FREE turns (8/3 of the old 3, at least 2.5 times); a nation's
## town keeps its formula; the marque still multiplies.
func _sack_free(st0: Dictionary, B: int, FR: int) -> void:
	print("the sack of an independent town")
	var s := CState.copy(st0)
	var r := CData.region_index("santiago_caballeros")
	var base := int(CSea._rules()._base_income(s, r))
	s["regions"][r]["owner"] = FR
	var owned := CSea.sack_gold(s, r)
	var pur := int(owned[1])
	_check(pur == mini(int(s["factions"][FR]["treasury"]) * CSea.k("SACK_TREASURY_PCT", 15) / 100, CSea.k("SACK_TREASURY_MAX", 1000)), "a nation's town also takes its share of the purse (%d)" % pur)
	_check(int(owned[0]) == base * CSea.k("SACK_TURNS", 3), "a nation's town pays %d turns of income as before (%d)" % [CSea.k("SACK_TURNS", 3), int(owned[0])])
	s["regions"][r]["owner"] = -1
	var free := CSea.sack_gold(s, r)
	_check(int(free[0]) == base * CSea.k("SACK_TURNS_FREE", 8) and int(free[1]) == 0, "an independent town pays %d turns of income, no purse (%d)" % [CSea.k("SACK_TURNS_FREE", 8), int(free[0])])
	_check(int(free[0]) * 3 == int(owned[0]) * CSea.k("SACK_TURNS_FREE", 8) and int(free[0]) * 2 >= int(owned[0]) * 5,
		"exactly 8/3 of the old lump and not under 2.5 times (%d vs %d)" % [int(free[0]), int(owned[0])])
	_check(CSea.k("SACK_TURNS_FREE", 8) * 2 >= CSea.k("SACK_TURNS", 3) * 5 and (CSea.k("SACK_TURNS_FREE", 8) - 1) * 2 < CSea.k("SACK_TURNS", 3) * 5,
		"8 is the smallest whole number of turns not under 2.5 times 3")
	_check(CSea.plunder_pct(s, B, -1) == 100, "no marque bonus against no one")
	var sp := CData.faction_index("new_spain")
	_check(CSea.plunder_pct(st0, B, sp) == 150, "the marque's +50 %% still multiplies a nation's town (%d)" % CSea.plunder_pct(st0, B, sp))
	var Howto := load("res://game/campaign/howto.gd")
	_check(Howto.text("ways_2").contains("%d turns of an independent" % CSea.k("SACK_TURNS_FREE", 8)) and not Howto.text("ways_2").contains("{"), "the how-to reads the sack's turns from the rules")


## (2026-11-19) A haven recruits and builds like a town.
func _haven(st0: Dictionary, B: int, FR: int) -> void:
	print("a haven recruits and builds like a town")
	var s := CState.copy(st0)
	var hv := -1
	var inland := -1
	var fr_site := -1
	for r in CData.region_count():
		if hv < 0 and CState.owner(s, r) == B and CFleet.harbour(r) >= 0:
			hv = r
		if inland < 0 and CState.owner(s, r) != B and CFleet.harbour(r) < 0 and CState.owner(s, r) >= 0 and int(s["regions"][r]["level"]) == 0 and CState.owner(s, r) != B:
			inland = r
		if fr_site < 0 and CState.owner(s, r) == FR and CFleet.harbour(r) >= 0:
			fr_site = r
	_check(hv >= 0 and inland >= 0 and fr_site >= 0, "found a haven (%d), an inland site (%d) and a French village (%d)" % [hv, inland, fr_site])
	if hv < 0 or inland < 0 or fr_site < 0:
		return
	s["regions"][fr_site]["level"] = 0  # (a French port made a village: a nation's level-0 site)
	s["factions"][B]["treasury"] = 5000
	s["factions"][FR]["treasury"] = 5000
	s["regions"][hv]["level"] = 0
	s["regions"][hv]["slots"] = []
	s["regions"][hv]["build"] = []
	s["regions"][hv]["queue"] = []
	_check(CSea.haven(s, hv) and CRules.recruits_per_turn(s, hv) >= 2, "a level-0 haven raises at least 2 a turn (%d)" % CRules.recruits_per_turn(s, hv))
	_check(int(CData.RECRUITS_PER_TURN[0]) == 1, "(a level-0 site allows 1)")
	s["regions"][fr_site]["slots"] = []
	s["regions"][fr_site]["build"] = []
	_check(CRules.recruits_per_turn(s, fr_site) == 1, "a nation's level-0 site raises 1 (%d)" % CRules.recruits_per_turn(s, fr_site))
	s["regions"][hv]["level"] = 1
	_check(CRules.recruits_per_turn(s, hv) == int(CData.RECRUITS_PER_TURN[1]) + CSea.extra_recruits(s, hv), "a town-level haven is unchanged (%d)" % CRules.recruits_per_turn(s, hv))
	s["regions"][hv]["level"] = 0
	# an inland / non-port region of the Brethren
	var si := CState.copy(s)
	si["regions"][inland]["owner"] = B
	si["regions"][inland]["slots"] = []
	si["regions"][inland]["build"] = []
	_check(not CSea.haven(si, inland) and CRules.recruits_per_turn(si, inland) == 1, "an inland pirate region raises 1 (%d)" % CRules.recruits_per_turn(si, inland))
	for c in [CData.BARRACKS, CData.RANGE]:
		si["regions"][inland]["slots"] = [[c, 1]]
		var bi := CRules.build_info(si, B, inland, c)
		_check(str(bi.get("why", "")) == "needs a town", "an inland pirate region's line %d level 2 needs a town (%s)" % [c, str(bi.get("why", "ok"))])
	# the haven: levels 1 and 2 of both lines at normal prices, others as normal
	for c in [CData.BARRACKS, CData.RANGE]:
		var sh := CState.copy(s)
		var b1 := CRules.build_info(sh, B, hv, c)
		_check(not b1.has("why") and int(b1["level"]) == 1, "haven line %d level 1 is offered (%s)" % [c, str(b1.get("why", "ok"))])
		_check(int(b1.get("cost", -1)) == int(CData.CHAINS[c]["cost"][0]), "... at the normal price (%d)" % int(b1.get("cost", -1)))
		sh["regions"][hv]["slots"].append([c, 1])
		var b2 := CRules.build_info(sh, B, hv, c)
		_check(not b2.has("why") and int(b2["level"]) == 2 and int(b2["cost"]) == int(CData.CHAINS[c]["cost"][1]) and int(b2["turns"]) == int(CData.CHAINS[c]["turns"][1]),
			"haven line %d level 2 is offered at its normal price and time (%s)" % [c, str(b2.get("why", "ok"))])
		var fr := CState.copy(s)
		fr["regions"][fr_site]["slots"].append([c, 1])
		var f2 := CRules.build_info(fr, FR, fr_site, c)
		_check(str(f2.get("why", "")) == "needs a town", "a nation's village: line %d level 2 needs a town (%s)" % [c, str(f2.get("why", "ok"))])
		_check(CSea.haven_builds(sh, B, hv, c, 3) == false, "level 3 is not a haven's")
	var sm := CState.copy(s)
	sm["regions"][hv]["slots"].append([CData.MARKET, 1])
	var m3 := CRules.build_info(sm, B, hv, CData.MARKET)
	_check(str(m3.get("why", "")) == "needs a town", "the Market line keeps its normal level rules (%s)" % str(m3.get("why", "ok")))
	# two clients, one turn: a haven building and a haven recruit
	var orders: Array = [{"t": "build", "r": hv, "chain": CData.BARRACKS}, {"t": "recruit", "r": hv, "unit": "buccaneers", "new": 1}]
	s["regions"][hv]["slots"].append([CData.RANGE, 1])
	var o := CRules.apply_order(CState.copy(s), B, orders[0])
	_check(o == "", "the haven's Barracks order is accepted (%s)" % o)
	var o2 := CRules.apply_order(CState.copy(s), B, orders[1])
	_check(o2 == "", "a haven recruit order is accepted (%s)" % o2)
	var ra := CTurn.resolve_turn(CState.copy(s), [CTurn.submission(s, B, orders)])
	var rb := CTurn.resolve_turn(CState.copy(s), [CTurn.submission(s, B, orders)])
	_check(CState.state_hash(ra) == CState.state_hash(rb) and CState.building(ra, hv, CData.BARRACKS) + (ra["regions"][hv]["build"] as Array).size() > 0,
		"two clients with the same submissions reach one state hash over a turn with a haven building and recruit")


## (docs/AI.md 92, 2026-11-25) The AI Brethren propose trade agreements by the rules every AI does: only the pirates'
## diplomacy runs (no other faction proposes), so every agreement is theirs; none with a nation at war with them; the
## prey passed to _trade_asks is never asked.
func _ai_trade(B: int) -> void:
	print("the AI Brethren propose trade")
	var st := CState.new_campaign("ai", 56954, [], {}, [], "west")
	st["turn"] = 6
	var foes: Array[int] = []
	for g in CState.nf():
		if g != B and CState.at_war(st, B, g):
			foes.append(g)
	var partners: Array[int] = []
	for i in 30:
		CAI.diplomacy(st, B)
	for g in CState.nf():
		if g != B and CState.dip(st, B, g) == CState.TRADE:
			partners.append(g)
	_check(partners.size() >= 2, "the AI Brethren sign trade agreements of their own at turn 6 (%s)" % str(partners.map(func(g): return CData.FACTIONS[g]["key"])))
	var war_ok := true
	for g in CState.nf():
		if foes.has(g) and CState.dip(st, B, g) == CState.TRADE:
			war_ok = false
	_check(war_ok and not foes.is_empty(), "no agreement with a nation they started at war with (%d of them)" % foes.size())
	var st2 := CState.new_campaign("ai", 56954, [], {}, [], "west")
	st2["turn"] = 6
	var EN := CData.faction_index("england")
	for i in 30:
		CAI._trade_asks(st2, B, CP.of(st2, B), EN)
	var others := 0
	for g in CState.nf():
		if g != B and g != EN and CState.dip(st2, B, g) == CState.TRADE:
			others += 1
	_check(CState.dip(st2, B, EN) == CState.PEACE and others >= 1, "the prey (England here) is never asked, the others are (%d)" % others)

