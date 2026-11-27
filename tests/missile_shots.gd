extends SceneTree
## Pictures of missiles in flight seen from close (docs/design/art_pipeline.md "Sling bullets and the engines' shot from close"):
## one unit of --shooter=<type key> (slinger, stone, field_gun ...) fires at an enemy unit 120 m off on a flat field; the sim is stepped by
## hand until one of the shooter's missiles is in flight (--f=0.45,0.55: the fraction of its flight; a lobbed shot's arc is a fifth of the range, so for it take --f=0.03,0.07 or it is off the top of the frame), the camera is put on that missile and
## two pictures are saved: with the missiles and with the 3D view's missiles hidden (the difference is the missile).
##   godot --path . --resolution 1280x720 -s tests/missile_shots.gd -- --out=DIR --shooter=slinger --zoom=4 --soldiers=gpu --quality=high
##       [--pack=rome|west (only printed: the unit key decides)] [--dist=120] [--f=0.45,0.55] [--lead=ticks: the camera on where the missile will be that many ticks on; a fast shot (a gun's) is drawn ahead of the tick] [--yaw=] [--elev=22]
## A fast direct shot (--shooter=field_gun, about 6 ticks of flight): the first tick with the shot at fraction fmin or more is taken (--f=0.4,0.6), the camera is on its own ground point at that tick, and with --lead=-0.8 (the view draws a fast shot about 16 m behind the sim tick it is paused on) the shot sits in the frame (above the centre: it flies at chest height).
## Files DIR/m_<shooter>_z<zoom>.png and DIR/m_<shooter>_z<zoom>_nomissiles.png (full frame). Prints
## MSHOT <shooter> zoom=<z> missiles_in_air=<n> kind=<k> and MSHOT centre <x> <y> (the missile's pixel in the frame).
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

var out := "user://"
var shooter := "slinger"
var pack := "rome"
var zoom := 4.0
var dist := 120
var yaw := -1.0
var elev := 22.0
var lead := 0.0
var fmin := 0.45
var fmax := 0.55


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="):
			out = v.trim_suffix("/") + "/"
			DirAccess.make_dir_recursive_absolute(out)
		elif a.begins_with("--shooter="): shooter = v
		elif a.begins_with("--pack="): pack = v
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--dist="): dist = int(v)
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--elev="): elev = float(v)
		elif a.begins_with("--lead="): lead = float(v)
		elif a.begins_with("--f="):
			fmin = float(v.get_slice(",", 0))
			fmax = float(v.get_slice(",", 1))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(4)
	var ty := UT.index_of(shooter)
	var foe := UT.index_of("musketeers" if pack == "west" else "archer")
	var up: int = Scenarios.FACE_UP
	var units := [Scenarios.unit(0, ty, UT.size_of(ty), 150, 230, up), Scenarios.unit(1, foe, 60, 150, 230 - dist, (up + 512) & 1023)]
	var sc := {"width_m": 300, "height_m": 300, "ai_sides": [], "orders": [], "los": 1, "time_limit": 100000, "deploy_time": 0,
		"equip": [], "terrain": {"kind": 0, "rocks": []}, "units": units}
	var b = Battle.new()
	b.custom_scenario = sc
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _frames(40)
	b._set_paused(true)
	b.overlay.visible = false
	b.hud.visible = false
	var s = b.sim
	for o in range(2, s.n_units):
		s.u_state[o] = BattleSim.U_LEFT
	s.queue_order(BattleSim.make_fire_order(s.tick, 0, 1))
	var k := -1
	var slot := -1
	var n_air := 0
	for step in 3000:
		s.step()
		for i in s.pr_t0.size():
			if s.pr_t1[i] > s.pr_t0[i] and s.pr_unit[i] == 0 and s.tick >= s.pr_t0[i] and s.tick <= s.pr_t1[i]:
				n_air += 1
				var f: float = float(s.tick - s.pr_t0[i]) / float(s.pr_t1[i] - s.pr_t0[i])
				# the first tick at or past fmin takes it: a fast shot (a gun's, 20 m a tick: a 120 m flight is 6 ticks) has
				# no tick inside a narrow range, so fmax only keeps a slow shot's choice from being a late one
				if slot < 0 and f >= fmin and (f <= fmax or s.pr_t1[i] - s.pr_t0[i] <= 12):
					slot = i
		if slot >= 0:
			break
		n_air = 0
	if slot < 0:
		print("MSHOT %s: no missile found" % shooter)
		quit(1)
		return
	k = b.soldiers._pr_flags[0] >> 1
	var f2: float = float(s.tick - s.pr_t0[slot]) / float(s.pr_t1[slot] - s.pr_t0[slot])
	var mp := Vector2(s.pr_sx[slot], s.pr_sy[slot]).lerp(Vector2(s.pr_x[slot], s.pr_y[slot]), f2 + lead / float(s.pr_t1[slot] - s.pr_t0[slot])) / 1024.0
	s.prev_x = s.pos_x.duplicate()
	s.prev_y = s.pos_y.duplicate()
	b._acc = 0.0
	var ya := yaw if yaw >= 0.0 else fmod(s.u_face[0] * 360.0 / 1024.0 + 90.0 + 45.0 + 360.0, 360.0)
	BoardView.set_view(deg_to_rad(ya), elev)
	b.camera.zoom = Vector2(zoom, zoom)
	b._cam_to(mp * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	b.soldiers.upload()
	await _frames(8)
	var name := "m_%s_z%s" % [shooter, str(zoom).replace(".0", "")]
	root.get_texture().get_image().save_png("%s%s.png" % [out, name])
	b.view3d.pr_mmi.visible = false
	await _frames(2)
	root.get_texture().get_image().save_png("%s%s_nomissiles.png" % [out, name])
	print("MSHOT %s zoom=%s missiles_in_air=%d kind=%d (tick %d, flight fraction %.2f, range %d m)" % [shooter, str(zoom), n_air, k, s.tick, f2, UT.stat(ty, "m_range") / 1024])
	print("MSHOT centre 640 360 (the camera is on the missile's ground point; it flies above it)")
	quit(0)
