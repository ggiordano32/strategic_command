extends SceneTree
## Pictures of men at a low wall kneeling while they reload (docs/design/battle_sim.md "Men at a low wall kneel while they reload"):
## tests/spot_probe.gd's field wall (fwall30, 24 buccaneers behind a 1.3 m wall firing at an enemy line 80 m off) in the battle view
## (windowed), at four ticks: before the first shot, 7 ticks after the shot of the man nearest the wall's middle, half a reload later,
## and 6 ticks before his next shot (a reload is 180 ticks); each with SoldierLayer.kneel_on false (left) and true (right).
## Sheet DIR/sheet_<tier>.png, one row a moment. The tier is the process's: `--soldiers=model` (3D figures) or `--soldiers=cards`.
##   godot --path . --resolution 1280x720 -s tests/kneel_shots.gd -- --out=DIR --tier=fig|card --soldiers=gpu --quality=high
##       [--anim-pilot=1] [--zoom=7] [--yaw=] [--elev=] [--case=fwall30] [--live=1]
## Ticks are exact: after the unit stops the script steps to the next multiple of 20 ticks and releases fire there, so two runs print the
## same KSHOT lines whatever the frame timing. Row 5 (5_after_volley) is 3 ticks after the centre man's second shot; each row prints how many
## men fired within 8 ticks and the overlay's flash and smoke counts (KSHOT fx). --live=1: no pause, no hand-stepping: the battle runs by
## itself and one picture (live.png) is saved 3 frames after the centre man's second shot (KSHOT live ...).
## The animation set is on at Graphics High wherever the texture path is allowed, the flat field of fwall30 included, so
## `--soldiers=gpu --quality=high` is all the pictures need; `--anim-pilot=1` stays an option. The build machine's saved settings are
## Graphics Low on the compatible path (the set is off there), so on it the two flags are needed.
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const GunSmoke := preload("res://game/gun_smoke.gd")
const FM := preload("res://sim/fixed_math.gd")
const Probe := preload("res://tests/spot_probe.gd")
const SL := preload("res://game/soldier_layer.gd")
const M := 1024

var out := "user://"
var tier := "fig"
var zoom := 4.0
var yaw := -1.0
var elev := 22.0
var case_name := "fwall30"
var b
var crop := Rect2i(320, 200, 640, 300)
var cells: Array = []
var live := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="):
			out = v.trim_suffix("/") + "/"
			DirAccess.make_dir_recursive_absolute(out)
		elif a.begins_with("--live="): live = v == "1"
		elif a.begins_with("--tier="): tier = v
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--elev="): elev = float(v)
		elif a.begins_with("--case="): case_name = v
		elif a.begins_with("--crop="):
			var q := v.split(",")
			crop = Rect2i(int(q[0]), int(q[1]), int(q[2]), int(q[3]))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _step(s, p, n: int) -> void:
	for k in n:
		s.step()
		p._top_up(s, [0, 1])


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(4)
	Engine.set_meta("spot_probe_lib", 1)
	var p = Probe.new()
	var g: Dictionary = p._geo(case_name)
	var sc: Dictionary = p.scen(g, "cov")
	b = Battle.new()
	b.custom_scenario = sc
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _frames(40)
	if live:
		await _live(p, g)
		return
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	var s = b.sim
	for o in range(2, s.n_units):
		s.u_state[o] = BattleSim.U_LEFT
	for o in 2:
		for i in p._men(s, o):
			s.hp[i] = 1000000
	var pt: Vector2i = g["p"]
	var bb: int = g["b"]
	s.queue_order(BattleSim.make_move_order(s.tick + 2, 0, pt.x, pt.y, bb, 4 * s.t_fsp[s.u_type[0]], 0))
	s.queue_order(BattleSim.make_fire_order(s.tick, 0, 1))
	s.queue_order(BattleSim.make_fire_order(s.tick, 1, 0))
	var men: PackedInt32Array = p._men(s, 0)
	# until the unit has stopped, then a settling moment so the men stand on their spots
	# the unit holds its fire until it stands at the wall (the first picture is before its first shot)
	var arrived := -1
	var moving := false
	for k in 1500:
		s.u_fire[0] = 0
		s.step()
		p._top_up(s, [0, 1])
		if s.u_order[0] == BattleSim.O_MOVE:
			moving = true
		if moving and s.u_order[0] == BattleSim.O_NONE:
			arrived = s.tick
			break
	while s.tick % 20 != 0:
		s.u_fire[0] = 0
		s.step()
		p._top_up(s, [0, 1])
	for k in 60:
		s.u_fire[0] = 0
		s.step()
		p._top_up(s, [0, 1])
	print("KSHOT tier %s: the unit stopped at tick %d, now tick %d, fire held" % [tier, arrived, s.tick])
	var sp: Vector2i = g["spot"]
	# the man nearest the wall's middle
	var best := -1
	var bd := 1 << 40
	for i in men:
		var d: int = FM.approx_len(s.pos_x[i] - 150 * M, s.pos_y[i] - sp.y)
		if d < bd:
			bd = d
			best = i
	var r: int = s.t_m_reload[s.u_type[0]]
	await _moment("1_before", s, p, best)
	s.u_fire[0] = 1
	s.queue_order(BattleSim.make_fire_order(s.tick, 0, 1))
	# until the middle man shoots
	var last: int = s.s_rl[best]
	for k in 1000:
		s.step()
		p._top_up(s, [0, 1])
		if s.s_rl[best] != last:
			break
	var ts: int = s.s_rl[best]
	print("KSHOT centre man %d shot at tick %d (tick now %d), reload %d" % [best, ts, s.tick, r])
	_step(s, p, ts + 7 - s.tick)
	await _moment("2_going_down", s, p, best)
	_step(s, p, ts + r / 2 - s.tick)
	await _moment("3_mid_reload", s, p, best)
	_step(s, p, ts + r - 6 - s.tick)
	await _moment("4_before_shot", s, p, best)
	var last2: int = s.s_rl[best]
	for k in 1000:
		s.step()
		p._top_up(s, [0, 1])
		if s.s_rl[best] != last2:
			break
	var ts2: int = s.s_rl[best]
	print("KSHOT centre man's second shot at tick %d (tick now %d)" % [ts2, s.tick])
	_step(s, p, 3)
	await _moment("5_after_volley", s, p, best)
	_muzzle(s, best)
	# the sheet: a row a moment, before | after
	var w := 640
	var h := int(640.0 * crop.size.y / crop.size.x)
	var sheet := Image.create(w * 2 + 6, (h + 4) * 5, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.1, 0.1, 0.1))
	for q in 5:
		var pair: Array = cells[q]
		sheet.blit_rect(pair[0], Rect2i(0, 0, w, h), Vector2i(0, q * (h + 4)))
		sheet.blit_rect(pair[1], Rect2i(0, 0, w, h), Vector2i(w + 6, q * (h + 4)))
	sheet.save_png("%ssheet_%s.png" % [out, tier])
	print("KSHOT sheet saved %ssheet_%s.png %dx%d" % [out, tier, sheet.get_width(), sheet.get_height()])
	quit(0)


func _moment(label: String, s, p, centre: int) -> void:
	s.prev_x = s.pos_x.duplicate()
	s.prev_y = s.pos_y.duplicate()
	b._acc = 0.0
	var bb: int = 768  # FACE_UP's bearing is read from the unit's own facing below
	bb = s.u_cvb[0] if s.u_cvb[0] >= 0 else s.u_face[0]
	var ya := yaw if yaw >= 0.0 else fmod(bb * 360.0 / 1024.0 + 90.0 + 45.0 + 360.0, 360.0)
	BoardView.set_view(deg_to_rad(ya), elev)
	var cpt := Vector2(s.pos_x[centre], s.pos_y[centre]) / float(M)
	b.camera.zoom = Vector2(zoom, zoom)
	b._cam_to(cpt * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	var pair: Array = []
	var kn: Array = []
	for on in [false, true]:
		SL.kneel_on = on
		b.soldiers.upload()
		await _frames(8)
		var img: Image = root.get_texture().get_image()
		img.save_png("%sshot_%s_%s_%s.png" % [out, tier, label, "after" if on else "before"])
		var cr := img.get_region(crop)
		if crop.size.x != 640:
			cr.resize(640, int(640.0 * crop.size.y / crop.size.x), Image.INTERPOLATE_LANCZOS)
		pair.append(cr)
		# how many men carry a code, by the layer's own function
		var n := 0
		var codes := {}
		for i in p._men(s, 0):
			var c: int = SL.kneel_at(s, 0, i, s.tick)
			if c != 0:
				n += 1
				codes[c] = int(codes.get(c, 0)) + 1
		kn.append([n, codes])
	SL.kneel_on = true
	var fired := 0
	for i in p._men(s, 0):
		if s.tick - s.s_rl[i] >= 0 and s.tick - s.s_rl[i] <= 8:
			fired += 1
	var ov = b.overlay
	print("KSHOT fx %s: fired within 8 ticks %d, flashes_made %d, live flashes %d, smoke sprites %d" % [label, fired, ov.flashes_made, ov.flash_data()["pos"].size(), ov.smoke_sprites()])
	cells.append(pair)
	print("KSHOT %s: tick %d, men kneeling by kneel_at %d (codes %s), yaw %.0f elev %.0f zoom %.1f" % [label, s.tick, kn[1][0], str(kn[1][1]), ya, elev, zoom])


## What is drawn at one man's muzzle now: the flashes and smoke puffs within 1.5 m of his ground point, and the smoke tiles' centre colours.
func _muzzle(s, man: int) -> void:
	var ov = b.overlay
	var ppm: float = ov.px_per_m
	var mp := Vector2(s.pos_x[man], s.pos_y[man]) / float(M) * ppm
	var fd: Dictionary = ov.flash_data()
	var pos: PackedVector2Array = fd["pos"]
	var fa: PackedFloat32Array = fd["fa"]
	for k in pos.size():
		if pos[k].distance_to(mp) < ppm * 1.5:
			print("KSHOT muzzle flash %d: %.1f m from the man, fa %.3f" % [k, pos[k].distance_to(mp) / ppm, fa[k]])
	var n: int = ov.smoke_sprites()
	var sb: PackedFloat32Array = ov.smoke_buf()
	for i in n:
		var o: int = i * GunSmoke.STRIDE
		var d := Vector2(sb[o], sb[o + 1]).distance_to(mp)
		if d < ppm * 1.5:
			print("KSHOT muzzle puff %d: %.1f m, height %.1f px, offset (%.1f, %.1f), radius %.1f px (%.2f m), alpha %.3f, code %.0f" % [i, d / ppm, sb[o + 2], sb[o + 3], sb[o + 4], sb[o + 5], sb[o + 5] / ppm, sb[o + 6], sb[o + 7]])
	var img: Image = GunSmoke.texture().get_image()
	var t := img.get_height()
	for tile in GunSmoke.TILES:
		print("KSHOT tile %d centre colour %s" % [tile, str(img.get_pixel(tile * t + t / 2, t / 2))])


## A running battle: nothing paused or hand-stepped. The unit marches to the wall and fires by itself; the picture is saved 3 frames after
## the centre man's second shot.
func _live(p, g: Dictionary) -> void:
	b.overlay.visible = false
	b.hud.visible = false
	var s = b.sim
	for o in range(2, s.n_units):
		s.u_state[o] = BattleSim.U_LEFT
	for o in 2:
		for i in p._men(s, o):
			s.hp[i] = 1000000
	var pt: Vector2i = g["p"]
	var bb: int = g["b"]
	s.queue_order(BattleSim.make_move_order(s.tick + 2, 0, pt.x, pt.y, bb, 4 * s.t_fsp[s.u_type[0]], 0))
	s.queue_order(BattleSim.make_fire_order(s.tick, 0, 1))
	s.queue_order(BattleSim.make_fire_order(s.tick, 1, 0))
	var men: PackedInt32Array = p._men(s, 0)
	var sp: Vector2i = g["spot"]
	var best := -1
	var bd := 1 << 40
	for i in men:
		var d: int = FM.approx_len(s.pos_x[i] - 150 * M, s.pos_y[i] - sp.y)
		if d < bd:
			bd = d
			best = i
	var shots := 0
	var last: int = s.s_rl[best]
	var frames := 0
	var set_cam := false
	var t_end := Time.get_ticks_msec() + 85000
	while shots < 2 and Time.get_ticks_msec() < t_end:
		await process_frame
		frames += 1
		if frames % 1000 == 1:
			print("KSHOT live progress: ms %d frame %d tick %d order %d paused %s phase %d" % [Time.get_ticks_msec(), frames, s.tick, s.u_order[0], str(b.paused), s.phase])
		if not set_cam and s.u_order[0] == BattleSim.O_NONE and s.tick > 60:
			set_cam = true
			var bb2: int = s.u_cvb[0] if s.u_cvb[0] >= 0 else s.u_face[0]
			var ya := yaw if yaw >= 0.0 else fmod(bb2 * 360.0 / 1024.0 + 90.0 + 45.0 + 360.0, 360.0)
			BoardView.set_view(deg_to_rad(ya), elev)
			b.camera.zoom = Vector2(zoom, zoom)
		if set_cam:
			b._cam_to(Vector2(s.pos_x[best], s.pos_y[best]) / float(M) * Battle.PX_PER_M)
		if s.s_rl[best] != last:
			last = s.s_rl[best]
			shots += 1
	for k in 3:
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png("%slive.png" % out)
	if "--nomissiles=1" in OS.get_cmdline_user_args():
		# the same frame with the 3D view's missiles hidden: what is left at the muzzles is not the missile
		b.view3d.pr_mmi.visible = false
		await process_frame
		root.get_texture().get_image().save_png("%slive_nomissiles.png" % out)
	var fired := 0
	for i in men:
		if s.tick - s.s_rl[i] >= 0 and s.tick - s.s_rl[i] <= 12:
			fired += 1
	var ov = b.overlay
	print("KSHOT live: tick %d, frames %d, second shot of man %d seen %d, fired within 12 ticks %d, flashes_made %d, live flashes %d, smoke sprites %d, paused %s" % [s.tick, frames, best, shots, fired, ov.flashes_made, ov.flash_data()["pos"].size(), ov.smoke_sprites(), str(b.paused) if "paused" in b else "?"])
	_muzzle(s, best)
	quit(0)
