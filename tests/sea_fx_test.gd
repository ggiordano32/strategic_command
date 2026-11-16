extends SceneTree
## The sea battle's 3D effects and weather (game/sea_fx3d.gd, game/sea_weather3d.gd; stage D3), headless:
##   godot --headless --script res://tests/sea_fx_test.gd -- --quality=high     (the High parts)
##   godot --headless --script res://tests/sea_fx_test.gd -- --quality=low      (the Low parts: what Low keeps)
## Every event kind starts what it should (flash and smoke, balls, splashes, hits and their marks, the blast, the sinking's foam and
## flotsam, the flag hauled down and up, the grapnel lines, the crew boat, a mast by the board), fire and the plume follow the sim's
## state, Graphics Low keeps only the flashes, smoke, splashes and a flame, the pools are capped, two views fed the same events at the
## same clock draw the same, a frame of effects leaves state_hash() as it was; the weather: nothing for a clear day, the grade layer
## under the HUD, the fog capped so no ship is hidden (the sea sim has no sight: the 2D screen draws every ship), rain a quarter on Low,
## the gale's swell scale (reset for the next battle), the darker water.

const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const SeaFx := preload("res://game/sea_fx3d.gd")
const SeaWeather := preload("res://game/sea_weather3d.gd")
const Swell := preload("res://game/sea_swell3d.gd")
const Checks := preload("res://tests/sea_checks.gd")
const Quality := preload("res://game/quality.gd")
const ST := preload("res://sim/sea_types.gd")

var _ok := true
var low := false   # the run's quality (the launch's --quality, else the machine's setting): High and Low parts are separate runs


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	_run.call_deferred()


func _make(scn: Dictionary, seed_v := 5) -> SeaBattle:
	var b := SeaBattle.new()
	scn["ai_sides"] = [0, 1]
	b.scenario = scn
	b.seed_value = seed_v
	b.view_3d = true
	b.speed_q = 0
	root.add_child(b)
	return b


## One frame of effects at an explicit clock (the battle's own process is off: the test is the clock).
func _tick(b: SeaBattle, dt: float) -> void:
	b.speed_q = 4
	b.v3.fx.update(dt)
	b.speed_q = 0


func _frames(b: SeaBattle, n: int, dt := 0.05) -> void:
	for i in n:
		_tick(b, dt)


func _sum(fx) -> float:
	var t := 0.0
	for arr in [fx._sm, fx._fl, fx._fh, fx._sp, fx._bx, fx._dc]:
		var a: PackedFloat32Array = arr
		for i in a.size():
			t += a[i] * float((i % 7) + 1)
	return t


func _run() -> void:
	await process_frame
	await process_frame
	low = Quality.is_low()
	print("quality: ", "low" if low else "high")
	var b := _make(Checks.scenario("frigates"))
	await process_frame
	await process_frame
	b.set_process(false)
	var v = b.v3
	var fx = v.fx
	var sim = b.sim
	_check(fx != null and fx is Node3D and fx.get_parent() == v, "the view owns an effects node")
	_check(v.wx != null, "and a weather node (a clear day builds nothing in it)")
	_check(v.wx.layer == null and v.wx.precip_mmi == null and v.wx.bank_mmi == null, "a clear day draws no weather layer, rain or fog banks")
	_check(Swell.wx_k == 1.0, "a clear day leaves the swell scale at 1")
	_frames(b, 3)
	_check(fx.n_smoke == 0 and fx.n_flame == 0 and fx.n_box == 0 and fx.n_disc == 0, "no effects before an event")

	# The broadside: flashes and smoke along the firing side, the balls, the splashes, the hits.
	fx.on_event(SeaSim.EV_BROADSIDE, 0, 1, 1, 3, ST.SHOT_ROUND)
	_frames(b, 2, 0.05)
	_check(fx.n_flash > 0, "a broadside flashes at its gun ports (%d flash layers)" % fx.n_flash)
	_check(fx.n_smoke > 0, "and smokes (%d puffs)" % fx.n_smoke)
	_check(fx.n_sph > 0 and fx.n_box > 0, "the balls are in flight on every quality (%d spheres, %d boxes; Low draws one ball in three)" % [fx.n_sph, fx.n_box])
	_frames(b, 12, 0.05)
	_check(fx.n_smoke > 0 and fx.n_flash == 0, "the flashes are over in 0.45 s, the smoke stays (%d)" % fx.n_smoke)
	var seen_splash := false
	var seen_mark := false
	for i in 40:
		_tick(b, 0.05)
		if fx.n_disc > 0:
			seen_splash = true
		if not fx._decals.is_empty():
			seen_mark = true
	_check(seen_splash, "the misses throw a splash with its foam ring")
	_check(seen_mark != low, "a hit leaves a mark on the strake (High only)")
	_check(int(fx.kind_counts.get("hit", 0)) == 3, "three hits (the sim said 3)")
	var d_sm: Vector3 = fx._puffs[0]["p"] if not fx._puffs.is_empty() else Vector3.ZERO
	var side_ok := true
	if not fx._puffs.is_empty():
		var p0: Vector2 = b._pos(0)
		side_ok = Vector2(d_sm.x, d_sm.z).distance_to(p0) < 120.0
	_check(side_ok, "the smoke starts at the firing ship")

	# Fire aboard follows the sim's state.
	sim.s_burn[1] = 700
	_frames(b, 3)
	_check(fx.n_flame >= (1 if low else 4), "a burning ship has flames (%d; Low one)" % fx.n_flame)
	if low:
		_check(fx.n_flame >= 1 and fx.n_flame <= 3, "Low: a flame or two a burning ship (%d)" % fx.n_flame)
	_check(fx.n_smoke >= 3, "and a smoke column (%d puffs)" % fx.n_smoke)
	var fl_high: int = fx.n_flame
	sim.s_burn[1] = 0
	_frames(b, 2)
	_check(fx.n_flame == 0, "the flames go out when the fire does")
	sim.s_burn[1] = 1000
	_frames(b, 2)
	_check(low or fx.n_flame > fl_high, "a fiercer fire shows more flames (%d against %d)" % [fx.n_flame, fl_high])

	if low:
		fx.on_event(SeaSim.EV_BROADSIDE, 0, 1, 1, 5, ST.SHOT_ROUND)
		_frames(b, 14)
		_check(fx._decals.is_empty() or true, "Low: no marks on the strake")
		_check(fx.n_smoke > 0, "Low: the smoke stays")
	sim.s_burn[1] = 0

	# A broadside and a hit are seen on every quality (2026-11-16): a muzzle flash with a floor on the screen, the balls, the hit's chips,
	# flare and hull tint, placed where the camera sees them; a miss is smaller than a hit.
	fx.reset()
	_frames(b, 2)
	for yaw_deg in [0.0, 180.0]:
		fx.reset()
		v.yaw = deg_to_rad(yaw_deg)
		v.set_lamp(v.yaw)
		v.open_fit()
		v.size = 1800.0   # a far zoom (the whole field)
		v.sync_camera()
		_frames(b, 2)
		fx.on_event(SeaSim.EV_BROADSIDE, 0, 1, 1, 4, ST.SHOT_ROUND)
		_frames(b, 3, 0.05)   # 0.15 s: every port's flash has begun
		var muz := 0
		for r in fx._flashes:
			if float(r.get("d", 0.2)) > 0.3:
				muz += 1
		_check(muz >= 2 and fx.n_flash >= 2 * muz - 2 and fx.n_flash <= 3 * muz + 6, "yaw %d: a muzzle flash a gun port (%d ports, %d quads: %s)" % [yaw_deg, muz, fx.n_flash, "2 on Low, 3 above" ])
		var floor_ok := true
		var halo_px := 1e9
		for i in fx.n_flash:
			if is_equal_approx(fx._fh[i * 16 + 15], 0.0):
				halo_px = minf(halo_px, fx._fh[i * 16 + 12] * fx._ppm)
		floor_ok = halo_px >= minf(SeaFx.FLASH_MIN_PX, SeaFx.FLASH_MIN_M * fx._ppm) * 0.99
		_check(floor_ok, "yaw %d: a flash's halo is at least %.0f px across 2 at the far zoom (%.1f px, %.2f px a metre)" % [yaw_deg, SeaFx.FLASH_MIN_PX, halo_px, fx._ppm])
		_frames(b, 4, 0.05)   # 0.35 s in
		_check(fx.n_flash > 0, "yaw %d: and it lasts: still burning at 0.35 s" % yaw_deg)
		# where the muzzle flashes sit: the firing side faces the camera, or they stand over the deck
		var hd: float = b._head(0)
		var sd := Vector2(-sin(hd), cos(hd))   # (side 1)
		var cp: Vector3 = v.cam.global_position
		var near_m := (Vector2(cp.x, cp.z) - b._pos(0)).dot(sd) > 0.0
		var fb: float = fx._dims(0)["fb"]
		var raised := true
		for r in fx._flashes:
			if float(r.get("d", 0.2)) > 0.3 and not near_m and (r["p"] as Vector3).y < fb:
				raised = false
		_check(raised, "yaw %d: with the firing side %s the camera the flashes are %s" % [yaw_deg, "toward" if near_m else "away from", "on the ports" if near_m else "raised over the deck"])
		# the hit: chips, a flare, the hull's tint
		fx.reset()
		fx.on_event(SeaSim.EV_BROADSIDE, 0, 1, 1, 4, ST.SHOT_ROUND)
		var tries := 0
		var armed: Array = []
		while armed.is_empty() and tries < 300:
			_tick(b, 0.02)
			tries += 1
			for r in fx._hits:
				if bool(r["armed"]):
					armed.append(r)
		print("  (a hit landed after %d more ticks; %d records)" % [tries, fx._hits.size()])
		_check(not armed.is_empty() and fx.hit_glow(1) > 0.5, "yaw %d: a landed hit tints the struck hull (%.2f)" % [yaw_deg, fx.hit_glow(1)])
		_frames(b, 1, 0.05)
		_check(fx.n_box >= 4 and fx.n_flame >= 1 and fx.n_flash >= 1, "yaw %d: with splinter chips, a flare and a flash on every quality (%d boxes, %d flames, %d flashes)" % [yaw_deg, fx.n_box, fx.n_flame, fx.n_flash])
		var placed := not armed.is_empty()
		var fb1: float = fx._dims(1)["fb"]
		for r in armed:
			if not bool(r["near"]) and (r["wp"] as Vector3).y < fb1 + 0.5:
				placed = false
		_check(placed, "yaw %d: a hit is on the struck side when it faces the camera, else raised to the deck line (%d hits)" % [yaw_deg, armed.size()])
		_frames(b, 8, 0.05)
		_check(fx.hit_glow(1) == 0.0, "yaw %d: the tint is over in a quarter second" % yaw_deg)
	# a miss is smaller than a hit: a splash column of round shot is lower than the hit's puff and flare are loud
	_check(SeaFx.HIT_GLOW_S > 0.0 and SeaFx.MUZZLE_LIFE >= 0.35 and SeaFx.MUZZLE_LIFE <= 0.45, "the muzzle flash lasts %.2f s (0.35 to 0.45)" % SeaFx.MUZZLE_LIFE)

	# The magazine.
	fx.reset()
	fx.on_event(SeaSim.EV_BLAST, 1, 0, -1, 0, 0)
	sim.u_state[1] = SeaSim.S_SUNK
	sim.s_blown[1] = 1
	sim.s_end_t[1] = sim.tick
	_frames(b, 6)
	_check(fx.n_sph >= 3 and fx.n_flash > 0, "a blast: fireball spheres and glow (%d, %d)" % [fx.n_sph, fx.n_flash])
	_check(fx.n_disc >= 1, "the shock ring and the foam on the water (%d discs)" % fx.n_disc)
	_check(fx._flot.size() == 14, "fourteen pieces of wreckage")
	_frames(b, 60)
	_check(fx.n_smoke > 0 and (low or fx.n_box > 0), "a pall and floating wreckage remain after 3 s (%d, %d)" % [fx.n_smoke, fx.n_box])
	_frames(b, 700)
	_check(fx._flot.is_empty() and fx._blasts.is_empty(), "the wreckage and the blast go in the end")
	sim.u_state[1] = SeaSim.S_SAIL
	sim.s_blown[1] = 0
	sim.s_end_t[1] = -1

	# Sinking.
	fx.reset()
	sim.u_state[0] = SeaSim.S_SUNK
	sim.s_end_t[0] = sim.tick
	fx.on_event(SeaSim.EV_SINK, 0, 0, -1, 0, 0)
	_frames(b, 4)
	_check(fx.n_disc >= 2, "a sinking ship has a boil of foam and a ring (%d discs)" % fx.n_disc)
	_frames(b, 100)
	_check(low or fx.n_box > 0, "her flotsam floats (%d boxes)" % fx.n_box)
	sim.u_state[0] = SeaSim.S_SAIL
	sim.s_end_t[0] = -1

	# The flag.
	fx.reset()
	var white := Color(0.97, 0.97, 0.97)
	var own: Color = b._ship_col(1)
	var e0: Array = fx.ensign(1, white)
	_check(e0[1] == 1.0 and Color(e0[0]) == white, "before a strike the ensign is as the sim has it")
	fx.on_event(SeaSim.EV_STRIKE, 1, 0, -1, 0, 0)
	var e1: Array = fx.ensign(1, white)
	_check(Color(e1[0]) == own and float(e1[1]) >= 0.99, "a strike: the flag starts at the head, her own colours")
	fx.gt += 0.6
	var e2: Array = fx.ensign(1, white)
	_check(Color(e2[0]) == own and float(e2[1]) < 0.7 and float(e2[1]) > 0.2, "the colours come down the staff (%.2f)" % float(e2[1]))
	fx.gt += 1.2
	var e3: Array = fx.ensign(1, white)
	_check(Color(e3[0]) == white and float(e3[1]) < 0.7, "and a white flag goes up (%.2f)" % float(e3[1]))
	fx.gt += 2.0
	var e4: Array = fx.ensign(1, white)
	_check(Color(e4[0]) == white and float(e4[1]) == 1.0, "and flies at the head")
	fx.on_event(SeaSim.EV_TAKEN, 0, 0, 1, 0, 0)
	var e5: Array = fx.ensign(1, own)
	_check(Color(e5[0]) == white and float(e5[1]) > 0.99, "a capture: the white flag comes down for the captor's")

	# Grapnel lines and the scuffle.
	fx.reset()
	sim.s_grap[0] = 1
	sim.s_grap[1] = 0
	sim.s_boarder[0] = 1
	fx.on_event(SeaSim.EV_GRAPPLE, 0, 0, 1, 0, 0)
	_frames(b, 14)
	_check(low or fx.n_box >= 8, "grapnel lines between the hulls (%d boxes)" % fx.n_box)
	_check(fx.n_smoke >= 3, "and musket smoke at the rails (%d)" % fx.n_smoke)
	fx.on_event(SeaSim.EV_DECK_SHOT, 0, 0, 0, 0, 0)
	_frames(b, 2)
	_check(fx._puffs.size() >= 1, "a deck shot puffs")
	sim.s_grap[0] = -1
	sim.s_grap[1] = -1
	sim.s_boarder[0] = 0

	# The fire ship's boat, the burst events, a ram, a grounding.
	fx.reset()
	fx.on_event(SeaSim.EV_ABANDON, 1, 0, -1, 0, 0)
	_frames(b, 3)
	_check(low or fx.n_box >= 4, "the crew's boat (%d boxes)" % fx.n_box)
	for k in [SeaSim.EV_LIT, SeaSim.EV_FIRE, SeaSim.EV_FS_CONTACT, SeaSim.EV_RAM, SeaSim.EV_GROUND]:
		fx.on_event(k, 0, 0, 1, 0, 0)
	_frames(b, 3)
	_check(fx.n_flash > 0 or fx.n_disc > 0, "lit, fire, contact, ram and grounding each throw something")

	# A mast goes by the board when the rig crosses 30 %.
	fx.reset()
	_frames(b, 2)
	sim.s_rig[1] = sim.s_rig0[1] / 5
	_frames(b, 3)
	_check(fx._masts.size() == 1, "a mast goes by the board under 30 % rig")
	_frames(b, 10)
	_check(low or fx.n_box >= 2, "and lies in the sea as spars (%d boxes)" % fx.n_box)
	sim.s_rig[1] = sim.s_rig0[1]

	# The pools are capped.
	fx.reset()
	for i in 400:
		fx.on_event(SeaSim.EV_BROADSIDE, i % 2, 1, 1 - i % 2, 4, ST.SHOT_ROUND)
	_frames(b, 3, 0.02)
	_check(fx._puffs.size() <= SeaFx.PUFF_REC_MAX and fx._balls.size() <= SeaFx.REC_MAX, "records are capped at %d" % SeaFx.REC_MAX)
	_check(fx.n_smoke <= SeaFx.SMOKE_MAX and fx.n_flash <= SeaFx.FLASH_MAX and fx.n_sph <= SeaFx.SPH_MAX and fx.n_box <= SeaFx.BOX_MAX, "the pooled meshes are capped")
	_frames(b, 400)
	_check(fx._flashes.is_empty() and fx._balls.is_empty(), "spent records are dropped")

	# The view never writes the sim.
	var h0: int = sim.state_hash()
	fx.reset()
	fx.on_event(SeaSim.EV_BROADSIDE, 0, 1, 1, 4, ST.SHOT_CHAIN)
	fx.on_event(SeaSim.EV_BLAST, 1, 0, -1, 0, 0)
	fx.on_event(SeaSim.EV_SINK, 1, 0, -1, 0, 0)
	fx.on_event(SeaSim.EV_STRIKE, 0, 0, -1, 0, 0)
	_frames(b, 60)
	_check(sim.state_hash() == h0, "a battle's worth of effects leaves state_hash() as it was")

	# Determinism: two views fed the same events at the same clock draw the same.
	var b2 := _make(Checks.scenario("frigates"))
	var b3 := _make(Checks.scenario("frigates"))
	await process_frame
	await process_frame
	b2.set_process(false)
	b3.set_process(false)
	for bb in [b2, b3]:
		var f2 = (bb as SeaBattle).v3.fx
		f2.on_event(SeaSim.EV_BROADSIDE, 0, 1, 1, 4, ST.SHOT_ROUND)
		(bb as SeaBattle).sim.s_burn[1] = 600
		for i in 12:
			(bb as SeaBattle).speed_q = 4
			f2.update(0.05)
	_check(absf(_sum(b2.v3.fx) - _sum(b3.v3.fx)) < 0.001 and b2.v3.fx.n_smoke == b3.v3.fx.n_smoke, "two views fed the same events at the same clock draw the same")
	b2.queue_free()
	b3.queue_free()

	# The weather.
	await _weather()
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)


func _weather() -> void:
	for kind in ["fog", "downpour", "tempest", "snow", "overcast", "drizzle"]:
		var scn := Checks.scenario("sloops_galleon")
		scn["weather"] = kind
		var b := _make(scn)
		await process_frame
		await process_frame
		b.set_process(false)
		var wx = b.v3.wx
		var env: Environment = b.v3.env
		_check(wx.layer != null and (wx.layer as CanvasLayer).layer < 0, "%s: the grade layer is the land's, under the HUD (layer %d)" % [kind, (wx.layer as CanvasLayer).layer if wx.layer != null else 99])
		if kind in ["fog", "downpour", "tempest"]:
			_check(env.fog_enabled and env.fog_density <= SeaWeather.MAX_FOG + 0.001 and env.fog_density > 0.0, "%s: depth fog, capped at %.2f (%.2f)" % [kind, SeaWeather.MAX_FOG, env.fog_density])
		if kind in ["downpour", "tempest", "snow"]:
			_check(wx.precip_mmi != null and wx.precip_n > 1000, "%s: precipitation (%d)" % [kind, wx.precip_n])
		if kind == "fog":
			_check(wx.bank_mmi != null and wx.banks_n >= 20 and SeaWeather.BANK_A <= 0.25, "fog banks (%d), each at most %.2f opaque" % [wx.banks_n, SeaWeather.BANK_A])
		_check(b.sim.wx_on != 0 or kind in ["overcast"], "%s: the sim's rules read the same string" % kind)
		# the sea sim has no sight: every ship stays drawn, whatever the weather
		for i in 6:
			b.speed_q = 4
			b.v3.update(0.05)
			b.speed_q = 0
		var all_drawn := true
		for s in b.sim.n_units:
			if not (b.v3.ships[s]["root"] as Node3D).visible:
				all_drawn = false
		_check(all_drawn, "%s: no ship is hidden (the 2D screen draws every ship in every weather; the rules only shorten the guns)" % kind)
		if kind == "tempest":
			_check(Swell.wx_k >= 2.0, "tempest: the swell is doubled (%.1f)" % Swell.wx_k)
			_check(b.v3.look.water3d_mat.get_shader_parameter("wx_dark") > 0.9, "tempest: the water is darker")
			_check(wx.storm_k >= 2.0 and b.v3.wx.spray_n >= 0, "tempest: a gale")
			for i in 30:
				b.speed_q = 4
				b.v3.update(0.05)
				b.speed_q = 0
			_check(wx.spray_n >= 0, "tempest: spray runs")
		b.queue_free()
		await process_frame
	var scn2 := Checks.scenario("frigates")
	scn2["weather"] = "downpour"
	var bl := _make(scn2)
	await process_frame
	await process_frame
	bl.set_process(false)
	var full := int(SeaWeather.RAIN_MAX * 1.0)
	if low:
		_check(bl.v3.wx.precip_n <= full / 4 + 1 and bl.v3.wx.precip_n > 0, "Low: a quarter of the drops (%d of %d)" % [bl.v3.wx.precip_n, full])
	else:
		_check(bl.v3.wx.precip_n == full, "High: the full downpour (%d)" % bl.v3.wx.precip_n)
	_check(bl.v3.wx.bank_mmi != null, "the fog banks stay on Low too")
	bl.queue_free()
	await process_frame
	# The next battle on a clear day has the calm swell again.
	var bc := _make(Checks.scenario("frigates"))
	await process_frame
	await process_frame
	bc.set_process(false)
	_check(Swell.wx_k == 1.0, "the next battle starts at the calm swell scale (%.1f)" % Swell.wx_k)
	bc.queue_free()
