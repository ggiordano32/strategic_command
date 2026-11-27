extends SceneTree
## The Rome pack's wall towers and gate fronts as models (game/walls3d.gd, game/battlekit.gd wall_marks, game/town3d.gd walls_on;
## docs/design/art_pipeline.md "Wall towers and gate fronts"). Windowed:
##   godot --path . --script res://tests/walls3d_test.gd [-- --quality=high]      (RESULT: PASS / FAIL)
## Per town (latium walls 3 and walls 1, attica, zeugitana, arverni, an Arverni and a Latin palisade): one model per tower (the key by the
## town's culture and the tower's shape), one per unbroken gate (gt_pal on a palisade), the scale rule (towers r / 7 in x and z, 1.0 in y;
## gates hw / 4 in x, walk / 7 in y), the platform at the sim's walk height (the sim's elev_at over a tower cell), no old tower row or
## kit mesh for a modelled tower, a fallen tower and a broken gate hidden, a breach beside a tower leaves it; the switch
## (Town3D.force_walls_off) brings the old rows and meshes back; Graphics Low draws no model (when the session can be put on Low);
## a West fort draws none.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CityDraw := preload("res://game/city_draw.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const Quality := preload("res://game/quality.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Town3D := preload("res://game/town3d.gd")
const UT := preload("res://sim/unit_types.gd")
const UiScale := preload("res://game/ui_scale.gd")

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _scn(pack: String, key: String, level: int, walls: int) -> Dictionary:
	CData.use_pack(pack)
	var st := CState.new_campaign("w3d", 5, [], {}, [], pack)
	var r := CData.region_index(key)
	st["regions"][r]["level"] = level
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, walls])
	var city: Dictionary = load("res://campaign/cbattle.gd").city_dict(st, r)
	var rd: Dictionary = CData.REGIONS[r]
	var terr := {"kind": int(rd["terrain"]), "seed": 7, "forest": int(rd["forest"]) / 2, "ground": int(rd["ground"])}
	var att: Array = []
	var dfn: Array = []
	if pack == "west":
		for e in Scenarios.WEST_ATT:
			att.append([UT.index_of(str(e[0])), int(e[1]) / 4])
		dfn = att.duplicate(true)
	else:
		for ty in Scenarios.SIEGE_GARRISON:
			dfn.append([ty, 20])
		for e in Scenarios.SIEGE_ARMY:
			att.append([int(e[0]), 20])
	return Scenarios.settlement(city, terr, att, dfn, 1, [0, 1], {})["scenario"]


func _open(pack: String, key: String, level: int, walls: int) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	battle = Battle.new()
	battle.custom_scenario = _scn(pack, key, level, walls)
	battle.seed_value = 7
	battle.dive = false
	root.add_child(battle)
	await _f(4)


func _kit():
	return battle.city.kit


func _walls():
	return battle.view3d.walls


func _n(key: String) -> int:
	var w = _walls()
	return int(w.counts[key]) if w != null else 0


func _kit_mesh_count(prefix: String) -> int:
	var n := 0
	for km in battle.view3d.kit_meshes:
		for nm in km["mmis"]:
			if str(nm) == prefix:
				n += (km["mmis"][nm] as MultiMeshInstance3D).multimesh.instance_count
	return n


func _tower_keys(kit) -> Array:
	var out := []
	for tw in kit._wm_towers:
		out.append(str(tw[4]))
	return out


## One town's checks. `kind`: "stone" (towers and gates), "pal" (a palisade: gt_pal, the timber towers stay).
func _town(label: String, pack: String, key: String, level: int, wl: int, cul: int, kind: String) -> void:
	await _open(pack, key, level, wl)
	var kit = _kit()
	var lay: Dictionary = kit.lay
	var sim = battle.sim
	var ngate: int = (lay["gates"] as Array).size()
	var ntw: int = (lay["towers"] as Array).size()
	print("-- ", label, ": culture ", kit.culture, ", ", ntw, " towers, ", ngate, " gates, walk ", kit._rings[0][2] if not kit._rings.is_empty() else "-")
	_check(_walls() != null, label + ": the wall models are up")
	if _walls() == null:
		return
	var hm := float(kit._rings[0][2])
	_check(is_equal_approx(hm, float(sim.wall_h) / float(BattleSim.M)), label + ": the kit's walk is the sim's wall_h (%.2f)" % hm)
	# gates
	var gkey: String = "gt_pal" if kind == "pal" else str(["gt_ro", "gt_gr", "gt_pu", "gt_ce"][cul])
	var gn := 0
	for k in Town3D.WALL_KEYS:
		if str(k).begins_with("gt_"):
			gn += _n(k)
	_check(_n(gkey) == ngate and gn == ngate, label + ": one %s per gate (%d of %d, %d gate fronts in all)" % [gkey, _n(gkey), ngate, gn])
	var gmm: MultiMesh = (_walls().mmis[gkey] as MultiMeshInstance3D).multimesh
	var gbad := 0
	var gates: Array = lay["gates"]
	for j in gmm.instance_count:
		var b: Basis = gmm.get_instance_transform(j).basis
		var hw := 4.0
		for gd in gates:
			hw = minf(hw, float(int(gd.get("hw", 4))))
		if absf(b.y.length() - hm / 7.0) > 0.001 or b.z.length() < 0.999 or b.z.length() > 1.001 or b.x.length() < hw / 4.0 - 0.001 or b.x.length() > 1.001:
			gbad += 1
	_check(gbad == 0, label + ": every gate front is scaled hw / 4 in x, walk / 7 in y, 1 in z (%d bad)" % gbad)
	# towers
	if kind == "pal":
		var tn := 0
		for k in ["tw_sq_ro", "tw_sq_pu", "tw_rd_gr", "tw_rd_ce"]:
			tn += _n(k)
		_check(tn == 0, label + ": a palisade draws no stone tower model (%d)" % tn)
		_check(_kit_mesh_count("tower_timber") == ntw, label + ": the timber towers stay (%d of %d)" % [_kit_mesh_count("tower_timber"), ntw])
		return
	var sq_key := "tw_sq_pu" if cul == 2 else "tw_sq_ro"
	var rd_key := "tw_rd_ce" if cul == 3 else "tw_rd_gr"
	var want := {}
	for tw in lay["towers"]:
		var kk := sq_key if (tw.size() > 3 and int(tw[3]) != 0) else rd_key
		want[kk] = int(want.get(kk, 0)) + 1
	var ok_keys := true
	for k in ["tw_sq_ro", "tw_sq_pu", "tw_rd_gr", "tw_rd_ce"]:
		if _n(k) != int(want.get(k, 0)):
			ok_keys = false
	_check(ok_keys and ntw > 0, label + ": one tower model per tower with the culture's key (%s, got sq %d/%d rd %d/%d)" % [str(want), _n(sq_key), int(want.get(sq_key, 0)), _n(rd_key), int(want.get(rd_key, 0))])
	var sc_bad := 0
	var floor_bad := 0
	var worst := 0.0
	for k in ["tw_sq_ro", "tw_sq_pu", "tw_rd_gr", "tw_rd_ce"]:
		var mm: MultiMesh = (_walls().mmis[k] as MultiMeshInstance3D).multimesh
		for j in mm.instance_count:
			var xf := mm.get_instance_transform(j)
			var sx := xf.basis.x.length()
			var sz := xf.basis.z.length()
			if absf(xf.basis.y.length() - 1.0) > 0.0001 or absf(sx - sz) > 0.0001 or sx < 5.0 / 7.0 - 0.001 or sx > 9.0 / 7.0 + 0.001:
				sc_bad += 1
			# the platform: the model's floor is at y -0.01; the tower's cell in the sim
			var ox := xf.origin.x
			var oz := xf.origin.z
			var gx := int(ox * 1024.0)
			var gz := int(oz * 1024.0)
			var walk := float(sim.elev_at(gx, gz) - sim.gh_at(gx, gz)) / 1024.0
			var flr := xf.origin.y - BoardView.ground_m(Vector2(ox, oz) * battle.view3d.ppm) - 0.01 * xf.basis.y.length()
			worst = maxf(worst, absf((flr + 0.01) - walk))
			if absf((flr + 0.01) - walk) > 0.005:
				floor_bad += 1
	_check(sc_bad == 0, label + ": every tower is scaled r / 7 in x and z, 1.0 in y (%d bad)" % sc_bad)
	_check(floor_bad == 0, label + ": every platform stands at the sim's walk over its cell (%d bad, worst %.4f m)" % [floor_bad, worst])
	# no old tower rows
	_check(kit.wm_inst.size() == ntw, label + ": every tower is a model instance in the kit (%d of %d)" % [kit.wm_inst.size(), ntw])
	var old_rd := _kit_mesh_count("tower_round")
	_check(old_rd == 0, label + ": no old round tower mesh (%d)" % old_rd)


## The ground canvas is redrawn at most once in 2 s (view3d._ground_canvas_refresh, the time passed in): all in one frame so the
## live clock does not interleave.
func _canvas_throttle() -> void:
	await _open("rome", "latium", 2, 3)
	var v = battle.view3d
	var sim = battle.sim
	_check(v != null and v._gc_vp != null, "the ground canvas stands in a walled battle")
	if v == null or v._gc_vp == null:
		return
	var t: int = Time.get_ticks_msec() + 100000
	var n0: int = v.gc_redraws
	v._ground_canvas_refresh(t)   # (settle: whatever the opening frames left)
	var base: int = v.gc_redraws
	sim.rub_n += 1
	v._ground_canvas_refresh(t + 3000)
	_check(v.gc_redraws == base + 1, "the first change after a quiet time redraws at once (%d)" % (v.gc_redraws - base))
	for i in 8:
		sim.rub_n += 1
		v._ground_canvas_refresh(t + 3000 + 100 * (i + 1))
	_check(v.gc_redraws == base + 1, "eight more changes within a second draw nothing (%d)" % (v.gc_redraws - base))
	v._ground_canvas_refresh(t + 3000 + 1999)
	_check(v.gc_redraws == base + 1, "... still held at 1999 ms")
	v._ground_canvas_refresh(t + 3000 + 2000)
	_check(v.gc_redraws == base + 2, "... one redraw at 2 s (%d)" % (v.gc_redraws - base))
	_check(v._gc_node.cells == CityDraw.rubble_cells(sim), "the canvas holds the last state")
	v._ground_canvas_refresh(t + 5500)
	_check(v.gc_redraws == base + 2, "no change, no redraw")
	sim.rub_n += 1
	v._ground_canvas_refresh(t + 5600)
	_check(v.gc_redraws == base + 2, "a change 600 ms after a redraw is held ...")
	v._ground_canvas_refresh(t + 6999)
	_check(v.gc_redraws == base + 2, "... still at 1999 ms after it")
	v._ground_canvas_refresh(t + 7000)
	_check(v.gc_redraws == base + 3 and v._gc_node.cells == CityDraw.rubble_cells(sim), "... and shown at 2 s")
	print("canvas redraws since opening: ", v.gc_redraws - n0)


func _run() -> void:
	var size := Vector2i(1280, 720)
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	_check(Town3D.ok(), "the town models load")
	print("quality low: ", Quality.is_low(), " walls_on: ", Town3D.walls_on())
	await _canvas_throttle()
	if Quality.is_low():
		await _open("rome", "latium", 2, 3)
		_check(_walls() == null and (_kit().wm_inst as Dictionary).is_empty(), "Graphics Low: no wall model, the old rows")
		print("RESULT: ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	_check(Town3D.walls_on(), "the pack has the nine wall pieces")
	await _town("latium walls 3", "rome", "latium", 2, 3, 0, "stone")
	var rows_on := int(_kit()._ob_nwall)
	await _town("latium walls 1", "rome", "latium", 2, 1, 0, "stone")
	await _town("attica walls 3", "rome", "attica", 2, 3, 1, "stone")
	await _town("zeugitana walls 3", "rome", "zeugitana", 2, 3, 2, "stone")
	await _town("arverni walls 3", "rome", "arverni", 2, 3, 3, "stone")
	await _town("arverni palisade", "rome", "arverni", 0, 2, 3, "pal")
	await _town("latium palisade", "rome", "latium", 0, 2, 0, "pal")
	# a fallen tower, a breach beside it, a broken gate (latium walls 3)
	await _open("rome", "latium", 2, 3)
	var kit = _kit()
	var sim = battle.sim
	var t0 := _n("tw_sq_ro")
	var g0 := _n("gt_ro")
	var t_idx := -1
	var other := -1
	for w in kit._wm_towers:
		if int(w[5]) >= 0:
			if t_idx < 0:
				t_idx = int(w[5])
			elif other < 0:
				other = int(w[5])
	_check(t_idx >= 0 and t0 > 1, "the sim has the towers (%d) to drop one" % t0)
	sim._tower_down(t_idx, 0)
	kit.refresh()
	battle.view3d.refresh_kit()
	_check(_n("tw_sq_ro") == t0 - 1, "a fallen tower draws no model (%d of %d)" % [_n("tw_sq_ro"), t0 - 1])
	_check(_n("gt_ro") == g0, "... and the gates stay (%d)" % _n("gt_ro"))
	_check(sim.rub_n > 0, "... its rubble is the sim's")
	sim.g_state[0] = BattleSim.GATE_BROKEN
	kit.refresh()
	battle.view3d.refresh_kit()
	_check(_n("gt_ro") == g0 - 1, "a broken gate draws no front (%d of %d)" % [_n("gt_ro"), g0 - 1])
	sim.g_state[1] = BattleSim.GATE_OPEN
	kit.refresh()
	battle.view3d.refresh_kit()
	_check(_n("gt_ro") == g0 - 1, "an open gate keeps its front")
	# a breach beside a tower: wall stretch rubble cells leave the models standing
	var before := _n("tw_sq_ro")
	if sim.ws_state.size() > 0:
		sim.ws_state[0] = BattleSim.WS_BREACHED
		sim.rub_n += 1
		kit.refresh()
		battle.view3d.refresh_kit()
		_check(_n("tw_sq_ro") == before, "a breach beside a tower leaves the model standing (%d)" % _n("tw_sq_ro"))
	# the switch
	Town3D.force_walls_off = true
	await _open("rome", "latium", 2, 3)
	_check(_walls() == null and (_kit().wm_inst as Dictionary).is_empty(), "the switch: no wall model")
	_check(int(_kit()._ob_nwall) > rows_on, "the switch: the old tower rows are back (%d rows against %d)" % [int(_kit()._ob_nwall), rows_on])
	await _open("rome", "attica", 2, 3)
	_check(_kit_mesh_count("tower_round") > 0, "the switch: the old round towers are back (%d)" % _kit_mesh_count("tower_round"))
	Town3D.force_walls_off = false
	# a West fort
	await _open("west", "cartagena", 2, 3)
	_check(_walls() == null, "a West town draws no wall model (%s, west %s, towers %s)" % [str(_walls()), str(_kit().lay.get("west")), str(_kit().wm_inst.size())])
	# Graphics Low, when the session can be put on Low
	if Quality.load_pref() == "auto":
		Quality.session_low = true
		_check(not Town3D.walls_on(), "Graphics Low: walls_on() false")
		await _open("rome", "latium", 2, 3)
		_check(_walls() == null and (_kit().wm_inst as Dictionary).is_empty(), "Graphics Low: no wall model")
		Quality.session_low = false
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
