extends SceneTree
## The 3D battle view's scene load by part (2026-11-25, docs/design/art_pipeline.md "The scene's load (as built, 2026-11-25)"; needs a
## window): a custom West town battle like the owner's phone's (seed 81233, about 1,445 men in 26 units, terrain kind 1, woods 15,
## ground 2) or a West field battle with many trees; at each zoom the whole frame's primitives and draw calls (the colour pass and the
## shadow pass apart), then with one part hidden at a time (the difference is the part's load).
##   godot --path . --resolution 1182x450 -s tests/scene_prof.gd -- --quality=high --case=town|field [--size=1182x450]
##     [--zooms=0.2,0.6,1.0,1.7] [--parts] [--list] [--shots=DIR --tag=before --shot-zooms=0.3,1.0,3.0]
##     [--battle] [--cparts] [--running] [--every-frame] [--only=men,shadow:men,hud,overlay] [--level=1 --walls=1 --plan=N --woods=15 --units=13 --men=56]
## One line "SCENE_PROF {json}" per zoom (and per part with --parts).
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const UiScale := preload("res://game/ui_scale.gd")
const CS := preload("res://game/custom/custom_setup.gd")
const CData := preload("res://campaign/cdata.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")

var A := {}
var b
var vp: RID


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


func _setup() -> Dictionary:
	CData.use_pack("west")
	var case_: String = A.get("case", "town")
	var st := CS.default_setup(81233)
	CS.set_pack(st, "west")
	var mp: Dictionary = st["map"]
	var nu := int(A.get("units", 13 if case_ == "town" else 8))
	var men := int(A.get("men", 56))
	var keys := ["musketeers", "w_pikemen", "rodeleros", "buccaneers", "lancers", "musketeers", "pistoleers"]
	for s in 2:
		var units: Array = []
		for k in nu:
			units.append([keys[k % keys.size()], men])
		st["sides"][s]["armies"] = [{"ctrl": "p1" if s == 0 else "ai", "units": units.slice(0, CS.MAX_UNITS)}]
		if units.size() > CS.MAX_UNITS:
			st["sides"][s]["armies"].append({"ctrl": "p1" if s == 0 else "ai", "units": units.slice(CS.MAX_UNITS)})
	if case_ == "town":
		mp["kind"] = "settlement"
		mp["terrain"] = int(A.get("terrain", 1))
		mp["woods"] = int(A.get("woods", 15))
		mp["ground"] = int(A.get("ground", 2))
		mp["level"] = int(A.get("level", 1))
		mp["walls"] = int(A.get("walls", 1))
		if A.has("plan"):
			mp["plan"] = int(A["plan"])
	else:
		mp["kind"] = "field"
		mp["terrain"] = int(A.get("terrain", Terrain.K_ROLLING))
		mp["woods"] = int(A.get("woods", 45))
		mp["ground"] = int(A.get("ground", MapGen.PAL_GREEN))
	return CS.build(st, true)


func _run() -> void:
	var size := Vector2i(1182, 450)
	if A.has("size"):
		size = Vector2i(int(str(A["size"]).get_slice("x", 0)), int(str(A["size"]).get_slice("x", 1)))
	var phone := size.x < 1300 or size.y < 500
	UiScale._dpr_override = 3.0 if phone else 1.0
	UiScale._touch_override = 1 if phone else 0
	DisplayServer.window_set_size(size)
	root.size = size
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	var built := _setup()
	if built.has("error"):
		print("SCENE_PROF_ERROR ", built["error"])
		quit(1)
		return
	b = Battle.new()
	b.scenario_id = "custom"
	b.custom_scenario = built["scenario"]
	b.seed_value = int(built["seed"])
	b.dive = false
	root.add_child(b)
	await _f(30)
	b.sim.ai_sides[0] = 1
	b.sim.ai_sides[1] = 1
	if A.has("battle"):
		b.sim.dep_need = 0   # (the deployment ends at the next step: the frames below are the battle's, not the deployment's)
		b.sim.step()
		b.sim.step()
	for t in int(A.get("ticks", 0)):
		b.sim.step()
	b._set_paused(not A.has("running"))
	b.soldiers.upload()
	b._view_tick()
	b._fit_camera()
	vp = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	if A.has("every-frame"):
		b.overlay.dbg_skip["gate"] = true   # (the overlay redrawn every frame, as before 2026-11-26)
	var v3 = b.view3d
	var n_tr: int = (b.trees.data3d.size() / 16) if b.trees != null else 0
	var centre := _centre()
	print("SCENE_INFO ", JSON.stringify({"case": A.get("case", "town"), "men": b.sim.n, "units": b.sim.n_units, "trees": n_tr,
		"field_m": [v3.field_m.x, v3.field_m.y], "centre_m": [centre.x, centre.y], "build_ms": v3.build_ms,
		"board_verts": (v3.terrain_mi.mesh as ArrayMesh).surface_get_array_len(0) if v3.terrain_mi != null else 0,
		"plants_tiered": v3.plants.tiered if v3.plants != null else false, "shadows": v3.shadows}))
	if A.has("mkdbg"):
		var ov = b.overlay
		var Ic = ov.Icons
		print("MKDBG done=", Array(ov._mk_done).count(1), " units=", b.sim.n_units, " tex=", Ic.marker_tex(ov._icon[0], Color(0.35, 0.6, 1.0), Color.WHITE))
		var tx: Texture2D = Ic.marker_tex(ov._icon[0], Color(0.35, 0.6, 1.0), Color.WHITE)
		tx.get_image().save_png("/home/ggiordano/.cache/sc_perf2b/mk.png")
		print("MKDBG ", tx.get_size(), " ", ov.texture_filter, " ", ov.material)
	if A.has("list"):
		_list(v3)
	if A.has("canvas"):
		_canvas(b, 0)
	var zooms: Array = []
	for z in str(A.get("zooms", "0.2,0.6,1.0,1.7")).split(","):
		zooms.append(float(z))
	if A.has("hudshots"):
		await _hud_shots()
	if A.has("shots"):
		var sz: Array = []
		for z in str(A.get("shot-zooms", "0.3,1.0,3.0")).split(","):
			sz.append(float(z))
		b.hud.visible = false
		for z in sz:
			await _go(z, centre)
			var p := "%s/%s_%s_z%s.png" % [str(A["shots"]), str(A.get("case", "town")), str(A.get("tag", "shot")), str(z)]
			root.get_texture().get_image().save_png(p)
			print("saved ", p)
		b.hud.visible = true
	await _go(float(zooms[0]), centre)
	await _f(30)
	await _measure()   # (a warm-up: the first frames after the build upload buffers)
	for z in zooms:
		await _go(z, centre)
		var all := await _measure()
		all["z"] = z
		all["part"] = "all"
		all["cam_size"] = snappedf(v3.cam_size, 0.1)
		if v3.has_method("scene_counts"):
			all.merge(v3.scene_counts())
		var fg = b.soldiers.figs if b.soldiers != null else null
		all["fig_tier"] = int(fg.tier) + (1 if fg.tiny else 0) if fg != null else -1
		all["fig_tris"] = int(fg.tris_drawn()) if fg != null else 0
		all["man_px"] = snappedf(fg.man_px(), 0.1) if fg != null else 0.0
		print("SCENE_PROF ", JSON.stringify(all))
		if A.has("cparts"):
			await _cparts(z, all)
		if A.has("parts"):
			for part in _parts(v3):
				if A.has("only") and not (part[0] in str(A["only"]).split(",")):
					continue
				var nodes: Array = part[1]
				# (a 3D part is hidden by its layers, not `visible`: the figures stop filling while hidden and the battle is paused)
				var canvas: bool = part[0] == "hud" or part[0] == "overlay"
				var geo: Array = [] if canvas or part[0] == "shadows" else _geoms(nodes)
				var was: Array = []
				for nd in (nodes if canvas or part[0] == "shadows" else geo):
					if part[0] == "shadows":
						was.append(nd.shadow_enabled)
						nd.shadow_enabled = false
					elif canvas:
						was.append(nd.visible)
						nd.visible = false
					elif part[0].begins_with("shadow:"):
						was.append([nd.cast_shadow, nd.layers])
						if nd.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
							nd.layers = 0
						else:
							nd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					else:
						was.append(nd.layers)
						nd.layers = 0
				var m := await _measure()
				var lst: Array = nodes if canvas or part[0] == "shadows" else geo
				for i in lst.size():
					var nd = lst[i]
					if part[0] == "shadows":
						nd.shadow_enabled = was[i]
					elif canvas:
						nd.visible = was[i]
					elif part[0].begins_with("shadow:"):
						nd.cast_shadow = was[i][0]
						nd.layers = was[i][1]
					else:
						nd.layers = was[i]
				var d := {"z": z, "part": part[0], "n": nodes.size()}
				for k in ["prims", "draws", "vis_prims", "vis_draws", "sh_prims", "sh_draws", "cv_draws"]:
					d[k] = int(all[k]) - int(m[k])
				print("SCENE_PROF ", JSON.stringify(d))
	quit(0)


## The canvas's draw calls by part: the overlay's skips, then each child of the HUD hidden in turn (the calls it makes).
func _cparts(z: float, all: Dictionary) -> void:
	var ov = b.overlay
	for k in ["standards", "markers", "selected"]:
		ov.dbg_skip[k] = true
		ov.queue_redraw()
		var m := await _measure()
		ov.dbg_skip.erase(k)
		ov.queue_redraw()
		print("CPART ", JSON.stringify({"z": z, "part": "overlay:" + k, "cv": int(all["cv_draws"]) - int(m["cv_draws"])}))
	if A.has("hudtree"):
		_dump(b.hud, 0, int(A["hudtree"]))
	var m0 := await _measure()
	for nd in _canvas_kids(b.hud, 0):
		var was: bool = nd.visible
		nd.visible = false
		var m := await _measure()
		nd.visible = was
		var dc := int(m0["cv_draws"]) - int(m["cv_draws"])
		if dc != 0:
			print("CPART ", JSON.stringify({"z": z, "part": "hud:" + str(b.hud.get_path_to(nd)), "cls": nd.get_class(), "cv": dc}))


## The HUD and the overlay's pictures (--hudshots=DIR --tag=T --shot-zooms=...): three own units selected, a line preview showing, a unit flashing
## (a hit ring and a floating word), at each zoom, the HUD visible.
func _hud_shots() -> void:
	var mine: Array = []
	for u in b.sim.n_units:
		if b.sim.u_side[u] == b.player_side and mine.size() < 3:
			mine.append(u)
	b._select(mine[0])
	b._toggle_in_selection(mine[1])
	b._toggle_in_selection(mine[2])
	var u0: int = mine[0]
	var p0: Vector2 = b.overlay.to_px(b.sim.u_cx[u0], b.sim.u_cy[u0])
	b.overlay.preview_on = true
	b.overlay.preview_a = p0
	b.overlay.preview_b = p0 + Vector2(500.0, -160.0)
	b.overlay.preview_ok = true
	b.sim.u_hit_t[mine[1]] = b.sim.tick
	b.overlay.flash("Hit", b.overlay.to_px(b.sim.u_cx[mine[1]], b.sim.u_cy[mine[1]]))
	for z in str(A.get("shot-zooms", "0.3,1.0,3.0")).split(","):
		b.camera.zoom = Vector2(float(z), float(z))
		b._cam_to(p0)
		await _f(14)
		b.overlay.flash("Hit", b.overlay.to_px(b.sim.u_cx[mine[1]], b.sim.u_cy[mine[1]]))
		await _f(2)
		var path := "%s/hud_%s_%s_z%s.png" % [str(A["hudshots"]), str(A.get("case", "town")), str(A.get("tag", "shot")), z]
		root.get_texture().get_image().save_png(path)
		print("saved ", path)
	b.overlay.preview_on = false
	await _f(2)


func _dump(n: Node, depth: int, maxd: int) -> void:
	for c in n.get_children():
		if c is CanvasItem and (c as CanvasItem).visible:
			var extra := ""
			if c is Label:
				extra = " text=" + str((c as Label).text).left(24)
			elif c is Button:
				extra = " btn=" + str((c as Button).text).left(24)
			print("HUDNODE ", "  ".repeat(depth), c.get_class(), " ", c.name, " kids=", c.get_child_count(), " ", c.get_script().resource_path.get_file() if c.get_script() != null else "", extra)
			if depth < maxd:
				_dump(c, depth + 1, maxd)


func _canvas_kids(n: Node, depth: int) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is CanvasItem and (c as CanvasItem).visible and depth < 3:
			out.append(c)
			if depth < 2:
				out.append_array(_canvas_kids(c, depth + 1))
	return out


func _centre() -> Vector2:
	var city: Dictionary = (b.sim.map_info as Dictionary).get("city", {})
	var bl: Array = city.get("buildings", [])
	if bl.is_empty() or str(A.get("case", "town")) != "town":
		return b.view3d.field_m * 0.5
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for rr in bl:
		var p := Vector2(float(int(rr[0]) + int(rr[2])), float(int(rr[1]) + int(rr[3]))) * 0.5
		lo = lo.min(p)
		hi = hi.max(p)
	return (lo + hi) * 0.5


func _go(z: float, centre: Vector2) -> void:
	b.camera.zoom = Vector2(z, z)
	b._cam_to(centre * Battle.PX_PER_M)
	await _f(12)


func _measure() -> Dictionary:
	await _f(4)
	var ov = b.overlay
	var d0: Array = [ov.draw_us, ov.draw_n, ov.proc_us, ov.proc_n, b.hud.proc_us, b.hud.proc_n]
	var r := {"prims": 0, "draws": 0, "vis_prims": 0, "vis_draws": 0, "sh_prims": 0, "sh_draws": 0, "cv_draws": 0, "gpu_ms": 0.0, "cpu_ms": 0.0}
	var n := 8
	for i in n:
		await process_frame
		r["prims"] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		if A.has("frames"):
			print("FRAME ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		r["draws"] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		r["vis_prims"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		r["vis_draws"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		r["sh_prims"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		r["sh_draws"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		r["cv_draws"] += RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		r["gpu_ms"] += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		r["cpu_ms"] += RenderingServer.viewport_get_measured_render_time_cpu(vp)
	for k in ["prims", "draws", "vis_prims", "vis_draws", "sh_prims", "sh_draws", "cv_draws"]:
		r[k] = int(r[k]) / n
	r["ov_draw_ms"] = snappedf(float(ov.draw_us - d0[0]) / 1000.0 / n, 0.001)
	r["ov_draws"] = int(ov.draw_n - d0[1])
	r["ov_skipped"] = int(ov.redraws_skipped)
	r["ov_proc_ms"] = snappedf(float(ov.proc_us - d0[2]) / 1000.0 / n, 0.001)
	r["hud_proc_ms"] = snappedf(float(b.hud.proc_us - d0[4]) / 1000.0 / n, 0.001)
	r["gpu_ms"] = snappedf(float(r["gpu_ms"]) / n, 0.01)
	r["cpu_ms"] = snappedf(float(r["cpu_ms"]) / n, 0.01)
	return r


## Every drawing node of the view with its triangles (one pass, every instance) and whether it casts.
func _list(v3) -> void:
	var rows: Array = []
	for nd in _all(v3):
		var t := 0
		var ni := 1
		if nd is MultiMeshInstance3D:
			var mm: MultiMesh = (nd as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null:
				continue
			ni = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			t = ni * _mesh_tris(mm.mesh)
		elif nd is MeshInstance3D:
			if (nd as MeshInstance3D).mesh == null:
				continue
			t = _mesh_tris((nd as MeshInstance3D).mesh)
		else:
			continue
		rows.append([t, str(v3.get_path_to(nd)), ni, int((nd as GeometryInstance3D).cast_shadow), (nd as Node3D).is_visible_in_tree()])
	rows.sort_custom(func(x, y): return int(x[0]) > int(y[0]))
	for r in rows.slice(0, int(A.get("list-n", 60))):
		print("NODE ", JSON.stringify(r))


## The visible canvas items outside the HUD (a draw-call hunt): class, path, children.
func _canvas(n: Node, depth: int) -> void:
	for c in n.get_children():
		if c == b.hud:
			continue
		if c is CanvasItem and not (c as CanvasItem).is_visible_in_tree():
			continue
		if c is CanvasLayer and not (c as CanvasLayer).visible:
			continue
		if c is CanvasItem or c is CanvasLayer or c is SubViewport:
			print("CANVAS ", "  ".repeat(depth), c.get_class(), " ", c.name, " kids=", c.get_child_count(), " ", c.get_script().resource_path if c.get_script() != null else "")
		if depth < 4:
			_canvas(c, depth + 1)


func _mesh_tris(m: Mesh) -> int:
	var t := 0
	if m is ArrayMesh:
		for s in (m as ArrayMesh).get_surface_count():
			var ix: PackedInt32Array = (m as ArrayMesh).surface_get_arrays(s)[Mesh.ARRAY_INDEX] if (m as ArrayMesh).surface_get_format(s) & Mesh.ARRAY_FORMAT_INDEX else PackedInt32Array()
			t += ix.size() / 3 if ix.size() > 0 else (m as ArrayMesh).surface_get_array_len(s) / 3
	return t


func _geoms(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		if n is GeometryInstance3D:
			out.append(n)
		out.append_array(_all(n))
	return out


func _all(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is GeometryInstance3D:
			out.append(c)
		out.append_array(_all(c))
	return out


## The parts hidden one at a time: [name, nodes].
func _parts(v3) -> Array:
	var town_big: Array = []
	var town_small: Array = []
	var kit_meshes: Array = []
	var T3 := load("res://game/town3d.gd")
	for km in v3.kit_meshes:
		for key in km["mmis"]:
			var mi: MultiMeshInstance3D = km["mmis"][key]
			if str(key).begins_with("town:"):
				(town_big if int(T3.tris(str(key).substr(5))) >= 600 else town_small).append(mi)
			else:
				kit_meshes.append(mi)
		for key in km.get("far_sh", {}):
			(town_big if int(T3.tris(str(key).substr(5))) >= 600 else town_small).append(km["far_sh"][key])
		for key in km.get("near", {}):
			var e: Array = km["near"][key]
			var big := int(T3.tris(str(e[0]).substr(5))) >= 600
			(town_big if big else town_small).append(e[2])
			(town_big if big else town_small).append(e[3])
	var kit_cards: Array = []
	for e in v3.kits:
		kit_cards.append(e[1])
	var trees: Array = []
	var small: Array = []
	if v3.plants != null:
		for nd in _all(v3.plants):
			if not (nd is MultiMeshInstance3D):
				continue
			var key := str(nd.get_meta("key", ""))
			if key.begins_with("pl_tuft") or key in ["pl_fern", "pl_reed", "pl_maize", "pl_agave"]:
				small.append(nd)
			else:
				trees.append(nd)
	if v3.tree_mmi != null:
		trees.append(v3.tree_mmi)
	var men: Array = []
	for n in [v3.men_mmi, v3.base_mmi, v3.pr_mmi, v3.ghost_mmi, v3.figures, b.soldiers.figs if b.soldiers != null else null]:
		if n != null:
			men.append(n)
	var other: Array = []
	for n in [v3.camp, v3.bridge, v3.siege, v3.gear_mi, v3.ship_mi, v3.heaps, v3.fx, v3.wx]:
		if n != null:
			other.append(n)
	var casters: Array = []
	for nd in _all(v3):
		if nd is GeometryInstance3D and (nd as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			casters.append(nd)
	var out: Array = [
		["ground", [v3.terrain_mi, v3.get("ground_near"), v3.get("ground_far"), v3.get("ground_whole"), v3.get("terrain_sh_mi"), v3.slab_mi].filter(func(x): return x != null)],
		["table", [v3.table_mi].filter(func(x): return x != null)],
		["town_houses", town_big], ["town_props", town_small], ["kit_meshes", kit_meshes], ["kit_cards", kit_cards],
		["walls", [v3.walls].filter(func(x): return x != null)], ["fort", [v3.fort].filter(func(x): return x != null)],
		["dress", [v3.dress].filter(func(x): return x != null)],
		["trees", trees], ["small_plants", small], ["other", other], ["shadows", [v3.lamp]],
		["shadow:ground", [v3.terrain_mi, v3.get("ground_near"), v3.get("ground_far"), v3.get("ground_whole"), v3.get("terrain_sh_mi")].filter(func(x): return x != null)],
		["shadow:town", town_big + town_small + kit_meshes],
		["shadow:trees", trees],
		["shadow:men", _geoms(men)],
		# (the men last: the figures do not come back from a hide in a paused battle; the HUD and the overlay are the canvas)
		["men", men],
		["hud", [b.hud]], ["overlay", [b.overlay].filter(func(x): return x != null)]]
	return out
