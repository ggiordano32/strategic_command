extends SceneTree
## Ship collisions and the start layout (2026-11-12, docs/design/sea.md "Ship collisions and the sea deployment (as built,
## 2026-11-12)"). Prints only; no pass / fail (the start check's counts are asserted by tests/sea_deploy_test.gd). Uses
## only the sim's public state, so it runs on an older sim too (--sim=<path to an old sea_sim.gd>).
##   godot --headless --script res://tests/contact_probe.gd -- [--parts=sail,start] [--sizes=4,10,20,40] [--seeds=4]
##       [--kinds=cross,head,point] [--sim=PATH]
## sail: N ships a side on open water, placed by the probe (the same for every sim), guns held (no fire, no AI), each
##   ordered across the field: "cross" side 0 west to east and side 1 south to north (the lanes cross in the middle),
##   "head" side 0 west to east and side 1 east to west through each other (the lanes interleaved), "point" each side's
##   ships all to one point (the two points 150 m apart). Counted: hull contacts (a pair coming within the contact rule's
##   distance, 0.3 x the two lengths, not grappled), stuck ship-seconds (sampled each second: in contact and under a
##   fifth of her top speed), ships that never arrived in 6 minutes, and the mean time to arrive over the straight line at
##   her best speed (the arrivals only).
## start: the sim's own start layout (no x / y given) for N ships a side (mixed classes by seed) on every sea map (open
##   water, islands, every coast the campaign and the probes use, the layouts "ns", "we", "gauge0", "gauge1"): pairs
##   closer than a hull and a half (1.5 x the longer), ships with land or shoal within 50 m, ships within the edge's
##   90 m, the fleets' nearest distance and each fleet's frontage and depth.
## fight (2026-11-13, the light ships held behind the line): AI against AI to the end, N ships a side of the gunned mixed
##   classes (FIGHT_MIX) in the sim's own start layout on open water: hull contacts and stuck ship-seconds (as sail),
##   split between friends and enemies, and the battle's length.

const ST := preload("res://sim/sea_types.gd")
const FM := preload("res://sim/fixed_math.gd")

const MIX := ["frigate", "sloop", "brigantine", "galleon", "war_canoe", "ship_of_the_line", "frigate", "sloop", "piragua",
	"brigantine"]
const FIGHT_MIX := ["frigate", "sloop", "brigantine", "galleon", "sloop", "ship_of_the_line", "frigate", "brigantine"]
const COASTS := [[6], [2], [4], [0], [6, 7, 5], [2, 1, 3], [6, 5, 4], [2, 3, 4], [6, 7], [4, 3]]

var SeaSim: GDScript = preload("res://sim/sea_sim.gd")
var parts: Array = ["sail", "start"]
var sizes: Array = [4, 10, 20, 40]
var kinds: Array = ["cross", "head", "point"]
var seeds := 4


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--parts="):
			parts = Array(a.substr(8).split(","))
		elif a.begins_with("--sizes="):
			sizes = []
			for x in a.substr(8).split(","):
				sizes.append(int(x))
		elif a.begins_with("--kinds="):
			kinds = Array(a.substr(8).split(","))
		elif a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--sim="):
			SeaSim = load(a.substr(6))
	if "sail" in parts:
		_sail()
	if "start" in parts:
		_start()
	if "fight" in parts:
		_fight()
	quit(0)


static func _key(i: int, sd: int) -> String:
	return str(MIX[(i * 3 + sd) % MIX.size()])


func _lim(sim, a: int, b: int) -> int:
	return (ST.stat(sim.s_type[a], "len") + ST.stat(sim.s_type[b], "len")) * SeaSim.U * 30 / 100


# ------------------------------------------------------------------- sail ---

func _sail() -> void:
	print("## sail: N ships a side, guns held, ordered through each other's lanes (%d seeds a cell)" % seeds)
	print("| Kind | Ships a side | Contacts | Stuck ship-s | Never arrived | Time / straight |")
	print("|---|---|---|---|---|---|")
	var tot := {"c": 0, "s": 0, "n": 0}
	for k in kinds:
		for n: int in sizes:
			var agg := {"c": 0, "s": 0, "n": 0, "r": 0.0, "rn": 0}
			for sd in range(1, seeds + 1):
				var r := _sail_one(str(k), n, sd)
				for key in ["c", "s", "n", "rn"]:
					agg[key] += int(r[key])
				agg["r"] += float(r["r"])
			for key in ["c", "s", "n"]:
				tot[key] += int(agg[key])
			print("| %s | %d | %d | %d | %d | %.2f |" % [k, n, agg["c"], agg["s"], agg["n"], float(agg["r"]) / maxf(float(agg["rn"]), 1.0)])
	print("sail total: contacts %d, stuck ship-seconds %d, never arrived %d" % [tot["c"], tot["s"], tot["n"]])


## [x, y] of ship i of n (a block of lines of 10, 60 m apart, lines 90 m apart) for side `side` of kind k, and the goal.
static func _spot(k: String, side: int, i: int, n: int) -> Array:
	var per := mini(n, 10)
	var line := i / per
	var j := i % per
	var off := (j * 2 - (per - 1)) * 30   # along the line, centred
	var back := line * 90
	match k:
		"cross":
			if side == 0:
				return [300 - back, 800 + off, 2150 - back, 800 + off]
			return [1200 + off, 1400 + back, 1200 + off, 150 + back]
		"head":
			if side == 0:
				return [350 - back, 800 + off, 2100 - back, 800 + off]
			return [2050 + back, 800 + off + 30, 300 + back, 800 + off + 30]
		_:
			if side == 0:
				return [300 - back, 800 + off, 1125, 800]
			return [2100 + back, 800 + off, 1275, 800]


func _sail_one(k: String, n: int, sd: int) -> Dictionary:
	var units: Array = []
	var goals: Array = []
	for side in 2:
		for i in n:
			var p := _spot(k, side, i, n)
			var hd := 90 if side == 0 else (0 if k == "cross" else 270)
			units.append({"side": side, "t": _key(i + side, sd), "x": p[0], "y": p[1], "head": hd})
			goals.append([int(p[2]), int(p[3])])
	var scn := {"sea": 1, "wind_deg": 60 + sd * 37 % 60, "wind_str": 80, "ai_sides": [0, 0], "time_limit": 900,
		"land": {"kind": 0, "mseed": 1}, "units": units}
	var sim = SeaSim.new()
	sim.setup(scn, sd)
	for s in sim.n_units:
		sim.queue_order({"type": SeaSim.O_FIRE, "unit": s, "on": 0, "tick": 0})
		sim.queue_order({"type": SeaSim.O_SAIL, "unit": s, "x": goals[s][0], "y": goals[s][1], "tick": 0})
	var touch := {}
	var r := {"c": 0, "s": 0, "n": 0, "r": 0.0, "rn": 0}
	var arr := PackedInt32Array()
	arr.resize(sim.n_units)
	arr.fill(-1)
	var x0 := PackedInt32Array()
	var y0 := PackedInt32Array()
	for s in sim.n_units:
		x0.append(sim.s_x[s])
		y0.append(sim.s_y[s])
	for t in 3600:
		sim.step()
		var now := {}
		var stuck := PackedByteArray()
		stuck.resize(sim.n_units)
		for a in sim.n_units:
			if sim.u_state[a] != SeaSim.S_SAIL:
				continue
			for b in range(a + 1, sim.n_units):
				if sim.u_state[b] != SeaSim.S_SAIL or sim.s_grap[a] == b or sim.s_grap[b] == a:
					continue
				var lim := _lim(sim, a, b)
				var dx: int = sim.s_x[b] - sim.s_x[a]
				var dy: int = sim.s_y[b] - sim.s_y[a]
				if absi(dx) > lim or absi(dy) > lim or FM.approx_len(dx, dy) > lim:
					continue
				var key: int = a * 1000 + b
				now[key] = true
				if not touch.has(key):
					r["c"] += 1
				stuck[a] = 1
				stuck[b] = 1
		touch = now
		if t % 10 == 9:
			for s in sim.n_units:
				if stuck[s] != 0 and sim.s_spd[s] * 5 < sim._vmax(s):
					r["s"] += 1
		var left := 0
		for s in sim.n_units:
			if arr[s] < 0 and sim.u_state[s] == SeaSim.S_SAIL:
				if sim.s_mode[s] == SeaSim.M_FREE and t > 2:
					arr[s] = t + 1
				else:
					left += 1
		if left == 0:
			break
	for s in sim.n_units:
		if arr[s] < 0:
			r["n"] += 1
			continue
		var d: int = FM.approx_len(int(goals[s][0]) * SeaSim.U - x0[s], int(goals[s][1]) * SeaSim.U - y0[s]) - 35 * SeaSim.U
		var v: int = maxi(sim._vmax(s) * mini(450 + 80 * 7, 1100) / 1000, 1)
		r["r"] += float(arr[s]) / maxf(float(d) / float(v), 1.0)
		r["rn"] += 1
	return r


# ------------------------------------------------------------------ start ---

func _start() -> void:
	print("## start: the sim's start layout, N ships a side (mixed), every sea map")
	print("| Ships a side | Layouts | Pairs within 1.5 hulls | Within contact | Land / shoal within 50 m | At the edge | Fleets apart (min m) | Frontage max (m) | Depth max (m) |")
	print("|---|---|---|---|---|---|---|---|---|")
	var maps: Array = []
	maps.append({"kind": 0})
	for m in 4:
		maps.append({"kind": 1, "mseed": 11 + m * 7})
	for c in COASTS:
		var d := 0
		for i in c:
			d |= 1 << int(i)
		maps.append({"kind": 2, "dirs": d})
	var lays := ["ns", "we", "gauge0", "gauge1"]
	for n: int in [4, 8, 12, 20, 30, 40]:
		var agg := {"lay": 0, "near": 0, "touch": 0, "land": 0, "edge": 0, "apart": 1 << 30, "front": 0, "depth": 0}
		var mi := 0
		for mp: Dictionary in maps:
			for lay: String in lays:
				mi += 1
				var units: Array = []
				for side in 2:
					for i in n:
						units.append({"side": side, "t": _key(i + side * 5, mi)})
				var land := mp.duplicate()
				land["mseed"] = int(mp.get("mseed", mi * 31))
				var scn := {"sea": 1, "wind_deg": 60 + mi * 17 % 60, "wind_str": 70, "ai_sides": [1, 1], "land": land,
					"layout": lay, "units": units}
				var sim = SeaSim.new()
				sim.setup(scn, mi)
				_start_check(sim, agg)
				agg["lay"] += 1
		print("| %d | %d | %d | %d | %d | %d | %d | %d | %d |" % [n, agg["lay"], agg["near"], agg["touch"], agg["land"], agg["edge"],
			agg["apart"], agg["front"], agg["depth"]])


func _start_check(sim, agg: Dictionary) -> void:
	var U: int = SeaSim.U
	for a in sim.n_units:
		var la := ST.stat(sim.s_type[a], "len")
		for b in range(a + 1, sim.n_units):
			var lb := ST.stat(sim.s_type[b], "len")
			var ddx: int = sim.s_x[b] - sim.s_x[a]
			var ddy: int = sim.s_y[b] - sim.s_y[a]
			var d := FM.isqrt(ddx * ddx + ddy * ddy)   # (exact: approx_len reads 3 % short along an axis)
			if sim.u_side[a] == sim.u_side[b]:
				if d < maxi(la, lb) * U * 3 / 2:
					agg["near"] += 1
			else:
				agg["apart"] = mini(int(agg["apart"]), d / U)
			if d < _lim(sim, a, b):
				agg["touch"] += 1
		var bad := false
		for dy: int in [-50, 0, 50]:
			for dx: int in [-50, 0, 50]:
				if sim._cell_at(sim.s_x[a] + dx * U, sim.s_y[a] + dy * U) != 0:
					bad = true
		if bad:
			agg["land"] += 1
		var x: int = sim.s_x[a] / U
		var y: int = sim.s_y[a] / U
		if x < 90 or y < 90 or x > sim.field_w - 90 or y > sim.field_h - 90:
			agg["edge"] += 1
	# Frontage and depth per side: the spread across and along the axis to the other fleet's centre.
	for side in 2:
		var cx := [0, 0]
		var cnt := [0, 0]
		for s in sim.n_units:
			cx[sim.u_side[s]] += 0
			cnt[sim.u_side[s]] += 1
		var mx := [0.0, 0.0]
		var my := [0.0, 0.0]
		for s in sim.n_units:
			mx[sim.u_side[s]] += float(sim.s_x[s]) / U / cnt[sim.u_side[s]]
			my[sim.u_side[s]] += float(sim.s_y[s]) / U / cnt[sim.u_side[s]]
		var ax := Vector2(mx[1 - side] - mx[side], my[1 - side] - my[side]).normalized()
		var lo := 1e9
		var hi := -1e9
		var dlo := 1e9
		var dhi := -1e9
		for s in sim.n_units:
			if sim.u_side[s] != side:
				continue
			var p := Vector2(float(sim.s_x[s]) / U - mx[side], float(sim.s_y[s]) / U - my[side])
			var across := p.dot(Vector2(-ax.y, ax.x))
			var along := p.dot(ax)
			lo = minf(lo, across)
			hi = maxf(hi, across)
			dlo = minf(dlo, along)
			dhi = maxf(dhi, along)
		agg["front"] = maxi(int(agg["front"]), int(hi - lo))
		agg["depth"] = maxi(int(agg["depth"]), int(dhi - dlo))


# ------------------------------------------------------------------ fight ---

func _fight() -> void:
	print("## fight: AI v AI to the end, N ships a side (gunned, mixed), open water (%d seeds a cell)" % seeds)
	print("| Ships a side | Contacts (friends / enemies) | Stuck ship-s | Mean length |")
	print("|---|---|---|---|")
	for n: int in sizes:
		var agg := {"cf": 0, "ce": 0, "s": 0, "len": 0}
		for sd in range(1, seeds + 1):
			var units: Array = []
			for side in 2:
				for i in n:
					units.append({"side": side, "t": str(FIGHT_MIX[(i * 3 + sd + side) % FIGHT_MIX.size()])})
			var scn := {"sea": 1, "wind_deg": 60 + sd * 37 % 60, "wind_str": 80, "ai_sides": [1, 1], "time_limit": 900,
				"land": {"kind": 0, "mseed": 1}, "layout": "we" if sd % 2 == 0 else "ns", "units": units}
			var sim = SeaSim.new()
			sim.setup(scn, sd)
			var touch := {}
			for t in 9200:
				sim.step()
				var now := {}
				var stuck := PackedByteArray()
				stuck.resize(sim.n_units)
				for a in sim.n_units:
					if sim.u_state[a] != SeaSim.S_SAIL:
						continue
					for b in range(a + 1, sim.n_units):
						if sim.u_state[b] != SeaSim.S_SAIL or sim.s_grap[a] == b or sim.s_grap[b] == a:
							continue
						var lim := _lim(sim, a, b)
						var dx: int = sim.s_x[b] - sim.s_x[a]
						var dy: int = sim.s_y[b] - sim.s_y[a]
						if absi(dx) > lim or absi(dy) > lim or FM.approx_len(dx, dy) > lim:
							continue
						var key: int = a * 1000 + b
						now[key] = true
						if not touch.has(key):
							agg["cf" if sim.u_side[a] == sim.u_side[b] else "ce"] += 1
						stuck[a] = 1
						stuck[b] = 1
				touch = now
				if t % 10 == 9:
					for s2 in sim.n_units:
						if stuck[s2] != 0 and sim.s_spd[s2] * 5 < sim._vmax(s2):
							agg["s"] += 1
				if sim.ended != 0:
					break
			agg["len"] += sim.decided_tick if sim.decided_tick >= 0 else 9000
		var ml := float(agg["len"]) / maxf(float(seeds), 1.0) / 600.0
		print("| %d | %d / %d | %d | %d:%02d |" % [n, agg["cf"], agg["ce"], agg["s"], int(ml), int(ml * 60.0) % 60])
