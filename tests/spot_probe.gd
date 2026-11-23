extends SceneTree
## Cover from the ground up, piece 1 (docs/design/battle_sim.md "Cover from the ground up, piece 1: one man at one
## spot"): a probe of the contract of a cover spot, one man at a time. Deterministic set pieces, no AI. A 12-man cover
## unit (West: buccaneers; Rome: slingers) is ordered from 6 m back to stand beside one piece of cover; an enemy line
## (West: musketeers; Rome: archers, 30 men) stands 80 m off on the covered bearing, on the open side, or is absent, and
## fires at will. Control: the same unit on bare ground at the same range. Hit points, morale and ammunition of both
## sides are topped up every tick so the same men can be followed for the whole run (no one falls, routs or runs dry).
##   godot --headless --path . -s tests/spot_probe.gd -- [--only=wcorner,...] [--threat=cov,open,absent,turn]
##     [--secs=600] [--men] [--dump=FILE] [--loss]
## --loss (piece 2): for the cov threat and the controls a second run with real hit points (morale and ammunition still
## topped up): the men each side loses in the measured minutes.
## Cases (geometry): wcorner (a house corner in a street of the West open town), wlee (the lee of a long house face,
## same town), wall (a 20 m yard wall 1.3 m high on a flat field), rock (a 2.5 m rock on a flat field), rubble (a
## fallen house's heap in the West open town), polis (a street corner of the Rome polis), castrum (a castrum corner);
## open_w / open_r the controls on bare ground.
## Piece 3: --threat=behind,both: two enemy lines, the first (unit 1) on the covered bearing firing for TURN_T after the
## arrival while the second (unit 2) stands far off out of the fight with its fire held; at the switch it is moved to
## the open side (80 m, facing the unit) and then "behind": the first holds its fire (standing,
## silent) and the second opens fire from the far side; "both": the second opens fire too. Measured for SECS2 after
## that switch: seconds until N men are covered (cover_rating >= 1) against the second line (and the first), each man's
## changes of side (covered against only one line: that side) and the fewest seconds between two of them, the unit's
## changes of cover bearing (u_cvb) and the fewest seconds between two, the balls each line aimed at the unit, the
## unit's own shots at each line; a second run with real hit points from the switch: the men lost in SECS2.
## Piece 4: --wall: the "wall line" report (a line of men along a low wall) for the yard wall, the rubble heap and a
## straight field wall of low rocks 1.3 m high, 30 m long (fwall30) and 12 m long (fwall12), with a 24-man unit; the cov
## threat. Per man: his distance to the wall's face (along the threat's bearing to the first 2 m cell rising CS_H; the
## grid's face), to his nearest neighbour, his line of fire to the enemy's middle (own: from where he stands; lean:
## only leaning; none), his shots a minute and his hits per ball landed on him against the open control; per case:
## men at the wall (within 0.8 m of its face), in a second row (0.8-4 m), elsewhere, the length of wall used (the
## spread of the wall men along it), and the men each side lost in 5 minutes (a run with real hit points).
## Piece 5: --wall also runs fwall50 (a 50 m field wall, 24 men) and reports the free wall at each end of the line and
## the men who stood on the wall's enemy side at any time since the order; --stack: the "stack" report for the tall
## corners (wcorner, polis, castrum; 12 men, cov): per man his distance to the face (as the wall line's), whether a man
## stands between him and the face (within 0.6 m across the bearing, 0.4 m or more nearer the face), his place along
## the face counted from the edge man; then the edge man is removed (killed by the probe) and the run goes on 30 s:
## the seconds until a man stands within 0.6 m of his place, that man's rank along the face, the men who moved.
## Every case: spot changes a man in any 30 s (STACK and WALLSUM lines; TWO lines after the switch).
## Piece 6 (men take turns at the edge): a ROT line for every case of _run: the exchanges (sim.stat_xch) in the
## measured minutes, a minute an edge spot (the distinct places, to 0.5 m, a man fired from); the seconds from an
## exchange until the man stands within 0.5 m of his new spot (median, worst) and until the man come up fires; man-ticks of a man in an exchange more
## than 1 m off the line between his old and new spot (outside cover because of it), and his seconds uncovered
## (cover_rating 0 toward the threat, sampled each second) on the way; the most men of kind edge at any second; the
## men whose spot a layout moved within 10 s of their exchange (an exchange undone or the man sent back). --flat: the
## polis and castrum cases with the West pack (buccaneers, musketeers: flat fire; the slingers lob from the lee).
## Threats: cov (the enemy on the covered bearing), open (on the other side: the spots held to the covered bearing by
## the probe, so the man is shot from his open side), absent (no enemy in sight), turn (cov for 90 s, then the line on
## the other side opens fire and the first stops).
## Per man: his spot and its kind (edge: a line to the threat from his lean; lee: covered, no line; open), the seconds to
## reach it against the walk (the shortest way over the 2 m nav cells at his walk), on open ground (not in a wall, not
## nearer a drawn house face than CLR_MIN), cover_rating toward the threat, the share of seconds any enemy man has a
## clear line to his body, balls aimed at his unit that landed on him and hit him, his shots a minute, his facing
## against the threat's bearing, his changes of spot. A summary line per case against the contract's five points.
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024
const MEN := 12
const FOE_N := 30
const RANGE := 80
const SETTLE := 200       # ticks after the unit's arrival before measuring (20 s)
const TURN_T := 900       # turn: the second line opens fire this long after arrival (90 s)
const BIG_HP := 1000000
const SECS2 := 300        # piece 3: seconds measured after the switch

var secs := 600
var show_men := false
var dump := ""
var loss := false
var wall_mode := false
var stack_mode := false
var flat := false  # (piece 6, --flat: the polis and castrum with the West pack, buccaneers against musketeers)
var ctl_loss := {}  # control losses by pack: [ours lost, enemy lost, ours at the start, measured minutes]
var ctl := {}  # control results by pack: {"hl": hits per landing, "spm": shots a minute a man, "hpm": hits a minute a man}


func _init() -> void:
	if Engine.has_meta("spot_probe_lib"):
		return  # (loaded as a library: tests/spot_shot.gd)
	var only := []
	var threats := ["cov", "open", "absent", "turn"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7).split(",")
		elif a.begins_with("--threat="):
			threats = a.substr(9).split(",")
		elif a.begins_with("--secs="):
			secs = int(a.substr(7))
		elif a == "--loss":
			loss = true
		elif a == "--wall":
			wall_mode = true
		elif a == "--stack":
			stack_mode = true
		elif a == "--flat":
			flat = true
		elif a == "--men":
			show_men = true
		elif a.begins_with("--dump="):
			dump = a.substr(7)
	if wall_mode:
		_wall_main(only)
		quit(0)
		return
	if stack_mode:
		_stack_main(only)
		quit(0)
		return
	for c in ["open_w", "open_r"]:
		if not (threats.has("cov") or threats.has("open") or threats.has("absent") or threats.has("turn")):
			break  # (piece 3's two-line cases need no control)
		var g := _geo(c)
		var r := _run(c, g, "cov")
		ctl[g["pack"]] = r
		_report(c, g, "cov", r)
		if loss:
			var lr := _run_loss(g, "cov")
			ctl_loss[g["pack"]] = lr
			_report_loss(c, "cov", g, lr)
	for c in ["wcorner", "wlee", "wall", "rock", "rubble", "polis", "castrum"]:
		if not only.is_empty() and not only.has(c):
			continue
		var g := _geo(c)
		if g.is_empty():
			print("CASE %s: no geometry found" % c)
			continue
		print("GEO %s spot %.1f,%.1f bearing %d deg foe %.1f,%.1f back %.1f,%.1f start %.1f,%.1f" % [c, g["spot"].x / float(M),
			g["spot"].y / float(M), g["b"] * 360 / 1024, g["e"].x / float(M), g["e"].y / float(M), g["e2"].x / float(M),
			g["e2"].y / float(M), g["s"].x / float(M), g["s"].y / float(M)])
		if dump != "":
			var df := FileAccess.open(dump, FileAccess.READ_WRITE if FileAccess.file_exists(dump) else FileAccess.WRITE)
			df.seek_end()
			df.store_line(JSON.stringify({"case": c, "spot": [g["spot"].x, g["spot"].y], "b": g["b"], "e": [g["e"].x, g["e"].y],
				"e2": [g["e2"].x, g["e2"].y], "s": [g["s"].x, g["s"].y], "p": [g["p"].x, g["p"].y]}))
			df.close()
		for th in threats:
			if int(g.get("pass", 0)) == 2 and (th == "open" or th == "turn" or th == "behind" or th == "both"):
				print("CASE %s %s: skipped (no open ground with a line to the spot 80 m on its open side)" % [c, th])
				continue
			if th == "behind" or th == "both":
				g["case"] = c
				_report2(c, th, _run2(g, th, false), _run2(g, th, true))
				continue
			var r := _run(c, g, th)
			_report(c, g, th, r)
			if loss and th == "cov":
				_report_loss(c, th, g, _run_loss(g, th))
	quit(0)


# ------------------------------------------------------------- geometry ---

static func town_sc(c: String) -> Dictionary:
	match c:
		"wcorner", "wlee", "rubble":
			return Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
		"polis":
			return Scenarios.siege_test(11, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_POLIS)
		"castrum":
			return Scenarios.siege_test(11, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_CASTRUM)
	var rk := []
	if c == "wall":
		for x in range(140, 161, 2):
			rk.append([x, 150, 1, 13])
	elif c == "fwall30":
		for x in range(135, 164, 2):
			rk.append([x, 150, 1, 13])  # (odd metres: one 2 m column each, cells 134-164 m)
	elif c == "fwall50":
		for x in range(127, 176, 2):
			rk.append([x, 150, 1, 13])  # (cells 126-176 m)
	elif c == "fwall12":
		for x in range(145, 156, 2):
			rk.append([x, 150, 1, 13])  # (cells 144-156 m)
	elif c == "rock":
		rk.append([150, 150, 2, 25])
	return {"width_m": 300, "height_m": 300, "ai_sides": [], "orders": [], "los": 1, "time_limit": 100000,
		"terrain": {"kind": Terrain.K_FLAT, "rocks": rk}, "units": []}


## The case's geometry: the scenario, the pack, the spot it looks for (the man the case follows first), the bearing
## toward the threat (b), the enemy's places on the covered bearing (e) and the open side (e2), the unit's start (s)
## and its ordered place (p, its anchor 3 m behind the spot).
func _geo(c: String) -> Dictionary:
	var sc := town_sc(c)
	var pack := "r" if c in ["polis", "castrum", "open_r"] and not flat else "w"
	var g := {}
	if c in ["open_w", "open_r", "wall", "rock", "fwall30", "fwall12", "fwall50"]:
		var spot := Vector2i(150 * M, 152 * M)
		g = {"spot": spot, "b": Scenarios.FACE_UP}
		if c.begins_with("fwall"):
			g["men"] = 24
	else:
		var sim := BattleSim.new()
		var sc1: Dictionary = sc.duplicate(true)
		sc1["units"] = [Scenarios.unit(0, UT.index_of("buccaneers"), MEN, 10, 10, 0), Scenarios.unit(1, UT.index_of("musketeers"), 10, 20, 10, 0)]
		sc1["ai_sides"] = []
		sc1["deploy_time"] = 0
		sim.setup(sc1, 1)
		if c == "rubble":
			var b := _rubble_house(sim)
			if b < 0:
				return {}
			sim._collapse(b, -1)
			g = _find(sim, "rubble")
			if g.is_empty():
				return {}
			g["collapse"] = b
		else:
			g = _find(sim, "lee" if c == "wlee" else "corner")
			if g.is_empty():
				return {}
	var b0: int = g["b"]
	var fc := FM.cos_a(b0)
	var fs := FM.sin_a(b0)
	var sp: Vector2i = g["spot"]
	g["e"] = Vector2i(sp.x + fc * RANGE * M / FM.TRIG_ONE, sp.y + fs * RANGE * M / FM.TRIG_ONE)
	g["e2"] = Vector2i(sp.x - fc * RANGE * M / FM.TRIG_ONE, sp.y - fs * RANGE * M / FM.TRIG_ONE)
	g["p"] = Vector2i(sp.x - fc * 3 * M / FM.TRIG_ONE, sp.y - fs * 3 * M / FM.TRIG_ONE)
	if not g.has("s"):
		g["s"] = Vector2i(sp.x - fc * 30 * M / FM.TRIG_ONE, sp.y - fs * 30 * M / FM.TRIG_ONE)
	g["sc"] = sc
	g["pack"] = pack
	return g


## A house near the West town's middle whose surroundings are open ground (its heap a free-standing one).
func _rubble_house(sim) -> int:
	var cx: int = sim.ob_w / 2
	var cy: int = sim.ob_h / 2
	var best := -1
	var bd := 1 << 30
	for j in range(8, sim.ob_h - 8):
		for i in range(8, sim.ob_w - 8):
			if sim.obs[j * sim.ob_w + i] != MapGen.C_BUILDING:
				continue
			var b: int = sim._ob_cell_at((i << 11) + 1024, (j << 11) + 1024)
			if b < 0:
				continue
			var d := (i - cx) * (i - cx) + (j - cy) * (j - cy)
			if d < bd:
				bd = d
				best = b
	return best


func _open(sim, x: int, y: int) -> bool:
	if x < 10 * M or y < 10 * M or x > sim.field_w - 10 * M or y > sim.field_h - 10 * M:
		return false
	if (sim.nav_at(x, y) & MapGen.NAV_GROUND) == 0:
		return false
	return sim.cl_on == 0 or sim._clr_ok(x, y, BattleSim.CLR_MIN)


## Room for a line at (x, y) across bearing b: open ground out to rw m either side.
func _room(sim, x: int, y: int, b: int, rw: int) -> bool:
	var rx := -FM.sin_a(b)
	var ry := FM.cos_a(b)
	for o in range(-rw, rw + 1, 1 if rw < 6 else 2):
		if not _open(sim, x + rx * o * M / FM.TRIG_ONE, y + ry * o * M / FM.TRIG_ONE):
			return false
	return true


func _clear(sim, x0: int, y0: int, x1: int, y1: int) -> bool:
	return sim._trace(x0, y0, sim.elev_at(x0, y0) + BattleSim.LOF_EYE, x1, y1, sim.elev_at(x1, y1) + BattleSim.LOF_BODY, 0, 0, 0, 0, 0) < 0


func _tall(sim, i: int, j: int, h: int) -> bool:
	if i < 0 or j < 0 or i >= sim.ob_w or j >= sim.ob_h:
		return false
	var c: int = j * sim.ob_w + i
	var k: int = sim.obs[c]
	return k != MapGen.C_OPEN and sim._cell_top(c, k) >= h


## A spot of the kind asked for, as _cover_places lays them out (CS_BACK behind a covering cell's middle, CS_LAT toward
## the open side at an edge), the nearest to the map's middle that serves: corner (a house cell at the face's end, a
## clear line from 80 m off to where he leans, none to the spot), lee (the middle of a face 5 cells long or more, no
## line to the spot nor 4 m either side of it), rubble (a heap's cell, the spot open ground behind it, a line to his
## head); the enemy's places on both bearings with room for its line and a line to the spot from the open side.
func _find(sim, kind: String) -> Dictionary:
	for pass_ in 3:
		var g := _find1(sim, kind, pass_)
		if not g.is_empty():
			g["pass"] = pass_
			return g
	return {}


## pass 0: the enemy's places on both bearings with room for a 12 m line; 1: room for 6 m; 2: no open-side place.
func _find1(sim, kind: String, pass_: int) -> Dictionary:
	var cands := []
	var mi: int = sim.ob_w / 2
	var mj: int = sim.ob_h / 2
	for j in range(4, sim.ob_h - 4):
		for i in range(4, sim.ob_w - 4):
			var c: int = j * sim.ob_w + i
			var k: int = sim.obs[c]
			if kind == "rubble":
				if k != MapGen.C_RUBBLE:
					continue
			elif k != MapGen.C_BUILDING or sim._cell_top(c, k) < BattleSim.CS_H_LINE:
				continue
			cands.append(((i - mi) * (i - mi) + (j - mj) * (j - mj)) * 65536 + j * 256 + i)
	cands.sort()
	for key: int in cands:
		var i: int = key & 255
		var j: int = (key >> 8) & 255
		for kb in 16:
			var b := kb * 64
			var fc := FM.cos_a(b)
			var fs := FM.sin_a(b)
			var pdi := 0 if absi(fs) * 1000 < FM.TRIG_ONE * 383 else (-1 if fs > 0 else 1)
			var pdj := 0 if absi(fc) * 1000 < FM.TRIG_ONE * 383 else (1 if fc > 0 else -1)
			var cx := (i << 11) + 1024 - fc * BattleSim.CS_BACK / FM.TRIG_ONE
			var cy := (j << 11) + 1024 - fs * BattleSim.CS_BACK / FM.TRIG_ONE
			var lx := -fs * BattleSim.CS_LAT / FM.TRIG_ONE
			var ly := fc * BattleSim.CS_LAT / FM.TRIG_ONE
			var h := BattleSim.CS_H
			var sp := Vector2i(-1, -1)
			var side := 0
			if kind == "corner":
				var a := _tall(sim, i + pdi, j + pdj, h)
				var bb := _tall(sim, i - pdi, j - pdj, h)
				if a == bb:
					continue
				side = 1 if not a else -1
				sp = Vector2i(cx + lx * side, cy + ly * side)
			elif kind == "lee":
				var ok := true
				for o in [-2, -1, 1, 2]:
					if not _tall(sim, i + pdi * o, j + pdj * o, h):
						ok = false
				if not ok:
					continue
				sp = Vector2i(cx, cy)
			else:
				sp = Vector2i(cx, cy)
				if sim.obs_kind(sp.x, sp.y) == MapGen.C_RUBBLE:
					continue
			if not _open(sim, sp.x, sp.y):
				continue
			var bx := sp.x - fc * 3 * M / FM.TRIG_ONE
			var by := sp.y - fs * 3 * M / FM.TRIG_ONE
			if not _open(sim, bx, by):
				continue
			var sv := Vector2i(-1, -1)
			for back in [30, 20, 12]:
				var sx: int = sp.x - fc * back * M / FM.TRIG_ONE
				var sy: int = sp.y - fs * back * M / FM.TRIG_ONE
				if _open(sim, sx, sy) and sim.reach_at(sx, sy) == sim.reach_at(sp.x, sp.y) and _walk_len(sim, Vector2i(sx, sy), sp) >= 0:
					sv = Vector2i(sx, sy)
					break
			if sv.x < 0:
				continue
			var ex := sp.x + fc * RANGE * M / FM.TRIG_ONE
			var ey := sp.y + fs * RANGE * M / FM.TRIG_ONE
			var e2x := sp.x - fc * RANGE * M / FM.TRIG_ONE
			var e2y := sp.y - fs * RANGE * M / FM.TRIG_ONE
			var rw := 6 if pass_ == 0 else 3
			if not _room(sim, ex, ey, b, rw):
				continue
			if pass_ < 2 and (not _room(sim, e2x, e2y, b, rw) or not _clear(sim, e2x, e2y, sp.x, sp.y)):
				continue  # (from the open side he must stand in the open)
			if kind == "corner":
				var px := -fs * BattleSim.LEAN / FM.TRIG_ONE * side
				var py := fc * BattleSim.LEAN / FM.TRIG_ONE * side
				if _clear(sim, ex, ey, sp.x, sp.y) or not _clear(sim, ex, ey, sp.x + px, sp.y + py):
					continue
			elif kind == "lee":
				var blind := true
				for o in [-4, 0, 4]:
					if _clear(sim, ex, ey, sp.x - fs * o * M / FM.TRIG_ONE, sp.y + fc * o * M / FM.TRIG_ONE):
						blind = false
				if not blind:
					continue
			else:
				var hz: int = sim.elev_at(sp.x, sp.y) + BattleSim.LOF_HEAD
				if sim._trace(ex, ey, sim.elev_at(ex, ey) + BattleSim.LOF_EYE, sp.x, sp.y, hz, 0, 0, 0, 0, 0) >= 0:
					continue
				if _clear(sim, ex, ey, sp.x, sp.y):
					continue  # (the heap must stand between: no line to his body)
			return {"spot": sp, "b": b, "cell": Vector2i(i, j), "side": side, "s": sv}
	return {}


# ------------------------------------------------------------- the run ---

## The case's scenario: our unit at its start, the enemy line(s) as the threat asks.
func scen(g: Dictionary, th: String) -> Dictionary:
	var sc: Dictionary = (g["sc"] as Dictionary).duplicate(true)
	var w: bool = g["pack"] == "w"
	var mine := UT.index_of("buccaneers" if w else "slinger")
	var foe := UT.index_of("musketeers" if w else "archers")
	var b: int = g["b"]
	var s: Vector2i = g["s"]
	var e: Vector2i = g["e"]
	var e2: Vector2i = g["e2"]
	var units := [Scenarios.unit(0, mine, int(g.get("men", MEN)), s.x / M, s.y / M, b, 4)]
	var far := Vector2i(20, 20) if e.x > 100 * M or e.y > 100 * M else Vector2i(int(sc.get("width_m", 300)) - 20, int(sc.get("height_m", 300)) - 20)
	match th:
		"cov":
			units.append(Scenarios.unit(1, foe, FOE_N, e.x / M, e.y / M, (b + 512) & 1023, 10))
		"open":
			units.append(Scenarios.unit(1, foe, FOE_N, e2.x / M, e2.y / M, b, 10))
		"absent":
			units.append(Scenarios.unit(1, foe, 4, far.x, far.y, 0, 4))
		"turn":
			units.append(Scenarios.unit(1, foe, FOE_N, e.x / M, e.y / M, (b + 512) & 1023, 10))
		"behind", "both":
			units.append(Scenarios.unit(1, foe, FOE_N, e.x / M, e.y / M, (b + 512) & 1023, 10))
			units.append(Scenarios.unit(1, foe, FOE_N, far.x, far.y, b, 10))  # (moved to e2 at the switch)
	sc["units"] = units
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	sc["time_limit"] = 100000
	return sc


func _new_sim(g: Dictionary, th: String) -> Object:
	var sc := scen(g, th)
	var units: Array = sc["units"]
	var w: bool = g["pack"] == "w"
	var mine := UT.index_of("buccaneers" if w else "slinger")
	var b: int = g["b"]
	var sim := BattleSim.new()
	sim.setup(sc, 7)
	for o in range(units.size(), sim.n_units):
		sim.u_state[o] = BattleSim.U_LEFT  # (the map's own pieces, a fort's guns: out, the threat is the line)
	if g.has("collapse"):
		sim._collapse(int(g["collapse"]), -1)
	var p: Vector2i = g["p"]
	sim.queue_order(BattleSim.make_move_order(2, 0, p.x, p.y, b, 4 * UT.stat(mine, "file_sp"), 0))
	sim.queue_order(BattleSim.make_fire_order(0, 0, 1))
	for f in range(1, units.size()):
		sim.queue_order(BattleSim.make_fire_order(0, f, 0 if th == "absent" or f == 2 else 1))
	return sim


## Unit t moved whole to `to` (its anchor), facing `face`: the threat's bearing turns at once (the probe's turn).
static func teleport(sim, t: int, to: Vector2i, face: int) -> void:
	var dx: int = to.x - sim.u_ax[t]
	var dy: int = to.y - sim.u_ay[t]
	var base: int = sim.u_slot_base[t]
	for s in sim.u_alive[t]:
		var i: int = sim.slot_soldier[base + s]
		sim.pos_x[i] += dx
		sim.pos_y[i] += dy
		sim.prev_x[i] += dx
		sim.prev_y[i] += dy
		sim.facing[i] = face
	sim.u_ax[t] += dx
	sim.u_ay[t] += dy
	sim.u_dx[t] += dx
	sim.u_dy[t] += dy
	sim.u_cx[t] += dx
	sim.u_cy[t] += dy
	sim.u_minx[t] += dx
	sim.u_maxx[t] += dx
	sim.u_miny[t] += dy
	sim.u_maxy[t] += dy
	sim.u_face[t] = face
	sim.u_dirty[t] = 1


func _men(sim, u: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var base: int = sim.u_slot_base[u]
	for s in sim.u_alive[u]:
		out.append(sim.slot_soldier[base + s])
	return out


func _slot_of(sim, u: int, i: int) -> int:
	var base: int = sim.u_slot_base[u]
	for s in sim.u_alive[u]:
		if sim.slot_soldier[base + s] == i:
			return s
	return -1


func _place(sim, u: int, i: int) -> Vector2i:
	var s := _slot_of(sim, u, i)
	if s < 0:
		return Vector2i(-1, -1)
	var base: int = sim.u_slot_base[u]
	return Vector2i(sim.u_ax[u] + sim.off_x[base + s], sim.u_ay[u] + sim.off_y[base + s])


func _top_up(sim, units: Array) -> void:
	for u: int in units:
		sim.u_morale[u] = 1000
		sim.u_fright[u] = 0
		var base: int = sim.u_slot_base[u]
		for s in sim.u_alive[u]:
			var i: int = sim.slot_soldier[base + s]
			if sim.ammo[i] < 20:
				sim.ammo[i] += 100
				sim.u_ammo[u] += 100


## The threat's bearing from (x, y): the centroid of the enemy unit firing (th's), -1 none.
func _threat(_sim, th: String, _rel: int) -> int:
	match th:
		"cov":
			return 1
		"open":
			return 1
		"turn":
			return 1
	return -1


## The shortest walk (sim units) from a to b on open ground: Dijkstra over the 2 m nav cells (8 ways, no corner cut),
## the path then pulled straight wherever the 0.25 m samples between two of its points are open ground.
func _walk_len(sim, a: Vector2i, b: Vector2i) -> int:
	if _seg_open(sim, a, b):
		return FM.approx_len(b.x - a.x, b.y - a.y)
	var w: int = sim.ob_w
	var h: int = sim.ob_h
	var key0: int = (a.y >> 11) * w + (a.x >> 11)
	var tkey: int = (b.y >> 11) * w + (b.x >> 11)
	var dist := {key0: 0}
	var par := {key0: -1}
	var front := [[0, key0]]
	while not front.is_empty():
		var bi := 0
		for q in front.size():
			if int(front[q][0]) < int(front[bi][0]):
				bi = q
		var cur: Array = front[bi]
		front.remove_at(bi)
		var cd: int = cur[0]
		var ck: int = cur[1]
		if cd > int(dist.get(ck, 1 << 40)):
			continue
		if ck == tkey or cd > 150 * M:
			break
		var ci := ck % w
		var cj := ck / w
		for dj in [-1, 0, 1]:
			for di in [-1, 0, 1]:
				var ni: int = ci + di
				var nj: int = cj + dj
				if (di == 0 and dj == 0) or ni < 0 or nj < 0 or ni >= w or nj >= h:
					continue
				var nk: int = nj * w + ni
				if not _cell_open(sim, ni, nj) and nk != tkey:
					continue
				if di != 0 and dj != 0 and (not _cell_open(sim, ci + di, cj) or not _cell_open(sim, ci, cj + dj)):
					continue
				var nd: int = cd + (2896 if di != 0 and dj != 0 else 2048)
				if nd < int(dist.get(nk, 1 << 40)):
					dist[nk] = nd
					par[nk] = ck
					front.append([nd, nk])
	if not dist.has(tkey):
		return -1
	var pts := [b]
	var k: int = par[tkey]
	while k >= 0 and k != key0:
		pts.append(Vector2i(((k % w) << 11) + 1024, ((k / w) << 11) + 1024))
		k = par[k]
	pts.append(a)
	pts.reverse()
	var tot := 0
	var at: Vector2i = pts[0]
	var q0 := 0
	while q0 < pts.size() - 1:
		var far := q0 + 1
		for q in range(pts.size() - 1, q0, -1):
			if _seg_open(sim, at, pts[q]):
				far = q
				break
		tot += FM.approx_len(pts[far].x - at.x, pts[far].y - at.y)
		at = pts[far]
		q0 = far
	return tot


func _cell_open(sim, i: int, j: int) -> bool:
	return (sim.nav_at((i << 11) + 1024, (j << 11) + 1024) & MapGen.NAV_GROUND) != 0


func _seg_open(sim, a: Vector2i, b: Vector2i) -> bool:
	var n := maxi(FM.approx_len(b.x - a.x, b.y - a.y) / 256, 1)
	for k in range(n + 1):
		if (sim.nav_at(a.x + (b.x - a.x) * k / n, a.y + (b.y - a.y) * k / n) & MapGen.NAV_GROUND) == 0:
			return false
	return true


func _run(_c: String, g: Dictionary, th: String) -> Dictionary:
	var sim = _new_sim(g, th)
	var u := 0
	var nu: int = sim.n_units
	var ours := [0]
	for o in range(1, nu):
		if sim.u_state[o] == BattleSim.U_READY:
			ours.append(o)
	var men := _men(sim, u)
	for i in men:
		sim.hp[i] = BIG_HP
	for o in range(1, nu):
		if sim.u_state[o] == BattleSim.U_READY:
			for i in _men(sim, o):
				sim.hp[i] = BIG_HP
	var walk: int = sim.t_walk[sim.u_type[u]]
	var hit_r: int = sim.t_hit_r[sim.u_type[u]]
	var bcov: int = g["b"]
	# per man
	var st := {}
	for i in men:
		st[i] = {"pos0": Vector2i(sim.pos_x[i], sim.pos_y[i]), "trail": PackedInt32Array(), "asg": -1, "asg_pos": Vector2i.ZERO, "place": Vector2i(-1, -1), "arr": -1, "t": -1.0, "wk": -1.0,
			"chg": 0, "land": 0, "hit": 0, "shots0": sim.ammo[i], "shots": 0, "fdiff": 0, "fn": 0, "line": 0, "ln": 0,
			"cr": [0, 0, 0], "bad": 0, "kind": "", "turn_t": -1.0, "turn_place": Vector2i(-1, -1),
			"chg_t": PackedInt32Array(), "cross": 0}
	var wline := ((150 * M) * FM.cos_a(bcov) + (151 * M) * FM.sin_a(bcov)) / FM.TRIG_ONE  # (fwall: the wall's middle line along the bearing)
	var arrived := -1
	var aimed := 0
	var pure_stop := 0
	var pure_land := 0
	var mixed := 0
	var stops0 := 0
	var pure_flat := 0
	var pure_cov := 0
	var hp_prev := {}
	for i in men:
		hp_prev[i] = BIG_HP
	var ticks := secs * 10 + SETTLE + 400
	var tracked := {}  # projectile slot -> launch tick (balls from the enemy aimed at our unit)
	var own := {}  # ... our unit's own balls (a tick where one lands is not a clean tick for the stop count)
	var meas_t := 0
	var turned := false
	var moving := false
	var order_t := 2
	var turn_tick := -1
	# (piece 6: men take turns at the edge)
	var has_x: bool = "s_xt" in sim
	var x_prev := {}
	var x_from := {}
	var x_to := {}
	var x_t0 := {}
	var x_rp := {}
	var x_dur := []
	var x_off := 0
	var x_unc := 0
	var x_undo := 0
	var x_in := {}  # (the incoming man: exchange tick, until his next shot)
	var x_shot := []
	var x_n0 := -1
	var x_n1 := 0
	var x_edge_max := 0
	var x_fire := {}
	var x_ammo := {}
	for i in men:
		x_prev[i] = int(sim.s_xt[i]) if has_x else 0
		x_ammo[i] = sim.ammo[i]
	for k in ticks:
		var rel: int = sim.tick - arrived if arrived >= 0 else -1
		if th == "turn" and arrived >= 0 and rel == TURN_T and not turned:
			turned = true
			turn_tick = sim.tick
			teleport(sim, 1, g["e2"], bcov)
		var flat_before: int = sim.stat_flat_block
		var cov_before: int = sim.stat_cover_stop
		var stops_before: int = sim.stat_flat_block + sim.stat_cover_stop + sim.stat_ground_stop + sim.stat_line_stop + sim.stat_veg_stop + sim.stat_rubble_stop
		sim.step()
		_top_up(sim, ours)
		if th == "open" and sim.u_order[u] == BattleSim.O_NONE and sim.u_cvb[u] >= 0 and sim.u_cvb[u] != bcov:
			sim.u_cvb[u] = bcov  # (the spots held to the covered bearing: he is shot from his open side)
			sim._compute_offsets(u)
			sim.u_dirty[u] = 0
		if sim.tick == order_t:
			for i in men:
				st[i]["pos0"] = Vector2i(sim.pos_x[i], sim.pos_y[i])
		if sim.u_order[u] == BattleSim.O_MOVE:
			moving = true
		if arrived < 0 and (moving or sim.tick >= 4) and sim.u_order[u] == BattleSim.O_NONE:
			arrived = sim.tick
		var measuring: bool = arrived >= 0 and sim.tick - arrived >= SETTLE and (th != "turn" or sim.tick - arrived < TURN_T)
		if th == "turn" and arrived >= 0 and sim.tick - arrived >= SETTLE:
			measuring = true
		# Projectiles: new ones from the enemy at our unit; landed ones.
		var landed_ours := 0
		var landed_other := 0
		for p in sim.pr_t0.size():
			if sim.pr_t1[p] < 0:
				continue
			if sim.pr_t0[p] == sim.tick - 1 and sim.pr_tu[p] == u and sim.pr_unit[p] != u and not tracked.has(p):
				tracked[p] = sim.pr_t0[p]
				if measuring:
					aimed += 1
			elif sim.pr_t0[p] == sim.tick - 1 and sim.pr_unit[p] == u and not own.has(p):
				own[p] = sim.pr_t0[p]
		var own_gone := []
		for p: int in own:
			if sim.pr_t1[p] < 0 or sim.pr_t0[p] != int(own[p]):
				own_gone.append(p)
		for p: int in own_gone:
			own.erase(p)
			landed_other += 1
		var gone := []
		for p: int in tracked:
			if sim.pr_t1[p] < 0 or sim.pr_t0[p] != int(tracked[p]):
				gone.append(p)
		# (All landings this tick: ours (tracked) and any other.)
		for p: int in gone:
			tracked.erase(p)
			landed_ours += 1
			if not measuring:
				continue
			var lx: int = sim.pr_x[p]
			var ly: int = sim.pr_y[p]
			var best := -1
			var bd := hit_r * hit_r + 1
			for i in men:
				var dx: int = sim.pos_x[i] - lx
				var dy: int = sim.pos_y[i] - ly
				if dx * dx + dy * dy < bd:
					bd = dx * dx + dy * dy
					best = i
			if best >= 0:
				st[best]["land"] += 1
		var stops_after: int = sim.stat_flat_block + sim.stat_cover_stop + sim.stat_ground_stop + sim.stat_line_stop + sim.stat_veg_stop + sim.stat_rubble_stop
		if measuring and stops_after != stops_before:
			if landed_ours > 0 and landed_other == 0:
				pure_stop += stops_after - stops_before
				pure_flat += sim.stat_flat_block - flat_before
				pure_cov += sim.stat_cover_stop - cov_before
			else:
				mixed += 1
		if measuring:
			pure_land += landed_ours
		for i in men:
			var d: Dictionary = st[i]
			if sim.hp[i] < int(hp_prev[i]):
				if measuring:
					d["hit"] += 1
				sim.hp[i] = BIG_HP
			hp_prev[i] = sim.hp[i]
			var pl := _place(sim, u, i)
			var cur := Vector2i(sim.pos_x[i], sim.pos_y[i])
			if arrived >= 0:
				var old: Vector2i = d["place"]
				if old.x < 0 or FM.approx_len(pl.x - old.x, pl.y - old.y) > M:
					if old.x >= 0 and sim.tick - arrived >= SETTLE and (turn_tick < 0 or sim.tick < turn_tick):
						d["chg"] += 1
						var ctl_: PackedInt32Array = d["chg_t"]
						ctl_.append(sim.tick)
						d["chg_t"] = ctl_
					d["place"] = pl
					d["asg"] = sim.tick
					d["asg_pos"] = cur
					d["arr"] = -1
					if turn_tick >= 0 and sim.tick >= turn_tick and int(d["turn_place"].x) < 0:
						d["turn_place"] = pl
				if sim.tick - arrived < SETTLE:
					var trl: PackedInt32Array = d["trail"]
					trl.append_array(PackedInt32Array([sim.tick, cur.x, cur.y, pl.x, pl.y]))
					d["trail"] = trl
				elif sim.tick - arrived == SETTLE:
					# (His spot when measuring begins: the first tick since the order he stood within 0.5 m of it,
					# against the shortest walk to it from where he stood at the order.)
					var trk: PackedInt32Array = d["trail"]
					var nq := trk.size() / 5
					var q0 := -1
					for q in nq:
						if FM.approx_len(trk[q * 5 + 3] - pl.x, trk[q * 5 + 4] - pl.y) <= M:
							q0 = q
							break
					if q0 >= 0:
						for q in range(q0, nq):
							if FM.approx_len(trk[q * 5 + 1] - pl.x, trk[q * 5 + 2] - pl.y) <= M / 2:
								d["t"] = (trk[q * 5] - trk[q0 * 5]) / 10.0
								break
						var wl := _walk_len(sim, Vector2i(trk[q0 * 5 + 1], trk[q0 * 5 + 2]), pl)
						d["wk"] = wl / float(walk) / 10.0 if wl >= 0 else -1.0
					d["spot0"] = pl
				if int(d["arr"]) < 0 and FM.approx_len(pl.x - cur.x, pl.y - cur.y) <= M / 2:
					d["arr"] = sim.tick
					if turn_tick >= 0 and int(d["turn_place"].x) >= 0 and float(d["turn_t"]) < 0:
						d["turn_t"] = (sim.tick - turn_tick) / 10.0
						var twl := _walk_len(sim, d["asg_pos"], pl)
						d["turn_wk"] = twl / float(walk) / 10.0 if twl >= 0 else -1.0
			if wall_mode and sim.tick >= order_t and (cur.x * FM.cos_a(bcov) + cur.y * FM.sin_a(bcov)) / FM.TRIG_ONE > wline + M:
				d["cross"] = 1  # (on the wall's enemy side)
			if measuring and sim.tick % 10 == 0:
				meas_t += 1 if i == men[0] else 0
				var tu := _threat(sim, th, sim.tick - arrived)
				if not _open(sim, cur.x, cur.y):
					d["bad"] += 1
				if tu >= 0 and sim.u_alive[tu] > 0:
					var br := FM.atan2_a(sim.u_cy[tu] - cur.y, sim.u_cx[tu] - cur.x) & FM.ANGLE_MASK
					var cr: int = sim.cover_rating(cur.x, cur.y, br, sim.cover_who(u))
					d["cr"][cr] += 1
					d["fdiff"] += absi(FM.angle_diff(sim.facing[i], br))
					d["fn"] += 1
					var seen := false
					var tb: int = sim.u_slot_base[tu]
					for s2 in sim.u_alive[tu]:
						var e: int = sim.slot_soldier[tb + s2]
						if _clear(sim, sim.pos_x[e], sim.pos_y[e], cur.x, cur.y):
							seen = true
							break
					d["line"] += 1 if seen else 0
					d["ln"] += 1
		if measuring:
			if x_n0 < 0:
				x_n0 = int(sim.stat_xch) if has_x else 0
			x_n1 = int(sim.stat_xch) if has_x else 0
			var ne := 0
			for i in men:
				var cur := Vector2i(sim.pos_x[i], sim.pos_y[i])
				var pl := _place(sim, u, i)
				if sim.ammo[i] < int(x_ammo[i]):
					x_fire[Vector2i(cur.x >> 9, cur.y >> 9)] = 1
				var rp: Vector2i = x_rp.get(i, pl)
				if has_x and int(sim.s_xt[i]) == int(x_prev[i]) and int(sim.s_xt[i]) != 0 and sim.tick - int(sim.s_xt[i]) < 100 \
						and FM.approx_len(pl.x - rp.x, pl.y - rp.y) > M / 2:
					x_undo += 1  # (a layout moved a man within 10 s of his exchange)
				if x_in.has(i) and sim.ammo[i] < int(x_ammo[i]):
					x_shot.append((sim.tick - int(x_in[i])) / 10.0)
					x_in.erase(i)
				if has_x and int(sim.s_xt[i]) != int(x_prev[i]):
					if int(sim.s_rl[i]) < int(sim.s_xt[i]):
						x_in[i] = sim.tick
					x_from[i] = x_rp.get(i, pl)
					x_to[i] = pl
					x_t0[i] = sim.tick
				if x_t0.has(i):
					var a: Vector2i = x_from[i]
					var b: Vector2i = x_to[i]
					if FM.approx_len(cur.x - b.x, cur.y - b.y) <= M / 2:
						x_dur.append((sim.tick - int(x_t0[i])) / 10.0)
						x_t0.erase(i)
					else:
						if _seg_d(cur, a, b) > M:
							x_off += 1
						if sim.tick % 10 == 0 and th != "absent":
							var br := FM.atan2_a(sim.u_cy[1] - cur.y, sim.u_cx[1] - cur.x) & FM.ANGLE_MASK
							if sim.cover_rating(cur.x, cur.y, br, sim.cover_who(u)) == 0:
								x_unc += 1
				if sim.tick % 10 == 0 and th != "absent":
					var kd := _kind(sim, u, i, th, g)
					if kd == "edge" or kd == "line":
						ne += 1
			x_edge_max = maxi(x_edge_max, ne)
		for i in men:
			x_ammo[i] = sim.ammo[i]
			x_rp[i] = _place(sim, u, i)
			if has_x:
				x_prev[i] = int(sim.s_xt[i])
		if measuring and stops0 == 0:
			stops0 = 1
			for i in men:
				st[i]["shots0"] = sim.ammo[i]
		if th == "turn" and turn_tick >= 0 and sim.tick - turn_tick >= 600:
			break
	# shots: ammo used since measuring began (the top-up adds 100 at a time)
	for i in men:
		var d: Dictionary = st[i]
		d["shots"] = _shots_since(int(d["shots0"]), sim.ammo[i])
		d["kind"] = _kind(sim, u, i, th, g)
	var r := {"st": st, "men": men, "aimed": aimed, "pure_stop": pure_stop, "pure_flat": pure_flat, "pure_cov": pure_cov, "pure_land": pure_land, "mixed": mixed,
		"mins": maxf(meas_t / 60.0, 0.01), "arrived": arrived, "stat_lean": sim.stat_lean, "cvb": sim.u_cvb[u]}
	r["cover_kind"] = _ckind(sim, u, men, th)
	x_dur.sort()
	x_shot.sort()
	r["rot"] = [x_n1 - maxi(x_n0, 0), x_fire.size(), x_dur, x_off, x_unc, x_edge_max, x_undo, x_shot]
	var ce := 0
	if th != "absent":
		for i in men:
			var br := FM.atan2_a(sim.u_cy[1] - sim.pos_y[i], sim.u_cx[1] - sim.pos_x[i]) & FM.ANGLE_MASK
			if sim.cover_rating(sim.pos_x[i], sim.pos_y[i], br, sim.cover_who(u)) >= 1:
				ce += 1
	r["cov_end"] = ce
	if wall_mode or stack_mode:
		r["wl"] = _wall_men(sim, u, men, g)
		var wj := (151 * M) >> 11
		var wi0 := -1
		var wi1 := -1
		for wi in sim.ob_w:
			if _tall(sim, wi, wj, BattleSim.CS_H):
				wi1 = wi
				if wi0 < 0:
					wi0 = wi
		r["wext"] = Vector2i(wi0 << 11, (wi1 + 1) << 11) if wi0 >= 0 else Vector2i(-1, -1)
		var ncross := 0
		for i in men:
			ncross += int(st[i]["cross"])
		r["cross"] = ncross
	if stack_mode:
		r["sim"] = sim
	return r


## Piece 6: the distance from c to the segment a-b.
func _seg_d(c: Vector2i, a: Vector2i, b: Vector2i) -> int:
	var dx := b.x - a.x
	var dy := b.y - a.y
	var l2 := dx * dx + dy * dy
	if l2 <= 0:
		return FM.approx_len(c.x - a.x, c.y - a.y)
	var t := clampf(float((c.x - a.x) * dx + (c.y - a.y) * dy) / float(l2), 0.0, 1.0)
	return FM.approx_len(c.x - a.x - int(dx * t), c.y - a.y - int(dy * t))


## The most changes of spot any man made in any 30 s (st: the run's per-man dict).
func _most30(st: Dictionary, men: PackedInt32Array) -> int:
	var most := 0
	for i in men:
		var cl: PackedInt32Array = st[i]["chg_t"]
		for a in cl.size():
			var n := 0
			for b in range(a, cl.size()):
				if cl[b] - cl[a] < 300:
					n += 1
			most = maxi(most, n)
	return most


## Shots from an ammo count that is topped up by 100 whenever it falls under 20.
func _shots_since(a0: int, a1: int) -> int:
	var d := a0 - a1
	while d < 0:
		d += 100
	return d


## His spot's kind at the end: edge (a clear line from the threat's middle to where he leans), lee (covered toward
## it, no line), open.
func _kind(sim, u: int, i: int, th: String, _g: Dictionary) -> String:
	var tu := 1
	if th == "absent" or sim.n_units <= tu:
		return "-"
	var x: int = sim.pos_x[i]
	var y: int = sim.pos_y[i]
	var ex: int = sim.u_cx[tu]
	var ey: int = sim.u_cy[tu]
	var br := FM.atan2_a(ey - y, ex - x) & FM.ANGLE_MASK
	var cr: int = sim.cover_rating(x, y, br, sim.cover_who(u))
	if cr == 0:
		return "open"
	if _clear(sim, ex, ey, x, y):
		return "line"
	if sim._trace(ex, ey, sim.elev_at(ex, ey) + BattleSim.LOF_EYE, x, y, sim.elev_at(x, y) + BattleSim.LOF_EYE, 0, 0, 0, 0, 0) < 0:
		return "over"  # (his eye clears it: he fires over it)
	var lp: Vector2i = sim._lean(x, y, ex, ey, sim._ground_mask(u))
	if lp.x >= 0 and _clear(sim, ex, ey, lp.x, lp.y):
		return "edge"
	return "lee"


## The kind of cover (_cover_from) most of the men have toward the threat at the end.
func _ckind(sim, _u: int, men: PackedInt32Array, th: String) -> int:
	var tu := 1
	if th == "absent" or sim.n_units <= tu:
		return 0
	var cnt := [0, 0, 0, 0, 0, 0, 0, 0]
	for i in men:
		cnt[sim._cover_from(i, sim.u_cx[tu], sim.u_cy[tu])] += 1
	var best := 0
	for k in range(1, 8):
		if cnt[k] > 0 and (best == 0 or cnt[k] > cnt[best]):
			best = k
	return best


# ------------------------------------------------------------- report ---

func _report(c: String, g: Dictionary, th: String, r: Dictionary) -> void:
	var st: Dictionary = r["st"]
	var men: PackedInt32Array = r["men"]
	var mins: float = r["mins"]
	var ck: int = r["cover_kind"]
	var cstop: int = BattleSim.COVER_STOP[ck]
	var cnames := ["none", "woods", "rock", "house", "wall", "field", "rubble", "rubline"]
	var tl := 0
	var th_ := 0
	var tshots := 0
	var p1_bad := []
	var edge_spm := []
	var lee_bad := []
	var fd := []
	var chg := 0
	var turn_ts := []
	print("CASE %s %s: arrived %.1f s, %d balls aimed at the unit in %.1f min (landed on a man %d, stopped on clean ticks %d (on the way %d, by his cover %d), mixed ticks %d, hits %d), leans %d" % [
		c, th, r["arrived"] / 10.0, r["aimed"], mins, _sum(st, men, "land"), r["pure_stop"], r["pure_flat"], r["pure_cov"], r["mixed"],
		_sum(st, men, "hit"), r["stat_lean"]])
	for i in men:
		var d: Dictionary = st[i]
		tl += int(d["land"])
		th_ += int(d["hit"])
		tshots += int(d["shots"])
		var t: float = d["t"]
		var wk: float = d["wk"]
		var pl: Vector2i = d.get("spot0", d["place"])
		var crn: Array = d["cr"]
		var crs := "%d/%d/%d" % crn
		var fdg := int(d["fdiff"]) * 360 / 1024 / maxi(int(d["fn"]), 1)
		var spm: float = int(d["shots"]) / mins
		var lpct := int(d["line"]) * 100 / maxi(int(d["ln"]), 1)
		if t < 0 or (wk > 0.3 and t > wk * 1.3 + 0.05) or int(d["bad"]) > 0:
			p1_bad.append("%d:%.1f/%.1fs%s" % [i, t, wk, (" in %d s" % d["bad"]) if int(d["bad"]) > 0 else ""])
		if d["kind"] == "edge" or d["kind"] == "line" or d["kind"] == "over":
			edge_spm.append(spm)
		if d["kind"] == "lee" and (int(d["shots"]) > 0 or int(d["hit"]) > 0):
			lee_bad.append("%d: %d shots %d hits" % [i, d["shots"], d["hit"]])
		if int(d["fn"]) > 0:
			fd.append(fdg)
		chg += int(d["chg"])
		if float(d["turn_t"]) >= 0:
			turn_ts.append("%.1f/%.1f" % [d["turn_t"], d.get("turn_wk", -1.0)])
		if show_men or th != "":
			print("  man %4d spot %6.1f,%6.1f %-5s reach %5.1f s walk %5.1f s ground-bad %3d cr %s line %3d%% landed %4d hit %4d shots/min %5.2f facing %3d deg changes %d%s" % [
				i, pl.x / float(M), pl.y / float(M), d["kind"], t, wk, d["bad"], crs, lpct, d["land"], d["hit"], spm, fdg, d["chg"],
				(" turned in %.1f s" % d["turn_t"]) if float(d["turn_t"]) >= 0 else ""])
	var pk: String = g["pack"]
	var cl: Dictionary = ctl.get(pk, {})
	var chl := -1.0
	var cspm := -1.0
	var chpm := -1.0
	if not cl.is_empty():
		var cst: Dictionary = cl["st"]
		var cm: PackedInt32Array = cl["men"]
		var cland := _sum(cst, cm, "land")
		var chit := _sum(cst, cm, "hit")
		chl = chit / maxf(cland, 1.0)
		cspm = _sum(cst, cm, "shots") / maxf(float(cl["mins"]), 0.01) / cm.size()
		chpm = chit / maxf(float(cl["mins"]), 0.01) / cm.size()
	var hl := th_ / maxf(tl, 1.0)
	var hpm := th_ / mins / men.size()
	var p2 := "-"
	if th == "cov" and chl > 0:
		var lim := (100 - cstop) / 100.0
		var ok := hl <= chl * lim + 2.0 * _sd(chl * lim, tl) + 0.0001 and hpm <= chpm * lim + 0.0001
		p2 = "%s (hit/landed %.3f vs open %.3f = %.0f %%; hits a minute a man %.3f vs open %.3f = %.0f %%; bound %d %% for %s)%s" % [
			"MET" if ok else "NOT MET", hl, chl, hl / chl * 100.0, hpm, chpm, hpm / maxf(chpm, 0.0001) * 100.0, 100 - cstop, cnames[ck],
			" (no ball landed on a man: not measured)" if tl == 0 else ""]
	elif th == "open" and chl > 0:
		p2 = "%s (hit/landed %.3f vs open %.3f = %.0f %%; hits a minute a man %.3f vs open %.3f)%s" % ["MET" if hl >= chl - 2.0 * _sd(chl, tl) else "NOT MET",
			hl, chl, hl / chl * 100.0, hpm, chpm, " (no ball landed on a man: not measured)" if tl == 0 else ""]
	var p3 := "-"
	if th == "cov":
		var es := 0.0
		for v: float in edge_spm:
			es += v
		es = es / maxf(edge_spm.size(), 1)
		p3 = "edge men %d at %.2f shots/min vs open %.2f (%.0f %%)%s" % [edge_spm.size(), es, cspm, es / maxf(cspm, 0.001) * 100.0,
			("; lee men shooting or hit: " + ", ".join(lee_bad)) if not lee_bad.is_empty() else "; lee men silent and unhit"]
	var fds := 0
	for v: int in fd:
		fds += v
	var p4 := "facing off the threat %d deg on average; %.2f changes a man a minute" % [fds / maxi(fd.size(), 1), chg / mins / men.size()]
	if th == "open":
		p4 = "- (spots held to the covered bearing by the probe)"
	if th == "turn":
		p4 += "; turned: %d of %d men (seconds from the turn / the walk to the new spot) %s; covered toward the threat at the end %d of %d" % [turn_ts.size(), men.size(), str(turn_ts), r["cov_end"], men.size()]
	print("SUMMARY %s %s | P1 %s | P2 %s | P3 %s | P4 %s | hits a minute a man %.2f, shots a minute a man %.2f" % [c, th,
		"MET" if p1_bad.is_empty() else "NOT MET " + ", ".join(p1_bad), p2, p3, p4, th_ / mins / men.size(), tshots / mins / men.size()])
	var rot: Array = r["rot"]
	var xd: Array = rot[2]
	var xs: Array = rot[7]
	print("ROT %s %s | exchanges %d in %.1f min, fired from %d places (edge spots), %.2f a minute an edge spot | exchange to arrival median %s s worst %s s (%d done) | man-ticks off the line between his spots %d, seconds uncovered on the way %d | most edge men at a second %d | men moved by a layout within 10 s of an exchange %d | exchange to the incoming man's shot median %s s worst %s s (%d) | shots a minute a man %.2f" % [
		c, th, rot[0], mins, rot[1], rot[0] / mins / maxf(rot[1], 1.0), ("%.1f" % xd[xd.size() / 2]) if not xd.is_empty() else "-",
		("%.1f" % xd[xd.size() - 1]) if not xd.is_empty() else "-", xd.size(), rot[3], rot[4], rot[5], rot[6],
		("%.1f" % xs[xs.size() / 2]) if not xs.is_empty() else "-", ("%.1f" % xs[xs.size() - 1]) if not xs.is_empty() else "-", xs.size(),
		tshots / mins / men.size()])


## Piece 2: the same set piece with real hit points (morale, fright and ammunition topped up), from the start until
## `secs` after the unit's arrival: [ours lost, enemy lost, ours at the start, enemy at the start, minutes since the
## arrival, minutes since the arrival when half of ours were lost (-1 never)].
func _run_loss(g: Dictionary, th: String) -> Array:
	var sim = _new_sim(g, th)
	var ours := [0]
	for o in range(1, sim.n_units):
		if sim.u_state[o] == BattleSim.U_READY:
			ours.append(o)
	var arrived := -1
	var moving := false
	var a0 := -1
	var e0 := -1
	var t0 := -1
	var ticks := secs * 10 + SETTLE + 400
	a0 = sim.u_alive[0]
	e0 = sim.u_alive[1]
	var half := -1.0
	for k in ticks:
		sim.step()
		if half < 0 and arrived >= 0 and sim.u_alive[0] * 2 <= a0:
			half = (sim.tick - arrived) / 600.0
		for u: int in ours:
			sim.u_morale[u] = 1000
			sim.u_fright[u] = 0
			var base: int = sim.u_slot_base[u]
			for s in sim.u_alive[u]:
				var i: int = sim.slot_soldier[base + s]
				if sim.ammo[i] < 20:
					sim.ammo[i] += 100
					sim.u_ammo[u] += 100
		if sim.u_order[0] == BattleSim.O_MOVE:
			moving = true
		if arrived < 0 and (moving or sim.tick >= 4) and sim.u_order[0] == BattleSim.O_NONE:
			arrived = sim.tick
		if arrived >= 0 and t0 < 0:
			t0 = sim.tick
		if t0 >= 0 and sim.tick - t0 >= secs * 10:
			break
	if t0 < 0:
		return [0, 0, a0, e0, 0.0, -1.0]
	return [a0 - sim.u_alive[0], e0 - sim.u_alive[1], a0, e0, (sim.tick - t0) / 600.0, half]


func _report_loss(c: String, th: String, g: Dictionary, lr: Array) -> void:
	var cl: Array = ctl_loss.get(g["pack"], [])
	print("LOSS %s %s: the cover unit lost %d of %d (half at %.1f min), the enemy %d of %d, from the start to %.1f min after arrival%s" % [
		c, th, lr[0], lr[2], lr[5], lr[1], lr[3], lr[4], ("" if cl.is_empty() or c.begins_with("open_") else
		" (control in the open: lost %d of %d (half at %.1f min), the enemy %d of %d)" % [cl[0], cl[2], cl[5], cl[1], cl[3]])])


## The binomial standard deviation of a rate p over n trials.
func _sd(p: float, n: int) -> float:
	return sqrt(maxf(p * (1.0 - p), 0.0) / maxf(n, 1.0))


func _sum(st: Dictionary, men: PackedInt32Array, key: String) -> int:
	var n := 0
	for i in men:
		n += int(st[i][key])
	return n


# --------------------------------------------------- piece 3: two lines ---

## Two enemy lines (threat "behind" or "both", see the header). real_hp: our men keep their real hit points from the
## switch on (morale, fright and ammunition still topped up) and the result counts the men lost.
func _run2(g: Dictionary, th: String, real_hp: bool) -> Dictionary:
	var sim = _new_sim(g, th)
	var u := 0
	var men := _men(sim, u)
	var hp0 := {}
	for i in men:
		hp0[i] = sim.hp[i]
		sim.hp[i] = BIG_HP
	for o in [1, 2]:
		for i in _men(sim, o):
			sim.hp[i] = BIG_HP
	var arrived := -1
	var moving := false
	var sw := -1
	var a_sw := 0
	var side := {}
	var chg := {}
	for i in men:
		side[i] = 0
		chg[i] = PackedInt32Array()
	var cvb_last := -2
	var cvb_chg := PackedInt32Array()
	var plc := {}
	var pchg := {}
	for i in men:
		pchg[i] = PackedInt32Array()
	var t_n := {}  # "B11" etc.: seconds after the switch when that many were covered against B (A)
	var aimed := [0, 0, 0]
	var ours_at := [0, 0, 0]
	var first := 11 if not String(g.get("case", "")).begins_with("rock") else 6
	var ticks := 400 + TURN_T + SECS2 * 10
	var covA_end := 0
	var covB_end := 0
	var pre_a := 0
	var ft_end := -1
	for k in ticks:
		sim.step()
		_top_up(sim, [0, 1, 2])
		if not real_hp or sw < 0:
			for i in men:
				if sim.hp[i] > 0:
					sim.hp[i] = BIG_HP
		for o in [1, 2]:
			for i in _men(sim, o):
				sim.hp[i] = BIG_HP
		if sim.u_order[u] == BattleSim.O_MOVE:
			moving = true
		if arrived < 0 and (moving or sim.tick >= 4) and sim.u_order[u] == BattleSim.O_NONE:
			arrived = sim.tick
		if arrived >= 0 and sw < 0 and sim.tick - arrived >= TURN_T:
			sw = sim.tick
			for i in _men(sim, u):
				var ba0 := FM.atan2_a(sim.u_cy[1] - sim.pos_y[i], sim.u_cx[1] - sim.pos_x[i]) & FM.ANGLE_MASK
				pre_a += 1 if sim.cover_rating(sim.pos_x[i], sim.pos_y[i], ba0, sim.cover_who(u)) >= 1 else 0
			teleport(sim, 2, g["e2"], g["b"])
			if th == "behind":
				sim.queue_order(BattleSim.make_fire_order(sim.tick, 1, 0))
			sim.queue_order(BattleSim.make_fire_order(sim.tick, 2, 1))
			if real_hp:
				for i in men:
					if sim.hp[i] > 0:
						sim.hp[i] = int(hp0[i])
				a_sw = sim.u_alive[u]
			cvb_last = sim.u_cvb[u]
			continue
		if sw < 0:
			continue
		var rel: int = sim.tick - sw
		for p in sim.pr_t0.size():
			if sim.pr_t1[p] < 0 or sim.pr_t0[p] != sim.tick - 1:
				continue
			var pu: int = sim.pr_unit[p]
			var pt: int = sim.pr_tu[p]
			if pt == u and (pu == 1 or pu == 2):
				aimed[pu] += 1
			elif pu == u and (pt == 1 or pt == 2):
				ours_at[pt] += 1
		if sim.u_cvb[u] != cvb_last:
			cvb_last = sim.u_cvb[u]
			cvb_chg.append(rel)
		if not real_hp:
			for i in _men(sim, u):
				var pl := _place(sim, u, i)
				if plc.has(i) and FM.approx_len(pl.x - (plc[i] as Vector2i).x, pl.y - (plc[i] as Vector2i).y) > M:
					var pcl: PackedInt32Array = pchg[i]
					pcl.append(rel)
					pchg[i] = pcl
				plc[i] = pl
		if rel % 10 != 0 or real_hp:
			continue
		var cur_men := _men(sim, u)
		var na := 0
		var nb := 0
		for i in cur_men:
			var x: int = sim.pos_x[i]
			var y: int = sim.pos_y[i]
			var ba := FM.atan2_a(sim.u_cy[1] - y, sim.u_cx[1] - x) & FM.ANGLE_MASK
			var bb := FM.atan2_a(sim.u_cy[2] - y, sim.u_cx[2] - x) & FM.ANGLE_MASK
			var ca: bool = sim.cover_rating(x, y, ba, sim.cover_who(u)) >= 1
			var cb: bool = sim.cover_rating(x, y, bb, sim.cover_who(u)) >= 1
			na += 1 if ca else 0
			nb += 1 if cb else 0
			var sd := 1 if ca and not cb else (2 if cb and not ca else 0)
			if sd != 0 and side.has(i):
				if int(side[i]) != 0 and int(side[i]) != sd:
					var cl: PackedInt32Array = chg[i]
					cl.append(rel)
					chg[i] = cl
				side[i] = sd
		for n in [first, 6, 12]:
			if nb >= n and not t_n.has("B%d" % n):
				t_n["B%d" % n] = rel / 10.0
			if na >= n and not t_n.has("A%d" % n):
				t_n["A%d" % n] = rel / 10.0
		covA_end = na
		covB_end = nb
		ft_end = sim.u_ftarget[u]
	# per man: changes of side, the most in any 30 s, the fewest seconds between two
	var tot := 0
	var most30 := 0
	var gap := -1
	for i in men:
		var cl: PackedInt32Array = chg[i]
		tot += cl.size()
		for a in cl.size():
			var n := 0
			for b in range(a, cl.size()):
				if cl[b] - cl[a] < 300:
					n += 1
			most30 = maxi(most30, n)
			if a > 0 and (gap < 0 or cl[a] - cl[a - 1] < gap):
				gap = cl[a] - cl[a - 1]
	var p30 := 0
	var ptot := 0
	for i in men:
		var cl: PackedInt32Array = pchg[i]
		ptot += cl.size()
		for a in cl.size():
			var n := 0
			for b in range(a, cl.size()):
				if cl[b] - cl[a] < 300:
					n += 1
			p30 = maxi(p30, n)
	var cgap := -1
	var c20 := 0
	for a in cvb_chg.size():
		if a > 0 and (cgap < 0 or cvb_chg[a] - cvb_chg[a - 1] < cgap):
			cgap = cvb_chg[a] - cvb_chg[a - 1]
		var n := 0
		for b in range(a, cvb_chg.size()):
			if cvb_chg[b] - cvb_chg[a] < 200:
				n += 1
		c20 = maxi(c20, n)
	return {"first": first, "t_n": t_n, "side_chg": tot, "most30": most30, "gap": gap / 10.0 if gap >= 0 else -1.0,
		"cvb_chg": cvb_chg.size(), "cvb_20": c20, "cvb_gap": cgap / 10.0 if cgap >= 0 else -1.0, "aimed": aimed,
		"ours_at": ours_at, "covA": covA_end, "covB": covB_end, "ft": ft_end, "lost": a_sw - sim.u_alive[u], "sw": sw, "pre_a": pre_a, "spot_chg": ptot, "spot30": p30}


func _report2(c: String, th: String, r: Dictionary, lr: Dictionary) -> void:
	var tn: Dictionary = r["t_n"]
	var f: int = r["first"]
	print("TWO %s %s: at the switch %d of 12 covered vs the 1st line" % [c, th, r["pre_a"]])
	print("TWO %s %s: covered vs 2nd line %d of 12 at %s s, 6 at %s s, 12 at %s s; vs 1st line 6 at %s s; at the end vs 1st %d, vs 2nd %d" % [
		c, th, f, str(tn.get("B%d" % f, "never")), str(tn.get("B6", "never")), str(tn.get("B12", "never")),
		str(tn.get("A6", "never")), r["covA"], r["covB"]])
	print("TWO %s %s: side changes %d (most a man in 30 s %d, fewest s between two %.1f); cover bearing changes %d (most in 20 s %d, fewest s between %.1f)" % [
		c, th, r["side_chg"], r["most30"], r["gap"], r["cvb_chg"], r["cvb_20"], r["cvb_gap"]])
	print("TWO %s %s: spot changes after the switch %d (most a man in 30 s %d)" % [c, th, r["spot_chg"], r["spot30"]])
	print("TWO %s %s: balls at the unit from 1st %d, 2nd %d; its shots at 1st %d, 2nd %d; fire target at the end %d; lost in %d s (real hp from the switch) %d of 12" % [
		c, th, r["aimed"][1], r["aimed"][2], r["ours_at"][1], r["ours_at"][2], r["ft"], SECS2, lr["lost"]])


# ------------------------------------------------ piece 4: the wall line ---

func _wall_main(only: Array) -> void:
	var gc := _geo("open_w")
	var rc := _run("open_w", gc, "cov")
	ctl["w"] = rc
	var cst: Dictionary = rc["st"]
	var cm: PackedInt32Array = rc["men"]
	print("WALLCTL open_w: shots a minute a man %.2f, hit per ball landed %.3f (%d / %d)" % [_sum(cst, cm, "shots") / maxf(float(rc["mins"]), 0.01) / cm.size(),
		_sum(cst, cm, "hit") / maxf(_sum(cst, cm, "land"), 1.0), _sum(cst, cm, "hit"), _sum(cst, cm, "land")])
	for c in ["wall", "rubble", "fwall30", "fwall12", "fwall50"]:
		if not only.is_empty() and not only.has(c):
			continue
		var g := _geo(c)
		if g.is_empty():
			print("WALL %s: no geometry" % c)
			continue
		var r := _run(c, g, "cov")
		var s0 := secs
		secs = 300
		var lr := _run_loss(g, "cov")
		secs = s0
		_wall_report(c, g, r, lr)


## Per man at the end of the run: [face distance (sim units, -1 no wall within 4 m), his place, projection along
## the wall, line of fire ("own", "lean", "none")].
func _wall_men(sim, u: int, men: PackedInt32Array, g: Dictionary) -> Dictionary:
	var b: int = g["b"]
	var fc := FM.cos_a(b)
	var fs := FM.sin_a(b)
	var out := {}
	var tu := 1
	var ax: int = sim.u_cx[tu]
	var ay: int = sim.u_cy[tu]
	var ty: int = sim.u_type[u]
	var pk: Vector2i = sim._peek(u)
	var sk1: int = sim._skip1(tu)
	for i in men:
		var x: int = sim.pos_x[i]
		var y: int = sim.pos_y[i]
		var fd := -1
		var k := 0
		while k <= 4 * M:
			var qx := x + fc * k / FM.TRIG_ONE
			var qy := y + fs * k / FM.TRIG_ONE
			if _tall(sim, qx >> 11, qy >> 11, BattleSim.CS_H):
				fd = k
				break
			k += 32
		var d := FM.approx_len(ax - x, ay - y)
		var lof := "none"
		if sim._shot_ok(x, y, ax, ay, d, ty, pk.y, sk1, 0, 100, pk.x):
			lof = "own"
		else:
			var lp: Vector2i = sim._lean(x, y, ax, ay, sim._ground_mask(u))
			if lp.x >= 0 and sim._shot_ok(lp.x, lp.y, ax, ay, FM.approx_len(ax - lp.x, ay - lp.y), ty, pk.y, sk1, 0, 100, pk.x):
				lof = "lean"
		out[i] = [fd, Vector2i(x, y), (-fs * x + fc * y) / FM.TRIG_ONE, lof]
	return out


func _wall_report(c: String, _g: Dictionary, r: Dictionary, lr: Array) -> void:
	var st: Dictionary = r["st"]
	var men: PackedInt32Array = r["men"]
	var wl: Dictionary = r["wl"]
	var mins: float = r["mins"]
	var cl: Dictionary = ctl["w"]
	var cst: Dictionary = cl["st"]
	var cm: PackedInt32Array = cl["men"]
	var cspm := _sum(cst, cm, "shots") / maxf(float(cl["mins"]), 0.01) / cm.size()
	var chl := _sum(cst, cm, "hit") / maxf(_sum(cst, cm, "land"), 1.0)
	var n_wall := 0
	var n_row := 0
	var n_off := 0
	var pmin := 1 << 30
	var pmax := -(1 << 30)
	var wall_spm := 0.0
	var wall_land := 0
	var wall_hit := 0
	var n_own := 0
	var nbs := []
	print("WALL %s: %d men, %.1f min measured (neighbour: the nearest man at the wall for a man at the wall, else the nearest man)" % [c, men.size(), mins])
	var at_w := {}
	var nbd := {}
	for i in men:
		var fd0: int = (wl[i] as Array)[0]
		at_w[i] = fd0 >= 0 and fd0 <= 819
	for i in men:
		var nb := 1 << 30
		var pi: Vector2i = (wl[i] as Array)[1]
		for j in men:
			if j != i and (not at_w[i] or at_w[j]):
				var pj: Vector2i = (wl[j] as Array)[1]
				nb = mini(nb, FM.approx_len(pj.x - pi.x, pj.y - pi.y))
		nbd[i] = nb
	for i in men:
		var d: Dictionary = st[i]
		var w: Array = wl[i]
		var fd: int = w[0]
		var kind := "off"
		if fd >= 0 and fd <= 819:
			kind = "wall"
		elif fd > 819:
			kind = "row"
		var spm: float = int(d["shots"]) / mins
		var land: int = d["land"]
		var hit: int = d["hit"]
		match kind:
			"wall":
				n_wall += 1
				pmin = mini(pmin, int(w[2]))
				pmax = maxi(pmax, int(w[2]))
				wall_spm += spm
				wall_land += land
				wall_hit += hit
				nbs.append(int(nbd[i]))
				if w[3] == "own":
					n_own += 1
			"row":
				n_row += 1
			_:
				n_off += 1
		print("  man %4d %-4s face %5s m  neighbour %4.1f m  along %6.1f m  fire %-4s  shots/min %5.2f (%3.0f %% of open)  landed %3d hit %3d (hit/landed %s)" % [
			i, kind, ("%.2f" % (fd / float(M))) if fd >= 0 else "-", int(nbd[i]) / float(M), int(w[2]) / float(M), w[3], spm,
			spm / maxf(cspm, 0.001) * 100.0, land, hit, ("%.2f = %.0f %% of open" % [hit / float(land), hit / float(land) / maxf(chl, 0.001) * 100.0]) if land > 0 else "-"])
	nbs.sort()
	var wx0 := 1 << 30
	var wx1 := -(1 << 30)
	for i in men:
		var w2: Array = wl[i]
		if int(w2[0]) >= 0 and int(w2[0]) <= 819:
			wx0 = mini(wx0, (w2[1] as Vector2i).x)
			wx1 = maxi(wx1, (w2[1] as Vector2i).x)
	var we: Vector2i = r["wext"]
	if c.begins_with("fwall") and we.x >= 0 and n_wall > 0:
		print("WALLEND %s | wall %.1f-%.1f m (%.1f m) | wall men %.1f-%.1f m | free wall at the ends %.1f m and %.1f m (a man stands 0.9 m from either end of his file) | men on the wall's enemy side since the order %d | most spot changes a man in 30 s %d" % [
			c, we.x / float(M), we.y / float(M), (we.y - we.x) / float(M), wx0 / float(M), wx1 / float(M), (wx0 - we.x) / float(M), (we.y - wx1) / float(M),
			int(r["cross"]), _most30(st, men)])
	var used := (pmax - pmin) / float(M) if n_wall > 1 else 0.0
	var whl := wall_hit / maxf(wall_land, 1.0)
	print("WALLSUM %s | at the wall %d, second row %d, elsewhere %d | wall used %.1f m | neighbour at the wall median %.1f m (min %.1f, max %.1f) | wall men firing from their place %d of %d, %.2f shots/min (%.0f %% of open %.2f) | wall men hit/landed %.3f (%d / %d) = %.0f %% of open %.3f | lost in 5 min: ours %d of %d, enemy %d of %d" % [
		c, n_wall, n_row, n_off, used, (int(nbs[nbs.size() / 2]) / float(M)) if not nbs.is_empty() else 0.0,
		(int(nbs[0]) / float(M)) if not nbs.is_empty() else 0.0, (int(nbs[-1]) / float(M)) if not nbs.is_empty() else 0.0,
		n_own, n_wall, wall_spm / maxf(n_wall, 1), wall_spm / maxf(n_wall, 1) / maxf(cspm, 0.001) * 100.0, cspm,
		whl, wall_hit, wall_land, whl / maxf(chl, 0.001) * 100.0, chl, lr[0], lr[2], lr[1], lr[3]])


# ------------------------------------------------ piece 5: the stack ---

func _stack_main(only: Array) -> void:
	for c in ["wcorner", "polis", "castrum"]:
		if not only.is_empty() and not only.has(c):
			continue
		var g := _geo(c)
		if g.is_empty():
			print("STACK %s: no geometry" % c)
			continue
		var r := _run(c, g, "cov")
		_stack_report(c, g, r)


## Per man at the end: face distance, lateral place, someone between him and the face, rank along the face from the
## edge man; then the edge man removed and 30 s more.
func _stack_report(c: String, g: Dictionary, r: Dictionary) -> void:
	var sim = r["sim"]
	var st: Dictionary = r["st"]
	var men: PackedInt32Array = r["men"]
	var wl: Dictionary = r["wl"]
	var b: int = g["b"]
	var fc := FM.cos_a(b)
	var fs := FM.sin_a(b)
	var sp: Vector2i = g["spot"]
	var lat := {}
	for i in men:
		var p: Vector2i = (wl[i] as Array)[1]
		lat[i] = (-fs * p.x + fc * p.y) / FM.TRIG_ONE
	var edge := -1
	var ed := 1 << 40
	for i in men:
		var k: String = st[i]["kind"]
		if k == "edge" or k == "line":
			var p: Vector2i = (wl[i] as Array)[1]
			var d := FM.approx_len(p.x - sp.x, p.y - sp.y)
			if d < ed:
				ed = d
				edge = i
	var n_face := 0
	var n_behind := 0
	var n_off := 0
	var face := []
	for i in men:
		var fd: int = (wl[i] as Array)[0]
		var beh := false
		if fd >= 0:
			for j in men:
				var fj: int = (wl[j] as Array)[0]
				if j != i and fj >= 0 and fj <= fd - 410 and absi(int(lat[j]) - int(lat[i])) < 614:
					beh = true
					break
		if beh:
			n_behind += 1
		elif fd >= 0 and fd <= 819:
			n_face += 1
			face.append(i)
		else:
			n_off += 1
		st[i]["beh"] = beh
	var el: int = lat[edge] if edge >= 0 else 0
	face.sort_custom(func(a: int, bb: int) -> bool: return absi(int(lat[a]) - el) < absi(int(lat[bb]) - el))
	var rank := {}
	for q in face.size():
		rank[face[q]] = q
	var gaps := []
	var fl := []
	for i in face:
		fl.append(int(lat[i]) - el)
	fl.sort()
	for v: int in fl:
		gaps.append("%.1f" % (v / float(M)))
	print("STACK %s: 12 men, edge man %d (kind at the end: edge = a line from his lean)" % [c, edge])
	for i in men:
		var fd: int = (wl[i] as Array)[0]
		print("  man %4d %-5s face %5s m  across %6.1f m from the edge  %s  rank along the face %s  spot changes %d" % [i, st[i]["kind"],
			("%.2f" % (fd / float(M))) if fd >= 0 else "-", (int(lat[i]) - el) / float(M), "BEHIND another" if st[i]["beh"] else "               ",
			str(rank.get(i, "-")), int(st[i]["chg"])])
	# The edge man removed: who takes his place, how fast.
	var u := 0
	var t_take := -1.0
	var taker := -1
	var moved := 0
	var t_asg := -1.0
	var asg := -1
	if edge >= 0:
		var pe := _place(sim, u, edge)
		var pl0 := {}
		for i in men:
			if i != edge:
				pl0[i] = _place(sim, u, i)
		sim._remove(edge, BattleSim.GONE_KILLED)
		for k in 300:
			sim.step()
			_top_up(sim, [0, 1])
			for o in [0, 1]:
				for i in _men(sim, o):
					sim.hp[i] = BIG_HP
			if t_asg < 0:
				for i in _men(sim, u):
					var pa := _place(sim, u, i)
					if FM.approx_len(pa.x - pe.x, pa.y - pe.y) <= 614:
						t_asg = (k + 1) / 10.0
						asg = i
						break
			if t_take < 0:
				for i in _men(sim, u):
					if FM.approx_len(sim.pos_x[i] - pe.x, sim.pos_y[i] - pe.y) <= 614:
						t_take = (k + 1) / 10.0
						taker = i
						break
		for i in _men(sim, u):
			var p := _place(sim, u, i)
			var p0: Vector2i = pl0[i]
			if FM.approx_len(p.x - p0.x, p.y - p0.y) > M:
				moved += 1
	print("STACKSUM %s | at the face %d, behind another %d, elsewhere %d | face men across from the edge at %s m | most spot changes a man in 30 s %d | edge man removed: taken in %s s by man %d (rank along the face %s), men whose place moved in 30 s %d" % [
		c, n_face, n_behind, n_off, ", ".join(gaps), _most30(st, men), ("%.1f" % t_take) if t_take >= 0 else "never", taker,
		str(rank.get(taker, "-")), moved])
	print("STACKSUM %s | the edge place given in %s s to man %d (rank along the face %s)" % [c, ("%.1f" % t_asg) if t_asg >= 0 else "never", asg, str(rank.get(asg, "-"))])
