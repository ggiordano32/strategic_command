extends SceneTree
## Content pack plumbing (West pack step 0): CData's pack switch.
##   godot --headless --script res://tests/pack_test.gd
## A Rome campaign has no "pack" key and plays to the same hash before and
## after a switch to another pack and back (every derived cache rebuilt);
## the switch bumps CData.gen and swaps the tables, the grid (CGrid), the
## calendar and the names; use_pack of the active pack is a no-op; unknown
## packs are refused (has_pack, CState.from_json); a state's "pack" key
## hashes as the server's view does (server/internal/server TestStateHashPack).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CRules := preload("res://campaign/crules.gd")
const UT := preload("res://sim/unit_types.gd")
const Dummy := preload("res://tests/data/dummy_pack.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CSea := preload("res://campaign/csea.gd")
const CStorm := preload("res://campaign/cstorm.gd")
const CCaptain := preload("res://campaign/ccaptain.gd")
const CAIFleet := preload("res://campaign/cai_fleet.gd")
const CLanes := preload("res://campaign/clanes.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const CChars := preload("res://campaign/cchars.gd")
const CAI := preload("res://campaign/cai.gd")
const CP := preload("res://campaign/cai_profile.gd")
const CSetup := preload("res://game/custom/custom_setup.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const SeaChecks := preload("res://tests/sea_checks.gd")

## A Rome AI-only campaign (seed 4242) after 20 turns, all rules as they are.
const ROME_20 := "22c4f653"  # Rome's stall under the walls (2026-11-15, docs/AI.md 89: the AI approaches a walled town for a siege, no peace mid-siege for a long war alone; e46e0192 until then); walls with teeth (2026-11-15: garrisons by walls, no storm without kit from walls 1, the starving camp; 3033882c until then); a storm on arrival is an assault, only real gate-breakers open a stone gate (2026-11-14: the AI no longer counts scorpions as a way through stone walls; b5c98753 until then); rout losses, shattered armies, landless armies (2026-11-12: a version 10 beaten army loses a share in the pursuit, is destroyed when shattered far from friendly ground or caught twice in a turn, a faction with no region lives on its melting armies; was b5262f45, V8 47f1e34a, V7 60d003b1); the grid meets the painted map (2026-11-12: the grid data regenerated, a cell is land where the painting is land at its centre; was a5d5dd52, V8 7e902d1e, V7 97796217); the lanes trade by agreement and the overland retreat, combined (2026-11-09: the regeneration on one code; was ab3e4c61 on the retreat's branch, 0b9bccd0 on the lanes commit); the overland retreat (2026-11-09: a beaten army retreats over land only, the battle's own ring no longer shuts it in, re-embarks or holds, a draw moves nobody; was 8067f7b8, V8 7f211185, V7 30fd8575); the weather rules (2026-11-09: a pending battle's weather drawn from the state's RNG, the "weather" key; was 2248d3f2, V8 fc2c0b14, V7 40d911a5); the build order reaches the roster (2026-11-09, docs/AI.md 76: the siege train, the gun mix, the Workshop fund, the Rome live mix; was aa29df12, V8 744343fb, V7 dc6bac17); targeting the works (2026-11-07: the campaign AI's siege guns and storm wait, the Rome walls refit; was 75b8e0ce, V8 47a14683, V7 680cbe40); veterancy and Retrain (2026-11-06: units earn experience in the format 10 play, the strength term, the AI's VET_CARE; was 4daae73e, V8 b6fe6d9f, V7 6e805a45); a landing is contested, a fleet puts to sea when its port falls (2026-11-02: the fleets taken in port now put to sea; was baa3c917, V8 f01dadef, V7 5ec08908); the attack fixes (2026-11-01: across-border battles kept, the targets' cells kept out of a march, the zone lock lifted; was 21a43b4b, V8 f0dc9719, V7 7695d001); wars the AI can cover (docs/AI.md 43, 2026-10-27: the format 10 play moves; was 2e6c4e43, V8 f060bd62, V7 51767b5f); format 10 (trust, AI-AI alliances and calls to arms, 2026-10-26: the play moves; was 239212f3, V8 7d094e62, V7 de4e8cfd); format 9 (breached walls, 2026-10-24: only the version key; as format 8 it is the old 7d094e62, ROME_20_V8; no trade with the enemy, 2026-10-23: was 0f451773, V7 was 9425a021; FLEET_R 5, 2026-10-23: was 2cd9a3eb; Docking, 2026-10-23: was e588f4c3; SEA_AWAY_PCT 120 at Average, 2026-10-23: was e9ea81e2; Rome data: Syracuse start fleet, SEA_TRADE_PCT 50, 2026-10-23: was 65b64803; garrisons against landings, docs/AI.md 12.2, 2026-10-23: was a2def14b; Rome fleets, R2, 2026-10-23: was 91b91238; the AI's odds as win chances, docs/AI.md 12.1, 2026-10-22: was 244711de and 6fd1aac2 as format 7; the sea lanes pay in the income, 2026-10-22: was 70843c45 and 57aa56ba as format 7; fog-of-war memory; was 575e23d5, 2026-10-17; d60c218a until the auto-resolve refit, 3c26a0bc until the memory gained lvl / wl, 2026-10-22)
## The same play without the fog keys (CState.as_format 7) = HEAD 1c04fbe
## before the pack switch existed: the fog changes no rule.
## As format 8 (CState.as_format 8) / 7: the format 10 play without the newer keys (moved with format 10, 2026-10-26).
const ROME_20_V8 := "1033724f"  # (2bee4e89 until Rome's stall under the walls, 2026-11-15; ac864101 until walls with teeth, 2026-11-15; 445a8501 until a storm on arrival was an assault, 2026-11-14; 47f1e34a until rout losses and shattered armies, 2026-11-12; 7e902d1e until the grid met the painted map, 2026-11-12; 3b6ae091 until the lanes and the overland retreat combined, 2026-11-09; 7f211185 until the overland retreat, 2026-11-09; fc2c0b14 until the weather rules, 2026-11-09; 744343fb until the build order reaches the roster, 2026-11-09; 47a14683 until targeting the works, 2026-11-07; b6fe6d9f until veterancy, 2026-11-06; f01dadef until the contested landings, 2026-11-02)
const ROME_20_V7 := "960c7095"  # (64889aa8 until Rome's stall under the walls, 2026-11-15; 6a5093d4 until walls with teeth, 2026-11-15; 05eed4e6 until a storm on arrival was an assault, 2026-11-14; 60d003b1 until rout losses and shattered armies, 2026-11-12; 97796217 until the grid met the painted map, 2026-11-12; fbf9ee4a until the lanes and the overland retreat combined, 2026-11-09; 30fd8575 until the overland retreat, 2026-11-09; 40d911a5 until the weather rules, 2026-11-09; dc6bac17 until the build order reaches the roster, 2026-11-09; 680cbe40 until targeting the works, 2026-11-07; 6e805a45 until veterancy, 2026-11-06; 5ec08908 until the contested landings, 2026-11-02; 7695d001 until the attack fixes, 2026-11-01; 51767b5f until wars the AI can cover, 2026-10-27; de4e8cfd until format 10, 2026-10-26; 9425a021 until no trade with the enemy, 2026-10-23; 635e25ce until Docking, 2026-10-23; 066b42cf until SEA_AWAY_PCT 120, 2026-10-23; 5a0bbec3 until the Rome data follow-up, 2026-10-23; a0016f69 until the garrisons against landings, 2026-10-23; 4a93a2f1 until Rome fleets, R2, 2026-10-23; 6fd1aac2 until the AI's odds as win chances, 2026-10-22; 57aa56ba until the lanes paid, 2026-10-22; 575e23d5 until the auto-resolve refit, 2026-10-22)

var fails := 0


func _init() -> void:
	_rome_round_trip()
	_refusals()
	_hash_view()
	_west()
	_heavy_guns()
	_batch1()
	_batch2()
	_batch3()
	_native_siege()
	_fleets()
	_fleet_joins()
	_sea()
	_storms()
	_captains()
	_galleons()
	SeaChecks.campaign(_check)  # (N3a) a sea battle pending, fought, applied
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("ok   ", what)
	else:
		fails += 1
		print("FAIL ", what)


func _rome20() -> Dictionary:
	var g := CState.new_campaign("test", 4242, [])
	for t in 20:
		g = CTurn.resolve_turn(g, [])
	return g


func _rome_round_trip() -> void:
	_check(CData.pack == "rome" and CData.region_count() == 36 and CData.faction_count() == 8, "Rome is the default pack")
	var a := _rome20()
	print("     rome 20 turns: %s" % CState.hash_text(a))
	_check(not a.has("pack"), "a Rome state has no \"pack\" key")
	var g0 := CData.gen
	CData.use_pack("rome")
	_check(CData.gen == g0, "use_pack of the active pack is a no-op (gen %d)" % CData.gen)
	var rome_cells := CGrid.count()
	var rome_w := CGrid.width()
	var hops := CRules.land_hops(0, 1)
	# Switch to the test pack: tables, grid, calendar and names follow.
	CData.use_pack_script("dummy", Dummy)
	_check(CData.pack == "dummy" and CData.gen == g0 + 1, "the switch bumps gen")
	_check(CData.region_count() == 2 and CData.faction_count() == 2 and CData.region_index("south") == 1
		and CData.region_index("latium") == -1 and CData.faction_index("suds") == 1, "region / faction lookups rebuilt")
	_check(CData.link(0, 1) == 0 and CData.adjacent(0).size() == 1 and not CData.is_port(0), "adjacency and ports rebuilt")
	_check(CData.date_text(0) == "1650 AD, summer" and CData.date_text(3) == "1651 AD, winter", "an AD calendar counts up")
	_check(CData.name_list(0)[0] == "Alpha" and CData.name_list(1)[0] == "Beta" and CData.name_list(-1)[0] == "Alpha",
		"names: by culture, by faction key, the default")
	_check(CGrid.width() == 4 and CGrid.count() == 8 and CGrid.region(3) == 1 and CGrid.site(1) == 3
		and CGrid.cheb(0, 7) == 3, "the grid follows the pack (CGrid rebuilt)")
	_check(CRules.land_hops(0, 1) == 1, "crules' tables rebuilt")
	_check(CData.sector(0, 1) == 3, "sector() with the pack's LON_PCT")
	# And back: Rome plays exactly as before.
	CData.use_pack("rome")
	_check(CData.pack == "rome" and CData.gen == g0 + 2 and CData.region_count() == 36, "back to Rome")
	_check(CGrid.count() == rome_cells and CGrid.width() == rome_w and CRules.land_hops(0, 1) == hops, "Rome's grid and tables rebuilt")
	_check(CData.date_text(0) == "280 BC, summer", "Rome's calendar")
	var b := _rome20()
	_check(CState.hash_text(b) == CState.hash_text(a) and CState.hash_text(a) == ROME_20
		and CState.hash_text(CState.as_format(a, 7)) == ROME_20_V7 and CState.hash_text(CState.as_format(a, 8)) == ROME_20_V8,
		"Rome after a switch round trip: the same golden (%s, %s; expected %s; as format 7 %s, expected %s; as format 8 %s, expected %s)" % [CState.hash_text(a),
		CState.hash_text(b), ROME_20, CState.hash_text(CState.as_format(a, 7)), ROME_20_V7, CState.hash_text(CState.as_format(a, 8)), ROME_20_V8])
	# A state names its pack: use_state switches (resolve_turn calls it).
	CData.use_pack_script("dummy", Dummy)
	var c := CTurn.resolve_turn(_rome_turn0(), [])
	_check(CData.pack == "rome" and int(c["turn"]) == 1, "resolve_turn switches to the state's pack")


func _rome_turn0() -> Dictionary:
	var g := CState.new_campaign("t0", 7, [])
	return g


func _refusals() -> void:
	for k in ["", "nope", "cenums", "grid_data", "elev_data", "../cdata", "Rome"]:
		_check(not CData.has_pack(k), "has_pack(\"%s\") is false" % k)
	_check(CData.has_pack("rome"), "has_pack(\"rome\")")
	var st := CState.new_campaign("t", 5, [0])
	var txt := CState.to_json(st)
	var bad := st.duplicate(true)
	bad["pack"] = "nope"
	_check(CState.from_json(CState.to_json(bad)).is_empty(), "a state of an unknown pack is refused")
	var explicit := st.duplicate(true)
	explicit["pack"] = "rome"
	var back := CState.from_json(CState.to_json(explicit))
	_check(not back.is_empty() and CData.pack == "rome", "an explicit \"rome\" pack loads")
	_check(CState.hash_text(CState.from_json(txt)) == CState.hash_text(st), "a Rome save round trip keeps its hash")


## The hash of a state with a "pack" key: the server (statemeta.go hashView)
## keeps unknown keys, so these values are pinned in TestStateHashPack too.
func _hash_view() -> void:
	var def := {"format": CState.FORMAT, "humans": [0, 1], "name": "T", "pack": "west",
		"teams": CState.default_teams([0, 1]), "turn": 3, "version": 7}
	var own := def.duplicate(true)
	own["teams"] = [0, 0, 2, 3, 4, 5, 6, 7]
	print("     pack default teams %s, own teams %s" % [CState.hash_text(def), CState.hash_text(own)])
	_check(CState.hash_text(def) == "a9a7a1e4" and CState.hash_text(own) == "a5c588a1",
		"a \"pack\" state hashes as the server's view (%s, %s)" % [CState.hash_text(def), CState.hash_text(own)])


## The West pack (campaign/data/west.gd): it loads, a new West campaign names
## its pack, round-trips JSON with the same hash, plays 5 turns the same
## twice, and switching back restores the Rome golden.
func _west() -> void:
	var g0 := CData.gen
	CData.use_pack("west")
	_check(CData.pack == "west" and CData.region_count() == 49 and CData.faction_count() == 8, "use_pack(\"west\"): 49 regions, 8 factions")
	_check(CData.ERA == "AD" and CData.START_YEAR == 1650 and CData.LON_PCT == 940, "West calendar and projection")
	_check(CGrid.width() == 188 and CGrid.count() == 188 * 118, "West grid 188 x 118")
	var st := CState.new_campaign("w", 99, [], {}, [], "west")
	_check(st.get("pack", "") == "west", "a West campaign has pack \"west\"")
	var h0 := CState.hash_text(st)
	var back := CState.from_json(CState.to_json(st))
	_check(not back.is_empty() and CState.hash_text(back) == h0 and CData.pack == "west", "a West save round trip keeps its hash (%s)" % h0)
	var a := st
	var b := CState.new_campaign("w", 99, [], {}, [], "west")
	for t in 5:
		a = CTurn.resolve_turn(a, [])
		b = CTurn.resolve_turn(b, [])
	_check(CState.hash_text(a) == CState.hash_text(b) and int(a["turn"]) == 5 and a.get("pack", "") == "west",
		"West: 5 turns, deterministic twice (%s)" % CState.hash_text(a))
	# Per-faction unit names (west.gd UNIT_NAMES; view only).
	var un: Dictionary = CData.UNIT_NAMES
	var un_ok := not un.is_empty()
	for fk in un:
		un_ok = un_ok and CData.faction_index(str(fk)) >= 0
		for uk in un[fk]:
			var e = un[fk][uk]
			un_ok = un_ok and UT.index_of(str(uk)) >= 0 and e is Array and e.size() == 2 and str(e[0]) != "" and str(e[1]) != ""
	_check(un_ok, "UNIT_NAMES: every faction and unit key exists, each entry is [name, short]")
	var itza := CData.faction_index("itza")
	var miskito := CData.faction_index("miskito")
	_check(CData.unit_name("chieftain", itza) == "Batab's Guard" and CData.unit_short("chieftain", itza) == "Batab",
		"unit_name(chieftain, itza) is Batab's Guard")
	_check(CData.unit_name("chieftain", miskito) == "King's Guard" and CData.unit_name("musketeers", miskito) == "Miskito Musketmen",
		"the Miskito's King's Guard and Musketmen")
	_check(CData.unit_name("chieftain", -1) == "Chieftain's Guard" and CData.unit_short("chieftain", -1) == "Chieftain",
		"unit_name with no faction is the row's own")
	_check(CData.unit_name("musketeers", CData.faction_index("england")) == "Musketeers",
		"a faction without an entry keeps the row name (%s)" % CData.unit_name("musketeers", CData.faction_index("england")))
	CData.use_pack("rome")
	_check(CData.pack == "rome" and CData.gen > g0, "back to Rome after West")
	var syr := CData.faction_index("syracuse")
	var mac := CData.faction_index("macedon")
	_check(not CData.UNIT_NAMES.is_empty() and CData.unit_name("chieftain", 0) == "Chieftain's Guard" and CData.unit_name("general", 1) == UT.TYPES[UT.index_of("general")]["name"]
		and CData.unit_name("stone", syr) == "Archimedean Engines" and CData.unit_short("stone", syr) == "Archimedes"
		and CData.unit_name("stone", mac) == "Stone Throwers" and CData.unit_name("stone", -1) == "Stone Throwers"
		and CData.unit_desc("stone", syr).begins_with("Archimedes' onagers") and CData.unit_desc("stone", mac) == UT.text(UT.index_of("stone"), "desc"),
		"Rome's UNIT_NAMES (2026-11-07): the special rows are the faction's own (Syracuse's stone throwers Archimedean Engines, their line before the row's text), a faction without an entry gets the row name")
	for fk in CData.UNIT_NAMES:
		var fi := CData.faction_index(str(fk))
		for uk in CData.UNIT_NAMES[fk]:
			var ent: Array = CData.UNIT_NAMES[fk][uk]
			var carried := false
			for line in CData.roster(fi):
				carried = carried or (CData.roster(fi)[line] as Array).has(uk)
			_check(fi >= 0 and UT.index_of(str(uk)) >= 0 and carried and ent.size() == 3 and str(ent[1]).length() <= 15,
				"Rome UNIT_NAMES %s / %s: the faction exists, its roster holds the row, name / short / line, short fits (%s)" % [fk, uk, str(ent[1])])
	var r := _rome20()
	_check(CState.hash_text(r) == ROME_20 and CState.hash_text(CState.as_format(r, 7)) == ROME_20_V7,
		"Rome golden after a West campaign (%s)" % CState.hash_text(r))
	# The lane caches follow the pack (CLanes' routes, tables and cell map are stamped with CData.gen).
	var rl := CLanes.lane(0)
	var rok := CLanes.count() == CData.SEA_LANES.size() and CLanes.total() == CData.SEA_LANES.size() and not rl.is_empty() \
		and CLanes.lanes_at(rl[rl.size() / 2]).has(0) and CLanes.base_value(r, 0) == (int(r["regions"][CLanes.ends(0)[0]]["level"]) + int(r["regions"][CLanes.ends(0)[1]]["level"])) * CData.LANE_BASE
	var jcell := -1
	for c in CLanes.cells_of(0):
		jcell = c
	CData.use_pack("west")
	var wl := CLanes.lane(0)
	var wok := CLanes.count() == CData.SEA_LANES.size() and CLanes.total() == CData.SEA_LANES.size() + CData.SEA_LANE_EXITS.size() \
		and wl != rl and not CLanes.lanes_at(wl[wl.size() / 2]).is_empty() and CLanes.exit_of(CData.region_index("havana")) >= 0
	CData.use_pack("rome")
	var rl2 := CLanes.lane(0)
	_check(rok and wok and rl2 == rl and CLanes.exit_of(0) < 0 and CLanes.lanes_at(jcell).has(0) and CSea.exit_cell() < 0,
		"the lane caches follow the pack: Rome's lanes are the same after a West switch and back")


## Fleets (N1, West only): Rome has none; the West start has fleets and
## shipyards and no sea lanes for armies; downwind reaches farther than
## upwind; an army boards, sails and lands; ships are launched; an
## interception is a sea battle, auto-resolved the same every time; a West
## state with troops aboard round-trips JSON with its hash.
func _fleets() -> void:
	CData.use_pack("rome")
	var rs := CState.new_campaign("r", 3, [])
	_check(CData.ships_on() and CData.CHAINS.size() == 8 and rs.has("fleets") and rs.has("next_fleet") and (rs["fleets"] as Array).size() == 8
		and CGrid.links(CGrid.port(CData.region_index("latium"))).size() > 0,
		"Rome (R2): ships on, eight building chains, eight start fleets, the sea lanes still link armies")
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	_check(CData.ships_on() and CData.CHAINS.size() == 8 and str(CData.CHAINS[CData.SHIPYARD]["key"]) == "shipyard",
		"West: ships on, the Shipyard chain")
	_check((st["fleets"] as Array).size() >= 10 and CFleet.fleets_of(st, CData.faction_index("new_spain")).size() == 3,
		"West start: %d fleets (New Spain 3)" % (st["fleets"] as Array).size())
	var pr := CData.region_index("port_royal")
	_check(CState.building(st, pr, CData.SHIPYARD) == 2 and CFleet.dock(pr) >= 0 and CFleet.harbour(pr) >= 0,
		"Port Royal: Shipyard 2, a harbour and a dock")
	_check(CGrid.links(CGrid.port(pr)).is_empty(), "no sea lanes for armies in the West")
	_check(CRules.build_info(st, eng, pr, CData.SHIPYARD).has("level") and str(CRules.build_info(st, CData.faction_index("itza"),
		CData.region_index("tayasal"), CData.SHIPYARD).get("why", "")) != "", "a Shipyard is built only in a port")
	# Wind: from the east; an open-sea fleet reaches farther west than east.
	var open := -1
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) >= 3 and CGrid.cy(c) > 10 and CGrid.cx(c) > 60 and CGrid.cx(c) < 120:
			var ok := true
			for dx in range(-30, 31):
				var j := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c))
				if j < 0 or not CFleet.is_sea(j):
					ok = false
					break
			if ok:
				open = c
				break
	var probe := {"id": 999, "f": eng, "x": CGrid.cx(open), "y": CGrid.cy(open), "ships": [{"t": "frigate", "h": 100, "c": 100}],
		"carry": [], "moved": 0}
	var scratch := st.duplicate(true)
	scratch["fleets"] = [probe]
	var rch := CFleet.reach(scratch, probe, 0)
	var west := 0
	var east := 0
	for dx in range(1, 31):
		if rch[CGrid.at(CGrid.cx(open) - dx, CGrid.cy(open))] == 0:
			west = dx
		if rch[CGrid.at(CGrid.cx(open) + dx, CGrid.cy(open))] == 0:
			east = dx
	_check(open >= 0 and west > east and east > 0, "a frigate runs %d cells west (downwind), beats %d east" % [west, east])
	_check(CFleet.step_cost(6, true) == 8 and CFleet.step_cost(2, true) == 16 and CFleet.step_cost(0, true) == 10
		and CFleet.step_cost(2, false) == 10, "step costs: west 8 (125 %), east 16 (60 %), north 10; rowed 10")
	# Embark at Port Royal, sail and land at Belize (English), launch a ship.
	var fl: Dictionary = CFleet.fleets_of(st, eng)[0]
	var a: Dictionary = CState.armies_of(st, eng)[1]  # the Sevilla army (4 units)
	CState.place(a, CGrid.site(pr))
	var orders: Array = [{"t": "embark", "army": int(a["id"]), "fleet": int(fl["id"])},
		{"t": "ship", "r": pr, "ship": "frigate"}]
	var bz := CData.region_index("belize")
	var dest := CFleet.beach(bz)
	orders.append({"t": "fmove", "fleet": int(fl["id"]), "x": CGrid.cx(dest), "y": CGrid.cy(dest), "persist": 1})
	var pv := CTurn.preview(st, eng, orders)
	_check((pv["errors"] as Array).is_empty() and (pv["fmoves"] as Array).size() == 1, "preview: embark, ship and voyage valid %s" % str(pv["errors"]))
	var ships0 := (fl["ships"] as Array).size()
	var s1 := CTurn.resolve_turn(st, [CTurn.submission(st, eng, orders)])
	var aid := int(a["id"])
	var aboard := not CState.carried_army(s1, aid).is_empty()
	var landed := not CState.army(s1, aid).is_empty() and int(CData.REGIONS[int(CState.army(s1, aid)["r"])]["land"]) == 0
	_check(aboard or landed, "the army boarded (aboard %s, landed %s)" % [aboard, landed])
	var fl1 := CFleet.fleet(s1, int(fl["id"]))
	var built := false
	for e in s1["events"]:
		if str(e["k"]) == "ship_built" and int(e["f"]) == eng:
			built = true
	_check(built, "a frigate launched at Port Royal")
	var js := CState.from_json(CState.to_json(s1))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(s1), "a West state with fleets round-trips JSON (%s)" % CState.hash_text(s1))
	var g := s1
	for t in 6:
		if landed:
			break
		g = CTurn.resolve_turn(g, [CTurn.submission(g, eng, [])])
		landed = not CState.army(g, aid).is_empty()
	var la := CState.army(g, aid)
	_check(landed and int(CData.REGIONS[int(la["r"])]["land"]) == 0 and CGrid.region(CState.cell(la)) >= 0,
		"the army landed on the mainland (%s) by turn %d" % [CData.REGIONS[int(la.get("r", 0))]["key"] if landed else "-", int(g["turn"])])
	_check(not fl1.is_empty() and (fl1["ships"] as Array).size() >= ships0, "the fleet sailed (%d ships)" % (fl1["ships"] as Array).size())
	# Interception: an English and a Spanish fleet (at war) in open sea; the
	# English sails at the Spaniard: a sea battle, the same twice.
	var sp := CData.faction_index("new_spain")
	var s2 := st.duplicate(true)
	var e1 := {"id": 900, "f": eng, "x": CGrid.cx(open) + 6, "y": CGrid.cy(open), "ships": [{"t": "frigate", "h": 100, "c": 100},
		{"t": "frigate", "h": 100, "c": 100}], "carry": [], "moved": 0}
	var e2 := {"id": 901, "f": sp, "x": CGrid.cx(open) - 6, "y": CGrid.cy(open), "ships": [{"t": "galleon", "h": 100, "c": 100},
		{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}
	s2["fleets"] = [e1, e2]
	var s3 := s2.duplicate(true)
	var tc := CFleet.cell(e2)
	CFleet.execute_moves(s2, [[900, tc, eng, 0, -1]])
	CFleet.execute_moves(s3, [[900, tc, eng, 0, -1]])
	# (N3a) England is a player: the sea battle is pending; auto-resolved
	# (the formula) it is the battle N1 resolved at once.
	var pend: Array = s2["battles"]
	_check(pend.size() == 1 and int(pend[0].get("sea", 0)) == 1 and CFleet.fleet(s2, 900).has("busy"),
		"with a player in it the sea battle is pending (%d battles)" % pend.size())
	for sx in [s2, s3]:
		if not (sx["battles"] as Array).is_empty():
			var pb: Dictionary = sx["battles"][0]
			CRules.apply_outcome(sx, int(pb["id"]), CBattle.formula(sx, pb))
	var sb := {}
	for e in s2["events"]:
		if str(e["k"]) == "sea_battle":
			sb = e
	_check(not sb.is_empty() and int(sb["af"][0]) == 900 and int(sb["df"][0]) == 901,
		"a voyage into an enemy fleet's zone is a sea battle (won by %s, lost %s)" % ["att" if int(sb.get("won", 1)) == 0 else "def", str(sb.get("lost", []))])
	_check(CState.hash_text(s2) == CState.hash_text(s3), "the sea battle auto-resolves the same twice (%s)" % CState.hash_text(s2))
	# A fleet that loses with troops aboard: they go down with the ships.
	var s4 := st.duplicate(true)
	var w1 := {"id": 910, "f": eng, "x": CGrid.cx(open), "y": CGrid.cy(open), "ships": [{"t": "sloop", "h": 30, "c": 30}],
		"carry": [CState.armies_of(s4, eng)[0].duplicate(true)], "moved": 0}
	(w1["carry"][0] as Dictionary)["units"] = [(w1["carry"][0]["units"] as Array)[0]]
	var w2 := {"id": 911, "f": sp, "x": CGrid.cx(open) + 2, "y": CGrid.cy(open), "ships": [{"t": "galleon", "h": 100, "c": 100},
		{"t": "galleon", "h": 100, "c": 100}], "carry": [], "moved": 0}
	s4["fleets"] = [w1, w2]
	CFleet.resolve(s4, [w2], [w1], CFleet.cell(w1))
	var sunk := 0
	for e in s4["events"]:
		if str(e["k"]) == "army_sunk":
			sunk += 1
	_check(CFleet.fleet(s4, 910).is_empty() == (sunk == 1) and (CFleet.fleet(s4, 910).is_empty() or CFleet.carried_units(CFleet.fleet(s4, 910)) <= CFleet.capacity(CFleet.fleet(s4, 910))),
		"a sunk transport drowns its troops (fleet gone %s, armies sunk %d)" % [CFleet.fleet(s4, 910).is_empty(), sunk])
	CData.use_pack("rome")


## The West's Workshop has three levels (heavy guns at 3; owner 2026-10-23),
## the nations recruit heavy guns, pirates and natives never; Rome's chains
## are unchanged.
func _heavy_guns() -> void:
	CData.use_pack("rome")
	var rome_ws: Dictionary = CData.CHAINS[CData.WORKSHOP]
	_check(int(rome_ws["levels"]) == 2 and (rome_ws["cost"] as Array).size() == 2 and str(rome_ws["desc"]).begins_with("Level 1 bolt throwers"),
		"Rome's Workshop is still two levels with its own text")
	CData.use_pack("west")
	var ws: Dictionary = CData.CHAINS[CData.WORKSHOP]
	_check(int(ws["levels"]) == 3 and ws["cost"] == [600, 1200, 2000] and ws["turns"] == [2, 3, 3] and str(ws["desc"]).contains("heavy guns")
		and not str(ws["desc"]).contains("stone") and CData.CHAINS.size() == 8, "the West's Workshop: three levels, heavy guns in its text")
	var st := CState.new_campaign("w", 5, [CData.faction_index("england")], {}, [], "west")
	var ok := true
	for fk in ["new_spain", "tierra_firme", "england", "france", "dutch"]:
		var f := CData.faction_index(fk)
		var r: int = CState.regions_of(st, f)[0]
		for lv in [0, 2, 3]:
			var found := false
			for sl in st["regions"][r]["slots"]:
				if int(sl[0]) == CData.WORKSHOP:
					sl[1] = lv
					found = true
			if not found:
				(st["regions"][r]["slots"] as Array).append([CData.WORKSHOP, lv])
			st["regions"][r]["queue"] = []
			st["factions"][f]["treasury"] = 100000
			var why := CRules.recruit_check(st, f, r, "heavy_gun")
			if (lv == 3) != (why == ""):
				ok = false
				print("  heavy_gun %s workshop %d: %s" % [fk, lv, why])
	_check(ok, "heavy guns: the five nations may recruit them with a Workshop 3, not with 2 (or none)")
	var bret := CData.faction_index("brethren")
	var rb: int = CState.regions_of(st, bret)[0]
	(st["regions"][rb]["slots"] as Array).append([CData.WORKSHOP, 3])
	st["factions"][bret]["treasury"] = 100000
	var ok2 := true
	for fk in ["brethren", "itza", "miskito"]:
		var f := CData.faction_index(fk)
		var r: int = CState.regions_of(st, f)[0]
		st["regions"][r]["queue"] = []
		ok2 = ok2 and CRules.recruit_check(st, f, r, "heavy_gun") == "not in your roster"
	_check(ok2, "pirates and natives never raise heavy guns")
	var hg := UT.index_of("heavy_gun")
	_check(hg >= 0 and UT.price_of(hg) == 720 and UT.stat(hg, "m_obj") == 700 and UT.stat(hg, "m_range") == 520 * 1024
		and hg > UT.FORT_GUN and UT.index_of("fort_gun") == UT.FORT_GUN and UT.line_of(hg) == "field_gun",
		"heavy gun row: 720 a unit, wall breaker, after the fort gun (earlier indices unchanged)")


## The Caribbean roster, batch 1 (owner 2026-10-23): each unit is recruitable by its factions with its
## buildings and by nobody else; the rows sit after the heavy gun (every earlier index unchanged).
func _batch1() -> void:
	CData.use_pack("west")
	var st := CState.new_campaign("b1", 7, [CData.faction_index("england")], {}, [], "west")
	var B := CData.BARRACKS
	var R := CData.RANGE
	var S := CData.STABLES
	var W := CData.WORKSHOP
	# key: [factions, {chain: level needed}]
	var want := {
		"grenadiers": [["england"], {B: 3}],
		"dragoons": [["england", "france"], {S: 2, R: 1}],
		"coureurs": [["france"], {R: 2}],
		"boarding_grenadiers": [["brethren"], {B: 2}],
		"canoe_raiders": [["miskito"], {B: 1}],
		"holcan": [["itza"], {B: 2}],
		"mortar": [["new_spain", "tierra_firme", "england", "france", "dutch"], {W: 3}],
	}
	var facs := ["new_spain", "tierra_firme", "england", "france", "dutch", "brethren", "itza", "miskito"]
	var ok_all := true
	var ok_low := true
	for key in want:
		var who: Array = want[key][0]
		var need: Dictionary = want[key][1]
		for fk in facs:
			var f := CData.faction_index(fk)
			var r: int = CState.regions_of(st, f)[0]
			for c in [B, R, S, W]:
				var found := false
				for sl in st["regions"][r]["slots"]:
					if int(sl[0]) == c:
						sl[1] = 3
						found = true
				if not found:
					(st["regions"][r]["slots"] as Array).append([c, 3])
			st["regions"][r]["queue"] = []
			st["factions"][f]["treasury"] = 100000
			var why := CRules.recruit_check(st, f, r, key)
			if (why == "") != who.has(fk):
				ok_all = false
				print("  %s by %s with everything at 3: '%s'" % [key, fk, why])
			# Every building at the needed level but one chain a level short: refused.
			if who.has(fk):
				for c in need:
					for sl in st["regions"][r]["slots"]:
						sl[1] = 3
					for sl in st["regions"][r]["slots"]:
						if int(sl[0]) == int(c):
							sl[1] = int(need[c]) - 1
					st["regions"][r]["queue"] = []
					var why2 := CRules.recruit_check(st, f, r, key)
					if not why2.begins_with("needs"):
						ok_low = false
						print("  %s by %s with chain %d at %d: '%s'" % [key, fk, int(c), int(need[c]) - 1, why2])
				# ... and exactly the needed levels (other chains 0) is enough.
				for sl in st["regions"][r]["slots"]:
					sl[1] = int(need.get(int(sl[0]), 0))
				st["regions"][r]["queue"] = []
				var why3 := CRules.recruit_check(st, f, r, key)
				if why3 != "":
					ok_low = false
					print("  %s by %s with exactly its needs: '%s'" % [key, fk, why3])
	_check(ok_all, "batch 1: each unit is in its factions' rosters and nobody else's")
	_check(ok_low, "batch 1: each needs exactly its buildings (a level short is refused, the levels alone are enough)")
	var order := ["grenadiers", "dragoons", "coureurs", "boarding_grenadiers", "canoe_raiders", "holcan", "mortar"]
	var idx_ok := UT.index_of("heavy_gun") == UT.FORT_GUN + 1 and UT.TYPES.size() == UT.FORT_GUN + 2 + order.size() + 7 + 4 + 1 + UT.WEST_TIERS2.size() + UT.SHIP_ROWS.size() \
		and UT.index_of("fort_gun") == UT.FORT_GUN
	for i in order.size():
		idx_ok = idx_ok and UT.index_of(order[i]) == UT.FORT_GUN + 2 + i and UT.pack_of(UT.index_of(order[i])) == "west"
	_check(idx_ok, "batch 1: the seven rows follow the heavy gun in order (the fort gun and heavy gun keep their indices)")
	var sets := {"grenadiers": 27, "dragoons": 28, "coureurs": 29, "boarding_grenadiers": 30, "canoe_raiders": 31, "holcan": 32}
	var sets_ok := UT.stat(UT.index_of("mortar"), "engine_set") == 33 and UT.stat(UT.index_of("mortar"), "sprite_set") == 25
	for k in sets:
		sets_ok = sets_ok and UT.stat(UT.index_of(k), "sprite_set") == int(sets[k])
	_check(sets_ok, "batch 1: sprite sets 27-32 and the mortar's engine set 33")
	var gr := UT.index_of("grenadiers")
	var bg := UT.index_of("boarding_grenadiers")
	var mo := UT.index_of("mortar")
	var ak_gr := UT.ammo_index("grenade")
	var ak_sh := UT.ammo_index("shell")
	_check(ak_gr >= 0 and ak_sh == ak_gr + 1 and UT.stat(gr, "m_ak") == ak_gr and UT.stat(bg, "m_ak") == ak_gr and UT.stat(mo, "m_ak") == ak_sh
		and UT.ammo_stat(ak_gr, "blast") == 3 * 1024 and UT.ammo_stat(ak_sh, "blast") == 4 * 1024
		and UT.ammo_stat(ak_gr, "aoe") == 1 and UT.ammo_stat(ak_sh, "aoe") == 1
		and UT.stat(gr, "m_kind") == 2 and UT.stat(mo, "m_kind") == 2 and UT.stat(mo, "m_arc") == 1 and UT.stat(gr, "m_arc") == 1,
		"batch 1: the grenade (3 m) and the shell (4 m) are bursting lobbed kinds")
	_check(UT.stat(gr, "m_range") == 25 * 1024 and UT.stat(gr, "m_ammo") == 4 and UT.stat(gr, "m_reload") == 150 and UT.stat(gr, "m_obj") == 90 and UT.ammo_stat(ak_gr, "obj") == 20 and UT.price_of(gr) == 660
		and UT.stat(bg, "m_range") == 15 * 1024 and UT.stat(bg, "m_ammo") == 2
		and UT.stat(mo, "m_range") == 300 * 1024 and UT.stat(mo, "m_min") == 60 * 1024 and UT.stat(mo, "m_reload") == 600
		and UT.stat(mo, "m_obj") == 500 and UT.stat(mo, "walk") == 40 and UT.stat(mo, "deploy") == 240 and UT.stat(mo, "e_hp") == 320
		and UT.price_of(mo) == 600 and UT.size_of(mo) == 12 and CData.ART_LEVEL["mortar"] == 3,
		"batch 1: grenade, shell and mortar numbers as agreed")
	var best := 100
	for t in UT.TYPES.size():
		if UT.pack_of(t) == "west" and UT.key_of(t) != "coureurs" and UT.key_of(t) != "maroons" and UT.key_of(t) != "maroon_vets":
			best = mini(best, UT.stat(t, "woods_pct"))
	var cr := UT.index_of("coureurs")
	_check(UT.stat(cr, "woods_pct") == best - 15 and UT.stat(UT.index_of("maroons"), "woods_pct") == UT.stat(cr, "woods_pct") and UT.stat(cr, "cover") == 1 and UT.stat(cr, "m_ammo") == UT.stat(UT.index_of("buccaneers"), "m_ammo") - 2
		and UT.stat(cr, "m_spread2") == UT.stat(UT.index_of("buccaneers"), "m_spread2") and UT.tier_of(cr) == 2,
		"batch 1: the coureurs' woods pace (and the maroons', batch 2) is 15 points better than any other row, two rounds fewer than buccaneers")
	var amph_ok := true
	for t in UT.TYPES.size():
		if (UT.stat(t, "amphib") != 0) != (UT.key_of(t) == "canoe_raiders" or UT.key_of(t) == "canoe_raiders2" or t == UT.SHIP_MARINES):
			amph_ok = false
	_check(amph_ok, "batch 1: only the canoe raiders paddle (and their tier-2 captains; and a ship's landing party, battle-only)")
	# The custom picker lists the new lines and every new row is in it.
	var CS := preload("res://game/custom/custom_setup.gd")
	var lines := CS.picker_lines("west")
	_check(lines.has("grenadier") and lines.has("dragoon") and lines.has("mortar"), "batch 1: the custom battle picker lists the new lines")
	# The West mixes name only lines the roster has and the AI's keys sum as before (99 or 100).
	var mix_ok := true
	for fa in CData.FACTIONS:
		for line in fa["mix"]:
			if not CData.LINE_CHAIN.has(line) or not CData.roster(CData.faction_index(str(fa["key"]))).has(line):
				if line != "general" and line != "dogs":
					mix_ok = false
					print("  mix line '%s' of %s has no roster/chain" % [line, fa["key"]])
	_check(mix_ok, "batch 1: every mix line of every West faction is in its roster")


## The Caribbean roster, batch 2 (owner 2026-10-24): seven rows after the mortar, each recruitable by its
## factions with its buildings and by nobody else; the Shipyard is the port a marine or a naval gun needs.
func _batch2() -> void:
	CData.use_pack("west")
	var st := CState.new_campaign("b2", 7, [CData.faction_index("england")], {}, [], "west")
	var B := CData.BARRACKS
	var R := CData.RANGE
	var S := CData.STABLES
	var W := CData.WORKSHOP
	var Y := CData.SHIPYARD
	var want := {
		"mounted_arquebusiers": [["new_spain", "tierra_firme"], {S: 1, R: 1}],
		"marines": [["england", "dutch"], {B: 2, Y: 1}],
		"naval_gun": [["brethren", "dutch"], {W: 1, Y: 1}],
		"colonial_militia": [["new_spain", "tierra_firme", "england", "france", "dutch"], {B: 1}],
		"maroons": [["brethren", "miskito"], {B: 1}],
		"atlatl": [["itza"], {R: 1}],
		"w_slingers": [["itza", "miskito"], {B: 1}],
	}
	var facs := ["new_spain", "tierra_firme", "england", "france", "dutch", "brethren", "itza", "miskito"]
	var ok_all := true
	var ok_low := true
	for key in want:
		var who: Array = want[key][0]
		var need: Dictionary = want[key][1]
		for fk in facs:
			var f := CData.faction_index(fk)
			var r: int = CState.regions_of(st, f)[0]
			for c in [B, R, S, W, Y]:
				var found := false
				for sl in st["regions"][r]["slots"]:
					if int(sl[0]) == c:
						sl[1] = 3
						found = true
				if not found:
					(st["regions"][r]["slots"] as Array).append([c, 3])
			st["regions"][r]["queue"] = []
			st["factions"][f]["treasury"] = 100000
			var why := CRules.recruit_check(st, f, r, key)
			if (why == "") != who.has(fk):
				ok_all = false
				print("  %s by %s with everything at 3: '%s'" % [key, fk, why])
			if who.has(fk):
				for c in need:
					for sl in st["regions"][r]["slots"]:
						sl[1] = 3
					for sl in st["regions"][r]["slots"]:
						if int(sl[0]) == int(c):
							sl[1] = int(need[c]) - 1
					st["regions"][r]["queue"] = []
					var why2 := CRules.recruit_check(st, f, r, key)
					if not why2.begins_with("needs"):
						ok_low = false
						print("  %s by %s with chain %d at %d: '%s'" % [key, fk, int(c), int(need[c]) - 1, why2])
				for sl in st["regions"][r]["slots"]:
					sl[1] = int(need.get(int(sl[0]), 0))
				st["regions"][r]["queue"] = []
				var why3 := CRules.recruit_check(st, f, r, key)
				if why3 != "":
					ok_low = false
					print("  %s by %s with exactly its needs: '%s'" % [key, fk, why3])
	_check(ok_all, "batch 2: each unit is in its factions' rosters and nobody else's")
	_check(ok_low, "batch 2: each needs exactly its buildings (a level short is refused, the levels alone are enough)")
	var order := ["mounted_arquebusiers", "marines", "naval_gun", "colonial_militia", "maroons", "atlatl", "w_slingers"]
	var first := UT.index_of("mortar") + 1
	var idx_ok := UT.TYPES.size() == first + order.size() + 4 + 1 + UT.WEST_TIERS2.size() + UT.SHIP_ROWS.size()  # (+ the four characters of batch 3, the torch raiders, the tribes' tier-2 rows, the ships' rows)
	for i in order.size():
		idx_ok = idx_ok and UT.index_of(order[i]) == first + i and UT.pack_of(UT.index_of(order[i])) == "west"
		idx_ok = idx_ok and UT.stat(UT.index_of(order[i]), "sprite_set") == (25 if order[i] == "naval_gun" else 34 + i)
	idx_ok = idx_ok and UT.stat(UT.index_of("naval_gun"), "engine_set") == 36 and UT.stat(UT.index_of("naval_gun"), "sprite_set") == 25
	_check(idx_ok, "batch 2: the seven rows follow the mortar in order (sprite sets 34-40, the naval gun's engine set 36 and crew set 25)")
	var ng := UT.index_of("naval_gun")
	var hg := UT.index_of("heavy_gun")
	var fg := UT.index_of("field_gun")
	_check(UT.stat(ng, "m_damage") >= 400 and UT.stat(ng, "m_range") == UT.stat(fg, "m_range") and UT.stat(ng, "m_reload") > UT.stat(fg, "m_reload")
		and UT.stat(ng, "walk") * 2 == UT.stat(fg, "walk") and UT.stat(ng, "crew") == UT.stat(hg, "crew") and UT.price_of(ng) < UT.price_of(hg)
		and UT.stat(ng, "m_obj") * 80 / 100 >= 400 and CData.ART_LEVEL["naval_gun"] == 1,
		"batch 2: the naval gun is a wall breaker at the culverins' range, half their pace, cheaper than the heavy gun")
	var ma := UT.index_of("marines")
	var mu := UT.index_of("musketeers")
	var mi := UT.index_of("colonial_militia")
	_check(UT.stat(ma, "morale") > UT.stat(mu, "morale") and UT.stat(ma, "m_ammo") < UT.stat(mu, "m_ammo") and UT.stat(ma, "m_reload") == UT.stat(mu, "m_reload")
		and UT.price_of(ma) < UT.price_of(mu) and UT.price_of(mu) < UT.price_of(UT.index_of("grenadiers"))
		and UT.size_of(mi) > UT.size_of(UT.index_of("w_pikemen")) and UT.stat(mi, "m_reload") > UT.stat(mu, "m_reload")
		and CState.upkeep_of(mi) * 2 <= CState.upkeep_of(mu) + 10 and CState.upkeep_of(mi) * 2 >= CState.upkeep_of(mu) - 10,
		"batch 2: marines under the musketeers, and they under the grenadiers (660 since 2026-11-13), in cost, steadier, fewer rounds; the militia the biggest foot unit at half the upkeep")
	var cheapest := true
	for t in UT.TYPES.size():
		if UT.pack_of(t) == "west" and UT.price_of(t) > 0 and UT.key_of(t) != "w_slingers" and UT.price_of(t) <= UT.price_of(UT.index_of("w_slingers")):
			cheapest = false
	_check(cheapest, "batch 2: the slingers are the cheapest West row")
	var ar := UT.index_of("mounted_arquebusiers")
	var dr := UT.index_of("dragoons")
	_check(UT.role(ar) == "horse_skirmish" and (UT.abilities(ar) & ((1 << UT.AB_PISTOL) | (1 << UT.AB_CARACOLE))) == ((1 << UT.AB_PISTOL) | (1 << UT.AB_CARACOLE))
		and UT.stat(ar, "m_reload") == UT.stat(dr, "m_reload") and UT.price_of(ar) > UT.price_of(dr) and UT.stat(ar, "attack") > UT.stat(dr, "attack"),
		"batch 2: the mounted arquebusiers caracole and carry the pistol brace, a little above the dragoons")
	var mar := UT.index_of("maroons")
	_check(UT.stat(mar, "attack") > UT.stat(UT.index_of("buccaneers"), "attack") and UT.stat(mar, "armour") == 0 and UT.stat(mar, "cover") == 1
		and UT.stat(mar, "m_range") * 100 / UT.stat(UT.index_of("buccaneers"), "m_range") == 60 and UT.stat(UT.index_of("atlatl"), "m_ap") > UT.stat(UT.index_of("canoe_raiders"), "m_ap")
		and UT.stat(UT.index_of("atlatl"), "m_ammo") == 8 and UT.stat(UT.index_of("w_slingers"), "m_range") == 80 * 1024,
		"batch 2: the maroons, atlatl and slingers' numbers as agreed")
	# Every West faction's garrison in an unwalled town: the nations' missile slot is militia.
	var gar_ok := true
	for fk in ["new_spain", "england", "dutch"]:
		var f := CData.faction_index(fk)
		var r: int = CState.regions_of(st, f)[0]
		var seen := false
		for g in CRules.garrison(st, r):
			if str(g["t"]) == "colonial_militia":
				seen = true
		gar_ok = gar_ok and (seen or int(st["regions"][r]["level"]) == CData.CITY or CState.walls(st, r) >= 2)
	_check(gar_ok, "batch 2: a nation's small garrison has militia in its missile place")
	var CS := preload("res://game/custom/custom_setup.gd")
	var lines := CS.picker_lines("west")
	_check(lines.has("marine") and lines.has("militia") and lines.has("maroon") and lines.has("naval_gun") and lines.has("javelin") and lines.has("sling"),
		"batch 2: the custom battle picker lists the new lines")
	var mix_ok := true
	for fa in CData.FACTIONS:
		for line in fa["mix"]:
			if not CData.LINE_CHAIN.has(line) or not CData.roster(CData.faction_index(str(fa["key"]))).has(line):
				if line != "general" and line != "dogs":
					mix_ok = false
					print("  mix line '%s' of %s has no roster/chain" % [line, fa["key"]])
	_check(mix_ok, "batch 2: every mix line is in its roster")


## Batch 3, the characters (docs/design/battle_sim.md "The Caribbean roster, batch 3 (as built)"): the four
## West rows, CHAR_NEEDS, who may raise which (Rome's six never in the West, the West's four never in Rome),
## the AI's kinds, and the custom battle's toggles.
func _batch3() -> void:
	CData.use_pack("west")
	var keys := ["sea_captain", "privateer", "missionary", "shaman"]
	var first := UT.index_of("w_slingers") + 1
	var row_ok := UT.TYPES.size() == first + 4 + 1 + UT.WEST_TIERS2.size() + UT.SHIP_ROWS.size()  # (+ the torch raiders, native siege, the tribes' tier-2 rows, the ships' rows)
	for i in 4:
		var t := UT.index_of(keys[i])
		row_ok = row_ok and t == first + i and UT.pack_of(t) == "west" and UT.stat(t, "char") == 1 and UT.role(t) == "command" \
			and UT.stat(t, "sprite_set") == 41 + i and UT.stat(t, "icon") == 35 + i and str(UT.TYPES[t].get("glyph", "")) == ["hat", "knife", "cross", "feathers"][i]
	_check(row_ok, "batch 3: the four character rows follow the slingers (the last West rows), West pack, char 1, command, sprite sets 41-44, icons 35-38")
	var cap := UT.index_of("sea_captain")
	var hf := UT.index_of("hero_foot")
	var asn := UT.index_of("assassin")
	var dip := UT.index_of("diplomat")
	var prv := UT.index_of("privateer")
	var mis := UT.index_of("missionary")
	var sha := UT.index_of("shaman")
	_check(UT.stat(cap, "char_kind") == UT.CK_FOOT and UT.stat(cap, "attack") == 46 and UT.stat(cap, "defence") == 40 and UT.stat(cap, "armour") == 10
		and UT.stat(cap, "hp") == 600 and UT.stat(cap, "duel") == 35 and UT.stat(cap, "nobreak") == 1 and UT.stat(cap, "pistols") == 2
		and UT.stat(cap, "char_pct") == 6 and UT.stat(cap, "sea_cq") == 1 and UT.price_of(cap) == 1500 and UT.stat(cap, "au_hit") == UT.stat(hf, "au_hit")
		and UT.stat(cap, "au_mor") == UT.stat(hf, "au_mor") and UT.stat(cap, "ch_r") == 40 * 1024
		and (UT.TYPES[cap]["au_roles"] as Array) == ["skirmish", "shock", "marines"],
		"batch 3: the sea captain is the Champion's body in armour 10 with the brace, the role filter, sea_cq 1, char_pct 6, 1500")
	_check(UT.stat(prv, "char_kind") == UT.CK_ASSASSIN and UT.price_of(prv) == 800 and UT.stat(prv, "hidden") == 1
		and UT.stat(prv, "hp") == UT.stat(asn, "hp") and UT.stat(prv, "attack") == UT.stat(asn, "attack") and UT.stat(prv, "defence") == UT.stat(asn, "defence")
		and UT.stat(prv, "walk") == UT.stat(asn, "walk") and UT.stat(prv, "char_pct") == 0,
		"batch 3: the privateer is the assassin's numbers and kind at 800")
	var pv: Array = UT.TYPES[mis]["parley_vs"]
	_check(UT.stat(mis, "char_kind") == UT.CK_DIPLOMAT and UT.price_of(mis) == 800 and UT.stat(mis, "unarmed") == 1 and UT.stat(mis, "hp") == UT.stat(dip, "hp")
		and UT.stat(mis, "au_steady") == UT.stat(dip, "au_steady") and UT.stat(mis, "ch_r") == UT.stat(dip, "ch_r") and UT.stat(mis, "parley_bonus") == 25
		and pv == ["native_warriors", "native_bowmen", "canoe_raiders", "holcan", "atlatl", "w_slingers"] and not pv.has("maroons"),
		"batch 3: the missionary is the diplomat's numbers at 800 with +25 against the native rows (not the maroons)")
	_check(UT.stat(sha, "char_kind") == UT.CK_FOOT and UT.stat(sha, "attack") == 30 and UT.stat(sha, "defence") == 25 and UT.stat(sha, "armour") == 0
		and UT.stat(sha, "hp") == 300 and UT.stat(sha, "duel") == 0 and UT.stat(sha, "nobreak") == 1 and UT.stat(sha, "au_fear") == 1
		and UT.stat(sha, "au_fear_r") == 30 * 1024 and UT.stat(sha, "char_pct") == 4 and UT.price_of(sha) == 1200
		and (UT.TYPES[sha]["au_roles"] as Array) == ["skirmish", "shock"],
		"batch 3: the shaman is a 30 / 25 body, 300 hp, no duel, fear 1 within 30 m, the role filter, char_pct 4, 1200")
	var nd := CData.CHAR_NEEDS
	_check(nd["sea_captain"] == [CData.SHIPYARD, 1] and nd["privateer"] == [CData.MARKET, 2] and nd["missionary"] == [CData.MARKET, 1]
		and nd["shaman"] == [CData.BARRACKS, 1], "batch 3: CHAR_NEEDS: sea captain Shipyard 1, privateer Market 2, missionary Market 1, shaman Barracks 1")
	_check(CChars.slot_of("sea_captain") == CChars.SLOT_HERO and CChars.slot_of("shaman") == CChars.SLOT_HERO
		and CChars.slot_of("privateer") == CChars.SLOT_ASSASSIN and CChars.slot_of("missionary") == CChars.SLOT_DIPLOMAT
		and CChars.is_char_key("shaman") and CChars.slot_name(CChars.SLOT_DIPLOMAT) == "Missionary", "batch 3: CChars slots for the West's four")
	# Who may raise which, in the West: every faction x every kind with the buildings at 3 and money.
	var want := {
		"sea_captain": ["england", "france", "dutch", "brethren"], "privateer": ["england", "france", "dutch", "brethren"],
		"missionary": ["new_spain", "tierra_firme", "france"], "shaman": ["itza", "miskito"]}
	var facs := ["new_spain", "tierra_firme", "england", "france", "dutch", "brethren", "itza", "miskito"]
	var st := CState.new_campaign("b3", 7, [CData.faction_index("england")], {}, [], "west")
	var ok_who := true
	var ok_needs := true
	for kind in CChars.KINDS:
		for fk in facs:
			var f := CData.faction_index(fk)
			var r: int = CState.regions_of(st, f)[0]
			for c in [CData.BARRACKS, CData.MARKET, CData.SHIPYARD]:
				var found := false
				for sl in st["regions"][r]["slots"]:
					if int(sl[0]) == c:
						sl[1] = 3
						found = true
				if not found:
					(st["regions"][r]["slots"] as Array).append([c, 3])
			st["regions"][r].erase("cq")
			st["factions"][f]["treasury"] = 100000
			var why := CChars.recruit_check(st, f, r, kind)
			var should: bool = want.has(kind) and (want[kind] as Array).has(fk)
			if (why == "") != should or (not should and why != "not for your people"):
				ok_who = false
				print("  %s by %s: '%s'" % [kind, fk, why])
			if should:
				var need: Array = CData.CHAR_NEEDS[kind]
				for sl in st["regions"][r]["slots"]:
					if int(sl[0]) == int(need[0]):
						sl[1] = int(need[1]) - 1
				if not CChars.recruit_check(st, f, r, kind).begins_with("needs"):
					ok_needs = false
	_check(ok_who, "batch 3: in the West each of the four is raised by exactly its factions, and Rome's six by nobody")
	_check(ok_needs, "batch 3: a level short of a West character's building is refused")
	var lists_ok := true
	for fk in facs:
		var ks := CChars.kinds_for(CData.faction_index(fk))
		var expect: Array[String] = []
		for kind in ["sea_captain", "shaman", "privateer", "missionary"]:
			if (want[kind] as Array).has(fk):
				expect.append(kind)
		lists_ok = lists_ok and ks == expect
	_check(lists_ok, "batch 3: the recruit page's kinds per faction are the West's own (England: sea captain, privateer; Itza: shaman)")
	# The AI's kinds.
	var army_units := [{"t": "musketeers", "n": 80, "x": 0}]
	var arm := {"units": army_units}
	_check(CAI._hero_kind_of(CData.faction_index("england"), arm) == "sea_captain" and CAI._hero_kind_of(CData.faction_index("brethren"), arm) == "sea_captain"
		and CAI._hero_kind_of(CData.faction_index("france"), arm) == "sea_captain" and CAI._hero_kind_of(CData.faction_index("dutch"), arm) == "sea_captain"
		and CAI._hero_kind_of(CData.faction_index("itza"), arm) == "shaman" and CAI._hero_kind_of(CData.faction_index("miskito"), arm) == "shaman"
		and CAI._hero_kind_of(CData.faction_index("new_spain"), arm) == "" and CAI._hero_kind_of(CData.faction_index("tierra_firme"), arm) == "",
		"batch 3: the AI's hero in the West: a sea captain for the coast nations and the Brethren, a shaman for the natives, none for the Spanish")
	# Rome: the West's four are refused, Rome's six are not.
	CData.use_pack("rome")
	var rs := CState.new_campaign("b3r", 7, [CData.faction_index("rome")], {}, [])
	var rf := CData.faction_index("rome")
	var rr: int = CState.regions_of(rs, rf)[0]
	for c in [CData.BARRACKS, CData.MARKET]:
		var found := false
		for sl in rs["regions"][rr]["slots"]:
			if int(sl[0]) == c:
				sl[1] = 3
				found = true
		if not found:
			(rs["regions"][rr]["slots"] as Array).append([c, 3])
	rs["factions"][rf]["treasury"] = 100000
	var rome_ok := true
	for kind in CChars.KINDS:
		var why := CChars.recruit_check(rs, rf, rr, kind)
		var west_kind: bool = CData.CHAR_FACTIONS.has(kind)
		if west_kind != (why == "not for your people") or (not west_kind and why != ""):
			rome_ok = false
			print("  rome %s: '%s'" % [kind, why])
	_check(rome_ok, "batch 3: in Rome the West's four are refused and Rome's six raised as before")
	_check(CChars.kinds_for(rf).size() == 6 and CChars.kinds_for(rf)[0] == "hero_foot", "batch 3: Rome's recruit page lists its six")
	# The custom battle: the toggles per pack, prices against the funds, the scenario's characters.
	var cw := CSetup.default_setup(15)
	CSetup.set_pack(cw, "west")
	_check(CSetup.char_keys(cw) == CSetup.WEST_CHAR_KEYS and CSetup.char_keys(CSetup.default_setup(15)) == CSetup.CHAR_KEYS,
		"batch 3: the custom battle offers the West's four in a West setup and Rome's six in Rome's")
	var plain_cost := CSetup.side_cost(cw, 0)
	for k in CSetup.WEST_CHAR_KEYS:
		CSetup.toggle_char(cw, 0, k)
	CSetup.toggle_char(cw, 0, "hero_foot")  # (Rome's: not offered in the West, not counted)
	var want_cost := 0
	for k in keys:
		want_cost += UT.price_of(UT.index_of(k))
	_check(CSetup.chars_of(cw, 0).size() == 4 and not CSetup.chars_of(cw, 0).has("hero_foot") and CSetup.side_cost(cw, 0) - plain_cost == want_cost,
		"batch 3: the four toggles cost %d against the funds, a Rome kind in a West setup counts for nothing" % want_cost)
	var b := CSetup.build(cw)
	var lists: Array = (b["scenario"] as Dictionary).get("chars", [])
	_check(lists.size() == 2 and (lists[0] as Array).size() == 4 and (lists[1] as Array).is_empty(),
		"batch 3: the scenario carries side 1's four characters")
	var kinds := []
	var sim := BattleSim.new()
	sim.setup(b["scenario"], int(b["seed"]))
	for u in sim.n_units:
		if sim.u_char[u] != 0:
			kinds.append(sim.u_char[u])
	kinds.sort()
	_check(kinds == [1, 1, 5, 6], "batch 3: the battle has a hero, a hero (shaman), the privateer and the missionary as characters (kinds %s)" % str(kinds))
	CSetup.set_pack(cw, "rome")
	_check(CSetup.chars_of(cw, 0).is_empty(), "batch 3: back to Rome the West's characters are gone from the setup")
	# The AI raises the West's own over a campaign: sea captains and shamans, never Rome's six or a privateer.
	CData.use_pack("west")
	# (Since docs/AI.md 39 a sea captain only joins an army his aura serves: up to three seeds until one is seen.)
	var seen := {}
	for sd in [1000, 1077, 1154]:
		var ai := CState.new_campaign("b3ai", sd, [], {}, [], "west")
		for t in 40:
			ai = CTurn.resolve_turn(ai, [])
		for c in CChars.all(ai):
			seen[str(c["kind"])] = int(seen.get(str(c["kind"]), 0)) + 1
		if not seen.is_empty():
			break
	var ai_ok := true
	for k in seen:
		if k != "sea_captain" and k != "shaman" and k != "missionary":
			ai_ok = false
	_check(ai_ok and not seen.is_empty(), "batch 3: 40 turns of the West AI raised only the West's own heroes and agents, no privateer (%s)" % str(seen))
	CData.use_pack("rome")


## N2 (West only): a blockade cuts the port's income and pays the
## blockader; the flota's schedule is a function of the turn, it gathers the
## same twice and pays on arrival; a pirate assault sacks (gold taken, the
## owner keeps the town); a pirate faction with a ship and no region lives;
## a letter of marque is proposed, accepted, survives JSON and lapses.
func _sea() -> void:
	CData.use_pack("rome")
	var rs := CState.new_campaign("r", 3, [])
	CSea.update_blockades(rs)
	_check(not rs.has("marques") and CSea.marque_check(rs, 0, 1) != "" and not CSea.afloat(rs, 0)
		and (CData.ship_const("FLOTA_PARTS", []) as Array).is_empty() and not CStorm.on(rs) and not CCaptain.pack_on(),
		"Rome (R2): fleets and blockades on, no flota, letters, hurricanes or captains")
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var ns := CData.faction_index("new_spain")
	var tf := CData.faction_index("tierra_firme")
	var bret := CData.faction_index("brethren")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	_check(CSea.pirate(bret) and not CSea.pirate(eng) and CSea.haven(st, CData.region_index("port_de_paix")),
		"the Brethren are pirates; Port-de-Paix is a haven")
	# Blockade: an English squadron off Campeche (New Spain's).
	var cp := CData.region_index("campeche")
	var hb := CFleet.harbour(cp)
	var sta := -1
	for c in CGrid.disc(hb, 3):
		if CFleet.is_sea(c) and CGrid.cheb(c, hb) == 3:
			sta = c
			break
	var sb := st.duplicate(true)
	sb["fleets"] = [{"id": 950, "f": eng, "x": CGrid.cx(sta), "y": CGrid.cy(sta), "ships": [{"t": "frigate", "h": 100, "c": 100}],
		"carry": [], "moved": 0}]
	var ns0 := int(CRules.income(sb, ns)["total"])
	var en0 := int(CRules.income(sb, eng)["total"])
	CSea.update_blockades(sb)
	var ns1 := CRules.income(sb, ns)
	var en1 := CRules.income(sb, eng)
	_check(CSea.blockader(sb, cp) == eng and int(ns1["blockaded"]) > 0 and int(ns1["total"]) < ns0
		and int(en1["plunder"]) > 0 and int(en1["total"]) == en0 + int(en1["plunder"]),
		"a blockade of Campeche: New Spain -%d a turn, England +%d" % [int(ns1.get("blockaded", 0)), int(en1.get("plunder", 0))])
	var ev := false
	for e in sb["events"]:
		if str(e["k"]) == "blockade" and int(e["r"]) == cp:
			ev = true
	(sb["fleets"][0] as Dictionary)["x"] = CGrid.cx(sta) + 30
	CSea.update_blockades(sb)
	_check(ev and CSea.blockader(sb, cp) < 0, "the blockade is announced, and lifted when the fleet sails off")
	# The flota.
	var first := CSea.k("FLOTA_FIRST", 4)
	_check(CSea.next_flota(st) == first, "the first flota is due on turn %d" % first)
	var sf := st.duplicate(true)
	sf["turn"] = first - 1
	var sf2 := sf.duplicate(true)
	CSea.flota_spawn(sf)
	CSea.flota_spawn(sf2)
	var parts: Array = []
	for fl in sf["fleets"]:
		if CSea.is_flota(fl):
			parts.append(fl)
	_check(parts.size() == 2 and CSea.treasure(parts[0]) > 0 and CState.hash_text(sf) == CState.hash_text(sf2)
		and CSea.next_flota(sf) == first and CSea.next_flota({"turn": first}) == first + CSea.k("FLOTA_EVERY", 8),
		"the flota gathers at Veracruz and Portobelo (%d parts, %d gold), the same twice" % [parts.size(),
			CSea.treasure(parts[0]) + (CSea.treasure(parts[1]) if parts.size() > 1 else 0)])
	var mv: Array = []
	CSea.flota_moves(sf, mv)
	_check(mv.size() == 2 and (int(mv[0][1]) == CSea.meet_cell() or not CLanes.lanes_at(int(mv[0][1])).is_empty())
		and (int(mv[1][1]) == CSea.meet_cell() or not CLanes.lanes_at(int(mv[1][1])).is_empty()),
		"the flota sails for Havana (along its lane's cells)")
	var gold := CSea.treasure(parts[0])
	var tre0 := int(sf["factions"][ns]["treasury"])
	CFleet.place(parts[0], CSea.exit_cell())
	parts[0]["flota"] = 2
	_check(CFleet.apply_order(sf, ns, {"t": "fcancel", "fleet": int(parts[0]["id"])}) != "", "the flota takes no orders")
	CSea.flota_arrivals(sf)
	_check(int(sf["factions"][ns]["treasury"]) == tre0 + gold and CFleet.fleet(sf, int(parts[0]["id"])).is_empty(),
		"the flota arrives off the map: New Spain +%d" % gold)
	# A treasure galleon taken pays its captor.
	var sp := st.duplicate(true)
	var open := CFleet.dock(CData.region_index("havana")) + 4
	var tg := {"id": 960, "f": ns, "x": CGrid.cx(open), "y": CGrid.cy(open) - 6, "flota": 0, "wait": 0,
		"ships": [{"t": "galleon", "h": 20, "c": 20, "g": 900, "o": tf}], "carry": [], "moved": 0}
	var hunter := {"id": 961, "f": bret, "x": CGrid.cx(open), "y": CGrid.cy(open) - 7, "ships": [{"t": "brigantine", "h": 100, "c": 100},
		{"t": "brigantine", "h": 100, "c": 100}, {"t": "brigantine", "h": 100, "c": 100}], "carry": [], "moved": 0}
	sp["fleets"] = [tg, hunter]
	var b0 := int(sp["factions"][bret]["treasury"])
	CFleet.resolve(sp, [hunter], [tg], CFleet.cell(tg))
	var sbt := {}
	for e in sp["events"]:
		if str(e["k"]) == "sea_battle":
			sbt = e
	_check(int(sbt.get("won", 1)) == 1 or int(sp["factions"][bret]["treasury"]) == b0 + int(sbt.get("gold", 0)),
		"a sea battle with a treasure galleon: prize money %d, galleons taken %d" % [int(sbt.get("gold", 0)), int(sbt.get("treasure", 0))])
	# A sack: the Brethren storm Campeche.
	var sk := st.duplicate(true)
	var pa: Dictionary = CState.armies_of(sk, bret)[0]
	pa["r"] = cp
	CState.place(pa, CState.ring_cell(cp, 0))
	var b := CRules.start_battle(sk, cp, pa)
	var nst0 := int(sk["factions"][ns]["treasury"])
	var bst0 := int(sk["factions"][bret]["treasury"])
	var lv0 := 0
	for sl in sk["regions"][cp]["slots"]:
		lv0 += int(sl[1])
	_check(CSea.sacks(sk, cp, bret), "the pirates' policy sacks a port they storm (%d regions)" % CState.regions_of(sk, bret).size())
	CRules.apply_outcome(sk, int(b["id"]), {"winner": 0, "mode": "formula", "units": [], "garrison_pct": 0})
	var lv1 := 0
	for sl in sk["regions"][cp]["slots"]:
		lv1 += int(sl[1])
	var sev := {}
	for e in sk["events"]:
		if str(e["k"]) == "sack":
			sev = e
	_check(CState.owner(sk, cp) == ns and not sev.is_empty() and int(sk["factions"][bret]["treasury"]) == bst0 + int(sev["gold"])
		and int(sev["gold"]) > 0 and int(sk["factions"][ns]["treasury"]) < nst0 and lv1 < lv0 and CSea.infamy(sk, bret) > 0
		and CSea.spared(sk, bret, cp),
		"a sack of Campeche: %d gold, buildings %d -> %d levels, New Spain keeps it, infamy %d" % [int(sev.get("gold", 0)), lv0, lv1, CSea.infamy(sk, bret)])
	sk["factions"][bret]["sack_pol"] = 2
	_check(not CSea.sacks(sk, cp, bret) and CRules.apply_order(sk, eng, {"t": "sack_policy", "v": 1}) != "",
		"the hold policy takes the port; only pirates set a policy")
	# Afloat: no region, a ship -> alive; no ship -> gone.
	var sa := st.duplicate(true)
	for r in CState.regions_of(sa, bret):
		sa["regions"][r]["owner"] = ns
	CRules.check_eliminations(sa)
	_check(CState.alive(sa, bret) and CSea.afloat(sa, bret), "a pirate faction without a region but with ships lives")
	var keep: Array = []
	for fl in sa["fleets"]:
		if int(fl["f"]) != bret:
			keep.append(fl)
	sa["fleets"] = keep
	CRules.check_eliminations(sa)
	# (2026-11-12, version 10: a landless faction lives while it has armies in the field, which attrit; campaign_rules.md
	# "Rout losses, shattered armies, landless armies")
	_check(CState.alive(sa, bret) == not CState.armies_of(sa, bret).is_empty(), "... with no ship its land armies keep it alive (version 10)")
	var ka: Array = []
	for a in sa["armies"]:
		if int(a["f"]) != bret:
			ka.append(a)
	sa["armies"] = ka
	CRules.check_eliminations(sa)
	_check(not CState.alive(sa, bret), "... and is gone with its last ship and its last army")
	# A letter of marque: England (a player at war with New Spain) to the
	# Brethren (AI). (Format 10: France's starting letter is withdrawn first,
	# a pirate takes one letter at a time.)
	_check(CSea.has_marque(st, CData.faction_index("france"), bret), "the Brethren begin with France's letter (a starting treaty)")
	st.erase("marques")
	_check(CSea.marque_check(st, ns, bret) != "" and CSea.marque_check(st, eng, bret) == "" and CSea.marque_check(st, eng, ns) != "",
		"letters only between a nation and pirates; the Crown grants none")
	var orders: Array = [{"t": "propose", "to": bret, "what": "marque"}]
	var pv := CTurn.preview(st, eng, orders)
	_check((pv["errors"] as Array).is_empty(), "preview: a letter of marque proposal is valid")
	var sm := CTurn.resolve_turn(st, [CTurn.submission(st, eng, orders)])
	var mq := CSea.marque_of(sm, eng, bret)
	_check(not mq.is_empty() and CState.dip(sm, eng, bret) != CState.WAR and CSea.plunder_pct(sm, bret, ns) > 100,
		"the Brethren accept England's letter (until turn %d), at peace; plunder from New Spain at %d%%" % [int(mq[2]) if not mq.is_empty() else -1,
			CSea.plunder_pct(sm, bret, ns)])
	var js := CState.from_json(CState.to_json(sm))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(sm) and CSea.has_marque(js, bret, eng),
		"a West state with a letter round-trips JSON (%s)" % CState.hash_text(sm))
	var sl2 := sm.duplicate(true)
	sl2["turn"] = int(mq[2]) if not mq.is_empty() else 0
	CSea.marque_turn(sl2)
	var sw := sm.duplicate(true)
	CRules.declare_war(sw, eng, bret)
	CSea.marque_turn(sw)
	_check(not CSea.has_marque(sl2, eng, bret) and not CSea.has_marque(sw, eng, bret), "the letter lapses at its turn, and war breaks it")
	CData.use_pack("rome")



## Fleets join by sailing (fmove with tgt = a fleet of ours): within a cell
## the merge is immediate (fmerge); farther the voyage is stored with `join`
## and carries on from turn to turn (the target's cell refreshed) until it
## merges; a lost target drops it; another faction's fleet is refused; fcancel
## clears it; JSON round trip and the same state on two clients.
func _fleet_joins() -> void:
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	var open := -1
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) >= 3 and CGrid.cy(c) > 10 and CGrid.cx(c) > 60 and CGrid.cx(c) < 120:
			var ok := true
			for dx in range(-30, 31):
				var j := CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c))
				if j < 0 or not CFleet.is_sea(j):
					ok = false
					break
			if ok:
				open = c
				break
	_check(open >= 0, "joins: an open row of sea found")
	var fa := _fleet(900, eng, open, ["frigate"])
	var fb := _fleet(901, eng, CGrid.at(CGrid.cx(open) + 25, CGrid.cy(open)), ["sloop", "sloop"])
	var base := st.duplicate(true)
	base["fleets"] = [fa, fb]
	base["next_fleet"] = 902
	# Adjacent: fmerge (the tap) merges at once; ships and carry appended, source gone.
	var s0 := base.duplicate(true)
	CFleet.place(CFleet.fleet(s0, 900), CGrid.at(CGrid.cx(open) + 24, CGrid.cy(open)))
	(CFleet.fleet(s0, 900)["carry"] as Array).append({"id": 7777, "f": eng, "units": [], "r": 0})
	var wl := (CFleet.fleet(s0, 901)["ships"] as Array).size() + (CFleet.fleet(s0, 900)["ships"] as Array).size()
	_check(CFleet.apply_order(s0, eng, {"t": "fmerge", "fleet": 900, "into": 901}) == ""
		and CFleet.fleet(s0, 900).is_empty() and (CFleet.fleet(s0, 901)["ships"] as Array).size() == wl
		and (CFleet.fleet(s0, 901)["carry"] as Array).size() == 1,
		"joins: adjacent fmerge puts both fleets' ships in the target, the source gone")
	# Refusals.
	var other := -1
	for g in CData.FACTIONS.size():
		if g != eng and not CState.at_war(base, eng, g) and CState.alive(base, g):
			other = g
			break
	if other >= 0:
		var s1 := base.duplicate(true)
		(s1["fleets"] as Array).append(_fleet(950, other, CGrid.at(CGrid.cx(open) + 10, CGrid.cy(open)), ["sloop"]))
		_check(CFleet.apply_order(s1, eng, {"t": "fmove", "fleet": 900, "x": 0, "y": 0, "tgt": 950}) == "not our fleet",
			"joins: a fleet of a faction we are not at war with is refused (not our fleet)")
	_check(CFleet.apply_order(base.duplicate(true), eng, {"t": "fmove", "fleet": 900, "x": 0, "y": 0, "tgt": 900}) != ""
		and CFleet.apply_order(base.duplicate(true), eng, {"t": "fmove", "fleet": 900, "x": 0, "y": 0, "tgt": 12345}) != "",
		"joins: itself and a missing fleet are refused")
	var sf := base.duplicate(true)
	var fl_flota := _fleet(951, eng, CGrid.at(CGrid.cx(open) + 10, CGrid.cy(open)), ["galleon"])
	fl_flota["flota"] = 1
	(sf["fleets"] as Array).append(fl_flota)
	_check(CFleet.apply_order(sf, eng, {"t": "fmove", "fleet": 900, "x": 0, "y": 0, "tgt": 951}) != "", "joins: the flota is refused")
	# Sail to join, turn by turn.
	var orders: Array = [{"t": "fmove", "fleet": 900, "x": CGrid.cx(CFleet.cell(fb)), "y": CGrid.cy(CFleet.cell(fb)), "tgt": 901, "persist": 1}]
	var pv := CTurn.preview(base, eng, orders)
	_check((pv["errors"] as Array).is_empty(), "joins: the order previews valid %s" % str(pv["errors"]))
	var sub_a := CTurn.submission(base, eng, orders)
	var r1 := CTurn.resolve_turn(base, [sub_a])
	var r1b := CTurn.resolve_turn(base.duplicate(true), [CTurn.submission(base, eng, orders)])
	_check(CState.hash_text(r1) == CState.hash_text(r1b), "joins: two clients resolving the same submission agree (%s)" % CState.hash_text(r1))
	var a1 := CFleet.fleet(r1, 900)
	_check(not a1.is_empty() and int(a1.get("join", -1)) == 901 and a1.has("dest_x") and CFleet.voyage(a1)[1] == 901,
		"joins: turn 1 not adjacent, the voyage is stored with join %s" % str(a1.get("join", "-")))
	var js := CState.from_json(CState.to_json(r1))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(r1) and int(CFleet.fleet(js, 900).get("join", -1)) == 901,
		"joins: the stored join survives the JSON round trip")
	var g := r1
	var turns := 1
	while not CFleet.fleet(g, 900).is_empty() and turns < 8:
		g = CTurn.resolve_turn(g, [CTurn.submission(g, eng, [])])
		turns += 1
	var merged := CFleet.fleet(g, 901)
	_check(CFleet.fleet(g, 900).is_empty() and not merged.is_empty() and (merged["ships"] as Array).size() == 3
		and turns >= 2, "joins: it arrives and merges by turn %d (3 ships, the target's id survives)" % turns)
	# The target sails away: the follower keeps following with the refreshed destination.
	var base2 := base.duplicate(true)
	var fa2 := _fleet(900, eng, CGrid.at(CGrid.cx(open) + 25, CGrid.cy(open)), ["galleon"])
	var fb2 := _fleet(901, eng, open, ["sloop", "sloop"])
	base2["fleets"] = [fa2, fb2]
	var run_orders: Array = [{"t": "fmove", "fleet": 900, "x": CGrid.cx(open), "y": CGrid.cy(open), "tgt": 901, "persist": 1},
		{"t": "fmove", "fleet": 901, "x": CGrid.cx(open) - 30, "y": CGrid.cy(open), "persist": 1}]
	var r2 := CTurn.resolve_turn(base2, [CTurn.submission(base2, eng, run_orders)])
	var a2 := CFleet.fleet(r2, 900)
	var b2 := CFleet.fleet(r2, 901)
	_check(not a2.is_empty() and not b2.is_empty() and int(a2.get("join", -1)) == 901
		and int(a2["dest_x"]) == CGrid.cx(open), "joins: the target sailed away, the follower keeps its join (dest %d,%d)" % [int(a2.get("dest_x", -1)), int(a2.get("dest_y", -1))])
	# Turn 2: the target turns round and sails back east; the follower sails to where it was
	# (the destination refreshed to the target's cell at the start of the turn) and still follows.
	var r2b := CTurn.resolve_turn(r2, [CTurn.submission(r2, eng, [{"t": "fmove", "fleet": 901, "x": CGrid.cx(open) + 30,
		"y": CGrid.cy(open), "persist": 0}])])
	var a2b := CFleet.fleet(r2b, 900)
	var b2b := CFleet.fleet(r2b, 901)
	_check(not a2b.is_empty() and not b2b.is_empty() and int(a2b.get("join", -1)) == 901 and int(a2b["dest_x"]) == int(b2["x"])
		and CGrid.cheb(CFleet.cell(a2b), CFleet.cell(b2b)) > 1,
		"joins: next turn the follower still follows, its destination refreshed (dest %d,%d, the target was at %d,%d)" % [int(a2b.get("dest_x", -1)), int(a2b.get("dest_y", -1)), int(b2["x"]), int(b2["y"])])
	# Target lost: the join is dropped, the fleet stays.
	var r3 := r1.duplicate(true)
	(r3["fleets"] as Array).erase(CFleet.fleet(r3, 901))
	var r3b := CTurn.resolve_turn(r3, [CTurn.submission(r3, eng, [])])
	var a3 := CFleet.fleet(r3b, 900)
	_check(not a3.is_empty() and not a3.has("join") and not a3.has("dest_x"), "joins: the target lost, the join is dropped and the fleet stays")
	# fcancel clears it.
	var r4 := r1.duplicate(true)
	_check(CFleet.apply_order(r4, eng, {"t": "fcancel", "fleet": 900}) == "" and not CFleet.fleet(r4, 900).has("join")
		and not CFleet.fleet(r4, 900).has("dest_x"), "joins: fcancel clears the stored join")
	var r4b := CTurn.resolve_turn(r4, [CTurn.submission(r4, eng, [])])
	_check(not CFleet.fleet(r4b, 900).is_empty() and not CFleet.fleet(r4b, 900).has("join"), "joins: a cancelled join does not come back")
	CData.use_pack("rome")


static func _fleet(id: int, f: int, c: int, ships: Array) -> Dictionary:
	var out: Array = []
	for t in ships:
		out.append({"t": str(t), "h": 100, "c": 100})
	return {"id": id, "f": f, "x": CGrid.cx(c), "y": CGrid.cy(c), "ships": out, "carry": [], "moved": 0}


## A sea cell within 6 of cell c, at least `away` (Chebyshev) from it and
## farther than CFleet.PORT_CELLS from every harbour (open water), -1 none.
static func _open_near(c: int, away: int) -> int:
	for j in CGrid.disc(c, 6):
		if not CFleet.is_sea(j) or CGrid.cheb(j, c) < away:
			continue
		var ok := true
		for r in CData.region_count():
			if CFleet.harbour(r) >= 0 and CGrid.cheb(CFleet.harbour(r), j) <= CFleet.PORT_CELLS + 1:
				ok = false
		if ok:
			return j
	return -1


## N2b hurricanes (West only): storms form only for the season and the same
## twice; a storm's move is deterministic and stays in its cone (or swerves
## a point); ships at sea in its core suffer far more than ships in port;
## a port in its path pays; the flota waits out a storm at Havana; an AI
## fleet in a cone runs out of it; JSON round trip.
func _storms() -> void:
	CData.use_pack("rome")
	var rs := CState.new_campaign("r", 3, [])
	_check(not CStorm.on(rs) and not rs.has("storms") and not rs.has("captains") and not rs.has("wrecks"), "Rome: no hurricanes, captains or wrecks")
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var ns := CData.faction_index("new_spain")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	_check(CStorm.on(st) and CStorm.season(2) and not CStorm.season(3), "West: hurricanes, the season is the summer turn")
	# Formation: never for a winter turn; for a summer one the same twice.
	var sw := st.duplicate(true)
	sw["turn"] = 2
	CStorm.form(sw)
	var formed := 0
	var t1 := {}
	for t in [1, 3, 5, 7, 9, 11]:
		var a := st.duplicate(true)
		a["turn"] = t
		a["rng"] = (int(a["rng"]) + t * 7919) & 0xFFFFFFFF  # (a different draw each season)
		var b := a.duplicate(true)
		CStorm.form(a)
		CStorm.form(b)
		if CState.hash_text(a) != CState.hash_text(b):
			formed = -100
		formed += CStorm.storms(a).size()
		if t1.is_empty() and not CStorm.storms(a).is_empty():
			t1 = a
	_check(CStorm.storms(sw).is_empty() and formed > 0, "storms form only before a summer turn (%d in six seasons), the same twice" % formed)
	var box: Array = CData.ship_const("STORM_BOX", [])
	var s0: Dictionary = CStorm.storms(t1)[0] if not t1.is_empty() else {}
	_check(not s0.is_empty() and int(s0["px"]) / 100 >= int(box[0]) and int(s0["py"]) / 100 <= int(box[3]) and int(s0["h"]) in [12, 13],
		"a storm forms east of the Antilles heading west (%s)" % str(s0.get("nm", "")))
	# The track: deterministic, west-going, in its cone (or a point beyond).
	var a2 := t1.duplicate(true)
	var b2 := t1.duplicate(true)
	(CStorm.storms(a2)[0] as Dictionary)["life"] = 2  # (a real storm has one move, STORM_LIFE 1; give it two to see the move)
	(CStorm.storms(b2)[0] as Dictionary)["life"] = 2
	var old: Dictionary = (CStorm.storms(a2)[0] as Dictionary).duplicate(true)
	CStorm.strike_all(a2)
	CStorm.strike_all(b2)
	var moved: Dictionary = CStorm.storms(a2)[0] if not CStorm.storms(a2).is_empty() else {}
	var dh := posmod(int(moved.get("h", 0)) - int(old["h"]), 16)
	_check(CState.hash_text(a2) == CState.hash_text(b2) and not moved.is_empty() and int(moved["px"]) < int(old["px"])
		and dh in [0, 1, 2, 15] and (dh > 1 or CStorm.in_cone(old, CGrid.at(int(moved["px"]) / 100, int(moved["py"]) / 100))),
		"a storm's move is the same twice, westward, inside its cone or a point out (turned %d)" % dh)
	# Damage: twelve galleons at sea in the core against twelve in Havana.
	var hv := CData.region_index("havana")
	var dock := CFleet.dock(hv)
	var sea := _open_near(dock, 3)
	var sd := st.duplicate(true)
	var g12: Array = []
	for i in 12:
		g12.append("galleon")
	sd["fleets"] = [_fleet(970, ns, sea, g12), _fleet(971, ns, dock, g12)]
	var storm := {"id": 1, "px": CStorm.cpx(dock), "py": CStorm.cpy(dock), "h": 12, "v": 3000, "r": 6, "life": 2, "born": 0, "yr": 1650,
		"nm": "San Test", "tr": [], "lost": [], "ports": 0, "men": 0, "gold": 0}
	sd["storms"] = [storm]
	var tre0 := int(sd["factions"][ns]["treasury"])
	CStorm.strike(sd, storm, CStorm.cpx(dock), CStorm.cpy(dock), CStorm.cpx(sea), CStorm.cpy(sea))
	var hull := func(fl: Dictionary) -> int:
		var h := 0
		for sh in fl.get("ships", []):
			h += int(sh["h"])
		return h
	var at_sea: Dictionary = CFleet.fleet(sd, 970)
	var in_port: Dictionary = CFleet.fleet(sd, 971)
	var hs: int = hull.call(at_sea)
	var hp: int = hull.call(in_port)
	var ev := {}
	for e in sd["events"]:
		if str(e["k"]) == "storm_hit":
			ev = e
	_check(sea >= 0 and hs < hp and (at_sea.get("ships", []) as Array).size() <= (in_port["ships"] as Array).size(),
		"in the core twelve galleons at sea keep %d hull (%d ships), twelve in Havana %d (%d ships)" % [hs,
			(at_sea.get("ships", []) as Array).size(), hp, (in_port["ships"] as Array).size()])
	var hv_hit := false
	for pt in ev.get("ports", []):
		if int(pt[0]) == hv:
			hv_hit = true
	_check(hv_hit and int(sd["factions"][ns]["treasury"]) <= tre0, "Havana in its path pays (%d gold)" % (tre0 - int(sd["factions"][ns]["treasury"])))
	# The flota waits out a storm at Havana.
	var sf := st.duplicate(true)
	var ff := _fleet(980, ns, dock, ["galleon", "galleon"])
	ff["flota"] = 1
	ff["wait"] = 9
	(ff["ships"][0] as Dictionary)["g"] = 600
	sf["fleets"] = [ff]
	var calm := sf.duplicate(true)
	var near := storm.duplicate(true)
	near["px"] = CStorm.cpx(dock) + 1200
	near["py"] = CStorm.cpy(dock) + 400
	sf["storms"] = [near]
	var mv: Array = []
	CSea.flota_moves(sf, mv)
	var mv2: Array = []
	CSea.flota_moves(calm, mv2)
	var held := false
	for e in sf["events"]:
		if str(e["k"]) == "flota_held":
			held = true
	_check(mv.is_empty() and held and mv2.size() == 1, "the flota waits out a hurricane at Havana, and sails when it is calm")
	# An AI fleet in a cone runs out of it.
	var sa := st.duplicate(true)
	var ai := CData.faction_index("dutch")
	var open := _open_near(CFleet.dock(CData.region_index("santiago_de_cuba")), 5)
	sa["fleets"] = [_fleet(990, ai, open, ["frigate", "sloop"])]
	var cone := storm.duplicate(true)
	cone["px"] = CStorm.cpx(open) + 1500
	cone["py"] = CStorm.cpy(open)
	sa["storms"] = [cone]
	var mvs: Array = []
	var fm: Array = []
	CAIFleet.act(sa, ai, mvs, fm)
	var to := int(fm[0][1]) if not fm.is_empty() else -1
	_check(CStorm.danger(sa, open) and to >= 0 and not CStorm.danger(sa, to), "an AI fleet in a storm's cone runs for clear water or port")
	var js := CState.from_json(CState.to_json(sd))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(sd), "a West state with a storm round-trips JSON")
	CData.use_pack("rome")


## N2b notorious captains: the Brethren's start fleets sail under named
## captains; fame grows with a won fight and its prizes; a captain whose
## fleet is destroyed meets his fate (a bounty for a famous one) and a new
## one rises; the more famous commands a merged fleet; fear adds power.
func _captains() -> void:
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var bret := CData.faction_index("brethren")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	var bf := CFleet.fleets_of(st, bret)
	var names := {}
	for fl in bf:
		var c := CCaptain.of_fleet(st, int(fl["id"]))
		if not c.is_empty():
			names[str(c["nm"])] = 1
	_check(bf.size() >= 2 and names.size() == bf.size(), "the Brethren's %d start fleets have %d named captains (%s)" % [bf.size(), names.size(), ", ".join(names.keys())])
	# Fame: a pirate squadron beats a battered English sloop and takes it.
	var open := _open_near(CFleet.dock(CData.region_index("port_royal")), 5)
	var sb := st.duplicate(true)
	var pf := _fleet(int(bf[0]["id"]), bret, open, ["brigantine", "brigantine", "brigantine", "brigantine"])
	var prey := _fleet(800, eng, open + 1, ["sloop", "sloop"])
	for sh in prey["ships"]:
		sh["h"] = 30
	sb["fleets"] = [pf, prey]
	var cap: Dictionary = CCaptain.of_fleet(sb, int(pf["id"]))
	CFleet.resolve(sb, [pf], [prey], open)
	_check(not cap.is_empty() and int(cap["fame"]) > 0, "%s wins a sea fight: fame %d (%d prizes)" % [str(cap.get("nm", "")), int(cap.get("fame", 0)), int(cap.get("pz", 0))])
	# Death and succession: a famous captain's sloop is caught by a squadron.
	var sd := st.duplicate(true)
	var doomed := _fleet(int(bf[0]["id"]), bret, open, ["sloop"])
	(doomed["ships"][0] as Dictionary)["h"] = 5
	var navy := _fleet(801, eng, open + 1, ["ship_of_the_line", "ship_of_the_line", "frigate"])
	var others: Array = [doomed, navy]
	for fl in CFleet.fleets(sd):
		if int(fl["f"]) == bret and int(fl["id"]) != int(doomed["id"]):
			others.append(fl)
	others.sort_custom(func(x, y): return int(x["id"]) < int(y["id"]))
	sd["fleets"] = others
	var dc: Dictionary = CCaptain.of_fleet(sd, int(doomed["id"]))
	dc["fame"] = 60
	var nm := str(dc["nm"])
	var tre0 := int(sd["factions"][eng]["treasury"])
	CFleet.resolve(sd, [navy], [doomed], open)
	var fate := {}
	for e in sd["events"]:
		if str(e["k"]) == "captain_fate":
			fate = e
	var still := false
	for c in CCaptain.all(sd):
		if str(c["nm"]) == nm:
			still = int(c["fl"]) < 0
	var how := str(fate.get("how", ""))
	_check(CFleet.fleet(sd, int(doomed["id"])).is_empty() and not fate.is_empty()
		and (how in ["killed", "hanged"]) == (int(sd["factions"][eng]["treasury"]) == tre0 + int(fate.get("bounty", -1)))
		and (how in ["escaped", "ransomed"]) == still,
		"his fleet destroyed, %s was %s (bounty %d)" % [nm, how, int(fate.get("bounty", 0))])
	var fresh := _fleet(int(sd["next_fleet"]), bret, CFleet.dock(CData.region_index("port_de_paix")), ["sloop"])
	sd["next_fleet"] = int(fresh["id"]) + 1
	(sd["fleets"] as Array).append(fresh)
	for i in 30:
		if CCaptain.of_fleet(sd, int(fresh["id"])).is_empty():
			CCaptain.rise(sd)
	var nc := CCaptain.of_fleet(sd, int(fresh["id"]))
	var uniq := {}
	for c in CCaptain.all(sd):
		uniq[str(c["nm"])] = 1
	_check(not nc.is_empty() and uniq.size() == CCaptain.all(sd).size(), "a new fleet finds a captain: %s" % str(nc.get("nm", "")))
	# Merge: the more famous commands.
	var sm := st.duplicate(true)
	var f1: Dictionary = CFleet.fleets_of(sm, bret)[0]
	var f2: Dictionary = CFleet.fleets_of(sm, bret)[1]
	CFleet.place(f2, CFleet.cell(f1))
	var c1 := CCaptain.of_fleet(sm, int(f1["id"]))
	var c2 := CCaptain.of_fleet(sm, int(f2["id"]))
	c1["fame"] = 10
	c2["fame"] = 30
	_check(CFleet.apply_order(sm, bret, {"t": "fmerge", "fleet": int(f2["id"]), "into": int(f1["id"])}) == ""
		and int(c2["fl"]) == int(f1["id"]) and int(c1["fl"]) == -1, "merged fleets: the more famous captain commands, the other goes ashore")
	var p0 := CFleet._side_power(sm, [f1], false)
	c2["fame"] = 80
	_check(CFleet._side_power(sm, [f1], false) > p0, "a Legend's fleet counts more in a sea fight (fear)")
	var js := CState.from_json(CState.to_json(sd))
	_check(not js.is_empty() and CState.hash_text(js) == CState.hash_text(sd), "a West state with captains round-trips JSON")
	CData.use_pack("rome")


## N2b named treasure galleons: every flota galleon has a name (none
## twice), one capitana carries the big chest; infamous pirates bring
## escorts; taking a named one is a headline; a sunk one leaves a wreck.
func _galleons() -> void:
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var bret := CData.faction_index("brethren")
	var ns := CData.faction_index("new_spain")
	var st := CState.new_campaign("w", 11, [eng], {}, [], "west")
	var sf := st.duplicate(true)
	sf["turn"] = CSea.k("FLOTA_FIRST", 4) - 1
	CSea.flota_spawn(sf)
	var names := {}
	var n := 0
	var caps := 0
	var big := 0
	for fl in sf["fleets"]:
		if not CSea.is_flota(fl):
			continue
		for sh in fl["ships"]:
			if str(sh["t"]) == "galleon":
				n += 1
				names[str(sh.get("nm", ""))] = 1
				if int(sh.get("cap", 0)) != 0:
					caps += 1
					big = int(sh["g"])
	_check(n >= 2 and names.size() == n and not names.has("") and caps == 1 and big == CSea.k("FLOTA_CAPITANA_GOLD", 0),
		"the flota's %d galleons are named (%s), one capitana with %d" % [n, ", ".join(names.keys()), big])
	var se := st.duplicate(true)
	se["turn"] = CSea.k("FLOTA_FIRST", 4) - 1
	se["factions"][bret]["infamy"] = 70
	CSea.flota_spawn(se)
	var frig := 0
	for fl in se["fleets"]:
		if CSea.is_flota(fl):
			for sh in fl["ships"]:
				if str(sh["t"]) == "frigate":
					frig += 1
	_check(frig == 4, "infamous pirates (70): the Crown sends two escort frigates with each part (%d)" % frig)
	var sp := sf.duplicate(true)
	var gal := {}
	for fl in sp["fleets"]:
		if CSea.is_flota(fl):
			for sh in fl["ships"]:
				if int(sh.get("cap", 0)) != 0:
					gal = sh
	CSea.prize_money(sp, bret, ns, [gal], CFleet.dock(CData.region_index("havana")), "\"Test\" Tom")
	var head := {}
	for e in sp["events"]:
		if str(e["k"]) == "galleon_taken":
			head = e
	_check(str(head.get("nm", "")) == str(gal.get("nm", "?")) and int(head.get("cap", 0)) == 1 and str(head.get("capt", "")) == "\"Test\" Tom",
		"taking the capitana is a headline: the %s" % str(head.get("nm", "")))
	CSea.wreck(sp, gal, CFleet.dock(CData.region_index("havana")), "storm", -1)
	var wr: Array = sp.get("wrecks", [])
	_check(wr.size() == 1 and int(wr[0][3]) == int(gal["g"]) and str(wr[0][4]) == str(gal["nm"]), "a sunk treasure galleon leaves a wreck with her name")
	CData.use_pack("rome")


## Native siege (docs/design/campaign_rules.md "Native siege (as built)"): the torch raiders' row after every
## earlier West row (the shaman's index + 1, the last row), West pack, sprite set 45, the batter and grenade
## abilities; in the Miskito's siege line only, a War lodge 2 (and nothing less raises it); no Rome row moved.
func _native_siege() -> void:
	CData.use_pack("west")
	var t := UT.index_of("torch_raiders")
	_check(t == UT.index_of("shaman") + 1 and t == UT.TYPES.size() - 1 - UT.WEST_TIERS2.size() - UT.SHIP_ROWS.size() and UT.pack_of(t) == "west" and UT.stat(t, "sprite_set") == 45
		and UT.line_of(t) == "siege" and UT.size_of(t) == 60 and UT.stat(t, "armour") == 0 and UT.stat(t, "m_ammo") == 2
		and UT.stat(t, "m_obj") == 120 and UT.stat(t, "m_ak") == UT.ammo_index("fire_pots")
		and UT.stat(t, "attack") < UT.stat(UT.index_of("native_warriors"), "attack") and UT.stat(t, "walk") == UT.stat(UT.index_of("native_warriors"), "walk"),
		"native siege: the torch raiders' row is the last, West, set 45; 60 men, no armour, warriors' pace, melee below theirs, two fire pots, m_obj 120")
	var ok_who := true
	for f in CData.FACTIONS.size():
		var has := false
		for line in CData.roster(f):
			has = has or (CData.roster(f)[line] as Array).has("torch_raiders")
		ok_who = ok_who and has == (str(CData.FACTIONS[f]["key"]) == "miskito")
	_check(ok_who and CData.UNIT_NEEDS.get("torch_raiders", []) == [[CData.BARRACKS, 2]], "native siege: the Miskito's only, a War lodge 2")
	_check(UT.ROME_N == UT.index_of("musketeers"), "native siege: Rome's rows keep their count (the West's first row is still the musketeers)")
	CData.use_pack("rome")

