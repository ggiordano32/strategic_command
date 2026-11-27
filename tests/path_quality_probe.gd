extends SceneTree
## The path quality probe (halving the cells, 2026-11-26): how close the game's land search (CGrid._find_cheapest,
## a weighted A* with CGrid.H_PCT) comes to the cheapest path, on whatever cell size the tree has, so a 10 px tree
## compares with a 20 px one. Uses only API both trees have.
## Queries, for the standard army (as tests/grid_scale_probe.gd: the first starting army at the foot pace, its
## CState.full_mp, all points left, no blocks or zones, the game's max_turns 12 and node cap m2(6000)):
##   routes: every land route of CData.ROUTES both ways, settlement to settlement;
##   pairs:  300 seeded pairs of land cells no more than 600 MAP px apart (drawn in px, so both cell sizes get the
##           same places);
##   water:  100 seeded pairs as above searched over the coastal water (water = true), packs with ships only.
## Each query is also searched by a copy of the search in this file (a binary heap, any weight) at weight 100 (the
## brief's "exact": the octile distance at 10 a step, which overestimates a road step of 6) and at weight 55 (never
## more than the walking cost: a lower bound, so that copy is the true cheapest walk). The reference cost is the
## smaller of the two; a query's excess is (game - ref) * 100 / ref.
## godot --headless --path . -s tests/path_quality_probe.gd -- --pack=rome|west [--try=140,130] [--out=<file.json>]
## --time: only time 400 seeded CGrid.find_path calls (pairs as above, seed 99), five rounds, print each round's ms.
## --water=N --wseed=S: N water pairs from seed S (default 100, 777); --water-only: no land queries. --time --water:
## the 400 timed calls are water searches.
## --try: also measure the probe's copy at these weights (an estimate of the game at that weight; ties differ).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")

const MAX_PX := 600
const N_PAIRS := 300
const N_WATER := 100
const W_EXACT := 100
const W_LOW := 55

var pack := "rome"
var tries: Array[int] = []
var out_path := ""
var timing := false
var n_water := N_WATER
var wseed := 777
var water_only := false
var time_water := false


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.substr(7)
		elif a.begins_with("--try="):
			for s in a.substr(6).split(","):
				tries.append(int(s))
		elif a.begins_with("--water="):
			n_water = int(a.substr(8))
			time_water = true
		elif a.begins_with("--wseed="):
			wseed = int(a.substr(8))
		elif a == "--water-only":
			water_only = true
		elif a == "--time":
			timing = true
		elif a.begins_with("--out="):
			out_path = a.substr(6)
	CData.use_pack(pack)
	var st := CState.new_campaign("probe", 1000, [], {}, [], pack)
	CGrid.ensure()
	var std: Dictionary = st["armies"][0]
	for a in st["armies"]:
		if CState.full_mp(st, a) == CGrid.m(CData.MP6_FOOT):
			std = a
			break
	var full := CState.full_mp(st, std)
	var ships := CData.ships_on()
	if ships:
		CFleet.ensure()
	if timing:
		var rt := RandomNumberGenerator.new()
		rt.seed = 99
		var tp := _pairs(rt, 400)
		var rounds: Array = []
		for i in 5:
			var t1 := Time.get_ticks_usec()
			for p in tp:
				CGrid.find_path(p[0], p[1], full, full, PackedByteArray(), PackedInt32Array(), false, 12, -1, time_water)
			rounds.append((Time.get_ticks_usec() - t1) / 1000)
		print("path_quality_probe %s --time: 400 find_path calls (water %s), H_PCT %d, ms per round %s, min %d" % [pack, str(time_water), CGrid.H_PCT,
			str(rounds), rounds.min()])
		quit(0)
		return
	var queries: Array = []  # [kind, a, b, water]
	for pair in ([] if water_only else CData.ROUTES):
		var a := CGrid.site(CData.region_index(pair[0]))
		var b := CGrid.site(CData.region_index(pair[1]))
		queries.append(["route", a, b, false])
		queries.append(["route", b, a, false])
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for p in _pairs(rng, 0 if water_only else N_PAIRS):
		queries.append(["pair", p[0], p[1], false])
	if ships:
		rng.seed = wseed
		for p in _pairs(rng, n_water):
			queries.append(["water", p[0], p[1], true])
	print("path_quality_probe %s: %d x %d cells of %d px, H_PCT %d, full %d, %d queries" % [pack, CGrid.width(),
		CGrid.height(), CGrid.cell_px(), CGrid.H_PCT, full, queries.size()])
	var rows: Array = []
	var t_game := 0
	var nodes_game := 0
	var nodes_try := {}
	for w in tries:
		nodes_try[w] = 0
	for q in queries:
		var a: int = q[1]
		var b: int = q[2]
		var water: bool = q[3]
		var t0 := Time.get_ticks_usec()
		var res := CGrid._find_cheapest(a, b, full, full, PackedByteArray(), PackedInt32Array(), false, 12,
			CGrid.m2(6000), water)
		t_game += Time.get_ticks_usec() - t0
		nodes_game += CGrid.last_nodes
		var gm := _cost_of(res, full)
		var r100 := _search(a, b, full, W_EXACT, water)
		var r55 := _search(a, b, full, W_LOW, water)
		if r100[0] < 0 and r55[0] < 0:
			continue  # no path within 12 turns at all
		var ref: Array = r55 if r100[0] < 0 or (r55[0] >= 0 and r55[0] < r100[0]) else r100
		var row := {"kind": q[0], "a": a, "b": b, "k": "%s-%s" % [_name(a), _name(b)], "ref": ref[0], "ref_t": ref[1],
			"r100": r100[0], "r100_t": r100[1], "game": gm[0], "game_t": gm[1]}
		for w in tries:
			var rt := _search(a, b, full, w, water)
			row["w%d" % w] = rt[0]
			row["w%d_t" % w] = rt[1]
			nodes_try[w] += int(rt[2])
		rows.append(row)
	var summary := {"pack": pack, "cell_px": CGrid.cell_px(), "h_pct": CGrid.H_PCT, "full": full,
		"game_ms": t_game / 1000, "game_nodes": nodes_game}
	for kind in ["land", "water"]:
		var sel: Array = []
		for r in rows:
			if (r["kind"] == "water") == (kind == "water"):
				sel.append(r)
		if sel.is_empty():
			continue
		summary[kind] = _stats(sel, "game")
		_print(kind, "game H_PCT %d" % CGrid.H_PCT, summary[kind])
		summary[kind + "_ref100"] = _stats(sel, "r100")
		_print(kind, "copy w100", summary[kind + "_ref100"])
		for w in tries:
			summary["%s_w%d" % [kind, w]] = _stats(sel, "w%d" % w)
			_print(kind, "copy w%d (nodes %d)" % [w, nodes_try[w]], summary["%s_w%d" % [kind, w]])
		var worst := sel.duplicate()
		worst.sort_custom(func(x, y): return _ex(x, "game") > _ex(y, "game"))
		print("  %s worst ten (game):" % kind)
		for i in mini(10, worst.size()):
			var r: Dictionary = worst[i]
			print("    %-40s %-5s game %4d (t %d)  ref %4d (t %d)  +%d.%d %%" % [r["k"], r["kind"], r["game"],
				r["game_t"], r["ref"], r["ref_t"], _ex(r, "game") / 10, _ex(r, "game") % 10])
	print("  game: %d ms, %d nodes over all queries" % [t_game / 1000, nodes_game])
	if out_path != "":
		var fa := FileAccess.open(out_path, FileAccess.WRITE)
		fa.store_string(JSON.stringify({"summary": summary, "rows": rows}, " ", false) + "\n")
		fa.close()
	quit(0)


## n seeded pairs of land cells, drawn in map px: a, then b within MAX_PX of a.
func _pairs(rng: RandomNumberGenerator, n: int) -> Array:
	var cpx := CGrid.cell_px()
	var wpx := CGrid.width() * cpx
	var hpx := CGrid.height() * cpx
	var out: Array = []
	var guard := 0
	while out.size() < n and guard < 200000:
		guard += 1
		var ax := rng.randi_range(0, wpx - 1)
		var ay := rng.randi_range(0, hpx - 1)
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(40.0, float(MAX_PX))
		var bx := ax + int(cos(ang) * dist)
		var by := ay + int(sin(ang) * dist)
		if bx < 0 or by < 0 or bx >= wpx or by >= hpx:
			continue
		var a := CGrid.at(ax / cpx, ay / cpx)
		var b := CGrid.at(bx / cpx, by / cpx)
		if a < 0 or b < 0 or a == b or not CGrid.passable(a) or not CGrid.passable(b):
			continue
		out.append([a, b])
	return out


## [cost, arrival turn] of a _find_cheapest result (from full points); [-1, -1] none.
func _cost_of(res: Dictionary, full: int) -> Array:
	if res.is_empty():
		return [-1, -1]
	var ts: Array = res["t"]
	if ts.is_empty():
		return [0, 0]
	var t: int = ts[ts.size() - 1]
	var m: int = (res["m"] as Array)[ts.size() - 1]
	return [t * full + full - m, t]


## The probe's copy of the search: the same g (turn * full + points used, a step that does not fit starts the next
## turn), the same steps and sea links, a heuristic of the octile distance at weight w %, a binary heap, no node cap,
## 12 turns. Returns [cost, arrival turn, nodes] or [-1, -1, nodes].
func _search(start: int, goal: int, full: int, w: int, water: bool) -> Array:
	var nb: PackedInt32Array = CGrid._nb
	var nbc: PackedInt32Array = CGrid._nbc
	if water:
		CGrid._water_tables()
		if not CGrid._nbw.is_empty():
			nb = CGrid._nbw
			nbc = CGrid._nbcw
	var n: int = CGrid._n
	var gw: int = CGrid._gw
	var links: Dictionary = CGrid._links
	var g := PackedInt32Array()
	g.resize(n)
	g.fill(1 << 30)
	g[start] = 0
	var gx := goal % gw
	var gy := goal / gw
	var heap: Array[int] = []
	CGrid._push(heap, _hw(start, gx, gy, gw, w) * CGrid.PACK + start)
	var cap := 12 * full + full
	var nodes := 0
	while not heap.is_empty():
		var top := CGrid._pop(heap)
		var u := top & CGrid.PACK_MASK
		var gu := g[u]
		if top >> CGrid.PACK_BITS != gu + _hw(u, gx, gy, gw, w):
			continue
		if u == goal:
			var tt := gu / full
			if gu > 0 and gu % full == 0:
				tt -= 1
			return [gu, tt, nodes]
		nodes += 1
		if gu > cap:
			break
		var t := gu / full
		var left := full - (gu - t * full)
		if gu > 0 and gu % full == 0:
			t = gu / full - 1
			left = 0
		for k in 8:
			var v := nb[u * 8 + k]
			if v < 0:
				continue
			var c := nbc[u * 8 + k]
			var ng := gu + c if left >= c else (t + 1) * full + c
			if ng < g[v]:
				g[v] = ng
				CGrid._push(heap, (ng + _hw(v, gx, gy, gw, w)) * CGrid.PACK + v)
		if links.has(u):
			for ln in links[u]:
				var v2 := int(ln[0])
				var ng2 := t * full + full if left == full else (t + 1) * full + full
				if ng2 < g[v2]:
					g[v2] = ng2
					CGrid._push(heap, (ng2 + _hw(v2, gx, gy, gw, w)) * CGrid.PACK + v2)
	return [-1, -1, nodes]


func _hw(c: int, gx: int, gy: int, gw: int, w: int) -> int:
	var dx := absi(c % gw - gx)
	var dy := absi(c / gw - gy)
	return (10 * maxi(dx, dy) + 4 * mini(dx, dy)) * w / 100


## Excess over the reference in tenths of a percent (a missing path: 100000).
func _ex(r: Dictionary, key: String) -> int:
	var v: int = r[key]
	if v < 0:
		return 100000
	return (v - int(r["ref"])) * 1000 / maxi(int(r["ref"]), 1)


func _stats(sel: Array, key: String) -> Dictionary:
	var c := {"n": sel.size(), "opt": 0, "le2": 0, "le5": 0, "le10": 0, "worse": 0, "gt5": 0, "late": 0, "miss": 0}
	for r in sel:
		var e := _ex(r, key)
		if int(r[key]) < 0:
			c["miss"] += 1
		if e <= 0:
			c["opt"] += 1
		if e <= 20:
			c["le2"] += 1
		if e <= 50:
			c["le5"] += 1
		else:
			c["gt5"] += 1
		if e <= 100:
			c["le10"] += 1
		else:
			c["worse"] += 1
		var tv := int(r[key + "_t"])
		if tv < 0 or tv > int(r["ref_t"]):
			c["late"] += 1
	return c


func _print(kind: String, label: String, c: Dictionary) -> void:
	var n: int = c["n"]
	print("  %-5s %-28s n %3d  optimal %5.1f %%  <=2 %% %5.1f  <=5 %% %5.1f  <=10 %% %5.1f  worse %5.1f  >5 %% %5.1f  late %5.1f %%  miss %d" % [
		kind, label, n, 100.0 * c["opt"] / n, 100.0 * c["le2"] / n, 100.0 * c["le5"] / n, 100.0 * c["le10"] / n,
		100.0 * c["worse"] / n, 100.0 * c["gt5"] / n, 100.0 * c["late"] / n, c["miss"]])


func _name(c: int) -> String:
	var r := CGrid.region(c)
	return str(CData.REGIONS[r]["key"]) if r >= 0 else "?"
