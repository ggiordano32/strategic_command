extends SceneTree
## The sea battle's start formation and deployment (2026-11-12; docs/design/sea.md "Ship collisions and the sea deployment
## (as built, 2026-11-12)"), headless:
##   godot --headless --script res://tests/sea_deploy_test.gd [-- --quick]
## Start: for 4 to 40 ships a side (mixed classes) on every sea map (open water, four islands, ten coasts, the layouts
## "ns", "we", "gauge0", "gauge1"): no two ships of a side nearer than a hull and a half, no hulls touching, no land or
## shoal within 50 m, none within 90 m of an edge, the fleets START_APART_M apart, and depth: a fleet too wide for half
## the field forms ranks (the line in front, the light ships and dugouts behind). Deployment: the phase holds the clock
## and the ships, O_PLACE is clamped into the side's zone and onto clear water off other hulls, refused outside the phase
## and for a ship of the enemy's zone; other orders wait for the battle; Ready ends it, the countdown ends it, no countdown
## (-1) waits, both sides AI end it at once; the formation places; twice the same run hashes the same; a restore mid-
## deployment hashes alike; the battle AI engages after it.

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const CP := preload("res://tests/contact_probe.gd")

var _ok := true


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	_start()
	_deploy()
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)


func _start() -> void:
	var quick := "--quick" in OS.get_cmdline_user_args()
	var maps: Array = [{"kind": 0}]
	for m in 4:
		maps.append({"kind": 1, "mseed": 11 + m * 7})
	for c in CP.COASTS:
		var d := 0
		for i in c:
			d |= 1 << int(i)
		maps.append({"kind": 2, "dirs": d})
	var probe = CP.new()
	var sizes: Array = [4, 12, 40] if quick else [4, 8, 12, 20, 30, 40]
	for n: int in sizes:
		var agg := {"lay": 0, "near": 0, "touch": 0, "land": 0, "edge": 0, "apart": 1 << 30, "front": 0, "depth": 0}
		var mi := 0
		for mp: Dictionary in maps:
			for lay: String in ["ns", "we", "gauge0", "gauge1"]:
				mi += 1
				var units: Array = []
				for side in 2:
					for i in n:
						units.append({"side": side, "t": CP._key(i + side * 5, mi)})
				var land := mp.duplicate()
				land["mseed"] = int(mp.get("mseed", mi * 31))
				var scn := {"sea": 1, "wind_deg": 60 + mi * 17 % 60, "wind_str": 70, "ai_sides": [1, 1], "land": land,
					"layout": lay, "units": units}
				var sim := SeaSim.new()
				sim.setup(scn, mi)
				probe._start_check(sim, agg)
				agg["lay"] += 1
		_check(agg["near"] == 0 and agg["touch"] == 0 and agg["land"] == 0 and agg["edge"] == 0 and int(agg["apart"]) >= SeaSim.START_APART_M - 150,
			"%d ships a side on %d maps: %d pairs within 1.5 hulls, %d touching, %d by land or shoal, %d at an edge, the fleets %d m apart at least" % [
			n, agg["lay"], agg["near"], agg["touch"], agg["land"], agg["edge"], agg["apart"]])
	# Depth: 30 frigates on open water ("ns", 2,400 m across) form ranks, the line in front.
	var u: Array = []
	for i in 30:
		u.append({"side": 0, "t": "frigate" if i < 20 else ("sloop" if i < 25 else "war_canoe")})
	u.append({"side": 1, "t": "frigate"})
	var sim2 := SeaSim.new()
	sim2.setup({"sea": 1, "ai_sides": [1, 1], "layout": "ns", "units": u, "land": {"kind": 0}}, 3)
	var ys := {}
	var lo := 1 << 30
	var hi := -(1 << 30)
	for s in 30:
		ys[sim2.s_y[s] / SeaSim.U / 10] = true
		lo = mini(lo, sim2.s_x[s] / SeaSim.U)
		hi = maxi(hi, sim2.s_x[s] / SeaSim.U)
	var front_y := 1 << 30
	var back_y := -(1 << 30)
	for s in 30:
		var y: int = sim2.s_y[s] / SeaSim.U
		if s < 20:
			front_y = mini(front_y, y)
		else:
			back_y = maxi(back_y, y)
	_check(ys.size() >= 3 and hi - lo <= sim2.field_w * 55 / 100 and front_y < back_y,
		"depth: 30 ships form %d ranks %d m across (the field %d), the frigates in front (y %d), the light ships behind (y %d)" % [
		ys.size(), hi - lo, sim2.field_w, front_y, back_y])


func _scn(dt: int, ai: Array) -> Dictionary:
	var u: Array = []
	for side in 2:
		for i in 6:
			u.append({"side": side, "t": ["frigate", "sloop", "brigantine"][i % 3]})
	return {"sea": 1, "wind_deg": 90, "wind_str": 80, "ai_sides": ai, "layout": "ns", "units": u, "deploy_time": dt,
		"land": {"kind": 0, "mseed": 5}}


func _deploy() -> void:
	var sim := SeaSim.new()
	sim.setup(_scn(30, [0, 1]), 9)
	var x0 := sim.s_x.duplicate()
	var h0 := sim.state_hash()
	for i in 50:
		sim.step()
	_check(sim.phase == SeaSim.PH_DEPLOY and sim.tick == 0 and sim.s_x == x0 and sim.deploy_secs_left() == 25,
		"deploying: the clock holds at 0, no ship moves, 25 s left after 50 steps")
	# A placement in the zone, one beyond it (clamped), one onto another ship (moved off her).
	sim.queue_order({"type": SeaSim.O_PLACE, "unit": 0, "x": 1000, "y": 1200, "facing": 0})
	sim.queue_order({"type": SeaSim.O_PLACE, "unit": 2, "x": 1000, "y": 300, "facing": -1})
	sim.queue_order({"type": SeaSim.O_PLACE, "unit": 4, "x": 1000, "y": 1200, "facing": -1})
	sim.queue_order({"type": SeaSim.O_SAIL, "unit": 0, "x": 1000, "y": 200})
	sim.step()
	var p0 := Vector2i(sim.s_x[0] / SeaSim.U, sim.s_y[0] / SeaSim.U)
	var p2 := Vector2i(sim.s_x[2] / SeaSim.U, sim.s_y[2] / SeaSim.U)
	var p4 := Vector2i(sim.s_x[4] / SeaSim.U, sim.s_y[4] / SeaSim.U)
	var lim := (ST.stat(sim.s_type[0], "len") + ST.stat(sim.s_type[4], "len")) * 75 / 100
	_check(p0 == Vector2i(1000, 1200) and sim.heading(0) == 0, "O_PLACE in the zone: there, facing as ordered (%s)" % p0)
	_check(sim.in_zone(0, p2.x, p2.y) and absi(p2.y - (800 + SeaSim.START_APART_M / 2)) <= 2, "O_PLACE beyond the zone: clamped to its edge (%s)" % p2)
	_check(Vector2(p4).distance_to(Vector2(p0)) >= lim - 1, "O_PLACE onto another ship: moved off her (%s, %d m)" % [p4, int(Vector2(p4).distance_to(Vector2(p0)))])
	_check(sim.pending_orders.size() == 1 and sim.s_mode[0] == SeaSim.M_FREE, "a sail order given while deploying waits for the battle")
	sim.queue_order({"type": SeaSim.O_PLACE, "unit": 6, "x": 1000, "y": 1300, "facing": 0})
	sim.step()
	_check(sim.in_zone(1, sim.s_x[6] / SeaSim.U, sim.s_y[6] / SeaSim.U), "a ship of the other side placed in our zone: clamped into her own (y %d)" % (sim.s_y[6] / SeaSim.U))
	_check(sim.state_hash() != h0, "the placements move the hash")
	# A restore mid-deployment hashes alike and runs on alike.
	var cp := SeaSim.new()
	cp.setup(_scn(30, [0, 1]), 9)
	_check(cp.restore(sim.snapshot()) and cp.state_hash() == sim.state_hash(), "a restore mid-deployment hashes alike")
	sim.queue_order({"type": SeaSim.O_READY, "who": 0})
	cp.queue_order({"type": SeaSim.O_READY, "who": 0})
	for i in 300:
		sim.step()
		cp.step()
	_check(sim.phase == SeaSim.PH_BATTLE and sim.tick > 250 and sim.s_mode[0] != SeaSim.M_FREE and sim.state_hash() == cp.state_hash(),
		"Ready ends it: the battle runs (tick %d), the waiting order applied (mode %d), the restored copy alike" % [sim.tick, sim.s_mode[0]])
	# The countdown ends it; no countdown waits; both sides AI end it at once.
	var c := SeaSim.new()
	c.setup(_scn(5, [0, 1]), 9)
	var n := 0
	while c.phase == SeaSim.PH_DEPLOY and n < 200:
		c.step()
		n += 1
	_check(n == 50 and c.tick == 0, "the countdown (5 s) ends the deployment after %d steps" % n)
	var w := SeaSim.new()
	w.setup(_scn(-1, [0, 1]), 9)
	for i in 3000:
		w.step()
	_check(w.phase == SeaSim.PH_DEPLOY and w.deploy_secs_left() == -1, "no countdown (-1): it waits for Ready")
	var a := SeaSim.new()
	a.setup(_scn(60, [1, 1]), 9)
	a.step()
	_check(a.phase == SeaSim.PH_BATTLE, "both sides AI: the deployment ends at once")
	# The formations: every place in the zone, a hull and a half apart.
	var f := SeaSim.new()
	f.setup(_scn(60, [0, 1]), 9)
	var mine := [0, 1, 2, 3, 4, 5]
	for kind in ["lines", "abreast", "ahead"]:
		var pl: Array = f.form_places(mine, kind, 0, 1200, 1250)
		var good := pl.size() == mine.size()
		for i in pl.size():
			for j in range(i + 1, pl.size()):
				var d := Vector2(int(pl[i][0]), int(pl[i][1])).distance_to(Vector2(int(pl[j][0]), int(pl[j][1])))
				good = good and d >= 40.0
		for i in mine.size():
			f.queue_order({"type": SeaSim.O_PLACE, "unit": mine[i], "x": int(pl[i][0]), "y": int(pl[i][1]), "facing": int(pl[i][2])})
		f.step()
		for s: int in mine:
			good = good and f.in_zone(0, f.s_x[s] / SeaSim.U, f.s_y[s] / SeaSim.U)
		_check(good, "the formation %s: places apart, every ship placed in the zone" % kind)
	# Twice the same run hashes the same; the AI engages after the deployment.
	var hs: Array = []
	var bs: Array = []
	for r in 2:
		var b := SeaSim.new()
		b.setup(_scn(10, [0, 1]), 21)
		b.queue_order({"type": SeaSim.O_PLACE, "unit": 2, "x": 900, "y": 1250, "facing": 0})
		for i in 2600:
			b.step()
		hs.append(b.state_hash())
		bs.append(int(b.stats["broadsides"]))
	_check(hs[0] == hs[1], "twice the same deployment and battle: the same hash (%d)" % int(hs[0]))
	_check(int(bs[0]) > 0, "the battle AI engages after the deployment (%d broadsides in 4 minutes)" % int(bs[0]))
