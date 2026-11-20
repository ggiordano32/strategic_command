extends SceneTree
## Where a tap with a fleet selected does what, along the coast (a probe, read only): the drawn coast (map_geo's land and island
## polygons) against the grid's cells (CFleet.is_sea: the open sea; other water: lakes, lagoons, cut-off inlets; land).
##   godot --headless --path . --script res://tests/sea_tap_probe.gd -- [--pack=west] [--png=FILE]
## Prints, for the band of drawn water within COAST cells of drawn land: the share of it in open-sea cells (a tap sails there), in
## land cells (an empty fleet is refused, a loaded one LANDS) and in other water (nothing happens); and the other-water bodies.

const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const MapGeo := preload("res://game/campaign/map_geo.gd")
const FleetTap := preload("res://game/campaign/fleet_tap.gd")

const S := 4          # samples a cell side
const COAST := 1.5    # the band: drawn water within this many cells of drawn land


func _initialize() -> void:
	var pack := "west"
	var png := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a.begins_with("--png="):
			png = a.get_slice("=", 1)
	CData.use_pack(pack)
	MapGeo.use_pack(pack)
	CFleet.ensure()
	var w := CGrid.width()
	var h := CGrid.height()
	var px := float(CGrid.cell_px())
	var polys: Array = MapGeo.lands() + MapGeo.islands()
	var boxes: Array = []
	for p in polys:
		var pp: PackedVector2Array = p
		var rc := Rect2(pp[0], Vector2.ZERO)
		for q in pp:
			rc = rc.expand(q)
		boxes.append(rc)
	# the drawn land, S x S samples a cell
	var sw := w * S
	var sh := h * S
	var land := PackedByteArray()
	land.resize(sw * sh)
	for sy in sh:
		for sx in sw:
			var p := Vector2((sx + 0.5) * px / S, (sy + 0.5) * px / S)
			for k in polys.size():
				if (boxes[k] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, polys[k]):
					land[sy * sw + sx] = 1
					break
	# distance of each drawn-water sample to drawn land (in samples, capped), two-pass chamfer
	var cap := int(COAST * S) + 2
	var dist := PackedInt32Array()
	dist.resize(sw * sh)
	for i in sw * sh:
		dist[i] = 0 if land[i] == 1 else 9999
	for sy in sh:
		for sx in sw:
			var i := sy * sw + sx
			if sx > 0:
				dist[i] = mini(dist[i], dist[i - 1] + 1)
			if sy > 0:
				dist[i] = mini(dist[i], dist[i - sw] + 1)
	for sy in range(sh - 1, -1, -1):
		for sx in range(sw - 1, -1, -1):
			var i := sy * sw + sx
			if sx < sw - 1:
				dist[i] = mini(dist[i], dist[i + 1] + 1)
			if sy < sh - 1:
				dist[i] = mini(dist[i], dist[i + sw] + 1)
	var n_sea := 0
	var n_other := 0
	var n_land := 0
	for c in w * h:
		if CFleet.is_sea(c):
			n_sea += 1
		elif CGrid.region(c) == -1:
			n_other += 1
		else:
			n_land += 1
	print("PACK %s grid %dx%d cell %d px: open sea %d, other water %d, land %d cells" % [pack, w, h, int(px), n_sea, n_other, n_land])
	# the coastal band of drawn water, by what the cell under it is
	var band := [0, 0, 0]   # open sea, land cell, other water
	var band1 := [0, 0, 0]  # the same within half a cell of the drawn shore
	var drawn_land_on_sea := 0
	# AFTER: what the resolver (FleetTap.plan, an empty fleet) makes of the same samples: [total, sea, none, total outside other-water cells, sea there]
	var aft0 := [0, 0, 0, 0, 0]
	var aft1 := [0, 0, 0, 0, 0]
	for sy in sh:
		for sx in sw:
			var i := sy * sw + sx
			var c := (sy / S) * w + (sx / S)
			var k := 0 if CFleet.is_sea(c) else (2 if CGrid.region(c) == -1 else 1)
			if land[i] == 1:
				if k == 0:
					drawn_land_on_sea += 1
				continue
			if dist[i] <= int(COAST * S):
				band[k] += 1
			if dist[i] <= S / 2:
				band1[k] += 1
			if dist[i] <= int(COAST * S):
				var pl := FleetTap.plan(Vector2((sx + 0.5) * px / S, (sy + 0.5) * px / S), false)
				var reach := FleetTap.nearest(Vector2((sx + 0.5) * px / S, (sy + 0.5) * px / S), 4.0, func(cc): return CFleet.is_sea(cc)) >= 0
				var tabs := [aft1] if dist[i] > S / 2 else [aft1, aft0]
				for t in tabs:
					t[0] += 1
					if pl["kind"] == "sea":
						t[1] += 1
					elif pl["kind"] == "none":
						t[2] += 1
					if reach and k != 2:
						t[3] += 1
						if pl["kind"] == "sea":
							t[4] += 1
	var tot := float(band[0] + band[1] + band[2])
	var tot1 := float(band1[0] + band1[1] + band1[2])
	print("BAND drawn water within %.1f cells of drawn land: %.0f cells' worth; in open-sea cells %.1f %%, in LAND cells %.1f %%, in other water %.1f %%" % [COAST, tot / (S * S), 100.0 * band[0] / tot, 100.0 * band[1] / tot, 100.0 * band[2] / tot])
	print("BAND0 drawn water within 0.5 cell of the drawn shore: %.0f cells' worth; open sea %.1f %%, LAND cells %.1f %%, other water %.1f %%" % [tot1 / (S * S), 100.0 * band1[0] / tot1, 100.0 * band1[1] / tot1, 100.0 * band1[2] / tot1])
	print("AFTER 0.5-cell band: sea destination %.1f %%, none %.1f %%; of the water with open sea within 4 cells and not on an other-water cell (lakes, lagoons, Pacific, far Atlantic left out): sea %.1f %%" % [100.0 * aft0[1] / aft0[0], 100.0 * aft0[2] / aft0[0], 100.0 * aft0[4] / maxf(1.0, aft0[3])])
	print("AFTER 1.5-cell band: sea destination %.1f %%, none %.1f %%; of the water with open sea within 4 cells and not on an other-water cell (lakes, lagoons, Pacific, far Atlantic left out): sea %.1f %%" % [100.0 * aft1[1] / aft1[0], 100.0 * aft1[2] / aft1[0], 100.0 * aft1[4] / maxf(1.0, aft1[3])])
	print("DRAWN LAND lying on open-sea cells: %.0f cells' worth" % [float(drawn_land_on_sea) / (S * S)])
	# the other-water bodies (4-connected), largest first, each with the nearest region's name
	var seen := PackedByteArray()
	seen.resize(w * h)
	var bodies: Array = []
	for c0 in w * h:
		if seen[c0] == 1 or CFleet.is_sea(c0) or CGrid.region(c0) != -1:
			continue
		var stack: Array[int] = [c0]
		seen[c0] = 1
		var cells: Array[int] = []
		var touches_sea := false
		while not stack.is_empty():
			var c: int = stack.pop_back()
			cells.append(c)
			for k in 8:
				var j := CGrid.at(CGrid.cx(c) + CGrid.DX[k], CGrid.cy(c) + CGrid.DY[k])
				if j < 0:
					continue
				if CFleet.is_sea(j):
					touches_sea = true
				elif CGrid.region(j) == -1 and seen[j] == 0 and k % 2 == 0:
					seen[j] = 1
					stack.append(j)
		bodies.append([cells.size(), cells[0], touches_sea])
	bodies.sort_custom(func(a, b): return a[0] > b[0])
	print("OTHER WATER bodies: %d (cells: %s)" % [bodies.size(), str(bodies.slice(0, 12).map(func(b): return b[0]))])
	for b in bodies.slice(0, 10):
		var c: int = b[1]
		var best := -1
		var bd := 1 << 30
		for r in CData.region_count():
			var d := CGrid.cheb(c, CGrid.site(r))
			if d < bd:
				bd = d
				best = r
		print("  body %d cells at (%d,%d) near %s (%d cells away)%s" % [b[0], CGrid.cx(c), CGrid.cy(c), str(CData.REGIONS[best].get("name", best)), bd, ", touches the open sea diagonally" if b[2] else ""])
	if png != "":
		var img := Image.create(sw, sh, false, Image.FORMAT_RGB8)
		for sy in sh:
			for sx in sw:
				var i := sy * sw + sx
				var c := (sy / S) * w + (sx / S)
				var k := 0 if CFleet.is_sea(c) else (2 if CGrid.region(c) == -1 else 1)
				var col := Color(0.16, 0.3, 0.5)                      # drawn water on an open-sea cell: a tap sails
				if land[i] == 1:
					col = Color(0.72, 0.68, 0.5) if k == 1 else (Color(0.95, 0.85, 0.2) if k == 0 else Color(0.6, 0.3, 0.6))   # land; drawn land on a sea cell: yellow
				elif k == 1:
					col = Color(0.9, 0.15, 0.1)                       # drawn water on a LAND cell: red
				elif k == 2:
					col = Color(0.75, 0.2, 0.85)                      # other water: magenta
				img.set_pixel(sx, sy, col)
		img.save_png(png)
		print("PNG ", png, " ", sw, "x", sh)
	quit()
