extends SceneTree
## Street width probe (2026-11-20, the owner: "one thing maybe to widen the streets in some of these towns too"): the
## real clear widths of a generated town's streets as a column sees them, and its houses (the towns' cover).
## Per map: the sim built as the probes build it (no ticks); every street-graph edge (not a gate node's) walked a metre
## at a time, the free width square across it at each metre as the sim's squeeze measures it at a unit's anchor
## (BattleSim._squeeze: among drawn houses a metre at a time to 0.5 m off a face; out to 20 m each side; a metre with nothing within 20 m on
## a side is open ground, not a street; a second figure, the filing look itself (_gap_at: the widest of square and 30
## degrees either side), which reads a pinch with a gap beside it as no gap). Metres within 10 m of a gate are left out (gates are not streets).
##   street m     metres of street (bounded on both sides)
##   <6 <8 <10    share of those metres narrower than 6 / 8 / 10 m
##   p10 p50      the 10th percentile and the median width (m)
##   emin p50     the median of the edges' narrowest metre (m), and the share of edges whose narrowest is < 6 / < 8 m
##   route        each entry (a walled town's gates' insides, else the street mouths; a West town's mouths always) to the plaza over the graph (the sim's own edge
##                weights): its narrowest metre and its 10th percentile (m), the length; the summary the worst entry and
##                the median entry
##   lay          the generator's own street lines by nominal width: metres, p10 and median (the class's real width)
##   houses       building records (all but forts, stakes, landmark pieces), dwellings among them (houses, shacks,
##                taverns, shops, stores, warehouses, chandlers), and the built ground (2 m cells, m2)
##   godot --headless --path . --script res://tests/street_width_probe.gd -- --maps=wgen:12:1,ring:11:1,... [--json=FILE]
##       [--units]
## Maps: wplan:KEY (a West campaign town as CBattle builds it, as tests/town_path_probe.gd), rplan:KEY (Rome),
## wgen:SEED:LEVEL (Scenarios.west_town, walls 0), wfort:SEED (west_town level 1 walls 1: the West port, gap_probe's
## ftown at 21), ring:SEED:LEVEL (siege_test, walls 1, the original ring), castrum / polis / punic / oppidum:SEED
## (siege_test level 2 walls 1), wring:SEED (the native lesson's ring village kind; 1671 is the lesson's own).
## --units: the frontage of the common unit rows at their default formation and the files a column takes in a 4, 6,
## 8, 10 and 12 m street (BattleSim._file_files: the gap's width / file spacing, at least ceil(men / FILE_RANKS)).
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const CState := preload("res://campaign/cstate.gd")
const CData := preload("res://campaign/cdata.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const M := 1024
const HALF := 20 * M
const BIG := 1 << 30

var jf: FileAccess = null


func _initialize() -> void:
	var maps: Array = []
	var units := false
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--maps="):
			maps = Array(v.split(",", false))
		elif a.begins_with("--json="):
			jf = FileAccess.open(v, FileAccess.WRITE)
		elif a == "--units":
			units = true
	if units:
		_units()
	for mp in maps:
		_map(str(mp))
	if jf != null:
		jf.close()
	quit()


func _units() -> void:
	var rows := [["musketeers", 100], ["musketeers", 80], ["w_pikemen", 120], ["buccaneers", 60], ["cutlass", 100],
		["rodeleros", 100], ["lancers", 60], ["pistoleers", 60], ["light_gun", 12], ["heavy", 120], ["spear", 120],
		["pike", 120], ["archer", 80], ["javelin", 80], ["cav", 60]]
	print("| unit | men | files | file m | frontage m | 4 m | 6 m | 8 m | 10 m | 12 m |")
	print("|---|---|---|---|---|---|---|---|---|---|")
	for r in rows:
		var ty := UT.index_of(str(r[0]))
		if ty < 0:
			continue
		var n: int = r[1]
		var ud := Scenarios.unit(0, ty, n, 0, 0, 0)
		var fl: int = ud["files"]
		var fsp := UT.stat(ty, "file_sp")
		var cols := ""
		for w in [4, 6, 8, 10, 12]:
			var f := clampi(maxi((int(w) * M - BattleSim.FILE_SPARE) / fsp, (n + BattleSim.FILE_RANKS - 1) / BattleSim.FILE_RANKS), 1, fl)
			cols += " %s |" % ("%d (%d deep)" % [f, (n + f - 1) / f] if f < fl else "line")
		print("| %s | %d | %d | %.2f | %.1f |%s" % [r[0], n, fl, fsp / 1024.0, fl * fsp / 1024.0, cols])


func _scenario(mp: String) -> Dictionary:
	var p := mp.split(":")
	var k := p[0]
	var s := int(p[1]) if p.size() > 1 and p[1].is_valid_int() else 0
	match k:
		"wplan", "rplan":
			return _build("west" if k == "wplan" else "rome", p[1])
		"wgen":
			return Scenarios.west_town(s, int(p[2]) if p.size() > 2 else 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
		"wfort":
			return Scenarios.west_town(s, 1, 1, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
		"ring":
			return Scenarios.siege_test(s, int(p[2]) if p.size() > 2 else 1, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1)
		"castrum":
			return Scenarios.siege_test(s, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_CASTRUM)
		"polis":
			return Scenarios.siege_test(s, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_POLIS)
		"punic":
			return Scenarios.siege_test(s, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_PUNIC)
		"oppidum":
			return Scenarios.siege_test(s, 2, 1, MapGen.PAL_GREEN, Terrain.K_FLAT, 1, -1, MapGen.PLAN_OPPIDUM)
		"wring":
			var terr := {"kind": Terrain.K_FLAT, "seed": s * 7 + 3, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_GREEN],
				"ground": MapGen.PAL_GREEN}
			var city := {"seed": s, "level": 0, "walls": 1, "bld": [1, 2, 4], "wring": 1}
			var att := [[UT.index_of("buccaneers"), 60], [UT.index_of("musketeers"), 80]]
			var dfn := [[UT.index_of("musketeers"), 60]]
			return Scenarios.settlement(city, terr, att, dfn, 1, [1])["scenario"]
	push_error("unknown map " + mp)
	return {}


## As tests/town_path_probe.gd _build: a new campaign (seed 56954) of the pack, its battle at region `key`, turn 2.
func _build(pack: String, key: String) -> Dictionary:
	var r := -1
	var fa := 5
	var units: Array = [{"t": "musketeers", "n": 98}, {"t": "general", "n": 29}]
	var st := CState.new_campaign("x", 56954, [5] if pack == "west" else [0], {}, [], pack)
	for i in CData.REGIONS.size():
		if str(CData.REGIONS[i]["key"]) == key:
			r = i
	if r < 0:
		push_error("no region " + key)
		return {}
	var owner := int(st["regions"][r]["owner"])
	if pack == "rome":
		fa = 0 if owner != 0 else 1
		units = [{"t": "heavy", "n": 120}, {"t": "general", "n": 30}]
	elif owner == 5:
		fa = CData.faction_index("tierra_firme")
	if owner >= 0:
		CState.set_dip(st, fa, owner, CState.WAR)
	st["turn"] = 2
	st["armies"].append({"id": 900, "f": fa, "r": r, "units": units, "from": -1, "moved": 1, "busy": 1, "mp": 0, "mode": 0,
		"stance": 0, "idle": 0, "x": 0, "y": 0, "dest_x": -1, "dest_y": -1, "tgt": -1})
	var b := {"id": 1, "r": r, "turn": 2, "att": [900], "def": [], "att_f": fa, "def_f": owner, "reinf": [],
		"settlement": 1, "new": 0}
	st["battles"] = [b]
	var built := CBattle.build(st, b, fa)
	var sc: Dictionary = built["scenario"]
	sc["_seed"] = int(built["seed"])
	return sc


func _pct(a: PackedInt32Array, q: int) -> float:
	if a.is_empty():
		return -1.0
	return a[mini(a.size() * q / 100, a.size() - 1)] / float(M)


func _gate_near(g: BattleSim, x: int, y: int) -> bool:
	for k in g.n_gates:
		if FM.approx_len(x - g.g_x[k], y - g.g_y[k]) < 10 * M:
			return true
	return false


## The widths (sim units, BIG for open ground) a metre at a time from node a to node b, two a metre: square across the
## way (_sq_w: the street's own width as the squeeze reads it) and the filing look (_gap_at: the widest of square and 30 degrees either side).
func _edge_w(g: BattleSim, a: int, b: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x0 := g.ng_x[a]
	var y0 := g.ng_y[a]
	var dx := g.ng_x[b] - x0
	var dy := g.ng_y[b] - y0
	var ln := FM.approx_len(dx, dy)
	if ln <= 0:
		return out
	var c := dx * FM.TRIG_ONE / ln
	var s := dy * FM.TRIG_ONE / ln
	var t := 0
	while t <= ln:
		var x := x0 + dx * t / ln
		var y := y0 + dy * t / ln
		if _gate_near(g, x, y):
			out.append(-1)
			out.append(-1)
		else:
			out.append(_sq_w(g, x, y, c, s))
			out.append(g._gap_at(x, y, c, s, HALF))
		t += M
	return out


func _map(mp: String) -> void:
	var sc := _scenario(mp)
	if sc.is_empty():
		return
	var seed_v := int(sc.get("_seed", 3))
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	var g := BattleSim.new()
	var t0 := Time.get_ticks_msec()
	g.setup(sc, seed_v)
	var setup_ms := Time.get_ticks_msec() - t0
	var lay: Dictionary = g.map_info.get("city", {})
	if lay.is_empty():
		print("SWP %s: no town" % mp)
		return
	# Houses.
	var nb := 0
	var nd := 0
	for bd in lay.get("buildings", []):
		var kd := int(bd[4])
		if kd == MapGen.B_FORT or kd == MapGen.B_STAKES or kd == MapGen.B_PIECE or kd == MapGen.B_MAGAZINE:
			continue
		nb += 1
		if kd in [MapGen.B_HOUSE, MapGen.B_SHACK, MapGen.B_TAVERN, MapGen.B_SHOP, MapGen.B_STORE, MapGen.B_WAREHOUSE,
				MapGen.B_CHANDLER]:
			nd += 1
	var cells := 0
	for i in g.obs.size():
		if g.obs[i] == MapGen.C_BUILDING:
			cells += 1
	# Edges.
	var nn := g.ng_x.size()
	var all_w := PackedInt32Array()
	var col_w := PackedInt32Array()   # the filing look at the same metres (BIG: open slantwise)
	var emins := PackedInt32Array()
	var e6 := 0
	var e8 := 0
	for a in nn:
		if g.ng_gate[a] >= 0:
			continue
		for e in range(g.ng_e0[a], g.ng_e0[a + 1]):
			var b := g.ng_to[e]
			if b <= a or g.ng_gate[b] >= 0:
				continue
			var ws := _edge_w(g, a, b)
			var mn := BIG
			for q in ws.size() / 2:
				var w := ws[q * 2]
				if w > 0 and w < BIG:
					all_w.append(w)
					col_w.append(ws[q * 2 + 1])
					mn = mini(mn, w)
			if mn < BIG:
				emins.append(mn)
				if mn < 6 * M:
					e6 += 1
				if mn < 8 * M:
					e8 += 1
	all_w.sort()
	emins.sort()
	var n6 := 0
	var n8 := 0
	var n10 := 0
	for w in all_w:
		if w < 6 * M:
			n6 += 1
		if w < 8 * M:
			n8 += 1
		if w < 10 * M:
			n10 += 1
	var sl := maxi(all_w.size(), 1)
	var c6 := 0
	var c8 := 0
	var c10 := 0
	for w in col_w:
		if w < 6 * M:
			c6 += 1
		if w < 8 * M:
			c8 += 1
		if w < 10 * M:
			c10 += 1
	# Routes: each entry to the plaza over the graph.
	var pz := _nearest(g, g.plaza[0], g.plaza[1])
	var dist := PackedInt32Array()
	dist.resize(nn)
	dist.fill(BIG)
	var prev := PackedInt32Array()
	prev.resize(nn)
	prev.fill(-1)
	dist[pz] = 0
	var done := PackedByteArray()
	done.resize(nn)
	for it in nn:
		var bi := -1
		var bd := BIG
		for k in nn:
			if done[k] == 0 and dist[k] < bd:
				bd = dist[k]
				bi = k
		if bi < 0:
			break
		done[bi] = 1
		for e in range(g.ng_e0[bi], g.ng_e0[bi + 1]):
			var b := g.ng_to[e]
			if dist[bi] + g.ng_w[e] < dist[b]:
				dist[b] = dist[bi] + g.ng_w[e]
				prev[b] = bi
	var entries: Array = []
	if g.city_walls > 0 and g.n_gates > 0 and int(lay.get("west", 0)) == 0:
		for k in g.n_gates:
			if g.g_cit[k] == 0:
				entries.append(["gate%d" % k, Vector2i(g.g_ix[k], g.g_iy[k])])
	else:
		var mi := 0
		for m in lay.get("mouths", []):
			entries.append(["mouth%d" % mi, Vector2i(int(m[0]) * M, int(m[1]) * M)])
			mi += 1
	var routes: Array = []
	var rmins := PackedInt32Array()
	var rp10s := PackedInt32Array()
	for en in entries:
		var st := _nearest(g, (en[1] as Vector2i).x, (en[1] as Vector2i).y)
		if dist[st] >= BIG:
			routes.append([en[0], -1, -1, -1])
			continue
		var ws := PackedInt32Array()
		var k := st
		var ln := 0
		while prev[k] >= 0:
			var ew := _edge_w(g, k, prev[k])
			for q in ew.size() / 2:
				if ew[q * 2] > 0 and ew[q * 2] < BIG:
					ws.append(ew[q * 2])
			ln += FM.approx_len(g.ng_x[k] - g.ng_x[prev[k]], g.ng_y[k] - g.ng_y[prev[k]])
			k = prev[k]
		ws.sort()
		var rmin := ws[0] / float(M) if not ws.is_empty() else 99.0
		var rp10 := _pct(ws, 10) if not ws.is_empty() else 99.0
		routes.append([en[0], rmin, rp10, ln / M])
		rmins.append(int(rmin * M))
		rp10s.append(int(rp10 * M))
	rmins.sort()
	rp10s.sort()
	# The generator's lines by nominal width.
	var west := int(lay.get("west", 0)) != 0
	var cls := {}
	for s in lay.get("streets", []):
		var nom := int(s[4]) if west else int(s[4]) * 2
		var ax := int(s[0]) * M
		var ay := int(s[1]) * M
		var bx := int(s[2]) * M
		var by := int(s[3]) * M
		var ln := FM.approx_len(bx - ax, by - ay)
		if ln <= 0:
			continue
		var c := (bx - ax) * FM.TRIG_ONE / ln
		var sn := (by - ay) * FM.TRIG_ONE / ln
		if not cls.has(nom):
			cls[nom] = PackedInt32Array()
		var arr: PackedInt32Array = cls[nom]
		var t := 0
		while t <= ln:
			var x := ax + (bx - ax) * t / ln
			var y := ay + (by - ay) * t / ln
			if x >= 0 and y >= 0 and x < g.field_w and y < g.field_h and not _gate_near(g, x, y):
				var w := _sq_w(g, x, y, c, sn)
				if w > 0 and w < BIG:
					arr.append(w)
			t += M
		cls[nom] = arr
	var noms := cls.keys()
	noms.sort()
	var lays := ""
	var lay_j := {}
	for nom in noms:
		var arr: PackedInt32Array = cls[nom]
		arr.sort()
		lays += " n%d: %dm p10 %.1f p50 %.1f;" % [nom, arr.size(), _pct(arr, 10), _pct(arr, 50)]
		lay_j[str(nom)] = [arr.size(), _pct(arr, 10), _pct(arr, 50)]
	var rs := ""
	for r in routes:
		rs += " %s %.0f/%.1f/%dm" % [r[0], r[1], r[2], r[3]]
	print("SWP %s | blds %d dwell %d built %d m2 | street %d m <6 %.0f%% <8 %.0f%% <10 %.0f%% p10 %.1f p50 %.1f | column look <6 %.0f%% <8 %.0f%% <10 %.0f%% | edges %d emin p50 %.1f <6 %.0f%% <8 %.0f%% | route worst %.1f median %.1f p10med %.1f |%s | setup %d ms" % [
		mp, nb, nd, cells * 4, all_w.size(), n6 * 100.0 / sl, n8 * 100.0 / sl, n10 * 100.0 / sl, _pct(all_w, 10),
		_pct(all_w, 50), c6 * 100.0 / sl, c8 * 100.0 / sl, c10 * 100.0 / sl, emins.size(), _pct(emins, 50), e6 * 100.0 / maxi(emins.size(), 1), e8 * 100.0 / maxi(emins.size(), 1),
		_pct(rmins, 0), _pct(rmins, 50), _pct(rp10s, 50), lays, setup_ms])
	print("SWP %s routes:%s" % [mp, rs])
	if jf != null:
		jf.store_line(JSON.stringify({"map": mp, "blds": nb, "dwell": nd, "built_m2": cells * 4, "street_m": all_w.size(),
			"lt6": n6 * 100.0 / sl, "lt8": n8 * 100.0 / sl, "lt10": n10 * 100.0 / sl, "p10": _pct(all_w, 10),
			"p50": _pct(all_w, 50), "col_lt6": c6 * 100.0 / sl, "col_lt8": c8 * 100.0 / sl, "col_lt10": c10 * 100.0 / sl,
			"edges": emins.size(), "emin_p50": _pct(emins, 50),
			"e_lt6": e6 * 100.0 / maxi(emins.size(), 1), "e_lt8": e8 * 100.0 / maxi(emins.size(), 1),
			"route_worst": _pct(rmins, 0), "route_med": _pct(rmins, 50), "route_p10_med": _pct(rp10s, 50),
			"routes": routes, "lay": lay_j, "nodes": nn, "setup_ms": setup_ms}))


## The free width square across a way (c, s) at (x, y) as BattleSim._squeeze measures it at a unit's anchor: among
## drawn houses (cl_on) a metre at a time to where a man would stand CLR_MIN off a face, else 2 m nav cells; out to
## HALF either side; BIG unless both sides meet something (no street there). A rock on one side only is no street.
func _sq_w(g: BattleSim, x: int, y: int, c: int, s: int) -> int:
	if (g.nav_at(x, y) & MapGen.NAV_GROUND) == 0:
		return BIG
	var fl := 0
	var fr := 0
	var stp := 2 * M
	if g.cl_on != 0:
		stp = M
		var lim := BattleSim.CLR_ZERO + BattleSim.CLR_MIN / 32
		while fl < HALF:
			var qx := x + s * (fl + stp) / FM.TRIG_ONE
			var qy := y - c * (fl + stp) / FM.TRIG_ONE
			if (g.nav_at(qx, qy) & MapGen.NAV_GROUND) == 0 \
					or g.clr_g[clampi(qy >> 10, 0, g.cl_h - 1) * g.cl_w + clampi(qx >> 10, 0, g.cl_w - 1)] < lim:
				break
			fl += stp
		while fr < HALF:
			var qx := x - s * (fr + stp) / FM.TRIG_ONE
			var qy := y + c * (fr + stp) / FM.TRIG_ONE
			if (g.nav_at(qx, qy) & MapGen.NAV_GROUND) == 0 \
					or g.clr_g[clampi(qy >> 10, 0, g.cl_h - 1) * g.cl_w + clampi(qx >> 10, 0, g.cl_w - 1)] < lim:
				break
			fr += stp
	else:
		while fl < HALF and (g.nav_at(x + s * (fl + stp) / FM.TRIG_ONE, y - c * (fl + stp) / FM.TRIG_ONE) & MapGen.NAV_GROUND) != 0:
			fl += stp
		while fr < HALF and (g.nav_at(x - s * (fr + stp) / FM.TRIG_ONE, y + c * (fr + stp) / FM.TRIG_ONE) & MapGen.NAV_GROUND) != 0:
			fr += stp
	if fl >= HALF or fr >= HALF:
		return BIG
	return fl + fr + M


func _nearest(g: BattleSim, x: int, y: int) -> int:
	var best := 0
	var bd := BIG
	for k in g.ng_x.size():
		if g.ng_gate[k] >= 0:
			continue
		var d := FM.approx_len(g.ng_x[k] - x, g.ng_y[k] - y)
		if d < bd:
			bd = d
			best = k
	return best
