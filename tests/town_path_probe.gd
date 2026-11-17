extends SceneTree
## Town path probe (2026-11-16, the owner's Santiago de los Caballeros report: "They have an incredibly difficult time
## moving through the city to attack ... they just refuse to move forward to get to the middle or rear of the city").
## A campaign town's battle built as the campaign builds it (CBattle.build for a new campaign, seed 56954, turn 2,
## the human on side 0), the attackers ordered as a player would order them, no AI on their side; per unit-order:
## arrival, time, stalls, order changes, detours against the street distance (a geodesic over the sim's ground cells).
##   godot --headless --path . --script res://tests/town_path_probe.gd -- [--town=west:santiago_caballeros]
##       [--cases=solo,group,run,attack] [--dests=plaza,rear,rear_l,rear_r] [--enemy=live,empty] [--limit=3000]
##       [--tracks=FILE] [--grid=FILE] [--quiet] [--units=1,2] [--open=yards] (the probe's own what-if: see _open_cells)
## Cases: solo (each unit alone, the others stand), group (every unit but the gun at once, the selection's shape kept,
## as game/battle.gd _group_move), run (group at the run), attack (each unit alone: ORDER_ATTACK on the defender unit
## deepest in the town, at the run). Enemy: live (the defenders' AI as in a campaign battle), empty (the defenders
## replaced by one man in a far corner, no AI: pure movement).
## Per unit-order: arr (anchor within ARR_M of the goal / contact for attack), t (s), geo (street distance m),
## walk (anchor's way m), x (walk / geo), stall (no 3 m of street progress in 30 s with a live order, out of contact),
## where / why at the first stall, ord (order changes away from the given one), osc (street distance up >10 m from its
## best), out (anchor beyond the town's edge + 20 m after it was inside).
const BattleSim := preload("res://sim/battle_sim.gd")
const CState := preload("res://campaign/cstate.gd")
const CData := preload("res://campaign/cdata.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const M := 1024
const ARR_M := 12
const STALL_T := 300
const INF := 1 << 30

var limit := 3000
var tracks: FileAccess = null
var quiet := false
var open_mode := ""
var only_units: Array = []
var watch := -1
var sweep := 0
var spots := 0
var walls_force := -1
var rt_force := -1
var sweep_out := ""
var goals_file := ""
var trace := false
var gaps := false
var gap_edge := ""


func _init() -> void:
	var town := "west:santiago_caballeros"
	var cases := ["solo", "group", "run", "attack"]
	var dests := ["plaza", "rear", "rear_l", "rear_r"]
	var enemies := ["live", "empty"]
	var grid := ""
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--town="):
			town = v
		elif a.begins_with("--cases="):
			cases = Array(v.split(","))
		elif a.begins_with("--dests="):
			dests = Array(v.split(","))
		elif a.begins_with("--enemy="):
			enemies = Array(v.split(","))
		elif a.begins_with("--limit="):
			limit = int(v)
		elif a.begins_with("--tracks="):
			tracks = FileAccess.open(v, FileAccess.WRITE)
		elif a.begins_with("--grid="):
			grid = v
		elif a == "--quiet":
			quiet = true
		elif a.begins_with("--open="):
			open_mode = v
		elif a.begins_with("--sweep="):
			sweep = int(v)
		elif a.begins_with("--rt="):
			rt_force = int(v)
		elif a.begins_with("--walls="):
			walls_force = int(v)
		elif a.begins_with("--spots="):
			spots = int(v)
		elif a.begins_with("--gapedge="):
			gap_edge = v
			gaps = true
		elif a == "--gaps":
			gaps = true
		elif a == "--trace":
			trace = true
		elif a.begins_with("--goals="):
			goals_file = v
		elif a.begins_with("--sweep-out="):
			sweep_out = v
		elif a.begins_with("--watch="):
			watch = int(v)
		elif a.begins_with("--units="):
			for s in v.split(","):
				only_units.append(int(s))
	var built := _build(town.get_slice(":", 0), town.get_slice(":", 1))
	var sc: Dictionary = built["scenario"]
	var seed_v := int(built["seed"])
	var g := _sim(sc, seed_v, "empty")
	if grid != "":
		_dump_grid(g, grid)
	var pts := _dests(g)
	var town_s := _town_stats(g)
	print("TPP town %s seed %d units %d men %d plaza %d,%d r0 %d nodes %d | %s" % [town, seed_v, g.n_units, _men(g),
		g.plaza[0] / M, g.plaza[1] / M, int(g.map_info["city"].get("r0", 0)), g.ng_x.size(), town_s])
	if spots > 0:
		dests = _spot_list(g, pts, spots)
	for d in pts:
		print("TPP dest %s %d,%d" % [d, pts[d].x / M, pts[d].y / M])
	if sweep > 0:
		_sweep(g, pts, town)
		quit(0)
		return
	if gaps:
		_gaps(g, town)
		quit(0)
		return
	if goals_file != "":
		_goals(sc, seed_v, town)
		quit(0)
		return
	var tot := {}
	for en in enemies:
		for cs in cases:
			for d in (dests if cs != "attack" else ["deep", "near"]):
				var rows := _case(sc, seed_v, en, cs, d, pts)
				for r in rows:
					if not quiet:
						print(_row_text(town, en, cs, d, r))
					var k := "%s %s" % [en, cs]
					if not tot.has(k):
						tot[k] = {"n": 0, "arr": 0, "t": [], "stall": 0, "ord": 0, "osc": 0, "det": 0, "out": 0}
					var tk: Dictionary = tot[k]
					tk["n"] += 1
					if r["arr"] >= 0:
						tk["arr"] += 1
						(tk["t"] as Array).append(r["arr"])
					if r["stall"] >= 0:
						tk["stall"] += 1
					if r["ord"] != "":
						tk["ord"] += 1
					if r["osc"] > 0:
						tk["osc"] += 1
					if r["x"] > 150:
						tk["det"] += 1
					if r["out"] > 0:
						tk["out"] += 1
	for k in tot:
		var tk: Dictionary = tot[k]
		var ts: Array = tk["t"]
		ts.sort()
		print("TPPSUM %s %s: arrived %d/%d  median %s s  stalled %d  order changed %d  osc %d  detour>1.5 %d  left town %d" % [
			town, k, tk["arr"], tk["n"], ("%.0f" % (ts[ts.size() / 2] / 10.0)) if not ts.is_empty() else "-", tk["stall"],
			tk["ord"], tk["osc"], tk["det"], tk["out"]])
	if tracks != null:
		tracks.close()
	quit(0)


## The battle as the campaign builds it: a new West (Rome) campaign, the human's army (the Brethren's turn-2 stack
## at Santiago; a Roman stack in Rome) at region `key`, war with its owner, turn 2.
func _build(pack: String, key: String) -> Dictionary:
	var r := -1
	var fa := 5
	var units: Array = [{"t": "light_gun", "n": 12}, {"t": "cutlass", "n": 98}, {"t": "cutlass", "n": 98},
		{"t": "buccaneers", "n": 59}, {"t": "buccaneers", "n": 59}, {"t": "musketeers", "n": 98}, {"t": "general", "n": 29}]
	var st := CState.new_campaign("x", 56954, [5] if pack == "west" else [0], {}, [], pack)
	for i in CData.REGIONS.size():
		if str(CData.REGIONS[i]["key"]) == key:
			r = i
	if r < 0:
		push_error("no region " + key)
		quit(1)
	var owner := int(st["regions"][r]["owner"])
	if pack == "rome":
		fa = 0 if owner != 0 else 1
		units = [{"t": "stone", "n": 8}, {"t": "heavy", "n": 120}, {"t": "heavy", "n": 120}, {"t": "spear", "n": 120},
			{"t": "archer", "n": 80}, {"t": "javelin", "n": 80}, {"t": "general", "n": 30}]
	elif owner == 5:
		fa = CData.faction_index("tierra_firme")
	if owner >= 0:
		CState.set_dip(st, fa, owner, CState.WAR)
	st["turn"] = 2
	if walls_force >= 0:
		var got := false
		for sl in st["regions"][r]["slots"]:
			if int(sl[0]) == CData.WALLS:
				sl[1] = walls_force
				got = true
		if not got:
			st["regions"][r]["slots"].append([CData.WALLS, walls_force])
	st["armies"].append({"id": 900, "f": fa, "r": r, "units": units, "from": -1, "moved": 1, "busy": 1, "mp": 0, "mode": 0,
		"stance": 0, "idle": 0, "x": 0, "y": 0, "dest_x": -1, "dest_y": -1, "tgt": -1})
	var b := {"id": 1, "r": r, "turn": 2, "att": [900], "def": [], "att_f": fa, "def_f": owner, "reinf": [],
		"settlement": 1, "new": 0}
	st["battles"] = [b]
	var built := CBattle.build(st, b, fa)
	built["level"] = int(st["regions"][r]["level"])
	var wl := 0
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			wl = int(sl[1])
	print("TPP region %s level %d walls %d owner %d" % [key, int(st["regions"][r]["level"]), wl, owner])
	return built


func _sim(sc0: Dictionary, seed_v: int, enemy: String) -> BattleSim:
	var sc: Dictionary = sc0.duplicate(true)
	sc["deploy_time"] = 0
	if rt_force >= 0:
		sc["rt_human"] = rt_force
	if enemy == "empty":
		var keep: Array = []
		for u in sc["units"]:
			if int(u["side"]) == 0:
				keep.append(u)
		keep.append({"side": 1, "type": UT.index_of("native_bowmen"), "count": 1, "x_m": 6, "y_m": 6, "facing": 0, "files": 1})
		sc["units"] = keep
		sc["ai_sides"] = []
	var g := BattleSim.new()
	g.setup(sc, seed_v)
	if open_mode != "":
		_open_cells(g)
	return g


## What-if (probe only, not a rule): --open=yards makes every low-wall / prop cell (C_ROCK inside the town) ground,
## --open=lots also every open cell walled in (not reachable): measures what the green patches cost.
func _open_cells(g: BattleSim) -> void:
	var cl: Dictionary = g.map_info["city"]
	var cx := int(cl.get("cx", 0)) * M
	var cy := int(cl.get("cy", 0)) * M
	var rr := (int(cl.get("r0", 100)) + 30) * M
	var n := 0
	for j in g.ob_h:
		for i in g.ob_w:
			var c := j * g.ob_w + i
			if g.obs[c] != MapGen.C_ROCK:
				continue
			if FM.approx_len(i * 2 * M + M - cx, j * 2 * M + M - cy) > rr:
				continue
			g.obs[c] = MapGen.C_OPEN
			g.nav[c] = MapGen.NAV_GROUND
			n += 1
	print("TPP open %s: %d cells" % [open_mode, n])


func _men(g: BattleSim) -> int:
	var n := 0
	for u in g.n_units:
		n += g.u_alive[u]
	return n


## Goals: the plaza; the rear (beyond the plaza from the attackers, 0.55 r0 on), and 35 degrees either side of it;
## each snapped to the nearest spot 3 m clear the attackers' start can reach on the ground.
func _dests(g: BattleSim) -> Dictionary:
	var sx := 0
	var sy := 0
	var n := 0
	for u in g.n_units:
		if g.u_side[u] == 0:
			sx += g.u_ax[u]
			sy += g.u_ay[u]
			n += 1
	sx /= maxi(n, 1)
	sy /= maxi(n, 1)
	var px: int = g.plaza[0]
	var py: int = g.plaza[1]
	var r0 := int(g.map_info["city"].get("r0", 100))
	var reach := _geo(g, sx, sy)
	var out := {"plaza": _snap(g, px, py, reach), "start": Vector2i(sx, sy)}
	var ang := atan2(float(py - sy), float(px - sx))
	var dd := float(r0) * 0.55 * M
	for e in [["rear", 0.0], ["rear_l", -0.61], ["rear_r", 0.61]]:
		var a: float = ang + float(e[1])
		out[e[0]] = _snap(g, px + int(cos(a) * dd), py + int(sin(a) * dd), reach)
	return out


func _snap(g: BattleSim, x: int, y: int, reach: PackedInt32Array) -> Vector2i:
	var best := Vector2i(x, y)
	var bd := INF
	var ci := x >> 11
	var cj := y >> 11
	for dj in range(-25, 26):
		for di in range(-25, 26):
			var i := ci + di
			var j := cj + dj
			if i < 2 or j < 2 or i >= g.ob_w - 2 or j >= g.ob_h - 2:
				continue
			if reach[j * g.ob_w + i] >= INF or not _clear(g, i, j, 2):
				continue
			var d := di * di + dj * dj
			if d < bd:
				bd = d
				best = Vector2i(i * 2 * M + M, j * 2 * M + M)
	return best


func _clear(g: BattleSim, i: int, j: int, r: int) -> bool:
	for dj in range(-r, r + 1):
		for di in range(-r, r + 1):
			var ii := i + di
			var jj := j + dj
			if ii < 0 or jj < 0 or ii >= g.ob_w or jj >= g.ob_h or (g.nav[jj * g.ob_w + ii] & MapGen.NAV_GROUND) == 0:
				return false
	return true


## Street distance field (tenths of a metre... in 0.2 m units: 10 a straight 2 m step, 14 a diagonal) from (x, y)
## over ground cells (NAV_GROUND), diagonals only past two open sides.
func _geo(g: BattleSim, x: int, y: int) -> PackedInt32Array:
	var w := g.ob_w
	var h := g.ob_h
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(INF)
	var s := clampi(y >> 11, 0, h - 1) * w + clampi(x >> 11, 0, w - 1)
	dist[s] = 0
	var heap := PackedInt64Array()
	heap.append(s)
	while not heap.is_empty():
		var top: int = heap[0]
		var last: int = heap[heap.size() - 1]
		heap.resize(heap.size() - 1)
		if not heap.is_empty():
			var i := 0
			var hn := heap.size()
			while true:
				var c := 2 * i + 1
				if c >= hn:
					break
				if c + 1 < hn and heap[c + 1] < heap[c]:
					c += 1
				if heap[c] >= last:
					break
				heap[i] = heap[c]
				i = c
			heap[i] = last
		var d := top >> 20
		var v := top & 0xFFFFF
		if d > dist[v]:
			continue
		var vi := v % w
		var vj := v / w
		for dj in range(-1, 2):
			for di in range(-1, 2):
				if di == 0 and dj == 0:
					continue
				var ni := vi + di
				var nj := vj + dj
				if ni < 0 or nj < 0 or ni >= w or nj >= h:
					continue
				var nc := nj * w + ni
				if (g.nav[nc] & MapGen.NAV_GROUND) == 0:
					continue
				var cost := 10
				if di != 0 and dj != 0:
					if (g.nav[vj * w + ni] & MapGen.NAV_GROUND) == 0 or (g.nav[nj * w + vi] & MapGen.NAV_GROUND) == 0:
						continue
					cost = 14
				var nd := d + cost
				if nd < dist[nc]:
					dist[nc] = nd
					var key := (nd << 20) | nc
					heap.append(key)
					var j := heap.size() - 1
					while j > 0:
						var par := (j - 1) >> 1
						if heap[par] <= key:
							break
						heap[j] = heap[par]
						j = par
					heap[j] = key
	return dist


## The street distance (m) of (x, y) on field `gd`: its cell, or the nearest ground cell within 6 m.
func _gm(g: BattleSim, gd: PackedInt32Array, x: int, y: int) -> int:
	var ci := clampi(x >> 11, 0, g.ob_w - 1)
	var cj := clampi(y >> 11, 0, g.ob_h - 1)
	var best := INF
	for r in 4:
		for dj in range(-r, r + 1):
			for di in range(-r, r + 1):
				var i := ci + di
				var j := cj + dj
				if i < 0 or j < 0 or i >= g.ob_w or j >= g.ob_h:
					continue
				best = mini(best, gd[j * g.ob_w + i])
		if best < INF:
			return best / 5
	return -1


func _town_stats(g: BattleSim) -> String:
	var cl: Dictionary = g.map_info["city"]
	var cx := int(cl.get("cx", 0)) * M
	var cy := int(cl.get("cy", 0)) * M
	var rr := int(cl.get("r0", 100)) * M
	var kinds := {}
	var n := 0
	for j in g.ob_h:
		for i in g.ob_w:
			if FM.approx_len(i * 2 * M + M - cx, j * 2 * M + M - cy) > rr:
				continue
			n += 1
			var k := int(g.obs[j * g.ob_w + i])
			kinds[k] = int(kinds.get(k, 0)) + 1
	var s := "cells in r0 %d:" % n
	for k in kinds:
		s += " c%d %d%%" % [k, kinds[k] * 100 / maxi(n, 1)]
	return s


func _case(sc: Dictionary, seed_v: int, en: String, cs: String, d: String, pts: Dictionary) -> Array:
	var rows: Array = []
	var movers: Array = []
	var g0 := _sim(sc, seed_v, en)
	for u in g0.n_units:
		if g0.u_side[u] == 0 and (only_units.is_empty() or only_units.has(u)):
			movers.append(u)
	if cs == "solo" or cs == "attack":
		for u in movers:
			var g := _sim(sc, seed_v, en) if u != movers[0] else g0
			var rs := _drive(g, [u], cs, d, pts, en)
			rows.append_array(rs)
	else:
		var grp: Array = []
		for u in movers:
			if g0.u_cls[u] != UT.CLS_ART:
				grp.append(u)
		rows.append_array(_drive(g0, grp, cs, d, pts, en))
	return rows


## Order units `us` on sim g, step to the limit, measure.
func _drive(g: BattleSim, us: Array, cs: String, d: String, pts: Dictionary, en: String) -> Array:
	g.step()
	var goal := {}
	var tgt := {}
	if cs == "attack":
		var best := -1
		var bv := INF if d == "near" else -INF
		var st: Vector2i = pts["start"]
		for o in g.n_units:
			if g.u_side[o] != 1 or g.u_state[o] != BattleSim.U_READY:
				continue
			var dv := FM.approx_len(g.u_cx[o] - st.x, g.u_cy[o] - st.y)
			if (d == "near" and dv < bv) or (d == "deep" and dv > bv):
				bv = dv
				best = o
		for u in us:
			tgt[u] = best
			g.queue_order(BattleSim.make_attack_order(g.tick, u, best, 1))
	else:
		var p: Vector2i = pts[d]
		var cx := 0
		var cy := 0
		for u in us:
			cx += g.u_ax[u]
			cy += g.u_ay[u]
		cx /= us.size()
		cy /= us.size()
		var face := FM.atan2_a(p.y - cy, p.x - cx) if us.size() > 1 else FM.atan2_a(p.y - g.u_ay[us[0]], p.x - g.u_ax[us[0]])
		var turn := ((face - g.u_face[us[0]] + 512) & 1023) - 512
		var rot := turn * TAU / 1024.0
		for u in us:
			var gx := p.x
			var gy := p.y
			if us.size() > 1:
				var rel := Vector2(g.u_ax[u] - cx, g.u_ay[u] - cy).rotated(rot)
				gx = p.x + int(rel.x)
				gy = p.y + int(rel.y)
			goal[u] = Vector2i(gx, gy)
			var width := BattleSim.files_to_width(g.u_files[u], g.u_type[u])
			g.queue_order(BattleSim.make_move_order(g.tick, u, gx, gy, (g.u_face[u] + turn) & 1023, width,
				1 if cs == "run" else 0))
	g.step()
	var st0 := {}
	var fields := {}
	for u in us:
		var gp: Vector2i = goal.get(u, Vector2i(g.u_cx[tgt[u]], g.u_cy[tgt[u]]) if tgt.has(u) else Vector2i(0, 0))
		if not fields.has(gp):
			fields[gp] = _geo(g, gp.x, gp.y)
		st0[u] = {"goal": gp, "geo0": _gm(g, fields[gp], g.u_ax[u], g.u_ay[u]), "best": INF, "best_t": g.tick, "walk": 0,
			"lx": g.u_ax[u], "ly": g.u_ay[u], "arr": -1, "stall": -1, "why": "", "ord": "", "osc": 0, "out": 0,
			"inside": 0, "o0": g.u_order[u], "stall_n": 0, "stall_s": 0}
	var cl: Dictionary = g.map_info["city"]
	var ccx := int(cl.get("cx", 0)) * M
	var ccy := int(cl.get("cy", 0)) * M
	var rr := int(cl.get("r0", 100)) * M
	var t0 := g.tick
	var wo := g.u_order[watch] if watch >= 0 and watch < g.n_units else -1
	var wdx := g.u_dx[watch] if watch >= 0 and watch < g.n_units else -1
	while g.tick - t0 < limit:
		var pre := ""
		if watch >= 0 and us.has(watch):
			var w := watch
			pre = "reach goal %d anchor %d cx %d route %d stuck %d pn %d ax %d,%d cell obs %d cmp %d" % [
				g.reach_u(w, g.u_dx[w], g.u_dy[w]), g.reach_u(w, g.u_ax[w], g.u_ay[w]), g.reach_u(w, g.u_cx[w], g.u_cy[w]),
				g.route_to(g.u_ax[w], g.u_ay[w], g.u_dx[w], g.u_dy[w]).size(), g.u_stuck[w], g.u_pn[w], g.u_ax[w] / M,
				g.u_ay[w] / M, g.obs[(g.u_ay[w] >> 11) * g.ob_w + (g.u_ax[w] >> 11)], g.cmp[(g.u_ay[w] >> 11) * g.ob_w + (g.u_ax[w] >> 11)]]
		g.step()
		if pre != "" and g.u_dx[watch] != wdx:
			print("WATCHDX t %d dx %d,%d -> %d,%d order %d skirm %d ai %d | %s" % [g.tick - t0, wdx / M, 0, g.u_dx[watch] / M, g.u_dy[watch] / M, g.u_order[watch], g.u_skirm[watch], g.u_ai[watch], pre])
			wdx = g.u_dx[watch]
		if pre != "" and g.u_order[watch] != wo:
			print("WATCH t %d order %d -> %d | before: %s | %s" % [g.tick - t0, wo, g.u_order[watch], pre, _why(g, watch, Vector2i(g.u_dx[watch], g.u_dy[watch]))])
			wo = g.u_order[watch]
		if (g.tick - t0) % 10 != 0:
			continue
		if trace and us.has(watch):
			var w := watch
			var fsp: int = g.t_fsp[g.u_type[w]]
			var want := mini(g._base_files(w), g.u_alive[w])
			var k2: int = w * BattleSim.PATH_MAX + g.u_pk[w]
			print("TRACE t %d ax %d,%d cx %d,%d face %d sq %d want %d gp %d,%d w %d rgap %d wp %d/%d @%d,%d stuck %d ord %d" % [
				(g.tick - t0) / 10, g.u_ax[w] / M, g.u_ay[w] / M, g.u_cx[w] / M, g.u_cy[w] / M, g.u_face[w], g.u_sq[w], want,
				g.u_gpx[w] / M if g.u_gpx[w] >= 0 else -1, g.u_gpy[w] / M, g.u_gpw[w] * 10 / M,
				mini(g._route_gap(w, want * fsp, want * fsp / 2 + M), 99999 * M) * 10 / M, g.u_pk[w], g.u_pn[w],
				g.pth_x[k2] / M, g.pth_y[k2] / M, g.u_stuck[w], g.u_order[w]])
		var all_done := true
		for u in us:
			var s: Dictionary = st0[u]
			var gp: Vector2i = s["goal"]
			if tgt.has(u):
				var tu: int = tgt[u]
				gp = Vector2i(g.u_cx[tu], g.u_cy[tu])
			s["walk"] += FM.approx_len(g.u_ax[u] - s["lx"], g.u_ay[u] - s["ly"])
			s["lx"] = g.u_ax[u]
			s["ly"] = g.u_ay[u]
			var gm := _gm(g, fields[s["goal"]], g.u_ax[u], g.u_ay[u]) if not tgt.has(u) else FM.approx_len(gp.x - g.u_cx[u], gp.y - g.u_cy[u]) / M
			if tracks != null:
				tracks.store_line(JSON.stringify([en, cs, d, u, g.tick - t0, g.u_ax[u] * 10 / M, g.u_ay[u] * 10 / M,
					g.u_order[u], gm, g.u_contact[u], g.u_fighting[u], g.u_sq[u], g.u_files[u], g.u_pn[u], g.u_stuck[u],
					g.u_state[u]]))
			if g.u_state[u] != BattleSim.U_READY:
				if s["ord"] == "":
					s["ord"] = "state%d@%d" % [g.u_state[u], (g.tick - t0) / 10]
				continue
			var dist := FM.approx_len(gp.x - g.u_ax[u], gp.y - g.u_ay[u]) / M
			if s["arr"] < 0:
				var arrived := false
				if tgt.has(u):
					arrived = g.u_contact[u] != 0 or g.u_fighting[u] > 0 or dist <= 15
				else:
					arrived = dist <= ARR_M
				if arrived:
					s["arr"] = g.tick - t0
				else:
					all_done = false
			var inside := FM.approx_len(g.u_ax[u] - ccx, g.u_ay[u] - ccy) <= rr
			if inside:
				s["inside"] = 1
			elif s["inside"] != 0 and FM.approx_len(g.u_ax[u] - ccx, g.u_ay[u] - ccy) > rr + 20 * M:
				s["out"] = 1
			if s["ord"] == "" and g.u_order[u] != s["o0"] and s["arr"] < 0:
				var gm0: Vector2i = s["goal"]
				s["ord"] = "o%d->%d@%ds%s" % [s["o0"], g.u_order[u], (g.tick - t0) / 10,
					"" if tgt.has(u) or FM.approx_len(g.u_dx[u] - gm0.x, g.u_dy[u] - gm0.y) < 3 * M else "/goal-moved"]
			if s["arr"] >= 0 or gm < 0:
				continue
			if gm < int(s["best"]) - 3 or g.u_contact[u] != 0 or g.u_fighting[u] > 0:
				if gm < int(s["best"]):
					s["best"] = gm
				s["best_t"] = g.tick
				s["stall_n"] = 0
			elif g.tick - int(s["best_t"]) >= STALL_T:
				if s["stall"] < 0:
					s["stall"] = g.tick - t0
					s["why"] = _why(g, u, gp)
				s["stall_s"] += 10
			if gm > int(s["best"]) + 10:
				s["osc"] = 1
		if all_done:
			break
	var rows: Array = []
	for u in us:
		var s: Dictionary = st0[u]
		var geo0: int = s["geo0"]
		rows.append({"u": u, "ty": UT.key_of(g.u_type[u]), "arr": s["arr"], "geo": geo0, "walk": s["walk"] / M,
			"x": (s["walk"] / M) * 100 / maxi(geo0, 1) if s["arr"] >= 0 else -1, "stall": s["stall"], "why": s["why"],
			"stall_s": s["stall_s"] / 10, "ord": s["ord"], "osc": s["osc"], "out": s["out"],
			"end": "%d,%d" % [g.u_ax[u] / M, g.u_ay[u] / M], "left": _gm(g, fields[s["goal"]], g.u_ax[u], g.u_ay[u]),
			"o": g.u_order[u], "win": g.winner})
	return rows


## What a stalled unit looks like: order, contact, files / squeeze / gap, free width at the anchor, the nearest
## friendly and enemy units, path waypoints, men off their places.
func _why(g: BattleSim, u: int, gp: Vector2i) -> String:
	var fr := INF
	var fru := -1
	var enm := INF
	for o in g.n_units:
		if o == u or g.u_state[o] != BattleSim.U_READY:
			continue
		var dd := FM.approx_len(g.u_cx[o] - g.u_cx[u], g.u_cy[o] - g.u_cy[u]) / M
		if g.u_side[o] == g.u_side[u]:
			if dd < fr:
				fr = dd
				fru = o
		else:
			enm = mini(enm, dd)
	var off := 0
	var b: int = g.u_slot_base[u]
	for q: int in g.u_alive[u]:
		var k: int = b + q
		var i: int = g.slot_soldier[k]
		if FM.approx_len(g.u_ax[u] + g.off_x[k] - g.pos_x[i], g.u_ay[u] + g.off_y[k] - g.pos_y[i]) > 10 * M:
			off += 1
	var wp := ""
	if g.u_pn[u] > 0:
		var k2: int = u * BattleSim.PATH_MAX + g.u_pk[u]
		wp = "wp %d/%d @%d,%d" % [g.u_pk[u], g.u_pn[u], g.pth_x[k2] / M, g.pth_y[k2] / M]
	var ac := (g.u_ay[u] >> 11) * g.ob_w + (g.u_ax[u] >> 11)
	return "at %d,%d o%d files %d sq %d gpw %d ct %d fi %d fr u%d %dm en %dm %s off10 %d/%d stuck %d cellnav %d dist %dm" % [
		g.u_ax[u] / M, g.u_ay[u] / M, g.u_order[u], g.u_files[u], g.u_sq[u], g.u_gpw[u] / M, g.u_contact[u],
		g.u_fighting[u], fru, fr, enm, wp, off, g.u_alive[u], g.u_stuck[u], g.nav[ac],
		FM.approx_len(gp.x - g.u_ax[u], gp.y - g.u_ay[u]) / M]


func _row_text(town: String, en: String, cs: String, d: String, r: Dictionary) -> String:
	return "TPP %s %s %s %s u%d %s: arr %s geo %d walk %d x %s stall %s(%ds) ord %s osc %d out %d end %s left %d o%d win %d | %s" % [
		town, en, cs, d, r["u"], r["ty"], ("%.0fs" % (r["arr"] / 10.0)) if r["arr"] >= 0 else "NO", r["geo"], r["walk"],
		("%.2f" % (r["x"] / 100.0)) if r["x"] >= 0 else "-", ("%ds" % (r["stall"] / 10)) if r["stall"] >= 0 else "-",
		r["stall_s"], r["ord"] if r["ord"] != "" else "-", r["osc"], r["out"], r["end"], r["left"], r["o"], r["win"], r["why"]]


## The sim's 2 m grid for the pictures: header line "w h", then per cell obs kind, nav bits, veg bits (4 m), reach
## piece (cmp, -1 none) and whether a street node is within 8 m.
func _dump_grid(g: BattleSim, path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	var cl: Dictionary = g.map_info["city"]
	f.store_line(JSON.stringify({"w": g.ob_w, "h": g.ob_h, "fw": g.field_w / M, "fh": g.field_h / M, "cx": cl.get("cx"),
		"cy": cl.get("cy"), "r0": cl.get("r0"), "plaza": [g.plaza[0] / M, g.plaza[1] / M], "top": cl.get("top"),
		"bot": cl.get("bot"), "hw": cl.get("hw")}))
	var obs := PackedByteArray()
	obs.resize(g.ob_w * g.ob_h)
	var nav := PackedByteArray()
	nav.resize(g.ob_w * g.ob_h)
	var veg := PackedByteArray()
	veg.resize(g.ob_w * g.ob_h)
	for j in g.ob_h:
		for i in g.ob_w:
			var c := j * g.ob_w + i
			obs[c] = g.obs[c]
			nav[c] = g.nav[c]
			veg[c] = g.veg_bits(i * 2 * M + M, j * 2 * M + M) & 0xFF
	f.store_line(Marshalls.raw_to_base64(obs))
	f.store_line(Marshalls.raw_to_base64(nav))
	f.store_line(Marshalls.raw_to_base64(veg))
	var nodes: Array = []
	for k in g.ng_x.size():
		var nb: Array = []
		for e in range(g.ng_e0[k], g.ng_e0[k + 1]):
			nb.append(g.ng_to[e])
		nodes.append([g.ng_x[k] * 10 / M, g.ng_y[k] * 10 / M, nb])
	f.store_line(JSON.stringify(nodes))
	var bl: Array = []
	for bd in cl.get("buildings", []):
		bl.append(bd)
	f.store_line(JSON.stringify({"fields": cl.get("fields", []), "lowwalls": cl.get("lowwalls", []), "props": cl.get("props", []), "buildings": bl}))
	f.close()


## Every spot of the town (every `sweep` m, 2 m clear, within r0) as a move's goal from the attackers' start and from
## the plaza: what the planner makes of it (route_to, the view's and the stuck rule's reading of _plan_path): no way
## (empty: the unit heads straight and its order is dropped once stuck), the way's length against the street
## distance, and whether the goal's nearest node with a clear line is one with no edges.
func _sweep(g: BattleSim, pts: Dictionary, town: String) -> void:
	var cl: Dictionary = g.map_info["city"]
	var cx := int(cl.get("cx", 0)) * M
	var cy := int(cl.get("cy", 0)) * M
	var rr := int(cl.get("r0", 100)) * M
	var f: FileAccess = FileAccess.open(sweep_out, FileAccess.WRITE) if sweep_out != "" else null
	for from in ["start", "plaza"]:
		var sp: Vector2i = pts[from]
		var gd := _geo(g, sp.x, sp.y)
		var n := 0
		var empty := 0
		var det := 0
		var lone := 0
		var y := 4
		while y * M < g.field_h:
			var x := 4
			while x * M < g.field_w:
				var wx := x * M
				var wy := y * M
				if FM.approx_len(wx - cx, wy - cy) <= rr and _clear(g, wx >> 11, wy >> 11, 1) and gd[(wy >> 11) * g.ob_w + (wx >> 11)] < INF:
					n += 1
					var rt := g.route_to(sp.x, sp.y, wx, wy)
					var geo := gd[(wy >> 11) * g.ob_w + (wx >> 11)] / 5
					var kind := 0
					if rt.is_empty():
						empty += 1
						kind = 1
					else:
						var l := FM.approx_len(rt[0] - sp.x, rt[1] - sp.y)
						for k in range(2, rt.size(), 2):
							l += FM.approx_len(rt[k] - rt[k - 2], rt[k + 1] - rt[k - 1])
						if l / M * 100 > geo * 150 + 2000:
							det += 1
							kind = 2
					var ll := 0  # (the way's last leg, its last node to the goal, has no clear 3 m line: a yard goal)
					var lln := 0  # (the last leg's length, m)
					if rt.size() >= 4:
						lln = FM.approx_len(rt[rt.size() - 4] - wx, rt[rt.size() - 3] - wy) / M
						if not g._los_fat(rt[rt.size() - 4], rt[rt.size() - 3], wx, wy):
							ll = 1
					var nd0 := -1  # (the nearest node, m)
					var nn0 := g._near_nodes(wx, wy, 1)
					if not nn0.is_empty():
						nd0 = FM.approx_len(g.ng_x[nn0[0]] - wx, g.ng_y[nn0[0]] - wy) / M
					var nn := g._near_nodes(wx, wy, 2)
					var lone_k := 0
					for k in nn:
						if g.ng_e0[k + 1] == g.ng_e0[k]:
							lone_k = 1
					lone += lone_k
					if f != null:
						f.store_line("%s %d %d %d %d %d %d %d %d" % [from, x, y, kind, lone_k, geo, ll, lln, nd0])
				x += sweep
			y += sweep
		print("TPPSWEEP %s from %s: spots %d  no way (route_to empty) %d (%d%%)  way > 1.5x street + 20 m %d (%d%%)  goal's clear node has no edges %d (%d%%)" % [
			town, from, n, empty, empty * 100 / maxi(n, 1), det, det * 100 / maxi(n, 1), lone, lone * 100 / maxi(n, 1)])
	if f != null:
		f.close()


## `k` goals spread over the town (every 6 m, 4 m clear, within 0.9 r0, on the ground the start reaches), taken at an
## even stride in row order; added to pts as s0, s1, ...
func _spot_list(g: BattleSim, pts: Dictionary, k: int) -> Array:
	var cl: Dictionary = g.map_info["city"]
	var cx := int(cl.get("cx", 0)) * M
	var cy := int(cl.get("cy", 0)) * M
	var rr := int(cl.get("r0", 100)) * M * 9 / 10
	var sp: Vector2i = pts["start"]
	var gd := _geo(g, sp.x, sp.y)
	var all: Array = []
	var y := 3
	while y * M < g.field_h:
		var x := 3
		while x * M < g.field_w:
			var wx := x * M
			var wy := y * M
			if FM.approx_len(wx - cx, wy - cy) <= rr and _clear(g, wx >> 11, wy >> 11, 2) and gd[(wy >> 11) * g.ob_w + (wx >> 11)] < INF:
				all.append(Vector2i(wx, wy))
			x += 6
		y += 6
	var out: Array = []
	for q in k:
		var key := "s%d" % q
		pts[key] = all[(q * all.size()) / k + (all.size() / k) / 2]
		out.append(key)
	return out


## --goals=FILE (lines "x y [tag]", metres): each goal a move order for each unit of --units (default u1) alone, the
## enemy empty; per run: arrival (anchor within ARR_M), when and how the order ended, and where the unit stands at the
## end (anchor and men's middle from the goal, m). The order's end: "done" (the anchor got there), "drop" (the order
## ended elsewhere: the stuck release), "live" (still on at the limit).
func _goals(sc: Dictionary, seed_v: int, town: String) -> void:
	var f := FileAccess.open(goals_file, FileAccess.READ)
	var gl: Array = []
	while not f.eof_reached():
		var l := f.get_line().strip_edges()
		if l == "" or l.begins_with("#"):
			continue
		var p := l.split(" ")
		gl.append([int(p[0]), int(p[1]), p[2] if p.size() > 2 else "-"])
	var us: Array = only_units if not only_units.is_empty() else [1]
	for gq in gl:
		for u in us:
			var g := _sim(sc, seed_v, "empty")
			g.step()
			var gx: int = int(gq[0]) * M
			var gy: int = int(gq[1]) * M
			var face := FM.atan2_a(gy - g.u_ay[u], gx - g.u_ax[u])
			g.queue_order(BattleSim.make_move_order(g.tick, u, gx, gy, face, BattleSim.files_to_width(g.u_files[u], g.u_type[u]), 0))
			g.step()
			var t0 := g.tick
			var arr := -1
			var oend := -1
			var how := "live"
			var ead := -1
			var emd := -1
			var minmd := INF
			while g.tick - t0 < limit:
				g.step()
				var ad := FM.approx_len(gx - g.u_ax[u], gy - g.u_ay[u]) / M
				var md := FM.approx_len(gx - g.u_cx[u], gy - g.u_cy[u]) / M
				minmd = mini(minmd, md)
				if arr < 0 and ad <= ARR_M:
					arr = g.tick - t0
				if oend < 0 and g.u_order[u] != BattleSim.O_MOVE:
					oend = g.tick - t0
					how = "done" if FM.approx_len(g.u_dx[u] - g.u_ax[u], g.u_dy[u] - g.u_ay[u]) <= M else "drop"
					ead = ad
				if oend >= 0 and g.tick - t0 >= oend + 200:
					break
			var ad2 := FM.approx_len(gx - g.u_ax[u], gy - g.u_ay[u]) / M
			var md2 := FM.approx_len(gx - g.u_cx[u], gy - g.u_cy[u]) / M
			emd = md2
			print("TPPG %s %s %d,%d u%d %s: arr %s end %s@%s anchor %d (at end %d) mid %d min %d stuck %d" % [town, gq[2], gq[0], gq[1], u,
				UT.key_of(g.u_type[u]), ("%.0fs" % (arr / 10.0)) if arr >= 0 else "NO", how,
				("%.0fs" % (oend / 10.0)) if oend >= 0 else "-", ad2, ead, emd, minmd, g.u_stuck[u]])


## --gaps: the stake palisade's openings (walls 2) as the filing rule reads them. Every street-graph edge passing within
## 3 m of a stake cell is a crossing: along it, the narrowest stake-to-stake opening (each sample: the nearest stake
## cell either side of the edge, m, summed) against the width _gap_seg reads there for a 24-file line of 1.1 m files
## (-1: no gap read, the line keeps its frontage). One line per crossing (an edge and its reverse once).
func _gaps(g: BattleSim, town: String) -> void:
	var cl: Dictionary = g.map_info["city"]
	var stake := PackedByteArray()
	stake.resize(g.ob_w * g.ob_h)
	var nst := 0
	for bd in cl.get("buildings", []):
		if int(bd[4]) != MapGen.B_STAKES:
			continue
		nst += 1
		for j in range(int(bd[1]) / 2, (int(bd[3]) + 1) / 2):
			for i in range(int(bd[0]) / 2, (int(bd[2]) + 1) / 2):
				if i >= 0 and j >= 0 and i < g.ob_w and j < g.ob_h:
					stake[j * g.ob_w + i] = 1
	var need := 24 * 1126
	var half := need / 2 + M
	var n := 0
	var bad := 0
	for a in g.ng_x.size():
		for e in range(g.ng_e0[a], g.ng_e0[a + 1]):
			var b: int = g.ng_to[e]
			if b < a:
				continue
			var x0: int = g.ng_x[a]
			var y0: int = g.ng_y[a]
			var x1: int = g.ng_x[b]
			var y1: int = g.ng_y[b]
			var ln := FM.approx_len(x1 - x0, y1 - y0)
			if ln <= 0:
				continue
			var c := (x1 - x0) * FM.TRIG_ONE / ln
			var sn := (y1 - y0) * FM.TRIG_ONE / ln
			var open_min := INF
			var near := false
			var t := 0
			while t <= ln:
				var x := x0 + (x1 - x0) * t / ln
				var y := y0 + (y1 - y0) * t / ln
				var dl := INF
				var dr := INF
				for dj in range(-6, 7):
					for di in range(-6, 7):
						var i := (x >> 11) + di
						var j := (y >> 11) + dj
						if i < 0 or j < 0 or i >= g.ob_w or j >= g.ob_h or stake[j * g.ob_w + i] == 0:
							continue
						var px := i * 2 * M + M - x
						var py := j * 2 * M + M - y
						var dd := FM.approx_len(px, py)
						# (side of the edge: the cross product's sign)
						if (c * py - sn * px) > 0:
							dl = mini(dl, dd)
						else:
							dr = mini(dr, dd)
				if dl < INF and dr < INF:
					open_min = mini(open_min, dl + dr - 2 * M)
					if dl <= 8 * M and dr <= 8 * M:
						near = true  # (stakes both sides within 8 m: it passes an opening)
				if gap_edge == "%d-%d" % [a, b]:
					var ws := ""
					for q in 3:
						var cq := c
						var sq := sn
						if q == 1:
							cq = (c * 866 - sn * 500) / 1000
							sq = (sn * 866 + c * 500) / 1000
						elif q == 2:
							cq = (c * 866 + sn * 500) / 1000
							sq = (sn * 866 - c * 500) / 1000
						var wq: int = g._gap_dir(x, y, cq, sq, half)
						ws += " %s%s" % [("%.1f" % (wq / float(M))) if wq < (1 << 30) else "none", "t" if wq < (1 << 30) and g._gap_thin(c, sn) else ""]
					print("TPPGAPS t %d at %.1f,%.1f dl %s dr %s probes%s -> %s" % [t / M, x / float(M), y / float(M), dl / M if dl < INF else -1, dr / M if dr < INF else -1, ws,
						("%.1f" % (g._gap_at(x, y, c, sn, half) / float(M))) if g._gap_at(x, y, c, sn, half) < (1 << 30) else "none"])
				t += M
			if not near:
				continue
			n += 1
			var r := g._gap_seg(x0, y0, x1, y1, ln, 0, need, half)
			var rd := r.x if r.x < (1 << 30) else -1
			var ang := FM.atan2_a(y1 - y0, x1 - x0)
			if rd < 0 or rd > open_min + 2 * M:
				bad += 1
			print("TPPGAP %s edge %d-%d (%d,%d)-(%d,%d) dir %d opening %s m read %s m%s" % [town, a, b, x0 / M, y0 / M, x1 / M, y1 / M,
				ang, ("%.1f" % (open_min / float(M))) if open_min < INF else "-", ("%.1f" % (rd / float(M))) if rd >= 0 else "none",
				"  MISREAD" if rd < 0 or rd > open_min + 2 * M else ""])
	print("TPPGAPSUM %s stake runs %d crossings %d misread %d" % [town, nst, n, bad])
