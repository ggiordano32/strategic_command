extends SceneTree
## The fortified camp's 3D dressing (game/camp3d.gd; docs/design/art_pipeline.md "The fortified camp"):
##   godot --headless --script res://tests/camp3d_test.gd
## For each of the seven themes (the defending army's faction) a fortified field battle builds a camp: breastwork modules along
## every rampart section, two gate posts at every opening, tents / fires / lights / gear and the big tent and the standard;
## nothing stands in an opening's lane, within BOX_PAD of a unit's start box, outside the rampart, on water or on a ditch, and no
## two pieces overlap; the same seed lays the same camp twice and another seed another; a burnt-down section swaps its modules for
## the burnt ones (and its gate posts go); rain puts the fires out; Low draws fewer; a river crossing's camp builds; a tent men
## stand on drops flat; the flat works layer gives up its bank and, while the camp draws the ditch as dug earth (game/ditch3d.gd),
## its ditch bars too (the 2D view and a battle without a camp keep them); the ditch pieces drawn match the sim's in number and extent.
## Exits 0 / 1.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const CS := preload("res://game/custom/custom_setup.gd")
const CData := preload("res://campaign/cdata.gd")
const Camp3D := preload("res://game/camp3d.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UiScale := preload("res://game/ui_scale.gd")

const THEMES := {"rome": "rome", "macedon": "hellene", "carthage": "punic", "gauls": "tribal", "england": "euro", "brethren": "pirate",
	"itza": "native"}

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	UiScale.load_settings()
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _open(fkey: String, seed_v := 9, river := -1, weather := "") -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	var west: bool = fkey in ["england", "brethren", "itza", "france", "dutch", "new_spain", "tierra_firme", "miskito"]
	CData.use_pack("west" if west else "rome")
	var st := CS.default_setup(seed_v)
	st["map"]["fortified"] = 1
	if river >= 0:
		st["map"]["river"] = river
	var bd := CS.build(st)
	battle = Battle.new()
	battle.custom_scenario = bd["scenario"]
	battle.seed_value = int(bd["seed"])
	battle.weather = weather
	var fi := CData.faction_index(fkey)
	var uf: Array = []
	for ud in bd["scenario"]["units"]:
		uf.append(fi if int(ud["side"]) == 1 else (0 if fi != 0 else 1))
	battle.unit_faction = uf
	battle.dive = false
	root.add_child(battle)
	await _f(5)
	_remake(0)


## The view's camp again at the High level (the headless run picks the CPU soldier path and so Low), `lv` 1 for Low.
func _remake(lv: int) -> void:
	var v = battle.view3d
	if v.camp != null:
		v.camp.free()
		v.camp = null
	var c := Camp3D.new()
	v.add_child(c)
	if c.setup(v, "", lv):
		v.camp = c
	else:
		c.free()


## The layout as a comparable string.
func _sig(c) -> String:
	var parts: PackedStringArray = []
	for it in c.items:
		var p: Vector2 = it["p"]
		parts.append("%s@%.2f,%.2f" % [it["piece"], p.x, p.y])
	return ",".join(parts)


func _violations(c) -> Array:
	var bad: Array = []
	var sim = battle.sim
	for it in c.items:
		if it["kind"] == "work" or it["kind"] == "gate":
			continue
		var p: Vector2 = it["p"]
		var r: float = it["r"]
		if not c.rect.has_point(p):
			bad.append("%s outside the rampart" % it["piece"])
		for b in c.boxes:
			var q: Rect2 = (b as Rect2).grow(Camp3D.BOX_PAD)
			var cx := clampf(p.x, q.position.x, q.end.x)
			var cy := clampf(p.y, q.position.y, q.end.y)
			if Vector2(cx, cy).distance_to(p) < r - 0.001:
				bad.append("%s in a start box" % it["piece"])
		for g in c.gaps:
			if c.lane_dist(p, g) < Camp3D.LANE_HALF + r - 0.001:
				bad.append("%s in a lane" % it["piece"])
		var nav: int = sim.nav_at(int(p.x * 1024.0), int(p.y * 1024.0))
		if nav == 0 or (nav & (MapGen.NAV_WALL | MapGen.NAV_DITCH | BattleSim.NAV_WATER)) != 0 or sim.river_at(int(p.x * 1024.0), int(p.y * 1024.0)) != MapGen.R_LAND:
			bad.append("%s on water / an obstacle" % it["piece"])
	var n: int = c.items.size()
	for i in n:
		var a: Dictionary = c.items[i]
		if a["kind"] == "work" or a["kind"] == "gate":
			continue
		for j in range(i + 1, n):
			var b: Dictionary = c.items[j]
			if b["kind"] == "work" or b["kind"] == "gate":
				continue
			if (a["p"] as Vector2).distance_to(b["p"]) < float(a["r"]) + float(b["r"]) - 0.001:
				bad.append("%s overlaps %s" % [a["piece"], b["piece"]])
	return bad


## The ditch: the flat layer gives its bars up, the camp draws the sim's ditch pieces (every one the flat layer would draw) in their
## number and extent, on a mesh that covers them and not much more.
func _ditch_checks(c, fk: String) -> void:
	var sim = battle.sim
	var vs: int = battle.works.viewer_side
	var want: Array = []
	for q in sim.n_eq:
		if sim.q_kind[q] == BattleSim.EQ_DITCH and (sim.q_state[q] == BattleSim.Q_FIXED or sim.q_state[q] == BattleSim.Q_WRECKED) and sim.works_known(q, vs):
			want.append(q)
	_check(battle.works.hide_ditch and c.ditch != null, "%s: the flat layer gives up its ditch bars, the camp draws the ditch" % fk)
	if c.ditch == null:
		return
	var d = c.ditch
	_check(d.pieces.size() == want.size() and want.size() >= 1, "%s: %d ditch pieces drawn, the sim has %d" % [fk, d.pieces.size(), want.size()])
	var same: bool = d.pieces.size() == want.size()
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for k in mini(d.pieces.size(), want.size()):
		var pc: Dictionary = d.pieces[k]
		var q: int = want[k]
		var ang: float = sim.q_face[q] * TAU / 1024.0
		var a := Vector2(-sin(ang), cos(ang))
		var cen := Vector2(sim.q_x[q], sim.q_y[q]) / 1024.0
		var hl: float = sim.q_len[q] / 2048.0
		if int(pc["q"]) != q or (pc["c"] as Vector2).distance_to(cen) > 0.01 or absf(float(pc["len"]) - sim.q_len[q] / 1024.0) > 0.01 \
				or absf(float(pc["w"]) - BattleSim.EQ_FW_DEPTH[BattleSim.EQ_DITCH] / 1024.0) > 0.01:
			same = false
		for e in [cen - a * hl, cen + a * hl]:
			lo = Vector2(minf(lo.x, e.x), minf(lo.y, e.y))
			hi = Vector2(maxf(hi.x, e.x), maxf(hi.y, e.y))
	_check(same, "%s: each ditch piece drawn has the sim's centre, length and width" % fk)
	var bb: AABB = d.mi.mesh.get_aabb() if d.mi != null else AABB()
	var half := BattleSim.EQ_FW_DEPTH[BattleSim.EQ_DITCH] / 2048.0
	var cover := bb.position.x <= lo.x - half + 0.6 and bb.end.x >= hi.x + half - 0.6 and bb.position.z <= lo.y - half + 0.6 and bb.end.z >= hi.y + half - 0.6
	var tight := bb.position.x >= lo.x - 4.5 and bb.end.x <= hi.x + 4.5 and bb.position.z >= lo.y - 4.5 and bb.end.z <= hi.y + 4.5
	_check(d.tris > 0 and cover and tight, "%s: the ditch mesh (%d triangles) covers the pieces' extent and no more (%s)" % [fk, d.tris, str(bb)])


## The gate dressing (High): each opening has a light each side or near it, a standard somewhere in the camp near it, the lane clear
## straight through for 12 m, the guard group never nearer the lane than its width plus 2 m; most openings have a guard fire.
func _gate_checks(c, fk: String) -> void:
	var n_light := 0
	var n_fire := 0
	var n_std := 0
	var bad_lane := 0
	var bad_guard := 0
	for g in c.gaps:
		var mid: Vector2 = g["mid"]
		var inward: Vector2 = -(g["f"] as Vector2)
		var end: Vector2 = mid + inward * 12.0
		var lights := 0
		var fire := 0
		var std := 0
		for it in c.items:
			var p: Vector2 = it["p"]
			if it["kind"] in ["work", "gate"]:
				continue
			var d := Camp3D._seg_dist(p, mid, end)
			if d < Camp3D.LANE_HALF + float(it["r"]) - 0.001:
				bad_lane += 1
			if it.has("gd") and it["kind"] != "light" and it["kind"] != "std" and p.distance_to(mid) < 16.0:
				if d < Camp3D.LANE_HALF + 2.0 + float(it["r"]) * 0.0 - 0.001 and (p - mid).dot(inward) < 12.0:
					bad_guard += 1
			if p.distance_to(mid) > 16.0:
				continue
			if it["kind"] == "light":
				lights += 1
			elif it["kind"] == "std" and it.has("gd"):
				std += 1
			elif it["kind"] == "fire" and it.has("gd"):
				fire += 1
		n_light += 1 if lights >= 2 else 0
		n_std += 1 if std >= 1 else 0
		n_fire += 1 if fire >= 1 else 0
	var ng: int = c.gaps.size()
	_check(bad_lane == 0, "%s: every lane straight through for 12 m (%d in it)" % [fk, bad_lane])
	_check(bad_guard == 0, "%s: the guard groups keep the lane's width plus 2 m (%d nearer)" % [fk, bad_guard])
	_check(n_light >= (ng + 1) / 2, "%s: lights at the openings (%d of %d have a pair)" % [fk, n_light, ng])
	# (2026-11-20, the camp's gates: the AI's missile troops stand on the fighting walk beside the gates and its foot just
	# inside them, so a crowded opening may have no room for its standard: at least one opening in three, was half.)
	_check(n_std >= ng / 2, "%s: a standard by the openings (%d of %d)" % [fk, n_std, ng])
	_check(n_fire >= (ng + 1) / 2, "%s: a guard fire at the openings (%d of %d)" % [fk, n_fire, ng])


## The layout's piece count when the gate dressing is left out (`fill` false), the budget's reference.
func _count_nofill(lv: int) -> int:
	var v = battle.view3d
	var c := Camp3D.new()
	v.add_child(c)
	c.fill = false
	# (setup reads the flag itself: lay it again by hand with the dressing off)
	c.view = v
	c.low = lv == 1
	c._collect()
	c._pick_theme("")
	c._geometry()
	c._rng.seed = (int(c.sim.seed_value) * 2654435761 + 0x5CA3F) & 0x7FFFFFFF
	c._layout()
	var n: int = c.items.size()
	c.free()
	return n


func _run() -> void:
	await _f(3)
	if not Camp3D.models_ok():
		print("FAIL the camp models did not load")
		quit(1)
		return
	var layouts := {}
	for fk in THEMES:
		await _open(fk)
		var c = battle.view3d.camp
		_check(c != null, "%s: a fortified battle builds a camp" % fk)
		if c == null:
			continue
		_check(c.theme_key == THEMES[fk], "%s: theme %s (wanted %s)" % [fk, c.theme_key, THEMES[fk]])
		var nw := 0
		var ng := 0
		var nt := 0
		for it in c.items:
			nw += 1 if it["kind"] == "work" else 0
			ng += 1 if it["kind"] == "gate" else 0
			nt += 1 if it["kind"] == "tent" else 0
		_check(nw >= c.secs.size() and c.counts.get("work_shown", 0) == nw, "%s: %d breastwork modules on %d sections" % [fk, nw, c.secs.size()])
		_check(ng == 2 * c.gaps.size() and c.gaps.size() >= 2, "%s: %d gate posts at %d openings" % [fk, ng, c.gaps.size()])
		_check(nt >= 6 and c.counts.has(c.theme["big"]) and c.counts.has(c.theme["std"]), "%s: %d tents, the big tent and the standard" % [fk, nt])
		var bad: Array = _violations(c)
		_check(bad.is_empty(), "%s: no piece in a box, a lane, on water or over another (%s)" % [fk, str(bad.slice(0, 3))])
		_check(battle.works.hide_ramparts, "%s: the flat layer gives up its bank" % fk)
		_ditch_checks(c, fk)
		_gate_checks(c, fk)
		layouts[fk] = _sig(c)
		print("  %s: %d pieces, %d draws" % [fk, c.items.size(), c.mmis.size()])
	# The same seed twice, another seed another.
	await _open("rome", 9)
	var s1: String = _sig(battle.view3d.camp)
	await _open("rome", 9)
	var s2: String = _sig(battle.view3d.camp)
	_check(s1 == s2 and s1 != "", "the same seed lays the same camp twice")
	var c0 = battle.view3d.camp
	var seed_was: int = battle.sim.seed_value
	battle.sim.seed_value = seed_was + 1
	var c1 := Camp3D.new()
	battle.view3d.add_child(c1)
	c1.setup(battle.view3d)
	battle.sim.seed_value = seed_was
	_check(_sig(c1) != s1 and c1.items.size() > 0, "another seed lays another camp")
	c1.queue_free()
	# Burnt sections.
	var shown0: int = c0.counts["work_shown"]
	var burnt := 0
	for q in battle.sim.n_eq:
		if battle.sim.q_kind[q] == BattleSim.EQ_RAMPART and burnt < 2:
			battle.sim.q_state[q] = BattleSim.Q_WRECKED
			burnt += 1
	c0.update()
	var wk0: MultiMesh = (c0.mmis[c0.theme["work"]] as MultiMeshInstance3D).multimesh
	var bm: MultiMesh = (c0.mmis["work_burnt"] as MultiMeshInstance3D).multimesh
	_check(c0.counts["work_burnt"] > 0 and bm.visible_instance_count == c0.counts["work_burnt"] and wk0.visible_instance_count + bm.visible_instance_count == shown0,
		"a burnt section swaps its modules (%d -> %d breastwork + %d burnt)" % [shown0, wk0.visible_instance_count, bm.visible_instance_count])
	# Rain.
	_check(c0.fire_on and float(c0.mat.get_shader_parameter("fire")) > 0.5, "clear: the fires burn")
	await _open("rome", 9, -1, "rain")
	var cr = battle.view3d.camp
	_check(cr != null and not cr.fire_on and float(cr.mat.get_shader_parameter("fire")) < 0.5, "rain puts the fires out")
	await _open("rome", 9, -1, "overcast")
	_check(battle.view3d.camp.fire_on and float(battle.view3d.camp.mat.get_shader_parameter("glow")) > 0.3, "overcast: the fires burn and glow")
	# Low draws fewer.
	await _open("england", 9)
	var hi: int = battle.view3d.camp.items.size()
	var hi_draws: int = battle.view3d.camp.mmis.size()
	var cl := Camp3D.new()
	battle.view3d.add_child(cl)
	cl.setup(battle.view3d, "", 1)
	_check(cl.items.size() < hi and cl.mmis.size() < hi_draws and not cl.counts.has(cl.theme["fire"][0]), "Low draws fewer (%d pieces, %d kinds against %d, %d)" % [cl.items.size(), cl.mmis.size(), hi, hi_draws])
	cl.queue_free()
	# The budget: the dressing adds at most a quarter on High, a light pair and a standard an opening (about four) on Low.
	for th in ["rome", "england", "brethren", "itza"]:
		await _open(th, 9)
		var cb = battle.view3d.camp
		var nh: int = cb.items.size()
		var nb_hi := _count_nofill(0)
		_check(nh <= int(ceil(float(nb_hi) * 1.25)), "%s High: %d pieces against %d before (limit %d)" % [th, nh, nb_hi, int(ceil(float(nb_hi) * 1.25))])
		var cl2 := Camp3D.new()
		battle.view3d.add_child(cl2)
		cl2.setup(battle.view3d, "", 1)
		var nb_lo := _count_nofill(1)
		var lim: int = nb_lo + 4 * cl2.gaps.size()
		_check(cl2.items.size() <= lim and not cl2.counts.has(cl2.theme["fire"][0]), "%s Low: %d pieces against %d before (limit %d), no fires" % [th, cl2.items.size(), nb_lo, lim])
		cl2.queue_free()
	await _open("england", 9)
	# A tent men stand on drops flat.
	var ch = battle.view3d.camp
	var tent := -1
	for i in ch.items.size():
		if ch.items[i]["kind"] == "tent":
			tent = i
			break
	var tp: Vector2 = ch.items[tent]["p"]
	var sim = battle.sim
	var u := 0
	for k in sim.n_units:
		if sim.u_side[k] == 1 and sim.u_alive[k] > 20:
			u = k
	var minx: int = sim.u_minx[u]
	var maxx: int = sim.u_maxx[u]
	var miny: int = sim.u_miny[u]
	var maxy: int = sim.u_maxy[u]
	sim.u_minx[u] = int(tp.x * 1024.0) - 1024
	sim.u_maxx[u] = int(tp.x * 1024.0) + 1024
	sim.u_miny[u] = int(tp.y * 1024.0) - 1024
	sim.u_maxy[u] = int(tp.y * 1024.0) + 1024
	ch._occupancy()
	_check(ch.flat_count() >= 1, "a tent with men on it drops flat (%d flat)" % ch.flat_count())
	sim.u_minx[u] = minx
	sim.u_maxx[u] = maxx
	sim.u_miny[u] = miny
	sim.u_maxy[u] = maxy
	ch._occupancy()
	_check(ch.flat_count() == 0, "and comes back up when they leave")
	# A river crossing's camp.
	for rv in [0, 1]:
		await _open("rome", 13 + rv, rv)
		var cv = battle.view3d.camp
		_check(cv != null and _violations(cv).is_empty(), "river crossing %s: a camp builds, nothing on the water (%d pieces, %d openings)" % [["ford", "bridge"][rv], cv.items.size() if cv != null else 0, cv.gaps.size() if cv != null else 0])
	# No camp without a fortified side.
	battle.queue_free()
	await _f(2)
	battle = Battle.new()
	battle.scenario_id = "battle_2000"
	battle.seed_value = 7
	battle.dive = false
	root.add_child(battle)
	await _f(4)
	_check(battle.view3d != null and battle.view3d.camp == null and battle.works.hide_ramparts == false and battle.works.hide_ditch == false, "no camp without a fortified side, and the flat layer keeps its ditch bars")
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
