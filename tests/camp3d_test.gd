extends SceneTree
## The fortified camp's 3D dressing (game/camp3d.gd; docs/design/art_pipeline.md "The fortified camp"):
##   godot --headless --script res://tests/camp3d_test.gd
## For each of the seven themes (the defending army's faction) a fortified field battle builds a camp: breastwork modules along
## every rampart section, two gate posts at every opening, tents / fires / lights / gear and the big tent and the standard;
## nothing stands in an opening's lane, within BOX_PAD of a unit's start box, outside the rampart, on water or on a ditch, and no
## two pieces overlap; the same seed lays the same camp twice and another seed another; a burnt-down section swaps its modules for
## the burnt ones (and its gate posts go); rain puts the fires out; Low draws fewer; a river crossing's camp builds; a tent men
## stand on drops flat; the flat works layer keeps its ditch and gives up its bank. Exits 0 / 1.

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
			var a: Vector2 = g["mid"]
			var ab: Vector2 = c.centre - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			if p.distance_to(a + ab * t) < Camp3D.LANE_HALF + r - 0.001:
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
	_check(battle.view3d != null and battle.view3d.camp == null and battle.works.hide_ramparts == false, "no camp without a fortified side")
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
