extends SceneTree
## Broken wooden works leave no model standing in the 3D battle view (game/battlekit.gd `fallen`, game/stake_heap3d.gd,
## game/fort3d.gd; the owner, 2026-11-22: "I was able to shoot the wooden fences but when they broke, the model seemed to stay").
## Runs headless or windowed: godot --path . --script res://tests/broken_works_test.gd   (RESULT: PASS / FAIL)
##  - a West town's stake palisade: two neighbouring stretches struck through the sim's own damage path (`_works_strike`) until the
##    sim says they are down; the stakes' instances of exactly those records are hidden (`fallen`), the others stand, the stakes drawn
##    in the 3D view are fewer by the same count, and a heap of stumps and stakes stands in the gap, no higher than the sim's rubble
##  - the same for a stretch struck through `_destr_hit` (the artillery's road), at quality Low
##  - a West fort's main gate struck until it breaks: its model (fort3d `fort_gate`) is no longer drawn

const Battle := preload("res://game/battle.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const KitAtlas := preload("res://game/battlekit_atlas.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Quality := preload("res://game/quality.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Terrain := preload("res://sim/terrain.gd")
const UT := preload("res://sim/unit_types.gd")
const M := 1024

var ok := true
var battle: Battle


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		ok = false


func _initialize() -> void:
	ConfirmOrders.force = "off"
	BoardView.force = "3d"
	_run.call_deferred()


func _f(n: int) -> void:
	for i in n:
		await process_frame


func _open(sc: Dictionary) -> void:
	if battle != null:
		battle.queue_free()
		await _f(2)
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	sc["units"] = [Scenarios.unit(0, UT.index_of("light_gun"), 4, 20, 20, 0), Scenarios.unit(1, UT.index_of("buccaneers"), 10, 30, 30, 0)]
	battle = Battle.new()
	battle.custom_scenario = sc
	battle.seed_value = 7
	battle.dive = false
	root.add_child(battle)
	await _f(6)
	battle._set_paused(true)


## The stakes drawn in the 3D view now: instances in every MultiMesh of a stakes model.
func _drawn_stakes() -> int:
	var n := 0
	for km in battle.view3d.kit_meshes:
		for key in km["mmis"]:
			if str(key).find("stakes") >= 0:
				n += (km["mmis"][key] as MultiMeshInstance3D).multimesh.instance_count
	return n


func _stake_recs() -> Array:
	var out: Array = []
	var blds: Array = battle.sim.map_info["city"]["buildings"]
	for b in blds.size():
		if int(blds[b][4]) == MapGen.B_STAKES:
			out.append(b)
	return out


## Strikes the record's middle until the sim brings it down (`by`: the attacker's unit 0, not the defenders' own).
func _break(b: int, art: bool) -> bool:
	var s = battle.sim
	var a: Array = s.map_info["city"]["buildings"][b]
	var x: int = (int(a[0]) + int(a[2])) * M / 2
	var y: int = (int(a[1]) + int(a[3])) * M / 2
	var g := 0
	while s.ob_state[b] == 0 and g < 600:
		if art:
			s._destr_hit(x, y, 400, 0, 100)
		else:
			s._works_strike(x, y, 400, 0, 100)
		g += 1
	return s.ob_state[b] != 0


func _stakes_case(low: bool) -> void:
	Quality.session_low = low
	var tag := " (Low)" if low else ""
	if low:
		_check(Quality.is_low(), "quality is Low")
	else:
		print("quality here: ", "Low" if Quality.is_low() else "High", " (headless Godot may pick Low; the cases do not depend on it)")
	await _open(Scenarios.west_town(12, 1, 2, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN))
	var k = battle.city.kit
	var recs := _stake_recs()
	_check(recs.size() >= 6, "a walls-2 West town has a stake palisade%s: %d records" % [tag, recs.size()])
	if recs.size() < 6:
		return
	var n_inst := 0
	for i in k.i_piece.size():
		if k.i_stk[i] >= 0:
			n_inst += 1
	_check(n_inst >= recs.size(), "every record has stakes drawn for it (%d pieces, %d records)%s" % [n_inst, recs.size(), tag])
	var before := _drawn_stakes()
	_check(before > 0, "the 3D view draws the stakes%s: %d" % [tag, before])
	var b0: int = recs[recs.size() / 2]
	var b1: int = recs[recs.size() / 2 + 1]
	_check(_break(b0, false), "the sim brings down a stretch through _works_strike%s" % tag)
	_check(_break(b1, true), "... and a neighbour through _destr_hit%s" % tag)
	battle._view_tick()
	await _f(3)
	battle.view3d.refresh_kit()
	var gone := 0
	var bad := 0
	for i in k.i_piece.size():
		var sk: int = k.i_stk[i]
		if sk < 0:
			continue
		if sk == b0 or sk == b1:
			gone += 1 if k.fallen(i) else 0
			bad += 0 if k.fallen(i) else 1
		else:
			bad += 1 if k.fallen(i) else 0
	_check(gone >= 2 and bad == 0, "the fallen records' stakes (and only those) are hidden%s: %d hidden, %d wrong" % [tag, gone, bad])
	var after := _drawn_stakes()
	_check(after == before - gone, "the stakes drawn fall by what was hidden%s: %d -> %d (hidden %d)" % [tag, before, after, gone])
	var hp = battle.view3d.heaps
	_check(hp != null and hp.count == 2 and hp.mesh != null, "a heap of stumps and stakes stands for each fallen stretch%s" % tag)
	if hp != null and hp.mesh != null:
		var top := float(BattleSim.RUBBLE_H) / 1024.0
		var box: AABB = hp.mesh.get_aabb()
		var gy := 0.0
		for q in 4:
			gy = maxf(gy, BoardView.ground_m(Vector2(box.position.x + box.size.x * 0.5, box.position.z + box.size.z * 0.5) * battle.view3d.ppm))
		_check(box.size.y > 0.4 and box.position.y + box.size.y - gy < top + 0.6, "the heap is a low heap, about the sim's rubble height%s: %.2f m (rubble %.2f)" % [tag, box.size.y, top])
	Quality.session_low = false


func _gate_case() -> void:
	await _open(Scenarios.west_town(21, 1, 1, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN))
	var s = battle.sim
	var fort = battle.view3d.fort
	_check(fort != null and s.n_gates > 0, "a West fort has its models and a gate")
	if fort == null or s.n_gates == 0:
		return
	var g := int(battle.city.kit.fort_marks().get("gate_g", -1))
	_check(g >= 0, "the fort's main gate is the sim's gate %d" % g)
	if s.g_state[g] != BattleSim.GATE_CLOSED:
		s.g_state[g] = BattleSim.GATE_CLOSED
		s._gate_cells(g)
		battle._view_tick()
		battle.view3d.refresh_kit()
	_check(int(fort.counts["fort_gate"]) == 1, "a shut gate shows its model")
	var guard := 0
	while s.g_state[g] == BattleSim.GATE_CLOSED and guard < 600:
		s._works_strike(s.g_x[g], s.g_y[g], 400, 1 if s.city_def == 0 else 0, 100)
		guard += 1
	_check(s.g_state[g] == BattleSim.GATE_BROKEN, "the sim breaks the gate")
	battle._view_tick()
	await _f(3)
	battle.view3d.refresh_kit()
	_check(int(fort.counts["fort_gate"]) == 0, "a broken gate's model is gone: %d drawn" % int(fort.counts["fort_gate"]))


func _run() -> void:
	await _f(4)
	await _stakes_case(false)
	await _stakes_case(true)
	await _gate_case()
	print("RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
