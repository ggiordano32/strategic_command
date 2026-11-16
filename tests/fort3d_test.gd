extends SceneTree
## The West's forts in the 3D battle view (game/fort3d.gd, game/battlekit.gd "the West's forts", game/battlekit3d.gdshaderinc ob_fort_col;
## docs/design/art_pipeline.md "The West's forts: the Spanish look (as built, 2026-11-15)"). A window (the 3D view needs one):
##   godot --path . --script res://tests/fort3d_test.gd [-- --no-fort-look]
## 1. a West trace fort (the scenario west_fort_storm) draws 1 to 8 garitas, exactly one gate frontispiece and one flag, its marks stand
##    on its wall's outer face (garitas) and in its opening (the gate), the flag on its platform side of the garita-less side;
## 2. a Rome city draws none and takes no restyle (no marks, the old rows);
## 3. Town3D.force_off (then Town3D.reset) removes the three models but keeps the restyled rows (the same row count);
## 4. the switch (Fort3D.force_look_off, as `--no-fort-look` / `?fortlook=0`) brings the old rows back for a West fort, no model;
## 5. the rows' triangles before / after, printed. With `-- --no-fort-look` on the command line the whole run expects the old look.
## Prints RESULT: PASS / FAIL; exits 0 / 1.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CData := preload("res://campaign/cdata.gd")
const Fort3D := preload("res://game/fort3d.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const Town3D := preload("res://game/town3d.gd")
const UT := preload("res://sim/unit_types.gd")
const UiScale := preload("res://game/ui_scale.gd")

var ok := true
var battle: Battle
var cli_off := "--no-fort-look" in OS.get_cmdline_user_args()


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	UiScale.load_settings()
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _open_west() -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	CData.use_pack("west")
	battle = Battle.new()
	battle.scenario_id = "west_fort_storm"
	battle.seed_value = 7
	root.add_child(battle)
	await _f(6)


func _open_rome() -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	CData.use_pack("rome")
	var att: Array = Scenarios.SIEGE_ARMY.duplicate(true)
	var dfn: Array = []
	for k in 4:
		dfn.append([Scenarios.SIEGE_GARRISON[k % Scenarios.SIEGE_GARRISON.size()], 60])
	var terr := {"kind": Terrain.K_FLAT, "seed": 24, "forest": MapGen.PALETTE_FOREST[MapGen.PAL_DRY], "ground": MapGen.PAL_DRY}
	var city := {"seed": 3, "level": 2, "walls": 2, "bld": [1, 2, 4]}
	var r := Scenarios.settlement(city, terr, att, dfn, 1, [1], {})
	battle = Battle.new()
	battle.custom_scenario = r["scenario"]
	battle.seed_value = 1
	root.add_child(battle)
	await _f(6)


func _kit():
	return battle.city.kit


func _rows() -> int:
	return int(_kit()._ob_nwall)


func _counts() -> Array:
	var f = battle.view3d.fort
	if f == null:
		return [0, 0, 0]
	return [int(f.counts["fort_garita"]), int(f.counts["fort_gate"]), int(f.counts["fort_flag"])]


func _run() -> void:
	var size := Vector2i(1280, 720)
	DisplayServer.window_set_size(size)
	root.size = size
	await _f(4)
	_check(Town3D.ok(), "the town models load")
	await _open_west()
	var kit = _kit()
	var c := _counts()
	print("west fort: garitas %d, gate %d, flag %d, wall rows %d (%d triangles), look %s" % [c[0], c[1], c[2], _rows(), _rows() * 2, str(kit._fort)])
	var rows_new := _rows()
	if cli_off:
		_check(not kit._fort, "--no-fort-look: the rows are the old ones")
		_check(battle.view3d.fort == null, "--no-fort-look: no fort model")
		print("RESULT: %s" % ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1)
		return
	_check(kit._fort, "a West fort's rows take the look")
	_check(c[0] >= 1 and c[0] <= 8, "1 to 8 garitas (%d)" % c[0])
	_check(c[1] == 1, "exactly one gate frontispiece (%d)" % c[1])
	_check(c[2] == 1, "exactly one flag (%d)" % c[2])
	var marks: Dictionary = kit.fort_marks()
	var gt: Array = marks["gate"]
	var gates: Array = kit.lay["gates"]
	var near := 1e9
	for g in gates:
		near = minf(near, Vector2(float(g["x"]), float(g["y"])).distance_to(Vector2(float(gt[0]), float(gt[1]))))
	_check(near <= float(kit._rings[0][1]) * 0.5 + 0.01, "the frontispiece stands on the wall's outer face at a gate (%.2f m from its centre)" % near)
	var far_ok := true
	for g in marks["garitas"]:
		for gd in gates:
			if Vector2(float(g[0]), float(g[1])).distance_to(Vector2(float(gd["x"]), float(gd["y"]))) < 6.0:
				far_ok = false
	_check(far_ok, "no garita within 6 m of a gate")
	var mm: MultiMesh = (battle.view3d.fort.mmis["fort_gate"] as MultiMeshInstance3D).multimesh
	var sy := mm.get_instance_transform(0).basis.y.length()
	_check(absf(sy - float(marks["hm"]) / 6.0) < 0.01, "the frontispiece is scaled by walk / 6 in y (%.3f)" % sy)
	# 3. the models off, the rows kept
	Town3D.force_off = true
	Town3D.reset()
	await _open_west()
	c = _counts()
	_check(battle.view3d.fort == null and c[0] + c[1] + c[2] == 0, "Town3D.force_off removes the three models")
	_check(_kit()._fort and _rows() == rows_new, "... and keeps the restyled rows (%d rows)" % _rows())
	Town3D.force_off = false
	Town3D.reset()
	# 4. the switch
	Fort3D.force_look_off = true
	await _open_west()
	var rows_old := _rows()
	_check(not _kit()._fort and battle.view3d.fort == null, "the switch brings the old rows back and draws no model")
	_check(rows_old != rows_new, "... a different row set (%d old, %d new)" % [rows_old, rows_new])
	print("TRIANGLES wall rows of the West fort: old %d, new %d (x%.2f)" % [rows_old * 2, rows_new * 2, float(rows_new) / maxf(rows_old, 1.0)])
	Fort3D.force_look_off = false
	# 2. Rome
	await _open_rome()
	_check(battle.view3d.fort == null and (_kit().fort_marks() as Dictionary).is_empty(), "a Rome city draws no fort model")
	_check(not _kit()._fort, "a Rome city's walls keep the old rows (%d rows)" % _rows())
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
