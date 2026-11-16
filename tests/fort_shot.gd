extends SceneTree
## Fort look shots (2026-11-15; the town survey shot script): a campaign town's battle map in the 3D view.
##  --pack=west|rome --key=REGION --level=N --walls=N --owner=FACTIONKEY --haven --old --out=PATH
##  --z=ZOOM --cam=x_m,y_m --yaw=DEG --tilt=DEG --size=WxH --info --ticks=N --fort=1 (custom fortified-camp not used)
##  --gate=open|broken (every gate) --breach=x,y (rubble over a 14 x 10 m patch of wall there) --bench=N (frame time over N frames, vsync off) --nomen (soldiers and overlay hidden)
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
const BattleSim := preload("res://sim/battle_sim.gd")
var A := {}
func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = a
		if s.begins_with("--"):
			var kv := s.substr(2).split("=", true, 1)
			A[kv[0]] = kv[1] if kv.size() > 1 else "1"
	BoardView.force = "3d"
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
	if A.has("zoom") or A.has("z"):
		var c := b.get_viewport_rect().size * 0.5
		b._zoom_at(c, float(A.get("z", A.get("zoom", 1.0))) / b.camera.zoom.x)
	if A.has("cam"):
		var cs := str(A["cam"]).split(",")
		b._cam_to(Vector2(float(cs[0]), float(cs[1])) * Battle.PX_PER_M)
	b.hud.visible = false
	if A.has("nomen"):
		b.soldiers.visible = false
		b.overlay.visible = false
	if A.has("gate"):
		var gs := BattleSim.GATE_OPEN if str(A["gate"]) == "open" else BattleSim.GATE_BROKEN
		for g in b.sim.n_gates:
			b.sim.g_state[g] = gs
	if A.has("breach"):
		var bc := str(A["breach"]).split(",")
		var sim = b.sim
		var cx := int(float(bc[0]) / 2.0)
		var cy := int(float(bc[1]) / 2.0)
		var nb := 0
		for dy in range(-5, 6):
			for dx in range(-7, 8):
				var ci: int = (cy + dy) * sim.ob_w + (cx + dx)
				if ci >= 0 and ci < sim.obs.size() and (int(sim.obs[ci]) == MapGen.C_WALL or int(sim.obs[ci]) == MapGen.C_WALL + 1):
					sim.obs[ci] = MapGen.C_RUBBLE
					nb += 1
		print("BREACH cells ", nb, " obs at centre ", sim.obs[cy * sim.ob_w + cx])
		sim.rub_n += 1
	if A.has("gate") or A.has("breach"):
		b._view_tick()
	await _f(20)
	if A.has("bench"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		await _f(10)
		var n := int(A["bench"])
		var t0 := Time.get_ticks_usec()
		for i in n:
			await process_frame
		print("FRAME_MS %.3f over %d frames" % [float(Time.get_ticks_usec() - t0) / 1000.0 / float(n), n])
	if A.has("out"):
		root.get_texture().get_image().save_png(str(A["out"]))
		print("saved ", A["out"])
	quit(0)
