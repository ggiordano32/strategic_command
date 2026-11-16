extends Node3D
## The Rome pack's wall towers and gate fronts in the 3D battle view (2026-11-16; docs/design/art_pipeline.md "Wall towers and gate
## fronts"; the owner: "Gates and towers as well"). View only: it reads the kit's `wall_marks()` (game/battlekit.gd: the towers the kit
## no longer draws as rows or as its round mesh, the gates not broken, on the wall's outer face) and writes nothing. The pieces of
## assets/battlekit_ob/town3d.res drawn with game/town3d.gdshader, one MultiMesh per model:
## - `tw_sq_ro`, `tw_sq_pu` (square towers), `tw_rd_gr`, `tw_rd_ce` (round drums): the origin in the middle of the deck, y 0 the walk (the
##   model's floor is at y -0.01), made for r = 7: scaled r / 7 in x and z, never in y (the body goes 9 m down, a lower wall just buries
##   more of it); a square tower takes the tower's angle;
## - `gt_ro`, `gt_gr`, `gt_pu`, `gt_ce`, `gt_pal` (the palisade's): the origin on the outer face at the opening's middle on the ground, the
##   field at -z, made for an 8 m opening under a walk 7 m up: scaled hw / 4 in x, walk / 7 in y; stands in front of the kit's gate,
##   whose rows stay behind it. A broken gate has no front and a fallen tower no model: the kit's rubble and stumps show.
## Rewritten when the kit's rows change (`ob_rev`: a gate's state, a fallen tower). Off on Graphics Low, with `--no-walls3d` /
## `?walls3d=0` (game/town3d.gd walls_on) and in the top and oblique 2D views.

const BoardView := preload("res://game/board_view.gd")
const Town3D := preload("res://game/town3d.gd")

const MODEL_R := 7.0     # the tower the models are made for (the sim's radius, m)
const MODEL_WALK := 7.0  # the walk the gate fronts are made for (m)
const MODEL_HW := 4.0    # the opening they are made for (half width, m)
## The models' stone against the wall strip's, per culture (Latin, Greek, Punic, Celtic): the baked albedo of a model is darker and browner
## than the strip's texture (measured 2026-11-16 on a face turned the same way: strip / model per channel, High, diorama look), so the
## town's stone_tint (game/battlekit.gd STONE_TINT) is multiplied by this in the walls' own material. One constant per culture.
const TINT_K: Array[Vector3] = [Vector3(1.39, 1.41, 1.52), Vector3(1.31, 1.32, 1.5), Vector3(1.33, 1.35, 1.5), Vector3(1.64, 1.72, 1.8)]

var view
var mmis: Dictionary = {}     # model key -> MultiMeshInstance3D
var counts: Dictionary = {}   # model key -> instances drawn
var _kit
var _rev := -1


func setup(p_view, p_mat: ShaderMaterial) -> bool:
	view = p_view
	if not Town3D.walls_on() or view.battle == null or view.battle.city == null or view.battle.city.kit == null:
		return false
	_kit = view.battle.city.kit
	if _kit.wall_marks().is_empty():
		return false
	var cul := clampi(int(_kit.culture), 0, TINT_K.size() - 1)
	var tint = p_mat.get_shader_parameter("stone_tint")
	if tint is PackedVector3Array and (tint as PackedVector3Array).size() > int(_kit.culture) and int(_kit.culture) < TINT_K.size():
		var tt := PackedVector3Array()
		tt.append_array(tint)
		var kk: Vector3 = TINT_K[cul]
		tt[int(_kit.culture)] = tt[int(_kit.culture)] * kk
		p_mat.set_shader_parameter("stone_tint", tt)
	var fm: Vector2 = view.field_m
	var box := AABB(Vector3(-30.0, -40.0, -30.0), Vector3(fm.x + 60.0, 200.0, fm.y + 60.0))
	var sh := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if view.shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for k in Town3D.WALL_KEYS:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = Town3D.mesh(k)
		mm.instance_count = 0
		mm.custom_aabb = box
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = p_mat
		mi.cast_shadow = sh
		mi.name = "walls3d_" + k
		add_child(mi)
		mmis[k] = mi
		counts[k] = 0
	update(true)
	return true


func set_shadows(on: bool) -> void:
	for k in mmis:
		(mmis[k] as MultiMeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The transforms again when the kit's rows changed (a gate's state, a tower down); `force` writes them anyway.
func update(force := false) -> void:
	if _kit == null:
		return
	if not force and _rev == int(_kit.ob_rev):
		return
	_rev = int(_kit.ob_rev)
	var marks: Dictionary = _kit.wall_marks()
	var rows := {}
	for k in Town3D.WALL_KEYS:
		rows[k] = PackedFloat32Array()
	var hm: float = float(marks.get("hm", 5.0))
	var cul := float(int(marks.get("cul", 0)))
	for t in marks.get("towers", []):
		var s: float = float(t[2]) / MODEL_R
		var a: float = float(t[3])
		var o := Vector2(float(t[0]), float(t[1]))
		var g := BoardView.ground_m(o * view.ppm) + hm
		var c := cos(a)
		var sn := sin(a)
		# (the buffer's rows: x.x y.x z.x o.x, x.y y.y z.y o.y, x.z y.z z.z o.z, then the custom data)
		rows[str(t[4])].append_array(PackedFloat32Array(
			[c * s, 0.0, -sn * s, o.x, 0.0, 1.0, 0.0, g, sn * s, 0.0, c * s, o.y, cul, 0.0, 0.0, 0.0]))
	for gt in marks.get("gates", []):
		var o2 := Vector2(float(gt[0]), float(gt[1]))
		var n := Vector2(float(gt[2]), float(gt[3]))
		var e := Vector2(-n.y, n.x)
		var sx: float = float(gt[4]) / MODEL_HW
		var sy := hm / MODEL_WALK
		var g2 := BoardView.ground_m(o2 * view.ppm)
		rows[str(gt[5])].append_array(PackedFloat32Array(
			[e.x * sx, 0.0, -e.y, o2.x, 0.0, sy, 0.0, g2, e.y * sx, 0.0, e.x, o2.y, cul, 0.0, 0.0, 0.0]))
	for k in Town3D.WALL_KEYS:
		var buf2: PackedFloat32Array = rows[k]
		var mm: MultiMesh = (mmis[k] as MultiMeshInstance3D).multimesh
		mm.instance_count = buf2.size() / 16
		if buf2.size() > 0:
			mm.buffer = buf2
		counts[k] = buf2.size() / 16
