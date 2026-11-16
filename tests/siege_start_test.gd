extends SceneTree
## The besiegers' start (docs/design/siege_and_towns.md "The army starts behind its siege equipment (as built,
## 2026-11-16)"), headless, sim only:
##   godot --headless --script res://tests/siege_start_test.gd [-- --cases=w_fort,r_city_full]
## On West forts and towns, Rome walled cities (each equipment mix) and the fort set piece, in the deployment phase:
##  1. no piece of the attackers' lies under a unit's starting footprint;
##  2. every foot unit of theirs may take every piece of theirs (no "Another unit stands there", no "Outside your
##     deployment zone"), and the pieces taken one after another by fresh units never block the next;
##  3. the hand-over (the owner: "they can drop the mantlet and be picked up by another unit during deployment"):
##     a unit takes a piece (each kind, a mantlet never carried among them), drops it (where it stands, or after
##     carrying it 12 m along the row), goes back to its start, and another unit takes the piece; also with the
##     first unit moved away first;
##  4. no piece starts nearer the walls than the attackers' frontmost unit stood before the slide (the row is on
##     that line) and the army stands behind the row.
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const M := 1024
const KN := {1: "ladders", 2: "ram", 3: "wagon", 4: "tower", 9: "mantlet", 10: "poles"}
var A := {}
var ok := true

func _check(c: bool, what: String) -> void:
	if not c:
		print("FAIL ", what)
		ok = false

func _case(id: String) -> Dictionary:
	match id:
		"w_fort":
			return Scenarios.west_town(21, 1, 1, 1, Terrain.K_FLAT, MapGen.PAL_DRY, MapGen.CUL_LATIN, 1, {"ladders": 3, "ram": 1, "mantlets": 2})
		"w_fort_poles":
			return Scenarios.west_town(21, 1, 2, 1, Terrain.K_FLAT, MapGen.PAL_DRY, MapGen.CUL_LATIN, 1, {"poles": 2, "ladders": 2})
		"w_walled3":
			return Scenarios.west_town(33, 2, 3, 0, Terrain.K_ROLLING, MapGen.PAL_GREEN, MapGen.CUL_LATIN, 1, {"ladders": 3, "ram": 1, "mantlets": 4, "towers": 2})
		"r_city_l2":
			return Scenarios.siege_test(303, 2, 2, MapGen.PAL_ARID, Terrain.K_FLAT, 1, -1, MapGen.PLAN_RING, 0, {"ladders": 2})
		"r_city_l3rm2":
			return Scenarios.siege_test(303, 2, 2, MapGen.PAL_ARID, Terrain.K_FLAT, 1, -1, MapGen.PLAN_RING, 0, {"ladders": 3, "ram": 1, "mantlets": 2})
		"r_city_full":
			return Scenarios.siege_test(303, 2, 2, MapGen.PAL_ARID, Terrain.K_FLAT, 1, -1, MapGen.PLAN_RING, 0, {"ladders": 3, "ram": 1, "mantlets": 4, "towers": 2})
		"r_city_poles":
			return Scenarios.siege_test(303, 2, 2, MapGen.PAL_ARID, Terrain.K_FLAT, 1, -1, MapGen.PLAN_RING, 0, {"ladders": 2, "poles": 2})
		"r_castrum_full":
			return Scenarios.siege_test(505, 2, 3, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_CASTRUM, 0, {"ladders": 3, "ram": 1, "mantlets": 4, "towers": 2})
		"r_town_w1":
			return Scenarios.siege_test(202, 1, 1, MapGen.PAL_DRY, Terrain.K_ROLLING, 1, -1, MapGen.PLAN_RING, 0, {"ladders": 2, "ram": 1, "mantlets": 2})
		"fort_storm":
			return Scenarios.fort_storm(21)
	return {}

const CLSN := {0: "inf", 1: "pike", 2: "missile", 3: "cav", 4: "art"}
const ALL := ["w_fort", "w_fort_poles", "w_walled3", "r_city_l2", "r_city_l3rm2", "r_city_full", "r_city_poles", "r_castrum_full", "r_town_w1", "fort_storm"]

func _wall_d(sim, x: int, y: int) -> float:
	var segs: Array = sim.map_info["city"]["segs"]
	var p := Vector2(x, y) / float(M)
	var best := 1e9
	for sg in segs:
		var a := Vector2(int(sg[0]), int(sg[1]))
		var b := Vector2(int(sg[2]), int(sg[3]))
		var t := 0.0
		if a.distance_squared_to(b) > 0.0:
			t = clampf((p - a).dot(b - a) / a.distance_squared_to(b), 0.0, 1.0)
		best = minf(best, p.distance_to(a + (b - a) * t))
	return best

func _mk(id: String):
	var sc := _case(id)
	sc["deploy_time"] = -1
	sc["deploy_need"] = 3
	var sim = BattleSim.new()
	sim.setup(sc, 4242)
	return sim

func _att(sim) -> int:
	return 1 - sim.city_def

func _pieces(sim) -> Array:
	var out := []
	for q in sim.n_eq:
		if sim.q_side[q] == _att(sim) and sim.q_state[q] == BattleSim.Q_GROUND:
			out.append(q)
	return out

func _units(sim) -> Array:
	var out := []
	for u in sim.n_units:
		if sim.u_side[u] == _att(sim) and sim.u_state[u] == BattleSim.U_READY and sim.u_alive[u] > 0:
			out.append(u)
	return out

const CLASS_REF := ["Cavalry", "Engines", "Only men on foot", "A tower's engine", "Already carrying"]
func _class_refusal(r: String) -> bool:
	for c in CLASS_REF:
		if r.begins_with(c):
			return true
	return false

func _step(sim, n: int = 1) -> void:
	for i in n:
		sim.step()

func _order(sim, o: Dictionary) -> void:
	o["tick"] = sim.tick
	o["player"] = 0
	sim.queue_order(o)
	_step(sim)

func _run(id: String) -> void:
	var sim = _mk(id)
	var tag := id
	if sim.phase != BattleSim.PHASE_DEPLOY:
		print("CASE ", tag, " NO_DEPLOY")
		return
	var us := _units(sim)
	# 4. the row on the scenario's frontmost attacker's line, the army behind it
	var sc0 := _case(id)
	var fc := 0
	var fs := 0
	var f0 := -(1 << 40)
	for ud in sc0["units"]:
		if int(ud["side"]) == _att(sim) and int(ud.get("reserve", 0)) == 0 and UT.stat(int(ud["type"]), "fixed") == 0:
			fc = FM.cos_a(int(ud["facing"]))
			fs = FM.sin_a(int(ud["facing"]))
	for ud in sc0["units"]:
		if int(ud["side"]) == _att(sim) and int(ud.get("reserve", 0)) == 0 and UT.stat(int(ud["type"]), "fixed") == 0:
			f0 = maxi(f0, (int(ud["x_m"]) * M * fc + int(ud["y_m"]) * M * fs) / FM.TRIG_ONE)
	var pmin := 1 << 40
	var pmax := -(1 << 40)
	for q in _pieces(sim):
		var fq: int = (sim.q_x[q] * fc + sim.q_y[q] * fs) / FM.TRIG_ONE
		pmin = mini(pmin, fq)
		pmax = maxi(pmax, fq)
	var umax := -(1 << 40)
	for u in us:
		if UT.stat(sim.u_type[u], "fixed") == 0:
			umax = maxi(umax, (sim.u_ax[u] * fc + sim.u_ay[u] * fs) / FM.TRIG_ONE)
	_check(pmax <= f0 + 2 * M, "%s: no piece nearer the walls than the frontmost attacker stood (%d m over)" % [tag, (pmax - f0) / M])
	_check(umax < pmin, "%s: the army behind the row (front %d m behind it)" % [tag, (pmin - umax) / M])
	var front := 1e9
	var front_u := -1
	for u in us:
		if UT.stat(sim.u_type[u], "fixed") != 0:
			continue
		var d := _wall_d(sim, sim.u_ax[u], sim.u_ay[u])
		if d < front:
			front = d
			front_u = u
	var kd := {}
	for q in _pieces(sim):
		var k: String = KN.get(sim.q_kind[q], str(sim.q_kind[q]))
		var d := _wall_d(sim, sim.q_x[q], sim.q_y[q])
		if not kd.has(k):
			kd[k] = [d, d]
		kd[k] = [minf(kd[k][0], d), maxf(kd[k][1], d)]
	var ks := ""
	for k in kd:
		ks += " %s=%.0f-%.0f" % [k, kd[k][0], kd[k][1]]
	print("DIST ", tag, " army_front=%.0f m (unit %d) units=%d pieces=%d field=%dx%d |%s" % [front, front_u, us.size(), _pieces(sim).size(), sim.field_w / M, sim.field_h / M, ks])
	# 1. footprint: unit starting rectangles vs pieces
	var over := 0
	for q in _pieces(sim):
		for u in us:
			var c := FM.cos_a(sim.u_face[u])
			var s := FM.sin_a(sim.u_face[u])
			var dx: int = sim.q_x[q] - sim.u_ax[u]
			var dy: int = sim.q_y[q] - sim.u_ay[u]
			var fw := (dx * c + dy * s) / FM.TRIG_ONE
			var lt := (-dx * s + dy * c) / FM.TRIG_ONE
			if fw <= M and fw >= -sim.unit_depth(u) - M and absi(lt) <= sim.unit_half_width(u) + M:
				over += 1
	print("OVERLAP ", tag, " pieces under a unit's start footprint: ", over)
	_check(over == 0, tag + ": no piece under a unit's start footprint")
	# 2. pick table
	var tab := {}
	var bad := 0
	var elig := 0
	for q in _pieces(sim):
		var k: String = KN.get(sim.q_kind[q], "?")
		for u in us:
			var r: String = BattleSim.pickup_refusal(sim, u, q)
			if _class_refusal(r):
				continue
			elig += 1
			var key := "%s <- %s: %s" % [k, CLSN.get(sim.u_cls[u], str(sim.u_cls[u])), "accepted" if r == "" else r]
			tab[key] = int(tab.get(key, 0)) + 1
			if r != "":
				bad += 1
	var keys := tab.keys()
	keys.sort()
	for kk in keys:
		print("PICK ", tag, " ", kk, " x", tab[kk])
	print("PICKSUM ", tag, " eligible attempts=", elig, " refused=", bad)
	_check(bad == 0 and elig > 0, tag + ": every foot unit may take every piece")
	# 3. sequential: each piece by a fresh unit, the rest checked after each pick
	var used := {}
	var seq_bad := 0
	var seq_log := ""
	for q in _pieces(sim):
		var taker := -1
		for u in us:
			if not used.has(u) and sim.u_carry[u] < 0 and BattleSim.pickup_refusal(sim, u, q) == "":
				taker = u
				break
		if taker < 0:
			var only_cls := true
			for u in us:
				if not used.has(u) and not _class_refusal(BattleSim.pickup_refusal(sim, u, q)):
					only_cls = false
			if only_cls:
				seq_log += " q%d(%s):no fresh foot unit left" % [q, KN.get(sim.q_kind[q], "?")]
				continue
			seq_bad += 1
			var why := {}
			for u in us:
				if not used.has(u):
					why[BattleSim.pickup_refusal(sim, u, q)] = 1
			seq_log += " q%d(%s):NOTAKER%s" % [q, KN.get(sim.q_kind[q], "?"), str(why.keys())]
			continue
		_order(sim, {"type": BattleSim.ORDER_PICKUP, "unit": taker, "equip": q, "run": 0})
		if sim.u_carry[taker] != q:
			seq_bad += 1
			seq_log += " q%d:notpicked" % q
		used[taker] = true
	print("SEQ ", tag, " pieces=", _pieces(sim).size() + used.size(), " failures=", seq_bad, seq_log)
	_check(seq_bad == 0, tag + ": pieces taken one after another never block the next")
	# 4. hand-over: for each kind once (fresh battle each): A picks, drops; B picks. Variants: A stays (rule), A moved away
	var done := {}
	var sim0 = _mk(id)
	for q in _pieces(sim0):
		var k: String = KN.get(sim0.q_kind[q], "?")
		if done.has(k):
			continue
		done[k] = true
		for variant in ["drop", "drop_moveA", "carry_place_drop"]:
			var s2 = _mk(id)
			var u2 := _units(s2)
			var ua := -1
			var ub := -1
			for u in u2:
				if BattleSim.pickup_refusal(s2, u, q) == "":
					if ua < 0:
						ua = u
					elif ub < 0 and true:
						ub = u
			if ua < 0 or ub < 0:
				_check(false, "%s: two units that may take the %s" % [tag, k])
				continue
			var sx: int = s2.u_ax[ua]
			var sy: int = s2.u_ay[ua]
			var qx0: int = s2.q_x[q]
			var qy0: int = s2.q_y[q]
			_order(s2, {"type": BattleSim.ORDER_PICKUP, "unit": ua, "equip": q, "run": 0})
			var okA: bool = s2.u_carry[ua] == q
			if variant == "carry_place_drop":
				# A walks the piece 12 m to its right along the band before dropping it
				var c := FM.cos_a(s2.u_face[ua])
				var sn := FM.sin_a(s2.u_face[ua])
				_order(s2, {"type": BattleSim.ORDER_PLACE, "unit": ua, "x": s2.u_ax[ua] - sn * 12 * M / FM.TRIG_ONE, "y": s2.u_ay[ua] + c * 12 * M / FM.TRIG_ONE, "facing": s2.u_face[ua]})
			var ax_c: int = s2.u_ax[ua]
			var ay_c: int = s2.u_ay[ua]
			_order(s2, {"type": BattleSim.ORDER_DROP, "unit": ua})
			var dropped: bool = s2.u_carry[ua] < 0 and s2.q_state[q] == BattleSim.Q_GROUND
			var land := "piece at (%+.1f, %+.1f) m from its start spot, dropper %s" % [(s2.q_x[q] - qx0) / float(M), (s2.q_y[q] - qy0) / float(M),
				"back at its start" if s2.u_ax[ua] == sx and s2.u_ay[ua] == sy else ("stayed on the piece" if s2.u_ax[ua] == ax_c and s2.u_ay[ua] == ay_c else "elsewhere")]
			var dz: Vector3i = BattleSim.deploy_clamp(s2, s2.u_side[ua], s2.q_x[q], s2.q_y[q])
			var inz: bool = dz.z != 0 and dz.x == s2.q_x[q] and dz.y == s2.q_y[q]
			if variant == "drop_moveA":
				_order(s2, {"type": BattleSim.ORDER_PLACE, "unit": ua, "x": s2.u_ax[ua], "y": s2.u_ay[ua] + 30 * M * (1 if FM.sin_a(s2.u_face[ua]) < 0 else -1), "facing": s2.u_face[ua]})
			var rb: String = BattleSim.pickup_refusal(s2, ub, q)
			_order(s2, {"type": BattleSim.ORDER_PICKUP, "unit": ub, "equip": q, "run": 0})
			var okB: bool = s2.u_carry[ub] == q
			_check(okA and dropped and inz and rb == "" and okB, "%s: hand-over of the %s (%s)" % [tag, k, variant])
			print("HAND ", tag, " ", k, " ", variant, ": A picks ", "ok" if okA else "REFUSED", ", drop ", "ok" if dropped else "REFUSED",
				" (", land, ", in zone ", inz, "), B: ", "accepted" if rb == "" else rb, " -> ", "carries it" if okB else "NOT PICKED")

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := (a as String).substr(2).split("=", true, 1)
		A[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var cases: Array = ALL if not A.has("cases") else Array(str(A["cases"]).split(","))
	for id in cases:
		_run(str(id))
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
