extends SceneTree
## Dressing for the West's towns and forts (game/dress3d.gd; docs/design/art_pipeline.md "Dressing the West's towns"). Windowed:
##   godot --path . --script res://tests/dress3d_test.gd -- --quality=high      (RESULT: PASS / FAIL)
##   godot --path . --script res://tests/dress3d_test.gd -- --quality=auto --soldiers=gpu --midlow   (Graphics goes Low mid-battle: frees the dressing)
##   godot --path . --script res://tests/dress3d_test.gd -- --quality=low      (Low at launch: draws none)
## Cartagena: yard items (1 .. 120), each footprint clear of buildings, streets, the plaza, flagged ground, walls and the yard plants
## by the rule, the same list when built twice, the plaza's piece one of the allowed models at the well's place and nothing else on
## the plaza's open ground but benches against its kerb; a West fort: 2 .. 4 shot piles inside the ring and guns on the walk at the
## bastions' tips only; Low and the switch draw none; a Rome-pack town draws none.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const Dress3D := preload("res://game/dress3d.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Quality := preload("res://game/quality.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const Town3D := preload("res://game/town3d.gd")
const UT := preload("res://sim/unit_types.gd")
const UiScale := preload("res://game/ui_scale.gd")

var ok := true
var battle: Battle
var built_dress := false


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _town(pack: String, key: String) -> Dictionary:
	CData.use_pack(pack)
	var st := CState.new_campaign("shot", 5, [], {}, [], pack)
	var r := CData.region_index(key)
	st["regions"][r]["level"] = 2
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = 2
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, 2])
	var CB := load("res://campaign/cbattle.gd")
	var city: Dictionary = CB.city_dict(st, r)
	var cseed := 0
	for ch in key.to_utf8_buffer():
		cseed = (cseed * 31 + int(ch)) % 100000
	var rd: Dictionary = CData.REGIONS[r]
	var terr := {"kind": int(rd["terrain"]), "seed": cseed * 7 + 3, "forest": int(rd["forest"]) / 2, "ground": int(rd["ground"])}
	city["seed"] = cseed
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
	var res := Scenarios.settlement(city, terr, att, dfn, 1, [0, 1], {})
	return res["scenario"]


func _open_sc(sc: Dictionary, sid := "battle_2000") -> void:
	if battle != null:
		battle.queue_free()
		await _f(3)
	battle = Battle.new()
	battle.scenario_id = sid
	battle.seed_value = 7
	if not sc.is_empty():
		battle.custom_scenario = sc
	battle.dive = false
	root.add_child(battle)
	built_dress = battle.view3d != null and battle.view3d.dress != null   # (before the first frames: auto may go Low by then)
	await _f(6)


func _kit():
	return battle.city.kit


func _pos_list(d) -> Array:
	var out: Array = []
	for it in d.items:
		out.append([str(it[0]), it[1], it[2]])
	return out


func _clear_of_buildings(k, fp: PackedVector2Array) -> bool:
	for rr in k.lay.get("buildings", []):
		var poly := PackedVector2Array()
		for q in 4:
			poly.append(Vector2(float(rr[7 + q * 2]), float(rr[8 + q * 2])))
		for p in Dress3D._samples(fp):
			if Geometry2D.is_point_in_polygon(p, poly):
				return false
	return true


func _run() -> void:
	var midlow := "--midlow" in OS.get_cmdline_user_args()
	if midlow:
		Quality.session_low = false
		await _open_sc(_town("west", "cartagena"))
		var vm = battle.view3d
		_check(built_dress, "the dressing was built before Low")
		Quality.session_low = true
		vm.apply_quality()
		await _f(3)
		_check(vm.dress == null, "Graphics Low mid-battle frees the dressing")
		vm.refresh_kit(false)
		var wl := 0
		for km in vm.kit_meshes:
			if km["mmis"].has("town:well"):
				wl += (km["mmis"]["town:well"] as MultiMeshInstance3D).multimesh.instance_count
		_check(wl == 1, "the well is back after Low (%d)" % wl)
		print("RESULT: ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	await _open_sc(_town("west", "cartagena"))
	var v = battle.view3d
	var k = _kit()
	var sim = battle.sim
	print("quality low: ", Quality.is_low(), " enabled: ", Dress3D.enabled())
	if Quality.is_low() and not midlow:
		_check(v.dress == null, "Graphics Low at launch: no dressing")
		_check(not Dress3D.enabled(), "Graphics Low: enabled() false")
		print("RESULT: ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	var d = v.dress
	_check(d != null, "Cartagena draws the dressing")
	if d == null:
		print("RESULT: FAIL")
		quit(1)
		return
	var n_yard := 0
	var by_model := {}
	for it in d.items:
		by_model[str(it[0])] = int(by_model.get(str(it[0]), 0)) + 1
		if str(it[3]) == "yard" or str(it[3]) == "fence":
			n_yard += 1
	print("COUNTS ", d.counts, " mm ", (d._mmis["yd_oven"] as MultiMeshInstance3D).multimesh.instance_count)
	print("ITEMS ", d.items.size(), " ", by_model, " tris ", d.tris, " build_ms ", snappedf(d.build_ms, 0.1))
	_check(n_yard > 0 and d.items.size() <= Dress3D.CAP, "yard items 1 .. 120 (%d, total %d)" % [n_yard, d.items.size()])
	# The rule, item by item.
	var ag: Array = k.lay.get("agora")
	var pc := Vector2(float(ag[0]), float(ag[1]))
	var hs := float(ag[2])
	var plants: Array = v.plants.yard_pts if v.plants != null else []
	var bad_o := 0
	var bad_b := 0
	var bad_s := 0
	var bad_p := 0
	var bad_pl := 0
	var bad_flag := 0
	for it in d.items:
		var kind := str(it[3])
		if kind != "yard" and kind != "fence":
			continue
		var fp := Dress3D.footprint(str(it[0]), it[1], it[2])
		for p in Dress3D._samples(fp):
			if not d._open(p):
				bad_o += 1
			if not d._cell_ok(p, Dress3D.BAD):
				bad_flag += 1
			if absf(p.x - pc.x) < hs and absf(p.y - pc.y) < hs:
				bad_p += 1
			for s in k.lay.get("streets", []):
				if Dress3D._seg_dist(p, Vector2(float(s[0]), float(s[1])), Vector2(float(s[2]), float(s[3]))) < float(s[4]) * 0.5:
					bad_s += 1
		if not _clear_of_buildings(k, fp):
			bad_b += 1
		for q in plants:
			if Dress3D._in_quad(q, fp, 0.5):
				bad_pl += 1
	_check(bad_o == 0 and bad_flag == 0, "every yard footprint on open ground, off roads / fields / water / ditch (%d, %d bad samples)" % [bad_o, bad_flag])
	_check(bad_b == 0, "no yard item inside a building's footprint (%d)" % bad_b)
	_check(bad_s == 0 and bad_p == 0, "no yard item on a street or on the plaza (%d, %d)" % [bad_s, bad_p])
	_check(bad_pl == 0, "no yard item on a yard plant (%d)" % bad_pl)
	var overlap := 0
	for i in d.items.size():
		for j in range(i + 1, d.items.size()):
			if Dress3D._quads_hit(Dress3D.footprint(str(d.items[i][0]), d.items[i][1], d.items[i][2], 0.0), Dress3D.footprint(str(d.items[j][0]), d.items[j][1], d.items[j][2], 0.0)):
				overlap += 1
	_check(overlap == 0, "no two items overlap (%d)" % overlap)
	# Behind houses only: each yard item lies within 14 m of a house piece.
	var atlas := preload("res://game/battlekit_atlas.gd")
	var far := 0
	for it in d.items:
		if str(it[3]) != "yard":
			continue
		var near := false
		for i in k.i_piece.size():
			if int(k.i_bld[i]) >= 0 and str(atlas.NAMES[k.i_piece[i]]).begins_with("house_") and (k.i_pos[i] as Vector2).distance_to(it[1]) < 14.0:
				near = true
				break
		if not near:
			far += 1
	_check(far == 0, "each yard item stands by a house")
	# The same list twice.
	var first := _pos_list(d)
	await _open_sc(_town("west", "cartagena"))
	var second := _pos_list(battle.view3d.dress)
	_check(first == second and first.size() > 0, "the same town built twice: the same dressing (%d items)" % first.size())
	v = battle.view3d
	d = v.dress
	k = _kit()
	# The plaza.
	var pm := Dress3D.plaza_model(k, v.sim)
	print("PLAZA model ", pm, " at ", pc, " hs ", hs)
	_check(pm in ["well", "pz_rollo", "pz_cross"], "the plaza piece is a well, rollo or cross (%s); never the fountain" % pm)
	_check(not Dress3D.fountain_fits(v.sim, pc), "the sim does not block the fountain's footprint: the fountain is never drawn")
	var on_plaza := 0
	var centre_ok := pm == "well"
	var benches := 0
	for it in d.items:
		var kind := str(it[3])
		var p: Vector2 = it[1]
		var inside := absf(p.x - pc.x) < hs and absf(p.y - pc.y) < hs
		if kind == "plaza":
			centre_ok = str(it[0]) == pm and p.distance_to(pc) < 0.01
		elif kind == "bench":
			benches += 1
			var edge := minf(hs - absf(p.x - pc.x), hs - absf(p.y - pc.y)) - Dress3D.KERB   # (from the kerb's inner edge)
			if not (inside and edge > 0.0 and edge <= 0.6):
				on_plaza += 1
		elif inside:
			on_plaza += 1
	_check(centre_ok, "the plaza's piece stands at the well's place")
	_check(on_plaza == 0 and benches <= 4, "nothing else on the plaza's open ground; benches %d, all within 0.6 m of the kerb's inner edge" % benches)
	var wells := 0
	for km in v.kit_meshes:
		if km["mmis"].has("town:well"):
			wells += (km["mmis"]["town:well"] as MultiMeshInstance3D).multimesh.instance_count
	_check((pm == "well") == (wells == 1), "the kit's well is drawn only when the plaza keeps it (wells %d)" % wells)
	# The switch.
	Dress3D.force_off = true
	await _open_sc(_town("west", "cartagena"))
	_check(battle.view3d.dress == null, "force_off draws none")
	var wells2 := 0
	for km in battle.view3d.kit_meshes:
		if km["mmis"].has("town:well"):
			wells2 += (km["mmis"]["town:well"] as MultiMeshInstance3D).multimesh.instance_count
	_check(wells2 == 1, "force_off keeps the well")
	Dress3D.force_off = false
	Town3D.force_off = true
	Town3D.reset()
	await _open_sc(_town("west", "cartagena"))
	_check(battle.view3d.dress == null, "Town3D.force_off draws none")
	Town3D.force_off = false
	Town3D.reset()
	# A West fort.
	CData.use_pack("west")
	await _open_sc({}, "west_fort_storm")
	v = battle.view3d
	k = _kit()
	d = v.dress
	_check(d != null, "a West fort draws the dressing")
	if d != null:
		var ring: PackedVector2Array = k._ring_pts(k._rings[0][0])
		var shots := 0
		var guns := 0
		var bad_g := 0
		var bad_s2 := 0
		var sal: Array = k._fort_salients()
		for it in d.items:
			var kind := str(it[3])
			if kind == "shot":
				shots += 1
				if not Geometry2D.is_point_in_polygon(it[1], ring):
					bad_s2 += 1
			elif kind == "gun":
				guns += 1
				var near := false
				for s in sal:
					if (s[4] as Vector2).distance_to(it[1]) < 9.0:
						near = true
				var kd: int = v.sim.obs_kind(int(it[1].x * 1024.0), int(it[1].y * 1024.0))
				if not near or (kd != MapGen.C_WALK and kd != MapGen.C_TOWER):
					bad_g += 1
		print("FORT shots ", shots, " guns ", guns, " counts ", d.counts, " hidden ", d.items.map(func(x): return x[5]), " rub_n ", v.sim.rub_n)
		_check(shots >= 2 and shots <= 4 and bad_s2 == 0, "a fort: 2 .. 4 shot piles inside the ring (%d)" % shots)
		_check(guns > 0 and bad_g == 0, "guns only on the walk at the bastions' tips (%d guns, %d wrong)" % [guns, bad_g])
		var gates: Array = k.lay.get("gates", [])
		var near_gate := 0
		for it in d.items:
			if str(it[3]) == "shot":
				for g in gates:
					if (it[1] as Vector2).distance_to(Vector2(float(g["x"]), float(g["y"]))) < 8.0:
						near_gate += 1
		_check(near_gate == 0, "no shot pile within 8 m of a gate")
		# Rubble hides: a breach over a gun's cell leaves it out.
		var gi := -1
		for i in d.items.size():
			if str(d.items[i][3]) == "gun":
				gi = i
				break
		if gi >= 0:
			var gp: Vector2 = d.items[gi][1]
			var before: int = d.counts["ft_gun"]
			var obs: PackedByteArray = v.sim.obs
			var cx := int(gp.x / 2.0)
			var cy := int(gp.y / 2.0)
			v.sim.rub_n = 1
			var old: int = obs[cy * v.sim.ob_w + cx]
			obs[cy * v.sim.ob_w + cx] = MapGen.C_RUBBLE
			v.sim.obs = obs
			d._write()
			_check(int(d.counts["ft_gun"]) == before - 1, "a gun over rubble is not drawn (%d -> %d)" % [before, d.counts["ft_gun"]])
			obs[cy * v.sim.ob_w + cx] = old
			v.sim.rub_n = 0
			v.sim.obs = obs
			d._write()
	# A Rome town draws none.
	CData.use_pack("rome")
	var att: Array = Scenarios.SIEGE_ARMY.duplicate(true)
	var dfn: Array = []
	for q in 4:
		dfn.append([Scenarios.SIEGE_GARRISON[q % Scenarios.SIEGE_GARRISON.size()], 60])
	var terr := {"kind": Terrain.K_FLAT, "seed": 24, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_DRY], "ground": MapGen.PAL_DRY}
	var rc := {"seed": 3, "level": 2, "walls": 2, "bld": [1, 2, 4]}
	await _open_sc(Scenarios.settlement(rc, terr, att, dfn, 1, [1], {})["scenario"])
	_check(battle.view3d.dress == null, "a Rome-pack town draws none")
	CData.use_pack("west")
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
