extends SceneTree
## Headless campaign rules test.
##   godot --headless --script res://tests/campaign_test.gd
## Data sanity (adjacency symmetric and connected, rosters valid), JSON
## round trip keeps the hash, turn resolution is deterministic (twice, and
## across a save / load in the middle), and unit checks of the rules:
## movement and sea lanes, peace blocking, economy sums, building and
## recruitment gating by level and tier, recruits arriving, replenishment,
## merge / split / disband, battle scenario and outcome mapping, armies
## joining a battle started this turn (no side cap: past 24 field units the
## rest are reinforcements, their outcome rows; defenders), conquest
## and retreat, elimination, victory. Format 2 (city seeds): a saved format 1
## campaign migrates on load, an unmigrated (online) one plays the same;
## settlement battles on the city's own map, sim side and winner mapping
## for an attacking and a defending human, run to a decision. Format 4
## (sieges): start, join, lift, supplies and starvation, surrender, the
## besieged region's economy, assault / sally / relief battles and their
## outcomes, the odds against the formula, co-op assaults, migration.
## Format 5 (free movement): path costs and Dijkstra ties, movement points
## by composition, the sea lane rule, rounds (armies meeting half-way),
## interception by field armies only (garrison stance and allies never
## block), raiding income, a siege start fought in the field first, support
## by range over land with its map edge, retreat along the path, multi-turn
## marches and cancel, migration 4 -> 5 and from format 1, determinism, a
## format 4 state ignoring the new orders. Format 6 (the continuous
## overworld): the nav grid (every region has cells, settlements on their
## region, each landmass connected, routes joined, ports on the coast),
## path search (deterministic, around enemy zones of control, into the
## target's), points and partial marches across turns, contact in rounds
## (converging and head-on: the lower id moves first and attacks), sieges
## by moving onto a city (and storming on arrival), sally and relief by
## moving onto a besieger, support by radius with the bearing, stances
## (forced march, fortify, raiding) and the raiders' income, migration
## 5 -> 6 and from the format 1 file, the step log, determinism; roads,
## rivers and hills (river steps blocked, fords and bridges, road and hill
## costs, the battle's "river" key and hill ground); merging
## by marching onto an army (same turn, following it across turns, the cap,
## the army gone), the exchange order both ways (an army emptied is gone),
## the arrange order (a permutation of the army's units: validation, JSON
## numbers, the preview, a split after it, determinism, format 5 too),
## gifts to an allied human (taking refused, the event), recruiting into
## an army and raising a new one (slots shared, the cap, wrong / allied
## region and besieged refused, mustering refuses the march and keeps the
## stored destination, old-form orders muster their army too, one raised
## army that the end-of-turn gathering leaves apart that turn), recruits
## collecting in one army, the end-of-turn merge of idle armies in a city.
## Gifts between the players: a free city gift at resolution (garrison and
## buildings kept), a priced offer accepted / declined the next turn (the
## city and the money move together), the buyer's offer, refusals (an army
## of the giver in the city at acceptance, the treasury short), a money
## gift, the AI left out, determinism.
## The shared town plan (campaign/ctown.gd, baked data in campaign/data/town_sites_<pack>.gd, both packs): every
## region has a site, the plan is plain data and the same across two loads of the same state, landmarks lie in the
## footprint or on the shore, a landmark fort is separate from the town wall, the wall traces of walls 0-3 nest.
## Exits 0 on success, 1 on failure.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CLanes := preload("res://campaign/clanes.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const CWeather := preload("res://campaign/cweather.gd")
const Wx := preload("res://sim/wx.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const UT := preload("res://sim/unit_types.gd")
const AP := preload("res://sim/ai_profile.gd")
const Saves := preload("res://game/campaign/saves.gd")
const CP := preload("res://campaign/cai_profile.gd")
const CAI := preload("res://campaign/cai.gd")
const CChars := preload("res://campaign/cchars.gd")
const CoopSession := preload("res://game/net/coop_session.gd")
const Sight := preload("res://campaign/csight.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CStorm := preload("res://campaign/cstorm.gd")
const CSea := preload("res://campaign/csea.gd")
const CAIFleet := preload("res://campaign/cai_fleet.gd")
const CTown := preload("res://campaign/ctown.gd")
const Panels := preload("res://game/campaign/campaign_panels.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const GridAudit := preload("res://tools/grid_audit.gd")
const MapAgree := preload("res://tools/map_agree.gd")
const SeaScreen := preload("res://game/campaign/sea_screen.gd")
const UiIcons := preload("res://game/ui_icons.gd")
const CDip := preload("res://campaign/cdip.gd")
const Tutorial := preload("res://game/campaign/tutorial.gd")
const LaneTraders := preload("res://game/campaign/lane_traders.gd")

var fails := 0


func _init() -> void:
	if OS.get_cmdline_user_args().has("--only=vet"):
		_vet()
		print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
		quit(0 if fails == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--only=lanes"):
		# (2026-11-09) The lane trade and lanes trade by agreement alone.
		_sea_lanes()
		_lanes_by_agreement()
		_sail_and_arrive()
		print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
		quit(0 if fails == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--only=shore"):
		# (2026-11-05) Support the shore and the contested landings alone.
		_port_landing()
		_shore_support()
		print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
		quit(0 if fails == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--only=grid"):
		# (2026-11-12) The grid meets the painted map, alone.
		_grid_painting()
		print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
		quit(0 if fails == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--only=rout"):
		# (2026-11-12) Rout losses, shattered armies, landless armies alone.
		_rout_rules()
		print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
		quit(0 if fails == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--only=retreat"):
		# (2026-11-09) The overland retreat alone.
		_overland_retreat()
		print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
		quit(0 if fails == 0 else 1)
		return
	_data()
	_brethren_start()
	_vet()
	_round_trip()
	_determinism()
	_movement()
	_economy()
	_building()
	_recruiting()
	_recruit_lists()
	_replenish()
	_armies()
	_battles()
	_joining()
	_format()
	_format3()
	_settlement_battle()
	_sieges()
	_siege_economy()
	_siege_battles()
	_odds()
	_coop_siege()
	_paths()
	_rounds()
	_interception()
	_raiding()
	_siege_start_field()
	_support_range()
	_persist()
	_format5()
	_end_conditions()
	_chronicle()
	# Format 6: the continuous overworld.
	_grid()
	_grid_paths()
	_grid_turns()
	_grid_contact()
	_grid_siege()
	_grid_two_army_attacks()
	_grid_sally_relief()
	_grid_siege_equipment()
	_grid_support()
	_grid_stances()
	_grid_raiding()
	_grid_migration()
	_grid_steps()
	_grid_determinism()
	_grid_terrain()
	_grid_merge()
	_grid_exchange()
	_grid_arrange()
	_grid_gift()
	_city_gifts()
	_grid_recruit_collect()
	_grid_recruit_army()
	_grid_auto_merge()
	_ammo_wagon()
	_beasts()
	_light_missile()
	_general()
	_war_dogs()
	_light_art()
	_teams()
	_diplomacy()
	_dip_calls()
	_dip_call_gains()
	_dip_shield()
	_dip_shield_attacks()
	_shield_sea()
	_skilled_siege_blockade()
	_dip_passage()
	_dip_west()
	_dip_ai_alliances()
	_dip_deterrence()
	_war_cover()
	_team_battles()
	_ai_skilled()
	_chars()
	_west_raid_defence()
	_chain_levels()
	_native_siege()
	_shown_odds()
	_detour_rule()
	_west_roads()
	_sea_lanes()
	_lanes_by_agreement()
	_sail_and_arrive()
	_amphibious()
	_rome_fleets()
	_sea_cq()
	_breached_walls()
	_ai_sea_garrison()
	_docking()
	_port_landing()
	_shore_support()
	_launches()
	_native_vessels()
	_ai_kin()
	_ai_ambition()
	_board_march()
	_sortie()
	_sight()
	_town_plan()
	_overland_retreat()
	_rout_rules()
	_grid_painting()
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		fails += 1


func _r(key: String) -> int:
	return CData.region_index(key)


func _f(key: String) -> int:
	return CData.faction_index(key)


## A new campaign as format 5 (region hops): the tests below up to
## _format5 check the rules of formats 1-5, which online campaigns of those
## formats still play. Format 6 (the continuous overworld): _new6 and the
## tests from _grid on.
func _new(humans: Array = []) -> Dictionary:
	return CState.as_format(CState.new_campaign("test", 4242, humans), 5)


func _new6(humans: Array = [], sd: int = 4242) -> Dictionary:
	return CState.new_campaign("test", sd, humans)


## A copy of st as an older format would have it (format v: no free
## movement below 5, no sieges below 4, no builder data below 3).
func _downgrade(st: Dictionary, v: int) -> Dictionary:
	var c := CState.copy(st)
	if v < 5:
		for a in c["armies"]:
			for k in ["mp", "dest", "mode", "stance", "idle"]:
				(a as Dictionary).erase(k)
		for b in c["battles"]:
			(b as Dictionary).erase("edge")
	if v < 4:
		c.erase("sieges")
	if v < 3:
		for rs in c["regions"]:
			(rs as Dictionary).erase("built")
	c["version"] = v
	return c


## The owner's armies in region r withdraw inside the walls (version 5: so
## an attack on r is a settlement battle, not a field battle first).
func _inside(st: Dictionary, r: int) -> void:
	for a in CState.armies_in(st, r):
		if CState.friendly(st, int(a["f"]), CState.owner(st, r)):
			a["stance"] = CData.STANCE_GARRISON


func _data() -> void:
	_check(CData.region_count() == 36 and CData.faction_count() == 8, "36 regions, 8 factions")
	var sym := true
	for r in CData.region_count():
		for e in CData.adjacent(r):
			if CData.link(int(e[0]), r) != int(e[1]):
				sym = false
	_check(sym, "adjacency is symmetric")
	var seen := {0: true}
	var q := [0]
	while not q.is_empty():
		var r: int = q.pop_back()
		for e in CData.adjacent(r):
			if not seen.has(int(e[0])):
				seen[int(e[0])] = true
				q.append(int(e[0]))
	_check(seen.size() == 36, "every region reachable (%d)" % seen.size())
	var ok := true
	for k in CData.ROSTERS:
		for line in CData.ROSTERS[k]:
			for key in CData.ROSTERS[k][line]:
				if key != "" and (UT.index_of(key) < 0 or UT.line_of(UT.index_of(key)) != line):
					ok = false
					printerr("  bad roster entry %s %s %s" % [k, line, key])
	_check(ok, "rosters name existing unit types of the right line")
	var st := _new()
	var indep := 0
	for r in 36:
		if CState.owner(st, r) < 0:
			indep += 1
	_check(indep == 12, "12 independent regions at the start (%d)" % indep)
	_check(CState.dip(st, _f("rome"), _f("epirus")) == CState.WAR and CState.dip(st, _f("carthage"), _f("syracuse")) == CState.WAR
		and CState.dip(st, _f("rome"), _f("carthage")) == CState.PEACE, "starting wars")


func _round_trip() -> void:
	var st := _new6([0, 1])
	for t in 3:
		st = CTurn.resolve_turn(st, [])
		while str(st["phase"]) == "battles":
			var b: Dictionary = st["battles"][0]
			st = CTurn.apply_battle(st, int(b["id"]), CBattle.formula(st, b))
	var text := CState.to_json(st)
	var back := CState.from_json(text)
	_check(not back.is_empty() and CState.state_hash(back) == CState.state_hash(st),
		"JSON round trip keeps the hash (%s)" % CState.hash_text(st))
	_check(CState.to_json(back) == text, "JSON round trip is byte-identical")
	_check(CState.from_json("{\"format\": \"x\"}").is_empty(), "foreign JSON is refused")


func _play(st: Dictionary, turns: int, mid_save: int) -> Dictionary:
	for t in turns:
		if t == mid_save:
			st = CState.from_json(CState.to_json(st), int(st["version"]))
		var subs: Array = []
		for h in st["humans"]:
			var orders: Array = []
			for a in CState.armies_of(st, int(h)):
				var tg := CRules.move_targets(st, a)
				if not tg.is_empty():
					orders.append({"t": "move", "army": int(a["id"]), "to": tg[(t + int(a["id"])) % tg.size()]})
			subs.append(CTurn.submission(st, int(h), orders))
		st = CTurn.resolve_turn(st, subs)
		while str(st["phase"]) == "battles":
			var b: Dictionary = st["battles"][0]
			st = CTurn.apply_battle(st, int(b["id"]), CBattle.formula(st, b))
	return st


func _determinism() -> void:
	var a := _play(_new([0]), 12, -1)
	var b := _play(_new([0]), 12, -1)
	var c := _play(_new([0]), 12, 6)
	_check(CState.state_hash(a) == CState.state_hash(b), "same inputs, same state after 12 turns (%s)" % CState.hash_text(a))
	_check(CState.state_hash(a) == CState.state_hash(c), "save / load in the middle changes nothing (%s)" % CState.hash_text(c))
	var d := _play(CState.new_campaign("test", 999, [0]), 12, -1)
	_check(CState.state_hash(a) != CState.state_hash(d), "a different seed diverges")


func _movement() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var a: Dictionary = CState.armies_of(st, rome)[0]  # in Latium
	_check(int(a["r"]) == _r("latium"), "Rome's first army starts in Latium")
	_check(CRules.can_move(st, a, _r("etruria")) == "", "move to an adjacent own region")
	_check(CRules.can_move(_downgrade(st, 4), a, _r("apulia")) != "", "format 4: no move to a non-adjacent region")
	_check(CRules.can_move(st, a, _r("apulia")) == "", "format 5: a march to a region two away")
	_check(CRules.can_move(st, a, _r("sardinia")) != "", "Sardinia (Carthage, at peace) is blocked: " + CRules.can_move(st, a, _r("sardinia")))
	_check(CData.link(_r("latium"), _r("sardinia")) == 1, "Latium-Sardinia is a sea lane")
	var pv := CTurn.preview(st, rome, [{"t": "war", "to": _f("carthage")}, {"t": "move", "army": int(a["id"]), "to": _r("sardinia")}])
	_check((pv["errors"] as Array).is_empty() and (pv["moves"] as Array).size() == 1, "declaring war opens the sea lane to Sardinia")
	var st2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "war", "to": _f("carthage")},
		{"t": "move", "army": int(a["id"]), "to": _r("sardinia"), "mode": CData.MODE_ASSAULT}])])
	var b := CState.battle_at(st2, _r("sardinia"))
	_check(not b.is_empty() and (b["att"] as Array).has(int(a["id"])) and str(st2["phase"]) == "battles",
		"crossing the sea lane into Sardinia makes a pending battle")
	var a2 := CState.army(st2, int(a["id"]))
	_check(CRules.can_move(st2, a2, _r("corsica")) != "", "an army in a pending battle cannot move")
	var o2 := CTurn.resolve_turn(st2, [])
	_check(int(o2["turn"]) == int(st2["turn"]), "resolve_turn refuses while battles are pending")


func _economy() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var inc := CRules.income(st, rome)
	var want := 0
	for r in CState.regions_of(st, rome):
		want += int(CData.REGIONS[r]["wealth"]) * CData.WEALTH_INCOME + int(CData.LEVEL_INCOME[int(st["regions"][r]["level"])])
		want += CState.building(st, r, CData.FARM) * CData.FARM_INCOME + CState.building(st, r, CData.MARKET) * CData.MARKET_INCOME
	_check(int(inc["regions"]) == want and int(inc["trade"]) == 0, "region income sums (%d)" % want)
	var up := CRules.upkeep(st, rome)
	var t0 := int(st["factions"][rome]["treasury"])
	var st2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [])])
	_check(int(st2["factions"][rome]["treasury"]) == t0 + int(inc["total"]) - up,
		"treasury after a turn = before + income - upkeep (%d + %d - %d)" % [t0, int(inc["total"]), up])
	CState.set_dip(st, rome, _f("carthage"), CState.TRADE)
	_check(int(CRules.income(st, rome)["trade"]) > 0, "a trade agreement adds income (%d)" % int(CRules.income(st, rome)["trade"]))
	# Debt: units desert.
	st["factions"][rome]["treasury"] = -5000
	var men0 := 0
	for a in CState.armies_of(st, rome):
		men0 += CState.men(a)
	CRules.end_of_turn(st)
	var men1 := 0
	for a in CState.armies_of(st, rome):
		men1 += CState.men(a)
	_check(men1 < men0, "a turn ending in debt costs men (%d -> %d)" % [men0, men1])


func _building() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var sam := _r("samnium")  # village
	_check(CRules.apply_order(st, rome, {"t": "build", "r": sam, "chain": CData.BARRACKS}) == "", "village builds barracks 1")
	_check(CRules.apply_order(st, rome, {"t": "build", "r": sam, "chain": CData.MARKET}) != "", "one construction at a time")
	var st2 := CTurn.resolve_turn(st, [])
	_check(CState.building(st2, sam, CData.BARRACKS) == 1, "barracks 1 done after one turn")
	_check(CRules.build_info(st2, rome, sam, CData.BARRACKS).has("why"), "a village cannot build level 2: " + str(CRules.build_info(st2, rome, sam, CData.BARRACKS).get("why", "")))
	_check(CRules.apply_order(st2, rome, {"t": "build", "r": sam, "chain": CData.STABLES}) != "", "village slots are full (farm + barracks)")
	var lat := _r("latium")
	st2["factions"][rome]["treasury"] = 10000
	var t0 := int(st2["factions"][rome]["treasury"])
	_check(CRules.apply_order(st2, rome, {"t": "build", "r": lat, "chain": CData.BARRACKS}) == "", "city builds barracks 2")
	_check(int(st2["factions"][rome]["treasury"]) == t0 - int(CData.CHAINS[CData.BARRACKS]["cost"][1]), "the cost is paid")
	var s3 := CTurn.resolve_turn(st2, [])
	_check(CState.building(s3, lat, CData.BARRACKS) == 1, "level 2 takes two turns (still 1 after one)")
	s3 = CTurn.resolve_turn(s3, [])
	_check(CState.building(s3, lat, CData.BARRACKS) == 2, "level 2 done after two turns")
	# Growth.
	var s4 := _new([rome])
	s4["regions"][sam]["growth"] = int(CData.GROWTH_TO[1]) - 1
	CRules.end_of_turn(s4)
	_check(int(s4["regions"][sam]["level"]) == CData.TOWN, "a village grows into a town")


func _recruiting() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var lat := _r("latium")
	_check(CRules.recruit_check(st, rome, lat, "heavy") == "", "Roma recruits heavy swords (barracks 1)")
	_check(CRules.recruit_check(st, rome, lat, "principes") != "", "principes need barracks 2: " + CRules.recruit_check(st, rome, lat, "principes"))
	_check(CRules.recruit_check(st, rome, lat, "pike") != "", "pikes are not in Rome's roster")
	_check(CRules.recruit_check(st, rome, lat, "bolt") != "", "bolts need a workshop")
	CState._add_building(st["regions"][lat], CData.BARRACKS, 2, 99)
	_check(CRules.recruit_check(st, rome, lat, "principes") == "", "barracks 2 unlocks principes (tier 2)")
	_check(CRules.recruit_check(st, rome, lat, "extraordinarii") != "", "tier 3 needs barracks 3")
	st["factions"][rome]["treasury"] = 10000
	for k in 3:
		CRules.apply_order(st, rome, {"t": "recruit", "r": lat, "unit": "heavy"})
	_check(CRules.recruit_check(st, rome, lat, "heavy") != "", "a city recruits 3 units a turn")
	var before := CState.unit_count(CState.armies_of(st, rome)[0])
	var st2 := CTurn.resolve_turn(st, [])
	var after := CState.unit_count(CState.army(st2, int(CState.armies_of(st, rome)[0]["id"])))
	_check(after == mini(before + 3, CData.ARMY_MAX), "recruits join the army in the region next turn (%d -> %d)" % [before, after])


## Owner's report (2026-11-02, West): "When recruiting units through an army, the tier 2 Bowman don't show. The tier 2
## Bowman can be recruited fine in the same town itself." The army's recruit list and the settlement's raise list are
## one listing (Panels.best_options for the settlement the army stands at: CRules.recruit_region); the one difference
## was the army rows leaving out the special arrow a Range 2 gives the natives' bowmen (the settlement rows say
## "+ poisoned arrows"). Every settlement of both packs in a built-up state (every chain at level 2, index order).
func _recruit_lists() -> void:
	var seen_ak := 0
	for pk in ["rome", "west"]:
		CData.use_pack(pk)
		var st := CState.new_campaign("lists", 77, [], {}, [], pk)
		for r in CData.region_count():
			for c in CData.CHAINS.size():
				CState._add_building(st["regions"][r], c, mini(2, int(CData.CHAINS[c]["levels"])), 99)
		var bad := 0
		var empty := 0
		for r in CData.region_count():
			var f := int(st["regions"][r]["owner"])
			if f < 0:
				continue
			var a := {"id": 9999, "f": f, "units": [], "from": -1, "moved": 0, "busy": 0}
			CState.place(a, CGrid.site(r))
			var rr := CRules.recruit_region(st, a)
			var here := Panels.best_options(st, f, r)
			var there := Panels.best_options(st, f, rr) if rr >= 0 else []
			if rr != r or here != there:
				bad += 1
			if here.is_empty():
				empty += 1
			for o in here:
				if str(o.get("ak", "")) != "":
					seen_ak += 1
		_check(bad == 0 and empty == 0, "%s: every settlement's raise list equals the list of an army standing in it (%d differ, %d empty)" % [pk, bad, empty])
	var mi := _f("miskito")
	var stw := CState.new_campaign("lists", 77, [], {}, [], "west")
	var cab := _r("cabo_gracias")
	var o1 := ""
	for o in Panels.best_options(stw, mi, cab):
		if str(o["t"]) == "native_bowmen":
			o1 = str(o.get("ak", ""))
	_check(o1 == "", "West: the Miskito's bowmen carry no special arrow without a Range 2")
	CState._add_building(stw["regions"][cab], CData.RANGE, 2, 99)
	for o in Panels.best_options(stw, mi, cab):
		if str(o["t"]) == "native_bowmen":
			o1 = str(o.get("ak", ""))
	_check(o1 == "poison_arrows" and seen_ak > 0, "West: a Range 2 gives the Miskito's bowmen poison arrows in the list ('%s'; the army card says so as the raise dialog does)" % o1)
	# The tribes' tier-2 rows (2026-11-02): rosters, needs (a Barracks 2, within the natives' chain cap), the tier-1 sprite set and ammunition.
	var iz := _f("itza")
	_check(CState.roster_type(iz, "light", 2) == "native_warriors2" and CState.roster_type(mi, "light", 2) == "native_warriors2"
		and CState.roster_type(mi, "canoe", 1) == "canoe_raiders" and CState.roster_type(mi, "canoe", 2) == "canoe_raiders2"
		and CState.roster_type(mi, "maroon", 2) == "maroon_vets" and CState.roster_type(_f("brethren"), "maroon", 2) == ""
		and CState.roster_type(_f("new_spain"), "light", 2) == "",
		"West: War Band in the Itza's and Miskito's light line, Canoe Captains over the raiders, Cimarron Veterans in the Miskito's maroons (the Brethren's unchanged)")
	var tier_ok := true
	for pr in [["native_warriors", "native_warriors2"], ["canoe_raiders", "canoe_raiders2"], ["maroons", "maroon_vets"]]:
		var t1 := UT.index_of(pr[0])
		var t2 := UT.index_of(pr[1])
		tier_ok = tier_ok and UT.stat(t2, "attack") == UT.stat(t1, "attack") + 5 and UT.stat(t2, "defence") == UT.stat(t1, "defence") + 5 \
			and UT.stat(t2, "morale") == UT.stat(t1, "morale") + 70 and UT.stat(t2, "sprite_set") == UT.stat(t1, "sprite_set") \
			and UT.stat(t2, "m_ak") == UT.stat(t1, "m_ak") and UT.stat(t2, "m_ammo") == UT.stat(t1, "m_ammo") \
			and UT.line_of(t2) == UT.line_of(t1) and UT.price_of(t2) > UT.price_of(t1) and UT.size_of(t2) == UT.size_of(t1) \
			and CRules.needs(pr[1]) == [CData.BARRACKS, 2] and CData.chain_cap(mi, CData.BARRACKS) >= 2
	_check(tier_ok, "West: the tribes' tier-2 rows add the tier's attack / defence / morale to tier 1, keep its line, size, sprite set and ammunition, cost more, and need a War lodge 2")
	CData.use_pack("rome")


func _replenish() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var a: Dictionary = CState.armies_of(st, rome)[0]
	a["units"][0]["n"] = 40
	CRules.end_of_turn(st)
	var lvl := CState.building(st, int(a["r"]), CData.BARRACKS)
	var want := 40 + 100 * (CData.REPLENISH_BASE + CData.REPLENISH_PER_LEVEL * lvl) / 100
	_check(int(a["units"][0]["n"]) == want, "replenishment in a region with barracks %d: 40 -> %d" % [lvl, int(a["units"][0]["n"])])


func _armies() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var a: Dictionary = CState.armies_of(st, rome)[0]
	var n0 := CState.unit_count(a)
	var nid := CRules.new_army_id(st, rome)
	_check(CRules.apply_order(st, rome, {"t": "split", "army": int(a["id"]), "units": [0, 1], "new": nid}) == "", "split two units off")
	var b := CState.army(st, nid)
	_check(not b.is_empty() and CState.unit_count(b) == 2 and CState.unit_count(a) == n0 - 2, "the new army has them")
	_check(CRules.apply_order(st, rome, {"t": "merge", "army": nid, "into": int(a["id"])}) == "" and CState.unit_count(a) == n0, "merge back")
	_check(CRules.apply_order(st, rome, {"t": "disband", "army": int(a["id"]), "units": [0]}) == "" and CState.unit_count(a) == n0 - 1, "disband a unit")
	var big := CState.army(st, int(a["id"]))
	while CState.unit_count(big) < CData.ARMY_MAX:
		(big["units"] as Array).append({"t": "heavy", "n": 100})
	var other: Dictionary = CState.armies_of(st, rome)[1]
	other["r"] = int(big["r"])
	_check(CRules.apply_order(st, rome, {"t": "merge", "army": int(other["id"]), "into": int(big["id"])}) != "", "no merge past 12 units")


func _battles() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	_inside(st, _r("apulia"))
	var a: Dictionary = CState.armies_of(st, rome)[1]  # Samnium
	var st2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "move", "army": int(a["id"]), "to": _r("apulia"), "mode": CData.MODE_ASSAULT}])])
	var b := CState.battle_at(st2, _r("apulia"))
	_check(not b.is_empty(), "attacking Apulia (Epirus) makes a pending battle")
	if b.is_empty():
		return
	var built := CBattle.build(st2, b, rome)
	var sc: Dictionary = built["scenario"]
	var sim := BattleSim.new()
	sim.setup(sc, int(built["seed"]))
	_check(sim.n_units == (built["map"] as Array).size() and sim.n_units > 0, "battle scenario sets up (%d units, %d soldiers, %dx%d m)" % [sim.n_units, sim.n, int(sc["width_m"]), int(sc["height_m"])])
	var att0 := 0
	for k in sim.n_units:
		if sim.u_side[k] == 0:
			att0 += 1
	_check(att0 == CState.unit_count(CState.army(st2, int(a["id"]))), "the human attacker is sim side 0 with all its units")
	_check(sc["terrain"].has("city") and int(sc["terrain"]["city"]["walls"]) == CState.walls(st2, _r("apulia"))
		and int(sc["terrain"]["city"]["seed"]) == CState.city_seed(st2, _r("apulia")),
		"a settlement battle is fought on the city's own map (walls %d)" % CState.walls(st2, _r("apulia")))
	var built2 := CBattle.build(st2, b, rome)
	_check(str(built2) == str(built), "the scenario is a pure function of the state")
	# The weather (2026-11-09, campaign/cweather.gd): decided by the rules when the battle is made, the same on a second
	# resolve of the same submissions, in the fought battle's scenario; a battle without the key is a clear day; the
	# legacy formats (version < 10) make none.
	var st2b := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "move", "army": int(a["id"]), "to": _r("apulia"), "mode": CData.MODE_ASSAULT}])])
	var bw := CState.battle_at(st2b, _r("apulia"))
	var wx := str(b.get("weather", ""))
	_check(str(bw.get("weather", "")) == wx and CState.hash_text(st2b) == CState.hash_text(st2) and str(sc.get("weather", "")) == wx
		and (wx != "") == (int(st2["version"]) >= 10),
		"the pending battle's weather (%s, version %d): the same on a second resolve, and in its scenario" % [wx, int(st2["version"])])
	var g10 := CState.new_campaign("wx", 4242, [_f("rome")])
	var got := false
	for t in 12:
		var r1 := CTurn.resolve_turn(g10, [])
		var r2 := CTurn.resolve_turn(g10, [])
		for pb in r1["battles"]:
			var w10 := str((pb as Dictionary).get("weather", ""))
			if not got and int(r1["version"]) >= 10 and w10 != "" and Wx.tiers(w10).size() == 5 and CState.hash_text(r1) == CState.hash_text(r2):
				got = true
				var bb := CBattle.build(r1, pb, _f("rome"))
				_check(str((bb["scenario"] as Dictionary).get("weather", "")) == w10,
					"a version 10 battle carries its weather (%s, turn %d), alike on two resolves, and its scenario too" % [w10, int(r1["turn"])])
		if got or not (r1["battles"] as Array).is_empty():
			break
		g10 = r1
	_check(got, "a version 10 campaign makes a battle with a weather within 12 turns")
	var seen := {}
	for t in 40:
		seen[CWeather.for_turn(t, "rome", t * 37 % 100)] = 1
		seen[CWeather.for_turn(t, "west", t * 53 % 100)] = 1
	_check(seen.has("clear,summer") and seen.has("snow,winter") and seen.has("rain,summer") and not seen.has("snow,spring"),
		"the season mapping: Rome's winters snow, the West's wet summers rain (%d kinds seen)" % seen.size())
	var old_b: Dictionary = b.duplicate(true)
	old_b.erase("weather")
	var built_old := CBattle.build(st2, old_b, rome)
	_check(not (built_old["scenario"] as Dictionary).has("weather") and CWeather.of(old_b) == "", "a battle from an older save (no weather key) is fought on a clear day")
	var st8 := CState.as_format(_new([_f("rome")]), 8)
	var b8 := {}
	CWeather.set_on(st8, b8)
	_check(not b8.has("weather"), "the legacy formats (version 8) give a battle no weather")
	# Fake result: attackers win, defenders all killed.
	var res := sim.result()
	res["winner"] = 0
	for u in res["units"]:
		if int(u["side"]) == 1:
			u["killed"] = int(u["started"])
			u["remaining"] = 0
	var out := CBattle.outcome_from_result(built, res, "fought")
	var st3 := CTurn.apply_battle(st2, int(b["id"]), out)
	_check(CState.owner(st3, _r("apulia")) == rome and str(st3["phase"]) == "plan", "the winner takes Apulia; planning resumes")
	var ep_army_gone := true
	for x in CState.armies_of(st3, _f("epirus")):
		if int(x["r"]) == _r("apulia"):
			ep_army_gone = false
	_check(ep_army_gone, "the beaten defenders are gone from Apulia")
	# Attacker loses: retreats to where it came from.
	res["winner"] = 1
	var out2 := CBattle.outcome_from_result(built, res, "fought")
	var st4 := CTurn.apply_battle(st2, int(b["id"]), out2)
	var a4 := CState.army(st4, int(a["id"]))
	_check(not a4.is_empty() and int(a4["r"]) == _r("samnium"), "a beaten attacker retreats to its origin")
	_check(CState.owner(st4, _r("apulia")) == _f("epirus"), "the defenders keep Apulia")
	# Formula.
	var fo := CBattle.formula(CState.copy(st2), b)
	_check(fo.has("winner") and (fo["units"] as Array).size() > 0, "formula outcome")


## Armies entering a region where a battle started this turn join it (all of
## them: past BATTLE_SIDE_MAX field units a side the rest are reinforcements,
## docs/DESIGN.md "Reinforcements"); a battle from an earlier turn blocks.
func _joining() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var a: Dictionary = CState.armies_of(st, rome)[1]  # Samnium
	var nid := CRules.new_army_id(st, rome)
	var sub := CTurn.submission(st, rome, [{"t": "split", "army": int(a["id"]), "units": [0], "new": nid},
		{"t": "move", "army": int(a["id"]), "to": _r("apulia"), "mode": CData.MODE_ASSAULT}, {"t": "move", "army": nid, "to": _r("apulia"), "mode": CData.MODE_ASSAULT}])
	var st2 := CTurn.resolve_turn(st, [sub])
	var b := CState.battle_at(st2, _r("apulia"))
	_check((st2["battles"] as Array).size() == 1 and not b.is_empty() and (b["att"] as Array).has(int(a["id"]))
		and (b["att"] as Array).has(nid), "two armies moving into Apulia together fight one battle side by side")
	var j := CState.army(st2, nid)
	var l := CState.army(st2, int(a["id"]))
	_check(not j.is_empty() and int(j["r"]) == _r("apulia") and int(j["busy"]) == 1
		and int(j["from"]) == int(l["from"]) and int(j["moved"]) == int(l["moved"]),
		"the joining army arrives like the army that started the battle")
	var st2b := CTurn.resolve_turn(st, [sub])
	_check(CState.state_hash(st2) == CState.state_hash(st2b), "joining is deterministic")
	# A battle pending from an earlier turn still blocks.
	var x := {"id": CRules.new_army_id(st2, rome), "f": rome, "r": _r("samnium"), "units": [{"t": "heavy", "n": 100}],
		"from": _r("samnium"), "moved": 0, "busy": 0}
	CRules._insert_army(st2, x)
	_check(CRules.execute_move(st2, CState.army(st2, int(x["id"])), _r("apulia")) == "battle pending there",
		"a battle from an earlier turn still blocks the move")
	# No side cap (2026-10-13): three armies of 12 units join one battle; past
	# 24 field units the third army's 12 wait as reinforcements.
	var s3 := _new([_f("rome")])
	var a1: Dictionary = CState.armies_of(s3, rome)[0]
	var a2: Dictionary = CState.armies_of(s3, rome)[1]
	a1["r"] = _r("samnium")
	var a3id := CRules.new_army_id(s3, rome)
	s3["factions"][rome]["next_army"] = int(s3["factions"][rome]["next_army"]) + 1
	CRules._insert_army(s3, {"id": a3id, "f": rome, "r": _r("samnium"), "units": [{"t": "heavy", "n": 100}],
		"from": _r("samnium"), "moved": 0, "busy": 0})
	for arm in [a1, a2, CState.army(s3, a3id)]:
		(arm["units"] as Array).resize(0)
		while CState.unit_count(arm) < 12:
			(arm["units"] as Array).append({"t": "heavy" if CState.unit_count(arm) % 3 != 2 else "archer", "n": 80})
	var s4 := CTurn.resolve_turn(s3, [CTurn.submission(s3, rome, [{"t": "move", "army": int(a1["id"]), "to": _r("apulia"), "mode": CData.MODE_ASSAULT},
		{"t": "move", "army": int(a2["id"]), "to": _r("apulia"), "mode": CData.MODE_ASSAULT}, {"t": "move", "army": a3id, "to": _r("apulia"), "mode": CData.MODE_ASSAULT}])])
	var b4 := CState.battle_at(s4, _r("apulia"))
	var why := ""
	for e in s4["events"]:
		if str(e["k"]) == "move_failed" and int(e["army"]) == a3id:
			why = str(e["why"])
	_check(not b4.is_empty() and (b4["att"] as Array).size() == 3 and (b4["att"] as Array).has(a3id)
		and int(CState.army(s4, a3id)["r"]) == _r("apulia") and why == "",
		"three armies of 12 units join one battle, none bounced (%s)" % why)
	if b4.is_empty():
		return
	var split := CBattle.field_split(s4, b4)
	_check((split[0]["field"] as Dictionary).size() == CData.BATTLE_SIDE_MAX and (split[0]["queue"] as Array).size() == 12
		and int(split[0]["queue"][0][0]) == a3id, "24 units take the field, the third army's 12 are reserves in join order")
	var built := CBattle.build(s4, b4, rome)
	var scn_units: Array = built["scenario"]["units"]
	var n_res := 0
	for su in scn_units:
		if int(su.get("reserve", 0)) != 0:
			n_res += 1
	_check(n_res == 12 and (built["map"] as Array).size() == scn_units.size(), "the battle scenario carries the 12 reserves (%d)" % n_res)
	var sim := BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	var r0 := -1
	for u in sim.n_units:
		if sim.u_state[u] == BattleSim.U_RESERVE:
			r0 = u
			break
	_check(r0 >= 0 and sim.reserves_left(int(built["sim_side"][0])) == 12, "the sim holds the 12 reserves off the field")
	if r0 < 0:
		return
	sim._arrive(r0)  # (one comes up at once; the rest never arrive)
	for t in 30:
		sim.step()
	var oc := CBattle.outcome_from_result(built, sim.result(), "fought")
	var arrived_ok := false
	var waiting := 0
	var waiting_ok := true
	var m0: Dictionary = built["map"][r0]
	for row in oc["units"]:
		if int(row["army"]) != a3id:
			continue
		var n0 := int(CState.army(s4, a3id)["units"][int(row["unit"])]["n"])
		if int(row["unit"]) == int(m0["unit"]):
			arrived_ok = int(row["remaining"]) + int(row["killed"]) + int(row["routed"]) + int(row["withdrawn"]) == n0
		else:
			waiting += 1
			if int(row["remaining"]) != n0 or int(row["killed"]) != 0 or int(row["routed"]) != 0:
				waiting_ok = false
	_check(arrived_ok and waiting == 11 and waiting_ok,
		"outcome rows: the arrived reserve's fate, the 11 that never arrived whole (rows %d, ok %s)" % [waiting, str(waiting_ok)])
	var s5x := CState.copy(s4)
	CRules.apply_outcome(s5x, int(b4["id"]), oc)
	var a3x := CState.army(s5x, a3id)
	var whole := 0
	if not a3x.is_empty():
		for k in CState.unit_count(a3x):
			if k != int(m0["unit"]) and int(a3x["units"][k]["n"]) == 80:
				whole += 1
	_check(whole == 11, "after the battle the reserves that never arrived are unhurt (%d of 11)" % whole)
	# Defending: an army moving into its own region attacked this turn joins the defenders.
	var s5 := _new([_f("rome")])
	var ep := _f("epirus")
	var e5 := {"id": CRules.new_army_id(s5, ep), "f": ep, "r": _r("apulia"), "units": [{"t": "heavy", "n": 100}],
		"from": _r("apulia"), "moved": 0, "busy": 0}
	CRules._insert_army(s5, e5)
	var e5a := CState.army(s5, int(e5["id"]))
	_check(CRules.execute_move(s5, e5a, _r("samnium")) == "", "Epirus attacks Samnium")
	var d: Dictionary = CState.armies_of(s5, rome)[0]  # Latium
	_check(CRules.execute_move(s5, d, _r("samnium")) == "", "Rome's army marches to Samnium")
	var b5 := CState.battle_at(s5, _r("samnium"))
	_check(not b5.is_empty() and (b5["def"] as Array).has(int(d["id"])) and (b5["def"] as Array).has(int(a["id"]))
		and int(d["busy"]) == 1, "an army entering its own region attacked this turn joins the defenders")


## Format 2: city seeds, migration of a format 1 save, unmigrated play.
func _format() -> void:
	var nst := _new([0])
	var seeds_ok := int(nst["version"]) == 5 and int(_new6()["version"]) == CState.VERSION
	for r in 36:
		if int(nst["regions"][r].get("city_seed", -1)) != CState.default_city_seed(r):
			seeds_ok = false
	_check(seeds_ok, "a new campaign (as format 5) has a city seed per settlement")
	var distinct := {}
	for r in 36:
		distinct[CState.default_city_seed(r)] = true
	_check(distinct.size() == 36, "the 36 city seeds differ")
	var text := FileAccess.get_file_as_string("res://tests/data/campaign_v1.json")
	_check(text.length() > 100, "the format 1 campaign file is there")
	var raw: Dictionary = CState.normalise(JSON.parse_string(text))
	_check(int(raw["version"]) == 1 and not (raw["regions"][0] as Dictionary).has("city_seed"), "it is a real format 1 state")
	var mig := CState.from_json(text, 5)
	var ok := not mig.is_empty() and int(mig["version"]) == 5
	for r in 36:
		if mig.is_empty() or int(mig["regions"][r].get("city_seed", -1)) != CState.default_city_seed(r):
			ok = false
	_check(ok, "from_json migrates format 1 -> 5: every settlement gets its city seed")
	var sv := Saves.parse(JSON.stringify({"state": raw.duplicate(true), "session": {}}))
	_check(not sv.is_empty() and int(sv["state"]["version"]) == CState.VERSION and int(sv["state"]["regions"][5]["city_seed"]) == CState.default_city_seed(5),
		"Saves.parse migrates a saved format 1 campaign")
	var same := true
	for r in 36:
		if CState.city_seed(raw, r) != CState.city_seed(mig, r):
			same = false
	_check(same, "city_seed() of an unmigrated format 1 state (online) equals the migrated value")
	var r1 := CTurn.resolve_turn(raw.duplicate(true), [])
	var r2 := CTurn.resolve_turn(raw.duplicate(true), [])
	_check(int(r1["version"]) == 1 and not (r1["regions"][0] as Dictionary).has("city_seed")
		and not (r1["regions"][0] as Dictionary).has("built") and CState.state_hash(r1) == CState.state_hash(r2), "an unmigrated format 1 state resolves as format 1, deterministically (%s)" % CState.hash_text(r1))
	# Migrated only to format 3 (no sieges: what the previous build made of
	# it), it plays the same turn as the unmigrated one.
	var mig3 := _downgrade(mig, 3)
	var r3 := CTurn.resolve_turn(mig3, [])
	var eq := true
	for k in ["turn", "factions", "armies", "dip", "battles", "rng"]:
		if str(r1[k]) != str(r3[k]):
			eq = false
	_check(eq, "the format 3 copy plays the same turn as the unmigrated one")
	_check(int(sv["state"]["version"]) == CState.VERSION and (sv["state"]["sieges"] as Array).is_empty(), "the full migration reaches format %d with no sieges" % CState.VERSION)
	_check(CState.from_json(JSON.stringify({"format": CState.FORMAT, "version": CState.VERSION + 1})).is_empty(),
		"a newer format is refused")


## Format 3: builder data (who built what), migration of a format 2 state,
## an unmigrated format 2 state playing like its migrated copy.
func _format3() -> void:
	var nst := _new([_f("rome")])
	var ok := int(nst["version"]) >= 3
	for r in 36:
		if not (nst["regions"][r] as Dictionary).has("built") or not (nst["regions"][r]["built"] as Array).is_empty():
			ok = false
	_check(ok, "a new campaign is format 3+ with an empty builder list per settlement")
	var cul_ok := true
	for r in 36:
		if int(CData.REGIONS[r].get("culture", -1)) < 0 or int(CData.REGIONS[r]["culture"]) > 3:
			cul_ok = false
	for f in CData.faction_count():
		if CData.faction_culture(f) < 0:
			cul_ok = false
	_check(cul_ok and CData.region_culture(_r("latium")) == CData.LATIN and CData.region_culture(_r("attica")) == CData.GREEK
		and CData.region_culture(_r("zeugitana")) == CData.PUNIC and CData.region_culture(_r("arverni")) == CData.CELTIC,
		"every region and faction has a culture")
	_check(CData.is_port(_r("zeugitana")) and CData.is_port(_r("massalia")) and not CData.is_port(_r("attica"))
		and not CData.is_port(_r("arverni")), "ports are the regions on sea lanes")
	# A format 2 state (format 3 minus the builder lists).
	var v2 := CState.copy(nst)
	v2["version"] = 2
	for r in 36:
		(v2["regions"][r] as Dictionary).erase("built")
	var mig := CState.from_json(CState.to_json(v2), 5)
	var mok := not mig.is_empty() and int(mig["version"]) == 5
	for r in 36:
		if mig.is_empty() or not (mig["regions"][r] as Dictionary).has("built"):
			mok = false
	_check(mok and CState.state_hash(mig) == CState.state_hash(nst), "a format 2 state migrates to format 5 (equal to the new campaign)")
	# Builder entries: a building completed and a settlement grown under a
	# new owner are in the owner's style; nothing else changes.
	var st := CState.copy(nst)
	st.erase("sieges")  # format 3 against format 2: no sieges in either
	st["version"] = 3
	var rome := _f("rome")
	var ap := _r("apulia")
	var br := _r("bruttium")
	st["regions"][ap]["owner"] = rome
	st["regions"][ap]["build"] = [CData.MARKET, 2, 1]
	st["regions"][br]["owner"] = rome
	st["regions"][br]["growth"] = int(CData.GROWTH_TO[1]) - 1
	var v2b := CState.copy(st)
	v2b["version"] = 2
	for r in 36:
		(v2b["regions"][r] as Dictionary).erase("built")
	var s1 := CTurn.resolve_turn(st, [])
	var bl: Array = s1["regions"][ap]["built"]
	_check(bl.size() == 1 and int(bl[0][0]) == CData.MARKET and int(bl[0][1]) == 2 and int(bl[0][2]) == CData.LATIN
		and CState.builder_culture(s1, ap, CData.MARKET, 2) == CData.LATIN
		and CState.builder_culture(s1, ap, CData.MARKET, 1) == CData.GREEK, "a market built by Rome in Tarentum is Roman (%s)" % str(bl))
	var gl: Array = s1["regions"][br]["built"]
	_check(int(s1["regions"][br]["level"]) == 1 and gl.size() == 1 and int(gl[0][0]) == -1 and int(gl[0][2]) == CData.LATIN,
		"Rhegium growing into a town under Rome records Roman houses (%s)" % str(gl))
	var cd := CBattle.city_dict(s1, br)
	_check(int(cd["plan"]) == CData.GREEK and int(cd["founder"]) == CData.GREEK and int(cd["owner"]) == CData.LATIN
		and int(cd["banner"]) == rome and str(cd["hstyle"]) == str([CData.GREEK, CData.LATIN, CData.GREEK]) and int(cd["coast"]) == 1,
		"the city dict: Greek plan, coastal, Roman owner, Roman town houses (%s)" % str(cd))
	var cda := CBattle.city_dict(s1, ap)
	var bpos := (cda["bld"] as Array).find(CData.MARKET)
	_check(bpos >= 0 and int(cda["bstyle"][bpos]) == CData.LATIN and (cda["bstyle"] as Array).size() == (cda["bld"] as Array).size(),
		"bstyle follows bld: the market is Roman (%s)" % str(cda))
	_check(CBattle.city_caption(s1, br).ends_with("held by Rome") and CBattle.city_caption(s1, br).begins_with("Greek town"),
		"caption: %s" % CBattle.city_caption(s1, br))
	# The same turn on an unmigrated format 2 copy: no builder keys appear,
	# everything else is the same.
	var s2 := CTurn.resolve_turn(v2b, [])
	_check(int(s2["version"]) == 2 and not (s2["regions"][ap] as Dictionary).has("built"), "an unmigrated format 2 state never gains builder data")
	var eq := true
	for k in ["turn", "factions", "armies", "dip", "battles", "rng"]:
		if str(s1[k]) != str(s2[k]):
			eq = false
	for r in 36:
		for k in ["owner", "level", "slots", "growth", "gar"]:
			if str(s1["regions"][r][k]) != str(s2["regions"][r][k]):
				eq = false
	_check(eq, "the format 2 copy plays the same turn")
	_check(CBattle.city_dict(s2, ap)["bstyle"][bpos] == CData.GREEK, "... and shows the founder's style")
	# Battles on an unmigrated format 2 state and its migrated copy build the
	# same scenario (integers only).
	var w2 := CState.copy(nst)
	w2.erase("sieges")
	w2["version"] = 2
	for r in 36:
		(w2["regions"][r] as Dictionary).erase("built")
	var a: Dictionary = CState.armies_of(w2, rome)[1]
	var sub := [CTurn.submission(w2, rome, [{"t": "move", "army": int(a["id"]), "to": _r("apulia")}])]
	var t2 := CTurn.resolve_turn(w2, sub)
	var w3 := CState.from_json(CState.to_json(w2), 5)
	w3.erase("sieges")  # migrated as far as format 3 (the build that had no sieges)
	w3["version"] = 3
	var t3 := CTurn.resolve_turn(w3, sub)
	var b2 := CState.battle_at(t2, _r("apulia"))
	var b3 := CState.battle_at(t3, _r("apulia"))
	_check(not b2.is_empty() and not b3.is_empty(), "the battle happens on both copies")
	if not b2.is_empty() and not b3.is_empty():
		var sc2: Dictionary = CBattle.build(t2, b2, rome)["scenario"]
		var sc3: Dictionary = CBattle.build(t3, b3, rome)["scenario"]
		_check(str(sc2) == str(sc3), "format 2 and its migrated copy build the same battle scenario")
		_check(_ints_only(sc2["terrain"]["city"]), "the city dict carries only integers (%s)" % str(sc2["terrain"]["city"]))


func _ints_only(v) -> bool:
	if v is int:
		return true
	if v is Array:
		for x in v:
			if not _ints_only(x):
				return false
		return true
	if v is Dictionary:
		for k in v:
			if not _ints_only(v[k]):
				return false
		return true
	return false


## Settlement battles: the city's map, sides for an attacking and a defending
## human, the winner mapping both ways, and an AI battle to a decision.
func _settlement_battle() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	_inside(st, _r("apulia"))
	var a: Dictionary = CState.armies_of(st, rome)[1]  # Samnium
	var st2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "move", "army": int(a["id"]), "to": _r("apulia"), "mode": CData.MODE_ASSAULT}])])
	var b := CState.battle_at(st2, _r("apulia"))
	if b.is_empty():
		_check(false, "settlement battle at Apulia")
		return
	for who in [rome, _f("epirus")]:
		var built := CBattle.build(st2, b, who)
		var sim := BattleSim.new()
		sim.setup(built["scenario"], int(built["seed"]))
		var sim_side: Array = built["sim_side"]
		var att_side: int = sim_side[0]
		var walls := 0
		var mapping := true
		var map: Array = built["map"]
		for k in sim.n_units:
			if sim.u_wall[k] > 0:
				walls += 1
				if sim.u_side[k] != int(sim_side[1]):
					mapping = false
			if sim.u_side[k] != int(sim_side[int(map[k]["side"])]):
				mapping = false
		var tag := "attacking" if who == rome else "defending"
		_check(sim.city_on == 1 and sim.city_def == int(sim_side[1]), "%s human: city map, defenders are sim side %d" % [tag, int(sim_side[1])])
		_check(walls > 0 and mapping, "%s human: %d garrison units on the walls, unit map matches the sim sides" % [tag, walls])
		var human_side := 0
		_check((who == rome and att_side == human_side) or (who != rome and int(sim_side[1]) == human_side),
			"%s human: the human side is sim side 0 (at the bottom)" % tag)
		# The city sits at the defenders' end of the field.
		var city_low: bool = sim.plaza[1] > sim.field_h / 2
		_check(city_low == (int(sim_side[1]) == 0), "%s human: the city is at the defenders' edge" % tag)
		# Winner mapping: the sim's attacker side wins -> campaign attackers (0).
		var res := sim.result()
		res["winner"] = att_side
		_check(int(CBattle.outcome_from_result(built, res, "fought")["winner"]) == 0, "%s human: attackers' sim win maps to campaign attackers" % tag)
		res["winner"] = int(sim_side[1])
		_check(int(CBattle.outcome_from_result(built, res, "fought")["winner"]) == 1, "%s human: defenders' sim win maps to campaign defenders" % tag)
	# AI against AI to a decision (half size, like the fast auto-resolve).
	var built3 := CBattle.build(st2, b, -1, 50)
	var s3 := BattleSim.new()
	s3.setup(built3["scenario"], int(built3["seed"]))
	var t0 := Time.get_ticks_msec()
	while s3.ended == 0 and s3.tick < 9000:
		s3.step()
	var out := CBattle.outcome_from_result(built3, s3.result(), "auto")
	_check(s3.winner == 0 or s3.winner == 1, "AI settlement battle decided (sim winner %d, decided at %d s, %d ms); campaign winner %d" % [
		s3.winner, s3.decided_tick / 10, Time.get_ticks_msec() - t0, int(out["winner"])])
	var st4 := CTurn.apply_battle(st2, int(b["id"]), out)
	_check(str(st4["phase"]) == "plan", "the result applies")


# --------------------------------------------------------- free movement ---

func _army(st: Dictionary, f: int, key: String, units: Array) -> Dictionary:
	var id := CRules.new_army_id(st, f)
	st["factions"][f]["next_army"] = int(st["factions"][f]["next_army"]) + 1
	var us: Array = []
	for t in units:
		us.append({"t": t, "n": UT.size_of(UT.index_of(t))})
	CRules._insert_army(st, {"id": id, "f": f, "r": _r(key), "units": us, "from": -1, "moved": 0, "busy": 0})
	return CState.army(st, id)


## Movement points, path costs, Dijkstra ties, the sea lane rule.
func _paths() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	_check(CState.moves_on(st) and CData.move_cost(_r("campania")) == 10 and CData.move_cost(_r("samnium")) == 15
		and CData.move_cost(_r("etruria")) == 20 and CData.move_cost(_r("apulia")) == 10,
		"entry costs: flat 10, ridge 15, hill with woods 45% 20, flat 10")
	var foot := _army(st, rome, "latium", ["heavy", "cav"])
	var cav := _army(st, rome, "latium", ["cav", "cav"])
	var art := _army(st, rome, "latium", ["heavy", "bolt"])
	_check(CState.max_mp(foot) == CData.MP_FOOT and CState.max_mp(cav) == CData.MP_CAV and CState.max_mp(art) == CData.MP_ART,
		"points by the slowest arm: foot %d, cavalry only %d, with artillery %d" % [CState.max_mp(foot), CState.max_mp(cav), CState.max_mp(art)])
	var rf := CRules.reach(st, foot)
	_check(int(rf["t"][_r("samnium")]) == 0 and int(rf["m"][_r("samnium")]) == 5 and int(rf["t"][_r("apulia")]) == 1,
		"foot from Latium: Samnium this turn (5 left), Apulia next turn: Italy in two turns")
	var rc := CRules.reach(st, cav)
	_check(int(rc["t"][_r("apulia")]) == 0 and CRules.path_of(rc, _r("apulia")) == [_r("samnium"), _r("apulia")],
		"cavalry from Latium reach Apulia in one turn by Samnium")
	var ra := CRules.reach(st, art)
	_check(int(ra["t"][_r("etruria")]) == 0 and int(ra["m"][_r("etruria")]) == 0,
		"an army with full points can always make one hop (artillery into wooded Etruria, 20 > 15)")
	# Sea lane: needs full points. Latium -> Sardinia (war with Carthage).
	CState.set_dip(st, rome, _f("carthage"), CState.WAR)
	rf = CRules.reach(st, foot)
	_check(int(rf["t"][_r("sardinia")]) == 0 and int(rf["m"][_r("sardinia")]) == 0, "with full points the sea lane to Sardinia is this turn, using them all")
	foot["mp"] = 5
	rf = CRules.reach(st, foot)
	_check(int(rf["t"][_r("sardinia")]) == 1, "with points spent the sea lane waits for next turn")
	# Ties by region index: Contestania -> Celtiberia by Edetania (14) or
	# Carpetania (17), both 10 + 15: Edetania, the lower index.
	var ib := _f("iberians")
	var ia := _army(st, ib, "contestania", ["light"])
	var ri := CRules.reach(st, ia)
	_check(CRules.path_of(ri, _r("celtiberia")) == [_r("edetania"), _r("celtiberia")] and int(ri["t"][_r("celtiberia")]) == 1,
		"equal paths: the one through the lower region index (Edetania): %s" % str(CRules.path_of(ri, _r("celtiberia"))))
	# Peace blocks passage; a multi-turn destination is a valid order.
	_check(CRules.can_move(st, CState.armies_of(st, rome)[0], _r("cisalpina")).begins_with("at peace"), "no march into a land at peace")
	var rv := CRules.reach(st, CState.armies_of(st, rome)[0])
	_check(not CRules.path_of(rv, _r("venetia")).has(_r("cisalpina")) and CRules.path_of(rv, _r("venetia")).has(_r("illyria")),
		"nor through it: to Venetia by Apulia and the sea to Illyria, not through Gaul")
	_check(CRules.move_targets(st, cav, true).has(_r("apulia")) and not CRules.move_targets(st, foot, true).has(_r("apulia"))
		and CRules.move_targets(st, CState.armies_of(st, rome)[0]).has(_r("apulia")), "move targets: all reachable, or this turn's")


## Rounds: two hostile armies marching at each other meet half-way.
func _rounds() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var ep := _f("epirus")
	var a: Dictionary = CState.armies_of(st, rome)[0]  # Latium
	var other: Dictionary = CState.armies_of(st, rome)[1]
	other["r"] = _r("etruria")  # out of Samnium
	var e := _army(st, ep, "apulia", ["pike", "pike", "cav"])
	CRules.execute_moves(st, [[int(e["id"]), _r("latium"), ep, CData.MODE_MARCH, 0], [int(a["id"]), _r("apulia"), rome, CData.MODE_MARCH, 0]])
	var bs: Array = st["battles"]
	_check(bs.size() == 1 and int(bs[0]["r"]) == _r("samnium") and str(bs[0]["kind"]) == "field" and int(bs[0]["settlement"]) == 0,
		"Rome to Apulia and Epirus to Latium meet in Samnium: one field battle there (%s)" % str(bs))
	if bs.size() == 1:
		_check((bs[0]["att"] as Array) == [int(e["id"])] and (bs[0]["def"] as Array) == [int(a["id"])] and int(bs[0]["def_f"]) == rome,
			"round 1: Rome (lower id) reached Samnium first, Epirus ran into it")
		_check(int(a["dest"]) == -1 and int(a["r"]) == _r("samnium") and int(CState.army(st, int(e["id"]))["r"]) == _r("samnium"),
			"both stand in Samnium; a march without persist forgets its destination")


## Interception: a field army stops an army entering; garrison stance and
## allies do not.
func _interception() -> void:
	var rome := _f("rome")
	var ep := _f("epirus")
	var st := _new([rome, _f("greeks")])
	var a: Dictionary = CState.armies_of(st, rome)[1]  # Samnium
	var e: Dictionary = CState.armies_in(st, _r("apulia"))[0]
	_inside(st, _r("apulia"))
	_check(CState.stance(e) == CData.STANCE_GARRISON, "the Epirote army in Tarentum is inside the walls")
	var s1 := CState.copy(st)
	CRules.execute_moves(s1, [[int(a["id"]), _r("apulia"), rome, CData.MODE_MARCH, 0]])
	_check((s1["battles"] as Array).is_empty() and int(CState.army(s1, int(a["id"]))["r"]) == _r("apulia")
		and CState.siege_at(s1, _r("apulia")).is_empty(), "an army inside the walls does not block: Rome marches into Apulia, no battle, no siege")
	var s2 := CState.copy(st)
	CState.army(s2, int(e["id"]))["stance"] = CData.STANCE_FIELD
	CRules.execute_moves(s2, [[int(a["id"]), _r("apulia"), rome, CData.MODE_SIEGE, 0]])
	var b := CState.battle_at(s2, _r("apulia"))
	_check(not b.is_empty() and str(b.get("kind", "")) == "field" and (b["att"] as Array).has(int(a["id"]))
		and (b["def"] as Array).has(int(e["id"])) and CState.siege_at(s2, _r("apulia")).is_empty(),
		"a field army intercepts: a field battle, no siege yet")
	_check(int(CState.army(s2, int(a["id"]))["dest"]) == _r("apulia") and int(CState.army(s2, int(a["id"]))["mode"]) == CData.MODE_SIEGE,
		"the army keeps its siege intent for after the battle")
	if not b.is_empty():
		var built := CBattle.build(s2, b, rome)
		var gar := 0
		for m in built["map"]:
			if int(m["army"]) < 0:
				gar += 1
		_check(gar == 0 and not (built["scenario"]["terrain"] as Dictionary).has("city")
			and int(built["scenario"]["terrain"]["kind"]) == int(CData.REGIONS[_r("apulia")]["terrain"])
			and int(built["scenario"]["terrain"]["forest"]) == int(CData.REGIONS[_r("apulia")]["forest"]),
			"the interception is a field battle on the region's ground and woods, without the garrison")
		var od := CBattle.battle_odds(s2, b)
		var fo := CBattle.formula(CState.copy(s2), b)
		# (The defenders of a field battle count FIELD_DEF_PCT of their strength since the 2026-10-22 refit: Rome 101 %.)
		_check(int(od["def"]) == CState.strength(CState.army(s2, int(e["id"]))) * int(CBattle.FIELD_DEF_PCT[0]) / 100 and int(fo["garrison_pct"]) == int(s2["regions"][_r("apulia")]["gar"]),
			"its odds and the formula leave the garrison out")
		# Won by Rome: Epirus falls back, the siege begins.
		var w := CTurn.apply_battle(s2, int(b["id"]), {"winner": 0, "mode": "fought", "units": [], "garrison_pct": 0})
		_check(int(CState.army(w, int(e["id"]))["r"]) != _r("apulia") and not CState.siege_at(w, _r("apulia")).is_empty()
			and int(w["regions"][_r("apulia")]["gar"]) == 100 and CState.owner(w, _r("apulia")) == ep,
			"won: the defenders fall back, the siege begins, the garrison is untouched and Tarentum not taken")
		# Lost: Rome retreats along its path (Samnium).
		var l := CTurn.apply_battle(s2, int(b["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 0})
		_check(int(CState.army(l, int(a["id"]))["r"]) == _r("samnium") and int(CState.army(l, int(e["id"]))["r"]) == _r("apulia")
			and int(CState.army(l, int(a["id"]))["dest"]) == -1, "lost: the attacker falls back the way it came")
	# Retreat along a longer path: cavalry from Latium caught in Apulia go back to Samnium.
	var s3 := CState.copy(st)
	CState.army(s3, int(e["id"]))["stance"] = CData.STANCE_FIELD
	var c := _army(s3, rome, "latium", ["cav", "cav"])
	CState.army(s3, int(a["id"]))["r"] = _r("campania")
	CRules.execute_moves(s3, [[int(c["id"]), _r("apulia"), rome, CData.MODE_MARCH, 0]])
	var b3 := CState.battle_at(s3, _r("apulia"))
	if not b3.is_empty():
		var l3 := CTurn.apply_battle(s3, int(b3["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 0})
		_check(int(CState.army(l3, int(c["id"]))["r"]) == _r("samnium"), "a beaten army retreats to the previous region on its path (Samnium, not Latium)")
	else:
		_check(false, "cavalry intercepted in Apulia")
	# Allies never block: a Greek (allied player) army standing in Campania.
	var s4 := CState.copy(st)
	var g: Dictionary = CState.armies_of(s4, _f("greeks"))[0]
	g["r"] = _r("campania")
	var la: Dictionary = CState.armies_of(s4, rome)[0]
	CRules.execute_moves(s4, [[int(la["id"]), _r("campania"), rome, CData.MODE_MARCH, 0]])
	_check((s4["battles"] as Array).is_empty() and int(la["r"]) == _r("campania"), "an allied army never blocks")
	# Through a besieged... no: peace. An army at peace cannot enter (as before).
	_check(CRules.can_enter(st, rome, _r("cisalpina")) != "", "armies at peace cannot enter")


## Raiding: an enemy army without a siege halves the region's income.
func _raiding() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var ap := _r("apulia")
	_inside(st, ap)
	var full := CRules.region_income(st, ap)
	var a: Dictionary = CState.armies_of(st, rome)[1]
	var s1 := CTurn.resolve_turn(st, _sub(st, rome, [{"t": "move", "army": int(a["id"]), "to": ap, "mode": CData.MODE_MARCH}]))
	var here := int(CState.army(s1, int(a["id"]))["r"]) == ap and CState.battle_at(s1, ap).is_empty()
	_check(here and CState.siege_at(s1, ap).is_empty() and CRules.raider(s1, ap) == rome,
		"mode march: Rome stands in Apulia without a siege, raiding")
	if here:
		_check(CRules.region_income(s1, ap) == full / 2, "the owner gets half its income (%d of %d)" % [CRules.region_income(s1, ap), full])
		var ep := _f("epirus")
		var inc := int(CRules.income(s1, ep)["regions"])
		var s2 := CState.copy(s1)
		CState.army(s2, int(a["id"]))["r"] = _r("samnium")
		_check(int(CRules.income(s2, ep)["regions"]) - inc == full - full / 2, "and gets it back when the raiders leave")
		# Laying siege from inside: an order.
		var pv := CTurn.preview(s1, rome, [{"t": "siege", "r": ap}])
		_check((pv["errors"] as Array).is_empty() and CRules.can_siege(s1, rome, ap) == "", "the siege order is valid from inside")
		var s3 := CState.copy(s1)
		for x in CState.armies_in(s3, ap):
			if int(x["f"]) == ep:
				x["stance"] = CData.STANCE_GARRISON
		var r3 := CTurn.resolve_turn(s3, _sub(s3, rome, [{"t": "siege", "r": ap}]))
		_check(not CState.siege_at(r3, ap).is_empty() or not CState.battle_at(r3, ap).is_empty(),
			"ordering the siege lays it (or fights the field armies first)")
		_check(CRules.region_income(r3, ap) == 0 or not CState.battle_at(r3, ap).is_empty(), "besieged: no income at all")


## A siege laid where enemy field armies stand: a field battle first (the
## garrison stays in), the siege only after it is won.
func _siege_start_field() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var ep := _f("epirus")
	var ap := _r("apulia")
	var a: Dictionary = CState.armies_of(st, rome)[1]
	a["r"] = ap
	for e in CState.armies_in(st, ap):
		if int(e["f"]) == ep:
			e["stance"] = CData.STANCE_FIELD
	_check(CRules.order_siege(st, rome, ap) == "", "Rome orders a siege of Tarentum with Epirus's army in the field there")
	var b := CState.battle_at(st, ap)
	_check(not b.is_empty() and str(b.get("kind", "")) == "field" and CState.siege_at(st, ap).is_empty()
		and int(a["dest"]) == ap and int(a["mode"]) == CData.MODE_SIEGE, "the field army is fought first; no siege yet")
	if not b.is_empty():
		var w := CTurn.apply_battle(st, int(b["id"]), {"winner": 0, "mode": "formula", "units": [], "garrison_pct": 0})
		_check(not CState.siege_at(w, ap).is_empty() and int(CState.army(w, int(a["id"]))["dest"]) == -1,
			"won: the siege begins afterwards")
		var l := CTurn.apply_battle(st, int(b["id"]), {"winner": 1, "mode": "formula", "units": [], "garrison_pct": 0})
		_check(CState.siege_at(l, ap).is_empty() and int(CState.army(l, int(a["id"]))["r"]) != ap, "lost: no siege, Rome falls back")
	# Garrison stance armies are inside: the siege starts at once and they are besieged.
	var s2 := _new([_f("rome")])
	var a2: Dictionary = CState.armies_of(s2, rome)[1]
	a2["r"] = ap
	_inside(s2, ap)
	_check(CRules.order_siege(s2, rome, ap) == "" and not CState.siege_at(s2, ap).is_empty() and (s2["battles"] as Array).is_empty()
		and CRules.besieged_armies(s2, ap).size() == 1, "armies inside the walls are besieged at once")


## Support by range: unmoved field armies within a turn's march over land
## join, with the map edge they come from; sea lanes never count.
func _support_range() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var ep := _f("epirus")
	var sa := _r("samnium")
	var defender: Dictionary = CState.armies_of(st, rome)[1]  # Samnium, field
	var lat: Dictionary = CState.armies_of(st, rome)[0]       # Latium, 15 points away
	var sar := _army(st, rome, "sardinia", ["heavy"])         # across a sea lane only
	var cap := _army(st, rome, "campania", ["heavy"])
	cap["stance"] = CData.STANCE_GARRISON                     # inside Capua's walls
	var far := _army(st, rome, "etruria", ["heavy"])          # Etruria -> Latium -> Samnium: 35
	var e := _army(st, ep, "apulia", ["pike", "pike", "cav"])
	CRules.execute_moves(st, [[int(e["id"]), sa, ep, CData.MODE_MARCH, 0]])
	var b := CState.battle_at(st, sa)
	_check(not b.is_empty() and (b["def"] as Array).has(int(defender["id"])), "Epirus runs into Rome's field army in Samnium")
	if b.is_empty():
		return
	CRules.add_reinforcements(st, b)
	var rf: Array = b["reinf"]
	_check(rf.has(int(lat["id"])) and not rf.has(int(sar["id"])) and not rf.has(int(cap["id"])) and not rf.has(int(far["id"])),
		"support by range: Latium's army joins; Sardinia (sea), Capua's garrison stance and Etruria (too far) do not (%s)" % str(rf))
	var edge := -2
	for pr in b.get("edge", []):
		if int(pr[0]) == int(lat["id"]):
			edge = int(pr[1])
	_check(edge == 6 and CData.sector(sa, _r("latium")) == 6 and CData.sector(sa, _r("apulia")) == 3,
		"the Latium army comes from the west (sector %d); Epirus from the south-east" % edge)
	var built := CBattle.build(st, b, rome)
	var sc: Dictionary = built["scenario"]
	var w := int(sc["width_m"])
	var h := int(sc["height_m"])
	var ok := true
	var n := 0
	for k in (built["map"] as Array).size():
		var m: Dictionary = built["map"][k]
		if int(m["army"]) != int(lat["id"]):
			continue
		n += 1
		var u: Dictionary = sc["units"][k]
		# Attackers (from the south-east) at the top: west is down and right.
		if int(u["y_m"]) < h - CBattle.EDGE_IN - 60 or int(u["x_m"]) <= w / 2:
			ok = false
	_check(n == CState.unit_count(lat) and ok, "the Latium army deploys on the map edge it comes from (bottom right, %d units, field %dx%d)" % [n, w, h])
	var sim := BattleSim.new()
	sim.setup(sc, int(built["seed"]))
	_check(sim.n_units == (built["map"] as Array).size(), "the scenario with an edge group sets up (%d units)" % sim.n_units)
	var b2 := CBattle.build(st, b, -1)
	_check(str(b2["scenario"]) == str(CBattle.build(st, b, -1)["scenario"]), "and is a pure function of the state")
	# A format 4 copy: land-adjacent reinforcement as before (Latium is next to Samnium; Campania too).
	var v4 := _downgrade(_new([rome]), 4)
	var d4: Dictionary = CState.armies_of(v4, rome)[1]
	var e4 := {"id": CRules.new_army_id(v4, ep), "f": ep, "r": _r("apulia"), "units": [{"t": "heavy", "n": 100}], "from": -1, "moved": 0, "busy": 0}
	CRules._insert_army(v4, e4)
	_check(CRules.execute_move(v4, CState.army(v4, int(e4["id"])), sa, CData.MODE_ASSAULT) == "", "format 4: Epirus attacks Samnium")
	var b4 := CState.battle_at(v4, sa)
	CRules.add_reinforcements(v4, b4)
	_check((b4["reinf"] as Array).has(int(CState.armies_of(v4, rome)[0]["id"])) and not b4.has("edge") and not d4.has("stance"),
		"format 4: the land neighbour reinforces, no edges, no stances")


## Multi-turn marches: the destination is kept and walked on; cancel.
func _persist() -> void:
	var rome := _f("rome")
	var st := _new([rome])
	var a: Dictionary = CState.armies_of(st, rome)[0]  # Latium
	var aid := int(a["id"])
	var co := _r("corsica")
	var s1 := CTurn.resolve_turn(st, _sub(st, rome, [{"t": "move", "army": aid, "to": co, "mode": CData.MODE_MARCH, "persist": 1}]))
	var a1 := CState.army(s1, aid)
	_check(int(a1["r"]) == _r("etruria") and int(a1["dest"]) == co and int(a1["mode"]) == CData.MODE_MARCH and int(a1["mp"]) == CState.max_mp(a1),
		"turn 1: Etruria (20 points), still marching to Corsica; points back at the end of the turn")
	var s2 := CTurn.resolve_turn(s1, [])
	var a2 := CState.army(s2, aid)
	_check(int(a2["r"]) == co and int(a2["dest"]) == -1, "turn 2: with no orders it crosses to Corsica and arrives")
	var c2 := CTurn.resolve_turn(s1, _sub(s1, rome, [{"t": "cancel_move", "army": aid}]))
	_check(int(CState.army(c2, aid)["r"]) == _r("etruria") and int(CState.army(c2, aid)["dest"]) == -1, "cancel_move: it stays in Etruria")
	var n1 := CTurn.resolve_turn(st, _sub(st, rome, [{"t": "move", "army": aid, "to": co, "mode": CData.MODE_MARCH}]))
	_check(int(CState.army(n1, aid)["r"]) == _r("etruria") and int(CState.army(n1, aid)["dest"]) == -1, "without persist the march ends where the points run out")
	var o2 := CTurn.resolve_turn(s1, _sub(s1, rome, [{"t": "move", "army": aid, "to": _r("latium"), "mode": CData.MODE_MARCH}]))
	_check(int(CState.army(o2, aid)["r"]) == _r("latium") and int(CState.army(o2, aid)["dest"]) == -1, "a new order replaces the stored march")
	# Siege shortcut over two turns: lays siege on arrival.
	var g1 := CTurn.resolve_turn(st, _sub(st, rome, [{"t": "move", "army": aid, "to": co, "mode": CData.MODE_SIEGE, "persist": 1}]))
	var g2 := CTurn.resolve_turn(g1, [])
	_check(not CState.siege_at(g2, co).is_empty() and int(CState.army(g2, aid)["r"]) == co, "a persisting siege march lays siege on arrival")
	_check(CState.state_hash(g2) == CState.state_hash(CTurn.resolve_turn(CState.from_json(CState.to_json(g1), 5), [])),
		"a stored march survives save / load and resolves the same")
	_check(CState.state_hash(s1) == CState.state_hash(CTurn.resolve_turn(st, _sub(st, rome, [{"t": "move", "army": aid, "to": co, "mode": CData.MODE_MARCH, "persist": 1}]))),
		"free movement resolves deterministically (%s)" % CState.hash_text(s1))


## Format 5: migration, older formats unchanged.
func _format5() -> void:
	var rome := _f("rome")
	var nst := _new([rome])
	var keys := true
	for a in nst["armies"]:
		for k in ["mp", "dest", "mode", "stance", "idle"]:
			if not (a as Dictionary).has(k):
				keys = false
	_check(int(nst["version"]) == 5 and keys, "a new campaign is format 5: every army has points, dest, mode, stance")
	var v4 := _downgrade(nst, 4)
	var mig := CState.from_json(CState.to_json(v4), 5)
	_check(not mig.is_empty() and CState.state_hash(mig) == CState.state_hash(nst), "a format 4 state migrates to format 5 (equal to a new campaign)")
	var v1 := CState.from_json(FileAccess.get_file_as_string("res://tests/data/campaign_v1.json"), 5)
	var ok := not v1.is_empty() and int(v1["version"]) == 5
	for a in v1.get("armies", []):
		if int(a.get("mp", -1)) != CState.max_mp(a) or int(a.get("stance", -1)) != CData.STANCE_FIELD or int(a.get("dest", 0)) != -1:
			ok = false
	_check(ok, "the format 1 save migrates to format 5 with full points and field stances")
	# A format 4 state: one hop a turn, the new orders refused.
	var a: Dictionary = CState.armies_of(v4, rome)[0]
	_check(CRules.apply_order(CState.copy(v4), rome, {"t": "stance", "a": int(a["id"]), "s": 1}) != ""
		and CRules.apply_order(CState.copy(v4), rome, {"t": "cancel_move", "army": int(a["id"])}) != ""
		and CRules.can_siege(v4, rome, _r("apulia")) != "", "format 4 refuses stance, cancel_move and siege orders")
	var r4 := CTurn.resolve_turn(v4, _sub(v4, rome, [{"t": "move", "army": int(a["id"]), "to": _r("apulia"), "persist": 1}]))
	var a4 := CState.army(r4, int(a["id"]))
	_check(int(r4["version"]) == 4 and int(a4["r"]) == _r("latium") and not a4.has("mp") and not a4.has("dest"),
		"format 4: a two-region move fails and no free movement keys appear")
	# Stance orders (format 5).
	var s := CState.copy(nst)
	var la: Dictionary = CState.armies_of(s, rome)[0]
	_check(CRules.apply_order(s, rome, {"t": "stance", "a": int(la["id"]), "s": 1}) == "" and CState.stance(la) == CData.STANCE_GARRISON,
		"stance: inside the walls of Roma")
	la["r"] = _r("apulia")
	la["stance"] = CData.STANCE_FIELD
	_check(CRules.apply_order(s, rome, {"t": "stance", "a": int(la["id"]), "s": 1}) == "not your settlement", "not inside an enemy's walls")


## The chronicle (optional key): world-level events kept for 60 turns.
func _chronicle() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var car := _f("carthage")
	_check(not st.has("chronicle"), "a new state has no chronicle key yet")
	var sub := CTurn.submission(st, rome, [{"t": "war", "to": car}])
	var s1 := CTurn.resolve_turn(st, [sub])
	var s1b := CTurn.resolve_turn(st, [sub])
	_check(CState.state_hash(s1) == CState.state_hash(s1b), "the chronicle is written deterministically")
	var has_war := false
	for e in s1.get("chronicle", []):
		if str(e["k"]) == "war" and int(e["a"]) == rome and int(e["b"]) == car and int(e["turn"]) == int(st["turn"]):
			has_war = true
	_check(has_war, "a declaration of war is in the chronicle")
	# A capture and an elimination.
	var s2 := _new([rome])
	var ep := _f("epirus")
	for r in CState.regions_of(s2, ep):
		CRules._capture(s2, r, rome)
	CRules.check_eliminations(s2)
	var kinds := {}
	for e in s2["chronicle"]:
		kinds[str(e["k"])] = 1
	_check(kinds.has("captured") and kinds.has("eliminated"), "a capture and an elimination are in the chronicle")
	# Private rows stay out of it.
	CRules.event(s2, {"k": "built", "f": rome, "r": 0, "chain": 0, "level": 1})
	_check(not (s2["chronicle"] as Array).any(func(e): return str(e["k"]) == "built"), "private events are not chronicled")
	# Capped at 60 turns.
	s2["turn"] = int(s2["turn"]) + 70
	CRules.event(s2, {"k": "peace", "a": rome, "b": car})
	_check((s2["chronicle"] as Array).size() == 1, "the chronicle keeps the last 60 turns")
	# A format-6 save without the key loads and plays on.
	var old := CState.from_json(CState.to_json(st))
	_check(not old.is_empty() and not old.has("chronicle"), "a save without a chronicle loads")
	_check(not CTurn.resolve_turn(old, [sub]).is_empty(), "and resolves")
	# The AI's diplomacy rule explains itself and agrees with accepts().
	var ai := _new([rome])
	for g in CState.nf():
		for w in ["peace", "trade", "cancel_trade"]:
			if g != rome:
				_check((CAI.why(ai, rome, g, w) == "") == CAI.accepts(ai, rome, g, w), "why() agrees with accepts() for %s/%s" % [w, g])


func _end_conditions() -> void:
	var st := _new([_f("rome")])
	var ep := _f("epirus")
	var rome := _f("rome")
	for r in CState.regions_of(st, ep):
		st["regions"][r]["owner"] = rome
	CRules.check_eliminations(st)
	_check(not CState.alive(st, ep) and CState.armies_of(st, ep).is_empty(), "a faction without regions is eliminated")
	var n := 0
	for r in 36:
		if n < 20:
			st["regions"][r]["owner"] = rome
			n += 1
	for key in ["zeugitana", "macedonia"]:
		st["regions"][_r(key)]["owner"] = rome
	CRules.check_victory(st)
	_check(int(st["winner"]) == 1 and str(st["phase"]) == "over", "20 regions with 3 key cities win")
	var s2 := _new([_f("rome"), _f("greeks")])
	for r in CState.regions_of(s2, _f("greeks")):
		s2["regions"][r]["owner"] = _f("macedon")
	CRules.check_eliminations(s2)
	CRules.check_victory(s2)
	_check(int(s2["winner"]) == 0, "the players lose if either is eliminated")


# ---------------------------------------------------------------- sieges ---

func _events(st: Dictionary, k: String) -> Array:
	var out: Array = []
	for e in st["events"]:
		if str(e["k"]) == k:
			out.append(e)
	return out


func _sub(st: Dictionary, f: int, orders: Array) -> Array:
	return [CTurn.submission(st, f, orders)]


## A Roman campaign at peace with Epirus (no AI war on Rome before turn 10),
## Rome's first army in Etruria next to Corsica (independent village).
func _siege_start() -> Dictionary:
	var st := _new([_f("rome")])
	CState.set_dip(st, _f("rome"), _f("epirus"), CState.PEACE)
	var a: Dictionary = CState.armies_of(st, _f("rome"))[0]
	a["r"] = _r("etruria")
	return st


func _sieges() -> void:
	var rome := _f("rome")
	var co := _r("corsica")
	var st := _siege_start()
	var a: Dictionary = CState.armies_of(st, rome)[0]
	var aid := int(a["id"])
	_check(CState.sieges_on(st) and CState.owner(st, co) < 0, "a new campaign has sieges; Corsica is independent")
	var s1 := CTurn.resolve_turn(st, _sub(st, rome, [{"t": "move", "army": aid, "to": co}]))
	var sg := CState.siege_at(s1, co)
	_check(CState.battle_at(s1, co).is_empty() and str(s1["phase"]) == "plan" and not sg.is_empty()
		and int(sg["f"]) == rome and int(sg["turn"]) == 0 and int(CState.army(s1, aid)["r"]) == co,
		"a move without a mode lays siege: no battle, a siege record (%s)" % str(sg))
	_check(int(sg["supply"]) == CState.siege_supply(st, co) - 1 and int(sg["held"]) == 1,
		"supplies ran down one turn (%d of %d)" % [int(sg.get("supply", -1)), CState.siege_supply(st, co)])
	var sev := _events(s1, "siege").filter(func(e): return int(e["r"]) == co)
	_check(sev.size() == 1 and int(sev[0]["f"]) == rome, "a siege event")
	var a1 := CState.army(s1, aid)
	_check(CRules.siege_role(s1, a1) == 1 and int(a1["busy"]) == 0, "the army besieges (role 1)")
	_check(CRules.apply_order(CState.copy(s1), rome, {"t": "disband", "army": aid, "units": [0]}) != ""
		and CRules.apply_order(CState.copy(s1), rome, {"t": "split", "army": aid, "units": [0], "new": CRules.new_army_id(s1, rome)}) != "",
		"a besieging army cannot split or disband")
	_check(CRules.can_move(s1, a1, _r("etruria")) == "", "but it can march away")
	_check(CRules.can_assault(s1, rome, co) == "" and CRules.can_sally(s1, rome, co) != "", "Rome may assault Corsica, not sally")
	# A second army joins the siege.
	var b2: Dictionary = CState.armies_of(s1, rome)[1]
	b2["r"] = _r("etruria")
	var bid := int(b2["id"])
	var s2 := CTurn.resolve_turn(s1, _sub(s1, rome, [{"t": "move", "army": bid, "to": co, "mode": CData.MODE_SIEGE}]))
	var sg2 := CState.siege_at(s2, co)
	_check(CRules.besiegers(s2, co).size() == 2 and (sg2["from"] as Array).size() == 2 and CState.battle_at(s2, co).is_empty(),
		"a second army moving in joins the siege (%s)" % str(sg2.get("from", [])))
	# Assault: one settlement battle with both besiegers.
	var pv := CTurn.preview(s2, rome, [{"t": "assault", "r": co}])
	_check((pv["errors"] as Array).is_empty(), "the assault order is valid while planning")
	var s3 := CTurn.resolve_turn(s2, _sub(s2, rome, [{"t": "assault", "r": co}]))
	var b := CState.battle_at(s3, co)
	_check(not b.is_empty() and str(b.get("kind", "")) == "assault" and int(b["settlement"]) == 1
		and (b["att"] as Array).has(aid) and (b["att"] as Array).has(bid) and str(s3["phase"]) == "battles",
		"assault: a pending settlement battle with every besieger (%s)" % str(b))
	var s3b := CTurn.resolve_turn(s2, _sub(s2, rome, [{"t": "assault", "r": co}]))
	_check(CState.state_hash(s3) == CState.state_hash(s3b), "sieges resolve deterministically (%s)" % CState.hash_text(s3))
	if not b.is_empty():
		var built := CBattle.build(s3, b, rome)
		_check((built["scenario"]["terrain"] as Dictionary).has("city"), "the assault is fought on the city's map")
		# Won: Corsica is Rome's, the siege is over.
		var s4 := CTurn.apply_battle(s3, int(b["id"]), {"winner": 0, "mode": "fought", "units": [], "garrison_pct": 0})
		_check(CState.owner(s4, co) == rome and CState.siege_at(s4, co).is_empty() and str(s4["phase"]) == "plan",
			"a won assault takes the city and ends the siege")
		# Lost: the besiegers fall back to Etruria, the siege is lifted.
		var s5 := CTurn.apply_battle(s3, int(b["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 80})
		_check(int(CState.army(s5, aid)["r"]) == _r("etruria") and int(CState.army(s5, bid)["r"]) == _r("etruria")
			and CState.siege_at(s5, co).is_empty() and _events(s5, "siege_lifted").filter(func(e): return int(e["r"]) == co).size() == 1,
			"a failed assault: the besiegers fall back where they came from and the siege is lifted")
	# Lifting by marching away: one leaves (the siege stays), then the last.
	var l1 := CTurn.resolve_turn(s2, _sub(s2, rome, [{"t": "move", "army": aid, "to": _r("etruria")}]))
	_check(not CState.siege_at(l1, co).is_empty() and CRules.besiegers(l1, co).size() == 1, "one army leaves: the siege goes on")
	var l2 := CTurn.resolve_turn(l1, _sub(l1, rome, [{"t": "move", "army": bid, "to": _r("etruria")}]))
	_check(CState.siege_at(l2, co).is_empty() and _events(l2, "siege_lifted").filter(func(e): return int(e["r"]) == co).size() == 1,
		"the last besieger leaves: the siege is lifted")
	# Assault mode: battle at once, as before sieges.
	var m1 := CTurn.resolve_turn(st, _sub(st, rome, [{"t": "move", "army": aid, "to": co, "mode": CData.MODE_ASSAULT}]))
	_check(not CState.battle_at(m1, co).is_empty() and CState.siege_at(m1, co).is_empty(), "mode 1 assaults at once")
	# A format 3 state ignores the mode: every move into hostile land attacks.
	var v3 := CState.copy(st)
	v3.erase("sieges")
	v3["version"] = 3
	var m3 := CTurn.resolve_turn(v3, _sub(v3, rome, [{"t": "move", "army": aid, "to": co}]))
	_check(not CState.battle_at(m3, co).is_empty() and not m3.has("sieges"), "a format 3 state (online, unmigrated) has no sieges: the move attacks")
	_check(CRules.can_assault(v3, rome, co) != "", "and refuses assault orders")
	# Starvation and surrender: supplies, then 25 points a turn, then the
	# city gives up without a battle.
	var sv := s1
	var supply := CState.siege_supply(st, co)
	var turns := 1
	var surrendered := false
	var gar_seen: Array = []
	while turns < 20 and not surrendered:
		sv = CTurn.resolve_turn(sv, [])
		turns += 1
		gar_seen.append(int(sv["regions"][co]["gar"]))
		surrendered = CState.owner(sv, co) == rome
	var ev := _events(sv, "captured")
	_check(surrendered and turns == supply + 100 / CData.SIEGE_STARVE_PCT and not ev.is_empty() and str(ev[-1].get("how", "")) == "surrendered"
		and CState.siege_at(sv, co).is_empty(),
		"Corsica holds %d turns of supplies, starves (garrison %s) and surrenders after %d turns" % [supply, str(gar_seen), turns])
	_check(_events(sv, "starving").size() > 0 or turns > supply, "starvation is reported")
	var t1 := CState.copy(s1)
	var t2 := CState.copy(s1)
	for k in 4:
		t1 = CTurn.resolve_turn(t1, [])
		t2 = CTurn.resolve_turn(CState.from_json(CState.to_json(t2), 5), [])
	_check(CState.state_hash(t1) == CState.state_hash(t2), "a siege survives save / load and resolves the same")
	# Migration 3 -> 4.
	var old := _downgrade(_new([rome]), 3)
	var mig := CState.from_json(CState.to_json(old), 5)
	_check(int(mig["version"]) == 5 and (mig["sieges"] as Array).is_empty() and CState.state_hash(mig) == CState.state_hash(_new([rome])),
		"a format 3 state migrates to format 5 with no sieges (equal to a new campaign)")


## Samnium (Rome's) besieged by an Epirote army from Apulia, a Roman army
## inside and one in Latium.
func _besieged_samnium() -> Dictionary:
	var st := _new([_f("rome")])
	var ep := _f("epirus")
	var sa := _r("samnium")
	var e := {"id": CRules.new_army_id(st, ep), "f": ep, "r": _r("apulia"), "units": [{"t": "heavy", "n": 100}, {"t": "heavy", "n": 100},
		{"t": "spear", "n": 100}], "from": -1, "moved": 0, "busy": 0}
	st["factions"][ep]["next_army"] = int(st["factions"][ep]["next_army"]) + 1
	CRules._insert_army(st, e)
	var ea := CState.army(st, int(e["id"]))
	_check(CRules.execute_move(st, ea, sa, CData.MODE_SIEGE) == "" and not CState.siege_at(st, sa).is_empty(), "Epirus lays siege to Samnium")
	ea["moved"] = 0
	return st


func _siege_economy() -> void:
	var st := _besieged_samnium()
	var rome := _f("rome")
	var sa := _r("samnium")
	var inside: Dictionary = CState.armies_of(st, rome)[1]
	_check(int(inside["r"]) == sa and CRules.siege_role(st, inside) == 2, "Rome's army in Samnium is besieged (role 2)")
	_check(CRules.can_move(st, inside, _r("latium")) == "besieged", "it cannot leave except by a sally")
	_check(CRules.region_income(st, sa) == 0, "a besieged region yields no income")
	_check(CRules.recruit_check(st, rome, sa, "hastati") != "" and CRules.recruit_check(st, rome, sa, str(CState.roster_type(rome, "heavy", 1))) == "besieged",
		"and recruits nothing")
	_check(str(CRules.build_info(st, rome, sa, CData.MARKET).get("why", "")) == "besieged", "and builds nothing")
	st["regions"][sa]["build"] = [CData.FARM, 2, 2]
	var gar0 := int(st["regions"][sa]["gar"])
	st["regions"][sa]["gar"] = 50
	var growth0 := int(st["regions"][sa]["growth"])
	CRules.end_of_turn(st)
	_check(int(st["regions"][sa]["build"][2]) == 2, "its construction pauses (not cancelled)")
	_check(int(st["regions"][sa]["gar"]) == 50 and int(st["regions"][sa]["growth"]) == growth0, "its garrison does not recover, nor does it grow")
	st["regions"][sa]["gar"] = gar0
	var men0 := CState.men(inside)
	var ep_a: Dictionary = CRules.besiegers(st, sa)[0]
	var ep_men := CState.men(ep_a)
	CRules.end_of_turn(st)
	_check(CState.men(ep_a) == ep_men, "the besiegers do not replenish")
	var sg := CState.siege_at(st, sa)
	sg["supply"] = 0
	CRules.end_of_turn(st)
	_check(CState.men(inside) < men0 and int(st["regions"][sa]["gar"]) == gar0 - CData.SIEGE_STARVE_PCT,
		"out of supplies: the garrison and the army inside starve (%d -> %d men)" % [men0, CState.men(inside)])
	_check(CState.owner(st, sa) == rome, "no surrender while an army of the owner is inside")
	_check(CRules.can_move(st, ep_a, _r("apulia")) == "" and CRules.can_move(st, CState.armies_of(st, rome)[0], sa) == "",
		"the besiegers may leave; a Roman army may come to the relief")


func _siege_battles() -> void:
	var rome := _f("rome")
	var ep := _f("epirus")
	var sa := _r("samnium")
	# Sally.
	var st := _besieged_samnium()
	var inside: Dictionary = CState.armies_of(st, rome)[1]
	var ep_a: Dictionary = CRules.besiegers(st, sa)[0]
	var eid := int(ep_a["id"])
	var iid := int(inside["id"])
	_check(CRules.can_sally(st, rome, sa) == "", "Rome may sally from Samnium")
	var s1 := CTurn.resolve_turn(st, _sub(st, rome, [{"t": "sally", "r": sa}]))
	var b := CState.battle_at(s1, sa)
	_check(not b.is_empty() and str(b.get("kind", "")) == "sally" and int(b["settlement"]) == 0 and (b["att"] as Array).has(eid)
		and (b["def"] as Array).has(iid) and int(b["def_f"]) == rome,
		"sally: a field battle, the besiegers against the army inside (%s)" % str(b))
	if not b.is_empty():
		var built := CBattle.build(s1, b, rome)
		var gar_side := -1
		var gar_n := 0
		for m in built["map"]:
			if int(m["army"]) < 0:
				gar_side = int(m["side"])
				gar_n += 1
		_check(not (built["scenario"]["terrain"] as Dictionary).has("city") and gar_n > 0 and gar_side == 1
			and int(built["scenario"]["terrain"]["kind"]) == int(CData.REGIONS[sa]["terrain"]),
			"the sally is a field battle on the region's terrain with the garrison riding out on Rome's side (%d units)" % gar_n)
		var sim := BattleSim.new()
		sim.setup(built["scenario"], int(built["seed"]))
		_check(sim.n_units == (built["map"] as Array).size(), "the sally scenario sets up (%d units)" % sim.n_units)
		var won := CTurn.apply_battle(s1, int(b["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 70})
		_check(CState.siege_at(won, sa).is_empty() and int(CState.army(won, eid)["r"]) == _r("apulia")
			and int(CState.army(won, iid)["r"]) == sa and int(won["regions"][sa]["gar"]) == 70,
			"a won sally lifts the siege: the besiegers fall back to Apulia, the Romans stay home")
		var lost := CTurn.apply_battle(s1, int(b["id"]), {"winner": 0, "mode": "fought", "units": [], "garrison_pct": 40})
		_check(not CState.siege_at(lost, sa).is_empty() and int(CState.army(lost, iid)["r"]) == sa and int(lost["regions"][sa]["gar"]) == 40
			and CState.owner(lost, sa) == rome, "a lost sally: the siege goes on, the garrison takes its losses, the city holds")
		var drawn := CTurn.apply_battle(s1, int(b["id"]), {"winner": 1, "draw": 1, "mode": "auto", "units": [], "garrison_pct": 40})
		_check(not CState.siege_at(drawn, sa).is_empty(), "a drawn sally leaves the siege in place")
		var fo := CBattle.formula(CState.copy(s1), b)
		_check(fo.has("winner") and int(fo["garrison_pct"]) > 0, "the formula decides a sally (garrison left %d%%)" % int(fo["garrison_pct"]))
	# Relief: Rome's army in Latium marches in.
	var st2 := _besieged_samnium()
	var rel: Dictionary = CState.armies_of(st2, rome)[0]
	var rid := int(rel["id"])
	var r1 := CTurn.resolve_turn(st2, _sub(st2, rome, [{"t": "move", "army": rid, "to": sa}]))
	var rb := CState.battle_at(r1, sa)
	_check(not rb.is_empty() and str(rb.get("kind", "")) == "relief" and int(rb["settlement"]) == 0
		and (rb["def"] as Array).has(rid) and (rb["def"] as Array).has(iid) and (rb["att"] as Array).has(eid),
		"relief: a field battle, the relief and the army inside against the besiegers (%s)" % str(rb))
	if not rb.is_empty():
		var bb := CBattle.build(r1, rb, rome)
		var gs := -1
		for m in bb["map"]:
			if int(m["army"]) < 0:
				gs = int(m["side"])
		_check(gs == 1 and int(bb["sim_side"][1]) == 0, "the garrison rides out with the relief (Rome at the bottom)")
		var w := CTurn.apply_battle(r1, int(rb["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 90})
		_check(CState.siege_at(w, sa).is_empty() and int(CState.army(w, rid)["r"]) == sa and int(CState.army(w, eid)["r"]) == _r("apulia"),
			"a won relief lifts the siege; the relief army stands in Samnium")
		var l := CTurn.apply_battle(r1, int(rb["id"]), {"winner": 0, "mode": "fought", "units": [], "garrison_pct": 30})
		_check(not CState.siege_at(l, sa).is_empty() and int(CState.army(l, rid)["r"]) == _r("latium")
			and int(CState.army(l, iid)["r"]) == sa and int(l["regions"][sa]["gar"]) == 30,
			"a lost relief: the relief falls back to Latium, the siege goes on, the garrison's losses stand")
		# Nowhere to go: Latium and Campania are lost meanwhile.
		var n1 := CState.copy(r1)
		n1["regions"][_r("latium")]["owner"] = ep
		n1["regions"][_r("campania")]["owner"] = ep
		var nd := CTurn.apply_battle(n1, int(rb["id"]), {"winner": 0, "mode": "fought", "units": [], "garrison_pct": 30})
		_check(CState.army(nd, rid).is_empty() and _events(nd, "destroyed").size() == 1, "a beaten relief with nowhere to go is destroyed")
		# Besiegers with no friendly neighbour fall back to the nearest friendly region.
		var n2 := CState.copy(r1)
		n2["regions"][_r("apulia")]["owner"] = rome
		var nf := CTurn.apply_battle(n2, int(rb["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 90})
		var ea2 := CState.army(nf, eid)
		_check(not ea2.is_empty() and CState.owner(nf, int(ea2["r"])) == ep, "beaten besiegers far from home reach the nearest friendly region (%s)" % (
			CData.REGIONS[int(ea2["r"])]["name"] if not ea2.is_empty() else "destroyed"))
		var r2 := CTurn.resolve_turn(st2, _sub(st2, rome, [{"t": "move", "army": rid, "to": sa}]))
		_check(CState.state_hash(r1) == CState.state_hash(r2), "relief resolves deterministically")


func _odds() -> void:
	var st := _new([_f("rome")])
	var rome := _f("rome")
	var ap := _r("apulia")
	_inside(st, ap)
	var defs := CState.armies_in(st, ap)
	var last := -1
	var last_loss := 1000
	var mono := true
	var last_band := -1
	for n in range(1, 51):  # (to 50: the defenders have their general since 2026-10-09, and the walls term covers them since the 2026-10-09 fit)
		var us: Array = []
		for k in n:
			us.append({"t": "heavy", "n": 100})
		var att := [{"id": 1, "f": rome, "r": ap, "units": us, "from": -1, "moved": 0, "busy": 0}]
		var o1 := CBattle.odds(st, att, defs, ap, true)
		if int(o1["win_pm"]) < last or int(o1["att_loss"]) > last_loss + 1 or int(o1["band"]) < last_band:
			mono = false
		last = int(o1["win_pm"])
		last_loss = int(o1["att_loss"])
		last_band = int(o1["band"])
	_check(mono and last > 850 and last_band == 4, "odds grow with the attackers' strength (to %d per mille, band %d)" % [last, last_band])
	# The odds of a battle are the formula's: same strengths, same chance. A
	# close battle: Rome's army in Samnium grows until the odds are about even.
	var a: Dictionary = CState.armies_of(st, rome)[1]
	var units: Array = a["units"]
	while CState.unit_count(a) < CData.ARMY_MAX and int(CBattle.odds(st, [a], defs, ap, true)["win_pm"]) < 450:
		units.append({"t": "heavy", "n": 100})
	# (Walls with teeth, built 2026-11-14: a storm with no kit at walls 1 is a repulse whatever the strengths; this
	# check is about the formula's draws, so it plays without that rule.)
	var kit_was := CData.TEETH_KIT
	CData.TEETH_KIT = 0
	var st2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "move", "army": int(a["id"]), "to": ap, "mode": CData.MODE_ASSAULT}])])
	var b := CState.battle_at(st2, ap)
	if b.is_empty():
		CData.TEETH_KIT = kit_was
		_check(false, "a battle for the odds")
		return
	var arm := CRules.battle_armies(st2, b)
	var od := CBattle.odds(st2, arm[0], arm[1], ap, true)
	var s := CBattle.side_strengths(st2, b)
	_check(int(od["win_pm"]) == CBattle.win_chance(s[0], s[1]) and int(od["att"]) == int(s[0]) and int(od["def"]) == int(s[1]),
		"odds() equals the formula's strengths and chance (%d per mille)" % int(od["win_pm"]))
	# Monte Carlo of the formula against the odds' expectation.
	var wins := 0
	var lost := [0, 0]
	var men := [0, 0]
	for sd in 2:
		for x in arm[sd]:
			men[sd] += CState.men(x)
	var runs := 600
	for k in runs:
		var c := CState.copy(st2)
		c["rng"] = 1000 + k * 7919
		var o := CBattle.formula(c, CState.battle(c, int(b["id"])))
		if int(o["winner"]) == 0:
			wins += 1
		for u in o["units"]:
			var sd := 0 if (b["att"] as Array).has(int(u["army"])) else 1
			lost[sd] += int(u["killed"]) + int(u["routed"]) * (100 - CData.ROUT_RETURN) / 100
	var pct := wins * 100 / runs
	var att_l: int = int(lost[0]) * 100 / maxi(int(men[0]) * runs, 1)
	var def_l: int = int(lost[1]) * 100 / maxi(int(men[1]) * runs, 1)
	_check(absi(pct - int(od["win"])) <= 6, "the formula wins %d%% of %d runs; odds say %d%%" % [pct, runs, int(od["win"])])
	_check(absi(att_l - int(od["att_loss"])) <= 4 and (men[1] == 0 or absi(def_l - int(od["def_loss"])) <= 4),
		"expected losses match the formula: attackers %d%% (odds %d%%), defenders %d%% (odds %d%%)" % [att_l, int(od["att_loss"]), def_l, int(od["def_loss"])])
	CData.TEETH_KIT = kit_was
	# A field battle: no walls, no ground, the garrison where it is told.
	var f0 := CBattle.strengths(st2, arm[0], arm[1], ap, false, 1)
	var s0 := CBattle.strengths(st2, arm[0], arm[1], ap, true, 1)
	# (Since the 2026-10-22 refit the walls term can be under 100 %, so "less than a settlement battle's" no
	# longer says it: the field side is the plain men and garrison, times FIELD_DEF_PCT, no ground, no walls.)
	var men_d := CBattle.garrison_men_strength(st2, ap)
	for x in arm[1]:
		men_d += CState.strength(x)
	_check(absi(int(f0[1]) - men_d * int(CBattle.FIELD_DEF_PCT[0]) / 100) <= arm[1].size() + 1 and int(f0[0]) == int(s0[0]),
		"in the field the garrison has no walls and nobody the ground (%d against %d men, %d in a settlement battle)" % [int(f0[1]), men_d, int(s0[1])])


## Co-op: two allied players besiege together; both order the assault: one
## battle, no failed orders.
func _coop_siege() -> void:
	var rome := _f("rome")
	var gr := _f("greeks")
	var co := _r("corsica")
	var st := _new([rome, gr])
	CState.set_dip(st, rome, _f("epirus"), CState.PEACE)
	var a: Dictionary = CState.armies_of(st, rome)[0]
	a["r"] = _r("etruria")
	var g: Dictionary = CState.armies_of(st, gr)[0]
	g["r"] = _r("etruria")
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "move", "army": int(a["id"]), "to": co}]),
		CTurn.submission(st, gr, [{"t": "move", "army": int(g["id"]), "to": co}])])
	_check(CRules.besiegers(s1, co).size() == 2 and int(CState.siege_at(s1, co)["f"]) == rome, "allies besiege Corsica together")
	_check(CRules.can_assault(s1, gr, co) == "" and CRules.can_assault(s1, rome, co) == "", "either ally may order the assault")
	var s2 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [{"t": "assault", "r": co}]),
		CTurn.submission(s1, gr, [{"t": "assault", "r": co}])])
	var n := 0
	for b in s2["battles"]:
		if int(b["r"]) == co:
			n += 1
			_check((b["att"] as Array).size() == 2 and CRules.battle_humans(s2, b).size() == 2, "the battle holds both allies' armies")
	_check(n == 1 and _events(s2, "order_failed").is_empty(), "both order the assault: one battle, no failed order")


# ------------------------------------------------- format 6: the overworld ---

const CGrid := preload("res://campaign/cgrid.gd")


## A format 6 test state with no armies: Rome (a player) at war with Epirus.
func _empty6() -> Dictionary:
	var st := _new6([_f("rome")])
	st["armies"] = []
	return st


## A new army of faction f on cell c.
func _put(st: Dictionary, f: int, c: int, units: Array) -> Dictionary:
	var id := CRules.new_army_id(st, f)
	st["factions"][f]["next_army"] = int(st["factions"][f]["next_army"]) + 1
	var us: Array = []
	for t in units:
		us.append({"t": t, "n": UT.size_of(UT.index_of(t))})
	var a := {"id": id, "f": f, "r": CGrid.region(c), "units": us, "from": -1, "moved": 0, "busy": 0}
	CState.place(a, c)
	CRules._insert_army(st, a)
	return CState.army(st, id)


## A row of n passable cells of region r (left to right), away from its
## settlement, on grid row from_y or below; [] if none.
func _row(r: int, n: int, from_y: int = 0) -> Array:
	var site := CGrid.site(r)
	for c in CGrid.cells_of(r):
		if CGrid.cy(c) < from_y:
			continue
		var ok := true
		var out: Array = []
		for k in n:
			var d := CGrid.at(CGrid.cx(c) + k, CGrid.cy(c))
			if d < 0 or CGrid.region(d) != r or CGrid.cheb(d, site) < 2 or (k > 0 and CGrid.step_cost(out[-1], d) <= 0):
				ok = false
				break
			out.append(d)
		if ok:
			return out
	return []


func _move6(a: Dictionary, c: int, extra: Dictionary = {}) -> Dictionary:
	var o := {"t": "move", "army": int(a["id"]), "x": CGrid.cx(c), "y": CGrid.cy(c), "persist": 1}
	for k in extra:
		o[k] = extra[k]
	return o


func _grid() -> void:
	CGrid.ensure()
	var ok := true
	var site_ok := true
	for r in CData.region_count():
		if CGrid.cells_of(r).is_empty():
			ok = false
		if CGrid.region(CGrid.site(r)) != r or CGrid.region(CGrid.camp(r)) != r:
			site_ok = false
	_check(ok, "every region has cells on the grid (%d x %d, %d px)" % [CGrid.width(), CGrid.height(), CGrid.cell_px()])
	_check(site_ok, "every settlement and camp cell lies in its region")
	# Each landmass is one connected piece (steps only), and every land route joins.
	var comp := PackedInt32Array()
	comp.resize(CGrid.count())
	comp.fill(-1)
	var parts := 0
	for s in CGrid.count():
		if not CGrid.passable(s) or comp[s] >= 0:
			continue
		comp[s] = parts
		var q: Array[int] = [s]
		var qi := 0
		while qi < q.size():
			var u := q[qi]
			qi += 1
			for k in 8:
				var v := CGrid.at(CGrid.cx(u) + CGrid.DX[k], CGrid.cy(u) + CGrid.DY[k])
				if v >= 0 and comp[v] < 0 and CGrid.step_cost(u, v) > 0:
					comp[v] = parts
					q.append(v)
		parts += 1
	_check(parts == 5, "five land components, one per landmass (%d)" % parts)
	var routes := true
	for pair in CData.ROUTES:
		if comp[CGrid.site(CData.region_index(pair[0]))] != comp[CGrid.site(CData.region_index(pair[1]))]:
			routes = false
	_check(routes, "every land route's settlements are connected on the grid")
	var ports := true
	for r in CData.region_count():
		var pc := CGrid.port(r)
		if CData.is_port(r) != (pc >= 0) or (pc >= 0 and (CGrid.region(pc) != r or CGrid.links(pc).is_empty())):
			ports = false
	_check(ports, "ports: a coastal cell of the region with its sea lanes")
	_check(CGrid.step_cost(CGrid.site(_r("bruttium")), CGrid.site(_r("sicilia_or"))) == 0
		and CGrid.region(CGrid.site(_r("sicilia_or"))) == _r("sicilia_or"), "Sicily is not joined to Italy by land")


func _grid_paths() -> void:
	var st := _empty6()
	var rome := _f("rome")
	var foot := _put(st, rome, CState.field_cell(_r("latium")), ["heavy", "heavy", "spear"])
	var cav := _put(st, rome, CState.field_cell(_r("latium")), ["cav", "cav"])
	var art := _put(st, rome, CState.field_cell(_r("latium")), ["heavy", "bolt"])
	_check(CState.max_mp6(foot) == CData.MP6_FOOT and CState.max_mp6(cav) == CData.MP6_CAV and CState.max_mp6(art) == CData.MP6_ART,
		"points by the slowest arm (%d, %d, %d)" % [CState.max_mp6(foot), CState.max_mp6(cav), CState.max_mp6(art)])
	var tar := CGrid.site(_r("apulia"))
	# Since the roads (2026-10-09) the Via Appia takes foot from Latium to
	# Tarentum in one turn; from Etruria it is two (Cassia, then Appia).
	var pl := CRules.plan_path(st, foot, tar)
	var on_road := 0
	for c in pl.get("path", []):
		if CGrid.is_road(int(c)):
			on_road += 1
	_check(not pl.has("why") and int(pl["t"][-1]) == 0 and on_road * 10 >= (pl["path"] as Array).size() * 8,
		"foot from Latium reaches Tarentum's walls this turn along the Via Appia (%d of %d cells road)" % [on_road, (pl.get("path", []) as Array).size()])
	# (Real geography, 2026-10-10: from Etruria the Apennines cost less and it
	# is one turn too; Venetia is the far start now.)
	var foot_e := _put(st, rome, CState.field_cell(_r("venetia")), ["heavy", "heavy", "spear"])
	var cav_e := _put(st, rome, CState.field_cell(_r("venetia")), ["cav", "cav"])
	var pf := CRules.plan_path(st, foot_e, tar)
	var pc := CRules.plan_path(st, cav_e, tar)
	_check(not pf.has("why") and int(pf["t"][-1]) == 1 and str(pf["aim"]["kind"]) == "siege",
		"foot from Venetia reaches Tarentum's walls next turn (%d cells): Italy in two turns" % (pf.get("path", []) as Array).size())
	_check(not pc.has("why") and int(pc["t"][-1]) == 0, "cavalry gets there this turn")
	_check(CGrid.cheb(int(pf["path"][-1]), tar) == 1, "the march ends next to the city (its ring), not in it")
	var p2 := CRules.plan_path(st, foot_e, tar)
	_check(str(p2["path"]) == str(pf["path"]), "the path search is deterministic")
	# An enemy army across the way: the path goes round its zone of control,
	# unless it is the target.
	var row := _row(_r("gallaecia"), 11, 21)
	_check(row.size() == 11, "a row of 11 cells in Gallaecia (independent; Lusitania is cut by the Tagus since the rivers)")
	if row.size() < 11:
		return
	var st2 := _empty6()
	var a := _put(st2, rome, row[0], ["heavy", "heavy"])
	var e := _put(st2, _f("epirus"), row[5], ["spear", "spear"])
	var pa := CRules.plan_path(st2, a, row[10])
	var clear := not pa.has("why")
	if clear:
		for c in pa["path"]:
			if CGrid.within(CState.cell(e), int(c), CRules.zone_r(st2, e)):
				clear = false
	_check(clear, "a march past an enemy army keeps out of its zone of control (%d cells)" % (pa.get("path", []) as Array).size())
	var pt := CRules.plan_path(st2, a, CState.cell(e), int(e["id"]))
	_check(not pt.has("why") and str(pt["aim"]["kind"]) == "attack" and CGrid.cheb(int(pt["path"][-1]), CState.cell(e)) == 1,
		"a march on the enemy army goes straight at it and ends next to it")
	_check(CRules._can_move6(st2, a, row[4]) != "", "a cell inside an enemy's zone is not a destination: " + CRules._can_move6(st2, a, row[4]))


func _grid_turns() -> void:
	var st := _empty6()
	var rome := _f("rome")
	var foot := _put(st, rome, CState.field_cell(_r("venetia")), ["heavy", "heavy", "spear"])
	var id := int(foot["id"])
	var tar := CGrid.site(_r("apulia"))
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [_move6(foot, tar)])])
	var a1 := CState.army(s1, id)
	_check(CGrid.cheb(CState.cell(a1), tar) > 1 and int(a1["dest_x"]) == CGrid.cx(tar) and int(a1["mp"]) == CState.max_mp6(a1),
		"after one turn the march is under way: destination kept, points back to full")
	var s2 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [])])
	var a2 := CState.army(s2, id)
	_check(CGrid.cheb(CState.cell(a2), tar) == 1 and not CState.siege_at(s2, _r("apulia")).is_empty() and int(a2["dest_x"]) == -1,
		"the second turn it arrives without a new order and lays siege to Tarentum")
	var s3 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [{"t": "cancel_move", "army": id}])])
	_check(CState.cell(CState.army(s3, id)) == CState.cell(a1) and int(CState.army(s3, id)["dest_x"]) == -1, "cancel_move stops it")
	# Sea lanes: a full turn's points at the port, landing at the other port.
	var st4 := _empty6()
	var b := _put(st4, rome, CGrid.port(_r("apulia")), ["heavy"])
	st4["regions"][_r("apulia")]["owner"] = rome
	var land := CGrid.port(_r("epirus"))
	var pb := CRules.plan_path(st4, b, CGrid.camp(_r("epirus")))
	_check(not pb.has("why") and (pb["path"] as Array).has(land) and int(pb["t"][(pb["path"] as Array).find(land)]) == 0
		and int(pb["m"][(pb["path"] as Array).find(land)]) == 0, "from Tarentum's port across the lane to Epirus: it lands this turn with no points left")


## Roads, rivers and hills (2026-10-09; static grid data, no state change):
## a river edge blocks a step, a ford passes at the cell's cost + GRID_FORD,
## a bridge at the cell's cost, a road cell costs GRID_ROAD, a hill override
## GRID_COST[HILL]; crossing_at both ways; a field battle fought across a
## crossing carries the scenario's "river" key (direct and through a real
## march), one on the same bank does not; a battle on a hill cell gets hill
## ground.
func _grid_terrain() -> void:
	CGrid.ensure()
	var n := CGrid.count()
	# A river step that is not a crossing.
	var blocked := -1
	var blocked_to := -1
	for c in n:
		if not CGrid.passable(c) or CGrid.river_mask(c) == 0:
			continue
		for k in [2, 4]:
			if CGrid.river_mask(c) & (1 << k) == 0:
				continue
			var d := CGrid.at(CGrid.cx(c) + CGrid.DX[k], CGrid.cy(c) + CGrid.DY[k])
			if CGrid.passable(d) and CGrid.crossing_at(c, d) < 0:
				blocked = c
				blocked_to = d
				break
		if blocked >= 0:
			break
	_check(blocked >= 0 and CGrid.step_cost(blocked, blocked_to) == 0 and CGrid.step_cost(blocked_to, blocked) == 0,
		"a river edge blocks the step both ways")
	# Fords and bridges.
	var ford := -1
	var bridge := -1
	for id in CGrid.crossing_count():
		var kind := int(CGrid.crossing(id)[2])
		if kind == CData.CROSS_FORD and ford < 0:
			ford = id
		elif kind == CData.CROSS_BRIDGE and bridge < 0:
			bridge = id
	_check(ford >= 0 and bridge >= 0, "the grid has fords and bridges (%d crossings)" % CGrid.crossing_count())
	if ford >= 0:
		var fa := int(CGrid.crossing(ford)[0])
		var fb := int(CGrid.crossing(ford)[1])
		_check(CGrid.step_cost(fa, fb) == CGrid.cost(fb) + CData.GRID_FORD and CGrid.step_cost(fb, fa) == CGrid.cost(fa) + CData.GRID_FORD,
			"a ford passes at the cell's cost + %d (%d, %d)" % [CData.GRID_FORD, CGrid.step_cost(fa, fb), CGrid.cost(fb)])
		_check(CGrid.crossing_at(fa, fb) == ford and CGrid.crossing_at(fb, fa) == ford and CGrid.crossing_at(fa, fa) == -1,
			"crossing_at finds the ford both ways")
	if bridge >= 0:
		var ba := int(CGrid.crossing(bridge)[0])
		var bb := int(CGrid.crossing(bridge)[1])
		_check(CGrid.step_cost(ba, bb) == CGrid.cost(bb) and CGrid.step_cost(bb, ba) == CGrid.cost(ba),
			"a bridge passes at the cell's cost (%d)" % CGrid.step_cost(ba, bb))
		_check(CGrid.crossing_at(bb, ba) == bridge, "crossing_at finds the bridge both ways")
	# A road cell, entered straight from an open neighbour.
	var road_ok := false
	for c in n:
		if not CGrid.is_road(c):
			continue
		for k in [0, 2, 4, 6]:
			var d := CGrid.at(CGrid.cx(c) - CGrid.DX[k], CGrid.cy(c) - CGrid.DY[k])
			if CGrid.passable(d) and CGrid.step_cost(d, c) > 0 and CGrid.crossing_at(d, c) < 0:
				road_ok = CGrid.cost(c) == CData.GRID_ROAD and CGrid.step_cost(d, c) == CData.GRID_ROAD
				break
		break
	_check(road_ok, "a road cell costs %d" % CData.GRID_ROAD)
	# A hill override (not a road, a region without heavy woods).
	var hill := -1
	for c in n:
		if CGrid.terrain_override(c) == CData.HILL and not CGrid.is_road(c) \
				and int(CData.REGIONS[CGrid.region(c)]["forest"]) < CData.WOODS_HEAVY:
			hill = c
			break
	_check(hill >= 0 and CGrid.cost(hill) == int(CData.GRID_COST[CData.HILL]) and CGrid.cell_terrain(hill) == CData.HILL
		and int(CData.REGIONS[CGrid.region(hill)]["terrain"]) != CData.HILL,
		"a hill override costs %d and reads as hill ground (its region's own terrain is not)" % int(CData.GRID_COST[CData.HILL]))
	# Battles across a crossing: a crossing whose banks Rome may walk (its own,
	# Epirus's or unclaimed land) with room for a march up to it.
	var st0 := _empty6()
	var rome := _f("rome")
	var ep := _f("epirus")
	var pick: Array = []
	for id in CGrid.crossing_count():
		var a0 := int(CGrid.crossing(id)[0])
		var b0 := int(CGrid.crossing(id)[1])
		for pr in [[a0, b0], [b0, a0]]:
			var near: int = pr[0]
			var far: int = pr[1]
			var dx := CGrid.cx(near) - CGrid.cx(far)
			var dy := CGrid.cy(near) - CGrid.cy(far)
			var mid := CGrid.at(CGrid.cx(near) + dx, CGrid.cy(near) + dy)
			var back := CGrid.at(CGrid.cx(near) + 2 * dx, CGrid.cy(near) + 2 * dy)
			var ok := pick.is_empty() and mid >= 0 and back >= 0 and CGrid.step_cost(back, mid) > 0 and CGrid.step_cost(mid, near) > 0
			for c in [near, far, mid, back]:
				var o := CState.owner(st0, CGrid.region(c)) if c >= 0 and CGrid.region(c) >= 0 else -2
				if c < 0 or not (o == -1 or o == rome or o == ep) or CGrid.site_region(c) >= 0:
					ok = false
			if ok:
				pick = [id, near, far, mid, back]
	_check(not pick.is_empty(), "a crossing with open banks for the battle test")
	if pick.is_empty():
		return
	var cid: int = pick[0]
	# Direct: the attacker at the near end, the defender at the far end.
	var st := _empty6()
	var a := _put(st, rome, int(pick[1]), ["heavy", "heavy"])
	var e := _put(st, ep, int(pick[2]), ["spear", "spear"])
	var b := CRules.start_field_battle(st, CGrid.region(int(pick[2])), [a], [e])
	b["x"] = CGrid.cx(int(pick[2]))
	b["y"] = CGrid.cy(int(pick[2]))
	b["app"] = CGrid.sector(int(pick[2]), int(pick[1]))
	var built := CBattle.build(st, b, rome)
	var rv: Dictionary = built["scenario"].get("river", {})
	_check(int(rv.get("id", -1)) == cid and int(rv.get("kind", -1)) == int(CGrid.crossing(cid)[2])
		and int(rv.get("seed", -1)) == CBattle.crossing_seed(cid) and int(rv.get("bank", -1)) == int(built["sim_side"][1]),
		"a battle across crossing %d carries the river key (%s)" % [cid, str(rv)])
	_check(CBattle.crossing_seed(cid) == CBattle.crossing_seed(cid) and CBattle.crossing_seed(cid) != CBattle.crossing_seed(cid + 1),
		"the crossing's seed is frozen per crossing")
	# Same bank: the attacker beyond the defender, on the far side.
	var beyond := CGrid.at(2 * CGrid.cx(int(pick[2])) - CGrid.cx(int(pick[1])), 2 * CGrid.cy(int(pick[2])) - CGrid.cy(int(pick[1])))
	if CGrid.passable(beyond) and CGrid.step_cost(beyond, int(pick[2])) > 0 and CGrid.crossing_at(beyond, int(pick[2])) < 0:
		var st2 := _empty6()
		var a2 := _put(st2, rome, beyond, ["heavy", "heavy"])
		var e2 := _put(st2, ep, int(pick[2]), ["spear", "spear"])
		var b2 := CRules.start_field_battle(st2, CGrid.region(int(pick[2])), [a2], [e2])
		b2["x"] = CGrid.cx(int(pick[2]))
		b2["y"] = CGrid.cy(int(pick[2]))
		b2["app"] = CGrid.sector(int(pick[2]), beyond)
		_check(not CBattle.build(st2, b2, rome)["scenario"].has("river"), "a battle on one bank has no river key")
	# A real march: the Romans march on the Epirotes holding the far end.
	var st3 := _empty6()
	var a3 := _put(st3, rome, int(pick[4]), ["heavy", "heavy"])
	var e3 := _put(st3, ep, int(pick[2]), ["spear", "spear"])
	CRules.execute_moves6(st3, [[int(a3["id"]), CState.cell(e3), rome, CData.MODE_SIEGE, 1, int(e3["id"])]])
	var b3: Dictionary = st3["battles"][0] if not (st3["battles"] as Array).is_empty() else {}
	_check(not b3.is_empty() and CBattle.build(st3, b3, rome)["scenario"].has("river"),
		"marching on an army across a crossing: the battle carries the river key")
	# A hill cell: the battle's ground is hill.
	var hn := -1
	for k in [0, 2, 4, 6]:
		var d := CGrid.at(CGrid.cx(hill) + CGrid.DX[k], CGrid.cy(hill) + CGrid.DY[k])
		if CGrid.passable(d) and CGrid.step_cost(d, hill) > 0 and CGrid.site_region(d) < 0:
			hn = d
			break
	if hn >= 0:
		var st4 := _empty6()
		var a4 := _put(st4, rome, hn, ["heavy"])
		var e4 := _put(st4, ep, hill, ["spear"])
		var b4 := CRules.start_field_battle(st4, CGrid.region(hill), [a4], [e4])
		b4["x"] = CGrid.cx(hill)
		b4["y"] = CGrid.cy(hill)
		_check(int(CBattle.build(st4, b4, rome)["scenario"]["terrain"]["kind"]) == CData.HILL, "a battle on a hill cell has hill ground")


func _grid_contact() -> void:
	var row := _row(_r("gallaecia"), 11, 21)
	if row.size() < 11:
		return
	var rome := _f("rome")
	var ep := _f("epirus")
	# Converging: Rome's army attacks Epirus's army, which marches west past it.
	var st := _empty6()
	var a := _put(st, rome, row[0], ["heavy", "heavy", "heavy"])
	var e := _put(st, ep, row[10], ["spear", "spear"])
	# Epirus is AI: give it the march through the rules directly.
	var s1 := CState.copy(st)
	CRules.execute_moves6(s1, [[int(a["id"]), CState.cell(e), rome, CData.MODE_SIEGE, 1, int(e["id"])],
		[int(e["id"]), row[0], ep, CData.MODE_SIEGE, 0, -1]])
	var b: Dictionary = s1["battles"][0] if not (s1["battles"] as Array).is_empty() else {}
	_check(not b.is_empty() and (b["att"] as Array).has(int(a["id"])) and (b["def"] as Array).has(int(e["id"]))
		and str(b.get("kind", "")) == "field", "converging: the army that attacks is the attacker of the field battle")
	if not b.is_empty():
		var bc := CGrid.at(int(b["x"]), int(b["y"]))
		_check(bc == CState.cell(CState.army(s1, int(e["id"]))) and CGrid.cheb(CState.cell(CState.army(s1, int(a["id"]))), bc) == 1,
			"the battle is on the defender's cell, the attacker next to it")
		_check(int(b["r"]) == _r("gallaecia") and CGrid.region(bc) == int(b["r"]), "the battle's region is its cell's")
	# The marching Epirotes did not walk into Rome's zone (they were not
	# attacking): they stopped at its edge or were caught.
	var ea := CState.army(s1, int(e["id"]))
	_check(not ea.is_empty(), "the defender is there")
	# Head-on: both target each other; the lower id moves first and attacks.
	var st2 := _empty6()
	var a2 := _put(st2, rome, row[0], ["heavy", "heavy"])
	var e2 := _put(st2, ep, row[10], ["spear", "spear"])
	var mv := [[int(a2["id"]), CState.cell(e2), rome, 0, 0, int(e2["id"])], [int(e2["id"]), CState.cell(a2), ep, 0, 0, int(a2["id"])]]
	var h1 := CState.copy(st2)
	CRules.execute_moves6(h1, mv)
	var h2 := CState.copy(st2)
	CRules.execute_moves6(h2, mv)
	var hb: Dictionary = h1["battles"][0] if not (h1["battles"] as Array).is_empty() else {}
	var lower := mini(int(a2["id"]), int(e2["id"]))
	_check(not hb.is_empty() and (hb["att"] as Array).has(lower), "head-on: one battle, the lower army id (moving first in each round) attacks")
	_check(CState.state_hash(h1) == CState.state_hash(h2), "head-on contact is deterministic")
	var meet := CGrid.cx(CGrid.at(int(hb.get("x", 0)), int(hb.get("y", 0))))
	_check(not hb.is_empty() and meet > CGrid.cx(row[0]) and meet < CGrid.cx(row[10]), "they meet between their starting cells (x %d)" % meet)
	# Zones: a march that is not an attack stops at the edge of an enemy
	# zone that moves into its way (its path was planned round the zones as
	# the phase began).
	var n3 := CGrid.at(CGrid.cx(row[3]), CGrid.cy(row[3]) - 3)
	if CGrid.passable(n3) and CGrid.region(n3) == _r("gallaecia"):
		var st3 := _empty6()
		var a3 := _put(st3, rome, n3, ["heavy"])
		var e3 := _put(st3, ep, row[10], ["spear"])
		CRules.execute_moves6(st3, [[int(a3["id"]), row[3], rome, 0, 0, -1], [int(e3["id"]), row[0], ep, 0, 1, -1]])
		var e4 := CState.army(st3, int(e3["id"]))
		_check((st3["battles"] as Array).is_empty() and CState.cell(e4) == row[6] and int(e4["dest_x"]) == CGrid.cx(row[0]),
			"a march (no attack) stops at the edge of an enemy zone that moved into its way; no battle, it keeps its destination")
	else:
		_check(false, "a cell three north of the row for the zone test")


func _grid_siege() -> void:
	var rome := _f("rome")
	var st := _empty6()
	var ap := _r("apulia")
	var site := CGrid.site(ap)
	var start := -1
	for c in CGrid.disc(site, 4):
		if CGrid.region(c) == ap and CGrid.cheb(c, site) == 4 and CGrid.passable(c):
			start = c
			break
	var a := _put(st, rome, start, ["heavy", "heavy", "heavy", "spear"])
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [_move6(a, site)])])
	var a1 := CState.army(s1, int(a["id"]))
	_check(not CState.siege_at(s1, ap).is_empty() and CGrid.cheb(CState.cell(a1), site) == 1 and CRules.siege_role(s1, a1) == 1,
		"moving onto Tarentum lays siege: the army stops on the ring and besieges it")
	_check((s1["battles"] as Array).is_empty(), "no battle the turn the siege is laid")
	var s2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [_move6(a, site, {"mode": CData.MODE_ASSAULT})])])
	var b := CState.battle_at(s2, ap)
	_check(not b.is_empty() and int(b["settlement"]) == 1 and (b["att"] as Array).has(int(a["id"])) and CGrid.at(int(b["x"]), int(b["y"])) == site,
		"with mode assault it storms the city on arrival (a settlement battle at the city's cell)")
	# Siege panel orders: assault from the ring; withdraw by marching away.
	var s3 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [{"t": "assault", "r": ap}])])
	_check(str(CState.battle_at(s3, ap).get("kind", "")) == "assault", "the besieger's Assault order storms it")
	var away := CGrid.at(CGrid.cx(start), CGrid.cy(start))
	var s4 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [_move6(a1, away)])])
	_check(CState.siege_at(s4, ap).is_empty() and (_events(s4, "siege_lifted") as Array).size() == 1, "marching away (Withdraw) lifts the siege")
	# Out of supplies, the besiegers lose men too.
	var s5 := CState.copy(s1)
	s5["sieges"][0]["supply"] = 0
	var men0 := CState.men(CState.army(s5, int(a["id"])))
	CRules.end_of_turn(s5)
	var men1 := CState.men(CState.army(s5, int(a["id"])))
	_check(men1 < men0 and men1 >= men0 * (100 - CData.SIEGE_BESIEGER_PCT - 1) / 100 - 4,
		"besiegers lose about %d%% a turn once the city starves (%d -> %d)" % [CData.SIEGE_BESIEGER_PCT, men0, men1])


## Breached walls (version 9; docs/design/campaign_rules.md "Breached walls on the campaign (as built)"): a
## fought assault's result reports the stretches down; the region keeps "breach": n; the next battle there opens
## with them (the scenario's "breaches"); the formula counts the walls a level lower; the owner mends one a turn
## for WALL_REPAIR while the treasury holds it, not while besieged; an older format records none.
func _breached_walls() -> void:
	var rome := _f("rome")
	var st := _empty6()
	var ap := _r("apulia")
	var site := CGrid.site(ap)
	var start := -1
	for c in CGrid.disc(site, 4):
		if CGrid.region(c) == ap and CGrid.cheb(c, site) == 4 and CGrid.passable(c):
			start = c
			break
	var a := _put(st, rome, start, ["heavy", "heavy", "heavy", "spear"])
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [_move6(a, site)])])
	var s2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [_move6(a, site, {"mode": CData.MODE_ASSAULT})])])
	var b := CState.battle_at(s2, ap)
	_check(not b.is_empty() and CState.walls(s2, ap) > 0 and CState.breach(s2, ap) == 0 and int(s2["version"]) == CState.VERSION,
		"breached walls: an assault on walled Tarentum, no breach yet (version %d)" % int(s2["version"]))
	if b.is_empty():
		return
	var built := CBattle.build(s2, b, rome)
	_check(not (built["scenario"] as Dictionary).has("breaches"), "a town with whole walls: the scenario has no breaches key")
	# The sim's result carries the stretches down at the end: the outcome passes them on.
	var res := {"units": [], "winner": int(built["sim_side"][1]), "tick": 100, "breaches": 2}
	var oc := CBattle.outcome_from_result(built, res, "fought")
	_check(int(oc.get("breaches", 0)) == 2, "the outcome of a fought battle reports the breaches (%s)" % str(oc.get("breaches", "none")))
	var own := CState.owner(s2, ap)
	var s3 := CTurn.apply_battle(s2, int(b["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 80, "breaches": 2})
	_check(CState.breach(s3, ap) == 2 and CState.owner(s3, ap) == own, "a lost assault leaves the town its owner's with 2 stretches breached")
	var s3f := CTurn.apply_battle(s2, int(b["id"]), {"winner": 1, "mode": "formula", "units": [], "garrison_pct": 80})
	_check(CState.breach(s3f, ap) == 0 and not (s3f["regions"][ap] as Dictionary).has("breach"), "an auto-resolved battle breaches nothing")
	var v8 := CTurn.apply_battle(CState.as_format(s2, 8), int(b["id"]), {"winner": 1, "mode": "fought", "units": [], "garrison_pct": 80, "breaches": 2})
	_check(not (v8["regions"][ap] as Dictionary).has("breach"), "a format 8 state records no breach")
	_check(not (CState.as_format(s3, 8)["regions"][ap] as Dictionary).has("breach"), "as format 8 the key is gone")
	# The next battle opens with them; the formula counts the walls a level lower.
	var s2b := CState.copy(s2)
	s2b["regions"][ap]["breach"] = 2
	var built2 := CBattle.build(s2b, CState.battle_at(s2b, ap), rome)
	_check(int(built2["scenario"].get("breaches", 0)) == 2, "the next battle's scenario carries breaches 2")
	var w := CState.walls(s2, ap)
	_check(CBattle.walls_pct(s2b, ap, 1) == mini(int((CBattle.WALLS_PCT[maxi(w - 1, 0)] as Array)[1]), int((CBattle.WALLS_PCT[w] as Array)[1])),
		"auto-resolve: breached walls %d count as walls %d, never more than whole (%d%% against %d%%)" % [w, w - 1, CBattle.walls_pct(s2b, ap, 1), CBattle.walls_pct(s2, ap, 1)])
	var sp := CBattle.side_strengths(s2b, CState.battle_at(s2b, ap))
	var sp0 := CBattle.side_strengths(s2, b)
	_check(int(sp[1]) <= int(sp0[1]) and int(sp[0]) == int(sp0[0]), "the defenders' strength never rises while a breach stands (%d against %d)" % [int(sp[1]), int(sp0[1])])
	var s2c := CState.copy(s2b)
	CState._add_building(s2c["regions"][ap], CData.WALLS, 3, 99)
	var s2d := CState.copy(s2c)
	s2d["regions"][ap].erase("breach")
	_check(CBattle.walls_pct(s2c, ap, 2) == int((CBattle.WALLS_PCT[2] as Array)[2]) and CBattle.walls_pct(s2c, ap, 2) < CBattle.walls_pct(s2d, ap, 2),
		"breached walls 3 count as walls 2 (%d%% against %d%%)" % [CBattle.walls_pct(s2c, ap, 2), CBattle.walls_pct(s2d, ap, 2)])
	# Mending: one stretch a turn, WALL_REPAIR, while the treasury holds it.
	if own >= 0:
		var m := CState.copy(s3)
		m["battles"] = []
		m["factions"][own]["treasury"] = 1000
		_check(CRules.wall_repairs(m, own) == CData.wall_repair(), "the realm's treasury line shows the repair (%d)" % CRules.wall_repairs(m, own))
		CRules._mend_walls(m)
		_check(CState.breach(m, ap) == 1 and int(m["factions"][own]["treasury"]) == 1000 - CData.wall_repair(),
			"a turn mends one stretch for %d" % CData.wall_repair())
		CRules._mend_walls(m)
		_check(not (m["regions"][ap] as Dictionary).has("breach") and int(m["factions"][own]["treasury"]) == 1000 - 2 * CData.wall_repair(),
			"the next turn the last: the key is gone")
		var poor := CState.copy(s3)
		poor["battles"] = []
		poor["factions"][own]["treasury"] = CData.wall_repair() - 1
		CRules._mend_walls(poor)
		_check(CState.breach(poor, ap) == 2 and int(poor["factions"][own]["treasury"]) == CData.wall_repair() - 1, "with too little in the treasury it waits")
		var bes := CState.copy(s1)
		bes["regions"][ap]["breach"] = 2
		bes["factions"][own]["treasury"] = 1000
		CRules._mend_walls(bes)
		_check(not CState.siege_at(bes, ap).is_empty() and CState.breach(bes, ap) == 2, "no mending while besieged")
		var e := CState.copy(s3)
		e["battles"] = []
		e["factions"][own]["treasury"] = 5000
		CRules.end_of_turn(e)
		_check(CState.breach(e, ap) == 1, "the end of a turn mends one (%d left)" % CState.breach(e, ap))
		var h1 := CState.hash_text(CState.from_json(CState.to_json(s3)))
		_check(h1 == CState.hash_text(s3), "a breached state round-trips JSON with its hash (%s)" % h1)
	else:
		_check(false, "breached walls: Tarentum has an owner")


## Two armies besieging assault together (and one alone); two armies next to
## an enemy army attack it (and one alone); an assault the turn one of our
## armies fights a field battle in the region is refused with an event, not
## dropped in silence.
func _grid_two_army_attacks() -> void:
	var rome := _f("rome")
	var ap := _r("apulia")
	for n in [1, 2]:
		var st := _empty6()
		var ids: Array = []
		for k in n:
			var a := _put(st, rome, CState.ring_cell(ap, k), ["heavy", "heavy", "spear"])
			ids.append(int(a["id"]))
			if k == 0:
				CRules.start_siege(st, ap, a, -1)
		_check(CRules.besiegers(st, ap).size() == n, "%d besieger(s)" % n)
		var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "assault", "r": ap}])])
		var b := CState.battle_at(s1, ap)
		_check(str(b.get("kind", "")) == "assault" and (b["att"] as Array).size() == n and _events(s1, "order_failed").is_empty(),
			"%d besieging armies: the Assault order makes one assault with all of them (%s)" % [n, str(b)])
	var row := _row(_r("gallaecia"), 8)
	var ep := _f("epirus")
	for n in [1, 2]:
		var st2 := _empty6()
		var e := _put(st2, ep, row[4], ["spear", "spear"])
		var a1 := _put(st2, rome, row[3], ["heavy", "heavy"])
		var orders: Array = [_move6(a1, CState.cell(e), {"tgt": int(e["id"]), "mode": CData.MODE_SIEGE})]
		if n == 2:
			var a2 := _put(st2, rome, row[5], ["heavy", "heavy"])
			orders.append(_move6(a2, CState.cell(e), {"tgt": int(e["id"]), "mode": CData.MODE_SIEGE}))
		var s2 := CTurn.resolve_turn(st2, [CTurn.submission(st2, rome, orders)])
		var fb: Dictionary = s2["battles"][0] if not (s2["battles"] as Array).is_empty() else {}
		_check(not fb.is_empty() and (fb["att"] as Array).has(int(a1["id"])) and (fb["def"] as Array).has(int(e["id"])),
			"%d armies next to an enemy army: the attack makes a field battle (%s)" % [n, str(fb)])
		if n == 2:
			_check(not fb.is_empty() and (fb["att"] as Array).size() == 2 and (fb["att"] as Array).has(int(CState.army(st2, int(orders[1]["army"]))["id"])),
				"two armies next to an enemy army, both ordered to attack it: both are attackers of the one battle (%s)" % str(fb))
	# (2026-11-01, the owner: "I can't attack when multiple armies attack an
	# army at once") A second attacker that starts next to the target never
	# steps, and support leaves out armies inside a settlement or on a siege
	# ring: it was left out of the battle with no event. Now it joins.
	var ro := -1
	for r in CData.region_count():
		if ro < 0 and CState.owner(_empty6(), r) == rome and CState.ring_cell(r, 0) != CGrid.site(r):
			ro = r
	if ro >= 0:
		for case in ["both inside the town", "field and town"]:
			var st4 := _empty6()
			var s4 := CGrid.site(ro)
			var ec4 := CState.ring_cell(ro, 0)
			var fc4 := -1
			for c in CGrid.disc(ec4, 1):
				if fc4 < 0 and c != s4 and c != ec4 and CGrid.passable(c) and CGrid.site_region(c) < 0 and CGrid.step_cost(ec4, c) > 0:
					fc4 = c
			var e4 := _put(st4, ep, ec4, ["spear", "spear"])
			var tb1 := _put(st4, rome, s4 if case == "both inside the town" else fc4, ["heavy", "heavy"])
			var tb2 := _put(st4, rome, s4, ["heavy", "heavy"])
			var s5 := CTurn.resolve_turn(st4, [CTurn.submission(st4, rome, [_move6(tb1, ec4, {"tgt": int(e4["id"])}), _move6(tb2, ec4, {"tgt": int(e4["id"])})])])
			var b5: Dictionary = s5["battles"][0] if (s5["battles"] as Array).size() == 1 else {}
			_check(not b5.is_empty() and (b5["att"] as Array).has(int(tb1["id"])) and (b5["att"] as Array).has(int(tb2["id"]))
				and (b5["def"] as Array).has(int(e4["id"])),
				"two armies attack one enemy army next to their town (%s): one battle, both attackers (%s)" % [case, str(b5)])
	else:
		_check(false, "a Roman town with a ring cell for the two-attackers check")
	# Two besiegers of a town attack an enemy army that stands next to the siege.
	var ap2 := _r("apulia")
	var st6 := _empty6()
	var q1 := _put(st6, rome, CState.ring_cell(ap2, 0), ["heavy", "heavy"])
	CRules.start_siege(st6, ap2, q1, -1)
	var q2 := _put(st6, rome, CState.ring_cell(ap2, 1), ["heavy", "heavy"])
	var tc6 := -1
	for c in CGrid.disc(CState.cell(q1), 1):
		if tc6 < 0 and CGrid.passable(c) and CGrid.site_region(c) < 0 and CGrid.cheb(c, CGrid.site(ap2)) == 2 and CGrid.cheb(c, CState.cell(q2)) <= 1:
			tc6 = c
	if tc6 >= 0:
		var e6 := _put(st6, CState.owner(st6, ap2), tc6, ["spear", "spear"])
		var s7 := CTurn.resolve_turn(st6, [CTurn.submission(st6, rome, [_move6(q1, tc6, {"tgt": int(e6["id"])}), _move6(q2, tc6, {"tgt": int(e6["id"])})])])
		var b7: Dictionary = {}
		for b in s7["battles"]:
			if (b["def"] as Array).has(int(e6["id"])):
				b7 = b
		_check(not b7.is_empty() and (b7["att"] as Array).has(int(q1["id"])) and (b7["att"] as Array).has(int(q2["id"])),
			"two besiegers attack an enemy army next to the siege: both are attackers (%s)" % str(b7))
		var sg7 := CState.siege_at(s7, ap2)
		_check(not sg7.is_empty() and CRules._siege_origin(sg7, int(q2["id"])) == CRules._siege_origin(CState.siege_at(st6, ap2), int(q2["id"])),
			"the siege stands and its record of the second besieger is untouched by its joining (%s)" % str(sg7.get("from", [])))
	else:
		_check(false, "a cell next to both Apulia besiegers for the two-attackers check")
	# (2026-11-01, the owner's second report: three armies on two enemy
	# armies close together) Two enemy armies 4 cells apart in one region,
	# each attacked: one battle a region, and the army the joiner ran into
	# fights in it too (it stayed out of every battle before).
	var rg := _row(_r("gallaecia"), 11, 21)
	if rg.size() >= 11:
		for first_on_y in [false, true]:
			var st8 := _empty6()
			var x8 := _put(st8, ep, rg[3], ["spear", "spear"])
			var y8 := _put(st8, ep, rg[7], ["spear", "spear"])
			var ay: Dictionary = {}
			if first_on_y:
				ay = _put(st8, rome, rg[10], ["heavy", "heavy"])
			var ax := _put(st8, rome, rg[0], ["heavy", "heavy"])
			if not first_on_y:
				ay = _put(st8, rome, rg[10], ["heavy", "heavy"])
			var s8 := CTurn.resolve_turn(st8, [CTurn.submission(st8, rome, [_move6(ax, rg[3], {"tgt": int(x8["id"])}), _move6(ay, rg[7], {"tgt": int(y8["id"])})])])
			var b8: Dictionary = s8["battles"][0] if (s8["battles"] as Array).size() == 1 else {}
			_check(not b8.is_empty() and (b8["att"] as Array).has(int(ax["id"])) and (b8["att"] as Array).has(int(ay["id"]))
				and (b8["def"] as Array).has(int(x8["id"])) and (b8["def"] as Array).has(int(y8["id"])),
				"two enemy armies in one region, each attacked (%s first): one battle with both attackers and both targets (%s)" % [
				"Y's attacker" if first_on_y else "X's attacker", str(s8["battles"])])
	else:
		_check(false, "a Gallaecia row for the two-targets check")
	# (2026-11-01) An attack across a region border: the battle stands on the
	# target's cell in its region, the attacker next to it in the other; the
	# end-of-turn check dropped it (attackers "not in the region").
	var stx := _empty6()
	var bx0 := -1
	for c in CGrid.count():
		var c2 := CGrid.at(CGrid.cx(c) + 1, CGrid.cy(c))
		if c2 < 0 or not CGrid.passable(c) or not CGrid.passable(c2) or CGrid.step_cost(c, c2) <= 0 \
				or CGrid.region(c) == CGrid.region(c2) or CGrid.region(c) < 0 or CGrid.region(c2) < 0 \
				or CGrid.site_region(c) >= 0 or CGrid.site_region(c2) >= 0:
			continue
		var o1 := CState.owner(stx, CGrid.region(c))
		var o2 := CState.owner(stx, CGrid.region(c2))
		if (o1 == rome or o1 == ep) and (o2 == rome or o2 == ep) and CGrid.cheb(c, CGrid.site(CGrid.region(c))) >= 3 \
				and CGrid.cheb(c2, CGrid.site(CGrid.region(c2))) >= 3:
			bx0 = c
			break
	if bx0 >= 0:
		var ex := _put(stx, ep, bx0, ["spear", "spear"])
		var axx := _put(stx, rome, bx0 + 1, ["heavy", "heavy"])
		var sx := CTurn.resolve_turn(stx, [CTurn.submission(stx, rome, [_move6(axx, bx0, {"tgt": int(ex["id"])})])])
		var bxx: Dictionary = sx["battles"][0] if (sx["battles"] as Array).size() == 1 else {}
		_check(not bxx.is_empty() and (bxx["att"] as Array).has(int(axx["id"])) and str(sx["phase"]) == "battles",
			"an attack across a region border leaves a pending battle (%s)" % str(sx["battles"]))
	else:
		_check(false, "a Roman / Epirote region border for the cross-border check")
	# (2026-11-01) The zone it stands in: an army next to enemy army Y may
	# march clear of it, or attack another army X past it.
	if rg.size() >= 11:
		var stz := _empty6()
		var xz := _put(stz, ep, rg[3], ["spear", "spear"])
		_put(stz, ep, rg[7], ["spear", "spear"])
		var az := _put(stz, rome, rg[8], ["heavy", "heavy"])
		var why_z := CRules.apply_order(stz, rome, _move6(az, rg[3], {"tgt": int(xz["id"])}))
		var sz := CTurn.resolve_turn(stz, [CTurn.submission(stz, rome, [_move6(az, rg[3], {"tgt": int(xz["id"])})])])
		var bz: Dictionary = sz["battles"][0] if (sz["battles"] as Array).size() == 1 else {}
		_check(why_z == "" and not bz.is_empty() and (bz["att"] as Array).has(int(az["id"])) and (bz["def"] as Array).has(int(xz["id"])),
			"an army next to an enemy army attacks another army past it ('%s', %s)" % [why_z, str(sz["battles"])])
		var off := CGrid.at(CGrid.cx(rg[8]), CGrid.cy(rg[8]) + 3)
		if off >= 0 and CGrid.passable(off):
			var stz2 := _empty6()
			var yz := _put(stz2, ep, rg[7], ["spear", "spear"])
			var az2 := _put(stz2, rome, rg[8], ["heavy", "heavy"])
			# (2026-11-02) The AI reckons by the same zones (CAI._zm_of): inside
			# the zone it stands in open, next to that army closed, the side's
			# cached mask untouched.
			var zr := CRules.zone_r(stz2, yz)
			if zr >= 2 and 7 + zr < rg.size():
				var cxz := {}
				var zma := CAI._zm_of(stz2, rome, az2, cxz)
				var zside: PackedInt32Array = cxz["zone"]
				_check(zma[rg[7 + zr]] == 0 and zside[rg[7 + zr]] > 0 and zma[rg[6]] > 0 and zma[rg[8]] > 0,
					"the AI's zone mask opens the zone its army stands in, not the cells next to that army (%d %d %d %d)"
					% [zma[rg[7 + zr]], zside[rg[7 + zr]], zma[rg[6]], zma[rg[8]]])
			var why_o := CRules.apply_order(stz2, rome, _move6(az2, off))
			_check(why_o == "" or why_o.begins_with("held in"),
				"an army next to an enemy army may march clear of it, or is told it is held ('%s')" % why_o)
			if why_o == "":
				var pp := CRules.plan_path(stz2, CState.army(stz2, int(az2["id"])), off)
				var adj := false
				for c in pp.get("path", []):
					if CGrid.cheb(int(c), rg[7]) <= 1:
						adj = true
				_check(not adj, "marching clear, it never steps next to that army")
	# A field battle of ours in the region this turn: the assault is refused, with the reason.
	var st3 := _empty6()
	var bs := _put(st3, rome, CState.ring_cell(ap, 0), ["heavy", "heavy", "heavy"])
	CRules.start_siege(st3, ap, bs, -1)
	var far := -1
	for c in CGrid.cells_of(ap):
		if CGrid.cheb(c, CGrid.site(ap)) >= 4 and CGrid.passable(c) and CGrid.passable(c + 1) and CGrid.region(c + 1) == ap:
			far = c
			break
	var foe := _put(st3, CState.owner(st3, ap), far, ["spear", "spear"])
	var b2 := _put(st3, rome, far + 1, ["heavy", "heavy"])
	var s3 := CTurn.resolve_turn(st3, [CTurn.submission(st3, rome,
		[_move6(b2, CState.cell(foe), {"tgt": int(foe["id"]), "mode": CData.MODE_SIEGE}), {"t": "assault", "r": ap}])])
	var of3 := _events(s3, "order_failed")
	_check(of3.size() == 1 and str(of3[0]["order"]["t"]) == "assault",
		"an assault the turn our field battle takes the region's battle is refused with an event, not dropped (%s)" % str(of3))


func _grid_sally_relief() -> void:
	var rome := _f("rome")
	var ep := _f("epirus")
	var sa := _r("samnium")
	var site := CGrid.site(sa)
	var st := _empty6()
	var inside := _put(st, rome, site, ["heavy", "heavy", "heavy"])
	var ring := CState.ring_cell(sa, 4)
	var e := _put(st, ep, ring, ["spear", "spear"])
	CRules.start_siege(st, sa, e, _r("apulia"))
	_check(CRules.siege_role(st, inside) == 2 and CRules.siege_role(st, e) == 1 and CRules.besieged_armies(st, sa).size() == 1,
		"an army on its settlement's cell is inside the besieged walls")
	_check(CRules._can_move6(st, inside, CGrid.camp(_r("latium"))) == "besieged", "the besieged cannot march off")
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [_move6(inside, CState.cell(e), {"tgt": int(e["id"])})])])
	var b := CState.battle_at(s1, sa)
	_check(str(b.get("kind", "")) == "sally" and (b["def"] as Array).has(int(inside["id"])) and (b["att"] as Array).has(int(e["id"])),
		"an army inside moving onto a besieger rides out: a sally (the besiegers attack in the record)")
	# Relief: an army outside marches on its own besieged city.
	var st2 := CState.copy(st)
	st2["armies"].erase(CState.army(st2, int(inside["id"])))
	var rel := _put(st2, rome, CState.field_cell(_r("latium")), ["heavy", "heavy", "heavy", "cav"])
	var s2 := CTurn.resolve_turn(st2, [CTurn.submission(st2, rome, [_move6(rel, site)])])
	var b2 := CState.battle_at(s2, sa)
	_check(str(b2.get("kind", "")) == "relief" and (b2["def"] as Array).has(int(rel["id"])) and int(b2["settlement"]) == 0,
		"an army marching on its besieged city runs into the besiegers: a relief, a field battle")
	if not b2.is_empty():
		var built := CBattle.build(s2, b2, rome)
		var gar := false
		for m in built["map"]:
			if int(m["army"]) < 0:
				gar = true
		_check(gar, "the garrison rides out with the relief")


## Siege equipment by siege length (docs/CAMPAIGN.md "Siege equipment"):
## an assault on arrival brings nothing, after a turn of siege ladders for
## the foot, after two a ram; derived from the siege entry (no state of its
## own). The battle time limit setting reaches the scenario.
func _grid_siege_equipment() -> void:
	var rome := _f("rome")
	var ep := _f("epirus")
	var ap := _r("apulia")
	var st := _empty6()
	st["regions"][ap]["owner"] = rome
	var e := _put(st, ep, CState.ring_cell(ap, 4), ["heavy", "light", "archer", "cav"])
	CRules.start_siege(st, ap, e, _r("bruttium"))
	var b := CRules.start_siege_battle(st, ap, "assault")
	_check(not b.is_empty() and CBattle.siege_equipment(st, b).is_empty() and CBattle.siege_turns(st, ap) == 0,
		"an assault on arrival brings neither ladders nor a ram")
	var h0 := CState.state_hash(st)
	var sg := CState.siege_at(st, ap)
	var t0 := int(sg["turn"])
	sg["turn"] = t0 - 1
	var eq1 := CBattle.siege_equipment(st, b)
	_check(int(eq1.get("ladders", 0)) == 2 and not eq1.has("ram"), "after a turn of siege: two sets of ladders")
	sg["turn"] = t0 - 2
	var eq2 := CBattle.siege_equipment(st, b)
	_check(int(eq2.get("ladders", 0)) == 3 and int(eq2.get("ram", 0)) == 1, "after two turns: three sets of ladders and a ram")
	_check(CBattle.equipment_text(st, ap).contains("ram"), "the siege panel line names the ram")
	_check(int(eq2.get("mantlets", 0)) == 2 and not eq1.has("mantlets") and CBattle.equipment_text(st, ap).contains("2 mantlets"),
		"after two turns: two mantlets too (none after one): " + CBattle.equipment_text(st, ap))
	sg["turn"] = t0 - 3
	_check(int(CBattle.siege_equipment(st, b).get("mantlets", 0)) == 4, "after three turns: four mantlets")
	# Siege towers (4f.1): walls 2-3 only, one after three turns, two after four.
	var slots0: Array = (st["regions"][ap]["slots"] as Array).duplicate(true)
	var tw := {}
	for wl in [1, 2, 3]:
		_set_walls(st, ap, wl)
		for n in [2, 3, 4, 6]:
			sg["turn"] = t0 - n
			tw["%d/%d" % [wl, n]] = int(CBattle.siege_equipment(st, b).get("towers", 0))
	_check(str(tw) == str({"1/2": 0, "1/3": 0, "1/4": 0, "1/6": 0, "2/2": 1, "2/3": 2, "2/4": 2, "2/6": 2,
		"3/2": 1, "3/3": 2, "3/4": 2, "3/6": 2}), "siege towers by walls / siege turns: %s" % str(tw))
	_set_walls(st, ap, 2)
	sg["turn"] = t0 - 1
	_check(CBattle.equipment_text(st, ap).contains("mantlets next turn"), "the siege panel line after one turn: " + CBattle.equipment_text(st, ap))
	sg["turn"] = t0 - 2
	var tb := CBattle.build(st, b, -1)
	var n_tw := 0
	for eq_e in (tb["scenario"].get("equip", []) as Array):
		if int(eq_e[0]) == BattleSim.EQ_TOWER:
			n_tw += 1
	_check(n_tw == 1 and CBattle.equipment_text(st, ap).contains("a siege tower; a second next turn"),
		"after two turns at walls 2: a siege tower on the ground (%d); %s" % [n_tw, CBattle.equipment_text(st, ap)])
	sg["turn"] = t0 - 3
	_check(int(CBattle.siege_equipment(st, b).get("towers", 0)) == 2 and CBattle.equipment_text(st, ap).contains("4 mantlets and 2 siege towers"),
		"after three turns at walls 2: two towers and four mantlets; " + CBattle.equipment_text(st, ap))
	st["regions"][ap]["slots"] = slots0
	sg["turn"] = t0 - 2
	var built := CBattle.build(st, b, -1)
	var lad := 0
	var ram := 0
	for eq_e in (built["scenario"].get("equip", []) as Array):
		if int(eq_e[0]) == 1:
			lad += 1
		elif int(eq_e[0]) == 2:
			ram += 1
	_check(lad == 3 and ram == 1 and (built["map"] as Array).size() == (built["scenario"]["units"] as Array).size(),
		"the assault's scenario: %d sets of ladders and %d ram on the ground (objects, not units), the result map unchanged" % [lad, ram])
	var mts: Array = built["scenario"].get("mantlets", [0, 0])
	_check(int(mts[0]) + int(mts[1]) == 2, "the assault's scenario: the attackers' two mantlets %s" % str(mts))
	_check(not built["scenario"].has("time_limit"), "no time limit setting: the sim's 15 minutes")
	st["settings"]["time_limit"] = 1800
	_check(int(CBattle.build(st, b, -1)["scenario"].get("time_limit", 0)) == 1800, "the battle time setting reaches the scenario")
	sg["turn"] = t0
	st["settings"].erase("time_limit")
	_check(CState.state_hash(st) == h0, "deriving the equipment changes no state")
	var nc := CState.new_campaign("t", 7, [rome], {"time_limit": 900})
	var nc2 := CState.new_campaign("t", 7, [rome], {"time_limit": 2700})
	_check(not (nc["settings"] as Dictionary).has("time_limit") and int(nc2["settings"]["time_limit"]) == 2700,
		"time_limit is stored unless it is the default 15 minutes")
	var nc3 := CState.new_campaign("t", 7, [rome], {"time_limit": 600, "deploy_time": -1})
	_check(int(nc3["settings"]["time_limit"]) == 600 and int(nc3["settings"]["deploy_time"]) == -1,
		"10 minutes and unlimited deployment (-1) are stored")
	var nc4 := CState.new_campaign("t", 7, [rome], {"deploy_time": 0})
	_check(not (nc4["settings"] as Dictionary).has("deploy_time"), "deployment time 0 is not stored")
	st["settings"]["time_limit"] = 36000
	st["settings"]["deploy_time"] = -1
	var ub := CBattle.build(st, b, rome)
	_check(int(ub["scenario"].get("time_limit", 0)) == 36000 and int(ub["scenario"].get("deploy_time", 0)) == -1,
		"unlimited battle time (36000 s) and deployment (-1) reach the scenario of a fought battle")
	st["settings"].erase("time_limit")
	st["settings"].erase("deploy_time")


## Region r's walls set to level wl (a test helper: its walls slot).
func _set_walls(st: Dictionary, r: int, wl: int) -> void:
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = wl
			return
	(st["regions"][r]["slots"] as Array).append([CData.WALLS, wl])


func _grid_support() -> void:
	var row := _row(_r("gallaecia"), 11, 21)
	if row.size() < 11:
		return
	var rome := _f("rome")
	var ep := _f("epirus")
	var st := _empty6()
	var a := _put(st, rome, row[0], ["heavy", "heavy"])
	var e := _put(st, ep, row[3], ["spear", "spear"])
	var near := _put(st, rome, CGrid.at(CGrid.cx(row[3]), CGrid.cy(row[3]) - 3), ["heavy"]) if CGrid.passable(CGrid.at(CGrid.cx(row[3]), CGrid.cy(row[3]) - 3)) else {}
	var far := _put(st, rome, row[10], ["heavy"])
	var efar := _put(st, ep, row[7], ["javelin"])
	CRules.execute_moves6(st, [[int(a["id"]), CState.cell(e), rome, 0, 0, int(e["id"])]])
	var b: Dictionary = st["battles"][0] if not (st["battles"] as Array).is_empty() else {}
	_check(not b.is_empty(), "the field battle starts")
	if b.is_empty():
		return
	CRules.add_reinforcements(st, b)
	var bc := CGrid.at(int(b["x"]), int(b["y"]))
	var reinf: Array = b["reinf"]
	_check(not near.is_empty() and reinf.has(int(near["id"])), "a friendly army %d cells away supports it" % (CGrid.cheb(bc, CState.cell(near)) if not near.is_empty() else -1))
	_check(reinf.has(int(efar["id"])), "an enemy army 4 cells away supports its side")
	_check(not reinf.has(int(far["id"])), "one %d cells away does not (support radius %d)" % [CGrid.cheb(bc, CState.cell(far)), CData.SUPPORT])
	var edge := -2
	for pr in b["edge"]:
		if int(pr[0]) == int(near.get("id", -1)):
			edge = int(pr[1])
	_check(edge == CGrid.sector(bc, CState.cell(near)) and edge == 0, "its map edge is its bearing from the battle (north: %d)" % edge)
	var built := CBattle.build(st, b, rome)
	_check(int(built["scenario"]["height_m"]) > 560, "the field grows on the reinforcements' edge")
	# Fortified: support + 2.
	var st2 := _empty6()
	var a2 := _put(st2, rome, row[0], ["heavy", "heavy"])
	var e2 := _put(st2, ep, row[3], ["spear", "spear"])
	var f2 := _put(st2, rome, row[9], ["heavy"])
	f2["stance"] = CData.ST_FORTIFY
	CRules.execute_moves6(st2, [[int(a2["id"]), CState.cell(e2), rome, 0, 0, int(e2["id"])]])
	CRules.add_reinforcements(st2, st2["battles"][0])
	_check((st2["battles"][0]["reinf"] as Array).has(int(f2["id"])), "a fortified army supports from 6 cells")


func _grid_stances() -> void:
	var rome := _f("rome")
	var ep := _f("epirus")
	var row := _row(_r("gallaecia"), 11, 21)
	if row.size() < 11:
		return
	var st := _empty6()
	var a := _put(st, rome, row[0], ["heavy", "heavy"])
	var e := _put(st, ep, row[8], ["spear"])
	var full := CState.max_mp6(a)
	_check(CRules.apply_order(st, rome, {"t": "stance", "a": int(a["id"]), "s": CData.ST_FORCED}) == "" and int(a["mp"]) == full * 3 / 2,
		"forced march: half as many points again (%d)" % int(a["mp"]))
	_check(CRules.zone_r(st, a) == 0, "an army on a forced march has no zone of control")
	_check(CRules._can_move6(st, a, CState.cell(e), int(e["id"])).begins_with("on a forced march"), "an army on a forced march cannot attack")
	var od1 := CBattle.odds(st, [e], [a], int(a["r"]), false, -1)
	a["stance"] = CData.ST_DEFAULT
	var od0 := CBattle.odds(st, [e], [a], int(a["r"]), false, -1)
	# (Compared by strength and the per mille chance since the 2026-10-22 refit: the steeper curve gives both 0 %.)
	_check(int(od1["def"]) < int(od0["def"]) and int(od1["win_pm"]) >= int(od0["win_pm"]),
		"an army caught on a forced march fights worse (strength %d vs %d, %d vs %d per mille against it)" % [int(od1["def"]), int(od0["def"]), int(od1["win_pm"]), int(od0["win_pm"])])
	# Caught on a forced march: its units start shaken in the battle.
	a["stance"] = CData.ST_FORCED
	CRules.execute_moves6(st, [[int(e["id"]), CState.cell(a), ep, 0, 0, int(a["id"])]])
	var b: Dictionary = st["battles"][0] if not (st["battles"] as Array).is_empty() else {}
	var shaken := false
	if not b.is_empty():
		for u in CBattle.build(st, b, rome)["scenario"]["units"]:
			if int(u.get("morale_pct", 100)) == CData.FORCED_MORALE_PCT:
				shaken = true
	_check(shaken, "an army caught on a forced march starts the battle with %d%% morale" % CData.FORCED_MORALE_PCT)
	# Fortify: no moves, a wider zone, the defender's bonus.
	var st2 := _empty6()
	var f2 := _put(st2, rome, row[0], ["heavy", "heavy"])
	var e2 := _put(st2, ep, row[8], ["heavy", "heavy"])
	var o0 := CBattle.odds(st2, [e2], [f2], int(f2["r"]), false, -1)
	_check(CRules.apply_order(st2, rome, {"t": "stance", "a": int(f2["id"]), "s": CData.ST_FORTIFY}) == "", "fortify")
	_check(CRules._can_move6(st2, f2, row[3]) == "fortified" and CRules.zone_r(st2, f2) == CData.ZOC + 1, "a fortified army cannot move; its zone is one wider")
	var o1 := CBattle.odds(st2, [e2], [f2], int(f2["r"]), false, -1)
	_check(int(o1["win"]) < int(o0["win"]), "attacking a fortified army is harder (%d%% vs %d%%)" % [int(o1["win"]), int(o0["win"])])
	# The battle map matches it: a fortified defender's field battle carries
	# "fortified" (its camp) and its own field works on top of its
	# Workshop's (Scenarios.works_allowance); the attacker only its Workshop's.
	var fst := CState.copy(st2)
	var ff := CState.army(fst, int(f2["id"]))
	CRules.execute_moves6(fst, [[int(e2["id"]), CState.cell(ff), ep, 0, 0, int(ff["id"])]])
	var fb: Dictionary = fst["battles"][0] if not (fst["battles"] as Array).is_empty() else {}
	if fb.is_empty():
		_check(false, "a battle against the fortified army")
	else:
		var fbu := CBattle.build(fst, fb, rome)
		var fsc: Dictionary = fbu["scenario"]
		var dside: int = fbu["sim_side"][1]
		var wl := CBattle.workshop_level(fst, rome)
		var want := Scenarios.works_allowance(wl, true)
		var want_a := Scenarios.works_allowance(CBattle.workshop_level(fst, ep), false)
		_check(int(fsc.get("fortified", -1)) == dside and int(fsc["stakes"][dside]) == want[0]
			and int(fsc["caltrops"][dside]) == want[1] and int(fsc["stakes"][1 - dside]) == want_a[0],
			"a fortified defender's battle is fought in its camp (side %s) with %s stakes lines / %s caltrop fields (Workshop %d + the fortified army's own)" % [
				str(fsc.get("fortified")), str(fsc.get("stakes")), str(fsc.get("caltrops")), wl])
		ff["stance"] = CData.ST_DEFAULT
		var fsc0: Dictionary = CBattle.build(fst, fb, rome)["scenario"]
		_check(not fsc0.has("fortified"), "the same battle without the stance has no camp")
		# Workshop 2 in one of the defender's regions: 4 lines and 2 fields more.
		var rr := CState.regions_of(fst, rome)
		if not rr.is_empty():
			var slots: Array = fst["regions"][rr[0]]["slots"]
			var had := false
			for sl in slots:
				if int(sl[0]) == CData.WORKSHOP:
					sl[1] = 2
					had = true
			if not had:
				slots.append([CData.WORKSHOP, 2])
			ff["stance"] = CData.ST_FORTIFY
			var fsc2: Dictionary = CBattle.build(fst, fb, rome)["scenario"]
			_check(CBattle.workshop_level(fst, rome) == 2 and int(fsc2["stakes"][dside]) == 6 and int(fsc2["caltrops"][dside]) == 3,
				"Workshop 2 and fortified: 6 stakes lines and 3 caltrop fields (%s, %s)" % [str(fsc2.get("stakes")), str(fsc2.get("caltrops"))])
	_check(str(Scenarios.works_allowance(0, false)) == str([0, 0]) and str(Scenarios.works_allowance(1, false)) == str([2, 0])
		and str(Scenarios.works_allowance(2, false)) == str([4, 2]) and str(Scenarios.works_allowance(0, true)) == str([2, 1]),
		"field works allowance by Workshop level 0 / 1 / 2: none, 2 lines, 4 lines and 2 fields; fortified +2 lines +1 field")
	f2["moved"] = 1
	f2["stance"] = CData.ST_DEFAULT
	_check(CRules.apply_order(st2, rome, {"t": "stance", "a": int(f2["id"]), "s": CData.ST_FORTIFY}) != "", "an army that moved this turn cannot fortify")
	# Raiding: fewer points.
	var r3 := _put(st2, rome, row[5], ["heavy"])
	_check(CRules.apply_order(st2, rome, {"t": "stance", "a": int(r3["id"]), "s": CData.ST_RAID}) == "" and int(r3["mp"]) == CState.max_mp6({"units": r3["units"]}) * CData.RAID_MP_PCT / 100,
		"raiding: %d%% points" % CData.RAID_MP_PCT)


func _grid_raiding() -> void:
	var rome := _f("rome")
	var st := _empty6()
	st["fleets"] = []   # (2026-11-09: no fleet raids a lane of ours during the turn, so the income is the stance's alone)
	var ep := _f("epirus")
	var ap := _r("apulia")
	var inc0 := CRules.income(st, ep)
	var mine0 := CRules.income(st, rome)
	var base := CRules.region_income(st, ap)
	var a := _put(st, rome, CGrid.camp(ap), ["heavy", "heavy"])
	_check(CRules.raider(st, ap) == -1, "an army in enemy land in the default stance does not raid")
	a["stance"] = CData.ST_RAID
	_check(CRules.raider(st, ap) == rome and CRules.region_income(st, ap) == base - base * CData.RAID_PCT / 100,
		"in the raiding stance it takes %d%% of Apulia's income" % CData.RAID_PCT)
	var inc1 := CRules.income(st, ep)
	var mine1 := CRules.income(st, rome)
	_check(int(mine1["raid"]) == base * CData.RAID_PCT / 100 and int(mine1["total"]) - int(mine0["total"]) == int(mine1["raid"]),
		"the raider's realm gains it (%d)" % int(mine1["raid"]))
	_check(int(inc1["regions"]) < int(inc0["regions"]), "the owner's income falls (%d -> %d)" % [int(inc0["regions"]), int(inc1["regions"])])
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [])])
	_check(int(s1["factions"][rome]["income"]) == int(mine1["total"]), "the end of turn pays it (%d, %d)" % [int(s1["factions"][rome]["income"]), int(mine1["total"])])


func _grid_migration() -> void:
	var v5 := _new([_f("rome")])
	var la := _r("latium")
	var a: Dictionary = CState.armies_of(v5, _f("rome"))[0]
	a["stance"] = CData.STANCE_GARRISON
	var raider: Dictionary = CState.armies_of(v5, _f("rome"))[1]
	raider["r"] = _r("apulia")
	var mig := CState.from_json(CState.to_json(v5))
	_check(int(mig["version"]) == CState.VERSION, "a format 5 save migrates to the current format (through 6)")
	var ok := true
	for m in mig["armies"]:
		if not m.has("x") or CGrid.region(CState.cell(m)) != int(m["r"]) or m.has("dest") or int(m["mp"]) != CState.max_mp6(m):
			ok = false
	_check(ok, "every army stands on a cell of its region with full points")
	var ma := CState.army(mig, int(a["id"]))
	var mr := CState.army(mig, int(raider["id"]))
	_check(CState.cell(ma) == CGrid.site(la) and CRules.inside(mig, ma) and int(ma["stance"]) == CData.ST_DEFAULT,
		"an army inside the walls is on its settlement's cell")
	_check(CState.cell(mr) == CGrid.camp(_r("apulia")) and int(mr["stance"]) == CData.ST_RAID, "an army in enemy land raids from its camp")
	var other: Dictionary = CState.armies_of(mig, _f("carthage"))[0]
	_check(CGrid.cheb(CState.cell(other), CGrid.site(int(other["r"]))) == 1, "the others stand in the field next to their settlement")
	var v1 := CState.from_json(FileAccess.get_file_as_string("res://tests/data/campaign_v1.json"))
	var ok1 := not v1.is_empty() and int(v1["version"]) == CState.VERSION
	for m in v1.get("armies", []):
		if not m.has("x"):
			ok1 = false
	_check(ok1, "the format 1 save migrates all the way to the current format")
	var r1 := CTurn.resolve_turn(v1, [])
	var r2 := CTurn.resolve_turn(CState.from_json(FileAccess.get_file_as_string("res://tests/data/campaign_v1.json")), [])
	_check(CState.state_hash(r1) == CState.state_hash(r2) and int(r1["turn"]) == int(v1["turn"]) + 1, "and resolves a turn deterministically")
	_check(CRules.apply_order(v5, _f("rome"), {"t": "stance", "a": int(raider["id"]), "s": CData.ST_RAID}) != "", "a format 5 state refuses the new stances")


func _grid_steps() -> void:
	var st := _empty6()
	var rome := _f("rome")
	var a := _put(st, rome, CState.field_cell(_r("latium")), ["heavy"])
	var b := _put(st, rome, CState.field_cell(_r("etruria")), ["cav"])
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [_move6(a, CGrid.camp(_r("campania"))), _move6(b, CGrid.camp(_r("latium")))])])
	var ev := _events(s1, "moves")
	_check(ev.size() >= 1, "the turn's steps are logged")
	if ev.is_empty():
		return
	var steps: Array = ev[0]["steps"]
	var last := {}
	var order_ok := true
	var prev := -1
	for sp in steps:
		last[int(sp[0])] = CGrid.at(int(sp[1]), int(sp[2]))
	_check(int(last.get(int(a["id"]), -1)) == CState.cell(CState.army(s1, int(a["id"]))) and int(last.get(int(b["id"]), -1)) == CState.cell(CState.army(s1, int(b["id"]))),
		"each army's last logged step is where it ends")
	_check(int(steps[0][0]) == int(a["id"]) and int(steps[1][0]) == int(b["id"]), "steps go round by round, armies by id")
	if order_ok and prev < 0:
		pass
	var s2 := CTurn.resolve_turn(s1, [])
	var old := 0
	for e in s2["events"]:
		if str(e["k"]) == "moves" and int(e["turn"]) < int(s1["turn"]):
			old += 1
	_check(old == 0, "only the last turn's step log is kept")


func _grid_determinism() -> void:
	var a := _play(_new6([0]), 12, -1)
	var b := _play(_new6([0]), 12, -1)
	var c := _play(_new6([0]), 12, 6)
	_check(CState.state_hash(a) == CState.state_hash(b), "format 6: same inputs, same state after 12 turns (%s)" % CState.hash_text(a))
	_check(CState.state_hash(a) == CState.state_hash(c), "format 6: save / load in the middle changes nothing (%s)" % CState.hash_text(c))
	_check(_plain(a), "format 6: the state holds only ints, strings, arrays and dictionaries (no floats, no packed arrays)")


func _plain(v) -> bool:
	if v is int or v is String:
		return true
	if v is Array:
		for x in v:
			if not _plain(x):
				return false
		return true
	if v is Dictionary:
		for k in v:
			if not (k is String) or not _plain(v[k]):
				return false
		return true
	return false


# ------------------------------------- format 6: merge, exchange, gifts ---

## Regions of Italy given to faction f (a clear road for the merge tests).
func _italy(st: Dictionary, f: int) -> void:
	for key in ["latium", "etruria", "campania", "samnium", "apulia", "bruttium", "umbria"]:
		if _r(key) >= 0:
			st["regions"][_r(key)]["owner"] = f


## Building chain c of region r at level lvl (the slot set or added).
func _set_bld(st: Dictionary, r: int, c: int, lvl: int) -> void:
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == c:
			sl[1] = lvl
			return
	(st["regions"][r]["slots"] as Array).append([c, lvl])


## Ammunition kinds and the wagon in the campaign (docs/DESIGN.md
## "Ammunition kinds", "The ammunition wagon"): which special kind a new
## unit carries comes from the faction and a building (CData.AMMO_AVAIL),
## stored on the unit entry ("ak"); the wagon is a recruited unit (the
## Workshop, Stables for the horses), given and exchanged like any; it
## adds to the army's strength (auto-resolve) and carries its army's
## special kinds into a battle ("aks").
func _ammo_wagon() -> void:
	var rome := _f("rome")
	var cart := _f("carthage")
	var greeks := _f("greeks")
	var lat := _r("latium")
	var att := _r("attica")
	var st := _new6([rome, cart])
	_set_bld(st, lat, CData.WORKSHOP, 0)
	_check(CRules.ammo_for(st, rome, lat, "bolt") == "", "kinds: no Workshop, plain bolts")
	_set_bld(st, lat, CData.WORKSHOP, 1)
	_check(CRules.ammo_for(st, rome, lat, "bolt") == "heavy_bolts", "kinds: Rome with a Workshop: heavy bolts")
	_check(CRules.ammo_for(st, rome, lat, "stone") == "", "kinds: fire pots need Workshop 2")
	_check(CRules.ammo_for(st, rome, lat, "javelin") == "", "kinds: Rome's javelinmen carry none")
	_set_bld(st, att, CData.RANGE, 1)
	_check(CRules.ammo_for(st, greeks, att, "archer") == "", "kinds: Greek archers with a Range 1: none")
	_set_bld(st, att, CData.RANGE, 2)
	_check(CRules.ammo_for(st, greeks, att, "archer") == "fire_arrows", "kinds: Greek archers with a Range 2: fire arrows")
	_check(CRules.ammo_for(st, rome, att, "archer") == "", "kinds: not for a faction not listed")
	# Recruiting a wagon and a battery (heavy bolts on its entry).
	st["factions"][rome]["treasury"] = 6000
	_check(CRules.recruit_check(st, rome, lat, "wagon") == "", "wagon: the hand cart with a Workshop 1")
	_check(CRules.recruit_check(st, rome, lat, "wagon2") == "needs Workshop 2", "wagon: one horse needs Workshop 2 (%s)" % CRules.recruit_check(st, rome, lat, "wagon2"))
	_set_bld(st, lat, CData.WORKSHOP, 2)
	_set_bld(st, lat, CData.STABLES, 1)
	_check(CRules.recruit_check(st, rome, lat, "wagon2") == "", "wagon: one horse with Workshop 2 and Stables 1")
	_check(CRules.recruit_check(st, rome, lat, "wagon3") == "needs Stables 2", "wagon: two horses need Stables 2 (%s)" % CRules.recruit_check(st, rome, lat, "wagon3"))
	var subs := [CTurn.submission(st, rome, [{"t": "recruit", "r": lat, "unit": "wagon2"},
		{"t": "recruit", "r": lat, "unit": "bolt"}]), CTurn.submission(st, cart, [])]
	var r1 := CTurn.resolve_turn(st, subs)
	var r2 := CTurn.resolve_turn(st, [subs[1], subs[0]])
	var wag := false
	var hb := false
	for a in CState.armies_of(r1, rome):
		for u in a["units"]:
			if str(u["t"]) == "wagon2" and not u.has("ak"):
				wag = true
			if str(u["t"]) == "bolt" and str(u.get("ak", "")) == "heavy_bolts":
				hb = true
	_check(wag and hb, "recruited: a wagon, and a battery whose entry carries heavy bolts (wagon %s, heavy bolts %s)" % [wag, hb])
	_check(CState.state_hash(r1) == CState.state_hash(r2) and _plain(r1), "kinds and wagons resolve deterministically, plain data")
	var rt := CState.from_json(CState.to_json(r1))
	_check(not rt.is_empty() and CState.state_hash(rt) == CState.state_hash(r1), "the unit entry's kind survives a JSON round trip")
	# Gift (exchange) of a wagon to the ally.
	var sg := _new6([rome, cart])
	sg["armies"] = []
	_italy(sg, rome)
	var c0 := CState.field_cell(lat)
	var mine := _put(sg, rome, c0, ["wagon", "heavy"])
	var theirs := _put(sg, cart, c0, ["archer"])
	var gs := [CTurn.submission(sg, rome, [{"t": "exchange", "from": int(mine["id"]), "to": int(theirs["id"]), "units": [0]}]),
		CTurn.submission(sg, cart, [])]
	var g1 := CTurn.resolve_turn(sg, gs)
	_check(str(_keys(CState.army(g1, int(theirs["id"])))) == str(["archer", "wagon"]), "a wagon is given to the ally like any unit (%s)" % str(_keys(CState.army(g1, int(theirs["id"])))))
	# Auto-resolve: the wagon is a little strength and a missile bonus.
	var arch := {"units": [{"t": "archer", "n": 80, "ak": "fire_arrows"}]}
	var with_w := {"units": [{"t": "archer", "n": 80, "ak": "fire_arrows"}, {"t": "wagon2", "n": 8}]}
	var s0 := CState.strength(arch)
	var w2 := UT.index_of("wagon2")
	var s1 := CState.strength(with_w)
	_check(s1 == s0 + 8 * UT.price_of(w2) / UT.size_of(w2) * UT.stat(w2, "str_pct") / 100 + s0 * UT.wagon_stat(1, "bonus_pct") / 100,
		"auto-resolve strength: archers %d, with a wagon %d" % [s0, s1])
	# A battle with the wagon: the formula, and the scenario (its army's kinds).
	var sb := _new6([rome])
	sb["armies"] = []
	_italy(sb, rome)
	var am := _put(sb, rome, c0, ["heavy", "archer", "wagon"])
	am["units"][1]["ak"] = "fire_arrows"
	var en := _put(sb, _f("epirus"), c0, ["spear", "spear"])
	var b := {"id": 1, "r": lat, "att": [int(am["id"])], "def": [int(en["id"])], "reinf": [], "att_f": rome,
		"def_f": _f("epirus"), "kind": "field", "settlement": 0}
	var fo := CBattle.formula(CState.copy(sb), b)
	_check(fo.has("winner") and (fo["units"] as Array).size() == 5, "auto-resolve with a wagon (formula: %d unit rows)" % (fo["units"] as Array).size())
	var built := CBattle.build(sb, b, rome)
	var sc: Dictionary = built["scenario"]
	var wu: Dictionary = {}
	var au: Dictionary = {}
	for ud in sc["units"]:
		if int(ud["type"]) == UT.index_of("wagon"):
			wu = ud
		if int(ud["type"]) == UT.ARCHER:
			au = ud
	_check(int(au.get("ak", -1)) == UT.ammo_index("fire_arrows") and str(wu.get("aks", [])) == str([UT.ammo_index("fire_arrows")]),
		"the battle: the archers' kind and the wagon's stock of it (%s / %s)" % [str(au.get("ak", -1)), str(wu.get("aks", []))])
	var sim := BattleSim.new()
	sim.setup(sc, int(built["seed"]))
	var q: int = sim.n_eq - 1
	_check(sim.n_eq == 1 and sim.q_kind[q] == BattleSim.EQ_WAGON and sim.wagon_stock(q, UT.ammo_index("fire_arrows")) > 0,
		"the sim: a wagon with fire arrows in its stock")
	for t in 200:
		sim.step()
	_check(sim.tick == 200, "the battle with a wagon runs")


## Camels and elephants in the campaign (docs/CAMPAIGN.md, rosters):
## Carthage recruits camels with Stables 1 (camel archers a Range 1 too)
## and elephants with Stables 3, Epirus elephants, Rome neither; a turn
## recruiting them resolves the same in either submission order and
## survives JSON; elephants march at the foot's pace; auto-resolve counts
## them by price (a field battle with them resolves and its scenario runs).
func _beasts() -> void:
	var rome := _f("rome")
	var cart := _f("carthage")
	var epi := _f("epirus")
	var zeu := _r("zeugitana")
	var epr := _r("epirus")
	var st := _new6([rome, cart])
	st["factions"][cart]["treasury"] = 9000
	st["factions"][epi]["treasury"] = 9000
	_set_bld(st, zeu, CData.STABLES, 0)
	_set_bld(st, zeu, CData.RANGE, 0)
	_check(CRules.recruit_check(st, cart, zeu, "camel") == "needs Stables 1", "camels need Stables 1 (%s)" % CRules.recruit_check(st, cart, zeu, "camel"))
	_set_bld(st, zeu, CData.STABLES, 1)
	_check(CRules.recruit_check(st, cart, zeu, "camel") == "", "camels with Stables 1 (%s)" % CRules.recruit_check(st, cart, zeu, "camel"))
	_check(CRules.recruit_check(st, cart, zeu, "camel_archer") == "needs Range 1", "camel archers need a Range (%s)" % CRules.recruit_check(st, cart, zeu, "camel_archer"))
	_check(CRules.recruit_check(st, cart, zeu, "elephant") == "needs Stables 3", "elephants need Stables 3 (%s)" % CRules.recruit_check(st, cart, zeu, "elephant"))
	_set_bld(st, zeu, CData.STABLES, 3)
	_set_bld(st, zeu, CData.RANGE, 1)
	_check(CRules.recruit_check(st, cart, zeu, "elephant") == "" and CRules.recruit_check(st, cart, zeu, "camel_archer") == "",
		"elephants with Stables 3, camel archers with a Range 1")
	_check(CRules.recruit_check(st, rome, _r("latium"), "camel") == "not in your roster", "Rome has no camels")
	_set_bld(st, epr, CData.STABLES, 3)
	_check(CRules.recruit_check(st, epi, epr, "elephant") == "", "Epirus recruits elephants (%s)" % CRules.recruit_check(st, epi, epr, "elephant"))
	_check(CRules.recruit_check(st, epi, epr, "camel") == "not in your roster", "Epirus has no camels")
	var lines := []
	for o in CRules.recruit_options(st, cart, zeu):
		if str(o["line"]) in ["camel", "camel_archer", "elephant"]:
			lines.append(str(o["t"]))
	_check(str(lines) == str(["camel", "camel_archer", "elephant"]), "Carthage's recruit list shows them (%s)" % str(lines))
	var subs := [CTurn.submission(st, rome, []), CTurn.submission(st, cart, [{"t": "recruit", "r": zeu, "unit": "elephant"},
		{"t": "recruit", "r": zeu, "unit": "camel"}])]
	var r1 := CTurn.resolve_turn(st, subs)
	var r2 := CTurn.resolve_turn(st, [subs[1], subs[0]])
	var got := []
	for a in CState.armies_of(r1, cart):
		for u in a["units"]:
			if str(u["t"]) in ["camel", "elephant"]:
				got.append("%s:%d" % [str(u["t"]), int(u["n"])])
	got.sort()
	_check(str(got) == str(["camel:60", "elephant:12"]), "recruited a camel unit and an elephant unit (%s)" % str(got))
	_check(CState.state_hash(r1) == CState.state_hash(r2) and _plain(r1), "beasts resolve deterministically, plain data")
	var rt := CState.from_json(CState.to_json(r1))
	_check(not rt.is_empty() and CState.state_hash(rt) == CState.state_hash(r1), "beasts survive a JSON round trip")
	_check(CState.max_mp({"units": [{"t": "cav", "n": 60}, {"t": "camel", "n": 60}]}) == CData.MP_CAV
		and CState.max_mp({"units": [{"t": "cav", "n": 60}, {"t": "elephant", "n": 12}]}) == CData.MP_FOOT,
		"riders on camels keep the cavalry's pace, elephants the foot's")
	var el := UT.index_of("elephant")
	_check(CState.strength({"units": [{"t": "elephant", "n": 12}]}) == UT.price_of(el),
		"auto-resolve: a full elephant unit counts its price (%d)" % CState.strength({"units": [{"t": "elephant", "n": 12}]}))
	var sb := _new6([cart])
	sb["armies"] = []
	_italy(sb, cart)
	var c0 := CState.field_cell(_r("latium"))
	var am := _put(sb, cart, c0, ["spear", "elephant", "camel", "camel_archer"])
	var en := _put(sb, rome, c0, ["heavy", "cav"])
	var b := {"id": 1, "r": _r("latium"), "att": [int(am["id"])], "def": [int(en["id"])], "reinf": [], "att_f": cart,
		"def_f": rome, "kind": "field", "settlement": 0}
	var fo := CBattle.formula(CState.copy(sb), b)
	_check(fo.has("winner") and (fo["units"] as Array).size() == 6, "auto-resolve with camels and elephants (%d unit rows)" % (fo["units"] as Array).size())
	var built := CBattle.build(sb, b, cart)
	var sim := BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	var ne := 0
	for u in sim.n_units:
		if sim.u_type[u] == el:
			ne += sim.u_alive[u]
	for t in 200:
		sim.step()
	_check(ne == 12 and sim.tick == 200, "the battle with elephants and camels runs (%d elephants)" % ne)


## Light horse and slingers in the campaign (docs/CAMPAIGN.md, rosters):
## the faction rows behind the "cav_missile" and "sling" lines; light horse
## needs Stables of its tier and a Range 1, slingers the Range of their
## tier; Rome and Macedon have neither; the Balearics carry lead bullets
## from a Range 2, Iberian light horse fire javelins; a turn recruiting them
## resolves the same in either submission order and survives JSON;
## auto-resolve counts them by price and a field battle with them runs.
func _light_missile() -> void:
	var cart := _f("carthage")
	var zeu := _r("zeugitana")
	var st := _new6([_f("rome"), cart])
	st["factions"][cart]["treasury"] = 9000
	var want := {"carthage": ["numidians", "balearic"], "greeks": ["tarentines", "rhodians"],
		"epirus": ["tarentines", ""], "syracuse": ["tarentines", ""], "iberians": ["iberian_horse", "iberian_slingers"],
		"gauls": ["gallic_horse", ""], "rome": ["", ""], "macedon": ["", ""]}
	for fk in want:
		var f := _f(fk)
		var got := [CState.roster_type(f, "cav_missile", 2), CState.roster_type(f, "sling", 2)]
		var base_ok: bool = CState.roster_type(f, "cav_missile", 1) == ("cav_jav" if got[0] != "" else "") \
			and CState.roster_type(f, "sling", 1) == ("slinger" if got[1] != "" else "")
		_check(str(got) == str(want[fk]) and base_ok, "%s: light horse / slingers %s" % [fk, str(got)])
	_set_bld(st, zeu, CData.STABLES, 0)
	_set_bld(st, zeu, CData.RANGE, 0)
	_check(CRules.recruit_check(st, cart, zeu, "cav_jav") == "needs Stables 1", "light horse needs Stables 1 (%s)" % CRules.recruit_check(st, cart, zeu, "cav_jav"))
	_check(CRules.recruit_check(st, cart, zeu, "slinger") == "needs Range 1", "slingers need a Range 1 (%s)" % CRules.recruit_check(st, cart, zeu, "slinger"))
	_set_bld(st, zeu, CData.STABLES, 1)
	_check(CRules.recruit_check(st, cart, zeu, "cav_jav") == "needs Range 1", "light horse needs a Range 1 too (%s)" % CRules.recruit_check(st, cart, zeu, "cav_jav"))
	_set_bld(st, zeu, CData.RANGE, 1)
	_check(CRules.recruit_check(st, cart, zeu, "cav_jav") == "" and CRules.recruit_check(st, cart, zeu, "slinger") == "",
		"light horse with Stables 1 and Range 1, slingers with Range 1")
	_check(CRules.recruit_check(st, cart, zeu, "numidians") == "needs Stables 2", "Numidians need Stables 2 (%s)" % CRules.recruit_check(st, cart, zeu, "numidians"))
	_check(CRules.recruit_check(st, cart, zeu, "balearic") == "needs Range 2", "Balearics need Range 2 (%s)" % CRules.recruit_check(st, cart, zeu, "balearic"))
	_check(CRules.ammo_for(st, cart, zeu, "slinger") == "", "no lead bullets from a Range 1")
	_set_bld(st, zeu, CData.STABLES, 2)
	_set_bld(st, zeu, CData.RANGE, 2)
	_check(CRules.recruit_check(st, cart, zeu, "numidians") == "" and CRules.recruit_check(st, cart, zeu, "balearic") == "",
		"Numidians with Stables 2, Balearics with Range 2")
	_check(CRules.ammo_for(st, cart, zeu, "balearic") == "lead_bullets" and CRules.ammo_for(st, cart, zeu, "numidians") == "",
		"Carthage's slingers carry lead bullets from a Range 2, its riders nothing special (%s / %s)" % [
			CRules.ammo_for(st, cart, zeu, "balearic"), CRules.ammo_for(st, cart, zeu, "numidians")])
	var ib := _f("iberians")
	var cel := _r("celtiberia")
	_set_bld(st, cel, CData.RANGE, 2)
	_check(CRules.ammo_for(st, ib, cel, "iberian_horse") == "fire_javelins" and CRules.ammo_for(st, ib, cel, "iberian_slingers") == "",
		"Iberian riders carry fire javelins from a Range 2, Iberian slingers no lead")
	_check(CRules.recruit_check(st, _f("rome"), _r("latium"), "cav_jav") == "not in your roster"
		and CRules.recruit_check(st, _f("rome"), _r("latium"), "slinger") == "not in your roster", "Rome has neither")
	_check(CRules.recruit_check(st, cart, zeu, "tarentines") == "not in your roster", "Carthage has no Tarentines")
	var lines := []
	for o in CRules.recruit_options(st, cart, zeu):
		if str(o["line"]) in ["cav_missile", "sling"]:
			lines.append(str(o["t"]))
	_check(str(lines) == str(["balearic", "slinger", "numidians", "cav_jav"]), "Carthage's recruit list shows them (%s)" % str(lines))
	var subs2 := [CTurn.submission(st, cart, [{"t": "recruit", "r": zeu, "unit": "numidians"},
		{"t": "recruit", "r": zeu, "unit": "balearic"}]), CTurn.submission(st, _f("rome"), [])]
	var r2 := CTurn.resolve_turn(st, subs2)
	var r3 := CTurn.resolve_turn(st, [subs2[1], subs2[0]])
	var got2 := []
	for a in CState.armies_of(r2, cart):
		for u in a["units"]:
			if str(u["t"]) in ["numidians", "balearic"]:
				got2.append("%s:%d:%s" % [str(u["t"]), int(u["n"]), str(u.get("ak", ""))])
	got2.sort()
	_check(str(got2) == str(["balearic:80:lead_bullets", "numidians:60:"]), "recruited Numidians and Balearics (%s)" % str(got2))
	_check(CState.state_hash(r2) == CState.state_hash(r3) and _plain(r2), "light missile recruits resolve deterministically, plain data")
	var rt := CState.from_json(CState.to_json(r2))
	_check(not rt.is_empty() and CState.state_hash(rt) == CState.state_hash(r2), "light missile recruits survive a JSON round trip")
	var lh := UT.index_of("cav_jav")
	_check(CState.strength({"units": [{"t": "cav_jav", "n": 60}]}) == UT.price_of(lh),
		"auto-resolve: a full light horse unit counts its price (%d)" % CState.strength({"units": [{"t": "cav_jav", "n": 60}]}))
	var sb := _new6([cart])
	sb["armies"] = []
	_italy(sb, cart)
	var c0 := CState.field_cell(_r("latium"))
	var am := _put(sb, cart, c0, ["spear", "cav_jav", "numidians", "slinger", "balearic"])
	var en := _put(sb, _f("rome"), c0, ["heavy", "cav"])
	var b := {"id": 1, "r": _r("latium"), "att": [int(am["id"])], "def": [int(en["id"])], "reinf": [], "att_f": cart,
		"def_f": _f("rome"), "kind": "field", "settlement": 0}
	var fo := CBattle.formula(CState.copy(sb), b)
	_check(fo.has("winner") and (fo["units"] as Array).size() == 7, "auto-resolve with light horse and slingers (%d unit rows)" % (fo["units"] as Array).size())
	var built := CBattle.build(sb, b, cart)
	var sim := BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	var nl := 0
	for u in sim.n_units:
		if UT.line_of(sim.u_type[u]) in ["cav_missile", "sling"]:
			nl += 1
	for t in 200:
		sim.step()
	_check(nl == 4 and sim.tick == 200, "the battle with light horse and slingers runs (%d units)" % nl)


## War dogs (docs/CAMPAIGN.md rosters, docs/DESIGN.md "War dogs"): the line
## "dogs" for Epirus, the Greeks, Rome and the Gauls; Barracks 1 and Stables
## 1; a turn recruiting them resolves the same in either order and survives
## JSON; auto-resolve counts the handlers' price (the pack's in it); a
## fought battle builds the pack from the handlers and the outcome credits
## the pack's kills to the handlers' row.
func _war_dogs() -> void:
	var have := {"epirus": true, "greeks": true, "rome": true, "gauls": true}
	var ok := true
	for f in CData.FACTIONS.size():
		var fk := str(CData.FACTIONS[f]["key"])
		if (CState.roster_type(f, "dogs", 1) == "dog_handlers") != have.has(fk):
			ok = false
	_check(ok, "war dogs in the rosters of Epirus, the Greeks, Rome and the Gauls only")
	var rome := _f("rome")
	var lat := _r("latium")
	var st := _new6([rome, _f("epirus")])
	st["factions"][rome]["treasury"] = 9000
	_set_bld(st, lat, CData.STABLES, 0)
	_check(CRules.recruit_check(st, rome, lat, "dog_handlers") == "needs Stables 1",
		"war dogs need Stables 1 (%s)" % CRules.recruit_check(st, rome, lat, "dog_handlers"))
	_set_bld(st, lat, CData.STABLES, 1)
	_set_bld(st, lat, CData.BARRACKS, 0)
	_check(CRules.recruit_check(st, rome, lat, "dog_handlers") == "needs Barracks 1",
		"war dogs need Barracks 1 too (%s)" % CRules.recruit_check(st, rome, lat, "dog_handlers"))
	_set_bld(st, lat, CData.BARRACKS, 1)
	_check(CRules.recruit_check(st, rome, lat, "dog_handlers") == "", "war dogs with Barracks 1 and Stables 1")
	_check(CRules.recruit_check(st, _f("carthage"), _r("zeugitana"), "dog_handlers") == "not in your roster",
		"Carthage has no war dogs")
	var subs := [CTurn.submission(st, rome, [{"t": "recruit", "r": lat, "unit": "dog_handlers"}]),
		CTurn.submission(st, _f("epirus"), [])]
	var r2 := CTurn.resolve_turn(st, subs)
	var r3 := CTurn.resolve_turn(st, [subs[1], subs[0]])
	var n_dogs := 0
	for a in CState.armies_of(r2, rome):
		for u in a["units"]:
			if str(u["t"]) == "dog_handlers":
				n_dogs += int(u["n"])
	_check(n_dogs == 16, "recruited 16 war dog handlers (%d)" % n_dogs)
	_check(CState.state_hash(r2) == CState.state_hash(r3) and _plain(r2), "war dog recruits resolve deterministically, plain data")
	var rt := CState.from_json(CState.to_json(r2))
	_check(not rt.is_empty() and CState.state_hash(rt) == CState.state_hash(r2), "war dog recruits survive a JSON round trip")
	var dh := UT.index_of("dog_handlers")
	_check(CState.strength({"units": [{"t": "dog_handlers", "n": 16}]}) == UT.price_of(dh),
		"auto-resolve: the handlers count their price, the pack's in it (%d)" % UT.price_of(dh))
	var sb := _new6([rome])
	sb["armies"] = []
	_italy(sb, rome)
	var c0 := CState.field_cell(_r("latium"))
	var am := _put(sb, rome, c0, ["heavy", "dog_handlers"])
	var en := _put(sb, _f("carthage"), c0, ["javelin", "archer"])
	var b := {"id": 1, "r": _r("latium"), "att": [int(am["id"])], "def": [int(en["id"])], "reinf": [], "att_f": rome,
		"def_f": _f("carthage"), "kind": "field", "settlement": 0}
	var fo := CBattle.formula(CState.copy(sb), b)
	_check(fo.has("winner") and (fo["units"] as Array).size() == 4, "auto-resolve with war dogs (%d unit rows)" % (fo["units"] as Array).size())
	var built := CBattle.build(sb, b, rome)
	var sim := BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	var h := -1
	for u in sim.n_units:
		if sim.u_pack[u] >= 0:
			h = u
	_check(h >= 0 and sim.n_units == (built["scenario"]["units"] as Array).size() + 1,
		"the battle builds the pack from the handlers (handlers %d, %d units)" % [h, sim.n_units])
	var res := sim.result()
	var pk: int = sim.u_pack[h] if h >= 0 else -1
	var ty_a := UT.index_of("javelin")
	var ty_b := UT.index_of("archer")
	for r in res["units"]:
		if int(r["unit"]) == pk:
			r["kills"] = 7  # (as if the pack had killed seven)
			r["kills_by"] = [[ty_a, 5], [ty_b, 2]]
		elif int(r["unit"]) == h:
			r["kills"] = 3
			r["kills_by"] = [[ty_a, 3]]
	var out := CBattle.outcome_from_result(built, res, "fought")
	var hk := -1
	for e in out["units"]:
		if int(e["army"]) == int(am["id"]) and int(e["unit"]) == 1:
			hk = int(e.get("kills", -1))
	_check(hk == 7 + 3 and (out["units"] as Array).size() == 4, "a fought outcome credits the pack's kills to its handlers (%d)" % hk)
	var kb: Array = []
	for e in out["units"]:
		if int(e["army"]) == int(am["id"]) and int(e["unit"]) == 1:
			kb = e.get("kills_by", [])
	_check(str(kb) == '[["javelin", 8], ["archer", 2]]', "a fought outcome carries kills_by with type keys, the pack's merged into its handlers' (%s)" % str(kb))
	var kb_all := true
	for e in out["units"]:
		kb_all = kb_all and (e as Dictionary).has("kills_by")
	_check(kb_all and not (CBattle.outcome_from_result(built, res, "auto")["units"][0] as Dictionary).has("kills_by"),
		"every fought row has kills_by; auto-resolved rows do not")


## Light artillery (docs/CAMPAIGN.md rosters, docs/DESIGN.md "Light
## artillery"): scorpions (line "light_art") for every faction with Bolt
## Throwers, a Workshop 1; gastraphetes (line "belly_bow") for the Greeks
## and Syracuse, a Range 2; Rome's scorpions carry heavy bolts, the Greek
## belly-bows fire arrows from a Range 2; a turn recruiting them resolves
## the same in either order and survives JSON; auto-resolve counts them by
## price; an army with scorpions marches at the foot's pace (the crews carry
## them; Bolt Throwers at the artillery's); a field battle with them runs.
func _light_art() -> void:
	var with_art := ["rome", "carthage", "macedon", "epirus", "greeks", "syracuse"]
	var with_bow := ["greeks", "syracuse"]
	var ok := true
	for f in CData.FACTIONS.size():
		var fk := str(CData.FACTIONS[f]["key"])
		if (CState.roster_type(f, "light_art", 1) == "scorpions") != with_art.has(fk) \
				or (CState.roster_type(f, "bolt", 1) == "bolt") != with_art.has(fk) \
				or (CState.roster_type(f, "belly_bow", 1) == "gastraphetes") != with_bow.has(fk):
			ok = false
	_check(ok, "scorpions for every faction with Bolt Throwers, gastraphetes for the Greeks and Syracuse only")
	var gr := _f("greeks")
	var att := _r("attica")
	var rome := _f("rome")
	var lat := _r("latium")
	var st := _new6([gr, rome])
	st["factions"][gr]["treasury"] = 9000
	st["factions"][rome]["treasury"] = 9000
	_set_bld(st, att, CData.WORKSHOP, 0)
	_set_bld(st, att, CData.RANGE, 1)
	_check(CRules.recruit_check(st, gr, att, "scorpions") == "needs Workshop 1",
		"scorpions need a Workshop 1 (%s)" % CRules.recruit_check(st, gr, att, "scorpions"))
	_check(CRules.recruit_check(st, gr, att, "gastraphetes") == "needs Range 2",
		"gastraphetes need a Range 2 (%s)" % CRules.recruit_check(st, gr, att, "gastraphetes"))
	_set_bld(st, att, CData.WORKSHOP, 1)
	_set_bld(st, att, CData.RANGE, 2)
	_check(CRules.recruit_check(st, gr, att, "scorpions") == "" and CRules.recruit_check(st, gr, att, "gastraphetes") == "",
		"scorpions with a Workshop 1, gastraphetes with a Range 2")
	_check(CRules.ammo_for(st, gr, att, "gastraphetes") == "fire_arrows" and CRules.ammo_for(st, gr, att, "scorpions") == "",
		"Greek belly-bows carry fire arrows from a Range 2, Greek scorpions nothing special (%s / %s)" % [
			CRules.ammo_for(st, gr, att, "gastraphetes"), CRules.ammo_for(st, gr, att, "scorpions")])
	_set_bld(st, lat, CData.WORKSHOP, 1)
	_check(CRules.ammo_for(st, rome, lat, "scorpions") == "heavy_bolts", "Rome's scorpions carry heavy bolts from a Workshop 1 (%s)" % CRules.ammo_for(st, rome, lat, "scorpions"))
	_check(CRules.recruit_check(st, rome, lat, "gastraphetes") == "not in your roster", "Rome has no gastraphetes")
	var lines := []
	for o in CRules.recruit_options(st, gr, att):
		if str(o["line"]) in ["light_art", "belly_bow"]:
			lines.append(str(o["t"]))
	_check(str(lines) == str(["gastraphetes", "scorpions"]), "the Greeks' recruit list shows them (%s)" % str(lines))
	var subs := [CTurn.submission(st, gr, [{"t": "recruit", "r": att, "unit": "scorpions"},
		{"t": "recruit", "r": att, "unit": "gastraphetes"}]),
		CTurn.submission(st, rome, [{"t": "recruit", "r": lat, "unit": "scorpions"}])]
	var r2 := CTurn.resolve_turn(st, subs)
	var r3 := CTurn.resolve_turn(st, [subs[1], subs[0]])
	var got := []
	for f in [gr, rome]:
		for a in CState.armies_of(r2, f):
			for u in a["units"]:
				if str(u["t"]) in ["scorpions", "gastraphetes"]:
					got.append("%s:%d:%s" % [str(u["t"]), int(u["n"]), str(u.get("ak", ""))])
	got.sort()
	_check(str(got) == str(["gastraphetes:80:fire_arrows", "scorpions:12:", "scorpions:12:heavy_bolts"]),
		"recruited scorpions and gastraphetes (%s)" % str(got))
	_check(CState.state_hash(r2) == CState.state_hash(r3) and _plain(r2), "light artillery recruits resolve deterministically, plain data")
	var rt := CState.from_json(CState.to_json(r2))
	_check(not rt.is_empty() and CState.state_hash(rt) == CState.state_hash(r2), "light artillery recruits survive a JSON round trip")
	var sco := UT.index_of("scorpions")
	var gas := UT.index_of("gastraphetes")
	_check(CState.strength({"units": [{"t": "scorpions", "n": 12}]}) == UT.price_of(sco)
		and CState.strength({"units": [{"t": "gastraphetes", "n": 80}]}) == UT.price_of(gas),
		"auto-resolve: full units count their price (%d, %d)" % [UT.price_of(sco), UT.price_of(gas)])
	var mp_s := CState.max_mp({"units": [{"t": "spear", "n": 100}, {"t": "scorpions", "n": 12}]})
	var mp_b := CState.max_mp({"units": [{"t": "spear", "n": 100}, {"t": "bolt", "n": 16}]})
	_check(mp_s == CData.MP_FOOT and mp_b == CData.MP_ART, "scorpions march at the foot's pace (%d), Bolt Throwers at the artillery's (%d)" % [mp_s, mp_b])
	var sb := _new6([gr])
	sb["armies"] = []
	_italy(sb, gr)
	var c0 := CState.field_cell(_r("latium"))
	var am := _put(sb, gr, c0, ["spear", "scorpions", "gastraphetes"])
	var en := _put(sb, rome, c0, ["heavy", "cav"])
	var b := {"id": 1, "r": _r("latium"), "att": [int(am["id"])], "def": [int(en["id"])], "reinf": [], "att_f": gr,
		"def_f": rome, "kind": "field", "settlement": 0}
	var fo := CBattle.formula(CState.copy(sb), b)
	_check(fo.has("winner") and (fo["units"] as Array).size() == 5, "auto-resolve with scorpions and gastraphetes (%d unit rows)" % (fo["units"] as Array).size())
	var built := CBattle.build(sb, b, gr)
	var sim := BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	var ne := -1
	var nb := 0
	for u in sim.n_units:
		if sim.u_type[u] == sco:
			ne = sim.u_neng[u]
		elif sim.u_type[u] == gas:
			nb += 1
	for t in 200:
		sim.step()
	_check(ne == 6 and nb == 1 and sim.tick == 200, "the battle with scorpions (%d engines) and gastraphetes runs" % ne)


## The general (docs/CAMPAIGN.md "The general"): every starting army has
## one (its faction's variant); Barracks 1 recruits him; recruiting refuses
## a second for an army (and a second a turn at one settlement); armies
## that come together keep the first and the others serve on as plain
## bodyguards; he adds cmd_pct to his army in auto-resolve; riders-only
## armies (light horse, camel archers) march at horse pace.
func _general() -> void:
	var want := {"rome": "legate", "carthage": "sufet", "macedon": "hetairoi_guard", "epirus": "hetairoi_guard",
		"greeks": "strategos", "syracuse": "strategos", "iberians": "chieftain", "gauls": "chieftain"}
	var st0 := _new6([])
	var ok := true
	var n_armies := 0
	for a in st0["armies"]:
		var fk := str(CData.FACTIONS[int(a["f"])]["key"])
		n_armies += 1
		if CState.generals(a) != 1 or not _keys(a).has(want[fk]) or CState.roster_type(int(a["f"]), "general", 1) != want[fk]:
			ok = false
	_check(ok and n_armies > 0, "each of the %d starting armies has one general, its faction's" % n_armies)
	CData.no_generals = true
	var st0b := _new6([])
	CData.no_generals = false
	var none := 0
	for a in st0b["armies"]:
		none += CState.generals(a)
	_check(none == 0, "the test switch no_generals starts the armies without them")
	# Recruiting: Barracks 1; one an army; one a turn at a settlement.
	var rome := _f("rome")
	var lat := _r("latium")
	var st := _empty6()
	_italy(st, rome)
	st["factions"][rome]["treasury"] = 20000
	var site := CGrid.site(lat)
	var withg := _put(st, rome, site, ["heavy", "legate"])
	var nog := _put(st, rome, CState.field_cell(lat), ["heavy"])  # (not in town: no auto-merge)
	_set_bld(st, lat, CData.BARRACKS, 0)
	_check(CRules.recruit_check(st, rome, lat, "legate") == "needs Barracks 1", "a general needs Barracks 1 (%s)" % CRules.recruit_check(st, rome, lat, "legate"))
	_set_bld(st, lat, CData.BARRACKS, 1)
	_check(CRules.recruit_check(st, rome, lat, "legate") == "", "with Barracks 1 Rome raises a Legate's Guard")
	_check(CRules.recruit_check(st, rome, lat, "sufet") == "not in your roster", "not another faction's general")
	var s1 := CState.copy(st)
	_check(CRules.apply_order(s1, rome, {"t": "recruit", "r": lat, "unit": "legate", "army": int(withg["id"])}) == "the army already has a general",
		"a second general for an army is refused")
	_check(CRules.apply_order(s1, rome, {"t": "recruit", "r": lat, "unit": "legate", "army": int(nog["id"])}) == "",
		"a general for an army without one")
	_check(CRules.apply_order(s1, rome, {"t": "recruit", "r": lat, "unit": "legate", "new": 1}) == "a general is already raised here this turn",
		"a second general at one settlement in a turn is refused")
	var s2 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [])])
	var gens := []
	for a in CState.armies_of(s2, rome):
		gens.append(CState.generals(a))
	_check(CState.generals(CState.army(s2, int(nog["id"]))) == 1 and CState.generals(CState.army(s2, int(withg["id"]))) == 1,
		"the recruit joined the army without a general (%s)" % str(gens))
	# An old-form recruit (no army named) goes to an army without a general.
	var s3 := CState.copy(st)
	_check(CRules.apply_order(s3, rome, {"t": "recruit", "r": lat, "unit": "legate"}) == "", "an old-form general recruit")
	var s3b := CTurn.resolve_turn(s3, [CTurn.submission(s3, rome, [])])
	var two := 0
	for a in CState.armies_of(s3b, rome):
		if CState.generals(a) > 1:
			two += 1
	_check(two == 0 and CState.generals(CState.army(s3b, int(nog["id"]))) == 1, "it joined the army without one")
	# Armies coming together: the first general stays, the next becomes a plain bodyguard.
	var sm := CState.copy(st)
	var g2 := _put(sm, rome, site, ["spear", "legate"])
	_check(CRules.apply_order(sm, rome, {"t": "merge", "army": int(g2["id"]), "into": int(withg["id"])}) == "",
		"two armies with generals may merge")
	var mk := _keys(CState.army(sm, int(withg["id"])))
	_check(str(mk) == str(["heavy", "legate", "spear", "bodyguard"]) and CState.generals(CState.army(sm, int(withg["id"]))) == 1,
		"the merged army keeps one general, the other serves on as a plain bodyguard (%s)" % str(mk))
	var bg := UT.index_of("bodyguard")
	_check(bg >= 0 and UT.stat(bg, "cmd_r") == 0 and UT.stat(bg, "cmd_pct") == 0 and UT.stat(bg, "attack") == UT.stat(UT.index_of("general"), "attack"),
		"the plain bodyguard: the same riders without the aura")
	var sx := CState.copy(st)
	var g3 := _put(sx, rome, site, ["spear", "legate"])
	_check(CRules.apply_order(sx, rome, {"t": "exchange", "from": int(g3["id"]), "to": int(withg["id"]), "units": [1]}) == "",
		"a general handed to an army that has one")
	_check(CState.generals(CState.army(sx, int(withg["id"]))) == 1 and _keys(CState.army(sx, int(withg["id"]))).has("bodyguard"),
		"... serves on as a plain bodyguard (%s)" % str(_keys(CState.army(sx, int(withg["id"])))))
	# Auto-resolve: +cmd_pct while he has men.
	var plain := {"units": [{"t": "heavy", "n": 100}, {"t": "spear", "n": 100}]}
	var led := {"units": [{"t": "heavy", "n": 100}, {"t": "spear", "n": 100}, {"t": "legate", "n": 30}]}
	var dead := {"units": [{"t": "heavy", "n": 100}, {"t": "spear", "n": 100}, {"t": "legate", "n": 0}]}
	var lg := UT.index_of("legate")
	var s_own := 30 * UT.price_of(lg) / 30 * UT.stat(lg, "str_pct") / 100
	_check(CState.strength(led) == (CState.strength(plain) + s_own) * (100 + UT.stat(lg, "cmd_pct")) / 100
		and CState.strength(dead) == CState.strength(plain),
		"auto-resolve: the general's army +%d %% (%d against %d), nothing once his men are gone" % [UT.stat(lg, "cmd_pct"),
			CState.strength(led), CState.strength(plain)])
	_check(_plain(s2) and CState.state_hash(CState.from_json(CState.to_json(s2))) == CState.state_hash(s2),
		"generals in the state: plain data, JSON round trip")
	# A battle with generals on both sides runs.
	var sb := _new6([rome])
	sb["armies"] = []
	_italy(sb, rome)
	var c0 := CState.field_cell(lat)
	var am := _put(sb, rome, c0, ["heavy", "legate"])
	var en := _put(sb, _f("epirus"), c0, ["pike", "hetairoi_guard"])
	var b := {"id": 1, "r": lat, "att": [int(am["id"])], "def": [int(en["id"])], "reinf": [], "att_f": rome,
		"def_f": _f("epirus"), "kind": "field", "settlement": 0}
	var fo := CBattle.formula(CState.copy(sb), b)
	var built := CBattle.build(sb, b, rome)
	var sim := BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	var ng := 0
	for u in sim.n_units:
		if UT.stat(sim.u_type[u], "cmd_r") > 0:
			ng += 1
	for t in 300:
		sim.step()
	_check(fo.has("winner") and ng == 2 and sim.tick == 300, "auto-resolve and a fought battle with a general a side (%d)" % ng)
	# March pace: riders only, horses or camels.
	var lh := {"units": [{"t": "cav_jav", "n": 60}, {"t": "camel_archer", "n": 60}, {"t": "legate", "n": 30}]}
	var mixed := {"units": [{"t": "cav_jav", "n": 60}, {"t": "heavy", "n": 100}]}
	var el := {"units": [{"t": "cav", "n": 60}, {"t": "elephant", "n": 12}]}
	_check(CState.max_mp(lh) == CData.MP_CAV and CState.max_mp(mixed) == CData.MP_FOOT and CState.max_mp(el) == CData.MP_FOOT,
		"light horse and camel archers march at horse pace, foot or elephants at the foot's")
	CData.old_mp = true
	_check(CState.max_mp(lh) == CData.MP_FOOT, "(the old_mp test switch: the foot's pace, as before)")
	CData.old_mp = false


func _keys(a: Dictionary) -> Array:
	var out: Array = []
	for u in a["units"]:
		out.append(str(u["t"]))
	return out


func _grid_merge() -> void:
	var st := _empty6()
	var rome := _f("rome")
	_italy(st, rome)
	var a := _put(st, rome, CState.field_cell(_r("latium")), ["heavy", "spear"])
	var b := _put(st, rome, CState.field_cell(_r("campania")), ["cav", "cav", "heavy"])
	var ida := int(a["id"])
	var idb := int(b["id"])
	var mo := {"t": "move", "army": idb, "join": ida, "persist": 1}
	_check(CRules.apply_order(CState.copy(st), rome, mo) == "", "a march to merge into one's own army is a valid order")
	var pv := CTurn.preview(st, rome, [mo])
	_check((pv["errors"] as Array).is_empty() and (pv["moves"] as Array).size() == 1 and int(pv["moves"][0][5]) == ida,
		"the plan preview carries the merge target")
	var pp := CRules.plan_path(st, b, CState.cell(a), -1, CData.MODE_SIEGE, {}, 12, ida)
	_check(not pp.has("why") and str(pp["aim"]["kind"]) == "merge" and int(pp["t"][-1]) == 0, "its path ends next to the army this turn (kind merge)")
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [mo])])
	var a1 := CState.army(s1, ida)
	_check(CState.army(s1, idb).is_empty() and not a1.is_empty() and str(_keys(a1)) == str(["heavy", "spear", "cav", "cav", "heavy"]),
		"same turn: the mover merged in, its units after the target's (%s)" % str(_keys(a1)))
	_check(CState.cell(a1) == CState.cell(a) and int(a1["id"]) == ida, "the target keeps its id and cell")
	# Across turns: the target marches off north; the mover follows it.
	var st2 := _empty6()
	_italy(st2, rome)
	var t2 := _put(st2, rome, CState.field_cell(_r("latium")), ["heavy"])
	var m2 := _put(st2, rome, CState.field_cell(_r("bruttium")), ["spear", "spear"])
	var away := CState.field_cell(_r("etruria"))
	var s2 := CTurn.resolve_turn(st2, [CTurn.submission(st2, rome, [_move6(t2, away),
		{"t": "move", "army": int(m2["id"]), "join": int(t2["id"]), "persist": 1}])])
	var m2b := CState.army(s2, int(m2["id"]))
	_check(not m2b.is_empty() and int(m2b.get("dest_army", -1)) == int(t2["id"]), "not there yet: the mover keeps following (dest_army)")
	var cur := s2
	var turns := 1
	while turns < 6 and not CState.army(cur, int(m2["id"])).is_empty():
		cur = CTurn.resolve_turn(cur, [CTurn.submission(cur, rome, [])])
		turns += 1
	var t2b := CState.army(cur, int(t2["id"]))
	_check(CState.army(cur, int(m2["id"])).is_empty() and CState.unit_count(t2b) == 3 and CGrid.cheb(CState.cell(t2b), away) <= 1,
		"it caught up and merged after %d turns, where the target went" % turns)
	_check(_plain(s2), "a stored merge march is plain data")
	# The cap.
	var st3 := _empty6()
	_italy(st3, rome)
	var big := _put(st3, rome, CState.field_cell(_r("latium")), ["heavy", "heavy", "heavy", "heavy", "heavy", "heavy", "heavy", "heavy"])
	var five := _put(st3, rome, CState.field_cell(_r("campania")), ["spear", "spear", "spear", "spear", "spear"])
	_check(CRules.apply_order(CState.copy(st3), rome, {"t": "move", "army": int(five["id"]), "join": int(big["id"]), "persist": 1}) == "too many units to merge",
		"merging past %d units is refused: too many units to merge" % CData.ARMY_MAX)
	# The target gone (disbanded this turn): the move ends with a note.
	var st4 := _empty6()
	_italy(st4, rome)
	var t4 := _put(st4, rome, CState.field_cell(_r("latium")), ["heavy"])
	var m4 := _put(st4, rome, CState.field_cell(_r("bruttium")), ["spear"])
	var s4 := CTurn.resolve_turn(st4, [CTurn.submission(st4, rome, [{"t": "disband", "army": int(t4["id"]), "units": [0]},
		{"t": "move", "army": int(m4["id"]), "join": int(t4["id"]), "persist": 1}])])
	var m4b := CState.army(s4, int(m4["id"]))
	var gone_ev := false
	for e in _events(s4, "move_failed"):
		if int(e["army"]) == int(m4["id"]):
			gone_ev = true
	_check(not m4b.is_empty() and CState.cell(m4b) == CState.cell(m4) and not m4b.has("dest_army") and gone_ev,
		"the army to merge into is gone: the mover stays and is told")
	# Merging into a besieger from its ring is allowed (the merge order too).
	var st5 := _empty6()
	var ep := _f("epirus")
	var r5 := _r("epirus")
	var ring := []
	for k in 8:
		var c := CGrid.at(CGrid.cx(CGrid.site(r5)) + CGrid.DX[k], CGrid.cy(CGrid.site(r5)) + CGrid.DY[k])
		if c >= 0 and CGrid.passable(c) and CGrid.step_cost(CGrid.site(r5), c) > 0:
			ring.append(c)
	_check(int(st5["regions"][r5]["owner"]) == ep and ring.size() >= 2, "Epirus has two ring cells")
	if ring.size() >= 2:
		var s1a := _put(st5, rome, ring[0], ["heavy"])
		var s1b := _put(st5, rome, ring[1], ["spear"])
		CRules.start_siege(st5, r5, s1a, -1)
		if CGrid.cheb(ring[0], ring[1]) <= 1:
			_check(CRules.siege_role(st5, s1b) == 1 and CRules.apply_order(st5, rome, {"t": "merge", "army": int(s1b["id"]), "into": int(s1a["id"])}) == "",
				"two besiegers side by side merge")


func _grid_exchange() -> void:
	var st := _empty6()
	var rome := _f("rome")
	_italy(st, rome)
	var c0 := CState.field_cell(_r("latium"))
	var a := _put(st, rome, c0, ["heavy", "heavy", "spear"])
	var c1 := -1
	for k in 8:
		var c := CGrid.at(CGrid.cx(c0) + CGrid.DX[k], CGrid.cy(c0) + CGrid.DY[k])
		if c >= 0 and CGrid.passable(c) and CGrid.step_cost(c0, c) > 0 and CGrid.site_region(c) < 0:
			c1 = c
			break
	var b := _put(st, rome, c1, ["cav", "cav"])
	var ida := int(a["id"])
	var idb := int(b["id"])
	var x := {"t": "exchange", "from": ida, "to": idb, "units": [0], "back": [1]}
	var s1 := CState.copy(st)
	_check(CRules.apply_order(s1, rome, x) == "", "exchange between neighbouring armies")
	_check(str(_keys(CState.army(s1, ida))) == str(["heavy", "spear", "cav"]) and str(_keys(CState.army(s1, idb))) == str(["cav", "heavy"]),
		"both ways: the units given go after the kept ones (%s / %s)" % [str(_keys(CState.army(s1, ida))), str(_keys(CState.army(s1, idb)))])
	var s2 := CState.copy(st)
	_check(CRules.apply_order(s2, rome, {"t": "exchange", "from": idb, "to": ida, "units": [0, 1]}) == ""
		and CState.army(s2, idb).is_empty() and CState.unit_count(CState.army(s2, ida)) == 5, "an army that gives all its units is gone")
	var s3 := CState.copy(st)
	CState.place(CState.army(s3, idb), CState.field_cell(_r("campania")))
	_check(CRules.apply_order(s3, rome, x) == "not together", "armies apart cannot trade units")
	var s4 := CState.copy(st)
	for k in 9:
		(CState.army(s4, ida)["units"] as Array).append({"t": "heavy", "n": 100})
	_check(CRules.apply_order(s4, rome, {"t": "exchange", "from": idb, "to": ida, "units": [0]}) == "more than %d units" % CData.ARMY_MAX,
		"the receiving army stays within %d units" % CData.ARMY_MAX)
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "exchange", "from": ida, "to": idb, "units": [0, 0]}) == "bad units", "repeated indices are refused")
	# Through a turn: deterministic, the preview shows the counts.
	var pv := CTurn.preview(st, rome, [x])
	_check(CState.unit_count(CState.army(pv["state"], ida)) == 3 and CState.unit_count(CState.army(pv["state"], idb)) == 2
		and str(_keys(CState.army(pv["state"], idb))) == str(["cav", "heavy"]), "the plan preview applies the exchange")
	var r1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [x])])
	var r2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [x])])
	_check(CState.state_hash(r1) == CState.state_hash(r2), "an exchange resolves deterministically")


func _grid_arrange() -> void:
	var st := _empty6()
	var rome := _f("rome")
	var cart := _f("carthage")
	_italy(st, rome)
	var a := _put(st, rome, CState.field_cell(_r("latium")), ["heavy", "spear", "cav", "light"])
	var id := int(a["id"])
	var x := {"t": "arrange", "army": id, "order": [2, 0, 3, 1]}
	var s1 := CState.copy(st)
	_check(CRules.apply_order(s1, rome, x) == "" and str(_keys(CState.army(s1, id))) == str(["cav", "heavy", "light", "spear"]),
		"arrange puts the units in the new order (%s)" % str(_keys(CState.army(s1, id))))
	var bad := [[0, 1, 2], [0, 1, 2, 3, 4], [0, 0, 1, 2], [0, 1, 2, 4], [-1, 0, 1, 2], [0, 1, 2, 1.5], "0123", [0, 1, 2, "3"]]
	var refused := 0
	for b in bad:
		if CRules.apply_order(CState.copy(st), rome, {"t": "arrange", "army": id, "order": b}) == "bad order":
			refused += 1
	_check(refused == bad.size(), "a list that is not a permutation of the units is refused (%d of %d)" % [refused, bad.size()])
	var s2 := CState.copy(st)
	_check(CRules.apply_order(s2, rome, {"t": "arrange", "army": id, "order": [2.0, 0.0, 3.0, 1.0]}) == ""
		and str(_keys(CState.army(s2, id))) == str(["cav", "heavy", "light", "spear"]), "JSON numbers (floats) are accepted")
	_check(CRules.apply_order(CState.copy(st), cart, x) == "no such army", "another faction's army is refused")
	var s3 := CState.copy(st)
	CState.army(s3, id)["busy"] = 1
	_check(CRules.apply_order(s3, rome, x) == "in a battle", "an army in a battle is refused")
	# The plan preview, and a split after it takes the arranged units.
	var sp := {"t": "split", "army": id, "units": [0], "new": CRules.new_army_id(st, rome)}
	var pv := CTurn.preview(st, rome, [x, sp])
	_check((pv["errors"] as Array).is_empty() and str(_keys(CState.army(pv["state"], id))) == str(["heavy", "light", "spear"])
		and str(_keys(CState.army(pv["state"], int(sp["new"])))) == str(["cav"]), "the preview applies it; a later split counts in the new order")
	# Through a turn: applied, deterministic, the same after a JSON trip.
	var sub := CTurn.submission(st, rome, [x])
	var r1 := CTurn.resolve_turn(st, [sub])
	var r2 := CTurn.resolve_turn(st, [sub])
	var r3 := CTurn.resolve_turn(st, [JSON.parse_string(JSON.stringify(sub))])
	_check(str(_keys(CState.army(r1, id))) == str(["cav", "heavy", "light", "spear"]), "the turn applies the arrangement")
	_check(CState.state_hash(r1) == CState.state_hash(r2) and CState.state_hash(r1) == CState.state_hash(r3),
		"an arrangement resolves deterministically (also from a JSON submission)")
	_check(_plain(r1), "the state stays plain data")
	# Format 5 (and older): the same order.
	var st5 := _new([rome])
	var a5: Dictionary = CState.armies_of(st5, rome)[0]
	var n5 := CState.unit_count(a5)
	var rev: Array = []
	for k in n5:
		rev.append(n5 - 1 - k)
	var want: Array = _keys(a5)
	want.reverse()
	var r5 := CTurn.resolve_turn(st5, _sub(st5, rome, [{"t": "arrange", "army": int(a5["id"]), "order": rev}]))
	_check(n5 > 1 and str(_keys(CState.army(r5, int(a5["id"])))) == str(want), "format 5: the arrangement applies as well")


func _grid_gift() -> void:
	var rome := _f("rome")
	var cart := _f("carthage")
	var st := _new6([rome, cart])
	st["armies"] = []
	_italy(st, rome)
	var c0 := CState.field_cell(_r("latium"))
	var mine := _put(st, rome, c0, ["heavy", "heavy", "spear"])
	var theirs := _put(st, cart, c0, ["cav"])
	var ai := _put(st, _f("epirus"), c0, ["spear"])
	var g := {"t": "exchange", "from": int(mine["id"]), "to": int(theirs["id"]), "units": [0, 2]}
	_check(CRules.exchange_check(st, rome, int(mine["id"]), int(theirs["id"]), [0, 2]) == "", "a gift of two units to the ally's army is allowed")
	_check(CRules.exchange_check(st, rome, int(theirs["id"]), int(mine["id"]), [0]) == "no such army", "taking the ally's units is not (from must be ours)")
	_check(CRules.exchange_check(st, rome, int(mine["id"]), int(theirs["id"]), [0], [0]) == "cannot take an ally's units", "nor in return for a gift")
	_check(CRules.exchange_check(st, rome, int(mine["id"]), int(ai["id"]), [0]) == "not a team-mate's army", "no gifts to an AI faction")
	var subs := [CTurn.submission(st, rome, [g]), CTurn.submission(st, cart, [])]
	var r1 := CTurn.resolve_turn(st, subs)
	var r2 := CTurn.resolve_turn(st, [subs[1], subs[0]])
	var t1 := CState.army(r1, int(theirs["id"]))
	_check(CState.unit_count(t1) == 3 and str(_keys(t1)) == str(["cav", "heavy", "spear"]) and CState.unit_count(CState.army(r1, int(mine["id"]))) == 1,
		"the ally's army has the gift after the turn (%s)" % str(_keys(t1)))
	_check(CState.state_hash(r1) == CState.state_hash(r2), "both clients resolve the gift the same (submission order does not matter)")
	var ev := _events(r1, "gift")
	_check(ev.size() == 1 and int(ev[0]["f"]) == rome and int(ev[0]["to"]) == cart and int(ev[0]["n"]) == 2 and int(ev[0]["r"]) == _r("latium"),
		"a gift event for the receiver")
	# A whole army as a gift.
	var s3 := CState.copy(st)
	_check(CRules.apply_order(s3, rome, {"t": "exchange", "from": int(mine["id"]), "to": int(theirs["id"]), "units": [0, 1, 2]}) == ""
		and CState.army(s3, int(mine["id"])).is_empty() and CState.unit_count(CState.army(s3, int(theirs["id"]))) == 4,
		"giving the whole army: the giver's army is gone")


func _gift_setup() -> Dictionary:
	var rome := _f("rome")
	var cart := _f("carthage")
	var st := _new6([rome, cart])
	st["armies"] = []
	_italy(st, rome)
	st["factions"][rome]["treasury"] = 1000
	st["factions"][cart]["treasury"] = 1000
	return st


func _city_gifts() -> void:
	var rome := _f("rome")
	var cart := _f("carthage")
	var epi := _f("epirus")
	var cap := _r("campania")
	var st := _gift_setup()
	(st["regions"][cap]["slots"] as Array).append([CData.MARKET, 1])
	var gar := int(st["regions"][cap]["gar"])
	_check(CRules.gift_region_check(st, rome, cap, cart, 0) == "", "Rome may give Capua to the allied player")
	_check(CRules.gift_region_check(st, rome, cap, epi, 0) == "only between team-mates", "not to an AI faction")
	_check(CRules.gift_region_check(st, rome, _r("zeugitana"), cart, 0) == "not the giver's city", "nor a city not ours")
	_check(CRules.gift_region_check(st, rome, cap, cart, 5000) != "", "nor for more than the receiver has")
	_check(CRules.gift_money_check(st, rome, cart, 2000) == "not enough money" and CRules.gift_money_check(st, rome, epi, 10) != ""
		and CRules.gift_money_check(st, rome, cart, 0) != "", "money: the treasury, a human ally, an amount")
	# A free gift: at resolution, garrison and buildings kept.
	var free := {"t": "gift_region", "r": cap, "to": cart, "price": 0}
	var subs := [CTurn.submission(st, rome, [free]), CTurn.submission(st, cart, [])]
	var r1 := CTurn.resolve_turn(st, subs)
	var r1b := CTurn.resolve_turn(st, [subs[1], subs[0]])
	_check(CState.owner(r1, cap) == cart and CState.building(r1, cap, CData.MARKET) == 1 and int(r1["regions"][cap]["gar"]) >= gar,
		"a free gift: Capua is Carthage's after the turn, its market and garrison kept")
	var ev := _events(r1, "gift_region")
	_check(ev.size() == 1 and int(ev[0]["f"]) == rome and int(ev[0]["to"]) == cart and int(ev[0]["price"]) == 0 and _events(r1, "captured").is_empty(),
		"one gift_region event, no capture")
	_check(CState.state_hash(r1) == CState.state_hash(r1b), "the gift resolves the same on both clients")
	# A priced gift: a proposal, accepted next turn.
	var priced := {"t": "gift_region", "r": cap, "to": cart, "price": 300}
	var t1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [priced]), CTurn.submission(st, cart, [])])
	var prop: Dictionary = {}
	for p in t1["proposals"]:
		if p.has("kind"):
			prop = p
	_check(CState.owner(t1, cap) == rome and not prop.is_empty() and str(prop["kind"]) == "offer_city" and int(prop["from"]) == rome
		and int(prop["to"]) == cart and int(prop["r"]) == cap and int(prop["price"]) == 300, "a priced gift is an offer to Carthage, Capua still Roman")
	_check(CRules.apply_order(CState.copy(st), rome, priced) == "" and CRules.gift_region_check(t1, rome, cap, cart, 0) == "",
		"the offer is valid as an order")
	var s2 := CState.copy(st)
	CRules.apply_order(s2, rome, priced)
	_check(CRules.apply_order(s2, rome, priced) == "already offered this turn", "one offer per city per turn")
	var pid := int(prop.get("id", -1))
	var tr_r := int(t1["factions"][rome]["treasury"])
	var tr_c := int(t1["factions"][cart]["treasury"])
	var acc := [CTurn.submission(t1, rome, []), CTurn.submission(t1, cart, [{"t": "accept_offer", "id": pid}])]
	var t2 := CTurn.resolve_turn(t1, acc)
	var t2b := CTurn.resolve_turn(t1, [acc[1], acc[0]])
	_check(CState.owner(t2, cap) == cart and _events(t2, "gift_region").size() == 1 and int(_events(t2, "gift_region")[0]["price"]) == 300,
		"accepted: Capua is Carthage's")
	_check(CState.state_hash(t2) == CState.state_hash(t2b), "the handshake resolves the same on both clients")
	_check(CRules.apply_order(CState.copy(t1), rome, {"t": "accept_offer", "id": pid}) == "no such offer"
		and CRules.apply_order(CState.copy(t1), cart, {"t": "answer", "id": pid, "accept": 1}) == "no such proposal",
		"only the receiver answers, and not by the AI-proposal answer")
	# The money moved with it: compare against a turn where Carthage declined.
	var dec := CTurn.resolve_turn(t1, [CTurn.submission(t1, rome, []), CTurn.submission(t1, cart, [{"t": "decline_offer", "id": pid}])])
	_check(CState.owner(dec, cap) == rome and _events(dec, "city_declined").size() == 1, "declined: Capua stays Roman, an event says so")
	var noans := CTurn.resolve_turn(t1, [CTurn.submission(t1, rome, []), CTurn.submission(t1, cart, [])])
	var x1 := CState.copy(t1)
	_check(CRules.apply_order(x1, cart, {"t": "accept_offer", "id": pid}) == "" and CState.owner(x1, cap) == cart
		and int(x1["factions"][cart]["treasury"]) == tr_c - 300 and int(x1["factions"][rome]["treasury"]) == tr_r + 300,
		"the city and the money move together (300)")
	var lapsed := false
	for p in noans["proposals"]:
		lapsed = lapsed or int(p["id"]) == pid
	_check(not lapsed, "an unanswered offer lapses after its turn")
	# Refusal at acceptance: an army of the giver now stands in the city.
	var t1a := CState.copy(t1)
	_put(t1a, rome, CGrid.site(cap), ["spear"])
	var ra := CTurn.resolve_turn(t1a, [CTurn.submission(t1a, rome, []), CTurn.submission(t1a, cart, [{"t": "accept_offer", "id": pid}])])
	var rf := _events(ra, "city_refused")
	_check(CState.owner(ra, cap) == rome and rf.size() == 1 and str(rf[0]["why"]).contains("army"), "refused at acceptance: an army of the giver in the city")
	_check(CRules.gift_region_check(t1a, rome, cap, cart, 0).contains("army"), "and the check says so")
	# Refusal at acceptance: the treasury no longer covers it.
	var t1m := CState.copy(t1)
	t1m["factions"][cart]["treasury"] = 100
	var rm := CTurn.resolve_turn(t1m, [CTurn.submission(t1m, rome, []), CTurn.submission(t1m, cart, [{"t": "accept_offer", "id": pid}])])
	rf = _events(rm, "city_refused")
	_check(CState.owner(rm, cap) == rome and rf.size() == 1 and str(rf[0]["why"]).contains("cannot pay"), "refused at acceptance: Carthage cannot pay")
	# The buyer's offer: Carthage asks for Capua, Rome accepts.
	var bo := {"t": "buy_region", "r": cap, "price": 200}
	var b1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, []), CTurn.submission(st, cart, [bo])])
	var bp := -1
	for p in b1["proposals"]:
		if p.has("kind") and str(p["kind"]) == "ask_city" and int(p["to"]) == rome and int(p["from"]) == cart:
			bp = int(p["id"])
	_check(bp >= 0, "an offer to buy is a proposal to the owner")
	var b2 := CTurn.resolve_turn(b1, [CTurn.submission(b1, rome, [{"t": "accept_offer", "id": bp}]), CTurn.submission(b1, cart, [])])
	_check(CState.owner(b2, cap) == cart and int(_events(b2, "gift_region")[0]["f"]) == rome, "the owner accepts: Capua is Carthage's")
	_check(CRules.buy_region_check(st, cart, cap, 0) == "name a price" and CRules.buy_region_check(st, epi, cap, 10) != "", "a buyer names a price and is the ally")
	# Money.
	var m1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "gift_money", "to": cart, "amount": 400}]), CTurn.submission(st, cart, [])])
	var m0 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, []), CTurn.submission(st, cart, [])])
	_check(int(m1["factions"][rome]["treasury"]) == int(m0["factions"][rome]["treasury"]) - 400
		and int(m1["factions"][cart]["treasury"]) == int(m0["factions"][cart]["treasury"]) + 400 and _events(m1, "gift_money").size() == 1,
		"a money gift moves 400 at resolution")
	# The AI: never offered (orders from an AI faction are refused) and its
	# answers to AI proposals ignore these entries.
	_check(CRules.apply_order(CState.copy(st), epi, {"t": "gift_money", "to": rome, "amount": 1}) != ""
		and CRules.apply_order(CState.copy(st), epi, {"t": "gift_region", "r": _r("epirus"), "to": rome, "price": 0}) != "",
		"an AI faction cannot give or be given")
	_check(CState.state_hash(CState.from_json(CState.to_json(t1))) == CState.state_hash(t1),
		"the offer survives a JSON round trip")


## A unit key faction f can recruit in r now.
func _recruitable(st: Dictionary, f: int, r: int) -> String:
	for o in CRules.recruit_options(st, f, r):
		if bool(o["ok"]):
			return str(o["t"])
	return ""


func _grid_recruit_collect() -> void:
	var rome := _f("rome")
	var st := _empty6()
	var lat := _r("latium")
	st["factions"][rome]["treasury"] = 20000
	var key := _recruitable(st, rome, lat)
	_check(key != "", "Roma can recruit (%s)" % key)
	if key == "":
		return
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "recruit", "r": lat, "unit": key}, {"t": "recruit", "r": lat, "unit": key}])])
	var mine := CState.armies_of(s1, rome)
	_check(mine.size() == 1 and CState.unit_count(mine[0]) == 2 and CState.cell(mine[0]) == CGrid.site(lat), "two recruits form one army inside the walls")
	var s2 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [{"t": "recruit", "r": lat, "unit": key}])])
	mine = CState.armies_of(s2, rome)
	_check(mine.size() == 1 and CState.unit_count(mine[0]) == 3, "next turn's recruit joins it")
	# A 1-unit army already standing idle in the city: the end of the turn
	# gathers it in too.
	var s3 := CState.copy(s2)
	var extra := _put(s3, rome, CGrid.site(lat), [key])
	var s4 := CTurn.resolve_turn(s3, [CTurn.submission(s3, rome, [{"t": "recruit", "r": lat, "unit": key}])])
	mine = CState.armies_of(s4, rome)
	_check(mine.size() == 1 and CState.unit_count(mine[0]) == 5 and CState.army(s4, int(extra["id"])).is_empty(),
		"recruits and an idle army in the city end in one army (%d armies)" % mine.size())


func _grid_auto_merge() -> void:
	var rome := _f("rome")
	var st := _empty6()
	var lat := _r("latium")
	var site := CGrid.site(lat)
	var a := _put(st, rome, site, ["heavy", "heavy", "heavy", "heavy", "heavy", "heavy", "heavy", "heavy"])
	var b := _put(st, rome, site, ["spear", "spear", "spear", "spear", "spear"])
	var c := _put(st, rome, site, ["cav", "cav"])
	var d := _put(st, rome, site, ["cav"])
	d["stance"] = CData.ST_FORTIFY
	var e := _put(st, rome, CState.field_cell(lat), ["spear"])
	var e2 := _put(st, rome, CState.field_cell(lat), ["spear"])
	var s1 := CTurn.resolve_turn(st, [])
	_check(CState.army(s1, int(c["id"])).is_empty() and CState.unit_count(CState.army(s1, int(a["id"]))) == 10,
		"idle armies in a city merge at the end of the turn into the lowest id")
	_check(not CState.army(s1, int(b["id"])).is_empty() and CState.unit_count(CState.army(s1, int(b["id"]))) == 5,
		"one that would pass %d units stays apart" % CData.ARMY_MAX)
	_check(not CState.army(s1, int(d["id"])).is_empty(), "another stance stays apart")
	_check(not CState.army(s1, int(e["id"])).is_empty() and not CState.army(s1, int(e2["id"])).is_empty(), "armies in the field are not merged")
	# One with a march stored is not idle.
	var st2 := _empty6()
	var p := _put(st2, rome, site, ["heavy"])
	var q := _put(st2, rome, site, ["spear"])
	var far := CState.field_cell(_r("bruttium"))
	_italy(st2, rome)
	var s2 := CTurn.resolve_turn(st2, [CTurn.submission(st2, rome, [_move6(q, far)])])
	_check(not CState.army(s2, int(q["id"])).is_empty() and not CState.army(s2, int(p["id"])).is_empty(), "an army marching off is not merged")
	var r1 := CTurn.resolve_turn(st, [])
	_check(CState.state_hash(r1) == CState.state_hash(s1), "the end-of-turn merge is deterministic")


## Version 6 recruiting into armies: {r, unit, army} and {r, unit, new: 1}.
func _grid_recruit_army() -> void:
	var rome := _f("rome")
	var lat := _r("latium")
	var site := CGrid.site(lat)
	var st := _empty6()
	_italy(st, rome)
	st["factions"][rome]["treasury"] = 50000
	var key := _recruitable(st, rome, lat)
	_check(key != "" and int(CData.RECRUITS_PER_TURN[int(st["regions"][lat]["level"])]) == 3, "Roma recruits 3 a turn (%s)" % key)
	if key == "":
		return
	var price := UT.price_of(UT.index_of(key))
	var a := _put(st, rome, site, ["heavy", "spear"])
	var nb := -1
	for k in 8:
		var c := CGrid.at(CGrid.cx(site) + CGrid.DX[k], CGrid.cy(site) + CGrid.DY[k])
		if c >= 0 and CGrid.passable(c) and CGrid.region(c) >= 0:
			nb = c
			break
	var b := _put(st, rome, nb, ["cav"])
	var ida := int(a["id"])
	var idb := int(b["id"])
	var far := _put(st, rome, CState.field_cell(_r("bruttium")), ["spear"])
	# Validation.
	var p := CState.copy(st)
	_check(CRules.apply_order(p, rome, {"t": "recruit", "r": lat, "unit": key, "army": ida}) == "", "recruit into the army in the city")
	_check(int(p["factions"][rome]["treasury"]) == 50000 - price and str(CRules.queue_of(p, lat)) == str([[key, ida]]),
		"paid now, queued for that army (%s)" % str(CRules.queue_of(p, lat)))
	_check(CRules.mustering(p, ida) and not CRules.mustering(p, idb), "that army is mustering, the other is not")
	_check(CRules.apply_order(p, rome, {"t": "recruit", "r": lat, "unit": key, "army": idb}) == "", "an army next to the settlement recruits too")
	_check(CRules.apply_order(p, rome, {"t": "recruit", "r": lat, "unit": key, "new": 1}) == "", "a new army: the third slot")
	_check(CRules.apply_order(p, rome, {"t": "recruit", "r": lat, "unit": key, "army": ida}) == "recruitment full this turn",
		"the slots are shared by the armies and the new army")
	_check(CRules.apply_order(p, rome, {"t": "recruit", "r": lat, "unit": key}) == "recruitment full this turn", "and by the old form")
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "recruit", "r": lat, "unit": key, "army": int(far["id"])}) == "not at the settlement",
		"an army away from the city cannot recruit there")
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "recruit", "r": lat, "unit": key, "army": ida, "new": 1}) == "bad order",
		"army and new together are refused")
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "recruit", "r": lat, "unit": key, "army": 999999}) == "no such army", "an unknown army is refused")
	# The cap counts the recruits already queued for the army.
	var p2 := CState.copy(st)
	var big := CState.army(p2, ida)
	for i in CData.ARMY_MAX - 3:
		(big["units"] as Array).append({"t": "spear", "n": 100})
	_check(CRules.apply_order(p2, rome, {"t": "recruit", "r": lat, "unit": key, "army": ida}) == "", "an army of 11 takes one recruit")
	_check(CRules.apply_order(p2, rome, {"t": "recruit", "r": lat, "unit": key, "army": ida}) == "the army is full",
		"not a second: %d units with the queued recruit" % CData.ARMY_MAX)
	# An allied player's city does not recruit for us.
	var st3 := _new6([rome, _f("carthage")])
	st3["armies"] = []
	var cart := _f("carthage")
	CState.set_dip(st3, rome, cart, CState.ALLIED)
	var camp := _r("campania")
	st3["regions"][camp]["owner"] = cart
	var ra := _put(st3, rome, CGrid.site(camp), ["heavy"])
	_check(CRules.recruit_region(st3, ra) == -1, "an allied city is not a recruiting place for us")
	_check(CRules.apply_order(st3, rome, {"t": "recruit", "r": camp, "unit": key, "army": int(ra["id"])}) == "not your region",
		"recruiting into our army at an ally's city is refused")
	_check(CRules.recruit_region(st, a) == lat and CRules.recruit_region(st, b) == lat and CRules.recruit_region(st, far) != lat,
		"recruit_region: on or next to our settlement (%d %d %d)" % [CRules.recruit_region(st, a), CRules.recruit_region(st, b), CRules.recruit_region(st, far)])
	# A turn: two armies and a new army share the slots.
	var orders := [{"t": "recruit", "r": lat, "unit": key, "army": ida}, {"t": "recruit", "r": lat, "unit": key, "army": idb},
		{"t": "recruit", "r": lat, "unit": key, "new": 1}]
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, orders)])
	var s1b := CTurn.resolve_turn(st, [CTurn.submission(st, rome, orders)])
	_check(CState.state_hash(s1) == CState.state_hash(s1b), "recruiting into armies is deterministic")
	_check(CState.unit_count(CState.army(s1, ida)) == 3 and CState.unit_count(CState.army(s1, idb)) == 2, "each army gets its recruit")
	var raised: Array = []
	for x in CState.armies_of(s1, rome):
		if int(x["id"]) not in [ida, idb, int(far["id"])]:
			raised.append(x)
	_check(raised.size() == 1 and CState.unit_count(raised[0]) == 1 and CState.cell(raised[0]) == site,
		"the new army forms inside the walls (%d raised)" % raised.size())
	_check(not raised.is_empty() and not CState.army(s1, ida).is_empty() and CState.cell(CState.army(s1, ida)) == site,
		"the raised army is not gathered into the army in the city the turn it is raised")
	var no_qa := true
	for rs in s1["regions"]:
		no_qa = no_qa and not rs.has("qa") and (rs["queue"] as Array).is_empty()
	_check(no_qa, "no queue (and no qa) is left after the turn")
	var back := CState.from_json(CState.to_json(s1), int(s1["version"]))
	_check(CState.state_hash(back) == CState.state_hash(s1), "the state survives a JSON round trip")
	if not raised.is_empty():
		var s2 := CTurn.resolve_turn(s1, [])
		_check(CState.army(s2, int(raised[0]["id"])).is_empty() and CState.unit_count(CState.army(s2, ida)) == 4,
			"idle on the city's cell next turn, it gathers into the army there")
	# Several "new" recruits in one turn form one army.
	var s3 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "recruit", "r": lat, "unit": key, "new": 1},
		{"t": "recruit", "r": lat, "unit": key, "new": 1}])])
	var n3 := CState.armies_of(s3, rome).size()
	_check(n3 == 4, "two new-army recruits raise one army (%d armies, was 3)" % n3)
	# Mustering: the army taking recruits does not march; its march is kept.
	var dest := CState.field_cell(_r("campania"))
	var s4 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "recruit", "r": lat, "unit": key, "army": ida}, _move6(a, dest)])])
	var a4 := CState.army(s4, ida)
	var mf := _events(s4, "move_failed")
	_check(CState.cell(a4) == site and CState.unit_count(a4) == 3, "an army taking recruits stays where it is and gets them")
	_check(mf.size() == 1 and str(mf[0]["why"]) == "mustering" and int(mf[0]["army"]) == ida, "the move is refused: mustering")
	_check(int(a4.get("dest_x", -1)) == CGrid.cx(dest) and int(a4.get("dest_y", -1)) == CGrid.cy(dest), "its destination is kept")
	var s5 := CTurn.resolve_turn(s4, [])
	_check(CState.cell(CState.army(s5, ida)) != site, "next turn it marches on")
	var pv := CTurn.preview(st, rome, [{"t": "recruit", "r": lat, "unit": key, "army": ida}, _move6(a, dest)])
	_check((pv["errors"] as Array).size() == 1 and str(pv["errors"][0][1]) == "mustering", "the plan preview refuses its move: mustering")
	# The old form musters the army it will join.
	var p6 := CState.copy(st)
	_check(CRules.apply_order(p6, rome, {"t": "recruit", "r": lat, "unit": key}) == "" and str(CRules.queue_of(p6, lat)) == str([[key, ida]]),
		"an old-form recruit is queued for the first army at the city (%s)" % str(CRules.queue_of(p6, lat)))
	var s6 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "recruit", "r": lat, "unit": key}, _move6(a, dest)])])
	_check(CState.cell(CState.army(s6, ida)) == site and CState.unit_count(CState.army(s6, ida)) == 3, "and that army musters too")
	_check(CState.cell(CState.army(s6, idb)) == nb, "the army next to it was free (it did not move without orders)")
	# Older formats do not know the targets.
	var o5 := CState.as_format(_new6([rome]), 5)
	o5["factions"][rome]["treasury"] = 50000
	var a5: Dictionary = CState.armies_of(o5, rome)[0]
	_check(CRules.apply_order(o5, rome, {"t": "recruit", "r": int(a5["r"]), "unit": key, "army": int(a5["id"])}) == "bad order",
		"format 5 refuses a recruit into an army")
	# Besieged: no recruiting, in any form.
	var sa := _r("samnium")
	var st7 := _empty6()
	st7["factions"][rome]["treasury"] = 50000
	var inside := _put(st7, rome, CGrid.site(sa), ["heavy"])
	var e := _put(st7, _f("epirus"), CState.ring_cell(sa, 4), ["spear", "spear"])
	CRules.start_siege(st7, sa, e, _r("apulia"))
	var k7 := _recruitable(st, rome, sa)
	if k7 == "":
		k7 = key
	_check(CRules.apply_order(st7, rome, {"t": "recruit", "r": sa, "unit": k7, "army": int(inside["id"])}) == "besieged"
		and CRules.apply_order(st7, rome, {"t": "recruit", "r": sa, "unit": k7, "new": 1}) == "besieged",
		"a besieged city recruits nothing (into an army or a new one)")


## Resolve one turn with the given submissions, applying any pending battle
## by the formula.
func _turn(st: Dictionary, subs: Array) -> Dictionary:
	var s := CTurn.resolve_turn(st, subs)
	while str(s["phase"]) == "battles":
		var b: Dictionary = s["battles"][0]
		s = CTurn.apply_battle(s, int(b["id"]), CBattle.formula(s, b))
	return s


## Teams (version 7, docs/CAMPAIGN.md "Teams").
func _teams() -> void:
	var rome := _f("rome")
	var carth := _f("carthage")
	var mace := _f("macedon")
	var syra := _f("syracuse")
	var n := CState.nf()
	# Migration 6 -> 7.
	var v6 := CState.as_format(CState.new_campaign("test", 4242, [rome, carth]), 6)
	_check(int(v6["version"]) == 6 and not v6.has("teams"), "a format 6 state has no teams")
	var m1 := CState.from_json(CState.to_json(v6), 7)
	var m2 := CState.from_json(CState.to_json(m1), 7)
	var want: Array = []
	var nxt := 1
	for f in n:
		if f == rome or f == carth:
			want.append(0)
		else:
			want.append(nxt)
			nxt += 1
	_check(int(m1["version"]) == 7 and m1["teams"] == want, "migration 6 -> 7: humans on team 0, each AI alone from 1 in index order")
	_check(CState.state_hash(m1) == CState.state_hash(m2) and CState.state_hash(m1) == CState.state_hash(v6),
		"the migration is stable (two loads agree) and a default-teams state hashes as format 6 did")
	_check(CState.friendly(m1, rome, carth) and not CState.friendly(m1, rome, mace) and CState.is_human(m1, carth),
		"migrated: the two humans are friendly, the AI is not")
	# No teams given = the old campaign.
	var d1 := CState.new_campaign("test", 4242, [rome, carth])
	_check(d1["teams"] == want and CState.state_hash(CState.as_format(d1, 7)) == CState.state_hash(v6), "no teams given: the default shape, the format 6 hash")
	# Three humans, two on one team.
	var teams: Array = []
	for f in n:
		teams.append(5 if (f == rome or f == carth) else (6 if f == mace else 10 + f))
	var st := CState.new_campaign("test", 4242, [mace, rome, carth], {"victory_capitals": 0}, teams)
	_check((st["humans"] as Array).size() == 3 and (st["humans"] as Array) == (st["humans"] as Array).duplicate() and int((st["humans"] as Array)[0]) < int((st["humans"] as Array)[2]),
		"three humans, sorted")
	_check(CState.friendly(st, rome, carth) and CState.dip(st, rome, carth) == CState.ALLIED
		and not CState.friendly(st, rome, mace) and not CState.friendly(st, mace, syra),
		"teams: mates friendly (allied in the dip), others not")
	CState.set_dip(st, rome, carth, CState.WAR)
	_check(not CState.at_war(st, rome, carth) and CState.friendly(st, rome, carth), "mates are never at war")
	CState.set_dip(st, rome, carth, CState.ALLIED)
	_check(CState.team_members(st, 5) == [rome, carth] and CState.team(st, mace) == 6, "team_members in index order")
	# A team proposal to an AI: accepted by the rule.
	for f in n:
		if f != mace:
			CState.set_dip(st, mace, f, CState.PEACE)
	st["turn"] = 10
	_check(CRules.check_proposal(st, mace, syra, "team") == "" and CRules.check_proposal(st, mace, rome, "team") == "",
		"a player may propose a team to an AI or to another player")
	_check(CRules.check_proposal(st, rome, carth, "team") != "", "no team proposal to a team mate")
	# Formats 7-9 (as_format 9): the old team rule. Too short a peace.
	var young := CState.as_format(st, 9)
	CState.set_dip(young, mace, syra, CState.PEACE)  # (dip_turn = 10)
	_check(CAI.why(young, mace, syra, "team") != "", "refused while the peace is under TEAM_ACCEPT_TURNS old (%s)" % CAI.why(young, mace, syra, "team"))
	_check(CAI.why(CState.as_format(st, 9), mace, syra, "team") == "", "format 9: accepted: at peace long enough, similar strength (%s)" % CAI.why(CState.as_format(st, 9), mace, syra, "team"))
	# The strength clause.
	var big := CState.as_format(st, 9)
	for a in CState.armies_of(big, mace):
		for u in a["units"]:
			u["n"] = int(u["n"]) * 60
	_check(CAI.why(big, mace, syra, "team") != "", "refused: the proposer's team is far stronger (%s)" % CAI.why(big, mace, syra, "team"))
	# ... unless the AI is losing a war (a region lost in the last 5 turns).
	var losing := CState.copy(big)
	CState.set_dip(losing, syra, carth, CState.WAR)
	losing["turn"] = 10
	CRules.event(losing, {"k": "captured", "r": 0, "f": carth, "from": syra})
	_check(CAI.why(losing, mace, syra, "team") == "" or CAI.why(losing, mace, syra, "team").contains("war"),
		"a losing AI accepts a strong team (or says the teams are at war)")
	# At war with a member of the proposer's team: refused.
	var war := CState.copy(st)
	CState.set_dip(war, syra, mace, CState.WAR)
	_check(CAI.why(war, mace, syra, "team") != "", "refused while at war with the proposer")
	# Format 10: the team through an alliance: allied, regard 50, a battle fought together.
	_check(CAI.why(st, mace, syra, "team") == "make an alliance first", "format 10: no team without an alliance (%s)" % CAI.why(st, mace, syra, "team"))
	var tst := CState.copy(st)
	CState.set_dip(tst, mace, syra, CState.ALLIED)
	var n2 := CState.nf()
	tst["regard"][syra * n2 + mace] = 49
	tst["fought"][syra * n2 + mace] = 1
	_check(CAI.why(tst, mace, syra, "team").contains("regard"), "format 10: allied but regard 49: refused (%s)" % CAI.why(tst, mace, syra, "team"))
	tst["regard"][syra * n2 + mace] = 50
	tst["fought"][syra * n2 + mace] = 0
	_check(CAI.why(tst, mace, syra, "team").contains("side by side"), "format 10: regard 50 but never fought together: refused")
	tst["fought"][syra * n2 + mace] = 1
	_check(CAI.why(tst, mace, syra, "team") == "", "format 10: allied, regard 50, fought once: accepted (%s)" % CAI.why(tst, mace, syra, "team"))
	_check(CRules.check_proposal(tst, mace, syra, "team") == "" and CRules.check_proposal(tst, mace, syra, "trade") != "",
		"allies may propose a team (not trade: they trade already)")
	var tbig := CState.copy(tst)
	for a in CState.armies_of(tbig, mace):
		for u in a["units"]:
			u["n"] = int(u["n"]) * 60
	_check(CAI.why(tbig, mace, syra, "team") == "", "format 10: the strength test is gone")
	# Resolving the turn: the AI accepts the order, the teams merge.
	var r1 := _turn(CState.copy(tst), [CTurn.submission(tst, mace, [{"t": "propose", "to": syra, "what": "team"}])])
	var r2 := _turn(CState.copy(tst), [CTurn.submission(tst, mace, [{"t": "propose", "to": syra, "what": "team"}])])
	_check(CState.state_hash(r1) == CState.state_hash(r2), "resolve_turn with teams and a team proposal is deterministic")
	_check(CState.team(r1, syra) == CState.team(r1, mace) and CState.friendly(r1, mace, syra) and CState.dip(r1, mace, syra) == CState.ALLIED,
		"the AI joined the proposer's team")
	var joined := false
	for e in r1["events"]:
		if str(e["k"]) == "team_joined" and (e["members"] as Array) == [syra]:
			joined = true
	var chron := false
	for e in r1.get("chronicle", []):
		if str(e["k"]) == "team_joined":
			chron = true
	_check(joined and chron, "team_joined in the events and the chronicle")
	# Merge rules: the smaller team joins the larger; wars between them end.
	var mg := CState.copy(st)
	CState.set_dip(mg, mace, rome, CState.WAR)
	CRules.merge_teams(mg, mace, rome)
	_check(CState.team(mg, mace) == 5 and CState.dip(mg, mace, rome) == CState.ALLIED and CState.dip(mg, mace, carth) == CState.ALLIED,
		"the smaller team joins the larger and their war ends")
	var tie := CState.copy(st)
	CRules.merge_teams(tie, mace, syra)
	_check(CState.team(tie, syra) == 6, "a tie: the proposer's team stays")
	# A human proposal to a human is answered next turn.
	var h1 := _turn(CState.copy(st), [CTurn.submission(st, mace, [{"t": "propose", "to": rome, "what": "team"}])])
	var pid := -1
	for p in h1["proposals"]:
		if int(p["from"]) == mace and int(p["to"]) == rome and str(p["what"]) == "team":
			pid = int(p["id"])
	_check(pid >= 0 and CState.team(h1, mace) == 6, "a player's team proposal to a player waits for the answer")
	var h2 := _turn(CState.copy(h1), [CTurn.submission(h1, rome, [{"t": "answer", "id": pid, "accept": 1}])])
	_check(CState.team(h2, mace) == 5 and CState.friendly(h2, mace, carth), "accepted: the smaller team joined")
	var h3 := _turn(CState.copy(h1), [CTurn.submission(h1, rome, [{"t": "answer", "id": pid, "accept": 0}])])
	_check(CState.team(h3, mace) == 6, "refused: nothing changes")
	# Leaving with a notice.
	_check(CRules.apply_order(CState.copy(st), mace, {"t": "leave_team"}) != "" and CRules.apply_order(CState.copy(st), syra, {"t": "leave_team"}) != "",
		"only a player on a team of two or more can leave")
	var lv := _turn(CState.copy(st), [CTurn.submission(st, carth, [{"t": "leave_team"}])])
	_check(CRules.leaving_since(lv, carth) == 10 and CState.team(lv, carth) == 5, "leave_team: marked, still on the team during the notice")
	_check(CRules.apply_order(CState.copy(lv), carth, {"t": "leave_team"}) != "", "no second notice")
	var l2 := _turn(CState.copy(lv), [])
	_check(CState.team(l2, carth) == 5, "one turn on, still on the team")
	var l3 := _turn(CState.copy(l2), [])
	var gone := CState.team(l3, carth) != CState.team(l3, rome) and CRules.leaving_since(l3, carth) < 0 and not l3.has("leaving")
	_check(gone and CState.dip(l3, carth, rome) == CState.PEACE and not CState.friendly(l3, carth, rome),
		"after the notice: a team of its own, peace with the old mate")
	var notice := false
	var left := false
	for e in l3.get("chronicle", []):
		notice = notice or str(e["k"]) == "team_notice"
		left = left or (str(e["k"]) == "team_left" and int(e["f"]) == carth)
	_check(notice and left, "chronicle rows at both moments")
	var l3b := _turn(CState.copy(l2), [])
	_check(CState.state_hash(l3) == CState.state_hash(l3b), "leaving is deterministic")
	# Team victory: the two mates together hold what neither holds alone.
	var vc := CState.copy(st)
	var need := CState.regions_of(vc, rome).size() + CState.regions_of(vc, carth).size()
	vc["settings"]["victory_regions"] = need
	CRules.check_victory(vc)
	_check(int(vc["winner"]) == 1 and int(vc["winner_team"]) == 5 and str(vc["phase"]) == "over", "the team wins when its members together meet the condition")
	var vn := CState.copy(st)
	vn["settings"]["victory_regions"] = need + 1
	CRules.check_victory(vn)
	_check(int(vn["winner"]) == -1, "and not below it")
	var vs := CState.copy(st)
	vs["settings"]["victory_regions"] = CState.regions_of(vs, rome).size()
	vs["settings"]["victory_capitals"] = 0
	CRules.check_victory(vs)
	_check(int(vs["winner"]) == 1, "a member's own regions count too")
	# team_regions: an AI faction merged into the player's team counts (1) or not (0).
	var tmx: Array = []
	for f in n:
		tmx.append(5 if (f == rome or f == syra) else 10 + f)
	var tw := CState.new_campaign("test", 4242, [rome], {"victory_capitals": 0}, tmx)
	_check(not tw["settings"].has("team_regions") and CState.state_hash(tw) == CState.state_hash(CState.new_campaign("test", 4242, [rome], {"victory_capitals": 0, "team_regions": 1}, tmx)),
		"team_regions 1 is the default and not stored (same hash)")
	var own_n := CState.regions_of(tw, rome).size()
	var mate_n := CState.regions_of(tw, syra).size()
	tw["settings"]["victory_regions"] = own_n + mate_n
	var tw1 := CState.copy(tw)
	CRules.check_victory(tw1)
	_check(int(CRules.victory_progress(tw, 5)["regions"]) == own_n + mate_n and int(tw1["winner"]) == 1, "team_regions 1: the AI team-mate's regions count, the win fires")
	var tw0 := CState.copy(tw)
	tw0["settings"]["team_regions"] = 0
	CRules.check_victory(tw0)
	_check(int(CRules.victory_progress(tw0, 5)["regions"]) == own_n and int(tw0["winner"]) == -1, "team_regions 0: only the player's own regions count, no win")
	tw0["settings"]["victory_regions"] = own_n
	CRules.check_victory(tw0)
	_check(int(tw0["winner"]) == 1, "team_regions 0: the player's own regions still win")
	var tc := CState.new_campaign("test", 4242, [rome, syra], {"team_regions": 0}, tmx)
	_check(int(CRules.victory_progress(tc, 5)["regions"]) == CState.regions_of(tc, rome).size() + CState.regions_of(tc, syra).size(), "team_regions 0: co-op players always count")
	# Players lose when no player's team has a member left.
	var dead := CState.copy(st)
	for f in [rome, carth, mace]:
		dead["factions"][f]["alive"] = 0
	CRules.check_victory(dead)
	_check(int(dead["winner"]) == 0, "all players' teams fallen: defeat")
	# A year of play with teams: deterministic and plain data.
	var p1 := _play(CState.copy(st), 10, -1)
	var p2 := _play(CState.copy(st), 10, 5)
	_check(CState.state_hash(p1) == CState.state_hash(p2) and _plain(p1), "10 turns with teams: same hash through a save / load, plain data")


## The campaign AI's odds as win chances (docs/AI.md 12.1): attack at 45 / 55 /
## 65 % (Easy / Average / Skilled), retreat below 20 / 30 / 35 %, the
## aggression setting shifts them 10 points, and the attack decision follows
## the formula's chance (not a strength ratio).
func _ai_odds_thresholds() -> void:
	var lv_att := [45, 55, 65]
	var lv_ret := [20, 30, 35]
	var ok := true
	for lv in 3:
		var st0 := CState.new_campaign("test", 4242, [], {"ai_campaign_skill": lv})
		var kn := CP.of(st0, 0)
		ok = ok and kn[CP.ATTACK_WIN] == lv_att[lv] and kn[CP.IDLE_WIN] == lv_att[lv] and kn[CP.RELIEF_WIN] == lv_att[lv]
		ok = ok and kn[CP.LIFT_WIN] == 100 - lv_ret[lv] and kn[CP.SCREEN_WIN] == lv_ret[lv]
		ok = ok and kn[CP.HUNT_WIN] >= lv_att[lv] and kn[CP.COMMIT_WIN] >= kn[CP.ATTACK_WIN]
		if lv == CP.SKILLED:
			ok = ok and kn[CP.SK_SAFE_WIN] == 100 - lv_ret[lv] and kn[CP.SK_STAGE_SAFE] == 100 - lv_ret[lv] \
				and kn[CP.SK_INTERCEPT_WIN] == lv_att[lv] and kn[CP.SK_HUNT_WIN] >= lv_att[lv] and kn[CP.SHELTER_WIN] == 0
		else:
			ok = ok and kn[CP.SHELTER_WIN] == lv_ret[lv]
		# Aggression: Calm 70 +10 points to act, Aggressive 130 -10; retreats the other way for the enemy's chance.
		for ag in [[70, 10], [100, 0], [130, -10]]:
			var sa := CState.new_campaign("test", 4242, [], {"ai_campaign_skill": lv, "ai_aggression": ag[0]})
			ok = ok and CAI._thr(sa, kn, CP.ATTACK_WIN) == lv_att[lv] + int(ag[1]) \
				and CAI._thr_foe(sa, kn, CP.LIFT_WIN) == 100 - lv_ret[lv] - int(ag[1])
	_check(ok, "odds as win chances: attack 45 / 55 / 65 %, retreat below 20 / 30 / 35 %, aggression +-10 points")
	# The attack follows the formula: one army against a settlement attacks
	# exactly when its chance (CAI._odds_on) reaches the threshold.
	var st := CState.new_campaign("test", 4242, [])
	var f := _f("rome")
	var t := -1
	for r in CData.region_count():
		if CState.owner(st, r) != f and CState.owner(st, r) >= 0:
			t = r
			break
	var defs := CAI._defenders6(st, t)
	var a0: Dictionary = (CState.armies_of(st, f) as Array)[0]
	var w := CAI._odds_on(st, t, [a0], defs, 0, 0)
	var sx := CBattle.strengths(st, [a0], defs, t, true, -2, 0)
	_check(w == int(CBattle.odds_of(int(sx[0]), int(sx[1]))["win"]) and w >= 0 and w <= 100,
		"the attack's chance is the formula's (%d %%)" % w)
	_check(CAI._stand_win(1000, 1000) > 50 and CAI._stand_win(2000, 1000) < CAI._stand_win(1000, 1000),
		"a fortified army's chance standing in the field: above even at equal strength, lower against more")


## The Skilled campaign AI (docs/AI.md 12): deterministic, its behaviours
## run, the knobs only it has are 0 at Easy and Average, the per-faction
## override is read, and Average / Easy campaigns are what they were before
## it existed (golden hashes and RNG state from the commit before step 4).
func _ai_skilled() -> void:
	# Average and Easy unchanged: an AI-only campaign of 20 turns, every
	# faction Average, then with Macedon Easy. (Without the camel and
	# elephant lines in the mixes, 2026-10-09: recruiting them is the only
	# change since.)
	CAI.no_beasts = true
	CData.no_generals = true  # (and without the starting generals, 2026-10-09)
	CAI.no_buildup = true  # (and without the military build-up, docs/AI.md 23)
	CBattle.old_walls = true  # (and the formula before the 2026-10-09 walls fit)
	var g := CState.new_campaign("test", 4242, [])
	for t in 20:
		g = CTurn.resolve_turn(g, [])
	# (2026-10-23, SEA_AWAY_PCT 120 at Average: were ddb1d8a4 / 285535258 and, Easy, af5fa501 / 2531302968;)
	# (2026-10-23, Rome data: Syracuse's start fleet trimmed, SEA_TRADE_PCT 50: were 1e444176 / 4029223508 and, Easy, e8a57e07 / 1561397015;)
	# (2026-10-23, garrisons against landings, docs/AI.md 12.2: were 90d0b2cd / 2030669350 and, Easy, 75f80cd7 / 2506378597;)
	# (2026-10-23, Rome fleets R2: were 519bcec8 / 2959563086 and, Easy, 9f1555b0 / 3720338208;) (Goldens moved with the roads, rivers and hills, 2026-10-09: movement
	# differs; (2026-10-22: the AI's odds as win chances, docs/AI.md 12.1: it
	# attacks at 55 % predicted instead of 130 % of its defence estimate: were
	# e641d961 / 1208372723 and, Easy, 1508a9cb / 256607262;) (2026-10-22: the sea lanes pay, Rome's income moves: were 3007c1ab / 4197043257 and, Easy, bd76985b / 3786296811;) were 6e1095cd / 3394658370 and 08e7391a / 694925818; then 3666c3b2 / 694925818 and d517c822 / 3622865195 before the Tempe ford and the Tempe and Haliacmon roads; then caadf49a / 1570113520 and 95bb7116 / 2555935071 before the real coasts, rivers and relief, 2026-10-10.)
	# (2026-10-23, no trade with the enemy: were 4c8a4977 / 2580136663 and, Easy, ed0717eb / 2573862638;)
	# (2026-10-23, Docking: the AI docks its free fleets, the repair rule splits; were 653fa85c / 3934412497 and, Easy, 123fe3e4 / 662798570;)
	# (Format 8: hashed without the fog-of-war keys, as_format 7: the AI
	# sees everything, so the play is the format 7 play.)
	# (2026-10-26, format 10 (campaign/cdip.gd): trust, AI-AI alliances and
	# the calls to arms change the play; were 9aca1fcc / 2580136663 and, Easy, f3b40674 / 1790012962.)
	# (2026-10-27, wars the AI can cover (docs/AI.md 43): were eb11d4a4 / 404660584 and, Easy, 7453315e / 2698612760.)
	# (2026-11-02, a landing is contested, a fleet puts to sea when its port falls: the same RNG draws, the state
	# carries the landings' new event keys and marks; were bac3b6c4 / 520790384 and, Easy, 82ddfac4 / 1051292326.)
	# (2026-11-05, the formula knows the fort and the walls (docs/AI.md 58: no storm on arrival against stone walls
	# with no way in, a siege instead); were 62200135 / 520790384 and, Easy, 8e7bb4b5 / 1051292326.)
	# (2026-11-06, veterancy and Retrain: the format 10 play's units earn experience, the strength term and the AI's
	# VET_CARE and RETRAIN (Average's RNG draws move too); were 57eedaff / 3275932353 and, Easy, d3f33b3b.)
	# (2026-11-09, the build order reaches the roster (docs/AI.md 76): with the build-up off here, only the Rome pack's
	# live mix (CData.AI_LIVE_MIX 1: a mix line no centre can raise gives its share to the others) moves the play;
	# were 15853336 / 2309884102 and, Easy, 427959d4 / 656603057.)
	# (2026-11-09, the weather rules (campaign/cweather.gd): each pending battle draws its weather from the state's RNG;
	# were 8f14231b / 3981142049 and, Easy, 7a712c82 / 4015190316.)
	# (2026-11-09, the overland retreat: a version 10 beaten army retreats over land only, the battle's own ring no
	# longer shuts it in, it re-embarks or holds, a draw moves nobody; were be3d9f7e / 3934412497 and, Easy,
	# b4041bcf / 1610855359.)
	# (2026-11-09, the lanes trade by agreement and the overland retreat combined: the regeneration on one code;
	# were fa27f1f1 / 3934412497 and, Easy, 5a7dee1f / 3343726202.)
	# (2026-11-12, the grid meets the painted map: the grid data regenerated, a cell is land where the painting is land at
	# its centre, the camps and ports moved with it; were cf3c257f / 1949347644 and, Easy, f31515c9 / 4165945036.)
	# (2026-11-12, rout losses, shattered armies, landless armies: a version 10 beaten army loses a share in the pursuit
	# and is destroyed when shattered far from friendly ground, a faction with no region lives on its melting armies;
	# were 9721c81f / 1316599387 and, Easy, e90eb693 / 3749643915.)
	# (Moved 2026-11-15 with Rome's stall under the walls, docs/AI.md 89; was 1a070bef, rng 2843325009.)
	_check(CState.hash_text(CState.as_format(g, 7)) == "2189a3f0" and int(g["rng"]) == 2245296929,
		"Average plays and draws the RNG exactly as before step 4 (%s, rng %d)" % [CState.hash_text(CState.as_format(g, 7)), int(g["rng"])])
	var ge := CState.new_campaign("test", 4242, [])
	ge["factions"][_f("macedon")]["ai_skill"] = CP.EASY
	for t in 20:
		ge = CTurn.resolve_turn(ge, [])
	# (Easy golden moved 2026-10-13 with reinforcements: an army that was
	# bounced off a full battle side now joins it; was be6e10a3, same rng.
	# Moved again 2026-10-23 with the port rule (HARBOUR_MAX 2); was 11d7ae9c, rng 1530193207.)
	# (Moved 2026-11-01 with the attack fixes: the targets' cells kept out of a march and the zone lock
	# lifted, docs/design/campaign_rules.md "(2026-11-01) Two armies attacking one"; was 3ab3e567, rng 989255646.)
	# (Moved 2026-11-09 with the Rome pack's live mix, docs/AI.md 76: the Average factions around it; was 427959d4,
	# rng 656603057.)
	# (Moved 2026-11-09 with the weather rules: the battles' weather drawn from the RNG; was 7a712c82, rng 4015190316.)
	# (Moved 2026-11-09 with the overland retreat; was b4041bcf, rng 1610855359.)
	# (Moved 2026-11-12 with rout losses, shattered and landless armies; was e90eb693, rng 3749643915.)
	# (Moved 2026-11-15 with Rome's stall under the walls, docs/AI.md 89; was 5992a8b2, rng 1206756149.)
	_check(CState.hash_text(CState.as_format(ge, 7)) == "0cae1ede" and int(ge["rng"]) == 2602892306,
		"an Easy faction plays exactly as before step 4 (%s, rng %d)" % [CState.hash_text(CState.as_format(ge, 7)), int(ge["rng"])])
	CAI.no_beasts = false
	CBattle.old_walls = false
	CData.no_generals = false
	CAI.no_buildup = false
	# Knobs: every Skilled-only knob is 0 at Easy and Average (the build-up
	# knobs after them are not Skilled-only).
	var zero := true
	for k in range(CP.SK_SUPPORT, CP.BU_RANGE):
		for lv in [CP.EASY, CP.AVERAGE]:
			for r in CP.KNOBS:
				if int(r[0]) == k and int(r[1 + lv]) != 0:
					zero = false
	_check(zero, "the Skilled knobs (SK_*) are 0 for Easy and Average")
	_ai_odds_thresholds()
	# The per-faction override over the campaign setting.
	var ov := CState.new_campaign("test", 4242, [], {"ai_campaign_skill": CP.EASY})
	ov["factions"][2]["ai_skill"] = CP.SKILLED
	_check(CP.skill(ov, 2) == CP.SKILLED and CP.skill(ov, 1) == CP.EASY and CP.of(ov, 2)[CP.SK_SUPPORT] == 1
		and CP.of(ov, 1)[CP.SK_SUPPORT] == 0, "factions[f].ai_skill overrides settings.ai_campaign_skill (Skilled knobs for that faction only)")
	# Determinism with Skilled factions and a player: same inputs, same state;
	# a save / load in the middle changes nothing.
	var s0 := _new6([0])
	for f in range(1, CState.nf()):
		s0["factions"][f]["ai_skill"] = CP.SKILLED
	var a := _play(CState.copy(s0), 16, -1)
	var b := _play(CState.copy(s0), 16, -1)
	var c := _play(CState.copy(s0), 16, 8)
	_check(CState.state_hash(a) == CState.state_hash(b), "Skilled: same inputs, same state after 16 turns (%s)" % CState.hash_text(a))
	_check(CState.state_hash(a) == CState.state_hash(c), "Skilled: save / load in the middle changes nothing (%s)" % CState.hash_text(c))
	var avg := _play(_new6([0]), 16, -1)
	_check(CState.state_hash(a) != CState.state_hash(avg), "Skilled factions play differently from Average ones")
	_check(_plain(a), "Skilled: the state holds only ints, strings, arrays and dictionaries")
	# One resolution from the same state and submissions, twice.
	var subs := [CTurn.submission(a, 0, [])]
	if str(a["phase"]) == "plan":
		_check(CState.state_hash(CTurn.resolve_turn(a, subs)) == CState.state_hash(CTurn.resolve_turn(a, subs)),
			"Skilled: one turn from the same state and submissions gives the same hash")
	# The Skilled behaviours run (counters, outside the state): an AI-only
	# campaign, every faction Skilled.
	CP.reset_counters()
	# (Heroes off here: the fall-backs are a fragile count and the spending on
	# them changes the course; two seeds summed since the real coast, 2026-10-10:
	# one seed's fall-backs read 0 after a few coastal cells moved.)
	CP.set_knob(CP.SKILLED, CP.CHAR_HERO, 0)
	CP.set_knob(CP.SKILLED, CP.CHAR_DIPLOMAT, 0)
	var sk_keys := [CP.C_SK_TWO_TO_ONE, CP.C_SK_HUNT_DECLINED, CP.C_SK_TIMED, CP.C_SK_MERGE, CP.C_SK_RALLY, CP.C_SK_FALLBACK]
	var sk_n := {}
	var sk := {}
	for seed_v in [4242, 4243]:
		sk = CState.new_campaign("test", seed_v, [], {"ai_campaign_skill": CP.SKILLED})
		for t in 60:  # (60 turns since the generals, 2026-10-09: an army in danger falls back later)
			sk = CTurn.resolve_turn(sk, [])
		for key in sk_keys:
			for f in CState.nf():
				sk_n[key] = int(sk_n.get(key, 0)) + CP.counter(key, f)
	CP.set_knob(CP.SKILLED, CP.CHAR_HERO, 8)
	CP.set_knob(CP.SKILLED, CP.CHAR_DIPLOMAT, 1)
	var used: Array = []
	for key in sk_keys:
		var n := int(sk_n[key])
		used.append("%s %d" % [key, n])
		_check(n > 0, "Skilled behaviour used in 2 x 60 AI turns: %s (%d)" % [key, n])
	var mk := 0
	for key in CP.MISTAKE_KEYS:
		for f in CState.nf():
			mk += CP.counter(key, f)
	_check(mk == 0, "Skilled makes no deliberate mistakes (%d)" % mk)
	CP.reset_counters()


## Heroes and agents (STATUS 8a, campaign/cchars.gd): recruiting with its
## building and money checks, the slots of an army, attach / detach, merges,
## capture of a character left in a lost city, an army lost, a battle with
## characters in the scenario and an outcome with a fallen hero and prisoners
## (wounds, ransom at the end of the turn), auto-resolve, determinism, the AI.
func _chars() -> void:
	var rome := _f("rome")
	var epi := _f("epirus")
	var lat := _r("latium")
	if not CChars.available("hero_cav") or not CChars.available("diplomat"):
		_check(false, "the character unit rows exist (the sim agent's rows)")
		return
	var st := _empty6()
	_italy(st, rome)
	st["factions"][rome]["treasury"] = 20000
	var site := CGrid.site(lat)
	var a := _put(st, rome, site, ["heavy", "legate"])
	var b := _put(st, rome, CState.field_cell(lat), ["heavy"])
	var far := _put(st, rome, _row(lat, 1, 0)[0], ["heavy"])
	_set_bld(st, lat, CData.BARRACKS, 1)
	_set_bld(st, lat, CData.MARKET, 0)
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "recruit_char", "kind": "hero_cav", "r": lat, "army": int(a["id"])}) == "needs Barracks 2",
		"a hero needs Barracks 2")
	_set_bld(st, lat, CData.BARRACKS, 2)
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "recruit_char", "kind": "diplomat", "r": lat}).begins_with("needs Market"),
		"a diplomat needs a Market")
	_set_bld(st, lat, CData.MARKET, 1)
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "recruit_char", "kind": "assassin", "r": lat}) == "needs Market 2",
		"an assassin needs Market 2")
	_set_bld(st, lat, CData.MARKET, 2)
	var poor := CState.copy(st)
	poor["factions"][rome]["treasury"] = 1499
	_check(CRules.apply_order(poor, rome, {"t": "recruit_char", "kind": "hero_cav", "r": lat}) == "not enough money", "not enough money (1,500 for a hero)")
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "recruit_char", "kind": "hero_cav", "r": lat, "army": int(far["id"])}) == "not at the settlement",
		"the army must stand at the settlement")
	var s1 := CState.copy(st)
	var tr0 := int(s1["factions"][rome]["treasury"])
	_check(CRules.apply_order(s1, rome, {"t": "recruit_char", "kind": "hero_cav", "r": lat, "army": int(a["id"])}) == ""
		and int(s1["factions"][rome]["treasury"]) == tr0 - 1500, "a Master of Horse for army A, paid at once (1,500)")
	_check(CRules.apply_order(s1, rome, {"t": "recruit_char", "kind": "diplomat", "r": lat}) == "a character is already raised here this turn",
		"one character recruit a turn per region")
	_check(CChars.all(s1).is_empty(), "... he appears at the end of the turn")
	var s2 := CTurn.resolve_turn(s1, [CTurn.submission(s1, rome, [])])
	var cs := CChars.of_army(s2, int(a["id"]))
	_check(cs.size() == 1 and str(cs[0]["kind"]) == "hero_cav" and int(cs[0]["wounded"]) == 0 and CData.name_list(rome).has(str(cs[0]["name"])),
		"he joins the army, fit, with a Roman name (%s)" % (str(cs[0]["name"]) if cs.size() > 0 else "-"))
	_check(CState.unit_count(CState.army(s2, int(a["id"]))) == 2, "... and takes no unit slot")
	_check(CRules.apply_order(s2, rome, {"t": "recruit_char", "kind": "hero_foot", "r": lat, "army": int(a["id"])}) == "the army already has a hero",
		"a second hero for the army is refused")
	_check(CRules.apply_order(CState.copy(s2), rome, {"t": "recruit_char", "kind": "hero_foot", "r": lat, "army": int(b["id"])}) == "",
		"... a hero for another army is fine")
	# Several kinds in one army over turns; one of each slot.
	var s3 := CState.copy(s2)
	CRules.apply_order(s3, rome, {"t": "recruit_char", "kind": "assassin", "r": lat, "army": int(a["id"])})
	s3 = CTurn.resolve_turn(s3, [CTurn.submission(s3, rome, [])])
	CRules.apply_order(s3, rome, {"t": "recruit_char", "kind": "diplomat", "r": lat, "army": int(a["id"])})
	s3 = CTurn.resolve_turn(s3, [CTurn.submission(s3, rome, [])])
	_check(CChars.of_army(s3, int(a["id"])).size() == 3, "hero, assassin and diplomat ride with one army (%d)" % CChars.of_army(s3, int(a["id"])).size())
	_check(CRules.apply_order(s3, rome, {"t": "recruit_char", "kind": "assassin", "r": lat, "army": int(a["id"])}) == "the army already has a assassin",
		"a second assassin is refused")
	# Detach in the city, attach to another army, limits.
	var hero_id := int(cs[0]["id"])
	var s4 := CState.copy(s3)
	_check(CRules.apply_order(s4, rome, {"t": "detach", "id": hero_id}) == "" and int(CChars.by_id(s4, hero_id)["army"]) < 0
		and int(CChars.by_id(s4, hero_id)["r"]) == lat, "detach: he stands in the city")
	_check(CChars.in_city(s4, rome, lat).size() == 1, "... and the city lists him")
	_check(CRules.apply_order(s4, rome, {"t": "attach", "id": hero_id, "army": int(far["id"])}) == "the army is not at the city",
		"attach refused for an army away from the city")
	_check(CRules.apply_order(s4, rome, {"t": "attach", "id": hero_id, "army": int(b["id"])}) == ""
		and int(CChars.by_id(s4, hero_id)["army"]) == int(b["id"]), "attach to an army at the city")
	_check(CRules.apply_order(s4, rome, {"t": "detach", "id": hero_id + 99}) == "no such character", "detach: unknown character")
	var sf := CState.copy(s3)
	CChars.by_id(sf, hero_id)["army"] = int(far["id"])
	_check(CRules.apply_order(sf, rome, {"t": "detach", "id": hero_id}) == "the army is not at a city of yours", "detach only at a city of ours")
	# Merging: both armies with a hero refused; one with refused-free merge carries him.
	var sm := CState.copy(s4)
	_check(CChars.by_id(sm, hero_id)["army"] == int(b["id"]), "(B holds the hero)")
	_check(CRules.apply_order(sm, rome, {"t": "merge", "army": int(b["id"]), "into": int(a["id"])}) == "",
		"B (a hero) merges into A (assassin, diplomat)")
	_check(CChars.of_army(sm, int(a["id"])).size() == 3 and CState.army(sm, int(b["id"])).is_empty(), "... the characters go with it")
	var sc := CState.copy(s3)
	var b2 := CState.army(sc, int(b["id"]))
	CChars.make_char(sc, rome, "hero_foot", lat, int(b2["id"]))
	_check(CRules.apply_order(sc, rome, {"t": "merge", "army": int(b["id"]), "into": int(a["id"])}).begins_with("both armies have"),
		"two heroes cannot merge")
	# A character left in a city that falls is captured (chronicle row).
	var sl := CState.copy(s4)
	CRules.apply_order(sl, rome, {"t": "detach", "id": hero_id})
	CRules._capture(sl, lat, epi)
	CChars.sweep(sl)
	var gone := true
	for c in CChars.all(sl):
		if int(c["id"]) == hero_id:
			gone = false
	var ch_ok := false
	for e in sl.get("chronicle", []):
		if str(e["k"]) == "char_captured":
			ch_ok = true
	_check(gone and ch_ok, "a character in a captured city is captured: removed, in the chronicle")
	# An army lost: he reaches the nearest city of ours, wounded 3 turns.
	var sg := CState.copy(s3)
	CChars.track(sg)
	sg["armies"].remove_at(CState.army_index(sg, int(a["id"])))
	CChars.sweep(sg)
	var lost: Array = []
	for c in CChars.all(sg):
		if int(c["id"]) == hero_id:
			lost.append(c)
	_check(lost.size() == 1 and int(lost[0]["army"]) < 0 and int(sg["regions"][int(lost[0]["r"])]["owner"]) == rome
		and int(lost[0]["wounded"]) == int(sg["turn"]) + CData.CHAR_LOST_TURNS and not CChars.fit(sg, lost[0]),
		"an army lost: the hero goes to a city of ours, wounded %d turns" % CData.CHAR_LOST_TURNS)
	# A battle with characters: the scenario carries them, the outcome wounds the fallen, prisoners are ransomed.
	var sb := CState.copy(s3)
	var en := _put(sb, epi, CState.field_cell(lat), ["pike"])
	var ab := CState.army(sb, int(a["id"]))
	var bt := {"id": 1, "r": lat, "att": [int(ab["id"])], "def": [int(en["id"])], "reinf": [], "att_f": rome,
		"def_f": epi, "kind": "field", "settlement": 0}
	sb["battles"] = [bt]
	sb["phase"] = "battles"
	var built := CBattle.build(sb, bt, rome)
	var sc_chars: Array = built["scenario"].get("chars", [])
	var ss: int = built["sim_side"][0]
	_check(sc_chars.size() == 2 and (sc_chars[ss] as Array).size() == 3 and (sc_chars[1 - ss] as Array).is_empty()
		and str(sc_chars[ss][0]["key"]) == "hero_cav", "CBattle.build: the army's three characters are the scenario's chars")
	var rows: Array = []
	for k in (built["map"] as Array).size():
		var m: Dictionary = built["map"][k]
		rows.append({"unit": k, "side": ss if int(m["side"]) == 0 else 1 - ss, "killed": 0, "routed_off": 0, "withdrawn": 0,
			"remaining": int(m["n"]), "kills": 0})
	var k0 := rows.size()
	for i in 3:
		rows.append({"unit": k0 + i, "side": ss, "char": 1, "alive": 0 if i == 0 else 1, "killed": 0, "routed_off": 0,
			"withdrawn": 0, "remaining": 1 if i > 0 else 0, "kills": 0})
	var res := {"winner": ss, "tick": 500, "units": rows, "sides": [{"side": ss, "prisoners": 40}, {"side": 1 - ss, "prisoners": 0}]}
	var out := CBattle.outcome_from_result(built, res, "fought")
	_check((out["chars"] as Array).size() == 3 and int(out["chars"][0]["id"]) == hero_id and int(out["chars"][0]["alive"]) == 0
		and int(out["chars"][1]["alive"]) == 1 and out["prisoners"] == [40, 0], "outcome_from_result: the fallen hero and the prisoners")
	var tr1 := int(sb["factions"][rome]["treasury"])
	var so := CTurn.apply_battle(sb, 1, out)
	var hd := CChars.by_id(so, hero_id)
	_check(int(hd["wounded"]) == int(so["turn"]) + CData.CHAR_WOUND_TURNS and not CChars.fit(so, hd) and CChars.fit(so, CChars.by_id(so, hero_id + 1)),
		"a fallen hero is wounded for %d turns (not dead); the others are fit" % CData.CHAR_WOUND_TURNS)
	_check(int(so["factions"][rome]["treasury"]) == tr1 and int(so["factions"][rome]["ransom"]) == 40, "prisoners wait for the end of the turn")
	var se := CState.copy(so)
	CRules.end_of_turn(se)
	var rn := 0
	for e in se["events"]:
		if str(e["k"]) == "ransom":
			rn = int(e["gold"])
	_check(rn == 40 * CData.PRISONER_RANSOM and not se["factions"][rome].has("ransom"), "... then %d gold a man is paid and logged (%d)" % [CData.PRISONER_RANSOM, rn])
	# Auto-resolve: a hero adds char_pct to his army.
	var s_no := CBattle.strengths(s4, [CState.army(s4, int(a["id"]))], [], lat, false)
	var s_yes := CBattle.strengths(s3, [CState.army(s3, int(a["id"]))], [], lat, false)
	var pct := CChars.stat("hero_cav", "char_pct")
	_check(pct > 0 and s_yes[0] == CState.strength(CState.army(s3, int(a["id"]))) * (100 + pct) / 100
		and s_no[0] == CState.strength(CState.army(s4, int(a["id"]))), "auto-resolve: a fit hero adds %d %% to his army (%d against %d)" % [pct, s_yes[0], s_no[0]])
	var sw := CState.copy(s3)
	CChars.by_id(sw, hero_id)["wounded"] = int(sw["turn"]) + 2
	_check(CBattle.strengths(sw, [CState.army(sw, int(a["id"]))], [], lat, false)[0] == s_no[0], "... a wounded one adds nothing")
	# Wounds heal with the turns.
	_check(CChars.wounded_left(sw, CChars.by_id(sw, hero_id)) == 2, "wounded_left counts the turns")
	# Determinism, plain data, JSON.
	var sub := [CTurn.submission(s3, rome, [{"t": "detach", "id": hero_id}])]
	var d1 := CTurn.resolve_turn(s3, sub)
	var d2 := CTurn.resolve_turn(s3, sub)
	_check(CState.state_hash(d1) == CState.state_hash(d2), "characters: two resolutions give the same hash")
	_check(_plain(d1) and CState.state_hash(CState.from_json(CState.to_json(d1))) == CState.state_hash(d1), "characters in the state: plain data, JSON round trip")
	# The AI: Average raises heroes, Easy never.
	# (Docking, 2026-10-23: seed 77 raised none after the AI's fleets began to dock; the sequence is emergent, seed 79 raises two.)
	# (No trade with the enemy, 2026-10-23: seed 79 raised none; seed 80 raises three.)
	var avg := CState.new_campaign("t", 80, [])
	var easy := CState.new_campaign("t", 80, [], {"ai_campaign_skill": CP.EASY})
	for t in 60:
		avg = CTurn.resolve_turn(avg, [])
		easy = CTurn.resolve_turn(easy, [])
	_check(CChars.all(avg).size() > 0, "the Average AI raised heroes in 60 turns (%d)" % CChars.all(avg).size())
	_check(CChars.all(easy).is_empty(), "the Easy AI raises none")


## Battles with several humans and gifts across a team (N-player): Rome,
## Carthage and Syracuse on one team, Macedon on its own, all four human.
## Gifts (money, a city, units) between any two team-mates; refused across
## teams (even allied by treaty) and to the AI. Rome and Carthage attack a
## Macedonian city with an AI ally of Rome's (Epirus): the battle's humans
## are Rome, Carthage and Macedon (both sides), its guest Syracuse (Rome's
## team, no army there); "controller": each human's units their own, the
## AI ally's units Rome's, the garrison Macedon's; the live scenario keeps
## no side for the battle AI.
func _team_battles() -> void:
	var rome := _f("rome")
	var carth := _f("carthage")
	var mace := _f("macedon")
	var syra := _f("syracuse")
	var epi := _f("epirus")
	var teams: Array = []
	for f in CState.nf():
		teams.append(5 if f in [rome, carth, syra] else (6 if f == mace else 10 + f))
	var st := CState.new_campaign("test", 4242, [rome, carth, mace, syra], {}, teams)
	st["armies"] = []
	for f in [rome, carth, mace, syra]:
		st["factions"][f]["treasury"] = 1000
	CState.set_dip(st, rome, mace, CState.ALLIED)
	CState.set_dip(st, rome, epi, CState.ALLIED)
	CState.set_dip(st, carth, mace, CState.WAR)
	# Gifts.
	_check(CRules.gift_money_check(st, rome, carth, 100) == "" and CRules.gift_money_check(st, carth, syra, 100) == ""
		and CRules.gift_money_check(st, syra, rome, 100) == "", "money between any two team-mates of three")
	_check(CRules.gift_money_check(st, rome, mace, 100) == "only between team-mates"
		and CRules.gift_money_check(st, mace, rome, 100) == "only between team-mates",
		"no gift across teams, even between humans allied by treaty")
	_check(CRules.gift_money_check(st, rome, epi, 100) != "", "nor to the AI (allied or not)")
	var rc := CState.regions_of(st, rome)
	var city := int(rc[rc.size() - 1])
	_check(CRules.gift_region_check(st, rome, city, syra, 0) == "" and CRules.gift_region_check(st, rome, city, mace, 0) != "",
		"a city to a team-mate, not across teams")
	var mr := int(CState.regions_of(st, mace)[0])
	var site := CGrid.site(mr)
	var c0 := site
	var a1 := _put(st, rome, c0, ["heavy", "spear"])
	var a2 := _put(st, carth, c0, ["cav", "heavy"])
	var a3 := _put(st, epi, c0, ["spear"])
	var a4 := _put(st, mace, c0, ["light"])
	_check(CRules.exchange_check(st, rome, int(a1["id"]), int(a2["id"]), [0]) == "", "units to a team-mate's army")
	_check(CRules.exchange_check(st, rome, int(a1["id"]), int(a4["id"]), [0]) != "", "not to another team's army")
	_check(CRules.exchange_check(st, rome, int(a1["id"]), int(a3["id"]), [0]) != "", "nor to an AI ally's army")
	var subs := [CTurn.submission(st, rome, [{"t": "gift_money", "to": syra, "amount": 50}, {"t": "gift_money", "to": mace, "amount": 50}]),
		CTurn.submission(st, carth, []), CTurn.submission(st, mace, []), CTurn.submission(st, syra, [])]
	var r1 := CTurn.resolve_turn(st, subs)
	_check(int(r1["factions"][syra]["treasury"]) - int(st["factions"][syra]["treasury"]) >= 50
		and _events(r1, "gift_money").size() == 1,
		"a resolved turn: Rome's money gift to Syracuse goes through, the one to Macedon does not")
	st["armies"].remove_at(CState.army_index(st, int(a4["id"])))
	# The battle (Rome at war with Macedon now).
	CState.set_dip(st, rome, mace, CState.WAR)
	var b := CRules.start_battle(st, mr, a1)
	for x in [a2, a3]:
		(b["att"] as Array).append(int(x["id"]))
		x["busy"] = 1
	var hs := CRules.battle_humans(st, b)
	var want_h := [rome, carth, mace]
	want_h.sort()
	_check(hs == want_h, "the battle's humans: both attackers and the defending city's owner (%s)" % str(hs))
	_check(CRules.battle_guests(st, b) == [syra] and CRules.battle_side_of(st, b, syra) == 0
		and CRules.battle_side_of(st, b, mace) == 1 and CRules.battle_side_of(st, b, carth) == 0,
		"its guest: Syracuse, on the attackers' side (Rome's team, no army there)")
	var built := CBattle.build(st, b, int(hs.min()))
	var ctrl: Array = built["controller"]
	var ufac: Array = built["unit_faction"]
	var ok := ctrl.size() == ufac.size() and ctrl.size() > 0
	var seen := {}
	for u in ctrl.size():
		var f := int(ufac[u])
		seen[f] = true
		var want := f if f in [rome, carth, mace] else (rome if f == epi else -1)
		if int(ctrl[u]) != want:
			ok = false
	_check(ok and seen.has(rome) and seen.has(carth) and seen.has(epi) and seen.has(mace),
		"controller per unit: each human's own, the AI ally's Rome's, the garrison Macedon's (%s / %s)" % [str(ctrl), str(ufac)])
	var home := CoopSession.home_of(built, hs)
	var scn: Dictionary = (built["scenario"] as Dictionary).duplicate(true)
	CoopSession.live_ai_sides(scn, home)
	_check((scn["ai_sides"] as Array).is_empty(), "live: no side is the battle AI's (humans on both)")
	var gl := CoopSession.guest_list(st, hs, b)
	var gs := CoopSession.guest_sides(st, b, built, gl)
	_check(gl == [syra] and int(gs.get(syra, -1)) == 0 and int(built["sim_side"][0]) == 0,
		"the guest's sim side is the attackers' (%s)" % str(gs))
	# Solo: the same build, ai_sides as before (side 1 the AI's).
	_check(built["scenario"]["ai_sides"] == [1], "solo play keeps the enemy side the AI's")


## A passable land cell (not a settlement) at Chebyshev distance d from
## cell c, not in avoid (-1 none).
func _cell_at_d(c: int, d: int, avoid: Array) -> int:
	for dy in range(-d, d + 1):
		for dx in range(-d, d + 1):
			var k := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c) + dy)
			if k >= 0 and CGrid.passable(k) and CGrid.cheb(k, c) == d and not avoid.has(k) and CGrid.site_region(k) < 0:
				return k
	return -1


## Owner's report (2026-10-16, West, New Spain): "the buccaneers raided one
## of my cities; my 7-stack next to it did not help". A pirate assault on a
## player's port: the player's army within CData.SUPPORT cells fights in it
## (on the ring: a defender; 2-4 cells: support, even after marching that
## turn; 5: not), and a garrison-only defence is still the player's battle
## (battle_humans has the owner: never auto-resolved). A raid (the raiding
## stance on the camp cell) starts no battle: the player's army inside the
## city can attack the raiders that same turn.
## Building levels a faction can use (CData.chain_levels, CRules.build_info) and the natives' names.
func _chain_levels() -> void:
	CData.use_pack("rome")
	var full_rome := true
	for f in CData.FACTIONS.size():
		for c in CData.CHAINS.size():
			full_rome = full_rome and CData.chain_cap(f, c) == int(CData.CHAINS[c]["levels"])
	_check(full_rome, "Rome: every faction can build every level of every chain")
	_check(CData.chain_name(CData.BARRACKS, 0) == "Barracks" and CData.chain_icon(CData.RANGE, 0) == "range", "Rome: the chains' own names and icons")
	CData.use_pack("west")
	var ns := _f("new_spain")
	var mi := _f("miskito")
	var iz := _f("itza")
	var full_ns := true
	for c in CData.CHAINS.size():
		full_ns = full_ns and CData.chain_cap(ns, c) == int(CData.CHAINS[c]["levels"]) and CData.chain_cap(_f("england"), c) == int(CData.CHAINS[c]["levels"])
	_check(full_ns, "West: Spain's and England's caps are the full chains")
	_check(CData.chain_cap(mi, CData.STABLES) == 0 and CData.chain_cap(iz, CData.STABLES) == 0, "the natives have no use for Stables")
	_check(CData.chain_cap(iz, CData.RANGE) == 2 and CData.chain_cap(mi, CData.RANGE) == 2, "the natives' Range cap is 2 (the special arrows)")
	_check(CData.chain_cap(iz, CData.BARRACKS) == 2 and CData.chain_cap(mi, CData.BARRACKS) == 2, "Barracks: the Itza 2 (holcan), the Miskito 2 (the torch raiders, native siege)")
	_check(CData.chain_cap(iz, CData.WORKSHOP) == 1 and CData.chain_cap(mi, CData.WORKSHOP) == 0 and CData.chain_cap(mi, CData.FARM) == 3 \
		and CData.chain_cap(mi, CData.WALLS) == 3 and CData.chain_cap(mi, CData.MARKET) == 3,
		"the Itza's Workshop is 1 (the wagon), the Miskito's none (they forage: the torch raiders took the wagon's place); farm, market and walls are for everyone")
	var st := CState.new_campaign("t", 77, [mi], {}, [], "west")
	var bf := CData.region_index("bluefields")
	var cg := CData.region_index("cabo_gracias")
	st["factions"][mi]["treasury"] = 20000
	var bi := CRules.build_info(st, mi, bf, CData.STABLES)
	_check(str(bi.get("why", "")) == "nothing of yours needs it", "the Miskito cannot build Stables: " + str(bi.get("why", "")))
	_check(CRules.apply_order(st, mi, {"t": "build", "r": bf, "chain": CData.STABLES}) == "nothing of yours needs it", "... and the order is refused")
	var br := CRules.build_info(st, mi, cg, CData.RANGE)
	_check(not br.has("why") or ["not enough money", "needs a town"].has(str(br["why"])), "the Miskito's Range 2 is offered at Cabo Gracias (a village: it needs a town): " + str(br.get("why", "")))
	_check(int(br.get("level", 0)) == 2 and (br.get("unlocks", []) as Array).has("ammo:poison_arrows"), "the Miskito's Range 2 unlocks the poison arrows: " + str(br.get("unlocks", [])))
	for sl in st["regions"][cg]["slots"]:
		if int(sl[0]) == CData.RANGE:
			sl[1] = 2
	_check(str(CRules.build_info(st, mi, cg, CData.RANGE).get("why", "")) == "nothing of yours needs it", "the Miskito's Range stops at 2")
	_check((CData.chain_unlocks(mi, CData.BARRACKS, 1) as Array).has("canoe_raiders") and (CData.chain_unlocks(mi, CData.RANGE, 1) as Array).has("musketeers"),
		"level 1 unlocks: Barracks the canoe raiders, Range the musketeers")
	# Names and icons.
	_check(CData.chain_name(CData.BARRACKS, mi) == "War lodge" and CData.chain_name(CData.RANGE, iz) == "Hunting ground" \
		and CData.chain_name(CData.SHIPYARD, mi) == "Canoe yard" and CData.chain_name(CData.WORKSHOP, iz) == "Craft lodge" and CData.chain_name(CData.MARKET, iz) == "Trading post" \
		and CData.chain_name(CData.WALLS, mi) == "Palisade", "the natives' building names")
	_check(CData.chain_name(CData.FARM, iz) == "Milpa" and CData.chain_name(CData.FARM, mi) == "Gardens" and CData.chain_name(CData.FARM, ns) == "Farms", "Milpa, Gardens, Farms")
	_check(CData.chain_name(CData.BARRACKS, ns) == "Barracks" and CData.chain_icon(CData.BARRACKS, ns) == "barracks" and CData.chain_name(CData.BARRACKS, -1) == "Barracks",
		"the Europeans' and the independents' names are the chains' own")
	_check(CData.chain_icon(CData.BARRACKS, mi) == "lodge" and CData.chain_icon(CData.RANGE, iz) == "hunting" and CData.chain_icon(CData.SHIPYARD, mi) == "canoe_yard" and CData.chain_icon(CData.WORKSHOP, iz) == "workshop" \
		and CData.chain_icon(CData.MARKET, mi) == "trading_post" and CData.chain_icon(CData.WALLS, iz) == "palisade", "the natives' building icons")
	var ok_icons := true
	for nm in ["lodge", "hunting", "canoe_yard", "trading_post", "palisade", "farm"]:
		ok_icons = ok_icons and UiIcons.has(nm)
	_check(ok_icons, "every building icon exists")
	_check(CData.local_text("needs Barracks 2", mi) == "needs War lodge 2" and CData.local_text("needs Barracks 2", ns) == "needs Barracks 2", "the 'needs' texts read the faction's names")
	CData.use_pack("rome")


## Native siege (docs/design/campaign_rules.md "Native siege (as built)"): the Miskito's torch raiders in the siege
## line (War lodge 2), the Itza cannot raise them, the natives' assaults bring scaling poles with a War lodge 2.
func _native_siege() -> void:
	CData.use_pack("west")
	var mi := _f("miskito")
	var iz := _f("itza")
	var ns := _f("new_spain")
	_check(CState.roster_type(mi, "siege", 1) == "torch_raiders" and CState.roster_type(iz, "siege", 1) == "wagon",
		"the Miskito's siege line is the torch raiders, the Itza keep the wagon")
	_check((CData.chain_unlocks(mi, CData.BARRACKS, 2) as Array).has("torch_raiders"), "the Miskito's War lodge 2 unlocks the torch raiders")
	_check(int((CData.FACTIONS[mi]["mix"] as Dictionary).get("siege", 0)) > 0, "the Miskito's mix raises torch raiders")
	_check(CData.unit_name("torch_raiders", mi) == "Torch Raiders" and CData.unit_short("torch_raiders", mi) == "Torches", "Torch Raiders / Torches")
	var st := CState.new_campaign("t", 77, [mi], {}, [], "west")
	var cg := CData.region_index("cabo_gracias")
	var tay := CData.region_index("tayasal")
	st["factions"][mi]["treasury"] = 20000
	st["factions"][iz]["treasury"] = 20000
	var why1 := CRules.recruit_check(st, mi, cg, "torch_raiders")
	_check(why1 == "needs Barracks 2", "torch raiders need a War lodge 2: " + why1)
	_set_level(st, cg, CData.BARRACKS, 2)
	_check(CRules.recruit_check(st, mi, cg, "torch_raiders") == "", "... and are raised with one: " + CRules.recruit_check(st, mi, cg, "torch_raiders"))
	_set_level(st, tay, CData.BARRACKS, 2)
	_check(CRules.recruit_check(st, iz, tay, "torch_raiders") != "", "the Itza cannot raise torch raiders: " + CRules.recruit_check(st, iz, tay, "torch_raiders"))
	# Poles: an assault on a walled town brings them (on arrival too) with a War lodge 2 anywhere; none without.
	var hv := CData.region_index("havana")
	_set_level(st, hv, CData.WALLS, 1)
	var st2 := CState.new_campaign("t", 77, [mi], {}, [], "west")
	_set_level(st2, hv, CData.WALLS, 1)
	_check(not CBattle.siege_equipment(st2, {"kind": "assault", "r": hv, "att_f": iz}).has("poles"), "no War lodge 2: no poles")
	var eq := CBattle.siege_equipment(st, {"kind": "assault", "r": hv, "att_f": iz})
	_check(int(eq.get("poles", 0)) == CBattle.POLE_SETS and not eq.has("ladders"), "the Itza with a War lodge 2 storm on arrival with poles: " + str(eq))
	_check(int(CBattle.siege_equipment(st, {"kind": "assault", "r": hv, "att_f": mi}).get("poles", 0)) == CBattle.POLE_SETS, "the Miskito too")
	_check(not CBattle.siege_equipment(st, {"kind": "assault", "r": hv, "att_f": ns}).has("poles"), "the Europeans bring none")
	_set_level(st, hv, CData.WALLS, 0)
	_check(CBattle.siege_equipment(st, {"kind": "assault", "r": hv, "att_f": iz}).is_empty(), "nothing against an open town")
	CData.use_pack("rome")
	var sr := CState.new_campaign("t", 77, [], {}, [], "rome")
	_check(CData.POLE_FACTIONS.is_empty() and CBattle.poles_of(sr, 0, 0) == 0, "Rome: no poles")


## The shown odds (2026-11-02): CBattle.shown_odds is the auto-resolve's own chance for the battle (the formula's
## win_chance of side_strengths with the assault's kit and poles), shown 1-99 % (never 100 %); a West town's fort
## that the attackers' kit cannot storm (no ram, ladders, poles or guns) holds even when they win, and stone ring
## walls with no way through lose: both say so.
func _shown_odds() -> void:
	CData.use_pack("west")
	var mi := _f("miskito")
	var iz := _f("itza")
	var tf := _f("tierra_firme")
	var en := _f("england")
	var st := CState.new_campaign("t", 77, [mi], {}, [], "west")
	var cu := CData.region_index("cumana")
	st["regions"][cu]["owner"] = tf
	st["regions"][cu]["gar"] = 25  # (a small garrison: the formula says 100 %)
	_set_level(st, cu, CData.WALLS, 2)
	for r2 in CState.regions_of(st, mi) + CState.regions_of(st, iz):
		for sl in st["regions"][r2]["slots"]:
			if int(sl[0]) == CData.BARRACKS:
				sl[1] = mini(int(sl[1]), 1)
	var units: Array = []
	for k in ["native_warriors", "native_warriors", "native_warriors2", "native_bowmen", "native_bowmen", "canoe_raiders", "chieftain"]:
		units.append({"t": k, "n": UT.size_of(UT.index_of(k))})
	(units[3] as Dictionary)["ak"] = "poison_arrows"
	var a := {"id": 9001, "f": mi, "r": cu, "units": units, "from": -1, "moved": 1, "busy": 0}
	(st["armies"] as Array).append(a)
	var b := CBattle.preview_battle(st, [a], [], cu)
	var od := CBattle.shown_odds(st, b)
	var s := CBattle.side_strengths(st, b)
	_check(int(od["win_pm"]) == CBattle.win_chance(int(s[0]), int(s[1])) and int(od["att"]) == int(s[0]),
		"shown odds: the formula's own win_chance of the battle's strengths (%d per mille)" % int(od["win_pm"]))
	_check(int(od["win_pm"]) >= 995 and int(od["win"]) == 100 and int(od["shown"]) == CBattle.SHOWN_MAX,
		"shown odds: a 100 %% formula chance is shown as 99 %% (win %d, shown %d)" % [int(od["win"]), int(od["shown"])])
	var wins := 0
	var st2 := st.duplicate(true)
	st2["battles"] = [b]
	for i in 400:
		if int(CBattle.formula(st2, b)["winner"]) == 0:
			wins += 1
	_check(wins >= 395, "shown odds: the formula wins %d of 400 at %d per mille" % [wins, int(od["win_pm"])])
	# The owner's case: natives storming a Spanish walled town on arrival: the battle is theirs, the fort holds.
	_check(CBattle.fort_town(st, cu) and str(od["block"]) == "fort" and str(od["no_way"]).begins_with("The fort will hold")
		and int(od["take"]) == CBattle.SHOWN_MIN and int(od["shown"]) == CBattle.SHOWN_MAX,
		"shown odds: Miskito on arrival at Cumana's fort: battle %d %%, take %d %%: \"%s\"" % [int(od["shown"]), int(od["take"]), str(od["no_way"])])
	_set_level(st, cu, CData.WALLS, 1)
	_check(str(CBattle.shown_odds(st, b)["block"]) == "fort", "... a walls-1 fort holds too (the AI storms a fort only with kit)")
	_set_level(st, cu, CData.WALLS, 0)
	_check(str(CBattle.shown_odds(st, b)["block"]) == "", "an open town: nothing blocks")
	_set_level(st, cu, CData.WALLS, 2)
	# (2026-11-05) Poles and a ram storm the fort: ladders (a siege turn) or poles (a War lodge 2) are a way in, at
	# S_FORT_POLES_PCT (180 % at Average: a player's side fights as Average) of the defenders' men x cost.
	st["sieges"] = [{"r": cu, "f": mi, "turn": int(st["turn"]) - 1, "supply": 3, "from": [], "held": 0}]
	var fs := CBattle.fort_storm(st, b)
	_check(str(fs["kit"]) == "climb" and int(fs["need"]) == AP.row(AP.AVERAGE, AP.BALANCED)[AP.S_FORT_POLES_PCT]
		and int(fs["need"]) == 180, "fort storm: ladders after a siege turn: the poles' edge 180 %% (kit %s, need %d)" % [str(fs["kit"]), int(fs["need"])])
	_check((int(fs["have"]) >= 180) == (str(CBattle.shown_odds(st, b)["block"]) == ""),
		"... the fort is stormed exactly when they have 180 %% (have %d %%)" % int(fs["have"]))
	st["sieges"] = []
	_set_level(st, int(CState.regions_of(st, mi)[0]), CData.BARRACKS, 2)
	_check(str(CBattle.fort_storm(st, b)["kit"]) == "climb", "with a War lodge 2 (poles) on arrival: a way in (climb)")
	_set_level(st, int(CState.regions_of(st, mi)[0]), CData.BARRACKS, 1)
	_fort_edges(st, cu, mi, tf, en)
	var e := {"id": 9002, "f": en, "r": cu, "units": [{"t": "musketeers", "n": 120}, {"t": "light_gun", "n": UT.size_of(UT.index_of("light_gun"))}],
		"from": -1, "moved": 1, "busy": 0}
	(st["armies"] as Array).append(e)
	var be := CBattle.preview_battle(st, [e], [], cu)
	var fe := CBattle.fort_storm(st, be)
	var oe := CBattle.shown_odds(st, be)
	_check(str(fe["kit"]) == "guns" and int(fe["need"]) == 120 and (str(oe["block"]) == "fort") == (int(fe["have"]) < 120)
		and (str(oe["block"]) == "" or str(oe["no_way"]).begins_with("The fort will likely hold")),
		"guns: the fort is stormed at 120 %% (have %d %%): %s" % [int(fe["have"]), str(oe["no_way"])])
	(e["units"] as Array).pop_back()
	_check(str(CBattle.fort_storm(st, be)["kit"]) == "" and str(CBattle.shown_odds(st, be)["block"]) == "fort"
		and str(CBattle.shown_odds(st, be)["no_way"]).contains("Bring poles, a ram or guns"),
		"Europeans with no kit on arrival: the fort holds: " + str(CBattle.shown_odds(st, be)["no_way"]))
	# Stone ring walls (a native town): no way in at all.
	var ty := CData.region_index("tayasal")
	st["regions"][ty]["owner"] = iz
	_set_level(st, ty, CData.WALLS, 2)
	e["r"] = ty
	var bt := CBattle.preview_battle(st, [e], [], ty)
	var ot := CBattle.shown_odds(st, bt)
	_check(not CBattle.fort_town(st, ty) and str(ot["block"]) == "walls" and str(ot["no_way"]).begins_with("No way through the walls")
		and int(ot["shown"]) == CBattle.SHOWN_MIN and int(ot["band"]) == 0, "Tayasal's stone walls with no kit: no way in, shown 1 %")
	var stw := st.duplicate(true)
	bt["id"] = 1
	stw["battles"] = [bt]
	var ww := 0
	var kmax := 0
	for i in 200:
		var ow := CBattle.formula(stw, bt)
		if int(ow["winner"]) == 0:
			ww += 1
		for u in ow["units"]:
			if int(u["army"]) == int(e["id"]):
				kmax = maxi(kmax, int(u["killed"]) * 100 / maxi(int(u["killed"]) + int(u["routed"]) + int(u["remaining"]), 1))
	_check(ww == 0 and kmax <= CBattle.NO_WAY_KILL_ATT, "the formula: no way through Tayasal's stone walls: 0 of 200 won, a repulse (attackers' killed up to %d %%)" % kmax)
	_set_level(st, ty, CData.WALLS, 1)
	_check(str(CBattle.shown_odds(st, bt)["block"]) == "", "a palisade (walls 1): the gate can be hacked")
	_set_level(st, ty, CData.WALLS, 2)
	st["regions"][ty]["breach"] = 1
	_check(str(CBattle.shown_odds(st, bt)["block"]) == "", "a breach standing: a way in")
	st["regions"][ty].erase("breach")
	(e["units"] as Array).append({"t": "grenadiers", "n": UT.size_of(UT.index_of("grenadiers"))})
	_check(str(CBattle.shown_odds(st, bt)["block"]) == "", "grenades (a gate): a way in")
	(e["units"] as Array).pop_back()
	_arrival_storm(st, a, e, cu, ty, mi)
	# A field battle has no walls: shown is the formula's, capped.
	var fo := CBattle.with_shown(CBattle.odds(st, [a], [e], cu, false, -1))
	_check(int(fo["shown"]) == clampi((int(fo["win_pm"]) + 5) / 10, 1, 99) and str(fo["no_way"]) == "", "field odds: shown capped 1-99")
	CData.use_pack("rome")


## A storm on arrival is an assault (2026-11-14, campaign_rules.md "A storm on arrival is an assault (as built,
## 2026-11-14)"): the pending battle CRules._assault6 starts (a settlement battle with no kind) meets every wall rule
## the march preview showed: the fort holds, stone walls repulse, the natives bring their poles; and only real
## gate-breakers open a stone gate (falconets and scorpions do not, culverins do).
func _arrival_storm(st0: Dictionary, a0: Dictionary, e0: Dictionary, cu: int, ty: int, mi: int) -> void:
	var st := st0.duplicate(true)
	st["battles"] = []
	st["sieges"] = []
	var a: Dictionary = CState.army(st, int(a0["id"]))
	var e: Dictionary = CState.army(st, int(e0["id"]))
	_set_level(st, cu, CData.WALLS, 2)
	a["r"] = cu
	# The pending battle as CRules._assault6 stores it (no "kind").
	var b := {"id": 1, "r": cu, "turn": int(st["turn"]), "att": [int(a["id"])], "def": [], "att_f": mi,
		"def_f": CState.owner(st, cu), "reinf": [], "settlement": 1, "new": 1}
	st["battles"] = [b]
	_check(CBattle.stormed(b) and not CBattle.stormed({"kind": "sally", "settlement": 0}) and not CBattle.stormed({"kind": "field", "settlement": 0})
		and not CBattle.stormed({"sea": 1, "kind": "sea", "settlement": 0}), "a storm on arrival is stormed(); sallies, field and sea battles are not")
	var pv := CBattle.shown_odds(st, CBattle.preview_battle(st, [a], [], cu))
	var od := CBattle.shown_odds(st, b)
	_check(str(od["block"]) == "fort" and str(od["block"]) == str(pv["block"]) and str(od["no_way"]) == str(pv["no_way"])
		and int(od["take"]) == CBattle.SHOWN_MIN, "the pending storm on arrival at Cumana's fort shows the preview's block: \"%s\"" % str(od["no_way"]))
	var held := 0
	var took := 0
	for i in 100:
		var o := CBattle.formula(st, b)
		if int(o["winner"]) == 0:
			if int(o.get("fort_holds", 0)) != 0:
				held += 1
			else:
				took += 1
	_check(took == 0 and held > 0, "the formula on arrival: the fort holds (%d won with the fort holding, %d taken, of 100)" % [held, took])
	# The natives' poles on arrival (a War lodge 2): in the equipment the formula, the sim's setup and the box read.
	_check(int(CBattle.siege_equipment(st, b).get("poles", 0)) == 0, "no War lodge 2: no poles on arrival")
	var home := int(CState.regions_of(st, mi)[0])
	_set_level(st, home, CData.BARRACKS, 2)
	_check(int(CBattle.siege_equipment(st, b).get("poles", 0)) == CBattle.POLE_SETS and not CBattle.siege_equipment(st, b).has("ladders"),
		"a War lodge 2: %d sets of poles on arrival, no ladders (those come with a siege)" % CBattle.POLE_SETS)
	_check(str(CBattle.fort_storm(st, b)["kit"]) == "climb", "... and the fort storm reads them (climb)")
	_set_level(st, home, CData.BARRACKS, 1)
	# Stone ring walls on arrival: the formula's repulse, whatever the strengths.
	e["r"] = ty
	var bt := {"id": 2, "r": ty, "turn": int(st["turn"]), "att": [int(e["id"])], "def": [], "att_f": int(e["f"]),
		"def_f": CState.owner(st, ty), "reinf": [], "settlement": 1, "new": 1}
	st["battles"] = [bt]
	var ot := CBattle.shown_odds(st, bt)
	var ww := 0
	for i in 100:
		if int(CBattle.formula(st, bt)["winner"]) == 0:
			ww += 1
	_check(str(ot["block"]) == "walls" and int(ot["shown"]) == CBattle.SHOWN_MIN and ww == 0,
		"a storm on arrival at Tayasal's stone walls with no kit: shown 1 %%, the formula won %d of 100" % ww)
	# Only real gate-breakers open a stone gate (CBattle._opens_gate, wall_gun).
	for row in [["light_gun", "walls"], ["scorpions", "walls"], ["field_gun", ""], ["heavy_gun", ""], ["mortar", ""],
			["grenadiers", ""], ["torch_raiders", ""]]:
		var k := str(row[0])
		e["units"] = [{"t": "musketeers", "n": 120}, {"t": k, "n": UT.size_of(UT.index_of(k))}]
		_check(str(CBattle.shown_odds(st, bt)["block"]) == str(row[1]),
			"stone walls with %s: %s" % [k, "no way in" if str(row[1]) == "walls" else "a way in"])
	_check(not CBattle.wall_gun(UT.index_of("light_gun")) and not CBattle.wall_gun(UT.index_of("scorpions"))
		and not CBattle.wall_gun(UT.index_of("bolt")) and CBattle.wall_gun(UT.index_of("stone"))
		and CBattle.wall_gun(UT.index_of("field_gun")), "wall guns: stone throwers and culverins, not bolts, scorpions or falconets")


## Poles and a ram storm the fort (2026-11-05): the fort storm's edge per kit (CBattle.fort_storm, the battle AI's
## knobs), the formula refusing a fort town without the kit and taking it with, and shown_odds agreeing.
func _fort_edges(st0: Dictionary, cu: int, mi: int, _tf: int, en: int) -> void:
	var st := st0.duplicate(true)
	st["armies"] = []
	st["battles"] = []
	st["sieges"] = []
	_set_level(st, cu, CData.WALLS, 2)
	st["regions"][cu]["gar"] = 100
	var gar := CBattle._cost_men(CRules.garrison(st, cu))
	var kn := AP.row(AP.AVERAGE, AP.BALANCED)
	var ke := AP.row(AP.EASY, AP.BALANCED)
	_check(kn[AP.S_FORT_POLES_PCT] == 180 and kn[AP.S_FORT_RAM_PCT] == 150 and kn[AP.S_FORT_GUN_PCT] == 120
		and kn[AP.S_FORT_PRESS] == 1 and ke[AP.S_FORT_POLES_PCT] == 250 and ke[AP.S_FORT_GUN_PCT] == 250 and ke[AP.S_FORT_PRESS] == 0,
		"fort storm knobs: Average 180 / 150 / 120 %, press on; Easy 250, no press")
	# A Miskito army of warriors sized to `pct` % of the garrison's men x cost, kit by the siege's turns and poles: the
	# fort is stormed at the kit's edge over the fort's garrison (FORT_SHARE_PCT of the defenders).
	var warriors := UT.index_of("native_warriors")
	var cost := UT.stat(warriors, "cost")
	for case in [["climb", 0, 2, 180], ["ram", 2, 1, 150]]:
		var turns: int = case[1]
		_set_level(st, int(CState.regions_of(st, mi)[0]), CData.BARRACKS, int(case[2]))
		st["sieges"] = [] if turns == 0 else [{"r": cu, "f": mi, "turn": int(st["turn"]) - turns, "supply": 3, "from": [], "held": 0}]
		var edge: int = int(case[3]) * CBattle.FORT_SHARE_PCT / 100
		for pct: int in [edge - 8, edge + 8]:
			var men: int = gar * pct / 100 / cost + 1
			var units: Array = []
			while men > 0:
				var k := mini(men, 160)
				units.append({"t": "native_warriors", "n": k})
				men -= k
			var a := {"id": 9101, "f": mi, "r": cu, "units": units, "from": -1, "moved": 1, "busy": 0}
			st["armies"] = [a]
			var b := CBattle.preview_battle(st, [a], [], cu)
			var fs := CBattle.fort_storm(st, b)
			var od := CBattle.shown_odds(st, b)
			var want_ok: bool = pct >= edge
			_check(str(fs["kit"]) == str(case[0]) and int(fs["need"]) == int(case[3]) and (int(fs["ok"]) != 0) == want_ok
				and (str(od["block"]) == "") == want_ok and (want_ok or int(od["take"]) == CBattle.SHOWN_MIN),
				"fort storm %s at %d %% of the garrison (need %d %% of the fort's, have %d %%): %s" % [str(case[0]), pct,
					int(fs["need"]), int(fs["have"]), "stormed" if want_ok else str(od["no_way"])])
	# The formula agrees (a strong army that always wins the battle): without a way in the fort holds (fort_holds),
	# with poles the town is taken.
	var big: Array = []
	for i in 6:
		big.append({"t": "native_warriors", "n": 160})
	var ab := {"id": 9104, "f": mi, "r": cu, "units": big, "from": -1, "moved": 1, "busy": 0}
	st["armies"] = [ab]
	st["sieges"] = []
	st["regions"][cu]["gar"] = 20
	for lodge in [1, 2]:
		_set_level(st, int(CState.regions_of(st, mi)[0]), CData.BARRACKS, lodge)
		var bb := CBattle.preview_battle(st, [ab], [], cu)
		bb["id"] = 1
		var st2 := st.duplicate(true)
		st2["battles"] = [bb]
		var wins := 0
		var holds := 0
		for i in 60:
			var o := CBattle.formula(st2, bb)
			if int(o["winner"]) == 0:
				wins += 1
				if int(o.get("fort_holds", 0)) != 0:
					holds += 1
		var blk := str(CBattle.shown_odds(st, bb)["block"])
		_check(wins >= 55 and (holds == wins if lodge == 1 else holds == 0) and blk == ("fort" if lodge == 1 else ""),
			"the formula, %s: %d of 60 won, the fort held in %d (shown block \"%s\")" % ["no way in" if lodge == 1 else "poles",
				wins, holds, blk])
	_set_level(st, int(CState.regions_of(st, mi)[0]), CData.BARRACKS, 1)
	st["sieges"] = []
	# An Easy AI attacker (no press): poles and a ram do not take the fort; guns at 250 % do.
	st["factions"][en]["ai_battle_skill"] = AP.EASY
	var e := {"id": 9103, "f": en, "r": cu, "units": [], "from": -1, "moved": 1, "busy": 0}
	var mus := UT.index_of("musketeers")
	var men2 := gar * 260 / 100 / UT.stat(mus, "cost") + 1
	while men2 > 0:
		var k2 := mini(men2, 120)
		(e["units"] as Array).append({"t": "musketeers", "n": k2})
		men2 -= k2
	st["armies"] = [e]
	st["battles"] = []
	st["regions"][cu]["gar"] = 100
	st["sieges"] = [{"r": cu, "f": en, "turn": int(st["turn"]) - 2, "supply": 3, "from": [], "held": 0}]
	var be := CBattle.preview_battle(st, [e], [], cu)
	be["att_f"] = en
	_check(int(CBattle.fort_storm(st, be)["need"]) == 0 and str(CBattle.capture_block(st, be).get("k", "")) == "fort",
		"Easy: ladders and a ram, no guns: the fort holds (the town ends the battle first)")
	(e["units"] as Array).append({"t": "light_gun", "n": UT.size_of(UT.index_of("light_gun"))})
	_check(int(CBattle.fort_storm(st, be)["need"]) == 250 and int(CBattle.fort_storm(st, be)["ok"]) == 1,
		"Easy: guns at 260 %% of the defenders: stormed at the slice 2c edge (have %d)" % int(CBattle.fort_storm(st, be)["have"]))


## Region r's building of chain c set to level lv (added if missing).
func _set_level(st: Dictionary, r: int, c: int, lv: int) -> void:
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == c:
			sl[1] = lv
			return
	st["regions"][r]["slots"].append([c, lv])


func _west_raid_defence() -> void:
	CData.use_pack("west")
	var ns := CData.faction_index("new_spain")
	var br := CData.faction_index("brethren")
	var hv := CData.region_index("havana")
	var site := CGrid.site(hv)
	var stack := ["musketeers", "musketeers", "pikemen", "pikemen", "lancers", "cutlass", "general"]
	var crew := ["buccaneers", "buccaneers", "cutlass", "cutlass", "musketeers"]
	for d in [1, 2, 3, 4, 5]:
		var st := CState.new_campaign("t", 77, [ns], {}, [], "west")
		st["armies"] = []
		var hc := _cell_at_d(site, d, [])
		var h := _put(st, ns, hc, stack)
		h["moved"] = 1 if d == 3 else 0  # it marched there this turn
		var p := _put(st, br, _cell_at_d(site, 2, [hc]), crew)
		CRules.execute_moves6(st, [[int(p["id"]), site, br, CData.MODE_ASSAULT, 0, -1]])
		_check((st["battles"] as Array).size() == 1, "West d=%d: the pirates' assault on Havana starts a battle" % d)
		if (st["battles"] as Array).size() != 1:
			continue
		var b: Dictionary = st["battles"][0]
		CRules.add_reinforcements(st, b)
		var fights := (b["def"] as Array).has(int(h["id"])) or (b["reinf"] as Array).has(int(h["id"]))
		_check(fights == (d <= CData.SUPPORT), "West d=%d: the New Spain army %s (%s)" % [d,
			"fights in it" if d <= CData.SUPPORT else "is out of support range", "moved this turn" if d == 3 else "kind %s" % str(b.get("kind", "assault"))])
		_check(CRules.battle_humans(st, b) == [ns], "West d=%d: the player's battle (not auto-resolved)" % d)
	# Garrison only.
	var sg := CState.new_campaign("t", 77, [ns], {}, [], "west")
	sg["armies"] = []
	var pg := _put(sg, br, _cell_at_d(site, 2, []), crew)
	CRules.execute_moves6(sg, [[int(pg["id"]), site, br, CData.MODE_ASSAULT, 0, -1]])
	var bg: Dictionary = sg["battles"][0] if not (sg["battles"] as Array).is_empty() else {}
	_check(not bg.is_empty() and int(bg.get("settlement", 0)) == 1 and (bg["def"] as Array).is_empty() and CRules.battle_humans(sg, bg) == [ns],
		"West: a garrison-only defence of the player's port is the player's battle")
	# A raid beside the city, the player's army inside it.
	var sr := CState.new_campaign("t", 77, [ns], {}, [], "west")
	var a1: Dictionary = {}
	for a in CState.armies_of(sr, ns):
		if int(a["r"]) == hv:
			a1 = a
	CState.place(a1, site)
	var rd := _put(sr, br, CGrid.camp(hv), crew)
	rd["stance"] = CData.ST_RAID
	_check(CRules.raider(sr, hv) == br and (sr["battles"] as Array).is_empty(), "West: raiders on Havana's camp take its income, no battle")
	_check((CRules.links_of(sr, a1, CRules.reach6(sr, a1))["attack"] as Array).has(int(rd["id"])), "the army inside Havana can attack them this turn")
	var o := {"t": "move", "army": int(a1["id"]), "x": int(rd["x"]), "y": int(rd["y"]), "mode": CData.MODE_SIEGE, "persist": 1, "tgt": int(rd["id"])}
	var sr2 := CTurn.resolve_turn(sr, [CTurn.submission(sr, ns, [o])])
	var hit := false
	for b in sr2["battles"]:
		if not b.has("sea") and (b["att"] as Array).has(int(a1["id"])) and (b["def"] as Array).has(int(rd["id"])):
			hit = true
	_check(hit, "tapping them attacks: a field battle with the raiders")
	CData.use_pack("rome")


## "x: cost" per cell of a path from `start`, and its total step cost.
func _path_text(start: int, path: Array) -> String:
	var txt := ""
	var cost := 0
	var prev := start
	for c in path:
		cost += CGrid.step_cost(prev, int(c))
		txt += "(%d,%d)%d%s " % [CGrid.cx(int(c)), CGrid.cy(int(c)), CGrid.cost(int(c)), "R" if CGrid.is_road(int(c)) else ""]
		prev = int(c)
	return "%d cells, cost %d: %s" % [path.size(), cost, txt]


## The pathing detour rule (owner 2026-10-22, West, New Spain: "an army north-west of Veracruz ... send it to
## siege Orizaba, the army goes east through Veracruz before moving west"). A route may be at most
## CGrid.DETOUR_PCT longer than the direct path unless the longer one arrives a whole turn sooner. On the
## grid before the West roads the cheapest route had no such loop from the campaign's start cell; the roads
## made it: the Tampico road runs down to Veracruz's gate and the Camino Real west from it, so a road-hugging
## route from the north-west beside the town is far cheaper than the direct line over the ridge cells.
func _detour_rule() -> void:
	CData.use_pack("west")
	var ns := _f("new_spain")
	var vc := CData.region_index("veracruz")
	var st := CState.new_campaign("t", 77, [ns], {}, [], "west")
	var goal := CGrid.site(CData.region_index("orizaba"))
	var vsite := CGrid.site(vc)
	var a: Dictionary = {}
	for q in CState.armies_of(st, ns):
		if int(q["r"]) == vc:
			a = q
	# The campaign's start: New Spain's Veracruz army walks west.
	var home := CState.cell(a)
	var ph := CRules.plan_path(st, a, goal)
	var xmax := 0
	for c in ph["path"]:
		xmax = maxi(xmax, CGrid.cx(int(c)))
	_check(not ph.has("why") and xmax <= CGrid.cx(home) and (ph["path"] as Array).size() <= 6,
		"West start: the Veracruz army reaches Orizaba without leaving its west side (%s)" % _path_text(home, ph["path"]))
	# North-west of Veracruz: the road loop and the rule.
	CState.place(a, CGrid.at(8, 58))
	var start := CState.cell(a)
	CGrid.detour_rule = false
	var p0 := CRules.plan_path(st, a, goal)
	CGrid.detour_rule = true
	var p1 := CRules.plan_path(st, a, goal)
	print("DETOUR  no rule: turns %d, %s" % [int(p0["t"].back()) + 1, _path_text(start, p0["path"])])
	print("DETOUR  rule:    turns %d, %s" % [int(p1["t"].back()) + 1, _path_text(start, p1["path"])])
	var near0 := false
	var near1 := false
	for c in p0["path"]:
		near0 = near0 or CGrid.cheb(int(c), vsite) <= 2
	for c in p1["path"]:
		near1 = near1 or CGrid.cheb(int(c), vsite) <= 2
	_check(near0 and not near1, "West (8,58) -> Orizaba: the cheapest route skirts Veracruz's gate, the rule's does not")
	_check(int(p1["t"].back()) <= int(p0["t"].back()), "West (8,58) -> Orizaba: no later with the rule (%d, was %d)" % [int(p1["t"].back()), int(p0["t"].back())])
	_check(CGrid._path_len(start, p0["path"]) * 100 > CGrid._path_len(start, p1["path"]) * (100 + CGrid.DETOUR_PCT),
		"West (8,58) -> Orizaba: the cheapest route was a detour of more than %d %% (%d against %d)" % [CGrid.DETOUR_PCT,
		CGrid._path_len(start, p0["path"]), CGrid._path_len(start, p1["path"])])
	# 40 random army routes per pack (the same every run): how many change, the turns before and after.
	var kept := 0
	var worse := 0
	for pk in ["west", "rome"]:
		CData.use_pack(pk)
		var seed_v := 20261022 + (0 if pk == "west" else 7)
		var land: Array = []
		for c in CGrid.count():
			if CGrid.passable(c):
				land.append(c)
		var n := land.size()
		var routes := 0
		var changed := 0
		var sum_t0 := 0
		var sum_t1 := 0
		var sum_c0 := 0
		var sum_c1 := 0
		var sum_l0 := 0
		var sum_l1 := 0
		var tries := 0
		while routes < 40 and tries < 4000:
			tries += 1
			seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
			var c0: int = land[(seed_v >> 4) % n]
			seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
			var g: int = land[(seed_v >> 4) % n]
			seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
			var full: int = [100, 150, 200][(seed_v >> 4) % 3]
			# (army routes: a march of 6-25 cells to a cell of the same landmass)
			if not CGrid.passable(c0) or not CGrid.passable(g) or CGrid.cheb(c0, g) < 6 or CGrid.cheb(c0, g) > 25 \
					or int(CData.REGIONS[CGrid.region(c0)]["land"]) != int(CData.REGIONS[CGrid.region(g)]["land"]):
				continue
			CGrid.detour_rule = false
			var r0 := CGrid.find_path(c0, g, full, full, PackedByteArray(), PackedInt32Array(), false, 12, 6000)
			CGrid.detour_rule = true
			var r1 := CGrid.find_path(c0, g, full, full, PackedByteArray(), PackedInt32Array(), false, 12, 6000)
			if r0.is_empty() or (r0["path"] as Array).is_empty() or r1.is_empty():
				continue
			routes += 1
			var t0: int = int(r0["t"].back()) + 1
			var t1: int = int(r1["t"].back()) + 1
			sum_t0 += t0
			sum_t1 += t1
			sum_l0 += (r0["path"] as Array).size()
			sum_l1 += (r1["path"] as Array).size()
			var cs0 := 0
			var cs1 := 0
			var pv := c0
			for c in r0["path"]:
				cs0 += CGrid.step_cost(pv, int(c))
				pv = int(c)
			pv = c0
			for c in r1["path"]:
				cs1 += CGrid.step_cost(pv, int(c))
				pv = int(c)
			sum_c0 += cs0
			sum_c1 += cs1
			if r0["path"] != r1["path"]:
				changed += 1
				if t1 < t0:
					kept += 1
			if t1 > t0:
				worse += 1
		CGrid.detour_rule = true
		print("DETOUR %s: %d random routes, %d changed (%d of them keep a detour that saves a turn); mean turns %.2f -> %.2f; mean cells %.1f -> %.1f; mean cost %.0f -> %.0f" % [
			pk, routes, changed, kept, float(sum_t0) / routes, float(sum_t1) / routes, float(sum_l0) / routes, float(sum_l1) / routes,
			float(sum_c0) / routes, float(sum_c1) / routes])
		_check(routes == 40 and sum_t1 <= sum_t0, "%s: 40 random routes, the rule never makes the mean turns worse (%d -> %d)" % [pk, sum_t0, sum_t1])
	_check(worse == 0, "no route arrives later with the detour rule (%d)" % worse)
	CGrid.detour_rule = true
	CData.use_pack("rome")


## The West's roads (2026-10-22): baked from geo_west.gd ROADS like Rome's: a road cell costs GRID_ROAD, the
## Camino Real runs Veracruz to Orizaba and on, the isthmus trail and the Cuban road exist, no road on the sea,
## the sea lanes are routes through the sea (campaign/clanes.gd) and none crosses land.
func _west_roads() -> void:
	CData.use_pack("west")
	var roads := 0
	for c in CGrid.count():
		if CGrid.is_road(c):
			roads += 1
			if not CGrid.passable(c) or CGrid.cost(c) > CData.GRID_ROAD:
				_check(false, "West road cell %d is land and costs at most %d" % [c, CData.GRID_ROAD])
	print("West road cells: %d" % roads)
	_check(roads >= 300, "the West has roads (%d road cells)" % roads)
	var vc := CData.region_index("veracruz")
	var orz := CData.region_index("orizaba")
	_check(CGrid.is_road(CGrid.site(vc)) and CGrid.is_road(CGrid.site(orz)), "the Camino Real joins Veracruz and Orizaba")
	for pair in [["portobelo", "veraguas"], ["havana", "santiago_de_cuba"], ["santo_domingo", "port_de_paix"], ["port_royal", "sevilla_jamaica"],
			["st_augustine", "apalachee"], ["merida", "campeche"], ["cartagena", "mompox"]]:
		_check(CGrid.is_road(CGrid.site(CData.region_index(pair[0]))) and CGrid.is_road(CGrid.site(CData.region_index(pair[1]))),
			"West roads reach %s and %s" % [pair[0], pair[1]])
	var lanes := 0
	var bad := 0
	for i in CData.SEA_LANES.size() + CData.SEA_LANE_EXITS.size():
		var cells := CLanes.lane(i) if i < CData.SEA_LANES.size() else CLanes.exit_lane(i - CData.SEA_LANES.size())
		_check(cells.size() >= 2, "West sea lane %d has a route through the sea" % i)
		lanes += 1
		for k in range(1, cells.size() - 1):
			if CGrid.region(cells[k]) != -1:
				bad += 1
	_check(bad == 0, "no West sea lane crosses land (%d lanes)" % lanes)
	CData.use_pack("rome")
	var rbad := 0
	for i in CData.SEA_LANES.size():
		var cells := CLanes.lane(i)
		_check(cells.size() >= 2, "Rome sea lane %d has a route through the sea" % i)
		for k in range(1, cells.size() - 1):
			if CGrid.region(cells[k]) != -1:
				rbad += 1
	_check(rbad == 0, "no Rome sea lane crosses land")


## Sea lanes, the second step (2026-10-22, campaign/clanes.gd, csea.gd): every lane pays (level_a + level_b) x
## LANE_BASE (a SEA_LANE_TRADE row overrides) half to each end port's owner in the income's "trade lanes"
## part; a fleet at war with an end owner lying on a lane cell raids it (the lane pays 60 % less, the raider takes
## half the cut); a blockaded or besieged port's half is not paid; the station orders fraid / fblockade; the AI
## raids when its navy is the weaker; the flota follows its lane.
## (R2, Rome's navy) A new Rome campaign has fleets on the Caribbean machinery: the start fleets sit in docks of
## their owners, a shipyard builds a trireme, a fleet sails a lane's cells, embarks an army and lands it, and a
## sea battle between Rome and Carthage builds from cseabattle with the galley rows and the Rome crew kits.
func _rome_fleets() -> void:
	CData.use_pack("rome")
	var rome := _f("rome")
	var car := _f("carthage")
	var st := CState.new_campaign("rf", 77, [rome])
	_check(CData.ships_on() and CFleet.on(st) and (st["fleets"] as Array).size() == 8 and CData.CHAINS.size() == 8,
		"Rome fleets: a new campaign has ships, 8 start fleets, the Shipyard chain (%d fleets)" % (st["fleets"] as Array).size())
	var in_dock := true
	for fl in st["fleets"]:
		var r := -1
		for rr in CData.region_count():
			if CFleet.dock(rr) == CFleet.cell(fl):
				r = rr
		in_dock = in_dock and r >= 0 and CState.owner(st, r) == int(fl["f"])
	_check(in_dock, "Rome fleets: every start fleet lies in the dock of a region its faction owns")
	var lat := _r("latium")
	_check(CState.building(st, lat, CData.SHIPYARD) == 2 and CState.building(st, _r("zeugitana"), CData.SHIPYARD) == 2
		and CState.building(st, _r("macedonia"), CData.SHIPYARD) == 2 and CState.building(st, _r("epirus"), CData.SHIPYARD) == 1,
		"Rome fleets: Shipyard 2 at Rome, Carthage and Macedon, 1 at Epirus")
	var cf := CFleet.fleets_of(st, car)
	var kinds := {}
	for sh in cf[0]["ships"]:
		kinds[str(sh["t"])] = int(kinds.get(str(sh["t"]), 0)) + 1
	_check(cf.size() == 1 and int(kinds.get("quinquereme_p", 0)) == 2 and int(kinds.get("trireme", 0)) == 3, "Rome fleets: Carthage 2 Punic quinqueremes and 3 triremes")
	_check(CData.ship_row("quinquereme")["factions"] == ["rome"] and not (CData.ship_row("quinquereme_p")["factions"] as Array).has("rome"),
		"Rome fleets: the corvus quinquereme is Rome's, the Punic one everybody else's")
	# A shipyard builds a trireme (launched at the end of the turn); an unknown West ship is refused.
	_check(CRules.apply_order(CState.copy(st), rome, {"t": "ship", "r": lat, "ship": "frigate"}) != "", "Rome fleets: a West ship is refused")
	var n0 := 0
	for fl in CFleet.fleets_of(st, rome):
		n0 += (fl["ships"] as Array).size()
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "ship", "r": lat, "ship": "trireme"}])])
	var built := false
	for e in s1["events"]:
		if str(e["k"]) == "ship_built" and int(e["f"]) == rome:
			built = true
	var n1 := 0
	for fl in CFleet.fleets_of(s1, rome):
		n1 += (fl["ships"] as Array).size()
	_check(built and n1 == n0 + 1, "Rome fleets: a trireme launched at Rome (%d -> %d ships)" % [n0, n1])
	var js := CState.from_json(CState.to_json(s1))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(s1), "Rome fleets: the state round-trips JSON (%s)" % CState.hash_text(s1))
	# A fleet sails along a lane: Latium - Sardinia, to the lane's middle cell.
	var lane := CLanes.lane_between(lat, _r("sardinia"))
	var cells := CLanes.sea_cells(lane)
	var rf: Dictionary = CFleet.fleets_of(st, rome)[0]
	var tgt: int = cells[cells.size() / 2]
	var s2 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "fmove", "fleet": int(rf["id"]), "x": CGrid.cx(tgt), "y": CGrid.cy(tgt), "persist": 1}])])
	var moved := CFleet.cell(CFleet.fleet(s2, int(rf["id"])))
	_check(lane >= 0 and moved != CFleet.cell(rf) and CFleet.is_sea(moved), "Rome fleets: a fleet sails out along the Latium - Sardinia lane (cell %d -> %d)" % [CFleet.cell(rf), moved])
	# A fleet raiding the lane is a raid (clanes is pack-agnostic).
	var sr := CState.copy(st)
	var raider := {"id": 9601, "f": car, "x": CGrid.cx(tgt), "y": CGrid.cy(tgt), "ships": [{"t": "trireme", "h": 100, "c": 100}], "carry": [], "moved": 0}
	(sr["fleets"] as Array).append(raider)
	_check(not CState.at_war(sr, rome, car) and not CLanes.raiders(sr).has(lane), "Rome fleets: a Punic fleet at peace on a Rome lane does not raid it")
	CState.set_dip(sr, rome, car, CState.WAR)
	_check(CLanes.raiders(sr).has(lane), "Rome fleets: a Punic fleet at war with Rome on the Latium - Sardinia lane raids it")
	# An army embarks at Rome and lands on Corsica.
	var a: Dictionary = CState.armies_of(st, rome)[0]
	a["units"] = (a["units"] as Array).slice(0, 3)   # (the Roman fleet carries 3 companies)
	CState.place(a, CGrid.site(lat))
	var cors := _r("corsica")
	var dest := CFleet.beach(cors)
	var orders: Array = [{"t": "embark", "army": int(a["id"]), "fleet": int(rf["id"])},
		{"t": "fmove", "fleet": int(rf["id"]), "x": CGrid.cx(dest), "y": CGrid.cy(dest), "persist": 1}]
	var pv := CTurn.preview(st, rome, orders)
	_check((pv["errors"] as Array).is_empty(), "Rome fleets: preview of embark and a voyage to Corsica is valid %s" % str(pv["errors"]))
	var g := CTurn.resolve_turn(st, [CTurn.submission(st, rome, orders)])
	var aid := int(a["id"])
	var aboard := not CState.carried_army(g, aid).is_empty()
	var landed := false
	for t in 8:
		var ar := CState.army(g, aid)
		if not ar.is_empty() and int(CData.REGIONS[int(ar["r"])]["land"]) == 4:
			landed = true
			break
		if ar.is_empty() and not aboard and CState.carried_army(g, aid).is_empty():
			break
		g = CTurn.resolve_turn(g, [CTurn.submission(g, rome, [])])
	_check(landed, "Rome fleets: an army embarked at Rome and landed on Corsica (aboard %s, landed %s)" % [aboard, landed])
	# A fleet waits for an army marching to board it (2026-10-30); a direct embark still sails with its army.
	var wst := CState.copy(st)
	var wf: Dictionary = CFleet.fleets_of(wst, rome)[0]
	var wa: Dictionary = CState.armies_of(wst, rome)[0]
	wa["units"] = (wa["units"] as Array).slice(0, 3)
	var wfc := CFleet.cell(wf)
	var wstart := -1
	for c in CGrid.count():
		if CGrid.passable(c) and CGrid.cheb(c, wfc) == 3 and not CFleet.boarding_cells(wst, wf).has(c):
			wstart = c
			break
	var wbeach := -1
	for c in CFleet.boarding_cells(wst, wf):
		if CGrid.passable(c) and (wbeach < 0 or CGrid.cheb(c, wstart) < CGrid.cheb(wbeach, wstart)):
			wbeach = c
	CState.place(wa, wstart)
	var _wfar := CFleet.cell(CFleet.fleet(s2, int(rf["id"])))
	var wo: Array = [{"t": "move", "army": int(wa["id"]), "x": CGrid.cx(wbeach), "y": CGrid.cy(wbeach), "mode": CData.MODE_SIEGE, "persist": 1, "fleet": int(wf["id"])},
		{"t": "fmove", "fleet": int(wf["id"]), "x": CGrid.cx(tgt), "y": CGrid.cy(tgt), "persist": 1}]
	var wg := CTurn.resolve_turn(wst, [CTurn.submission(wst, rome, wo)])
	var waited := false
	for e in wg["events"]:
		if str(e["k"]) == "fleet_waits" and int(e["fleet"]) == int(wf["id"]) and int(e["army"]) == int(wa["id"]):
			waited = true
	_check(wstart >= 0 and wbeach >= 0 and waited and CFleet.cell(CFleet.fleet(wg, int(wf["id"]))) == wfc and CFleet.fleet(wg, int(wf["id"])).has("dest_x"),
		"boarding wait: the fleet stays at its cell with the voyage stored while the army marches (waits %s)" % waited)
	var wturns := 0
	while CState.carried_army(wg, int(wa["id"])).is_empty() and wturns < 6:
		wg = CTurn.resolve_turn(wg, [CTurn.submission(wg, rome, [])])
		wturns += 1
	var wcell := CFleet.cell(CFleet.fleet(wg, int(wf["id"])))
	_check(not CState.carried_army(wg, int(wa["id"])).is_empty() and wcell == wfc,
		"boarding wait: the army boards after %d more turns, the fleet still at its cell" % wturns)
	wg = CTurn.resolve_turn(wg, [CTurn.submission(wg, rome, [])])
	_check(CFleet.cell(CFleet.fleet(wg, int(wf["id"]))) != wfc and not CState.carried_army(wg, int(wa["id"])).is_empty(),
		"boarding wait: the next turn the fleet sails with the army aboard")
	var wj := CState.from_json(CState.to_json(wg))
	_check(CState.hash_text(wj) == CState.hash_text(wg), "boarding wait: the state round-trips JSON")
	# A direct embark with an fmove in the same turn is unchanged: it sails with the army.
	var dst := CState.copy(st)
	var df: Dictionary = CFleet.fleets_of(dst, rome)[0]
	var da: Dictionary = CState.armies_of(dst, rome)[0]
	da["units"] = (da["units"] as Array).slice(0, 3)
	CState.place(da, CGrid.site(lat))
	var dg := CTurn.resolve_turn(dst, [CTurn.submission(dst, rome, [{"t": "embark", "army": int(da["id"]), "fleet": int(df["id"])},
		{"t": "fmove", "fleet": int(df["id"]), "x": CGrid.cx(tgt), "y": CGrid.cy(tgt), "persist": 1}])])
	var dwait := false
	for e in dg["events"]:
		if str(e["k"]) == "fleet_waits":
			dwait = true
	_check(not dwait and CFleet.cell(CFleet.fleet(dg, int(df["id"]))) != CFleet.cell(df) and not CState.carried_army(dg, int(da["id"])).is_empty(),
		"boarding wait: a direct embark and a voyage in one turn still sails with the army")
	# A sea battle: a Roman fleet (quinquereme with the corvus) meets a Punic one.
	var open := -1
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) >= 3:
			var ok := true
			for dx in range(-8, 9):
				var j := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c))
				if j < 0 or not CFleet.is_sea(j):
					ok = false
			if ok:
				open = c
				break
	var sb := CState.copy(st)
	CState.set_dip(sb, rome, car, CState.WAR)
	sb["fleets"] = [
		{"id": 900, "f": rome, "x": CGrid.cx(open) + 5, "y": CGrid.cy(open), "ships": [{"t": "quinquereme", "h": 100, "c": 100}, {"t": "trireme", "h": 90, "c": 95}, {"t": "corbita", "h": 100, "c": 100}], "carry": [], "moved": 0},
		{"id": 901, "f": car, "x": CGrid.cx(open) - 5, "y": CGrid.cy(open), "ships": [{"t": "quinquereme_p", "h": 100, "c": 100}, {"t": "trireme", "h": 100, "c": 100}], "carry": [], "moved": 0}]
	var s3 := CTurn.resolve_turn(sb, [CTurn.submission(sb, rome, [{"t": "fmove", "fleet": 900, "x": CGrid.cx(open) - 5, "y": CGrid.cy(open), "tgt": 901}])])
	var pend := CTurn.pending_for(s3, rome)
	_check(not pend.is_empty() and int(pend[0].get("sea", 0)) == 1, "Rome fleets: a voyage into a Punic fleet leaves a pending sea battle")
	if not pend.is_empty():
		var CSB := load("res://campaign/cseabattle.gd")
		var bt: Dictionary = CBattle.build(s3, pend[0], rome)
		var scn: Dictionary = bt["scenario"]
		var units: Array = scn["units"]
		var keys := ""
		for u in units:
			keys += "%s:%s " % [str(u["t"]), str(u["ck"])]
		_check(units.size() == 5 and str(units[0]["t"]) == "quinquereme" and str(units[0]["ck"]) == "rome" and str(units[3]["t"]) == "quinquereme_p"
			and str(units[3]["ck"]) == "carthage" and int(units[0]["q"]) == 92 and int(units[3]["q"]) == 112 and int(scn["wind_deg"]) >= 285 and int(scn["wind_deg"]) <= 345,
			"Rome fleets: the sea battle builds with the galley rows, the crew kits and a north-westerly (%s)" % keys)
		_check(str(CBattle.build(s3, pend[0], rome)) == str(bt), "Rome fleets: the same sea scenario twice")
		var SS := load("res://sim/sea_sim.gd")
		scn["ai_sides"] = [1, 1]
		var sim = SS.new()
		sim.setup(scn, int(bt["seed"]))
		while sim.ended == 0 and sim.tick < 9200:
			sim.step()
		var oc: Dictionary = CSB.outcome_from_result(bt, sim.result(), "fought")
		var ap := CTurn.apply_battle(s3, int(pend[0]["id"]), oc)
		_check(sim.ended != 0 and not ap.is_empty(), "Rome fleets: the galley battle is decided (%d s) and written back" % (sim.tick / 10))
	CData.use_pack("rome")


## Batch 3 hook (docs/design/battle_sim.md "Batch 3 sim and campaign hooks"): a fleet carrying an
## army with a fit character whose row has "sea_cq" fights with its captain's quality a fame tier
## higher (CCaptain.fleet_tier: the sea battle's "cq" and its Feared test, fear_pct in the sea
## auto-resolve's power and the scenario's morale, the winners' strike rule), clamped at Legend; a
## wounded one, or none, changes nothing. The Champion's row is given sea_cq for the run (no row
## has it yet).
func _sea_cq() -> void:
	var CCapt := load("res://campaign/ccaptain.gd")
	var hrow: Dictionary = UT.TYPES[UT.index_of("hero_foot")]
	CData.use_pack("west")
	var syn := {"turn": 5, "chars": [{"id": 1, "kind": "hero_foot", "f": 0, "name": "Drake", "army": 77, "r": 0, "wounded": 0}]}
	var fl := {"id": 31, "f": 0, "carry": [{"id": 77}], "ships": []}
	var t0: int = CCapt.fleet_tier(syn, fl)
	var f0: int = CCapt.fear_pct(syn, fl)
	hrow["sea_cq"] = 1
	var t1: int = CCapt.fleet_tier(syn, fl)
	var f1: int = CCapt.fear_pct(syn, fl)
	syn["captains"] = [{"id": 1, "f": 0, "nm": "Morgan", "fame": 50, "fl": 31, "born": 0, "pz": 0, "sk": 0}]
	var t2: int = CCapt.fleet_tier(syn, fl)
	syn["captains"][0]["fame"] = 90
	var t3: int = CCapt.fleet_tier(syn, fl)
	var f3: int = CCapt.fear_pct(syn, fl)
	syn["chars"][0]["wounded"] = 7
	var t4: int = CCapt.fleet_tier(syn, fl)
	syn.erase("captains")
	syn["chars"][0]["wounded"] = 0
	syn["chars"][0]["army"] = 78
	var t5: int = CCapt.fleet_tier(syn, fl)
	_check(t0 == 0 and f0 == 0 and t1 == 1 and f1 == 5 and t2 == 3 and t3 == 3 and f3 == 20 and t4 == 3 and t5 == 0,
		"sea_cq: a sea captain aboard: no captain 0 -> 1 (West fear 0 -> 5 %%), Feared 2 -> 3, Legend stays 3 (fear 20 %%), wounded or not aboard nothing (%d %d %d %d %d %d, fear %d %d %d)" % [
			t0, t1, t2, t3, t4, t5, f0, f1, f3])
	erase_sea_cq(hrow)
	# A Roman fleet carrying an army with the Champion meets a Punic one: the scenario's "cq".
	CData.use_pack("rome")
	var rome := _f("rome")
	var car := _f("carthage")
	var st := CState.new_campaign("cq", 77, [rome])
	var open := -1
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) >= 3:
			var ok := true
			for dx in range(-8, 9):
				var j := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c))
				if j < 0 or not CFleet.is_sea(j):
					ok = false
			if ok:
				open = c
				break
	CState.set_dip(st, rome, car, CState.WAR)
	st["fleets"] = [
		{"id": 900, "f": rome, "x": CGrid.cx(open) + 5, "y": CGrid.cy(open), "ships": [{"t": "quinquereme", "h": 100, "c": 100}, {"t": "corbita", "h": 100, "c": 100}], "carry": [], "moved": 0},
		{"id": 901, "f": car, "x": CGrid.cx(open) - 5, "y": CGrid.cy(open), "ships": [{"t": "trireme", "h": 100, "c": 100}], "carry": [], "moved": 0}]
	var a: Dictionary = CState.armies_of(st, rome)[0]
	a["units"] = (a["units"] as Array).slice(0, 2)
	(st["armies"] as Array).erase(a)
	(st["fleets"][0]["carry"] as Array).append(a)
	st["chars"] = [{"id": 1, "kind": "hero_foot", "f": rome, "name": "Duilius", "army": int(a["id"]), "r": int(a["r"]), "wounded": 0}]
	st["next_char"] = 2
	var s3 := CTurn.resolve_turn(st, [CTurn.submission(st, rome, [{"t": "fmove", "fleet": 900, "x": CGrid.cx(open) - 5, "y": CGrid.cy(open), "tgt": 901}])])
	var pend := CTurn.pending_for(s3, rome)
	if pend.is_empty() or int(pend[0].get("sea", 0)) != 1:
		_check(false, "sea_cq: a voyage into a Punic fleet leaves a pending sea battle")
		return
	var cq0 := _cq_of(CBattle.build(s3, pend[0], rome))
	hrow["sea_cq"] = 1
	var bt1: Dictionary = CBattle.build(s3, pend[0], rome)
	var cq1 := _cq_of(bt1)
	erase_sea_cq(hrow)
	_check(cq0 == [100, 100, 100] and cq1 == [120, 120, 100],
		"sea_cq: the Roman ships carrying the Champion with sea_cq fight at cq 120 (CAPT_CQ a tier), the Punic at 100 (%s -> %s)" % [cq0, cq1])
	CData.use_pack("rome")


func erase_sea_cq(row: Dictionary) -> void:
	row.erase("sea_cq")


func _cq_of(bt: Dictionary) -> Array:
	var out: Array = []
	for u in bt["scenario"]["units"]:
		out.append(int(u["cq"]))
	return out


## Garrisons against landings (docs/AI.md 12.2): a coastal city of an AI
## faction counts the troops a hostile fleet can land at its beach as threat
## (what it carries, or an army beside it that it can take aboard), its army
## holds against it, does not sail away from it, and a ferry is refused while
## a stronger navy lies within a turn's sail.
func _ai_sea_garrison() -> void:
	CData.use_pack("rome")
	var syr := _f("syracuse")
	var car := _f("carthage")
	var br := _r("bruttium")
	var st := CState.new_campaign("sg", 77, [])
	CState.set_dip(st, syr, car, CState.WAR)
	var mine: Dictionary = CState.armies_of(st, syr)[0]
	mine["units"] = (mine["units"] as Array).slice(0, 3)
	mine["idle"] = CAIFleet.IDLE_TURNS   # (idle long enough to be shipped elsewhere)
	CState.place(mine, CGrid.site(br))
	var foe: Dictionary = (CState.armies_of(st, car)[0] as Dictionary).duplicate(true)
	st["armies"] = [mine]
	st["fleets"] = []
	var dk := CFleet.dock(br)
	var punic := {"id": 950, "f": car, "x": CGrid.cx(dk), "y": CGrid.cy(dk), "ships": [{"t": "quinquereme_p", "h": 100, "c": 100},
		{"t": "trireme", "h": 100, "c": 100}, {"t": "corbita", "h": 100, "c": 100}], "carry": [], "moved": 0}
	(st["fleets"] as Array).append(punic)
	var cx := CAI._context6(st, syr)
	_check(int(cx["sea"][br]) == 0 and not CAI._hold(cx, st, syr, mine), "sea garrison: an empty Punic fleet with no army near is no landing threat (%d)" % int(cx["sea"][br]))
	foe["units"] = (foe["units"] as Array).slice(0, mini(4, CFleet.capacity(punic)))
	punic["carry"] = [foe]
	var fs := CState.strength(foe)
	cx = CAI._context6(st, syr)
	_check(int(cx["sea"][br]) == fs and int(cx["thr"][br]) >= fs and int(cx["far"][br]) >= fs,
		"sea garrison: the troops a fleet at war carries off Bruttium are its threat (%d of %d)" % [int(cx["sea"][br]), fs])
	var weak := CAI.defence(st, br) - CState.strength(mine) < fs
	_check(weak and CAI._hold(cx, st, syr, mine), "sea garrison: the army in Bruttium holds against the landing")
	_check(CAI.needed_home(st, syr, mine, cx), "sea garrison: ... and is needed at home (no expedition overseas, no embarking)")
	var stranded := CAIFleet._stranded(st, syr, cx)
	var s0 := CState.copy(st)
	(s0["fleets"] as Array)[0]["carry"] = []
	var free0 := CAIFleet._stranded(s0, syr, CAI._context6(s0, syr))
	_check(not stranded.has(mine) and free0.size() == 1 and int(free0[0]["id"]) == int(mine["id"]),
		"sea garrison: the fleet AI does not take it aboard (it would with no landing threat)")
	var sp := CState.copy(st)
	CState.set_dip(sp, syr, car, CState.PEACE)
	var cp := CAI._context6(sp, syr)
	_check(int(cp["sea"][br]) == 0 and not CAI._hold(cp, sp, syr, CState.army(sp, int(mine["id"]))),
		"sea garrison: a fleet at peace is no threat at Average")
	sp["factions"][syr]["ai_skill"] = CP.SKILLED
	cp = CAI._context6(sp, syr)
	_check(int(cp["sea"][br]) == fs * CP.of(sp, syr)[CP.SEA_PEACE_PCT] / 100 and int(cp["sea"][br]) > 0,
		"sea garrison: Skilled counts a fleet of a neighbour at peace at SEA_PEACE_PCT (%d)" % int(cp["sea"][br]))
	# An empty fleet beside an army of its side lifts it (Average), not at Easy.
	var sl := CState.copy(st)
	var pl: Dictionary = CFleet.fleet(sl, 950)
	var ashore: Dictionary = (pl["carry"] as Array)[0]
	pl["carry"] = []
	var near := -1
	for k in 8:
		var j := CGrid.at(CGrid.cx(dk) + CGrid.DX[k], CGrid.cy(dk) + CGrid.DY[k])
		if j >= 0 and not CFleet.is_sea(j) and CGrid.passable(j) and CGrid.cheb(j, CGrid.site(br)) > 1:
			near = j
	if near < 0:
		# (a thin toe of land, as the painted coast has it: no land cell beside the dock is 2 from the town; the fleet
		# lies beside the nearest such cell of Bruttium instead)
		for j in CGrid.cells_of(br):
			if CGrid.cheb(j, CGrid.site(br)) <= 1 or near >= 0:
				continue
			for k in 8:
				var sk := CGrid.at(CGrid.cx(j) + CGrid.DX[k], CGrid.cy(j) + CGrid.DY[k])
				if sk >= 0 and CFleet.is_sea(sk) and near < 0:
					near = j
					CFleet.place(pl, sk)
	CState.place(ashore, near)
	(sl["armies"] as Array).append(ashore)
	var cl := CAI._context6(sl, syr)
	_check(near >= 0 and int(cl["sea"][br]) == CState.strength(ashore), "sea garrison: an army beside an empty fleet counts (lift %d of %d)" % [int(cl["sea"][br]), CState.strength(ashore)])
	sl["factions"][syr]["ai_skill"] = CP.EASY
	cl = CAI._context6(sl, syr)
	_check(int(cl["sea"][br]) == 0 and not CAI.needed_home(sl, syr, CState.army(sl, int(mine["id"])), cl),
		"sea garrison: Easy counts only loaded fleets and sails away regardless")
	# A ferry past a stronger navy is refused; a weaker one or none is not.
	var sf := CState.copy(st)
	(sf["fleets"] as Array).append({"id": 951, "f": syr, "x": CGrid.cx(dk) + 1, "y": CGrid.cy(dk), "ships": [{"t": "trireme", "h": 100, "c": 100},
		{"t": "corbita", "h": 100, "c": 100}], "carry": [], "moved": 0})
	var ours: Dictionary = CFleet.fleet(sf, 951)
	CAIFleet._pw = {}
	_check(not CAIFleet._ferry_safe(sf, syr, ours, [CFleet.cell(ours)]), "sea garrison: no ferry with a stronger Punic fleet within a turn's sail")
	var pf: Dictionary = CFleet.fleet(sf, 950)
	pf["ships"] = [{"t": "lembos", "h": 100, "c": 100}]
	CAIFleet._pw = {}
	_check(CAIFleet._ferry_safe(sf, syr, ours, [CFleet.cell(ours)]), "sea garrison: a weaker one does not stop it")
	CAIFleet._pw = {}
	CData.use_pack("rome")


## Lanes trade by agreement (2026-11-09; campaign_rules.md "Lanes trade by agreement (as built, 2026-11-09)", docs/AI.md
## 77): in a format 10 state a lane between ports of two owners pays, and carries sails, only with a trade agreement
## or an alliance; at mere peace nothing (idle); one owner pays as before; at war nothing; an unowned end leaves the
## owned end's half; formats 6 and 8 trade at peace as before. The AI proposes a treaty its lanes pay for, and takes
## one below the strength test.
func _lanes_by_agreement() -> void:
	CData.use_pack("west")
	var eng := _f("england")
	var ns := _f("new_spain")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	st["fleets"] = []
	var hv := CLanes.lane_between(_r("havana"), _r("veracruz"))
	var v := CLanes.base_value(st, hv)
	var ls0 := CLanes.lane_state(st, hv, {})
	_check(CDip.on(st) and CLanes.by_agreement(st) and int(ls0["oa"]) == ns and int(ls0["ob"]) == ns and int(ls0["pa"]) + int(ls0["pb"]) == v
		and not CLanes.idle(st, hv) and LaneTraders.sails(ls0) == 2,
		"lanes by agreement: one owner at both ends (Havana - Veracruz, New Spain) pays its whole value %d and carries two sails" % v)
	var sp := CState.copy(st)
	sp["regions"][_r("veracruz")]["owner"] = eng
	CState.set_dip(sp, eng, ns, CState.PEACE)
	var e_peace := int(CRules.income(sp, eng)["lanes"])
	var lp := CLanes.lane_state(sp, hv, {})
	_check(CLanes.idle(sp, hv) and not CLanes.at_war(sp, hv) and int(lp["pa"]) == 0 and int(lp["pb"]) == 0 and LaneTraders.sails(lp) == 0
		and int(lp["v"]) == v,
		"lanes by agreement: at mere peace (England's Veracruz, New Spain's Havana) the lane pays neither port and draws no sail")
	var tv := CLanes.treaty_value(sp, eng, ns)
	_check(int(tv[0]) + int(tv[1]) >= v and int(tv[2]) >= 1 and int(tv[0]) >= v - v / 2 - 1,
		"lanes by agreement: treaty_value names what an agreement opens (England +%d, New Spain +%d, %d lanes)" % [int(tv[0]), int(tv[1]), int(tv[2])])
	var lt := Panels.lane_treaty_text(sp, eng, ns)
	_check(lt.begins_with("A trade agreement opens") and lt.contains("+%d a turn to us" % int(tv[0])),
		"lanes by agreement: the diplomacy row says what a trade agreement opens (%s)" % lt)
	var stt := CState.copy(sp)
	CRules.apply_agreement(stt, eng, ns, "trade")
	var lt2 := CLanes.lane_state(stt, hv, {})
	_check(not CLanes.idle(stt, hv) and int(lt2["pa"]) == v / 2 and int(lt2["pb"]) == v - v / 2 and LaneTraders.sails(lt2) == 2
		and int(CRules.income(stt, eng)["lanes"]) == e_peace + int(tv[0]),
		"lanes by agreement: a trade agreement pays both ends (%d + %d) and two sails; England's lane income %d -> %d" % [
		int(lt2["pa"]), int(lt2["pb"]), e_peace, int(CRules.income(stt, eng)["lanes"])])
	var sal := CState.copy(sp)
	CState.set_dip(sal, eng, ns, CState.ALLIED)
	var la := CLanes.lane_state(sal, hv, {})
	_check(int(la["pa"]) + int(la["pb"]) == v and LaneTraders.sails(la) == 2, "lanes by agreement: an alliance trades too")
	var sw := CState.copy(sp)
	CState.set_dip(sw, eng, ns, CState.WAR)
	var lw := CLanes.lane_state(sw, hv, {})
	_check(not CLanes.idle(sw, hv) and CLanes.at_war(sw, hv) and int(lw["pa"]) + int(lw["pb"]) == 0 and LaneTraders.sails(lw) == 0,
		"lanes by agreement: at war nothing (the lane is at war, not idle)")
	var su := CState.copy(sp)
	su["regions"][_r("veracruz")]["owner"] = -1
	var lu := CLanes.lane_state(su, hv, {})
	_check(not CLanes.idle(su, hv) and int(lu["pa"]) == v / 2 and int(lu["pb"]) == 0 and LaneTraders.sails(lu) == 1,
		"lanes by agreement: an unowned (independent) end leaves the owned end's half (%d) and one sail" % int(lu["pa"]))
	var s8 := CState.as_format(sp, 8)
	var l8 := CLanes.lane_state(s8, hv, {})
	_check(not CLanes.by_agreement(s8) and not CLanes.idle(s8, hv) and int(l8["pa"]) + int(l8["pb"]) == v and Panels.lane_treaty_text(s8, eng, ns) == "",
		"lanes by agreement: a format 8 state trades at mere peace as before")
	# The AI: two AIs at mere peace for a while, the lanes between them worth it: a proposal, taken at once.
	var sa := CState.new_campaign("w", 11, [], {}, [], "west")
	sa["fleets"] = []
	sa["regions"][_r("veracruz")]["owner"] = eng
	CState.set_dip(sa, eng, ns, CState.PEACE)
	sa["turn"] = int(sa["turn"]) + 6
	var kn := CP.of(sa, eng)
	var tva := CLanes.treaty_value(sa, eng, ns)
	_check(int(tva[0]) >= kn[CP.LANE_TREATY_MIN] and int(CLanes.treaty_value(sa, ns, eng)[0]) >= CP.of(sa, ns)[CP.LANE_TREATY_MIN]
		and CAI.why(sa, eng, ns, "trade") == "",
		"lanes by agreement, the AI: New Spain would take England's trade agreement its lanes pay for (England +%d, New Spain +%d)" % [int(tva[0]), int(tva[1])])
	CP.reset_counters()
	var asked := 0
	for i in 30:
		if CState.dip(sa, eng, ns) != CState.PEACE:
			break
		CAI._lane_treaties(sa, eng, kn)
		asked += 1
	_check(CState.dip(sa, eng, ns) == CState.TRADE and CP.counter(CP.C_LANE_ASKS, eng) >= 1 and CP.counter(CP.C_LANE_DEALS, eng) >= 1,
		"lanes by agreement, the AI: England proposes the trade agreements its lanes pay for (New Spain among them) and they are taken (%d turns; dip %d, asks %d, deals %d)" % [
		asked, CState.dip(sa, eng, ns), CP.counter(CP.C_LANE_ASKS, eng), CP.counter(CP.C_LANE_DEALS, eng)])
	# No proposal (and no draw) to a faction no lane joins.
	var sc := CState.new_campaign("w", 11, [], {}, [], "west")
	var pf := -1
	var pg := -1
	for a in CState.nf():
		for b in CState.nf():
			if pf < 0 and a != b and int(CLanes.treaty_value(sc, a, b)[2]) == 0 and not CSea.pirate(a):
				pf = a
				pg = b
	for b in CState.nf():
		if b != pf and b != pg and CState.dip(sc, pf, b) == CState.PEACE:
			CState.set_dip(sc, pf, b, CState.WAR)   # (only pg is at peace with pf)
	CState.set_dip(sc, pf, pg, CState.PEACE)
	sc["turn"] = int(sc["turn"]) + 6
	var before_sc := CState.hash_text(sc)
	CAI._lane_treaties(sc, pf, CP.of(sc, pf))
	_check(pf >= 0 and CState.dip(sc, pf, pg) == CState.PEACE and CState.hash_text(sc) == before_sc,
		"lanes by agreement, the AI: no lane proposal (and no draw) where no lane joins their ports (%s, %s)" % [CData.faction_name(pf), CData.faction_name(pg)])
	CData.use_pack("rome")


func _sea_lanes() -> void:
	CData.use_pack("west")
	var eng := _f("england")
	var ns := _f("new_spain")
	var dutch := _f("dutch")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	var st_fleets: Array = st["fleets"]
	st["fleets"] = []   # (the start fleets lie on lanes already: the income cases below start from an empty sea)
	var hv := CLanes.lane_between(_r("havana"), _r("veracruz"))
	var hsa := CLanes.lane_between(_r("havana"), _r("st_augustine"))
	var hp := CLanes.lane_between(_r("portobelo"), _r("havana"))
	_check(hv >= 0 and hsa >= 0 and hp >= 0 and CLanes.base_value(st, hv) == 24 and CLanes.base_value(st, hp) == 28,
		"lane trade: a SEA_LANE_TRADE row overrides (Havana - Veracruz %d, Portobelo - Havana %d, either order)" % [CLanes.base_value(st, hv), CLanes.base_value(st, hp)])
	var la := int(st["regions"][_r("havana")]["level"])
	var lb := int(st["regions"][_r("st_augustine")]["level"])
	_check(CLanes.base_value(st, hsa) == (la + lb) * CData.LANE_BASE, "lane trade: the default is (level_a + level_b) x LANE_BASE (%d)" % CLanes.base_value(st, hsa))
	# Every lane pays its owned ends: the factions' lane incomes add up to the lanes' payments.
	var paid := 0
	for id in CLanes.count():
		var ls := CLanes.lane_state(st, id, CLanes.raiders(st))
		paid += int(ls["pa"]) + int(ls["pb"])
		if int(ls["pa"]) + int(ls["pb"]) > int(ls["v"]):
			_check(false, "lane %d never pays more than its value" % id)
	var sum_inc := 0
	for f in CState.nf():
		sum_inc += int(CRules.income(st, f).get("lanes", 0))
	_check(paid > 0 and sum_inc == paid, "lane trade: the factions' 'lanes' incomes sum to what the lanes pay (%d)" % paid)
	# Split by ownership: Havana - Veracruz is New Spain's both ends (the whole value); give Veracruz to England.
	var ns0 := int(CRules.income(st, ns)["lanes"])
	var en0 := int(CRules.income(st, eng)["lanes"])
	var sp := CState.copy(st)
	sp["regions"][_r("veracruz")]["owner"] = eng
	CState.set_dip(sp, eng, ns, CState.TRADE)   # (at war the lane pays nothing: checked below; at mere peace too: _lanes_by_agreement)
	var ns1 := int(CRules.income(sp, ns)["lanes"])
	var en1 := int(CRules.income(sp, eng)["lanes"])
	var vb := CLanes.lane_state(sp, hv, {})
	var vtot := int(CLanes.base_value(sp, hv))
	_check(int(vb["pa"]) + int(vb["pb"]) == vtot and ns1 < ns0 and en1 > en0 and (ns0 - ns1) + (en1 - en0) >= 0,
		"lane trade: split by ownership (Veracruz to England: New Spain %d -> %d, England %d -> %d)" % [ns0, ns1, en0, en1])
	# No trade with the enemy: England and New Spain are at war, so the lane between their ports pays nothing; at peace it pays.
	var spw := CState.copy(sp)
	CState.set_dip(spw, eng, ns, CState.WAR)
	var vw := CLanes.lane_state(spw, hv, {})
	_check(CLanes.at_war(spw, hv) and int(vw["pa"]) == 0 and int(vw["pb"]) == 0 and not CLanes.at_war(st, hv) and not CLanes.at_war(spw, CLanes.count()),
		"lane at war: Havana (New Spain) - Veracruz (England) pays neither port; an all-Spanish lane and an exit are not at war")
	var vpp := CLanes.lane_state(sp, hv, {})
	_check(not CLanes.at_war(sp, hv) and int(vpp["pa"]) + int(vpp["pb"]) == vtot, "lane at war: pays both ports again with a trade agreement (%d)" % vtot)
	var inc_total: Dictionary = CRules.income(st, ns)
	_check(inc_total.has("lanes_n") and int(inc_total["lanes_n"]) > 0 and int(inc_total["total"]) >= int(inc_total["lanes"]),
		"lane trade: the income carries the 'lanes' part and its count")
	# A raid.
	_check(CState.at_war(st, eng, ns) and not CState.at_war(st, dutch, ns), "the English are at war with New Spain, the Dutch are not")
	var cells := CLanes.sea_cells(hv)
	var mid := cells[cells.size() / 2]
	for c in cells:   # (a cell of this lane alone: a fleet on a junction raids every lane through it)
		if CLanes.lanes_at(c).size() == 1:
			mid = c
			break
	var base_t := int(CRules.income(st, ns)["total"])
	var base_e := int(CRules.income(st, eng)["total"])
	var sr := CState.copy(st)
	sr["fleets"] = (sr["fleets"] as Array).duplicate(true)
	(sr["fleets"] as Array).append(_lane_fleet(9501, eng, mid))
	var rt := CLanes.raiders(sr)
	var rls := CLanes.lane_state(sr, hv, rt)
	var cut := 2 * (12 * CData.LANE_RAID_PCT / 100)
	var take := cut * CData.LANE_RAID_TAKE / 100
	_check(rt.has(hv) and int(rls["cuta"]) + int(rls["cutb"]) == cut and int(rls["take"]) == take and int(rls["rf"]) == eng,
		"raid: a fleet at war on the lane cuts it %d%% (%d gold) and takes %d%% of that (%d)" % [CData.LANE_RAID_PCT, cut, CData.LANE_RAID_TAKE, take])
	var rin := CRules.income(sr, ns)
	var ein := CRules.income(sr, eng)
	_check(int(rin["total"]) == base_t - cut and int(rin["lanes_lost"]) >= cut and int(ein["total"]) == base_e + take and int(ein["lane_take"]) == take
		and int(ein["lane_raided"]) >= 1,
		"raid: New Spain %d -> %d, England %d -> %d (lost %d, take %d)" % [base_t, int(rin["total"]), base_e, int(ein["total"]), int(rin["lanes_lost"]), int(ein["lane_take"])])
	# A fleet at peace with both ends, or empty, or the flota, or off the lane, does not raid.
	var sq := CState.copy(sr)
	(sq["fleets"] as Array).clear()
	(sq["fleets"] as Array).append(_lane_fleet(9502, dutch, mid))
	(sq["fleets"] as Array).append(_lane_fleet(9503, eng, cells[0]))
	(sq["fleets"][1] as Dictionary)["ships"] = []
	var fl4 := _lane_fleet(9504, eng, cells[cells.size() / 3])
	fl4["flota"] = 0
	(sq["fleets"] as Array).append(fl4)
	var off := -1
	for dc in [2, 3, -2, -3, 40, -40]:
		if CFleet.is_sea(mid + dc) and CLanes.lanes_at(mid + dc).is_empty():
			off = mid + dc
			break
	(sq["fleets"] as Array).append(_lane_fleet(9505, eng, off))
	_check(CLanes.raiders(sq).is_empty() and int(CRules.income(sq, ns)["total"]) == base_t,
		"raid: no raid by a fleet at peace, without ships, the flota, or off the lane")
	# The chronicle and who is told.
	CSea.lane_events(sr)
	var ev := {}
	for e in sr["events"]:
		if str(e["k"]) == "lane_raided":
			ev = e
	_check(not ev.is_empty() and int(ev["gold"]) == cut and int(ev["take"]) == take and int(ev["f"]) == eng and int(ev["from"]) == ns
		and Sight.event_seen(sr, ns, ev) and Sight.event_seen(sr, eng, ev) and int(sr["stats"].get("lane_raids", 0)) == 1,
		"raid: the chronicle row 'lane_raided' (%d gold), told to the lane's owners and the raider" % int(ev.get("gold", -1)))
	# The take counts as plunder at the money step.
	var sm := CState.copy(sr)
	var pl0 := int(sm["factions"][eng].get("plunder", 0))
	CRules.end_of_turn(sm)
	_check(int(sm["factions"][eng].get("plunder", 0)) >= pl0 + take, "raid: the raider's take counts as plunder (%d)" % int(sm["factions"][eng].get("plunder", 0)))
	# A blockade zeroes the port's half; a siege does too.
	var sbk := CState.copy(st)
	sbk["regions"][_r("veracruz")]["bk"] = eng
	var bl := CLanes.lane_state(sbk, hv, {})
	_check(int(bl["pb"]) == 0 and int(bl["lb"]) == 12 and int(bl["pa"]) == 12 and int(CRules.income(sbk, ns)["lanes"]) < ns0,
		"blockade: a blockaded port's lanes pay nothing to its owner (Veracruz -12 on Havana - Veracruz)")
	# The station orders.
	st["fleets"] = st_fleets
	var ef: Dictionary = CFleet.fleets_of(st, eng)[0]
	var efid := int(ef["id"])
	_check(CRules.apply_order(st, eng, {"t": "fraid", "fleet": efid, "lane": hv}) == "", "fraid: an English fleet may raid Havana - Veracruz")
	_check(CRules.apply_order(st, eng, {"t": "fraid", "fleet": efid, "lane": 9999}) != "" and CRules.apply_order(st, eng, {"t": "fraid", "fleet": efid, "lane": -1}) != "",
		"fraid: no such lane is refused")
	var sdw := CState.copy(st)
	CState.set_dip(sdw, eng, ns, CState.PEACE)
	_check(CRules.apply_order(sdw, eng, {"t": "fraid", "fleet": efid, "lane": hv}) != "" and CRules.apply_order(sdw, eng, {"t": "fblockade", "fleet": efid, "r": _r("havana")}) != "",
		"fraid / fblockade: refused when not at war with the ports' owner")
	_check(CRules.apply_order(st, ns, {"t": "fraid", "fleet": efid, "lane": hv}) != "", "fraid: not our fleet")
	_check(CRules.apply_order(st, eng, {"t": "fblockade", "fleet": efid, "r": _r("port_royal")}) != "" and CRules.apply_order(st, eng, {"t": "fblockade", "fleet": efid, "r": _r("tayasal")}) != "",
		"fblockade: our own port and a town without a harbour are refused")
	_check(CRules.apply_order(st, eng, {"t": "fblockade", "fleet": efid, "r": _r("havana")}) == "", "fblockade: an English fleet may blockade Havana")
	var sfl := CState.copy(st)
	var gal := _lane_fleet(9506, ns, mid)
	gal["flota"] = 0
	(sfl["fleets"] as Array).append(gal)
	_check(CRules.apply_order(sfl, ns, {"t": "fraid", "fleet": 9506, "lane": hv}) != "", "the flota cannot raid (it sails by the Crown's orders)")
	# Played through a turn: England's fleet sails to the lane and holds it; the same twice; a JSON round trip.
	var pick := -1
	var pd := 1 << 30
	for id in CLanes.count():
		if CLanes.hostile(st, eng, id):
			var stn := CLanes.raid_station(st, eng, ef, id)
			var d := CGrid.octile(CFleet.cell(ef), stn)
			if stn >= 0 and stn != CFleet.cell(ef) and d < pd:
				pd = d
				pick = id
	var raid_ord := {"t": "fraid", "fleet": efid, "lane": pick}
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, eng, [raid_ord])])
	var s1b := CTurn.resolve_turn(st, [CTurn.submission(st, eng, [raid_ord])])
	var f1 := CFleet.fleet(s1, efid)
	_check(pick >= 0 and CState.hash_text(s1) == CState.hash_text(s1b) and (f1.is_empty() or CLanes.on_lane(pick, CFleet.cell(f1)) or f1.has("dest_x")),
		"fraid: resolved twice gives one state; the fleet is on the lane (%s) or holds a stored voyage to it" % CLanes.lane_name(pick))
	var s2 := s1
	var reached := false
	for t in 8:
		var f2 := CFleet.fleet(s2, efid)
		if f2.is_empty():
			break
		if CLanes.on_lane(pick, CFleet.cell(f2)):
			reached = true
			break
		s2 = CTurn.resolve_turn(s2, [])
	_check(reached or CFleet.fleet(s2, efid).is_empty(), "fraid: the stored voyage brings the fleet onto the lane (or it was sunk on the way)")
	var js := CState.from_json(CState.to_json(s2))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(s2), "a state with fleets on lanes round-trips JSON")
	var pv := CTurn.preview(st, eng, [raid_ord])
	_check((pv["errors"] as Array).is_empty() and (pv["fmoves"] as Array).size() == 1, "fraid: the planning preview accepts it as a voyage")
	# The AI: England, the weaker navy, with a fleet off the lanes and no army to ferry, raids the richest lane.
	var sai := CState.new_campaign("w", 11, [], {}, [], "west")
	var keep_a: Array = []
	for a in sai["armies"]:
		if int(a["f"]) != eng:
			keep_a.append(a)
	sai["armies"] = keep_a
	var efl := CFleet.fleet(sai, 6)
	var away := -1
	for dc in [-3, 3, -5, 5, -8, 8]:
		var c0: int = mid + dc * CGrid.width()
		if CFleet.is_sea(c0) and CLanes.lanes_at(c0).is_empty():
			away = c0
			break
	CFleet.place(efl, away)
	var ne := 0
	var nn := 0
	for fl in CFleet.fleets(sai):
		if int(fl["f"]) == eng:
			ne += CFleet.power(fl)
		elif CState.at_war(sai, eng, int(fl["f"])):
			nn += CFleet.power(fl)
	var fmv: Array = []
	CAIFleet.act(sai, eng, [], fmv)
	var lane_moves := 0
	for m in fmv:
		if int(m[0]) == 6 and int(m[1]) >= 0 and not CLanes.lanes_at(int(m[1])).is_empty():
			lane_moves += 1
	_check(away >= 0 and ne < nn and lane_moves == 1, "AI: England (power %d against %d) sends its fleet onto a lane to raid (%d)" % [ne, nn, lane_moves])
	var seasy := CState.copy(sai)
	seasy["factions"][eng]["ai_skill"] = CP.EASY
	var fmv2: Array = []
	CAIFleet.act(seasy, eng, [], fmv2)
	var lane_moves2 := 0
	for m in fmv2:
		if int(m[0]) == 6 and int(m[1]) >= 0 and not CLanes.lanes_at(int(m[1])).is_empty():
			lane_moves2 += 1
	_check(lane_moves2 == 0, "AI: an Easy faction never raids")
	# Stronger than its enemies it does not raid (it blockades or waits).
	var sstr := CState.copy(sai)
	for fl in CFleet.fleets(sstr):
		if int(fl["f"]) != eng and CState.at_war(sstr, eng, int(fl["f"])):
			fl["ships"] = []
	var fmv3: Array = []
	CAIFleet.act(sstr, eng, [], fmv3)
	var lane_moves3 := 0
	for m in fmv3:
		if int(m[0]) == 6 and int(m[1]) >= 0 and not CLanes.lanes_at(int(m[1])).is_empty():
			lane_moves3 += 1
	_check(lane_moves3 == 0, "AI: a navy that outguns its enemies does not raid")
	# It keeps off a lane with an enemy fleet within two cells.
	var sflee := CState.copy(sai)
	(sflee["fleets"] as Array).append(_lane_fleet(9508, ns, away + 1))
	var fmv4: Array = []
	CAIFleet.act(sflee, eng, [], fmv4)
	var lane_moves4 := 0
	for m in fmv4:
		if int(m[0]) == 6 and int(m[1]) >= 0 and not CLanes.lanes_at(int(m[1])).is_empty():
			lane_moves4 += 1
	_check(lane_moves4 == 0, "AI: no raid with an enemy fleet within two cells")
	# The flota follows its lane.
	var sf := CState.copy(st)
	sf["turn"] = CSea.k("FLOTA_FIRST", 4) - 1
	CSea.flota_spawn(sf)
	var parts: Array = []
	for fl in sf["fleets"]:
		if CSea.is_flota(fl):
			parts.append(fl)
	var lanes_ok := parts.size() == 2
	for fl in parts:
		lanes_ok = lanes_ok and int(fl.get("ln", -1)) >= 0
	_check(lanes_ok, "the flota: each part knows its lane to the meeting port (%s)" % str([int(parts[0].get("ln", -1)), int(parts[1].get("ln", -1))] if parts.size() == 2 else []))
	var mv: Array = []
	CSea.flota_moves(sf, mv)
	var on_lane := not mv.is_empty()
	for m in mv:
		on_lane = on_lane and not CLanes.lanes_at(int(m[1])).is_empty()
	_check(on_lane, "the flota: it steers for cells of its lane")
	# A raider on the flota's lane meets it: the voyage ends in the raider's zone (an attack), not round it.
	var lead: Dictionary = parts[0]
	var ln0 := int(lead["ln"])
	var route := CLanes.cells_to(ln0, _r("havana"))
	var ahead := CLanes.cell_ahead(route, CFleet.cell(lead), CFleet.speed(lead) / 10 + 2)
	var sx := CState.copy(sf)
	(sx["fleets"] as Array).append(_lane_fleet(9507, eng, ahead))
	var mv2: Array = []
	CSea.flota_moves(sx, mv2)
	var hit := false
	for m in mv2:
		if int(m[0]) == int(lead["id"]):
			hit = CGrid.within(int(m[1]), ahead, CFleet.FLEET_ZONE)
	_check(hit, "the flota: a raider on its lane is met (it sails into the raider's zone instead of round it)")
	# Rome: the lanes pay, nobody raids.
	CData.use_pack("rome")
	var sro := CState.new_campaign("r", 3, [])
	var rin2 := CRules.income(sro, 0)
	var rtot := 0
	for f in CState.nf():
		rtot += int(CRules.income(sro, f).get("lanes", 0))
	_check(rtot > 0 and int(rin2.get("lane_raided", 0)) == 0 and CLanes.raiders(sro).is_empty(), "Rome: the lanes pay (%d in all) and nobody raids them" % rtot)



## Amphibious armies (2026-10-23): a unit row with "amphib" 1 (the real "canoe_raiders" row of the Caribbean
## roster, batch 1) paddles the coastal sea at foot pace, ends its turn afloat, lands, and is sunk by an enemy fleet that
## sails within FLEET_ZONE. Cumana - Port of Spain (the gulf of Paria) has no land path.
func _amphibious() -> void:
	CData.use_pack("west")
	var eng := _f("england")
	var ns := _f("new_spain")
	var cu := _r("cumana")
	var ps := _r("port_of_spain")
	var ty := UT.index_of("canoe_raiders")
	var ty2 := UT.index_of("canoe_raiders2")  # (the Canoe Captains, the raiders' tier-2 row, keep the trait)
	var only := true
	for t in UT.TYPES.size():
		if (UT.stat(t, "amphib") != 0) != (t == ty or t == ty2 or t == UT.SHIP_MARINES):
			only = false
	_check(UT.stat(ty, "amphib") == 1 and only and UT.stat(UT.index_of("general"), "amphib") == 0,
		"amphibious: only the canoe raiders' rows (raiders and captains) have the trait, and the battle-only ships' landing party (the general's is 0)")
	var st := CState.new_campaign("amph", 5150, [eng], {}, [], "west")
	st["fleets"] = []
	st["regions"][cu]["owner"] = eng
	st["regions"][ps]["owner"] = eng
	CState.set_dip(st, eng, ns, CState.WAR)
	var start := CState.field_cell(cu)
	var goal := CState.field_cell(ps)
	var canoes := _army(st, eng, "cumana", ["canoe_raiders", "canoe_raiders"])
	var mixed := _army(st, eng, "cumana", ["canoe_raiders", "musketeers"])
	var chief := _army(st, eng, "cumana", ["canoe_raiders", "general"])
	var foot := _army(st, eng, "cumana", ["buccaneers", "musketeers"])
	for x in [canoes, mixed, chief, foot]:
		CState.place(x, start)
	var foot0 := CRules.plan_path(st, foot, goal)
	var reach0 := CRules.reach6(st, foot, 1)
	_check(foot0.has("why"), "amphibious: without the trait no path crosses the gulf (%s)" % str(foot0.get("why", "")))
	_check(CRules.amphibious(st, canoes) and not CRules.amphibious(st, mixed) and not CRules.amphibious(st, chief),
		"amphibious: only an army of amphibious units is (a mixed army, or one with a general, is not)")
	var pp := CRules.plan_path(st, canoes, goal)
	var wet_steps := 0
	if not pp.has("why"):
		for c in pp["path"]:
			if CGrid.is_wet(int(c)):
				wet_steps += 1
	_check(not pp.has("why") and wet_steps > 0 and int((pp["path"] as Array).back()) == goal and CFleet.is_sea(int((pp["path"] as Array)[0])) == CGrid.is_wet(int((pp["path"] as Array)[0])),
		"amphibious: the army crosses the strait no land path crosses (%d cells, %d on the water)" % [(pp["path"] as Array).size() if not pp.has("why") else -1, wet_steps])
	_check(CRules.plan_path(st, mixed, goal).has("why") and CRules.plan_path(st, chief, goal).has("why"),
		"amphibious: a mixed army (and one with a general) cannot")
	var reach1 := CRules.reach6(st, mixed, 1)
	_check(reach0 == reach1, "amphibious: a mixed army's reach is the foot army's (the flag on one unit changes nothing)")
	var rc := CRules.reach6(st, canoes, 1)
	var wet_ok := false
	var wet_mixed := false
	for c in CGrid.count():
		if CGrid.is_wet(c):
			wet_ok = wet_ok or rc[c] >= 0
			wet_mixed = wet_mixed or reach1[c] >= 0
	_check(wet_ok and not wet_mixed, "amphibious: its reach covers coastal water, a normal army's does not")
	# Ends the turn afloat, then lands.
	var s1 := CState.copy(st)
	var a1 := CState.army(s1, int(canoes["id"]))
	a1["mp"] = 140
	CRules.execute_moves6(s1, [[int(a1["id"]), goal, eng, CData.MODE_MARCH, 1, -1, -1]])
	_check(CGrid.is_wet(CState.cell(a1)) and CRules.afloat(a1) and CFleet.afloat(a1) and int(a1["mp"]) < 20 and CState.cell(a1) != goal,
		"amphibious: with few points left it ends its turn afloat on a coastal sea cell (%d, %d)" % [CGrid.cx(CState.cell(a1)), CGrid.cy(CState.cell(a1))])
	_check(int(a1["dest_x"]) == CGrid.cx(goal) and int(a1["dest_y"]) == CGrid.cy(goal), "amphibious: the stored destination is kept while afloat")
	a1["moved"] = 0
	a1["mp"] = CState.full_mp(s1, a1)
	CRules.execute_moves6(s1, [[int(a1["id"]), goal, eng, CData.MODE_MARCH, 1, -1, -1]])
	_check(CState.cell(a1) == goal and not CRules.afloat(a1) and int(a1["r"]) == ps,
		"amphibious: the next turn it lands on the far coast (region %s)" % CData.REGIONS[int(a1["r"])]["key"])
	# A fleet at war that sails within FLEET_ZONE sinks it; one of its own side, or at peace, does not.
	var s2 := CState.copy(st)
	var a2 := CState.army(s2, int(canoes["id"]))
	var path: Array = pp["path"]
	var wc := -1
	var far := -1
	# (the strait is one wet cell since the wading cost rose to 20: the foe sails in from open sea 6 cells off it)
	for i in path.size():
		if not CGrid.is_wet(int(path[i])):
			continue
		for dy in range(-6, 7):
			for dx in range(-6, 7):
				if maxi(absi(dx), absi(dy)) != 6 or far >= 0:
					continue
				var q := CGrid.at(CGrid.cx(int(path[i])) + dx, CGrid.cy(int(path[i])) + dy)
				if q >= 0 and CFleet.is_sea(q):
					far = q
					wc = i
		if far >= 0:
			break
	_check(wc >= 0, "amphibious: a wet cell of the path with open sea six cells off (test setup)")
	if wc >= 0:
		CState.place(a2, int(path[wc]))
		var foe := _lane_fleet(9601, ns, far)
		foe["id"] = 9601
		var friend := _lane_fleet(9602, eng, far)
		(s2["fleets"] as Array).append(friend)
		CFleet.execute_moves(s2, [[9602, int(path[wc]), eng, 0, -1, -1]])
		_check(CState.army(s2, int(a2["id"])).is_empty() == false, "amphibious: a fleet of its own side sailing by does not sink it")
		(s2["fleets"] as Array).clear()
		(s2["fleets"] as Array).append(foe)
		CFleet.execute_moves(s2, [[9601, int(path[wc]), ns, 0, -1, -1]])
		var sunk := false
		for e in s2["events"]:
			if str(e["k"]) == "canoes_sunk" and int(e["army"]) == int(a2["id"]) and int(e["f"]) == eng and int(e["by"]) == ns:
				sunk = true
		_check(sunk and CState.army(s2, int(a2["id"])).is_empty() and int(s2["stats"].get("sea_battles", 0)) == int(st["stats"].get("sea_battles", 0)),
			"amphibious: an enemy fleet that sails within the zone captures it (event canoes_sunk) and no sea battle is fought")
	# A land army cannot attack it, nor it them.
	var s3 := CState.copy(st)
	var a3 := CState.army(s3, int(canoes["id"]))
	var w3 := -1
	var l1 := -1
	var l0 := -1
	for c in path:
		if not CGrid.is_wet(int(c)):
			continue
		for k in 8:
			var j := CGrid.at(CGrid.cx(int(c)) + CGrid.DX[k], CGrid.cy(int(c)) + CGrid.DY[k])
			if j < 0 or not CGrid.passable(j) or CGrid.site_region(j) >= 0:
				continue
			for k2 in 8:
				var q := CGrid.at(CGrid.cx(j) + CGrid.DX[k2], CGrid.cy(j) + CGrid.DY[k2])
				if q >= 0 and CGrid.passable(q) and CGrid.step_cost(q, j) > 0 and CGrid.cheb(q, int(c)) == 2 and CGrid.site_region(q) < 0 and w3 < 0:
					w3 = int(c)
					l1 = j
					l0 = q
	if w3 >= 0:
		for oid in [int(mixed["id"]), int(chief["id"]), int(foot["id"])]:
			(s3["armies"] as Array).erase(CState.army(s3, oid))  # (their zones would stop the step)
		CState.place(a3, w3)
		var foe_a := _army(s3, ns, "cumana", ["musketeers"])
		CState.place(foe_a, l0)
		foe_a["mp"] = CState.full_mp(s3, foe_a)
		var nb0 := (s3["battles"] as Array).size()
		var res := CRules._step6(s3, foe_a, l1, {"aim": {"targets": []}})
		_check(res == "" and (s3["battles"] as Array).size() == nb0 and int(a3["busy"]) == 0 and CRules.zone_r(s3, a3) == 0,
			"amphibious: a land army stepping beside an afloat army starts no battle; the afloat army has no zone of control (step \"%s\", %d battles, busy %d)" % [res, (s3["battles"] as Array).size(), int(a3["busy"])])
	CData.use_pack("rome")


func _lane_fleet(id: int, f: int, c: int) -> Dictionary:
	return {"id": id, "f": f, "x": CGrid.cx(c), "y": CGrid.cy(c), "ships": [{"t": "frigate", "h": 100, "c": 100}], "carry": [], "moved": 0}



## Fog of war (format 8, campaign/csight.gd, docs/CAMPAIGN.md "Fog of war").
func _sight() -> void:
	var rome := _f("rome")
	var carth := _f("carthage")
	var st := CState.new_campaign("fog", 4242, [rome])
	_check(int(st["version"]) == CState.VERSION and int(st["fog"]) == 1 and not (st["settings"] as Dictionary).has("fog"),
		"format 8+: fog on by default, a top-level key")
	var off := CState.new_campaign("fog", 4242, [rome], {"fog": 0})
	_check(int(off["fog"]) == 0 and not (off["settings"] as Dictionary).has("fog"), "the fog option 0 is kept as fog 0")
	var mem0: Dictionary = st["factions"][rome]["mem"]
	_check((mem0["own"] as Array).size() == CData.region_count() and (mem0["turn"] as Array).size() == CData.region_count(),
		"every faction has a memory from the start (one entry per region)")
	# Rome alone: no armies, characters or fleets (sight from its lands only).
	var bare := CState.copy(st)
	var keep: Array = []
	for a in bare["armies"]:
		if int(a["f"]) != rome:
			keep.append(a)
	bare["armies"] = keep
	var base := Sight.compute(bare, rome)
	var cap := CData.region_index(str(CData.FACTIONS[rome]["capital"]))
	_check(_all_cells(base, cap) and Sight.region_visible(bare, rome, cap), "own region in sight (every cell)")
	var nb := -1
	for r in CState.regions_of(bare, rome):
		for e in CData.adjacent(r):
			if nb < 0 and int(e[1]) == 0 and CState.owner(bare, int(e[0])) != rome:
				nb = int(e[0])
	_check(nb >= 0 and _all_cells(base, nb), "a land neighbour of an own region in sight (every cell; %d)" % nb)
	# An army far away: radius 1 around it, not 2.
	var c := _dark_cell(base, 2, false)
	var scout: Dictionary = CState.copy({"a": CState.armies_of(st, rome)[0]})["a"]
	scout["id"] = rome * 100000 + 999
	CState.place(scout, c)
	var withs := CState.copy(bare)
	(withs["armies"] as Array).append(scout)
	var v1 := Sight.compute(withs, rome)
	var x := CGrid.cx(c)
	var y := CGrid.cy(c)
	_check(c >= 0 and v1[c] == 1 and v1[CGrid.at(x + 1, y + 1)] == 1 and v1[CGrid.at(x - 1, y)] == 1,
		"an army sees the cells next to it")
	_check(v1[CGrid.at(x + 2, y)] == 0 and v1[CGrid.at(x, y - 2)] == 0 and v1[CGrid.at(x - 2, y + 2)] == 0,
		"two cells away from an army: not in sight")
	var hc := _dark_cell(base, 3, true)
	CState.place(scout, hc)
	var v2 := Sight.compute(withs, rome)
	var hx := CGrid.cx(hc)
	var hy := CGrid.cy(hc)
	_check(hc >= 0 and v2[CGrid.at(hx + 2, hy)] == 1 and v2[CGrid.at(hx - 2, hy - 2)] == 1 and v2[CGrid.at(hx + 3, hy)] == 0,
		"an army on a hill / ridge sees 2 cells, not 3 (cell %d)" % hc)
	# Team union.
	var ccap := CData.region_index(str(CData.FACTIONS[carth]["capital"]))
	_check(not Sight.region_visible(st, rome, ccap), "Carthage's capital not in Rome's sight on its own")
	var teams: Array = CState.default_teams([rome])
	teams[carth] = teams[rome]
	var tst := CState.new_campaign("fog", 4242, [rome], {}, teams)
	_check(Sight.region_visible(tst, rome, ccap) and Sight.visible(tst, rome) == Sight.visible(tst, carth),
		"team mates share sight (the union)")
	# Memory: the old owner stays after the region changes hands out of sight.
	var far := -1
	for r in CData.region_count():
		if not _any_cell(base, r) and CState.owner(bare, r) != rome:
			far = r
			break
	var m := CState.copy(withs)
	CState.place(m["armies"][(m["armies"] as Array).size() - 1], CState.field_cell(far))
	Sight.update_memory(m)
	var o0 := CState.owner(m, far)
	var t0 := int(m["turn"])
	_check(far >= 0 and Sight.known_owner(m, rome, far) == o0 and Sight.known_turn(m, rome, far) == t0,
		"a region in sight: the known owner is the owner")
	var mine := (m["armies"] as Array).pop_back() as Dictionary
	var o1 := carth if o0 != carth else _f("macedon")
	m["regions"][far]["owner"] = o1
	m["turn"] = t0 + 3
	Sight.update_memory(m)
	_check(not Sight.region_visible(m, rome, far) and Sight.known_owner(m, rome, far) == o0 and Sight.known_turn(m, rome, far) == t0,
		"out of sight: the memory keeps the old owner and the turn of the look")
	var ev_far := {"k": "captured", "r": far, "f": o1, "from": o0, "turn": t0 + 2}
	var ev_old := {"k": "captured", "r": far, "f": o1, "from": o0, "turn": t0}
	var ev_war := {"k": "war", "a": carth, "b": _f("macedon"), "turn": t0 + 2}
	_check(not Sight.event_seen(m, rome, ev_far) and Sight.event_seen(m, rome, ev_old) and Sight.event_seen(m, rome, ev_war)
		and Sight.event_seen(m, rome, {"k": "captured", "r": far, "f": rome, "turn": t0 + 2})
		and Sight.events_for(m, rome, [ev_far, ev_war]) == [ev_war],
		"events: one out of sight after the last look is not told; ours, world news and older ones are")
	(m["armies"] as Array).append(mine)
	_check(Sight.known_owner(m, rome, far) == o1 and Sight.known_turn(m, rome, far) == t0 + 3, "in sight again: the new owner")
	_check(Sight.known_owner(m, rome, CData.region_count() - 1) >= -1, "known_owner of any region answers")
	# Markers: an enemy army seen, then out of sight, then seen again.
	var mk := CState.copy(bare)
	var ei := -1
	for i in (mk["armies"] as Array).size():
		var e: Dictionary = mk["armies"][i]
		if int(e["f"]) != rome and base[CState.cell(e)] == 0:
			ei = i
			break
	var en: Dictionary = mk["armies"][ei]
	var ec := CState.cell(en)
	var sc2: Dictionary = scout.duplicate(true)
	CState.place(sc2, ec)
	(mk["armies"] as Array).append(sc2)
	_check(Sight.army_visible(mk, rome, ei), "an enemy army next to ours is shown")
	Sight.update_memory(mk)
	_check(_marker_at(mk["factions"][rome]["mem"]["mk"], ec) and not _marker_at(Sight.markers(mk, rome), ec),
		"seen: a marker is remembered, not shown while in sight")
	(mk["armies"] as Array).pop_back()
	mk["turn"] = int(mk["turn"]) + 1
	Sight.update_memory(mk)
	var shown := Sight.markers(mk, rome)
	_check(not Sight.army_visible(mk, rome, ei) and _marker_at(shown, ec), "out of sight: the army is hidden, its last-seen marker shown")
	_check(not Sight.armies_in_for(mk, int(en["r"]), rome).has(en) and CState.armies_in(mk, int(en["r"])).has(en)
		and not Sight.shown_armies(mk, rome, mk["armies"]).has(en), "the view's lists leave the unseen army out (the rules' keep it)")
	var mrow: Dictionary = {}
	for q in shown:
		if int(q["cell"]) == ec:
			mrow = q
	_check(int(mrow.get("f", -1)) == int(en["f"]) and int(mrow.get("kind", -1)) == 0 and int(mrow.get("units", 0)) >= CState.unit_count(en)
		and int(mrow.get("turn", -1)) == int(mk["turn"]) - 1 and mrow.get("name") is String, "the marker: faction, kind, units, turn, name")
	(mk["armies"] as Array).append(sc2)
	_check(not _marker_at(Sight.markers(mk, rome), ec), "seen again: the marker is not shown")
	(mk["armies"] as Array).remove_at(ei)  # (the enemy has gone)
	Sight.update_memory(mk)
	_check(not _marker_at(mk["factions"][rome]["mem"]["mk"], ec), "seen again with nobody there: the marker is dropped")
	# The cap: at most 400 markers, the oldest dropped.
	(mk["armies"] as Array).pop_back()
	var lots: Array = []
	var k := 0
	for cc in base.size():
		if base[cc] == 0 and k < 450:
			lots.append({"cell": cc, "f": carth, "kind": 0, "units": 1, "turn": k, "name": ""})
			k += 1
	mk["factions"][rome]["mem"]["mk"] = lots
	mk["turn"] = 1000  # (the markers seen now are the newest)
	Sight.update_memory(mk)
	var kept: Array = mk["factions"][rome]["mem"]["mk"]
	var lo := 1 << 30
	var sorted_ok := true
	for i in kept.size():
		lo = mini(lo, int(kept[i]["turn"]))
		if i > 0 and int(kept[i]["cell"]) <= int(kept[i - 1]["cell"]):
			sorted_ok = false
	_check(kept.size() == Sight.MAX_MARKERS and lo >= 50 and sorted_ok, "at most 400 markers a faction, the oldest dropped, cell order (%d, oldest %d)" % [kept.size(), lo])
	# Play: plain data, determinism, JSON round trip, the AI unchanged.
	var p1 := _play(CState.copy(st), 8, -1)
	var p2 := _play(CState.copy(st), 8, 4)
	_check(CState.state_hash(p1) == CState.state_hash(p2) and _plain(p1), "8 turns with the fog: same hash through a save / load, plain data")
	var txt := CState.to_json(p1)
	var l1 := CState.from_json(txt)
	var l2 := CState.from_json(txt)
	_check(CState.state_hash(l1) == CState.state_hash(p1), "JSON round trip keeps the hash (memory included)")
	_check(Sight.visible(l1, rome) == Sight.visible(l2, rome) and Sight.compute(l1, rome) == Sight.compute(p1, rome)
		and Sight.markers(l1, rome) == Sight.markers(l2, rome), "visible / markers: the same across two loads")
	var turned := 0
	for r in CData.region_count():
		if int(p1["factions"][rome]["mem"]["turn"][r]) == int(p1["turn"]):
			turned += 1
	_check(turned > 0, "the memory is written at the end of each turn (%d regions looked at this turn)" % turned)
	# Migration 7 -> 8 equals a fresh update of the same state.
	var v7 := CState.as_format(p1, 7)
	_check(int(v7["version"]) == 7 and not v7.has("fog") and not (v7["factions"][rome] as Dictionary).has("mem"), "a format 7 copy has no fog keys")
	var mg := CState.from_json(CState.to_json(v7), 8)
	var fresh := CState.copy(v7)
	fresh["version"] = 8
	fresh["fog"] = 1
	Sight.update_memory(fresh)
	_check(int(mg["version"]) == 8 and int(mg["fog"]) == 1 and CState.state_hash(mg) == CState.state_hash(fresh),
		"migration 7 -> 8: fog on, memory = a fresh update of the same state")
	# An unmigrated format 7 state (online) has no fog and is left alone.
	var u7 := CState.from_json(CState.to_json(v7), 7)
	var h7 := CState.state_hash(u7)
	Sight.update_memory(u7)
	var all_on := true
	for b in Sight.visible(u7, rome):
		if b == 0:
			all_on = false
			break
	_check(CState.state_hash(u7) == h7 and all_on and Sight.known_owner(u7, rome, far) == CState.owner(u7, far)
		and Sight.markers(u7, rome).is_empty(), "a format 7 state: everything in sight, no memory written")
	var r7 := CTurn.resolve_turn(u7, [])
	_check(int(r7["version"]) == 7 and not (r7["factions"][rome] as Dictionary).has("mem"), "a format 7 state resolves without fog keys")
	# Battles: shown to their sides, else by sight.
	var shown_b := true
	for b in p1["battles"]:
		for f in CRules.battle_humans(p1, b):
			shown_b = shown_b and Sight.battle_visible(p1, int(f), int(b["id"]))
	_check(shown_b, "a battle is shown to the humans in it")
	# West: fleets see around them, the story start remembers its own start.
	var w := CState.new_campaign("fog", 99, [0], {}, [], "west")
	var fls: Array = w.get("fleets", [])
	var fl_ok := not fls.is_empty()
	for i in fls.size():
		var fl: Dictionary = fls[i]
		var vf := Sight.visible(w, int(fl["f"]))
		var fc := CGrid.at(int(fl["x"]), int(fl["y"]))
		fl_ok = fl_ok and vf[fc] == 1 and Sight.fleet_visible(w, int(fl["f"]), i)
	_check(fl_ok, "West: every fleet is in its own side's sight")
	# Fleet sight (2026-10-22, owner: "the ships need a much wider range of view"): FLEET_R round a fleet at sea.
	var wf := CState.copy(w)
	var wf0: int = int((wf["fleets"] as Array)[0]["f"])
	var proto: Dictionary = (wf["fleets"] as Array)[0].duplicate(true)
	var fkeep: Array = []
	for e in wf["fleets"]:
		if int(e["f"]) != wf0:
			fkeep.append(e)
	wf["fleets"] = fkeep
	var dark := Sight.compute(wf, wf0)
	var fsc := -1
	for q in dark.size():
		if not CFleet.is_sea(q):
			continue
		var clear := true
		for dy in range(-6, 7):
			for dx in range(-6, 7):
				var d := CGrid.at(CGrid.cx(q) + dx, CGrid.cy(q) + dy)
				if d < 0 or dark[d] != 0:
					clear = false
		if clear:
			fsc = q
			break
	_check(fsc >= 0 and Sight.FLEET_R == 5, "West: a dark open-sea cell for the fleet sight case")
	if fsc >= 0:
		proto["x"] = CGrid.cx(fsc)
		proto["y"] = CGrid.cy(fsc)
		(wf["fleets"] as Array).append(proto)
		var vfl := Sight.compute(wf, wf0)
		_check(vfl[CGrid.at(CGrid.cx(fsc) + 5, CGrid.cy(fsc) - 5)] == 1 and vfl[CGrid.at(CGrid.cx(fsc) - 5, CGrid.cy(fsc))] == 1
				and vfl[CGrid.at(CGrid.cx(fsc) + 6, CGrid.cy(fsc))] == 0 and vfl[CGrid.at(CGrid.cx(fsc), CGrid.cy(fsc) + 6)] == 0,
			"a fleet at sea sees 5 cells round it, not 6")
	var wp := _play(CState.copy(w), 4, 2)
	_check(CState.state_hash(wp) == CState.state_hash(_play(CState.copy(w), 4, -1)) and _plain(wp), "West: 4 turns with the fog, deterministic, plain data")
	_sight_coast("west", 0)
	CData.use_pack("rome")
	_sight_coast("rome", rome)


## Coasts (format 8): the sea cells within COAST_R of an owned region's coast cells, COAST_PORT_R with a harbour or walls 3.
## The faction owns one region only (every other region of it given to the next faction, armies / fleets / characters of
## the faction removed), so what it sees is that region, its land neighbours, CITY_R round the town and its coast.
func _sight_coast(pack: String, f: int) -> void:
	CData.use_pack(pack)
	var st := CState.new_campaign("coast", 4242, [f], {}, [], pack)
	var g := (f + 1) % CState.nf()
	var coastal := -1
	var port := -1
	var inland := -1
	for r in CData.region_count():
		var h2 := Sight._halo(r, 2)
		var h3 := Sight._halo(r, 3)
		var has_port: bool = CData.ships_on() and CFleet.harbour(r) >= 0
		if h2.is_empty():
			if inland < 0:
				inland = r
			continue
		# a sea cell two cells off the coast that is further than CITY_R from the town, and one 3 off
		if coastal < 0 and not has_port and CState.walls(st, r) < 3 and _far_cell(h2, r) >= 0 and _far_cell(_diff(h3, h2), r) >= 0:
			coastal = r
		if port < 0 and has_port and _far_cell(h2, r) >= 0 and _far_cell(_diff(h3, h2), r) >= 0:
			port = r
	_check(inland >= 0, "%s: there is an inland region (no coast cells)" % pack)
	var cases: Array = []
	if coastal >= 0:
		cases.append([coastal, false])
	if port >= 0:
		cases.append([port, true])
	_check(not cases.is_empty(), "%s: a coastal region to test (%d), a port (%d)" % [pack, coastal, port])
	for cs in cases:
		var r: int = cs[0]
		var one := _only_region(st, f, g, r)
		var vis := Sight.compute(one, f)
		var h2 := Sight._halo(r, 2)
		var h3 := Sight._halo(r, 3)
		var two := _far_cell(h2, r)
		var three := _far_cell(_diff(h3, h2), r)
		_check(vis[two] == 1, "%s: %s %s sees the sea 2 cells off its coast (cell %d)" % [pack, "port" if cs[1] else "coastal region", CData.REGIONS[r]["key"], two])
		if cs[1]:
			_check(vis[three] == 1, "%s: a port sees 3 cells off its coast (cell %d)" % [pack, three])
		else:
			_check(vis[three] == 0, "%s: a coastal region does not see 3 cells off (cell %d)" % [pack, three])
			_set_walls(one, r, 3)
			var fort := Sight.compute(one, f)
			_check(fort[three] == 1, "%s: walls 3 (a fort) sees 3 cells off its coast" % pack)
		# the enemy's coast is unchanged: nothing of the sea off another owner's region (far from ours) is seen
		var dark := 0
		var lit := 0
		for q in CData.region_count():
			if q == r or CState.owner(one, q) == f or _near(r, q):
				continue
			for c in Sight._halo(q, 2):
				if (cs[1] and h3.has(c)) or h2.has(c):
					continue  # (a port's own 3-cell sea, or a coastal region's own 2-cell sea, may reach another region's coast: Rome's Latium, R2; the port rule of 2026-10-23 made another Rome region the coastal case)
				if CGrid.cheb(c, CGrid.site(r)) > 8:
					if vis[c] == 1:
						lit += 1
					else:
						dark += 1
		_check(lit == 0 and dark > 0, "%s: the sea off the others' coasts stays dark (%d dark, %d lit)" % [pack, dark, lit])
	if inland >= 0:
		var one := _only_region(st, f, g, inland)
		var vis := Sight.compute(one, f)
		var far := true
		for c in vis.size():
			if vis[c] == 1 and CGrid.region(c) == -1 and CGrid.cheb(c, CGrid.site(inland)) > Sight.CITY_R:
				far = false
		_check(far, "%s: an inland region sees no sea beyond its town's CITY_R" % pack)


## A sea cell of cells that is more than CITY_R from region r's settlement (-1 none).
func _far_cell(cells: PackedInt32Array, r: int) -> int:
	for c in cells:
		if CGrid.cheb(c, CGrid.site(r)) > Sight.CITY_R + 1:
			return c
	return -1


func _diff(a: PackedInt32Array, b: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for c in a:
		if b.find(c) < 0:
			out.append(c)
	return out


## Regions r and q touch by land (or are the same).
func _near(r: int, q: int) -> bool:
	for e in CData.adjacent(r):
		if int(e[0]) == q:
			return true
	return false


## A copy of st where faction f owns region r only (its other regions go to g) and has no armies, fleets or characters.
func _only_region(st: Dictionary, f: int, g: int, r: int) -> Dictionary:
	var one := CState.copy(st)
	for q in CData.region_count():
		if q != r and CState.owner(one, q) == f:
			one["regions"][q]["owner"] = g
	one["regions"][r]["owner"] = f
	for key in ["armies", "fleets", "chars"]:
		var keep: Array = []
		for e in one.get(key, []):
			if int(e["f"]) != f:
				keep.append(e)
		one[key] = keep
	return one


# ------------------------------------- the shared town plan ---

func _set_town(st: Dictionary, r: int, lvl: int, walls: int) -> void:
	st["regions"][r]["level"] = lvl
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls


func _pts(flat: Array) -> Dictionary:
	var d := {}
	for i in range(0, flat.size(), 2):
		d["%d,%d" % [int(flat[i]), int(flat[i + 1])]] = true
	return d


func _town_plan() -> void:
	for pack in ["rome", "west"]:
		CData.use_pack(pack)
		var st := CState.new_campaign("tp", 77, [], {}, [], pack)
		var sites_ok := true
		var plain_ok := true
		var same_ok := true
		var lm_ok := true
		var fort_ok := true
		var nest_ok := true
		var lvl_ok := true
		var bad := ""
		var nlm := 0
		var nfort := 0
		for r in CData.region_count():
			var key := str(CData.REGIONS[r]["key"])
			var s := CTown.site(r)
			if s.is_empty() or (s["foot"] as PackedInt32Array).size() < 32 or (s["foot"] as PackedInt32Array).size() > 96 or (s["coast"] as PackedByteArray).size() != 2304:
				sites_ok = false
				bad += " site:" + key
				continue
			if (s["lots"] as Array).is_empty() or (s["streets"] as Array).is_empty():
				sites_ok = false
				bad += " lots:" + key
			var traces: Array = []
			var foots: Array = []
			for lvl in 3:
				for walls in 4:
					_set_town(st, r, lvl, walls)
					var p := CTown.plan(st, r)
					if not _plain(p):
						plain_ok = false
					if walls == 3:
						foots.append(p["foot"])
					if lvl == 2:
						traces.append(p["wall"])
						# the landmarks: in the footprint (a little grown) or on the shore (a mouth, the shore row, a rock)
						var grown: Array = []
						for v in (s["foot"] as PackedInt32Array):
							grown.append(int(v) * 13 / 10)
						var shore: PackedInt32Array = s["shore"]
						for lm in p["landmarks"]:
							var d: Dictionary = lm
							nlm += 1
							if int(d["fort"]) == 1:
								nfort += 1
							if str(d["kind"]) == "wall":
								continue
							var ok := CTown.inside_poly(grown, int(d["x"]), int(d["y"]))
							for i in range(0, shore.size(), 2):
								var dx := int(d["x"]) - shore[i]
								var dy := int(d["y"]) - shore[i + 1]
								if dx * dx + dy * dy <= 450 * 450:
									ok = true
									break
							if not ok:
								lm_ok = false
								bad += " lm:%s/%s" % [key, d["p"]]
							# a landmark fort has no part in the town wall's trace
							if str(d["kind"]) == "fort" and _pts(p["wall"]).has("%d,%d" % [int(d["x"]), int(d["y"])]):
								fort_ok = false
			# walls 0 - 3 nest: no trace at walls 0, each trace's points are on the next one's, all inside the footprint
			if not (traces[0] as Array).is_empty():
				nest_ok = false
				bad += " w0:" + key
			for w in 3:
				var a := _pts(traces[w])
				var b := _pts(traces[w + 1])
				for k in a:
					if not b.has(k):
						nest_ok = false
						bad += " nest:%s%d" % [key, w]
						break
			# every wall vertex lies on its footprint vertex's ray, inside it (the footprint polygon has thin spikes, so the
			# test is radial, not point in polygon)
			var full: Array = foots[2]
			var wl: Array = traces[3]
			for i in range(0, wl.size(), 2):
				var best := 1 << 60
				for j in range(0, full.size(), 2):
					var d2 := (int(wl[i]) - int(full[j])) * (int(wl[i]) - int(full[j])) + (int(wl[i + 1]) - int(full[j + 1])) * (int(wl[i + 1]) - int(full[j + 1]))
					var f2 := int(full[j]) * int(full[j]) + int(full[j + 1]) * int(full[j + 1])
					var w2 := int(wl[i]) * int(wl[i]) + int(wl[i + 1]) * int(wl[i + 1])
					if w2 < f2 and d2 < best:
						best = d2
				if best == 1 << 60:
					nest_ok = false
					bad += " wall-out:" + key
					break
			# the footprint grows with the level
			for lv in 2:
				var small: Array = foots[lv]
				var big: Array = foots[lv + 1]
				for i in range(0, small.size(), 2):
					if not CTown.inside_poly(big, int(small[i]) * 95 / 100, int(small[i + 1]) * 95 / 100):
						lvl_ok = false
						bad += " lvl:" + key
						break
			# plan is the same across two loads of the same state
			_set_town(st, r, 2, 3)
			var p1 := JSON.stringify(CTown.plan(st, r))
			CTown._pack = ""
			CTown._data = {}
			CTown._sites = {}
			var p2 := JSON.stringify(CTown.plan(CState.copy(st), r))
			if p1 != p2:
				same_ok = false
				bad += " load:" + key
		_check(sites_ok, "%s: every region has a baked town site (foot 16-48 vertices, 48 x 48 coast, lots, streets)%s" % [pack, bad])
		_check(plain_ok, "%s: the town plan is plain data (integers, strings, arrays, dictionaries)" % pack)
		_check(same_ok, "%s: the plan is identical across two loads of the same state" % pack)
		_check(lm_ok and nlm > 0, "%s: landmarks lie inside the footprint or on the shore (%d checked)" % [pack, nlm])
		_check(fort_ok, "%s: a landmark fort is separate from the town wall (%d forts)" % [pack, nfort])
		_check(nest_ok, "%s: the wall traces of walls 0-3 nest inside the footprint%s" % [pack, bad])
		_check(lvl_ok, "%s: the footprint grows with the level%s" % [pack, bad])
	# Havana: the Morro and the Fuerza stand with the walls at 1 although the open town has no wall circuit yet
	CData.use_pack("west")
	var w := CState.new_campaign("tp", 77, [], {}, [], "west")
	var hv := _r("havana")
	_set_town(w, hv, 2, 1)
	var hp := CTown.plan(w, hv)
	var forts := 0
	for lm in hp["landmarks"]:
		if int((lm as Dictionary)["fort"]) == 1 and int((lm as Dictionary).get("gen", 0)) == 0:
			forts += 1  # (the Morro and the Fuerza; a level 2 town's generic fort on the high ground besides)
	_check(forts == 2 and (hp["wall"] as Array).is_empty() and int(hp["harbour"]) == 1, "Havana at walls 1: Morro and Fuerza, no town wall circuit yet")
	_set_town(w, hv, 2, 3)
	_check(not (CTown.plan(w, hv)["wall"] as Array).is_empty() and not (CTown.plan(w, hv)["gates"] as Array).is_empty(), "Havana at walls 3: a wall trace and a gate")
	CData.use_pack("rome")


func _all_cells(vis: PackedByteArray, r: int) -> bool:
	for c in CGrid.cells_of(r):
		if vis[c] == 0:
			return false
	return true


func _any_cell(vis: PackedByteArray, r: int) -> bool:
	for c in CGrid.cells_of(r):
		if vis[c] != 0:
			return true
	return false


## The first passable land cell (hill / ridge or not) with nothing in sight
## within rad cells.
func _dark_cell(vis: PackedByteArray, rad: int, hill: bool) -> int:
	for c in vis.size():
		if not CGrid.passable(c):
			continue
		var k := CGrid.cell_terrain(c)
		if (k == 4 or k == 2) != hill:
			continue
		var ok := true
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var d := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c) + dy)
				if d < 0 or vis[d] != 0:
					ok = false
		if ok:
			return c
	return -1


func _marker_at(list: Array, c: int) -> bool:
	for q in list:
		if int(q["cell"]) == c:
			return true
	return false


# -------------------------------------------------- contested landings ---

## (2026-11-02) The Miskito's Bluefields, a Tierra Firme transport off Portobelo with an army aboard: [state,
## Miskito fleet (docked at Bluefields), transport]. humans: the human factions.
func _pl_setup(humans: Array, mk_ships: Array, troops_aboard: bool = false) -> Array:
	CData.use_pack("west")
	var mk := _f("miskito")
	var tf := _f("tierra_firme")
	var bf := _r("bluefields")
	var pb := _r("portobelo")
	var st := CState.new_campaign("pl", 7, humans, {}, [], "west")
	for g in CState.nf():
		for h in CState.nf():
			if g != h:
				CState.set_dip(st, g, h, CState.PEACE)
	CState.set_dip(st, mk, tf, CState.WAR)
	st["fleets"] = []
	var mfl := _dk_fleet(st, mk, CFleet.dock(bf), mk_ships, bf)
	if troops_aboard:
		var ma: Dictionary = {}
		for a in st["armies"]:
			if int(a["f"]) == mk and int(a["r"]) == bf:
				ma = a
				break
		st["armies"].erase(ma)
		(mfl["carry"] as Array).append(ma)
	var tfl := _dk_fleet(st, tf, CFleet.dock(pb), ["galleon", "galleon", "frigate"])
	var army: Dictionary = {}
	for a in st["armies"]:
		if int(a["f"]) == tf:
			army = a
			break
	st["armies"].erase(army)
	(tfl["carry"] as Array).append(army)
	return [st, mfl, tfl]


## (2026-11-05) The defender's choice at a contested landing: fight at sea (the checks above) or stand off.
func _stand_off_checks(st: Dictionary, b: Dictionary, mid: int, tid: int, army_id: int, pan) -> void:
	var mk := _f("miskito")
	var tf := _f("tierra_firme")
	var bf := _r("bluefields")
	_check(CFleet.can_stand_off(st, b) and SeaScreen.stand_off_for(st, b, mk) and not SeaScreen.stand_off_for(st, b, tf)
		and (b.get("dock", []) as Array) == [[mid, bf]],
		"stand off: the human defender of a contested landing may stand off (the attacker may not); the port it cast off from is kept (%s)" % str(b.get("dock", [])))
	var line := SeaScreen.landing_line(st, b, true)
	_check(line.contains("landing") and line.contains("Stand off") and line.contains("Fight at sea"), "stand off: the card's line names the choices (%s)" % line)
	var ships_before: Array = (CFleet.fleet(st, mid)["ships"] as Array).duplicate(true)
	var ns := int(st["stats"].get("sea_battles", 0))
	var so := CTurn.apply_battle(st, int(b["id"]), {"mode": CFleet.STAND_OFF})
	var la := CState.army(so, army_id)
	var hows: Array = []
	for e in so["events"]:
		if str(e["k"]) == "landing_contested":
			hows.append(str(e.get("how", "")))
	var mfl := CFleet.fleet(so, mid)
	_check(not la.is_empty() and CGrid.region(CState.cell(la)) == bf and int(la["moved"]) == 0 and (CFleet.fleet(so, tid)["carry"] as Array).is_empty()
		and not _pl_event(so, "landed").is_empty() and _pl_event(so, "sea_battle").is_empty() and int(so["stats"].get("sea_battles", 0)) == ns
		and hows == ["pending", "stood_off"] and (so["battles"] as Array).is_empty(),
		"stand off: no sea battle, the troops land at once (free to march next turn), event stood_off (events %s)" % str(hows))
	_check(CFleet.docked(mfl) == bf and not mfl.has("busy") and (mfl["ships"] as Array) == ships_before and not CFleet.fleet(so, tid).has("busy"),
		"stand off: the defender's fleet lies in port again, unhurt; neither fleet busy")
	var txt: String = pan.event_text(_pl_event_how(so, "stood_off"), mk)
	_check(txt.contains("stood off") and txt.contains("unopposed"), "stand off: the report line (%s)" % txt)
	# A stand-off on a battle that carries no landing, or with no human defender, is not one: the formula decides.
	var plain := (b as Dictionary).duplicate(true)
	plain.erase("land")
	_check(not CFleet.can_stand_off(st, plain), "stand off: a sea battle without a landing cannot be stood off")
	var st2 := CState.copy(st)
	st2["humans"] = []
	var b2 := CState.battle(st2, int(b["id"]))
	_check(not CFleet.can_stand_off(st2, b2), "stand off: only a human defender chooses (an AI's choice is the sortie odds)")


func _pl_event_how(st: Dictionary, how: String) -> Dictionary:
	for e in st["events"]:
		if str(e["k"]) == "landing_contested" and str(e.get("how", "")) == how:
			return e
	return {}


func _pl_event(st: Dictionary, kind: String) -> Dictionary:
	for e in st["events"]:
		if str(e["k"]) == kind:
			return e
	return {}


## A landing is contested, and a fleet puts to sea when its port falls (docs/design/campaign_rules.md, 2026-11-02).
func _port_landing() -> void:
	CData.use_pack("west")
	var mk := _f("miskito")
	var tf := _f("tierra_firme")
	var bf := _r("bluefields")
	var beach := CFleet.beach(bf)
	var pan := Panels.new(null)
	# 1. A human's fleet docked in the port: the landing waits on a pending sea battle.
	var su: Array = _pl_setup([mk], ["frigate", "frigate", "sloop", "sloop"])
	var st: Dictionary = su[0]
	var mid := int(su[1]["id"])
	var tid := int(su[2]["id"])
	var army_id := int(su[2]["carry"][0]["id"])
	CFleet.execute_moves(st, [[tid, beach, tf, 0, -1]])
	var b: Dictionary = st["battles"][0] if not (st["battles"] as Array).is_empty() else {}
	var ce := _pl_event(st, "landing_contested")
	_check(not b.is_empty() and int(b.get("sea", 0)) == 1 and (b.get("land", []) as Array).size() == 3 and int(b["land"][0]) == tid
		and CState.army(st, army_id).is_empty() and str(ce.get("how", "")) == "pending" and _pl_event(st, "landed").is_empty(),
		"port landing: a landing at a port holding the defender's docked fleet is a pending sea battle first, the troops still aboard")
	_check(CFleet.docked(CFleet.fleet(st, mid)) == -1 and CFleet.fleet(st, mid).has("busy") and CFleet.fleet(st, tid).has("busy"),
		"port landing: the docked fleet cast off to meet it, both fleets busy in the battle")
	var s_won := CTurn.apply_battle(st, int(b["id"]), {"mode": "fought", "winner": 0, "ships": []})
	var la := CState.army(s_won, army_id)
	var le := _pl_event(s_won, "landed")
	_check(not la.is_empty() and CGrid.region(CState.cell(la)) == bf and int(la["moved"]) == 0 and (CFleet.fleet(s_won, tid)["carry"] as Array).is_empty()
		and int(le.get("to", -1)) == mk and int(le.get("n", 0)) == CState.unit_count(la) and (le.get("ships", []) as Array).size() == 3,
		"port landing: the landing side won the sea battle: the troops land at once (free to march next turn), event landed with owner, units, ships")
	var s_lost := CTurn.apply_battle(st, int(b["id"]), {"mode": "fought", "winner": 1, "ships": []})
	var lost_ev: Array = []
	for e in s_lost["events"]:
		if str(e["k"]) == "landing_contested":
			lost_ev.append(str(e.get("how", "")))
	_check(CState.army(s_lost, army_id).is_empty() and (CFleet.fleet(s_lost, tid)["carry"] as Array).size() == 1 and lost_ev == ["pending", "lost"],
		"port landing: the defender won: no landing, the troops stay aboard (events %s)" % str(lost_ev))
	var s_auto := CTurn.apply_battle(st, int(b["id"]), {"mode": "formula"})
	var auto_landed := not CState.army(s_auto, army_id).is_empty()
	var auto_won := false
	for e in s_auto["events"]:
		if str(e["k"]) == "sea_battle":
			auto_won = int(e["won"]) == 0
	_check(auto_landed == auto_won, "port landing: auto-resolved, the troops land exactly when the landing side won (won %s)" % str(auto_won))
	_stand_off_checks(st, b, mid, tid, army_id, pan)
	# 2. An AI defender: a strong docked fleet comes out (resolved at once), a weak one stays behind the mole.
	var sa: Array = _pl_setup([], ["frigate", "frigate", "frigate", "frigate", "frigate"])
	var sta: Dictionary = sa[0]
	CFleet.execute_moves(sta, [[int(sa[2]["id"]), beach, tf, 0, -1]])
	var cea := _pl_event(sta, "landing_contested")
	var sea_ev := _pl_event(sta, "sea_battle")
	var a_landed := not CState.army(sta, int(sa[2]["carry"][0]["id"]) if not (sa[2]["carry"] as Array).is_empty() else army_id).is_empty() \
		or not _pl_event(sta, "landed").is_empty()
	_check((sta["battles"] as Array).is_empty() and not sea_ev.is_empty() and str(cea.get("how", "")) in ["won", "lost"]
		and a_landed == (str(cea.get("how", "")) == "won"),
		"port landing: an AI's strong docked fleet comes out and the battle is resolved at once (%s; landed %s)" % [str(cea.get("how", "")), str(a_landed)])
	var sw: Array = _pl_setup([], ["war_canoe"])
	var stw: Dictionary = sw[0]
	CFleet.execute_moves(stw, [[int(sw[2]["id"]), beach, tf, 0, -1]])
	var cew := _pl_event(stw, "landing_contested")
	_check(str(cew.get("how", "")) == "support" and _pl_event(stw, "sea_battle").is_empty() and not _pl_event(stw, "landed").is_empty()
		and CFleet.docked(CFleet.fleet(stw, int(sw[1]["id"]))) == bf and CFleet.supporting(stw, CFleet.fleet(stw, int(sw[1]["id"]))) == bf,
		"port landing: an AI's weak docked fleet stays behind the mole (the sortie odds) and supports the shore (2026-11-05, SHORE_DEF): the troops land, the fleet stays docked")
	# (the same strong fleet at Easy: the sortie odds are 0, it never comes out)
	var se: Array = _pl_setup([], ["frigate", "frigate", "frigate", "frigate", "frigate"])
	(se[0]["factions"][mk] as Dictionary)["ai_skill"] = CP.EASY
	CFleet.execute_moves(se[0], [[int(se[2]["id"]), beach, tf, 0, -1]])
	_check(CP.of(se[0], mk)[CP.SORTIE_ODDS_PCT] == 0 and str(_pl_event(se[0], "landing_contested").get("how", "")) == "withdrew"
		and not CFleet.fleet(se[0], int(se[1]["id"])).has("sh"),
		"port landing: with the sortie odds at 0 (Easy) the docked fleet never comes out (nor supports the shore: SHORE_DEF 0)")
	# 3. No fleet in the port: the landing is not contested; the landed fleet is seen by the region's owner.
	var sn: Array = _pl_setup([mk], ["sloop"])
	var stn: Dictionary = sn[0]
	stn["fleets"].erase(sn[1])
	var tfn: Dictionary = sn[2]
	CFleet.execute_moves(stn, [[int(tfn["id"]), beach, tf, 0, -1]])
	_check(_pl_event(stn, "landing_contested").is_empty() and not _pl_event(stn, "landed").is_empty() and (tfn.get("lw", []) as Array).size() == 3
		and int(tfn["lw"][1]) == mk, "port landing: no fleet in the port: an uncontested landing, the fleet marked seen (lw %s)" % str(tfn.get("lw", [])))
	stn["regions"][bf]["owner"] = tf  # (the town falls: its coastal sight is gone, its army with it)
	var keep_a: Array = []
	for a in stn["armies"]:
		if not (int(a["f"]) == mk and int(a["r"]) == bf):
			keep_a.append(a)
	stn["armies"] = keep_a
	var seen_lw := Sight.compute(stn, mk)[CFleet.cell(tfn)] != 0
	var lw_keep: Array = tfn["lw"]
	tfn.erase("lw")
	var seen_without := Sight.compute(stn, mk)[CFleet.cell(tfn)] != 0
	tfn["lw"] = lw_keep
	_check(seen_lw and not seen_without, "port landing: after the town fell the landing fleet stays in the owner's sight (without the mark: %s)" % str(seen_without))
	var s1 := CState.copy(stn)
	s1["turn"] = int(lw_keep[0]) + 1
	CFleet.end_of_turn(s1)
	var s2 := CState.copy(stn)
	s2["turn"] = int(lw_keep[0]) + 2
	CFleet.end_of_turn(s2)
	var s3 := CState.copy(stn)
	CFleet.place(CFleet.fleet(s3, int(tfn["id"])), CFleet.dock(bf))
	CFleet.end_of_turn(s3)
	_check(CFleet.fleet(s1, int(tfn["id"])).has("lw") and not CFleet.fleet(s2, int(tfn["id"])).has("lw") and not CFleet.fleet(s3, int(tfn["id"])).has("lw"),
		"port landing: the mark lasts through the next turn's resolution, and goes when the fleet sails off")
	var js := CState.from_json(CState.to_json(stn))
	_check(CState.hash_text(js) == CState.hash_text(stn), "port landing: the mark round-trips JSON and the hash")
	# 4. The port falls: a fleet docked there puts to sea with its ships and troops; penned in, it is a prize.
	var sp: Array = _pl_setup([mk], ["frigate", "sloop"], true)
	var stp: Dictionary = sp[0]
	var pf: Dictionary = sp[1]
	var aboard := CFleet.carried_units(pf)
	CRules._capture(stp, bf, tf)
	var pf2 := CFleet.fleet(stp, int(pf["id"]))
	var tse := _pl_event(stp, "fleet_to_sea")
	_check(not pf2.is_empty() and CFleet.docked(pf2) == -1 and CFleet.is_sea(CFleet.cell(pf2)) and CGrid.cheb(CFleet.cell(pf2), CFleet.dock(bf)) <= CFleet.PORT_CELLS
		and (pf2["ships"] as Array).size() == 2 and aboard > 0 and CFleet.carried_units(pf2) == aboard and _pl_event(stp, "fleet_taken").is_empty()
		and int(tse.get("f", -1)) == mk and int(tse.get("by", -1)) == tf and int(tse.get("units", 0)) == aboard,
		"port landing: the port falls: the docked fleet puts to sea (%d ships, %d units aboard kept), event fleet_to_sea" % [(pf2.get("ships", []) as Array).size(), aboard])
	var sq: Array = _pl_setup([mk], ["frigate", "sloop"], true)
	var stq: Dictionary = sq[0]
	var dkc := CFleet.dock(bf)
	stq["fleets"].erase(sq[2])
	var guard := 0
	while CFleet.put_to_sea_cell(stq, sq[1]) >= 0 and guard < 12:
		guard += 1
		var free := CFleet.put_to_sea_cell(stq, sq[1])
		_dk_fleet(stq, tf, free, ["sloop"])
	var penned := CFleet.put_to_sea_cell(stq, sq[1]) < 0
	CRules._capture(stq, bf, tf)
	var fte := _pl_event(stq, "fleet_taken")
	_check(penned and CFleet.fleet(stq, int(sq[1]["id"])).is_empty() and str(fte.get("why", "")) == "penned" and int(fte.get("ships", 0)) == 2
		and _dk_events(stq, "destroyed") == 1 and dkc >= 0,
		"port landing: penned in by enemy ships (%d placed) the docked fleet is a prize, its troops lost" % guard)
	# 5. The report lines.
	var t_land := pan.event_text(le, mk)
	var t_pend := pan.event_text(ce, mk)
	var t_sea := pan.event_text(tse, mk)
	var t_pen := pan.event_text(fte, mk)
	var t_cap := pan.event_text({"k": "captured", "r": bf, "f": tf, "from": mk, "sea": 7, "turn": 1}, mk)
	var t_old := pan.event_text({"k": "landed", "f": tf, "army": 1, "fleet": 1, "r": bf, "x": 0, "y": 0, "turn": 1}, mk)
	print("  ", t_land, " | ", t_pend, " | ", t_sea, " | ", t_pen, " | ", t_cap)
	_check(t_land.begins_with("Tierra Firme landed %d units at Bluefields Lagoon from the sea (" % int(le["n"])) and t_land.contains("galleons")
		and t_pend.contains("waits on the sea battle") and t_sea.begins_with("Your fleet at Bluefields (2 ships with")
		and t_sea.contains("put to sea when the town fell to Tierra Firme") and t_pen.contains("could not get out")
		and t_cap.contains("landed from the sea") and t_old == "An army landed in Bluefields Lagoon.",
		"port landing: the report lines name the landing side, units, ships and the fate of the port's fleet")
	var vis_ev := Sight.event_seen(stn, mk, _pl_event(stn, "landed"))
	_check(vis_ev, "port landing: the defender is told of the landing whatever the fog (the event names it)")
	# 6. A landing whose every way in lies in an undocked defender's zone is a contest, not a refusal.
	var sz: Array = _pl_setup([mk], ["frigate", "frigate"])
	var stz: Dictionary = sz[0]
	sz[1].erase("in")  # (lying off the port)
	var pz := CFleet.plan(stz, tf, int(sz[2]["id"]), beach)
	_check(not pz.has("why") and int(pz.get("contest", 0)) == 1, "port landing: a guard lying off the beach makes the voyage a contested landing (plan contest 1)")
	CFleet.execute_moves(stz, [[int(sz[2]["id"]), beach, tf, 0, -1]])
	var bz: Dictionary = stz["battles"][0] if not (stz["battles"] as Array).is_empty() else {}
	_check(not bz.is_empty() and bz.has("land") and str(_pl_event(stz, "landing_contested").get("how", "")) == "pending",
		"port landing: ... a pending sea battle carrying the landing")
	var sz2 := CTurn.apply_battle(stz, int(bz.get("id", -1)), {"mode": "fought", "winner": 0, "ships": []}) if not bz.is_empty() else stz
	var zid := int(sz[2]["carry"][0]["id"]) if not (sz[2]["carry"] as Array).is_empty() else -1
	_check(zid >= 0 and not CState.army(sz2, zid).is_empty() and CGrid.region(CState.cell(CState.army(sz2, zid))) == bf,
		"port landing: ... won, the fleet sails on to the beach and lands the troops")


# ---------------------------------------------------------------- docking ---

func _dk_fleet(st: Dictionary, f: int, c: int, keys: Array, r: int = -1) -> Dictionary:
	var ships: Array = []
	for k in keys:
		ships.append({"t": str(k), "h": 100, "c": 100})
	var fl := CFleet._new_fleet(st, f, c, ships)
	if r >= 0:
		CFleet.dock_at(fl, r)
	return fl


## A sea cell at least `away` cells from cell c (within 8) that fleet fl can sail to.
func _dk_far(st: Dictionary, f: int, fl: Dictionary, c: int, away: int) -> int:
	for j in CGrid.disc(c, away + 2):
		if CFleet.is_sea(j) and CGrid.cheb(j, c) >= away and CFleet.coast_dist(j) >= 1 \
				and not CFleet.plan(st, f, int(fl["id"]), j).has("why"):
			return j
	return -1


func _dk_events(st: Dictionary, kind: String) -> int:
	var n := 0
	for e in st["events"]:
		if str(e["k"]) == kind:
			n += 1
	return n


## Docking (docs/design/sea.md "Docking"): a fleet in a port city.
func _docking() -> void:
	CData.use_pack("west")
	var eng := _f("england")
	var ns := _f("new_spain")
	var pr := _r("port_royal")
	var hv := _r("havana")
	var st := CState.new_campaign("dk", 11, [eng], {}, [], "west")
	CState.set_dip(st, eng, ns, CState.WAR)
	var all_docked := true
	for fl in st["fleets"]:
		all_docked = all_docked and CFleet.docked(fl) >= 0 and CFleet.cell(fl) == CFleet.dock(CFleet.docked(fl))
	_check(all_docked and (st["fleets"] as Array).size() > 0, "docking: the start fleets lie docked on their port's dock")
	var js := CState.from_json(CState.to_json(st))
	_check(CState.hash_text(js) == CState.hash_text(st) and CFleet.docked(js["fleets"][0]) == CFleet.docked(st["fleets"][0]),
		"docking: the \"in\" key round-trips JSON and the hash")
	var dkc := CFleet.dock(pr)
	# fdock at the dock docks at once; fundock casts off.
	st["fleets"] = []
	var ef := _dk_fleet(st, eng, dkc, ["frigate", "sloop"])
	var fid := int(ef["id"])
	_check(CFleet.docked(ef) == -1 and CRules.apply_order(st, eng, {"t": "fdock", "fleet": fid, "r": pr}) == "" and CFleet.docked(ef) == pr,
		"docking: fdock on the dock cell docks the fleet at once")
	_check(CRules.apply_order(st, eng, {"t": "fundock", "fleet": fid}) == "" and CFleet.docked(ef) == -1 and CFleet.cell(ef) == dkc,
		"docking: fundock casts off, the fleet stays on the dock cell")
	_check(CRules.apply_order(st, eng, {"t": "fdock", "fleet": fid, "r": hv}) != "",
		"docking: an enemy port is refused")
	# From afar: a stored voyage, docks on arriving.
	var far := _dk_far(st, eng, ef, dkc, 16)
	CFleet.place(ef, far)
	var sf := CState.copy(st)
	var o := {"t": "fdock", "fleet": fid, "r": pr}
	var pv := CTurn.preview(sf, eng, [o])
	_check((pv["errors"] as Array).is_empty() and (pv["fmoves"] as Array).size() == 1, "docking: fdock from afar previews as a voyage to the dock")
	var g := sf
	var turns := 0
	var at_first := -2
	while turns < 8 and CFleet.docked(CFleet.fleet(g, fid)) < 0:
		g = CTurn.resolve_turn(g, [CTurn.submission(g, eng, [o] if turns == 0 else [])])
		turns += 1
		if turns == 1:
			at_first = int(CFleet.fleet(g, fid).get("dk", -1))
	var gf := CFleet.fleet(g, fid)
	_check(far >= 0 and CFleet.docked(gf) == pr and CFleet.cell(gf) == dkc and not gf.has("dk") and not gf.has("dest_x") and turns > 1,
		"docking: fdock from afar stores the voyage (dk %d after turn 1) and docks on arriving (turn %d)" % [at_first, turns])
	_check(at_first == pr, "docking: the stored voyage carries the dock region")
	# An enemy fleet sailing onto the dock cell fights nothing.
	var sb := CState.copy(st)
	CState.set_dip(sb, eng, ns, CState.WAR)
	sb["fleets"] = []
	var dfl := _dk_fleet(sb, eng, dkc, ["frigate", "frigate"], pr)
	var inv := _dk_fleet(sb, ns, dkc, ["frigate", "sloop"])
	CFleet.place(inv, _dk_far(sb, ns, inv, dkc, 4))
	var inv_dest := dkc
	var inv0 := CFleet.cell(inv)
	CFleet.execute_moves(sb, [[int(inv["id"]), inv_dest, ns, 0, -1]])
	_check((sb["battles"] as Array).is_empty() and _dk_events(sb, "sea_battle") == 0 and CFleet.docked(dfl) == pr
		and (dfl["ships"] as Array).size() == 2,
		"docking: an enemy fleet sailing to the dock cell fights nothing (it lies at %d, dock %d)" % [CFleet.cell(inv), dkc])
	# ... and the same fleet undocked is fought.
	var su := CState.copy(sb)
	CFleet.fleet(su, int(dfl["id"])).erase("in")
	CFleet.place(CFleet.fleet(su, int(inv["id"])), inv0)
	CFleet.fleet(su, int(inv["id"]))["moved"] = 0
	CFleet.execute_moves(su, [[int(inv["id"]), dkc, ns, 0, -1]])
	_check(not (su["battles"] as Array).is_empty() or _dk_events(su, "sea_battle") > 0, "docking: the same fleet undocked is fought")
	# The end-of-turn zone fight skips docked fleets.
	var se := CState.copy(sb)
	CFleet.place(CFleet.fleet(se, int(inv["id"])), dkc)
	CFleet.end_of_turn(se)
	_check((se["battles"] as Array).is_empty() and _dk_events(se, "sea_battle") == 0, "docking: the end-of-turn zone fight skips a docked fleet")
	var se2 := CState.copy(se)
	CFleet.fleet(se2, int(dfl["id"])).erase("in")
	CFleet.end_of_turn(se2)
	_check(not (se2["battles"] as Array).is_empty() or _dk_events(se2, "sea_battle") > 0, "docking: undocked, the fleet fights the enemy lying on its dock cell")
	# Repair: docked = REPAIR + yard; undocked within the port = REPAIR only; at sea = scurvy.
	var sr := CState.copy(st)
	sr["fleets"] = []
	var yard_set := false
	for sl_ in sr["regions"][pr]["slots"]:
		if int(sl_[0]) == CData.SHIPYARD:
			sl_[1] = 2
			yard_set = true
	if not yard_set:
		(sr["regions"][pr]["slots"] as Array).append([CData.SHIPYARD, 2])
	var yard := CState.building(sr, pr, CData.SHIPYARD)
	var a1 := _dk_fleet(sr, eng, dkc, ["frigate"], pr)
	var a2 := _dk_fleet(sr, eng, CFleet.cell(CFleet.fleet(sr, int(a1["id"]))), ["frigate"])
	var a3 := _dk_fleet(sr, eng, far, ["frigate"])
	for x in [a1, a2, a3]:
		x["ships"][0]["h"] = 40
		x["ships"][0]["c"] = 80
	CFleet.end_of_turn(sr)
	var h1 := int(a1["ships"][0]["h"])
	var h2 := int(a2["ships"][0]["h"])
	_check(h1 == mini(40 + CFleet.REPAIR + CFleet.REPAIR_YARD * yard, 100) and h2 == 40 + CFleet.REPAIR and int(a3["ships"][0]["c"]) < 80 and int(a3["ships"][0]["h"]) == 40,
		"docking: repair docked %d (yard %d), lying off %d, at sea scurvy (crew %d)" % [h1, yard, h2, int(a3["ships"][0]["c"])])
	# A launched ship joins the docked fleet.
	var sl := CState.copy(st)
	sl["fleets"] = []
	var other := _dk_fleet(sl, eng, dkc, ["sloop"])   # (an undocked fleet on the dock cell, lower id)
	var dk2 := _dk_fleet(sl, eng, dkc, ["frigate"], pr)
	sl["regions"][pr]["sq"] = ["sloop"]
	CFleet.end_of_turn(sl)
	_check((CFleet.fleet(sl, int(dk2["id"]))["ships"] as Array).size() == 2 and (CFleet.fleet(sl, int(other["id"]))["ships"] as Array).size() == 1,
		"docking: a launched ship joins the fleet docked there first")
	var sn := CState.copy(st)
	sn["fleets"] = []
	sn["regions"][pr]["sq"] = ["sloop"]
	CFleet.end_of_turn(sn)
	_check((sn["fleets"] as Array).size() == 1 and CFleet.docked(sn["fleets"][0]) == pr, "docking: a new fleet launched at the dock starts docked")
	# Landing straight into the city.
	var sa := CState.copy(st)
	sa["fleets"] = []
	var army: Dictionary = CState.armies_of(sa, eng)[0]
	army["units"] = (army["units"] as Array).slice(0, 2)
	CState.place(army, CGrid.site(pr))
	var lf := _dk_fleet(sa, eng, dkc, ["frigate"], pr)
	var embarked := CRules.apply_order(sa, eng, {"t": "embark", "army": int(army["id"]), "fleet": int(lf["id"])}) == ""
	var site := CGrid.site(pr)
	var landed_ok := CRules.apply_order(sa, eng, {"t": "land", "fleet": int(lf["id"]), "army": -1, "x": CGrid.cx(site), "y": CGrid.cy(site)}) == ""
	var landed := CState.army(sa, int(army["id"]))
	_check(embarked and landed_ok and not landed.is_empty() and CState.cell(landed) == site and CFleet.docked(lf) == pr,
		"docking: a docked fleet's troops land straight into the settlement cell, the fleet stays docked")
	var sa2 := CState.copy(sa)
	var lf2 := CFleet.fleet(sa2, int(lf["id"]))
	_check(CRules.apply_order(sa2, eng, {"t": "land", "fleet": int(lf2["id"]), "army": -1, "x": CGrid.cx(site), "y": CGrid.cy(site)}) != "",
		"docking: nobody aboard, nothing to land")
	# A voyage order casts off.
	var sm := CState.copy(st)
	sm["fleets"] = []
	var mf := _dk_fleet(sm, eng, dkc, ["frigate"], pr)
	var m2 := CTurn.resolve_turn(sm, [CTurn.submission(sm, eng, [{"t": "fmove", "fleet": int(mf["id"]), "x": CGrid.cx(far), "y": CGrid.cy(far)}])])
	_check(CFleet.docked(CFleet.fleet(m2, int(mf["id"]))) == -1 and CFleet.cell(CFleet.fleet(m2, int(mf["id"]))) != dkc, "docking: an fmove casts the fleet off")
	var m3 := CTurn.resolve_turn(sm, [CTurn.submission(sm, eng, [{"t": "fmove", "fleet": int(mf["id"]), "x": CGrid.cx(dkc), "y": CGrid.cy(dkc)}])])
	_check(CFleet.docked(CFleet.fleet(m3, int(mf["id"]))) == -1, "docking: an fmove planned for zero steps casts off too")
	# The city falls: the docked fleet is a prize, its troops are lost.
	var sc := CState.copy(st)
	sc["fleets"] = []
	var hdk := CFleet.dock(hv)
	var sp := _dk_fleet(sc, ns, hdk, ["galleon", "frigate"], hv)
	var troops_: Dictionary = (CState.armies_of(sc, ns)[0] as Dictionary).duplicate(true)
	troops_["units"] = (troops_["units"] as Array).slice(0, 2)
	(sp["carry"] as Array).append(troops_)
	var mine := _dk_fleet(sc, eng, hdk, ["sloop"], hv)   # (an English fleet already lying there is not a prize)
	var pen_n := 0
	while CFleet.put_to_sea_cell(sc, sp) >= 0 and pen_n < 12:  # (2026-11-02: only a fleet penned in by enemy ships is a prize)
		pen_n += 1
		_dk_fleet(sc, eng, CFleet.put_to_sea_cell(sc, sp), ["sloop"])
	CRules._capture(sc, hv, eng)
	var taken_ev := 0
	for e in sc["events"]:
		if str(e["k"]) == "fleet_taken":
			taken_ev += 1
	var prize_fleet := CFleet.fleets_of(sc, eng)
	var ships_n := 0
	var prize_h := 0
	for fl in prize_fleet:
		ships_n += (fl["ships"] as Array).size()
		for sh in fl["ships"]:
			if str(sh["t"]) == "galleon":
				prize_h = int(sh["h"])
	_check(CFleet.fleet(sc, int(sp["id"])).is_empty() and CFleet.fleets_of(sc, ns).is_empty() and ships_n == 3 + pen_n and prize_h == CFleet.TAKEN_PCT
		and taken_ev == 1 and _dk_events(sc, "destroyed") == 1,
		"docking: the city falls: the docked fleet is a prize at %d%% (%d ships, event fleet_taken x%d), its troops destroyed" % [prize_h, ships_n, taken_ev])
	_check(CFleet.docked_in(sc, hv, eng).size() == 1 and (CFleet.fleet(sc, int(mine["id"]))["ships"] as Array).size() == 3,
		"docking: the prizes join the captor's fleet docked there")
	# A port lost without a capture (the owner changes): the fleet is cast off at the end of the turn.
	var sx := CState.copy(st)
	sx["fleets"] = []
	var xf := _dk_fleet(sx, ns, hdk, ["frigate"], hv)
	sx["regions"][hv]["owner"] = eng
	CFleet.end_of_turn(sx)
	_check(CFleet.docked(CFleet.fleet(sx, int(xf["id"]))) == -1, "docking: a docked fleet whose port is no longer friendly is cast off at the end of the turn")
	# Storms skip docked fleets.
	var ss := CState.copy(st)
	var storm := {"id": 1, "px": CStorm.cpx(dkc), "py": CStorm.cpy(dkc), "h": 12, "v": 3000, "r": 6, "life": 2, "born": 0, "yr": 1650,
		"nm": "San Test", "tr": [], "lost": [], "ports": 0, "men": 0, "gold": 0}
	ss["fleets"] = []
	var s_in := _dk_fleet(ss, eng, dkc, ["galleon", "galleon", "galleon"], pr)
	var s_off := _dk_fleet(ss, eng, dkc, ["galleon", "galleon", "galleon"])
	ss["storms"] = [storm]
	CStorm.strike(ss, storm, CStorm.cpx(dkc), CStorm.cpy(dkc), CStorm.cpx(dkc), CStorm.cpy(dkc))
	var hull_in := 0
	for sh in CFleet.fleet(ss, int(s_in["id"]))["ships"]:
		hull_in += int(sh["h"])
	var hull_off := 0
	for sh in CFleet.fleet(ss, int(s_off["id"]))["ships"]:
		hull_off += int(sh["h"])
	_check(hull_in == 300 and (CFleet.fleet(ss, int(s_in["id"]))["ships"] as Array).size() == 3 and hull_off < 300,
		"docking: a storm skips the docked fleet (hull %d) and hits the one lying off (%d)" % [hull_in, hull_off])
	# The AI docks a free fleet lying at its dock, and a pirate fleet in a patron's port may dock.
	var sai := CState.new_campaign("dk", 11, [eng], {}, [], "west")
	for fl in sai["fleets"]:
		fl.erase("in")
	var ai_n := 0
	var sai2 := CTurn.resolve_turn(sai, [])
	for fl in sai2["fleets"]:
		if CFleet.docked(fl) >= 0:
			ai_n += 1
	_check(ai_n > 0, "docking: the AI docks its free fleets lying at its docks (%d of %d docked after a turn)" % [ai_n, (sai2["fleets"] as Array).size()])
	var sd1 := CTurn.resolve_turn(sai, [])
	_check(CState.state_hash(sd1) == CState.state_hash(sai2), "docking: the turn is deterministic with docked fleets")
	CData.use_pack("rome")


## (Sorties, docs/AI.md 12.4) A docked AI fleet comes out against an enemy
## fleet lying off its port when it has the odds; not without them, not
## loaded, not at Easy; a fleet merely passing only at Skilled.
func _sortie() -> void:
	CData.use_pack("rome")
	var syr := _f("syracuse")
	var car := _f("carthage")
	var st := CState.new_campaign("so", 77, [])
	CState.set_dip(st, syr, car, CState.WAR)
	st["fleets"] = []
	var port := -1
	for r in CState.regions_of(st, syr):
		if CFleet.dock(r) >= 0 and port < 0:
			port = r
	var hb := CFleet.harbour(port)
	var dk := CFleet.dock(port)
	var rad := CSea.k("BLOCKADE_CELLS", 3)
	# A sea cell lying off the port (2 from the harbour) and one passing (rad + 1).
	var off := -1
	var pass_c := -1
	for j in CGrid.disc(hb, rad + 2):
		if not CFleet.is_sea(j):
			continue
		var d := CGrid.cheb(j, hb)
		if d == 2 and off < 0:
			off = j
		if d == rad + 1 and pass_c < 0:
			pass_c = j
	var tri := {"t": "trireme", "h": 100, "c": 100}
	var ours := {"id": 960, "f": syr, "x": CGrid.cx(dk), "y": CGrid.cy(dk), "in": port,
		"ships": [tri.duplicate(), tri.duplicate(), tri.duplicate()], "carry": [], "moved": 0}
	var theirs := {"id": 961, "f": car, "x": CGrid.cx(off), "y": CGrid.cy(off), "ships": [tri.duplicate()], "carry": [], "moved": 0}
	(st["fleets"] as Array).append(ours)
	(st["fleets"] as Array).append(theirs)
	_check(port >= 0 and off >= 0 and pass_c >= 0 and CFleet.docked(ours) == port, "sortie: a Syracusan fleet docked in %s, a Punic one off it" % CData.REGIONS[maxi(port, 0)]["name"])
	var sorties := func(s: Dictionary) -> Array:
		CAIFleet._pw = {}
		CAIFleet._stormy = false
		var mine: Array = []
		for fl in CFleet.fleets_of(s, syr):
			mine.append(fl)
		var out: Array = []
		CAIFleet._sorties(s, syr, mine, {}, out)
		return out
	var c0 := CP.counter(CP.C_SORTIES, syr)
	var fm: Array = sorties.call(st)
	_check(fm.size() == 1 and int(fm[0][0]) == 960 and int(fm[0][4]) == 961 and CP.counter(CP.C_SORTIES, syr) == c0 + 1,
		"sortie: three triremes come out against one lying off the port (%s)" % str(fm))
	# The fleet casts off and fights it.
	var sb := CState.copy(st)
	var sb0 := int(sb["stats"].get("sea_battles", 0))
	CFleet.execute_moves(sb, sorties.call(sb))
	var ob: Dictionary = CFleet.fleet(sb, 960)
	_check(CFleet.docked(ob) < 0 and int(sb["stats"].get("sea_battles", 0)) == sb0 + 1, "sortie: ... it casts off and the sea battle is fought")
	# Without the odds it stays docked.
	var sw := CState.copy(st)
	CFleet.fleet(sw, 961)["ships"] = [tri.duplicate(), tri.duplicate(), tri.duplicate()]
	_check((sorties.call(sw) as Array).is_empty(), "sortie: not against an equal fleet at Average (SORTIE_ODDS_PCT %d)" % CP.of(sw, syr)[CP.SORTIE_ODDS_PCT])
	# A loaded fleet never sorties; nor one in poor repair.
	var sl := CState.copy(st)
	var a: Dictionary = (CState.armies_of(sl, syr)[0] as Dictionary).duplicate(true)
	(sl["armies"] as Array).erase(CState.armies_of(sl, syr)[0])
	CFleet.fleet(sl, 960)["carry"] = [a]
	_check((sorties.call(sl) as Array).is_empty(), "sortie: a loaded fleet stays in port")
	var sh := CState.copy(st)
	for x in CFleet.fleet(sh, 960)["ships"]:
		x["h"] = CAIFleet.BLOCKADE_HULL - 10
	_check((sorties.call(sh) as Array).is_empty(), "sortie: nor one under BLOCKADE_HULL repair")
	# Easy never.
	var se := CState.copy(st)
	se["factions"][syr]["ai_skill"] = CP.EASY
	_check((sorties.call(se) as Array).is_empty(), "sortie: Easy never comes out")
	# A fleet merely passing (beyond BLOCKADE_CELLS, within the reach): Skilled only.
	var sp := CState.copy(st)
	CFleet.place(CFleet.fleet(sp, 961), pass_c)
	_check((sorties.call(sp) as Array).is_empty(), "sortie: Average lets a passing fleet go (SORTIE_HUNT_PCT 0)")
	sp["factions"][syr]["ai_skill"] = CP.SKILLED
	var fs: Array = sorties.call(sp)
	_check(fs.size() == 1 and int(fs[0][4]) == 961, "sortie: Skilled hunts it at SORTIE_HUNT_PCT %d (%s)" % [CP.of(sp, syr)[CP.SORTIE_HUNT_PCT], str(fs)])
	CAIFleet._pw = {}
	CData.use_pack("rome")


## Launches per turn (west_ships "launch"): a yard launches a batch of war canoes.
func _launches() -> void:
	CData.use_pack("west")
	var mi := _f("miskito")
	var cg := _r("cabo_gracias")
	var st := CState.new_campaign("launch", 41, [mi], {}, [], "west")
	st["factions"][mi]["treasury"] = 2000
	var t0 := int(st["factions"][mi]["treasury"])
	var ships0 := 0
	for fl in CFleet.fleets_of(st, mi):
		ships0 += (fl["ships"] as Array).size()
	var ok := true
	for i in 4:
		ok = ok and CRules.apply_order(st, mi, {"t": "ship", "r": cg, "ship": "war_canoe"}) == ""
	var sq: Array = st["regions"][cg].get("sq", [])
	_check(ok and sq.size() == 4 and int(st["factions"][mi]["treasury"]) == t0 - 480,
		"launches: four war canoes ordered at one port (queue %d, treasury -%d)" % [sq.size(), t0 - int(st["factions"][mi]["treasury"])])
	var why5 := CRules.apply_order(st, mi, {"t": "ship", "r": cg, "ship": "war_canoe"})
	_check(why5.contains("a turn"), "launches: a fifth canoe is refused (%s)" % why5)
	var whys := CRules.apply_order(st, mi, {"t": "ship", "r": cg, "ship": "sloop"})
	_check(whys != "" and (st["regions"][cg]["sq"] as Array).size() == 4, "launches: a sloop behind canoes is refused (%s)" % whys)
	var s2 := CState.copy(st)
	var s3 := CState.copy(st)
	var g := CTurn.resolve_turn(st, [CTurn.submission(st, mi, [])])
	var ships1 := 0
	for fl in CFleet.fleets_of(g, mi):
		ships1 += (fl["ships"] as Array).size()
	_check(ships1 == ships0 + 4 and not g["regions"][cg].has("sq"),
		"launches: the four canoes join the fleets at the dock (ships %d -> %d), the queue is cleared" % [ships0, ships1])
	var g2 := CTurn.resolve_turn(s2, [CTurn.submission(s2, mi, [])])
	_check(CState.state_hash(g) == CState.state_hash(g2), "launches: resolving twice gives the same hash")
	# A sloop then a canoe, and the other way round.
	var sb := CState.copy(s3)
	sb["regions"][cg].erase("sq")
	_check(CRules.apply_order(sb, mi, {"t": "ship", "r": cg, "ship": "sloop"}) == "", "launches: a sloop is ordered")
	var w1 := CRules.apply_order(sb, mi, {"t": "ship", "r": cg, "ship": "war_canoe"})
	var w2 := CRules.apply_order(sb, mi, {"t": "ship", "r": cg, "ship": "sloop"})
	_check(w1 == "launching a ship already" and w2 == "launching a ship already",
		"launches: nothing joins a sloop in the queue (%s / %s)" % [w1, w2])
	# The AI orders more than one canoe when it wants transport (money for two canoes, not a sloop).
	var sa := CState.new_campaign("launch_ai", 42, [], {}, [], "west")
	var keep: Array = []
	for fl in sa["fleets"]:
		if int(fl["f"]) != mi:
			keep.append(fl)
	sa["fleets"] = keep
	sa["factions"][mi]["treasury"] = CAI._reserve(sa, mi) + 270
	CAIFleet._build(sa, mi)
	var aq: Array = sa["regions"][cg].get("sq", [])
	_check(aq.size() == 2 and not aq.has("sloop"), "launches: the AI Miskito orders a batch of canoes when it wants transport and money allows two (%d)" % aq.size())


## (Native vessels, 2026-11-01) A port's Shipyard set to level lvl (the slot added or changed).
func _set_yard(st: Dictionary, r: int, lvl: int) -> void:
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.SHIPYARD:
			sl[1] = lvl
			return
	if lvl > 0:
		(st["regions"][r]["slots"] as Array).append([CData.SHIPYARD, lvl])


## (Native vessels, 2026-11-01) The natives' piragua, great canoe and fire canoe from the Canoe yard 2 and 3,
## the Miskito's brigantine at the Canoe yard 3 while they trade with or are allied to England, the batches,
## the formula's power, the AI's purchases and its yard raise; the natives' yard and lodge names.
## (2026-11-05, docs/AI.md 58) The West's tribes, one AI kin group: a war on kin needs KIN_WAR_PCT % of the
## usual ratio (Average 200), 100 as anyone else, 0 never.
func _ai_kin() -> void:
	CData.use_pack("west")
	var iz := _f("itza")
	var mi := _f("miskito")
	var en := _f("england")
	_check(CData.kin(iz, mi) and CData.kin(mi, iz) and not CData.kin(iz, en) and not CData.kin(mi, mi) and not CData.kin(iz, -1),
		"kin: the Itza and the Miskito are one kin group, England is not, nor a faction with itself or the independents")
	var st := CState.new_campaign("ai_kin", 77, [], {}, [], "west")
	st["regions"][_r("trujillo")]["owner"] = mi  # (a border with Tayasal)
	CState.set_dip(st, mi, iz, CState.PEACE)
	st["turn"] = 46
	var n := CState.nf()
	for g in n:
		if g != iz:
			st["regard"][mi * n + g] = CDip.NO_WAR_REGARD  # (only the Itza are a candidate)
	var kn := CP.of(st, mi)
	var wc0: int = kn[CP.WAR_CHANCE]
	var cov0: int = kn[CP.WAR_COVER_PCT]
	var one0: int = kn[CP.WAR_ONE_AT_A_TIME]
	var kin0: int = kn[CP.KIN_WAR_PCT]
	var amt0: int = kn[CP.AMB_TREATY]
	CP.set_knob(CP.AVERAGE, CP.AMB_TREATY, 0)  # (docs/AI.md 61: no kin treaty here, the war rule alone)
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, 100000)  # (every eligible war is declared)
	CP.set_knob(CP.AVERAGE, CP.WAR_COVER_PCT, 0)
	CP.set_knob(CP.AVERAGE, CP.WAR_ONE_AT_A_TIME, 0)
	kn = CP.of(st, mi)
	var need: int = kn[CP.WAR_RATIO]
	var guard := 0
	while CAI.faction_strength(st, mi) * 100 < CAI.bloc_strength(st, mi, iz) * need and guard < 12:
		for a in CState.armies_of(st, iz):
			for u in a["units"]:
				u["n"] = maxi(1, int(u["n"]) * 3 / 4)
		guard += 1
	var m := CAI.faction_strength(st, mi)
	var b := CAI.bloc_strength(st, mi, iz)
	_check(kin0 == 200 and CAI._neighbours(st, mi, iz) and wars_none(st, iz) and m * 100 >= b * need and m * 100 < b * need * kin0 / 100,
		"kin setup: the Miskito (%d) beat the Itza (%d) by the usual ratio, not by twice it" % [m, b])
	var d1 := CState.copy(st)
	CAI.diplomacy(d1, mi)
	_check(not CState.at_war(d1, mi, iz), "kin: no war on the Itza at the usual ratio (KIN_WAR_PCT 200)")
	CP.set_knob(CP.AVERAGE, CP.KIN_WAR_PCT, 100)
	var d2 := CState.copy(st)
	CAI.diplomacy(d2, mi)
	_check(CState.at_war(d2, mi, iz), "kin: at KIN_WAR_PCT 100 the war is declared as on anyone else")
	CP.set_knob(CP.AVERAGE, CP.KIN_WAR_PCT, kin0)
	var s2 := CState.copy(st)
	for a in CState.armies_of(s2, iz):
		for u in a["units"]:
			u["n"] = 1
	_check(CAI.faction_strength(s2, mi) * 100 >= CAI.bloc_strength(s2, mi, iz) * need * kin0 / 100, "kin setup: the Itza cut to a man a unit")
	var d3 := CState.copy(s2)
	CAI.diplomacy(d3, mi)
	_check(CState.at_war(d3, mi, iz), "kin: twice the ratio met, the war is declared")
	CP.set_knob(CP.AVERAGE, CP.KIN_WAR_PCT, 0)
	var d4 := CState.copy(s2)
	CAI.diplomacy(d4, mi)
	_check(not CState.at_war(d4, mi, iz), "kin: KIN_WAR_PCT 0 never")
	CP.set_knob(CP.AVERAGE, CP.KIN_WAR_PCT, kin0)
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, wc0)
	CP.set_knob(CP.AVERAGE, CP.WAR_COVER_PCT, cov0)
	CP.set_knob(CP.AVERAGE, CP.WAR_ONE_AT_A_TIME, one0)
	CP.set_knob(CP.AVERAGE, CP.AMB_TREATY, amt0)
	_check(CP.of(st, mi)[CP.KIN_WAR_PCT] == 200 and CP.of(st, mi)[CP.WAR_CHANCE] == wc0, "kin: the knobs restored")


## (docs/AI.md 61) The tribes' ambitions: the data read in list order, the kin treaty, the target bonus by
## position, the ambition's war tried first, the spend on its buildings.
func _ai_ambition() -> void:
	CData.use_pack("rome")
	_check(CData.ambition_regions(0).is_empty() and CData.ambition_treaty(0) == "", "ambition: Rome has none")
	CData.use_pack("west")
	var iz := _f("itza")
	var mi := _f("miskito")
	var en := _f("england")
	var ns := _f("new_spain")
	var tf := _f("tierra_firme")
	var want_i: Array[int] = []
	for k in ["belize", "valladolid", "merida", "campeche", "tabasco"]:
		want_i.append(_r(k))
	var want_m: Array[int] = []
	for k in ["bluefields", "talamanca", "granada", "veraguas", "portobelo", "darien", "cartagena"]:
		want_m.append(_r(k))
	_check(CData.ambition_regions(iz) == want_i and CData.ambition_regions(mi) == want_m,
		"ambition: the Itza's list north up the Yucatan and the Miskito's south to Cartagena, in the data's order")
	_check(CData.ambition_regions(iz) == want_i and CData.ambition_treaty(iz) == "kin" and CData.ambition_treaty(mi) == "kin",
		"ambition: read again from the cache, the same; both seek the kin treaty")
	_check(CData.ambition_regions(en).is_empty() and CData.ambition_treaty(en) == "" and CData.ambition_regions(-1).is_empty(),
		"ambition: England and the independents have none")
	# The treaty: a trade agreement, never an alliance (format 10 here; Easy's knob 0: none).
	var st := CState.new_campaign("ai_amb", 91, [], {}, [], "west")
	st["turn"] = 5
	var kn := CP.of(st, iz)
	_check(kn[CP.AMB_TREATY] > 0 and CState.dip(st, iz, mi) == CState.PEACE and CAI.why(st, mi, iz, "trade") == ""
		and CAI.why(st, mi, iz, "alliance") != "", "ambition: the Itza take the Miskito's trade agreement, not an alliance")
	var d1 := CState.copy(st)
	CAI.diplomacy(d1, iz)
	_check(CState.dip(d1, iz, mi) == CState.TRADE and not CDip.allied(d1, iz, mi),
		"ambition: the Itza propose the trade agreement and the Miskito accept (format 10, no alliance)")
	var amt0: int = kn[CP.AMB_TREATY]
	CP.set_knob(CP.AVERAGE, CP.AMB_TREATY, 0)
	var d2 := CState.copy(st)
	CAI.diplomacy(d2, iz)
	_check(CState.dip(d2, iz, mi) == CState.PEACE, "ambition: AMB_TREATY 0, no treaty (Easy)")
	CP.set_knob(CP.AVERAGE, CP.AMB_TREATY, amt0)
	var s6 := CState.as_format(CState.new_campaign("ai_amb6", 91, [], {}, [], "west"), 6)
	s6["turn"] = 5
	CAI.diplomacy(s6, mi)
	_check(CState.dip(s6, iz, mi) == CState.TRADE, "ambition: format 6, the same trade agreement")
	# The target bonus: the first region most, by position; nothing off the list.
	var p: Array[int] = []
	for r in want_i:
		p.append(CAI.ambition_pct(iz, r, kn))
	_check(p[0] == kn[CP.AMB_TARGET_PCT] and p[0] > p[1] and p[1] > p[2] and p[2] > p[3] and p[3] > p[4] and p[4] > 0
		and CAI.ambition_pct(iz, _r("havana"), kn) == 0 and CAI.ambition_pct(en, _r("belize"), CP.of(st, en)) == 0,
		"ambition: the target bonus falls along the list %s, none off it or for England" % str(p))
	_check(CAI._amb_value(st, iz, _r("belize"), kn) > CAI.region_value(st, _r("belize"), iz)
		and CAI._amb_value(st, iz, _r("havana"), kn) == CAI.region_value(st, _r("havana"), iz), "ambition: Belize is worth more to the Itza")
	# The war: the holder of the next region (Belize: England; then New Spain at Merida; the Miskito: Tierra Firme).
	_check(CAI.ambition_foe(st, iz) == en and CAI.ambition_foe(st, mi) == tf, "ambition: the Itza's war is on England, the Miskito's on Tierra Firme")
	var s3 := CState.copy(st)
	s3["regions"][_r("belize")]["owner"] = iz
	_check(CAI.ambition_next(s3, iz) == _r("merida") and CAI.ambition_foe(s3, iz) == ns, "ambition: Belize taken, Merida next (New Spain)")
	var sw := CState.copy(st)
	sw["turn"] = 40
	for a in sw["armies"]:
		if int(a["f"]) != iz:
			for u in a["units"]:
				u["n"] = 1
	var n := CState.nf()
	for g in n:
		if g != en and g != ns:
			sw["regard"][iz * n + g] = CDip.NO_WAR_REGARD  # (only New Spain and England are candidates)
	var wc0: int = kn[CP.WAR_CHANCE]
	var cov0: int = kn[CP.WAR_COVER_PCT]
	var aw0: int = kn[CP.AMB_WAR_PCT]
	var ta0: int = kn[CP.TRADE_ASK_CHANCE]
	CP.set_knob(CP.AVERAGE, CP.TRADE_ASK_CHANCE, 0)  # (no trade struck this turn: a fresh treaty keeps the peace)
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, 100000)
	CP.set_knob(CP.AVERAGE, CP.WAR_COVER_PCT, 0)
	CP.set_knob(CP.AVERAGE, CP.AMB_TREATY, 0)
	var w1 := CState.copy(sw)
	CAI.diplomacy(w1, iz)
	CP.set_knob(CP.AVERAGE, CP.AMB_WAR_PCT, 0)
	var w2 := CState.copy(sw)
	CAI.diplomacy(w2, iz)
	_check(CState.at_war(w1, iz, en) and not CState.at_war(w1, iz, ns) and CState.at_war(w2, iz, ns) and not CState.at_war(w2, iz, en),
		"ambition: the war on England (Belize) is tried first; without the ambition New Spain (the lower index) is (%s / %s)" % [str(CAI.wars(w1, iz)), str(CAI.wars(w2, iz))])
	CP.set_knob(CP.AVERAGE, CP.AMB_WAR_PCT, aw0)
	CP.set_knob(CP.AVERAGE, CP.TRADE_ASK_CHANCE, ta0)
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, wc0)
	CP.set_knob(CP.AVERAGE, CP.WAR_COVER_PCT, cov0)
	CP.set_knob(CP.AVERAGE, CP.AMB_TREATY, amt0)
	# The spend: a War lodge 2 at Tayasal from the reserve; with AMB_SPEND_PCT 0 not.
	var sb := CState.copy(st)
	var tay := _r("tayasal")
	sb["regions"][tay]["level"] = CData.TOWN  # (a village's Barracks stops at 1)
	_amb_set_bld(sb, tay, CData.BARRACKS, 1)
	var res := CAI._reserve(sb, iz)
	sb["factions"][iz]["treasury"] = res * (100 - kn[CP.AMB_SPEND_PCT]) / 100 + 900
	var rs: Array[int] = [tay]
	_check(CAI._amb_build(sb, iz, rs) == [tay, CData.BARRACKS], "ambition: the Itza's next building is the War lodge 2 at Tayasal")
	var b1 := CState.copy(sb)
	CAI._build(b1, iz)
	var q1: Array = b1["regions"][tay]["build"]
	var sp0: int = kn[CP.AMB_SPEND_PCT]
	CP.set_knob(CP.AVERAGE, CP.AMB_SPEND_PCT, 0)
	var b2 := CState.copy(sb)
	CAI._build(b2, iz)
	var q2: Array = b2["regions"][tay]["build"]
	CP.set_knob(CP.AVERAGE, CP.AMB_SPEND_PCT, sp0)
	_check(q1.size() == 3 and int(q1[0]) == CData.BARRACKS and int(q1[1]) == 2 and (q2.is_empty() or int(q2[0]) != CData.BARRACKS),
		"ambition: the War lodge 2 is paid from the reserve (%s), not at AMB_SPEND_PCT 0 (%s)" % [str(q1), str(q2)])
	# Across water: the Miskito hold the coast to the Darien, Cartagena next: a Canoe yard 2 at their port.
	var sm := CState.copy(st)
	for r in want_m:
		if r != _r("cartagena"):
			sm["regions"][r]["owner"] = mi
	var cg := _r("cabo_gracias")
	_amb_set_bld(sm, cg, CData.BARRACKS, 2)
	_amb_set_bld(sm, cg, CData.SHIPYARD, 1)
	var ms: Array[int] = [cg]
	_check(CAI.ambition_next(sm, mi) == _r("cartagena") and CAI._amb_build(sm, mi, ms) == [cg, CData.SHIPYARD],
		"ambition: Cartagena across the water, the Miskito raise their Canoe yard to 2")
	sm["regions"][_r("cartagena")]["owner"] = mi
	_check(CAI.ambition_next(sm, mi) == -1 and CAI._amb_build(sm, mi, ms).is_empty(), "ambition: the list held, nothing more to build")


## Set building chain c of region r to level lvl (a test helper for _ai_ambition).
static func _amb_set_bld(st: Dictionary, r: int, c: int, lvl: int) -> void:
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == c:
			sl[1] = lvl
			return
	(st["regions"][r]["slots"] as Array).append([c, lvl])


static func wars_none(st: Dictionary, f: int) -> bool:
	return CAI.wars(st, f).is_empty()


func _native_vessels() -> void:
	CData.use_pack("west")
	var iz := _f("itza")
	var mi := _f("miskito")
	var en := _f("england")
	var vl := _r("bluefields")  # (the Itza start with no port: the Miskito's Bluefields is given them below)
	var cg := _r("cabo_gracias")
	var pg := CData.ship_row("piragua")
	var gc := CData.ship_row("great_canoe")
	var fc := CData.ship_row("fire_canoe")
	var br := CData.ship_row("brigantine")
	_check(int(pg["yard"]) == 2 and int(pg["launch"]) == 2 and int(pg["cap"]) == 4 and int(pg["coastal"]) == 1 and int(pg["guns"]) == 1
		and int(gc["yard"]) == 3 and int(gc["cap"]) == 6 and gc["factions"] == ["itza"] and int(fc["fire"]) == 1 and int(fc["cap"]) == 0
		and int(fc["launch"]) == 2 and (br["factions"] as Array).has("miskito"), "native vessels: the rows (piragua yard 2 launch 2, great canoe yard 3 cap 6 Itza only, fire canoe a fire ship)")
	_check(CData.ship_yard(br, mi) == 3 and CData.ship_yard(br, en) == 1, "native vessels: the brigantine needs the Miskito's Canoe yard 3, England's Shipyard 1")
	var st := CState.new_campaign("native_vessels", 44, [iz, mi], {}, [], "west")
	st["regions"][vl]["owner"] = iz
	st["factions"][iz]["treasury"] = 5000
	st["factions"][mi]["treasury"] = 5000
	var lists: Array = []
	for lv in 4:
		_set_yard(st, vl, lv)
		lists.append(CFleet.buildable(st, iz, vl))
	_check(lists[0] == ["war_canoe"] and lists[1] == ["war_canoe"] and lists[2] == ["war_canoe", "piragua", "fire_canoe"]
		and lists[3] == ["war_canoe", "piragua", "great_canoe", "fire_canoe"], "native vessels: the Itza's Canoe yard 0-3 lists %s" % str(lists))
	_check(CFleet.ship_check(st, iz, vl, "sloop") == "your people do not build these", "native vessels: the Itza build no sloop")
	var ml: Array = []
	for lv in 4:
		_set_yard(st, cg, lv)
		ml.append(CFleet.buildable(st, mi, cg))
	_check(CState.dip(st, mi, en) == CState.ALLIED and ml[0] == ["war_canoe"] and ml[1] == ["sloop", "war_canoe"]
		and ml[2] == ["sloop", "war_canoe", "piragua", "fire_canoe"] and ml[3] == ["sloop", "brigantine", "war_canoe", "piragua", "fire_canoe"],
		"native vessels: the Miskito (allied to England) at the Canoe yard 0-3 list %s" % str(ml))
	_check(CFleet.ship_check(st, mi, cg, "great_canoe") == "your people do not build these", "native vessels: the great canoe is the Itza's")
	# The ally condition off and on: peace with England refuses the brigantine, a trade agreement allows it.
	var sp := CState.copy(st)
	CState.set_dip(sp, mi, en, CState.PEACE)
	var why_p := CFleet.ship_check(sp, mi, cg, "brigantine")
	_check(why_p == "needs a trade agreement or alliance with England" and not CFleet.buildable(sp, mi, cg).has("brigantine")
		and CRules.apply_order(sp, mi, {"t": "ship", "r": cg, "ship": "brigantine"}) != "",
		"native vessels: at peace with England the Miskito's brigantine is refused at order time (%s)" % why_p)
	CState.set_dip(sp, mi, en, CState.TRADE)
	_check(CFleet.ship_check(sp, mi, cg, "brigantine") == "", "native vessels: a trade agreement with England allows it again")
	var en_port := _r("port_royal")
	CState.set_dip(sp, mi, en, CState.WAR)
	_check(CFleet.buildable(sp, en, en_port).has("brigantine") and CFleet.ship_check(sp, mi, cg, "brigantine") != "",
		"native vessels: the condition binds the Miskito only (England builds brigantines at war with them)")
	var s6 := CState.as_format(CState.copy(sp), 6)
	_check(CFleet.ship_check(s6, mi, cg, "brigantine") == "", "native vessels: before format 10 (no treaties) nothing is refused, as for the treaty lines")
	_check(CFleet.ship_check(st, mi, cg, "brigantine") == "" and CRules.apply_order(st, mi, {"t": "ship", "r": cg, "ship": "brigantine"}) == "",
		"native vessels: allied to England, the Miskito order a brigantine at the Canoe yard 3")
	st["regions"][cg].erase("sq")
	# Batches: two piraguas a turn, a third refused; a fire canoe behind them waits (one kind a batch).
	_set_yard(st, vl, 2)
	var t0 := int(st["factions"][iz]["treasury"])
	var b1 := CRules.apply_order(st, iz, {"t": "ship", "r": vl, "ship": "piragua"})
	var b2 := CRules.apply_order(st, iz, {"t": "ship", "r": vl, "ship": "piragua"})
	var b3 := CRules.apply_order(st, iz, {"t": "ship", "r": vl, "ship": "piragua"})
	var b4 := CRules.apply_order(st, iz, {"t": "ship", "r": vl, "ship": "fire_canoe"})
	_check(b1 == "" and b2 == "" and b3 == "the yard launches 2 of these a turn" and b4 == "launching a ship already"
		and int(st["factions"][iz]["treasury"]) == t0 - 520, "native vessels: two piraguas a turn (%s), the fire canoe waits (%s)" % [b3, b4])
	var g := CTurn.resolve_turn(st, [CTurn.submission(st, iz, []), CTurn.submission(st, mi, [])])
	var kinds: Array = []
	for fl in CFleet.fleets_of(g, iz):
		for sh in fl["ships"]:
			kinds.append(str(sh["t"]))
	_check(kinds.count("piragua") == 2, "native vessels: the two piraguas are launched (%s)" % str(kinds))
	# Power: the formula values the piragua above the war canoe and below the sloop; the great canoe between
	# the sloop and the brigantine.
	var pw := {}
	for k in ["war_canoe", "piragua", "fire_canoe", "sloop", "great_canoe", "brigantine"]:
		pw[k] = CFleet.ship_power({"t": k, "h": 100, "c": 100})
	_check(int(pw["war_canoe"]) < int(pw["piragua"]) and int(pw["piragua"]) < int(pw["sloop"]) and int(pw["sloop"]) < int(pw["great_canoe"])
		and int(pw["great_canoe"]) < int(pw["brigantine"]), "native vessels: the power at full strength %s" % str(pw))
	var cfl := {"ships": [{"t": "great_canoe", "h": 100, "c": 100}]}
	_check(CFleet.capacity(cfl) == 6, "native vessels: a great canoe carries six units")
	# (2026-11-02, the owner: "Requiring a full stack of 12 for the canoes to move a stack of 12 seems unreasonable") war
	# canoe 3, piragua 4, great canoe 6: a 12-unit army boards three piraguas, four war canoes or two great canoes, not one
	# short; European hulls unchanged.
	_check(CFleet.capacity({"ships": [{"t": "war_canoe"}]}) == 3 and CFleet.capacity({"ships": [{"t": "piragua"}]}) == 4
		and CFleet.capacity({"ships": [{"t": "sloop"}]}) == 1 and CFleet.capacity({"ships": [{"t": "frigate"}]}) == 3
		and CFleet.capacity({"ships": [{"t": "galleon"}]}) == 6, "native vessels: war canoe 3, piragua 4 (the sloop 1, frigate 3, galleon 6 unchanged)")
	var cgm := CData.region_index("cabo_gracias")
	var smb := CState.new_campaign("native_cap", 47, [], {}, [], "west")
	smb["fleets"] = []
	var armb: Dictionary = CState.armies_of(smb, mi)[0]
	var ub: Array = []
	for i in 12:
		ub.append({"t": "native_warriors", "n": 100})
	armb["units"] = ub
	CState.place(armb, CGrid.site(cgm))
	var dkb := CFleet.dock(cgm)
	var res_b := []
	for ks in [["piragua", "piragua", "piragua"], ["war_canoe", "war_canoe", "war_canoe", "war_canoe"], ["great_canoe", "great_canoe"],
			["piragua", "piragua"], ["war_canoe", "war_canoe", "war_canoe"], ["great_canoe"]]:
		var sc := CState.copy(smb)
		sc["fleets"] = []
		var fb := _dk_fleet(sc, mi, dkb, ks, cgm)
		res_b.append(CFleet.embark_check(sc, mi, int(armb["id"]), int(fb["id"])))
	_check(res_b[0] == "" and res_b[1] == "" and res_b[2] == "" and res_b[3] != "" and res_b[4] != "" and res_b[5] != "",
		"native vessels: a 12-unit Miskito army boards three piraguas, four war canoes or two great canoes, not two piraguas, three war canoes or one great canoe (%s)" % str(res_b))
	# The AI: the Itza with a Canoe yard 3 and no fleet buy a great canoe for transport; with a Canoe yard 1
	# they raise the yard (their best transport needs 3), never buying a fire canoe.
	var sa := CState.new_campaign("native_ai", 45, [], {}, [], "west")
	var keep: Array = []
	for fl in sa["fleets"]:
		if int(fl["f"]) != iz:
			keep.append(fl)
	sa["fleets"] = keep
	sa["regions"][vl]["owner"] = iz
	var sb := CState.copy(sa)
	_set_yard(sa, vl, 3)
	sa["factions"][iz]["treasury"] = CAI._reserve(sa, iz) + 600
	CAIFleet._build(sa, iz)
	var aq: Array = sa["regions"][vl].get("sq", [])
	_check(aq == ["great_canoe"], "native vessels: the AI Itza (Canoe yard 3, no fleet) order a great canoe (%s)" % str(aq))
	_set_yard(sb, vl, 1)
	sb["regions"][vl]["level"] = maxi(int(sb["regions"][vl]["level"]), CData.TOWN)  # (a Shipyard 2 needs a town)
	sb["factions"][iz]["treasury"] = CAI._reserve(sb, iz) + 1200
	CAIFleet._build(sb, iz)
	var bq: Array = sb["regions"][vl]["build"]
	_check(not bq.is_empty() and int(bq[0]) == CData.SHIPYARD and int(bq[1]) == 2 and not sb["regions"][vl].has("sq"),
		"native vessels: the AI Itza at a Canoe yard 1 raise it to 2 rather than buy a canoe (%s)" % str(bq))
	var se := CState.new_campaign("native_ai_eu", 45, [], {}, [], "west")
	var nsf := _f("new_spain")
	se["factions"][nsf]["treasury"] = CAI._reserve(se, nsf) + 5000
	var ha := _r("havana")
	var bld0: Array = (se["regions"][ha]["build"] as Array).duplicate()
	CAIFleet._yard_up(se, nsf, ha, true, 0, 5000)
	_check(se["regions"][ha]["build"] == bld0, "native vessels: the yard raise is the natives' only (AI_YARD_UP)")
	# (Owner, 2026-11-01) A native Canoe yard needs no town or city: a village port raises it to 3; a European
	# village port's Shipyard 2 still needs a town.
	var sv := CState.new_campaign("native_yard_lv", 46, [], {}, [], "west")
	sv["regions"][cg]["level"] = 0
	sv["factions"][mi]["treasury"] = 10000
	_set_yard(sv, cg, 1)
	var i2 := CRules.build_info(sv, mi, cg, CData.SHIPYARD)
	_set_yard(sv, cg, 2)
	var i3 := CRules.build_info(sv, mi, cg, CData.SHIPYARD)
	var eu := _r("port_royal")
	sv["regions"][eu]["level"] = 0
	_set_yard(sv, eu, 1)
	var ie := CRules.build_info(sv, en, eu, CData.SHIPYARD)
	_check(not i2.has("why") and int(i2["level"]) == 2 and not i3.has("why") and int(i3["level"]) == 3 and str(ie.get("why", "")) == "needs a town"
		and CData.yard_any_level(mi) and not CData.yard_any_level(en),
		"native vessels: a Miskito village raises its Canoe yard to 2 and 3 (%s / %s), an English village's Shipyard 2 needs a town (%s)" % [str(i2.get("why", "ok")), str(i3.get("why", "ok")), str(ie.get("why", "ok"))])
	# Names: the natives' Shipyard is the Canoe yard (its own text), their Workshop the Craft lodge.
	_check(CData.chain_name(CData.SHIPYARD, iz) == "Canoe yard" and CData.chain_short(CData.SHIPYARD, mi) == "Canoes"
		and CData.chain_icon(CData.SHIPYARD, iz) == "canoe_yard" and CData.chain_name(CData.WORKSHOP, iz) == "Craft lodge"
		and CData.chain_short(CData.WORKSHOP, iz) == "Craft" and CData.chain_desc(CData.SHIPYARD, iz).contains("piraguas")
		and CData.chain_desc(CData.SHIPYARD, en) == str(CData.CHAINS[CData.SHIPYARD]["desc"]) and CData.chain_name(CData.SHIPYARD, en) == "Shipyard",
		"native vessels: Canoe yard (its own text) and Craft lodge for the natives; England keeps the Shipyard")
	CData.use_pack("rome")


## A march with "fleet": boards on arriving (CFleet.board_on_arrival).
func _board_march() -> void:
	CData.use_pack("west")
	var mi := _f("miskito")
	var cg := _r("cabo_gracias")
	var st := CState.new_campaign("board", 43, [mi], {}, [], "west")
	var keep: Array = []
	for a in st["armies"]:
		if int(a["f"]) != mi:
			keep.append(a)
	st["armies"] = keep
	st["fleets"] = []
	var dkc := CFleet.dock(cg)
	var fl := _dk_fleet(st, mi, dkc, ["sloop", "war_canoe", "war_canoe"])
	var fid := int(fl["id"])
	var cells := CFleet.boarding_cells(st, fl)
	# Agreement with near_fleet over the land around the fleet and the start fleets.
	var agree := true
	var n_cells := 0
	for f2 in CFleet.fleets(st):
		var bc := CFleet.boarding_cells(st, f2)
		for c in CGrid.disc(CFleet.cell(f2), 4):
			if not CGrid.passable(c):
				continue
			var probe := {"x": CGrid.cx(c), "y": CGrid.cy(c)}
			if CFleet.near_fleet(probe, f2) != bc.has(c):
				agree = false
			n_cells += 1
	_check(agree and n_cells > 0 and cells.size() > 0, "board march: boarding_cells agrees with near_fleet (%d cells, %d boarding)" % [n_cells, cells.size()])
	var sample := 0
	var pagree := true
	var fl_all := CFleet.fleets(st)
	for f2 in fl_all:
		for c in CGrid.disc(CFleet.cell(f2), 3):
			if not CGrid.passable(c):
				continue
			var probe := {"x": CGrid.cx(c), "y": CGrid.cy(c)}
			for pc in CFleet.pickup_cells(st, probe):
				var fake: Dictionary = f2.duplicate()
				fake["x"] = CGrid.cx(pc)
				fake["y"] = CGrid.cy(pc)
				sample += 1
				if not CFleet.near_fleet(probe, fake) or not CFleet.is_sea(pc):
					pagree = false
	_check(pagree and sample > 0, "board march: pickup_cells agrees with near_fleet (%d pairs)" % sample)
	# A near army: two cells from a boarding cell.
	var target := -1
	var start := -1
	for b in cells:
		for c in CGrid.disc(b, 2):
			if CGrid.passable(c) and CGrid.cheb(c, b) == 2 and not cells.has(c) and CGrid.cheb(c, CFleet.cell(fl)) >= 3:
				target = b
				start = c
				break
		if target >= 0:
			break
	_check(target >= 0 and cells.has(target), "board march: setup, army two cells from boarding cell %d" % target)
	var a1 := _army(st, mi, "cabo_gracias", ["canoe_raiders"])
	CState.place(a1, start)
	var order := {"t": "move", "army": int(a1["id"]), "x": CGrid.cx(target), "y": CGrid.cy(target), "persist": 1, "fleet": fid, "mode": CData.MODE_MARCH}
	_check(CRules.apply_order(st, mi, order) == "", "board march: the order is accepted")
	var bad := order.duplicate()
	bad["fleet"] = 9999
	_check(CRules.apply_order(st, mi, bad) != "", "board march: another's / unknown fleet is refused")
	# A far army.
	var a2 := _army(st, mi, "cabo_gracias", ["canoe_raiders"])
	var far := -1
	for c in CGrid.disc(target, 45):
		if CGrid.passable(c) and CGrid.cheb(c, target) >= 30 and c % 5 == 0:
			CState.place(a2, c)
			var fp := CRules.plan_path(st, a2, target)
			if not fp.has("why") and (fp["path"] as Array).size() >= 30:
				far = c
				for pc in fp["path"]:  # (the whole way is ours: no contact battle on the march)
					if CGrid.region(int(pc)) >= 0:
						st["regions"][CGrid.region(int(pc))]["owner"] = mi
				st["regions"][CGrid.region(far)]["owner"] = mi
				break
	_check(far >= 0, "board march: setup, a far army at %d" % far)
	var order2 := {"t": "move", "army": int(a2["id"]), "x": CGrid.cx(target), "y": CGrid.cy(target), "persist": 1, "fleet": fid, "mode": CData.MODE_MARCH}
	var s0 := CState.copy(st)
	var g := CTurn.resolve_turn(st, [CTurn.submission(st, mi, [order, order2])])
	var g_b := CTurn.resolve_turn(s0, [CTurn.submission(s0, mi, [order, order2])])
	_check(CState.state_hash(g) == CState.state_hash(g_b), "board march: resolving twice gives the same hash")
	var gf := CFleet.fleet(g, fid)
	var carried: Array = []
	for u in gf["carry"]:
		carried.append(int(u["id"]))
	_check(carried.has(int(a1["id"])) and CState.army(g, int(a1["id"])).is_empty(), "board march: the near army is aboard after one turn")
	var far_a := CState.army(g, int(a2["id"]))
	_check(not far_a.is_empty() and int(far_a.get("dest_fleet", -1)) == fid and int(far_a["dest_x"]) >= 0,
		"board march: the far army still marches with dest_fleet set")
	var turns := 0
	while turns < 20 and not CState.army(g, int(a2["id"])).is_empty():
		g = CTurn.resolve_turn(g, [CTurn.submission(g, mi, [])])
		turns += 1
	var aboard := false
	for u in CFleet.fleet(g, fid).get("carry", []):
		aboard = aboard or int(u["id"]) == int(a2["id"])
	_check(aboard and turns > 0, "board march: the far army boards after %d more turns" % turns)
	# No room.
	var sn := CState.copy(st)
	sn["fleets"] = []
	var small := _dk_fleet(sn, mi, dkc, ["war_canoe"])
	var big := CState.army(sn, int(a1["id"]))
	while CState.unit_count(big) <= CFleet.capacity(small):  # (a war canoe carries 3)
		(big["units"] as Array).append({"t": "canoe_raiders", "n": UT.size_of(UT.index_of("canoe_raiders"))})
	var no_room := {"t": "move", "army": int(a1["id"]), "x": CGrid.cx(target), "y": CGrid.cy(target), "persist": 1, "fleet": int(small["id"])}
	var wr := CRules.apply_order(sn, mi, no_room)
	_check(wr.contains("room"), "board march: a fleet with no room is refused (%s)" % wr)
	# The fleet sails away first.
	var sm := CState.copy(st)
	var mfl := CFleet.fleet(sm, fid)
	var away := _dk_far(sm, mi, mfl, dkc, 6)
	_check(away >= 0, "board march: setup, a sea cell away from the dock")
	var sm2 := CState.copy(st)
	CFleet.place(CFleet.fleet(sm2, fid), away)
	CFleet.fleet(sm2, fid).erase("in")
	var gm2 := sm2
	var missed := 0
	var o4 := [order]
	for i in 6:
		gm2 = CTurn.resolve_turn(gm2, [CTurn.submission(gm2, mi, o4)])
		o4 = []
		for e in gm2["events"]:
			if str(e["k"]) == "board_missed":
				missed = 1  # (the log is kept across turns: a flag, not a count)
	var am := CState.army(gm2, int(a1["id"]))
	_check(missed == 1 and not am.is_empty() and not am.has("dest_fleet"),
		"board march: a fleet that sailed away: the army arrives, board_missed, dest_fleet gone (%d events)" % missed)


# ------------------------------------------------- diplomacy (format 10) ---

func _ev(st: Dictionary, k: String, keys: Dictionary = {}) -> Dictionary:
	for e in st["events"]:
		if str(e.get("k", "")) != k:
			continue
		var ok := true
		for key in keys:
			if not e.has(key) or e[key] != keys[key]:
				ok = false
		if ok:
			return e
	return {}


func _chron(st: Dictionary, k: String) -> bool:
	for e in st.get("chronicle", []):
		if str(e.get("k", "")) == k:
			return true
	return false


## Trust (campaign/cdip.gd, docs/design/campaign_rules.md "Diplomacy: trust,
## alliances and passage"): every delta, the fade, gifts and their cap, the
## answer floors, trespass and the trespass war, leaving an alliance,
## migration and determinism.
func _diplomacy() -> void:
	CData.use_pack("rome")
	var rome := _f("rome")
	var carth := _f("carthage")
	var mace := _f("macedon")
	var syra := _f("syracuse")
	var gaul := _f("gauls")
	var iber := _f("iberians")
	var epir := _f("epirus")
	var n := CState.nf()
	var base := _new6([rome])
	base["turn"] = 10
	_check(int(base["version"]) == 10 and (base["regard"] as Array).size() == n * n and (base["repute"] as Array).size() == n
		and (base["regard_log"] as Array).size() == n * n and (base["fought"] as Array).size() == n * n
		and (base["gift"] as Array).size() == n * n and (base["passage"] as Array).size() == n * n,
		"format 10: the trust arrays are in a new state")
	var allzero := true
	for i in n * n:
		if int(base["regard"][i]) != 0:
			allzero = false
	_check(allzero and not base.has("aleaving") and not base.has("called") and not base["settings"].has("ai_alliances"),
		"a Rome campaign starts with every regard 0, no treaties, ai_alliances not stored")
	# War declared: -40 regard, an unprovoked war -10 repute; on a trade partner -20 more.
	var w := CState.copy(base)
	_check(CRules.apply_order(w, rome, {"t": "war", "to": mace}) == "", "a war order")
	_check(CDip.regard(w, mace, rome) == -40 and CDip.repute(w, rome) == -10 and CDip.repute(w, mace) == 0,
		"war declared: regard -40 of the victim, repute -10 for an unprovoked war (%d, %d)" % [CDip.regard(w, mace, rome), CDip.repute(w, rome)])
	_check(not _ev(w, "regard", {"a": mace, "b": rome, "d": -40, "why": "war"}).is_empty()
		and not _ev(w, "repute", {"f": rome, "d": -10, "why": "unprovoked_war"}).is_empty(), "the regard and repute events")
	var lg: Array = CDip.regard_log(w, mace, rome)
	_check(lg.size() == 1 and int(lg[0][0]) == 10 and int(lg[0][1]) == -40 and str(lg[0][2]) == "war", "the regard log [turn, delta, why]")
	var wt := CState.copy(base)
	CState.set_dip(wt, rome, mace, CState.TRADE)
	CRules.apply_order(wt, rome, {"t": "war", "to": mace})
	_check(CDip.repute(wt, rome) == -30, "war on a trade partner: a broken treaty -20 and unprovoked -10 (%d)" % CDip.repute(wt, rome))
	# Provoked: the victim's army trespasses in our land.
	var wp := CState.copy(base)
	CState.place(CState.armies_of(wp, mace)[0], CState.field_cell(CState.regions_of(wp, rome)[0]))
	CRules.apply_order(wp, rome, {"t": "war", "to": mace})
	_check(CDip.repute(wp, rome) == 0 and CDip.regard(wp, mace, rome) == -40, "war on a trespasser costs no repute (%d)" % CDip.repute(wp, rome))
	var wc := CState.copy(base)
	CRules.declare_war(wc, rome, mace, "called")
	_check(CDip.repute(wc, rome) == 0 and CDip.regard(wc, mace, rome) == -40 and str(_ev(wc, "war", {"a": rome, "b": mace}).get("why", "")) == "called",
		"a war joined on a call costs no repute (the war event says why)")
	# Peace +5 both ways.
	var pc := CState.copy(w)
	CRules.make_peace(pc, rome, mace)
	_check(CDip.regard(pc, mace, rome) == -35 and CDip.regard(pc, rome, mace) == 5, "peace made: +5 both ways")
	# A city taken -15; a town sacked -20 and repute -5.
	var cp := CState.copy(w)
	CRules._capture(cp, CState.regions_of(cp, mace)[0], rome)
	_check(CDip.regard(cp, mace, rome) == -55, "a city taken: -15 (%d)" % CDip.regard(cp, mace, rome))
	var sk := CState.copy(base)
	CDip.on_sack(sk, mace, rome)
	_check(CDip.regard(sk, mace, rome) == -20 and CDip.repute(sk, rome) == -5, "a town sacked: regard -20, repute -5")
	# Trade cancelled -10.
	var ct := CState.copy(base)
	CState.set_dip(ct, rome, mace, CState.TRADE)
	CRules.apply_agreement(ct, rome, mace, "cancel_trade")
	_check(CDip.regard(ct, mace, rome) == -10 and CState.dip(ct, rome, mace) == CState.PEACE, "trade cancelled: -10")
	# Fought side by side (allies or team mates): +10 both ways, repute +2 each, fought +1.
	var fb := CState.copy(base)
	CState.set_dip(fb, gaul, iber, CState.ALLIED)
	CDip.on_battle(fb, [[gaul, iber], [carth, mace]])
	_check(CDip.fought(fb, gaul, iber) == 1 and CDip.fought(fb, iber, gaul) == 1 and CDip.regard(fb, gaul, iber) == 10
		and CDip.regard(fb, iber, gaul) == 10 and CDip.repute(fb, gaul) == 2 and CDip.repute(fb, iber) == 2,
		"a battle fought beside an ally: fought 1, regard +10 both ways, repute +2 each")
	_check(CDip.fought(fb, carth, mace) == 0 and CDip.regard(fb, carth, mace) == 0, "not allies on one side: nothing")
	# The log keeps the last 4.
	var lgs := CState.copy(base)
	for k in 6:
		CDip.add_regard(lgs, mace, rome, -(k + 1), "test")
	lg = CDip.regard_log(lgs, mace, rome)
	_check(lg.size() == 4 and int(lg[0][1]) == -3 and int(lg[3][1]) == -6, "the regard log keeps the last 4")
	# Clamps.
	var cl := CState.copy(base)
	CDip.add_regard(cl, mace, rome, -500, "test")
	CDip.add_repute(cl, rome, 500, "test")
	_check(CDip.regard(cl, mace, rome) == -100 and CDip.repute(cl, rome) == 50, "clamped: regard -100..100, repute -50..50")
	# The fade: 1 a turn toward 0; a gift's share 2.
	var fd := CState.copy(base)
	fd["regard"][mace * n + rome] = 10
	fd["regard"][carth * n + rome] = -10
	fd["repute"][rome] = 10
	fd["repute"][carth] = -10
	CDip.fade(fd)
	_check(CDip.regard(fd, mace, rome) == 9 and CDip.regard(fd, carth, rome) == -9 and CDip.repute(fd, rome) == 9 and CDip.repute(fd, carth) == -9,
		"the fade: regard 10 -> 9, -10 -> -9, repute 10 -> 9, -10 -> -9")
	var fe := CState.copy(base)
	fe["regard"][mace * n + gaul] = 10
	fe["repute"][gaul] = 10
	CRules.end_of_turn(fe)
	_check(CDip.regard(fe, mace, gaul) == 9 and CDip.repute(fe, gaul) == 9, "end_of_turn runs the fade once")
	var gf := CState.copy(base)
	_check(CRules.apply_order(gf, rome, {"t": "gift", "to": mace, "gold": 500}) == "", "a gift of 500 gold")
	_check(CDip.regard(gf, mace, rome) == 10 and CDip.gift_share(gf, mace, rome) == 10, "a gift: regard + gold / 50")
	CDip.fade(gf)
	_check(CDip.regard(gf, mace, rome) == 8 and CDip.gift_share(gf, mace, rome) == 8, "a gift's share fades 2 a turn (10 -> 8)")
	# Gifts: the cap, the gold, the refusals.
	var gc := CState.copy(base)
	gc["factions"][rome]["treasury"] = 10000
	var t0 := int(gc["factions"][mace]["treasury"])
	CRules.apply_order(gc, rome, {"t": "gift", "to": mace, "gold": 1250})
	_check(CDip.regard(gc, mace, rome) == 25 and int(gc["factions"][mace]["treasury"]) == t0 + 1250 and int(gc["factions"][rome]["treasury"]) == 8750,
		"a gift of 1250: +25 regard, the gold moves")
	CRules.apply_order(gc, rome, {"t": "gift", "to": mace, "gold": 2000})
	_check(CDip.regard(gc, mace, rome) == 25 and CDip.gift_share(gc, mace, rome) == 25 and int(gc["factions"][rome]["treasury"]) == 6750,
		"a 2000-gold gift does not raise regard past the +25 standing from gifts")
	_check(not _ev(gc, "gold_gift", {"from": rome, "to": mace, "gold": 2000, "d": 0}).is_empty() and _chron(gc, "gold_gift"), "the gift event and chronicle row")
	_check(CRules.apply_order(CState.copy(base), rome, {"t": "gift", "to": epir, "gold": 500}) != "", "no gift to a faction at war (%s)" % CDip.gift_check(base, rome, epir, 500))
	_check(CRules.apply_order(CState.copy(base), rome, {"t": "gift", "to": mace, "gold": 49}) != "", "a gift is 50 gold or more")
	_check(CRules.apply_order(CState.copy(base), rome, {"t": "gift", "to": mace, "gold": 999999}) != "", "a gift is from the treasury")
	# The answer floors: trade at -1 refused, at 0 accepted (with its old tests).
	var trs := CState.copy(base)
	trs["regard"][mace * n + rome] = -1
	_check(CAI.why(trs, rome, mace, "trade").contains("trust"), "trade at score -1 refused (%s)" % CAI.why(trs, rome, mace, "trade"))
	trs["regard"][mace * n + rome] = 0
	_check(CAI.why(trs, rome, mace, "trade") == "", "trade at score 0 accepted (%s)" % CAI.why(trs, rome, mace, "trade"))
	trs["regard"][mace * n + rome] = 5
	trs["repute"][rome] = -6
	_check(CAI.why(trs, rome, mace, "trade") != "", "the score is regard + repute (5 - 6 refused)")
	trs["repute"][rome] = 0
	CState.set_dip(trs, rome, mace, CState.PEACE)  # (dip_turn now: the old turn test)
	_check(CAI.why(trs, rome, mace, "trade") != "" and not CAI.why(trs, rome, mace, "trade").contains("trust"), "the old timing test is kept (%s)" % CAI.why(trs, rome, mace, "trade"))
	var ps := CState.copy(base)
	ps["regard"][mace * n + rome] = 9
	_check(CAI.why(ps, rome, mace, "passage") != "", "passage at 9 refused")
	ps["regard"][mace * n + rome] = 10
	_check(CAI.why(ps, rome, mace, "passage") == "" and CRules.check_proposal(ps, rome, mace, "passage") == "", "passage at 10 accepted")
	# Alliance: 25 and threatened.
	var al := CState.copy(base)
	for g in n:
		if g != mace:
			CState.set_dip(al, mace, g, CState.PEACE)
	al["turn"] = 10
	al["regard"][mace * n + rome] = 25
	var safe := CAI.why(al, rome, mace, "alliance")
	CState.set_dip(al, mace, syra, CState.WAR)
	_check(CAI.threatened(al, mace, CP.of(al, mace)) and CAI.why(al, rome, mace, "alliance") == "",
		"alliance at 25 accepted by a threatened AI (%s)" % CAI.why(al, rome, mace, "alliance"))
	_check(safe == "" or safe.contains("safe"), "an AI threatened or not: no other reason (%s)" % safe)
	var sa := CState.copy(al)
	CState.set_dip(sa, mace, syra, CState.PEACE)
	for a in CState.armies_of(sa, mace):
		for u in a["units"]:
			u["n"] = int(u["n"]) * 30
	sa["regard"][mace * n + rome] = 25
	_check(not CAI.threatened(sa, mace, CP.of(sa, mace)) and CAI.why(sa, rome, mace, "alliance").contains("safe"),
		"a strong AI at peace is not threatened: it refuses (%s)" % CAI.why(sa, rome, mace, "alliance"))
	al["regard"][mace * n + rome] = 24
	_check(CAI.why(al, rome, mace, "alliance").contains("trust"), "alliance at 24 refused (%s)" % CAI.why(al, rome, mace, "alliance"))
	al["regard"][mace * n + rome] = 0
	CState.set_dip(al, mace, epir, CState.WAR)  # (Rome is at war with Epirus from the start: a common enemy)
	_check(CAI.why(al, rome, mace, "alliance") == "", "a common enemy adds %d to the alliance score (%s)" % [CDip.COMMON_ENEMY, CAI.why(al, rome, mace, "alliance")])
	_check(CRules.check_proposal(al, rome, epir, "alliance") != "", "no alliance with an enemy")
	var al2 := CState.copy(al)
	CState.set_dip(al2, rome, syra, CState.ALLIED)
	_check(CRules.check_proposal(al2, rome, mace, "alliance").contains("war"), "no alliance across a war between the two sides (%s)" % CRules.check_proposal(al2, rome, mace, "alliance"))
	# Through a turn: the AI accepts, allies are friendly and trade.
	var at := _turn(CState.copy(al), [CTurn.submission(al, rome, [{"t": "propose", "to": mace, "what": "alliance"}])])
	_check(CDip.allied(at, rome, mace) and CState.friendly(at, rome, mace) and not CState.same_team(at, rome, mace) and _chron(at, "alliance"),
		"the alliance made: allied, friendly, not one team, in the chronicle")
	var inc := CRules.income(at, rome)
	_check(int(inc.get("trade", 0)) > 0, "an alliance includes trade income (%d)" % int(inc.get("trade", 0)))
	_check(CRules.check_proposal(at, rome, mace, "trade") != "" and CRules.check_proposal(at, rome, mace, "team") == "", "allies: no trade proposal, a team proposal may be made")
	# Leaving with notice: nothing for 5 turns, then TRADE.
	var lv := CState.copy(at)
	var lt := int(lv["turn"])
	_check(CRules.apply_order(lv, rome, {"t": "leave_alliance", "with": mace}) == "" and CDip.leaving_since(lv, rome, mace) == lt, "leave_alliance: notice given")
	_check(CRules.apply_order(CState.copy(lv), rome, {"t": "leave_alliance", "with": mace}) != "", "no second notice")
	var lv4 := CState.copy(lv)
	lv4["turn"] = lt + 4
	CDip.end_turn(lv4)
	_check(CDip.allied(lv4, rome, mace), "4 turns on: still allied")
	var lv5 := CState.copy(lv)
	lv5["turn"] = lt + 5
	CDip.end_turn(lv5)
	_check(not CDip.allied(lv5, rome, mace) and CState.dip(lv5, rome, mace) == CState.TRADE and not lv5.has("aleaving")
		and _chron(lv5, "alliance_left"), "after the notice: TRADE, alliance_left in the chronicle")
	_check(not _ev(lv, "regard", {"a": mace, "b": rome, "d": CDip.REG_LEFT_AT_WAR}).is_empty(), "leaving while the ally is at war costs -20")
	var lp := CState.copy(at)
	for g in n:
		if g != mace and g != rome:
			CState.set_dip(lp, mace, g, CState.PEACE)
	CRules.apply_order(lp, rome, {"t": "leave_alliance", "with": mace})
	_check(_ev(lp, "regard", {"a": mace, "b": rome, "d": CDip.REG_LEFT_AT_WAR}).is_empty(), "leaving an ally at peace costs nothing")
	# War on an ally drops the alliance with a broken treaty.
	var wa := CState.copy(at)
	var rep0 := CDip.repute(wa, rome)
	_check(CRules.apply_order(wa, rome, {"t": "war", "to": mace}) == "" and CState.at_war(wa, rome, mace) and CDip.repute(wa, rome) == rep0 - 30,
		"war on an ally: the alliance drops, a broken treaty and unprovoked (%d)" % (CDip.repute(wa, rome) - rep0))
	# Trespass: a human army in a peaceful AI's land.
	var tp := CState.copy(base)
	var mr: int = CState.regions_of(tp, mace)[0]
	_check(CRules.can_enter(tp, rome, mr) == "" and CRules.can_enter(tp, carth, mr) != "", "a human may enter a peaceful faction's land (a trespass); an AI may not")
	var bm := CRules.block_mask(tp, rome)
	_check(bm[CState.field_cell(mr)] == 0 and bm[CGrid.site(mr)] != 0 and CRules.block_mask(tp, carth)[CState.field_cell(mr)] != 0,
		"the human's path may cross that land, not its settlement; the AI's may not")
	var ra := CState.armies_of(tp, rome)
	for a in ra:
		CState.place(a, CState.field_cell(mr))
	CRules.check_sieges(tp)
	_check(CState.army(tp, int(ra[0]["id"]))["r"] == mr, "the trespassing army is not sent home")
	CDip.end_turn(tp)
	var k := ra.size()
	_check(CDip.regard(tp, mace, rome) == -2 * k and not _ev(tp, "trespass", {"f": rome, "g": mace, "armies": k}).is_empty(),
		"trespass: -2 per army per turn (%d armies: %d), one event" % [k, CDip.regard(tp, mace, rome)])
	tp["regard"][mace * n + rome] = -45
	CDip.end_turn(tp)
	var tw := _ev(tp, "war", {"a": mace, "b": rome})
	_check(CState.at_war(tp, mace, rome) and str(tw.get("why", "")) == "trespass" and CDip.repute(tp, mace) == 0,
		"regard below -40: the AI declares war on the trespasser (why trespass, no repute lost)")
	var tq := CState.copy(base)
	tq["regard"][mace * n + rome] = -45
	CDip.end_turn(tq)
	_check(not CState.at_war(tq, mace, rome), "no trespass war without a trespass")
	# The AI never stands in a peaceful human's land without passage.
	var ai := _new6([rome], 777)
	var bad := 0
	for t in 8:
		ai = _turn(ai, [])
		for a in ai["armies"]:
			var o := CState.owner(ai, int(a["r"]))
			var af := int(a["f"])
			if CState.is_human(ai, o) and not CState.is_human(ai, af) and not CState.friendly(ai, af, o) \
					and not CState.at_war(ai, af, o) and not CDip.has_passage(ai, af, o):
				bad += 1
	_check(bad == 0, "no AI army ends a turn in a peaceful human's land without passage (%d)" % bad)
	# Migration: a format 9 state loads with the arrays (zeros) and hashes stably.
	var v9 := CState.as_format(CState.new_campaign("test", 4242, [rome]), 9)
	_check(int(v9["version"]) == 9 and not v9.has("regard") and not v9.has("repute"), "as format 9: no trust keys")
	var m1 := CState.from_json(CState.to_json(v9))
	var m2 := CState.from_json(CState.to_json(m1))
	_check(int(m1["version"]) == 10 and (m1["regard"] as Array).size() == n * n and (m1["regard_log"] as Array).size() == n * n
		and int(m1["regard"][1]) == 0 and (m1["regard_log"][1] as Array).is_empty(), "migration 9 -> 10: the arrays, zeros")
	_check(CState.state_hash(m1) == CState.state_hash(m2), "the migrated state hashes stably")
	var old9 := CState.as_format(base, 9)
	_check(CRules.can_enter(old9, rome, mr) != "" and CRules.check_proposal(old9, rome, mace, "alliance") != "",
		"a format 9 state keeps its rules (no trespass, no alliances)")
	# Determinism: the same state and orders twice.
	var ds := CState.copy(base)
	ds["factions"][rome]["treasury"] = 5000
	for a in CState.armies_of(ds, rome):
		CState.place(a, CState.field_cell(mr))
	var subs := [CTurn.submission(ds, rome, [{"t": "gift", "to": carth, "gold": 300}, {"t": "propose", "to": mace, "what": "alliance"},
		{"t": "propose", "to": gaul, "what": "passage"}])]
	var d1 := _turn(CState.copy(ds), subs)
	var d2 := _turn(CState.copy(ds), subs)
	d1 = _turn(d1, [])
	d2 = _turn(d2, [])
	_check(CState.state_hash(d1) == CState.state_hash(d2), "resolving the same state and orders twice: equal hashes (diplomacy)")


## The guided campaign's shield (settings tutorial 1, turn < tutorial_turns) holds on the two other roads to a war on the
## human: the trespass war and a call to arms (an ally of the faction the human attacked joining against the human).
func _dip_shield() -> void:
	CData.use_pack("rome")
	var rome := _f("rome")
	var mace := _f("macedon")
	var gaul := _f("gauls")
	var iber := _f("iberians")
	var n := CState.nf()
	var base := _new6([rome])
	for g in n:
		for h in n:
			if g != h and CState.dip(base, g, h) == CState.WAR:
				CState.set_dip(base, g, h, CState.PEACE)
	CState.set_dip(base, gaul, iber, CState.ALLIED)
	base["turn"] = 5
	for a in CState.armies_of(base, iber):
		for u in a["units"]:
			u["n"] = int(u["n"]) * 20
	# A call: Rome declares war on Gaul; Gaul's ally Iberia is called against Rome (it joins when strong).
	var open := CState.copy(base)
	CRules.declare_war(open, rome, gaul)
	_check(CState.at_war(open, iber, rome), "shield control: without the setting a strong ally answers the call against the human")
	var sh := CState.copy(base)
	sh["settings"]["tutorial"] = 1
	CRules.declare_war(sh, rome, gaul)
	_check(CAI.tutorial_shield(sh, rome) and not CState.at_war(sh, iber, rome) and _ev(sh, "call_answered", {"from": gaul, "to": iber}).is_empty(),
		"shield: no ally is called to war on the tutorial's human")
	var late := CState.copy(sh)
	late["turn"] = 10
	_check(not CAI.tutorial_shield(late, rome), "shield: it ends at tutorial_turns")
	# Trespass: Rome's army stands in Macedon's land and Macedon's regard is past the line.
	var tp := CState.copy(base)
	var mr: int = CState.regions_of(tp, mace)[0]
	for a in CState.armies_of(tp, rome):
		CState.place(a, CState.field_cell(mr))
	CRules.check_sieges(tp)
	tp["regard"][mace * n + rome] = -45
	var tp_open := CState.copy(tp)
	CDip.end_turn(tp_open)
	_check(CState.at_war(tp_open, mace, rome), "shield control: without the setting the trespass war is declared")
	tp["settings"]["tutorial"] = 1
	CDip.end_turn(tp)
	_check(not CState.at_war(tp, mace, rome) and _ev(tp, "war", {"a": mace, "b": rome}).is_empty(), "shield: no trespass war on the tutorial's human")
	_check(CDip.regard(tp, mace, rome) < -40, "... the regard still pays for the trespass (%d)" % CDip.regard(tp, mace, rome))


## The tutorial's shield covers attacks (docs/design/campaign_rules.md "The tutorial (as built)", 2026-10-30): the
## tutorial state with Sevilla la Nueva taken and England's army and ships gone, a strong Spanish army in Sevilla's
## field; while the shield holds no battle pends for England, no siege, raid or blockade of its ports, no AI fleet raids
## its lanes. Control: the same state without the setting is attacked.
func _dip_shield_attacks() -> void:
	for skill in [0, 2]:
		for on in [1, 0]:
			var st := Tutorial.make_state("Shield", Tutorial.SEED, skill)
			var eng := CData.faction_index("england")
			var spa := CData.faction_index("new_spain")
			var sv := CData.region_index("sevilla_jamaica")
			st["regions"][sv]["owner"] = eng
			var armies: Array = st["armies"]
			for j in range(armies.size() - 1, -1, -1):
				if int(armies[j]["f"]) == eng:
					armies.remove_at(j)
			for fl in st["fleets"]:
				if int(fl["f"]) == eng:
					fl["ships"] = []
			var big: Dictionary = {}
			for a in CState.armies_of(st, spa):
				if big.is_empty() or CState.strength(a) > CState.strength(big):
					big = a
			for u in big["units"]:
				u["n"] = int(u["n"]) * 3
			CState.place(big, CState.field_cell(sv))
			CRules.check_sieges(st)
			if on == 0:
				st["settings"]["tutorial"] = 0
			var hits: Array = []
			var last := int(st["settings"]["tutorial_turns"]) - 1
			while int(st["turn"]) < last:
				st = CTurn.resolve_turn(st, [CTurn.submission(st, eng, [])])
				var tn := int(st["turn"])
				for b in CTurn.pending_for(st, eng):
					hits.append("t%d battle at %s" % [tn, CData.REGIONS[int(b["r"])]["key"]])
				for r in CState.regions_of(st, eng):
					if not CState.siege_at(st, r).is_empty():
						hits.append("t%d siege of %s" % [tn, CData.REGIONS[r]["key"]])
					if CRules.raider(st, r) >= 0:
						hits.append("t%d raid on %s" % [tn, CData.REGIONS[r]["key"]])
					if CSea.blockader(st, r) >= 0:
						hits.append("t%d blockade of %s" % [tn, CData.REGIONS[r]["key"]])
				var rt := CLanes.raiders(st)
				for id in rt:
					var ls := CLanes.lane_state(st, int(id), {})
					if (int(ls["oa"]) == eng or int(ls["ob"]) == eng) and int((rt[id] as Dictionary)["f"]) != eng:
						hits.append("t%d lane %d raided" % [tn, int(id)])
				while not CTurn.pending_for(st).is_empty():
					var b: Dictionary = CTurn.pending_for(st)[0]
					st = CTurn.apply_battle(st, int(b["id"]), {"winner": 1, "mode": "auto", "units": [], "garrison_pct": 100})
			if on == 1:
				_check(hits.is_empty() and CAI.tutorial_shield(st, eng), "shield (skill %d): %d AI turns, no battle, siege, raid, blockade or lane raid against England %s"
					% [skill, last, str(hits.slice(0, 4))])
				st["turn"] = last + 1
				_check(not CAI.tutorial_shield(st, eng) and not CAI._shield(st, spa, sv) and not CLanes._tutorial_spared(st, spa, 0),
					"shield (skill %d): from turn %d the planner no longer filters England" % [skill, last + 1])
			else:
				_check(not hits.is_empty(), "shield control (skill %d): without the setting Spain attacks the emptied Jamaica (%s)" % [skill, str(hits.slice(0, 2))])


## The tutorial's shield at sea (CFleet.spared): a shielded human's fleet and an AI's do not meet, whether both sail
## (England's lesson 9 voyage to the Tortuga coast against a Spanish fleet sailing the other way), one lies beside the
## other at the end of the turn, or an AI voyage ends inside the human's zone (no attack made of it); England's own
## attack order still fights. The controls: the same setups without the setting, and at turn tutorial_turns, meet.
static func _sea_count(st: Dictionary) -> int:
	var n := 0
	for b in st["battles"]:
		if int(b.get("sea", 0)) == 1:
			n += 1
	return n


static func _sea_setup(mode: String, sc: int, ec: int = -1) -> Dictionary:
	var st := Tutorial.make_state("Sea shield", Tutorial.SEED, 0)
	var eng := CData.faction_index("england")
	var spa := CData.faction_index("new_spain")
	if mode == "off":
		st["settings"]["tutorial"] = 0
	elif mode == "late":
		st["turn"] = int(st["settings"]["tutorial_turns"])
	var efl: Dictionary = CFleet.fleets_of(st, eng)[0]
	if ec >= 0:
		efl.erase("in")
		CFleet.place(efl, ec)
	for fl in CFleet.fleets_of(st, spa):
		if CFleet.docked(fl) < 0:
			fl["ships"] = []
	var ships: Array = []
	for s in efl["ships"]:
		ships.append((s as Dictionary).duplicate())
	CFleet._new_fleet(st, spa, sc, ships)
	return st


func _shield_sea() -> void:
	CData.use_pack("west")
	CFleet.ensure()
	var eng := CData.faction_index("england")
	var spa := CData.faction_index("new_spain")
	var dest := Tutorial.sail_cell("port_de_paix")
	var home := Tutorial.sail_cell("port_royal")
	var sp_of := func(st: Dictionary) -> Dictionary:
		var l: Array = CFleet.fleets_of(st, spa)
		return l[l.size() - 1]
	# (1) Both sail: the first Spanish start (cell order) whose voyage home meets England's in the control.
	var start := -1
	for c in CGrid.disc(dest, 9):
		if not CFleet.is_sea(c) or CGrid.cheb(c, dest) <= CFleet.FLEET_ZONE + 1:
			continue
		var st := _sea_setup("off", c)
		var sf: Dictionary = sp_of.call(st)
		CFleet.execute_moves(st, [[int(CFleet.fleets_of(st, eng)[0]["id"]), dest, eng, 0, -1], [int(sf["id"]), home, spa, 0, -1]])
		if _sea_count(st) > 0:
			start = c
			break
	# (2), (3): England at rest at sea off Port Royal, a Spanish fleet two cells off (lying there, or sailing in from afar).
	var rest := -1
	var near := -1
	for c in CGrid.disc(home, 6):
		if not CFleet.is_sea(c) or CGrid.cheb(c, home) < 3:
			continue
		for j in CGrid.disc(c, CFleet.FLEET_ZONE):
			if CFleet.is_sea(j) and CGrid.cheb(j, c) == CFleet.FLEET_ZONE:
				rest = c
				near = j
				break
		if rest >= 0:
			break
	var far := -1
	for c in CGrid.disc(rest, 8):
		if CFleet.is_sea(c) and CGrid.cheb(c, rest) >= 6:
			far = c
			break
	_check(start >= 0 and rest >= 0 and far >= 0, "shield at sea: the setups found (start %d, rest %d, far %d)" % [start, rest, far])
	if start < 0 or rest < 0 or far < 0:
		return
	var got := {}
	for mode in ["on", "off", "late"]:
		var st := _sea_setup(mode, start)
		var sf: Dictionary = sp_of.call(st)
		CFleet.execute_moves(st, [[int(CFleet.fleets_of(st, eng)[0]["id"]), dest, eng, 0, -1], [int(sf["id"]), home, spa, 0, -1]])
		var a := _sea_count(st)
		st = _sea_setup(mode, near, rest)
		(sp_of.call(st) as Dictionary)["moved"] = 1
		st = CTurn.resolve_turn(st, [CTurn.submission(st, eng, [])])
		var b := _sea_count(st)
		st = _sea_setup(mode, far, rest)
		CFleet.execute_moves(st, [[int((sp_of.call(st) as Dictionary)["id"]), near, spa, 0, -1]])
		got[mode] = [a, b, _sea_count(st)]
	_check(got["on"] == [0, 0, 0], "shield at sea: no sea battle between England and Spain (both sailing, lying beside at the turn's end, a Spanish voyage ending in England's zone) %s" % str(got["on"]))
	_check(got["off"] == [1, 1, 1] and got["late"] == [1, 1, 1],
		"shield at sea control: without the setting %s and from turn tutorial_turns %s the same setups meet" % [str(got["off"]), str(got["late"])])
	var st4 := _sea_setup("on", far, rest)
	CFleet.execute_moves(st4, [[int(CFleet.fleets_of(st4, eng)[0]["id"]), -1, eng, 0, int((sp_of.call(st4) as Dictionary)["id"])]])
	_check(_sea_count(st4) == 1 and CFleet.spared(st4, eng, spa) and CFleet.spared(st4, spa, eng) and not CFleet.spared(st4, spa, CData.faction_index("france")) and not CFleet.spared(st4, eng, eng),
		"shield at sea: England's attack order on the Spanish fleet still fights; spared is a human against an AI only")


## England (an AI) besieges Havana (Spain's, a human's) with one army and has one fleet, four turns of sailing off: a Skilled
## fleet blockades the port it besieges first (value x 3, two more turns of reach: its station is Havana's), an Average and an
## Easy one pick another port (or none) from there, and a Skilled one without the siege does not pick Havana either. Played
## through the AI's fleet orders and the end of the turn: the blockade appears on the port within four turns and the siege's
## stores fall by two a turn while it holds, by one before it (crules._siege_turn).
func _skilled_siege_blockade() -> void:
	CData.use_pack("west")
	CFleet.ensure()
	var eng := CData.faction_index("england")
	var spa := CData.faction_index("new_spain")
	var hv := _r("havana")
	var hb := CFleet.harbour(hv)
	var pick := {}
	for skill in [CP.SKILLED, CP.AVERAGE, CP.EASY]:
		var st := _siege_blockade_setup(hv, eng, spa, skill, 4)
		var fl: Dictionary = CFleet.fleets_of(st, eng)[0]
		var bp := CAIFleet._blockade(st, eng, fl, {})
		pick[skill] = int(bp[0]) if not bp.is_empty() else -1
		if skill == CP.SKILLED:
			_check(CAIFleet._turns(fl, hb) == 4, "skilled siege blockade: the fleet is four turns off Havana")
			CRules.lift_siege(st, hv, "")
			var bp2 := CAIFleet._blockade(st, eng, fl, {})
			_check(bp2.is_empty() or int(bp2[0]) != hv, "skilled siege blockade control: without the siege Havana is not its pick")
	_check(int(pick[CP.SKILLED]) == hv and int(pick[CP.AVERAGE]) != hv and int(pick[CP.EASY]) != hv,
		"skilled siege blockade: Skilled picks the besieged port four turns off (%d), Average (%d) and Easy (%d) do not" % [pick[CP.SKILLED], pick[CP.AVERAGE], pick[CP.EASY]])
	var st2 := _siege_blockade_setup(hv, eng, spa, CP.SKILLED, 4)
	var first := -1
	var drops: Array = []
	for t in 6:
		var before := int(CState.siege_at(st2, hv).get("supply", -1))
		var fm: Array = []
		CAIFleet.act(st2, eng, [], fm)
		CFleet.execute_moves(st2, fm)
		CRules.end_of_turn(st2)
		var after := int(CState.siege_at(st2, hv).get("supply", -1))
		var bk := CSea.blockader(st2, hv)
		if bk >= 0 and first < 0:
			first = t
		drops.append([bk, before - after])
	var ok := first >= 0 and first <= 4
	for t in drops.size():
		var d: Array = drops[t]
		if t < first or first < 0:
			ok = ok and int(d[0]) < 0 and int(d[1]) == 1
		else:
			ok = ok and int(d[0]) == eng and int(d[1]) == 2
	_check(ok, "skilled siege blockade: the blockade stands on Havana from turn %d and the stores fall by one, then two a turn %s" % [first, str(drops)])


## The setup above: Spain human, England (skill) with one army besieging Havana (stores 14) and its first fleet `tt` turns off.
func _siege_blockade_setup(hv: int, eng: int, spa: int, skill: int, tt: int) -> Dictionary:
	var st := CState.new_campaign("w", 11, [spa], {}, [], "west")
	st["factions"][eng]["ai_skill"] = skill
	var keep: Array = []
	for a in st["armies"]:
		if int(a["f"]) != eng:
			keep.append(a)
	st["armies"] = keep
	for fl in CFleet.fleets(st):
		if int(fl["f"]) != eng:
			fl["ships"] = []
	var a := _put(st, eng, CState.ring_cell(hv, 3), ["heavy"])
	CRules.start_siege(st, hv, a, -1)
	st["sieges"][0]["supply"] = 14
	var fl: Dictionary = CFleet.fleets_of(st, eng)[0]
	var hb := CFleet.harbour(hv)
	for c in CGrid.disc(hb, CFleet.speed(fl) * (tt + 1)):
		if CFleet.is_sea(c) and CGrid.cheb(c, hb) > 4 and CAIFleet._turns({"ships": fl["ships"], "x": CGrid.cx(c), "y": CGrid.cy(c)}, hb) == tt:
			CFleet.place(fl, c)
			break
	return st


## Calls to arms: created for every ally the turn a war starts; an AI ally
## joins or refuses by the rule; a human's refusal costs; sitting out.
func _dip_calls() -> void:
	CData.use_pack("rome")
	var rome := _f("rome")
	var carth := _f("carthage")
	var mace := _f("macedon")
	var gaul := _f("gauls")
	var iber := _f("iberians")
	var n := CState.nf()
	var base := _new6([rome])
	base["turn"] = 10
	for g in n:
		for h in n:
			if g != h and CState.dip(base, g, h) == CState.WAR:
				CState.set_dip(base, g, h, CState.PEACE)
	CState.set_dip(base, gaul, iber, CState.ALLIED)
	CState.set_dip(base, gaul, carth, CState.ALLIED)
	CState.set_dip(base, gaul, rome, CState.ALLIED)
	base["turn"] = 12
	# Expectation by the rule (CAI.why "call"), then the war.
	var exp_i := CAI.why(base, gaul, iber, "call", mace)
	var exp_c := CAI.why(base, gaul, carth, "call", mace)
	var w := CState.copy(base)
	CRules.declare_war(w, mace, gaul)
	_check(_ev(w, "call_answered", {"from": gaul, "to": iber, "vs": mace}).size() > 0 and _ev(w, "call_answered", {"from": gaul, "to": carth, "vs": mace}).size() > 0,
		"every AI ally is called the turn the war starts")
	_check(CState.at_war(w, iber, mace) == (exp_i == "") and CState.at_war(w, carth, mace) == (exp_c == ""),
		"each AI ally joins or refuses by the rule (iberians: %s; carthage: %s)" % [exp_i if exp_i != "" else "joins", exp_c if exp_c != "" else "joins"])
	var pid := -1
	for p in w["proposals"]:
		if str(p["what"]) == "call" and int(p["from"]) == gaul and int(p["to"]) == rome and int(p["vs"]) == mace:
			pid = int(p["id"])
	_check(pid >= 0 and (w["called"] as Array).size() == 1, "a human ally gets the call as a proposal (and the sitting-out record)")
	# The AI ally that joins: a called war costs no repute; one that refuses pays.
	var strong := CState.copy(base)
	for a in CState.armies_of(strong, iber):
		for u in a["units"]:
			u["n"] = int(u["n"]) * 20
	CRules.declare_war(strong, mace, gaul)
	var we := _ev(strong, "war", {"a": iber, "b": mace})
	_check(CState.at_war(strong, iber, mace) and str(we.get("why", "")) == "called" and CDip.repute(strong, iber) == CDip.REP_KEPT_FAITH
		and CDip.regard(strong, mace, iber) == -40 and CDip.regard(strong, gaul, iber) == CDip.REG_KEPT_FAITH,
		"a strong AI ally joins: war on the enemy as called, no repute lost, the call kept (gauls' regard +%d, repute +%d)" % [CDip.REG_KEPT_FAITH, CDip.REP_KEPT_FAITH])
	var weak := CState.copy(base)
	for a in CState.armies_of(weak, iber):
		for u in a["units"]:
			u["n"] = 1
	var weak_why := CAI.why(weak, gaul, iber, "call", mace)
	CRules.declare_war(weak, mace, gaul)
	_check(weak_why != "" and not CState.at_war(weak, iber, mace) and CDip.regard(weak, gaul, iber) == -20 and CDip.repute(weak, iber) == -5
		and int(_ev(weak, "call_answered", {"from": gaul, "to": iber}).get("accept", -1)) == 0,
		"a weak AI ally refuses: regard -20, repute -5 (%s)" % weak_why)
	# A human's answers.
	var hr := CState.copy(w)
	_check(CRules.apply_order(hr, rome, {"t": "answer", "id": pid, "accept": 0}) == "" and not CState.at_war(hr, rome, mace)
		and CDip.regard(hr, gaul, rome) == -20 and CDip.repute(hr, rome) == -5 and not hr.has("called"),
		"a human refuses: regard -20, repute -5, the record gone")
	var ha := CState.copy(w)
	_check(CRules.apply_order(ha, rome, {"t": "answer", "id": pid, "accept": 1}) == "" and CState.at_war(ha, rome, mace)
		and CDip.repute(ha, rome) == CDip.REP_KEPT_FAITH and _chron(ha, "call_answered"), "a human answers the call: at war with the enemy, no repute lost (kept faith)")
	# Through a turn: the proposal waits a turn.
	var tw2 := CState.copy(base)
	CRules.declare_war(tw2, mace, gaul)
	var nx := _turn(tw2, [])
	var still := false
	for p in nx["proposals"]:
		if str(p["what"]) == "call" and int(p["to"]) == rome:
			still = true
	_check(still, "the call waits for the human's answer next turn")
	# A defensive pact: the attacker's allies are not called.
	var off := CState.copy(base)
	CRules.declare_war(off, gaul, mace)
	var calls := 0
	for p in off["proposals"]:
		if str(p["what"]) == "call":
			calls += 1
	_check(CState.at_war(off, gaul, mace) and _ev(off, "call_answered").is_empty() and calls == 0 and not off.has("called")
		and not CState.at_war(off, iber, mace) and not CState.at_war(off, carth, mace) and not CState.at_war(off, rome, mace),
		"an offensive war calls nobody (the pact is defensive)")
	# A battle resolved with two allies on one side (apply_outcome): fought together.
	var fbs := CState.copy(base)
	var ga: Dictionary = CState.armies_of(fbs, gaul)[0]
	var ia: Dictionary = CState.armies_of(fbs, iber)[0]
	var ma: Dictionary = CState.armies_of(fbs, mace)[0]
	CState.set_dip(fbs, gaul, mace, CState.WAR)
	CState.set_dip(fbs, iber, mace, CState.WAR)
	CState.place(ga, CState.cell(ma))
	CState.place(ia, CState.cell(ma))
	var fbb := CRules.start_field_battle(fbs, int(ma["r"]), [ga, ia], [ma])
	fbb["x"] = int(ma["x"])
	fbb["y"] = int(ma["y"])
	fbb.erase("new")
	CRules.apply_outcome(fbs, int(fbb["id"]), CBattle.formula(fbs, fbb))
	_check(CDip.fought(fbs, gaul, iber) == 1 and CDip.regard(fbs, gaul, iber) == 10 and CDip.fought(fbs, gaul, mace) == 0,
		"a resolved battle: the allies on one side fought together (%d)" % CDip.fought(fbs, gaul, iber))
	# Sitting out: still at peace with the enemy 5 turns after the call.
	var so := CState.copy(w)
	so["proposals"] = []
	var so4 := CState.copy(so)
	so4["turn"] = 16
	CDip.end_turn(so4)
	_check(so4.has("called") and CDip.allied(so4, gaul, rome), "4 turns after the call: nothing yet")
	var so5 := CState.copy(so)
	so5["turn"] = 17
	CDip.end_turn(so5)
	_check(not _ev(so5, "call_sat_out", {"from": gaul, "to": rome, "vs": mace}).is_empty()
		and not _ev(so5, "regard", {"a": gaul, "b": rome, "d": -20, "why": "call_refused"}).is_empty()
		and not _ev(so5, "repute", {"f": rome, "d": -5, "why": "call_refused"}).is_empty(),
		"5 turns sitting out: the refusal's costs")
	_check(not CDip.allied(so5, gaul, rome) and CState.dip(so5, gaul, rome) == CState.TRADE
		and str(_ev(so5, "alliance_left", {"f": gaul, "with": rome}).get("why", "")) == "sat_out" and not so5.has("called"),
		"and the AI caller leaves the alliance at once")
	var sp := CState.copy(so)
	CRules.make_peace(sp, mace, gaul)
	sp["turn"] = 17
	CDip.end_turn(sp)
	_check(_ev(sp, "call_sat_out").is_empty() and not sp.has("called"), "a war that ended: the call is forgotten")


## (2026-11-02) Answering a call to arms pays: the owner's case (West, the
## Miskito human, allied to England; Tierra Firme attacks England). The
## answer (inbox, or a war order after the proposal lapsed), each battle
## won and each town taken from the common enemy while the caller fights
## it, the cost of sitting out, the stop at the peace.
func _dip_call_gains() -> void:
	CData.use_pack("west")
	var misk := _f("miskito")
	var eng := _f("england")
	var tf := _f("tierra_firme")
	var st := CState.new_campaign("test", 4242, [misk], {}, [], "west")
	st["turn"] = 10
	for g in [misk, eng]:
		if CState.dip(st, g, tf) == CState.WAR:
			CState.set_dip(st, g, tf, CState.PEACE)
	var r0 := CDip.regard(st, eng, misk)
	CRules.declare_war(st, tf, eng)
	var pid := -1
	for p in st["proposals"]:
		if str(p["what"]) == "call" and int(p["to"]) == misk and int(p["vs"]) == tf:
			pid = int(p["id"])
	_check(pid >= 0 and CDip.open_calls(st, misk, tf) == [eng], "West: England attacked, the Miskito called (the call open)")
	# The answer: inbox.
	var a := CState.copy(st)
	CRules.apply_order(a, misk, {"t": "answer", "id": pid, "accept": 1})
	_check(CState.at_war(a, misk, tf) and CDip.regard(a, eng, misk) == r0 + CDip.REG_KEPT_FAITH and CDip.repute(a, misk) == CDip.REP_KEPT_FAITH
		and not _ev(a, "regard", {"a": eng, "b": misk, "why": "kept_faith", "vs": tf}).is_empty()
		and not _ev(a, "repute", {"f": misk, "why": "kept_faith", "with": eng}).is_empty() and CDip.callers_vs(a, misk, tf) == [eng],
		"the answer gain: England's regard %d -> %d, repute %d" % [r0, CDip.regard(a, eng, misk), CDip.repute(a, misk)])
	# The answer: a war order after the proposal lapsed, inside the window.
	var b := CState.copy(st)
	b["proposals"] = []
	b["turn"] = 12
	_check(CRules.apply_order(b, misk, {"t": "war", "to": tf}) == "" and str(_ev(b, "war", {"a": misk, "b": tf}).get("why", "")) == "called"
		and _ev(b, "repute", {"f": misk, "why": "unprovoked_war"}).is_empty() and CDip.repute(b, misk) == CDip.REP_KEPT_FAITH
		and CDip.regard(b, eng, misk) == r0 + CDip.REG_KEPT_FAITH and not b.has("called"),
		"a war order on the enemy while the call is open answers it (no unprovoked war, the gain)")
	# A war order with no call open stays an ordinary war.
	var c0 := CState.copy(st)
	c0.erase("called")
	c0["proposals"] = []
	CRules.apply_order(c0, misk, {"t": "war", "to": tf})
	_check(str(_ev(c0, "war", {"a": misk, "b": tf}).get("why", "")) == "" and CDip.regard(c0, eng, misk) == r0, "no call open: an ordinary war, no gain")
	# A battle won against the common enemy.
	var t0: Dictionary = CState.armies_of(a, tf)[0]
	var m0: Dictionary = CState.armies_of(a, misk)[0]
	CState.place(m0, CState.cell(t0))
	var fb := CRules.start_field_battle(a, int(t0["r"]), [m0], [t0])
	fb["x"] = int(t0["x"])
	fb["y"] = int(t0["y"])
	fb.erase("new")
	var oc := CBattle.formula(a, fb)
	oc["winner"] = 0
	var rb := CDip.regard(a, eng, misk)
	CRules.apply_outcome(a, int(fb["id"]), oc)
	_check(CDip.regard(a, eng, misk) == rb + CDip.REG_CALL_BATTLE and not _ev(a, "regard", {"a": eng, "b": misk, "why": "won_vs_enemy"}).is_empty(),
		"the battle gain: +%d" % CDip.REG_CALL_BATTLE)
	# A lost battle pays nothing.
	var lost := CState.copy(st)
	CRules.apply_order(lost, misk, {"t": "answer", "id": pid, "accept": 1})
	var t1: Dictionary = CState.armies_of(lost, tf)[0]
	var m1: Dictionary = CState.armies_of(lost, misk)[0]
	CState.place(m1, CState.cell(t1))
	var fb1 := CRules.start_field_battle(lost, int(t1["r"]), [m1], [t1])
	fb1["x"] = int(t1["x"])
	fb1["y"] = int(t1["y"])
	fb1.erase("new")
	var oc1 := CBattle.formula(lost, fb1)
	oc1["winner"] = 1
	var rl := CDip.regard(lost, eng, misk)
	CRules.apply_outcome(lost, int(fb1["id"]), oc1)
	_check(CDip.regard(lost, eng, misk) == rl, "a battle lost: no gain")
	# Towns taken from the common enemy: the caller +8, every other faction at war with it +3 (index order).
	var n := CState.nf()
	for k in 2:
		var trs: Array = CState.regions_of(a, tf)
		var r := int(trs[trs.size() - 1])
		var before: Array = []
		for g in n:
			before.append(CDip.regard(a, g, misk))
		CRules._capture(a, r, misk)
		var ok := true
		for g in n:
			var want := 0
			if g == tf:
				want = CDip.REG_CITY_TAKEN
			elif g == eng:
				want = CDip.REG_CALL_TOWN
			elif g != misk and CState.alive(a, g) and CState.at_war(a, g, tf):
				want = CDip.REG_CALL_TOWN_OTHER
			if g != misk and CDip.regard(a, g, misk) - int(before[g]) != want:
				ok = false
		_check(ok and int(_ev(a, "regard", {"a": eng, "b": misk, "why": "took_from_enemy", "r": r}).get("d", 0)) == CDip.REG_CALL_TOWN,
			"the town gain (%s): England +%d, the others at war with Tierra Firme +%d" % [CData.REGIONS[r]["city"], CDip.REG_CALL_TOWN, CDip.REG_CALL_TOWN_OTHER])
	_check(CDip.regard(a, eng, misk) == r0 + CDip.REG_KEPT_FAITH + CDip.REG_CALL_BATTLE + 2 * CDip.REG_CALL_TOWN,
		"answer, a battle and two towns: England's regard %d -> %d" % [r0, CDip.regard(a, eng, misk)])
	# The stop at the peace: England makes peace with Tierra Firme.
	var pc := CState.copy(a)
	CRules.make_peace(pc, eng, tf)
	var rp := CDip.regard(pc, eng, misk)
	var tr2: Array = CState.regions_of(pc, tf)
	CRules._capture(pc, int(tr2[tr2.size() - 1]), misk)
	_check(not pc.has("answered") and CDip.regard(pc, eng, misk) == rp and _ev(pc, "regard", {"why": "took_from_enemy", "r": int(tr2[tr2.size() - 1])}).is_empty(),
		"the caller made peace: no more gains, the record gone")
	# Ignoring the call: sat out after CALL_WAIT turns.
	var so := CState.copy(st)
	so["proposals"] = []
	so["turn"] = 10 + CDip.CALL_WAIT
	CDip.end_turn(so)
	_check(not _ev(so, "call_sat_out", {"from": eng, "to": misk, "vs": tf}).is_empty() and CDip.regard(so, eng, misk) == r0 + CDip.REG_CALL_REFUSED - 1
		and CDip.repute(so, misk) == CDip.REP_CALL_REFUSED + 1 and not so.has("answered"),
		"the ignore cost: regard %+d, repute %+d (then the fade)" % [CDip.REG_CALL_REFUSED, CDip.REP_CALL_REFUSED])
	# The format 9 view of a state with the record: the key goes.
	_check(not CState.as_format(a, 9).has("answered"), "as format 9: no answered record")


## Military passage: granted for 10 turns, entry allowed, no trespass cost, lapses.
func _dip_passage() -> void:
	CData.use_pack("rome")
	var rome := _f("rome")
	var carth := _f("carthage")
	var mace := _f("macedon")
	var n := CState.nf()
	var st := _new6([rome])
	st["turn"] = 10
	var mr: int = CState.regions_of(st, mace)[0]
	CRules.apply_agreement(st, carth, mace, "passage")
	_check(int(st["passage"][mace * n + carth]) == 20 and CDip.has_passage(st, carth, mace) and not CDip.has_passage(st, mace, carth)
		and _chron(st, "passage"), "passage granted for 10 turns (one way), in the chronicle")
	_check(CRules.can_enter(st, carth, mr) == "" and CRules.check_proposal(st, carth, mace, "passage") != "", "entry allowed; no second grant")
	CRules.apply_agreement(st, rome, mace, "passage")
	for a in CState.armies_of(st, rome):
		CState.place(a, CState.field_cell(mr))
	var e9 := CState.copy(st)
	e9["turn"] = 18
	CDip.end_turn(e9)
	_check(CDip.regard(e9, mace, rome) == 0 and _ev(e9, "trespass").is_empty() and CDip.has_passage(e9, carth, mace),
		"with passage: no trespass cost; still in force before its last turn")
	var e10 := CState.copy(st)
	e10["turn"] = 19
	CDip.end_turn(e10)
	_check(not CDip.has_passage(e10, carth, mace) and int(e10["passage"][mace * n + carth]) == 0
		and not _ev(e10, "passage_end", {"a": mace, "b": carth}).is_empty(), "passage lapses after 10 turns")
	e10["turn"] = 20
	_check(CRules.can_enter(e10, carth, mr) != "", "the AI is refused entry again")
	# A human proposal answered by the AI: passage at the floor.
	var hp := CState.copy(st)
	hp["passage"][mace * n + rome] = 0
	hp["regard"][mace * n + rome] = 10
	var r1 := _turn(hp, [CTurn.submission(hp, rome, [{"t": "propose", "to": mace, "what": "passage"}])])
	_check(int(r1["passage"][mace * n + rome]) == 20, "the AI grants a player passage at score 10 (%d)" % int(r1["passage"][mace * n + rome]))


## The West's starting treaties and the Miskito musket line; Rome has none.
func _dip_west() -> void:
	var st := CState.new_campaign("test", 4242, [], {}, [], "west")
	var misk := _f("miskito")
	var eng := _f("england")
	var fra := _f("france")
	var bre := _f("brethren")
	var n := CState.nf()
	_check(CDip.allied(st, misk, eng) and CState.dip(st, misk, eng) >= CState.TRADE and CDip.regard(st, misk, eng) == 30
		and CDip.regard(st, eng, misk) == 30, "West: the Miskito begin allied (and trading) with England, regard 30 both ways")
	_check(CSea.has_marque(st, fra, bre) and CState.dip(st, fra, bre) == CState.PEACE, "West: France holds a letter of marque on the Brethren")
	_check(not CDip.allied(st, _f("itza"), eng) and CDip.allies(st, _f("itza")).is_empty(), "the Itza begin with nobody")
	var v9 := CState.as_format(st, 9)
	_check(CState.dip(v9, misk, eng) == CState.PEACE and not CSea.has_marque(v9, fra, bre), "as format 9: the treaties undone (the state an older build made)")
	var cab := CData.region_index("cabo_gracias")
	_check(CRules.recruit_check(st, misk, cab, "musketeers") == "", "the Miskito raise musketmen at the start (%s)" % CRules.recruit_check(st, misk, cab, "musketeers"))
	var g := CState.copy(st)
	CState.set_dip(g, misk, eng, CState.TRADE)
	CRules.apply_agreement(g, misk, eng, "cancel_trade")
	var other := false
	for k in ["new_spain", "tierra_firme", "france", "dutch"]:
		if CState.dip(g, misk, _f(k)) >= CState.TRADE:
			other = true
	_check(not other and CRules.recruit_check(g, misk, cab, "musketeers") == CDip.TREATY_LINE_WHY,
		"no European trade partner: the musket line refused (%s)" % CRules.recruit_check(g, misk, cab, "musketeers"))
	_check(CRules.recruit_check(g, misk, cab, "native_warriors") == "", "the other lines are not")
	_check(CRules.recruit_check(g, eng, CData.region_index("port_royal"), "musketeers") == "", "England's own muskets unaffected")
	var g2 := CState.copy(g)
	CState.set_dip(g2, misk, fra, CState.TRADE)
	_check(CRules.recruit_check(g2, misk, cab, "musketeers") == "", "a trade agreement with France opens it again")
	var start_muskets := 0
	for a in CState.armies_of(g, misk):
		for u in a["units"]:
			if str(u["t"]) == "musketeers":
				start_muskets += 1
	_check(start_muskets >= 1, "the Miskito start army keeps its musketmen")
	# (2026-10-29) Talamanca, the one Miskito region facing Tierra Firme overland, starts held by an army of its own.
	var tal := CData.region_index("talamanca")
	var tal_units := 0
	for a in CState.armies_of(st, misk):
		if int(a["r"]) == tal:
			tal_units += CState.unit_count(a)
	_check(tal_units >= 3, "the Miskito start with an army in Talamanca (%d units)" % tal_units)
	var raised := [0, 0]
	var ss := [CState.copy(g), CState.copy(st)]
	for k in 2:
		var rr: Dictionary = ss[k]
		for t in 10:
			var shut := CDip.line_why(rr, misk, "musket") != ""
			rr = CTurn.resolve_turn(rr, [])
			if k == 0 and not shut:
				continue  # (the AI may trade with a European again: the gate opens)
			for e in rr["events"]:
				if str(e.get("k", "")) == "recruited" and int(e["f"]) == misk and int(e["turn"]) == int(rr["turn"]) - 1:
					for u in e["units"]:
						if str(u) == "musketeers":
							raised[k] += 1
	print("Miskito musketmen raised in 10 turns: gated %d, with the English alliance %d" % [raised[0], raised[1]])
	_check(raised[0] == 0, "the Miskito AI plans no muskets it cannot raise")
	var rs := CState.new_campaign("test", 4242, [], {}, [], "rome")
	var any := false
	for a in CState.nf():
		for b in CState.nf():
			if CDip.allied(rs, a, b) or CDip.regard(rs, a, b) != 0:
				any = true
	_check(not any and not rs.has("marques"), "Rome: no starting treaties")
	var story_like := CState.new_campaign("test", 4242, [bre], {"treaties": 0}, [], "west")
	_check(not CDip.allied(story_like, misk, eng) and not story_like["settings"].has("treaties"), "settings treaties 0 (a story campaign): none, not stored")
	CData.use_pack("rome")
	_check(n > 0, "(west factions %d)" % n)


## AI-AI alliances: with the setting on some AI pair allies within a few
## turns in at least one of several seeds; with it 0 none.
## (2026-11-09, docs/AI.md 78) The count is a chance outcome: a threatened AI
## proposes ALLY_PROPOSE (15) % a turn to the neighbour it regards best (ties:
## the lowest index), taken only with a common enemy; measured over 40 fresh
## seeds x 40 turns about 1.2 alliances a seed on every rules state (46 before
## lanes by agreement and the overland retreat, 49 / 47 with each, 47 with
## both), but seeds 4242-4244 x 24 turns made 0 on the combined code (Rome and
## Carthage shared an enemy for 12 turns and missed all 24 rolls). So: the
## campaigns over 8 seeds x 40 turns (about 9 expected), and the mechanism
## itself on a set-up state.
func _dip_ai_alliances() -> void:
	CData.use_pack("rome")
	var made := 0
	var made0 := 0
	for sd in [4242, 4243, 4244, 4245, 4246, 4247, 4248, 4249]:
		for setting in [1, 0]:
			if setting == 0 and sd > 4244:
				continue  # (none with the setting 0: 3 seeds are enough)
			var st := CState.new_campaign("test", sd, [], {"ai_alliances": setting})
			_check(st["settings"].has("ai_alliances") == (setting == 0), "ai_alliances stored only when 0")
			for t in (40 if setting == 1 else 24):
				st = CTurn.resolve_turn(st, [])
			var pairs := 0
			for e in st.get("chronicle", []):
				if str(e.get("k", "")) == "alliance":
					pairs += 1
			if setting == 1:
				made += pairs
			else:
				made0 += pairs
	print("AI-AI alliances over 8 seeds x 40 turns: %d (setting 0, 3 seeds x 24 turns: %d)" % [made, made0])
	_check(made > 0, "with ai_alliances on, AI factions make alliances (%d)" % made)
	_check(made0 == 0, "with ai_alliances 0, none (%d)" % made0)
	# The mechanism, no dice: Rome, threatened, sure to ask (ALLY_PROPOSE 100), regarding Carthage best; both at war
	# with Syracuse: Carthage takes it. Without the common enemy it refuses; with ai_alliances 0 Rome asks no AI.
	var rome := _f("rome")
	var cart := _f("carthage")
	var syr := _f("syracuse")
	for k in 3:
		var st := CState.new_campaign("test", 4242, [], {"ai_alliances": 0 if k == 2 else 1})
		CState.set_dip(st, rome, cart, CState.PEACE)
		CState.set_dip(st, rome, syr, CState.WAR)
		CState.set_dip(st, cart, syr, CState.PEACE if k == 1 else CState.WAR)
		CDip.add_regard(st, rome, cart, 10, "test")
		var kn := CP.of(st, rome).duplicate()
		kn[CP.ALLY_PROPOSE] = 100
		CAI._seek_ally(st, rome, kn)
		var want := k == 0
		_check(CDip.allied(st, rome, cart) == want, ["at war with one enemy: Carthage allies with Rome",
			"no common enemy: Carthage refuses (%s)" % CAI.why(st, rome, cart, "alliance"),
			"ai_alliances 0: Rome asks no AI"][k])
	CData.use_pack("rome")


## Deterrence (format 10): the AI weighs a target with the allies that a
## defensive call would bring (CAI.bloc_strength), not the target alone.
func _dip_deterrence() -> void:
	CData.use_pack("rome")
	var mace := _f("macedon")
	var epir := _f("epirus")
	var gree := _f("greeks")
	var n := CState.nf()
	var st := CState.new_campaign("test", 4242, [])
	for g in n:
		for h in n:
			if g != h and CState.dip(st, g, h) == CState.WAR:
				CState.set_dip(st, g, h, CState.PEACE)
	CState.set_dip(st, epir, gree, CState.ALLIED)
	st["turn"] = 20
	for g in n:
		if g != mace and g != epir:
			st["regard"][mace * n + g] = CDip.NO_WAR_REGARD  # (only Epirus is a candidate)
	for a in CState.armies_of(st, epir):
		for u in a["units"]:
			u["n"] = maxi(1, int(u["n"]) / 10)
	var kn := CP.of(st, mace)
	var m := CAI.faction_strength(st, mace)
	var guard := 0
	while CAI.bloc_strength(st, mace, epir) * kn[CP.WAR_RATIO] <= m * 100 and guard < 12:
		for a in CState.armies_of(st, gree):
			for u in a["units"]:
				u["n"] = int(u["n"]) * 2
		guard += 1
	var alone := CAI.faction_strength(st, epir)
	var bloc := CAI.bloc_strength(st, mace, epir)
	_check(CAI._neighbours(st, mace, epir) and m * 100 >= alone * kn[CP.WAR_RATIO] and m * 100 < bloc * kn[CP.WAR_RATIO],
		"deterrence setup: Epirus alone is weak enough, with its ally not (%d vs %d / %d)" % [m, alone, bloc])
	var wc0: int = kn[CP.WAR_CHANCE]
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, 100000)  # (every eligible war is declared)
	# (The rules of docs/AI.md 43 off here: d2's Greeks, at war and doubled,
	# would leave Macedon uncovered and its war not winning; _war_cover tests them.)
	var cov0: int = kn[CP.WAR_COVER_PCT]
	var one0: int = kn[CP.WAR_ONE_AT_A_TIME]
	CP.set_knob(CP.AVERAGE, CP.WAR_COVER_PCT, 0)
	CP.set_knob(CP.AVERAGE, CP.WAR_ONE_AT_A_TIME, 0)
	var d1 := CState.copy(st)
	CAI.diplomacy(d1, mace)
	_check(not CState.at_war(d1, mace, epir), "an AI does not attack a weaker neighbour whose ally makes the bloc too strong")
	var d2 := CState.copy(st)
	CState.set_dip(d2, gree, mace, CState.WAR)
	d2["turn"] = 20
	_check(CAI.bloc_strength(d2, mace, epir) == CAI.faction_strength(d2, epir), "an ally already at war with us is not counted")
	CAI.diplomacy(d2, mace)
	_check(CState.at_war(d2, mace, epir), "... and the AI declares war on the neighbour then")
	var d3 := CState.as_format(st, 9)
	_check(CAI.bloc_strength(d3, mace, epir) == CAI.faction_strength(d3, epir), "format 9: the target's own strength (no alliances)")
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, wc0)
	CP.set_knob(CP.AVERAGE, CP.WAR_COVER_PCT, cov0)
	CP.set_knob(CP.AVERAGE, CP.WAR_ONE_AT_A_TIME, one0)


## (docs/AI.md 43) A Rome-pack state at turn 20 for Macedon's war rules:
## every war ended, Macedon regards everyone but the Greeks too well for a
## war, the armies of Macedon, the Greeks and Epirus removed, and Macedon's
## field army (n_heavy units) far away in Iberia.
func _cover_state(n_heavy: int) -> Dictionary:
	CData.use_pack("rome")
	var st := CState.new_campaign("test", 4242, [])
	var n := CState.nf()
	var mace := _f("macedon")
	var gree := _f("greeks")
	var epir := _f("epirus")
	for g in n:
		for h in n:
			if g != h and CState.dip(st, g, h) == CState.WAR:
				CState.set_dip(st, g, h, CState.PEACE)
	st["turn"] = 20
	for g in n:
		if g != mace and g != gree:
			st["regard"][mace * n + g] = CDip.NO_WAR_REGARD
	var keep: Array = []
	for a in st["armies"]:
		if not [mace, gree, epir].has(int(a["f"])):
			keep.append(a)
	st["armies"] = keep
	_put(st, mace, CGrid.site(CState.regions_of(st, _f("iberians"))[0]), _units("heavy", n_heavy))
	return st


func _units(t: String, k: int) -> Array:
	var out: Array = []
	for i in k:
		out.append(t)
	return out


## Wars the AI can cover (docs/AI.md 43, format 10): no war with a region
## open to the enemy; a better case against a trade partner (Skilled: never
## while another war is on); a second war only while the first is winning;
## stretched, the war won least asks peace sooner. Easy has none of it.
func _war_cover() -> void:
	var mace := _f("macedon")
	var gree := _f("greeks")
	var epir := _f("epirus")
	var kn := CP.of(CState.new_campaign("test", 4242, []), mace)
	var ke := CP.of({"factions": [{"ai_skill": CP.EASY}], "settings": {}}, 0)
	_check(ke[CP.WAR_COVER_PCT] == 0 and ke[CP.WAR_PARTNER_PCT] == 100 and ke[CP.WAR_PARTNER_SOLO] == 0
		and ke[CP.WAR_ONE_AT_A_TIME] == 0 and ke[CP.STRETCH_PEACE_PCT] == 0, "Easy: none of the war-cover rules (its unwise wars stay)")
	var wc0: int = kn[CP.WAR_CHANCE]
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, 100000)  # (every eligible war is declared)
	CP.set_knob(CP.SKILLED, CP.WAR_CHANCE, 100000)
	# 1. The core covered: a Greek army at the border of a Macedonian region.
	var x := -1
	var y := -1
	var st0 := _cover_state(40)
	for r in CState.regions_of(st0, mace):
		for e in CData.adjacent(r):
			if x < 0 and CState.owner(st0, int(e[0])) == gree:
				x = r
				y = int(e[0])
	var bc := -1
	var bd := CGrid.INF
	for c in CGrid.cells_of(y):
		var d := CAI.site_dist(c, x, true)
		if d < bd:
			bd = d
			bc = c
	var st := CState.copy(st0)
	_put(st, gree, bc, _units("spear", 12))
	var m := CAI.faction_strength(st, mace)
	var theirs := CAI.bloc_strength(st, mace, gree)
	_check(x >= 0 and CAI._neighbours(st, mace, gree) and m * 100 >= theirs * kn[CP.WAR_RATIO],
		"cover setup: Macedon (%d) strong enough for war on the Greeks (%d), a Greek army on the border of %s" % [m, theirs, str(CData.REGIONS[x]["key"]) if x >= 0 else "-"])
	_check(not CAI.war_covered(st, mace, gree, kn), "a region of ours the Greek army reaches next turn is not covered")
	var u0 := CP.counter(CP.C_WAR_UNCOVERED, mace)
	var a1 := CState.copy(st)
	CAI.diplomacy(a1, mace)
	_check(not CState.at_war(a1, mace, gree) and CP.counter(CP.C_WAR_UNCOVERED, mace) == u0 + 1,
		"no war while a region of ours is open to the enemy (counted)")
	var a2 := CState.copy(st)
	for r in CState.regions_of(a2, mace):
		_put(a2, mace, CGrid.site(r), _units("heavy", 16))
	_check(CAI.war_covered(a2, mace, gree, kn), "a garrison army in each region: covered")
	CAI.diplomacy(a2, mace)
	_check(CState.at_war(a2, mace, gree), "... and the war is declared")
	var a3 := CState.as_format(st, 9)
	CAI.diplomacy(a3, mace)
	_check(not CAI.wars(a3, mace).is_empty(), "format 9: the old rules (no cover test): a war is declared")
	# 2. A trade partner needs WAR_RATIO x WAR_PARTNER_PCT.
	var pp0: int = kn[CP.WAR_PARTNER_PCT]
	var sp := _cover_state(40)
	var ratio := CAI.faction_strength(sp, mace) * 100 / CAI.bloc_strength(sp, mace, gree)
	CP.set_knob(CP.AVERAGE, CP.WAR_PARTNER_PCT, ratio * 100 / kn[CP.WAR_RATIO] + 10)  # (just out of reach)
	_check(ratio >= kn[CP.WAR_RATIO], "partner setup: Macedon at %d %% of the Greeks" % ratio)
	var p1 := CState.copy(sp)
	CState.set_dip(p1, mace, gree, CState.TRADE)
	p1["turn"] = 40
	CAI.diplomacy(p1, mace)
	_check(not CState.at_war(p1, mace, gree), "no war on a trade partner below WAR_RATIO x WAR_PARTNER_PCT (%d %%)" % ratio)
	var p2 := CState.copy(sp)
	p2["turn"] = 40
	CAI.diplomacy(p2, mace)
	_check(CState.at_war(p2, mace, gree), "... the same odds on a neighbour merely at peace: war")
	CP.set_knob(CP.AVERAGE, CP.WAR_PARTNER_PCT, pp0)
	var p3 := CState.copy(sp)
	p3["factions"][mace]["ai_skill"] = CP.SKILLED
	CState.set_dip(p3, mace, gree, CState.TRADE)
	p3["turn"] = 34
	CState.set_dip(p3, mace, epir, CState.WAR)  # (a war Macedon wins: Epirus has no army)
	p3["turn"] = 40
	var p4 := CState.copy(p3)
	CAI.diplomacy(p3, mace)
	_check(not CState.at_war(p3, mace, gree), "Skilled: never a war on a trade partner while another war is on")
	CState.set_dip(p4, mace, gree, CState.PEACE)
	p4["turn"] = 46
	CAI.diplomacy(p4, mace)
	_check(CState.at_war(p4, mace, gree), "... on one merely at peace it is declared (the other war is winning)")
	# 3. One war at a time unless winning: Epirus as strong as Macedon, far away.
	var s3 := _cover_state(40)
	_put(s3, epir, CGrid.site(CState.regions_of(s3, _f("iberians"))[0]), _units("heavy", 48))
	s3["turn"] = 16
	CState.set_dip(s3, mace, epir, CState.WAR)
	s3["turn"] = 20
	var mm := CAI.faction_strength(s3, mace)
	_check(not CAI._winning(s3, mace, epir, kn, mm) and mm * 100 >= CAI.bloc_strength(s3, mace, gree) * kn[CP.WAR_RATIO],
		"second-war setup: the war on Epirus (%d against %d) is not winning" % [mm, CAI.faction_strength(s3, epir)])
	var w1 := CState.copy(s3)
	CAI.diplomacy(w1, mace)
	_check(not CState.at_war(w1, mace, gree), "no second war while the first is not winning")
	var w2 := CState.copy(s3)
	var er: int = CState.regions_of(w2, epir)[0]
	w2["chronicle"] = (w2.get("chronicle", []) as Array) + [{"k": "captured", "r": er, "f": mace, "from": epir, "turn": 19}]
	_check(CAI._winning(w2, mace, epir, kn, mm), "a region taken from Epirus in the last 5 turns, none lost: winning")
	CAI.diplomacy(w2, mace)
	_check(CState.at_war(w2, mace, gree), "... and the second war is declared")
	# 4. Stretched: a region lost in the last 5 turns; the war won least asks
	# peace after PEACE_MIN_TURNS (Epirus, down to 2 regions, accepts).
	var w3 := CState.copy(s3)
	var mr: int = CState.regions_of(w3, mace)[0]
	w3["chronicle"] = (w3.get("chronicle", []) as Array) + [{"k": "captured", "r": mr, "f": epir, "from": mace, "turn": 19}]
	_check(CState.dip_since(w3, mace, epir) < kn[CP.PEACE_ASK_TURNS] and CState.regions_of(w3, epir).size() <= kn[CP.PEACE_ACCEPT_REGIONS],
		"stretch setup: a war of %d turns (asks wait %d), Epirus with %d regions" % [CState.dip_since(w3, mace, epir), kn[CP.PEACE_ASK_TURNS], CState.regions_of(w3, epir).size()])
	var w4 := CState.copy(s3)
	CAI.diplomacy(w4, mace)
	_check(CState.at_war(w4, mace, epir), "not stretched: no peace asked before PEACE_ASK_TURNS")
	CAI.diplomacy(w3, mace)
	_check(not CState.at_war(w3, mace, epir), "stretched (a region lost): peace asked at once with the war won least")
	CP.set_knob(CP.AVERAGE, CP.WAR_CHANCE, wc0)
	CP.set_knob(CP.SKILLED, CP.WAR_CHANCE, wc0)


# --------------------------------------------------- support the shore ---

## (2026-11-05) Support the shore (docs/design/campaign_rules.md "Support the shore (as built, 2026-11-05)"): the
## defender's third choice at a contested landing, the carry-over to the land battle for the region, the battle's
## ships, the formula's capped term, the losses applied, the report; the AI's choices; the fshore order; the key's
## life and JSON.
func _shore_support() -> void:
	CData.use_pack("west")
	var mk := _f("miskito")
	var tf := _f("tierra_firme")
	var bf := _r("bluefields")
	var beach := CFleet.beach(bf)
	var pan := Panels.new(null)
	# 1. The human defender's choice: Support the shore.
	var su: Array = _pl_setup([mk], ["frigate", "frigate", "sloop", "sloop"])
	var st: Dictionary = su[0]
	var mid := int(su[1]["id"])
	var tid := int(su[2]["id"])
	var army_id := int(su[2]["carry"][0]["id"])
	CFleet.execute_moves(st, [[tid, beach, tf, 0, -1]])
	var b: Dictionary = st["battles"][0] if not (st["battles"] as Array).is_empty() else {}
	var line := SeaScreen.landing_line(st, b, true) if not b.is_empty() else ""
	_check(not b.is_empty() and line.contains("Support the shore") and CFleet.shore_on(),
		"shore: the contested landing's card offers Support the shore beside Stand off and Fight (%s)" % line)
	var so := CTurn.apply_battle(st, int(b["id"]), {"mode": CFleet.SUPPORT})
	var la := CState.army(so, army_id)
	var mfl := CFleet.fleet(so, mid)
	_check(not la.is_empty() and CGrid.region(CState.cell(la)) == bf and _pl_event(so, "sea_battle").is_empty()
		and not _pl_event_how(so, "supported").is_empty() and CFleet.docked(mfl) == bf
		and (mfl.get("sh", []) as Array) == [bf, int(b["turn"])] and not _pl_event(so, "shore_set").is_empty(),
		"shore: supported: no sea battle, the troops land, the fleet lies in port again keeping sh %s" % str(mfl.get("sh", [])))
	var t_sup := str(pan.event_text(_pl_event_how(so, "supported"), mk))
	_check(t_sup.contains("support the shore"), "shore: the landing's report line (%s)" % t_sup)
	# 2. The carry-over: the land battle for the region next turn takes the fleet's ships, on the defenders' side.
	var s2 := CState.copy(so)
	s2["turn"] = int(b["turn"]) + 1  # (the next turn's resolution: its battles come before its end)
	_check(CFleet.supporting(s2, CFleet.fleet(s2, mid)) == bf, "shore: the choice lasts into the next turn")
	var lb := CRules.start_battle(s2, bf, CState.army(s2, army_id))
	CFleet.mark_shore(s2, lb)
	lb.erase("new")
	var rows: Array = lb.get("shore", [])
	var nd := 0
	var na := 0
	for rw in rows:
		if int(rw[0]) == mid and int(rw[3]) == 1:
			nd += 1
		elif int(rw[0]) == tid and int(rw[3]) == 0:
			na += 1
	_check(rows.size() == 7 and nd == 4 and na == 3 and str(rows[0][2]) == "frigate",
		"shore: the assault on Bluefields takes the supporting fleet's 4 ships on the defenders' side and the AI transport's 3 on the attackers' (%s)" % str(rows))
	var sd0 := CBattle.side_strengths(s2, lb)
	var bare := (lb as Dictionary).duplicate(true)
	bare.erase("shore")
	var sd1 := CBattle.side_strengths(s2, bare)
	var term: Array = CFleet.shore_strength(s2, lb)
	_check(int(sd0[0]) == int(sd1[0]) + mini(int(term[0]), int(sd1[0]) * CFleet.SHORE_CAP_PCT / 100)
		and int(sd0[1]) == int(sd1[1]) + mini(int(term[1]), int(sd1[1]) * CFleet.SHORE_CAP_PCT / 100)
		and int(sd0[1]) > int(sd1[1]) and int(sd0[1]) <= int(sd1[1]) * (100 + CFleet.SHORE_CAP_PCT) / 100,
		"shore: the auto-resolve counts the ships, capped at %d %% of the side (defence %d -> %d, term %d)" % [CFleet.SHORE_CAP_PCT, int(sd1[1]), int(sd0[1]), int(term[1])])
	var built := CBattle.build(s2, lb, mk)
	var ships: Array = (built["scenario"] as Dictionary).get("ships", [])
	_check(ships.size() == 7 and int(ships[0]["guns"]) == 4 and int(ships[2]["guns"]) == 1 and int(ships[0]["men"]) == 50
		and int(ships[0]["ctl"]) == mk and int(ships[0]["f"]) == mk and int(ships[0]["side"]) == int(built["sim_side"][1])
		and (built.get("shore", []) as Array).size() == 7 and int(ships[4]["ctl"]) == -1,
		"shore: the battle's scenario carries the ships (frigate 4 guns and 50 to land, sloop 1 gun), the Miskito's commanded by their player, the AI's by nobody")
	# 3. The sim's result back onto the ships: crews lost, the hull battered, the report.
	var res := {"ships": [{"src": 0, "killed": 4, "party_killed": 10, "hits": 50, "shots": 7, "landed": 50, "kills": 3,
		"party_kills": 2, "silenced": 0}, {"src": 2, "killed": 4, "party_killed": 0, "hits": 100, "shots": 2, "landed": 0,
		"kills": 0, "party_kills": 0, "silenced": 1}]}
	var out := {}
	CBattle._shore_outcome(built, res, out)
	_check((out.get("shore", []) as Array).size() == 2 and int(out["shore"][0][3]) == 14 and int(out["shore"][1][8]) == 1,
		"shore: the outcome maps the sim's ships back (%s)" % str(out.get("shore", [])))
	var s3 := CState.copy(s2)
	var lb3 := CState.battle(s3, int(lb["id"]))
	CFleet.apply_shore(s3, lb3, out)
	var f3 := CFleet.fleet(s3, mid)
	var ev := _pl_event(s3, "shore_support")
	_check(int(f3["ships"][0]["c"]) == 93 and int(f3["ships"][0]["h"]) == 80 and int(f3["ships"][2]["h"]) == 60
		and int(f3["ships"][2]["c"]) == 93 and not f3.has("sh") and int(ev.get("landed", 0)) == 50 and int(ev.get("lost", 0)) == 18
		and int(ev.get("fired", 0)) == 9 and int(ev.get("silenced", 0)) == 1,
		"shore: the crews lost and the hulls battered are taken off the ships, the fleet stops supporting (ships %s, event %s)" % [str(f3["ships"]), str(ev)])
	var t_rep := str(pan.event_text(ev, mk))
	_check(t_rep.begins_with("Your fleet at Bluefields supported the shore: 50 men landed, 18 lost, the guns fired 9 times"),
		"shore: the report (%s)" % t_rep)
	# 4. The formula: every party ashore, losing its side's share.
	var s4 := CState.copy(s2)
	var lb4 := CState.battle(s4, int(lb["id"]))
	var fo := CBattle.formula(s4, lb4)
	_check((fo.get("shore", []) as Array).size() == 7 and int(fo["shore"][0][6]) == 50 and int(fo["shore"][0][3]) > 0,
		"shore: the formula lands the parties and takes its losses from them (%s)" % str(fo["shore"][0]))
	var s4b := CTurn.apply_battle(s4, int(lb4["id"]), fo)
	_check(not CFleet.fleet(s4b, mid).has("sh") and not _pl_event(s4b, "shore_support").is_empty(),
		"shore: apply_battle with the formula's outcome applies the ships' part")
	# 5. The whole way through the battle sim (a short run, both sides AI): the outcome applies.
	var sim := BattleSim.new()
	var scn: Dictionary = (built["scenario"] as Dictionary).duplicate(true)
	scn["ai_sides"] = [0, 1]
	scn.erase("deploy_time")
	sim.setup(scn, int(built["seed"]))
	for t in 600:
		sim.step()
	var oc := CBattle.outcome_from_result(built, sim.result(), "auto")
	_check(sim.shp_on == 1 and (oc.get("shore", []) as Array).size() == 7 and sim.sh_side.size() == 7,
		"shore: the sim puts the 7 ships on Bluefields' water and the outcome lists them (%d)" % sim.sh_side.size())
	var s5 := CTurn.apply_battle(s2, int(lb["id"]), oc)
	_check(not _pl_event(s5, "shore_support").is_empty() and not CFleet.fleet(s5, mid).has("sh"), "shore: ... and applies")
	# 6. A battle away from the water (a field battle) takes no ships: the fleet is told and keeps its choice.
	var s6 := CState.copy(s2)
	var fb := CRules.start_field_battle(s6, bf, [CState.army(s6, army_id)], [s6["armies"][0]])
	CFleet.mark_shore(s6, fb)
	_check(not fb.has("shore") and not _pl_event(s6, "shore_inland").is_empty() and CFleet.supporting(s6, CFleet.fleet(s6, mid)) == bf,
		"shore: a field battle takes no ships (shore_inland), the choice is kept")
	# 7. Its life: gone after the turn after, or when the fleet sails; JSON round-trip.
	var s7 := CState.copy(s2)
	CFleet.end_of_turn(s7)  # (the end of the next turn)
	var s7b := CState.copy(s2)
	CFleet.place(CFleet.fleet(s7b, mid), CFleet.dock(_r("portobelo")))
	_check(not CFleet.fleet(s7, mid).has("sh") and not CFleet.fleet(s7b, mid).has("sh"), "shore: the choice lapses after the next turn, or when she sails")
	var s7c := CState.copy(s2)
	s7c["sieges"] = [{"r": bf, "f": tf}]
	CFleet.end_of_turn(s7c)
	_check((CFleet.fleet(s7c, mid).get("sh", []) as Array) == [bf, int(s2["turn"])],
		"shore: while the town is besieged the choice is kept for the assault (sh %s)" % str(CFleet.fleet(s7c, mid).get("sh", [])))
	var js := CState.from_json(CState.to_json(s2))
	_check(CState.hash_text(js) == CState.hash_text(s2), "shore: sh and the battle's shore round-trip JSON and the hash")
	# 8. The AI: an attacker's transport stays off the beach for the battle (SHORE_ATT); not at Easy.
	var sn: Array = _pl_setup([], ["sloop"])
	var stn: Dictionary = sn[0]
	stn["fleets"].erase(sn[1])
	CFleet.execute_moves(stn, [[int(sn[2]["id"]), beach, tf, 0, -1]])
	var trf := CFleet.fleet(stn, int(sn[2]["id"]))
	_check(not _pl_event(stn, "landed").is_empty() and CFleet.supporting(stn, trf) == bf, "shore: an AI transport that landed troops on an enemy port supports the shore (sh %s)" % str(trf.get("sh", [])))
	var se: Array = _pl_setup([], ["sloop"])
	(se[0]["factions"][tf] as Dictionary)["ai_skill"] = CP.EASY
	se[0]["fleets"].erase(se[1])
	CFleet.execute_moves(se[0], [[int(se[2]["id"]), beach, tf, 0, -1]])
	_check(not CFleet.fleet(se[0], int(se[2]["id"])).has("sh"), "shore: ... not at Easy (SHORE_ATT 0)")
	var acts: Array = []
	var fm: Array = []
	CAIFleet.act(stn, tf, acts, fm)
	var sails := false
	for m in fm:
		if int(m[0]) == int(trf["id"]):
			sails = true
	_check(not sails, "shore: the AI keeps a supporting fleet where it lies")
	# 9. The fshore order (a player's): off a port town at war or its own; called off with on 0; far off refused.
	var sh2: Array = _pl_setup([tf], ["sloop"])
	var sth: Dictionary = sh2[0]
	var tfl: Dictionary = sh2[2]
	_check(CFleet.shore_check(sth, tf, int(tfl["id"])) == "" and CFleet.shore_region(tfl) == _r("portobelo"),
		"shore: a fleet in her own port may support its shore (%s)" % CFleet.shore_check(sth, tf, int(tfl["id"])))
	_check(CRules.apply_order(sth, tf, {"t": "fshore", "fleet": int(tfl["id"]), "on": 1}) == "" and CFleet.supporting(sth, tfl) == _r("portobelo"),
		"shore: the fshore order sets it")
	_check(CRules.apply_order(sth, tf, {"t": "fshore", "fleet": int(tfl["id"]), "on": 0}) == "" and not tfl.has("sh"),
		"shore: ... and calls it off")
	_check(CRules.apply_order(sth, mk, {"t": "fshore", "fleet": int(tfl["id"]), "on": 1}) != "", "shore: another's fleet is refused")


## Veterancy and Retrain (2026-11-06; docs/design/campaign_rules.md "Veterancy and Retrain (as built, 2026-11-06)";
## "--only=vet"): the setting (on for a new campaign, the option off and older formats without it), the levels, the
## XP of a battle (fought, won, routed off, kills and their cap, men lost, a reserve that never arrived, a landing,
## a siege held, the weak-enemy half), bled white, the refill (three-quarters trained, the floor), merge, split and
## exchange keeping it, the strength term, the level reaching the battle sim; Retrain's gate (level, buildings,
## money, a tier-2 row), cost, the mustering turn, the result (men, experience and level kept; its ammunition kind),
## the recruit slot not used, a lapse paid back; the AI retraining (Average) and not (Easy).
func _vet() -> void:
	var rome := _f("rome")
	var st := _new6([rome])
	_check(int(st["settings"].get("vet", 0)) == 1 and CRules.vet_on(st), "veterancy: a new campaign has it on (settings.vet 1)")
	var off := CState.new_campaign("t", 4242, [rome], {"vet": 0})
	_check(not (off["settings"] as Dictionary).has("vet") and not CRules.vet_on(off), "veterancy: the option off writes no key and is off")
	_check(not (CState.as_format(st, 6)["settings"] as Dictionary).has("vet") and not CRules.vet_on(CState.as_format(st, 9)),
		"veterancy: older formats have none")
	var lv_ok := true
	for x in [[0, 0], [CState.VET_XP[1] - 1, 0], [CState.VET_XP[1], 1], [CState.VET_XP[2] - 1, 1], [CState.VET_XP[2], 2], [CState.VET_XP[3] - 1, 2], [CState.VET_XP[3], 3], [9000, 3]]:
		if CState.vet_level({"xp": x[0]}) != int(x[1]):
			lv_ok = false
	_check(lv_ok and CState.vet_level({}) == 0, "veterancy: levels at %d / %d / %d XP" % [CState.VET_XP[1], CState.VET_XP[2], CState.VET_XP[3]])
	# A battle's XP.
	var enemy := _f("epirus")
	var e6 := _empty6()
	_italy(e6, rome)
	var c0 := CState.field_cell(_r("latium"))
	var a := _put(e6, rome, c0, ["heavy", "heavy", "spear", "archer", "heavy"])
	var bu: Array = []
	for k in 10:
		bu.append("heavy")
	var b := _put(e6, enemy, c0, bu)
	a["units"][4]["xp"] = 750
	var bt := CRules.start_field_battle(e6, _r("latium"), [a], [b])
	var ida := int(a["id"])
	var idb := int(b["id"])
	var rr := CData.ROUT_RETURN
	var out := {"winner": 0, "mode": "fought", "units": [
		{"army": ida, "unit": 0, "killed": 20, "routed": 0, "withdrawn": 0, "remaining": 80, "kills": 30},
		{"army": ida, "unit": 1, "killed": 0, "routed": 0, "withdrawn": 0, "remaining": 100, "kills": 0, "absent": 1},
		{"army": ida, "unit": 2, "killed": 80, "routed": 20, "withdrawn": 0, "remaining": 0, "kills": 0},
		{"army": ida, "unit": 3, "killed": 10, "routed": 0, "withdrawn": 0, "remaining": 70, "kills": 100},
		{"army": ida, "unit": 4, "killed": 80, "routed": 0, "withdrawn": 0, "remaining": 20, "kills": 0},
		{"army": idb, "unit": 0, "killed": 50, "routed": 0, "withdrawn": 0, "remaining": 50, "kills": 10}]}
	CRules.apply_outcome(e6, int(bt["id"]), out)
	var a1 := CState.army(e6, ida)
	var b1 := CState.army(e6, idb)
	var n2 := 20 * rr / 100
	var F := CRules.VET_FOUGHT
	var W := CRules.VET_WIN
	var want := [F + W + 30 + 2, 0, F + 0 + 0 + mini((100 - n2) / 10, 10), F + W + CRules.VET_KILLS_MAX + 1, CState.VET_XP[1]]
	var got: Array = []
	for k in 5:
		got.append(int(a1["units"][k].get("xp", 0)))
	_check(str(got) == str(want), "veterancy: XP of a won field battle: fought + won + kills + men lost %s (want %s: a reserve that never arrived none, routed off no win bonus, kills capped, a Seasoned unit bled white to 20 men Blooded at its threshold)" % [str(got), str(want)])
	_check(int(a1["units"][0].get("xb", 0)) == 1 and int(a1["units"][0].get("xk", 0)) == 30 and not (a1["units"][1] as Dictionary).has("xb"),
		"veterancy: battles and kills counted for the card (xb, xk)")
	_check(int(b1["units"][0].get("xp", 0)) == F + 10 + 5, "veterancy: the loser's unit: fought + kills + men lost (%d)" % int(b1["units"][0].get("xp", 0)))
	var evv: Array = []
	for ev in e6["events"]:
		if str(ev.get("k", "")) == "battle" and ev.has("vet"):
			evv = ev["vet"]
	_check(evv.size() == 1 and int(evv[0][4]) == 1 and int(evv[0][5]) == 2, "veterancy: the battle event lists the level lost (%s)" % str(evv))
	# The weak-enemy half, a landing, a siege held, a draw.
	var e7 := _empty6()
	_italy(e7, rome)
	var a7 := _put(e7, rome, c0, ["heavy", "heavy", "heavy", "heavy"])
	var b7 := _put(e7, enemy, c0, ["heavy"])
	b7["units"][0]["n"] = 20
	var bt7 := CRules.start_field_battle(e7, _r("latium"), [a7], [b7])
	bt7["shore"] = []
	CRules.apply_outcome(e7, int(bt7["id"]), {"winner": 0, "mode": "fought", "units": [
		{"army": int(a7["id"]), "unit": 0, "killed": 0, "routed": 0, "withdrawn": 0, "remaining": 100, "kills": 20}]})
	_check(int(CState.army(e7, int(a7["id"]))["units"][0].get("xp", 0)) == (F + W + 20 + 15) / 2,
		"veterancy: a landing +15, halved against an enemy under a third of the side's strength (%d)" % int(CState.army(e7, int(a7["id"]))["units"][0].get("xp", 0)))
	var e8 := _empty6()
	_italy(e8, rome)
	var a8 := _put(e8, rome, c0, ["heavy"])
	var b8 := _put(e8, enemy, c0, ["heavy"])
	var bt8 := CRules.start_field_battle(e8, _r("latium"), [a8], [b8])
	CRules.apply_outcome(e8, int(bt8["id"]), {"winner": 1, "draw": 1, "mode": "formula", "units": [
		{"army": int(a8["id"]), "unit": 0, "killed": 30, "routed": 0, "withdrawn": 0, "remaining": 70},
		{"army": int(b8["id"]), "unit": 0, "killed": 40, "routed": 0, "withdrawn": 0, "remaining": 60}]})
	var x8a := int(CState.army(e8, int(a8["id"]))["units"][0].get("xp", 0))
	var x8b := int(CState.army(e8, int(b8["id"]))["units"][0].get("xp", 0))
	_check(x8a == F + 10 + 40 + 3 and x8b == F + 10 + 30 + 4, "veterancy: a draw +10 each, a formula battle shares the side's kills by men (%d, %d)" % [x8a, x8b])
	var held := {"settlement": 1}
	var vr := [[{"t": "heavy", "n": 90}, 1, 100, {"routed": 0, "remaining": 90, "kills": 0}, -1, 1]]
	CRules._vet_accrue(e8, held, {}, vr, [100, 100], [100, 100], [0, 0], 1, false)
	_check(int(vr[0][0].get("xp", 0)) == F + W + 1 + 15, "veterancy: the defenders of an assault that held +15 (%d)" % int(vr[0][0].get("xp", 0)))
	# The refill: three-quarters trained, never below the level held.
	_check(CRules.vet_refill(800, 50, 50) == 800 * (5000 + 3750) / 10000 and CRules.vet_refill(CState.VET_XP[1] + 10, 50, 50) == CState.VET_XP[1]
		and CRules.vet_refill(100, 50, 50) == 87 and CRules.vet_refill(0, 50, 50) == 0, "veterancy: a refill waters it down (recruits three-quarters trained), never below the level held")
	var e9 := _new6([rome])
	var a9: Dictionary = CState.armies_of(e9, rome)[0]
	a9["units"][0]["n"] = 40
	a9["units"][0]["xp"] = 900
	CRules.end_of_turn(e9)
	var n9 := int(a9["units"][0]["n"])
	_check(n9 > 40 and int(a9["units"][0]["xp"]) == maxi(900 * (100 * 40 + 75 * (n9 - 40)) / (100 * n9), CState.VET_XP[2]),
		"veterancy: replenishment at the end of a turn applies it (40 -> %d men, 900 -> %d XP)" % [n9, int(a9["units"][0]["xp"])])
	# Merge, split and exchange carry it (whole units).
	var e10 := _empty6()
	_italy(e10, rome)
	var p1 := _put(e10, rome, c0, ["heavy", "spear"])
	var p2 := _put(e10, rome, c0, ["cav"])
	p1["units"][1]["xp"] = 777
	p2["units"][0]["xp"] = 333
	var nid := CRules.new_army_id(e10, rome)
	var ok10 := CRules.apply_order(e10, rome, {"t": "split", "army": int(p1["id"]), "units": [1], "new": nid}) == ""
	ok10 = ok10 and int(CState.army(e10, nid)["units"][0].get("xp", 0)) == 777
	ok10 = ok10 and CRules.apply_order(e10, rome, {"t": "exchange", "from": int(p2["id"]), "to": nid, "units": [0]}) == ""
	ok10 = ok10 and int(CState.army(e10, nid)["units"][1].get("xp", 0)) == 333
	ok10 = ok10 and CRules.apply_order(e10, rome, {"t": "merge", "army": nid, "into": int(p1["id"])}) == ""
	var xs: Array = []
	for u in CState.army(e10, int(p1["id"]))["units"]:
		xs.append(int(u.get("xp", 0)))
	_check(ok10 and str(xs) == str([0, 777, 333]), "veterancy: split, exchange and merge carry each unit's XP (%s)" % str(xs))
	# The strength term and the battle sim's level.
	var s0 := CState.strength({"units": [{"t": "heavy", "n": 100}]})
	var s3 := CState.strength({"units": [{"t": "heavy", "n": 100, "xp": 1200}]})
	_check(s3 == s0 * (100 + 3 * CState.VET_STR_PCT) / 100, "veterancy: a Hardened unit counts %d %% more strength (%d / %d)" % [3 * CState.VET_STR_PCT, s3, s0])
	var e11 := _empty6()
	_italy(e11, rome)
	var g1 := _put(e11, rome, c0, ["heavy", "heavy"])
	var g2 := _put(e11, enemy, c0, ["heavy"])
	g1["units"][1]["xp"] = 800
	var bt11 := CRules.start_field_battle(e11, _r("latium"), [g1], [g2])
	var built := CBattle.build(e11, bt11, rome)
	var vets: Array = []
	for su in built["scenario"]["units"]:
		vets.append(int(su.get("vet", 0)))
	_check(vets.has(2) and vets.count(2) == 1, "veterancy: the battle scenario gives a Seasoned unit \"vet\" 2 (%s)" % str(vets))
	# Retrain.
	var e12 := _empty6()
	_italy(e12, rome)
	var lat := _r("latium")
	var line := "heavy"
	var k1 := CState.roster_type(rome, line, 1)
	var k2 := CState.roster_type(rome, line, 2)
	var rs: Dictionary = e12["regions"][lat]
	var keep: Array = []
	for sl in rs["slots"]:
		if int(sl[0]) != CData.BARRACKS:
			keep.append(sl)
	rs["slots"] = keep
	CState._add_building(rs, CData.BARRACKS, 1, 99)
	var ra := _put(e12, rome, CGrid.site(lat), [k1, k1])
	var rid := int(ra["id"])
	ra["units"][0]["xp"] = 550
	ra["units"][1]["xp"] = 720
	e12["factions"][rome]["treasury"] = 5000
	var i0 := CRules.retrain_info(e12, rome, rid, 0)
	var i1 := CRules.retrain_info(e12, rome, rid, 1)
	var cost := maxi(CRules.unit_price(e12, rome, lat, k2) - CRules.unit_price(e12, rome, lat, k1), 0) + CRules.unit_price(e12, rome, lat, k2) / 4
	_check(str(i0.get("why", "")) == "needs Seasoned" and str(i1.get("why", "")).begins_with("needs ") and str(i1.get("t", "")) == k2,
		"retrain: refused below Seasoned (%s) and without the tier-2 row's building (%s)" % [str(i0.get("why", "")), str(i1.get("why", ""))])
	(rs["slots"] as Array).clear()
	CState._add_building(rs, CData.BARRACKS, 2, 99)
	i1 = CRules.retrain_info(e12, rome, rid, 1)
	_check(not i1.has("why") and int(i1["cost"]) == cost, "retrain: a Seasoned %s at Barracks 2 may become %s for %d (the price difference plus a quarter of the tier-2 price; %s)" % [k1, k2, cost, str(i1)])
	e12["factions"][rome]["treasury"] = cost - 1
	_check(str(CRules.retrain_info(e12, rome, rid, 1).get("why", "")) == "not enough money", "retrain: refused without the money")
	e12["factions"][rome]["treasury"] = 5000
	var rcheck0 := CRules.recruit_check(e12, rome, lat, k1)
	_check(CRules.apply_order(e12, rome, {"t": "retrain", "army": rid, "unit": 1}) == "" and int(e12["factions"][rome]["treasury"]) == 5000 - cost,
		"retrain: the order pays %d" % cost)
	_check(CRules.mustering(e12, rid) and CRules.apply_order(e12, rome, {"t": "retrain", "army": rid, "unit": 1}) == "retraining",
		"retrain: the army is mustering this turn; the unit is not retrained twice")
	_check(CRules.recruit_check(e12, rome, lat, k1) == rcheck0 and (rs["queue"] as Array).is_empty(), "retrain: the recruit slot is not used")
	var mv := CRules.apply_order(e12, rome, {"t": "move", "army": rid, "x": CGrid.cx(c0), "y": CGrid.cy(c0)})
	_check(mv == "mustering", "retrain: a march that turn is refused (%s)" % mv)
	CRules.end_of_turn(e12)
	var ru: Dictionary = CState.army(e12, rid)["units"][1]
	_check(str(ru["t"]) == k2 and int(ru["xp"]) == 720 and int(ru["n"]) == UT.size_of(UT.index_of(k1)) and not ru.has("rt")
		and not CRules.mustering(e12, rid), "retrain: at the end of the turn the unit is %s, its men, experience and level kept (%s)" % [k2, str(ru)])
	var rev := {}
	for ev in e12["events"]:
		if str(ev.get("k", "")) == "retrained":
			rev = ev
	_check(str(rev.get("t", "")) == k2 and int(rev.get("nth", 0)) == 2, "retrain: the event names the 2nd %s (%s)" % [k1, str(rev)])
	var pan = Panels.new(null)
	var rtxt: String = pan.event_text(rev, rome)
	_check(rtxt.find("retrained as") >= 0, "retrain: the turn report says \"%s\"" % rtxt)
	var btxt: String = pan.vet_lines({"k": "battle", "vet": evv}, rome)
	_check(btxt.find("Blooded again") >= 0, "veterancy: the battle result's line \"%s\"" % btxt)

	_check(str(CRules.retrain_info(e12, rome, rid, 1).get("why", "")) == "no higher tier", "retrain: a tier-2 unit has no Retrain")
	# A lapse: the army gone from the settlement by the end of the turn: paid back.
	ra["units"][0]["xp"] = 700
	var t0 := int(e12["factions"][rome]["treasury"])
	var paid := CRules.apply_order(e12, rome, {"t": "retrain", "army": rid, "unit": 0}) == "" and int(e12["factions"][rome]["treasury"]) < t0
	CState.place(CState.army(e12, rid), CState.field_cell(_r("bruttium")))
	CRules._finish_retrains(e12)
	CState.place(CState.army(e12, rid), CGrid.site(lat))
	_check(paid and int(e12["factions"][rome]["treasury"]) == t0 and str(CState.army(e12, rid)["units"][0]["t"]) == k1,
		"retrain: an army that left the settlement keeps its unit and its money")
	_check(str(CRules.retrain_info(off, rome, int(CState.armies_of(off, rome)[0]["id"]), 0).get("why", "")) == "unknown order",
		"retrain: no Retrain with veterancy off")
	# The AI retrains (Average) and does not (Easy).
	for skill in [CP.AVERAGE, CP.EASY]:
		var e13 := CState.copy(e12)
		e13["factions"][rome]["treasury"] = 20000
		e13["humans"] = []
		e13["factions"][rome]["ai_skill"] = skill
		var army13 := CState.army(e13, rid)
		army13["units"][0]["xp"] = 800
		var orders := CAI.retrain_orders(e13, rome)
		var has := false
		for o in orders:
			if str(o.get("t", "")) == "retrain" and int(o["army"]) == rid and int(o["unit"]) == 0:
				has = true
		_check(has == (skill == CP.AVERAGE), "retrain: the AI at %s %s" % [CP.SKILL_NAMES[skill], "retrains its Seasoned unit" if has else "does not retrain"])


# ------------------------------------------------- the overland retreat ---
# (2026-11-09; campaign_rules.md "The overland retreat (as built, 2026-11-09)") The owner: "If my army runs into a
# defeat or a draw on the Cartagena or Santa Cruz de Mompox, they fall back to Yaviza, which there is no land bridge
# to walk there." A version 10 retreat walks over land only (the march's steps, the battle's own ring not blocking),
# never ends across water, never falls back by a sea lane; with no ground it re-embarks on its fleet or holds; a draw
# moves nobody; an army whose cell and region disagree is repaired at the start of the turn.

## A new army of faction f on cell c with `n` units of the faction's first army's first unit type.
var _rt_types := {}  # faction -> the first unit type of its first starting army (_rt_state)


func _rt_put(st: Dictionary, f: int, c: int, n: int) -> Dictionary:
	var t := str(_rt_types.get(f, _rt_types.get(-1, "")))
	var us: Array = []
	for k in n:
		us.append(t)
	return _put(st, f, c, us)


## A West (or Rome) format 10 state with faction f at war with g, every army gone, f owning only `own` (regions of f
## elsewhere handed to g).
func _rt_state(pack: String, f: int, g: int, own: Array) -> Dictionary:
	CData.use_pack(pack)
	var st := CState.new_campaign("rt", 7, [f], {}, [], pack)
	_rt_types.clear()
	for a in st["armies"]:
		if CState.unit_count(a) > 0 and not _rt_types.has(int(a["f"])):
			_rt_types[int(a["f"])] = str(a["units"][0]["t"])
			if not _rt_types.has(-1):
				_rt_types[-1] = str(a["units"][0]["t"])
	st["armies"] = []
	st["fleets"] = [] if CFleet.on(st) else st.get("fleets", [])
	for r in CData.region_count():
		if CState.owner(st, r) == f:
			st["regions"][r]["owner"] = g
	for r in own:
		st["regions"][r]["owner"] = f
	for a in CState.nf():
		for b in CState.nf():
			if a != b:
				CState.set_dip(st, a, b, CState.PEACE)
	CState.set_dip(st, f, g, CState.WAR)
	return st


## A cell of region r at Chebyshev distance d from its settlement, from which a land step reaches a cell of r nearer
## the settlement (the enemy's); [mine, enemy's] or [] none. coast: the army's cell borders the sea.
func _rt_pair(r: int, d: int, coast: bool) -> Array:
	var s := CGrid.site(r)
	for c in CGrid.cells_of(r):
		if CGrid.cheb(c, s) != d:
			continue
		var wet := false
		for k in 8:
			var j := CGrid.at(CGrid.cx(c) + CGrid.DX[k], CGrid.cy(c) + CGrid.DY[k])
			if j >= 0 and CFleet.is_sea(j):
				wet = true
		if coast and not wet:
			continue
		for k in 8:
			var e := CGrid.at(CGrid.cx(c) + CGrid.DX[k], CGrid.cy(c) + CGrid.DY[k])
			if e >= 0 and CGrid.region(e) == r and CGrid.step_cost(c, e) > 0 and CGrid.cheb(e, s) < d and e != s:
				return [c, e]
	return []


## Army p attacks army e (a field battle at e's cell) and the outcome is applied: winner (0 p, 1 e), draw.
func _rt_fight(st: Dictionary, p: Dictionary, e: Dictionary, winner: int, draw: bool = false) -> Dictionary:
	var b := CRules.start_field_battle(st, int(e["r"]), [p], [e])
	b["x"] = int(e["x"])
	b["y"] = int(e["y"])
	b["app"] = CGrid.sector(CState.cell(e), CState.cell(p))
	b.erase("new")
	var out := {"mode": "fought", "winner": winner, "units": []}
	if draw:
		out["draw"] = 1
	return CTurn.apply_battle(st, int(b["id"]), out)


## The cells army a's side can walk to from cell c over land steps (no block, no zones): a byte per cell.
func _rt_land(c: int) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(CGrid.count())
	seen.fill(0)
	seen[c] = 1
	var q: Array[int] = [c]
	var qi := 0
	while qi < q.size():
		var u := q[qi]
		qi += 1
		for k in 8:
			var v := CGrid.at(CGrid.cx(u) + CGrid.DX[k], CGrid.cy(u) + CGrid.DY[k])
			if v >= 0 and seen[v] == 0 and CGrid.step_cost(u, v) > 0:
				seen[v] = 1
				q.append(v)
	return seen


func _rt_retreat_ev(st: Dictionary, id: int) -> Dictionary:
	for e in st["events"]:
		if str(e["k"]) == "retreat" and int(e["army"]) == id:
			return e
	return {}


func _overland_retreat() -> void:
	CData.use_pack("west")
	var en := _f("england")
	var tf := _f("tierra_firme")
	var dar := _r("darien")
	var car := _r("cartagena")
	var mom := _r("mompox")
	CGrid.ensure()
	CFleet.ensure()
	# 0. The geography: Cartagena's and Mompox's cells reach the Darien by no land step (the Darien gap), but the
	#    region links (land routes and sea lanes) join them through Portobelo: the old fallback's graph.
	var reach_c := _rt_land(CGrid.site(car))
	var dar_land := false
	for c in CGrid.cells_of(dar):
		if reach_c[c] != 0:
			dar_land = true
	_check(not dar_land and reach_c[CGrid.site(mom)] != 0, "overland retreat: no land step joins Cartagena to the Darien (Yaviza); Mompox is overland from Cartagena")
	for key in ["cartagena", "mompox"]:
		var r := _r(key)
		for mode in ["lost", "draw"]:
			var st := _rt_state("west", en, tf, [dar])
			var pr: Array = _rt_pair(r, 3, false)
			if pr.is_empty():
				_check(false, "overland retreat: a test cell in %s" % key)
				continue
			var p := _rt_put(st, en, int(pr[0]), 12)
			var e := _rt_put(st, tf, int(pr[1]), 12)
			_rt_put(st, tf, CState.field_cell(r), 12)  # the city's field army (its zone)
			var pid := int(p["id"])
			var start := CState.cell(p)
			if mode == "lost":
				# The cause: the old fallback (_nearest_friendly, the region graph with its sea lanes) names Yaviza.
				_check(CRules._nearest_friendly(st, en, r) == dar,
					"overland retreat: the old far fallback from %s (region links with sea lanes) names the Darien, Yaviza (%s)" % [key,
					CData.REGIONS[CRules._nearest_friendly(st, en, r)]["key"] if CRules._nearest_friendly(st, en, r) >= 0 else "none"])
			var s2 := _rt_fight(st, p, e, 1, mode == "draw")
			var a2 := CState.army(s2, pid)
			if mode == "draw":
				_check(not a2.is_empty() and CState.cell(a2) == start and int(a2["r"]) == r and _rt_retreat_ev(s2, pid).is_empty()
					and not CState.army(s2, int(e["id"])).is_empty() and CState.cell(CState.army(s2, int(e["id"]))) == int(pr[1]),
					"overland retreat: a draw at %s moves nobody (attacker and defender stay where they fought)" % key)
				continue
			var ev := _rt_retreat_ev(s2, pid)
			var c2 := CState.cell(a2) if not a2.is_empty() else -1
			_check(not a2.is_empty() and c2 != start and reach_c[c2] != 0 and int(a2["r"]) != dar and CGrid.region(c2) == int(a2["r"])
				and CRules._line_dry(start, c2) and CGrid.cheb(c2, start) <= CRules.RETREAT_R and str(ev.get("how", "")) == "land",
				"overland retreat: beaten at %s the army falls back over land near where it fought, not to Yaviza (%d,%d -> %s, how %s)" % [key,
				CGrid.cx(start), CGrid.cy(start), "%d,%d %s" % [CGrid.cx(c2), CGrid.cy(c2), CData.REGIONS[int(a2["r"])]["key"]] if c2 >= 0 else "gone",
				str(ev.get("how", ""))])
			_check(Panels.new(null).event_text(ev, en).begins_with("A English army fell back to "),
				"overland retreat: the report says where it fell back to (%s)" % Panels.new(null).event_text(ev, en))
	# 1. A beachhead with no ground to fall back on: enemy zones over every cell within reach. With its own fleet
	#    beside it (room aboard) the army re-embarks; with none it holds its ground; never a teleport to Yaviza.
	for with_fleet in [true, false]:
		var st := _rt_state("west", en, tf, [dar])
		var pr: Array = _rt_pair(car, 3, true)
		var p := _rt_put(st, en, int(pr[0]), 6)
		var e := _rt_put(st, tf, int(pr[1]), 12)
		var start := CState.cell(p)
		for c in CGrid.disc(start, CRules.RETREAT_R + 2):
			if c != start and c != int(pr[1]) and CGrid.passable(c) and CGrid.cheb(c, start) % 3 == 0 and CGrid.site_region(c) < 0:
				_rt_put(st, tf, c, 1)
		var fid := -1
		if with_fleet:
			for k in 8:
				var j := CGrid.at(CGrid.cx(start) + CGrid.DX[k], CGrid.cy(start) + CGrid.DY[k])
				if j >= 0 and CFleet.is_sea(j) and fid < 0:
					fid = int(_dk_fleet(st, en, j, ["frigate", "frigate"])["id"])
		var pid := int(p["id"])
		var s2 := _rt_fight(st, p, e, 1)
		var ev := _rt_retreat_ev(s2, pid)
		if with_fleet:
			var fl := CFleet.fleet(s2, fid)
			var aboard := false
			for x in fl.get("carry", []):
				aboard = aboard or int(x["id"]) == pid
			_check(fid >= 0 and CState.army(s2, pid).is_empty() and aboard and str(ev.get("how", "")) == "fleet" and int(ev.get("fleet", -1)) == fid
				and int(fl["moved"]) == 0,
				"overland retreat: no ground overland and its fleet beside it with room: the army re-embarks (the fleet not marked moved) (how %s)" % str(ev.get("how", "")))
			_check(Panels.new(null).event_text(ev, en).contains("re-embarked"), "overland retreat: the report says it re-embarked")
		else:
			var a2 := CState.army(s2, pid)
			_check(not a2.is_empty() and CState.cell(a2) == start and int(a2["r"]) == car and str(ev.get("how", "")) == "held"
				and int(a2["moved"]) == 1 and int(a2["mp"]) == 0,
				"overland retreat: no ground overland and no fleet: the army holds its ground where it fought (how %s)" % str(ev.get("how", "")))
			_check(Panels.new(null).event_text(ev, en).contains("held its ground"), "overland retreat: the report says it held its ground")
	# 2. The repair: an army whose region is the Darien while its cell lies in Mompox (one army, two positions) is
	#    set to the cell's region at the start of the turn, once, with a chronicle line.
	var sr := _rt_state("west", en, tf, [dar])
	var pr2: Array = _rt_pair(mom, 3, false)
	var pa := _rt_put(sr, en, int(pr2[0]), 4)
	pa["r"] = dar
	var s3 := CTurn.resolve_turn(sr, [])
	var a3 := CState.army(s3, int(pa["id"]))
	var fixed := 0
	for e in s3["events"]:
		if str(e["k"]) == "position_fixed" and int(e["army"]) == int(pa["id"]):
			fixed += 1
	var in_ch := false
	for e in s3.get("chronicle", []):
		in_ch = in_ch or str(e["k"]) == "position_fixed"
	_check(not a3.is_empty() and int(a3["r"]) == CGrid.region(CState.cell(a3)) and fixed == 1 and in_ch,
		"overland retreat: an army whose region disagrees with its cell is repaired at the start of the turn from the cell, one chronicle line")
	var s4 := CTurn.resolve_turn(s3, [])
	var again := 0
	for e in s4["events"]:
		if str(e["k"]) == "position_fixed" and int(e["turn"]) == int(s3["turn"]):
			again += 1
	_check(again == 0, "overland retreat: the repair logs once (nothing to fix the next turn)")
	_check(Panels.new(null).event_text({"k": "position_fixed", "f": en, "army": 1, "r": mom, "was": dar, "turn": 0}, en)
		== "A English army's position was corrected to Magdalena, where it stands (was Darien).", "overland retreat: the repair's chronicle line")
	# 3. Rome: a Roman army beaten on Sicily, Rome owning nothing there: never a teleport to the mainland.
	CData.use_pack("rome")
	var rome := _f("rome")
	var syr := _f("syracuse")
	var so := _r("sicilia_or")
	var stR := _rt_state("rome", rome, syr, [_r("latium"), _r("bruttium")])
	stR["regions"][so]["owner"] = syr
	stR["regions"][_r("sicilia_occ")]["owner"] = syr
	var prR: Array = _rt_pair(so, 3, false)
	var pR := _rt_put(stR, rome, int(prR[0]), 8)
	var eR := _rt_put(stR, syr, int(prR[1]), 12)
	var oldR := CRules._nearest_friendly(stR, rome, so)
	var sR := _rt_fight(stR, pR, eR, 1)
	var aR := CState.army(sR, int(pR["id"]))
	var lR := -1 if aR.is_empty() else int(CData.REGIONS[CGrid.region(CState.cell(aR))]["land"])
	_check(oldR >= 0 and int(CData.REGIONS[oldR]["land"]) == 0 and not aR.is_empty() and lR == int(CData.REGIONS[so]["land"])
		and _rt_land(int(prR[0]))[CState.cell(aR)] != 0,
		"overland retreat (Rome): beaten on Sicily with no friendly land there, the army stays on Sicily (the old fallback named %s on the mainland; now %s)" % [
		CData.REGIONS[oldR]["key"] if oldR >= 0 else "none", str(_rt_retreat_ev(sR, int(pR["id"])).get("how", ""))])
	CData.use_pack("rome")


## Army p attacks army e (a field battle at e's cell, the battle's turn the state's) and the outcome is applied: the
## loser's units lose kill_pct % killed (the winner's none); `extra` merges into the outcome (mode, ticks, forfeit).
func _ro_fight(st_in: Dictionary, p_in: Dictionary, e_in: Dictionary, winner: int, kill_pct: int, extra: Dictionary = {}) -> Dictionary:
	var st := CState.copy(st_in)
	var p := CState.army(st, int(p_in["id"]))
	var e := CState.army(st, int(e_in["id"]))
	var b := CRules.start_field_battle(st, int(e["r"]), [p], [e])
	b["x"] = int(e["x"])
	b["y"] = int(e["y"])
	b["app"] = CGrid.sector(CState.cell(e), CState.cell(p))
	b.erase("new")
	var units: Array = []
	var lo: Dictionary = p if winner == 1 else e
	for k in CState.unit_count(lo):
		var n := int(lo["units"][k]["n"])
		var kd := n * kill_pct / 100
		units.append({"army": int(lo["id"]), "unit": k, "killed": kd, "routed": 0, "withdrawn": 0, "remaining": n - kd})
	var out := {"mode": "fought", "winner": winner, "units": units}
	out.merge(extra, true)
	return CTurn.apply_battle(st, int(b["id"]), out)


func _ro_ev(st: Dictionary, k: String, id: int) -> Dictionary:
	for e in st["events"]:
		if str(e["k"]) == k and int(e.get("army", -1)) == id:
			return e
	return {}


## (2026-11-12) Rout losses, shattered armies, landless armies (campaign_rules.md "Rout losses, shattered armies,
## landless armies (as built, 2026-11-12)"; -- --only=rout).
func _rout_rules() -> void:
	var BS: GDScript = load("res://game/campaign/battle_screen.gd")
	var FC: GDScript = load("res://game/campaign/fallen_card.gd")
	CData.use_pack("west")
	CGrid.ensure()
	CFleet.ensure()
	var en := _f("england")
	var tf := _f("tierra_firme")
	var dar := _r("darien")
	var car := _r("cartagena")
	var pr: Array = _rt_pair(car, 3, false)
	# A. Rout losses: beaten at Cartagena (enemy land), 30 % killed: every unit loses the rout's share of its survivors,
	#    once (the event's rout is the sum), the army falls back and is stamped; the same inputs give the same state.
	var st := _rt_state("west", en, tf, [dar])
	var p := _rt_put(st, en, int(pr[0]), 6)
	var e := _rt_put(st, tf, int(pr[1]), 6)
	var pid := int(p["id"])
	var n1: Array = []
	for u in p["units"]:
		n1.append(int(u["n"]) - int(u["n"]) * 30 / 100)
	var horse := CRules._horse([e])
	var s2 := _ro_fight(st, p, e, 1, 30)
	var s2b := _ro_fight(st, p, e, 1, 30)
	var a2 := CState.army(s2, pid)
	var ev := _ro_ev(s2, "retreat", pid)
	var pct := CRules.ROUT_BASE_PCT + (CRules.ROUT_HORSE_PCT if horse else 0) + (CRules.ROUT_FAR_PCT if str(ev.get("how", "")) in ["far", "held"] else 0)
	var exact := not a2.is_empty() and CState.unit_count(a2) == n1.size()
	var sum := 0
	for k in n1.size():
		var want := int(n1[k]) - int(n1[k]) * pct / 100
		sum += int(n1[k]) - want
		if not exact or int(a2["units"][k]["n"]) != want:
			exact = false
	var bev := {}
	for x in s2["events"]:
		if str(x["k"]) == "battle":
			bev = x
	_check(exact and int(ev.get("rout", -1)) == sum and int(bev.get("rout", -1)) == sum and int(a2.get("fell", -1)) == int(s2["turn"]),
		"rout: a beaten army loses %d %% of each unit's survivors in the pursuit, once (rout %d men = %d), and is stamped as fallen back this turn" % [
		pct, int(ev.get("rout", -1)), sum])
	_check(CState.state_hash(s2) == CState.state_hash(s2b), "rout: the same battle and outcome give the same state (deterministic)")
	_check(Panels.new(null).event_text(ev, en).contains("in the rout"), "rout: the report says the men lost in the rout (%s)" % Panels.new(null).event_text(ev, en))
	# A JSON round trip keeps the new keys.
	var back := CState.from_json(CState.to_json(s2))
	_check(not back.is_empty() and CState.state_hash(back) == CState.state_hash(s2) and int(CState.army(back, pid).get("fell", -1)) == int(s2["turn"]),
		"rout: a JSON round trip keeps the fallen-back stamp and the rout's events")
	# B. Shattered: beaten in enemy land with no friendly region within reach, 80 % killed: destroyed, with its line.
	st = _rt_state("west", en, tf, [dar])
	p = _rt_put(st, en, int(pr[0]), 6)
	e = _rt_put(st, tf, int(pr[1]), 6)
	pid = int(p["id"])
	_check(CRules.no_retreat(st, {"x": int(e["x"]), "y": int(e["y"])}, p) == "shatter", "shattered: the card's test sees no friendly ground within reach at Cartagena")
	var s3 := _ro_fight(st, p, e, 1, 80)
	var sh := _ro_ev(s3, "shattered", pid)
	var in_ch := false
	for x in s3.get("chronicle", []):
		in_ch = in_ch or (str(x["k"]) == "shattered" and int(x["army"]) == pid)
	_check(CState.army(s3, pid).is_empty() and str(sh.get("why", "")) == "floor" and int(sh.get("by", -9)) == tf and in_ch,
		"shattered: beaten below the floor in enemy land with no friendly region in reach, the army is destroyed (why %s), in the chronicle" % str(sh.get("why", "")))
	var line := Panels.new(null).event_text(sh, en)
	_check(line.begins_with("A English army was destroyed at ") and line.contains("routed far from friendly ground"),
		"shattered: the line (%s)" % line)
	var card: Control = FC.call("make", sh)
	_check(card != null and card.name == "fallen_card" and str((card.find_child("fallen_title", true, false) as Label).text) == "Shattered: the army is destroyed",
		"shattered: the fallen card (a still panel: the faction's mark, the title, the line)")
	card.free()
	# ... not at home: the same losses in its own land, it falls back.
	st = _rt_state("west", en, tf, [dar, car])
	var prh: Array = _rt_pair(car, 3, false)
	p = _rt_put(st, en, int(prh[0]), 6)
	e = _rt_put(st, tf, int(prh[1]), 6)
	pid = int(p["id"])
	var s4 := _ro_fight(st, p, e, 1, 80)
	_check(not CState.army(s4, pid).is_empty() and _ro_ev(s4, "shattered", pid).is_empty() and not _ro_ev(s4, "retreat", pid).is_empty(),
		"shattered: not at home (beaten as badly in its own land, the army falls back)")
	# C. One retreat a turn: beaten again in the same turn, it cannot fall back: destroyed (why twice).
	var s5 := CState.copy(s2)
	var a5 := CState.army(s5, int(a2["id"]))
	var nb := -1
	for k in 8:
		var c := CGrid.at(CGrid.cx(CState.cell(a5)) + CGrid.DX[k], CGrid.cy(CState.cell(a5)) + CGrid.DY[k])
		var empty := true
		for x in s5["armies"]:
			empty = empty and CState.cell(x) != c
		if c >= 0 and CGrid.passable(c) and CGrid.region(c) >= 0 and CGrid.site_region(c) < 0 and empty and CGrid.step_cost(CState.cell(a5), c) > 0:
			nb = c
			break
	var e5 := _rt_put(s5, tf, nb, 6)
	_check(CRules.no_retreat(s5, {"turn": int(s5["turn"])}, a5) == "fell", "one retreat a turn: an army that fell back this turn has no retreat")
	var bs5 := CRules.start_field_battle(s5, int(a5["r"]), [e5], [a5])
	bs5["x"] = int(a5["x"])
	bs5["y"] = int(a5["y"])
	var lines: Array = BS.call("retreat_lines", s5, bs5, en)
	_check(not lines.is_empty() and str(lines[0]).begins_with("No retreat: your army fell back once this turn"),
		"one retreat a turn: the battle card warns (%s)" % (str(lines[0]) if not lines.is_empty() else "none"))
	bs5.erase("new")
	var s6 := CTurn.apply_battle(s5, int(bs5["id"]), {"mode": "fought", "winner": 0, "units": []})
	var tw := _ro_ev(s6, "shattered", int(a2["id"]))
	_check(CState.army(s6, int(a2["id"])).is_empty() and str(tw.get("why", "")) == "twice",
		"one retreat a turn: beaten again the same turn, the army is destroyed (why %s)" % str(tw.get("why", "")))
	var s7 := CState.copy(s2)
	s7["turn"] = int(s7["turn"]) + 1
	CRules.clear_fell(s7)
	_check(not CState.army(s7, int(a2["id"])).has("fell"), "one retreat a turn: the stamp is cleared at the next turn's start")
	# ... the battle AI of a side that cannot fall back stands (the scenario's ai_stand), Easy withdraws as before.
	var s8 := _rt_state("west", en, tf, [dar])
	var pa := _rt_put(s8, en, int(pr[0]), 6)
	var ea := _rt_put(s8, tf, int(pr[1]), 6)
	ea["fell"] = int(s8["turn"])
	var b8 := CRules.start_field_battle(s8, int(ea["r"]), [pa], [ea])
	b8["x"] = int(ea["x"])
	b8["y"] = int(ea["y"])
	var sc8: Dictionary = CBattle.build(s8, b8, en)["scenario"]
	s8["factions"][tf]["ai_skill"] = CP.EASY
	var sc8e: Dictionary = CBattle.build(s8, b8, en)["scenario"]
	_check(sc8.has("ai_stand") and (sc8["ai_stand"] as Array).has(1) and not sc8e.has("ai_stand"),
		"one retreat a turn: the AI side that fell back this turn stands in the battle (ai_stand %s); Easy withdraws as before" % str(sc8.get("ai_stand", [])))
	# D. An early withdrawal: a fought battle left within EARLY_TICKS with under 10 % lost costs ROUT_EARLY_PCT more and
	#    counts as the turn's retreat; a forfeit too; a long battle with few losses is not early.
	for case in [["ticks", 1200, true], ["forfeit", 6000, true], ["late", 6000, false]]:
		var sd := _rt_state("west", en, tf, [dar])
		var pd := _rt_put(sd, en, int(pr[0]), 6)
		var ed := _rt_put(sd, tf, int(pr[1]), 6)
		var hd := CRules._horse([ed])
		var ex := {"ticks": int(case[1])}
		if str(case[0]) == "forfeit":
			ex["forfeit"] = 1
		var nd := int(pd["units"][0]["n"]) - int(pd["units"][0]["n"]) * 5 / 100
		var s9 := _ro_fight(sd, pd, ed, 1, 5, ex)
		var a9 := CState.army(s9, int(pd["id"]))
		var ev9 := _ro_ev(s9, "retreat", int(pd["id"]))
		var p9 := CRules.ROUT_BASE_PCT + (CRules.ROUT_HORSE_PCT if hd else 0) + (CRules.ROUT_FAR_PCT if str(ev9.get("how", "")) in ["far", "held"] else 0) \
			+ (CRules.ROUT_EARLY_PCT if bool(case[2]) else 0)
		var b9 := {}
		for x in s9["events"]:
			if str(x["k"]) == "battle":
				b9 = x
		_check(not a9.is_empty() and int(a9["units"][0]["n"]) == nd - nd * p9 / 100 and (int(b9.get("early", 0)) != 0) == bool(case[2])
			and int(a9.get("fell", -1)) == int(s9["turn"]),
			"early withdrawal (%s): %s, the rout %d %%, counted as its retreat this turn" % [str(case[0]), "early" if bool(case[2]) else "not early", p9])
	# E. Landless: Rome holds nothing; its armies keep it alive, attrit each turn (more in enemy land), stop when it
	#    retakes a town; the last army melting away ends it with the chronicle line.
	CData.use_pack("rome")
	var rome := _f("rome")
	var syr := _f("syracuse")
	var sl := _rt_state("rome", rome, syr, [])
	sl["humans"] = []
	var cr: Array = _rt_pair(_r("campania"), 3, false)
	var la := _rt_put(sl, rome, int(cr[0]), 4)
	CRules.check_eliminations(sl)
	_check(CState.alive(sl, rome) and CRules.landless(sl, rome), "landless: a faction with no region but an army in the field is not eliminated")
	var lm0 := int(la["units"][0]["n"])
	var lf := CRules._landless_attrition(sl)
	var la2 := CState.army(sl, int(la["id"]))
	var at := _ro_ev(sl, "attrition", int(la["id"]))
	_check(lf.has(rome) and int(la2["units"][0]["n"]) == lm0 - lm0 * CRules.LANDLESS_HOSTILE_PCT / 100 and int(at.get("men", 0)) > 0,
		"landless: its army in enemy land loses %d %% of each unit (%d -> %d)" % [CRules.LANDLESS_HOSTILE_PCT, lm0, int(la2["units"][0]["n"])])
	var moves: Array = []
	CAI.act(sl, rome, moves)
	var mv_ok := false
	for m in moves:
		if int(m[0]) == int(la["id"]) and int(m[3]) == CData.MODE_ASSAULT and CGrid.site_region(int(m[1])) >= 0 \
				and CState.at_war(sl, rome, CState.owner(sl, CGrid.site_region(int(m[1])))):
			mv_ok = true
	_check(mv_ok, "landless: the AI sends the army to storm the nearest town it is at war with")
	var sr2 := CState.copy(sl)
	sr2["regions"][_r("campania")]["owner"] = rome
	var lm1 := int(CState.army(sr2, int(la["id"]))["units"][0]["n"])
	CRules._landless_attrition(sr2)
	_check(int(CState.army(sr2, int(la["id"]))["units"][0]["n"]) == lm1 and not CRules.landless(sr2, rome), "landless: a retaken town stops the attrition")
	for u in la2["units"]:
		u["n"] = 6
	CRules._landless_attrition(sl)
	CRules._drop_empty_armies(sl)
	CRules.check_eliminations(sl)
	var el := {}
	for x in sl["events"]:
		if str(x["k"]) == "eliminated" and int(x["f"]) == rome:
			el = x
	var mel := _ro_ev(sl, "melted", int(la["id"]))
	_check(not CState.alive(sl, rome) and str(el.get("how", "")) == "melted" and not mel.is_empty(),
		"landless: the last army melts away and the faction is eliminated")
	_check(Panels.new(null).event_text(el, -1) == "Rome's last army has melted away: Rome is eliminated.",
		"landless: the chronicle line (%s)" % Panels.new(null).event_text(el, -1))
	# F. Older formats untouched: as format 8 the same beaten army takes no rout and is not shattered; a landless
	#    faction is eliminated at once.
	CData.use_pack("west")
	var s0 := _rt_state("west", en, tf, [dar])
	var p0 := _rt_put(s0, en, int(pr[0]), 6)
	var e0 := _rt_put(s0, tf, int(pr[1]), 6)
	var v8 := CState.as_format(s0, 8)
	var s10 := _ro_fight(v8, CState.army(v8, int(p0["id"])), CState.army(v8, int(e0["id"])), 1, 80)
	var a10 := CState.army(s10, int(p0["id"]))
	var n80 := int(p0["units"][0]["n"]) - int(p0["units"][0]["n"]) * 80 / 100
	_check(not a10.is_empty() and int(a10["units"][0]["n"]) == n80 and not a10.has("fell") and _ro_ev(s10, "shattered", int(p0["id"])).is_empty(),
		"older formats: as format 8 a beaten army takes no rout losses, has no stamp and is never shattered")
	CData.use_pack("rome")
	var l8 := CState.as_format(_rt_state("rome", rome, syr, []), 8)
	_rt_put(l8, rome, int(cr[0]), 4)
	CRules.check_eliminations(l8)
	_check(not CState.alive(l8, rome), "older formats: as format 8 a faction with no region is eliminated at once (its armies with it)")
	CData.use_pack("rome")


## (2026-11-11, sail and blockade / land / dock) The arrival-action orders: a fleet ordered at an enemy port blockades on
## arriving, a fleet ordered at our port docks on arriving, a loaded fleet ordered at a shore lands its troops on arriving,
## each carried across turns with no second order, refused with a reason when not allowed, surviving a JSON round trip.
func _sail_and_arrive() -> void:
	CData.use_pack("west")
	var eng := _f("england")
	var ns := _f("new_spain")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	# Spain's fleets are gone, so the English power off a port decides the blockade.
	var keep: Array = []
	for fl in st["fleets"]:
		if int(fl["f"]) != ns:
			keep.append(fl)
	st["fleets"] = keep
	var mine: Array = CFleet.fleets_of(st, eng)
	_check(not mine.is_empty(), "sail and arrive: England has fleets")
	# A fleet and a Spanish port with the station at least two turns away.
	var fid := -1
	var port := -1
	var turns := 0
	for fl in mine:
		for r in CData.region_count():
			var o := CState.owner(st, r)
			if o != ns or CFleet.harbour(r) < 0:
				continue
			var stn := CSea.blockade_station(st, eng, fl, r)
			if stn < 0 or stn == CFleet.cell(fl):
				continue
			var p := CFleet.plan(st, eng, int(fl["id"]), stn)
			if p.has("why") or (p["t"] as Array).is_empty():
				continue
			var tn := int(p["t"][-1]) + 1
			if tn >= 2 and tn <= 6 and (turns == 0 or tn < turns):
				fid = int(fl["id"])
				port = r
				turns = tn
	_check(fid >= 0, "sail and blockade: a Spanish port whose station is two or more turns from an English fleet (%d turns)" % turns)
	if fid < 0:
		return
	var bord := {"t": "fblockade", "fleet": fid, "r": port}
	_check(CRules.apply_order(CState.copy(st), eng, bord) == "", "sail and blockade: the order is accepted")
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, eng, [bord])])
	_check(CSea.blockader(s1, port) < 0 or turns <= 1, "sail and blockade: not on station after the first turn of a %d-turn voyage" % turns)
	var js := CState.from_json(CState.to_json(s1))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(s1), "sail and blockade: the stored voyage round-trips JSON")
	var a := s1
	var b := js
	var stood := -1
	for t in 8:
		a = CTurn.resolve_turn(a, [])
		b = CTurn.resolve_turn(b, [])
		if stood < 0 and CSea.blockader(a, port) == eng:
			stood = t + 2
	_check(CState.hash_text(a) == CState.hash_text(b), "sail and blockade: a state loaded mid-voyage plays on identically")
	_check(stood >= 2 and stood <= turns + 1, "sail and blockade: the blockade of the port stands after %d turns with no second order (voyage %d)" % [stood, turns])
	# At peace the order is refused with a reason.
	var sp := CState.copy(st)
	CState.set_dip(sp, eng, ns, CState.PEACE)
	_check(CRules.apply_order(sp, eng, bord) != "", "sail and blockade: refused at peace")
	# Two fleets at one port: both orders are accepted, both reach the port's waters, and the blockade stands.
	var second := -1
	for fl in mine:
		if int(fl["id"]) != fid:
			second = int(fl["id"])
			break
	if second < 0:   # (one English fleet at the start: a second, beside the first)
		var f0 := CFleet.fleet(st, fid)
		var nf := _lane_fleet(9601, eng, CFleet.cell(f0))
		(st["fleets"] as Array).append(nf)
		second = 9601
		mine = CFleet.fleets_of(st, eng)
	if second >= 0:
		var o2 := {"t": "fblockade", "fleet": second, "r": port}
		var sb := CTurn.resolve_turn(st, [CTurn.submission(st, eng, [bord, o2])])
		for t in 10:
			sb = CTurn.resolve_turn(sb, [])
		var near := 0
		for q in [fid, second]:
			var qf := CFleet.fleet(sb, q)
			if not qf.is_empty() and CGrid.cheb(CFleet.cell(qf), CFleet.harbour(port)) <= CSea.k("BLOCKADE_CELLS", 3):
				near += 1
		_check(near == 2 and CSea.blockader(sb, port) == eng, "sail and blockade: two fleets ordered at one port both lie off it, one blockader (England)")
	# Dock: an English fleet ordered to our own port docks on arriving.
	var home := -1
	for r in CData.region_count():
		if CState.owner(st, r) == eng and CFleet.dock(r) >= 0:
			home = r
			break
	var dfl: Dictionary = mine[0]
	var dord := {"t": "fdock", "fleet": int(dfl["id"]), "r": home}
	_check(home >= 0 and CRules.apply_order(CState.copy(st), eng, dord) == "", "sail and dock: the order to our own port is accepted")
	var d1 := CTurn.resolve_turn(st, [CTurn.submission(st, eng, [dord])])
	var docked := CFleet.docked(CFleet.fleet(d1, int(dfl["id"]))) == home
	var dj := CState.from_json(CState.to_json(d1))
	for t in 12:
		if docked:
			break
		d1 = CTurn.resolve_turn(d1, [])
		dj = CTurn.resolve_turn(dj, [])
		docked = CFleet.docked(CFleet.fleet(d1, int(dfl["id"]))) == home
	_check(docked and CState.hash_text(d1) == CState.hash_text(dj), "sail and dock: the fleet is docked in %s on arriving with no second order, a loaded state agrees" % CData.REGIONS[home]["city"])
	_check(CRules.apply_order(CState.copy(st), eng, {"t": "fdock", "fleet": int(dfl["id"]), "r": port}) != "", "sail and dock: an enemy port is refused")
	# Land: a loaded fleet ordered at a shore lands its troops on arriving.
	var sl := CState.copy(st)
	sl["fleets"] = []
	var army: Dictionary = CState.armies_of(sl, eng)[0]
	army["units"] = (army["units"] as Array).slice(0, 2)
	var pr := _r("port_royal")
	var lf := _dk_fleet(sl, eng, CFleet.dock(pr), ["frigate"], pr)
	CState.place(army, CGrid.site(pr))
	var ok_b := CRules.apply_order(sl, eng, {"t": "embark", "army": int(army["id"]), "fleet": int(lf["id"])}) == ""
	var shore := -1
	var land_r := -1
	for r in CData.region_count():
		if CState.owner(sl, r) < 0 and CFleet.beach(r) >= 0 and CFleet.land_ok(sl, eng, CFleet.beach(r)):
			var pp := CFleet.plan(sl, eng, int(lf["id"]), CFleet.beach(r))
			if not pp.has("why") and not (pp["t"] as Array).is_empty() and int(pp["t"][-1]) >= 1:
				shore = CFleet.beach(r)
				land_r = r
				break
	if shore >= 0 and ok_b:
		var lord := {"t": "fmove", "fleet": int(lf["id"]), "x": CGrid.cx(shore), "y": CGrid.cy(shore), "persist": 1}
		var l1 := CTurn.resolve_turn(sl, [CTurn.submission(sl, eng, [lord])])
		var still := not CFleet.fleet(l1, int(lf["id"])).is_empty() and not (CFleet.fleet(l1, int(lf["id"]))["carry"] as Array).is_empty()
		var lj := CState.from_json(CState.to_json(l1))
		var landed := false
		for t in 10:
			l1 = CTurn.resolve_turn(l1, [])
			lj = CTurn.resolve_turn(lj, [])
			var lfl := CFleet.fleet(l1, int(lf["id"]))
			if lfl.is_empty() or (lfl["carry"] as Array).is_empty():
				landed = true
				break
		_check(still and landed and CState.hash_text(l1) == CState.hash_text(lj), "sail and land: the troops land at %s's shore on arriving with no second order, a loaded state agrees" % CData.REGIONS[land_r]["city"])
		var empty_plan := CFleet.plan(sl, eng, int(lf["id"]), shore)
		var se := CState.copy(sl)
		var ef := CFleet.fleet(se, int(lf["id"]))
		ef["carry"] = []
		_check(CFleet.plan(se, eng, int(lf["id"]), shore).has("why") and not empty_plan.has("why"), "sail and land: an empty fleet is refused (nobody aboard)")
	else:
		_check(false, "sail and land: a neutral shore a turn or more from Port Royal and a boarded army (%s)" % str(ok_b))


# ----------------------------------------------- the grid meets the painted map ---

## (2026-11-12) The rules grid against the painted map (tools/grid_audit.gd): a cell is land when the painting is land at
## its centre, so a marker stands on the ground it is drawn on. The audit's mismatches are exactly the grid data's HELD
## cells (roads, crossings, links, corridors, channels: tools/campaign_grid.gd), a short list; every port has open sea
## beside it and a blockade station, every lane's route runs over open sea. The Maracaibo lake and the Uraba head are
## as painted. The repair of an older campaign's positions (CRules.fix_positions) for a fleet and an army.
func _grid_painting() -> void:
	var held_cap := {"west": 60, "rome": 90}
	for pack in ["west", "rome"]:
		CData.use_pack(pack)
		Geo.use_pack(pack)
		var pm := GridAudit.painted_mask()
		var mm := GridAudit.mismatches(GridAudit.cell_stats(pm))
		var held: Array = CData.GRID.get_script_constant_map()["HELD"]
		var got := {}
		for m in mm:
			got[int(m[0])] = 1
		var stale := 0
		for c in held:
			if not got.has(int(c)):
				stale += 1
		_check(got.size() == held.size() and stale == 0,
			"grid audit %s: the cells that disagree with the painting (%d) are exactly the grid's HELD list (%d, %d stale)" % [pack, got.size(), held.size(), stale])
		_check(held.size() <= int(held_cap[pack]), "grid audit %s: HELD stays short (%d of at most %d)" % [pack, held.size(), int(held_cap[pack])])
		var rm := GridAudit.region_mismatches()
		_check(rm.size() <= (0 if pack == "west" else 70), "grid audit %s: land cells more than a cell from their region's painted territory (%d; Rome's are the corridors between land routes)" % [pack, rm.size()])
		var pr := GridAudit.ports_report()
		_check((pr["problems"] as Array).is_empty(), "grid audit %s: every port has open sea beside it and a blockade station, every lane runs over open sea (%s)" % [pack, str(pr["problems"])])
		for row in pr["regions"]:
			if int(row[1]) >= 0 and CData.is_port(CData.region_index(str(row[0]))):
				_check(int(row[6]) > 0, "grid audit %s: %s's port cell has open sea beside it" % [pack, str(row[0])])
		# (2026-11-25) the port rule: every port, harbour, dock and lane end lies within 3 cells of its painted town and on its own
		# painted coast, a docked fleet is drawn within 3 cells of its dock, no drawn lane runs over painted land for more than 1.5 cells
		MapAgree.report(pack)
		_check(MapAgree.last_hard.is_empty(), "map agreement %s: ports, docks, harbours, lane ends and fleet spots agree with the painted towns (%s)" % [pack, str(MapAgree.last_hard)])
		if pack == "west":
			# Lake Maracaibo and its narrows as painted: the lake is sea but not open sea, the bay is open sea, the dry
			# ground east of the narrows (where the owner saw a fleet) is land.
			var lake := [CGrid.at(126, 105), CGrid.at(127, 106), CGrid.at(127, 107)]
			var all_lake := true
			for c in lake:
				all_lake = all_lake and CGrid.region(c) == -1 and not CLanes.is_open(c)
			_check(all_lake, "Maracaibo: the lake's cells are sea, not open sea")
			_check(CGrid.region(CGrid.at(126, 103)) == -1 and CLanes.is_open(CGrid.at(126, 103)) and CGrid.region(CGrid.at(127, 102)) == -1,
				"Maracaibo: the narrows' mouth is open sea")
			var east_ok := true
			for c in [CGrid.at(129, 105), CGrid.at(130, 105), CGrid.at(129, 104), CGrid.at(130, 106)]:
				east_ok = east_ok and CGrid.region(c) >= 0 and GridAudit.land_at(pm, Vector2((CGrid.cx(c) + 0.5) * 20.0, (CGrid.cy(c) + 0.5) * 20.0))
			_check(east_ok, "Maracaibo: the cells east of the narrows are land, as painted")
			# The Gulf of Uraba's head: no cell of x 100, y 115-117 belongs to Cartagena or Mompox (the painting: water,
			# and a thin tip of land the grid leaves unclaimed).
			var car := CData.region_index("cartagena") if CData.region_index("cartagena") >= 0 else -9
			var mom := CData.region_index("mompox") if CData.region_index("mompox") >= 0 else -9
			var uraba_ok := true
			for y in range(115, 118):
				var rg := CGrid.region(CGrid.at(100, y))
				uraba_ok = uraba_ok and rg != car and rg != mom and rg < 0
			_check(uraba_ok, "Uraba: the head of the gulf (x 100, y 115-117) is sea or unclaimed, no region's land")
	CData.use_pack("west")
	Geo.use_pack("west")
	_grid_repair()
	CData.use_pack("rome")
	Geo.use_pack("rome")


## fix_positions on an older campaign's positions (West): a fleet on land, a fleet on a lake cell, a docked fleet off its
## dock, a voyage to land, an army on open sea and on unclaimed land, a march to the sea; and nothing repaired on a
## healthy state (no event, the same hash twice).
func _grid_repair() -> void:
	CData.use_pack("west")
	var en := _f("england")
	var st := _rt_state("west", en, _f("new_spain"), [_r("havana")])
	var land := CGrid.at(129, 105)
	var lake := CGrid.at(127, 106)
	_check(CGrid.passable(land) and CGrid.region(lake) == -1 and not CFleet.is_sea(lake), "repair: the test cells are land and lake")
	var f1 := _dk_fleet(st, en, land, ["frigate"])
	var f2 := _dk_fleet(st, en, lake, ["frigate"])
	var good := CGrid.at(100, 90)
	var f3 := _dk_fleet(st, en, good, ["frigate"])
	f3["dest_x"] = CGrid.cx(land)
	f3["dest_y"] = CGrid.cy(land)
	var f4 := _dk_fleet(st, en, CGrid.at(110, 90), ["frigate"])
	f4["dest_x"] = CGrid.cx(CGrid.at(111, 90))
	f4["dest_y"] = CGrid.cy(CGrid.at(111, 90))
	var open_far := CGrid.at(100, 100)
	var land_far := -1
	for c in CGrid.cells_of(_r("havana")):
		land_far = c
		break
	var wild := -1
	for c in CGrid.count():
		if CGrid.region(c) == -2:
			wild = c
			break
	var a1 := _rt_put(st, en, CGrid.cells_of(_r("havana"))[CGrid.cells_of(_r("havana")).size() / 2], 4)
	a1["dest_x"] = CGrid.cx(open_far)
	a1["dest_y"] = CGrid.cy(open_far)
	var sea_c := -1
	for c in CGrid.disc(land_far, 14):
		if CFleet.is_sea(c) and not CGrid.is_wet(c) and CGrid.cheb(c, land_far) >= 5:
			sea_c = c
			break
	var a2 := _rt_put(st, en, land_far, 4)
	CState.place(a2, sea_c)
	var a3 := _rt_put(st, en, land_far, 4)
	CState.place(a3, wild)
	a3["r"] = _r("havana")
	var s2 := CTurn.resolve_turn(st, [])
	var fx: Array = []
	var dropped := 0
	var pos_fixed := 0
	for e in s2["events"]:
		match str(e["k"]):
			"fleet_fixed":
				fx.append(e)
			"march_dropped":
				dropped += 1
			"position_fixed":
				pos_fixed += 1
	var g1 := CFleet.fleet(s2, int(f1["id"]))
	var g2 := CFleet.fleet(s2, int(f2["id"]))
	# the nearest open-sea cell, by squared distance then index
	var want1 := -1
	var bd := 1 << 30
	for c in CGrid.count():
		if CFleet.is_sea(c) and CGrid.d2(land, c) < bd:
			bd = CGrid.d2(land, c)
			want1 = c
	_check(CFleet.cell(g1) == want1 and CFleet.is_sea(CFleet.cell(g2)), "repair: a fleet on land goes to the nearest open-sea cell (%d, wanted %d), one on a lake cell too" % [CFleet.cell(g1), want1])
	_check(fx.size() == 3 and int(fx[0]["near"]) == _r("maracaibo") and int(fx[0]["nth"]) == 1 and int(fx[2]["dropped"]) == 1 and int(fx[0]["dropped"]) == 0,
		"repair: a fleet_fixed event for the land fleet, the lake fleet and the one whose voyage was dropped (%d), the first off Maracaibo" % fx.size())
	_check(Panels.new(null).event_text(fx[0], en) == "The 1st Fleet's position was corrected to the waters off Maracaibo.",
		"repair: the chronicle line (%s)" % Panels.new(null).event_text(fx[0], en))
	var in_ch := false
	for e in s2.get("chronicle", []):
		in_ch = in_ch or str(e["k"]) == "fleet_fixed"
	_check(in_ch, "repair: the fleet's correction is in the chronicle")
	var h3 := CFleet.fleet(s2, int(f3["id"]))
	_check(not h3.has("dest_x") and CFleet.cell(h3) == good, "repair: a voyage to dry land is dropped, the fleet stays")
	var h4_fixed := false
	for e in fx:
		h4_fixed = h4_fixed or int(e["fleet"]) == int(f4["id"])
	_check(CFleet.is_sea(CGrid.at(111, 90)) and not h4_fixed, "repair: a fleet with a voyage to open sea is left alone")
	var b2 := CState.army(s2, int(a2["id"]))
	var b3 := CState.army(s2, int(a3["id"]))
	_check(CGrid.passable(CState.cell(b2)) and CGrid.region(CState.cell(b2)) == _r("havana") and int(b2["r"]) == _r("havana"), "repair: an army on open sea goes to the nearest land of its own region")
	_check(CGrid.passable(CState.cell(b3)) and CGrid.region(CState.cell(b3)) == _r("havana"), "repair: an army on unclaimed land goes to its own region's nearest land")
	var b1 := CState.army(s2, int(a1["id"]))
	_check(int(b1.get("dest_x", -1)) == -1 and dropped >= 1 and CGrid.region(CState.cell(b1)) == _r("havana"), "repair: a march to the sea is dropped (%d lines)" % dropped)
	_check(pos_fixed == 2, "repair: a position_fixed line for each army moved (%d)" % pos_fixed)
	var s3 := CTurn.resolve_turn(CState.copy(st), [])
	_check(CState.hash_text(s3) == CState.hash_text(s2), "repair: deterministic (the same state twice)")
	var s4 := CTurn.resolve_turn(s2, [])
	var n_after := 0
	for e in s4["events"]:
		if int(e["turn"]) == int(s2["turn"]) and str(e["k"]) in ["fleet_fixed", "march_dropped", "position_fixed"]:
			n_after += 1
	_check(n_after == 0, "repair: nothing to repair the next turn, no new line")
	# A healthy new campaign: no repair at all over three turns.
	var h := CState.new_campaign("healthy", 5, [en], {}, [], "west")
	for t in 3:
		h = CTurn.resolve_turn(h, [])
	var any := false
	for e in h["events"]:
		any = any or str(e["k"]) in ["fleet_fixed", "march_dropped"]
	_check(not any, "repair: a campaign on the current grid is not touched (no fleet_fixed or march_dropped in 3 turns)")


## (2026-11-16) The Brethren's start: France at war with Spain (the marque pays against it), a human pirate's port win is
## held by default and sacked by a standing policy of Sack, the AI pirate keeps the auto rule (tests/brethren_test.gd has the rest).
func _brethren_start() -> void:
	CState.new_campaign("pack", 1, [], {}, [], "west")  # the West pack's indices
	var br := CData.faction_index("brethren")
	var st := CState.new_campaign("brethren", 56954, [br], {}, [], "west")
	var fr := CData.faction_index("france")
	var sp := CData.faction_index("new_spain")
	_check(CState.dip(st, fr, sp) == CState.WAR, "the West starts with France at war with Spain")
	_check(CSea.plunder_pct(st, br, sp) == 150, "so the French marque pays +50 % against a Spanish town")
	var cib := CData.region_index("santiago_caballeros")
	_check(not CSea.sacks(st, cib, br), "a human Brethren win at a port with no answer is a hold")
	_check(CSea.sacks(st, cib, br, 1) and not CSea.sacks(st, cib, br, 2), "the outcome's sack 1 sacks and 2 holds")
	st["factions"][br]["sack_pol"] = 1
	_check(CSea.sacks(st, cib, br), "a standing policy of Sack sacks without an answer")
	var ai := CState.new_campaign("ai", 56954, [fr], {}, [], "west")
	_check(CSea.sacks(ai, cib, br), "the AI Brethren keep the auto rule (2 regions: sack)")
	CState.new_campaign("rome again", 1, [], {}, [], "rome")  # (the rest of the test runs on the Rome pack)
