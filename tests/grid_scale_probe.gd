extends SceneTree
## The grid scale probe (halving the cells, stage 1, 2026-11-26; docs/design/campaign_rules.md "The cell size and
## what scales with it"). Measures, in MAP px and turns so the numbers compare across cell sizes:
##   pairs:  for every land route between two regions (CData.ROUTES), the turns and the path length in px for the
##           standard army (the first starting army on foot: its CState.full_mp) to march from one settlement to the
##           other (CGrid.find_path, no blocks or zones, the game's movement rule; with the standard army's points);
##   reach:  for every starting army, the area in px2 it can reach this turn (CRules.reach6);
##   sight:  for every faction, the area in px2 it sees at the start (CSight.compute);
##   lanes:  for every sea lane (CLanes ids), its length in px and the turns of the standard fleet (the first starting
##           fleet: CFleet.speed) from the lane's first sea cell to its last (CFleet.find_path);
##   zoc:    for every starting army that projects a zone, the area in px2 of its zone of control (CRules.zone_r);
##   ring:   the siege ring's radius in px (the farthest straight offset from a settlement CRules.on_ring counts).
## godot --headless --path . -s tests/grid_scale_probe.gd -- --pack=rome|west [--record | --compare [--detail]] [--time]
## --record writes tests/data/grid_scale_base_<pack>.json; --compare reads it and passes when the turns are equal for
## at least 90 % of the pairs and lanes and never differ by more than 1, lengths are within 8 % and areas within 12 %.
## --time prints the cost of CGrid's load and of one plan across the map (timing base for stage 2).
## (Stage 2, 2026-11-26) A length row over 8 % (or an area row over 12 %) passes only when tests/data/grid_scale_explained.json
## lists it with its old and new value and a named cause ({"pack", "row": "<what>:<key>", "old", "new", "cause"}: an
## endpoint that moved, or the strait / river mouth / pass the 20 px grid closed or opened); a listed row whose numbers
## no longer match fails, and the result line counts the rows explained. The turns criterion stands as written.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CRules := preload("res://campaign/crules.gd")
const CSight := preload("res://campaign/csight.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CLanes := preload("res://campaign/clanes.gd")

var pack := "rome"
var mode := ""
var timing := false
var detail := false


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.substr(7)
		elif a == "--record":
			mode = "record"
		elif a == "--compare":
			mode = "compare"
		elif a == "--time":
			timing = true
		elif a == "--detail":
			detail = true
	CData.use_pack(pack)
	if timing:
		_time()
	var cur := _measure()
	var path := "res://tests/data/grid_scale_base_%s.json" % pack
	print("grid_scale_probe %s: %d x %d cells of %d px (s %d): %d pairs, %d armies, %d factions, %d lanes, %d zones, ring %d px" % [
		pack, CGrid.width(), CGrid.height(), CGrid.cell_px(), CGrid.s(), (cur["pairs"] as Array).size(),
		(cur["reach"] as Array).size(), (cur["sight"] as Array).size(), (cur["lanes"] as Array).size(),
		(cur["zoc"] as Array).size(), int(cur["ring"])])
	if mode == "record":
		var fa := FileAccess.open(path, FileAccess.WRITE)
		fa.store_string(JSON.stringify(cur, " ", false) + "\n")
		fa.close()
		print("recorded %s" % path)
		print("RESULT: PASS")
	elif mode == "compare":
		var base = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(base) != TYPE_DICTIONARY:
			print("no base file %s" % path)
			print("RESULT: FAIL")
			quit(1)
			return
		else:
			var ok := _compare(base, cur)
			print("RESULT: %s" % (("PASS (%d rows explained)" % _explained_used) if ok else "FAIL"))
			quit(0 if ok else 1)
			return
	quit()


func _len_px(start: int, path: Array) -> int:
	var tot := 0
	var prev := start
	for c in path:
		var straight := CGrid.cx(prev) == CGrid.cx(int(c)) or CGrid.cy(prev) == CGrid.cy(int(c))
		tot += 10 if straight else 14
		prev = int(c)
	return tot * CGrid.cell_px() / 10


func _area(cells: int) -> int:
	return cells * CGrid.cell_px() * CGrid.cell_px()


func _measure() -> Dictionary:
	var st := CState.new_campaign("probe", 1000, [], {}, [], pack)
	CGrid.ensure()
	var out := {"pack": pack, "cell_px": CGrid.cell_px()}
	# The standard army: the first starting army at the foot pace (CData.MP6_FOOT in old cells), else the first army.
	var std: Dictionary = st["armies"][0]
	for a in st["armies"]:
		if CState.full_mp(st, a) == CGrid.m(CData.MP6_FOOT):
			std = a
			break
	var full := CState.full_mp(st, std)
	out["army_full"] = full
	var pairs: Array = []
	for pair in CData.ROUTES:
		var ra := CData.region_index(pair[0])
		var rb := CData.region_index(pair[1])
		var a := CGrid.site(ra)
		var b := CGrid.site(rb)
		var res := CGrid.find_path(a, b, full, full, PackedByteArray(), PackedInt32Array(), false, 30, CGrid.m2(400000))
		if res.is_empty():
			pairs.append({"k": "%s-%s" % [pair[0], pair[1]], "t": -1, "px": -1})
			continue
		var ts: Array = res["t"]
		pairs.append({"k": "%s-%s" % [pair[0], pair[1]], "t": int(ts[ts.size() - 1]) if not ts.is_empty() else 0,
			"px": _len_px(a, res["path"])})
	out["pairs"] = pairs
	var reach: Array = []
	var zoc: Array = []
	for a in st["armies"]:
		var rc := CRules.reach6(st, a, 0)
		var nc := 0
		for v in rc:
			if v == 0:
				nc += 1
		reach.append({"k": "army%d" % int(a["id"]), "a": _area(nc)})
		var zr := CRules.zone_r(st, a)
		if zr > 0:
			zoc.append({"k": "army%d" % int(a["id"]), "a": _area(CGrid.disc_m(CState.cell(a), zr).size())})
	out["reach"] = reach
	out["zoc"] = zoc
	var sight: Array = []
	for f in CState.nf():
		var vis := CSight.compute(st, f)
		var nv := 0
		for v in vis:
			if v != 0:
				nv += 1
		sight.append({"k": "f%d" % f, "a": _area(nv)})
	out["sight"] = sight
	var lanes: Array = []
	var fl0 := {}
	for fl in st.get("fleets", []):
		if fl0.is_empty() or CFleet.speed(fl) < CFleet.speed(fl0):
			fl0 = fl
	out["fleet_speed"] = CFleet.speed(fl0) if not fl0.is_empty() else 0
	if CData.ships_on():
		CFleet.ensure()
	for id in CLanes.total():
		var cells := CLanes.cells_of(id)
		if cells.size() < 3:
			lanes.append({"k": "lane%d" % id, "t": -1, "px": -1})
			continue
		var s0 := cells[1]
		var s1 := cells[cells.size() - 2]
		var row := {"k": "lane%d" % id, "px": _len_px(cells[0], Array(cells).slice(1)), "t": -1}
		if not fl0.is_empty():
			var fl := fl0.duplicate(true)
			fl["x"] = CGrid.cx(s0)
			fl["y"] = CGrid.cy(s0)
			fl["moved"] = 0
			var res := CFleet.find_path(fl, s1, PackedByteArray(), false, 30, CGrid.m2(400000))
			if not res.is_empty():
				var ts: Array = res["t"]
				row["t"] = int(ts[ts.size() - 1]) if not ts.is_empty() else 0
		lanes.append(row)
	out["lanes"] = lanes
	# The siege ring: the farthest straight offset east of each settlement that on_ring counts, the largest.
	var ring := 0
	var f0 := int(std["f"])
	for r in CData.region_count():
		var s := CGrid.site(r)
		for d in range(1, 8):
			var c := CGrid.at(CGrid.cx(s) + d, CGrid.cy(s))
			if c < 0:
				break
			var probe := std.duplicate(true)
			probe["x"] = CGrid.cx(c)
			probe["y"] = CGrid.cy(c)
			var tmp := {"armies": [probe]}
			if CRules.on_ring(tmp, r, f0).is_empty():
				break
			ring = maxi(ring, d)
		break
	out["ring"] = ring * CGrid.cell_px()
	return out


var _explained := {}   # "<what>:<key>" -> {old, new, cause} for this pack
var _explained_used := 0


func _load_explained() -> void:
	_explained = {}
	var rows = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/grid_scale_explained.json"))
	if typeof(rows) != TYPE_ARRAY:
		return
	for e in rows:
		if str(e.get("pack", "")) == pack and str(e.get("cause", "")) != "":
			_explained[str(e["row"])] = e


## A row out of its limit passes when the explained list names it with the same old and new values and a cause.
func _explain(what: String, k: String, old: int, now: int) -> bool:
	var e = _explained.get("%s:%s" % [what, k], null)
	var hit: bool = e != null and int(e["old"]) == old and int(e["new"]) == now
	if hit:
		_explained_used += 1
	if detail or not hit:
		print("  %s %s: %d -> %d %s" % [what, k, old, now, ("explained: " + str(e["cause"])) if hit else ("NOT EXPLAINED" if e == null else "listed with other numbers (%d -> %d)" % [int(e["old"]), int(e["new"])])])
	return hit


func _pct(a: int, b: int) -> int:
	if a == b:
		return 0
	return absi(a - b) * 100 / maxi(1, absi(b))


## Rows of base and cur by key: [n, turns equal, max turn diff, max length %, max area %].
func _compare(base: Dictionary, cur: Dictionary) -> bool:
	var ok := true
	_load_explained()
	_explained_used = 0
	print("%-7s %6s %8s %9s %8s %8s %9s" % ["what", "rows", "t equal", "t max d", "len %", "area %", "explained"])
	for what in ["pairs", "lanes", "reach", "sight", "zoc"]:
		var bm := {}
		for row in base.get(what, []):
			bm[str(row["k"])] = row
		var n := 0
		var teq := 0
		var tmax := 0
		var lmax := 0
		var amax := 0
		var missing := 0
		var nexp := 0
		for row in cur[what]:
			var k := str(row["k"])
			if not bm.has(k):
				missing += 1
				continue
			var b: Dictionary = bm[k]
			n += 1
			if row.has("t"):
				var d := absi(int(row["t"]) - int(b["t"]))
				if d == 0:
					teq += 1
				tmax = maxi(tmax, d)
				var lp := _pct(int(row["px"]), int(b["px"]))
				if detail and (d > 0 or lp > 8):
					print("  %s %s: turns %d -> %d, px %d -> %d (%d %%)" % [what, k, int(b["t"]), int(row["t"]), int(b["px"]), int(row["px"]), lp])
				if lp > 8 and _explain(what, k, int(b["px"]), int(row["px"])):
					nexp += 1
				else:
					lmax = maxi(lmax, lp)
			if row.has("a"):
				var ap := _pct(int(row["a"]), int(b["a"]))
				if detail and ap > 12:
					print("  %s %s: area %d -> %d (%d %%)" % [what, k, int(b["a"]), int(row["a"]), ap])
				if ap > 12 and _explain(what, k, int(b["a"]), int(row["a"])):
					nexp += 1
				else:
					amax = maxi(amax, ap)
		missing += maxi(0, bm.size() - n)
		print("%-7s %6d %8s %9s %8s %8s %9d%s" % [what, n, str(teq) if what in ["pairs", "lanes"] else "-",
			str(tmax) if what in ["pairs", "lanes"] else "-", str(lmax) if what in ["pairs", "lanes"] else "-",
			str(amax) if what in ["reach", "sight", "zoc"] else "-", nexp, "  (%d rows unmatched)" % missing if missing > 0 else ""])
		if what in ["pairs", "lanes"] and n > 0:
			if teq * 100 < 90 * n or tmax > 1 or lmax > 8:
				ok = false
		if what in ["reach", "sight", "zoc"] and amax > 12:
			ok = false
		if missing > 0:
			ok = false
	var rp := _pct(int(cur["ring"]), int(base["ring"]))
	print("ring    base %d px, now %d px (%d %%)" % [int(base["ring"]), int(cur["ring"]), rp])
	# (2026-11-26, at the merge) the ring row passes through the explained file like a length or an area row: since stage 2p
	# contact is a disc of the old block's area, whose farthest straight cell centre is not the old block's
	if rp > 12 and not _explain("ring", "radius", int(base["ring"]), int(cur["ring"])):
		ok = false
	return ok


func _time() -> void:
	CGrid.pack_reset()
	var t0 := Time.get_ticks_usec()
	CGrid.ensure()
	var t_load := Time.get_ticks_usec() - t0
	var st := CState.new_campaign("probe", 1000, [], {}, [], pack)
	# One plan across the map: of the starting armies, the one with the farthest cell (straight distance) that it can
	# walk to (CGrid.reach over its side's block and zone masks, 30 turns), to that cell.
	var a: Dictionary = {}
	var best := -1
	var bd := -1
	for a2 in st["armies"]:
		var m := CRules.block_mask(st, int(a2["f"]))
		var zm := CRules.zone_mask(st, int(a2["f"]))
		var st2 := CState.cell(a2)
		var full2 := CState.full_mp(st, a2)
		if full2 <= 0 or zm[st2] > 0:
			continue
		var rt := CGrid.reach(st2, full2, full2, m, 29, zm)
		for c in CGrid.count():
			if rt[c] >= 0 and zm[c] == 0 and CGrid.site_region(c) < 0 and CGrid.d2(st2, c) > bd:
				bd = CGrid.d2(st2, c)
				best = c
				a = a2
	var start := CState.cell(a)
	var full := CState.full_mp(st, a)
	var cache := {}
	t0 = Time.get_ticks_usec()
	var res := CRules.plan_path(st, a, best, -1, CData.MODE_SIEGE, cache, 30)
	var t_plan := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	var res2 := CGrid.find_path(start, best, full, full, PackedByteArray(), PackedInt32Array(), false, 30, CGrid.m2(400000))
	var t_find := Time.get_ticks_usec() - t0
	# The audit's C8 costs (they grow with the cell count): one field per region (the AI's set, land), the masks and
	# the sight of every faction.
	CGrid.pack_reset()
	CGrid.ensure()
	t0 = Time.get_ticks_usec()
	for r in CData.region_count():
		CGrid.field(CGrid.site(r), CGrid.m(200))
	var t_fields := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	for f in CState.nf():
		CRules.block_mask(st, f)
		CRules.zone_mask(st, f)
	var t_masks := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	for f in CState.nf():
		CSight.compute(st, f)
	var t_sight := Time.get_ticks_usec() - t0
	print("time %s: %d region fields %.1f ms; block + zone masks of %d factions %.1f ms; sight of %d factions %.1f ms" % [
		pack, CData.region_count(), t_fields / 1000.0, CState.nf(), t_masks / 1000.0, CState.nf(), t_sight / 1000.0])
	print("time %s: CGrid load %.1f ms; plan_path across the map %.1f ms (%d cells, %s; masks included); find_path alone %.1f ms (%d cells, %d nodes)" % [
		pack, t_load / 1000.0, t_plan / 1000.0, (res.get("path", []) as Array).size(), "ok" if res.has("path") else str(res.get("why", "")),
		t_find / 1000.0, (res2.get("path", []) as Array).size(), CGrid.last_nodes])
