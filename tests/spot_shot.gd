extends SceneTree
## Close 3D shots of men at cover spots (docs/design/battle_sim.md "Cover from the ground up, piece 1: one man at one
## spot"): tests/spot_probe.gd's set pieces in the battle view (windowed), the unit ordered to the spot, the enemy line
## firing; after --secs the view is paused and centred on the man nearest the case's spot.
##   godot --path . --resolution 1280x720 -s tests/spot_shot.gd -- --out=DIR [--cases=wcorner:cov,wcorner:open,wall:cov,polis:cov]
##       [--secs=40] [--zoom=6.0] [--yaw=-1 (the threat's bearing turned a quarter: from the side)] [--elev=-1 (the view's own)]
## Cases as tests/spot_probe.gd's (piece 4: fwall30, fwall12, the field wall with 24 men).
## Saves DIR/spot_<case>_<threat>.png and prints the men near the spot (place, facing against the threat's bearing).
## Piece 6, --rot: after --secs the run goes on until two men are 1 s into an exchange at the edge (men take turns),
## saves DIR/spot_<case>_<threat>_mid.png, then 3 s more and DIR/spot_<case>_<threat>_after.png.
const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const FM := preload("res://sim/fixed_math.gd")
const Probe := preload("res://tests/spot_probe.gd")
const M := 1024

var out := "user://"
var cases := ["wcorner:cov", "wcorner:open", "wall:cov", "polis:cov"]
var secs := 40
var zoom := 6.0
var yaw := -1.0
var elev := -1.0
var rot := false
var b


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v.trim_suffix("/") + "/"
		elif a.begins_with("--cases="): cases = Array(v.split(","))
		elif a.begins_with("--secs="): secs = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--elev="): elev = float(v)
		elif a == "--rot": rot = true
	BoardView.force = "3d"
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(4)
	Engine.set_meta("spot_probe_lib", 1)
	var p = Probe.new()
	for cs: String in cases:
		var c := cs.get_slice(":", 0)
		var th := cs.get_slice(":", 1)
		var g: Dictionary = p._geo(c)
		if g.is_empty():
			print("SHOT %s: no geometry" % c)
			continue
		# The same set piece as the probe's (its scenario and orders), run in the battle view.
		var sc: Dictionary = p.scen(g, th)
		b = Battle.new()
		b.custom_scenario = sc
		b.seed_value = 7
		b.dive = false
		root.add_child(b)
		await _frames(40)
		b._set_paused(true)
		b.overlay.visible = false
		b.hud.visible = false
		var s = b.sim
		for o in range(2 if th != "turn" else 3, s.n_units):
			s.u_state[o] = BattleSim.U_LEFT
		var pt: Vector2i = g["p"]
		var bb: int = g["b"]
		s.queue_order(BattleSim.make_move_order(s.tick + 2, 0, pt.x, pt.y, bb, 4 * s.t_fsp[s.u_type[0]], 0))
		s.queue_order(BattleSim.make_fire_order(s.tick, 0, 1))
		s.queue_order(BattleSim.make_fire_order(s.tick, 1, 0 if th == "absent" else 1))
		var bcov := bb
		for k in secs * 10:
			s.step()
			p._top_up(s, [0, 1])
			if th == "open" and s.u_order[0] == BattleSim.O_NONE and s.u_cvb[0] >= 0 and s.u_cvb[0] != bcov:
				s.u_cvb[0] = bcov
				s.u_dirty[0] = 1
		if rot:
			var found := false
			for k in 1200:
				s.step()
				p._top_up(s, [0, 1])
				var rb: int = s.u_slot_base[0]
				for q: int in s.u_alive[0]:
					if s.s_xt[s.slot_soldier[rb + q]] == s.tick - 10:
						found = true
				if found:
					break
			print("SHOT rot: an exchange 1 s in found %s at tick %d (exchanges %d)" % [found, s.tick, s.stat_xch])
			await _shot(c, th, g, "_mid")
			for k in 30:
				s.step()
				p._top_up(s, [0, 1])
			await _shot(c, th, g, "_after")
		else:
			await _shot(c, th, g)
		b.queue_free()
		await _frames(4)
	BoardView.force = ""
	quit(0)


func _shot(c: String, th: String, g: Dictionary, sfx: String = "") -> void:
	var s = b.sim
	s.prev_x = s.pos_x.duplicate()
	s.prev_y = s.pos_y.duplicate()
	b._acc = 0.0
	b.soldiers.upload()
	var sp: Vector2i = g["spot"]
	var best := -1
	var bd := 1 << 40
	var bq: int = s.u_slot_base[0]
	for q: int in s.u_alive[0]:
		var i: int = s.slot_soldier[bq + q]
		var d := FM.approx_len(s.pos_x[i] - sp.x, s.pos_y[i] - sp.y)
		if d < bd:
			bd = d
			best = i
	var bb: int = g["b"]
	var ya := yaw if yaw >= 0.0 else fmod(bb * 360.0 / 1024.0 + 90.0 + 360.0, 360.0)
	BoardView.set_view(deg_to_rad(ya), elev if elev > 0.0 else BoardView.elev_deg)
	var cpt := Vector2(s.pos_x[best], s.pos_y[best]) / float(M)
	b.camera.zoom = Vector2(zoom, zoom)
	b._cam_to(cpt * Battle.PX_PER_M)
	b.camera.force_update_scroll()
	await _frames(8)
	var f := "%sspot_%s_%s%s.png" % [out, c, th, sfx]
	root.get_texture().get_image().save_png(f)
	var tb := FM.atan2_a(-FM.sin_a(bb), -FM.cos_a(bb)) if th == "open" else bb
	var desc := ""
	for q: int in s.u_alive[0]:
		var i: int = s.slot_soldier[bq + q]
		var d := FM.approx_len(s.pos_x[i] - sp.x, s.pos_y[i] - sp.y)
		if d > 6 * M:
			continue
		desc += " man %d at %.1f,%.1f (%.1f m from the spot) facing %d deg off the threat, clear of houses %s%s;" % [i, s.pos_x[i] / float(M),
			s.pos_y[i] / float(M), d / float(M), absi(FM.angle_diff(s.facing[i], tb)) * 360 / 1024,
			s.cl_on == 0 or s._clr_ok(s.pos_x[i], s.pos_y[i], BattleSim.CLR_MIN),
			(", exchanged %.1f s ago" % ((s.tick - s.s_xt[i]) / 10.0)) if rot and s.s_xt[i] > 0 and s.tick - s.s_xt[i] < 100 else ""]
	print("SHOT saved %s yaw %.0f centre man %d;%s" % [f, ya, best, desc])
