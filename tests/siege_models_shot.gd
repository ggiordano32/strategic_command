extends SceneTree
## The siege equipment's models assembled as the view assembles them (the model pass's own viewer; assets/battlekit_ob/camp3d.res,
## tools/battlekit/export_camp.py "siege equipment"): a mantlet line, the ladders lying, carried and planted on a wall, the
## scaling poles, the ram, a siege tower rolling (bridge up) and planted (bridge down), the wagon and its team, the wrecks.
##   godot --path . --script res://tests/siege_models_shot.gd -- --out=PNG [--yaw=DEG] [--tilt=DEG] [--size=WxH] [--zoom=M] [--at=X,Z] [--walk=M]
var out := "siege.png"
var yaw := 35.0
var tilt := 30.0
var size := Vector2i(1800, 1000)
var zoom := 46.0
var at := Vector2(8.0, 6.0)
var walk := 7.0
var _n := 0
var _mesh: ArrayMesh
var _models: Dictionary
var _mat := {}
var _world: Node3D
const TOWER_H := 3.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := str(a).get_slice("=", 1)
		if a.begins_with("--out="): out = v
		elif a.begins_with("--yaw="): yaw = float(v)
		elif a.begins_with("--tilt="): tilt = float(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--walk="): walk = float(v)
		elif a.begins_with("--at="): at = Vector2(float(v.get_slice(",", 0)), float(v.get_slice(",", 1)))
		elif a.begins_with("--size="): size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	root.size = size
	DisplayServer.window_set_size(size)
	_world = Node3D.new()
	root.add_child(_world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.42, 0.47, 0.27)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 1, 1)
	env.environment.ambient_light_energy = 0.45
	_world.add_child(env)
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = Vector3(-50, -30, 0)
	lamp.shadow_enabled = true
	_world.add_child(lamp)
	var gm := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(400, 400)
	gm.mesh = pl
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.40, 0.45, 0.26)
	gm.material_override = gmat
	_world.add_child(gm)
	_mesh = load("res://assets/battlekit_ob/camp3d.res")
	_models = _mesh.get_meta("models")
	var tex := ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://assets/battlekit_ob/camp3d_albedo.png")))
	for side in 2:
		var mat := ShaderMaterial.new()
		mat.shader = load("res://game/camp3d.gdshader")
		mat.set_shader_parameter("albedo_tex", tex)
		var f: Color = [Color(0.75, 0.16, 0.14), Color(0.16, 0.34, 0.72)][side]
		mat.set_shader_parameter("faction", Vector3(f.r, f.g, f.b))
		_mat[side] = mat
	# --- a wall to plant things on: its face at x = 14, the walk `walk` m up
	_box(Vector3(16.0, walk / 2.0, 6.0), Vector3(4.0, walk, 44.0), Color(0.6, 0.58, 0.54))
	_box(Vector3(14.3, walk + 0.5, 6.0), Vector3(0.6, 1.0, 44.0), Color(0.55, 0.53, 0.5))
	# --- a mantlet line 9 m long (the sim's panel line), and one stove in
	mantlet(Vector3(-8, 0, -10), 0.0, 9.0, 0, false)
	mantlet(Vector3(-8, 0, 2), 0.0, 6.0, 1, true)
	# --- ladders: lying, on the shoulders, planted
	put("siege_ladders", Transform3D(Basis.IDENTITY, Vector3(-2, 0, -12)))
	put("siege_ladders", Transform3D(Basis.IDENTITY, Vector3(-2, 1.45, -8)))
	for k in 4:
		_man(Vector3(-4.0 + 1.4 * k, 0, -8.55))
		_man(Vector3(-4.0 + 1.4 * k, 0, -7.45))
	for k in 5:
		planted("siege_ladder", Vector3(12.8, 0, -12.0 + 2.0 * k), Vector3(1, 0, 0), walk + 0.9)
	put("siege_ladders_wreck", Transform3D(Basis.IDENTITY, Vector3(-2, 0, -4)))
	# --- scaling poles
	put("siege_poles", Transform3D(Basis.IDENTITY, Vector3(-2, 0, 0)))
	for k in 2:
		planted("siege_pole", Vector3(12.8, 0, 0.0 + 2.0 * k), Vector3(1, 0, 0), walk + 1.6)
	put("siege_poles_wreck", Transform3D(Basis.IDENTITY, Vector3(-2, 0, 3)))
	# --- the ram, and its wreck
	put("siege_ram", Transform3D(Basis.IDENTITY, Vector3(-1, 0, 8)))
	for k in 4:
		_man(Vector3(-3.0 + 1.5 * k, 0, 8.6))
	put("siege_ram_wreck", Transform3D(Basis.IDENTITY, Vector3(-1, 0, 13)))
	# --- the tower: rolling with its bridge up, planted with it down on the walk, wrecked
	tower(Vector3(-10, 0, 14), 0, false)
	tower(Vector3(14.0 - 3.5 - TOWER_H, 0, 20), 1, true)
	put("siege_tower_wreck", Transform3D(Basis.IDENTITY, Vector3(-20, 0, 14)))
	for k in 3:
		_man(Vector3(-14.2, 0, 12.5 + 1.2 * k))
	# --- the wagon and its team
	put("siege_wagon", Transform3D(Basis.IDENTITY, Vector3(-12, 0, -2)))
	for hh in 2:
		put("siege_horse", Transform3D(Basis.IDENTITY, Vector3(-12 + 3.9, 0, -2 + (hh - 0.5) * 1.05)))
	_man(Vector3(-13, 0, -0.3))
	put("siege_wagon_wreck", Transform3D(Basis.IDENTITY, Vector3(-19, 0, -2)))
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = zoom
	var ctr := Vector3(at.x - 10.0, 2.0, at.y - 2.0)
	var dirv := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(tilt)), sin(deg_to_rad(tilt)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(tilt)))
	cam.far = 2000.0
	_world.add_child(cam)
	cam.look_at_from_position(ctr + dirv * 300.0, ctr, Vector3.UP)
	cam.current = true


func put(key: String, xf: Transform3D, side: int = 0) -> void:
	if not _models.has(key):
		print("no model: ", key)
		return
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _mesh.surface_get_arrays(int(_models[key][0])))
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = _mat[side]
	mi.transform = xf
	_world.add_child(mi)


## A mantlet's panel line `length` m long, its middle at `p`, facing the angle `face` (0: +x): lengths of 2 m set end to end along
## the line, stretched to fit, about one in three the dressed one.
func mantlet(p: Vector3, face: float, length: float, seed_q: int, wrecked: bool) -> void:
	var n := maxi(1, int(round(length / 2.0)))
	var sc := length / (2.0 * n)
	var b := Basis(Vector3.UP, -face)
	for k in n:
		var key := "siege_mantlet_wreck" if wrecked else ("siege_mantlet_b" if (seed_q * 7 + k * 5) % 3 == 1 else "siege_mantlet")
		var z := (-length / 2.0) + (k + 0.5) * 2.0 * sc
		put(key, Transform3D(b * Basis.from_scale(Vector3(1, 1, sc)), p + b * Vector3(0, 0, z)))


## A ladder or pole planted: its foot at `foot`, leaning 1.2 m toward the wall (`inw`, a unit vector on the ground), its top `top_h`
## up. The model lies along x with its top at +x and its -y face toward the wall; the nearer of the two lengths, stretched to fit.
func planted(base: String, foot: Vector3, inw: Vector3, top_h: float) -> void:
	var top := foot + inw * 1.2 + Vector3(0, top_h, 0)
	var ln := (top - foot).length()
	var l0 := 6.0 if base == "siege_ladder" else 7.2
	var l1 := 9.0 if base == "siege_ladder" else 10.0
	var key := base
	var l := l0
	if absf(ln - l1) < absf(ln - l0):
		key = base + "_long"
		l = l1
	var x := (top - foot).normalized()
	var z := Vector3.UP.cross(x).normalized()   # along the wall
	var y := z.cross(x).normalized()
	if y.dot(inw) > 0.0:   # (the -y face goes to the wall)
		y = -y
		z = -z
	var b := Basis(x * (ln / l), y, z)
	put(key, Transform3D(b, (foot + top) * 0.5))


## The siege tower at `p` facing +x: the base, storeys to the walk's height, the top, the drawbridge up (rolling) or down (planted).
func tower(p: Vector3, side: int, is_planted: bool) -> void:
	put("siege_tower_base", Transform3D(Basis.IDENTITY, p), side)
	var n := maxi(1, int(round((walk - 1.3) / 2.0)))
	var sc := (walk - 1.3) / (2.0 * n)
	for k in n:
		put("siege_tower_storey", Transform3D(Basis.from_scale(Vector3(1, sc, 1)), p + Vector3(0, 1.3 + 2.0 * sc * k, 0)), side)
	put("siege_tower_top", Transform3D(Basis.IDENTITY, p + Vector3(0, walk, 0)), side)
	var ang := deg_to_rad(-4.0 if is_planted else 80.0)
	put("siege_tower_bridge", Transform3D(Basis(Vector3(0, 0, 1), ang), p + Vector3(TOWER_H + 0.02, walk + 0.08, 0)), side)


func _box(c: Vector3, sz: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	mi.material_override = m
	mi.position = c
	_world.add_child(mi)


## A man for scale: 1.75 m.
func _man(p: Vector3) -> void:
	_box(p + Vector3(0, 0.875, 0), Vector3(0.45, 1.75, 0.3), Color(0.7, 0.2, 0.2))


func _process(_d: float) -> bool:
	_n += 1
	if _n == 6:
		root.get_texture().get_image().save_png(out)
		print("saved ", out)
		return true
	return false
