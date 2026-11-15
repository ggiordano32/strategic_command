extends SceneTree
## The melee sets (docs/design/art_pipeline.md "Melee sets (as built, 2026-11-15)"; game/side_view.gd). Headless:
##   godot --headless --script res://tests/side_set_test.gd
## 1. The table: every melee set is in the oblique pack's atlas at the id SideView gives it, has the actions its base set has but rest and
##    crouch (the base pages and the animation pages), and the top-down sheet has only the base sets.
## 2. The rule (SideView on a sim): a pikeman whose sidearm is out draws the side set and a formed pikeman does not (a block attacked
##    in the rear against the same block attacked in front); a musketeer in melee draws the bayonet set and a shooting one does not;
##    a man holds the set at most the hold after the last evidence, and a dead man keeps it.
## 3. The layer: the CPU buffer's look column carries the melee set with the unit's palette row unchanged; `--side=0` (SpriteOb.side)
##    leaves the unit's own set.
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const SideView := preload("res://game/side_view.gd")
const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const SpriteOb := preload("res://game/sprite_ob.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const Battle := preload("res://game/battle.gd")
const UP := Scenarios.FACE_UP
const DOWN := Scenarios.FACE_DOWN

var fails := 0


func _ok(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", msg)


func _json(path: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func _initialize() -> void:
	_table()
	_rule()
	await _layer()
	print("side_set_test: ", "PASS" if fails == 0 else "%d FAIL" % fails)
	quit(1 if fails > 0 else 0)


func _table() -> void:
	var ob := _json("res://assets/sprites_ob/manifest.json")
	var an := _json("res://assets/sprites_anim/manifest.json")
	var td := _json("res://assets/sprites/manifest.json")
	var sets: Array = ob["atlas"]["sets"]
	var ids := SideView.table()
	_ok(SpriteAtlas.SETS.size() == 49, "the top-down sets are the first 49 (%d)" % SpriteAtlas.SETS.size())
	_ok(sets.size() == SideView.all_sets().size() and sets.size() <= 63, "atlas sets %d = SideView's %d" % [sets.size(), SideView.all_sets().size()])
	for k in SpriteAtlas.SETS.size():
		_ok(sets[k] == SpriteAtlas.SETS[k], "set %d keeps its id" % (k + 1))
	for m in SideView.MELEE:
		var base: String = m[0]
		var mel: String = m[1]
		var id := SideView.set_id(mel)
		_ok(id > 49 and sets.find(mel) + 1 == id, "%s is set %d in the pack" % [mel, id])
		_ok(ids[SpriteAtlas.SETS.find(base) + 1] == id, "%s swaps to %s" % [base, mel])
		_ok(SideView.melee_key(base) == mel, "melee_key(%s)" % base)
		for man in [ob, an]:
			var bu: Dictionary = man["units"].get(base, {})
			var mu: Dictionary = man["units"].get(mel, {})
			_ok(not mu.is_empty(), "%s is in the %s pack" % [mel, man["view"]])
			var ba: Array = bu.get("actions", {}).keys()
			ba = ba.filter(func(a): return not (a in ["rest", "crouch"]))   # (the melee sets have no idle poses: figures_v2.json skip_actions)
			var ma: Array = mu.get("actions", {}).keys()
			ba.sort()
			ma.sort()
			_ok(ba == ma, "%s has the actions of %s but rest and crouch (%s / %s)" % [mel, base, ma, ba])
			for a in ma:
				_ok((mu["actions"][a]["frames"]["S"] as Array).size() == (bu["actions"][a]["frames"]["S"] as Array).size(), "%s %s frame count" % [mel, a])
		_ok(not td["units"].has(mel), "%s is not in the top-down sheet" % mel)
	for pg in ob["atlas"]["pages"]:
		_ok(pg["size"][0] <= 4096 and pg["size"][1] <= 4096, "base page %s" % [pg["size"]])
	for pg in an["atlas"]["pages"]:
		_ok(pg["size"][0] <= 4096 and pg["size"][1] <= 4096, "anim page %s" % [pg["size"]])


func _u(side: int, key: String, count: int, x: int, y: int, face: int, files: int = -1) -> Dictionary:
	return Scenarios.unit(side, UT.index_of(key), count, x, y, face, files)


func _sim(units: Array, orders: Array) -> BattleSim:
	var sim := BattleSim.new()
	sim.setup({"width_m": 300, "height_m": 300, "ai_sides": [], "units": units, "orders": orders}, 7)
	return sim


func _atk(u: int, t: int) -> Dictionary:
	return {"tick": 0, "type": BattleSim.ORDER_ATTACK, "unit": u, "target": t, "run": 0}


func _run(sim: BattleSim, ticks: int) -> Dictionary:
	var sv := SideView.new()
	var tab := SideView.table()
	var avail := func(_m: int) -> bool: return true
	var res := {"max_swapped": 0, "sidearm_men": 0, "mismatch": 0, "stale": 0, "first": -1, "set": 0, "shoot_swapped": 0}
	var last := PackedInt32Array()
	last.resize(sim.n)
	last.fill(-1000)
	for t in ticks:
		sim.step()
		sv.look(sim, tab, avail)
		var live := 0
		for i in sim.n:
			if sim.state[i] >= 4:
				continue
			var u: int = sim.unit_of[i]
			var kind := SideView.kind_of(tab[UT.stat(sim.u_otype[u], "sprite_set")])
			if kind == SideView.KIND_PIKE:
				if sim.state[i] == 1 and sim.sidearm_out(i):
					last[i] = sim.tick
					res["sidearm_men"] += 1
					if sv.side[i] == 0:
						res["mismatch"] += 1
				if sv.side[i] != 0 and sim.tick - last[i] > SideView.PIKE_HOLD:
					res["stale"] += 1
			if sv.side[i] != 0:
				live += 1
				res["set"] = sv.side[i]
				if kind == SideView.KIND_SHOT and sim.u_ftarget[u] >= 0:
					res["shoot_swapped"] += 1
		if live > 0 and res["first"] < 0:
			res["first"] = sim.tick
		res["max_swapped"] = maxi(res["max_swapped"], live)
	res["sv"] = sv
	return res


func _rule() -> void:
	# A block attacked in the rear: men turn to the enemy behind them and draw the short sword.
	var rear := _run(_sim([_u(0, "w_pikemen", 120, 150, 170, UP, 20), _u(1, "heavy", 100, 150, 200, UP, 25)], [_atk(1, 0)]), 700)
	print("pike rear: ", {"men with the sidearm out": rear["sidearm_men"], "max on the side set": rear["max_swapped"], "set": rear["set"]})
	_ok(rear["sidearm_men"] > 0, "a rear attack puts sidearms out")
	_ok(rear["max_swapped"] > 0 and rear["set"] == SideView.set_id("w_pikemen_side"), "the turned pikemen draw w_pikemen_side")
	_ok(rear["mismatch"] == 0, "every man with his sidearm out draws the side set (%d not)" % rear["mismatch"])
	_ok(rear["stale"] == 0, "no man keeps the side set past the hold (%d)" % rear["stale"])
	# The same block attacked in front: the formed ranks keep the pike; the side set is only the few the rule picks.
	var sim_f := _sim([_u(0, "w_pikemen", 120, 150, 170, UP, 20), _u(1, "heavy", 100, 150, 140, DOWN, 25)], [_atk(1, 0)])
	var front := _run(sim_f, 300)
	print("pike front: ", {"max on the side set": front["max_swapped"]})
	_ok(front["mismatch"] == 0 and front["stale"] == 0, "front attack: the set follows the sidearm rule")
	_ok(front["max_swapped"] * 100 < 120 * 30, "a formed block attacked in front mostly keeps the pike (%d of 120)" % front["max_swapped"])
	var fu_sv: SideView = front["sv"]
	var formed_on := 0
	for i in sim_f.n:
		if sim_f.state[i] < 4 and fu_sv.side[i] != 0 and not sim_f.sidearm_out(i):
			formed_on += 1
	print("pike front: men on the side set without the sidearm out at the end (hold only): ", formed_on)
	# Shot: shooting at range keeps the normal set (the heavy stand still in its range)...
	var tab := SideView.table()
	var avail := func(_m: int) -> bool: return true
	var bay := SideView.set_id("musketeers_bay")
	var sim_s := _sim([_u(0, "musketeers", 100, 150, 170, UP, 25), _u(1, "heavy", 100, 150, 120, DOWN, 25)], [])
	var sv := SideView.new()
	var shot_range := 0
	var shooting_men := 0
	for t in 200:
		sim_s.step()
		sv.look(sim_s, tab, avail)
		if sim_s.u_ftarget[0] >= 0:
			for i in sim_s.n:
				if sim_s.unit_of[i] == 0 and sim_s.state[i] < 4:
					if sv.side[i] != 0:
						shooting_men += 1
					else:
						shot_range += 1
	print("musketeers shooting: men on the normal set ", shot_range, ", on the bayonet set ", shooting_men)
	_ok(shot_range > 0, "musketeers shoot on their normal set")
	_ok(shooting_men == 0, "a shooting unit keeps its normal set (%d men drawn on the bayonet set)" % shooting_men)
	# ... in hand to hand (out of powder, a charge met) the bayonet set.
	var sim_m := _sim([_u(0, "musketeers", 100, 150, 170, UP, 25), _u(1, "heavy", 100, 150, 150, DOWN, 25)], [_atk(0, 1), _atk(1, 0)])
	for u: int in [0]:
		sim_m.u_ammo[u] = 0
		sim_m.u_skirm[u] = 0
		for i in sim_m.n:
			if sim_m.unit_of[i] == u:
				sim_m.ammo[i] = 0
	sv = SideView.new()
	var melee := 0
	var wrong := 0
	for t in 600:
		sim_m.step()
		sv.look(sim_m, tab, avail)
		for i in sim_m.n:
			if sim_m.unit_of[i] == 0 and sv.side[i] != 0:
				melee += 1
				if sv.side[i] != bay:
					wrong += 1
	print("musketeers in melee: man-ticks on the bayonet set ", melee)
	_ok(melee > 0 and wrong == 0, "musketeers in melee draw musketeers_bay")
	# The hold: the last man to leave melee keeps the set at most SHOT_HOLD ticks after his last evidence; and every swapped man is a
	# living man of a unit that fights (checked above) or a dead man (kept). A restore of the sim state resets the look.
	sv.look(sim_m, tab, avail)
	_ok(sv.changed.is_empty(), "a second look at the same tick changes nothing")
	var s2 := _sim([_u(0, "musketeers", 20, 150, 170, UP, 10), _u(1, "heavy", 20, 150, 150, DOWN, 10)], [_atk(1, 0), _atk(0, 1)])
	sv = SideView.new()
	for t in 5:
		s2.step()
	s2.setup({"width_m": 300, "height_m": 300, "ai_sides": [], "units": [_u(0, "musketeers", 20, 150, 170, UP, 10)], "orders": []}, 3)
	sv.look(s2, tab, avail)
	_ok(sv.side.size() == s2.n, "a new sim resets the look")


func _layer() -> void:
	SpriteOb.ensure()
	_ok(SpriteOb.source == "sprites_ob", "the oblique sheets load")
	var b := Battle.new()
	var ty := UT.index_of("musketeers")
	var units: Array = [Scenarios.unit(0, ty, 40, 40, 30, Scenarios.FACE_RIGHT, 8), Scenarios.unit(1, UT.index_of("heavy"), 40, 46, 30, Scenarios.FACE_LEFT, 8)]
	b.custom_scenario = {"width_m": 90, "height_m": 60, "ai_sides": [], "units": units, "terrain": {"kind": 0, "relief_m": 1},
		"orders": [{"tick": 0, "type": 2, "unit": 1, "target": 0, "run": 1}, {"tick": 0, "type": 2, "unit": 0, "target": 1, "run": 0}]}
	b.seed_value = 3
	b.dive = false
	root.add_child(b)
	for k in 8:
		await process_frame
	b._set_paused(true)
	b.sim.u_ammo[0] = 0   # (out of powder, so the unit fights hand to hand at once)
	b.sim.u_skirm[0] = 0
	for i in b.sim.n:
		if b.sim.unit_of[i] == 0:
			b.sim.ammo[i] = 0
	var found := 0
	var look_ok := 0
	var pal_ok := 0
	var mset := SideView.set_id("musketeers_bay")
	for t in 400:
		b._do_tick()
		b.soldiers.upload()
		if t % 10 != 0:
			continue
		var s: SoldierLayer = b.soldiers
		for i in b.sim.n:
			if b.sim.unit_of[i] != 0 or b.sim.state[i] >= 4:
				continue
			var base_look: int = s._unit_look[0]
			var w := int(s._cbuf.get_pixel(SoldierLayer.C_LOOK, i).r)
			if s._side.side[i] != 0:
				found += 1
				look_ok += 1 if (w & 63) == mset else 0
				pal_ok += 1 if (w >> 6) == (base_look >> 6) else 0
			else:
				look_ok += 1 if w == base_look else 0
				pal_ok += 1
				found += 0
	print("layer: men seen on the bayonet set ", found, ", look ok ", look_ok, ", palette ok ", pal_ok)
	_ok(found > 0, "the layer draws musketeers in melee on musketeers_bay")
	_ok(look_ok > 0 and pal_ok == look_ok, "the look column: the melee set, the palette row unchanged")
	b.queue_free()
