extends SceneTree
## Unit match-up probe (tools/balance README "unit_probe"): any unit list against any unit list, AI against AI
## through the normal battle AI, over seeds; per battle: winner, length, men at start and end, losses and kills by
## unit type, and for units that throw a bursting missile (grenades: m_kind 2) the throws, the ones left, the runs
## where a unit ran dry and the enemy men its blasts killed.
##   godot --headless --script res://tests/unit_probe.gd -- --att=grenadiers:2,musketeers:1 --def=musketeers:3
##       [--gold=N --att-mix=musketeers:1,w_pikemen:1 --def-mix=...] [--scene=open|palisade|building|siege1]
##       [--att-charge (open: side 0 is not AI: each unit runs at the nearest enemy unit, a player's charge)]
##       [--att-advance (open: side 0 is not AI: its line as it stands is ordered to march, at the walk, onto the middle
##        of the enemy's, facing that way; a player's advance: skirmishers fall back from the enemy on their way)]
##       [--att-amove (open: as --att-advance, the march given as an attack-move, ORDER_ADVANCE)]
##       [--att-adv=0|1 --def-adv=0|1 (the scenario's "ai_adv" for side 0 / side 1: the AI's missile screen on an
##        attack-move, docs/AI.md 95; absent: the profile's knob)] [--skill=0|1|2 (both sides' "ai_skill"; absent: Average)]
##       [--gap=180 (open: metres between the two front lines)] [--weather=rain,summer] [--seeds=A..B | --seeds=N] [--seed0=S] [--json=PATH] [--list]
## key:count = that many UNITS of the row at its normal size (the row's men); `--gold=N` with `--att-mix` /
## `--def-mix` (key:weight, in units) buys units for N gold in the mix's proportions (a side given --att and no
## --gold keeps its list). A side with --gold and no mix is bought from its --att keys as the mix.
## Scenes (side 0 attacks, side 1 defends; all reuse sim/scenarios.gd builders):
##   open      a flat field, both armies in their campaign layout (Scenarios.army_layout), 180 m apart.
##   palisade  a ring town with a timber palisade and gates (walls 1, level 1; siege_test's city seed 11), Scenarios.settlement
##             places both lists; the attackers bring three ladder sets and a ram,
##             and the AI assaults only with foot to carry them: `--support=` (default w_pikemen:2,rodeleros:2; `none`) units are ADDED to the --att list
##             in this scene (same in every arm; the per-type rows separate them); `--equip=ladders:3,ram:1` is the siege kit. Rome's ring, level 1, seed 11.
##   building  tests/bld_probe.gd's house (west_town 12): ONE defender unit (the first --def key, at most 40 men,
##             count ignored) occupies it; the attackers (--att units) start in a row 130 m off the door; no other defenders.
##   siege1    tests/town_balance.gd west_town at walls 1 (Cartagena's plan, WEST_DEF unless --def; attackers three
##             ladder sets and a ram): the attackers are WEST_ATT with its two musketeer units dropped plus the
##             --att list in their place (default musketeers:3, the standard army's three musket units).
##   camp      the open field with the defenders fortified (scenario "fortified": 1, their camp round their layout);
##             per battle also the camp's gates broken, sections burnt, the first breach (s), and at the end the
##             attackers' men ready (not routing) and how many of them stand inside the camp's box (the stalemate check).
##   --pack=west|rome (the campaign data pack; default west).
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTown := preload("res://campaign/ctown.gd")
const M := 1024
const SETTLE := 400

var scene := "open"
var weather := ""
var gap := 180
var support := "w_pikemen:2,rodeleros:2"
var equip_s := "ladders:3,ram:1"
var att_charge := false
var pack_key := "west"
var camp_trace := 0
var att_advance := false
var att_amove := false
var att_adv := -1
var def_adv := -1
var skill := -1
var _b_idx := -1


func _initialize() -> void:
	var att_s := ""
	var def_s := ""
	var att_mix := ""
	var def_mix := ""
	var gold := 0
	var att_gold := -1
	var def_gold := -1
	var s0 := 0
	var s1 := 7
	var json_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--att="):
			att_s = a.get_slice("=", 1)
		elif a.begins_with("--def="):
			def_s = a.get_slice("=", 1)
		elif a.begins_with("--att-mix="):
			att_mix = a.get_slice("=", 1)
		elif a.begins_with("--def-mix="):
			def_mix = a.get_slice("=", 1)
		elif a.begins_with("--gold="):
			gold = int(a.get_slice("=", 1))
		elif a.begins_with("--att-gold="):
			att_gold = int(a.get_slice("=", 1))
		elif a.begins_with("--def-gold="):
			def_gold = int(a.get_slice("=", 1))
		elif a.begins_with("--scene="):
			scene = a.get_slice("=", 1)
		elif a.begins_with("--support="):
			support = a.get_slice("=", 1)
		elif a.begins_with("--equip="):
			equip_s = a.get_slice("=", 1)
		elif a == "--att-charge":
			att_charge = true
		elif a.begins_with("--pack="):
			pack_key = a.get_slice("=", 1)
		elif a.begins_with("--camp-trace="):
			camp_trace = int(a.get_slice("=", 1))
		elif a == "--att-advance":
			att_advance = true
		elif a == "--att-amove":
			att_advance = true
			att_amove = true
		elif a.begins_with("--att-adv="):
			att_adv = int(a.get_slice("=", 1))
		elif a.begins_with("--def-adv="):
			def_adv = int(a.get_slice("=", 1))
		elif a.begins_with("--skill="):
			skill = int(a.get_slice("=", 1))
		elif a.begins_with("--gap="):
			gap = int(a.get_slice("=", 1))
		elif a.begins_with("--weather="):
			weather = a.get_slice("=", 1)
		elif a.begins_with("--seeds="):
			var v := a.get_slice("=", 1)
			if ".." in v:
				s0 = int(v.get_slice("..", 0))
				s1 = int(v.get_slice("..", 1))
			else:
				s1 = s0 + int(v) - 1
		elif a.begins_with("--seed0="):
			var n := s1 - s0
			s0 = int(a.get_slice("=", 1))
			s1 = s0 + n
		elif a.begins_with("--json="):
			json_path = a.substr(7)
		elif a == "--list":
			_list()
			quit(0)
			return
	CData.use_pack(pack_key)
	var att := _army(att_s, att_mix, att_gold if att_gold >= 0 else gold)
	var dfn := _army(def_s, def_mix, def_gold if def_gold >= 0 else gold)
	if scene == "siege1" and att_s == "":
		att = _expand([["musketeers", 3]])
	var jf: FileAccess = FileAccess.open(json_path, FileAccess.WRITE) if json_path != "" else null
	var aw := 0
	var dw := 0
	var dr := 0
	for s in range(s0, s1 + 1):
		var r := _run(att, dfn, s)
		r["probe"] = "unit_probe"
		r["scene"] = scene
		r["att"] = att_s if att_s != "" else att_mix
		r["def"] = def_s if def_s != "" else def_mix
		r["gold"] = gold
		r["weather"] = weather
		r["charge"] = 1 if att_charge else (3 if att_amove else (2 if att_advance else 0))
		r["seed"] = s
		if att_adv >= 0 or def_adv >= 0:
			r["adv"] = [att_adv, def_adv]
		if skill >= 0:
			r["skill"] = skill
		if r["winner"] == 0:
			aw += 1
		elif r["winner"] == 1:
			dw += 1
		else:
			dr += 1
		print("UNITPROBE %s seed %d: winner %d, %.1f s, att %d -> %d, def %d -> %d, thrown %d/%d, blast kills %d/%d" % [
			scene, s, r["winner"], r["ticks"] / 10.0, r["men0"][0], r["men1"][0], r["men0"][1], r["men1"][1],
			r["gren_thrown"][0], r["gren_thrown"][1], r["gren_kills"][0], r["gren_kills"][1]])
		if jf != null:
			jf.store_line(JSON.stringify(r))
	print("UNITPROBE %s: attacker %d, defender %d, draws %d of %d" % [scene, aw, dw, dr, s1 - s0 + 1])
	if jf != null:
		jf.close()
	quit(0)


func _list() -> void:
	for ty in UT.TYPES.size():
		var row: Dictionary = UT.TYPES[ty]
		if str(row.get("pack", "")) == "rome":
			continue
		print("%s size %d cost/man %d unit %d" % [row["key"], UT.size_of(ty), UT.stat(ty, "cost"), UT.size_of(ty) * UT.stat(ty, "cost")])


## "key:n,key:n" -> [[type, men]] with n units of each (n copies of the entry).
func _expand(spec: Array) -> Array:
	var out: Array = []
	for e in spec:
		var ty := UT.index_of(str(e[0]))
		if ty < 0:
			push_error("unit_probe: unknown unit key " + str(e[0]))
			quit(2)
			return out
		for k in int(e[1]):
			out.append([ty, UT.size_of(ty)])
	return out


func _parse(spec: String) -> Array:
	var out: Array = []
	for p in spec.split(",", false):
		out.append([p.get_slice(":", 0), int(p.get_slice(":", 1)) if ":" in p else 1])
	return out


func _unit_cost(key: String) -> int:
	var ty := UT.index_of(key)
	return UT.size_of(ty) * UT.stat(ty, "cost")


## The army: --att units as given; with --gold, units of the mix (or of the list's keys) bought for the gold.
func _army(spec: String, mix: String, gold: int) -> Array:
	if gold <= 0:
		return _expand(_parse(spec))
	var m := _parse(mix if mix != "" else spec)
	var counts: Array = []
	var set_cost := 0
	for e in m:
		counts.append(0)
		set_cost += int(e[1]) * _unit_cost(str(e[0]))
	var left := gold
	var sets := left / maxi(set_cost, 1)
	for k in m.size():
		counts[k] = sets * int(m[k][1])
	left -= sets * set_cost
	var k := 0
	var guard := 0
	while guard < 64:  # the remainder: one unit at a time in the mix's order while it fits
		guard += 1
		var c := _unit_cost(str(m[k % m.size()][0]))
		if c <= left:
			counts[k % m.size()] += 1
			left -= c
		elif k >= m.size():
			break
		k += 1
	var spec2: Array = []
	for i in m.size():
		spec2.append([m[i][0], counts[i]])
	return _expand(spec2)


func _scenario(att: Array, dfn: Array) -> Dictionary:
	var sc: Dictionary
	match scene:
		"open":
			sc = _open(att, dfn)
		"camp":
			sc = _open(att, dfn)
			sc["fortified"] = 1
		"palisade":
			var terr := {"kind": Terrain.K_FLAT, "seed": 11 * 7 + 3, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_DRY],
				"ground": MapGen.PAL_DRY}
			var city := {"seed": 11, "level": 1, "walls": 1, "bld": [1, 2, 4]}
			var a1: Array = att.duplicate(true)  # (the AI assaults a wall only with foot to carry the ladders and ram)
			a1.append_array(_expand(_parse(support) if support != "none" else []))
			sc = Scenarios.settlement(city, terr, a1, dfn, 1, [0, 1], _equip())["scenario"]
		"siege1":
			var a2: Array = []
			for e in Scenarios.WEST_ATT:
				if str(e[0]) != "musketeers":
					a2.append([UT.index_of(str(e[0])), int(e[1])])
			a2.append_array(att)
			var d2: Array = dfn
			if d2.is_empty():
				d2 = []
				for e in Scenarios.WEST_DEF:
					d2.append([UT.index_of(str(e[0])), int(e[1])])
			var city2 := {"seed": 12, "level": 1, "walls": 1, "bld": [1, 2, 4], "plan": MapGen.CUL_LATIN, "coast": 1,
				"founder": MapGen.CUL_LATIN, "west": 1}
			city2["tp"] = _tp("west", "cartagena", 1, 1)
			var terr2 := {"kind": Terrain.K_ROLLING, "seed": 12 * 7 + 3, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_GREEN] + 20,
				"ground": MapGen.PAL_GREEN}
			sc = Scenarios.settlement(city2, terr2, a2, d2, 1, [0, 1], {"ladders": 3, "ram": 1})["scenario"]
		_:
			push_error("unit_probe: unknown scene " + scene)
			quit(2)
			return {}
	if weather != "":
		sc["weather"] = weather
	return sc


func _equip() -> Dictionary:
	var out := {}
	for e in _parse(equip_s):
		out[str(e[0])] = int(e[1])
	return out


func _tp(pack: String, key: String, level: int, walls: int) -> Dictionary:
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


func _open(att: Array, dfn: Array) -> Dictionary:
	var al := Scenarios.army_layout(att)
	var dl := Scenarios.army_layout(dfn)
	var w := maxi(int(al["width"]), int(dl["width"])) + 120
	var h := 640 + int(al["depth"]) + int(dl["depth"])
	var cx := w / 2
	var cy := h / 2
	var units: Array = []
	for p in al["placed"]:
		var e: Array = att[int(p["i"])]
		units.append(Scenarios.unit(0, int(e[0]), int(e[1]), cx + int(p["x"]), cy + gap / 2 + int(p["back"]), Scenarios.FACE_UP))
	for p in dl["placed"]:
		var e2: Array = dfn[int(p["i"])]
		units.append(Scenarios.unit(1, int(e2[0]), int(e2[1]), cx - int(p["x"]), cy - gap / 2 - int(p["back"]), Scenarios.FACE_DOWN))
	return {"width_m": w, "height_m": h, "ai_sides": [0, 1], "units": units, "deploy_time": 0,
		"terrain": {"kind": Terrain.K_FLAT, "seed": 4242, "forest": 0, "ground": MapGen.PAL_GREEN}}


## tests/bld_probe.gd: the house nearest the middle of west_town 12, attackers in a row in front of its door.
func _building_scene(att: Array, dfn: Array) -> Dictionary:
	var sc := Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	sc["ai_sides"] = [0]
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	var g := BattleSim.new()
	g.setup(sc.duplicate(true), 1)
	var px: int = g.field_w / 2
	var py: int = g.field_h / 2
	var best := -1
	var bd := 1 << 40
	for b in g.ob_ok.size():
		if g.ob_ok[b] == 0 or g.ob_sn[b] < 10 or g.ob_flat[b] != 0:
			continue
		var d := FM.approx_len(g.ob_dx[b] - px, g.ob_dy[b] - py)
		if d < bd:
			bd = d
			best = b
	_b_idx = best
	var oc := FM.cos_a(g.ob_face[best])
	var os := FM.sin_a(g.ob_face[best])
	var dp: Vector2i = BattleSim.open_snap(g, g.ob_dx[best], g.ob_dy[best], MapGen.NAV_GROUND)
	var units: Array = []
	var n := att.size()
	for k in n:
		var off := (k - (n - 1) / 2.0) * 22.0
		var x := g.ob_dx[best] + oc * 130 * M / FM.TRIG_ONE - int(os * off * M / FM.TRIG_ONE)
		var y := g.ob_dy[best] + os * 130 * M / FM.TRIG_ONE + int(oc * off * M / FM.TRIG_ONE)
		var p := BattleSim.open_snap(g, x, y, MapGen.NAV_GROUND)
		var face := FM.atan2_a(dp.y - p.y, dp.x - p.x)
		units.append(Scenarios.unit(0, int(att[k][0]), int(att[k][1]), p.x / M, p.y / M, face))
	var dty: int = int(dfn[0][0]) if not dfn.is_empty() else UT.index_of("musketeers")
	units.append(Scenarios.unit(1, dty, mini(40, UT.size_of(dty)), dp.x / M, dp.y / M, 0))
	sc["units"] = units
	return sc


func _run(att: Array, dfn: Array, s: int) -> Dictionary:
	var sc: Dictionary
	if scene == "building":
		sc = _building_scene(att, dfn)
		if weather != "":
			sc["weather"] = weather
	else:
		sc = _scenario(att, dfn)
	if att_charge and scene == "open":
		sc["ai_sides"] = [1]
		sc["time_limit"] = 120
	if att_advance and scene == "open":
		sc["ai_sides"] = [1]
		sc["time_limit"] = 240
	if att_adv >= 0 or def_adv >= 0:
		sc["ai_adv"] = [att_adv, def_adv]
	if skill >= 0:
		sc["ai_skill"] = [skill, skill]
	var sim := BattleSim.new()
	sim.setup(sc, 53000 + s * 197)
	if att_charge and scene == "open":
		for u in sim.n_units:
			if sim.u_side[u] != 0:
				continue
			var bt := -1
			var bd := 1 << 40
			for o in sim.n_units:
				if sim.u_side[o] == 1:
					var d: int = FM.approx_len(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u])
					if d < bd:
						bd = d
						bt = o
			sim.queue_order(BattleSim.make_attack_order(1, u, bt, 1))
	if att_advance and scene == "open":
		var ex := 0
		var ey := 0
		var en := 0
		for o in sim.n_units:
			if sim.u_side[o] == 1:
				ex += sim.u_cx[o]
				ey += sim.u_cy[o]
				en += 1
		ex /= maxi(en, 1)
		ey /= maxi(en, 1)
		var ox := 0
		var oy := 0
		var on := 0
		for u in sim.n_units:
			if sim.u_side[u] == 0:
				ox += sim.u_ax[u]
				oy += sim.u_ay[u]
				on += 1
		ox /= maxi(on, 1)
		oy /= maxi(on, 1)
		var fc := FM.atan2_a(ey - oy, ex - ox)
		for u in sim.n_units:
			if sim.u_side[u] != 0:
				continue
			# (The line as it stands, moved onto the enemy's middle.)
			var mo := BattleSim.make_move_order(1, u, sim.u_ax[u] + ex - ox, sim.u_ay[u] + ey - oy, fc,
				BattleSim.files_to_width(sim.u_files[u], sim.u_type[u]), 0)
			if att_amove:
				mo["type"] = BattleSim.ORDER_ADVANCE
			sim.queue_order(mo)
	var occ_unit := -1
	if scene == "building":
		occ_unit = sim.n_units - 1
		sim.queue_order({"tick": 1, "type": BattleSim.ORDER_OCCUPY, "unit": occ_unit, "building": _b_idx})
	# Grenade units (a bursting missile: m_kind 2): ammunition at the start, the tick each ran dry.
	var gu: Array = []
	var ammo0: Array = []
	var dry_tick: Array = []
	for u in sim.n_units:
		var ty: int = sim.u_otype[u]
		if UT.stat(ty, "m_kind") == 2 and UT.stat(ty, "m_ammo") > 0 and UT.stat(ty, "m_range") > 0:
			gu.append(u)
			ammo0.append(sim.u_ammo[u])
			dry_tick.append(-1)
	# The camp (scene camp): its box from the defenders' rampart sections (as on main, which has no trace).
	var cb := [1 << 40, 1 << 40, -(1 << 40), -(1 << 40)]
	for q in sim.n_eq:
		if sim.q_kind[q] == BattleSim.EQ_RAMPART and sim.q_side[q] == 1:
			cb[0] = mini(cb[0], sim.q_x[q] - 3 * M)
			cb[1] = mini(cb[1], sim.q_y[q] - 3 * M)
			cb[2] = maxi(cb[2], sim.q_x[q] + 3 * M)
			cb[3] = maxi(cb[3], sim.q_y[q] + 3 * M)
	var breach_t := -1
	while sim.tick < sim.time_limit + 10 and sim.winner < 0:
		sim.step()
		for k in gu.size():
			var u: int = gu[k]
			if dry_tick[k] < 0 and sim.u_ammo[u] <= 0 and sim.u_alive[u] > 0:
				dry_tick[k] = sim.tick
		if camp_trace > 0 and sim.tick % camp_trace == 0:
			var ln := "T %d gates" % sim.tick
			for g in sim.n_gates:
				ln += " %d:%d/%d" % [g, sim.g_state[g], sim.g_hp[g] / 100]
				if sim.tick == camp_trace:
					var gf: Vector3i = sim.gate_front(g, 0)
					ln += " (at %d,%d dir %d front %d,%d)" % [sim.g_x[g] / M, sim.g_y[g] / M, sim.g_dir[g], gf.x / M, gf.y / M]
			print(ln)
			for u in sim.n_units:
				if sim.u_alive[u] <= 0:
					continue
				var inn: bool = sim.u_cx[u] > cb[0] and sim.u_cx[u] < cb[2] and sim.u_cy[u] > cb[1] and sim.u_cy[u] < cb[3]
				print("  u%d s%d %s st%d ord%d ai%d gt%d alive%d at %d,%d %s fight%d stuck%d tgt%d" % [u, sim.u_side[u],
					UT.TYPES[sim.u_type[u]]["key"], sim.u_state[u], sim.u_order[u], sim.u_ai[u], sim.u_gtarget[u], sim.u_alive[u],
					sim.u_cx[u] / M, sim.u_cy[u] / M, "IN" if inn else "out", sim.u_fighting[u], sim.u_stuck[u], sim.u_target[u]])
		if scene == "camp" and breach_t < 0 and sim.tick % 10 == 0:
			for g in sim.n_gates:
				if sim.g_state[g] == BattleSim.GATE_BROKEN:
					breach_t = sim.tick
			if breach_t < 0 and sim.get("stat_cg_burnt") != null and int(sim.get("stat_cg_burnt")) > 0:
				breach_t = sim.tick
	var camp_out := {}
	if scene == "camp":
		var ready := 0
		var inside := 0
		for u in sim.n_units:
			if sim.u_side[u] != 0 or sim.u_state[u] != BattleSim.U_READY or sim.u_alive[u] <= 0:
				continue
			var base: int = sim.u_slot_base[u]
			for s2 in sim.u_alive[u]:
				var i: int = sim.slot_soldier[base + s2]
				if sim.state[i] >= BattleSim.S_DEAD:
					continue
				ready += 1
				if sim.pos_x[i] > cb[0] and sim.pos_x[i] < cb[2] and sim.pos_y[i] > cb[1] and sim.pos_y[i] < cb[3]:
					inside += 1
		var gb := 0
		for g in sim.n_gates:
			if sim.g_state[g] == BattleSim.GATE_BROKEN:
				gb += 1
		camp_out = {"camp_gates": sim.n_gates, "camp_gates_broken": gb,
			"camp_burnt": int(sim.get("stat_cg_burnt")) if sim.get("stat_cg_burnt") != null else 0,
			"camp_breach_s": breach_t / 10.0 if breach_t >= 0 else -1.0, "att_ready_end": ready, "att_inside_end": inside,
			"camp_hack": sim.stat_gate_hack / 100, "camp_climb": sim.stat_fw_climb}
	var res := sim.result()
	var lost := [{}, {}]
	var kills := [{}, {}]
	var started := [{}, {}]
	var men0 := [0, 0]
	var men1 := [0, 0]
	var kills_tot := [0, 0]
	for r in res["units"]:
		var sd: int = r["side"]
		var key := str(UT.TYPES[int(r["type"])]["key"])
		if r.has("reserve"):
			continue
		started[sd][key] = int(started[sd].get(key, 0)) + int(r["started"])
		lost[sd][key] = int(lost[sd].get(key, 0)) + int(r["killed"])
		kills[sd][key] = int(kills[sd].get(key, 0)) + int(r["kills"])
		men0[sd] += int(r["started"])
		men1[sd] += int(r["remaining"])
		kills_tot[sd] += int(r["kills"])
	var ammo_left := [0, 0]
	var ammo_start := [0, 0]
	var dry := [0, 0]
	var gunits := [0, 0]
	var dry_s := [0.0, 0.0]
	var gold0 := [0, 0]
	var gold_lost := [0, 0]
	var cost := {}
	for r in res["units"]:
		var ty2: int = r["type"]
		cost[str(UT.TYPES[ty2]["key"])] = UT.stat(ty2, "cost")
		gold0[r["side"]] += int(r["started"]) * UT.stat(ty2, "cost")
		gold_lost[r["side"]] += int(r["killed"]) * UT.stat(ty2, "cost")
	for k in gu.size():
		var u: int = gu[k]
		var sd2: int = sim.u_side[u]
		gunits[sd2] += 1
		ammo_start[sd2] += ammo0[k]
		ammo_left[sd2] += sim.u_ammo[u]
		if dry_tick[k] >= 0:
			dry[sd2] += 1
			dry_s[sd2] += dry_tick[k] / 10.0
	return {"winner": sim.winner if sim.winner >= 0 else 2,
		"ticks": sim.decided_tick if sim.decided_tick >= 0 else sim.tick,
		"men0": men0, "men1": men1, "started": started, "lost": lost, "kills": kills, "kills_tot": kills_tot,
		"gold0": gold0, "gold_lost": gold_lost, "cost": cost,
		"gren_units": gunits, "gren_ammo0": ammo_start, "gren_left": ammo_left, "gren_dry_units": dry,
		"gren_dry_s": dry_s,
		"gren_thrown": [sim.stat_aoe_thrown[0], sim.stat_aoe_thrown[1]],
		"gren_kills": [sim.stat_aoe_kills[0], sim.stat_aoe_kills[1]],
		"gren_held": sim.stat_gren_held, "gren_gate": sim.stat_gren_gate, "camp": camp_out}
