extends SceneTree
## A sea fight sends its frame times (2026-11-27, docs/design/sea.md "A sea fight sends its frame times"), headless:
## godot --headless --path . --script res://tests/sea_perf_tele_test.gd
## (a) PerfWindow fed by hand, (b) a sea fight's screen with a stand-in Telemetry node: `sea_perf` every 5 s of frames, one
## `sea_view` after 10 s, nothing after the end, (c) a screen with no Telemetry node samples nothing.

const SeaBattle := preload("res://game/sea_battle.gd")
const PerfWindow := preload("res://game/perf_window.gd")
const Checks := preload("res://tests/sea_checks.gd")

const PERF_KEYS := ["window_s", "frames", "fps_avg", "fps_min", "frame_ms_p95", "frame_ms_max", "process_ms", "ticks", "sim_ms_mean",
	"sim_ms_max", "tick", "ships", "ships_all", "speed", "paused", "coop", "quality", "render_scale", "scale_pref", "draw_calls",
	"prims", "cam_m"]
const VIEW_KEYS := ["ships_a", "ships_b", "quality", "render_scale", "size", "fps_avg", "coast", "weather"]

var _ok := true
var got: Array = []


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


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _near(a: float, b: float, what: String) -> void:
	_check(absf(a - b) <= 1e-3 * maxf(1.0, absf(b)), "%s (%.4f vs %.4f)" % [what, a, b])


func _initialize() -> void:
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _rows(kind: String) -> Array:
	return got.filter(func(r): return r["kind"] == kind)


func _screen() -> SeaBattle:
	var scn := Checks.scenario("frigates")
	scn["ai_sides"] = [0, 1]
	var sb := SeaBattle.new()
	sb.scenario = scn
	sb.seed_value = 5
	sb.speed_q = 4
	root.add_child(sb)
	await _f(4)
	sb.set_process(false)
	sb._perf.take()
	sb._view_time = 0.0
	sb._view_frames = 0
	return sb


func _run() -> void:
	# ---- (a) the window by hand
	var w := PerfWindow.new()
	for i in 100:
		w.add(0.02, 0.004)
	w.add(0.1, 0.004)
	_check(not w.due(5.0), "2.1 s: not due")
	for i in 150:
		w.add(0.02, 0.004)
	_check(w.due(5.0), "5.1 s: due")
	w.add_tick(3.0)
	w.add_tick(7.0)
	var d := w.take()
	_near(d["frames"], 251, "frames")
	_near(d["window_s"], 5.1, "window_s")
	_near(d["fps_avg"], 251.0 / 5.1, "fps_avg")
	_near(d["frame_ms_max"], 100.0, "frame_ms_max")
	_near(d["frame_ms_p95"], 20.0, "frame_ms_p95")
	_near(d["fps_min"], 10.0, "fps_min")
	_near(d["process_ms"], 4.0, "process_ms")
	_near(d["ticks"], 2, "ticks")
	_near(d["sim_ms_mean"], 5.0, "sim_ms_mean")
	_near(d["sim_ms_max"], 7.0, "sim_ms_max")
	_check(not w.due(5.0), "after take: not due")
	var z := w.take()
	var zeros := true
	for k in z:
		zeros = zeros and float(z[k]) == 0.0
	_check(zeros and z.size() == 10, "an empty window takes zeros")

	# ---- (b) a screen with a Telemetry node
	var real := root.get_node_or_null("Telemetry")   # (the autoload exists under --script: stood in for, put back at the end)
	if real != null:
		root.remove_child(real)
	var tele := _Tele.new(got)
	tele.name = "Telemetry"
	root.add_child(tele)
	var sb := await _screen()
	for i in 100:
		sb._process(0.05)
	var rows := _rows("sea_perf")
	_check(rows.size() == 1 and _rows("sea_view").is_empty(), "5 s: one sea_perf, no sea_view (%d)" % rows.size())
	if rows.size() == 1:
		var r: Dictionary = rows[0]
		var miss := PERF_KEYS.filter(func(k): return not r.has(k))
		_check(miss.is_empty(), "every sea_perf key present %s" % str(miss))
		_check(int(r["frames"]) == 100, "frames 100 (%s)" % str(r["frames"]))
		_check(absf(float(r["fps_avg"]) - 20.0) < 0.01, "fps_avg 20")
		_check(int(r["ships"]) > 0 and int(r["ships"]) <= int(r["ships_all"]), "ships %s of %s" % [str(r["ships"]), str(r["ships_all"])])
		_check(r["quality"] == "low" or r["quality"] == "high", "quality named")
		_check(int(r["ticks"]) > 0, "the sim steps were timed (%s)" % str(r["ticks"]))
	for i in 100:
		sb._process(0.05)
	_check(_rows("sea_perf").size() == 2, "10 s: a second sea_perf (%d)" % _rows("sea_perf").size())
	var vr := _rows("sea_view")
	_check(vr.size() == 1, "10 s: one sea_view (%d)" % vr.size())
	if vr.size() == 1:
		var miss2 := VIEW_KEYS.filter(func(k): return not vr[0].has(k))
		_check(miss2.is_empty(), "every sea_view key present %s" % str(miss2))
		_check(absf(float(vr[0]["fps_avg"]) - 20.0) < 0.01 and vr[0]["size"].size() == 2, "sea_view fps_avg 20, size a pair")
	sb.sim.ai_sides[0] = 1
	var n := 0
	while sb.sim.ended == 0 and n < 9300:
		sb.sim.step()
		n += 1
	_check(sb.sim.ended != 0, "the fight ended")
	var before := got.size()
	for i in 200:
		sb._process(0.05)
	_check(got.size() == before, "no row after the end")
	sb.queue_free()
	root.remove_child(tele)
	tele.free()
	await _f(3)

	# ---- (c) no Telemetry node
	got.clear()
	var sc := await _screen()
	for i in 250:
		sc._process(0.05)
	_check(got.is_empty() and sc._perf.frames.is_empty(), "no Telemetry: nothing sampled")
	sc.queue_free()
	await _f(2)
	if real != null:
		root.add_child(real)
	print("RESULT: " + ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
