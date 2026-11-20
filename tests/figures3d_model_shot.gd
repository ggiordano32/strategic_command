extends SceneTree
## The 3D figures' modelling sheet (docs/design/art_pipeline.md "3D figures: the kit"; needs a window): one exported figure
## (tools/sprites/export_fig3d.py's <unit>.json, before packing), posed on the CPU by its own slot matrices, drawn in rows (a frame each)
## of turned copies, with the game's figure light approximated (half-Lambert, the shade side, the edge line).
##   godot --path . --resolution 1800x1000 -s tests/figures3d_model_shot.gd -- --json=FILE --out=PNG [--lod=0] [--pal=england]
##     [--frames=idle:0,attack:0,1/attack:1] [--yaws=8] [--pitch=35] [--zoom=1.0] [--sx=2.2] [--sz=2.6] (the copies' spacing, m) [--pick=0..2] (which of a figure's three alternatives shows; default: the row's number)     (a frame: [variant/]action:index)
const PALS := {
	"england": [Color(0.82, 0.12, 0.1), Color(0.96, 0.95, 0.9), Color(0.78, 0.8, 0.84)],
	"france": [Color(0.14, 0.28, 0.72), Color(0.97, 0.97, 0.94), Color(0.78, 0.8, 0.84)],
	"dutch": [Color(0.98, 0.56, 0.1), Color(0.12, 0.27, 0.66), Color(0.78, 0.8, 0.84)],
	"new_spain": [Color(0.9, 0.68, 0.1), Color(0.78, 0.1, 0.12), Color(0.78, 0.8, 0.84)],
	"brethren": [Color(0.17, 0.15, 0.17), Color(0.8, 0.08, 0.1), Color(0.78, 0.62, 0.3)],
}
const SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform vec3 key_dir = vec3(0.45, 0.78, 0.44);
varying vec3 wn;
varying float hh;
void vertex() { wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz; hh = VERTEX.y; }
void fragment() {
	vec3 col = COLOR.rgb;
	vec3 N = normalize(wn);
	vec3 L = normalize(key_dir);
	float amb = 0.55; float key = 0.75;
	float diff = clamp(dot(N, L) * 0.5 + 0.5, 0.0, 1.0);
	float hemi = 0.5 + 0.5 * N.y;
	float lf = (amb * (0.7 + 0.3 * hemi) + key * diff) / (amb + key * (0.5 + 0.5 * L.y));
	lf = 0.25 + 0.75 * lf;
	float shade = mix(0.6, 1.0, smoothstep(0.3, 0.8, diff));
	float edge = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	float line = mix(1.0, 0.42, smoothstep(0.6, 0.93, edge));
	float low = mix(0.8, 1.0, smoothstep(0.0, 0.9, hh));
	col *= lf * shade * line * low * 0.92;
	col = mix(col, vec3(1.0), 0.16 * COLOR.a * smoothstep(0.55, 0.9, diff));
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(vec3(lum), col, 1.22);
	ALBEDO = clamp(col, 0.0, 1.0);
}
"""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var path := ""
	var out := "user://fig_sheet.png"
	var lod := 0
	var pal := "england"
	var frames: Array = ["idle:0"]
	var yaws := 8
	var pitch := 35.0
	var zoom := 1.0
	var sz_arg := 2.6
	var y_pick := -1
	var sx_arg := 2.2
	for a in OS.get_cmdline_user_args():
		var v: String = str(a).get_slice("=", 1)
		if a.begins_with("--json="): path = v
		elif a.begins_with("--out="): out = v
		elif a.begins_with("--lod="): lod = int(v)
		elif a.begins_with("--pal="): pal = v
		elif a.begins_with("--frames="): frames = Array(v.split(","))
		elif a.begins_with("--yaws="): yaws = int(v)
		elif a.begins_with("--pitch="): pitch = float(v)
		elif a.begins_with("--zoom="): zoom = float(v)
		elif a.begins_with("--sz="): sz_arg = float(v)
		elif a.begins_with("--pick="): y_pick = int(v)
		elif a.begins_with("--sx="): sx_arg = float(v)
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var l: Dictionary = (d["lods"] as Array)[lod]
	var p3: Array = PALS[pal]
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.36, 0.47, 0.24)
	world.add_child(env)
	var sx := sx_arg
	var sz := sz_arg
	for fi in frames.size():
		var spec: String = frames[fi]
		var variant := 0
		if spec.contains("/"):
			variant = int(spec.get_slice("/", 0))
			spec = spec.get_slice("/", 1)
		var act := spec.get_slice(":", 0)
		var idx := int(spec.get_slice(":", 1))
		var row := -1
		for a in d["acts"]:
			if int(a["variant"]) == variant and str(a["act"]) == act:
				row = int(a["first"]) + mini(idx, int(a["count"]) - 1)
		if row < 0:
			print("no frame ", frames[fi])
			continue
		var fr: Array = (d["frames"] as Array)[row]
		var nv: int = (l["s"] as Array).size()
		var vs := PackedVector3Array()
		var nm := PackedVector3Array()
		var cs := PackedColorArray()
		vs.resize(nv)
		nm.resize(nv)
		cs.resize(nv)
		for q0 in nv:
			var q := q0 - q0 % 3 + (0 if q0 % 3 == 0 else (2 if q0 % 3 == 1 else 1))
			var s := int(l["s"][q]) * 12
			var p := Vector3(float(l["v"][q * 3]), float(l["v"][q * 3 + 1]), float(l["v"][q * 3 + 2]))
			var n := Vector3(float(l["n"][q * 3]), float(l["n"][q * 3 + 1]), float(l["n"][q * 3 + 2]))
			var r0 := Vector3(float(fr[s]), float(fr[s + 1]), float(fr[s + 2]))
			var r1 := Vector3(float(fr[s + 4]), float(fr[s + 5]), float(fr[s + 6]))
			var r2 := Vector3(float(fr[s + 8]), float(fr[s + 9]), float(fr[s + 10]))
			var w := Vector3(r0.dot(p) + float(fr[s + 3]), r1.dot(p) + float(fr[s + 7]), r2.dot(p) + float(fr[s + 11]))
			var wn := Vector3(r0.dot(n), r1.dot(n), r2.dot(n))
			vs[q0] = Vector3(w.x, w.z, -w.y)
			nm[q0] = Vector3(wn.x, wn.z, -wn.y).normalized() if wn.length() > 0.0001 else Vector3.UP
			var k := int(l["k"][q])
			var c := Color(float(l["c"][q * 3]), float(l["c"][q * 3 + 1]), float(l["c"][q * 3 + 2]))
			if k > 0:
				var pc: Color = p3[k - 1]
				c = Color(pc.r * c.r, pc.g * c.g, pc.b * c.b)
			var grp := ((int(l["x"][q]) / 4) % 8) if l.has("x") else 0
			if grp >= 4 and grp <= 6 and grp - 4 != (y_pick if y_pick >= 0 else fi % 3):
				w = Vector3(0.0, 0.0, 1.0)      # (one of three alternatives: --pick=N, or the row's number)
				vs[q0] = Vector3(w.x, w.z, -w.y)
			var paint := (int(l["x"][q]) % 4) if l.has("x") else 0
			if paint == 1:
				c = Color(0.33 * c.r, 0.2 * c.g, 0.11 * c.b)
			elif paint == 2:
				c = Color(0.93 * c.r, 0.7 * c.g, 0.52 * c.b)
			c.a = float(l["m"][q])
			cs[q0] = c
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = vs
		arr[Mesh.ARRAY_NORMAL] = nm
		arr[Mesh.ARRAY_COLOR] = cs
		var me := ArrayMesh.new()
		me.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		me.surface_set_material(0, mat)
		for y in yaws:
			var mi := MeshInstance3D.new()
			mi.mesh = me
			mi.position = Vector3((y - (yaws - 1) * 0.5) * sx, -(fi - (frames.size() - 1) * 0.5) * sz, 0.0)
			mi.rotation.y = TAU * y / yaws + 0.5 * PI     # yaw 0: he faces the camera
			world.add_child(mi)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var vp := root.size
	var need_w := yaws * sx + 0.6
	var pr := deg_to_rad(pitch)
	var need_h := frames.size() * sz * cos(pr) + 0.4
	cam.size = maxf(need_h, need_w * float(vp.y) / float(vp.x)) / zoom
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	world.add_child(cam)
	var dirv := Vector3(0.0, sin(pr), cos(pr))
	cam.position = Vector3(0.0, 1.0, 0.0) + dirv * 30.0
	cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	cam.far = 100.0
	cam.current = true
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out)
	print("saved ", out, " tris ", int(l["tris"]))
	quit()
