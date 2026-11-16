extends SceneTree
## The plants as models in the 3D battle view (game/plants3d.gd, view3d.gd _build_plants; docs/design/art_pipeline.md "Plants as
## models"): windowed.  godot --path . --script res://tests/plants3d_test.gd -- --quality=high   (RESULT: PASS / FAIL; the plants are off on Graphics Low)
##  - a West wooded map: the models' instances are the tree layer's trees (same count), no card MultiMesh is visible, the species
##    are palms, broadleaves and bushes only, none a pine or a Rome tree; a Rome map has no palm
##  - scale: uniform in x and z, 0.55 .. 1.6, the height within +- 10 % of it
##  - a tree keeps its model, yaw and scale over two builds; more than 1,100 trees: every tree is its far form (.lo2)
##  - Plants3D.force_off, and Town3D.force_off (then reset), bring the cards back with the same count; crown_discs is 0 with models
##    and 1 with cards on the ground's material
##  - cover, undergrowth, yard plants and maize stay within their caps and off roads, streets, plazas, water and buildings
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Town3D := preload("res://game/town3d.gd")
const Plants3D := preload("res://game/plants3d.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const MapGen := preload("res://sim/mapgen.gd")
const UT := preload("res://sim/unit_types.gd")

var ok := true
var battle: Battle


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


func _field(pack: String, forest: int, seed_v: int) -> Dictionary:
	CData.use_pack(pack)
	var sc := Scenarios.crossing(0, seed_v, false)
	sc.erase("river")
	sc["terrain"] = {"kind": 1, "seed": seed_v, "forest": forest, "ground": 3}
	return sc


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


func _open(sc: Dictionary) -> void:
	if battle != null:
		battle.queue_free()
		await _f(3)
	battle = Battle.new()
	battle.scenario_id = "battle_2000"
	battle.seed_value = 7
	battle.custom_scenario = sc
	battle.dive = false
	root.add_child(battle)
	await _f(6)


## Every plant MultiMesh's instances: [key, transform, custom data].
func _instances() -> Array:
	var out: Array = []
	for c in battle.view3d.plants.get_children():
		if not (c is MultiMeshInstance3D):
			continue
		var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
		for j in mm.instance_count:
			out.append([str(c.name).trim_prefix("plants3d_"), mm.get_instance_transform(j), mm.get_instance_custom_data(j)])
	return out


func _cell_bits(x: float, y: float) -> int:
	var s = battle.sim
	var i := int(x / 4.0)
	var j := int(y / 4.0)
	if i < 0 or j < 0 or i >= s.veg_w or j >= s.veg_h:
		return 0xFF
	return int(s.veg[j * s.veg_w + i])


func _run() -> void:
	await _f(3)
	_check(Town3D.ok() and Plants3D.enabled(), "the models load and the plants are on")
	# ---- the species table
	var west_ok := true
	var rome_ok := true
	for kd in 8:
		for sh in 4:
			for r in [1.0, 2.5]:
				for orch in [false, true]:
					var w := Plants3D.species(kd, sh, true, MapGen.PAL_GREEN, r, orch)
					if not (w.begins_with("pl_palm_") or w.begins_with("pl_broad_") or w.begins_with("pl_bush_")):
						west_ok = false
					for pal in 5:
						var m := Plants3D.species(kd, sh, false, pal, r, orch)
						if m.begins_with("pl_palm") or m == "pl_banana" or not Town3D.has(m):
							rome_ok = false
	_check(west_ok, "the West's species are palms, broadleaves and bushes only")
	_check(rome_ok, "the Rome pack's species have no palm and every model exists")
	# ---- a West wooded map
	await _open(_field("west", 40, 5))
	var v = battle.view3d
	var tl = battle.trees
	var n3: int = tl.data3d.size() / 16
	_check(v.plants != null and n3 > 900, "west field: plants built over %d trees" % n3)
	_check(v.plants.n_trees == n3 and v.plants.tree_info.size() == n3, "west field: one model per tree (%d)" % v.plants.n_trees)
	var other: int = v.plants.n_cover + v.plants.n_under + v.plants.n_yard + v.plants.n_maize
	_check(v.plants.total() - other == n3, "west field: the models' instances less the cover, undergrowth, yard and maize are the trees (%d)" % (v.plants.total() - other))
	_check(v.tree_mmi != null and not v.tree_mmi.visible and v.tree_mmi.multimesh.instance_count == n3, "west field: the card MultiMesh is hidden (%d cards)" % v.tree_mmi.multimesh.instance_count)
	var all_lo := true
	var species_ok := true
	var info0: Array = v.plants.tree_info.duplicate(true)
	for t in info0:
		var k := str(t[0])
		if not k.ends_with(".lo2"):
			all_lo = false
		var b := k.trim_suffix(".lo2")
		if not (b.begins_with("pl_palm_") or b.begins_with("pl_broad_") or b.begins_with("pl_bush_")):
			species_ok = false
	_check(all_lo and v.plants.low_forms and v.plants.far_forms, "west field: over 1,100 trees every tree is a far form (.lo2)")
	_check(species_ok, "west field: trees are palms, broadleaves and bushes")
	var scale_ok := true
	var yaws := {}
	var worst_u := 0.0
	var inst := _instances()
	for e in inst:
		var t: Transform3D = e[1]
		var lx := t.basis.x.length()
		var lz := t.basis.z.length()
		worst_u = maxf(worst_u, absf(lx - lz))
		var ry := t.basis.y.length() / maxf(lx, 0.0001)
		if lx < 0.549 or lx > 1.601 or ry < 0.899 or ry > 1.101:
			scale_ok = false
		yaws[snappedf(atan2(t.basis.x.z, t.basis.x.x), 0.3)] = true
	_check(scale_ok and worst_u < 0.001, "west field: %d plants, scale 0.55 .. 1.6, uniform in x and z (worst %.5f), height within 10 %%" % [inst.size(), worst_u])
	_check(yaws.size() > 12, "west field: the plants face every way (%d yaw bins)" % yaws.size())
	var disc = v.terrain_mat.get_shader_parameter("crown_discs")
	_check(disc != null and float(disc) == 0.0, "west field: crown_discs is 0.0 with models (%s)" % str(disc))
	# the models stand on the ground, never below or above it
	var ground_ok := true
	for e in inst.slice(0, 600):
		var t2: Transform3D = e[1]
		var gy := BoardView.ground_m(Vector2(t2.origin.x, t2.origin.z) * v.ppm)
		if absf(t2.origin.y - gy) > 0.001:
			ground_ok = false
	_check(ground_ok, "west field: the plants stand on the ground")
	# caps and places
	var pl = v.plants
	_check(pl.n_cover > 0 and pl.n_cover <= Plants3D.COVER_CAP, "west field: cover %d (cap %d)" % [pl.n_cover, Plants3D.COVER_CAP])
	_check(pl.n_under > 0 and pl.n_under <= Plants3D.UNDER_CAP, "west field: undergrowth %d (cap %d)" % [pl.n_under, Plants3D.UNDER_CAP])
	var bad_u := 0
	for p in pl.under_pts:
		if (_cell_bits(p.x, p.y) & (MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_FIELD | MapGen.V_WATER | MapGen.V_DITCH)) != 0:
			bad_u += 1
		if (_cell_bits(p.x, p.y) & MapGen.V_DENS) == 0:
			bad_u += 1
	_check(bad_u == 0, "west field: undergrowth stands inside the woods, off road, field and water (%d bad)" % bad_u)
	var bad_c := 0
	for p in pl.cover_pts:
		if (_cell_bits(p.x, p.y) & (MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_WATER)) != 0:
			bad_c += 1
	_check(bad_c == 0, "west field: cover off road, plaza and water (%d bad)" % bad_c)
	print("west field plants: ", pl.counts, " tris ", pl.tris, " build ms ", pl.build_ms)
	# stable over two builds
	var pl2 := Plants3D.new()
	v.add_child(pl2)
	pl2.setup(v)
	var same := pl2.tree_info.size() == info0.size()
	if same:
		for i in info0.size():
			var a: Array = info0[i]
			var b2: Array = pl2.tree_info[i]
			if a[0] != b2[0] or absf(float(a[1]) - float(b2[1])) > 1e-6 or absf(float(a[2]) - float(b2[2])) > 1e-6 or absf(float(a[3]) - float(b2[3])) > 1e-6:
				same = false
				break
	_check(same, "a second build gives every tree the same model, yaw and scale")
	pl2.queue_free()
	# ---- the cards come back
	Plants3D.force_off = true
	await _open(_field("west", 40, 5))
	_check(battle.view3d.plants == null and battle.view3d.tree_mmi.visible and battle.view3d.tree_mmi.multimesh.instance_count == n3,
		"Plants3D.force_off: the cards are back with the same count (%d)" % battle.view3d.tree_mmi.multimesh.instance_count)
	var d2 = battle.view3d.terrain_mat.get_shader_parameter("crown_discs")
	_check(d2 != null and float(d2) == 1.0, "cards: crown_discs is 1.0 (%s)" % str(d2))
	Plants3D.force_off = false
	Town3D.force_off = true
	Town3D.reset()
	await _open(_field("west", 40, 5))
	_check(battle.view3d.plants == null and battle.view3d.tree_mmi.visible and battle.view3d.tree_mmi.multimesh.instance_count == n3,
		"Town3D.force_off: the cards are back with the same count")
	Town3D.force_off = false
	Town3D.reset()
	# ---- a Rome map
	await _open(_field("rome", 40, 5))
	v = battle.view3d
	var rome_clean := v.plants != null
	if rome_clean:
		for e in _instances():
			var k2 := str(e[0])
			if k2.begins_with("pl_palm") or k2 == "pl_banana" or k2 == "pl_maize":
				rome_clean = false
	_check(rome_clean, "rome field: models, no palm, banana or maize (%s)" % str(v.plants.counts if v.plants != null else {}))
	CData.use_pack("west")
	# ---- Cartagena: few trees (full forms), yards, maize
	await _open(_town("west", "cartagena"))
	v = battle.view3d
	pl = v.plants
	var nt: int = battle.trees.data3d.size() / 16
	_check(pl != null and pl.n_trees == nt and not pl.low_forms, "cartagena: %d trees as full forms" % nt)
	_check(pl.n_yard > 0 and pl.n_yard <= Plants3D.YARD_CAP, "cartagena: yard plants %d (cap %d)" % [pl.n_yard, Plants3D.YARD_CAP])
	_check(pl.n_maize > 0 and pl.n_maize <= Plants3D.MAIZE_CAP, "cartagena: maize %d (cap %d)" % [pl.n_maize, Plants3D.MAIZE_CAP])
	var lay: Dictionary = battle.sim.map_info["city"]
	var bad_y := 0
	for p in pl.yard_pts:
		if (_cell_bits(p.x, p.y) & (MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_WATER | MapGen.V_DITCH)) != 0:
			bad_y += 1
		for q in 8:
			var a := TAU * q / 8.0
			var kk: int = battle.sim.obs_kind(int((p.x + cos(a) * 2.0) * 1024.0), int((p.y + sin(a) * 2.0) * 1024.0))
			if kk != MapGen.C_OPEN and kk != MapGen.C_RUBBLE:
				bad_y += 1
				break
		for s in lay["streets"]:
			if Plants3D._seg_dist(p, Vector2(float(s[0]), float(s[1])), Vector2(float(s[2]), float(s[3]))) < float(s[4]) * 0.5:
				bad_y += 1
				break
	_check(bad_y == 0, "cartagena: yard plants off streets, roads, plaza, water and 2 m clear of every wall and building (%d bad)" % bad_y)
	var bad_m := 0
	for p in pl.maize_pts:
		if (_cell_bits(p.x, p.y) & (MapGen.V_ROAD | MapGen.V_PLAZA | MapGen.V_WATER | MapGen.V_URBAN)) != 0:
			bad_m += 1
	_check(bad_m == 0, "cartagena: maize off roads, plaza, water and the town (%d bad)" % bad_m)
	var ag = lay.get("agora", null)
	print("cartagena plants: ", pl.counts, " tris ", pl.tris, " build ms ", pl.build_ms, " agora ", ag)
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
