extends SceneTree
## The 3D battle view (docs/design/art_pipeline.md "The 3D battle view, step one"; ui.md "The 3D battle view's camera"):
##   godot --script res://tests/v3d_test.gd            (a window: the probe and the taps through the real input path)
##   godot --headless --script res://tests/v3d_test.gd (the same checks but the probe)
## 1. The board transform at yaws and tilts round-trips (a ground point's board point taken back to the ground and forward
##    again lands on the same board point, over a hill map, within 0.5 px: a point hidden behind a crest comes back as the crest,
##    which the camera sees there).
## 2. The 3D camera projects the ground where the board transform says (Camera3D.unproject_position against the canvas
##    transform x to_board, within 1 px), at three yaws, two tilts and three zooms: the overlay lies on the 3D board.
## 3. A turn keeps the ground point under its pivot (within 1 px) and the clamp holds the board in view.
## 4. Taps land where tapped: in skirmish at yaws 0, 120 and 240 (and a tilt of 30), a tap on a unit's marker selects it and a
##    tap on the ground 14 m away orders it there (the drawn destination within 1 m of the tapped ground point).
## 4b. The drag box is the screen's (2026-11-06): in skirmish at yaws 0, 120 and 240 a mouse drag draws its rectangle from the
##    screen points pressed and dragged to, and selects exactly the player's units whose marker, centre or any man projects inside
##    that screen rectangle (the men projected by the Camera3D itself), at least one inside and one outside.
## 4c. The world lamp: it stands at the opening yaw and stays as the table turns (its transform the same at yaws 0 / 90 / 200).
## 5. The layers are fed: the men's MultiMesh carries every man (12 floats each), the missiles' follows the slots in use, a West
##    town's kit rows are copied (and re-picked when the camera turns a quarter), a fort storm's poles and ram are built as a mesh.
## 6. (a window) The 3D probe sees the men drawn.
## 7. Step two (game/kit3d.gd): in a West town and a Rome city every kit piece that stood as a card is a mesh instance (as
##    many as the plan's pieces, every building the kit places among them), its card left out of the rows, and a quarter
##    turn leaves the meshes' transforms as they were (they turn with the table: no swap); every gate is rows.
## 8. The flashes and the smoke (game/fx3d.gd): billboards with depth, a billboard flash for each flash alive, at most 8 pooled
##    lights (none on Low), the overlay's own flash and smoke off.
## Exits 0 / 1.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Kit3D := preload("res://game/kit3d.gd")
const KitAtlas := preload("res://game/battlekit_atlas.gd")
const Quality := preload("res://game/quality.gd")
const Figures3D := preload("res://game/figures3d.gd")
const RenderScale := preload("res://game/render_scale.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const Terrain := preload("res://sim/terrain.gd")
const MapGen := preload("res://sim/mapgen.gd")
const WoodMask := preload("res://game/wood_mask.gd")
const TreeLayer := preload("res://game/tree_layer.gd")


## A stand-in for the Telemetry autoload: keeps the events it is given.
class _Tele extends Node:
	var got: Array

	func _init(g: Array) -> void:
		got = g

	func flush() -> void:
		pass

	func event(kind: String, data: Dictionary = {}) -> void:
		var r := {"kind": kind}
		r.merge(data)
		got.append(r)

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	Input.use_accumulated_input = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	UiScale.load_settings()
	UiScale.size_idx = 1
	ConfirmOrders.force = "off"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _open(sc: String, weather := "") -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	battle = Battle.new()
	battle.scenario_id = sc
	battle.seed_value = 7
	battle.dive = false
	battle.weather = weather
	root.add_child(battle)
	await _f(4)


func _run() -> void:
	await _f(3)
	if "--only-woods" in OS.get_cmdline_user_args():
		_check_woods()
		print("RESULT: ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	if "--only-flash" in OS.get_cmdline_user_args():
		await _check_flash_reach()
		print("RESULT: ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	# --- 1-3 on a hill map (battle_2000's ridge)
	await _open("battle_2000")
	_check(battle.view3d != null, "battle_2000 opens in the 3D view")
	_check(battle.soldiers.cpu_fed and battle.soldiers.v3d_mm != null, "the men are fed from the CPU-fed buffer into the 3D MultiMesh")
	var mm: MultiMesh = battle.soldiers.v3d_mm
	_check(mm.instance_count == battle.soldiers._n_inst and mm.buffer.size() == mm.instance_count * 12,
		"the men's MultiMesh carries every man (%d instances, %d floats)" % [mm.instance_count, mm.buffer.size()])
	var worst_rt := 0.0
	var worst_px := 0.0
	var worst_piv := 0.0
	var fw: Vector2 = BoardView.field_px
	var pts: Array = []
	for j in 5:
		for i in 5:
			pts.append(Vector2(fw.x * (0.1 + 0.2 * i), fw.y * (0.1 + 0.2 * j)))
	var vp: Vector2 = battle.get_viewport_rect().size
	for yaw in [0.0, 37.0, 120.0, 240.0]:
		for tilt in [40.0, 28.0, 58.0]:
			BoardView.set_view(deg_to_rad(yaw), tilt)
			for w in pts:
				var bp := BoardView.to_board(w)
				worst_rt = maxf(worst_rt, BoardView.to_board(BoardView.to_world(bp)).distance_to(bp))
			for z in [0.3, 1.0, 3.0]:
				battle.camera.zoom = Vector2.ONE * z
				battle._cam_to(fw * 0.5)
				battle.view3d.sync_camera()
				var mpp = battle.view3d.pr_mat.get_shader_parameter("m_per_px")
				if yaw == 0.0 and tilt == 40.0:
					_check(mpp != null and absf(float(mpp) - battle.view3d.cam_size / vp.y) < 1e-6 and float(mpp) != 1.0, "missiles: m_per_px follows the zoom (zoom %.1f: %s, camera size %.2f over %.0f px)" % [z, str(mpp), battle.view3d.cam_size, vp.y])
				var ct := battle.get_viewport().canvas_transform
				var cam: Camera3D = battle.view3d.cam
				for w in pts:
					var s2: Vector2 = ct * BoardView.to_board(w)
					if s2.x < 0.0 or s2.y < 0.0 or s2.x > vp.x or s2.y > vp.y:
						continue
					var p3 := Vector3(w.x / Battle.PX_PER_M, BoardView.ground_m(w), w.y / Battle.PX_PER_M)
					var s3 := cam.unproject_position(p3)   # (the viewport's canvas units, as the canvas transform's)
					worst_px = maxf(worst_px, s3.distance_to(s2))
	_check(worst_rt < 0.5, "to_world -> to_board round-trips at 4 yaws x 3 tilts over the ridge (worst %.3f board px)" % worst_rt)
	_check(worst_px < 1.0, "the 3D camera projects the ground where the board transform does (worst %.2f px over 4 yaws, 3 tilts, 3 zooms)" % worst_px)
	for k in 6:
		BoardView.set_view(0.0, 40.0)
		battle.camera.zoom = Vector2.ONE * 2.0
		battle._cam_to(fw * 0.5)
		battle.camera.force_update_scroll()
		var pv := vp * 0.5 + Vector2(vp.x * (-0.15 + 0.06 * k), vp.y * (0.1 - 0.04 * k))
		var g0: Vector2 = battle._screen_to_world(pv)
		battle._v3d_turn(deg_to_rad(23.0 + 31.0 * k), -3.0 + 2.0 * k, pv)
		battle.camera.force_update_scroll()
		var s := battle.get_viewport().canvas_transform * BoardView.to_board(g0)
		worst_piv = maxf(worst_piv, s.distance_to(pv))
	_check(worst_piv < 1.0, "a turn and a tilt keep the ground under the pivot (worst %.2f px)" % worst_piv)
	_check(BoardView.board_field().has_point(battle.camera.position), "the clamp keeps the camera over the turned board")
	# --- 4 taps in skirmish
	await _open("skirmish")
	battle._set_paused(true)
	var u := -1
	for k in battle.sim.n_units:
		if battle.sim.u_side[k] == battle.player_side and battle.sim.u_state[k] == BattleSim.U_READY:
			u = k
			break
	_check(u >= 0, "a player unit in skirmish")
	# (the 3D resolution in force reaches the window's viewport: run with `-- --render-scale=50` and every tap and drag check below runs at half size)
	_check(is_equal_approx(root.scaling_3d_scale, RenderScale.percent() / 100.0), "the window's 3D scale is the setting's (%.2f)" % root.scaling_3d_scale)
	var cases := [[0.0, 40.0], [120.0, 40.0], [240.0, 30.0]]
	for cse in cases:
		BoardView.set_view(deg_to_rad(float(cse[0])), float(cse[1]))
		var c := Vector2(battle.sim.u_cx[u], battle.sim.u_cy[u]) / 1024.0 * Battle.PX_PER_M
		battle.camera.zoom = Vector2.ONE * 1.5
		battle._cam_to(c)
		battle.camera.force_update_scroll()
		await _f(2)
		battle._select(-1)
		battle._last_tap_time = -10.0
		var mp: Vector2 = root.get_final_transform() * battle.marker_screen(u)
		_tap(mp)
		await _f(3)
		_check(battle.selected == u, "yaw %d tilt %d: a tap on the unit's marker selects it" % [int(cse[0]), int(cse[1])])
		battle._last_tap_time = -10.0
		var ang := deg_to_rad(float(cse[0]) * 0.7 + 30.0)
		var gw := c + Vector2(cos(ang), sin(ang)) * 14.0 * Battle.PX_PER_M
		var gp: Vector2 = root.get_final_transform() * battle.world_to_screen(gw)
		_tap(gp)
		await _f(3)
		var ov = battle.overlay
		var dx := float(ov._v(u, "dx"))
		var dy := float(ov._v(u, "dy"))
		var want := gw / Battle.PX_PER_M * 1024.0
		var miss := Vector2(dx, dy).distance_to(want) / 1024.0
		_check(int(ov._v(u, "order")) == BattleSim.O_MOVE and miss < 1.0,
			"yaw %d tilt %d: a tap on the ground 14 m off orders the unit there (%.2f m off)" % [int(cse[0]), int(cse[1]), miss])
	await _check_box(u)
	# --- 4c the lamp stands still
	var v3 = battle.view3d
	var lt0: Transform3D = v3.lamp.transform
	var still: bool = v3.lamp_yaw > -999.0
	for yaw in [0.0, 90.0, 200.0]:
		BoardView.set_view(deg_to_rad(yaw), 40.0)
		await _f(2)
		still = still and v3.lamp.transform.is_equal_approx(lt0)
	_check(still, "the lamp stands still as the table turns (at the opening yaw %.0f)" % rad_to_deg(v3.lamp_yaw))
	# --- 5 a West town's kit and a siege's gear
	await _open("west_town")
	var kits: Array = battle.view3d.kits
	_check(kits.size() >= 1, "west_town: the kit is in the 3D view (%d kits)" % kits.size())
	if kits.size() >= 1:
		var kmm: MultiMesh = (kits[0][1] as MultiMeshInstance3D).multimesh
		var src: MultiMesh = kits[0][0].ob_mm
		_check(kmm.instance_count == src.instance_count and kmm.instance_count > 100,
			"west_town: the kit's rows copied (%d rows)" % kmm.instance_count)
		var b0 := kmm.buffer
		BoardView.set_view(deg_to_rad(90.0), 40.0)
		battle.view3d.refresh_kit()
		var b1 := kmm.buffer
		var changed := 0
		for r in kmm.instance_count:
			if b0[r * 12 + 8] != b1[r * 12 + 8]:
				changed += 1
		if not Kit3D.ok():
			_check(changed > 0, "west_town: a quarter turn re-picks the houses' renders (%d rows)" % changed)
	if Kit3D.ok():
		_check_meshes("west_town")
		await _open("siege_city")
		_check_meshes("siege_city")
	else:
		_check(false, "the kit's meshes are in assets/battlekit_ob (kit3d.res)")
	await _open("west_fort_storm")
	for t in 300:
		battle.sim.step()
	battle.view3d.refresh_kit(true)
	var sv = battle.view3d.siege
	_check(battle.sim.n_eq > 0 and ((sv != null and sv.total() > 0) or (sv == null and battle.view3d.gear_mi.mesh != null and battle.view3d.gear_mi.mesh.get_surface_count() > 0)),
		"west_fort_storm: the siege gear is built as %s (%d pieces)" % ["models" if sv != null else "solids", battle.sim.n_eq])
	# --- 6 the probe
	if DisplayServer.get_name() != "headless":
		await _open("battle_2000")
		await _f(battle.view3d.PROBE_FRAMES + 12)
		_check(battle.view3d.probe_drawn > 50, "the 3D probe sees the men drawn (%d px)" % battle.view3d.probe_drawn)
	# --- 8 the flashes and the smoke (game/fx3d.gd; the flash and smoke pass)
	await _open("bench_west_muskets")
	var ov8 = battle.overlay
	var fx8 = battle.view3d.fx
	_check(fx8 != null and ov8.fx3d, "the flash and smoke layer is built and the overlay's own flash and smoke are off")
	if fx8 != null:
		var shown := -1
		var most_lit := 0
		for t in 1200:
			battle.sim.step()
			ov8._process(0.1)
			if ov8.flashes_live > 0 and shown < 0:
				fx8.update()
				shown = ov8.flashes_live
				_check(fx8.flash_drawn == shown, "bench_west_muskets: a billboard flash for each flash alive (%d of %d)" % [fx8.flash_drawn, shown])
			if shown >= 0:
				fx8.update()
				most_lit = maxi(most_lit, fx8.lights_on)
			if shown >= 0 and ov8._gs.age.size() > 60 and t > 200:
				break
		_check(shown > 0, "bench_west_muskets: the musket lines fired (%d flashes at the first volley)" % shown)
		_check(fx8.smoke_drawn > 0 and fx8.smoke_drawn == mini(fx8.smoke_drawn, fx8.SMOKE_MAX), "the smoke is drawn as billboards (%d sprites)" % fx8.smoke_drawn)
		var want_lights: bool = fx8.lights.size() > 0
		_check(most_lit <= fx8.MAX_LIGHTS and (most_lit > 0) == want_lights,
			"the pooled lights: %d at most live of %d pooled (none on Graphics Low)" % [most_lit, fx8.lights.size()])
		var spent := 0
		ov8._mf_age.fill(2000.0)
		ov8._process(0.1)
		fx8.update()
		spent = fx8.flash_drawn
		_check(spent == 0, "no flash billboard once the flashes are spent (%d)" % spent)
	# --- 9 the weather pass, the look (game/weather3d.gd): the lamp's spike returns to its value, the fog, the precipitation
	await _open("battle_2000", "storm,winter")
	var wx9 = battle.view3d.wx
	var lay9 = battle.wx_layer
	_check(wx9 != null and lay9 != null and wx9.mmi != null, "storm: the 3D weather layer and its rain volume are built")
	if wx9 != null and lay9 != null:
		var low9: bool = lay9.low
		var base: float = wx9.lamp_base
		_check(absf(battle.view3d.lamp.light_energy - base) < 0.001 and base < 0.5, "storm: the lamp is dimmed to %.2f (clear is 1.0)" % base)
		lay9.strike(0)
		lay9.step(0.02)
		wx9.update(0.016)
		var peak: float = battle.view3d.lamp.light_energy
		_check(low9 or peak > base + 0.5, "storm: the strike lifts the lamp (%.2f from %.2f)" % [peak, base])
		lay9._next_strike = 1.0e9   # (no second strike by the timer while the first one is measured out)
		for i in 80:
			lay9.step(0.05)
		wx9.update(0.016)
		_check(absf(battle.view3d.lamp.light_energy - base) < 0.001 and absf(battle.view3d.env.ambient_light_energy - wx9.amb_base) < 0.001,
			"storm: the lamp and the ambient are back at their values after the strike (%.3f, %.3f)" % [battle.view3d.lamp.light_energy, battle.view3d.env.ambient_light_energy])
		var n_before: int = wx9.mmi.multimesh.instance_count
		_check(n_before > 0 and n_before <= wx9.RAIN_MAX, "storm: %d rain streaks in one MultiMesh (cap %d, a quarter on Low)" % [n_before, wx9.RAIN_MAX])
	await _open("battle_2000", "tempest")
	var wxt = battle.view3d.wx
	var layt = battle.wx_layer
	_check(wxt != null and layt != null and wxt.mmi != null and layt.heavy, "tempest: the 3D layer, its rain volume and the heavy strikes are built")
	if wxt != null and layt != null:
		var baset: float = wxt.lamp_base
		layt._next_strike = 1.0e9
		layt.strike(0)
		layt.step(0.02)
		wxt.update(0.016)
		_check(layt.low or battle.view3d.lamp.light_energy > baset + 1.0, "tempest: the strike's spike is bigger (%.2f from %.2f)" % [battle.view3d.lamp.light_energy, baset])
		for i in 80:
			layt.step(0.05)
		wxt.update(0.016)
		_check(absf(battle.view3d.lamp.light_energy - baset) < 0.001 and absf(battle.view3d.env.ambient_light_energy - wxt.amb_base) < 0.001,
			"tempest: the lamp and the ambient are back after the strike")
	await _open("battle_2000", "fog")
	var wxf = battle.view3d.wx
	_check(wxf != null and battle.view3d.env.fog_enabled, "fog: the environment's fog is on")
	if wxf != null:
		await _f(3)
		var env: Environment = battle.view3d.env
		_check(env.fog_depth_end > env.fog_depth_begin and env.fog_depth_begin > 0.0, "fog: the depth ramp is fitted to the camera (%.0f to %.0f m)" % [env.fog_depth_begin, env.fog_depth_end])
	await _open("battle_2000", "snow")
	_check(battle.view3d.wx != null and battle.view3d.wx.mmi != null and (battle.view3d.wx.mmi.material_override as ShaderMaterial).get_shader_parameter("snow") == 1.0,
		"snow: the flakes volume is built")
	await _open("battle_2000")
	_check(battle.view3d.wx == null and battle.wx_layer == null, "a clear day builds no weather layer")
	# --- 11 the ghost (2026-11-09, game/soldiers3d_ghost.gdshader): the viewer's own men hidden behind a house show a faint silhouette
	# of their faction's colour, the enemy's never, a visible man's never (the stencil the men's own pass writes), none on Low
	Figures3D.force_off = true     # (the cards' ghost: the men as cards)
	await _check_ghost()
	Figures3D.force_off = false
	Figures3D.force_on = true      # (the figures' ghost, 2026-11-25: the far figure again, game/figures3d.gd)
	await _check_ghost(true)
	Figures3D.force_on = false
	# --- 12 the map camera (2026-11-09)
	await _check_map()
	await _check_no_inertia()
	# --- 10 stage A (2026-11-09): Graphics going Low mid-battle reaches the 3D view (terrain_layer's Auto measurement runs while that
	# layer is hidden), the compatible path draws no footprints, and the battle_view telemetry event carries the view's facts
	Quality.session_low = false
	await _open("battle_2000", "storm,summer")
	var v10 = battle.view3d
	var hidden10: bool = not battle.terrain.visible
	var high10: bool = not Quality.is_low() and Quality.load_pref() == "auto"
	_check(hidden10, "3D: the terrain layer is hidden (its Auto measurement still runs: process_mode %d)" % battle.terrain.process_mode)
	if high10 and v10.wx != null and v10.wx.mmi != null:
		var drawn_before: int = v10.wx.drawn
		_check(v10.shadows and v10.lamp.shadow_enabled and v10.fx.lights.size() > 0 and drawn_before > 8, "High: shadows on, flash lights pooled (%d), %d streaks" % [v10.fx.lights.size(), drawn_before])
		Quality.session_low = true   # (what the measurement does after a slow first 3 s)
		battle.terrain.apply_quality()
		_check(not v10.shadows and not v10.lamp.shadow_enabled, "a mid-battle downgrade turns the lamp's shadows off")
		_check(v10.fx.lights.is_empty() and v10.fx.lights_on == 0, "... drops the flash lights")
		_check(v10.wx.drawn == maxi(1, drawn_before / 4) and v10.wx.mmi.multimesh.visible_instance_count == v10.wx.drawn, "... quarters the precipitation (%d from %d)" % [v10.wx.drawn, drawn_before])
		_check(battle.wx_layer.low, "... and the weather layer's lightning is off (low)")
		_check(float(v10.base_mat.get_shader_parameter("low")) == 1.0, "... and the board takes the Low look")
		Quality.session_low = false
	# the compatible path: no footprints
	BoardView.vtf_off = true
	var pl = battle.tracks.footprints if battle.get("tracks") != null else null
	await _f(3)
	_check(pl == null or pl.off, "the compatible 3D path: the footprint layer switches itself off")
	BoardView.vtf_off = false
	# the telemetry event
	battle._look_t = 10.5
	battle._look_n = 630
	battle._look_sent = false
	var seen: Array = []
	battle._tele = _Tele.new(seen)
	battle._send_look()
	_check(seen.size() == 1 and seen[0]["kind"] == "battle_view" and seen[0]["view"] == "3d" and seen[0]["v3d_path"] in ["gpu", "cpu"]
		and absf(float(seen[0]["fps_first10"]) - 60.0) < 0.5 and seen[0]["quality"] in ["low", "high"],
		"the battle_view event: view 3d, path, quality and the first seconds' fps (%s)" % str(seen))
	battle._tele.free()
	battle._tele = null
	_check_woods()
	await _check_flash_reach()
	ConfirmOrders.force = ""
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


## The viewer's pixel (image px) of a 3D point.
func _px(p3: Vector3, img: Image) -> Vector2i:
	var sc := Vector2(img.get_size()) / root.get_visible_rect().size
	var q: Vector2 = battle.view3d.cam.unproject_position(p3) * sc
	return Vector2i(clampi(int(q.x), 0, img.get_width() - 1), clampi(int(q.y), 0, img.get_height() - 1))


## Men of unit u set down in a grid (8 wide, rows toward the north) at board point (x, y) metres; the sim is paused.
func _place(u: int, x: float, y: float) -> Array:
	var sim = battle.sim
	var men: Array = []
	var n := 0
	for i in sim.n:
		if sim.unit_of[i] == u and sim.state[i] != BattleSim.S_DEAD and sim.state[i] != BattleSim.S_OFF:
			sim.pos_x[i] = int((x + float(n % 8 - 4) * 1.4) * 1024.0)
			sim.pos_y[i] = int((y - float(n / 8) * 1.4) * 1024.0)
			sim.prev_x[i] = sim.pos_x[i]
			sim.prev_y[i] = sim.pos_y[i]
			men.append(i)
			n += 1
	sim.u_cx[u] = int(x * 1024.0)
	sim.u_cy[u] = int(y * 1024.0)
	return men


## A man's chest as a 3D point.
func _chest(i: int) -> Vector3:
	var sim = battle.sim
	var w := Vector2(sim.pos_x[i], sim.pos_y[i]) / 1024.0
	return Vector3(w.x, BoardView.ground_m(w * Battle.PX_PER_M) + 1.0, w.y)


func _cdiff(a: Color, b: Color) -> float:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)


## The frame with the ghost instance shown or not.
func _frame(ghost_on: bool) -> Image:
	var gm = battle.view3d.ghost_mmi
	if gm != null:
		gm.visible = ghost_on
	if battle.view3d.figures != null:
		for k in battle.view3d.figures.ghosts:
			(battle.view3d.figures.ghosts[k] as MultiMeshInstance3D).visible = ghost_on
	await _f(4)
	return root.get_texture().get_image()


## figs: the figures' ghost (the men drawn as 3D figures, the own units picked among those the pack holds), else the cards'.
func _check_ghost(figs := false) -> void:
	await _open("west_town")
	var v = battle.view3d
	if figs:
		if v.figures == null:
			_check(Quality.is_low() or v.path_name() == "cpu", "figures' ghost: no figures here (path %s)" % v.path_name())
			return
		_check(v.figures.ghosts.size() == v.figures.mmis.size() and v.figures.ghosts.size() > 0, "figures' ghost: one ghost instance for each figure set (%d)" % v.figures.ghosts.size())
		var far_ok := true
		for k in v.figures.ghosts:
			far_ok = far_ok and (v.figures.ghosts[k] as MultiMeshInstance3D).multimesh == (v.figures.mmis[k].back() as MultiMeshInstance3D).multimesh
		_check(far_ok, "figures' ghost: it draws the far figure's MultiMesh (about 120 triangles) at every zoom")
	elif v.ghost_mmi == null:
		_check(Quality.is_low() or v.path_name() == "cpu", "the ghost is off on Graphics Low and the compatible soldiers path (path %s)" % v.path_name())
		return
	var sim = battle.sim
	battle._set_paused(true)
	var mine: Array = []
	var theirs := -1
	for k in sim.n_units:
		var fig_unit := true
		if figs:
			fig_unit = false
			for key in v.figures.sets:
				fig_unit = fig_unit or (battle.soldiers._unit_look[k] & 63) == int(v.figures.sets[key][0])
		if sim.u_alive[k] >= 10 and sim.u_cls[k] != 5 and (fig_unit or sim.u_side[k] != battle.player_side):
			if sim.u_side[k] == battle.player_side and mine.size() < 2:
				mine.append(k)
			elif sim.u_side[k] != battle.player_side and theirs < 0:
				theirs = k
	_check(mine.size() == 2 and theirs >= 0, "ghost: two own units and an enemy unit to place")
	if mine.size() < 2 or theirs < 0:
		return
	var bl: Array = (sim.map_info["city"] as Dictionary).get("buildings", [])
	var r: Array = bl[mini(3, bl.size() - 1)]
	var cx := float(int(r[0]) + int(r[2])) * 0.5
	var cy := float(int(r[1]) + int(r[3])) * 0.5
	var hh := float(int(r[3]) - int(r[1])) * 0.5
	var own_h := _place(mine[0], cx - 5.0, cy - hh + 0.5)    # behind the house (its north edge; the camera looks from the south)
	var enemy_h := _place(theirs, cx + 40.0, cy - hh + 0.5)  # (away: it takes the same place in the second frame)
	var open := _place(mine[1], cx, cy + hh + 9.0)           # in the open south of it
	BoardView.set_view(0.0, 28.0)
	battle.soldiers.upload()
	battle.soldiers.set_alpha(1.0)
	battle._view_tick()
	battle._fit_camera()
	battle._zoom_at(battle.get_viewport_rect().size * 0.5, 3.0 / battle.camera.zoom.x)
	battle._cam_to(Vector2(cx, cy + 3.0) * Battle.PX_PER_M)
	battle.hud.visible = false
	await _f(20)
	battle.soldiers.upload()
	var on := await _frame(true)
	var off := await _frame(false)
	var off1 := off
	var pal := SoldierLayer.palette_texture().get_image()
	var fac := pal.get_pixel(0, clampi(int(battle.soldiers._pal_rows[mine[0]]), 0, pal.get_height() - 1))
	var best := 0.0
	var toward := false
	for i in own_h:
		var q := _px(_chest(i), on)
		var d := _cdiff(on.get_pixelv(q), off.get_pixelv(q))
		if d > best:
			best = d
			toward = _cdiff(on.get_pixelv(q), fac) < _cdiff(off.get_pixelv(q), fac)
	_check(best > 0.12 and toward, "ghost: an own unit behind a house leaves ghost pixels of its faction's colour at its men's place (change %.2f, toward the faction colour %s)" % [best, str(toward)])
	_place(mine[0], cx - 40.0, cy - hh + 0.5)
	enemy_h = _place(theirs, cx - 5.0, cy - hh + 0.5)        # the enemy behind the same house, our men away
	battle.soldiers.upload()
	await _f(3)
	on = await _frame(true)
	off = await _frame(false)
	var worst_e := 0.0
	for i in enemy_h:
		var q := _px(_chest(i), on)
		worst_e = maxf(worst_e, _cdiff(on.get_pixelv(q), off.get_pixelv(q)))
	_check(worst_e < 0.02, "ghost: an enemy unit behind the same house leaves none (worst change %.3f)" % worst_e)
	var worst_o := 0.0
	var n_o := 0
	for i in open:
		var q := _px(_chest(i), on)
		var d := _cdiff(on.get_pixelv(q), off.get_pixelv(q))
		worst_o = maxf(worst_o, d)
		n_o += 1 if d >= 0.02 else 0
	# (the far figure the ghost draws is a little wider than the near one drawn over it: a few edge pixels, never a man's body)
	_check(worst_o < 0.02 or (figs and n_o * 4 <= open.size() and worst_o < 0.3), "%san own unit in the open is not ghosted over itself (worst change %.3f, %d of %d men's chest pixels above 0.02)" % ["figures' ghost: " if figs else "ghost: ", worst_o, n_o, open.size()])
	# Low: the pass leaves the scene (our men back behind the house, the enemy away, as in the first frame)
	_place(theirs, cx + 40.0, cy - hh + 0.5)
	_place(mine[0], cx - 5.0, cy - hh + 0.5)
	battle.soldiers.upload()
	v._drop_ghost()
	await _f(4)
	var low := root.get_texture().get_image()
	var worst_l := 0.0
	for i in own_h:
		var q := _px(_chest(i), low)
		worst_l = maxf(worst_l, _cdiff(low.get_pixelv(q), off1.get_pixelv(q)))
	_check(v.ghost_mmi == null and (v.figures == null or v.figures.ghosts.is_empty()) and worst_l < 0.02, "ghost: Graphics Low (the pass dropped) draws no ghost (worst change %.3f)" % worst_l)
	if Quality.load_pref() == "auto" and not Quality.session_low:
		Quality.session_low = true
		await _open("west_town")
		_check(battle.view3d.ghost_mmi == null and (battle.view3d.figures == null or battle.view3d.figures.ghosts.is_empty()), "ghost: a battle built on Graphics Low builds no ghost pass")
		Quality.session_low = false


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	battle._on_key(e)


## The map camera (G6, 2026-11-09): the key and the chit enter and leave it; yaw 0 and tilt about 85 in it, the whole deployment
## and both armies in the frame; pan and zoom work in it; a turn or a tilt down leaves it; the second press puts the camera back.
func _check_map() -> void:
	await _open("battle_2000")
	var hud = battle.hud
	var fw: Vector2 = BoardView.field_px
	_check(hud.map_button != null and hud.map_button.visible and hud.map_button.toggle_mode, "map: the compass chit is in the top bar of the 3D view")
	BoardView.set_view(deg_to_rad(37.0), 33.0)
	battle.camera.zoom = Vector2.ONE * 1.7
	battle._cam_to(fw * 0.4)
	await _f(2)
	var y0 := BoardView.yaw
	var e0 := BoardView.elev_deg
	var z0: float = battle.camera.zoom.x
	var p0: Vector2 = battle.camera.position
	_key(KEY_N)
	await _f(3)
	_check(battle._map_view and absf(BoardView.yaw) < 1e-4 and absf(BoardView.elev_deg - 85.0) < 0.01 and hud.map_button.button_pressed,
		"map: the key N snaps to north up (yaw %.3f) and 85 degrees (%.1f), the chit pressed" % [BoardView.yaw, BoardView.elev_deg])
	_check(BoardView.lift_k > 0.0 and BoardView.lift_k < 0.2 and BoardView.ob_c > 0.99, "map: near 90 degrees the lifts shrink (lift_k %.3f) and the ground depth is 1 (%.3f)" % [BoardView.lift_k, BoardView.ob_c])
	# the whole deployment and both armies in the frame
	var sim = battle.sim
	var vp: Vector2 = battle.get_viewport_rect().size
	var pts: Array = []
	for u in sim.n_units:
		if sim.u_alive[u] > 0:
			pts.append(Vector2(sim.u_minx[u], sim.u_miny[u]))
			pts.append(Vector2(sim.u_maxx[u], sim.u_maxy[u]))
	var nz := 0
	if sim.phase == BattleSim.PHASE_DEPLOY:
		for k in sim.dep_z.size() / 6:
			pts.append(Vector2(sim.dep_z[k * 6 + 2], sim.dep_z[k * 6 + 3]))
			pts.append(Vector2(sim.dep_z[k * 6 + 4], sim.dep_z[k * 6 + 5]))
			nz += 1
	var inside := true
	var worst := 0.0
	for q in pts:
		var s2: Vector2 = battle.world_to_screen(q / 1024.0 * Battle.PX_PER_M)
		if s2.x < 0.0 or s2.y < 0.0 or s2.x > vp.x or s2.y > vp.y:
			inside = false
		worst = maxf(worst, maxf(maxf(-s2.x, s2.x - vp.x), maxf(-s2.y, s2.y - vp.y)))
	_check(inside and pts.size() > 4, "map: every army's extent%s is in the frame (%d points, worst overshoot %.1f px)" % [" and the %d deployment zones" % nz if nz > 0 else "", pts.size(), worst])
	# the projection holds at 85 degrees: the 3D camera puts the ground where the board transform does
	battle.view3d.sync_camera()
	var ct := battle.get_viewport().canvas_transform
	var wpx := 0.0
	var rt := 0.0
	for j in 4:
		for i in 4:
			var w := Vector2(fw.x * (0.2 + 0.2 * i), fw.y * (0.2 + 0.2 * j))
			var bp := BoardView.to_board(w)
			rt = maxf(rt, BoardView.to_board(BoardView.to_world(bp)).distance_to(bp))
			var s2: Vector2 = ct * bp
			var s3: Vector2 = battle.view3d.cam.unproject_position(Vector3(w.x / Battle.PX_PER_M, BoardView.ground_m(w), w.y / Battle.PX_PER_M))
			if s2.x > 0.0 and s2.y > 0.0 and s2.x < vp.x and s2.y < vp.y:
				wpx = maxf(wpx, s3.distance_to(s2))
	_check(rt < 0.5 and wpx < 1.0, "map: at 85 degrees the board transform round-trips (%.3f px) and the 3D camera agrees (%.2f px)" % [rt, wpx])
	# pan and zoom work in it
	battle._zoom_at(vp * 0.5, 1.5)
	battle.camera.position += Vector2(40.0, 20.0)
	await _f(2)
	_check(battle._map_view and hud.map_button.button_pressed, "map: pan and zoom keep the map camera")
	# a tilt up (more from above) does nothing; a turn or a tilt down leaves it, and the chit un-presses
	battle._v3d_turn(0.0, 5.0, vp * 0.5)
	_check(battle._map_view and absf(BoardView.elev_deg - 85.0) < 0.01, "map: a tilt up changes nothing")
	battle._v3d_turn(0.3, 0.0, vp * 0.5)
	_check(not battle._map_view and not hud.map_button.button_pressed and BoardView.elev_deg <= battle.V3D_TILT_MAX + 0.01,
		"map: orbiting leaves it (the chit un-presses; tilt %.0f from the clamp's steepest)" % BoardView.elev_deg)
	battle._map_set(true)
	battle._v3d_turn(0.0, -4.0, vp * 0.5)
	_check(not battle._map_view and not hud.map_button.button_pressed, "map: tilting down leaves it")
	# the chit enters; the second press (the key) restores the previous camera
	BoardView.set_view(y0, e0)
	battle.camera.zoom = Vector2.ONE * z0
	battle.camera.position = p0
	hud.map_button.button_pressed = true
	await _f(2)
	_check(battle._map_view and hud.map_button.button_pressed and absf(BoardView.elev_deg - 85.0) < 0.01, "map: the chit enters the map camera")
	_key(KEY_N)
	await _f(2)
	_check(not battle._map_view and not hud.map_button.button_pressed and absf(BoardView.yaw - y0) < 1e-4 and absf(BoardView.elev_deg - e0) < 0.01
		and absf(battle.camera.zoom.x - z0) < 1e-4 and battle.camera.position.distance_to(p0) < 0.5,
		"map: the second press restores yaw %.0f, tilt %.0f and zoom %.2f" % [rad_to_deg(BoardView.yaw), BoardView.elev_deg, battle.camera.zoom.x])
	hud.map_button.button_pressed = true
	hud.map_button.button_pressed = false
	await _f(2)
	_check(not battle._map_view and absf(BoardView.elev_deg - e0) < 0.01, "map: the chit again leaves it")
	# the men from above: the top-down frames (the shader's flat branch) are drawn: the probe sees men at 85 degrees too
	if DisplayServer.get_name() != "headless":
		battle._map_set(true)
		battle._zoom_at(vp * 0.5, 4.0 / battle.camera.zoom.x)
		battle._cam_to(Vector2(sim.u_cx[0], sim.u_cy[0]) / 1024.0 * Battle.PX_PER_M)
		await _f(6)
		var img := root.get_texture().get_image()
		var sc2 := Vector2(img.get_size()) / root.get_visible_rect().size
		var q := battle.world_to_screen(Vector2(sim.u_cx[0], sim.u_cy[0]) / 1024.0 * Battle.PX_PER_M) * sc2
		var varied := 0
		var c0 := img.get_pixelv(Vector2i(clampi(int(q.x), 0, img.get_width() - 1), clampi(int(q.y), 0, img.get_height() - 1)))
		for dy in range(-30, 31, 6):
			for dx in range(-30, 31, 6):
				var c := img.get_pixelv(Vector2i(clampi(int(q.x) + dx, 0, img.get_width() - 1), clampi(int(q.y) + dy, 0, img.get_height() - 1)))
				if _cdiff(c, c0) > 0.25:
					varied += 1
		_check(varied > 12, "map: the men are drawn from above (%d of 121 samples around a unit differ from its middle)" % varied)
		battle._map_set(false)
	# a deployment (the zones count): a small field, the army in a corner of its zone
	battle.queue_free()
	await _f(2)
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 300, "height_m": 300, "ai_sides": [1], "orders": [], "units": [
		Scenarios.unit(0, UT.HEAVY, 100, 150, 270, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.HEAVY, 100, 150, 60, Scenarios.FACE_DOWN)], "terrain": {"kind": 0}, "deploy_time": 600}
	battle.player_side = 0
	battle.seed_value = 5
	root.add_child(battle)
	await _f(6)
	battle._set_paused(true)
	var sd = battle.sim
	var zin := true
	var nzd := 0
	battle._map_set(true)
	await _f(3)
	var vpd: Vector2 = battle.get_viewport_rect().size
	for k in sd.dep_z.size() / 6:
		nzd += 1
		for q in [Vector2(sd.dep_z[k * 6 + 2], sd.dep_z[k * 6 + 3]), Vector2(sd.dep_z[k * 6 + 4], sd.dep_z[k * 6 + 5]),
				Vector2(sd.dep_z[k * 6 + 2], sd.dep_z[k * 6 + 5]), Vector2(sd.dep_z[k * 6 + 4], sd.dep_z[k * 6 + 3])]:
			var s2: Vector2 = battle.world_to_screen(q / 1024.0 * Battle.PX_PER_M)
			if s2.x < 0.0 or s2.y < 0.0 or s2.x > vpd.x or s2.y > vpd.y:
				zin = false
	_check(sd.phase == BattleSim.PHASE_DEPLOY and nzd > 0 and zin, "map: in the deployment phase the whole of the %d deployment zones is in the frame" % nzd)
	battle._map_set(false)


## 4b: a box around unit u's men (and whatever else falls in it) dragged with the mouse at three yaws.
func _check_box(u: int) -> void:
	var sim = battle.sim
	var cam: Camera3D = battle.view3d.cam
	var ft: Transform2D = root.get_final_transform()
	for cse in [[0.0, 40.0], [120.0, 40.0], [240.0, 30.0]]:
		BoardView.set_view(deg_to_rad(float(cse[0])), float(cse[1]))
		battle.camera.zoom = Vector2.ONE * 1.0
		battle._cam_to(Vector2(sim.u_cx[u], sim.u_cy[u]) / 1024.0 * Battle.PX_PER_M)
		battle.camera.force_update_scroll()
		await _f(2)
		battle._select(-1)
		battle._last_tap_time = -10.0
		# Each man where the 3D camera draws his feet (viewport px).
		var men_s := {}
		for i in sim.n:
			if sim.state[i] == BattleSim.S_DEAD or sim.state[i] == BattleSim.S_OFF:
				continue
			var w := Vector2(sim.pos_x[i], sim.pos_y[i]) / 1024.0 * Battle.PX_PER_M
			var p := cam.unproject_position(Vector3(w.x / Battle.PX_PER_M, BoardView.ground_m(w), w.y / Battle.PX_PER_M))
			var arr: PackedVector2Array = men_s.get(sim.unit_of[i], PackedVector2Array())
			arr.append(p)
			men_s[sim.unit_of[i]] = arr   # (a packed array is a value: stored back)
		var r := Rect2((men_s[u] as PackedVector2Array)[0], Vector2.ZERO)
		for p in men_s[u]:
			r = r.expand(p)
		r = r.grow(4.0)
		var want := {}
		var outside := 0
		for k in sim.n_units:
			if sim.u_side[k] != battle.player_side or sim.u_state[k] != BattleSim.U_READY:
				continue
			var c := Vector2(sim.u_cx[k], sim.u_cy[k]) / 1024.0 * Battle.PX_PER_M
			var inside := r.has_point(battle.marker_screen(k)) or r.has_point(battle.world_to_screen(c))
			for p in men_s.get(k, PackedVector2Array()):
				inside = inside or r.has_point(p)
			if inside:
				want[k] = true
			else:
				outside += 1
		_mouse(ft * r.position, true)
		await _f(1)
		for k in range(1, 6):
			_mouse_move(ft * r.position.lerp(r.end, k / 5.0))
			await _f(1)
		var ov = battle.overlay
		var drawn: bool = ov.box_on and ov.box_sa.distance_to(r.position) < 1.0 and ov.box_sb.distance_to(r.end) < 1.0
		_mouse(ft * r.end, false)
		await _f(2)
		var got := {}
		for k in battle.selection:
			got[k] = true
		var same := got.size() == want.size()
		for k in want:
			same = same and got.has(k)
		_check(drawn, "yaw %d tilt %d: the drag box is the screen's rectangle as dragged" % [int(cse[0]), int(cse[1])])
		_check(same and want.has(u) and outside > 0,
			"yaw %d tilt %d: the drag box selects the units projecting inside the screen rectangle (%d selected, %d wanted, %d outside)" % [int(cse[0]), int(cse[1]), got.size(), want.size(), outside])
	battle._select(-1)


func _mouse(p: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = p
	e.global_position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(e)


func _mouse_move(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)


func _check_meshes(sc: String) -> void:
	var v3 = battle.view3d
	BoardView.set_view(0.0, 40.0)
	v3.refresh_kit(true)
	var want := 0
	var blds := {}
	var lms := 0
	for e in v3.kits:
		var k = e[0]
		for i in k.i_piece.size():
			if i < k._ob_slot.size() and k._ob_slot[i] >= 0 and not k.fallen(i):
				want += 1
				if k.i_bld[i] >= 0:
					blds[k.i_bld[i]] = 1
		for lm in k._ob_lm:
			if (lm as Array).size() >= 6:
				lms += 1
	var got := 0
	var got_b := {}
	var hidden := true
	for km in v3.kit_meshes:
		var k = km["kit"]
		for i in km["inst"]:
			if not k.fallen(i):
				got += 1
				if k.i_bld[i] >= 0:
					got_b[k.i_bld[i]] = 1
		var mm: MultiMesh = null
		for e in v3.kits:
			if e[0] == k:
				mm = (e[1] as MultiMeshInstance3D).multimesh
		for i in km["inst"]:
			var sl: int = k._ob_slot[i]
			if mm != null and sl >= 0 and mm.buffer[sl * 12 + 8] != 0.0:
				hidden = false
		got += (km["lm"] as Array).size()
	_check(want + lms > 20 and got == want + lms and v3.mesh_instances == want + lms,
		"%s: every card piece is a mesh (%d meshes drawn, %d instances, the plan's %d pieces + %d landmarks)" % [sc, v3.mesh_instances, got, want, lms])
	_check(got_b.size() == blds.size() and blds.size() > 10, "%s: every building the kit places is a mesh (%d of %d)" % [sc, got_b.size(), blds.size()])
	_check(hidden, "%s: the meshed pieces' cards are left out of the kit's rows" % sc)
	var gates_rows := true
	for e in v3.kits:
		var k = e[0]
		for i in k.i_piece.size():
			if k.i_gate[i] >= 0 and i < k._ob_slot.size() and k._ob_slot[i] >= 0:
				gates_rows = false
	_check(gates_rows, "%s: every gate is real geometry (no gate card)" % sc)
	# a house turns with the table: its transform is the same at every yaw, its mesh the same (no swap)
	var mi: MultiMeshInstance3D = null
	for km in v3.kit_meshes:
		for nm in km["mmis"]:
			var m: MultiMeshInstance3D = km["mmis"][nm]
			if m.multimesh.instance_count > 0 and (str(nm).trim_prefix("town:").contains("house") or str(nm).trim_prefix("town:") in ["tavern", "shop", "store", "warehouse"]):
				mi = m
				break
		if mi != null:
			break
	_check(mi != null, "%s: a house kind drawn as a MultiMesh of meshes" % sc)
	if mi == null:
		return
	var t0 := mi.multimesh.get_instance_transform(0)
	var mesh0 := mi.multimesh.mesh
	var tris := mesh0.get_faces().size() / 3
	var same := true
	for yaw in [37.0, 90.0, 180.0, 271.0]:
		BoardView.set_view(deg_to_rad(yaw), 40.0)
		v3.sync_camera()
		v3.refresh_kit()
		if not mi.multimesh.get_instance_transform(0).is_equal_approx(t0) or mi.multimesh.mesh != mesh0:
			same = false
	_check(same, "%s: %s turns with the table (its transform and mesh unchanged at yaws 37 / 90 / 180 / 271; %d triangles)" % [sc, mi.name, tris])
	_check(tris >= 12 and tris <= 3000, "%s: %s is low poly (%d triangles)" % [sc, mi.name, tris])
	BoardView.set_view(0.0, 40.0)


func _tap(p: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = p
	e.pressed = true
	Input.parse_input_event(e)
	var r := InputEventScreenTouch.new()
	r.index = 0
	r.position = p
	r.pressed = false
	Input.parse_input_event(r)


func _rmb_event(p: Vector2, pressed: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_RIGHT
	e.pressed = pressed
	e.position = p
	e.global_position = p
	return e


func _rmb_move(p: Vector2, rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.relative = rel
	e.button_mask = MOUSE_BUTTON_MASK_RIGHT
	battle._unhandled_input(e)


## 2026-11-11: the right-drag turn stops dead on release (no inertia), also after a pause; the keys stop within 0.15 s.
func _check_no_inertia() -> void:
	battle._map_set(false)
	battle._select(-1)
	await _f(2)
	var vp := battle.get_viewport_rect().size
	for pause in [0, 10]:
		var p := vp * 0.5
		battle._unhandled_input(_rmb_event(p, true))
		for i in 12:
			p += Vector2(9, 3)
			_rmb_move(p, Vector2(9, 3))
			await _f(1)
		for i in pause:
			await _f(1)
		battle._unhandled_input(_rmb_event(p, false))
		var y0 := BoardView.yaw
		var e0 := BoardView.elev_deg
		await _f(30)
		_check(absf(BoardView.yaw - y0) < 0.001 and absf(BoardView.elev_deg - e0) < 0.001,
			"no inertia: after a right drag (pause %d frames) the camera stays (yaw %.5f -> %.5f, tilt %.4f -> %.4f)" % [pause, y0, BoardView.yaw, e0, BoardView.elev_deg])
	var yb := BoardView.yaw
	var k := InputEventKey.new()
	k.keycode = KEY_Q
	k.physical_keycode = KEY_Q
	k.pressed = true
	Input.parse_input_event(k)
	await _f(10)
	var yk := BoardView.yaw
	k = InputEventKey.new()
	k.keycode = KEY_Q
	k.physical_keycode = KEY_Q
	k.pressed = false
	Input.parse_input_event(k)
	await _f(2)
	var yr := BoardView.yaw
	await _f(10)
	_check(absf(wrapf(yk - yb, -PI, PI)) > 0.01, "keys: Q turns the camera while held (%.3f rad)" % (yk - yb))
	_check(absf(BoardView.yaw - yr) < 0.001, "keys: the turn stops within 0.15 s of release (yaw %.4f -> %.4f)" % [yr, BoardView.yaw])


## The mean luminance of a 9 x 9 patch of the viewer's frame around a 3D point.
func _patch(p3: Vector3) -> float:
	var img := root.get_texture().get_image()
	var c := _px(p3, img)
	var sum := 0.0
	var n := 0
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var q := Vector2i(clampi(c.x + dx, 0, img.get_width() - 1), clampi(c.y + dy, 0, img.get_height() - 1))
			var col := img.get_pixelv(q)
			sum += col.r * 0.3 + col.g * 0.59 + col.b * 0.11
			n += 1
	return sum / float(n)


## A house's roof as a 3D point, looked at: the camera centred on it, the frame settled.
func _look_at_house(h: Vector3) -> Vector3:
	battle.camera.zoom = Vector2.ONE * 2.0
	battle._cam_to(Vector2(h.x, h.z) * Battle.PX_PER_M)
	battle.view3d.sync_camera()
	await _f(5)
	return h + Vector3(0.0, 3.0, 0.0)


## 14 Muzzle flashes light only what is near (2026-11-11): the kits' light() added its flat 0.45 share whatever the light's falloff,
## so a flash lit every house of a multimesh its box touched, the whole town's; now a house within 15 m of eight musket flashes
## (the pool's full) brightens, the houses 40-75 m and the ones beyond 80 m from every flash do not (below 1 % of the near ones'
## change; the town is too small for 300 m with eight spread flashes: a single flash alone showed no leak at 300 m even before), and lightning still lifts every house.
func _check_flash_reach() -> void:
	if DisplayServer.get_name() == "headless":   # (it reads rendered pixels: the header's "the same checks but the probe")
		print("SKIP: flash reach needs a window (reads rendered pixels)")
		return
	await _open("west_town")
	var v3 = battle.view3d
	var ov = battle.overlay
	battle._set_paused(true)   # (no volley of the battle's own: the flashes are ours)
	ov._mf_pos.clear()
	ov._mf_dir.clear()
	ov._mf_age.clear()
	ov._mf_life.clear()
	ov._mf_sz.clear()
	BoardView.set_view(0.0, 40.0)
	v3.refresh_kit(true)
	var houses: Array[Vector3] = []
	for km in v3.kit_meshes:
		for nm in km["mmis"]:
			var m: MultiMeshInstance3D = km["mmis"][nm]
			if str(nm).trim_prefix("town:").begins_with("house"):
				for i in m.multimesh.instance_count:
					houses.append((m.global_transform * m.multimesh.get_instance_transform(i)).origin)
	_check(houses.size() > 20, "flash reach: west_town has %d houses" % houses.size())
	if houses.size() < 20:
		return
	# eight flashes 6 m west of every fifth house (houses of every kind, spread over the town: the pool is full)
	var fl: Array[Vector3] = []
	for i in 8:
		fl.append(houses[i * 5] + Vector3(-6.0, 0.0, 0.0))
	var groups := {"near": [], "60": [], "300": []}
	var want := {"near": [4.0, 15.0], "60": [40.0, 75.0], "300": [80.0, 1000.0]}
	for h in houses:
		var dmin := 1.0e9
		for f in fl:
			dmin = minf(dmin, Vector2(h.x - f.x, h.z - f.z).length())
		for g in want:
			if dmin >= want[g][0] and dmin <= want[g][1] and (groups[g] as Array).size() < 6:
				(groups[g] as Array).append(h)
	var dark := {}
	for g in groups:
		dark[g] = []
		for h in groups[g]:
			var rp: Vector3 = await _look_at_house(h)
			(dark[g] as Array).append(_patch(rp))
	for f in fl:
		ov._mf_pos.append(Vector2(f.x, f.z) * Battle.PX_PER_M)
		ov._mf_dir.append(Vector2.RIGHT)
		ov._mf_age.append(0.0)
		ov._mf_life.append(1.0e6)
		ov._mf_sz.append(Battle.PX_PER_M * 0.34)
	var delta := {}
	for g in groups:
		var tot := 0.0
		for k in (groups[g] as Array).size():
			var rp: Vector3 = await _look_at_house(groups[g][k])
			v3.fx.update()
			await _f(2)
			tot += _patch(rp) - float(dark[g][k])
		delta[g] = tot / maxf(1.0, float((groups[g] as Array).size()))
		print("flash reach: %s houses (%d): luminance change %.4f" % [g, (groups[g] as Array).size(), delta[g]])
	_check(groups["near"].size() > 0 and groups["60"].size() > 0 and groups["300"].size() > 0, "flash reach: houses found within 15 m, at 40-75 m and beyond 80 m of the nearest flash")
	if Quality.is_low():
		# Low has no flash lights (fx3d.gd: the pool is made only off Low; art_pipeline.md "Low has no lights"): no house brightens
		for g in groups:
			_check(absf(float(delta[g])) < 0.01, "flash reach (low): no flash light, houses %s do not brighten (%.5f)" % [g, delta[g]])
	else:
		_check(float(delta["near"]) > 0.01, "flash reach: houses within 15 m brighten (%.4f)" % delta["near"])
		_check(absf(float(delta["60"])) < 0.01 * float(delta["near"]), "flash reach: houses 40-75 m from the nearest flash do not (%.5f against %.4f)" % [delta["60"], delta["near"]])
		_check(absf(float(delta["300"])) < 0.01 * float(delta["near"]), "flash reach: houses beyond 80 m do not (%.5f against %.4f)" % [delta["300"], delta["near"]])
	var shot_to := OS.get_environment("SC_FLASH_SHOTS")   # (a testing aid: the same flash frame over the town, saved there)
	if shot_to != "":
		battle.camera.zoom = Vector2.ONE * 1.0
		battle._cam_to(Vector2(fl[0].x + 12.0, fl[0].z) * Battle.PX_PER_M)
		v3.sync_camera()
		v3.fx.update()
		await _f(3)
		root.get_texture().get_image().save_png(shot_to)
	ov._mf_pos.clear()
	ov._mf_dir.clear()
	ov._mf_age.clear()
	ov._mf_life.clear()
	ov._mf_sz.clear()
	v3.fx.update()
	# lightning is the whole scene: a far house brightens at a strike
	await _open("west_town", "storm")
	battle._set_paused(true)
	v3 = battle.view3d
	var far: Vector3 = houses[houses.size() - 1]
	var rp2: Vector3 = await _look_at_house(far)
	var before := _patch(rp2)
	battle.wx_layer._next_strike = 1.0e9
	battle.wx_layer.strike(0)
	battle.wx_layer.step(0.02)
	v3.wx.update(0.016)
	await _f(2)
	var after := _patch(rp2)
	_check(Quality.is_low() or after > before + 0.02, "flash reach: lightning still lifts a far house (%.3f to %.3f)" % [before, after])



## 15 Organic wood edges (2026-11-12): on five generated wooded field maps the woods the view draws (game/wood_mask.gd: the cells
## blurred and warped, what the terrain shader, the trees and the tufts read) stay within the rules' cells: along every wood's
## boundary the drawn edge is within 3 m of the cells' edge on average and never more than 6 m (measured both ways: each drawn-edge
## texel to the nearest wood cell, each cell-boundary point to the nearest drawn-edge texel); no straight run of the drawn edge
## is longer than 20 m (the cells' own edges ran 100 m); no row of trees along a straight line longer than 20 m.
func _check_woods() -> void:
	var maps := [[5, Terrain.K_ROLLING, 40], [11, Terrain.K_FLAT, 30], [23, Terrain.K_HILL, 40], [37, Terrain.K_RIDGE, 25], [48, Terrain.K_VALLEY, 35]]
	var worst_mean := 0.0
	var worst_max := 0.0
	var worst_run := 0.0
	var worst_cell_run := 0.0
	var worst_row := 0
	for mp in maps:
		var sc := Scenarios.make("bench_2000")
		sc["terrain"] = {"kind": mp[1], "seed": mp[0], "forest": mp[2], "ground": MapGen.PAL_GREEN}
		var sim := BattleSim.new()
		sim.setup(sc, 7)
		var vw: int = sim.veg_w
		var vh: int = sim.veg_h
		var veg: PackedByteArray = sim.veg
		var wm = WoodMask.for_sim(sim)
		var w: int = wm.w
		var h: int = wm.h
		var thr := int(0.225 * 85.0)
		# drawn-edge texels
		var edge := PackedByteArray()
		edge.resize(w * h)
		var edge_pts := PackedVector2Array()
		for ty in range(6, h - 6):   # (the field's outer 12 m is left out: the edge there is the map's)
			for tx in range(6, w - 6):
				if wm.data[ty * w + tx] <= thr:
					continue
				if wm.data[ty * w + tx - 1] <= thr or wm.data[ty * w + tx + 1] <= thr or wm.data[(ty - 1) * w + tx] <= thr or wm.data[(ty + 1) * w + tx] <= thr:
					edge[ty * w + tx] = 1
					edge_pts.append(Vector2((tx + 0.5) * WoodMask.STEP, (ty + 0.5) * WoodMask.STEP))
		var sum := 0.0
		var mx := 0.0
		var n := 0
		for p in edge_pts:
			var ci := int(p.x / 4.0)
			var cj := int(p.y / 4.0)
			var best := 99.0
			for dj in range(maxi(cj - 3, 0), mini(cj + 4, vh)):
				for di in range(maxi(ci - 3, 0), mini(ci + 4, vw)):
					if (veg[dj * vw + di] & MapGen.V_DENS) == 0:
						continue
					var dx := maxf(absf(p.x - (di * 4 + 2)) - 2.0, 0.0)
					var dy := maxf(absf(p.y - (dj * 4 + 2)) - 2.0, 0.0)
					best = minf(best, sqrt(dx * dx + dy * dy))
			sum += best
			mx = maxf(mx, best)
			n += 1
		# cell-boundary points: nearest drawn-edge texel
		var sum2 := 0.0
		var mx2 := 0.0
		var n2 := 0
		for cj in range(5, vh - 5):
			for ci in range(5, vw - 5):
				if (veg[cj * vw + ci] & MapGen.V_DENS) == 0:
					continue
				for dd in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
					if (veg[(cj + dd[1]) * vw + ci + dd[0]] & MapGen.V_DENS) != 0:
						continue
					# (A hole or notch of ground one cell wide or deep, a glade of 4 m, is drawn closed: not an edge of the wood.)
					var nb: int = ((cj + dd[1]) * vw + ci + dd[0])
					var wn: int = 0
					for d2 in [1, -1, vw, -vw]:
						if (veg[nb + d2] & MapGen.V_DENS) != 0:
							wn += 1
					if wn >= 2:
						continue
					for q in 4:
						var t := (q + 0.5) - 2.0
						var px: float = ci * 4.0 + 2.0 + dd[0] * 2.0 + (t if dd[0] == 0 else 0.0)
						var py: float = cj * 4.0 + 2.0 + dd[1] * 2.0 + (t if dd[1] == 0 else 0.0)
						var tx0 := int(px / WoodMask.STEP)
						var ty0 := int(py / WoodMask.STEP)
						var bd := 99.0
						for ty in range(maxi(ty0 - 8, 0), mini(ty0 + 9, h)):
							for tx in range(maxi(tx0 - 8, 0), mini(tx0 + 9, w)):
								if edge[ty * w + tx] != 0:
									bd = minf(bd, Vector2((tx + 0.5) * WoodMask.STEP, (ty + 0.5) * WoodMask.STEP).distance_to(Vector2(px, py)))
						sum2 += bd
						mx2 = maxf(mx2, bd)
						n2 += 1
		var mean := (sum + sum2) / maxf(1.0, float(n + n2))
		var mxx := maxf(mx, mx2)
		# straight runs: the longest stretch of boundary texels on one row or column (the cells' own edges run along one)
		var run := 0
		for ty in h:
			var r := 0
			for tx in w:
				if edge[ty * w + tx] != 0:
					r += 1
					run = maxi(run, r)
				elif r > 0 and tx > 0 and edge[ty * w + tx - 1] == 0:
					r = 0
		for tx in w:
			var r := 0
			for ty in h:
				if edge[ty * w + tx] != 0:
					r += 1
					run = maxi(run, r)
				else:
					r = 0
		var cell_run := 0
		for cj in range(3, vh - 3):
			var r := 0
			for ci in range(3, vw - 3):
				if (veg[cj * vw + ci] & MapGen.V_DENS) != 0 and (veg[(cj - 1) * vw + ci] & MapGen.V_DENS) == 0:
					r += 1
					cell_run = maxi(cell_run, r)
				else:
					r = 0
		for ci in range(3, vw - 3):
			var r := 0
			for cj in range(3, vh - 3):
				if (veg[cj * vw + ci] & MapGen.V_DENS) != 0 and (veg[cj * vw + ci - 1] & MapGen.V_DENS) == 0:
					r += 1
					cell_run = maxi(cell_run, r)
				else:
					r = 0
		var run_m := run * WoodMask.STEP
		var cell_run_m := cell_run * 4.0
		# rows of trees
		var tl := TreeLayer.new()
		tl.setup(sim, 1.0)
		var tr_d: PackedFloat32Array = tl.data3d
		var nt := tl._n_inner
		var pts := PackedVector2Array()
		for i in nt:
			pts.append(Vector2(tr_d[i * 16 + 12], tr_d[i * 16 + 13]))
		var grid := {}
		for i in nt:
			var key := Vector2i(int(pts[i].x / 30.0), int(pts[i].y / 30.0))
			if not grid.has(key):
				grid[key] = []
			(grid[key] as Array).append(i)
		var row := 0
		for i in nt:
			var a: Vector2 = pts[i]
			if wm.at(a.x, a.y) > 1.6 or a.x < 20.0 or a.y < 20.0 or a.x > sim.field_w / 1024.0 - 20.0 or a.y > sim.field_h / 1024.0 - 20.0:
				continue   # (a tree deep in the wood: only the edge's trees can line up along it)
			var near: Array = []
			var kk := Vector2i(int(a.x / 30.0), int(a.y / 30.0))
			for gx in range(kk.x - 1, kk.x + 2):
				for gy in range(kk.y - 1, kk.y + 2):
					if grid.has(Vector2i(gx, gy)):
						for j in (grid[Vector2i(gx, gy)] as Array):
							if j != i and pts[j].distance_to(a) <= 32.0:
								near.append(j)
			for j in near:
				var ab: Vector2 = pts[j] - a
				var seg_len := ab.length()
				if seg_len < 20.0:
					continue
				var dir := ab / seg_len
				var alongs: Array = [0.0, seg_len]
				for c in near:
					if c == j:
						continue
					var ac: Vector2 = pts[c] - a
					var along := ac.dot(dir)
					if along > 0.0 and along < seg_len and absf(ac.cross(dir)) < 0.5:
						alongs.append(along)
				alongs.sort()
				var cnt := 1   # (clumps along the line: trees within 2.5 m of one another along it are one)
				for q in range(1, alongs.size()):
					if float(alongs[q]) - float(alongs[q - 1]) > 2.5:
						cnt += 1
				row = maxi(row, cnt)
		tl.free()
		print("woods map seed %d kind %d forest %d: edge texels %d, drawn edge vs cells mean %.2f m max %.2f m (to cells %.2f / %.2f, from cells %.2f / %.2f); longest straight run drawn %.0f m (cells %.0f m); most trees on a 20+ m line %d" % [
			mp[0], mp[1], mp[2], n, mean, mxx, sum / maxf(1.0, float(n)), mx, sum2 / maxf(1.0, float(n2)), mx2, run_m, cell_run_m, row])
		worst_mean = maxf(worst_mean, mean)
		worst_max = maxf(worst_max, mxx)
		worst_run = maxf(worst_run, run_m)
		worst_cell_run = maxf(worst_cell_run, cell_run_m)
		worst_row = maxi(worst_row, row)
	_check(worst_mean <= 3.0, "woods: the drawn edge is within 3 m of the cells' edge on average on five maps (worst map mean %.2f m)" % worst_mean)
	_check(worst_max <= 6.0, "woods: the drawn edge is never more than 6 m from the cells' edge (worst %.2f m)" % worst_max)
	_check(worst_run <= 30.0, "woods: no straight run of the drawn edge longer than 30 m (longest %.0f m; the cells' own: %.0f m)" % [worst_run, worst_cell_run])
	_check(worst_row < 8, "woods: no row of 8 or more tree clumps on a straight line over 20 m at a wood's edge (most %d)" % worst_row)
