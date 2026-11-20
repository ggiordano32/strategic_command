extends Node3D
## A river crossing's bridge in the 3D battle view (docs/design/art_pipeline.md "The river bridge (as built, 2026-11-20)"; the owner:
## "the river crossing with bridge has no bridge"). View only: it reads the sim (the crossing's bridge cells, `rv` / MapGen.R_BRIDGE,
## and map_info["river"]) and the board's ground height and writes nothing; nothing here is in the sim's hash or snapshot. The flat
## view's bridge is game/city_layer.gd draw_bridge; the 3D view had none (nothing drew it).
## The deck is exactly over the cells men cross on: the box of the sim's R_BRIDGE cells (the crossing's width, x0 .. x1, and its
## length from one water edge to the other), plus an abutment of ABUT metres on each bank. It follows the board's ground (men walk on
## it, at the ground's height) and stands DECK_LIFT above it, a little more over the water. One procedural mesh (no binary asset), in
## the table's painted look (game/works3d.gdshader: vertex colours, the world lamp, no textures; web renderer safe):
## - plank deck (one quad a plank, tones varied, thin gaps showing the bed), a fascia beam each side, rail posts every RAIL_GAP and a
##   top rail between them; the posts over a bent are its piles run up, taller and thicker;
## - the West's pack: timber trestle bents (three piles, a cap beam, a cross brace) in the water every BENT_GAP, earth abutments with a
##   log facing; the Rome pack: squared stone piers with cutwaters, stone abutments;
## - a short worn track leading on and off (a soft ground mark, game/decal3d.gdshader).
## Low: bents every second spacing, planks twice as wide, no braces, a rail only; no shadows. Same seed, same bridge (its own
## RandomNumberGenerator seeded from the sim's seed: never the sim's RNG, never the clock). Without a bridge crossing `setup` is false.

const BoardView := preload("res://game/board_view.gd")
const Quality := preload("res://game/quality.gd")
const CData := preload("res://campaign/cdata.gd")
const MapGen := preload("res://sim/mapgen.gd")
const SHADER := preload("res://game/works3d.gdshader")
const DECAL := preload("res://game/decal3d.gdshader")

const ABUT := 2.0            # the deck runs this far onto each bank (m)
const DECK_LIFT := 0.06      # the plank tops above the ground at the banks (m) ...
const MID_LIFT := 0.24       # ... and this much more over the middle of the water (the men stand on the ground's height)
const PLANK_T := 0.14
const PLANK_W := 0.55
const PLANK_GAP := 0.04
const BED_T := 0.26          # the beam under the planks (its sides are the fascia)
const RAIL_H := 1.0
const RAIL_GAP := 3.4
const BENT_GAP := 5.5
const TRACK_LEN := 9.0
const TRACK_W := 4.6

var view
## The sim the view reads now (a co-op joiner's session rebinds it after the build).
var sim:
	get:
		return view.sim if view != null and is_instance_valid(view) else null
var low := false
var stone := false                    # the Rome pack: squared piers, stone abutments
var mid := Vector2.ZERO               # the deck's middle (m, map frame)
var dir := Vector2(0.0, 1.0)          # along the deck, from the north bank to the south one
var deck_len := 0.0                   # the whole deck, abutments included (m)
var span := 0.0                       # bank to bank over the water (m): the sim's bridge cells' extent along the deck
var deck_w := 0.0                     # the crossing's width (m)
var span_a := 0.0                     # z of the water's first edge (m)
var span_b := 0.0
var bents: Array = []                 # z of each bent / pier
var tris := 0
var mesh_sig := 0                     # a hash of the mesh's vertices (a test: the same seed builds the same bridge)
var body: MeshInstance3D
var track: MeshInstance3D
var _rng := RandomNumberGenerator.new()
var _x0 := 0.0
var _x1 := 0.0
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _u := PackedVector2Array()
var _i := PackedInt32Array()


static func enabled() -> bool:
	if "--no-bridge3d" in OS.get_cmdline_user_args():
		return false
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q is String:
			for kv in (q as String).trim_prefix("?").split("&"):
				if kv == "bridge3d=0":
					return false
	return true


## True when the battle's map has a bridge crossing (the sim's river, kind 1).
static func has_bridge(p_sim) -> bool:
	return p_sim != null and p_sim.riv_on != 0 and p_sim.map_info.has("river") and int(p_sim.map_info["river"]["kind"]) == 1


## `low_over` -1: the view's quality level, 0 High, 1 Low (the tests).
func setup(p_view, low_over := -1) -> bool:
	view = p_view
	if not enabled() or not has_bridge(sim):
		return false
	low = Quality.is_low() if low_over < 0 else low_over == 1
	stone = CData.pack == "rome"
	if not _read_cells():
		return false
	_rng.seed = (int(sim.seed_value) * 2654435761 + 0xB41D6E) & 0x7FFFFFFF
	_build()
	return true


## Rebuilds as the Low level (graphics went Low during the battle).
func apply_quality() -> void:
	if low or not Quality.is_low():
		return
	low = true
	_rng.seed = (int(sim.seed_value) * 2654435761 + 0xB41D6E) & 0x7FFFFFFF
	_build()


## The deck's box from the sim's bridge cells: R_BRIDGE cells of the 2 m grid, final frame (the grid's cell (i, j) covers x 2i .. 2i + 2).
func _read_cells() -> bool:
	var rv: PackedByteArray = sim.rv
	var w: int = sim.ob_w
	var h: int = sim.ob_h
	var i0 := 1 << 30
	var i1 := -1
	var j0 := 1 << 30
	var j1 := -1
	for j in h:
		for i in w:
			if rv[j * w + i] == MapGen.R_BRIDGE:
				i0 = mini(i0, i)
				i1 = maxi(i1, i)
				j0 = mini(j0, j)
				j1 = maxi(j1, j)
	if i1 < 0:
		return false
	_x0 = float(i0 * 2)
	_x1 = float(i1 * 2 + 2)
	span_a = float(j0 * 2)
	span_b = float(j1 * 2 + 2)
	deck_w = _x1 - _x0
	span = span_b - span_a
	deck_len = span + ABUT * 2.0
	mid = Vector2((_x0 + _x1) * 0.5, (span_a + span_b) * 0.5)
	return true


## Ground height (the 3D y) at a map point in metres.
func _gh(x: float, z: float) -> float:
	return BoardView.ground_m(Vector2(x, z) * view.ppm) if BoardView.oblique else 0.0


## The plank tops' height at z along the deck.
func _top(z: float) -> float:
	var t := clampf((z - span_a) / maxf(span, 1.0), 0.0, 1.0)
	return _gh(mid.x, z) + DECK_LIFT + MID_LIFT * sin(PI * t)


## The plank tops' height at (x, z): the ground there plus the lift, so a deck over ground that falls away sideways stays on it.
func _topx(x: float, z: float) -> float:
	var t := clampf((z - span_a) / maxf(span, 1.0), 0.0, 1.0)
	return _gh(x, z) + DECK_LIFT + MID_LIFT * sin(PI * t)


func _build() -> void:
	for n in [body, track]:
		if n != null and is_instance_valid(n):
			n.free()
	body = null
	track = null
	_v.clear()
	_n.clear()
	_c.clear()
	_u.clear()
	_i.clear()
	bents.clear()
	var z0 := span_a - ABUT
	var z1 := span_b + ABUT
	_deck(z0, z1)
	_supports()
	_rails(z0, z1)
	_abutments()
	tris = _i.size() / 3
	var h := 17
	for k in _v.size():
		h = (h * 31 + int(_v[k].x * 100.0) * 7 + int(_v[k].y * 100.0) * 13 + int(_v[k].z * 100.0) * 17 + int(_c[k].r * 255.0) * 19) & 0x3FFFFFFF
	mesh_sig = h
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = _v
	arr[Mesh.ARRAY_NORMAL] = _n
	arr[Mesh.ARRAY_COLOR] = _c
	arr[Mesh.ARRAY_TEX_UV] = _u
	arr[Mesh.ARRAY_INDEX] = _i
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	body = MeshInstance3D.new()
	body.name = "bridge3d_body"
	body.mesh = am
	body.material_override = mat
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if view.shadows and not low else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)
	_track(z0, z1)


# ------------------------------------------------------------------------------------------------ the mesh helpers

## One triangle pair a b c d (counter-clockwise seen from the normal's side; the normal is taken from the corners).
func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, occ := 1.0, away := Vector3.INF) -> void:
	var nrm := (b - a).cross(d - a).normalized()
	if nrm.length() < 0.5:
		nrm = (c - a).cross(d - a).normalized()
	if away != Vector3.INF and nrm.dot((a + b + c + d) * 0.25 - away) < 0.0:
		nrm = -nrm   # (the face looks away from `away`: a box's own middle, or a point below a top face)
	var base := _v.size()
	for p in [a, b, c, d]:
		_v.append(p)
		_n.append(nrm)
		_c.append(col)
		_u.append(Vector2(occ, 0.0))
	_i.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


## A box from its eight corners: the bottom four around, then the top four above them. `top` / `bottom` false leave that face out (a
## pile's); the faces are shaded a little by their facing (the underside darkest), their normals turned out of the box.
func _hexa(p: Array, col: Color, top := true, bottom := false, occ := 1.0) -> void:
	var up := col.lightened(0.07)
	var side := col
	var dn := col.darkened(0.38)
	var cen := Vector3.ZERO
	for q in p:
		cen += q
	cen /= 8.0
	_quad(p[0], p[1], p[5], p[4], side.darkened(0.06), occ, cen)
	_quad(p[1], p[2], p[6], p[5], side, occ, cen)
	_quad(p[2], p[3], p[7], p[6], side.darkened(0.12), occ, cen)
	_quad(p[3], p[0], p[4], p[7], side, occ, cen)
	if top:
		_quad(p[4], p[5], p[6], p[7], up, occ, cen)
	if bottom:
		_quad(p[3], p[2], p[1], p[0], dn, occ * 0.8, cen)


## An axis-aligned box.
func _box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, col: Color, top := true, bottom := false, occ := 1.0) -> void:
	_hexa([Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1),
		Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1)], col, top, bottom, occ)


## A box whose ends are at different heights along z (a sloped beam / plank run): y0a, y1a at z0, y0b, y1b at z1.
func _slab(x0: float, x1: float, z0: float, z1: float, y0a: float, y1a: float, y0b: float, y1b: float, col: Color, top := true, bottom := false, occ := 1.0) -> void:
	_hexa([Vector3(x0, y0a, z0), Vector3(x1, y0a, z0), Vector3(x1, y0b, z1), Vector3(x0, y0b, z1),
		Vector3(x0, y1a, z0), Vector3(x1, y1a, z0), Vector3(x1, y1b, z1), Vector3(x0, y1b, z1)], col, top, bottom, occ)


func _wood(base: Color, v := 0.06) -> Color:
	var t := _rng.randf_range(-v, v)
	return Color(clampf(base.r + t, 0.0, 1.0), clampf(base.g + t * 0.85, 0.0, 1.0), clampf(base.b + t * 0.6, 0.0, 1.0))


# --------------------------------------------------------------------------------------------------------- the parts

func _deck(z0: float, z1: float) -> void:
	var pw := PLANK_W * (2.0 if low else 1.0)
	var n := maxi(int(ceil((z1 - z0) / pw)), 1)
	var stp := (z1 - z0) / float(n)
	var gap := PLANK_GAP * (0.0 if low else 1.0)
	var plank := Color(0.60, 0.46, 0.29)
	for k in n:
		var za := z0 + stp * k + gap * 0.5
		var zb := z0 + stp * (k + 1) - gap * 0.5
		var col := _wood(plank, 0.035)
		if _rng.randf() < 0.12:
			col = col.darkened(0.08)   # a worn, darker plank
		# the plank's top, its far end face a little darker (the thin edge the camera sees)
		_quad(Vector3(_x0, _topx(_x0, za), za), Vector3(_x1, _topx(_x1, za), za), Vector3(_x1, _topx(_x1, zb), zb), Vector3(_x0, _topx(_x0, zb), zb), col, 1.0, Vector3(mid.x, _topx(mid.x, za) - 1.0, za))
	# The bed under the planks, in runs of about RAIL_GAP: its two sides are the fascia beams, dark and plain.
	var runs := maxi(int(round((z1 - z0) / RAIL_GAP)), 1)
	var rs := (z1 - z0) / float(runs)
	var bed := Color(0.34, 0.25, 0.15)
	for r in runs:
		var za := z0 + rs * r
		var zb := za + rs
		var d := PLANK_T + 0.03
		var xa := _x0 - 0.05
		var xb := _x1 + 0.05
		var yta := [_topx(xa, za) - d, _topx(xb, za) - d, _topx(xb, zb) - d, _topx(xa, zb) - d]
		_hexa([Vector3(xa, yta[0] - BED_T, za), Vector3(xb, yta[1] - BED_T, za), Vector3(xb, yta[2] - BED_T, zb), Vector3(xa, yta[3] - BED_T, zb),
			Vector3(xa, yta[0], za), Vector3(xb, yta[1], za), Vector3(xb, yta[2], zb), Vector3(xa, yta[3], zb)], bed, false, true, 0.85)


func _rails(z0: float, z1: float) -> void:
	var gap := RAIL_GAP * (2.0 if low else 1.0)
	var runs := maxi(int(round((z1 - z0 - 0.6) / gap)), 1)
	var zs: Array = []
	for r in runs + 1:
		zs.append(z0 + 0.3 + (z1 - z0 - 0.6) * float(r) / float(runs))
	var post := Color(0.40, 0.29, 0.17)
	var rail := Color(0.46, 0.34, 0.20)
	for sx in [0, 1]:
		var xc: float = _x0 + 0.18 if sx == 0 else _x1 - 0.18
		var prev := Vector3.ZERO
		var prev_mid := Vector3.ZERO
		for r in zs.size():
			var z: float = zs[r]
			var y := _topx(xc, z)
			var h := RAIL_H
			var wd := 0.10
			if _is_bent_post(z, gap):
				h += 0.3
				wd = 0.16
			_box(xc - wd, xc + wd, y - 0.1, y + h, z - wd, z + wd, _wood(post, 0.04))
			var tp := Vector3(xc, y + RAIL_H - 0.08, z)
			var mp := Vector3(xc, y + 0.5, z)
			if r > 0:
				_rail_seg(prev, tp, rail)
				if not low:
					_rail_seg(prev_mid, mp, rail.darkened(0.06))
			prev = tp
			prev_mid = mp


## A rail between two posts (a sloped beam: its top and two sides).
func _rail_seg(a: Vector3, b: Vector3, rail: Color) -> void:
	var xc := a.x
	var hw := 0.07
	_quad(Vector3(xc - hw, a.y + hw, a.z), Vector3(xc + hw, a.y + hw, a.z), Vector3(xc + hw, b.y + hw, b.z), Vector3(xc - hw, b.y + hw, b.z), rail.lightened(0.08), 1.0, Vector3(xc, a.y - 1.0, a.z))
	_quad(Vector3(xc - hw, a.y + hw, a.z), Vector3(xc - hw, a.y - hw, a.z), Vector3(xc - hw, b.y - hw, b.z), Vector3(xc - hw, b.y + hw, b.z), rail, 1.0, Vector3(xc + 1.0, a.y, a.z))
	_quad(Vector3(xc + hw, a.y + hw, a.z), Vector3(xc + hw, b.y + hw, b.z), Vector3(xc + hw, b.y - hw, b.z), Vector3(xc + hw, a.y - hw, a.z), rail.darkened(0.1), 1.0, Vector3(xc - 1.0, a.y, a.z))


## True when a post near z stands over a bent (the bents are laid before the rails, `bents` filled by _supports first).
func _is_bent_post(z: float, gap: float) -> bool:
	for b in bents:
		if absf(float(b) - z) < gap * 0.5:
			return true
	return false


func _supports() -> void:
	var gap := BENT_GAP * (2.0 if low else 1.0)
	var n := maxi(int(round(span / gap)) - 1, 1 if span > 8.0 else 0)
	for k in n:
		bents.append(span_a + span * float(k + 1) / float(n + 1))
	# (laid before the rails: the rail posts over a bent are its piles run up)
	for z in bents:
		var zf: float = z
		if stone:
			_pier(zf, _top(zf) - PLANK_T - 0.03 - BED_T)
		else:
			_bent(zf, _top(zf))


func _bent(z: float, y_top: float) -> void:
	# three piles and a cap beam whose ends stand out beyond the deck's sides (what the eye reads from above), a cross brace
	var wood := Color(0.30, 0.22, 0.13)
	var ox := 0.65
	var xs: Array = [_x0 - ox, mid.x, _x1 + ox]
	if low:
		xs = [xs[0], xs[2]]
	var y_cap := y_top - PLANK_T - 0.03 - BED_T
	for x in xs:
		var xf: float = x
		var yg := _gh(xf, z) - 0.5
		_box(xf - 0.21, xf + 0.21, yg, maxf(y_cap, yg + 0.3), z - 0.21, z + 0.21, _wood(wood, 0.04), true, false, 0.8)
	_box(_x0 - 0.9, _x1 + 0.9, y_top - 0.46, y_top - 0.14, z - 0.24, z + 0.24, wood.lightened(0.05), true, false, 0.9)
	if low:
		return
	var xa: float = xs[0]
	var xb: float = xs[2]
	var ya := _gh(xa, z) - 0.1
	var yb := _gh(xb, z) - 0.1
	var yt := y_top - 0.5
	for dirn in [0, 1]:
		var lo_x := xa if dirn == 0 else xb
		var hi_x := xb if dirn == 0 else xa
		var lo_y := ya if dirn == 0 else yb
		var zf := z + 0.26
		_quad(Vector3(lo_x, lo_y, zf), Vector3(lo_x + 0.16, lo_y, zf), Vector3(hi_x + 0.16, yt, zf), Vector3(hi_x, yt, zf), wood.lightened(0.12), 0.9, Vector3(lo_x, lo_y, zf - 1.0))


func _pier(z: float, y_cap: float) -> void:
	var stn := Color(0.60, 0.57, 0.52)
	var hw := deck_w * 0.5 - 0.4
	var hl := 0.7
	var nose := 0.9
	var yg := minf(_gh(mid.x - hw, z), _gh(mid.x + hw, z)) - 0.6
	var pts: Array = [Vector2(-hw - nose, 0.0), Vector2(-hw, -hl), Vector2(hw, -hl), Vector2(hw + nose, 0.0), Vector2(hw, hl), Vector2(-hw, hl)]
	for k in pts.size():
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[(k + 1) % pts.size()]
		var col := stn.darkened(0.05 * float(k % 3))
		_quad(Vector3(mid.x + a.x, yg, z + a.y), Vector3(mid.x + b.x, yg, z + b.y), Vector3(mid.x + b.x, y_cap, z + b.y), Vector3(mid.x + a.x, y_cap, z + a.y), _wood(col, 0.03), 0.85, Vector3(mid.x, y_cap, z))
	var cen := Vector3(mid.x, y_cap, z)
	for k in pts.size():
		var a2: Vector2 = pts[k]
		var b2: Vector2 = pts[(k + 1) % pts.size()]
		_quad(cen, Vector3(mid.x + b2.x, y_cap, z + b2.y), Vector3(mid.x + b2.x, y_cap, z + b2.y), Vector3(mid.x + a2.x, y_cap, z + a2.y), stn.lightened(0.08), 1.0, Vector3(mid.x, yg, z))


func _abutments() -> void:
	# a wing wall each side of each deck end: earth faced with logs (the West) or squared stone (Rome)
	var col := Color(0.58, 0.55, 0.50) if stone else Color(0.40, 0.30, 0.18)
	for end in [0, 1]:
		var za: float = span_a - ABUT if end == 0 else span_b
		var zb: float = span_a if end == 0 else span_b + ABUT
		for sx in [0, 1]:
			var xa: float = _x0 - 1.0 if sx == 0 else _x1
			var xb: float = _x0 if sx == 0 else _x1 + 1.0
			var ya := _top(za) + 0.55
			var yb := _top(zb) + 0.55
			var lo := minf(_gh(xa, za), _gh(xa, zb)) - 0.7
			_slab(xa, xb, za, zb, lo, ya, lo, yb, _wood(col, 0.03), true, false, 0.9)
		# the end sill across the deck's mouth
		var zs: float = span_a - ABUT if end == 0 else span_b + ABUT - 0.5
		_box(_x0, _x1, _gh(mid.x, zs) - 0.2, _top(zs + 0.25) - PLANK_T, zs, zs + 0.5, col.darkened(0.15), false, false, 0.8)


## The worn track leading on and off: a soft ground mark ribbon, widest at the mouth.
func _track(z0: float, z1: float) -> void:
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var cl := PackedColorArray()
	var idx := PackedInt32Array()
	var steps := 8 if not low else 4
	for end in [0, 1]:
		var sgn := -1.0 if end == 0 else 1.0
		var zb: float = z0 if end == 0 else z1
		var base := v.size()
		for k in steps + 1:
			var t := float(k) / float(steps)
			var z: float = zb + sgn * (0.2 + TRACK_LEN * t)
			var wv := (TRACK_W * 0.5 + 1.0 * (1.0 - t)) * (0.85 + 0.3 * sin(t * 5.0 + float(end) * 2.0))
			var a := 0.8 * (1.0 - t * t)
			for s in 3:
				var x := mid.x + (float(s) - 1.0) * wv
				v.append(Vector3(x, _gh(x, z) + 0.09, z))
				nrm.append(Vector3.UP)
				cl.append(Color(0.52, 0.41, 0.27, a if s == 1 else 0.0))
		for k in steps:
			for s in 2:
				var q := base + k * 3 + s
				idx.append_array(PackedInt32Array([q, q + 1, q + 4, q, q + 4, q + 3]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_COLOR] = cl
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mat := ShaderMaterial.new()
	mat.shader = DECAL
	track = MeshInstance3D.new()
	track.name = "bridge3d_track"
	track.mesh = am
	track.material_override = mat
	track.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(track)
