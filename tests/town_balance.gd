extends SceneTree
## Equal-force sieges on the shared town plan (docs/DESIGN.md "The town plan (shared)", phase C): the same
## armies, seeds and city dictionary fought on the generated map (--old) and on the overworld town's plan
## (CTown.battle_plan put in the city as "tp"), so the walls rows can be compared map for map.
##   godot --headless --script res://tests/town_balance.gd -- --set=west_town|west_city|polis|castrum
##       [--walls=0,1,2] [--seeds=16] [--seed0=0] [--old]
##   godot --headless --script res://tests/town_balance.gd -- --town=west:havana[:level] | rome:zeugitana [...]
## --town: any campaign town on its own plan (balance pass on plan maps, 2026-10-20). West: the region's terrain,
## culture and coast (city seed from the key), the West sets' armies; level the campaign's start level, at
## least 1, unless given. Rome: Scenarios.fair_siege with the region's culture plan and its plan at level 2.
## West sets (walls 0-2, both sides the West attack list WEST_ATT, AI against AI, Average; walls 1-2 the
## attackers bring three ladder sets and a ram, a two-turn siege): west_town = Scenarios.west_town(12, 1, ...)
## on Cartagena's plan at level 1, west_city = west_town(13, 2, ...) on Havana's plan at level 2. Rome sets
## (walls 1-3, Scenarios.fair_siege, the full kit of a three-turn siege): polis on Athens' plan, castrum on
## Rome's (Latium's). Prints per wall level the attacker's wins, draws, minutes to decide, the men killed.
## --att=itza|miskito (West --town only; native siege, 2026-10-29): the attackers are that native army
## (NATIVE_ATT, about the West set's price) with its siege kit, scaling poles (2 sets) at walls 1+ and no
## ladders or ram; the defenders the West set as before. On a tree without the torch raiders' row (before
## the native siege) the Miskito's torch raiders are warriors and the poles are not placed: they storm bare.
## --kit=full|arrival|none and --att-x=N (West only; 2026-11-14, the walls measure): the plan's kit; no siege kit but
## the army's own guns; no kit and no guns; every attacking unit N times. The JSON line adds fort_held, kit, att_x.
## --skill=0|1|2 (both sides' "ai_skill"; absent: Average, the key not set) and --att-shold=<ticks> (the attackers'
## side of "ai_shold": the storm's shooters' allowance of halted ticks on an attack-move, docs/AI.md 96; absent: the
## key not set, the profile's knob). The JSON line adds skill and att_shold (-1 when not given), the attackers' kills
## and losses by unit key (kills_att, lost_att, as tests/unit_probe.gd), those of their missile units summed
## (kills_att_mis, lost_att_mis) and the attack-move counters adv_used, adv_halts.
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTown := preload("res://campaign/ctown.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const UT := preload("res://sim/unit_types.gd")

## The native attackers (--att): about the West set's 5,040 (Itza 4,900; Miskito 4,860, before 4,820).
const NATIVE_ATT := {
	"itza": [["holcan", 60], ["native_warriors", 100], ["native_bowmen", 80], ["native_warriors", 100], ["atlatl", 60],
		["native_warriors", 100], ["native_bowmen", 80], ["holcan", 60], ["native_warriors", 100], ["native_bowmen", 80],
		["w_slingers", 70], ["native_warriors", 100], ["native_bowmen", 80], ["atlatl", 60], ["w_slingers", 70]],
	"miskito": [["torch_raiders", 60], ["native_warriors", 100], ["native_bowmen", 80], ["native_warriors", 100],
		["musketeers", 100], ["native_bowmen", 80], ["torch_raiders", 60], ["native_warriors", 100], ["canoe_raiders", 60],
		["native_bowmen", 80], ["maroons", 60], ["native_warriors", 100], ["native_bowmen", 80]],
}
var att_key := ""
var kit_mode := "full"  # --kit=full|arrival|none (West sets and towns): the plan's kit (ladders and a ram; a native army's poles); no siege kit but the army's own guns (a storm on arrival); no kit and no guns
var att_x := 1          # --att-x=N: every attacking unit N times (2: the 2 : 1 the campaign AI storms at)
var skill := -1         # --skill=0|1|2: both sides' "ai_skill" (-1: not set)
var att_shold := -1     # --att-shold=<ticks>: the attackers' "ai_shold" (-1: not set)


func _initialize() -> void:
	var set_name := "west_town"
	var walls_l: Array = []
	var seeds := 16
	var seed0 := 0
	var old := false
	var town := ""
	var json_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--town="):
			town = a.get_slice("=", 1)
			set_name = "town:" + town

		if a.begins_with("--set="):
			set_name = a.get_slice("=", 1)
		elif a.begins_with("--walls="):
			for w in a.get_slice("=", 1).split(","):
				walls_l.append(int(w))
		elif a.begins_with("--seeds="):
			seeds = int(a.get_slice("=", 1))
		elif a.begins_with("--seed0="):
			seed0 = int(a.get_slice("=", 1))
		elif a == "--old":
			old = true
		elif a.begins_with("--att="):
			att_key = a.get_slice("=", 1)
		elif a.begins_with("--kit="):
			kit_mode = a.get_slice("=", 1)
		elif a.begins_with("--att-x="):
			att_x = int(a.get_slice("=", 1))
		elif a.begins_with("--skill="):
			skill = int(a.get_slice("=", 1))
		elif a.begins_with("--att-shold="):
			att_shold = int(a.get_slice("=", 1))
		elif a.begins_with("--json="):
			json_path = a.substr(7)  # one JSON line a battle (tools/balance), default off
	var west := set_name.begins_with("west") or town.begins_with("west")
	if walls_l.is_empty():
		walls_l = [0, 1, 2] if west else [1, 2, 3]
	var jf: FileAccess = FileAccess.open(json_path, FileAccess.WRITE) if json_path != "" else null
	for walls in walls_l:
		var aw := 0
		var dr := 0
		var t_sum := 0.0
		var k_att := 0
		var k_def := 0
		var builds := 0
		for s in range(seed0, seed0 + seeds):
			var sc := _scenario(set_name, int(walls), s, old)
			if skill >= 0:
				sc["ai_skill"] = [skill, skill]
			if att_shold >= 0:
				sc["ai_shold"] = [att_shold, -1]
			var sim := BattleSim.new()
			sim.setup(sc, 53000 + s * 197)
			if int((sim.map_info.get("city", {}) as Dictionary).get("tp", 0)) == 1:
				builds += 1
			var gate_tick := -1
			var breach_tick := -1
			while sim.tick < sim.time_limit + 10 and sim.winner < 0:
				sim.step()
				if gate_tick < 0 and sim.stat_gate_broken > 0:
					gate_tick = sim.tick
				if breach_tick < 0 and sim.stat_breaches > 0:
					breach_tick = sim.tick
			var dt: float = (sim.decided_tick if sim.decided_tick >= 0 else sim.tick) / 600.0
			if sim.winner == 0:
				aw += 1
			elif sim.winner == 2 or sim.winner < 0:
				dr += 1
			t_sum += dt
			var res := sim.result()
			k_att += int(res["sides"][0]["killed"])
			k_def += int(res["sides"][1]["killed"])
			if jf != null:
				var ka := {}
				var la := {}
				var kmis := 0
				var lmis := 0
				for r in res["units"]:
					if int(r["side"]) != 0 or r.has("reserve"):
						continue
					var key := str(UT.TYPES[int(r["type"])]["key"])
					ka[key] = int(ka.get(key, 0)) + int(r["kills"])
					la[key] = int(la.get(key, 0)) + int(r["killed"])
					if UT.cls(int(r["type"])) == UT.CLS_MISSILE:
						kmis += int(r["kills"])
						lmis += int(r["killed"])
				jf.store_line(JSON.stringify({"probe": "town_balance", "set": set_name, "walls": int(walls), "seed": s,
					"winner": sim.winner, "ticks": sim.decided_tick if sim.decided_tick >= 0 else sim.tick,
					"killed_att": int(res["sides"][0]["killed"]), "killed_def": int(res["sides"][1]["killed"]),
					"started_att": int(res["sides"][0]["started"]), "started_def": int(res["sides"][1]["started"]),
					"remaining_att": int(res["sides"][0]["remaining"]), "remaining_def": int(res["sides"][1]["remaining"]),
					"gate_tick": gate_tick, "gates_broken": sim.stat_gate_broken,
					"breach_tick": breach_tick, "breaches": sim.stat_breaches, "towers_fallen": sim.stat_tw_fallen, "tower_shots": sim.stat_tw_shots, "wall_shots": sim.stat_wall_shots, "burnt": sim.stat_bld_burnt,
					"wall_dmg": sim.stat_wall_dmg, "fort_held": int((res.get("fort", {}) as Dictionary).get("held", 0)),
					"kit": kit_mode, "att_x": att_x, "skill": skill, "att_shold": att_shold, "kills_att": ka, "lost_att": la,
					"kills_att_mis": kmis, "lost_att_mis": lmis, "adv_used": sim.adv_used, "adv_halts": sim.stat_adv_halt}))
		print("TOWNBAL %s %s walls %d: attacker %d / %d (%d %%), draws %d, %.1f min, killed att %.0f def %.0f (plan maps %d)" % [
			set_name, "old" if old else "plan", walls, aw, seeds, aw * 100 / maxi(seeds, 1), dr, t_sum / maxi(seeds, 1),
			float(k_att) / maxi(seeds, 1), float(k_def) / maxi(seeds, 1), builds])
	if jf != null:
		jf.close()
	quit(0)


## The campaign town's plan at this level and walls (CTown.battle_plan).
func _tp(pack: String, key: String, level: int, walls: int) -> Dictionary:
	CData.use_pack(pack)
	var st := CState.new_campaign("bal", 5, [], {}, [], pack)
	var r := CData.region_index(key)
	st["regions"][r]["level"] = level
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, walls])
	return CTown.battle_plan(st, r)


func _scenario(set_name: String, walls: int, s: int, old: bool) -> Dictionary:
	if set_name.begins_with("town:"):
		return _town_scenario(set_name.substr(5), walls, s, old)
	if set_name.begins_with("west"):
		var city_l := set_name == "west_city"
		var level := 2 if city_l else 1
		var att: Array = []
		for e in Scenarios.WEST_ATT:
			att.append([UT.index_of(str(e[0])), int(e[1])])
		var dfn: Array = att.duplicate(true)
		var kind := Terrain.K_HILL if city_l else Terrain.K_ROLLING
		var ground := MapGen.PAL_DRY if city_l else MapGen.PAL_GREEN
		var cseed := 13 if city_l else 12
		var terr := {"kind": kind, "seed": cseed * 7 + 3, "forest": MapGen.PALETTE_FOREST[ground] + 20, "ground": ground}
		var city := {"seed": cseed, "level": level, "walls": walls, "bld": [1, 2, 4], "plan": MapGen.CUL_LATIN, "coast": 1,
			"founder": MapGen.CUL_LATIN, "west": 1}
		if not old:
			city["tp"] = _tp("west", "havana" if city_l else "cartagena", level, walls)
		var eq := {"ladders": 3, "ram": 1} if walls > 0 else {}
		if kit_mode != "full":
			eq = {}
		return Scenarios.settlement(city, terr, _att_mod(att), dfn, 1, [0, 1], eq)["scenario"]
	# Rome: fair_siege's city with the plan of a town of its culture.
	var plan := MapGen.PLAN_POLIS if set_name == "polis" else MapGen.PLAN_CASTRUM
	var eq2 := {"ladders": 3, "ram": 1, "mantlets": 4, "towers": 1 if walls >= 2 else 0,
		"extra": _rome_extra(walls)}
	if old:
		return Scenarios.fair_siege(700 + s * 41, walls, plan, eq2)
	return Scenarios.fair_siege(700 + s * 41, walls, plan, eq2, _tp("rome", "attica" if plan == MapGen.PLAN_POLIS else "latium", 2, walls))


## The Rome siege army's extra units: the scorpions, and (2026-11-07, docs/AI.md 75: the campaign AI brings
## SIEGE_GUNS batteries against walls 2-3) stone batteries to 2 in all at walls 1 and 3 at walls 2-3
## (SIEGE_ARMY has one); --old-guns: the scorpions only, as before.
func _rome_extra(walls: int) -> Array:
	var ex: Array = [[UT.index_of("scorpions"), 12]]
	if "--old-guns" in OS.get_cmdline_user_args():
		return ex
	for k in (2 if walls >= 2 else 1):
		ex.append([UT.STONE, 18])
	return ex


## A campaign town on its own plan (--town=pack:key[:level]).
func _town_scenario(spec: String, walls: int, s: int, old: bool) -> Dictionary:
	var parts := spec.split(":")
	var pack := parts[0]
	var key := parts[1]
	CData.use_pack(pack)
	var r := CData.region_index(key)
	var cul := CData.region_culture(r)
	if pack == "rome":
		var eq2 := {"ladders": 3, "ram": 1, "mantlets": 4, "towers": 1 if walls >= 2 else 0,
			"extra": _rome_extra(walls)}
		var tp_r: Dictionary = {} if old else _tp("rome", key, 2, walls)
		return Scenarios.fair_siege(700 + s * 41, walls, cul, eq2, tp_r)
	var st0 := CState.new_campaign("bal", 5, [], {}, [], pack)
	var level := maxi(1, int(st0["regions"][r]["level"]))
	if parts.size() > 2:
		level = int(parts[2])
	var rd: Dictionary = CData.REGIONS[r]
	var cseed := 0
	for ch in key.to_utf8_buffer():
		cseed = (cseed * 31 + int(ch)) % 100000
	var att: Array = []
	for e in Scenarios.WEST_ATT:
		att.append([UT.index_of(str(e[0])), int(e[1])])
	var dfn: Array = att.duplicate(true)
	if att_key != "":
		att = []
		for e in NATIVE_ATT[att_key]:
			var ty := UT.index_of(str(e[0]))
			if ty < 0:
				att.append([UT.index_of("native_warriors"), 100])  # (no torch raiders' row: warriors)
			else:
				att.append([ty, int(e[1])])
	var terr := {"kind": int(rd["terrain"]), "seed": cseed * 7 + 3, "forest": int(rd["forest"]), "ground": int(rd["ground"])}
	var city := {"seed": cseed, "level": level, "walls": walls, "bld": [1, 2, 4], "plan": cul,
		"coast": 1 if CData.is_port(r) else 0, "founder": cul, "west": 1}
	if not old:
		city["tp"] = _tp("west", key, level, walls)
	var eq := {"ladders": 3, "ram": 1} if walls > 0 else {}
	if att_key != "":
		eq = {"poles": 2} if walls > 0 else {}
	if kit_mode != "full":
		eq = {}
	return Scenarios.settlement(city, terr, _att_mod(att), dfn, 1, [0, 1], eq)["scenario"]


## The attackers for --kit / --att-x (West): no artillery at --kit=none; each unit att_x times.
func _att_mod(att: Array) -> Array:
	var out: Array = []
	for e in att:
		if kit_mode == "none" and UT.cls(int(e[0])) == UT.CLS_ART:
			continue
		for k in att_x:
			out.append(e.duplicate())
	return out
