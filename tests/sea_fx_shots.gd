extends SceneTree
## Shots of the sea battle's 3D effects, one case a run (stage D3; docs/design/sea.md "The 3D sea view, stage D3"; needs a window):
##   godot --script res://tests/sea_fx_shots.gd -- --case=NAME --out=PNG [--size=1280x720] [--no-hud] [--quality=low] [--size-m=METRES]
##     [--yaw=DEG] [--tilt=DEG] [--wait=FRAMES] [--weather=TOKENS]
## Cases: broadside (a line battle: the first broadsides), hits, splash, fire, fireship, blast, sink, strike, board, mast, galleys, calm
## (no effects, the same view), and the weathers: fog, rain, downpour, storm, tempest, snow, overcast. The one-off events of the sim that a
## fight takes minutes to produce (a magazine, a sinking, a strike, a mast) are fed to the view as the sim's own event kinds with the
## sim state they come with set by hand: the view is the thing under test.

const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const Quality := preload("res://game/quality.gd")
const Checks := preload("res://tests/sea_checks.gd")
const Shot := preload("res://tests/sea_shot.gd")
const UiScale := preload("res://game/ui_scale.gd")

var out := ""
var case_name := "broadside"
var size := Vector2i(1280, 720)
var hide_hud := false
var quality := ""
var size_m := 0.0
var yaw := -999.0
var tilt := -1.0
var wait := -1
var weather := ""
var b: SeaBattle = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v: String = a.get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--case="): case_name = v
		elif a.begins_with("--size="): size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
		elif a == "--no-hud": hide_hud = true
		elif a.begins_with("--quality="): quality = v
		elif a.begins_with("--size-m="): size_m = float(v)
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--tilt="): tilt = float(v)
		elif a.begins_with("--wait="): wait = int(v)
		elif a.begins_with("--weather="): weather = v
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _focus(p: Vector2, sz: float) -> void:
	b.v3.target = p
	b.v3.size = size_m if size_m > 0.0 else sz
	b.v3.sync_camera()


func _scenario() -> Dictionary:
	match case_name:
		"broadside", "hits", "splash":
			return Shot.line_scenario()
		"fireship":
			return Checks.scenario("fireship")
		"board":
			return Checks.scenario("melee")
		"galleys":
			return Checks.scenario("galleys")
		"fog", "rain", "downpour", "storm", "tempest", "snow", "overcast":
			var s := Shot.line_scenario()
			s["weather"] = case_name if weather == "" else weather
			return s
	return Checks.scenario("frigates")


func _run() -> void:
	var phone := size.x < 1000 or size.y < 500
	UiScale._dpr_override = 3.0 if phone else 1.0
	UiScale._touch_override = 1 if phone else 0
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	UiScale.apply(root)
	await _f(4)
	if quality == "low":
		Quality.session_low = true
	b = SeaBattle.new()
	b.scenario = _scenario()
	if weather != "" and not b.scenario.has("weather"):
		b.scenario["weather"] = weather
	b.scenario["ai_sides"] = [0, 1]
	b.seed_value = 7
	b.view_3d = true
	b.speed_q = 0
	root.add_child(b)
	await _f(6)
	b.sim.ai_sides[0] = 1
	b._snap_prev()
	if yaw > -998.0:
		b.v3.yaw = deg_to_rad(yaw)
		b.v3.set_lamp(b.v3.yaw)
		b.v3.open_fit()
	if tilt > 0.0:
		b.v3.tilt = tilt
	b.v3.sync_camera()
	b.selection.clear()
	await _case()
	if hide_hud:
		for ch in b.get_children():
			if ch is CanvasLayer or ch is Control:
				ch.visible = false
	await _f(2)
	if out != "":
		root.get_texture().get_image().save_png(out)
		print("saved ", out)
	var fx = b.v3.fx
	print("FX ", JSON.stringify(fx.kind_counts), " events ", fx.events_seen, " smoke ", fx.n_smoke, " flame ", fx.n_flame, " flash ", fx.n_flash, " sph ", fx.n_sph, " box ", fx.n_box, " disc ", fx.n_disc, " gt ", snappedf(fx.gt, 0.01), " tick ", b.sim.tick)
	quit(0)


## Run the battle (speed_q 4: 1 x) until `cond` or `max_frames`.
func gt_ok(_fx, t0: float) -> bool:
	return t0 > -1.0


func _until(cond: Callable, max_frames: int, speed := 16) -> bool:
	b.speed_q = speed
	for i in max_frames:
		await process_frame
		if cond.call():
			b.speed_q = 4
			return true
	b.speed_q = 4
	return false


func _case() -> void:
	var sim = b.sim
	var fx = b.v3.fx
	match case_name:
		"broadside", "hits", "splash":
			# run until the event shows, then freeze the game clock a moment after it: the shot is then a fixed instant of the effect
			var fp := [Vector2(b.v3.field) * 0.5, 0.0]
			# step the sim itself to just before the first broadside (it took 150 s of frames on a loaded machine), then let frames show it
			var n_steps := 0
			while sim.ev_n == 0 and n_steps < 6000 and sim.ended == 0:
				sim.step()
				n_steps += 1
			b._snap_prev()
			var cond := func() -> bool:
				if case_name == "broadside":
					if fx._flashes.is_empty():
						return false
					var q: Vector3 = fx._flashes[0]["p"]
					fp[0] = Vector2(q.x, q.z)
					fp[1] = float(fx._flashes[0]["t0"])
					return gt_ok(fx, fp[1])
				if case_name == "hits":
					for h in fx._hits:
						if bool(h["armed"]):
							var q2: Vector3 = h["wp"]
							fp[0] = Vector2(q2.x, q2.z)
							fp[1] = float(h["t0"])
							return true
					return false
				if fx._splashes.is_empty():
					return false
				var sp: Dictionary = fx._splashes[0]
				if fx.gt < float(sp["t0"]):
					return false
				fp[0] = sp["p"]
				fp[1] = float(sp["t0"])
				return true
			var ok: bool = await _until(cond, 2400, 16)
			print("reached ", ok)
			b.speed_q = 0
			var off := 0.14 if case_name == "broadside" else (0.15 if case_name == "hits" else 0.55)
			fx.gt = float(fp[1]) + (float(wait) / 100.0 if wait >= 0 else off)
			await _f(3)
			_focus(fp[0], 230.0 if case_name != "hits" else 150.0)
			if case_name == "hits":
				for h in fx._hits:
					print("HIT ", h.get("s"), " armed ", h["armed"], " t0 ", snappedf(float(h["t0"]), 0.01), " gt ", snappedf(fx.gt, 0.01), " wp ", h.get("wp"), " shot ", h["shot"], " scr ", b.v3.project(Vector2(Vector3(h.get("wp", Vector3.ZERO)).x, Vector3(h.get("wp", Vector3.ZERO)).z), Vector3(h.get("wp", Vector3.ZERO)).y), " ship scr ", b.v3.project(b._pos(int(h["s"])), 3.0))
		"fire":
			sim.s_burn[1] = 800
			sim.s_burn[0] = 400
			b.speed_q = 4
			await _f(wait if wait >= 0 else 40)
			b.speed_q = 0
			await _f(3)
			_focus(b._pos(1), 170.0)
		"fireship":
			var fs := -1
			for s in sim.n_units:
				if sim.s_type[s] == sim.s_type[1] and sim.u_side[s] == 0:
					fs = s
			sim.s_lit[fs] = sim.tick
			sim.s_burn[fs] = 900
			b.speed_q = 4
			b.v3.on_event(SeaSim.EV_LIT, fs, 0, -1, 0, 0)
			await _f(wait if wait >= 0 else 40)
			b.speed_q = 0
			await _f(3)
			_focus(b._pos(fs), 150.0)
		"blast":
			var t: int = sim.tick
			sim.u_state[1] = SeaSim.S_SUNK
			sim.s_blown[1] = 1
			sim.s_end_t[1] = t
			b.speed_q = 0
			b.v3.on_event(SeaSim.EV_BLAST, 1, 0, -1, 0, 0)
			fx.gt += (float(wait) / 100.0 if wait >= 0 else 0.45)
			await _f(3)
			_focus(b._pos(1), 330.0)
		"sink":
			sim.u_state[1] = SeaSim.S_SUNK
			sim.s_end_t[1] = sim.tick - 30
			b.speed_q = 0
			b.v3.on_event(SeaSim.EV_SINK, 1, 0, -1, 0, 0)
			fx.gt += (float(wait) / 100.0 if wait >= 0 else 3.5)
			await _f(3)
			_focus(b._pos(1), 170.0)
		"strike":
			sim.u_state[1] = SeaSim.S_STRUCK
			sim.s_end_t[1] = sim.tick
			sim.s_sail[1] = 0
			b.speed_q = 0
			b.v3.on_event(SeaSim.EV_STRIKE, 1, 0, -1, 0, 0)
			fx.gt += (float(wait) / 100.0 if wait >= 0 else 0.6)
			await _f(3)
			_focus(b._pos(1), 110.0)
		"mast":
			await _f(3)
			sim.s_rig[1] = sim.s_rig0[1] / 5
			b.speed_q = 0
			await _f(2)
			if not fx._masts.is_empty():
				fx.gt = float(fx._masts[0]["t0"]) + (float(wait) / 100.0 if wait >= 0 else 1.0)
			await _f(3)
			_focus(b._pos(1), 170.0)
		"board":
			# two hulls laid alongside and grappled (the state a boarding leaves), the grapnels thrown now
			sim.s_x[1] = sim.s_x[0] + 62 * 1024
			sim.s_y[1] = sim.s_y[0] + 4 * 1024
			sim.s_grap[0] = 1
			sim.s_grap[1] = 0
			sim.s_boarder[0] = 1
			b._snap_prev()
			b.speed_q = 0
			b.v3.on_event(SeaSim.EV_GRAPPLE, 0, 0, 1, 0, 0)
			fx.gt += (float(wait) / 100.0 if wait >= 0 else 0.8)
			await _f(3)
			fx.on_event(SeaSim.EV_DECK_SHOT, 0, 0, 0, 0, 0)
			fx.gt += 0.1
			await _f(2)
			_focus((b._pos(0) + b._pos(1)) * 0.5, 170.0)
		"galleys":
			b.speed_q = 16
			await _f(wait if wait >= 0 else 180)
			b.speed_q = 4
			await _f(10)
			var c := Vector2.ZERO
			for s in sim.n_units:
				c += b._pos(s)
			_focus(c / sim.n_units, 420.0)
		"calm":
			await _f(10)
			_focus((b._pos(0) + b._pos(1)) * 0.5, 330.0)
		_:
			# a weather: the line battle at its opening fit, a little in
			b.speed_q = 4
			await _f(wait if wait >= 0 else 60)
			if size_m > 0.0:
				b.v3.size = size_m
				b.v3.sync_camera()
