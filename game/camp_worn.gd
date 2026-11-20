extends Node3D
## The fortified camp's worn ground in the 3D battle view (docs/design/art_pipeline.md "The lived-in camp"; the owner: "I want the
## fort to look more lived in for a small time, not just be a perfect empty rectangle"). Owned by game/camp3d.gd. A layer of trampled
## earth laid just above the ground inside the palisade, drawn as the ditch and the bridge's track are (game/decal3d.gdshader: vertex
## colour and alpha, soft uneven edges, no depth write, so nothing z-fights with the ground mesh): bare earth along the lanes from each
## gate to the middle, along the tent streets, round every fire, a patch inside each gate, a thin path round the inside of the palisade
## and a worn pad before each tent's door; grass is left in the corners and between the rows. Read from the whole-field camera it is what
## makes the camp look occupied.
## View only: it reads the camp's layout (lanes, streets, fires, tents) and the sim's trace and writes nothing. The field is stamped
## into a grid (each mark touches only the cells it covers), then the mesh is cut to the cells inside the trace, off water. One mesh;
## Low uses a coarser grid.

const BoardView := preload("res://game/board_view.gd")
const MapGen := preload("res://sim/mapgen.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const SHADER := preload("res://game/decal3d.gdshader")

const M := 1024.0
const LIFT := 0.04
const CORNERS: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]

var camp
var low := false
var tris := 0
var mi: MeshInstance3D
var soil := Color(0.30, 0.24, 0.17)
var cover := 0.0            # the share of the cells inside the trace that carry a mark (the test)
var _cell := 2.0
var _w := 0
var _h := 0
var _x0 := 0.0
var _y0 := 0.0
var _al := PackedFloat32Array()
var _dk := PackedFloat32Array()    # how packed (darker) the mark is
var _gh := {}


## Build for `p_camp` (game/camp3d.gd, laid); `p_soil` the bare earth's colour.
func setup(p_camp, p_low: bool, p_soil: Color) -> void:
	camp = p_camp
	low = p_low
	soil = p_soil
	_cell = 4.0 if low else 2.0
	_stamp_all()
	_build()


static func _hash(ix: int, iz: int, k: int) -> float:
	var h: int = (ix * 73856093) ^ (iz * 19349663) ^ (k * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0


static func _noise(x: float, z: float, sc: float, k: int) -> float:
	var fx := x / sc
	var fz := z / sc
	var ix := int(floor(fx))
	var iz := int(floor(fz))
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	tx = tx * tx * (3.0 - 2.0 * tx)
	tz = tz * tz * (3.0 - 2.0 * tz)
	var a := lerpf(_hash(ix, iz, k), _hash(ix + 1, iz, k), tx)
	var b := lerpf(_hash(ix, iz + 1, k), _hash(ix + 1, iz + 1, k), tx)
	return lerpf(a, b, tz)


func _idx(i: int, j: int) -> int:
	return j * _w + i


## A soft mark along the segment a-b: full alpha `amp` out to `core` metres from it, fading over `soft` more (edges roughened by noise).
func _seg(a: Vector2, b: Vector2, core: float, soft: float, amp: float, pack: float) -> void:
	var reach := core + soft + 1.0
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(reach, reach)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(reach, reach)
	var i0 := maxi(0, int(floor((lo.x - _x0) / _cell)))
	var i1 := mini(_w - 1, int(ceil((hi.x - _x0) / _cell)))
	var j0 := maxi(0, int(floor((lo.y - _y0) / _cell)))
	var j1 := mini(_h - 1, int(ceil((hi.y - _y0) / _cell)))
	var ab := b - a
	var l2 := maxf(ab.length_squared(), 0.0001)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var p := Vector2(_x0 + float(i) * _cell, _y0 + float(j) * _cell)
			var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			var n := _noise(p.x, p.y, 2.6, 1) * 0.9 + _noise(p.x, p.y, 1.1, 2) * 0.5 - 0.7
			var al := amp * (1.0 - smoothstep(core, core + soft, d + n * soft * 0.7))
			var k := _idx(i, j)
			if al > _al[k]:
				_al[k] = al
			_dk[k] = maxf(_dk[k], pack * al)


func _stamp_all() -> void:
	var r: Rect2 = camp.rect.grow(3.0)
	_x0 = r.position.x
	_y0 = r.position.y
	_w = int(ceil(r.size.x / _cell)) + 2
	_h = int(ceil(r.size.y / _cell)) + 2
	_al.resize(_w * _h)
	_al.fill(0.0)
	_dk.resize(_w * _h)
	_dk.fill(0.0)
	var sim = camp.sim
	# the path just inside the palisade: the trace's edges
	var nv: int = sim.cg_trace.size() / 2
	var trc: Array = []
	for k in nv:
		trc.append(Vector2(sim.cg_trace[k * 2], sim.cg_trace[k * 2 + 1]) / M)
	var cen: Vector2 = camp.centre
	for k in nv:
		var a: Vector2 = trc[k]
		var b: Vector2 = trc[(k + 1) % nv]
		var inward := ((a + b) * 0.5).direction_to(cen)
		var e := (b - a).normalized()
		var nrm := Vector2(-e.y, e.x)
		if nrm.dot(inward) < 0.0:
			nrm = -nrm
		_seg(a + nrm * 2.6, b + nrm * 2.6, 0.7, 1.6, 0.42, 0.5)
	# the lanes from each opening in to the middle, and the patch inside each gate
	for g in camp.gaps:
		var mid: Vector2 = g["mid"]
		var inward: Vector2 = -(g["f"] as Vector2)
		var knee: Vector2 = mid + inward * camp.LANE_STRAIGHT
		_seg(mid, knee, 2.8, 2.4, 0.92, 1.0)
		_seg(knee, cen, 2.4, 2.4, 0.8, 0.8)
		_seg(mid + inward * 1.0, mid + inward * 6.0, 6.2, 3.2, 0.95, 1.0)
	# the tent streets, each fire, each tent's doorstep
	for s in camp.streets:
		_seg(s["a"], s["b"], float(s["hw"]), 1.8, 0.85, 0.85)
	for f in camp.fire_discs:
		_seg(f["p"], f["p"], float(f["r"]) + 1.6, 2.2, 0.9, 1.0)
	if not low:
		for it in camp.items:
			if it["kind"] == "tent":
				var dd3: Vector3 = (it["xf"] as Transform3D).basis.x
				var dd := Vector2(dd3.x, dd3.z).normalized()
				var tp: Vector2 = (it["p"] as Vector2) + dd * (float(it["r"]) + 0.9)
				_seg(tp, tp, 1.0, 1.4, 0.6, 0.6)


func _height(i: int, j: int) -> float:
	var key := i * 100003 + j
	if _gh.has(key):
		return _gh[key]
	var p := Vector2(_x0 + float(i) * _cell, _y0 + float(j) * _cell)
	var y := BoardView.ground_m(p * camp.view.ppm) if BoardView.oblique else 0.0
	_gh[key] = y + LIFT
	return y + LIFT


## True where a vertex may carry earth: inside the palisade's trace, on dry ground.
func _ok(p: Vector2) -> bool:
	var sim = camp.sim
	var x := int(p.x * M)
	var y := int(p.y * M)
	if not sim.camp_in(x, y):
		return false
	var nav: int = sim.nav_at(x, y)
	if nav == 0 or (nav & BattleSim.NAV_WATER) != 0 or sim.river_at(x, y) != MapGen.R_LAND:
		return false
	return true


func _build() -> void:
	if mi != null and is_instance_valid(mi):
		mi.free()
	mi = null
	_gh.clear()
	tris = 0
	var inside := PackedByteArray()
	inside.resize(_w * _h)
	var n_mark := 0
	for j in _h:
		for i in _w:
			var k := _idx(i, j)
			if _al[k] > 0.02:
				if _ok(Vector2(_x0 + float(i) * _cell, _y0 + float(j) * _cell)):
					inside[k] = 1
				else:
					_al[k] = 0.0
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var cl := PackedColorArray()
	var idx := PackedInt32Array()
	var vmap := {}
	for j in range(_h - 1):
		for i in range(_w - 1):
			var any := false
			for o: Vector2i in CORNERS:
				if _al[_idx(i + o.x, j + o.y)] > 0.02:
					any = true
			if not any:
				continue
			n_mark += 1
			var ids: Array = []
			for o: Vector2i in CORNERS:
				var gi := i + o.x
				var gj := j + o.y
				var vk := gi * 100003 + gj
				if not vmap.has(vk):
					vmap[vk] = v.size()
					var k := _idx(gi, gj)
					var px := _x0 + float(gi) * _cell
					var pz := _y0 + float(gj) * _cell
					v.append(Vector3(px, _height(gi, gj), pz))
					var hx := _height(gi + 1, gj) - _height(gi - 1, gj)
					var hz := _height(gi, gj + 1) - _height(gi, gj - 1)
					nrm.append(Vector3(-hx, 2.0 * _cell, -hz).normalized())
					var n1 := _noise(px, pz, 4.0, 5)
					var n2 := _noise(px, pz, 1.2, 6)
					var pack: float = clampf(_dk[k], 0.0, 1.0)
					var col := soil.lerp(soil.darkened(0.3), pack * 0.65 + (n1 - 0.5) * 0.35).lightened((n2 - 0.5) * 0.12)
					cl.append(Color(col.r, col.g, col.b, clampf(_al[k] * 0.92, 0.0, 0.92)))
				ids.append(vmap[vk])
			idx.append_array(PackedInt32Array([ids[0], ids[2], ids[1], ids[0], ids[3], ids[2]]))
	var n_cells := 0
	for k in inside.size():
		n_cells += inside[k]
	cover = float(n_mark) / maxf(float(n_cells), 1.0)
	tris = idx.size() / 3
	if idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_COLOR] = cl
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mi = MeshInstance3D.new()
	mi.name = "camp_worn"
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
