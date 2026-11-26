extends SceneTree
## The figures' ghost leaves our own men alone (docs/design/art_pipeline.md "The figures' ghost"; needs a window):
##   godot --path . --resolution 1280x720 -s tests/ghost_fringe_test.gd -- --soldiers=gpu --quality=high [--zoom=4.0]
## The game's own probe (View3D.ghost_probe_measure, the webcheck's --ghost-probe) on the skirmish with the figures' tier forced in turn
## (hero, mid, far, last): the share of an own unit's patch that the ghost changed must be under 0.02, the positive control (the men's pass
## hidden) must show the ghost (over 100 pixels at a patch of 289 samples is not asked of the tiers where a man is a few pixels: 20).
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const Figures3D := preload("res://game/figures3d.gd")

var b
var _ok := true
var zoom := 4.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP: needs a window")
		quit(0)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--zoom="):
			zoom = float(a.get_slice("=", 1))
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	await _f(3)
	b = Battle.new()
	b.scenario_id = "skirmish"
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _f(30)
	var v = b.view3d
	if v.figures == null or v.figures.ghosts.is_empty():
		print("FAIL no figures with a ghost (figures=%s)" % str(v.figures != null))
		quit(1)
		return
	# (tier cap, last tier): the hero figure at this zoom, the mid, the far, the last tier
	for cfg in [["hero", -1, 0], ["mid", 1, 0], ["far", 2, 0], ["last", 2, 1]]:
		Figures3D.force_tier = int(cfg[1])
		Figures3D.force_tiny = int(cfg[2])
		await _f(6)
		var r: Dictionary = await v.ghost_probe_measure(false, zoom)
		print("tier %s: tier=%d tiny=%s units=%d worst=%.3f changed=%d control=%d men_px=%d drift=%d" % [cfg[0], v.figures.tier, str(v.figures.tiny), r["units"], r["worst"], r["changed"], r["control"], r["men_px"], r["drift"]])
		_check(int(r["units"]) >= 1, "%s: the probe saw an own unit" % cfg[0])
		_check(float(r["worst"]) < 0.02, "%s: the ghost leaves our men alone (worst share %.3f)" % [cfg[0], r["worst"]])
		_check(int(r["control"]) >= 20, "%s: positive control, the ghost draws with the men's pass hidden (%d)" % [cfg[0], r["control"]])
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false
