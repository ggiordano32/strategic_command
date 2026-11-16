extends Sprite2D
## The settlement's streets on the battle map (view only): the sim's own street segments (gate to plaza, the
## main streets, the lanes) as wide strips and the lanes between house blocks as the free ground within a few
## metres of the footprints, painted into one texture (0.5 m cells) under the kit. Paving for Latin, Greek and
## Punic towns and colonial plazas (cobbles, a curb), packed dirt for Celtic and native ones. Nothing here
## touches the sim.

const MapGen := preload("res://sim/mapgen.gd")
const BoardView := preload("res://game/board_view.gd")
const Ground2 := preload("res://game/ground2.gd")

const CELL := 0.5
const LANE_GROW := 3.0      # metres: a lane runs this far from the houses' footprints
const MARGIN := 6.0
const LANE_FEATHER := 6     # cells (3 m): a West yard fades out over this far in from its edge
const G2_TAPER_M := 5.0     # the ground pass: a street's free end narrows to a point over this far (about 3.5 m of visible taper)
const G2_FORT_REACH := 40.0  # ... a fort's ring: the texture reaches this far past its polygon (the gate path and the foot outside the walls)
const G2_PATH_M := 30.0      # ... the trodden path out of a fort's main gate
const G2_PARADE_GAP := 1.5   # ... the parade ground stops this far short of the wall
const G2_FOOT_M := 1.0      # ... the foot against a house wall: a field 1 at the wall, 0 this far out (the shader cuts it at 0.5 m)


func build(lay: Dictionary, k: float, style: int, sim = null) -> void:
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	var rects: Array = []
	for b in lay["buildings"]:
		var a: Array = b
		var shape := int(a[6]) if a.size() > 6 else MapGen.SH_RECT
		var r: Rect2
		if shape == MapGen.SH_ROUND:
			var rr := float(int(a[9]))
			r = Rect2(float(int(a[7])) - rr, float(int(a[8])) - rr, rr * 2.0, rr * 2.0)
		elif shape == MapGen.SH_QUAD:
			var mn := Vector2(1e9, 1e9)
			var mx := Vector2(-1e9, -1e9)
			for q in 4:
				var pt := Vector2(float(int(a[7 + q * 2])), float(int(a[8 + q * 2])))
				mn = mn.min(pt)
				mx = mx.max(pt)
			r = Rect2(mn, mx - mn)
		else:
			r = Rect2(float(int(a[0])), float(int(a[1])), float(int(a[2]) - int(a[0])), float(int(a[3]) - int(a[1])))
		rects.append(r)
		lo = lo.min(r.position)
		hi = hi.max(r.end)
	var segs: Array = lay.get("streets", [])
	for s in segs:
		var sw := float(int(s[4])) * 0.5
		lo = lo.min(Vector2(minf(float(int(s[0])), float(int(s[2]))) - sw, minf(float(int(s[1])), float(int(s[3]))) - sw))
		hi = hi.max(Vector2(maxf(float(int(s[0])), float(int(s[2]))) + sw, maxf(float(int(s[1])), float(int(s[3]))) + sw))
	if lo.x > hi.x:
		return
	var ag: Array = lay.get("agora", lay["plaza"])
	var ahs := float(int(ag[2]))
	lo = lo.min(Vector2(float(int(ag[0])) - ahs, float(int(ag[1])) - ahs))
	hi = hi.max(Vector2(float(int(ag[0])) + ahs, float(int(ag[1])) + ahs))
	var ring := _g2_ring(lay) if Ground2.enabled() else PackedVector2Array()
	for rp in ring:
		lo = lo.min(rp - Vector2(G2_FORT_REACH, G2_FORT_REACH))
		hi = hi.max(rp + Vector2(G2_FORT_REACH, G2_FORT_REACH))
	var org := (lo - Vector2(MARGIN, MARGIN)).floor()
	var w := int((hi.x + MARGIN - org.x) / CELL) + 1
	var h := int((hi.y + MARGIN - org.y) / CELL) + 1
	if Ground2.enabled():
		_build_g2(lay, k, style, sim, rects, segs, ag, org, w, h, ring)
		return
	var zone := PackedByteArray()
	zone.resize(w * h)
	var marked := PackedInt32Array()
	var west0 := MapGen.west_kit(lay)
	# (A West town: how deep a lane cell lies inside its yard, in cells, rounded at the corners, so the yard's
	# edge fades out over LANE_FEATHER instead of stopping at a square.)
	var depth := PackedByteArray()
	if west0:
		depth.resize(w * h)
	# Lanes: the free ground round every footprint.
	for r in rects:
		var rc := (r as Rect2).grow(LANE_GROW)
		_fill(zone, marked, w, h, org, rc, 1)
		if west0:
			_depth(depth, w, h, org, rc)
	# Main streets: the sim's segments, and the agora's square.
	for s in segs:
		var a0 := Vector2(float(int(s[0])), float(int(s[1])))
		var a1 := Vector2(float(int(s[2])), float(int(s[3])))
		var hw := float(int(s[4])) * 0.5 + 0.5
		var bb := Rect2(a0.min(a1), (a0.max(a1) - a0.min(a1))).grow(hw)
		var x0 := maxi(int((bb.position.x - org.x) / CELL), 0)
		var x1 := mini(int((bb.end.x - org.x) / CELL) + 1, w - 1)
		var y0 := maxi(int((bb.position.y - org.y) / CELL), 0)
		var y1 := mini(int((bb.end.y - org.y) / CELL) + 1, h - 1)
		var d := a1 - a0
		var l2 := maxf(d.length_squared(), 0.01)
		for cy in range(y0, y1 + 1):
			for cx in range(x0, x1 + 1):
				var p := org + Vector2((cx + 0.5) * CELL, (cy + 0.5) * CELL)
				var t := clampf((p - a0).dot(d) / l2, 0.0, 1.0)
				if p.distance_to(a0 + d * t) <= hw:
					var i := cy * w + cx
					if zone[i] == 0:
						marked.append(i)
					zone[i] = 2
	# (A West town, phase W: sandy earth streets, the plaza paved, zone 3.)
	var west := MapGen.west_kit(lay)
	# (The native lesson's ring village: a beaten-earth plaza like its streets, zone 2.)
	var wring := int(lay.get("wring", 0)) != 0
	var plz := 3 if west and not wring else 2
	_fill(zone, marked, w, h, org, Rect2(float(int(ag[0])) - ahs, float(int(ag[1])) - ahs, ahs * 2.0, ahs * 2.0), plz)
	# Paint.
	var paved := style != 3 and style != 5 and not west
	var px := PackedByteArray()
	px.resize(w * h * 4)
	for i in marked:
		var cx := i % w
		var cy := i / w
		var z := zone[i]
		if sim != null and sim.obs_on != 0:
			# What the sim says of this ground (2 m cells): a house's cells get a dark footing (men cannot go
			# there), rock, cliff, wall and sea cells no street paint at all.
			var sx := int((org.x + (cx + 0.5) * CELL) * 0.5)
			var sy := int((org.y + (cy + 0.5) * CELL) * 0.5)
			if sx >= 0 and sy >= 0 and sx < sim.ob_w and sy < sim.ob_h:
				var k0: int = sim.obs[sy * sim.ob_w + sx]
				if k0 == MapGen.C_BUILDING and (BoardView.oblique or wring):
					pass   # (the oblique view: the house stands up; its ground is the lane's, no dark footing; the native
					# lesson's village neither: its turned houses' 2 m cells showed as stepped dark squares round the roofs)
				elif k0 == MapGen.C_BUILDING:
					var nf := float((((cx * 374761393) ^ (cy * 668265263)) * 1274126177 >> 8) & 255) / 255.0
					var fo := Vector3(0.27, 0.23, 0.19) * (0.9 + 0.2 * nf)
					var oo := i * 4
					px[oo] = int(fo.x * 255.0)
					px[oo + 1] = int(fo.y * 255.0)
					px[oo + 2] = int(fo.z * 255.0)
					px[oo + 3] = 235
					continue
				elif k0 != MapGen.C_OPEN and k0 != MapGen.C_DITCH:
					continue
		var edge := false
		if cx == 0 or cy == 0 or cx == w - 1 or cy == h - 1:
			edge = true
		else:
			edge = zone[i - 1] == 0 or zone[i + 1] == 0 or zone[i - w] == 0 or zone[i + w] == 0
		var hv := 0.0
		var n := float((((cx * 374761393) ^ (cy * 668265263)) * 1274126177 >> 8) & 255) / 255.0
		var col: Vector3
		if z == 3:
			col = Vector3(0.70, 0.66, 0.58)
			var cob2 := (cx / 2 + (cy / 2 % 2)) % 3
			col *= 0.9 + 0.12 * n - (0.06 if (cx % 2 == 0 or cy % 2 == 0) else 0.0) - 0.02 * float(cob2)
			if edge:
				col *= 0.75
		elif west:
			# Streets: pale packed earth with a darker rim; the yards round the houses: bare earth, lighter and warmer
			# than the old dark squares, fading out at the edge (alpha below).
			col = Vector3(0.76, 0.69, 0.55) if z == 2 else Vector3(0.62, 0.50, 0.35)
			if wring and z == 2:
				col = Vector3(0.72, 0.60, 0.44)   # (the lesson's village: its streets and plaza the floor's earth, beaten paler)
			col *= 0.92 + 0.12 * n
			if edge and z == 2:
				col *= 0.74
		elif paved:
			col = Vector3(0.68, 0.64, 0.57) if z == 2 else Vector3(0.54, 0.49, 0.42)
			var cob := (cx / 2 + (cy / 2 % 2) * 1) % 3   # cobbles 1 m, offset rows
			col *= 0.9 + 0.14 * n - (0.07 if (cx % 2 == 0 or cy % 2 == 0) else 0.0) + hv
			col *= 1.0 - 0.025 * float(cob)
			if edge:
				col *= 0.72
		else:
			col = Vector3(0.53, 0.42, 0.30) if z == 2 else Vector3(0.48, 0.38, 0.27)
			col *= 0.88 + 0.2 * n
			if edge:
				col *= 0.9
		var al := 1.0 if z >= 2 else 0.95
		if west and z == 1:
			var t := clampf(float(depth[i]) / float(LANE_FEATHER), 0.0, 1.0)
			al = 0.8 * t * t * (3.0 - 2.0 * t) * (0.85 + 0.3 * n)
		if edge and not paved and z != 3 and not west:
			al *= 0.6
		var o := i * 4
		px[o] = clampi(int(col.x * 255.0), 0, 255)
		px[o + 1] = clampi(int(col.y * 255.0), 0, 255)
		px[o + 2] = clampi(int(col.z * 255.0), 0, 255)
		px[o + 3] = int(al * 255.0)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, px)
	texture = ImageTexture.create_from_image(img)
	centered = false
	position = org * k
	scale = Vector2.ONE * CELL * k
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if paved else CanvasItem.TEXTURE_FILTER_LINEAR


## Depth of each cell of rc in from its edge, in cells (a rounded rectangle: a square corner would show), the
## largest over the rectangles that cover it.
static func _depth(dep: PackedByteArray, w: int, h: int, org: Vector2, rc: Rect2) -> void:
	var x0 := maxi(int((rc.position.x - org.x) / CELL), 0)
	var x1 := mini(int((rc.end.x - org.x) / CELL), w - 1)
	var y0 := maxi(int((rc.position.y - org.y) / CELL), 0)
	var y1 := mini(int((rc.end.y - org.y) / CELL), h - 1)
	var rr := float(LANE_FEATHER)
	for cy in range(y0, y1 + 1):
		var dy := mini(cy - y0, y1 - cy)
		for cx in range(x0, x1 + 1):
			var dx := mini(cx - x0, x1 - cx)
			var d: float
			if dx >= LANE_FEATHER or dy >= LANE_FEATHER:
				d = float(mini(dx, dy))
			else:
				d = rr - sqrt(float((LANE_FEATHER - dx) * (LANE_FEATHER - dx) + (LANE_FEATHER - dy) * (LANE_FEATHER - dy)))
			var i := cy * w + cx
			dep[i] = maxi(dep[i], clampi(int(d), 0, 255))


static func _fill(zone: PackedByteArray, marked: PackedInt32Array, w: int, h: int, org: Vector2, rc: Rect2, val: int) -> void:
	var x0 := maxi(int((rc.position.x - org.x) / CELL), 0)
	var x1 := mini(int((rc.end.x - org.x) / CELL), w - 1)
	var y0 := maxi(int((rc.position.y - org.y) / CELL), 0)
	var y1 := mini(int((rc.end.y - org.y) / CELL), h - 1)
	for cy in range(y0, y1 + 1):
		var row := cy * w
		for cx in range(x0, x1 + 1):
			var i := row + cx
			if zone[i] == 0:
				marked.append(i)
			if zone[i] < val:
				zone[i] = val


# --------------------------------------------------------------------------------------------- the ground pass

## The ground pass's texture (game/ground2.gd; the 3D view on High): not colours but soft zone fields, one byte each, the shader
## (game/terrain3d.gdshader g2_ground) cuts at a threshold wobbled by noise. R streets (a free end tapers to a point), G the yards and
## lanes (3 m round every footprint), B the plaza (a West town's), A the foot against a house wall. Each is 0.5 at the zone's edge
## and ramps over Ground2.RAMP_M metres, computed from the distance (no blur pass). `set_meta("g2")` hands the view what the shader needs.
func _build_g2(lay: Dictionary, k: float, style: int, sim, rects: Array, segs_in: Array, ag: Array, org: Vector2, w: int, h: int, ring: PackedVector2Array) -> void:
	var t0 := Time.get_ticks_usec()
	var west := MapGen.west_kit(lay)
	var wring := int(lay.get("wring", 0)) != 0
	var paved := style != 3 and style != 5 and not west
	var ramp := Ground2.RAMP_M
	var px := PackedByteArray()
	px.resize(w * h * 4)
	# yards and feet
	for r in rects:
		var rc: Rect2 = r
		_g2_rect(px, w, h, org, rc, LANE_GROW, ramp, 1, paved)
		_g2_rect(px, w, h, org, rc, 0.5, G2_FOOT_M, 3, false)
	# streets: the sim's segments, and a fort's trodden path out of its main gate
	var gates: Array = lay.get("gates", [])
	var segs: Array = segs_in.duplicate()
	if ring.size() >= 3:
		for gd in gates:
			if int(gd.get("fort", 0)) != 0 and int(gd.get("main", 0)) != 0:
				var ga := float(int(gd["dir"])) * TAU / 1024.0
				var g0 := Vector2(float(int(gd["x"])), float(int(gd["y"])))
				var g1 := g0 + Vector2(cos(ga), sin(ga)) * G2_PATH_M
				segs.append([int(g0.x), int(g0.y), int(g1.x), int(g1.y), 3, 14])
	var agp := Vector2(float(int(ag[0])), float(int(ag[1])))
	var ahs := float(int(ag[2]))
	for si in segs.size():
		var s: Array = segs[si]
		var a0 := Vector2(float(int(s[0])), float(int(s[1])))
		var a1 := Vector2(float(int(s[2])), float(int(s[3])))
		var hw := float(int(s[4])) * 0.5 + 0.5
		var d := a1 - a0
		var seg_len := maxf(d.length(), 0.01)
		var dir := d / seg_len
		var taper := float(int(s[5])) if s.size() > 5 else G2_TAPER_M
		var free0 := _g2_free_end(a0, si, segs, gates, agp, ahs)
		var free1 := _g2_free_end(a1, si, segs, gates, agp, ahs)
		var reach := hw + ramp * 0.5 + 0.5
		var bb := Rect2(a0.min(a1), a0.max(a1) - a0.min(a1)).grow(reach)
		var x0 := maxi(int((bb.position.x - org.x) / CELL), 0)
		var x1 := mini(int((bb.end.x - org.x) / CELL) + 1, w - 1)
		var y0 := maxi(int((bb.position.y - org.y) / CELL), 0)
		var y1 := mini(int((bb.end.y - org.y) / CELL) + 1, h - 1)
		var l2 := maxf(d.length_squared(), 0.01)
		for cy in range(y0, y1 + 1):
			for cx in range(x0, x1 + 1):
				var p := org + Vector2((cx + 0.5) * CELL, (cy + 0.5) * CELL)
				var u := (p - a0).dot(dir)
				var t := clampf((p - a0).dot(d) / l2, 0.0, 1.0)
				var dist := p.distance_to(a0 + d * t)
				var f := clampf(0.5 + (hw - dist) / ramp, 0.0, 1.0)
				if f <= 0.0:
					continue
				if free0:
					f *= smoothstep(0.0, 1.0, clampf(u / taper, 0.0, 1.0))
				if free1:
					f *= smoothstep(0.0, 1.0, clampf((seg_len - u) / taper, 0.0, 1.0))
				var v := int(f * 255.0)
				var o := (cy * w + cx) * 4
				if v > px[o]:
					px[o] = v
	# the plaza: a West town's in B (zone 3), the others' a street's
	var prc := Rect2(agp.x - ahs, agp.y - ahs, ahs * 2.0, ahs * 2.0)
	if not (west and not wring):
		_g2_rect(px, w, h, org, prc, 0.0, ramp, 0, true)   # (a West town's plaza is drawn from its rectangle, not from the texture)
	# what the sim says of this ground: no paint on rock, cliff, wall and sea cells
	if sim != null and sim.obs_on != 0:
		for cy in h:
			var sy := int((org.y + (cy + 0.5) * CELL) * 0.5)
			for cx in w:
				var o := (cy * w + cx) * 4
				if (px[o] | px[o + 1] | px[o + 2] | px[o + 3]) == 0:
					continue
				var sx := int((org.x + (cx + 0.5) * CELL) * 0.5)
				if sx >= 0 and sy >= 0 and sx < sim.ob_w and sy < sim.ob_h:
					var k0: int = sim.obs[sy * sim.ob_w + sx]
					if k0 != MapGen.C_OPEN and k0 != MapGen.C_DITCH and k0 != MapGen.C_BUILDING:
						px[o] = 0
						px[o + 1] = 0
						px[o + 2] = 0
						px[o + 3] = 0
	if ring.size() >= 3 and sim != null and sim.obs_on != 0:
		_g2_fort(px, w, h, org, ring, sim)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, px)
	texture = ImageTexture.create_from_image(img)
	centered = false
	position = org * k
	scale = Vector2.ONE * CELL * k
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var st := Vector3(0.76, 0.69, 0.55)
	var yd := Vector3(0.62, 0.50, 0.35)
	if wring:
		st = Vector3(0.72, 0.60, 0.44)
	elif paved:
		st = Vector3(0.68, 0.64, 0.57)
		yd = Vector3(0.54, 0.49, 0.42)
	elif not west:
		st = Vector3(0.53, 0.42, 0.30)
		yd = Vector3(0.48, 0.38, 0.27)
	set_meta("g2", {"paved": 1.0 if paved else 0.0, "street": st, "yard": yd,
		"plaza": Vector3(agp.x, agp.y, ahs) if ((west and not wring) or paved) else Vector3.ZERO,
		"ms": float(Time.get_ticks_usec() - t0) / 1000.0})


## A soft field for one rectangle: channel `ch` of every cell within `grow` of rc takes 0.5 + (grow - d) / ramp (d the distance to the
## rectangle, 0 inside; `square`: the larger of the two axes' distances, a square corner for a paved town's lanes), as a byte, the largest over the rectangles.
static func _g2_rect(px: PackedByteArray, w: int, h: int, org: Vector2, rc: Rect2, grow: float, ramp: float, ch: int, square: bool) -> void:
	var reach := grow + ramp * 0.5
	var x0 := maxi(int((rc.position.x - reach - org.x) / CELL), 0)
	var x1 := mini(int((rc.end.x + reach - org.x) / CELL) + 1, w - 1)
	var y0 := maxi(int((rc.position.y - reach - org.y) / CELL), 0)
	var y1 := mini(int((rc.end.y + reach - org.y) / CELL) + 1, h - 1)
	for cy in range(y0, y1 + 1):
		var py := org.y + (cy + 0.5) * CELL
		var dy := maxf(maxf(rc.position.y - py, py - rc.end.y), 0.0)
		for cx in range(x0, x1 + 1):
			var pxm := org.x + (cx + 0.5) * CELL
			var dx := maxf(maxf(rc.position.x - pxm, pxm - rc.end.x), 0.0)
			var f := clampf(0.5 + (grow - (maxf(dx, dy) if square else sqrt(dx * dx + dy * dy))) / ramp, 0.0, 1.0)
			var v := int(f * 255.0)
			var o := (cy * w + cx) * 4 + ch
			if v > px[o]:
				px[o] = v


## A street's end is free (it tapers) unless it meets the plaza, a gate, or another street.
static func _g2_free_end(pt: Vector2, si: int, segs: Array, gates: Array, agp: Vector2, ahs: float) -> bool:
	if absf(pt.x - agp.x) <= ahs + 3.0 and absf(pt.y - agp.y) <= ahs + 3.0:
		return false
	for gd in gates:
		if pt.distance_to(Vector2(float(int(gd["x"])), float(int(gd["y"])))) < 8.0:
			return false
	for j in segs.size():
		if j == si:
			continue
		var s: Array = segs[j]
		var b0 := Vector2(float(int(s[0])), float(int(s[1])))
		var b1 := Vector2(float(int(s[2])), float(int(s[3])))
		var d := b1 - b0
		var t := clampf((pt - b0).dot(d) / maxf(d.length_squared(), 0.01), 0.0, 1.0)
		if pt.distance_to(b0 + d * t) < float(int(s[4])) * 0.5 + 2.0:
			return false
	return true


## A fort's ring (the citadel's trace, lay["cit"]["poly"], metres) when the settlement has one; else empty.
static func _g2_ring(lay: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cit = lay.get("cit", {})
	if not (cit is Dictionary) or int((cit as Dictionary).get("fort", 0)) == 0:
		return out
	var poly = (cit as Dictionary).get("poly", [])
	if poly.size() < 6:
		return out
	for i in poly.size() / 2:
		out.append(Vector2(float(int(poly[i * 2])), float(int(poly[i * 2 + 1]))))
	return out


static func _g2_in_ring(ring: PackedVector2Array, p: Vector2) -> bool:
	var inside := false
	var j := ring.size() - 1
	for i in ring.size():
		var a := ring[i]
		var b := ring[j]
		if (a.y > p.y) != (b.y > p.y) and p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x:
			inside = not inside
		j = i
	return inside


## A fort's ground (the ground pass): B the parade ground (the open ground inside the ring, stopping G2_PARADE_GAP short of any wall, tower, stair,
## gate, building, rock or water cell: a soft field, 0.5 at its edge), A the darker foot on the open ground against the walls, inside and outside. Both
## come from the sim's 2 m cells (a distance from them, read with bilinear weights), so the ground follows what the walls really are; neither is
## clipped by the cells (the walls and the gate cover what the paint shares with them).
func _g2_fort(px: PackedByteArray, w: int, h: int, org: Vector2, ring: PackedVector2Array, sim) -> void:
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for p in ring:
		lo = lo.min(p)
		hi = hi.max(p)
	lo -= Vector2(14.0, 14.0)
	hi += Vector2(14.0, 14.0)
	var ox0 := maxi(int(lo.x / 2.0), 0)
	var oy0 := maxi(int(lo.y / 2.0), 0)
	var ox1 := mini(int(hi.x / 2.0), sim.ob_w - 1)
	var oy1 := mini(int(hi.y / 2.0), sim.ob_h - 1)
	var gw := ox1 - ox0 + 1
	var gh := oy1 - oy0 + 1
	if gw < 2 or gh < 2:
		return
	var wall := PackedByteArray()   # 1: a wall-ish cell (the foot), 2: any other blocking cell (the parade)
	wall.resize(gw * gh)
	for j in gh:
		for i in gw:
			var kk: int = sim.obs[(oy0 + j) * sim.ob_w + ox0 + i]
			if kk == MapGen.C_WALL or kk == MapGen.C_WALK or kk == MapGen.C_TOWER or kk == MapGen.C_STAIR or (kk >= MapGen.C_GATE and kk < MapGen.C_GATE + 5):
				wall[j * gw + i] = 1
			elif kk == MapGen.C_BUILDING or kk == MapGen.C_WATER or kk == MapGen.C_ROCK or kk == MapGen.C_CLIFF:
				wall[j * gw + i] = 2
	var dw := PackedFloat32Array()   # metres from a cell's centre to the nearest wall cell's edge
	var dp := PackedFloat32Array()   # ... to the nearest blocking cell's edge
	dw.resize(gw * gh)
	dp.resize(gw * gh)
	for j in gh:
		for i in gw:
			var bw := 9.0
			var bp := 9.0
			for dj in range(-4, 5):
				var nj := j + dj
				if nj < 0 or nj >= gh:
					continue
				for di in range(-4, 5):
					var ni := i + di
					if ni < 0 or ni >= gw:
						continue
					var wv := wall[nj * gw + ni]
					if wv == 0:
						continue
					var dd := maxf(sqrt(float(di * di + dj * dj)) * 2.0 - 1.0, 0.0)
					bp = minf(bp, dd)
					if wv == 1:
						bw = minf(bw, dd)
			dw[j * gw + i] = bw
			dp[j * gw + i] = bp
	var ramp := Ground2.RAMP_M
	var x0 := maxi(int((lo.x - org.x) / CELL), 0)
	var x1 := mini(int((hi.x - org.x) / CELL), w - 1)
	var y0 := maxi(int((lo.y - org.y) / CELL), 0)
	var y1 := mini(int((hi.y - org.y) / CELL), h - 1)
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			var p := org + Vector2((cx + 0.5) * CELL, (cy + 0.5) * CELL)
			# bilinear over the 2 m cells' centres
			var fx := clampf(p.x / 2.0 - 0.5 - float(ox0), 0.0, float(gw - 1) - 0.001)
			var fy := clampf(p.y / 2.0 - 0.5 - float(oy0), 0.0, float(gh - 1) - 0.001)
			var ix := int(fx)
			var iy := int(fy)
			var tx := fx - float(ix)
			var ty := fy - float(iy)
			var i00 := iy * gw + ix
			var vw_ := lerpf(lerpf(dw[i00], dw[i00 + 1], tx), lerpf(dw[i00 + gw], dw[i00 + gw + 1], tx), ty)
			var vp_ := lerpf(lerpf(dp[i00], dp[i00 + 1], tx), lerpf(dp[i00 + gw], dp[i00 + gw + 1], tx), ty)
			var o := (cy * w + cx) * 4
			var foot := clampf(0.5 + (0.9 - vw_) / G2_FOOT_M, 0.0, 1.0)
			var v := int(foot * 255.0)
			if v > px[o + 3]:
				px[o + 3] = v
			if _g2_in_ring(ring, p):
				var par := clampf(0.5 + (vp_ - G2_PARADE_GAP) / ramp, 0.0, 1.0)
				px[o + 2] = int(par * 255.0)
