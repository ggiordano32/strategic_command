extends SceneTree
## The outcrops as boulder models (game/view3d.gd _rock_row, game/town3d.gd rocks_on; docs/design/art_pipeline.md "Outcrop boulders"). Windowed:
##   godot --path . --script res://tests/rocks3d_test.gd -- --quality=high      (RESULT: PASS / FAIL)
## A field battle with hand-made outcrops of the three sizes: one rk_* instance per rock_* piece of the kit and no old rock piece drawn,
## each model's larger horizontal side the old piece's (0.4 .. 2.5), its height the fitted scale times the kit's height scale, the
## switch (Town3D.force_rocks_off) restores the old pieces; Graphics Low draws the old pieces.

const Battle := preload("res://game/battle.gd")
const BoardView := preload("res://game/board_view.gd")
const CData := preload("res://campaign/cdata.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const Kit3D := preload("res://game/kit3d.gd")
const KitAtlas := preload("res://game/battlekit_atlas.gd")
const Quality := preload("res://game/quality.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const Town3D := preload("res://game/town3d.gd")
const UT := preload("res://sim/unit_types.gd")
const UiScale := preload("res://game/ui_scale.gd")

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	UiScale.load_settings()
	ConfirmOrders.force = "off"
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _count(v, prefix: String) -> int:
	var n := 0
	for km in v.kit_meshes:
		for nm in km["mmis"]:
			if str(nm).begins_with(prefix):
				n += (km["mmis"][nm] as MultiMeshInstance3D).multimesh.instance_count
	return n


func _run() -> void:
	CData.use_pack("west")
	var rk := [[60, 100, 2, 14], [100, 100, 3, 25], [140, 100, 4, 40], [180, 100, 2, 30], [220, 100, 3, 12], [260, 100, 4, 20]]
	battle = Battle.new()
	battle.custom_scenario = {"width_m": 340, "height_m": 220, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
		"terrain": {"kind": Terrain.K_FLAT, "rocks": rk},
		"units": [Scenarios.unit(0, UT.index_of("musketeers"), 40, 170, 40, Scenarios.FACE_DOWN, 10),
			Scenarios.unit(1, UT.index_of("musketeers"), 40, 170, 190, Scenarios.FACE_UP, 10)]}
	battle.seed_value = 3
	battle.dive = false
	root.add_child(battle)
	await _f(6)
	var v = battle.view3d
	_check(v != null, "the 3D view is up")
	var k = battle.terrain._land.kit
	var pieces: Array = []
	for i in k.i_piece.size():
		var nm: String = KitAtlas.NAMES[k.i_piece[i]]
		if nm.begins_with("rock_"):
			pieces.append(i)
	_check(pieces.size() == rk.size(), "the kit has one rock piece a boulder (%d of %d)" % [pieces.size(), rk.size()])
	print("quality low: ", Quality.is_low(), " rocks_on: ", Town3D.rocks_on())
	if Quality.is_low():
		_check(not Town3D.rocks_on(), "Graphics Low: rocks_on() false")
		_check(_count(v, "rock_") == pieces.size(), "Low draws the old rock pieces (%d of %d)" % [_count(v, "rock_"), pieces.size()])
		_check(_count(v, "town:rk_") == 0, "Low: no boulder model")
		print("RESULT: ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return
	_check(Town3D.rocks_on(), "the pack has rk_a, rk_b, rk_c")
	var models := _count(v, "town:rk_")
	var olds := _count(v, "rock_")
	_check(models == pieces.size(), "one rk_* instance per rock piece (%d of %d)" % [models, pieces.size()])
	_check(olds == 0, "none of the old rock pieces is drawn (%d)" % olds)
	# the footprint rule on every rock
	var bad := 0
	var worst := 0.0
	var by_kind := {}
	for km in v.kit_meshes:
		if km["kit"] != k:
			continue
		for nm in km["mmis"]:
			if not str(nm).begins_with("town:rk_"):
				continue
			var key := str(nm).substr(5)
			var mm: MultiMesh = (km["mmis"][nm] as MultiMeshInstance3D).multimesh
			var nb := Town3D.box(key)
			var buf := mm.buffer
			for j in mm.instance_count:
				var o := j * 16
				var sx := Vector2(buf[o], buf[o + 8]).length()
				by_kind[key] = int(by_kind.get(key, 0)) + 1
				# the old piece covering this much: match to the nearest rock piece's footprint
				var best := 1e9
				for i in pieces:
					var old := Kit3D.mesh(KitAtlas.NAMES[k.i_piece[i]]).get_aabb()
					var oside := maxf(old.size.x * k.i_sx[i], old.size.z * k.i_sy[i])
					var raw := oside / maxf(maxf(nb.size.x, nb.size.z), 0.01)
					var want := clampf(raw, 0.4, 2.5)
					best = minf(best, absf(want - sx))
				worst = maxf(worst, best)
				if best > 0.01 or sx < 0.399 or sx > 2.501:
					bad += 1
	_check(bad == 0, "every model's scale is the footprint rule's, 0.4 .. 2.5 (%d bad, worst gap %.4f) %s" % [bad, worst, by_kind])
	var hbad := 0
	for km in v.kit_meshes:
		if km["kit"] != k:
			continue
		for nm in km["mmis"]:
			if not str(nm).begins_with("town:rk_"):
				continue
			var key := str(nm).substr(5)
			var nb := Town3D.box(key)
			var mm: MultiMesh = (km["mmis"][nm] as MultiMeshInstance3D).multimesh
			for j in mm.instance_count:
				var hgt := mm.buffer[j * 16 + 5] * nb.end.y   # (the drawn top, m)
				print("ROCK ", key, " scale ", snappedf(Vector2(mm.buffer[j * 16], mm.buffer[j * 16 + 8]).length(), 0.001), " top ", snappedf(hgt, 0.01))
				if hgt < 0.5 or hgt > 5.0:
					hbad += 1
	_check(hbad == 0, "every boulder's top is 0.5 .. 5 m (%d outside)" % hbad)
	# the switch
	Town3D.force_rocks_off = true
	v.refresh_kit(true)
	_check(_count(v, "town:rk_") == 0, "the switch: no boulder model (%d)" % _count(v, "town:rk_"))
	_check(_count(v, "rock_") == pieces.size(), "the switch: the old rock pieces are back (%d of %d)" % [_count(v, "rock_"), pieces.size()])
	Town3D.force_rocks_off = false
	v.refresh_kit(true)
	_check(_count(v, "town:rk_") == pieces.size(), "switched on again: the models are back")
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
