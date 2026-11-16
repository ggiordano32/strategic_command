extends SceneTree
## Ground shot (2026-11-16, from the survey's shot script): a campaign town's or a field's battle map in the 3D view, for the ground pass.
##  extra: --view=top|oblique (the flat views) --crown=0 (crown_discs 0.0 on the board) --march=N (N sim seconds of the armies moving, tracks stamped)
##  the game's own flags work too: --no-ground2 --quality=low --weather=rain --no-tracks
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
	BoardView.force = str(A.get("view", "3d"))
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
	if A.has("lay"):
		print("LAY keys ", city.keys())
		print("LAY poly ", city.get("poly", []), " cit ", city.get("cit", {}), " fort ", city.get("fort", {}), " inner ", city.get("inner", []))
		var CDraw := load("res://game/city_draw.gd")
		var pf: Array = (CDraw.plan_surround(b.sim) as Dictionary).get("fields", [])
		print("LAY surround fields ", pf.size(), " ", str(pf.slice(0, 12)))
		print("LAY lay.fields ", str((city.get("fields", []) as Array).slice(0, 12)))
		print("LAY pieces ", str(city.get("pieces", [])).substr(0, 600))
	var bl: Array = city.get("buildings", [])
	print("BLD n=", bl.size(), " first ", bl.slice(0, 3))
	print("TREES count=", b.trees.count, " cover=", b.trees.cover_count, " v3d_mm=", (b.view3d.tree_mmi.multimesh.instance_count if b.view3d != null and b.view3d.tree_mmi != null else -1))
	print("BUILDINGS_ALL ", str(bl.map(func(r): return [(int(r[0])+int(r[2]))/2, (int(r[1])+int(r[3]))/2]).slice(0, 400)) if A.has("blds") else "")
	if A.has("zoom") or A.has("z"):
		var c := b.get_viewport_rect().size * 0.5
		b._zoom_at(c, float(A.get("z", A.get("zoom", 1.0))) / b.camera.zoom.x)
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
	if A.has("crown") and b.view3d != null and b.view3d.terrain_mat != null:
		b.view3d.terrain_mat.set_shader_parameter("crown_discs", float(A["crown"]))
	if b.view3d != null and b.view3d.terrain_mat != null:
		var tm: ShaderMaterial = b.view3d.terrain_mat
		print("G2 ground2=", tm.get_shader_parameter("ground2"), " streets=", tm.get_shader_parameter("g2_streets"), " plaza=", tm.get_shader_parameter("plaza_m"), " tone=", tm.get_shader_parameter("street_tone"), " paved=", tm.get_shader_parameter("st_paved"))
	if A.has("marksinfo") and b.tracks != null and b.tracks.vp != null:
		var mi: Image = b.tracks.vp.get_texture().get_image()
		var cnt := [0, 0, 0, 0]
		var mx := Vector3.ZERO
		for yy in mi.get_height():
			for xx in mi.get_width():
				var pc := mi.get_pixel(xx, yy)
				mx = Vector3(maxf(mx.x, pc.r), maxf(mx.y, pc.g), maxf(mx.z, pc.b))
				var sm := pc.r + pc.g + pc.b
				if sm > 0.0:
					cnt[0] += 1
				if sm > 0.01:
					cnt[1] += 1
				if sm > 0.1:
					cnt[2] += 1
				if sm > 0.3:
					cnt[3] += 1
		var mn := mi.get_pixel(5, 5)
		print("MARKS px55=", mn, " px mid=", mi.get_pixel(600, 600), " px2=", mi.get_pixel(321, 77))
		print("MARKS size=", mi.get_size(), " max=", mx, " >0 ", cnt[0], " >.01 ", cnt[1], " >.1 ", cnt[2], " >.3 ", cnt[3], " stamps=", b.tracks.stamps)
	if A.has("dbg") and b.view3d != null and b.view3d.terrain_mat != null:
		b.view3d.terrain_mat.set_shader_parameter("g2_dbg", 1.0)
	if A.has("march"):
		b.sim.ai_sides[1] = 1
		for k in int(A["march"]):
			for t in 10:
				b.sim.step()
			if b.tracks != null:
				b.tracks.stamp(1)
			await process_frame
		b.soldiers.upload()
		b._view_tick()
		if not A.has("cam"):
			# look where the first unit of side 0 stands after its march
			var best := Vector2.ZERO
			for u in b.sim.n_units:
				if b.sim.u_alive[u] > 0:
					best = Vector2(b.sim.u_cx[u], b.sim.u_cy[u]) / 1024.0
					break
			print("MARCHCAM ", best, " stamps ", b.tracks.stamps if b.tracks != null else -1)
			b._cam_to(best * Battle.PX_PER_M)
	if A.has("nomen"):
		if b.overlay != null:
			b.overlay.visible = false
		for mm in ([b.view3d.men_mmi, b.view3d.base_mmi, b.view3d.ghost_mmi, b.view3d.pr_mmi] if b.view3d != null else []):
			if mm != null:
				mm.visible = false
		for ch in b.get_children():
			if ch is CanvasItem and ch != b.view3d and not (ch is SubViewport):
				pass
	await _f(20)
	if A.has("find"):
		for km in (b.view3d.kit_meshes if b.view3d != null else []):
			for key in km["mmis"]:
				if str(key).contains(str(A["find"])):
					var mm: MultiMesh = (km["mmis"][key] as MultiMeshInstance3D).multimesh
					for j in mm.instance_count:
						print("FIND ", key, " ", mm.get_instance_transform(j).origin)
	var kt := 0
	for km in (b.view3d.kit_meshes if b.view3d != null else []):
		for key in km["mmis"]:
			var mm2: MultiMesh = (km["mmis"][key] as MultiMeshInstance3D).multimesh
			kt += mm2.instance_count * (mm2.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3
	print("KITTRIS (one pass, the kit's meshes) ", kt)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(10)
	# frame time: chunks of 100 frames, the minimum chunk (the desktop's noise is above 1 ms on a 60-frame mean)
	var ft := 1e9
	var chunks: Array = []
	for ck in int(A.get("chunks", 1)):
		var t0 := Time.get_ticks_usec()
		await _f(100 if A.has("chunks") else 60)
		var cf := float(Time.get_ticks_usec() - t0) / (100000.0 if A.has("chunks") else 60000.0)
		chunks.append(snappedf(cf, 0.01))
		ft = minf(ft, cf)
	chunks.sort()
	if A.has("chunks"):
		print("CHUNKS ", chunks)
	var v3 = b.view3d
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
	quit(0)
