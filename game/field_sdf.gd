extends RefCounted
## The ground pass's crop fields (2026-11-16, docs/design/art_pipeline.md "The ground pass"; view only): the vegmap's B channel holds each
## field as a signed distance (not a 0 / 255 mask) and its A channel what the shader needs to draw it, so a field's edge is cut crisp (wobbled)
## at any zoom and its furrows run the way the plants' rows do. Built by game/terrain_layer.gd `_build_veg` only with Ground2.enabled().
##   B = clamp(0.5 + sd / R_M), sd the metres inside the field's edge (negative outside), 4 m cells read with linear filtering (the SDF is
##       linear across an edge, so the 0.5 crossing is exact for a straight side);
##   A = code 1 .. 248: ((swap * 4 + kind) * 31 + step) + 1; kind 0 bare plough, 1 green crop rows, 2 ripe pale crop, 3 fallow; swap 1 turns the
##       rows a quarter turn; step 0 .. 30 the rows' turn of -0.15 .. +0.15 rad (the surround's fields lie that far off the axis). A cell
##       within 8.5 m of a field has its code, so a pixel never blends two codes inside a field. Every other A is 0 (the old street / plaza value is gone).
## Two sources: the plan_surround fields (rotated rectangles, the ones the plants stand maize in; game/city_draw.gd) and the sim's own V_FIELD
## cells (axis aligned rectangles and gardens, each connected group its own field, rows along its long side).

const MapGen := preload("res://sim/mapgen.gd")

const R_M := 8.0           # B spans this many metres (0.5 at the edge): the cut is exact within +-R_M / 2
const CELL := 4.0
const ROT_SPAN := 0.15     # rad: the surround fields' own turn (city_draw.gd plan_surround)


static func _h(a: int, b: int, c: int) -> float:
	var x: int = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	x = ((x ^ (x >> 13)) * 1274126177) & 0x7FFFFFFF
	x = (x ^ (x >> 16)) & 0x7FFFFFFF
	return float(x % 100000) / 100000.0


static func _kind_of(r: float) -> int:
	return 0 if r < 0.4 else (1 if r < 0.65 else (2 if r < 0.88 else 3))


static func code(swap: int, kind: int, step: int) -> int:
	return 1 + (swap * 4 + kind) * 31 + step


## The rows' direction (rad) a code decodes to (the shader's own maths, for tests).
static func code_rot(c: int) -> float:
	var v := c - 1
	var step := v % 31
	var sk := v / 31
	return float(step) / 30.0 * ROT_SPAN * 2.0 - ROT_SPAN + (PI * 0.5 if sk >= 4 else 0.0)


## Writes B and A of `bytes` (RGBA8, vw x vh). Returns the number of cells that have a field edge value (a test's read).
static func build(bytes: PackedByteArray, vw: int, vh: int, veg: PackedByteArray, plan: Dictionary, seed_v: int, sim = null) -> int:
	var n := vw * vh
	# the sim's field cells within 5 m of a house are not drawn: the yards and lanes (game/city_streets.gd) cover that ground, and a field
	# showing through their patchy paint read as a ghost
	var blk := PackedByteArray()
	blk.resize(n)
	if sim != null and sim.obs_on != 0:
		for oy in sim.ob_h:
			for ox in sim.ob_w:
				if sim.obs[oy * sim.ob_w + ox] != MapGen.C_BUILDING:
					continue
				for vj in range(maxi((oy * 2 - 5) / 4, 0), mini((oy * 2 + 7) / 4, vh - 1) + 1):
					for vi in range(maxi((ox * 2 - 5) / 4, 0), mini((ox * 2 + 7) / 4, vw - 1) + 1):
						blk[vj * vw + vi] = 1
	var sd := PackedFloat32Array()
	sd.resize(n)
	sd.fill(-R_M * 0.5)
	var best := PackedFloat32Array()
	best.resize(n)
	best.fill(-1e9)
	var codes := PackedByteArray()
	codes.resize(n)
	var half := R_M * 0.5
	# --- the sim's own field cells: connected groups, a distance from the group's edge
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var din := PackedFloat32Array()
	din.resize(n)
	din.fill(99.0)
	var dout := PackedFloat32Array()
	dout.resize(n)
	dout.fill(99.0)
	var cells: Array = []   # mask cells, in index order
	var nc := 0
	for k in n:
		if (veg[k] & MapGen.V_FIELD) == 0 or blk[k] != 0 or comp[k] >= 0:
			continue
		var stack: Array = [k]
		comp[k] = nc
		var lo_i := k % vw
		var hi_i := lo_i
		var lo_j := k / vw
		var hi_j := lo_j
		var members: Array = []
		while stack.size() > 0:
			var q: int = stack.pop_back()
			members.append(q)
			var qi := q % vw
			var qj := q / vw
			lo_i = mini(lo_i, qi)
			hi_i = maxi(hi_i, qi)
			lo_j = mini(lo_j, qj)
			hi_j = maxi(hi_j, qj)
			for d in 4:
				var ni := qi + (1 if d == 0 else (-1 if d == 1 else 0))
				var nj := qj + (1 if d == 2 else (-1 if d == 3 else 0))
				if ni < 0 or nj < 0 or ni >= vw or nj >= vh:
					continue
				var nk := nj * vw + ni
				if (veg[nk] & MapGen.V_FIELD) != 0 and blk[nk] == 0 and comp[nk] < 0:
					comp[nk] = nc
					stack.append(nk)
		var kind := _kind_of(_h(lo_i, lo_j, seed_v))
		var cc := code(0 if (hi_i - lo_i) >= (hi_j - lo_j) else 1, kind, 15)
		for q in members:
			var qk: int = q
			cells.append(qk)
			codes[qk] = cc
			best[qk] = 0.0
		nc += 1
	for q in cells:
		var qk: int = q
		var qi := qk % vw
		var qj := qk / vw
		for dj in range(-2, 3):
			var nj := qj + dj
			if nj < 0 or nj >= vh:
				continue
			for di in range(-2, 3):
				var ni := qi + di
				if ni < 0 or ni >= vw:
					continue
				var nk := nj * vw + ni
				var dist := sqrt(float(di * di + dj * dj)) * CELL
				if comp[nk] < 0:
					# an outside cell: its distance to a field cell, and the group's code if no nearer group has claimed it
					din[qk] = minf(din[qk], dist)
					dout[nk] = minf(dout[nk], dist)
					if -dist > best[nk]:
						best[nk] = -dist
						codes[nk] = codes[qk]
	for q in cells:
		var qk: int = q
		sd[qk] = minf(din[qk] - CELL * 0.5, half) if din[qk] < 90.0 else half
	for q in cells:
		var qi: int = int(q) % vw
		var qj: int = int(q) / vw
		for dj in range(-2, 3):
			var nj := qj + dj
			if nj < 0 or nj >= vh:
				continue
			for di in range(-2, 3):
				var ni := qi + di
				if ni < 0 or ni >= vw:
					continue
				var nk := nj * vw + ni
				if comp[nk] < 0 and dout[nk] < 90.0:
					sd[nk] = maxf(sd[nk], -(dout[nk] - CELL * 0.5) if dout[nk] - CELL * 0.5 < half else -half)
	# --- the surround's fields: rotated rectangles, the exact distance
	for f in plan.get("fields", []):
		var fa: Array = f
		var w: float = fa[2]
		var h: float = fa[3]
		var rot0 := float(fa[4])
		var rot := rot0
		var swap := 0
		if h > w:
			rot += PI * 0.5
			swap = 1
			var t := w
			w = h
			h = t
		var step := clampi(int(roundf((rot0 + ROT_SPAN) / (ROT_SPAN * 2.0) * 30.0)), 0, 30)
		var cc := code(swap, clampi(int(fa[5]), 0, 3), step)
		var ctr := Vector2(float(fa[0]), float(fa[1]))
		var u := Vector2(cos(rot), sin(rot))
		var v := Vector2(-u.y, u.x)
		var reach := Vector2(absf(u.x) * w + absf(v.x) * h, absf(u.y) * w + absf(v.y) * h) * 0.5 + Vector2(9.0, 9.0)
		var i0 := maxi(int((ctr.x - reach.x) / CELL), 0)
		var i1 := mini(int((ctr.x + reach.x) / CELL) + 1, vw - 1)
		var j0 := maxi(int((ctr.y - reach.y) / CELL), 0)
		var j1 := mini(int((ctr.y + reach.y) / CELL) + 1, vh - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var p := Vector2((float(i) + 0.5) * CELL, (float(j) + 0.5) * CELL) - ctr
				var qx := absf(p.dot(u)) - w * 0.5
				var qy := absf(p.dot(v)) - h * 0.5
				var s: float
				if qx > 0.0 or qy > 0.0:
					s = -Vector2(maxf(qx, 0.0), maxf(qy, 0.0)).length()
				else:
					s = -maxf(qx, qy)
				if s < -half - 4.5:
					continue
				var k := j * vw + i
				sd[k] = maxf(sd[k], clampf(s, -half, half))
				if s > best[k]:
					best[k] = s
					codes[k] = cc
	# --- into the bytes
	var cnt := 0
	for k in n:
		var o := k * 4
		var b := int(clampf(0.5 + sd[k] / R_M, 0.0, 1.0) * 255.0 + 0.5)
		bytes[o + 2] = b
		if b > 0:
			cnt += 1
		bytes[o + 3] = codes[k]   # (the old street / plaza A is dropped: a town's streets come from its street texture with the ground pass)
	return cnt
