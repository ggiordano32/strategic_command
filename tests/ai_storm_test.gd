extends SceneTree
## The storm's shooters march on an attack-move (docs/AI.md 96, 2026-11-27): in a town storm SiegeAI._storm gives a
## storming shooter (CLS_MISSILE, shot left, fire at will on; an open town with no works only) its two
## marches, to its street mouth and into the plaza, as an ORDER_ADVANCE (SiegeAI._storm_adv) until it has stood
## halted on its attack-move the side's allowance of ticks (BattleSim.u_shold; scenario "ai_shold", else
## AIProfile.S_ADV_HOLD), then plain moves. West attackers (the AI) against a West town on Cartagena's plan at level 1
## (the West town set of tests/town_balance.gd), the defenders a human side standing in the plaza; every case with
## "ai_shold" set explicitly; PASS / FAIL per point, then RESULT.
##   godot --headless --path . -s tests/ai_storm_test.gd
## gives_fire: a pike unit and two musket units storm an open town (walls 0); a musket unit holding its fire stands in
##   the plaza: with the allowance 600 a musket unit is on an attack-move while it storms, halts (stat_adv_halt) and
##   has shot before it first stands within 45 m of the defender; with 0 no attack-move is given (adv_used 0).
## goes_in: the allowance 100, two musket units storm with no pike unit (with one, the pikes walk ahead in the same
##   street and block the muskets' line, so their halts are short) against a big pike block in the plaza (it does
##   not shoot back or break in that time): a musket unit's count reaches the allowance, it
##   is then on a plain move (u_adv 0), is never given an attack-move again, and comes within 45 m of the defender or
##   into the plaza (the storm's own hunt radius round it: plaza[3] + S_PLAZA_HUNT) within GO_IN_T ticks; its count never passes the allowance by more than one think period.
## not_them: the pike unit and a musket unit with no shot left are never given an attack-move by the storm; a shooter
##   with fire held, or with no shot left, gets the plain order from _storm_adv (false); in a walled town (walls 1:
##   the generated Latin town of the same seed, since a West town's works have no outer gates) no attack-move is
##   given to a shooter, outside or inside the houses; in a West town with works (walls 1, n_outer 0, wwalls 1) and in
##   the walled town _storm_adv is false for a shooter outside the houses and for one whose anchor is set onto urban ground.
## cit_hold (docs/AI.md 98): the shut inner gate battle of tests/determinism_test.gd (a walls-2 polis, seed 53003, the
##   defenders sent to the acropolis): with STREET_LOOSE_ON 1 the citadel's archer units (A_CIT, rows the town
##   fall-back rule applies to) are on Hold by tick 60; with 0 they are in the Line stance.
## town_back (docs/AI.md 98): a walls-2 storm of Athens' plan (tests/town_balance.gd's --town=rome:attica, seed 53000):
##   the reserve's archers fall back by the town rule (BattleSim.town_fallback) and the AI gives a unit no order while
##   a threat is within the sim's distances of it (SKIRM_INF / SKIRM_CAV to the threat's front, as _missile_think).
## same: one battle with the allowance 600 run twice ends on the same state_hash; a snapshot taken while a unit is
##   halted on its storm attack-move, restored into a second sim and run on, ends on the same hash.
const BattleSim := preload("res://sim/battle_sim.gd")
const BattleAI := preload("res://sim/battle_ai.gd")
const SiegeAI := preload("res://sim/siege_ai.gd")
const AP := preload("res://sim/ai_profile.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTown := preload("res://campaign/ctown.gd")
const UT := preload("res://sim/unit_types.gd")
const M := 1024
const STORM_R := 45 * M
const GO_IN_T := 1200   # ticks from the allowance spent to within 45 m of the defender or into the plaza (the plaza
						# is about 120 m from where the muskets halt; a walk of 1 m/s with the turns of the streets)
const N_TICKS := 4000   # a battle's ticks in these cases (the muskets go in at about 100 s, past SP_BAND_T)
const ATT := [["w_pikemen", 80], ["musketeers", 60], ["musketeers", 60]]


## A sim that records every AI order as it is queued: tick, unit, type, and whether the unit's anchor is in the houses.
class RecSim extends "res://sim/battle_sim.gd":
	var rec: Array = []

	func queue_order(o: Dictionary) -> void:
		if int(o.get("player", 0)) >= 100 and o.has("unit"):
			var u := int(o["unit"])
			rec.append({"tick": tick, "unit": u, "type": int(o["type"]),
				"urban": 1 if (veg_bits(u_ax[u], u_ay[u]) & MapGen.V_URBAN) != 0 else 0})
		super.queue_order(o)


var fails := 0
var _tp_cache := {}


func _init() -> void:
	_case_gives_fire()
	_case_goes_in()
	_case_not_them()
	_case_same()
	_case_street_line()
	_case_cit_hold()
	_case_town_back()
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1


## The plan of Cartagena at level 1 (tests/town_balance.gd's west_town), walls w; attackers side 0 the AI, the
## defenders side 1 a human side, every defending unit set in the plaza (side by side) with its fire held.
func _town(walls: int, dfn_l: Array, shold: int, att_l: Array = ATT, works: bool = false) -> Dictionary:
	var att: Array = []
	for e in att_l:
		att.append([UT.index_of(str(e[0])), int(e[1])])
	var dfn: Array = []
	for e in dfn_l:
		dfn.append([UT.index_of(str(e[0])), int(e[1])])
	var terr := {"kind": Terrain.K_ROLLING, "seed": 12 * 7 + 3, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_GREEN] + 20,
		"ground": MapGen.PAL_GREEN}
	var city := {"seed": 12, "level": 1, "walls": walls, "bld": [1, 2, 4], "plan": MapGen.CUL_LATIN, "coast": 1,
		"founder": MapGen.CUL_LATIN, "west": 1, "tp": _tp(walls)}
	if walls > 0 and not works:
		# (A West town's works have no outer gates, n_outer 0: the walled case is the generated Latin town with a wall
		# round it, the same seed and ground.)
		city = {"seed": 12, "level": 1, "walls": walls, "bld": [1, 2, 4], "plan": MapGen.CUL_LATIN, "coast": 0,
			"founder": MapGen.CUL_LATIN}
	var sc: Dictionary = Scenarios.settlement(city, terr, att, dfn, 1, [0], {})["scenario"]
	sc["ai_shold"] = [shold, -1]
	var probe := BattleSim.new()
	probe.setup(sc, 1)
	var px: int = probe.plaza[0] / M
	var py: int = probe.plaza[1] / M
	var k := 0
	var orders: Array = []
	for i in (sc["units"] as Array).size():
		var ud: Dictionary = sc["units"][i]
		if int(ud["side"]) == 1:
			ud["x_m"] = px + k * 16 - (dfn_l.size() - 1) * 8
			ud["y_m"] = py
			orders.append(BattleSim.make_fire_order(0, i, 0))
			k += 1
	sc["orders"] = orders
	return sc


func _tp(walls: int) -> Dictionary:
	if _tp_cache.has(walls):
		return _tp_cache[walls]
	CData.use_pack("west")
	var st := CState.new_campaign("bal", 5, [], {}, [], "west")
	var r := CData.region_index("cartagena")
	st["regions"][r]["level"] = 1
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, walls])
	_tp_cache[walls] = CTown.battle_plan(st, r)
	return _tp_cache[walls]


func _ammo(sim, u: int) -> int:
	var n := 0
	var b: int = sim.u_slot_base[u]
	for s in sim.u_alive[u]:
		n += sim.ammo[sim.slot_soldier[b + s]]
	return n


## Distance between unit u's middle and the nearest ready defender's.
func _gap(sim, u: int) -> int:
	var best := 1 << 30
	for o in sim.n_units:
		if sim.u_side[o] == 1 and sim.u_state[o] == BattleSim.U_READY:
			best = mini(best, BattleAI._d(sim.u_cx[o] - sim.u_cx[u], sim.u_cy[o] - sim.u_cy[u]))
	return best


## The cell of urban ground (MapGen.V_URBAN) nearest the plaza among those farther than 40 m from it (BattleAI._d), as
## [x, y] in sim units; [-1, -1] if none (so the spot is beyond SiegeAI.ADV_ARRIVE of the plaza and the arrival test cannot decide).
func _urban_spot(sim) -> Array:
	var best := [-1, -1]
	var bd := -1
	for j in sim.veg_h:
		for i in sim.veg_w:
			var x: int = (i << 12) + 2048
			var y: int = (j << 12) + 2048
			if (sim.veg_bits(x, y) & MapGen.V_URBAN) != 0:
				var d: int = BattleAI._d(x - int(sim.plaza[0]), y - int(sim.plaza[1]))
				if d > 40 * 1024 and (bd < 0 or d < bd):
					bd = d
					best = [x, y]
	return best


func _musk(sim) -> Array:
	var out: Array = []
	for u in sim.n_units:
		if sim.u_side[u] == 0 and UT.TYPES[sim.u_type[u]]["key"] == "musketeers":
			out.append(u)
	return out


func _case_gives_fire() -> void:
	print("\n== gives_fire: the storm's musket units shoot on their way in (open town)")
	print("allowance | seed | unit | attack-move while storming | shots before 45 m | first within 45 m (s) | halts | adv_used")
	for hold in [600, 0]:
		var ok := false
		var used := 0
		var halts := 0
		for sd in [1, 2]:
			var sim = RecSim.new()
			sim.setup(_town(0, [["musketeers", 40]], hold), sd)
			var mk := _musk(sim)
			var seen := {}
			var shots := {}
			var near := {}
			for u in mk:
				seen[u] = false
				shots[u] = 0
				near[u] = -1
			for t in N_TICKS:
				var am: Array = []
				for u in mk:
					am.append(_ammo(sim, u))
				sim.step()
				for i in mk.size():
					var u: int = mk[i]
					if sim.u_adv[u] != 0 and sim.u_ai[u] == SiegeAI.A_STORM:
						seen[u] = true
					if near[u] < 0:
						shots[u] += maxi(int(am[i]) - _ammo(sim, u), 0)
						if _gap(sim, u) < STORM_R:
							near[u] = sim.tick
				if sim.winner >= 0:
					break
			for u in mk:
				print("%d | %d | %d | %s | %d | %.1f | %d | %d" % [hold, sd, u, seen[u], shots[u], near[u] / 10.0,
					sim.stat_adv_halt, sim.adv_used])
				if seen[u] and shots[u] > 0:
					ok = true
			used += sim.adv_used
			halts += sim.stat_adv_halt
		if hold > 0:
			_check(ok and halts >= 1, "gives_fire: allowance 600, a musket unit on an attack-move while storming has shot before it stands within 45 m (halts %d)" % halts)
		else:
			_check(used == 0, "gives_fire: allowance 0, no attack-move is given (adv_used 0)")


func _case_goes_in() -> void:
	print("\n== goes_in: the allowance spent, the unit goes in on plain moves")
	const HOLD := 100
	var period := 0
	var reached := 0
	var bad_after := 0
	var not_plain := 0
	var late := 0
	var over := 0
	print("seed | unit | count reached (s) | max count | attack-moves after | u_adv at +2 thinks | in (s)")
	for sd in [1, 2]:
		var sim = RecSim.new()
		sim.setup(_town(0, [["w_pikemen", 150]], HOLD, [["musketeers", 60], ["musketeers", 60]]), sd)
		period = AP.of(sim, 0)[AP.UNIT_THINK]
		# ("Into the plaza": the storm's own reading, SiegeAI._storm's hunt radius round it.)
		var hunt_r: int = sim.plaza[3] + AP.of(sim, 0)[AP.S_PLAZA_HUNT]
		var mk := _musk(sim)
		var t_reach := {}
		var t_in := {}
		var mx := {}
		var adv_at := {}
		for u in mk:
			t_reach[u] = -1
			t_in[u] = -1
			mx[u] = 0
			adv_at[u] = -1
		for t in N_TICKS:
			sim.step()
			for u in mk:
				mx[u] = maxi(int(mx[u]), sim.u_shold[u])
				if t_reach[u] < 0 and sim.u_shold[u] >= HOLD:
					t_reach[u] = sim.tick
				if t_reach[u] >= 0 and sim.tick == int(t_reach[u]) + 2 * period + 1:
					adv_at[u] = sim.u_adv[u]
				if t_reach[u] >= 0 and t_in[u] < 0 and (_gap(sim, u) < STORM_R \
						or BattleAI._d(sim.u_cx[u] - sim.plaza[0], sim.u_cy[u] - sim.plaza[1]) < hunt_r):
					t_in[u] = sim.tick
			if sim.winner >= 0:
				break
		for u in mk:
			var after := 0
			for r in sim.rec:
				if int(r["unit"]) == u and int(r["type"]) == BattleSim.ORDER_ADVANCE and t_reach[u] >= 0 and int(r["tick"]) >= int(t_reach[u]):
					after += 1
			print("%d | %d | %.1f | %d | %d | %d | %.1f" % [sd, u, t_reach[u] / 10.0, mx[u], after, adv_at[u], t_in[u] / 10.0])
			if t_reach[u] < 0:
				continue
			reached += 1
			bad_after += after
			if adv_at[u] != 0:
				not_plain += 1
			if t_in[u] < 0 or int(t_in[u]) - int(t_reach[u]) > GO_IN_T:
				late += 1
			if int(mx[u]) > HOLD + period:
				over += 1
	_check(reached >= 1, "goes_in: a musket unit's count reaches the allowance 100 (%d units)" % reached)
	_check(reached >= 1 and not_plain == 0, "goes_in: then it is off its attack-move (u_adv 0 two thinks on)")
	_check(reached >= 1 and bad_after == 0, "goes_in: it is never given an attack-move again (%d)" % bad_after)
	_check(reached >= 1 and late == 0, "goes_in: it comes within 45 m of the defender or into the plaza within %d ticks (%d late)" % [GO_IN_T, late])
	_check(reached >= 1 and over == 0, "goes_in: its count never passes the allowance by more than one think period (%d)" % period)


func _case_not_them() -> void:
	print("\n== not_them: who is never given an attack-move by the storm")
	# A battle: the pike unit, and the second musket unit with no shot left.
	var sim = RecSim.new()
	sim.setup(_town(0, [["musketeers", 40]], 600), 1)
	var pike := -1
	var dry := -1
	for u in sim.n_units:
		if sim.u_side[u] == 0 and UT.TYPES[sim.u_type[u]]["key"] == "w_pikemen":
			pike = u
	dry = _musk(sim)[1]
	sim.u_ammo[dry] = 0
	var b: int = sim.u_slot_base[dry]
	for s in sim.u_alive[dry]:
		sim.ammo[sim.slot_soldier[b + s]] = 0
	var pike_adv := 0
	var dry_adv := 0
	var other_adv := 0
	var dry_storm := false
	for t in N_TICKS:
		sim.step()
		if sim.u_ai[dry] == SiegeAI.A_STORM:
			dry_storm = true
		if sim.winner >= 0:
			break
	for r in sim.rec:
		if int(r["type"]) != BattleSim.ORDER_ADVANCE:
			continue
		if int(r["unit"]) == pike:
			pike_adv += 1
		elif int(r["unit"]) == dry:
			dry_adv += 1
		else:
			other_adv += 1
	print("pike %d, musket with no shot (stormed %s) %d, the other musket unit %d attack-moves" % [pike_adv, dry_storm, dry_adv, other_adv])
	_check(pike_adv == 0 and dry_storm and dry_adv == 0 and other_adv > 0,
		"not_them: the pike unit and a storming musket unit with no shot left are never given one (the other musket unit is)")
	# The helper itself: a storming shooter that qualifies, then with fire held, then with no shot left.
	var s2 = RecSim.new()
	s2.setup(_town(0, [["musketeers", 40]], 600), 1)
	var m: int = _musk(s2)[0]
	var px: int = s2.plaza[0]
	var py: int = s2.plaza[1]
	var a0: bool = SiegeAI._storm_adv(s2, m, px, py, 0, 0, 2, 0)
	s2.u_fire[m] = 0
	var a1: bool = SiegeAI._storm_adv(s2, m, px, py, 0, 0, 2, 0)
	s2.u_fire[m] = 1
	s2.u_ammo[m] = 0
	var a2: bool = SiegeAI._storm_adv(s2, m, px, py, 0, 0, 2, 0)
	print("_storm_adv to the plaza: fire at will on %s, fire held %s, no shot %s" % [a0, a1, a2])
	_check(a0 and not a1 and not a2, "not_them: a shooter with fire held or no shot left gets the plain order (_storm_adv false)")
	# A West town with works (walls 1, Cartagena's plan as tests/town_balance.gd builds it): a shooter outside the
	# houses gets the plain order.
	var s4 = RecSim.new()
	s4.setup(_town(1, [["musketeers", 40]], 600, ATT, true), 1)
	var m4: int = _musk(s4)[0]
	var ww := int(s4.map_info.get("city", {}).get("wwalls", 0))
	var urb: bool = (s4.veg_bits(s4.u_ax[m4], s4.u_ay[m4]) & MapGen.V_URBAN) != 0
	var a4: bool = SiegeAI._storm_adv(s4, m4, s4.plaza[0], s4.plaza[1], 0, 0, 2, 0)
	print("West works (n_outer %d, wwalls %d): a musket unit outside the houses (urban %s): _storm_adv %s" % [
		s4.n_outer, ww, urb, a4])
	_check(s4.n_outer == 0 and ww == 1 and not urb and not a4,
		"not_them: in a West town with works (walls 1) a shooter outside the houses gets the plain order (_storm_adv false)")
	# The same unit with its anchor on urban ground (set for the direct call): still false (works: plain marches).
	var sp4: Array = _urban_spot(s4)
	s4.u_ax[m4] = int(sp4[0])
	s4.u_ay[m4] = int(sp4[1])
	var urb4: bool = (s4.veg_bits(s4.u_ax[m4], s4.u_ay[m4]) & MapGen.V_URBAN) != 0 and int(sp4[0]) >= 0
	var d4: int = BattleAI._d(s4.u_ax[m4] - int(s4.plaza[0]), s4.u_ay[m4] - int(s4.plaza[1]))
	var a4u: bool = SiegeAI._storm_adv(s4, m4, s4.plaza[0], s4.plaza[1], 0, 0, 2, 0)
	print("West works: the same unit with its anchor inside the houses (urban %s, %d m from the point): _storm_adv %s" % [urb4, d4 / 1024, a4u])
	_check(urb4 and d4 > SiegeAI.ADV_ARRIVE and not a4u,
		"not_them: in a West town with works (walls 1) a shooter whose anchor stands inside the houses gets the plain order too")
	# A walled town (walls 1): no attack-move to a shooter outside the houses.
	var s3 = RecSim.new()
	s3.setup(_town(1, [["musketeers", 40]], 600), 1)
	for t in 2 * N_TICKS:
		s3.step()
		if s3.winner >= 0:
			break
	var outside := 0
	var inside := 0
	var plain_out := 0
	for r in s3.rec:
		if int(r["type"]) == BattleSim.ORDER_ADVANCE:
			if int(r["urban"]) == 0:
				outside += 1
			else:
				inside += 1
		elif int(r["type"]) == BattleSim.ORDER_MOVE and int(r["urban"]) == 0:
			plain_out += 1
	print("walls 1 (n_outer %d): attack-moves outside the houses %d, inside %d; plain moves from outside %d" % [
		s3.n_outer, outside, inside, plain_out])
	_check(s3.n_outer > 0 and outside == 0 and inside == 0,
		"not_them: in a walled town no attack-move goes to a shooter, outside or inside the houses")
	# The helper in the walled town, a shooter outside the houses and then with its anchor on urban ground.
	var m3: int = _musk(s3)[0]
	s3.u_ammo[m3] = maxi(1, s3.u_ammo[m3])
	s3.u_fire[m3] = 1
	s3.u_shold[m3] = 0
	var sp3: Array = _urban_spot(s3)
	s3.u_ax[m3] = 0
	s3.u_ay[m3] = 0
	var o3: bool = (s3.veg_bits(s3.u_ax[m3], s3.u_ay[m3]) & MapGen.V_URBAN) == 0
	var a3o: bool = SiegeAI._storm_adv(s3, m3, s3.plaza[0], s3.plaza[1], 0, 0, 2, 0)
	s3.u_ax[m3] = int(sp3[0])
	s3.u_ay[m3] = int(sp3[1])
	var u3: bool = (s3.veg_bits(s3.u_ax[m3], s3.u_ay[m3]) & MapGen.V_URBAN) != 0 and int(sp3[0]) >= 0
	var d3: int = BattleAI._d(s3.u_ax[m3] - int(s3.plaza[0]), s3.u_ay[m3] - int(s3.plaza[1]))
	var a3u: bool = SiegeAI._storm_adv(s3, m3, s3.plaza[0], s3.plaza[1], 0, 0, 2, 0)
	print("walled town (n_outer %d): _storm_adv outside the houses (%s) %s, on urban ground (%s, %d m from the point) %s" % [s3.n_outer, o3, a3o, u3, d3 / 1024, a3u])
	_check(o3 and u3 and d3 > SiegeAI.ADV_ARRIVE and not a3o and not a3u,
		"not_them: in a walled town _storm_adv is false for a shooter outside the houses and for one whose anchor is on urban ground")


func _case_same() -> void:
	print("\n== same: determinism and snapshot / restore")
	var sc := _town(0, [["musketeers", 40]], 600)
	var hs: Array = []
	var snap := PackedByteArray()
	var snap_t := -1
	var snap_step := 0
	for run in 2:
		var sim := BattleSim.new()
		sim.setup(sc, 3)
		for t in N_TICKS:
			sim.step()
			if run == 0 and snap_t < 0:
				for u in sim.n_units:
					if sim.u_adv[u] == BattleSim.ADV_HOLD and sim.u_ai[u] == SiegeAI.A_STORM and sim.u_shold[u] > 0:
						snap = sim.snapshot()
						snap_t = sim.tick
						snap_step = t
						break
		hs.append(sim.state_hash())
	var rs_h := 0
	if snap_t >= 0:
		var b := BattleSim.new()
		b.setup(sc, 3)
		if b.restore(snap):
			for k in N_TICKS - 1 - snap_step:
				b.step()
			rs_h = b.state_hash()
	print("runs end on %d / %d; snapshot at %.1f s (a storming unit halted on its attack-move), restored and run on: %d" % [
		hs[0], hs[1], snap_t / 10.0, rs_h])
	_check(hs[0] == hs[1], "same: one battle with the allowance 600 run twice ends on the same state_hash")
	_check(snap_t >= 0 and rs_h == hs[0], "same: a snapshot taken while a unit is halted on its storm attack-move, restored and run on, ends on the same hash")


func _case_street_line() -> void:
	print("\n== street_line: the AI's musketeers defend a street in the Line stance (piece 4b)")
	var att: Array = []
	for e in ATT:
		att.append([UT.index_of(str(e[0])), int(e[1])])
	var dfn: Array = []
	for e in [["musketeers", 60], ["w_pikemen", 80], ["musketeers", 60], ["rodeleros", 60], ["musketeers", 60]]:
		dfn.append([UT.index_of(str(e[0])), int(e[1])])
	var terr := {"kind": Terrain.K_ROLLING, "seed": 12 * 7 + 3, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_GREEN] + 20,
		"ground": MapGen.PAL_GREEN}
	var city := {"seed": 12, "level": 1, "walls": 0, "bld": [1, 2, 4], "plan": MapGen.CUL_LATIN, "coast": 1,
		"founder": MapGen.CUL_LATIN, "west": 1, "tp": _tp(0)}
	var sc: Dictionary = Scenarios.settlement(city, terr, att, dfn, 1, [0, 1], {})["scenario"]
	var was: int = SiegeAI.SP_SHOT_LINE
	for sp in [1, 0]:
		SiegeAI.SP_SHOT_LINE = sp
		var sim := BattleSim.new()
		sim.setup(sc, 7)
		for t in 30:
			sim.step()
		var shot := {BattleSim.STANCE_LINE: 0, BattleSim.STANCE_HOLD: 0, -1: 0}
		var pike := {BattleSim.STANCE_LINE: 0, BattleSim.STANCE_HOLD: 0, -1: 0}
		var sword := {BattleSim.STANCE_LINE: 0, BattleSim.STANCE_HOLD: 0, -1: 0}
		var in_bld := 0
		for u in sim.n_units:
			if sim.u_side[u] != sim.city_def or sim.u_state[u] != BattleSim.U_READY or sim.u_ai[u] != SiegeAI.A_RESERVE:
				continue
			if sim.u_occ[u] > 0 or sim.u_ocg[u] > 0:
				in_bld += 1
				continue
			var key := str(UT.TYPES[sim.u_type[u]]["key"])
			var st: int = sim.u_stance[u] if sim.u_stance[u] == BattleSim.STANCE_LINE or sim.u_stance[u] == BattleSim.STANCE_HOLD else -1
			if key == "musketeers":
				shot[st] += 1
			elif key == "w_pikemen":
				pike[st] += 1
			elif key == "rodeleros":
				sword[st] += 1
		print("SP_SHOT_LINE %d: street musket companies Line %d Hold %d other %d; pikes Line %d Hold %d; swords Line %d Hold %d; in a building %d" % [
			sp, shot[BattleSim.STANCE_LINE], shot[BattleSim.STANCE_HOLD], shot[-1], pike[BattleSim.STANCE_LINE],
			pike[BattleSim.STANCE_HOLD], sword[BattleSim.STANCE_LINE], sword[BattleSim.STANCE_HOLD], in_bld])
		if sp == 1:
			_check(shot[BattleSim.STANCE_LINE] >= 1 and shot[BattleSim.STANCE_HOLD] == 0 and shot[-1] == 0,
				"street_line: every defending musket company at a street post is in the Line stance (at least one)")
		else:
			_check(shot[BattleSim.STANCE_HOLD] >= 1 and shot[BattleSim.STANCE_LINE] == 0 and shot[-1] == 0,
				"street_line: with SP_SHOT_LINE 0 every defending musket company at a street post is on Hold street")
		_check(pike[BattleSim.STANCE_HOLD] == 1 and sword[BattleSim.STANCE_HOLD] == 1 and pike[BattleSim.STANCE_LINE] + sword[BattleSim.STANCE_LINE] == 0,
			"street_line (SP_SHOT_LINE %d): the defending pikes and swords at their street posts are on Hold street" % sp)
	SiegeAI.SP_SHOT_LINE = was


class TSim extends "res://sim/battle_sim.gd":
	var n_back := 0       # AI orders to a unit with a threat within the town rule's distances
	var n_fb := 0         # town fall-backs seen (a unit under the rule, a threat within the distances)
	func town_threat(u: int) -> bool:
		if not town_fallback(u) or u_order[u] == O_WITHDRAW or u_fighting[u] * 4 >= u_alive[u]:
			return false
		for o in n_units:
			if u_side[o] == u_side[u] or u_state[o] != U_READY:
				continue
			if u_cls[o] == UT.CLS_MISSILE and not (t_m_gun[u_type[o]] != 0 and u_order[o] == O_ATTACK and u_target[o] == u):
				continue
			if _unit_dist(u, o) < (SKIRM_CAV if u_cls[o] == UT.CLS_CAV else SKIRM_INF):
				return true
		return false
	func queue_order(order: Dictionary) -> void:
		var u := int(order.get("unit", -1))
		if u >= 0 and int(order.get("player", 0)) >= BattleAI.AI_PLAYER_BASE and town_threat(u):
			n_back += 1
		super.queue_order(order)


## The shut inner gate battle's start (tests/determinism_test.gd _shut_run): its outer gates broken, the defenders
## (not horse, engines or towers) sent to the acropolis as citadel units.
func _shut_start(sim) -> void:
	sim.setup(Scenarios.fair_siege(700, 2, 1, {"ram": 1}), 53003)
	for g in sim.n_gates:
		if sim.g_cit[g] == 0:
			sim._break_gate(g)
	sim.step()
	sim.ai_cit[1] = 1
	for u in sim.n_units:
		if sim.u_side[u] != 1 or sim.u_state[u] != 0 or sim.is_tower(u) or sim.u_cls[u] == UT.CLS_CAV \
				or sim.u_cls[u] == UT.CLS_ART:
			continue
		BattleAI._set_mode(sim, u, SiegeAI.A_CIT)
		var post: Vector3i = SiegeAI._fallback_post(sim, u)
		sim.u_ai_x[u] = post.x
		sim.u_ai_y[u] = post.y
		BattleAI._order(sim, u, {"type": 1, "x": post.x, "y": post.y, "facing": post.z, "width": 12 * 1024, "run": 1}, 2)


func _case_cit_hold() -> void:
	print("\n== cit_hold: the AI puts the citadel's archers on Hold when the town fall-back rule is on (docs/AI.md 98)")
	var was: int = BattleSim.STREET_LOOSE_ON
	for on in [1, 0]:
		BattleSim.STREET_LOOSE_ON = on
		var sim := BattleSim.new()
		_shut_start(sim)
		while sim.tick < 60:
			sim.step()
		var hold := 0
		var line := 0
		var other := 0
		for u in sim.n_units:
			if sim.u_side[u] != 1 or sim.u_state[u] != BattleSim.U_READY or sim.u_ai[u] != SiegeAI.A_CIT \
					or (sim.t_sloose[sim.u_otype[u]] & BattleSim.SL_BACK) == 0:
				continue
			if sim.u_stance[u] == BattleSim.STANCE_HOLD:
				hold += 1
			elif sim.u_stance[u] == BattleSim.STANCE_LINE:
				line += 1
			else:
				other += 1
		print("STREET_LOOSE_ON %d: citadel archer units on Hold %d, Line %d, other %d" % [on, hold, line, other])
		if on == 1:
			_check(hold >= 1 and line == 0 and other == 0, "cit_hold: with the rule on every citadel archer unit is on Hold (at least one)")
		else:
			_check(line >= 1 and hold == 0 and other == 0, "cit_hold: with the rule off every citadel archer unit is in the Line stance")
	BattleSim.STREET_LOOSE_ON = was


func _case_town_back() -> void:
	print("\n== town_back: no AI order to an archer unit falling back by the town rule (docs/AI.md 98)")
	CData.use_pack("rome")
	var st := CState.new_campaign("bal", 5, [], {}, [], "rome")
	var r := CData.region_index("attica")
	st["regions"][r]["level"] = 2
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = 2
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, 2])
	var eq2 := {"ladders": 3, "ram": 1, "mantlets": 4, "towers": 1,
		"extra": [[UT.index_of("scorpions"), 12], [UT.STONE, 18], [UT.STONE, 18]]}
	var sc: Dictionary = Scenarios.fair_siege(700, 2, CData.region_culture(r), eq2, CTown.battle_plan(st, r))
	CData.use_pack("west")
	var sim := TSim.new()
	sim.setup(sc, 53000)
	while sim.tick < 5400 and sim.winner < 0:
		sim.step()
		if sim.tick % 10 == 0:
			for u in sim.n_units:
				if sim.u_side[u] == sim.city_def and sim.town_threat(u):
					sim.n_fb += 1
	print("town_back: winner %d at tick %d; defender unit-ticks (every 10th) with a threat within the town rule's distances %d; AI orders to such a unit %d" % [
		sim.winner, sim.tick, sim.n_fb, sim.n_back])
	_check(sim.n_fb >= 20, "town_back: the defenders' archers are charged in the town (at least 20 sampled unit-ticks)")
	_check(sim.n_back == 0, "town_back: no AI order to an archer unit while a threat is within the town rule's distances")
