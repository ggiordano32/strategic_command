extends SceneTree
## Plants shot (2026-11-16, from the ground survey's shot script): a battle map in the 3D view, the plants as models or (--no-plants3d) as
## cards. Extra options: --mkey=pl_x (stand at the most isolated tree drawn as that model), --men_to=x,y (the first unit moved to that
## ground point, m, to stand under the trees), --again=N (a second frame N frames later, suffix _b: the wind), --rows=1 (print the cover).
## Town models shot (2026-11-15, from the survey shot): a campaign town's battle map in the 3D view.
##  --pack=west|rome --key=REGION --level=N --walls=N --owner=FACTIONKEY --haven --old --out=PATH
##  --z=ZOOM --notown (the old kit's meshes: Town3D.force_off) --cam=x_m,y_m --yaw=DEG --tilt=DEG --size=WxH --info --ticks=N --fort=1 (custom fortified-camp not used)
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTown := preload("res://campaign/ctown.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const UT := preload("res://sim/unit_types.gd")
var A := {}
var _tp := Vector2.ZERO
func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = a
		if s.begins_with("--"):
			var kv := s.substr(2).split("=", true, 1)
			A[kv[0]] = kv[1] if kv.size() > 1 else "1"
	BoardView.force = "3d"
	if A.has("notown"):
		preload("res://game/town3d.gd").force_off = true
	_run.call_deferred()
func _f(n: int) -> void:
	for i in n:
		await process_frame
func _scn() -> Dictionary:
	var pack: String = A.get("pack", "west")
	var key: String = A.get("key", "cartagena")
	CData.use_pack(pack)
	var st := CState.new_campaign("shot", 5, [], {}, [], pack)
	var r := CData.region_index(key)
	var level := int(A.get("level", 2))
	var walls := int(A.get("walls", 2))
	st["regions"][r]["level"] = level
	var got := false
	for sl in st["regions"][r]["slots"]:
		if int(sl[0]) == CData.WALLS:
			sl[1] = walls
			got = true
	if not got:
		st["regions"][r]["slots"].append([CData.WALLS, walls])
	if A.has("owner"):
		st["regions"][r]["owner"] = CData.faction_index(str(A["owner"]))
	if A.has("haven"):
		st["fleets"] = []
	var city := CBattle_city(st, r)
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
	if A.has("old"):
		city.erase("tp")
	print("CITY kind=", (city.get("tp", {}) as Dictionary).get("kind", "none"), " founder=", city.get("founder"), " plan=", city.get("plan"), " walls=", city.get("walls"), " west=", city.get("west"), " owner=", city.get("owner"))
	var res := Scenarios.settlement(city, terr, att, dfn, 1, [0, 1], {})
	return res["scenario"]
func _field() -> Dictionary:
	var sd := int(A.get("seed", 5))
	var sc: Dictionary
	if A.has("river"):
		sc = Scenarios.crossing(int(A.get("river", 0)), sd, false)
	else:
		sc = Scenarios.crossing(0, sd, false)
		sc.erase("river")
	sc["terrain"] = {"kind": int(A.get("kind", 1)), "seed": sd, "forest": int(A.get("forest", 30)), "ground": int(A.get("ground", 2))}
	return sc
func CBattle_city(st: Dictionary, r: int) -> Dictionary:
	var CB := load("res://campaign/cbattle.gd")
	return CB.city_dict(st, r)
func _run() -> void:
	var size := Vector2i(1600, 900)
	if A.has("size"):
		size = Vector2i(int(str(A["size"]).get_slice("x", 0)), int(str(A["size"]).get_slice("x", 1)))
	UiScale._dpr_override = 1.0
	UiScale._touch_override = 0
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	var b = Battle.new()
	b.scenario_id = "battle_2000"
	b.seed_value = 7
	if A.has("field"):
		CData.use_pack(str(A.get("pack", "west")))
		b.custom_scenario = _field()
	elif A.has("sc"):
		CData.use_pack(str(A.get("pack", "west")))
		b.scenario_id = str(A["sc"])
	else:
		b.custom_scenario = _scn()
	b.dive = false
	root.add_child(b)
	await _f(6)
	b.sim.ai_sides[0] = 1
	b._set_paused(true)
	for t in int(A.get("ticks", 0)):
		b.sim.step()
	b.soldiers.upload()
	b.soldiers.set_alpha(1.0)
	b._view_tick()
	var yaw := float(A.get("yaw", 0.0))
	var tilt := float(A.get("tilt", 40.0))
	BoardView.set_view(deg_to_rad(yaw), tilt)
	b._fit_camera()
	var city: Dictionary = (b.sim.map_info as Dictionary).get("city", {})
	print("FIELD ", b.sim.field_w / 1024, "x", b.sim.field_h / 1024, " AGORA ", city.get("agora", city.get("plaza", [])), " GATES ", city.get("gates", []), " PAL ", b.sim.ter_info.get("palette", -1))
	var bl: Array = city.get("buildings", [])
	print("BLD n=", bl.size(), " first ", bl.slice(0, 3))
	print("TREES count=", b.trees.count, " cover=", b.trees.cover_count, " v3d_mm=", (b.view3d.tree_mmi.multimesh.instance_count if b.view3d.tree_mmi != null else -1))
	if A.has("zoom") or A.has("z"):
		var c := b.get_viewport_rect().size * 0.5
		b._zoom_at(c, float(A.get("z", A.get("zoom", 1.0))) / b.camera.zoom.x)
	if A.has("mkey") and b.view3d.plants != null:
		var want2 := str(A["mkey"])
		var ti: Array = b.view3d.plants.tree_info
		var d3b: PackedFloat32Array = b.trees.data3d
		var n3b := d3b.size() / 16
		var best2 := -1.0
		var bi2 := -1
		for i in n3b:
			if str(ti[i][0]).trim_suffix(".lo2").trim_suffix(".lo") != want2:
				continue
			var pi2 := Vector2(d3b[i * 16 + 12], d3b[i * 16 + 13])
			if pi2.x < 300.0 or pi2.y < 300.0 or pi2.x > b.sim.field_w / 1024.0 * 10.0 - 300.0 or pi2.y > b.sim.field_h / 1024.0 * 10.0 - 400.0:
				continue
			var dmin2 := 1e9
			for j in n3b:
				if j != i:
					dmin2 = minf(dmin2, pi2.distance_to(Vector2(d3b[j * 16 + 12], d3b[j * 16 + 13])))
			var sc2: float = float(d3b[i * 16 + 14]) + (1000.0 if dmin2 > 90.0 else (500.0 if dmin2 > 40.0 else 0.0))
			if sc2 > best2:
				best2 = sc2
				bi2 = i
		if bi2 >= 0:
			_tp = Vector2(d3b[bi2 * 16 + 12], d3b[bi2 * 16 + 13])
			print("MTREE ", want2, " at m ", _tp / 10.0, " r_px ", d3b[bi2 * 16 + 14])
			b.camera.zoom = Vector2(float(A.get("zz", 8.0)), float(A.get("zz", 8.0)))
			b._cam_to(_tp)
		else:
			print("MTREE none of ", want2)
	if A.has("men_to"):
		var mt := str(A["men_to"]).split(",")
		var tgt := Vector2(float(mt[0]), float(mt[1]))
		var su = b.sim
		var uu := 0
		var cx := 0.0
		var cy := 0.0
		var nn := 0
		var base0: int = su.u_slot_base[uu]
		for s2 in su.u_alive[uu]:
			var p0: int = su.slot_soldier[base0 + s2]
			cx += su.pos_x[p0] / 1024.0
			cy += su.pos_y[p0] / 1024.0
			nn += 1
		cx /= maxf(nn, 1)
		cy /= maxf(nn, 1)
		var dx := int((tgt.x - cx) * 1024.0)
		var dy := int((tgt.y - cy) * 1024.0)
		for s3 in su.u_alive[uu]:
			var p1: int = su.slot_soldier[base0 + s3]
			su.pos_x[p1] += dx
			su.pos_y[p1] += dy
		su.u_minx[uu] += dx
		su.u_maxx[uu] += dx
		su.u_miny[uu] += dy
		su.u_maxy[uu] += dy
		b.soldiers.upload()
		b.soldiers.set_alpha(1.0)
		b.trees.update_occupancy()
	if A.has("tree"):
		var want := str(A["tree"])
		var tropic: bool = str(A.get("pack", "west")) == "west"
		var rows: Array = [
			["tree_broad_a", "tree_broad_b", "tree_broad_c", "tree_broad_a"], ["tree_pine_a", "tree_pine_b", "tree_pine_a", "tree_pine_b"],
			["tree_broad_a", "bush_a", "tree_broad_a", "bush_b"], ["tree_pine_a", "tree_pine_a", "tree_pine_b", "tree_pine_b"],
			["bush_a", "bush_b", "bush_a", "bush_b"], ["bush_a", "bush_b", "bush_a", "bush_b"],
			["tree_broad_c", "tree_broad_c", "tree_broad_c", "tree_broad_c"], ["bush_a", "bush_b", "bush_a", "bush_b"]]
		if tropic:
			rows[0] = ["tree_palm_a", "tree_palm_b", "tree_broad_a", "tree_palm_a"]
			rows[1] = ["tree_broad_b", "tree_palm_a", "tree_palm_b", "tree_broad_c"]
			rows[2] = ["tree_palm_a", "tree_palm_b", "bush_a", "tree_palm_b"]
			rows[3] = ["tree_palm_b", "tree_palm_a", "tree_palm_b", "tree_palm_a"]
		var d3: PackedFloat32Array = b.trees.data3d
		var n3 := d3.size() / 16
		var best := -1.0
		var bi := -1
		var counts := {}
		for i in n3:
			var code := int(d3[i * 16 + 15])
			var nm: String = rows[code % 8][(code / 8) % 4]
			counts[nm] = int(counts.get(nm, 0)) + 1
			if nm != want:
				continue
			var pi := Vector2(d3[i * 16 + 12], d3[i * 16 + 13])
			if pi.x < 300.0 or pi.y < 300.0 or pi.x > b.sim.field_w / 1024.0 * 10.0 - 300.0 or pi.y > b.sim.field_h / 1024.0 * 10.0 - 400.0:
				continue
			var dmin := 1e9
			for j in n3:
				if j != i:
					dmin = minf(dmin, pi.distance_to(Vector2(d3[j * 16 + 12], d3[j * 16 + 13])))
			var score: float = float(d3[i * 16 + 14]) + (1000.0 if dmin > 90.0 else (500.0 if dmin > 40.0 else 0.0))
			if score > best:
				best = score
				bi = i
		print("TREEKINDS ", counts)
		if bi >= 0:
			var tp := Vector2(d3[bi * 16 + 12], d3[bi * 16 + 13])
			print("TREE ", want, " at m ", tp / 10.0, " score ", best, " r_px ", d3[bi * 16 + 14])
			_tp = tp
			b.camera.zoom = Vector2(float(A.get("zz", 8.0)), float(A.get("zz", 8.0)))
			b._cam_to(tp)
	if A.has("cam"):
		var cs := str(A["cam"]).split(",")
		b._cam_to(Vector2(float(cs[0]), float(cs[1])) * Battle.PX_PER_M)
	b.hud.visible = false
	if A.has("nomen"):
		if b.overlay != null:
			b.overlay.visible = false
		for mm in [b.view3d.men_mmi, b.view3d.base_mmi, b.view3d.ghost_mmi, b.view3d.pr_mmi]:
			if mm != null:
				mm.visible = false
		for ch in b.get_children():
			if ch is CanvasItem and ch != b.view3d and not (ch is SubViewport):
				pass
	await _f(20)
	if A.has("find"):
		for km in b.view3d.kit_meshes:
			for key in km["mmis"]:
				if str(key).contains(str(A["find"])):
					var mm: MultiMesh = (km["mmis"][key] as MultiMeshInstance3D).multimesh
					for j in mm.instance_count:
						print("FIND ", key, " ", mm.get_instance_transform(j).origin)
	var kt := 0
	for km in b.view3d.kit_meshes:
		for key in km["mmis"]:
			var mm2: MultiMesh = (km["mmis"][key] as MultiMeshInstance3D).multimesh
			kt += mm2.instance_count * (mm2.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3
	print("KITTRIS (one pass, the kit's meshes) ", kt)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(10)
	var t0 := Time.get_ticks_usec()
	await _f(60)
	var ft := float(Time.get_ticks_usec() - t0) / 60000.0
	var v3 = b.view3d
	var pv = b.view3d.plants
	if pv != null:
		print("PLANTS hash=", _inst_hash(pv))
		print("PLANTS build_ms=", snappedf(pv.build_ms, 0.1), " trees=", pv.n_trees, " cover=", pv.n_cover, " under=", pv.n_under, " yard=", pv.n_yard, " maize=", pv.n_maize, " tris_pass=", pv.tris, " tris_mid=", pv.get("tris_mid"), " tris_near=", pv.get("tris_near"), " tier=", pv.get("tier"), " low_forms=", pv.low_forms, " counts=", pv.counts)
	else:
		print("PLANTS none (cards)")
	print("COST tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " frame_ms=", snappedf(ft, 0.01), " mesh_instances=", v3.mesh_instances if v3 != null else -1)
	if A.has("yaws"):
		for ys in str(A["yaws"]).split(","):
			BoardView.set_view(deg_to_rad(float(ys)), float(A.get("tilt", 40.0)))
			b.camera.zoom = Vector2(float(A.get("zz", 8.0)), float(A.get("zz", 8.0)))
			b._cam_to(_tp)
			await _f(25)
			root.get_texture().get_image().save_png(str(A["out"]).replace(".png", "_y%s.png" % ys))
			print("saved yaw ", ys)
		quit(0)
		return
	if A.has("out"):
		root.get_texture().get_image().save_png(str(A["out"]))
		print("saved ", A["out"])
		if A.has("again"):
			await _f(int(A["again"]))
			root.get_texture().get_image().save_png(str(A["out"]).replace(".png", "_b.png"))
	quit(0)


## An order-free hash of every plant MultiMesh (name and instance buffer) under the plants node, tiers or not (the byte-for-byte check).
func _inst_hash(n: Node) -> int:
	var h := 0
	for c in n.get_children():
		if c is MultiMeshInstance3D:
			h ^= (str(c.name).hash() * 31 + hash((c as MultiMeshInstance3D).multimesh.buffer)) & 0x7FFFFFFF
		else:
			h ^= _inst_hash(c)
	return h
