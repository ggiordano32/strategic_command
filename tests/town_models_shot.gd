extends SceneTree
## A contact sheet of the towns' models (the model pass's own viewer; assets/battlekit_ob/town3d.res, tools/battlekit/export_town.py):
##   godot --path . --script res://tests/town_models_shot.gd -- --out=PNG [--keys=a,b] [--cul=4,6,7] [--yaw=DEG] [--tilt=DEG] [--cols=N]
##       [--size=WxH] [--cell=XxZ] [--zoom=M] [--men]
## Each model stands once per culture palette given (the kit's STONE_TINT / PAL_* rows), a 1.75 m man beside it with --men.
const BattleKit := preload("res://game/battlekit.gd")
var out := "town.png"
var keys: Array = []
var culs: Array = [4]
var yaw := 35.0
var tilt := 32.0
var cols := 4
var size := Vector2i(1800, 1000)
var zoom := 0.0
var cellx := 14.0
var cellz := 14.0
var men := false
var _n := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := str(a).get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--keys="): keys = Array(v.split(","))
		elif a.begins_with("--cul="):
			culs = []
			for c in v.split(","):
				culs.append(int(c))
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--tilt="): tilt = float(v)
		elif a.begins_with("--cols="): cols = int(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a == "--men": men = true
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
	env.environment.background_color = Color(0.62, 0.55, 0.38)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.0
	world.add_child(env)
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = Vector3(-50, -30, 0)
	lamp.shadow_enabled = true
	lamp.light_energy = 4.2   # (the kit's shader takes 0.74 / PI of the lamp: lit faces at their painted value)
	world.add_child(lamp)
	var gm := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(600, 600)
	gm.mesh = pl
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.62, 0.55, 0.38)
	gm.material_override = gmat
	world.add_child(gm)
	var mesh: ArrayMesh = load("res://assets/battlekit_ob/town3d.res")
	var tex := ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://assets/battlekit_ob/town3d_albedo.png")))
	tex.get_image().generate_mipmaps()
	var models: Dictionary = mesh.get_meta("models")
	if keys.is_empty():
		keys = models.keys()
		keys.sort()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://game/town3d.gdshader")
	mat.set_shader_parameter("kit_tex", tex)
	mat.set_shader_parameter("stone_tint", PackedVector3Array(BattleKit.STONE_TINT))
	mat.set_shader_parameter("pal_r", PackedVector3Array(BattleKit.PAL_R))
	mat.set_shader_parameter("pal_g", PackedVector3Array(BattleKit.PAL_G))
	mat.set_shader_parameter("pal_b", PackedVector3Array(BattleKit.PAL_B))
	var pmat := ShaderMaterial.new()   # (the plants: the same with the atlas's cut-out, game/plant3d.gdshader)
	pmat.shader = load("res://game/plant3d.gdshader")
	for prm in ["kit_tex", "stone_tint", "pal_r", "pal_g", "pal_b"]:
		pmat.set_shader_parameter(prm, mat.get_shader_parameter(prm))
	var ld := -lamp.global_transform.basis.z
	mat.set_shader_parameter("key_dir", -ld)
	pmat.set_shader_parameter("key_dir", -ld)
	var i := 0
	for k in keys:
		if not models.has(k):
			print("no model: ", k)
			continue
		var am := ArrayMesh.new()
		var part := int(models[k][3]) if (models[k] as Array).size() > 3 else 0
		var from: ArrayMesh = mesh if part == 0 else (mesh.get_meta("more") as Array)[part - 1]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, from.surface_get_arrays(int(models[k][0])))
		for c in culs:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = am
			mm.instance_count = 1
			mm.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3((i % cols) * cellx, 0, (i / cols) * cellz)))
			mm.set_instance_custom_data(0, Color(float(c), 0, 0, 0))
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = pmat if str(k).begins_with("pl_") else mat
			world.add_child(mi)
			if men:
				var man := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.45, 1.75, 0.3)
				man.mesh = bm
				var m2 := StandardMaterial3D.new()
				m2.albedo_color = Color(0.7, 0.15, 0.15)
				man.material_override = m2
				man.position = Vector3((i % cols) * cellx + 2.0, 0.875, (i / cols) * cellz - float(models[k][2][5]) - 1.2)
				world.add_child(man)
			i += 1
	var rows := int(ceil(float(i) / cols))
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var ctr := Vector3((mini(i, cols) - 1) * cellx * 0.5, 2.5, (rows - 1) * cellz * 0.5)
	cam.size = zoom if zoom > 0.0 else maxf(mini(i, cols) * cellx * float(size.y) / float(size.x), rows * cellz * 0.8) * 1.1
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
