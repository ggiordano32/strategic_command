extends SceneTree
## (R2, Rome's navy) The sea battle's view with galleys: the orders bar shows the stroke (Dash, Cruise, Rest) and no
## shot kinds, the ships draw (oars, ram, corvus, furled sail) while the battle runs, a press sets the stroke.
##   godot --headless --script res://tests/sea_galley_view_test.gd

const SeaBattle := preload("res://game/sea_battle.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const Checks := preload("res://tests/sea_checks.gd")

var sb: Node2D
var _ok := true
var _frame := 0


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_ok = false


func _initialize() -> void:
	var scn := Checks.scenario("galleys")
	scn["ai_sides"] = [0, 1]
	sb = SeaBattle.new()
	sb.scenario = scn
	sb.seed_value = 3
	root.add_child(sb)


func _btn(nm: String) -> Button:
	return sb.find_child(nm, true, false) as Button


func _process(_d: float) -> bool:
	_frame += 1
	if _frame < 8:
		return false
	if _frame == 8:
		var gal: bool = sb.selection.size() > 0 and sb.sim.u_state[sb.selection[0]] == SeaSim.S_SAIL
		_check(gal, "a ship of the player's is selected")
		var h = sb.hud
		var sail = h.chip("sail")
		_check(sail.visible and sail.label_name == "Stroke", "the sail chip is the stroke chip")
		var words := ""
		for r in h.extra_rows["sail"]:
			words += str(r[0]) + "|"
		_check(words == "Dash|Cruise|Rest|", "the stroke's rows are dash, cruise, rest: " + words)
		_check(not h.chip("shot").visible, "no shot kinds for a galley")
		sb._on_toggle_set("sail", 0)
		sb.sim.step()
		_check(sb.sim.s_sail[sb.selection[0]] == 0, "Rest sets the stroke to 0")
		sb._on_toggle_set("sail", 2)
		sb.sim.step()
		_check(sb.sim.s_sail[sb.selection[0]] == 2, "Dash sets the stroke to 2")
		sb.speed_q = 4
		return false
	if _frame < 120:
		return false
	_check(sb.sim.tick > 5, "the battle ran with the galleys drawn (tick %d)" % sb.sim.tick)
	if sb.v3 != null:
		# (3D, the default; the 2D screen: `-- --sea-view=2d`) every galley is a node with a hull, her furled sail on the yard and her ensign.
		var meshes := true
		for s in sb.sim.n_units:
			var n: Dictionary = sb.v3.ships[s]
			meshes = meshes and (n["hull"] as MeshInstance3D).mesh.get_surface_count() > 0 and (n["rig"] as MeshInstance3D).mesh.get_surface_count() > 0 \
				and (n["flags"] as MeshInstance3D).mesh.get_surface_count() > 0
		_check(meshes, "(3D) the galleys' hulls, sails and flags are built")
	print("RESULT: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)
	return true
