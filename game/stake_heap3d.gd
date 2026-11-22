extends MeshInstance3D
## A stake palisade stretch the sim brought down, in the 3D battle view (2026-11-22; the owner: "I was able to shoot the wooden fences
## but when they broke, the model seemed to stay"). View only: it reads the sim's `ob_state` of the layout's MapGen.B_STAKES records
## (a West town's or plan town's palisade is a run of buildings, 2 m deep, each with its own hit points; the kit's `fallen()` takes
## their stakes out of the rows) and writes nothing. For each fallen record one mesh is built of what a shot palisade leaves: a few
## short splintered stumps standing at the old line, and a low heap of broken stakes lying across it, in the palisade's own timber
## colours, about the sim's rubble height (BattleSim.RUBBLE_H, 1.3 m) at the highest and open between the heaps. Drawn on every
## quality (Low: half the stakes), one mesh over every fallen record, built again when the sim's rubble count changes.

const BoardView := preload("res://game/board_view.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const MapGen := preload("res://sim/mapgen.gd")

const TIMBER := [Color(0.80, 0.54, 0.30), Color(0.64, 0.42, 0.22), Color(0.50, 0.33, 0.18), Color(0.88, 0.66, 0.40)]
const SPLINTER := Color(0.78, 0.64, 0.42)   # the broken ends

var view
var _seen := -1
var _low := false
var count := 0   # fallen records drawn (a test's read)


func setup(p_view, low: bool) -> void:
	view = p_view
	_low = low
	name = "stake_heaps3d"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = m


## The mesh again when the sim's rubble count changed (`force` builds it anyway).
func update(force := false) -> void:
	var sim = view.sim
	if sim == null or (not force and sim.rub_n == _seen):
		return
	_seen = sim.rub_n
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	count = 0
	var blds: Array = sim.map_info.get("city", {}).get("buildings", [])
	for b in mini(blds.size(), sim.ob_state.size()):
		var a: Array = blds[b]
		if int(a[4]) != MapGen.B_STAKES or sim.ob_state[b] == 0:
			continue
		count += 1
		_heap(st, a, b)
	mesh = st.commit() if count > 0 else null


func _heap(st: SurfaceTool, a: Array, b: int) -> void:
	var p0 := Vector2(float(int(a[0])), (float(int(a[1])) + float(int(a[3]))) * 0.5)
	var p1 := Vector2(float(int(a[2])), p0.y)
	var l := p0.distance_to(p1)
	var d := (p1 - p0) / maxf(l, 0.1)
	var side := Vector2(-d.y, d.x)
	var h := b * 7919 + 13   # a stable hash of the record, never of the frame
	var step := 0.5 if _low else 0.25
	var n := maxi(int(l / step), 2)
	# The heap: stakes lying across the line, higher toward the middle of the stretch, at most RUBBLE_H.
	var top := float(BattleSim.RUBBLE_H) / 1024.0
	for i in n:
		h = (h * 1103515245 + 12345) & 0x7fffffff
		var u := (float(i) + 0.5) / float(n)
		var hump := sin(u * PI) * 0.75 + 0.25
		var c := p0 + d * (u * l) + side * (float((h >> 4) % 100) / 100.0 - 0.5) * 1.6
		var gy := BoardView.ground_m(c * view.ppm)
		var lift := gy + 0.08 + top * 0.8 * hump * (float((h >> 12) % 100) / 100.0)
		var yaw := atan2(side.y, side.x) + (float((h >> 8) % 100) / 100.0 - 0.5) * 1.8
		var pitch := (float((h >> 16) % 100) / 100.0 - 0.5) * 0.5
		var slen := 1.0 + float((h >> 20) % 100) / 100.0
		var col: Color = TIMBER[(h >> 2) % TIMBER.size()]
		_stake(st, Vector3(c.x, lift, c.y), yaw, pitch, slen, 0.12, col)
	# The stumps: short upright stakes at the old line, broken at their tops, leaning a little.
	var ns := maxi(int(l / (1.2 if _low else 0.6)), 2)
	for i in ns:
		h = (h * 1103515245 + 12345) & 0x7fffffff
		var u := (float(i) + 0.5) / float(ns)
		var c := p0 + d * (u * l) + side * (float((h >> 6) % 100) / 100.0 - 0.5) * 0.5
		var gy := BoardView.ground_m(c * view.ppm)
		var hh := 0.3 + top * 0.7 * float((h >> 10) % 100) / 100.0
		var lean := (float((h >> 14) % 100) / 100.0 - 0.5) * 0.5
		var col: Color = TIMBER[(h >> 3) % TIMBER.size()]
		_post(st, Vector3(c.x, gy, c.y), hh, 0.13, lean, atan2(side.y, side.x), col)


## A stake lying: a thin box `slen` long centred at `c`, turned `yaw` about up and tipped `pitch`, its ends splintered.
func _stake(st: SurfaceTool, c: Vector3, yaw: float, pitch: float, slen: float, r: float, col: Color) -> void:
	var bas := Basis(Vector3.UP, -yaw) * Basis(Vector3.BACK, pitch)
	_box(st, c, bas, Vector3(slen * 0.5, r, r), col, SPLINTER)


## A stump: a box from the ground up `hh` high, leaning by `lean` across the line, a lighter broken top.
func _post(st: SurfaceTool, g: Vector3, hh: float, r: float, lean: float, yaw: float, col: Color) -> void:
	var bas := Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, lean)
	var c := g + bas * Vector3(0.0, hh * 0.5, 0.0)
	_box(st, c, bas, Vector3(r, hh * 0.5, r), col, SPLINTER, true)


## An oriented box of half sizes `hs` (its x the long side; `up` true: the long side is y); the end faces take `endc`.
func _box(st: SurfaceTool, c: Vector3, bas: Basis, hs: Vector3, col: Color, endc: Color, up := false) -> void:
	var ax := 1 if up else 0
	for f in 6:
		var axis := f / 2
		var sgn := 1.0 if f % 2 == 0 else -1.0
		var n := Vector3.ZERO
		n[axis] = sgn
		var u := Vector3.ZERO
		var v := Vector3.ZERO
		u[(axis + 1) % 3] = 1.0
		v[(axis + 2) % 3] = 1.0
		var cc := col
		if axis == ax:
			cc = endc
		var o: Vector3 = n * hs[axis]
		var q := [o - u * hs[(axis + 1) % 3] - v * hs[(axis + 2) % 3], o + u * hs[(axis + 1) % 3] - v * hs[(axis + 2) % 3],
			o + u * hs[(axis + 1) % 3] + v * hs[(axis + 2) % 3], o - u * hs[(axis + 1) % 3] + v * hs[(axis + 2) % 3]]
		var wn := bas * n
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_color(cc)
			st.set_normal(wn)
			st.add_vertex(c + bas * (q[k] as Vector3))
