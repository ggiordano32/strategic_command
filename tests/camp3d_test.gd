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

const TRI_BUDGET := 62000
const WORK_BUDGET_HIGH := 25000   # (2026-11-20) the whole breastwork's triangles, every theme, this battle (seed 9)
const WORK_BUDGET_LOW := 9000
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
		if it["kind"] == "work" or it["kind"] == "gate" or it["kind"] == "step":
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
		if a["kind"] == "work" or a["kind"] == "gate" or a["kind"] == "step":
			continue
		for j in range(i + 1, n):
			var b: Dictionary = c.items[j]
			if b["kind"] == "work" or b["kind"] == "gate" or b["kind"] == "step":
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
			if it["kind"] in ["work", "gate", "step"]:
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


## The gate leaves (2026-11-20): two in every opening, hinged at the posts and meeting in the middle of the sim's opening, a lintel over it;
## their swing follows the sim's gate state (shut, open for its own side, broken, burning, burnt out).
func _leaf_xf(c, g_i: int, k: int) -> Transform3D:
	return (c.gates[g_i]["tf"] as Dictionary)["leaf%d" % k]


## True when the gate's part `key` ("leaf0", "burnt1", "wreck", "flames", "top") is drawn (a hidden one is a point-sized instance).
func _shown(c, i: int, key: String) -> bool:
	return ((c.gates[i]["tf"] as Dictionary)[key] as Transform3D).basis.x.length() > 0.05


func _gate_parts_checks(c, fk: String) -> void:
	var sim = battle.sim
	_check(c.gates.size() == c.gaps.size() and c.gates.size() >= 2, "%s: a gate in every opening (%d gates, %d openings)" % [fk, c.gates.size(), c.gaps.size()])
	var bad := 0
	var sw_bad := 0
	for i in c.gates.size():
		var gt: Dictionary = c.gates[i]
		var g: int = gt["g"]
		var gc := Vector2(sim.g_x[g], sim.g_y[g]) / 1024.0
		var f := Vector2.from_angle(float(sim.g_dir[g]) * TAU / 1024.0)
		var a := Vector2(-f.y, f.x)
		var hw := float(sim.g_hw[g])
		sim.g_state[g] = BattleSim.GATE_CLOSED
		sim.g_burn[g] = 0
		c.gates_settle()
		var reach := 0.0
		for k in 2:
			var xf := _leaf_xf(c, i, k)
			var o := Vector2(xf.origin.x, xf.origin.z)
			var tip := o + Vector2(xf.basis.x.x, xf.basis.x.z) * 5.0
			# the hinge stands at a post (the sim's half width, give or take the post), the tip meets the middle, both on the gate's line
			var lat_h := (o - gc).dot(a)
			var lat_t := (tip - gc).dot(a)
			var dep_h := (o - gc).dot(f)
			var dep_t := (tip - gc).dot(f)
			if absf(absf(lat_h) - hw) > 0.8 or absf(lat_t) > 0.12 or absf(dep_h) > 0.05 or absf(dep_t) > 0.05 or (lat_h > 0.0) == (k == 0):
				bad += 1
			reach = maxf(reach, absf(lat_h))
		# open for its own side: both leaves swung about 86 degrees inward, standing along the lane's edges, clear of the opening
		sim.g_state[g] = BattleSim.GATE_OPEN
		c.gates_settle()
		for k in 2:
			var xf := _leaf_xf(c, i, k)
			var o := Vector2(xf.origin.x, xf.origin.z)
			var tip := o + Vector2(xf.basis.x.x, xf.basis.x.z) * 5.0
			var inward := (tip - o).normalized().dot(-f)
			var lat_t := absf((tip - gc).dot(a))
			if inward < 0.98 or lat_t < hw - 1.0:
				sw_bad += 1
		# back to shut
		sim.g_state[g] = BattleSim.GATE_CLOSED
		c.gates_settle()
		var x0 := _leaf_xf(c, i, 0)
		if absf(Vector2(x0.basis.x.x, x0.basis.x.z).normalized().dot(a)) < 0.99:
			sw_bad += 1
	_check(bad == 0, "%s: every gate's two leaves hinge at the posts and meet in the sim's opening (%d off)" % [fk, bad])
	_check(sw_bad == 0, "%s: a leaf swings inward when its gate opens and closes again (%d off)" % [fk, sw_bad])
	# the lintel stands over every opening
	var tk := str(c.theme.get("top", ""))
	_check(tk != "" and c.counts.get(tk, 0) == c.gates.size(), "%s: a lintel over every gate (%s x %d)" % [fk, tk, c.counts.get(tk, 0)])


## Broken, burning and burnt out: one leaf flat and one askew with the wreck; flames while it burns; after the fire no standing leaf.
func _gate_states_checks(c, fk: String) -> void:
	var sim = battle.sim
	var i := 0
	var g: int = c.gates[i]["g"]
	sim.g_state[g] = BattleSim.GATE_CLOSED
	sim.g_burn[g] = 0
	c.gates[i]["burnt"] = false
	c.gates_settle()
	_check(not _shown(c, i, "wreck") and not _shown(c, i, "flames") and _shown(c, i, "leaf0") and _shown(c, i, "leaf1"), "%s: a shut gate shows two leaves, no wreck, no flames" % fk)
	sim.g_burn[g] = 300
	c.gates_settle()
	_check(_shown(c, i, "flames") and _shown(c, i, "leaf0") and not _shown(c, i, "wreck"), "%s: a burning gate shows flames across it, its leaves still standing" % fk)
	sim.g_burn[g] = 0
	sim.g_state[g] = BattleSim.GATE_BROKEN
	c.gates[i]["burnt"] = false
	c.gates_settle()
	var fallen := _leaf_xf(c, i, 0)
	var hung := _leaf_xf(c, i, 1)
	var f := Vector2.from_angle(float(sim.g_dir[g]) * TAU / 1024.0)
	var flat: bool = absf(fallen.basis.y.y) < 0.01 and fallen.basis.z.y > 1.0 and Vector2(fallen.basis.y.x, fallen.basis.y.z).normalized().dot(-f) > 0.99
	var askew: bool = hung.basis.y.y < c.CAMP_SCALE * 0.95 and hung.basis.y.y > 0.5
	_check(_shown(c, i, "wreck") and flat and askew and not _shown(c, i, "flames"), "%s: a broken gate: one leaf lies flat inward, one hangs askew, the wreck between the posts" % fk)
	# burnt out: the flames went out, the gate is broken: no standing leaf, the charred one and the wreck
	sim.g_state[g] = BattleSim.GATE_CLOSED
	sim.g_burn[g] = 5
	c.gates_settle()
	sim.g_burn[g] = 0
	sim.g_state[g] = BattleSim.GATE_BROKEN
	c.gates_settle()
	_check(not _shown(c, i, "leaf0") and not _shown(c, i, "leaf1") and _shown(c, i, "burnt0") and not _shown(c, i, "burnt1") and _shown(c, i, "wreck") and not _shown(c, i, "flames"),
		"%s: a gate burnt out leaves no leaf standing, only the wreck and a charred leaf" % fk)
	sim.g_state[g] = BattleSim.GATE_CLOSED
	sim.g_burn[g] = 0
	c.gates[i]["burnt"] = false
	c.gates_settle()


## The worn ground: a mesh inside the trace (every vertex that carries earth is inside the sim's trace and on dry ground).
func _worn_checks(c, fk: String) -> void:
	var w = c.worn
	_check(w != null and w.tris > 0 and w.mi != null, "%s: a worn-ground layer (%d triangles)" % [fk, w.tris if w != null else 0])
	if w == null or w.mi == null:
		return
	var arr: Array = w.mi.mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var out := 0
	var marks := 0
	var sim = battle.sim
	for k in vs.size():
		if cs[k].a > 0.05:
			marks += 1
			if not sim.camp_in(int(vs[k].x * 1024.0), int(vs[k].z * 1024.0)):
				out += 1
	_check(marks > 20 and out == 0, "%s: the worn earth lies inside the trace (%d marked vertices, %d outside)" % [fk, marks, out])


## The camp's triangles on show: each piece's triangles times its visible instances (`skip_work` leaves the breastwork's out).
func _tris(c, skip_work: bool) -> int:
	var n := 0
	for k in c.mmis:
		if skip_work and k.begins_with("work_"):
			continue
		var mm: MultiMesh = (c.mmis[k] as MultiMeshInstance3D).multimesh
		var cnt: int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		n += int((Camp3D._info[k] as Array)[1]) * cnt
	n += c.worn.tris if c.worn != null else 0
	n += c.ditch.tris if c.ditch != null else 0
	return n


## The breastwork's triangles on show: the work and burnt pieces' triangles times their visible instances.
func _work_tris(c) -> int:
	var n := 0
	for k in c.mmis:
		if k.begins_with("work_"):
			var mm: MultiMesh = (c.mmis[k] as MultiMeshInstance3D).multimesh
			var cnt: int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			n += int((Camp3D._info[k] as Array)[1]) * cnt
	return n


## The tents and the layout's counts as the camp was laid before the lived-in pass (`field` false: the old rows, the gate dressing kept).
func _nofill_counts(lv: int) -> Dictionary:
	var v = battle.view3d
	var c := Camp3D.new()
	v.add_child(c)
	c.field = false
	c.view = v
	c.low = lv == 1
	c._collect()
	c._pick_theme("")
	c._geometry()
	c._rng.seed = (int(c.sim.seed_value) * 2654435761 + 0x5CA3F) & 0x7FFFFFFF
	c._layout()
	var out := {"all": c.items.size(), "tent": 0}
	for it in c.items:
		if it["kind"] == "tent":
			out["tent"] += 1
	c.free()
	return out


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
		_gate_parts_checks(c, fk)
		_worn_checks(c, fk)
		var wl := Camp3D.new()
		battle.view3d.add_child(wl)
		wl.setup(battle.view3d, str(THEMES[fk]), 1)
		var w_hi := _work_tris(c)
		var w_lo := _work_tris(wl)
		_check(w_hi <= WORK_BUDGET_HIGH, "%s High: the breastwork is %d triangles (limit %d)" % [fk, w_hi, WORK_BUDGET_HIGH])
		_check(w_lo <= WORK_BUDGET_LOW, "%s Low: the breastwork is %d triangles (limit %d)" % [fk, w_lo, WORK_BUDGET_LOW])
		_check(wl.work_piece().ends_with("_lo") and wl.mmis.has(wl.work_piece()) and not wl.mmis.has(str(c.theme["work"])) and not c.work_piece().ends_with("_lo")
			and Camp3D._info[wl.work_piece()][1] < Camp3D._info[c.work_piece()][1], "%s: Low draws the lighter breastwork piece (%s)" % [fk, wl.work_piece()])
		wl.queue_free()
		var old_t: int = int(_nofill_counts(0)["tent"])
		_check(nt >= int(ceil(float(old_t) * 1.5)), "%s: the tent count rose (%d against %d before this pass)" % [fk, nt, old_t])
		if fk in ["rome", "england", "gauls"]:
			_gate_states_checks(c, fk)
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
	# The budget (2026-11-20, the lived-in pass: the old quarter-more limit no longer holds, the tents alone are two to three times): the camp's
	# triangles bar the breastwork (the sim's section count sets that) stay within TRI_BUDGET on High; Low keeps the gates (leaves,
	# lintels), the worn ground and every other tent, and has no fires, no step gear.
	for th in ["rome", "england", "brethren", "itza"]:
		await _open(th, 9)
		var cb = battle.view3d.camp
		var t_hi := _tris(cb, true)
		_check(t_hi <= TRI_BUDGET, "%s High: %d triangles without the breastwork (limit %d), %d with it, %d draws" % [th, t_hi, TRI_BUDGET, _tris(cb, false), cb.mmis.size()])
		var cl2 := Camp3D.new()
		battle.view3d.add_child(cl2)
		cl2.setup(battle.view3d, "", 1)
		var t_lo := _tris(cl2, true)
		_check(t_lo < t_hi and cl2.items.size() < cb.items.size() and not cl2.counts.has(cl2.theme["fire"][0]) and not cl2.counts.has(str(cl2.theme["ladder"]))
			and cl2.counts.get(str(cl2.theme["leaf"]), 0) == 2 * cl2.gaps.size() and cl2.worn != null and cl2.worn.tris > 0,
			"%s Low: %d triangles against %d, no fires, no step gear, the gates' leaves and the worn ground kept" % [th, t_lo, t_hi])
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
