extends RefCounted

## The woods as the view draws them (docs/design/art_pipeline.md "Organic wood edges (as built, 2026-11-12)"). The sim's woods
## are 4 m cells of density 0-3 (`sim.veg`, V_DENS); drawn straight they show every cell's square corner. This is the view's
## own mask: the cells blurred (a 1-2-1 kernel each way), then read at 2 m texels through a small low-frequency warp (two
## octaves, about 2.5 m and 1.2 m), so the outline wobbles a few metres and the density falls off in a soft fringe. The terrain
## shader reads it (R, density x 85 as before) for the floor tint, crowns, felt and shadow; the tree layer and the tufts
## read the same numbers, so trees, tint and tufts agree. View only: the rules still read the cells, and the drawn edge stays
## within `MAX_OFF_M` of the cells' edge (measured by tests/v3d_test.gd). Nothing here is hashed.

const MapGen := preload("res://sim/mapgen.gd")

const STEP := 2.0            # metres a texel
const WARP_A := 3.3          # metres, the low-frequency warp's amplitude (each way)
const WARP_B := 1.6
const BLUR_MIX := 0.0
const MAX_OFF_M := 6.0       # the drawn edge's limit from the cells' edge

static var _cache_sim: Object = null
static var _cache = null

var w := 0                   # texels
var h := 0
var vw := 0                  # cells
var vh := 0
var data := PackedByteArray()   # density x 85 (0..255), the shader's R
var blur := PackedFloat32Array()  # the cells blurred, 0..3 (cell centres at 4 i + 2)
var any_wood := false


## The mask of the sim's woods (built once per sim).
static func for_sim(sim):
	if _cache != null and _cache_sim == sim:
		return _cache
	var m = load("res://game/wood_mask.gd").new()
	m.build(sim.veg, sim.veg_w, sim.veg_h, int(sim.ter_hash))
	_cache = m
	_cache_sim = sim
	return m


static func _hash(x: int, y: int, s: int) -> float:
	var n := (x * 374761393 + y * 668265263 + s * 1274126177) & 0x7FFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7FFFFFFF
	return float((n ^ (n >> 16)) & 0xFFFF) / 65535.0


static func _vn(x: float, y: float, s: int) -> float:
	var ix := int(floor(x))
	var iy := int(floor(y))
	var fx := x - ix
	var fy := y - iy
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	return lerpf(lerpf(_hash(ix, iy, s), _hash(ix + 1, iy, s), fx), lerpf(_hash(ix, iy + 1, s), _hash(ix + 1, iy + 1, s), fx), fy)


func build(veg: PackedByteArray, p_vw: int, p_vh: int, seed_v: int) -> void:
	vw = p_vw
	vh = p_vh
	w = int(ceil(vw * 4.0 / STEP))
	h = int(ceil(vh * 4.0 / STEP))
	data.resize(w * h)
	data.fill(0)
	blur.resize(vw * vh)
	blur.fill(0.0)
	if veg.size() < vw * vh:
		return
	var d := PackedFloat32Array()
	d.resize(vw * vh)
	for k in vw * vh:
		var v := veg[k] & MapGen.V_DENS
		d[k] = float(v)
		if v > 0:
			any_wood = true
	if not any_wood:
		return
	for j in vh:
		var j0 := maxi(j - 1, 0)
		var j1 := mini(j + 1, vh - 1)
		for i in vw:
			var i0 := maxi(i - 1, 0)
			var i1 := mini(i + 1, vw - 1)
			var bl := (d[j0 * vw + i0] + 2.0 * d[j0 * vw + i] + d[j0 * vw + i1] + 2.0 * d[j * vw + i0] + 4.0 * d[j * vw + i]
				+ 2.0 * d[j * vw + i1] + d[j1 * vw + i0] + 2.0 * d[j1 * vw + i] + d[j1 * vw + i1]) / 16.0
			blur[j * vw + i] = lerpf(d[j * vw + i], bl, BLUR_MIX)   # (half blurred: a one-cell copse keeps its outline)
	var s0 := seed_v & 0xFFFF
	for ty in h:
		var y := (ty + 0.5) * STEP
		var cj := clampi(int(y / 4.0), 0, vh - 1)
		for tx in w:
			var x := (tx + 0.5) * STEP
			var ci := clampi(int(x / 4.0), 0, vw - 1)
			# (Nothing near: the warp moves a point less than one cell, so a 3 x 3 block of zeros stays zero.)
			var near := false
			for dj in range(maxi(cj - 1, 0), mini(cj + 2, vh)):
				for di in range(maxi(ci - 1, 0), mini(ci + 2, vw)):
					if blur[dj * vw + di] > 0.0:
						near = true
						break
				if near:
					break
			if not near:
				continue
			var wx := (_vn(x / 14.0, y / 14.0, s0) - 0.5) * 2.0 * WARP_A + (_vn(x / 5.5, y / 5.5, s0 + 5) - 0.5) * 2.0 * WARP_B
			var wy := (_vn(x / 14.0 + 31.0, y / 14.0, s0 + 11) - 0.5) * 2.0 * WARP_A + (_vn(x / 5.5, y / 5.5 + 17.0, s0 + 17) - 0.5) * 2.0 * WARP_B
			data[ty * w + tx] = clampi(roundi(_cells(x + wx, y + wy) * 85.0), 0, 255)


## The blurred cells' density (0-3) at (x, y) metres, bilinear between cell centres.
func _cells(x: float, y: float) -> float:
	var gx := clampf(x / 4.0 - 0.5, 0.0, float(vw - 1))
	var gy := clampf(y / 4.0 - 0.5, 0.0, float(vh - 1))
	var x0 := mini(int(gx), maxi(vw - 2, 0))
	var y0 := mini(int(gy), maxi(vh - 2, 0))
	var fx := gx - x0
	var fy := gy - y0
	var x1 := mini(x0 + 1, vw - 1)
	var y1 := mini(y0 + 1, vh - 1)
	return lerpf(lerpf(blur[y0 * vw + x0], blur[y0 * vw + x1], fx), lerpf(blur[y1 * vw + x0], blur[y1 * vw + x1], fx), fy)


## The drawn density (0-3) at (x, y) metres: the texture the shader reads, bilinear (texel centres at STEP (i + 0.5)).
func at(x: float, y: float) -> float:
	if not any_wood:
		return 0.0
	var gx := clampf(x / STEP - 0.5, 0.0, float(w - 1))
	var gy := clampf(y / STEP - 0.5, 0.0, float(h - 1))
	var x0 := mini(int(gx), maxi(w - 2, 0))
	var y0 := mini(int(gy), maxi(h - 2, 0))
	var fx := gx - x0
	var fy := gy - y0
	var x1 := mini(x0 + 1, w - 1)
	var y1 := mini(y0 + 1, h - 1)
	var v := lerpf(lerpf(data[y0 * w + x0], data[y0 * w + x1], fx), lerpf(data[y1 * w + x0], data[y1 * w + x1], fx), fy)
	return v / 85.0


func image() -> Image:
	return Image.create_from_data(w, h, false, Image.FORMAT_R8, data)
