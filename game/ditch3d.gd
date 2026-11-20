extends Node3D
## A fortified camp's dug ditch in the 3D battle view (docs/design/art_pipeline.md "The fortified camp", the ditch; the owner: "the
## leftover geometric bars on the ground should be removed"). Owned by game/camp3d.gd; it replaces the flat works layer's ditch
## (game/works_layer.gd drew every ditch piece as a perfectly straight dark bar; the layer gives its ditch up while the camp draws it,
## `hide_ditch`). View only: it reads the sim's ditch pieces (BattleSim.EQ_DITCH: centre, facing, length along the line, the width
## EQ_FW_DEPTH) and the board's ground and writes nothing; nothing here is in the sim's hash or snapshot.
## The drawing is a distance field over the pieces' centre lines, so any number of pieces at any of the four facings work as the
## camp's trace changes: a trench of the piece's real width, damp dark earth at the bottom shading to the ground's colour at soft edges
## the value noise makes uneven (no outline), the ends rounded, and where two pieces meet at right angles (the front ditch wrapping a
## corner) a piece reaching within JOIN of the other's line is carried to it, so the corner is joined; a low spoil lip of turned earth
## stands on the camp's side (the side away from the enemy: -facing). One mesh laid LIFT above the ground (it follows the board's ground
## height; the soft marks do not write depth, game/decal3d.gdshader), rebuilt only when a piece changes. Low: a coarser grid.
## A ditch piece is drawn exactly when the flat layer drew it: state fixed or wrecked and known to the viewer's side (works_known).

const BattleSim := preload("res://sim/battle_sim.gd")
const BoardView := preload("res://game/board_view.gd")
const SHADER := preload("res://game/decal3d.gdshader")

const M := 1024.0
const LIFT := 0.06          # above the ground (m)
const JOIN := 7.0           # a piece reaching within this of a crossing piece's line is carried to the corner (m)
const PIT_CORE := 1.1       # the trench's dark floor: this far from the centre line (the real half width is 2 m)
const LIP_AT := 2.3         # the spoil lip's crest: this far from the centre line, on the camp's side
const LIP_H := 0.3         # ... its height (m)
const CORNERS: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]
const COL_FLOOR := Color(0.21, 0.15, 0.09)
const COL_SLOPE := Color(0.37, 0.28, 0.17)
const COL_LIP := Color(0.47, 0.38, 0.25)
## The earth's colours follow the ground's own (`soil`, game/camp3d.gd `_soil_colour`: darker and cooler than the grass, so the ditch sits in
## the field and is not outlined): floor, slope and lip are shades of it.
var col_floor := COL_FLOOR
var col_slope := COL_SLOPE
var col_lip := COL_LIP

var view
var sim:
	get:
		return view.sim if view != null and is_instance_valid(view) else null
var low := false
var pieces: Array = []      # drawn pieces: {q, c (m), f, a, len, w}
var segs: Array = []        # centre-line segments: {a, b, f}: the pieces' own, then the corner joins
var joins := 0
var tris := 0
var rebuilds := 0
var mi: MeshInstance3D
var _sig := -1
var _cell := 1.0
var _g := {}                # grid vertex key -> ground height (m)
var _d := {}                # grid vertex key -> its data [alpha, colour, lip height]


func setup(p_view, p_low := false, p_soil := Color(0, 0, 0, 0)) -> void:
	view = p_view
	low = p_low
	if p_soil.a > 0.0:
		col_floor = p_soil.darkened(0.6)
		col_slope = p_soil.darkened(0.3)
		col_lip = p_soil.darkened(0.05)
	_cell = 2.0 if low else 1.0
	refresh()


## Rebuilds when a ditch piece appeared, changed or became known (cheap: called every view tick).
func refresh() -> void:
	var s = sim
	if s == null:
		return
	var h := 17
	var vs := _viewer()
	for q in s.n_eq:
		if s.q_kind[q] == BattleSim.EQ_DITCH:
			h = (h * 31 + q * 7 + s.q_state[q] * 11 + s.q_x[q] + s.q_y[q] * 3 + s.q_face[q] * 5 + s.q_len[q] * 13
				+ (1 if s.works_known(q, vs) else 0) * 17) & 0x3FFFFFFF
	if h == _sig:
		return
	_sig = h
	_collect()
	_build()


func _viewer() -> int:
	var b = view.battle if view != null and is_instance_valid(view) else null
	return b.works.viewer_side if b != null and b.works != null and is_instance_valid(b.works) else 0


## The pieces the flat layer would draw (the sim's ditch pieces, fixed or wrecked, known to the viewer), as segments.
func _collect() -> void:
	var s = sim
	var vs := _viewer()
	pieces.clear()
	segs.clear()
	for q in s.n_eq:
		if s.q_kind[q] != BattleSim.EQ_DITCH:
			continue
		var st: int = s.q_state[q]
		if st != BattleSim.Q_FIXED and st != BattleSim.Q_WRECKED:
			continue
		if not s.works_known(q, vs):
			continue
		var ang: float = s.q_face[q] * TAU / 1024.0
		var f := Vector2(cos(ang), sin(ang))
		var a := Vector2(-f.y, f.x)
		var c := Vector2(s.q_x[q], s.q_y[q]) / M
		var ln := float(s.q_len[q]) / M
		pieces.append({"q": q, "c": c, "f": f, "a": a, "len": ln, "w": float(BattleSim.EQ_FW_DEPTH[BattleSim.EQ_DITCH]) / M})
		segs.append({"a": c - a * ln * 0.5, "b": c + a * ln * 0.5, "f": f})
	# Corners: two pieces at right angles whose lines cross within JOIN of both ends: each is carried to the crossing.
	joins = 0
	var n := pieces.size()
	for i in n:
		for j in range(i + 1, n):
			var pi: Dictionary = pieces[i]
			var pj: Dictionary = pieces[j]
			var ai: Vector2 = pi["a"]
			var aj: Vector2 = pj["a"]
			if absf(ai.dot(aj)) > 0.3:
				continue
			# c_i + ai * s = c_j + aj * t
			var ci: Vector2 = pi["c"]
			var cj: Vector2 = pj["c"]
			var det := ai.x * (-aj.y) - ai.y * (-aj.x)
			if absf(det) < 0.001:
				continue
			var dc := cj - ci
			var sp := (dc.x * (-aj.y) - dc.y * (-aj.x)) / det
			var tp := (ai.x * dc.y - ai.y * dc.x) / det
			var hi: float = float(pi["len"]) * 0.5
			var hj: float = float(pj["len"]) * 0.5
			if absf(sp) > hi + JOIN or absf(tp) > hj + JOIN:
				continue
			var x := ci + ai * sp
			if absf(sp) > hi:
				segs.append({"a": ci + ai * (hi * signf(sp)), "b": x, "f": pi["f"]})
				joins += 1
			if absf(tp) > hj:
				segs.append({"a": cj + aj * (hj * signf(tp)), "b": x, "f": pj["f"]})
				joins += 1


# ------------------------------------------------------------------------------------------------------ the field

static func _hash(ix: int, iz: int, k: int) -> float:
	var h: int = (ix * 73856093) ^ (iz * 19349663) ^ (k * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0


## Smooth value noise in 0..1, features of `sc` metres.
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


func _ground(i: int, j: int) -> float:
	var key := i * 100003 + j
	if _g.has(key):
		return _g[key]
	var p := Vector2(float(i), float(j)) * _cell
	var y := BoardView.ground_m(p * view.ppm) if BoardView.oblique else 0.0
	_g[key] = y
	return y


## Alpha, colour and lip height of the grid vertex (i, j): from the distance to the nearest centre line.
func _data(i: int, j: int) -> Array:
	var key := i * 100003 + j
	if _d.has(key):
		return _d[key]
	var p := Vector2(float(i), float(j)) * _cell
	var best := 1e9
	var camp_side := false
	for sg in segs:
		var a: Vector2 = sg["a"]
		var ab: Vector2 = (sg["b"] as Vector2) - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best:
			best = d
			# (the lip only along a piece, not round its rounded end)
			camp_side = (p - (a + ab * t)).dot(sg["f"]) < 0.0 and (t > 0.0 and t < 1.0)
	var n1 := _noise(p.x, p.y, 3.1, 1)
	var n2 := _noise(p.x, p.y, 1.3, 2)
	var n3 := _noise(p.x, p.y, 0.7, 3)
	var de := best + (n1 - 0.5) * 0.8 + (n2 - 0.5) * 0.4
	# the trench: a dark damp floor, its slope shading up to turned earth at the (uneven, crumbling) edge
	var pit := 1.0 - smoothstep(1.5, 2.1, de)
	var floor_k := 1.0 - smoothstep(0.5, 1.5, de)
	var col := col_slope.lerp(col_floor, floor_k)
	var al := 0.88 * pit
	# a crumbled rim of lighter earth along the edge, both sides; the spoil lip on the camp's side, higher and wider
	var rim_u := (de - 2.15) / 0.3
	var rim := exp(-rim_u * rim_u) * (0.5 + 0.5 * n3)
	var lip := 0.0
	if camp_side:
		var u := (de - LIP_AT) / 0.7
		lip = exp(-u * u) * (0.7 + 0.6 * n2)
	var la := minf(maxf(rim * 0.22, lip * 1.4), 0.95)
	if la > 0.02:
		var lc := col_lip.lightened((n3 - 0.5) * 0.3)
		var tot := al + la
		col = (col * al + lc * la) / tot
		al = maxf(al, la)
	var out := [al, col, lip * LIP_H]
	_d[key] = out
	return out


func _height(i: int, j: int) -> float:
	return _ground(i, j) + LIFT + float((_data(i, j) as Array)[2])


func _build() -> void:
	rebuilds += 1
	if mi != null and is_instance_valid(mi):
		mi.free()
	mi = null
	_g.clear()
	_d.clear()
	tris = 0
	if segs.is_empty():
		return
	# candidate cells: those the segments' inflated boxes cover
	var cells := {}
	var reach := 3.4
	for sg in segs:
		var a: Vector2 = sg["a"]
		var b: Vector2 = sg["b"]
		var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(reach, reach)
		var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(reach, reach)
		for i in range(int(floor(lo.x / _cell)), int(ceil(hi.x / _cell))):
			for j in range(int(floor(lo.y / _cell)), int(ceil(hi.y / _cell))):
				cells[i * 100003 + j] = Vector2i(i, j)
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var cl := PackedColorArray()
	var idx := PackedInt32Array()
	var vmap := {}
	var order: Array = cells.keys()
	order.sort()
	for k in order:
		var c: Vector2i = cells[k]
		var ids: Array = []
		var any := false
		for o: Vector2i in CORNERS:
			var gi := c.x + o.x
			var gj := c.y + o.y
			if float((_data(gi, gj) as Array)[0]) > 0.02:
				any = true
		if not any:
			continue
		for o: Vector2i in CORNERS:
			var gi := c.x + o.x
			var gj := c.y + o.y
			var vk := gi * 100003 + gj
			if not vmap.has(vk):
				vmap[vk] = v.size()
				var d: Array = _data(gi, gj)
				v.append(Vector3(float(gi) * _cell, _height(gi, gj), float(gj) * _cell))
				var hx := _height(gi + 1, gj) - _height(gi - 1, gj)
				var hz := _height(gi, gj + 1) - _height(gi, gj - 1)
				nrm.append(Vector3(-hx, 2.0 * _cell, -hz).normalized())
				var cc: Color = d[1]
				cl.append(Color(cc.r, cc.g, cc.b, float(d[0])))
			ids.append(vmap[vk])
		idx.append_array(PackedInt32Array([ids[0], ids[2], ids[1], ids[0], ids[3], ids[2]]))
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
	mi.name = "ditch3d"
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
