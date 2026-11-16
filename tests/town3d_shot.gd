extends SceneTree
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
func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = a
		if s.begins_with("--"):
			var kv := s.substr(2).split("=", true, 1)
			A[kv[0]] = kv[1] if kv.size() > 1 else "1"
	BoardView.force = str(A.get("view", "3d"))   # (--view=top|oblique: the 2D views, to prove a 3D-only change leaves them alone)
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
	if A.has("seed"):
		city["seed"] = cseed   # (the campaign's own city seed names the region for the nation rule; --seed gives the old hashed one)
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
	if A.has("sc"):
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
	if A.has("info") or true:
		var bl: Array = city.get("buildings", [])
		var lo := Vector2(1e9, 1e9)
		var hi := Vector2(-1e9, -1e9)
		for rr in bl:
			var p := Vector2(float(int(rr[0]) + int(rr[2])), float(int(rr[1]) + int(rr[3]))) * 0.5
			lo = lo.min(p)
			hi = hi.max(p)
		print("FIELD ", b.sim.field_w / 1024, "x", b.sim.field_h / 1024, " BLD n=", bl.size(), " bbox ", lo, hi, " gates=", city.get("gates", []), " towers=", (city.get("towers", []) as Array).size(), " pieces=", (city.get("pieces", []) as Array).size())
		print("GATES ", city.get("gates", []))
		print("TOWERS ", city.get("towers", []).slice(0, 8))
		print("PIECES ", city.get("pieces", []))
		print("PROPS ", (city.get("props", []) as Array).slice(0, 12))
		print("FORT ", (city.get("fort", {}) as Dictionary).keys())
		var kinds := {}
		for rr in bl:
			kinds[int(rr[4])] = int(kinds.get(int(rr[4]), 0)) + 1
		print("KINDS ", kinds)
		var stk := []
		for rr in bl:
			if int(rr[4]) == 16 and stk.size() < 400:
				stk.append(Vector2(float(int(rr[0]) + int(rr[2])), float(int(rr[1]) + int(rr[3]))) * 0.5)
		if stk.size() > 0:
			print("STAKES n=", stk.size(), " first ", stk[0], " mid ", stk[stk.size() / 2], " last ", stk[stk.size() - 1])
		var wp: Array = city.get("poly", [])
		print("POLY n=", wp.size() / 2, " first ", wp.slice(0, 8), " t=", city.get("t"), " pp=", city.get("pp"), " wall_h_m=", city.get("wall_h_m"), " palisade=", city.get("palisade"))
		var bk := {}
		for rr in bl:
			var kk := str(int(rr[4]))
			if not bk.has(kk): bk[kk] = Vector2(float(int(rr[0]) + int(rr[2])), float(int(rr[1]) + int(rr[3]))) * 0.5
		print("KINDPOS ", bk)
		print("AGORA ", city.get("agora", city.get("plaza", [])))
		if b.view3d != null:
			for ch in b.view3d.get_children():
				if ch is MultiMeshInstance3D and (str(ch.name).contains("kit3d_") or str(ch.name).contains("town3d_")) and ch.multimesh.instance_count > 0:
					print("MM ", ch.name, " ", ch.multimesh.instance_count)
	if A.has("zoom") or A.has("z"):
		var c := b.get_viewport_rect().size * 0.5
		b._zoom_at(c, float(A.get("z", A.get("zoom", 1.0))) / b.camera.zoom.x)
	if A.has("cam"):
		var cs := str(A["cam"]).split(",")
		b._cam_to(Vector2(float(cs[0]), float(cs[1])) * Battle.PX_PER_M)
	b.hud.visible = false
	await _f(20)
	if A.has("find"):
		for km in b.view3d.kit_meshes:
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
	var t0 := Time.get_ticks_usec()
	await _f(60)
	var ft := float(Time.get_ticks_usec() - t0) / 60000.0
	var v3 = b.view3d
	print("COST tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " frame_ms=", snappedf(ft, 0.01), " mesh_instances=", v3.mesh_instances if v3 != null else -1)
	if A.has("out"):
		root.get_texture().get_image().save_png(str(A["out"]))
		print("saved ", A["out"])
	quit(0)
