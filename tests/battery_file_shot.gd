extends SceneTree
## A packed battery filing down a town street in the 3D view (windowed; docs/design/battle_sim.md "Batteries in
## streets (as built, 2026-11-20)"): gap_probe --town's street case (the longest way of 4+ waypoints from the
## town's square through a street under 12 m), one battery of side 0 on the square ordered to the street's end, no
## AI, the only enemy far off in a corner. Shots at three moments: in file in the street, at a corner (the file's
## first and last working pieces facing more than 30 degrees apart), at its goal (on arrival and 15 s later).
##   godot --path . --resolution 1280x720 -s tests/battery_file_shot.gd -- --out=DIR [--map=wtown|castrum|ftown|polis]
##       [--type=light_gun] [--seed=11] [--zoom=4.0] [--yaw=0]
## Saves DIR/batt_<map>_<type>_<moment>.png (moments: file, corner, arrive, goal) and prints each piece and its crew.
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const BoardView := preload("res://game/board_view.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024

var out := "user://"
var mp := "wtown"
var tkey := ""
var sd := 11
var zoom := 4.0
var yaw := 0.0
var b


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v.trim_suffix("/") + "/"
		elif a.begins_with("--map="): mp = v
		elif a.begins_with("--type="): tkey = v
		elif a.begins_with("--seed="): sd = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--yaw="): yaw = float(v)
	if tkey == "":
		tkey = "bolt" if mp == "polis" or mp == "castrum" else "light_gun"
	BoardView.force = "3d"
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _town_sc() -> Dictionary:
	match mp:
		"wtown":
			return Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
		"castrum":
			return Scenarios.siege_test(11, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_CASTRUM)
		"polis":
			return Scenarios.siege_test(11, 2, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 1, -1, MapGen.PLAN_POLIS)
		"ftown":
			return Scenarios.west_town(21, 1, 1, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	return {}


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(4)
	var sc := _town_sc()
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	var g := BattleSim.new()
	g.setup(sc.duplicate(true), 1)
	var cs := _street_case(g)
	if cs.is_empty():
		print("SHOT no street case on ", mp)
		quit(1)
		return
	var t := UT.index_of(tkey)
	var a: Vector2i = cs["a"]
	var dst: Vector2i = cs["b"]
	var w_m: int = sc["width_m"]
	var h_m: int = sc["height_m"]
	var foe_x := 15 if a.x / M > w_m / 2 else w_m - 15
	var foe_y := 15 if a.y / M > h_m / 2 else h_m - 15
	sc["equip"] = []
	sc["orders"] = []
	sc["units"] = [Scenarios.unit(0, t, UT.size_of(t), a.x / M, a.y / M, int(cs["face"])),
		Scenarios.unit(1, UT.index_of("javelin" if mp == "polis" or mp == "castrum" else "buccaneers"), 10, foe_x, foe_y, 0)]
	b = Battle.new()
	b.custom_scenario = sc
	b.seed_value = sd
	b.dive = false
	root.add_child(b)
	await _frames(40)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	var s = b.sim
	if mp == "ftown" and s.n_gates > 0 and s.g_state[0] != BattleSim.GATE_OPEN:
		s.g_state[0] = BattleSim.GATE_OPEN
		s._gate_cells(0)
	BoardView.set_view(deg_to_rad(yaw), BoardView.elev_deg)
	var pts: Array = cs["way"]["pts"]
	print("SHOT %s %s from %d,%d to %d,%d way %d m, %d waypoints, narrowest %d m: %s" % [mp, tkey, a.x / M, a.y / M, dst.x / M, dst.y / M,
		int(cs["way"]["len"]), pts.size(), int(cs["way"]["nar"]), str(pts.map(func(p): return "%d,%d" % [p.x / M, p.y / M]))])
	s.queue_order(BattleSim.make_move_order(s.tick + 2, 0, dst.x, dst.y, int(cs["face"]), s.files_of(0) * UT.stat(t, "file_sp"), 0))
	var t0: int = s.tick
	var esp: int = s.t_fsp[t]
	var done := {}
	var arrive := -1
	var lim: int = int(cs["way"]["len"]) * M / maxi(s.t_walk[t], 1) * 3 + 600
	while s.tick - t0 < lim:
		s.step()
		var rel: int = s.tick - t0
		if rel % 5 != 0:
			continue
		var e0: int = s.u_eng0[0]
		var ne: int = s.u_neng[0]
		var nf: int = s._eng_files(0)
		var strung := nf < ne
		var dmax := 0
		for k in ne:
			if s.e_state[e0 + k] != BattleSim.E_OK:
				continue
			dmax = maxi(dmax, FM.approx_len(s.e_x[e0 + k] - s.u_ax[0], s.e_y[e0 + k] - s.u_ay[0]))
		var df := 0
		for k in ne:
			for k2 in ne:
				if s.e_state[e0 + k] == BattleSim.E_OK and s.e_state[e0 + k2] == BattleSim.E_OK:
					df = maxi(df, absi(((s.e_face[e0 + k] - s.e_face[e0 + k2] + FM.ANGLE_MASK / 2 + 1) & FM.ANGLE_MASK) - FM.ANGLE_MASK / 2 - 1))
		var gone := FM.approx_len(s.u_ax[0] - a.x, s.u_ay[0] - a.y)
		if not done.has("file") and strung and dmax >= esp * (ne - 1) * 3 / 4 and gone >= 25 * M and df < 64:
			done["file"] = rel
			await _shot("file", rel)
		elif done.has("file") and not done.has("corner") and df >= (FM.ANGLE_MASK + 1) / 12:
			done["corner"] = rel
			await _shot("corner", rel)
		if arrive < 0 and rel > 20 and s.u_order[0] == BattleSim.O_NONE:
			arrive = rel
			done["arrive"] = rel
			await _shot("arrive", rel)
		if arrive >= 0 and rel - arrive >= 150:
			await _shot("goal", rel)
			break
	print("SHOT moments ", done, " limit ", lim)
	BoardView.force = ""
	quit(0)


func _shot(moment: String, rel: int) -> void:
	var s = b.sim
	s.prev_x = s.pos_x.duplicate()
	s.prev_y = s.pos_y.duplicate()
	if "e_px" in s:
		s.e_px = s.e_x.duplicate()
		s.e_py = s.e_y.duplicate()
	b._acc = 0.0
	b.soldiers.upload()
	var e0: int = s.u_eng0[0]
	var cx := 0.0
	var cy := 0.0
	var n := 0
	var desc := ""
	for k in s.u_neng[0]:
		var e: int = e0 + k
		cx += float(s.e_x[e])
		cy += float(s.e_y[e])
		n += 1
		desc += " e%d %.1f,%.1f face %d st %d crew %d;" % [k, s.e_x[e] / float(M), s.e_y[e] / float(M), s.e_face[e] * 360 / (FM.ANGLE_MASK + 1), s.e_state[e], s.e_crew[e]]
	var c := Vector2(cx, cy) / float(maxi(n, 1)) / float(M)
	b.camera.zoom = Vector2(zoom, zoom)
	b._cam_to(c * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	await _frames(8)
	var f := "%sbatt_%s_%s_%s.png" % [out, mp, tkey, moment]
	root.get_texture().get_image().save_png(f)
	var far := 0.0
	var bq: int = s.u_slot_base[0]
	for q: int in s.u_alive[0]:
		var i: int = s.slot_soldier[bq + q]
		var best := 1 << 40
		for k in s.u_neng[0]:
			best = mini(best, FM.approx_len(s.pos_x[i] - s.e_x[e0 + k], s.pos_y[i] - s.e_y[e0 + k]))
		far = maxf(far, best / float(M))
	print("SHOT saved %s t %.1f s anchor %.1f,%.1f face %d nf %d order %d depl %d farthest crewman from a piece %.1f m;%s" % [f, rel / 10.0,
		s.u_ax[0] / float(M), s.u_ay[0] / float(M), s.u_face[0] * 360 / (FM.ANGLE_MASK + 1), s._eng_files(0), s.u_order[0], s.u_depl[0], far, desc])


## gap_probe --town's street case (the same search, copied).
func _street_case(sim) -> Dictionary:
	var sp := _spots(sim, 8)
	if sp.is_empty():
		return {}
	var cx := 0
	var cy := 0
	for p in sp:
		cx += p.x / 64
		cy += p.y / 64
	cx = cx / sp.size() * 64
	cy = cy / sp.size() * 64
	var sq := Vector2i(-1, -1)
	for r in [16, 14, 12, 10]:
		var best := 1 << 40
		for p in _spots(sim, r):
			var d := FM.approx_len(p.x - cx, p.y - cy)
			if d < best:
				best = d
				sq = p
		if sq.x >= 0:
			break
	if sq.x < 0:
		return {}
	var bestw := {}
	var bestn := 0
	for p in sp:
		var d := FM.approx_len(p.x - sq.x, p.y - sq.y) / M
		if d < 50 or d > 140 or (p.x / M) % 8 != 0 or (p.y / M) % 8 != 0:
			continue
		var w := _way(sim, sq, p)
		if not w["ok"] or int(w["nar"]) >= 12:
			continue
		var n: int = (w["pts"] as Array).size()
		if n > bestn or (n == bestn and int(w["len"]) > int(bestw.get("len", 0))):
			bestn = n
			bestw = w
			bestw["b"] = p
	if bestn < 4:
		return {}
	return {"a": sq, "b": bestw["b"], "way": bestw, "face": FM.atan2_a(bestw["b"].y - sq.y, bestw["b"].x - sq.x)}


func _spots(sim, r: int) -> Array:
	var res: Array = []
	var w: int = sim.ob_w
	var h: int = sim.ob_h
	for y in range(8, h * 2 - 8, 4):
		for x in range(8, w * 2 - 8, 4):
			if not _clear(sim, x * M, y * M, r):
				continue
			var near := false
			for dy in range(-30, 31, 6):
				for dx in range(-30, 31, 6):
					if not near and sim.obs_kind((x + dx) * M, (y + dy) * M) == MapGen.C_BUILDING:
						near = true
			if near:
				res.append(Vector2i(x * M, y * M))
	return res


func _clear(sim, x: int, y: int, r: int) -> bool:
	for j in range(-r, r + 1, 2):
		for i in range(-r, r + 1, 2):
			if i * i + j * j <= r * r and (sim.nav_at(x + i * M, y + j * M) & MapGen.NAV_GROUND) == 0:
				return false
	return true


func _width(sim, x: int, y: int, c: int, s: int) -> int:
	var fl := 0
	while fl < 20 and (sim.nav_at(x + s * (fl + 1) * M / FM.TRIG_ONE, y - c * (fl + 1) * M / FM.TRIG_ONE) & MapGen.NAV_GROUND) != 0:
		fl += 1
	var fr := 0
	while fr < 20 and (sim.nav_at(x - s * (fr + 1) * M / FM.TRIG_ONE, y + c * (fr + 1) * M / FM.TRIG_ONE) & MapGen.NAV_GROUND) != 0:
		fr += 1
	return fl + fr + 1


func _way(sim, a: Vector2i, bb: Vector2i) -> Dictionary:
	var r: PackedInt32Array = sim.route_to(a.x, a.y, bb.x, bb.y)
	var pts: Array = [a]
	for k in range(0, r.size(), 2):
		pts.append(Vector2i(r[k], r[k + 1]))
	if pts[pts.size() - 1] != bb:
		pts.append(bb)
	var ln := 0
	var nar := 99
	for k in pts.size() - 1:
		var p: Vector2i = pts[k]
		var q: Vector2i = pts[k + 1]
		var d := FM.approx_len(q.x - p.x, q.y - p.y)
		ln += d
		if d <= 0:
			continue
		var c := (q.x - p.x) * FM.TRIG_ONE / d
		var s := (q.y - p.y) * FM.TRIG_ONE / d
		for tt in range(2 * M, d - 2 * M, 2 * M):
			var x := p.x + (q.x - p.x) * tt / d
			var y := p.y + (q.y - p.y) * tt / d
			if (sim.nav_at(x, y) & MapGen.NAV_GROUND) == 0:
				continue
			nar = mini(nar, _width(sim, x, y, c, s))
	return {"pts": pts, "len": ln / M, "nar": nar, "ok": r.size() > 0}
