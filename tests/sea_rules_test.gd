extends SceneTree
## The three sea rules of 2026-11-16 (docs/design/sea.md "Sea battles: boarding together, the dead zone and the free
## broadside (as built, 2026-11-16)"), headless:
##   godot --headless --script res://tests/sea_rules_test.gd
## Pooled boarding: one brigantine alone on a galleon is thrown back by the DECK_BREAK_ATT rule, two together (the second
## joining the first's melee) are not; the first holds the rail while a friend coming to board is within POOL_M. The dead
## zone: a galleon's broadside never picks a sloop or a war canoe 30 m off, does at 100 m, and picks a brigantine at 30 m;
## her small arms cost a craft under her guns men, not hull. The free broadside: a galleon grappled on her port side
## fires her starboard broadside at another enemy; grappled on both sides she fires neither. A snapshot taken mid-
## boarding restores to the same hash and runs on to the same hash; two runs of a battle hash the same.

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")

var _ok := true


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	_pool()
	_dead_zone()
	_small_arms()
	_free_broadside()
	_snapshot()
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)


## A galleon at (1200, 800) heading east (sim angle 0: port is north, -y; starboard south, +y) and the given ships.
func _sim(others: Array, gal_crew := 100) -> SeaSim:
	var u: Array = [{"side": 1, "t": "galleon", "ck": "new_spain", "x": 1200, "y": 800, "head": 90, "crew": gal_crew}]
	for o in others:
		u.append(o)
	var sim := SeaSim.new()
	sim.setup({"sea": 1, "wind_deg": 0, "wind_str": 50, "ai_sides": [0, 0], "land": {"kind": 0}, "units": u}, 4242)
	for s in sim.n_units:
		sim.s_sail[s] = 0
		sim.s_spd[s] = 0
	return sim


## Ticks until the first EV_DECK_END (its d), at most n: [tick, d] or [-1, 0].
func _deck_end(sim: SeaSim, n: int) -> Array:
	var seen := sim.ev_n
	for i in n:
		sim.step()
		while seen < sim.ev_n:
			var e := seen % SeaSim.EV_CAP
			seen += 1
			if sim.ev_k[e] == SeaSim.EV_DECK_END:
				return [i, sim.ev_d[e]]
	return [-1, 0]


func _pool() -> void:
	var brig := func(y: int) -> Dictionary: return {"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": y, "head": 90}
	# The galleon at 80 % crew (240 men): one brigantine's party (67) is under 45 %, two (134) are over it.
	var one := _sim([brig.call(778)], 80)
	one._grapple(1, 0)
	var r1 := _deck_end(one, 40)
	_check(int(r1[1]) == 2 and int(r1[0]) <= 25, "one brigantine alone on a galleon is thrown back at once (%s)" % str(r1))
	var two := _sim([brig.call(778), brig.call(822)], 80)
	two._grapple(1, 0)
	two._join(2, 0, 1)
	var r2 := _deck_end(two, 40)
	_check(int(r2[0]) < 0 or int(r2[1]) != 2, "two brigantines pooled are not thrown back by the 45 %% rule (%s)" % str(r2))
	_check(two.s_join[2] == 1 or int(r2[0]) >= 0, "the second brigantine joined the first's melee")
	# Holding the rail: the first alongside, a friend under way to board her 100 m off.
	var hold := _sim([brig.call(778), {"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 900, "head": 0}], 80)
	hold._grapple(1, 0)
	hold.s_mode[2] = SeaSim.M_BOARD
	hold.s_tgt[2] = 0
	_check(hold._pool_coming(1, 0), "a friend 100 m off coming to board counts as coming (POOL_M %d m)" % SeaSim.POOL_M)
	hold.s_mode[2] = SeaSim.M_FREE
	_check(not hold._pool_coming(1, 0), "a friend not ordered to board does not")


func _dead_zone() -> void:
	for k in ["sloop", "war_canoe", "piragua"]:
		var near := _sim([{"side": 0, "t": k, "ck": "brethren", "x": 1200, "y": 830, "head": 90}])
		_check(near._pick_target(0, 1) == -1 and near.under_guns(0, 1), "a galleon's starboard broadside does not pick a %s 30 m off" % k)
		var far := _sim([{"side": 0, "t": k, "ck": "brethren", "x": 1200, "y": 900, "head": 90}])
		_check(far._pick_target(0, 1) == 1 and not far.under_guns(0, 1), "... and does at 100 m")
	var mid := _sim([{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 830, "head": 90}])
	_check(mid._pick_target(0, 1) == 1, "a brigantine at 30 m is still a target (middle class, no dead zone)")
	var gg := _sim([{"side": 0, "t": "galleon", "ck": "brethren", "x": 1200, "y": 840, "head": 90}])
	_check(gg._pick_target(0, 1) == 1, "a galleon at 40 m is a target for a galleon (equal classes)")
	_check(ST.dead_zone_m(ST.index_of("galleon"), ST.index_of("sloop")) == 60 and ST.dead_zone_m(ST.index_of("sloop"), ST.index_of("galleon")) == 0,
		"the dead zone is 60 m tall onto low, none the other way")
	for i in ST.ROWS.size():
		_check(ST.ROWS[i].has("deck"), "row %s states its deck class" % str(ST.ROWS[i]["key"]))


func _small_arms() -> void:
	var sim := _sim([{"side": 0, "t": "sloop", "ck": "brethren", "x": 1200, "y": 830, "head": 90}])
	var c0 := sim.s_crew[1]
	var h0 := sim.s_hull[1]
	for i in 5:
		sim._small_arms()
	_check(sim.s_crew[1] < c0 and sim.s_hull[1] == h0, "small arms cost the sloop under her guns crew (%d -> %d), not hull" % [c0, sim.s_crew[1]])
	_check(c0 - sim.s_crew[1] <= 25, "... modestly (%d men in 10 s from a full galleon crew)" % (c0 - sim.s_crew[1]))
	var far := _sim([{"side": 0, "t": "sloop", "ck": "brethren", "x": 1200, "y": 900, "head": 90}])
	far._small_arms()
	_check(far.s_crew[1] == far.s_crew0[1], "none at a sloop 100 m off")


func _broadsides_of(sim: SeaSim, s: int, n: int) -> Array:
	var out := [0, 0]
	var seen := sim.ev_n
	for i in n:
		sim.step()
		while seen < sim.ev_n:
			var e := seen % SeaSim.EV_CAP
			seen += 1
			if sim.ev_k[e] == SeaSim.EV_BROADSIDE and sim.ev_a[e] == s:
				out[sim.ev_b[e]] += 1
	return out


func _free_broadside() -> void:
	# A brigantine grapples her on the port side (north); another enemy brigantine lies 100 m to starboard.
	var sim := _sim([{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 778, "head": 90},
		{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 900, "head": 90}])
	sim._grapple(1, 0)
	var gm := sim._grap_sides()
	_check(gm[0] == 1 and sim.grap_side(0, 1) == 0, "the grapple is on her port side (mask %d)" % gm[0])
	var b := _broadsides_of(sim, 0, 5)
	_check(int(b[1]) == 1 and int(b[0]) == 0, "grappled to port she fires her starboard broadside at the other ship (%s)" % str(b))
	# Grappled on both sides: neither fires.
	var both := _sim([{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 778, "head": 90},
		{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 822, "head": 90},
		{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 950, "head": 90}])
	both._grapple(1, 0)
	both._join(2, 0, 1)
	_check(both._grap_sides()[0] == 3, "a ship boarded on both sides has both broadsides marked")
	var b2 := _broadsides_of(both, 0, 5)
	_check(int(b2[0]) + int(b2[1]) == 0, "... and fires neither (%s)" % str(b2))


func _snapshot() -> void:
	var mk := func() -> SeaSim:
		var s := _sim([{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 778, "head": 90},
			{"side": 0, "t": "brigantine", "ck": "brethren", "x": 1200, "y": 822, "head": 90},
			{"side": 0, "t": "sloop", "ck": "brethren", "x": 1150, "y": 840, "head": 90}], 80)
		s._grapple(1, 0)
		s._join(2, 0, 1)
		return s
	var a: SeaSim = mk.call()
	for i in 12:
		a.step()
	var blob := a.snapshot()
	var h_at := a.state_hash()
	for i in 200:
		a.step()
	var b: SeaSim = mk.call()
	_check(b.restore(blob) and b.state_hash() == h_at, "a snapshot mid-boarding restores to the same hash")
	for i in 200:
		b.step()
	_check(a.state_hash() == b.state_hash(), "... and runs on to the same hash (%d)" % a.state_hash())
	# Two runs of the owner's matchup (both sides AI) hash alike.
	var hs: Array = []
	for r in 2:
		var u: Array = []
		for k in ["brigantine", "brigantine", "brigantine", "brigantine", "sloop"]:
			u.append({"side": 0, "t": k, "ck": "brethren"})
		for k in ["galleon", "galleon"]:
			u.append({"side": 1, "t": k, "ck": "new_spain"})
		var sim := SeaSim.new()
		sim.setup({"sea": 1, "wind_deg": 90, "wind_str": 70, "ai_sides": [1, 1], "land": {"kind": 0}, "layout": "ns", "units": u}, 77)
		for i in 3000:
			sim.step()
		hs.append(sim.state_hash())
	_check(hs[0] == hs[1], "two runs of 4 brigantines and a sloop against 2 galleons hash alike")
