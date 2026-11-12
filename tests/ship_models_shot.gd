extends SceneTree
## A contact sheet of the sea battle's ship models with their rig (the model pass's own viewer):
##   godot --path . --script res://tests/ship_models_shot.gd -- --out=PNG [--keys=a,b] [--yaw=DEG] [--tilt=DEG] [--cols=N] [--size=WxH] [--zoom=M]
const SS := preload("res://game/sea_ship3d.gd")
const ST := preload("res://sim/sea_types.gd")

var out := "ships.png"
var keys: Array = []
var yaw := 35.0
var tilt := 30.0
var cols := 4
var size := Vector2i(1600, 1000)
var zoom := 0.0
var _n := 0
var norig := false
var cellx := 175.0
var cellz := 110.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := str(a).get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--keys="): keys = Array(v.split(","))
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--tilt="): tilt = float(v)
		elif a.begins_with("--cols="): cols = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a == "--norig": norig = true
		elif a.begins_with("--cell="):
			cellx = float(v.get_slice("x", 0))
			cellz = float(v.get_slice("x", 1))
		elif a.begins_with("--size="): size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	root.size = size
	DisplayServer.window_set_size(size)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.13, 0.33, 0.52)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.45
	world.add_child(env)
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = Vector3(-50, -30, 0)
	world.add_child(lamp)
	SS.models_ok()
	if keys.is_empty():
		for r in ST.ROWS:
			keys.append(str(r["key"]))
	var facs := [Color(0.75, 0.16, 0.14), Color(0.16, 0.34, 0.72), Color(0.86, 0.7, 0.16), Color(0.2, 0.5, 0.25)]
	var i := 0
	for k in keys:
		var ty := -1
		for q in ST.ROWS.size():
			if str(ST.ROWS[q]["key"]) == k:
				ty = q
		if ty < 0 or not SS.has_model(k):
			print("no model: ", k)
			continue
		var n := Node3D.new()
		n.position = Vector3((i % cols) * cellx, 0, (i / cols) * cellz)
		world.add_child(n)
		var mi := MeshInstance3D.new()
		mi.mesh = SS.model(k)
		mi.material_override = SS.model_material(facs[i % facs.size()], false)
		n.add_child(mi)
		var b := SS.Buf.new()
		if not norig:
			SS.rig(b, ty, SS.MODEL_VIS, 1.0, false, 0.0, 0.7, Vector2(1, 0), 3, 1.0, 0.25)
		if not norig:
			SS.flags(b, ty, SS.MODEL_VIS, Vector2(-1, 0.2).normalized(), facs[i % facs.size()], facs[i % facs.size()], 0.0, 3, true)
		var rm := MeshInstance3D.new()
		rm.mesh = b.mesh()
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		rm.material_override = mat
		n.add_child(rm)
		i += 1
	var rows := int(ceil(float(i) / cols))
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var ctr := Vector3((mini(i, cols) - 1) * cellx * 0.5, 8, (rows - 1) * cellz * 0.5)
	cam.size = zoom if zoom > 0.0 else maxf(mini(i, cols) * cellx * float(size.y) / float(size.x), rows * cellz * 0.75) * 1.02
	var dirv := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(tilt)), sin(deg_to_rad(tilt)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(tilt)))
	cam.far = 2000.0
	world.add_child(cam)
	cam.look_at_from_position(ctr + dirv * 600.0, ctr, Vector3.UP)
	cam.current = true


func _process(_d: float) -> bool:
	_n += 1
	if _n == 6:
		root.get_texture().get_image().save_png(out)
		print("saved ", out)
		return true
	return false
