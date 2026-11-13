extends SceneTree
## A contact sheet of the fortified camp's pieces (the model pass's own viewer; assets/battlekit_ob/camp3d.res):
##   godot --path . --script res://tests/camp_models_shot.gd -- --out=PNG [--keys=a,b | --theme=rome] [--yaw=DEG] [--tilt=DEG] [--cols=N]
##       [--size=WxH] [--cell=XxZ] [--zoom=M]
var out := "camp.png"
var keys: Array = []
var theme := ""
var yaw := 35.0
var tilt := 30.0
var cols := 6
var size := Vector2i(1600, 1000)
var zoom := 0.0
var cellx := 9.0
var cellz := 9.0
var _n := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := str(a).get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--keys="): keys = Array(v.split(","))
		elif a.begins_with("--theme="): theme = v
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--tilt="): tilt = float(v)
		elif a.begins_with("--cols="): cols = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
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
	env.environment.background_color = Color(0.42, 0.47, 0.27)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.45
	world.add_child(env)
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = Vector3(-50, -30, 0)
	world.add_child(lamp)
	var mesh: ArrayMesh = load("res://assets/battlekit_ob/camp3d.res")
	var tex := ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://assets/battlekit_ob/camp3d_albedo.png")))
	var models: Dictionary = mesh.get_meta("models")
	if theme != "":
		var th: Dictionary = mesh.get_meta("themes")[theme]
		keys = [th["work"], th["gate"], th["big"], th["std"], th["light"]] + Array(th["tent"]) + Array(th["fire"]) + Array(th["gear"])
	if keys.is_empty():
		keys = models.keys()
		keys.sort()
	var facs := [Color(0.75, 0.16, 0.14), Color(0.16, 0.34, 0.72), Color(0.86, 0.7, 0.16), Color(0.2, 0.5, 0.25)]
	var i := 0
	for k in keys:
		if not models.has(k):
			print("no model: ", k)
			continue
		var am := ArrayMesh.new()
		var s := int(models[k][0])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(s))
		var mat := ShaderMaterial.new()
		mat.shader = load("res://game/camp3d.gdshader")
		mat.set_shader_parameter("albedo_tex", tex)
		var f: Color = facs[(i if theme == "" else 0) % facs.size()]
		mat.set_shader_parameter("faction", Vector3(f.r, f.g, f.b))
		var mi := MeshInstance3D.new()
		mi.mesh = am
		mi.material_override = mat
		mi.position = Vector3((i % cols) * cellx, 0, (i / cols) * cellz)
		world.add_child(mi)
		i += 1
	var rows := int(ceil(float(i) / cols))
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var ctr := Vector3((mini(i, cols) - 1) * cellx * 0.5, 1.2, (rows - 1) * cellz * 0.5)
	cam.size = zoom if zoom > 0.0 else maxf(mini(i, cols) * cellx * float(size.y) / float(size.x), rows * cellz * 0.75) * 1.08
	var dirv := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(tilt)), sin(deg_to_rad(tilt)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(tilt)))
	cam.far = 2000.0
	world.add_child(cam)
	cam.look_at_from_position(ctr + dirv * 300.0, ctr, Vector3.UP)
	cam.current = true


func _process(_d: float) -> bool:
	_n += 1
	if _n == 6:
		root.get_texture().get_image().save_png(out)
		print("saved ", out)
		return true
	return false
