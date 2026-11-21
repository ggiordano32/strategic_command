extends SceneTree
## The 3D resolution setting and its Auto governor (game/render_scale.gd): headless, `godot --headless --path . -s tests/render_scale_test.gd`.
const RS := preload("res://game/render_scale.gd")

var fails := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", what)


## Feeds frames of the given fps for `seconds`; returns the scales it changed to, in order.
func _run(g: RS.Governor, fps: float, seconds: float, active := true, hidden := false, px := 1 << 30) -> Array:
	var out: Array = []
	var dt := 1.0 / fps
	var t := 0.0
	while t < seconds:
		var r := g.tick(dt, active, hidden, px)
		if r > 0:
			out.append(r)
		t += dt
	return out


## Frames at `fps` until the warm-up is over.
func _warm(g: RS.Governor, fps: float, px := 1 << 30) -> void:
	var n := 0
	while g.warm < RS.WARMUP_S and n < 100000:
		g.tick(1.0 / fps, true, false, px)
		n += 1


## One counted window at `fps` (frames until a window ends); returns the scale it changed to, else 0.
func _win(g: RS.Governor, fps: float, px := 1 << 30) -> int:
	var w := g.windows
	var n := 0
	while g.windows == w and n < 100000:
		var r := g.tick(1.0 / fps, true, false, px)
		if r > 0:
			return r
		n += 1
	return 0


func _initialize() -> void:
	# steady 60 fps never steps
	var g := RS.Governor.new(100, true)
	_check(_run(g, 60.0, 120.0).is_empty() and g.scale == 100, "60 fps holds 100")
	# 20 fps: nothing in the warm-up (3 s) and the first window; a step after two windows
	g = RS.Governor.new(100, true)
	_check(_run(g, 20.0, 3.0 + 3.0 + 2.9).is_empty(), "no step before two slow windows after the warm-up")
	_check(_run(g, 20.0, 0.3) == [75], "the second slow window steps 100 -> 75")
	_check(g.why == "slow" and absf(g.fps_before - 20.0) < 0.5, "a step says slow and keeps the fps that caused it")
	# each step helps (+25 %): on to 50 (on a big window), never up, stops at 50
	g = RS.Governor.new(100, true)
	_warm(g, 20.0)
	_check(_win(g, 20.0) == 0 and _win(g, 20.0) == 75, "100 -> 75")
	_warm(g, 25.0)
	_check(_win(g, 25.0) == 0 and _win(g, 25.0) == 0, "two judged windows at 25 fps (+25 %): the step stays")
	_check(_win(g, 25.0) == 0 and _win(g, 25.0) == 60 and g.why == "slow", "two more slow windows: 75 -> 60")
	_warm(g, 32.0)
	_win(g, 32.0)
	_win(g, 32.0)
	_check(g.scale == 60 and g.enabled, "judged 32 fps (+28 %) keeps 60")
	_check(_win(g, 20.0) == 0 and _win(g, 20.0) == 50, "60 -> 50")
	_warm(g, 40.0)
	_win(g, 40.0)
	_win(g, 40.0)
	_check(g.scale == 50 and g.enabled, "judged 40 fps keeps 50")
	_check(_win(g, 20.0) == 0 and _win(g, 20.0) == 0 and g.scale == 50 and not g.enabled, "stops at 50")
	_check(_run(g, 20.0, 30.0).is_empty() and _run(g, 100.0, 30.0).is_empty() and g.scale == 50, "never up, no more steps")
	# the pixel floor: 0.53 MP never steps; 1.40 MP reaches 60 but not 50; 4 MP reaches 50
	g = RS.Governor.new(100, true)
	_warm(g, 20.0, 530_000)
	_check(_win(g, 20.0, 530_000) == 0 and _win(g, 20.0, 530_000) == 0 and g.scale == 100 and not g.enabled, "0.53 MP (75 % = 0.30 MP): never steps")
	g = RS.Governor.new(100, true)
	_warm(g, 20.0, 1_400_000)
	_win(g, 20.0, 1_400_000)
	_check(_win(g, 20.0, 1_400_000) == 75, "1.40 MP: 100 -> 75")
	_warm(g, 24.0, 1_400_000)
	_win(g, 24.0, 1_400_000)
	_win(g, 24.0, 1_400_000)
	_win(g, 24.0, 1_400_000)
	_check(_win(g, 24.0, 1_400_000) == 60, "1.40 MP: 75 -> 60 (0.504 MP)")
	_warm(g, 30.0, 1_400_000)
	_win(g, 30.0, 1_400_000)
	_win(g, 30.0, 1_400_000)
	_check(_win(g, 20.0, 1_400_000) == 0 and _win(g, 20.0, 1_400_000) == 0 and g.scale == 60 and not g.enabled, "1.40 MP: not 50 (0.35 MP), switched off at 60")
	g = RS.Governor.new(100, true)
	_warm(g, 20.0, 4_000_000)
	_win(g, 20.0, 4_000_000)
	_win(g, 20.0, 4_000_000)
	_warm(g, 30.0, 4_000_000)
	_win(g, 30.0, 4_000_000)
	_win(g, 30.0, 4_000_000)
	_win(g, 20.0, 4_000_000)
	_win(g, 20.0, 4_000_000)
	_warm(g, 30.0, 4_000_000)
	_win(g, 30.0, 4_000_000)
	_win(g, 30.0, 4_000_000)
	_win(g, 20.0, 4_000_000)
	_check(_win(g, 20.0, 4_000_000) == 50, "4 MP reaches 50 (1.0 MP)")
	# the undo: a step that did not help goes back up and Auto is off
	g = RS.Governor.new(100, true)
	_warm(g, 20.0)
	_win(g, 20.0)
	_check(_win(g, 20.0) == 75, "20 fps: stepped to 75")
	_warm(g, 21.0)
	_check(_win(g, 21.0) == 0, "the first judged window waits")
	var back := _win(g, 21.0)
	_check(back == 100 and g.scale == 100 and not g.enabled and g.why == "no_gain", "21 fps (+5 %%): back up to 100 and off (got %d)" % back)
	_check(absf(g.fps_before - 20.0) < 0.5 and absf(g.last_fps - 21.0) < 0.5, "the undo carries fps_before 20 and fps 21")
	_check(_run(g, 10.0, 30.0).is_empty() and g.scale == 100, "after the undo: no more changes")
	# a step that helped stays and can step again
	g = RS.Governor.new(100, true)
	_warm(g, 20.0)
	_win(g, 20.0)
	_win(g, 20.0)
	_warm(g, 26.0)
	_win(g, 26.0)
	_check(_win(g, 26.0) == 0 and g.scale == 75 and g.enabled, "20 -> 26 fps (+30 %): stays at 75")
	_win(g, 20.0)
	_check(_win(g, 20.0) == 60, "and steps again after two slow windows")
	# a hitch in a judged window is not counted
	g = RS.Governor.new(100, true)
	_warm(g, 20.0)
	_win(g, 20.0)
	_win(g, 20.0)
	_warm(g, 20.0)
	g.tick(1.5, true)
	_run(g, 20.0, 3.2)   # (the window with the hitch: dropped)
	_check(g._chk_n == 0, "a hitch window does not count as a judged one")
	# the session flag
	RS.auto_off = false
	RS.session = 100
	RS.auto_off = true
	_check(not RS.want_governor(), "the session flag keeps the next battle from trying again")
	RS.save_pref("auto", "user://render_scale_test.cfg")
	_check(not RS.auto_off, "saving the setting clears the flag")
	DirAccess.remove_absolute("user://render_scale_test.cfg")
	# not active (paused / deployment): nothing measured
	g = RS.Governor.new(100, true)
	_check(_run(g, 10.0, 60.0, false).is_empty() and g.warm == 0.0, "paused: no warm-up, no windows")
	# hidden and hitch windows are ignored (neither slow nor good)
	g = RS.Governor.new(100, true)
	_warm(g, 20.0)
	_win(g, 20.0)
	_check(g.low_n == 1, "one slow window counted")
	_check(_run(g, 20.0, 9.0, true, true).is_empty() and g.low_n == 1 and g.scale == 100, "hidden windows are thrown away")
	g = RS.Governor.new(100, true)
	_warm(g, 20.0)
	g.tick(1.5, true)   # a loading hitch: that window is dropped
	_run(g, 20.0, 1.6)
	_check(g.low_n == 0 and g.scale == 100 and g.windows == 0, "the window with a hitch is dropped (low_n %d)" % g.low_n)
	_win(g, 20.0)
	_check(g.low_n == 1 and _win(g, 20.0) == 75, "then two slow windows step")
	# a good window between two slow ones resets the count
	g = RS.Governor.new(100, true)
	_warm(g, 20.0)
	_win(g, 20.0)
	_win(g, 60.0)
	_check(_win(g, 20.0) == 0 and g.scale == 100, "slow, good, slow: no step")
	# a pause inside a window restarts that window
	g = RS.Governor.new(100, true)
	_warm(g, 60.0)
	_run(g, 20.0, 2.0)
	_run(g, 20.0, 1.0, false)
	_check(g.win_frames == 0, "a pause empties the window")
	# a hand-set number is not governed
	g = RS.Governor.new(75, false)
	_check(_run(g, 5.0, 60.0).is_empty() and g.scale == 75, "hand-set: the governor is off")
	g = RS.Governor.new(60, true)   # (a session that reached 60 goes on from there)
	_warm(g, 20.0)
	_win(g, 20.0)
	_check(_win(g, 20.0) == 50, "starts from the session's scale")
	# the setting round-trips through a temp file; junk reads as auto
	var path := "user://render_scale_test.cfg"
	DirAccess.remove_absolute(path)
	_check(RS.load_pref(path) == "auto", "default auto")
	for v in ["50", "60", "75", "100", "auto"]:
		RS.save_pref(v, path)
		_check(RS.load_pref(path) == v, "round trip " + v)
	var cf := ConfigFile.new()
	cf.set_value("video", "render_scale", "33")
	cf.save(path)
	_check(RS.load_pref(path) == "auto", "an unknown value reads as auto")
	DirAccess.remove_absolute(path)
	# percent(): a number, or the session's
	RS.session = 60
	_check(RS.percent("auto") == 60 and RS.percent("75") == 75, "percent in force")
	RS.session = 100
	# the viewport takes the scale
	RS.apply_scale(0.5, root)
	_check(is_equal_approx(root.scaling_3d_scale, 0.5), "viewport scale set")
	RS.reset(root)
	_check(is_equal_approx(root.scaling_3d_scale, 1.0), "viewport scale reset")
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
