extends SceneTree
## The 3D view's missile look of a unit's shots (SoldierLayer._pr_flag_of, docs/design/art_pipeline.md "A gun's shot is a ball"), headless:
##   godot --headless --path . -s tests/missile_kind_test.gd
## One unit of each type in a custom battle; the kind (the flag's bits 1 and up) is 0 arrow, 2 bolt, 3 stone, 4 sling bullet, 5 musket ball,
## 6 a gun's round shot. Direct-fire guns (200 m/s or more) are 6, lobbed fire and the bolt engines keep their look.
const Battle := preload("res://game/battle.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")

const WANT := [["field_gun", 6], ["light_gun", 6], ["heavy_gun", 6], ["mortar", 3], ["bolt", 2], ["scorpions", 2], ["stone", 3],
	["musketeers", 5], ["slinger", 4], ["archer", 0]]
var _ok := true


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var units := []
	for i in WANT.size():
		var ty := UT.index_of(WANT[i][0])
		units.append(Scenarios.unit(i % 2, ty, UT.size_of(ty), 30 + 20 * i, 100 + 30 * (i % 2), Scenarios.FACE_UP))
	var sc := {"width_m": 300, "height_m": 300, "ai_sides": [], "orders": [], "los": 1, "time_limit": 100000, "deploy_time": 0,
		"equip": [], "terrain": {"kind": 0, "rocks": []}, "units": units}
	var b = Battle.new()
	b.custom_scenario = sc
	b.seed_value = 7
	root.add_child(b)
	await _frames(10)
	for i in WANT.size():
		var k: int = b.soldiers._pr_flag_of(i) >> 1
		var good: bool = k == int(WANT[i][1])
		if not good:
			_ok = false
		print("%s %s: missile kind %d (want %d)" % ["ok  " if good else "FAIL", WANT[i][0], k, WANT[i][1]])
		if good and (b.soldiers._pr_flag_of(i) & 1) != (i % 2):
			_ok = false
			print("FAIL side bit of ", WANT[i][0])
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)
