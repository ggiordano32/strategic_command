extends SceneTree
## Attacking a held building (docs/design/siege_and_towns.md "Attacking a held building (as built, 2026-11-12)"): a probe.
## Three West town buildings: `house` (a pitched-roof house near the open town's middle, west_town 12 walls 0),
## `roof` (a flat-roofed house there) and `fort` (the West port at walls 1: the holdable building nearest the harbour
## fort's town gate; the fort's own buildings cannot be held). 40 musketeers of side 1 occupy it (ORDER_OCCUPY, in by
## 40 s), no AI. One unit of side 0 stands in the open 60 m off the door's face (`front`), 45 m off a side face
## (`side`: across a street) or 60 m off the back face (`back`), and is ordered at the occupants (the player tapping
## them or the building: the view sends an attack on the holding unit) or, for the battery, with the building order
## ("bld"; `gunsbld`); `ai` rows: no order, the battle AI plays side 0. Per case over the seeds after 120 s: the
## anchor's walk, missiles spent, the most of its men at the door step at once (storming), the occupants' losses, the
## runs where it "stands" (walked under 3 m, spent nothing and never reached the door), the sim's note
## (attack_note: the reason the view shows) at the end.
##   godot --headless --path . --script res://tests/bld_probe.gd [-- --only=MAP --start=S --type=KEY --seeds=N --md=FILE --check]
## --check: exits 1 unless every ordered case (not `ai`) does something on every seed: shooters spend missiles (or kill),
## melee foot and horse storm the door; and the back musketeers and skirmishers kill at least one occupant on every seed
## (a run where the occupants did not get in, or the attacker was shot down to under half its men having fired
## nothing, is noted and not checked).
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024
const SETTLE := 400      # ticks for the occupants to go in
const LIMIT := 1200      # ticks after the order (120 s)

const MAPS := ["house", "roof", "fort"]
const STARTS := ["front", "side", "back"]
const TYPES := [["musket", "musketeers", 100], ["bow", "native_bowmen", 80], ["skirm", "buccaneers", 60],
	["guns", "light_gun", 12], ["gunsbld", "light_gun", 12], ["line", "cutlass", 100], ["shock", "rodeleros", 100],
	["pikes", "w_pikemen", 120], ["horse", "lancers", 60], ["ai_musket", "musketeers", 100], ["ai_skirm", "buccaneers", 60]]

var _bad := PackedStringArray()


func _init() -> void:
	var only := ""
	var st_only := ""
	var type_only := ""
	var seeds := 4
	var md := ""
	var check := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
		elif a.begins_with("--start="):
			st_only = a.substr(8)
		elif a.begins_with("--type="):
			type_only = a.substr(7)
		elif a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--md="):
			md = a.substr(5)
		elif a == "--check":
			check = true
	var lines := PackedStringArray()
	lines.append("| map | start | unit | occupied | walk m (mean) | at the door m (mean, end) | spent (mean) | stormed | occupants lost (mean) | stands | note |")
	lines.append("|---|---|---|---|---|---|---|---|---|---|---|")
	for mp in MAPS:
		if only != "" and only != mp:
			continue
		var sc0 := _scenario(mp)
		var g := BattleSim.new()
		g.setup(sc0.duplicate(true), 1)
		var b := _building(g, mp)
		if b < 0:
			print("%s: no building" % mp)
			continue
		for st in STARTS:
			if st_only != "" and st_only != st:
				continue
			var p := _start(g, b, st)
			var dp: Vector2i = BattleSim.open_snap(g, g.ob_dx[b], g.ob_dy[b], MapGen.NAV_GROUND)
			for ty in TYPES:
				if type_only != "" and type_only != ty[0]:
					continue
				var rs: Array = []
				for sd in seeds:
					rs.append(_run(sc0, b, p, dp, ty, 7 + sd * 101))
				var line := _row(mp, st, ty, rs)
				lines.append(line)
				print(line)
				if check:
					_check(mp, st, ty, rs)
	if md != "":
		var f := FileAccess.open(md, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
	if check:
		if _bad.is_empty():
			print("bld_probe --check: PASS")
			quit(0)
		else:
			for x in _bad:
				print("FAIL ", x)
			print("bld_probe --check: FAIL (%d)" % _bad.size())
			quit(1)
		return
	quit(0)


func _scenario(mp: String) -> Dictionary:
	var sc: Dictionary
	if mp == "fort":
		sc = Scenarios.west_town(21, 1, 1, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	else:
		sc = Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	return sc


## The building: nearest the middle with a pitched roof (house) or a flat one (roof); the fort: nearest the fort's
## town gate (its gate 0). At least 10 firing places.
func _building(g, mp: String) -> int:
	var px: int = g.field_w / 2
	var py: int = g.field_h / 2
	if mp == "fort" and g.n_gates > 0:
		px = g.g_x[0]
		py = g.g_y[0]
	var best := -1
	var bd := 1 << 40
	for b in g.ob_ok.size():
		if g.ob_ok[b] == 0 or g.ob_sn[b] < 10:
			continue
		if mp == "house" and g.ob_flat[b] != 0:
			continue
		if mp == "roof" and g.ob_flat[b] == 0:
			continue
		var d := FM.approx_len(g.ob_dx[b] - px, g.ob_dy[b] - py)
		if d < bd:
			bd = d
			best = b
	return best


func _start(g, b: int, st: String) -> Vector2i:
	var oc := FM.cos_a(g.ob_face[b])
	var os := FM.sin_a(g.ob_face[b])
	var x := 0
	var y := 0
	match st:
		"front":
			x = g.ob_dx[b] + oc * 60 * M / FM.TRIG_ONE
			y = g.ob_dy[b] + os * 60 * M / FM.TRIG_ONE
		"back":
			x = g.ob_ix[b] - oc * 60 * M / FM.TRIG_ONE
			y = g.ob_iy[b] - os * 60 * M / FM.TRIG_ONE
		_:
			x = g.ob_ix[b] - os * 45 * M / FM.TRIG_ONE
			y = g.ob_iy[b] + oc * 45 * M / FM.TRIG_ONE
	return BattleSim.open_snap(g, x, y, MapGen.NAV_GROUND)


func _run(sc0: Dictionary, b: int, p: Vector2i, dp: Vector2i, ty: Array, sd: int) -> Dictionary:
	var sc: Dictionary = sc0.duplicate(true)
	var t := UT.index_of(str(ty[1]))
	var cnt: int = ty[2]
	var face := FM.atan2_a(dp.y - p.y, dp.x - p.x)
	sc["units"] = [Scenarios.unit(0, t, cnt, p.x / M, p.y / M, face),
		Scenarios.unit(1, UT.index_of("musketeers"), 40, dp.x / M, dp.y / M, 0)]
	var ai := str(ty[0]).begins_with("ai_")
	if ai:
		sc["ai_sides"] = [0]
	var sim := BattleSim.new()
	sim.setup(sc, sd)
	sim.queue_order({"tick": 1, "type": BattleSim.ORDER_OCCUPY, "unit": 1, "building": b})
	if not ai:
		sim.queue_order(BattleSim.make_fire_order(1, 0, 0))  # (no fire at will while they go in)
	while sim.tick < SETTLE:
		sim.step()
	var occ: int = sim.u_occ[1]
	var a0 := Vector2i(sim.u_ax[0], sim.u_ay[0])
	var am0: int = sim.u_ammo[0]
	var al0: int = sim.u_alive[1]
	var a_alive: int = sim.u_alive[0]
	var gun := str(ty[0]).begins_with("guns")
	var cn0 := _eng_ammo(sim)
	if not ai:
		if ty[0] == "gunsbld":
			sim.queue_order({"tick": sim.tick + 1, "type": BattleSim.ORDER_ATTACK, "unit": 0, "target": -1, "bld": b, "run": 0})
		else:
			sim.queue_order(BattleSim.make_attack_order(sim.tick + 1, 0, 1, 0))
	var walk := 0
	var lx := a0.x
	var ly := a0.y
	var door := 0
	var dmin := 1 << 30
	for k in LIMIT:
		sim.step()
		if k % 5 == 4:
			walk += FM.approx_len(sim.u_ax[0] - lx, sim.u_ay[0] - ly)
			lx = sim.u_ax[0]
			ly = sim.u_ay[0]
			var n := 0
			for q in sim.u_alive[0]:
				var i: int = sim.slot_soldier[sim.u_slot_base[0] + q]
				if FM.approx_len(sim.pos_x[i] - sim.ob_dx[b], sim.pos_y[i] - sim.ob_dy[b]) <= BattleSim.OCC_DOOR_R + M:
					n += 1
			door = maxi(door, n)
			dmin = mini(dmin, FM.approx_len(sim.u_cx[0] - sim.ob_dx[b], sim.u_cy[0] - sim.ob_dy[b]))
		if sim.u_alive[1] <= 0 or sim.u_alive[0] <= 0:
			break
	var note := ""
	if sim.has_method("attack_note"):
		note = sim.attack_note(0)
	return {"occ": 1 if occ == b + 1 and a_alive * 2 >= cnt else 0, "walk": walk, "spent": (cn0 - _eng_ammo(sim)) if gun else am0 - sim.u_ammo[0], "door": door,
		"lost": al0 - sim.u_alive[1], "dmin": dmin, "dend": FM.approx_len(sim.u_cx[0] - sim.ob_dx[b], sim.u_cy[0] - sim.ob_dy[b]),
		"note": note, "order": sim.u_order[0], "a0": a_alive, "aend": sim.u_alive[0]}


## Unit 0's engines' shot left (a battery's shots: its men's ammunition is not what an engine fires).
func _eng_ammo(sim) -> int:
	var n := 0
	for k in sim.u_neng[0]:
		n += sim.e_ammo[sim.u_eng0[0] + k]
	return n


func _row(mp: String, st: String, ty: Array, rs: Array) -> String:
	var occ := 0
	var walk := 0
	var spent := 0
	var storm := 0
	var lost := 0
	var stands := 0
	var dmin := 0
	var dend := 0
	var notes := {}
	for r in rs:
		occ += r["occ"]
		walk += r["walk"]
		spent += r["spent"]
		lost += r["lost"]
		dmin += r["dmin"]
		dend += r["dend"]
		if r["door"] >= 3:
			storm += 1
		if _stands(r):
			stands += 1
		if str(r["note"]) != "":
			notes[r["note"]] = true
	var n := maxi(rs.size(), 1)
	return "| %s | %s | %s | %d/%d | %.0f | %.0f, %.0f | %.1f | %d/%d | %.1f | %d/%d | %s |" % [mp, st, ty[0], occ, rs.size(),
		walk / float(M) / n, dmin / float(M) / n, dend / float(M) / n, spent / float(n), storm, rs.size(), lost / float(n),
		stands, rs.size(), ", ".join(PackedStringArray(notes.keys()))]


func _stands(r: Dictionary) -> bool:
	return r["walk"] < 3 * M and r["spent"] == 0 and r["door"] < 3


func _check(mp: String, st: String, ty: Array, rs: Array) -> void:
	var k: String = ty[0]
	if k.begins_with("ai_"):
		return
	var shooter := k == "musket" or k == "bow" or k == "skirm" or k == "guns" or k == "gunsbld"
	for i in rs.size():
		var r: Dictionary = rs[i]
		if r["occ"] == 0:
			print("note: %s %s %s seed %d: the occupants did not go in, or the attacker lost half its men before the order (not checked)" % [mp, st, k, i])
			continue
		if r["aend"] * 2 < r["a0"] and r["spent"] == 0 and r["lost"] == 0:
			print("note: %s %s %s seed %d: shot down before it fired (%d of %d men left; not checked)" % [mp, st, k, i, r["aend"], r["a0"]])
			continue
		if shooter and r["spent"] == 0 and r["lost"] == 0:
			_bad.append("%s %s %s seed %d: spent nothing (walked %.0f m, end %.0f m from the door)" % [mp, st, k, i,
				r["walk"] / float(M), r["dend"] / float(M)])
		elif not shooter and r["door"] < 3 and r["lost"] == 0:
			_bad.append("%s %s %s seed %d: never stormed (walked %.0f m, end %.0f m from the door)" % [mp, st, k, i,
				r["walk"] / float(M), r["dend"] / float(M)])
		if (k == "musket" or k == "skirm") and st == "back" and r["lost"] == 0:
			_bad.append("%s %s %s seed %d: no occupant lost" % [mp, st, k, i])
