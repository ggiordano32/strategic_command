extends SceneTree
## The siege equipment as models in the 3D battle view (game/siege3d.gd; docs/design/art_pipeline.md "Siege equipment as models (as
## built, 2026-11-15)"). A window (the 3D view needs one):
##   godot --path . --script res://tests/siege3d_test.gd
## A siege battle (ladders, poles, ram, tower, mantlets and an ammunition wagon and its team) with the pieces put by hand before a wall
## (as tests/oblique_siege_shot.gd does; the sim is never stepped), in every state:
## 1. the instance counts per model key match the pieces (a 9 m mantlet line is 5 lengths, a 6 m one 3; a planted ladder set is EQ_LANES
##    ladders, planted poles POLE_SET; the tower is a base, its storeys, a top and a bridge; the wagon one wagon and its living horses);
## 2. a state change (ground, carried, planted, wrecked) changes the counts on the next update, a carried set rides above the ground;
## 3. the boxes' mesh is empty while the models draw; the sim's hash does not move;
## 4. the fallback (Siege3D.force_off) draws the boxes and no model;
## 5. the cost of a rewrite with a full siege (6 ladder sets, 4 mantlets of 20 m, a ram, a tower, a wagon), printed.
## Prints RESULT: PASS / FAIL; exits 0 / 1.

const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Siege3D := preload("res://game/siege3d.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UT := preload("res://sim/unit_types.gd")
const UiScale := preload("res://game/ui_scale.gd")
const M := 1024

var ok := true
var battle: Battle
var _t := Vector2.RIGHT
var _o := Vector2.DOWN
var _m := Vector2.ZERO
var sg := -1
var ladders: Array = []
var poles := -1
var ram := -1
var tower := -1
var wagon := -1
var mants: Array = []


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":   # (the one way every window-only test says so: tools/run_tests.sh counts it as skipped)
		print("SKIP: needs a window")
		quit(0)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	UiScale.load_settings()
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


## A siege battle (the siege test's, with an ammunition wagon in the attackers' army) in the 3D view.
func _open(equip: Dictionary) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	var att: Array = Scenarios.SIEGE_ARMY.duplicate(true)
	att.append([UT.index_of("wagon2"), 8])
	var dfn: Array = []
	for k in 2 + 2 + 2 + 1:
		dfn.append([Scenarios.SIEGE_GARRISON[k % Scenarios.SIEGE_GARRISON.size()], 60])
	for e in [[UT.HEAVY, 100], [UT.SPEAR, 100], [UT.ARCHER, 80], [UT.CAVALRY, 40]]:
		dfn.append(e)
	var terr := {"kind": Terrain.K_FLAT, "seed": 3 * 7 + 3, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_DRY], "ground": MapGen.PAL_DRY}
	var city := {"seed": 3, "level": 2, "walls": 2, "bld": [1, 2, 4]}
	var r := Scenarios.settlement(city, terr, att, dfn, 1, [1], equip)
	battle = Battle.new()
	battle.custom_scenario = r["scenario"]
	battle.seed_value = 1
	root.add_child(battle)
	await _f(6)
	if not battle.paused:
		battle._toggle_pause()
	await _f(2)


func _south_stretch() -> int:
	var sim = battle.sim
	var best := -1
	var bl := 0
	for s in sim.ws_dir.size():
		var l := 1000 - absi(int(sim.ws_dir[s]) - 256)
		if l > bl:
			bl = l
			best = s
	return best


func _at(a: float, b: float) -> Vector2i:
	var v := _m + (_t * a + _o * b) * M
	return Vector2i(int(v.x), int(v.y))


func _foot(a: float) -> Vector2i:
	var w := _at(a, 0)
	var lf: Vector3i = BattleSim.ladder_foot(battle.sim, sg, w.x, w.y)
	return Vector2i(lf.x, lf.y)


func _put(q: int, st: int, p: Vector2i, face := 0) -> void:
	var sim = battle.sim
	sim.q_state[q] = st
	sim.q_unit[q] = -1
	sim.q_x[q] = p.x
	sim.q_y[q] = p.y
	sim.q_face[q] = face


func _find() -> void:
	var sim = battle.sim
	sg = _south_stretch()
	var mx: int = (sim.ws_x0[sg] + sim.ws_x1[sg]) / 2
	var my: int = (sim.ws_y0[sg] + sim.ws_y1[sg]) / 2
	_m = Vector2(mx, my)
	_t = Vector2(sim.ws_x1[sg] - sim.ws_x0[sg], sim.ws_y1[sg] - sim.ws_y0[sg]).normalized()
	_o = Vector2(cos(sim.ws_dir[sg] * TAU / 1024.0), sin(sim.ws_dir[sg] * TAU / 1024.0))
	ladders.clear()
	mants.clear()
	poles = -1
	ram = -1
	tower = -1
	wagon = -1
	for q in sim.n_eq:
		match sim.q_kind[q]:
			BattleSim.EQ_LADDERS: ladders.append(q)
			BattleSim.EQ_POLES: poles = q
			BattleSim.EQ_RAM: ram = q
			BattleSim.EQ_TOWER: tower = q
			BattleSim.EQ_MANTLET: mants.append(q)
			BattleSim.EQ_WAGON: wagon = q


## The view's update after the sim's arrays changed by hand.
func _update() -> void:
	var sv = battle.view3d.siege
	sv.invalidate()
	battle.view3d.refresh_kit()


func _n(key: String) -> int:
	return int(battle.view3d.siege.counts[key])


## What the MultiMeshes hold equals what the counts say (and the buffers are whole).
func _mm_sum() -> int:
	var n := 0
	var sv = battle.view3d.siege
	for id in sv.mmis:
		var mm: MultiMesh = (sv.mmis[id] as MultiMeshInstance3D).multimesh
		n += mm.instance_count
		if mm.instance_count > 0 and mm.buffer.size() != mm.instance_count * 12:
			return -1
	return n


func _ground_all() -> void:
	var far := _at(0, 40)
	var i := 0
	for q in ladders + mants + [poles, ram, tower, wagon]:
		if q >= 0 and q != wagon:
			_put(q, BattleSim.Q_GROUND, Vector2i(far.x + i * 6 * M, far.y), 100 * i)
			i += 1


func _run() -> void:
	await _f(3)
	if not Siege3D.enabled():
		_check(false, "the siege models are in assets/battlekit_ob/camp3d.res (Siege3D.enabled)")
		print("RESULT: FAIL")
		quit(1)
		return
	await _open({"ladders": 2, "ram": 1, "towers": 1, "poles": 1, "mantlets": 2})
	var sim = battle.sim
	var v3 = battle.view3d
	_check(v3 != null and v3.siege != null and v3.siege.active, "the 3D view draws the siege pieces as models")
	_find()
	_check(ladders.size() == 2 and poles >= 0 and ram >= 0 and tower >= 0 and mants.size() == 2 and wagon >= 0,
		"the battle has every kind (%d pieces)" % sim.n_eq)
	# --- ground, the wagon driven by its unit
	_ground_all()
	sim.q_len[mants[0]] = 9 * M
	sim.q_len[mants[1]] = 6 * M
	var wu: int = sim.q_unit[wagon]
	var nh: int = UT.wagon_stat(sim.q_tier[wagon], "horses")
	sim.q_hn[wagon] = nh
	var upd0: int = v3.siege.updates
	_update()
	_check(v3.siege.updates > upd0, "a change of the pieces is picked up on the next update")
	_check(_n("siege_ladders") == 2 and _n("siege_poles") == 1 and _n("siege_ram") == 1, "ground: two ladder sets, a pole set, a ram")
	_check(_n("siege_mantlet") + _n("siege_mantlet_b") == 8, "ground: a 9 m and a 6 m mantlet line are 5 + 3 lengths (%d)" % (_n("siege_mantlet") + _n("siege_mantlet_b")))
	_check(_n("siege_tower_base") == 1 and _n("siege_tower_top") == 1 and _n("siege_tower_bridge") == 1 and _n("siege_tower_storey") >= 1,
		"ground: the tower is a base, %d storeys, a top and a bridge" % _n("siege_tower_storey"))
	_check(wu >= 0 and _n("siege_wagon") == 1 and _n("siege_horse") == nh, "the wagon with its %d living horses is a wagon and %d horses (%d)" % [nh, nh, _n("siege_horse")])
	_check(_mm_sum() == v3.siege.total(), "the MultiMeshes hold what the counts say (%d)" % v3.siege.total())
	_check(v3.gear_mi.mesh == null, "the boxes' mesh is empty while the models draw")
	sim.q_hn[wagon] = nh - 1
	_update()
	_check(_n("siege_horse") == nh - 1, "a horse killed: %d drawn" % (nh - 1))
	sim.q_hn[wagon] = 0
	_update()
	_check(_n("siege_horse") == 0 and _n("siege_wagon") == 1, "no living horse: none drawn, the wagon stays")
	# --- planted
	_put(ladders[0], BattleSim.Q_PLANTED, _foot(-12))
	sim.q_seg[ladders[0]] = sg
	_put(poles, BattleSim.Q_PLANTED, _foot(0))
	sim.q_seg[poles] = sg
	_put(tower, BattleSim.Q_PLANTED, _foot(13))
	sim.q_seg[tower] = sg
	_update()
	_check(_n("siege_ladder") + _n("siege_ladder_long") == BattleSim.EQ_LANES[BattleSim.EQ_LADDERS] and _n("siege_ladders") == 1,
		"planted: a ladder set is %d ladders, the other lies" % BattleSim.EQ_LANES[BattleSim.EQ_LADDERS])
	_check(_n("siege_pole") + _n("siege_pole_long") == BattleSim.EQ_LANES[BattleSim.EQ_POLES] and _n("siege_poles") == 0,
		"planted: a pole set is %d poles, none lies" % BattleSim.EQ_LANES[BattleSim.EQ_POLES])
	_check(_n("siege_tower_base") == 1 and _n("siege_tower_bridge") == 1, "planted: the tower stands")
	# the planted ladders' tops reach the walk (+ 0.9 m)
	var walk: float = maxf(float(sim.wall_h) / 1024.0, 5.0)
	var hi := 0.0
	var mi: MultiMeshInstance3D = v3.siege.mmis["siege_ladder_long"] if _n("siege_ladder_long") > 0 else v3.siege.mmis["siege_ladder"]
	for i in mi.multimesh.instance_count:
		var xf := mi.multimesh.get_instance_transform(i)
		hi = maxf(hi, xf.origin.y + xf.basis.x.y * 4.5)
	_check(absf(hi - (walk + 0.9)) < 0.6, "planted: a ladder's top is at the walk + 0.9 m (%.2f vs %.2f)" % [hi, walk + 0.9])
	# --- carried
	_put(ladders[0], BattleSim.Q_CARRIED, _at(-6, 14))
	sim.q_unit[ladders[0]] = 0
	_put(ram, BattleSim.Q_CARRIED, _at(0, 14))
	sim.q_unit[ram] = 0
	_put(mants[0], BattleSim.Q_CARRIED, _at(6, 14))
	sim.q_unit[mants[0]] = 0
	_put(tower, BattleSim.Q_CARRIED, _at(12, 16))
	sim.q_unit[tower] = 0
	sim.q_seg[poles] = sg
	_put(poles, BattleSim.Q_GROUND, _at(-12, 20))
	_update()
	_check(_n("siege_ladders") == 2 and _n("siege_ladder") + _n("siege_ladder_long") == 0 and _n("siege_pole") + _n("siege_pole_long") == 0,
		"carried: both sets are bundles again, nothing planted")
	var mil: MultiMeshInstance3D = v3.siege.mmis["siege_ladders"]
	var gy: float = BoardView.ground_m(Vector2(_at(-6, 14)) / M * v3.ppm)
	var up := 0.0
	for i in mil.multimesh.instance_count:
		up = maxf(up, mil.multimesh.get_instance_transform(i).origin.y - gy)
	_check(up > 1.3, "carried: the set rides on the shoulders (%.2f m up)" % up)
	_check(_n("siege_tower_base") == 1 and _n("siege_ram") == 1, "carried: the tower and the ram are drawn")
	# --- wrecked
	for q in ladders + [poles, ram, tower, wagon] + mants:
		sim.q_state[q] = BattleSim.Q_WRECKED
		sim.q_unit[q] = -1
	_update()
	_check(_n("siege_ladders_wreck") == 2 and _n("siege_poles_wreck") == 1 and _n("siege_ram_wreck") == 1 and _n("siege_tower_wreck") == 1
		and _n("siege_wagon_wreck") == 1, "wrecked: every piece is its wreck model")
	_check(_n("siege_mantlet_wreck") == 8 and _n("siege_mantlet") + _n("siege_mantlet_b") == 0, "wrecked: the mantlet lines are wreck lengths (%d)" % _n("siege_mantlet_wreck"))
	_check(_n("siege_ladders") + _n("siege_poles") + _n("siege_ram") + _n("siege_tower_base") + _n("siege_tower_top") + _n("siege_wagon") + _n("siege_horse") == 0,
		"wrecked: no whole piece is left")
	# --- the tower's pennon takes its side's colour (one MultiMesh a side)
	var top0 := v3.siege.mmis["siege_tower_top#0"] as MultiMeshInstance3D
	var top1 := v3.siege.mmis["siege_tower_top#1"] as MultiMeshInstance3D
	_check(top0.material_override != top1.material_override, "the tower's top has a material for each side")
	# --- the cost: a full siege
	await _open({"ladders": 6, "ram": 1, "towers": 1, "poles": 0, "mantlets": 4})
	sim = battle.sim
	v3 = battle.view3d
	_find()
	var far := _at(0, 30)
	for q in ladders + [ram, tower]:
		_put(q, BattleSim.Q_CARRIED, Vector2i(far.x + q * 3 * M, far.y))
		sim.q_unit[q] = 0
	for i in mants.size():
		sim.q_len[mants[i]] = 20 * M
		_put(mants[i], BattleSim.Q_GROUND, _at(-20 + 10 * i, 20), 0)
	var reps := 200
	var t0 := Time.get_ticks_usec()
	for i in reps:
		sim.q_x[ram] += 50   # (a carried piece moves every tick)
		v3.siege.update(true)
	var h1: int = sim.state_hash()
	v3.siege.update(true)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / reps
	print("siege3d: %.3f ms a rewrite, %d instances (%d ladder sets, %d mantlets of 20 m, a ram, a tower, a wagon)" % [ms, v3.siege.total(), ladders.size(), mants.size()])
	_check(ms < 3.0, "a rewrite of a full siege costs %.3f ms (under 3)" % ms)
	_check(_n("siege_mantlet") + _n("siege_mantlet_b") == 40 and _n("siege_ladders") == 6 and _n("siege_wagon") == 1,
		"the full siege: 40 mantlet lengths, 6 ladder sets, a wagon")
	_check(sim.state_hash() == h1 and v3.siege.updates > reps, "the view wrote nothing to the sim (its hash is the same)")
	# --- the fallback
	Siege3D.force_off = true
	await _open({"ladders": 2, "ram": 1, "towers": 1, "poles": 1, "mantlets": 2})
	v3 = battle.view3d
	_check(v3.siege == null, "fallback: no siege node when the models are off")
	var nodes := 0
	for c in v3.get_children():
		if str(c.name).begins_with("siege3d_"):
			nodes += 1
	_check(nodes == 0, "fallback: no model MultiMesh in the view")
	_check(v3.gear_mi.mesh != null and v3.gear_mi.mesh.get_surface_count() > 0, "fallback: the boxes are drawn")
	Siege3D.force_off = false
	BoardView.force = ""
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
