extends SceneTree
## Men at a low wall kneel while they reload (docs/design/battle_sim.md "Men at a low wall kneel while they reload"; view only:
## SoldierLayer.kneel_at). A 24-man cover unit with firearms (West: buccaneers, reload 180 ticks) lies behind a field wall of low
## rocks 1.3 m high (tests/spot_probe.gd's fwall30 and fwall12: 12 m of wall with 24 men, the rest in rows behind) and fires at an enemy
## line 80 m off for 900 ticks after it has settled; kneel_at is asked for every man at every tick. Checks:
##  (a) at least half of the men at the wall kneel at some tick, and every kneeling man is at a low wall's slot (checked here by
##      scanning the grid, not by the layer's own test) between his shots;
##  (b) no man kneels at the tick of his own shot, within KNEEL_DOWN ticks after it, nor within KNEEL_UP ticks before his next one;
##  (c) a tall cover (the rock, 2.5 m), the same unit in the open in formation (u_cvb -1) and the men in the rows behind the wall
##      (fwall12) never kneel;
##  (d) the share of his time a man at the wall spends kneeling (printed with (r - 13) / r, the most a reloading man can);
##  (e) reads only: sim.state_hash() after the run is equal in two runs, one asking kneel_at every tick and one never asking;
##  (f) with kneel_on false: 0 at every tick;
##  (g) the time spent in kneel_at (total, per tick, per call) and how many times the wall test was computed.
##   godot --headless --path . -s tests/kneel_view_test.gd
const BattleSim := preload("res://sim/battle_sim.gd")
const Probe := preload("res://tests/spot_probe.gd")
const SL := preload("res://game/soldier_layer.gd")
const MapGen := preload("res://sim/mapgen.gd")
const FM := preload("res://sim/fixed_math.gd")
const M := 1024
const TICKS := 900
const SETTLE := 200
const BIG_HP := 1000000

var fails := 0
var probe


func _chk(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)


## A low covering cell (CS_H up to CS_LOW) within 1.6 m of the place toward the bearing, found by scanning the grid every 0.1 m.
func _wall_before(sim, p: Vector2i, b: int) -> bool:
	var fc := FM.cos_a(b)
	var fs := FM.sin_a(b)
	for q in range(0, 17):
		var d := q * 102
		var x := p.x + fc * d / FM.TRIG_ONE
		var y := p.y + fs * d / FM.TRIG_ONE
		if x < 0 or y < 0 or (x >> 11) >= sim.ob_w or (y >> 11) >= sim.ob_h:
			continue
		var c: int = (y >> 11) * sim.ob_w + (x >> 11)
		var k: int = sim.obs[c]
		if k == MapGen.C_OPEN:
			continue
		var top: int = sim._cell_top(c, k)
		if top >= sim.CS_H and top < sim.CS_LOW:
			return true
	return false


## One field: returns the run's numbers. ask: call kneel_at each tick (false: never); men: the unit's size (0: the case's); cvb_off: the
## unit's u_cvb forced to -1 each tick (the formation in the open).
func _field(case_name: String, men_n: int, ask: bool, cvb_off: bool, kn_on := true) -> Dictionary:
	var g: Dictionary = probe._geo(case_name)
	if men_n > 0:
		g["men"] = men_n
	var sim = probe._new_sim(g, "cov")
	var u := 0
	var men: PackedInt32Array = probe._men(sim, u)
	for o in sim.n_units:
		if sim.u_state[o] == BattleSim.U_READY:
			for i in probe._men(sim, o):
				sim.hp[i] = BIG_HP
	var ours := [0, 1]
	SL.kneel_on = kn_on
	SL.kn_wall_tests = 0
	var arrived := -1
	var shots := {}      # man -> shot ticks
	var last_rl := {}
	var code := {}       # man -> array of codes per measured tick (index t - t0)
	var wall_men := {}   # man -> ticks he was at a low wall's place (independent scan)
	var t0 := -1
	var us := 0
	var calls := 0
	var nonzero_off := 0
	for i in men:
		shots[i] = []
		last_rl[i] = sim.s_rl[i]
		code[i] = PackedInt32Array()
		wall_men[i] = 0
	var kn_by_tick := {}
	var max_cvb := -1
	for k in 4000:
		sim.step()
		probe._top_up(sim, ours)
		if cvb_off and sim.u_cvb[u] >= 0:
			sim.u_cvb[u] = -1
			sim.u_dirty[u] = 1
		max_cvb = maxi(max_cvb, sim.u_cvb[u])
		if arrived < 0 and sim.tick >= 4 and sim.u_order[u] == BattleSim.O_NONE:
			arrived = sim.tick
		for i in men:
			if sim.s_rl[i] != last_rl[i]:
				if sim.s_rl[i] == sim.tick - 0 or sim.s_rl[i] == sim.tick - 1 or sim.s_rl[i] >= last_rl[i]:
					shots[i].append(sim.s_rl[i])
				last_rl[i] = sim.s_rl[i]
		if arrived < 0 or sim.tick - arrived < SETTLE:
			continue
		if t0 < 0:
			t0 = sim.tick
		if sim.tick - t0 >= TICKS:
			break
		for i in men:
			var c := 0
			if ask:
				var a := Time.get_ticks_usec()
				c = SL.kneel_at(sim, u, i, sim.tick)
				us += Time.get_ticks_usec() - a
				calls += 1
				# (f) the same man with the switch off
				SL.kneel_on = false
				nonzero_off += 1 if SL.kneel_at(sim, u, i, sim.tick) != 0 else 0
				SL.kneel_on = kn_on
			code[i].append(c)
			if ask and sim.u_cvb[u] >= 0:
				var pl: Vector2i = probe._place(sim, u, i)
				var dpos := Vector2i(sim.pos_x[i], sim.pos_y[i]) - pl
				if dpos.length() <= 614 and _wall_before(sim, pl, sim.u_cvb[u]):
					wall_men[i] += 1
					if c != 0 and not _wall_before(sim, pl, sim.u_cvb[u]):
						pass
				if c != 0:
					kn_by_tick[sim.tick] = int(kn_by_tick.get(sim.tick, 0)) + 1
					if not (dpos.length() <= 614 and _wall_before(sim, pl, sim.u_cvb[u])):
						fails += 1
						print("FAIL ", case_name, ": man ", i, " kneels at tick ", sim.tick, " away from a low wall's place")
					if sim.sl_cvk[sim.u_slot_base[u] + probe._slot_of(sim, u, i)] != 0:
						fails += 1
						print("FAIL ", case_name, ": man ", i, " kneels at a tall cover's spot")
	return {"hash": sim.state_hash(), "men": men, "code": code, "shots": shots, "t0": t0, "us": us, "calls": calls,
		"nonzero_off": nonzero_off, "wall_men": wall_men, "wall_tests": SL.kn_wall_tests, "max_cvb": max_cvb,
		"reload": int(sim.t_m_reload[sim.u_type[u]]), "ticks": TICKS}


func _kneelers(r: Dictionary) -> int:
	var n := 0
	for i in r["men"]:
		for c in r["code"][i]:
			if c != 0:
				n += 1
				break
	return n


func _total(r: Dictionary) -> int:
	var n := 0
	for i in r["men"]:
		for c in r["code"][i]:
			if c != 0:
				n += 1
	return n


func _initialize() -> void:
	Engine.set_meta("spot_probe_lib", 1)
	probe = Probe.new()
	# (a), (b), (d), (g): the wall, 24 men along 30 m of field wall
	var w := _field("fwall30", 0, true, false)
	var men: PackedInt32Array = w["men"]
	var at_wall := 0
	for i in men:
		if int(w["wall_men"][i]) >= TICKS / 2:
			at_wall += 1
	var kn := _kneelers(w)
	var kn_wall := 0
	for i in men:
		if int(w["wall_men"][i]) >= TICKS / 2:
			for c in w["code"][i]:
				if c != 0:
					kn_wall += 1
					break
	print("wall (fwall30, %d men): men at a low wall's place %d, men who kneel at some tick %d (at the wall: %d), kneeling man-ticks %d, reload %d" % [
		men.size(), at_wall, kn, kn_wall, _total(w), w["reload"]])
	_chk(at_wall > 0, "some men stand at the wall")
	_chk(kn_wall * 2 >= at_wall, "at least half of the men at the wall kneel at some tick (%d of %d)" % [kn_wall, at_wall])
	# (b): against the shot ticks
	var bad_b := 0
	var kn_ticks := 0
	var ups := 0
	var downs := 0
	var t0: int = w["t0"]
	for i in men:
		var sh: Array = w["shots"][i]
		var cs: PackedInt32Array = w["code"][i]
		for q in cs.size():
			if cs[q] == 0:
				continue
			kn_ticks += 1
			var t := t0 + q
			var last := -1000000
			var nxt := 1000000
			for s in sh:
				if s <= t:
					last = maxi(last, s)
				else:
					nxt = mini(nxt, s)
			# the man's own shot was noted at the tick after it fired; compare with the tick s_rl holds
			if t - last < SL.KNEEL_DOWN or (nxt < 1000000 and nxt - t <= SL.KNEEL_UP):
				bad_b += 1
				if bad_b <= 5:
					print("  b: man %d tick %d last shot %d next %d code %d" % [i, t, last, nxt, cs[q]])
		for q in range(1, cs.size()):
			if cs[q] != 0 and cs[q - 1] == 0:
				downs += 1
			if cs[q] == 0 and cs[q - 1] != 0:
				ups += 1
	_chk(bad_b == 0, "no kneel at a man's own shot or within KNEEL_UP before his next (%d bad of %d kneeling man-ticks)" % [bad_b, kn_ticks])
	print("(b) kneeling man-ticks %d, times a man went down %d and came up %d, bad %d" % [kn_ticks, downs, ups, bad_b])
	# (d): the share of the time at the wall
	var share := 0.0
	var share_n := 0
	var fire_share := 0.0
	for i in men:
		if int(w["wall_men"][i]) < TICKS / 2:
			continue
		var k := 0
		for c in w["code"][i]:
			if c != 0:
				k += 1
		share += float(k) / float(TICKS)
		share_n += 1
		fire_share += float((w["shots"][i] as Array).size())
	share = share / maxf(share_n, 1)
	var r: int = w["reload"]
	print("(d) share of the 900 ticks a man at the wall spends kneeling: %.3f over %d men (a man who fires every reload: (r - 13) / r = %.3f with r %d; his shots in the run: %.1f on average of %.1f possible)" % [
		share, share_n, float(r - 13) / float(r), r, fire_share / maxf(share_n, 1), float(TICKS) / float(r)])
	_chk(share > 0.0, "men at the wall spend time kneeling")
	# (c): rows behind the wall (fwall12, 24 men: 12 m hold a dozen or so), a tall cover, formation in the open
	var rows := _field("fwall12", 0, true, false)
	var row_kn := 0
	var row_wall := 0
	var row_off := 0
	for i in rows["men"]:
		var any := false
		for c in rows["code"][i]:
			if c != 0:
				any = true
		if int(rows["wall_men"][i]) >= TICKS / 2:
			row_wall += 1
		else:
			row_off += 1
			if any:
				row_kn += 1
	print("(c) fwall12 (24 men): %d at the wall, %d not (rows behind, off the end); of those not at the wall %d kneel" % [row_wall, row_off, row_kn])
	_chk(row_off > 0, "fwall12 leaves men off the wall")
	_chk(row_kn == 0, "no man in a row behind the wall kneels")
	var rock := _field("rock", 0, true, false)
	print("(c) rock (tall cover, 2.5 m): men who kneel at some tick %d of %d, kneeling man-ticks %d" % [_kneelers(rock), (rock["men"] as PackedInt32Array).size(), _total(rock)])
	_chk(_total(rock) == 0, "no man at a tall cover kneels")
	var open := _field("fwall30", 0, true, true)
	print("(c) the same unit in formation in the open (u_cvb forced -1): men who kneel %d, kneeling man-ticks %d (u_cvb max %d)" % [_kneelers(open), _total(open), open["max_cvb"]])
	_chk(_total(open) == 0 and int(open["max_cvb"]) < 0, "no man in formation kneels")
	# (e) reads only: the hash with and without asking
	var quiet := _field("fwall30", 0, false, false)
	print("(e) sim.state_hash after %d ticks: asked every tick %d, never asked %d" % [TICKS, w["hash"], quiet["hash"]])
	_chk(w["hash"] == quiet["hash"], "kneel_at leaves the sim's hash as it was")
	# (f) the switch
	print("(f) kneel_on false: %d non-zero answers over %d calls" % [w["nonzero_off"], w["calls"]])
	_chk(int(w["nonzero_off"]) == 0, "kneel_on false answers 0 at every tick")
	var off := _field("fwall30", 0, true, false, false)
	_chk(_total(off) == 0, "kneel_on false: the run's codes are all 0 (%d)" % _total(off))
	SL.kneel_on = true
	# (g) the time
	var calls: int = w["calls"]
	var us: int = w["us"]
	print("(g) kneel_at: %d calls, %.1f ms in all, %.1f us a call, %.1f us a tick (24 men), the wall test computed %d times (slots: %d)" % [
		calls, us / 1000.0, float(us) / maxf(calls, 1), float(us) / TICKS, w["wall_tests"], men.size()])
	_chk(int(w["wall_tests"]) <= men.size() * 6, "the wall test is computed per slot place, not per call (%d times)" % w["wall_tests"])
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
