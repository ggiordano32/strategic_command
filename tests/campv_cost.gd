extends SceneTree
## Triangles and draw calls of a fortified camp, the old layout (field off, no gate leaves, steps or worn ground) against the new one:
##   godot --headless --script res://tests/campv_cost.gd
const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CS := preload("res://game/custom/custom_setup.gd")
const CData := preload("res://campaign/cdata.gd")
const Camp3D := preload("res://game/camp3d.gd")
const UiScale := preload("res://game/ui_scale.gd")
var battle
func _initialize() -> void:
	UiScale.load_settings()
	BoardView.force = "3d"
	_run.call_deferred()
func _f(n: int) -> void:
	for i in n:
		await process_frame
func _tris(c, skip_work: bool, parts: bool) -> Array:
	var n := 0
	var dr := 0
	for k in c.mmis:
		if skip_work and k.begins_with("work_"):
			continue
		var mm: MultiMesh = (c.mmis[k] as MultiMeshInstance3D).multimesh
		var cnt: int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		if cnt > 0:
			dr += 1
		n += int((Camp3D._info[k] as Array)[1]) * cnt
	if c.ditch != null:
		n += c.ditch.tris
		dr += 1
	if parts and c.worn != null:
		n += c.worn.tris
		dr += 1
	return [n, dr]
## The breastwork's triangles (2026-11-20): the work and burnt pieces' triangles times their visible instances, and the instances.
func _bw(c) -> Array:
	var n := 0
	var inst := 0
	for k in c.mmis:
		if k.begins_with("work_"):
			var mm: MultiMesh = (c.mmis[k] as MultiMeshInstance3D).multimesh
			var cnt: int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			n += int((Camp3D._info[k] as Array)[1]) * cnt
			inst += cnt
	return [n, inst]


func _run() -> void:
	for th in [["rome", "rome"], ["west", "euro"], ["west", "pirate"], ["west", "native"], ["rome", "tribal"], ["rome", "punic"]]:
		CData.use_pack(th[0])
		var st := CS.default_setup(9)
		st["map"]["fortified"] = 1
		var bd := CS.build(st)
		battle = Battle.new()
		battle.custom_scenario = bd["scenario"]
		battle.seed_value = int(bd["seed"])
		battle.dive = false
		root.add_child(battle)
		await _f(5)
		var v = battle.view3d
		for lv in [0, 1]:
			var o := Camp3D.new()
			v.add_child(o)
			o.field = false
			o.view = v
			o.low = lv == 1
			o._collect()
			o._pick_theme(th[1])
			o._geometry()
			o._rng.seed = (int(o.sim.seed_value) * 2654435761 + 0x5CA3F) & 0x7FFFFFFF
			o._layout()
			o._build()
			o._build_ditch()
			var tb := _tris(o, false, false)
			var tbw := _tris(o, true, false)
			var ng: int = o.gaps.size()
			var nb: int = o.items.size()
			o.queue_free()
			var c := Camp3D.new()
			v.add_child(c)
			c.setup(v, th[1], lv)
			var ta := _tris(c, false, true)
			var taw := _tris(c, true, true)
			var bw := _bw(c)
			print("BREASTWORK %s %s: %d triangles in %d modules (%s, %d each), the camp %d" % [th[1], "Low" if lv == 1 else "High", bw[0], bw[1], c.work_piece(), int((Camp3D._info[c.work_piece()] as Array)[1]), ta[0]])
			print("COST %s %s before: %d tris (%d without works), %d draws (+%d gate panels), %d pieces | after: %d tris (%d without works), %d draws, %d pieces" % [th[1], "Low" if lv == 1 else "High", tb[0] + 12 * ng, tbw[0] + 12 * ng, tb[1], ng, nb, ta[0], taw[0], ta[1], c.items.size()])
			c.queue_free()
		battle.queue_free()
		await _f(2)
	quit()
