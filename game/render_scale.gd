extends RefCounted
## 3D resolution (2026-11-20), a view preference in user://settings.cfg
## [video] render_scale = auto | 100 | 75 | 60 | 50 ("--render-scale=N|auto" on the command line and "?scale=N|auto" in the web's URL
## override it for the session, as quality does). The battle views (land and sea) draw their 3D scene at that share of the
## window's size (Viewport.scaling_3d_scale, bilinear: the one mode the Compatibility renderer has) and scale it up; the HUD,
## the overlay and every label stay at full resolution. Auto starts at 100 and a Governor steps it down when battles run slowly.
## The Graphics (quality) choice is independent of it. View only: nothing here touches the sim.

const SETTINGS := "user://settings.cfg"
const STEPS: Array[int] = [100, 75, 60, 50]
const LOW_FPS := 27.0    # a measured window under this is a slow one
const WINDOW_S := 3.0    # the length of a window
const WARMUP_S := 3.0    # a battle's first seconds (and the seconds after a step) are not measured
const NEED_LOW := 2      # slow windows in a row that cost a step
const MIN_PIXELS := 450_000   # Auto never steps to a scale whose internal 3D picture would be under this many pixels
const GAIN := 1.15       # the two windows after a step must average this much above the fps that triggered it, else the step is undone
static var session := 100          # the scale Auto reached this session (it only goes up by the one undo of a step that did not help)
static var auto_off := false       # the governor undid a step this session: no more tries (until the setting is saved again)
static var _web := "?"             # the URL query's scale ("?" not read yet)


static func _valid(v: String) -> bool:
	return v == "auto" or (v.is_valid_int() and int(v) in STEPS)


static func _launch_override() -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--render-scale="):
			var v := str(a).get_slice("=", 1).to_lower()
			if _valid(v):
				return v
	if OS.has_feature("web"):
		if _web == "?":
			_web = ""
			var q = JavaScriptBridge.eval("window.location.search", true)
			if q is String:
				for kv in (q as String).trim_prefix("?").split("&"):
					if kv.begins_with("scale=") and _valid(kv.get_slice("=", 1)):
						_web = kv.get_slice("=", 1)
		return _web
	return ""


## The setting: "auto" or "100" / "75" / "60" / "50". `path` is for tests.
static func load_pref(path := SETTINGS) -> String:
	if path == SETTINGS:
		var o := _launch_override()
		if o != "":
			return o
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return "auto"
	var v := str(cf.get_value("video", "render_scale", "auto"))
	return v if _valid(v) else "auto"


static func save_pref(v: String, path := SETTINGS) -> void:
	var cf := ConfigFile.new()
	cf.load(path)
	cf.set_value("video", "render_scale", v)
	cf.save(path)
	session = 100
	auto_off = false


## The scale in force, in percent: the hand-set number, else what Auto has reached.
static func percent(pref := "") -> int:
	var p := pref if pref != "" else load_pref()
	return session if p == "auto" else int(p)


## Draws the viewport's 3D at that share (1.0: untouched).
static func apply_scale(s: float, vp: Viewport) -> void:
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = clampf(s, 0.25, 1.0)


## The pixels the 3D scene is drawn on: the window's real size (the root viewport's visible rect is the stretched virtual size, 800 x 1408
## on the phone whose window is 1080 x 1902, so it would understate the work).
static func real_pixels(win: Window) -> int:
	return win.size.x * win.size.y


## Whether a battle starts the governor: Auto, not undone this session, a real window.
static func want_governor() -> bool:
	return load_pref() == "auto" and not auto_off and DisplayServer.get_name() != "headless" and not ("--no-auto-measure" in OS.get_cmdline_user_args())


static func apply(vp: Viewport) -> void:
	apply_scale(percent() / 100.0, vp)


## Back to full size (a battle leaves: the campaign and the menus have no 3D, but the next view starts clean).
static func reset(vp: Viewport) -> void:
	apply_scale(1.0, vp)


## The Auto governor: fps samples in, a scale out. Pure (no engine calls): a headless test drives it with fake frames.
class Governor extends RefCounted:
	var scale := 100          # percent in force
	var enabled := true       # false with a hand-set number, at the last step, at the pixel floor, or after the undo
	var warm := 0.0           # warm-up seconds counted so far
	var win_t := 0.0
	var win_frames := 0
	var win_bad := false      # a hidden tab or a hitch fell in this window: it is thrown away
	var low_n := 0            # slow windows in a row
	var last_fps := 0.0       # the last window that counted
	var windows := 0          # windows that counted
	var why := ""             # of the last change: "slow" (a step down) or "no_gain" (the undo)
	var fps_before := 0.0     # the fps that triggered the last step (the undo reports it)
	var _chk_n := 0           # counted windows since the last step, while its effect is being judged
	var _chk_sum := 0.0
	var _judging := false     # a step's effect is being judged (its next two counted windows)

	func _init(start := 100, auto := true) -> void:
		scale = start
		enabled = auto and start > STEPS[STEPS.size() - 1]

	## One frame. `active`: a battle is running and not paused. `pixels`: the 3D picture's size at 100 % (the window's real pixels).
	## Returns the new scale (percent) when this frame changed it (lower: a step; higher: the undo), else 0.
	func tick(dt: float, active: bool, hidden := false, pixels := 1 << 30) -> int:
		if not enabled:
			return 0
		if not active:
			win_t = 0.0
			win_frames = 0
			win_bad = false
			return 0
		if hidden or dt > 1.0:
			win_bad = true
		if warm < WARMUP_S:
			if not win_bad:
				warm += dt
			else:
				win_bad = false   # (a hitch in the warm-up just does not count as warm time)
			return 0
		win_t += dt
		win_frames += 1
		if win_t < WINDOW_S:
			return 0
		var fps := win_frames / win_t
		var bad := win_bad
		win_t = 0.0
		win_frames = 0
		win_bad = false
		if bad:
			return 0
		last_fps = fps
		windows += 1
		var i := STEPS.find(scale)
		if _judging:
			_chk_n += 1
			_chk_sum += fps
			if _chk_n == 2:
				_judging = false
				if _chk_sum / 2.0 < fps_before * GAIN and i > 0:
					var back: int = STEPS[i - 1]
					scale = back
					enabled = false
					why = "no_gain"
					last_fps = _chk_sum / 2.0   # (the undo reports the mean after the step)
					return back
			return 0
		if fps >= LOW_FPS:
			low_n = 0
			return 0
		low_n += 1
		if low_n < NEED_LOW:
			return 0
		low_n = 0
		if i < 0 or i >= STEPS.size() - 1:
			enabled = false
			return 0
		var nxt: int = STEPS[i + 1]
		if float(pixels) * nxt * nxt / 10000.0 < MIN_PIXELS:
			enabled = false   # (the next picture would be too small to be worth it)
			return 0
		scale = nxt
		warm = 0.0   # (the new size's first seconds are warm-up again)
		why = "slow"
		fps_before = fps
		_judging = true
		_chk_n = 0
		_chk_sum = 0.0
		return scale
