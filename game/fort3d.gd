extends Node3D
## The West's forts in the 3D battle view: the three models that dress a trace fort (docs/design/art_pipeline.md "The West's forts: the
## Spanish look (as built, 2026-11-15)"; the owner: "the walls, buildings, and accessories in the cities, towns, and forts ... keeping the
## time period and themes in mind", "Gates and towers as well"). View only: it reads the kit's `fort_marks` (game/battlekit.gd
## `fort_marks()`: where the garitas, the gate and the flag stand, from the wall rows' own geometry) and the sim's rubble, and writes
## nothing. The pieces of assets/battlekit_ob/town3d.res (game/town3d.gd) drawn with game/town3d.gdshader:
## - `fort_garita` at each salient of the trace (at most 8), its origin on the outer face at the walk's height, its -z toward the field;
## - `fort_gate` on the main gate's outer face, scaled in y by the walk's height / 6 m (the model is made for a walk 6 m up);
## - `fort_flag` on the platform of the drum or bastion nearest the main gate.
## One MultiMesh per model. Without the models, with `--no-fort-look` / `?fortlook=0` (which also brings back the medieval rows), or
## when the fort has no marks, `enabled()` / `setup()` say so and nothing is drawn.

const BoardView := preload("res://game/board_view.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Town3D := preload("res://game/town3d.gd")

const KEYS: Array[String] = ["fort_garita", "fort_gate", "fort_flag"]
const MODEL_WALK_M := 6.0   # the walk the gate model is made for (MapGen.F_WALL_H)
const CUL := 4.0            # the West kit's palette (battlekit.gd W_CUL: Spanish colonial)

## A test's switch: true draws no model (the rows keep their restyle).
static var force_off := false
## A test's switch: true is `--no-fort-look` (the medieval rows, no model).
static var force_look_off := false

var view
var mmis: Dictionary = {}     # model key -> MultiMeshInstance3D
var counts: Dictionary = {}   # model key -> instances drawn
var _kit
var _rev := -1


## The restyle's switch, read as game/siege3d.gd reads its own: `--no-fort-look` on the command line, `?fortlook=0` in the web query.
static func look_on() -> bool:
	if force_look_off or "--no-fort-look" in OS.get_cmdline_user_args():
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "fortlook=0":
					return false
	return true


static func enabled() -> bool:
	if force_off or not look_on() or not Town3D.ok():
		return false
	for k in KEYS:
		if not Town3D.has(k):
			return false
	return true


func setup(p_view, p_mat: ShaderMaterial) -> bool:
	view = p_view
	if not enabled() or view.battle == null or view.battle.city == null or view.battle.city.kit == null:
		return false
	_kit = view.battle.city.kit
	if _kit.fort_marks().is_empty():
		return false
	var fm: Vector2 = view.field_m
	var box := AABB(Vector3(-30.0, -30.0, -30.0), Vector3(fm.x + 60.0, 160.0, fm.y + 60.0))
	var sh := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if view.shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for k in KEYS:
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
		mi.name = "fort3d_" + k
		add_child(mi)
		mmis[k] = mi
		counts[k] = 0
	update(true)
	return true


func set_shadows(on: bool) -> void:
	for k in mmis:
		(mmis[k] as MultiMeshInstance3D).cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The transforms again when the kit's rows changed (a breach under a garita); `force` writes them anyway.
func update(force := false) -> void:
	if _kit == null:
		return
	if not force and _rev == int(_kit.ob_rev):
		return
	_rev = int(_kit.ob_rev)
	var marks: Dictionary = _kit.fort_marks()
	var rows := {"fort_garita": PackedFloat32Array(), "fort_gate": PackedFloat32Array(), "fort_flag": PackedFloat32Array()}
	var sim = _kit.sim
	var hm: float = float(marks.get("hm", 6.0))
	for g in marks.get("garitas", []):
		var o := Vector2(float(g[0]), float(g[1]))
		if _rubble_at(sim, o):
			continue
		_row(rows["fort_garita"], o, Vector2(float(g[2]), float(g[3])), 1.0, hm)
	var gt: Array = marks.get("gate", [])
	var gg := int(marks.get("gate_g", -1))
	var gate_down: bool = gg >= 0 and gg < sim.n_gates and sim.g_state[gg] == BattleSim.GATE_BROKEN   # (a broken gate: no front, the kit's stumps show)
	if gt.size() >= 4 and not gate_down:
		_row(rows["fort_gate"], Vector2(float(gt[0]), float(gt[1])), Vector2(float(gt[2]), float(gt[3])), hm / MODEL_WALK_M, 0.0)
	var fl: Array = marks.get("flag", [])
	if fl.size() >= 4:
		_row(rows["fort_flag"], Vector2(float(fl[0]), float(fl[1])), Vector2(float(fl[2]), float(fl[3])), 1.0, hm)
	for k in KEYS:
		var buf: PackedFloat32Array = rows[k]
		var mm: MultiMesh = (mmis[k] as MultiMeshInstance3D).multimesh
		mm.instance_count = buf.size() / 16
		if buf.size() > 0:
			mm.buffer = buf
		counts[k] = buf.size() / 16


## One instance: origin `o` (m, the map), outward normal `n` (a unit vector on the map; the model's -z points along it), scaled `sy` up,
## standing `lift` m above the ground there.
func _row(buf: PackedFloat32Array, o: Vector2, n: Vector2, sy: float, lift: float) -> void:
	var e := Vector2(-n.y, n.x)   # (the model's right: (e.y, -e.x) is the normal)
	var g := BoardView.ground_m(o * view.ppm) + lift
	buf.append_array(PackedFloat32Array([e.x, 0.0, -e.y, o.x, 0.0, sy, 0.0, g, e.y, 0.0, e.x, o.y, CUL, 0.0, 0.0, 0.0]))


static func _rubble_at(sim, o: Vector2) -> bool:
	if sim == null or sim.rub_n <= 0:
		return false
	var cx := int(o.x / 2.0)
	var cy := int(o.y / 2.0)
	var obs: PackedByteArray = sim.obs
	return cx >= 0 and cy >= 0 and cx < sim.ob_w and cy * sim.ob_w + cx < obs.size() and obs[cy * sim.ob_w + cx] == MapGen.C_RUBBLE
