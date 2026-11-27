extends SceneTree
## The grid equivalence probe (2026-11-26, making the 10 px grid fast again): records every result of the campaign
## grid's searches that an optimisation of them must keep bit for bit, and compares against a recording.
##   fields: every region's static distance field (CGrid.field from its settlement, the AI's sea cost), land and
##           over the coastal water, as a SHA-256 of every value of every cell; CAI.site_dist's ring table;
##   find:   CGrid.find_path queries (land and water; short and across the map; with and without block / zone
##           masks, adjacent or not, different points and turn limits): the cells, turns and points of each;
##   plan:   CRules.plan_path for the starting armies to seeded destinations (masks of the state);
##   reach:  CGrid.reach from seeded cells (SHA-256 of the turn per cell);
##   fleet:  CFleet.find_path of the starting fleets to seeded sea cells (a pack with ships);
##   down:   walks down the region fields (CGrid.downhill) from seeded cells;
##   fleettab, fpath, freach: CFleet.ensure's tables, CFleet.find_path of seeded fleets, CFleet.reach;
##   turn, sight: 30 AI turns (seeds 1000, 1001): the state hash after each, CSight.compute at turns 1, 10, 20, 30.
## The queries come from a seeded integer xorshift (CState.rand's), so they are the same on every run.
## godot --headless --path . -s tests/grid_equiv_probe.gd -- --pack=rome|west --record=<file> | --compare=<file>
## [--time] (--time prints the wall time of each family).

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CRules := preload("res://campaign/crules.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CAI := preload("res://campaign/cai.gd")
const CLanes := preload("res://campaign/clanes.gd")

var pack := "rome"
var rec_path := ""
var cmp_path := ""
var timing := false
var _rng := 0x2545F491
var lines: PackedStringArray = []


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.substr(7)
		elif a.begins_with("--record="):
			rec_path = a.substr(9)
		elif a.begins_with("--compare="):
			cmp_path = a.substr(10)
		elif a == "--time":
			timing = true
	CData.use_pack(pack)
	_run()
	if rec_path != "":
		var fa := FileAccess.open(rec_path, FileAccess.WRITE)
		fa.store_string("\n".join(lines) + "\n")
		fa.close()
		print("recorded %d lines to %s" % [lines.size(), rec_path])
		print("RESULT: PASS")
	elif cmp_path != "":
		var base := FileAccess.get_file_as_string(cmp_path).split("\n", false)
		var tot := {}
		var eq := {}
		var bad := 0
		for i in maxi(base.size(), lines.size()):
			var a: String = base[i] if i < base.size() else ""
			var b: String = lines[i] if i < lines.size() else ""
			var fam := a.get_slice(" ", 0) if a != "" else b.get_slice(" ", 0)
			tot[fam] = int(tot.get(fam, 0)) + 1
			if a == b:
				eq[fam] = int(eq.get(fam, 0)) + 1
			else:
				bad += 1
				if bad <= 10:
					print("DIFF line %d\n  ref: %s\n  now: %s" % [i, a.left(300), b.left(300)])
		var parts: Array = []
		for fam in ["tables", "field", "fieldw", "ring", "find", "findw", "plan", "reach", "fleet", "lane", "down", "lanetab",
				"fleettab", "fpath", "freach", "turn", "sight"]:
			if tot.has(fam):
				parts.append("%s %d/%d" % [fam, int(eq.get(fam, 0)), int(tot[fam])])
		print("grid_equiv_probe %s: %s" % [pack, ", ".join(parts)])
		print("RESULT: %s" % ("PASS" if bad == 0 else "FAIL (%d lines differ)" % bad))
	quit()


func _r(n: int) -> int:
	var x := _rng
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	x &= 0xFFFFFFFF
	if x == 0:
		x = 0x5EED
	_rng = x
	return x % n if n > 0 else 0


func _sha(arr: PackedInt32Array) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(arr.to_byte_array())
	return hc.finish().hex_encode().left(24)


func _res(r: Dictionary) -> String:
	if r.is_empty():
		return "{}"
	return "%s t%s m%s" % [str(r.get("path", [])), str(r.get("t", [])), str(r.get("m", []))]


func _t(t0: int, what: String) -> void:
	if timing:
		print("time %s %s: %.1f ms" % [pack, what, (Time.get_ticks_usec() - t0) / 1000.0])


func _run() -> void:
	var t0 := Time.get_ticks_usec()
	CGrid.ensure()
	_t(t0, "ensure")
	var n := CGrid.count()
	var w := CGrid.width()
	var st := CState.new_campaign("probe", 1000, [], {}, [], pack)
	var ships := CData.ships_on()
	if ships:
		CFleet.ensure()
	var land: Array[int] = []
	var wet: Array[int] = []
	var sea: Array[int] = []
	for c in n:
		if CGrid.passable(c):
			land.append(c)
		elif CGrid.is_wet(c):
			wet.append(c)
		if ships and CFleet.is_sea(c):
			sea.append(c)
	var amph: Array[int] = land.duplicate()
	amph.append_array(wet)
	var sea_cost := CGrid.m(CAI.FIELD_SEA)
	# The loader's tables, cell by cell (region, cost, terrain, override, road, river, neighbours and step costs, with the
	# water steps too, sea links, crossings).
	var tb := PackedInt32Array()
	for c in n:
		tb.append(CGrid.region(c))
		tb.append(CGrid.cost(c))
		tb.append(CGrid.cell_terrain(c))
		tb.append(CGrid.terrain_override(c))
		tb.append(int(CGrid.is_road(c)))
		tb.append(CGrid.river_mask(c))
		for k in 8:
			var j := CGrid.at(c % w + CGrid.DX[k], c / w + CGrid.DY[k])
			tb.append(CGrid.step_cost(c, j) if j >= 0 else -7)
			tb.append(CGrid.step_cost_w(c, j) if j >= 0 else -7)
		for ln in CGrid.links(c):
			tb.append(int(ln[0]))
			tb.append(int(ln[1]))
	for r in CData.region_count():
		tb.append_array(CGrid.cells_of(r))
	for i in CGrid.crossing_count():
		for v in CGrid.crossing(i):
			tb.append(int(v))
	lines.append("tables %s" % _sha(tb))
	# Fields (the AI's set: every region's settlement).
	t0 = Time.get_ticks_usec()
	for r in CData.region_count():
		lines.append("field %d %s" % [r, _sha(CGrid.field(CGrid.site(r), sea_cost))])
	_t(t0, "fields land")
	t0 = Time.get_ticks_usec()
	if ships:
		for r in CData.region_count():
			lines.append("fieldw %d %s" % [r, _sha(CGrid.field(CGrid.site(r), sea_cost, true))])
	_t(t0, "fields water")
	var ring := PackedInt32Array()
	for r in CData.region_count():
		for k in 8:
			var c: int = land[_r(land.size())]
			ring.append(CAI.site_dist(c, r, true))
			ring.append(CAI.site_dist(c, r, false))
			if ships:
				ring.append(CAI.site_dist(c, r, k % 2 == 0, true))
	lines.append("ring %s" % _sha(ring))
	# Masks: the state's of each faction, and seeded blobs.
	var masks: Array = []
	for f in CState.nf():
		masks.append([CRules.block_mask(st, f), CRules.zone_mask(st, f)])
	for k in 4:
		var bm := PackedByteArray()
		bm.resize(n)
		var zm := PackedInt32Array()
		zm.resize(n)
		for j in 40:
			var c: int = land[_r(land.size())]
			for d in CGrid.disc(c, 2 + _r(CGrid.m(4))):
				if j % 2 == 0:
					bm[d] = 1
				else:
					zm[d] += 1
		masks.append([bm, zm])
	# find_path, land and water.
	t0 = Time.get_ticks_usec()
	for q in 700:
		var water := ships and q % 3 == 2
		var pool: Array[int] = amph if water else land
		var a: int = pool[_r(pool.size())]
		var b: int
		if q % 4 == 0:
			var ax := a % w + _r(81) - 40
			var ay := a / w + _r(81) - 40
			b = CGrid.at(clampi(ax, 0, w - 1), clampi(ay, 0, CGrid.height() - 1))
			if not (CGrid.passable(b) or (water and CGrid.is_wet(b))):
				b = pool[_r(pool.size())]
		else:
			b = pool[_r(pool.size())]
		var full := CGrid.m(20 + _r(100))
		var mp := _r(full + 1)
		var adj := _r(3) == 0
		var mt: int = [1, 2, 6, 12, 30][_r(5)]
		var mk := _r(masks.size() + 3)
		var bm := PackedByteArray()
		var zm := PackedInt32Array()
		if mk < masks.size():
			bm = masks[mk][0]
			zm = masks[mk][1]
			if bm[a] != 0 or zm[a] > 0:
				zm = PackedInt32Array()
		var mn := -1 if _r(2) == 0 else CGrid.m2(400 * mt if mt <= 2 else 1500 + 1500 * mini(mt, 6))
		var res := CGrid.find_path(a, b, full, mp, bm, zm, adj, mt, mn, water)
		lines.append("%s %d %d %d %d %d %d %d %d nodes%d %s" % ["findw" if water else "find", q, a, b, full, mp, int(adj), mt, mk,
			CGrid.last_nodes, _res(res)])
	_t(t0, "find_path x700")
	# plan_path of the starting armies.
	t0 = Time.get_ticks_usec()
	var armies: Array = st["armies"]
	for q in 160:
		var ar: Dictionary = armies[_r(armies.size())]
		var dest: int
		if q % 3 == 0:
			dest = CGrid.site(_r(CData.region_count()))
		else:
			dest = land[_r(land.size())]
		var mode: int = [CData.MODE_SIEGE, CData.MODE_MARCH][_r(2)]
		var res := CRules.plan_path(st, ar, dest, -1, mode, {}, [2, 6, 12, 30][_r(4)])
		var aim: Dictionary = res.get("aim", {})
		lines.append("plan %d %d %d %d %s %s %s" % [q, int(ar["id"]), dest, mode, str(res.get("why", "")), str(aim.get("cell", "")), _res(res)])
	_t(t0, "plan_path x160")
	# reach.
	t0 = Time.get_ticks_usec()
	for q in 60:
		var water := ships and q % 2 == 1
		var pool: Array[int] = amph if water else land
		var a: int = pool[_r(pool.size())]
		var full := CGrid.m(20 + _r(100))
		var mk := _r(masks.size() + 2)
		var bm := PackedByteArray()
		var zm := PackedInt32Array()
		if mk < masks.size():
			bm = masks[mk][0]
			zm = masks[mk][1]
		var rt := CGrid.reach(a, full, _r(full + 1), bm, _r(4), zm, water)
		lines.append("reach %d %d %d %s" % [q, a, full, _sha(rt)])
	_t(t0, "reach x60")
	# Fleets.
	t0 = Time.get_ticks_usec()
	if ships and not (st["fleets"] as Array).is_empty() and not sea.is_empty():
		var fls: Array = st["fleets"]
		for q in 120:
			var fl: Dictionary = fls[_r(fls.size())]
			var goal: int = sea[_r(sea.size())]
			var res := CFleet.find_path(fl, goal, PackedByteArray(), _r(3) == 0)
			lines.append("fleet %d %d %d %s" % [q, int(fl["id"]), goal, _res(res)])
	_t(t0, "fleet x120")
	# Sea lane routes (CLanes): every lane and exit, and seeded routes between sea and port cells.
	t0 = Time.get_ticks_usec()
	for i in CData.SEA_LANES.size():
		lines.append("lane L%d %s" % [i, str(CLanes.lane(i))])
	for i in CData.SEA_LANE_EXITS.size():
		lines.append("lane X%d %s" % [i, str(CLanes.exit_lane(i))])
	if not sea.is_empty():
		var ports: Array[int] = []
		for r in CData.region_count():
			if CGrid.port(r) >= 0:
				ports.append(CGrid.port(r))
		for q in 40:
			var a: int = ports[_r(ports.size())] if q % 2 == 0 and not ports.is_empty() else sea[_r(sea.size())]
			var b: int = sea[_r(sea.size())]
			lines.append("lane R%d %d %d %s" % [q, a, b, str(CLanes.route(a, b))])
	_t(t0, "lanes")
	# downhill walks.
	for q in 60:
		var r := _r(CData.region_count())
		var water := ships and q % 2 == 1
		var fld := CGrid.field(CGrid.site(r), sea_cost, water)
		var pool: Array[int] = amph if water else land
		var c: int = pool[_r(pool.size())]
		var walk: Array = [c]
		for i in 4000:
			c = CGrid.downhill(fld, c, sea_cost, water)
			if c < 0:
				break
			walk.append(c)
		lines.append("down %d %d %s" % [q, r, str(walk)])
	# The lane tables: the open sea, cell by cell.
	var op := PackedInt32Array()
	for c in n:
		op.append(int(CLanes.is_open(c)))
	lines.append("lanetab %s" % _sha(op))
	if ships:
		_fleet_probe(st, sea)
	_turn_probe()


func _shab(arr: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(arr)
	return hc.finish().hex_encode().left(24)


## (2026-11-26, the fleet tables) CFleet.ensure's tables cell by cell, CFleet.find_path of seeded fleets (one to three
## ships of seeded rows: speeds, oared, coastal) between seeded sea cells (and coast cells, adjacent), with and without
## block masks, moved or not, different turn limits; CFleet.reach of some.
func _fleet_probe(st: Dictionary, sea: Array[int]) -> void:
	var t0 := Time.get_ticks_usec()
	lines.append("fleettab sea %s" % _shab(CFleet._sea))
	lines.append("fleettab cd %s" % _shab(CFleet._cd))
	lines.append("fleettab snb %s" % _sha(CFleet._snb))
	lines.append("fleettab harb %s" % str(CFleet._harb))
	lines.append("fleettab dock %s" % str(CFleet._dock))
	lines.append("fleettab beach %s" % str(CFleet._beach))
	lines.append("fleettab costw %s" % str(CFleet._cost_w))
	lines.append("fleettab ccomp %s" % _sha(CFleet._ccomp))
	lines.append("fleettab wet %s" % _shab(CGrid._wet))
	var n := CGrid.count()
	var w := CGrid.width()
	var lim := CGrid.m(int(CData.ship_const("COASTAL_CELLS", 2)))
	var coast_sea: Array[int] = []
	for c in sea:
		if CFleet.coast_dist(c) <= lim:
			coast_sea.append(c)
	var shore: Array[int] = []
	for r in CData.region_count():
		if CFleet.beach(r) >= 0:
			shore.append(CFleet.beach(r))
	var rows := CData.ship_rows()
	var blocks: Array = [PackedByteArray()]
	for f in CState.nf():
		blocks.append(CFleet.block_mask(st, f))
	for k in 3:
		var bm := PackedByteArray()
		bm.resize(n)
		for j in 30:
			var c: int = sea[_r(sea.size())]
			for d in CGrid.disc(c, 2 + _r(CGrid.m(4))):
				bm[d] = 1
		blocks.append(bm)
	for q in 300:
		var ships: Array = []
		var kk := PackedStringArray()
		for j in 1 + _r(3):
			var key := str(rows[_r(rows.size())]["key"])
			ships.append({"t": key})
			kk.append(key)
		var fl := {"id": 900 + q, "f": 0, "ships": ships, "carry": [], "moved": 1 if _r(5) == 0 else 0}
		var pool: Array[int] = coast_sea if CFleet.coastal(fl) and not coast_sea.is_empty() else sea
		var a: int = pool[_r(pool.size())]
		CFleet.place(fl, a)
		var b: int
		var adj := _r(3) == 0
		var kind := _r(4)
		if kind == 0:
			b = CGrid.at(clampi(a % w + _r(61) - 30, 0, w - 1), clampi(a / w + _r(61) - 30, 0, CGrid.height() - 1))
		elif kind == 1 and not shore.is_empty():
			b = shore[_r(shore.size())]
			adj = true
		else:
			b = pool[_r(pool.size())]
		var bi := _r(blocks.size())
		var bm: PackedByteArray = blocks[bi]
		var mt: int = [1, 3, 12, 12][_r(4)]
		var res := CFleet.find_path(fl, b, bm, adj, mt)
		lines.append("fpath %d %s %d %d %d %d %d %d sp%d w%d c%d %s" % [q, ",".join(kk), a, b, int(adj), bi, mt, int(fl["moved"]),
			CFleet.speed(fl), int(CFleet.sails(fl)), int(CFleet.coastal(fl)), _res(res)])
		if q % 10 == 0:
			fl["moved"] = 0
			lines.append("freach %d %s" % [q, _sha(CFleet.reach(st, fl, _r(4)))])
	_t(t0, "fleet tables + fpath x300")


## (2026-11-26) 30 turns of the AI campaign (seeds 1000 and 1001): the state hash after every turn (the fleet moves,
## everything), and every faction's sight (CSight.compute) at turns 1, 10, 20 and 30.
func _turn_probe() -> void:
	var CTurn = load("res://campaign/cturn.gd")
	var CSight = load("res://campaign/csight.gd")
	for sd in [1000, 1001]:
		var t0 := Time.get_ticks_usec()
		var st := CState.new_campaign("sim", sd, [], {}, [], pack)
		for t in range(1, 31):
			st = CTurn.resolve_turn(st, [])
			lines.append("turn %d %d %d" % [sd, t, CState.state_hash(st)])
			if t == 1 or t % 10 == 0:
				var parts := PackedStringArray()
				for f in CState.nf():
					parts.append(_shab(CSight.compute(st, f)))
				lines.append("sight %d %d %s" % [sd, t, " ".join(parts)])
		_t(t0, "30 turns seed %d" % sd)
