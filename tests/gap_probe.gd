extends SceneTree
## Units file through openings (docs/design/battle_sim.md "Units file through openings (as built, 2026-11-11)"): a probe.
## On walls-1 palisade maps (Rome's ring at level 1 and level 0, the native lesson's West ring village, the West
## port's harbour fort with its sally port) one unit of side 0 standing outside in its default formation is ordered
## to a point 30 m inside through one opening (an open gate, the sally port, a breached stretch; every other gate
## shut, so the route is through that opening), no AI, the only enemy far off in a corner. The same move again with
## the formation forced narrow to the opening (the owner's workaround: the player's narrowest that fits, at least
## MIN_FILES). Per case and seed: the time until every man is inside, the order done and the men on their places,
## (at most 1 in 20 more than 5 m off) against the straight-line march time; the men still outside and the men more than 5 m off their places after
## 120 s; the ball: the most men within 10 m of the opening's middle at once, and how many there at 60 s.
##   godot --headless --path . --script res://tests/gap_probe.gd [-- --only=MAP --type=KEY --seeds=N --md=FILE --check]
## --check: exits 1 unless, at the gates of the palisade maps (rome1, rome0, native: openings narrower than every
## unit's frontage; the breaches here are wider than the lines), every line, pike and horse case in its default
## formation has all men inside and the order done within 180 s on every seed, within 1.5 x the narrow formation's
## mean time + 10 s. (The fort's sally port, the skirmishers (their loose order leaves 4-6 men more than 5 m off
## their places on 2 of 28 gate runs, before and after) and the batteries are measured, not checked.)
## Both modes also give (stragglers' following, 2026-11-12) t90: the mean time until the order is done with 9 men in
## 10 within 5 m of their places ("n never" for runs that did not get there); stuck: the most men at once more than
## 5 m off their places that have not moved a metre in 10 s (mean over the seeds, worst), and those left at the end of
## the runs that never arrived (summed).
## --trace: per 5 s of the first two seeds the order, files, gap, anchor and the men outside / off their places.
## --png=DIR: top views every 15 s of the first two seeds.
## --men (with --trace, --town): per 10 s up to six men more than 20 m off their places (where, his straggler state).
## --town, batteries (a man's way back, 2026-11-21): "piece gap" the least distance between two of the battery's working
## pieces at rest (after arriving, once no piece has moved for 2 s, at most 90 s more; at the run's end if it never
## arrived), exact, the worst seed; "crew far" the farthest any of its men then stands from his place, the worst seed.
## --stone (with --town): the Rome maps also run stone throwers (row "guns2"; measured, not checked, as "guns").
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024
const TPS := 10
const START_OUT := 45     # the unit's middle this far outside the opening, m
const DEST_IN := 30       # the move's point this far inside, m
const LIMIT := 1800       # ticks after the order
const ORDER_T := 5

const MAPS := ["rome1", "rome0", "native", "westfort"]
const TYPES := {
	"rome": [["line", "heavy", 120], ["pikes", "pike", 120], ["horse", "cav", 60], ["skirm", "javelin", 80], ["guns", "bolt", 0]],
	"west": [["line", "musketeers", 100], ["pikes", "w_pikemen", 120], ["horse", "lancers", 60], ["skirm", "buccaneers", 60],
		["guns", "light_gun", 12]],
}

var _bad := PackedStringArray()
var png := ""
var trace := false
var town := false
var men := false
var stone := false


func _init() -> void:
	var only := ""
	var type_only := ""
	var seeds := 4
	var md := ""
	var check := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
		elif a.begins_with("--type="):
			type_only = a.substr(7)
		elif a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--md="):
			md = a.substr(5)
		elif a.begins_with("--png="):
			png = a.substr(6)
		elif a == "--trace":
			trace = true
		elif a == "--town":
			town = true
		elif a == "--men":
			men = true
		elif a == "--stone":
			stone = true
		elif a == "--check":
			check = true
	if town:
		_town_main(only, type_only, seeds, md, check)
		return
	var lines := PackedStringArray()
	lines.append("| map | opening | width m | unit | files | formation | arrived | time s (mean, worst) | straight s | x straight | outside @120 s | off place @120 s | ball max | ball @60 s | t90 s | stuck (mean max, worst) | stuck at end |")
	lines.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for mp in MAPS:
		if only != "" and only != mp:
			continue
		var geo := _geometry(mp)
		var pack: String = "west" if mp == "native" or mp == "westfort" else "rome"
		for op in geo["openings"]:
			if mp == "westfort" and op["kind"] == "gate" and int(op["w"]) > 4:
				continue  # (the fort's town gate: its outside is the town; the sally port is the case here)
			for ty in TYPES[pack]:
				if type_only != "" and type_only != ty[0]:
					continue
				var res := {}
				for narrow in [false, true]:
					var rs: Array = []
					for sd in seeds:
						rs.append(_run(mp, geo, op, ty, narrow, 11 + sd * 101, sd % 2))
					res[narrow] = rs
					var line := _row(mp, op, ty, narrow, rs)
					lines.append(line)
					print(line)
				if check and mp != "westfort" and ty[0] != "guns" and ty[0] != "skirm" and op["kind"] == "gate":
					_check_case(mp, op, ty, res)
	if md != "":
		var f := FileAccess.open(md, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
	if check:
		if _bad.is_empty():
			print("gap_probe --check: PASS")
			quit(0)
		else:
			for b in _bad:
				print("FAIL ", b)
			print("gap_probe --check: FAIL (%d)" % _bad.size())
			quit(1)
		return
	quit(0)


func _check_case(mp: String, op: Dictionary, ty: Array, res: Dictionary) -> void:
	var nsum := 0
	var nn := 0
	for r in res[true]:
		if r["t"] >= 0:
			nsum += r["t"]
			nn += 1
	var lim := LIMIT
	if nn > 0:
		lim = mini(LIMIT, nsum / nn * 3 / 2 + 100)
	for r in res[false]:
		if r["t"] < 0 or r["t"] > lim:
			_bad.append("%s %s %s: default formation %s (limit %.1f s; outside %d)" % [mp, op["name"], ty[0],
				"not in" if r["t"] < 0 else "%.1f s" % (r["t"] / 10.0), lim / 10.0, r["out"]])


func _row(mp: String, op: Dictionary, ty: Array, narrow: bool, rs: Array) -> String:
	var arr := 0
	var tsum := 0
	var worst := 0
	var out := 0
	var off := 0
	var bmax := 0
	var b60 := 0
	var st := 0
	var files := 0
	for r in rs:
		if r["t"] >= 0:
			arr += 1
			tsum += r["t"]
			worst = maxi(worst, r["t"])
		else:
			worst = LIMIT + 1
		out += r["out"]
		off += r["off"]
		bmax = maxi(bmax, r["bmax"])
		b60 += r["b60"]
		st = r["straight"]
		files = r["files"]
	var n := rs.size()
	var mean := tsum / maxi(arr, 1)
	var tm := ("%.1f, %.1f" % [mean / 10.0, worst / 10.0]) if arr == n else ("%s, >%d" % ["%.1f" % (mean / 10.0) if arr > 0 else "-", LIMIT / 10])
	return "| %s | %s | %d | %s %s | %d | %s | %d / %d | %s | %.1f | %s | %.1f | %.1f | %d | %.1f |" % [mp, op["name"], op["w"],
		ty[0], ty[1], files, "narrow" if narrow else "default", arr, n, tm, st / 10.0,
		("%.2f" % (float(mean) / maxi(st, 1))) if arr > 0 else "-", out / float(n), off / float(n), bmax, b60 / float(n)] + _mon_cols(rs)


func _scenario(mp: String) -> Dictionary:
	match mp:
		"rome1":
			return Scenarios.siege_test(11, 1, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1)
		"rome0":
			return Scenarios.siege_test(11, 0, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1)
		"native":
			return Scenarios.native_lesson([])
		"westfort":
			return Scenarios.west_town(21, 1, 1, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	return {}


## The map's openings (every gate; one breach: the stretch whose middle is farthest from every gate), read off a
## set-up sim with the scenario's own units.
func _geometry(mp: String) -> Dictionary:
	var sc := _scenario(mp)
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	var sim := BattleSim.new()
	sim.setup(sc.duplicate(true), 1)
	var ops: Array = []
	for g in sim.n_gates:
		var nm := "gate %d" % g
		if sim.g_hw[g] <= 2:
			nm = "postern %d" % g
		ops.append({"name": nm, "kind": "gate", "i": g, "x": sim.g_x[g], "y": sim.g_y[g], "dir": sim.g_dir[g], "w": 2 * sim.g_hw[g]})
	if mp != "westfort":
		# The breach: of the stretches 16 m long or more, the one farthest from every gate whose inside has room
		# (a point for _dest with 12 m open round it and a clear way from the stretch's middle).
		var order: Array = []
		for sg in sim.ws_x0.size():
			var ln := FM.approx_len(sim.ws_x1[sg] - sim.ws_x0[sg], sim.ws_y1[sg] - sim.ws_y0[sg]) / M
			if sim.ws_hp0[sg] <= 0 or ln < 16:
				continue
			var mx: int = (sim.ws_x0[sg] + sim.ws_x1[sg]) / 2
			var my: int = (sim.ws_y0[sg] + sim.ws_y1[sg]) / 2
			var dmin := 1 << 40
			for g in sim.n_gates:
				dmin = mini(dmin, FM.approx_len(mx - sim.g_x[g], my - sim.g_y[g]))
			order.append([-dmin, sg, ln, mx, my])
		order.sort()
		for e in order:
			var op := {"name": "breach %d" % e[1], "kind": "breach", "i": e[1], "x": e[3], "y": e[4], "dir": sim.ws_dir[e[1]], "w": e[2]}
			if _dest(sim, op, true).x >= 0:
				ops.append(op)
				break
	var dest := {}
	for op in ops:
		dest[op["name"]] = _dest(sim, op)
	return {"sc": sc, "openings": ops, "dest": dest}


## The move's point: the first inward of the opening (DEST_IN m on, then on and to the sides) whose ground is open
## for 12 m round (then 10, 8) with a clear way to it from the opening's middle (so the unit forms up clear of
## the houses and is not routed by an alley; the town's own gates shut). strict: only 12 m, else (-1, -1).
func _dest(sim, op: Dictionary, strict: bool = false) -> Vector2i:
	var c := FM.cos_a(op["dir"])
	var s := FM.sin_a(op["dir"])
	for r in ([12] if strict else [12, 10, 8]):
		for d in range(DEST_IN, 80, 2):
			for lat in [0, 4, -4, 8, -8, 12, -12, 16, -16, 20, -20, 24, -24]:
				var x: int = op["x"] - c * d * M / FM.TRIG_ONE - s * lat * M / FM.TRIG_ONE
				var y: int = op["y"] - s * d * M / FM.TRIG_ONE + c * lat * M / FM.TRIG_ONE
				var ok := true
				for j in range(-r, r + 1, 2):
					for i in range(-r, r + 1, 2):
						if ok and i * i + j * j <= r * r and (sim.nav_at(x + i * M, y + j * M) & MapGen.NAV_GROUND) == 0:
							ok = false
				if ok:
					# (from 6 m inside the opening: the wall's own cells are not ground while it stands)
					var x0: int = op["x"] - c * 6 * M / FM.TRIG_ONE
					var y0: int = op["y"] - s * 6 * M / FM.TRIG_ONE
					var n := FM.approx_len(x - x0, y - y0) / M + 1
					for k in range(0, n + 1):
						for w in [-3, 0, 3]:
							if ok and (sim.nav_at(x0 + (x - x0) * k / n - s * w * M / FM.TRIG_ONE,
									y0 + (y - y0) * k / n + c * w * M / FM.TRIG_ONE) & MapGen.NAV_GROUND) == 0:
								ok = false
				if ok:
					return Vector2i(x, y)
	if strict:
		return Vector2i(-1, -1)
	return Vector2i(op["x"] - c * DEST_IN * M / FM.TRIG_ONE, op["y"] - s * DEST_IN * M / FM.TRIG_ONE)


func _run(mp: String, geo: Dictionary, op: Dictionary, ty: Array, narrow: bool, sd: int, oblique: int = 0) -> Dictionary:
	var sc: Dictionary = (geo["sc"] as Dictionary).duplicate(true)
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	var t := UT.index_of(str(ty[1]))
	var cnt: int = ty[2] if int(ty[2]) > 0 else UT.size_of(t)
	var c := FM.cos_a(op["dir"])
	var s := FM.sin_a(op["dir"])
	var lat := 35 * oblique * (1 if sd % 4 < 2 else -1)
	var sx: int = op["x"] + (c * START_OUT - s * lat) * M / FM.TRIG_ONE
	var sy: int = op["y"] + (s * START_OUT + c * lat) * M / FM.TRIG_ONE
	var dp: Vector2i = geo["dest"][op["name"]]
	var dx: int = dp.x
	var dy: int = dp.y
	var face := (int(op["dir"]) + 512) & FM.ANGLE_MASK
	var sface := FM.atan2_a(op["y"] - sy, op["x"] - sx) if oblique != 0 else face
	var w_m: int = sc["width_m"]
	var h_m: int = sc["height_m"]
	var foe_x := 15 if sx / M > w_m / 2 else w_m - 15
	var foe_y := 15 if sy / M > h_m / 2 else h_m - 15
	sc["units"] = [Scenarios.unit(0, t, cnt, sx / M, sy / M, sface),
		Scenarios.unit(1, UT.index_of("javelin" if mp.begins_with("rome") else "buccaneers"), 10, foe_x, foe_y, 0)]
	var sim := BattleSim.new()
	sim.setup(sc, sd)
	# Every gate shut but the one under test; the inside (the town's ground reached from the move's point with the
	# opening still shut); then the opening opened.
	for g in sim.n_gates:
		if sim.g_state[g] != BattleSim.GATE_CLOSED:
			sim.g_state[g] = BattleSim.GATE_CLOSED
			sim._gate_cells(g)
	var inside := _flood(sim, dx, dy)
	if op["kind"] == "gate":
		sim.g_state[op["i"]] = BattleSim.GATE_OPEN
		sim._gate_cells(op["i"])
	else:
		sim._breach(op["i"], 1)
	var fsp := UT.stat(t, "file_sp")
	var files: int = sim.files_of(0)
	var width := files * fsp
	if narrow:
		width = mini(width, (int(op["w"]) - 2) * M)
		files = BattleSim.width_to_files(width, sim.u_alive[0], t)
	var st := FM.approx_len(dx - sim.u_ax[0], dy - sim.u_ay[0]) / maxi(sim.t_walk[t], 1)
	sim.queue_order(BattleSim.make_move_order(ORDER_T, 0, dx, dy, face, width, 0))
	var arrived := -1
	var bmax := 0
	var b60 := 0
	var out120 := 0
	var off120 := 0
	var mon := {}
	for k in ORDER_T + LIMIT:
		sim.step()
		var rel := sim.tick - ORDER_T
		if rel <= 0:
			continue
		if png != "" and sd < 300 and rel % 150 == 0:
			_shot(sim, op, "%s/%s_%s_%s_%s%d_%03d.png" % [png, mp, str(op["name"]).replace(" ", ""), ty[0], "n" if narrow else "d", oblique, rel / 10])
		if trace and sd < 300 and rel % 50 == 0:
			print("  t %3d s  order %d  sq %d files %d  gap %s  anchor %d,%d  out %d  off5 %d  stuck %d" % [rel / 10, sim.u_order[0], sim.u_sq[0],
				sim.files_of(0), ("%d,%d w%.1f" % [sim.u_gpx[0] / M, sim.u_gpy[0] / M, sim.u_gpw[0] / float(M)]) if "u_gpx" in sim and sim.u_gpx[0] >= 0 else "-",
				sim.u_ax[0] / M, sim.u_ay[0] / M, _outside(sim, inside), _off(sim, 5 * M), sim.u_stuck[0]])
		if trace and rel == LIMIT - 10:
			var bb: int = sim.u_slot_base[0]
			for q: int in sim.u_alive[0]:
				var i: int = sim.slot_soldier[bb + q]
				var px: int = sim.u_ax[0] + sim.off_x[bb + q]
				var py: int = sim.u_ay[0] + sim.off_y[bb + q]
				if FM.approx_len(px - sim.pos_x[i], py - sim.pos_y[i]) > 5 * M:
					print("    man %d at %.1f,%.1f place %.1f,%.1f in %d" % [q, sim.pos_x[i] / float(M), sim.pos_y[i] / float(M), px / float(M), py / float(M), inside[_cell(sim, sim.pos_x[i], sim.pos_y[i])]])
		if rel % 10 == 0:
			_mon(sim, mon, rel)
			var b := 0
			for q: int in sim.u_alive[0]:
				var i: int = sim.slot_soldier[sim.u_slot_base[0] + q]
				if FM.approx_len(sim.pos_x[i] - op["x"], sim.pos_y[i] - op["y"]) <= 10 * M:
					b += 1
			bmax = maxi(bmax, b)
			if rel == 600:
				b60 = b
		if rel == 1200 or (arrived >= 0 and rel < 1200):
			if rel == 1200:
				out120 = _outside(sim, inside)
				off120 = _off(sim, 5 * M)
		if arrived < 0 and sim.u_order[0] == BattleSim.O_NONE and rel > 2 and _outside(sim, inside) == 0 \
				and _off(sim, 5 * M) <= sim.u_alive[0] / 20:
			arrived = rel
			if int(mon.get("t90", -1)) < 0:
				mon["t90"] = rel
			break
	return {"t": arrived, "straight": st, "out": out120, "off": off120, "bmax": bmax, "b60": b60, "files": files,
		"t90": int(mon.get("t90", -1)), "stk_max": int(mon.get("stk_max", 0)), "stk_end": int(mon.get("stk", 0)) if arrived < 0 else 0}


## Men of unit 0 not on an inside cell whose places are inside (a narrow column's tail still in the opening or
## outside it, its places there, does not count).
func _outside(sim, inside: PackedByteArray) -> int:
	var n := 0
	var b: int = sim.u_slot_base[0]
	for q: int in sim.u_alive[0]:
		var i: int = sim.slot_soldier[b + q]
		if inside[_cell(sim, sim.pos_x[i], sim.pos_y[i])] == 0 \
				and inside[_cell(sim, sim.u_ax[0] + sim.off_x[b + q], sim.u_ay[0] + sim.off_y[b + q])] != 0:
			n += 1
	return n


func _cell(sim, x: int, y: int) -> int:
	return clampi(y >> 11, 0, sim.ob_h - 1) * sim.ob_w + clampi(x >> 11, 0, sim.ob_w - 1)


## Men of unit 0 farther than d from their places.
func _off(sim, d: int) -> int:
	var n := 0
	var b: int = sim.u_slot_base[0]
	for q: int in sim.u_alive[0]:
		var k: int = b + q
		var i: int = sim.slot_soldier[k]
		if FM.approx_len(sim.u_ax[0] + sim.off_x[k] - sim.pos_x[i], sim.u_ay[0] + sim.off_y[k] - sim.pos_y[i]) > d:
			n += 1
	return n


## Ground cells reached from (x, y) (4-neighbour flood over NAV_GROUND).
func _flood(sim, x: int, y: int) -> PackedByteArray:
	var w: int = sim.ob_w
	var h: int = sim.ob_h
	var m := PackedByteArray()
	m.resize(w * h)
	var st := PackedInt32Array()
	var c0 := clampi(y >> 11, 0, h - 1) * w + clampi(x >> 11, 0, w - 1)
	if (sim.nav[c0] & MapGen.NAV_GROUND) == 0:
		# (the point on a house: the nearest ground cell in rings)
		for r in range(1, 8):
			var found := false
			for dj in range(-r, r + 1):
				for di in range(-r, r + 1):
					var cc := clampi((y >> 11) + dj, 0, h - 1) * w + clampi((x >> 11) + di, 0, w - 1)
					if not found and (sim.nav[cc] & MapGen.NAV_GROUND) != 0:
						c0 = cc
						found = true
			if found:
				break
	m[c0] = 1
	st.append(c0)
	while not st.is_empty():
		var c: int = st[st.size() - 1]
		st.remove_at(st.size() - 1)
		var ci := c % w
		var cj := c / w
		for nb in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var ni: int = ci + nb[0]
			var nj: int = cj + nb[1]
			if ni < 0 or nj < 0 or ni >= w or nj >= h:
				continue
			var nc := nj * w + ni
			if m[nc] == 0 and (sim.nav[nc] & MapGen.NAV_GROUND) != 0:
				m[nc] = 1
				st.append(nc)
	return m


## Top view of 100 x 100 m round the opening, 4 px a metre: the obstacle cells, unit 0's men (its front rank lighter),
## the anchor a cross.
func _shot(sim, op: Dictionary, path: String) -> void:
	var x0: int = op["x"] - 50 * M
	var y0: int = op["y"] - 50 * M
	var img := Image.create(400, 400, false, Image.FORMAT_RGB8)
	img.fill(Color(0.85, 0.82, 0.7))
	for py in 400:
		for px in 400:
			var x := x0 + px * M / 4
			var y := y0 + py * M / 4
			if x < 0 or y < 0 or (x >> 11) >= sim.ob_w or (y >> 11) >= sim.ob_h:
				continue
			var k: int = sim.obs[(y >> 11) * sim.ob_w + (x >> 11)]
			if k == MapGen.C_OPEN:
				continue
			var col := Color(0.3, 0.3, 0.3)
			if k == MapGen.C_BUILDING:
				col = Color(0.55, 0.35, 0.2)
			elif k == MapGen.C_RUBBLE:
				col = Color(0.75, 0.6, 0.4)
			elif MapGen.is_gate(k):
				col = Color(0.8, 0.2, 0.2) if (sim.nav[(y >> 11) * sim.ob_w + (x >> 11)] & MapGen.NAV_GROUND) == 0 else Color(0.95, 0.75, 0.7)
			img.set_pixel(px, py, col)
	var files: int = sim.files_of(0)
	for q: int in sim.u_alive[0]:
		var i: int = sim.slot_soldier[sim.u_slot_base[0] + q]
		var cx: int = (sim.pos_x[i] - x0) * 4 / M
		var cy: int = (sim.pos_y[i] - y0) * 4 / M
		var col := Color(0.15, 0.25, 0.8) if q >= files else Color(0.5, 0.65, 1.0)
		for yy in range(-1, 2):
			for xx in range(-1, 2):
				if cx + xx >= 0 and cx + xx < 400 and cy + yy >= 0 and cy + yy < 400:
					img.set_pixel(cx + xx, cy + yy, col)
	var ax: int = (sim.u_ax[0] - x0) * 4 / M
	var ay: int = (sim.u_ay[0] - y0) * 4 / M
	for d in range(-4, 5):
		for e in [[ax + d, ay], [ax, ay + d]]:
			if e[0] >= 0 and e[0] < 400 and e[1] >= 0 and e[1] < 400:
				img.set_pixel(e[0], e[1], Color(1, 0, 0))
	img.save_png(path)



# ------------------------------------------------------------------ towns ---
## --town (the owner: "the narrow filing is also affecting ability to walk around the cities"): on four town maps
## (`wtown` a West open town (west_town 12, level 1, walls 0), `polis` a Rome walled polis (siege_test 11, level 2,
## walls 1, plan polis), `ftown` the West port at walls 1 (its harbour fort's gate open): from its town square into
## the fort), `castrum` a Rome walled castrum (siege_test 11, level 2, walls 1; street widths 2026-11-20) one unit of side 0 in its default formation, no AI, the only enemy far off, is ordered:
##   across: from the open spot (8 m clear) nearest 100 m west of the town's middle to the one nearest 100 m east;
##   street: from the square nearest the town's middle (the widest clear spot) to the open spot (8 m clear) 50-140 m off whose
##     way has the most waypoints (at least 3: two corners) and a gap narrower than 12 m on it;
##   stop: the same way, but the move ends in the narrowest point of it, facing along the street;
##   fort (ftown only): from the square into the fort's parade through its town gate.
## Per case and seed: arrival (the order done, at most 1 in 20 men more than 5 m off his place, within 240 s or twice
## the way's march time), the
## time against the way's length at march speed, the men more than 20 m from their places at 120 s (left behind),
## the ball (the most men within 10 m of a waypoint the anchor is 20 m past, at once; the mean at 60 s), and at the
## end the files it stands in by seed (its ordered files where the goal's ground allows: re-formed).
const TOWN_MAPS := ["wtown", "polis", "ftown", "castrum"]
const TLIMIT := 2400


func _town_sc(mp: String) -> Dictionary:
	match mp:
		"wtown":
			return Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
		"castrum":
			return Scenarios.siege_test(11, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_CASTRUM)
		"polis":
			return Scenarios.siege_test(11, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_POLIS)
		"ftown":
			return Scenarios.west_town(21, 1, 1, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	return {}


func _town_main(only: String, type_only: String, seeds: int, md: String, check: bool) -> void:
	var lines := PackedStringArray()
	lines.append("| map | case | way m (waypoints, narrowest m) | unit | files | arrived | time s (mean, worst) | way at march s | x way | left behind @120 s | ball max | ball @60 s | end | t90 s | stuck (mean max, worst) | stuck at end | piece gap m (least, at rest) | crew far m (worst) |")
	lines.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for mp in TOWN_MAPS:
		if only != "" and only != mp:
			continue
		var sc := _town_sc(mp)
		sc["ai_sides"] = []
		sc["deploy_time"] = 0
		var g := BattleSim.new()
		g.setup(sc.duplicate(true), 1)
		var cases := _town_cases(g, mp)
		var pack: String = "rome" if mp == "polis" or mp == "castrum" else "west"
		var tys: Array = (TYPES[pack] as Array).duplicate()
		if stone and pack == "rome":
			tys.append(["guns2", "stone", 0])
		for cs in cases:
			for ty in tys:
				if type_only != "" and type_only != ty[0]:
					continue
				var rs: Array = []
				for sd in seeds:
					rs.append(_town_run(sc, cs, ty, 11 + sd * 101, mp))
				var line := _town_row(mp, cs, ty, rs)
				lines.append(line)
				print(line)
				if check and not str(ty[0]).begins_with("guns") and str(cs["name"]) != "stop":
					for r in rs:
						if r["t"] < 0:
							_bad.append("%s %s %s: not arrived (behind %d)" % [mp, cs["name"], ty[0], r["behind"]])
	if md != "":
		var f := FileAccess.open(md, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
	if check:
		print("gap_probe --town --check: %s" % ("PASS" if _bad.is_empty() else "FAIL (%d)" % _bad.size()))
		for b in _bad:
			print("FAIL ", b)
		quit(0 if _bad.is_empty() else 1)
		return
	quit(0)


## Open spots: every 4 m, ground clear for r m round, with a house within 30 m (in the town).
## (The street case goal: a spot 8 m clear.)
func _spots(sim, r: int) -> Array:
	var out: Array = []
	var w: int = sim.ob_w
	var h: int = sim.ob_h
	for y in range(8, h * 2 - 8, 4):
		for x in range(8, w * 2 - 8, 4):
			if not _clear(sim, x * M, y * M, r):
				continue
			var near := false
			for dy in range(-30, 31, 6):
				for dx in range(-30, 31, 6):
					if not near and sim.obs_kind((x + dx) * M, (y + dy) * M) == MapGen.C_BUILDING:
						near = true
			if near:
				out.append(Vector2i(x * M, y * M))
	return out


func _clear(sim, x: int, y: int, r: int) -> bool:
	for j in range(-r, r + 1, 2):
		for i in range(-r, r + 1, 2):
			if i * i + j * j <= r * r and (sim.nav_at(x + i * M, y + j * M) & MapGen.NAV_GROUND) == 0:
				return false
	return true


## The free width square to (c, s) at (x, y), 1 m steps out to 20 m (a probe's own measure, the same on both builds).
func _width(sim, x: int, y: int, c: int, s: int) -> int:
	var fl := 0
	while fl < 20 and (sim.nav_at(x + s * (fl + 1) * M / FM.TRIG_ONE, y - c * (fl + 1) * M / FM.TRIG_ONE) & MapGen.NAV_GROUND) != 0:
		fl += 1
	var fr := 0
	while fr < 20 and (sim.nav_at(x - s * (fr + 1) * M / FM.TRIG_ONE, y + c * (fr + 1) * M / FM.TRIG_ONE) & MapGen.NAV_GROUND) != 0:
		fr += 1
	return fl + fr + 1


## The way from a to b: [points (a first, b last), length m, narrowest m and its point and direction].
func _way(sim, a: Vector2i, b: Vector2i) -> Dictionary:
	var r: PackedInt32Array = sim.route_to(a.x, a.y, b.x, b.y)
	var pts: Array = [a]
	for k in range(0, r.size(), 2):
		pts.append(Vector2i(r[k], r[k + 1]))
	if pts[pts.size() - 1] != b:
		pts.append(b)
	var ln := 0
	var nar := 99
	var np := a
	var nd := 0
	for k in pts.size() - 1:
		var p: Vector2i = pts[k]
		var q: Vector2i = pts[k + 1]
		var d := FM.approx_len(q.x - p.x, q.y - p.y)
		ln += d
		if d <= 0:
			continue
		var c := (q.x - p.x) * FM.TRIG_ONE / d
		var s := (q.y - p.y) * FM.TRIG_ONE / d
		for t in range(2 * M, d - 2 * M, 2 * M):
			var x := p.x + (q.x - p.x) * t / d
			var y := p.y + (q.y - p.y) * t / d
			if (sim.nav_at(x, y) & MapGen.NAV_GROUND) == 0:
				continue
			var w := _width(sim, x, y, c, s)
			if w < nar:
				nar = w
				np = Vector2i(x, y)
				nd = FM.atan2_a(q.y - p.y, q.x - p.x)
	return {"pts": pts, "len": ln / M, "nar": nar, "np": np, "nd": nd, "ok": r.size() > 0}


func _town_cases(sim, mp: String) -> Array:
	var cases: Array = []
	var sp := _spots(sim, 8)
	if sp.is_empty():
		return cases
	var wmost: Vector2i = sp[0]
	var emost: Vector2i = sp[0]
	var cx := 0
	var cy := 0
	for p in sp:
		if p.x < wmost.x:
			wmost = p
		if p.x > emost.x:
			emost = p
		cx += p.x / 64
		cy += p.y / 64
	cx = cx / sp.size() * 64
	cy = cy / sp.size() * 64
	# Across: from an open spot near 100 m west of the town's middle to one near 100 m east (the nearest pair, of
	# the 12 nearest each, with a way between them).
	var ws: Array = []
	var es: Array = []
	for p in sp:
		ws.append([FM.approx_len(p.x - (cx - 100 * M), p.y - cy), p.x, p.y])
		es.append([FM.approx_len(p.x - (cx + 100 * M), p.y - cy), p.x, p.y])
	ws.sort()
	es.sort()
	var done := false
	for i in mini(12, ws.size()):
		for j in mini(12, es.size()):
			if done:
				continue
			var aw := Vector2i(ws[i][1], ws[i][2])
			var ae := Vector2i(es[j][1], es[j][2])
			var wa := _way(sim, aw, ae)
			if wa["ok"]:
				cases.append({"name": "across", "a": aw, "b": ae, "way": wa, "face": FM.atan2_a(ae.y - aw.y, ae.x - aw.x)})
				done = true
	# The square: the widest clear spot nearest the middle.
	var sq := Vector2i(-1, -1)
	for r in [16, 14, 12, 10]:
		var best := 1 << 40
		for p in _spots(sim, r):
			var d := FM.approx_len(p.x - cx, p.y - cy)
			if d < best:
				best = d
				sq = p
		if sq.x >= 0:
			break
	if sq.x < 0:
		return cases
	if mp == "ftown":
		# Into the fort: its town gate open (gate 0 of the West port), to the parade's middle.
		var gi: Vector2i = Vector2i(sim.g_ix[0], sim.g_iy[0])
		var dc := FM.cos_a(sim.g_dir[0])
		var ds := FM.sin_a(sim.g_dir[0])
		var fp := Vector2i(gi.x - dc * 6 * M / FM.TRIG_ONE, gi.y - ds * 6 * M / FM.TRIG_ONE)
		var fw := _way(sim, sq, fp)
		if fw["ok"]:
			cases.append({"name": "fort", "a": sq, "b": fp, "way": fw, "face": (sim.g_dir[0] + 512) & FM.ANGLE_MASK})
	var bestw := {}
	var bestn := 0
	var sp6 := _spots(sim, 8)
	for p in sp6:
		var d := FM.approx_len(p.x - sq.x, p.y - sq.y) / M
		if d < 50 or d > 140 or (p.x / M) % 8 != 0 or (p.y / M) % 8 != 0:
			continue
		var w := _way(sim, sq, p)
		if not w["ok"] or int(w["nar"]) >= 12:
			continue
		var n: int = (w["pts"] as Array).size()
		if n > bestn or (n == bestn and int(w["len"]) > int(bestw.get("len", 0))):
			bestn = n
			bestw = w
			bestw["b"] = p
	if bestn >= 4:
		cases.append({"name": "street", "a": sq, "b": bestw["b"], "way": bestw, "face": FM.atan2_a(bestw["b"].y - sq.y, bestw["b"].x - sq.x)})
		var sw := _way(sim, sq, bestw["np"])
		cases.append({"name": "stop", "a": sq, "b": bestw["np"], "way": sw, "face": int(bestw["nd"])})
	return cases


func _town_run(sc0: Dictionary, cs: Dictionary, ty: Array, sd: int, mp: String) -> Dictionary:
	var sc: Dictionary = sc0.duplicate(true)
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	var t := UT.index_of(str(ty[1]))
	var cnt: int = ty[2] if int(ty[2]) > 0 else UT.size_of(t)
	var a: Vector2i = cs["a"]
	var b: Vector2i = cs["b"]
	var w_m: int = sc["width_m"]
	var h_m: int = sc["height_m"]
	var foe_x := 15 if a.x / M > w_m / 2 else w_m - 15
	var foe_y := 15 if a.y / M > h_m / 2 else h_m - 15
	sc["units"] = [Scenarios.unit(0, t, cnt, a.x / M, a.y / M, int(cs["face"])),
		Scenarios.unit(1, UT.index_of("javelin" if mp == "polis" or mp == "castrum" else "buccaneers"), 10, foe_x, foe_y, 0)]
	var sim := BattleSim.new()
	sim.setup(sc, sd)
	if mp == "ftown" and sim.n_gates > 0 and sim.g_state[0] != BattleSim.GATE_OPEN:
		sim.g_state[0] = BattleSim.GATE_OPEN
		sim._gate_cells(0)
	var fsp := UT.stat(t, "file_sp")
	var files: int = sim.files_of(0)
	var st: int = int(cs["way"]["len"]) * M / maxi(sim.t_walk[t], 1)
	sim.queue_order(BattleSim.make_move_order(ORDER_T, 0, b.x, b.y, int(cs["face"]), files * fsp, 0))
	var pts: Array = cs["way"]["pts"]
	var arrived := -1
	var bmax := 0
	var b60 := 0
	var behind := 0
	var prog := 0  # (along the way: the waypoint index the anchor has passed by 20 m)
	var lim := maxi(TLIMIT, st * 2)
	var mon := {}
	for k in ORDER_T + lim:
		sim.step()
		var rel := sim.tick - ORDER_T
		if rel <= 0:
			continue
		if rel % 10 == 0:
			_mon(sim, mon, rel)
			# waypoints the anchor is 20 m past (in order)
			while prog + 1 < pts.size() - 1 and FM.approx_len(sim.u_ax[0] - pts[prog + 1].x, sim.u_ay[0] - pts[prog + 1].y) > 20 * M \
					and FM.approx_len(sim.u_ax[0] - pts[prog + 2].x, sim.u_ay[0] - pts[prog + 2].y) < FM.approx_len(pts[prog + 1].x - pts[prog + 2].x, pts[prog + 1].y - pts[prog + 2].y):
				prog += 1
			var bb := 0
			for wi in range(1, prog + 1):
				var wp: Vector2i = pts[wi]
				var n := 0
				for q: int in sim.u_alive[0]:
					var i: int = sim.slot_soldier[sim.u_slot_base[0] + q]
					if FM.approx_len(sim.pos_x[i] - wp.x, sim.pos_y[i] - wp.y) <= 10 * M:
						n += 1
				bb = maxi(bb, n)
			bmax = maxi(bmax, bb)
			if rel == 600:
				b60 = bb
		if rel == 1200:
			behind = _off(sim, 20 * M)
		if trace and sd < 300 and rel == 2000:
			var bb2: int = sim.u_slot_base[0]
			for q: int in sim.u_alive[0]:
				var i: int = sim.slot_soldier[bb2 + q]
				var px: int = sim.u_ax[0] + sim.off_x[bb2 + q]
				var py: int = sim.u_ay[0] + sim.off_y[bb2 + q]
				if FM.approx_len(px - sim.pos_x[i], py - sim.pos_y[i]) > 20 * M:
					print("    man %d at %.1f,%.1f place %.1f,%.1f" % [q, sim.pos_x[i] / float(M), sim.pos_y[i] / float(M), px / float(M), py / float(M)])
			_shot(sim, {"x": 252 * M, "y": 111 * M}, OS.get_environment("HOME") + "/.cache/sc_file/png/stuck_%s_%s_%s.png" % [mp, cs["name"], ty[0]])
		if png != "" and sd < 300 and rel % 150 == 0:
			_shot(sim, {"x": sim.u_ax[0], "y": sim.u_ay[0]}, "%s/t_%s_%s_%s_%03d.png" % [png, mp, cs["name"], ty[0], rel / 10])
		if trace and sd < 300 and rel % 100 == 0 and men:
			var bb3: int = sim.u_slot_base[0]
			var shown := 0
			for q: int in sim.u_alive[0]:
				var i: int = sim.slot_soldier[bb3 + q]
				var px: int = sim.u_ax[0] + sim.off_x[bb3 + q]
				var py: int = sim.u_ay[0] + sim.off_y[bb3 + q]
				if FM.approx_len(px - sim.pos_x[i], py - sim.pos_y[i]) > 20 * M and shown < 6:
					shown += 1
					print("    man %d at %.1f,%.1f place %.1f,%.1f via %d st %d moved %d trn %d unstuck %d" % [q, sim.pos_x[i] / float(M), sim.pos_y[i] / float(M),
						px / float(M), py / float(M), sim.s_via[i], sim.state[i], sim.u_moved[0], sim.u_trn[0], sim.u_stuck[0]])
		if trace and sd < 300 and rel % 100 == 0:
			print("  %s %s t %3d s order %d files %d anchor %d,%d goal %d,%d off5 %d off20 %d stuck %d gap %s" % [mp, cs["name"], rel / 10, sim.u_order[0],
				sim.files_of(0), sim.u_ax[0] / M, sim.u_ay[0] / M, b.x / M, b.y / M, _off(sim, 5 * M), _off(sim, 20 * M), sim.u_stuck[0],
				("%d,%d w%.1f" % [sim.u_gpx[0] / M, sim.u_gpy[0] / M, sim.u_gpw[0] / float(M)]) if "u_gpx" in sim and sim.u_gpx[0] >= 0 else "-"])
		if arrived < 0 and sim.u_order[0] == BattleSim.O_NONE and rel > 2 and _off(sim, 5 * M) <= sim.u_alive[0] / 20:
			arrived = rel
			if rel < 1200:
				behind = 0
			if int(mon.get("t90", -1)) < 0:
				mon["t90"] = rel
			break
	if arrived < 0 and behind == 0:
		behind = _off(sim, 20 * M)
	var pgap := -1
	var cfar := -1
	if sim.u_neng[0] > 0:
		if arrived >= 0:
			var still := 0
			for k3 in 900:
				sim.step()
				still = still + 1 if sim.u_emove[0] == 0 else 0
				if still >= 20:
					break
		var e0g: int = sim.u_eng0[0]
		for ka in sim.u_neng[0]:
			for kb in range(ka + 1, sim.u_neng[0]):
				if sim.e_state[e0g + ka] == BattleSim.E_OK and sim.e_state[e0g + kb] == BattleSim.E_OK:
					var dgx := float(sim.e_x[e0g + ka] - sim.e_x[e0g + kb])
					var dgy := float(sim.e_y[e0g + ka] - sim.e_y[e0g + kb])
					var dg := int(sqrt(dgx * dgx + dgy * dgy))
					pgap = dg if pgap < 0 else mini(pgap, dg)
		var cb: int = sim.u_slot_base[0]
		for q: int in sim.u_alive[0]:
			var i: int = sim.slot_soldier[cb + q]
			var fx := float(sim.u_ax[0] + sim.off_x[cb + q] - sim.pos_x[i])
			var fy := float(sim.u_ay[0] + sim.off_y[cb + q] - sim.pos_y[i])
			cfar = maxi(cfar, int(sqrt(fx * fx + fy * fy)))
	return {"pgap": pgap, "cfar": cfar, "t": arrived, "straight": st, "behind": behind, "bmax": bmax, "b60": b60, "files": files,
		"end_files": sim.files_of(0), "sq": sim.u_sq[0], "lim": lim,
		"t90": int(mon.get("t90", -1)), "stk_max": int(mon.get("stk_max", 0)), "stk_end": int(mon.get("stk", 0)) if arrived < 0 else 0}


func _town_row(mp: String, cs: Dictionary, ty: Array, rs: Array) -> String:
	var arr := 0
	var tsum := 0
	var worst := 0
	var beh := 0
	var bmax := 0
	var b60 := 0
	var st := 0
	var files := 0
	var ef := ""
	for r in rs:
		if r["t"] >= 0:
			arr += 1
			tsum += r["t"]
			worst = maxi(worst, r["t"])
		else:
			worst = int(r["lim"]) + 1
		beh += r["behind"]
		bmax = maxi(bmax, r["bmax"])
		b60 += r["b60"]
		st = r["straight"]
		files = r["files"]
		ef += "%d " % r["end_files"]
	var n := rs.size()
	var mean := tsum / maxi(arr, 1)
	var tm := ("%.1f, %.1f" % [mean / 10.0, worst / 10.0]) if arr == n else ("%s, >%d" % ["%.1f" % (mean / 10.0) if arr > 0 else "-", (worst - 1) / 10])
	var w: Dictionary = cs["way"]
	var endtxt := "files %s" % ef.strip_edges()
	return "| %s | %s | %d (%d, %d) | %s %s | %d | %d / %d | %s | %.1f | %s | %.1f | %d | %.1f | %s |" % [mp, cs["name"], w["len"],
		(w["pts"] as Array).size() - 2, w["nar"], ty[0], ty[1], files, arr, n, tm, st / 10.0,
		("%.2f" % (float(mean) / maxi(st, 1))) if arr > 0 else "-", beh / float(n), bmax, b60 / float(n), endtxt] + _mon_cols(rs) + _pgap_cols(rs)


## Batteries: the least piece gap at rest over the seeds and the farthest man from his place then (m), or "-".
func _pgap_cols(rs: Array) -> String:
	var g := -1
	var f := -1
	for r in rs:
		if int(r["pgap"]) >= 0:
			g = int(r["pgap"]) if g < 0 else mini(g, int(r["pgap"]))
		f = maxi(f, int(r["cfar"]))
	return " %s | %s |" % ["%.1f" % (g / float(M)) if g >= 0 else "-", "%.1f" % (f / float(M)) if f >= 0 else "-"]


## Per 1 s of a run (st: a monitor dictionary, rel ticks after the order): "t90" the first time the order is done
## with 9 men in 10 within 5 m of their places (-1 never); "stk" the men stuck now (more than 5 m off their places
## and not 1 m from where they stood 10 s before, the unit ordered or its men not yet up), "stk_max" the most.
func _mon(sim, st: Dictionary, rel: int) -> void:
	var b: int = sim.u_slot_base[0]
	var n: int = sim.u_alive[0]
	var hist: Array = st.get("hist", [])
	var cur := PackedInt32Array()
	cur.resize(2 * sim.pos_x.size())
	var off := 0
	var stk := 0
	var old: PackedInt32Array = hist[0] if hist.size() >= 10 else PackedInt32Array()
	for q in n:
		var k: int = b + q
		var i: int = sim.slot_soldier[k]
		cur[2 * i] = sim.pos_x[i]
		cur[2 * i + 1] = sim.pos_y[i]
		if FM.approx_len(sim.u_ax[0] + sim.off_x[k] - sim.pos_x[i], sim.u_ay[0] + sim.off_y[k] - sim.pos_y[i]) > 5 * M:
			off += 1
			if old.size() > 0 and FM.approx_len(old[2 * i] - sim.pos_x[i], old[2 * i + 1] - sim.pos_y[i]) < M:
				stk += 1
	hist.append(cur)
	if hist.size() > 10:
		hist.pop_front()
	st["hist"] = hist
	st["stk"] = stk
	st["stk_max"] = maxi(int(st.get("stk_max", 0)), stk)
	if int(st.get("t90", -1)) < 0 and sim.u_order[0] == BattleSim.O_NONE and off * 10 <= n:
		st["t90"] = rel


## The monitor's columns over a case's runs: t90 mean (s; ">" with how many never), stuck most (mean over seeds, worst),
## stuck at the end of the runs that never arrived (summed).
func _mon_cols(rs: Array) -> String:
	var n9 := 0
	var t9 := 0
	var smax := 0
	var ssum := 0
	var send := 0
	for r in rs:
		if int(r["t90"]) >= 0:
			n9 += 1
			t9 += int(r["t90"])
		smax = maxi(smax, int(r["stk_max"]))
		ssum += int(r["stk_max"])
		send += int(r["stk_end"])
	var tt := ("%.1f" % (t9 / 10.0 / n9)) if n9 > 0 else "-"
	if n9 < rs.size():
		tt += " (%d never)" % (rs.size() - n9)
	return " %s | %.1f, %d | %d |" % [tt, ssum / float(maxi(rs.size(), 1)), smax, send]

