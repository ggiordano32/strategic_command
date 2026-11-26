extends SceneTree
## The plants as models in the 3D battle view (game/plants3d.gd, view3d.gd _build_plants; docs/design/art_pipeline.md "Plants as
## models"): windowed.  godot --path . --script res://tests/plants3d_test.gd -- --quality=high   (RESULT: PASS / FAIL; the plants are off on Graphics Low)
##  - a West wooded map: the models' instances are the tree layer's trees (same count), no card MultiMesh is visible, the species
##    are palms, broadleaves and bushes only, none a pine or a Rome tree; a Rome map has no palm
##  - scale: uniform in x and z, 0.55 .. 1.6, the height within +- 10 % of it
##  - a tree keeps its model, yaw and scale over two builds; more than LIGHT_OVER trees (700, 0 since 2026-11-25): three tiers by the zoom (far .lo2 over
##    the map, mid .lo and near full forms in chunks), each holding every tree once at the same places, one visible at a time with a
##    hysteresis band, the triangles on screen under 250,000 a pass at the worst place of each tier (measured, printed); Cartagena
##    (few trees) has no tiers; Graphics Low (session_low, apply_quality) frees the plants and shows the cards (run again with
##    -- --quality=low --low: the launch quality is forced; apply_quality frees the plants node whole, untested here)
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
const Quality := preload("res://game/quality.gd")
const TRIS_CAP := 250000

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":   # (the one way every window-only test says so: tools/run_tests.sh counts it as skipped)
		print("SKIP: needs a window")
		quit(0)
		return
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


## Every plant MultiMesh's instances: [key, transform, custom data]. A tiered map reads one tier (0 far, 1 mid, 2 near); the key is the
## model's full key (the MultiMesh's meta), whatever the tier draws.
func _instances(tier := 0) -> Array:
	var out: Array = []
	var pl = battle.view3d.plants
	var roots: Array = [pl]
	if pl.tiered:
		roots = [pl._tier_nodes[tier]]
		for c in pl.get_children():
			if c is MultiMeshInstance3D:
				roots.append(c)
	for r in roots:
		var mmis: Array = [r] if r is MultiMeshInstance3D else r.get_children()
		for c in mmis:
			if not (c is MultiMeshInstance3D):
				continue
			var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
			var key: String = str(c.get_meta("key"))
			for j in mm.instance_count:
				out.append([key, mm.get_instance_transform(j), mm.get_instance_custom_data(j)])
	return out


## The instances of the tiered keys only in one tier, sorted by place: [key, transform, custom data].
func _tier_list(tier: int) -> Array:
	var out: Array = []
	for c in battle.view3d.plants._tier_nodes[tier].get_children():
		var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
		for j in mm.instance_count:
			out.append([str(c.get_meta("key")), mm.get_instance_transform(j), mm.get_instance_custom_data(j)])
	out.sort_custom(func(a, b):
		var oa: Vector3 = (a[1] as Transform3D).origin
		var ob: Vector3 = (b[1] as Transform3D).origin
		if oa.x != ob.x:
			return oa.x < ob.x
		return oa.z < ob.z)
	return out


## The worst triangles on screen in one tier: the camera's ground rectangle (cam_size tall by `aspect` wide, over the oblique view's
## slope at `elev` degrees) slid over the map on a 20 m grid.
func _worst_tris(pl, cam: float, elev: float, aspect: float, force := -1) -> Array:
	pl.tier = -1
	pl.set_zoom(cam)
	if force >= 0:
		pl.tier = force   # (the sweep: that tier's forms at this cam size, whatever its thresholds)
	var fm: Vector2 = battle.view3d.field_m
	var w := cam * aspect
	var d := cam / sin(deg_to_rad(elev))
	var worst := 0
	var at := Vector2.ZERO
	var cx := 0.0
	while cx <= fm.x:
		var cz := 0.0
		while cz <= fm.y:
			var n: int = pl.visible_tris(Rect2(cx - w * 0.5, cz - d * 0.5, w, d))
			if n > worst:
				worst = n
				at = Vector2(cx, cz)
			cz += 20.0
		cx += 20.0
	return [worst, at, pl.tier]


func _cell_bits(x: float, y: float) -> int:
	var s = battle.sim
	var i := int(x / 4.0)
	var j := int(y / 4.0)
	if i < 0 or j < 0 or i >= s.veg_w or j >= s.veg_h:
		return 0xFF
	return int(s.veg[j * s.veg_w + i])


func _run() -> void:
	await _f(3)
	if "--low" in OS.get_cmdline_user_args():
		# Graphics Low (run with -- --quality=low: the launch quality is forced): the cards, no plants node, on a map of many trees
		await _open(_field("west", 40, 5))
		var vl = battle.view3d
		_check(Quality.is_low() and not Plants3D.enabled(), "Graphics Low: the plants are off")
		_check(vl.plants == null and vl.tree_mmi.visible and vl.tree_mmi.multimesh.instance_count > Plants3D.LIGHT_OVER, "Graphics Low: the cards show (%d), no plants node" % vl.tree_mmi.multimesh.instance_count)
		print("RESULT: ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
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
	var species_ok := true
	var info0: Array = v.plants.tree_info.duplicate(true)
	for t in info0:
		var b := str(t[0])
		if not (b.begins_with("pl_palm_") or b.begins_with("pl_broad_") or b.begins_with("pl_bush_")):
			species_ok = false
	_check(v.plants.tiered and v.plants.low_forms and v.plants.far_forms, "west field: over %d trees the plants draw in tiers by the zoom" % Plants3D.LIGHT_OVER)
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
	# ---- the tiers
	_check(pl._tier_nodes.size() == 4 and pl.tris_near > pl.tris_mid and pl.tris_mid > pl.tris,   # (the fourth: the far tier whole, 2026-11-25)
		"west field tiers: a pass %d far, %d mid, %d near triangles over the whole map" % [pl.tris, pl.tris_mid, pl.tris_near])
	var tier_total := 0
	for k in pl.counts:
		if pl._tier_key(k):
			tier_total += int(pl.counts[k])
	var lists: Array = [_tier_list(0), _tier_list(1), _tier_list(2)]
	_check(tier_total >= n3 and lists[0].size() == tier_total and lists[1].size() == tier_total and lists[2].size() == tier_total,
		"west field tiers: each tier holds every tree and bush once (%d, %d, %d of %d)" % [lists[0].size(), lists[1].size(), lists[2].size(), tier_total])
	var same_places: bool = lists[0].size() == lists[2].size() and lists[1].size() == lists[2].size()
	if same_places:
		for i in lists[0].size():
			var a: Array = lists[0][i]
			var b3: Array = lists[1][i]
			var c3: Array = lists[2][i]
			if a[0] != c3[0] or a[0] != b3[0] or not (a[1] as Transform3D).is_equal_approx(c3[1]) or not (b3[1] as Transform3D).is_equal_approx(c3[1]) \
					or not (a[2] as Color).is_equal_approx(c3[2]) or not (b3[2] as Color).is_equal_approx(c3[2]):
				same_places = false
				break
	_check(same_places, "west field tiers: the same place, yaw, scale and custom data in the three tiers")
	var mid_chunks: int = pl._tier_nodes[1].get_child_count()
	var near_chunks: int = pl._tier_nodes[2].get_child_count()
	var far_ok := true
	for c in pl._tier_nodes[0].get_children():
		if (c as MultiMeshInstance3D).multimesh.mesh != Town3D.mesh(str(c.get_meta("key")) + ".lo2"):
			far_ok = false
	for c in pl._tier_nodes[1].get_children():
		if (c as MultiMeshInstance3D).multimesh.mesh != Town3D.mesh(str(c.get_meta("key")) + ".lo"):
			far_ok = false
	for c in pl._tier_nodes[2].get_children():
		if (c as MultiMeshInstance3D).multimesh.mesh != Town3D.mesh(str(c.get_meta("key"))):
			far_ok = false
	_check(far_ok and mid_chunks > 20 and near_chunks == mid_chunks, "west field tiers: far .lo2, mid .lo and near full meshes, %d chunks a tier" % mid_chunks)
	# one tier at a time, by the zoom, with a hysteresis band
	var vis_ok := true
	var want := {30.0: 2, 56.0: 1, 60.0: 1, 150.0: 0, 400.0: 0}
	for z in want:
		pl.tier = -1
		pl.set_zoom(z)
		var shown := 0
		for i in 3:
			# (the far tier past FAR_WHOLE_M shows as its whole-map node, 2026-11-25)
			if pl._tier_nodes[i].visible or (i == 0 and pl._tier_nodes[3].visible):
				shown += 1
				if i != int(want[z]):
					vis_ok = false
		if shown != 1:
			vis_ok = false
	_check(vis_ok, "west field tiers: exactly one tier shows at cam sizes 30 (near), 56 and 60 (mid), 150 and 400 (far)")
	var hyst_ok := true
	var th1 := Plants3D.T1
	var th2 := Plants3D.T2
	var hy := Plants3D.HYST
	var steps := [[(th1 + th2) * 0.5, 1], [th2 * (1.0 + hy) - 0.3, 1], [th2 * (1.0 + hy) + 0.3, 0], [th2 * (1.0 - hy) + 0.3, 0], [th2 * (1.0 - hy) - 0.3, 1],
		[th1 * (1.0 + hy) - 0.3, 1], [th1 * (1.0 - hy) + 0.3, 1], [th1 * (1.0 - hy) - 0.3, 2], [th1, 2], [th1 * (1.0 + hy) - 0.3, 2], [th1 * (1.0 + hy) + 0.3, 1],
		[400.0, 0], [20.0, 2]]
	pl.tier = -1
	for st in steps:
		pl.set_zoom(float(st[0]))
		if pl.tier != int(st[1]) or not (pl._tier_nodes[pl.tier].visible or (pl.tier == 0 and pl._tier_nodes[3].visible)):
			hyst_ok = false
			print("  hysteresis: cam ", st[0], " gave tier ", pl.tier, " (want ", st[1], ")")
	_check(hyst_ok, "west field tiers: the hysteresis band holds (no switch within %d %% of T1 %d and T2 %d)" % [int(Plants3D.HYST * 100.0), int(Plants3D.T1), int(Plants3D.T2)])
	# the triangles on screen at the worst place of each tier's largest zoom (the oblique view at 25 degrees, the lowest tilt, a 20:9 screen)
	if "--sweep" in OS.get_cmdline_user_args():
		for el in [25.0, 40.0]:
			for asp in [2.2, 1.78]:
				for cs in [50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0, 120.0, 130.0, 140.0, 160.0, 180.0, 220.0]:
					var a1: Array = _worst_tris(pl, cs, el, asp, 2)
					var a2: Array = _worst_tris(pl, cs, el, asp, 1)
					print("SWEEP elev %d aspect %.2f cam %d: near %d mid %d" % [int(el), asp, int(cs), a1[0], a2[0]])
		quit(0)
		return
	var wn: Array = _worst_tris(pl, Plants3D.T1, 25.0, 2.2)
	var wm: Array = _worst_tris(pl, Plants3D.T2, 25.0, 2.2)
	var wf: Array = _worst_tris(pl, 760.0, 25.0, 2.2)
	print("on screen a pass (plants, 25 degree tilt, 20:9): near at cam %d: %d at %s (tier %d); mid at cam %d: %d at %s (tier %d); far at 760: %d (tier %d)" % [
		int(Plants3D.T1), wn[0], str(wn[1]), wn[2], int(Plants3D.T2), wm[0], str(wm[1]), wm[2], wf[0], wf[2]])
	_check(wn[2] == 2 and wm[2] == 1 and wf[2] == 0 and wn[0] <= TRIS_CAP and wm[0] <= TRIS_CAP and wf[0] <= TRIS_CAP,
		"west field tiers: the plants' triangles on screen stay under %d at the worst place of each tier (%d near, %d mid, %d far)" % [TRIS_CAP, wn[0], wm[0], wf[0]])
	pl.tier = -1
	pl.set_zoom(40.0)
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
	# (since 2026-11-25 a town's few trees draw in the tiers too: the full forms only close up)
	_check(pl != null and pl.n_trees == nt and pl.tiered, "cartagena: %d trees in tiers by the zoom" % nt)
	var near_full := true
	for c in pl._chunks:
		if int(c[0]) == 2 and int(c[6]) <= 0:
			near_full = false
	for nd in (pl._tier_nodes[2] as Node3D).get_children() if pl._tier_nodes.size() > 2 else []:
		var mk := str((nd as MultiMeshInstance3D).multimesh.mesh.surface_get_name(0))
		if mk.ends_with(".lo") or mk.ends_with(".lo2"):
			near_full = false
	_check(near_full, "cartagena: the near tier draws the full forms")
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
