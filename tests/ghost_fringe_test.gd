extends SceneTree
## The figures' ghost leaves our own men alone (docs/design/art_pipeline.md "The figures' ghost"; needs a window):
##   godot --path . --resolution 1280x720 -s tests/ghost_fringe_test.gd -- --soldiers=gpu --quality=high [--zoom=4.0]
## The game's own probe (View3D.ghost_probe_measure, the webcheck's --ghost-probe) on the skirmish with the figures' tier forced in turn
## (hero, mid, far, last): the share of an own unit's patch that the ghost changed must be under 0.02, the positive control (the men's pass
## hidden) must show the ghost (over 100 pixels at a patch of 289 samples is not asked of the tiers where a man is a few pixels: 20).
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const Figures3D := preload("res://game/figures3d.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const UT := preload("res://sim/unit_types.gd")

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
	await _flat_field()
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)


## A field without terrain (kind flat, sim.ter_on 0) at High with the texture path asked for builds the fine field (flat, all heights 0), so the
## viewer's ghost pass exists as on any field; with the compatible path forced (View3D._use_compatible) the pass is dropped.
## (Node check only: the picture check above needs the skirmish's cover.)
func _flat_field() -> void:
	b.queue_free()
	await _f(3)
	var ty := UT.index_of("musketeers")
	var units: Array = [Scenarios.unit(0, ty, 12, 24, 24, Scenarios.FACE_DOWN, 6), Scenarios.unit(1, ty, 12, 24, 40, Scenarios.FACE_UP, 6)]
	b = Battle.new()
	b.custom_scenario = {"width_m": 80, "height_m": 60, "ai_sides": [], "units": units, "orders": [], "terrain": {"kind": Terrain.K_FLAT, "relief_m": 1}}
	b.seed_value = 7
	b.dive = false
	root.add_child(b)
	await _f(40)
	var v = b.view3d
	_check(b.sim.ter_on == 0 and BoardView.fine, "flat field: ter_on %d, the fine field built (fine %s)" % [b.sim.ter_on, str(BoardView.fine)])
	_check(v.ghost_mmi != null and v.ghost_mat.shader in [v.GHOST_SHADER, v.GHOST_SHADER_ANIM], "flat field: the view has a ghost pass on the texture path")
	v._use_compatible()
	await _f(3)
	_check(v.ghost_mmi == null and not BoardView.fine, "flat field, compatible path forced: no ghost pass (fine %s)" % str(BoardView.fine))


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false
