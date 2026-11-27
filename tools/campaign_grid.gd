extends SceneTree
## Builds the campaign nav grid (state format 6, the continuous overworld)
## from the map geometry (game/campaign/map_geo.gd: landmass polygons and
## the regions' territories) and writes it as static data to
## campaign/data/grid_data.gd (a GDScript file of constants, so it is
## exported and loads without parsing or floats).
##   godot --headless --script res://tools/campaign_grid.gd [-- --cell=10 --check] (default 10 px since 2026-11-26)
##
## Cells are square on the map: CELL map pixels (10 = 0.1 deg of latitude, 20 before 2026-11-26 =
## 0.2 deg of latitude,
## 0.26 deg of longitude). Per cell: sea, unclaimed land (the map's phantom
## areas: impassable) or a region (by majority of 3 x 3 samples of the
## territory polygons). A cell is land when at least 2 of its 9 samples are
## on a landmass polygon (islands that are only decoration count as sea).
## Then per region: the settlement cell (the cell holding the settlement, else
## the region's nearest cell), the port cell for ports (the coastal cell of
## the region nearest the settlement, not the settlement cell itself) and a
## camp cell (a field cell away from the settlement, near the territory's
## centre). Land routes whose regions end up in different land components
## (thin isthmuses, phantom areas between them) are joined by a corridor
## along the line between their settlements (the cells taken by the nearer
## of the two regions). Every region must have cells and each landmass must
## be one connected component; the tool prints what it fixed and checks.
## Roads, rivers and hills (2026-10-09, map_geo.gd ROADS / RIVERS, real
## elevation from campaign/data/elev_data.gd): per cell a terrain override
## (hill / ridge where the cell's elevation class, tools/geo_fit.py, is
## rougher than the region's own terrain) and a road flag (every cell a road line
## runs through, 4-connected); rivers as edges: a step between two passable
## cells whose centres a river line separates is a river edge (a diagonal
## also when any orthogonal step of its 2 x 2 block is one), except at the
## crossings: each authored crossing takes its river's orthogonal step
## nearest its point (a road's step there first). Checks (the build fails):
## a river mouth reaches a sea cell (a tributary its river), every crossing
## joins two passable cells of one landmass, river edges only between
## passable cells, every road cell on land, a road crossing a river only at
## a crossing, each landmass still one component and every land route
## joined with the rivers in place.
## --pack=west: the same for another content pack (CData.use_pack /
## Geo.use_pack; reads campaign/data/<pack>_elev_data.gd, writes
## campaign/data/<pack>_grid_data.gd; the file must exist (a stub is enough
## the first time, the pack's west.gd preloads it). Default: rome.
## A pack other than Rome may leave a landmass in several land components
## when each one is reached by sea (the West's Gulf coast: New Orleans,
## Pensacola and St Augustine, cut off from Mexico by unclaimed land): every
## region's cells lie in its settlement's component and every component
## holds a port on a sea lane (_sea_split_ok). Rome keeps the strict check.
## --check: build and compare with the checked-in file (exit 1 if different).

const Geo := preload("res://game/campaign/map_geo.gd")
const CData := preload("res://campaign/cdata.gd")
const Audit := preload("res://tools/grid_audit.gd")
var Elev: GDScript
var OUT := "res://campaign/data/grid_data.gd"
## Crossings whose banks are further apart than one cell on the painted coast (the Mississippi's delta: its ferries
## joins the bird's foot to the shore two cells off).
const WIDE_CROSSINGS: Array[String] = ["Delta ferry", "Empire ferry", "Venice ferry", "Pilottown ferry"]
const SEA := "."
const WILD := ","
var cell := 10
## Old (20 px) cells per cell side (2 at 10 px): every distance or area below that was written for 20 px cells keeps
## its map size through it (the switch to 10 px cells, 2026-11-26).
var osc := 2
var pack := "rome"
var w := 0
var h := 0
var reg: PackedInt32Array = []   # -1 sea, -2 wild, else region
var mass: PackedInt32Array = []  # landmass of land cells, -1 sea
var cand_mass: PackedInt32Array = []  # landmass of a cell that is painted water at its centre but has 2 of 9 land samples
var cand_reg: PackedInt32Array = []   # ... and its region (the old rule's vote; -2 none)
var _pm: Dictionary = {}          # the painted land mask (tools/grid_audit.gd)
var speck := PackedByteArray()  # 1: a decoration island's or a sliver's cell
var _keep := {}                  # port and camp cells (a river sliver is never one of them)
var _open_m := PackedByteArray()   # the open sea (_open_cells), built when the ports are chosen
var joined: Array = []           # [cell, region] taken back as land by _reconnect (the audit's allow-list)
var terr: PackedByteArray = []   # terrain override: 0 none, 1 hill, 2 ridge
var road: PackedByteArray = []   # 1 road cell
var rmask: PackedInt32Array = [] # per cell: bit k = the step in direction k crosses a river
var cross: Array = []            # [a, b, id, kind] (a < b, orthogonal neighbours)
var _cross_key := {}             # a * n + b -> crossing id (both orders)
const DX: Array[int] = [0, 1, 1, 1, 0, -1, -1, -1]
const DY: Array[int] = [-1, -1, 0, 1, 1, 1, 0, -1]


func _init() -> void:
	var check := false
	var png := ""
	var dump := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		if a.begins_with("--cell="):
			cell = int(a.get_slice("=", 1))
		elif a == "--check":
			check = true
		elif a.begins_with("--dump="):
			dump = a.get_slice("=", 1)
		elif a.begins_with("--png="):
			png = a.get_slice("=", 1)
	if pack != "rome":
		OUT = "res://campaign/data/%s_grid_data.gd" % pack
	CData.use_pack(pack)
	Geo.use_pack(pack)
	Elev = load("res://campaign/data/elev_data.gd" if pack == "rome" else "res://campaign/data/%s_elev_data.gd" % pack)
	var text := build()
	if dump != "":
		_dump(dump)
	if text == "":
		if png != "" and rmask.size() == w * h:
			_png(png)  # what was built so far, to see what failed
		quit(1)
		return
	if check:
		var f := FileAccess.open(OUT, FileAccess.READ)
		var same := f != null and f.get_as_text() == text
		print("grid data %s the checked-in file" % ("matches" if same else "DIFFERS FROM"))
		quit(0 if same else 1)
		return
	var fo := FileAccess.open(OUT, FileAccess.WRITE)
	fo.store_string(text)
	fo.close()
	print("wrote ", OUT)
	if png != "":
		_png(png)
	quit(0)


## --dump=x0,y0,x1,y1: the built grid's cells as text (. sea, , unclaimed, a letter the region, * the centre is
## painted land), what was built even when a check failed.
func _dump(spec: String) -> void:
	var v := spec.split(",")
	var pm := Audit.painted_mask()
	for y in range(int(v[1]), int(v[3]) + 1):
		var s := "%3d " % y
		for x in range(int(v[0]), int(v[2]) + 1):
			var i := _idx(x, y)
			var ch := "." if reg[i] == -1 else ("," if reg[i] == -2 else char(65 + reg[i] % 26))
			s += " %s%s%s" % [ch, "*" if Audit.land_at(pm, Vector2((x + 0.5) * cell, (y + 0.5) * cell)) else " ", ("%02x" % rmask[i]) if rmask.size() == w * h else ""]
		print(s)
	for cr in cross:
		print("crossing ", cr, " cells ", [cr[0] % w, cr[0] / w], [cr[1] % w, cr[1] / w])


## --png=path: the grid as a picture (4 px a cell; sea blue, unclaimed grey,
## regions in their palette hue, settlements white, ports cyan, camps red).
func _png(path: String) -> void:
	var s := 8
	var img := Image.create(w * s, h * s, false, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var v := reg[_idx(x, y)]
			var col := Color(0.15, 0.3, 0.45) if v == -1 else Color(0.5, 0.5, 0.5)
			if v >= 0:
				col = Color.from_hsv(fmod(v * 0.618, 1.0), 0.45, 0.85)
			img.fill_rect(Rect2i(x * s, y * s, s, s), col)
	for i in w * h:
		var px0 := Vector2i(i % w * s, i / w * s)
		if terr[i] > 0:
			for k in s:
				if (k % 2) == 0:
					img.set_pixel(px0.x + k, px0.y + k, Color(0.25, 0.2, 0.1) if terr[i] == 1 else Color(0, 0, 0))
		if road[i] != 0:
			img.fill_rect(Rect2i(px0 + Vector2i(s / 2 - 1, s / 2 - 1), Vector2i(2, 2)), Color(0.95, 0.85, 0.3))
		if rmask[i] & 4 != 0:
			img.fill_rect(Rect2i(px0.x + s - 1, px0.y, 1, s), Color(0.1, 0.3, 1.0))
		if rmask[i] & 16 != 0:
			img.fill_rect(Rect2i(px0.x, px0.y + s - 1, s, 1), Color(0.1, 0.3, 1.0))
	for cr in cross:
		var a: int = cr[0]
		var b: int = cr[1]
		var col := Color(1, 0.2, 0.2) if int(cr[3]) == 0 else Color(0.2, 1, 0.2)
		var mid := (Vector2(a % w, a / w) + Vector2(b % w, b / w) + Vector2.ONE) * 0.5 * s
		img.fill_rect(Rect2i(Vector2i(mid) - Vector2i(1, 1), Vector2i(3, 3)), col)
	var data := load(OUT)
	for r in CData.region_count():
		for pair in [[data.SITE[r], Color.WHITE], [data.PORT[r], Color.CYAN], [data.CAMP[r], Color.RED]]:
			var c := int(pair[0])
			if c >= 0:
				img.fill_rect(Rect2i(c % w * s, c / w * s, s, s), pair[1])
	img.save_png(path)
	print("wrote ", path)


func _idx(x: int, y: int) -> int:
	return y * w + x


func build() -> String:
	osc = maxi(1, 20 / cell)
	w = int(ceil(Geo.SIZE.x / cell))
	h = int(ceil(Geo.SIZE.y / cell))
	var n := w * h
	reg.resize(n)
	mass.resize(n)
	reg.fill(-1)
	mass.fill(-1)
	speck.resize(n)
	speck.fill(0)
	var lands: Array = Geo.lands()
	var nreg := CData.region_count()
	# Region polygons with bounding boxes for quick rejection.
	var polys: Array = []
	for r in nreg:
		for piece in Geo.cell(r):
			var bb := Rect2(piece[0], Vector2.ZERO)
			for p in piece:
				bb = bb.expand(p)
			polys.append([r, piece, bb])
	var land_bb: Array = []
	for l in lands:
		var bb := Rect2(l[0], Vector2.ZERO)
		for p in l:
			bb = bb.expand(p)
		land_bb.append(bb)
	# The painting is the truth (2026-11-12): a cell is land when the PAINTED map (the land meshes the view draws,
	# tools/grid_audit.gd painted_mask) is land at its centre, where a marker stands; so a fleet on a sea cell is on
	# painted water and an army on a land cell on painted land. The 3 x 3 samples only choose the landmass and region.
	var pmask := Audit.painted_mask()
	_pm = pmask
	cand_mass.resize(n)
	cand_mass.fill(-1)
	cand_reg.resize(n)
	cand_reg.fill(-2)
	for y in h:
		for x in w:
			var votes := {}
			var mvotes := {}
			var land_n := 0
			var centre := Vector2((x + 0.5) * cell, (y + 0.5) * cell)
			var centre_land := Audit.land_at(pmask, centre)
			for sy in 3:
				for sx in 3:
					var p := Vector2((x + (sx + 0.5) / 3.0) * cell, (y + (sy + 0.5) / 3.0) * cell)
					var lm := -1
					for k in lands.size():
						if (land_bb[k] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, lands[k]):
							lm = k
							break
					if lm < 0:
						continue
					land_n += 1
					mvotes[lm] = int(mvotes.get(lm, 0)) + 1
					var rr := -2
					for pe in polys:
						if (pe[2] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, pe[1]):
							rr = int(pe[0])
							break
					votes[rr] = int(votes.get(rr, 0)) + 1
			var i := _idx(x, y)
			if not centre_land:
				if land_n >= 2:   # (the old rule's land: a candidate for reconnect(), the cells that join a split region)
					cand_mass[i] = _argmax(mvotes)
					var cb := -2
					var cbn := 0
					for rk in votes:
						if int(rk) >= 0 and (int(votes[rk]) > cbn or (int(votes[rk]) == cbn and int(rk) < cb)):
							cb = int(rk)
							cbn = int(votes[rk])
					cand_reg[i] = cb if cb >= 0 and int(CData.REGIONS[cb]["land"]) == cand_mass[i] else -2
				continue
			if land_n == 0:
				reg[i] = -2   # a decoration island (painted, in no landmass polygon): unclaimed, impassable
				speck[i] = 1
				continue
			mass[i] = _argmax(mvotes)
			# A region needs at least one sample; wild only if no region sample.
			var best := -2
			var best_n := 0
			for rk in votes:
				if int(rk) >= 0 and (int(votes[rk]) > best_n or (int(votes[rk]) == best_n and int(rk) < best)):
					best = int(rk)
					best_n = int(votes[rk])
			if best >= 0 and int(CData.REGIONS[best]["land"]) != mass[i]:
				best = -2
			reg[i] = best
	# Slivers: a land component of fewer than 4 old cells' area (the tip of a thin
	# peninsula, a tiny island next to the coast) is not playable ground.
	var comp0 := _components()
	var csize := {}
	for i in n:
		if comp0[i] >= 0:
			csize[comp0[i]] = int(csize.get(comp0[i], 0)) + 1
	var slivers := 0
	for i in n:
		if comp0[i] >= 0 and int(csize[comp0[i]]) < 4 * osc * osc:
			reg[i] = -2   # (painted land, so unclaimed and impassable, not sea: a ship does not sail over it; was sea before 2026-11-12)
			speck[i] = 1
			slivers += 1
	if slivers > 0:
		print("%d sliver cells (components under 4 old cells) made unclaimed land" % slivers)
	# Specks (2026-11-26, 10 px cells): a single cell of painted land in no landmass or of a sliver, with the sea on all
	# four sides and a landmass cell among its 8 neighbours (in a channel by a coast), is sea: a dot of paint under the grid's resolution (a rock in the Strait of Messina closed the strait
	# at 10 px). Recorded in HELD (painted land, grid sea).
	var nspeck := 0
	for i in n:
		if speck[i] == 0 or reg[i] != -2:
			continue
		var all_sea := true
		var by_land := false   # (only a speck beside a landmass cell, in a channel: one out at sea stays an island)
		for d in 8:
			var qx := i % w + DX[d]
			var qy := i / w + DY[d]
			if qx >= 0 and qy >= 0 and qx < w and qy < h and reg[_idx(qx, qy)] >= 0:
				by_land = true
		if not by_land:
			continue
		for d in range(0, 8, 2):
			var nx := i % w + DX[d]
			var ny := i / w + DY[d]
			if nx < 0 or ny < 0 or nx >= w or ny >= h or reg[_idx(nx, ny)] != -1 or speck[_idx(nx, ny)] != 0:
				all_sea = false
				break
		if all_sea:
			reg[i] = -1
			mass[i] = -1
			nspeck += 1
	if nspeck > 0:
		print("%d specks (one cell of painted land in no landmass, the sea all round) made sea" % nspeck)
	_force_sites()
	_force_roads()
	_force_crossings()
	_reconnect()
	# Checks on the geography: every settlement lies on the landmass its region
	# says, the elevation data is for this grid.
	if Elev.W != w or Elev.H != h:
		printerr("elev_data.gd is %d x %d, the grid %d x %d: run tools/geo_fit.py" % [Elev.W, Elev.H, w, h])
		return ""
	for r in nreg:
		var lk := int(CData.REGIONS[r]["land"])
		if not Geometry2D.is_point_in_polygon(Geo.site(r), lands[lk]):
			printerr("settlement of %s (%s) is not on landmass %d" % [CData.REGIONS[r]["key"], CData.REGIONS[r]["city"], lk])
			return ""
	# Every region has cells; settlements on their nearest cell.
	var sites: Array = []
	for r in nreg:
		var sp := Geo.site(r)
		var sx := clampi(int(sp.x / cell), 0, w - 1)
		var sy := clampi(int(sp.y / cell), 0, h - 1)
		var c := _nearest_of_region(r, sx, sy)
		if c < 0:
			printerr("region %s has no cell" % CData.REGIONS[r]["key"])
			return ""
		sites.append(c)
	# Corridors for land routes split across components.
	for guard in 4:
		var comp := _components()
		var fixed := 0
		for pair in CData.ROUTES:
			var a := CData.region_index(pair[0])
			var b := CData.region_index(pair[1])
			if comp[sites[a]] == comp[sites[b]]:
				continue
			fixed += _corridor(a, b, sites[a], sites[b])
			comp = _components()
		if fixed == 0:
			break
	var comp2 := _components()
	var ok := true
	for k in 8:
		var seen := {}
		for i in n:
			if reg[i] >= 0 and mass[i] == k:
				seen[comp2[i]] = 1
		if seen.size() > 1 and _sea_split_ok(comp2, k, sites, seen.size()):
			pass
		elif seen.size() > 1:
			var sizes2 := {}
			for i in n:
				if reg[i] >= 0 and mass[i] == k:
					if not sizes2.has(comp2[i]):
						sizes2[comp2[i]] = [0, i % w, i / w]
					sizes2[comp2[i]][0] += 1
			printerr("landmass %d has %d components: [cells, x, y of the first] %s" % [k, seen.size(), str(sizes2.values())])
			ok = false
	for pair in CData.ROUTES:
		var a := CData.region_index(pair[0])
		var b := CData.region_index(pair[1])
		if comp2[sites[a]] != comp2[sites[b]]:
			printerr("route %s - %s not connected" % [pair[0], pair[1]])
			ok = false
	if not ok:
		return ""
	# Ports and camps.
	var ports: Array = []
	var camps: Array = []
	for r in nreg:
		var s: int = sites[r]
		ports.append(_port(r, s) if CData.is_port(r) else -1)
		camps.append(_camp(r, s))
	for pair in CData.SEA_LANES:
		for key in pair:
			var rp := CData.region_index(key)
			if ports[rp] < 0 or not _coastal(ports[rp]) or reg[ports[rp]] != rp:
				printerr("sea lane %s - %s: the port cell of %s is not a coast cell of its region" % [pair[0], pair[1], key])
				return ""
	var counts: Array = []
	for r in nreg:
		var cnt := 0
		for i in n:
			if reg[i] == r:
				cnt += 1
		counts.append(cnt)
	print("grid %d x %d cells of %d px; land cells per region: %s" % [w, h, cell, str(counts)])
	for c in ports + camps:
		_keep[int(c)] = 1
	if not _terrain():
		return ""
	return _emit(sites, ports, camps)


## The cell holding a settlement stays land (a town on a spit or a river mouth whose cell centre is painted water):
## the baked town plans (campaign/data/town_sites_*.gd) are laid out round that cell. Recorded in `joined`.
func _force_sites() -> void:
	for r in CData.region_count():
		var sp := Geo.site(r)
		var sx := clampi(int(sp.x / cell), 0, w - 1)
		var sy := clampi(int(sp.y / cell), 0, h - 1)
		var land := int(CData.REGIONS[r]["land"])
		# the settlement cell as the old rule took it: the region's cell nearest the cell holding the settlement,
		# its near-land cells (painted water at the centre, region by the old vote) counted
		var best := -1
		var bd := 1 << 30
		for i in w * h:
			if reg[i] != r and not (reg[i] == -1 and cand_reg[i] == r and cand_mass[i] == land):
				continue
			var d := (i % w - sx) * (i % w - sx) + (i / w - sy) * (i / w - sy)
			if d < bd:
				bd = d
				best = i
		if best >= 0 and reg[best] == -1:
			reg[best] = r
			mass[best] = land
			joined.append([best, r, "settlement of %s" % CData.REGIONS[r]["key"]])


## Every cell a road line runs through is land (a road is drawn on dry ground): where the painted water is at the
## cell's centre but 2 of its 9 samples are on land (the road on a neck, into a port on a spit), the cell is land
## again, of the region the old rule gave it. Recorded in `joined`.
func _force_roads() -> void:
	var taken := 0
	for ri in Geo.ROADS.size():
		for c in Geo.line_cells(Geo.road_line(ri), float(cell), w, h):
			if reg[c] == -1 and cand_mass[c] < 0:
				# (10 px cells, 2026-11-26: a road cell over painted water with fewer than 2 of 9 samples on land, the
				# road drawn along a shore within a cell of it: the landmass of its first land neighbour, 8 in order)
				for d in 8:
					var q := _idx(clampi(c % w + DX[d], 0, w - 1), clampi(c / w + DY[d], 0, h - 1))
					if reg[q] >= 0:
						cand_mass[c] = mass[q]
						break
			if reg[c] == -1 and cand_mass[c] >= 0:
				var r := cand_reg[c]
				if r < 0:
					# (no region by the vote: the region of the road's next land cell, by the 4 neighbours in order)
					for d in range(0, 8, 2):
						var q := _idx(clampi(c % w + DX[d], 0, w - 1), clampi(c / w + DY[d], 0, h - 1))
						if reg[q] >= 0 and mass[q] == cand_mass[c]:
							r = reg[q]
							break
				reg[c] = r if r >= 0 else -2
				mass[c] = cand_mass[c]
				joined.append([c, r, "road %s" % Geo.ROADS[ri][0]])
				taken += 1
	if taken > 0:
		print("roads: %d near-land cells taken back as land" % taken)


## The cells within one of an authored river crossing (two for WIDE_CROSSINGS) (a ferry on a delta, a bridge at a coast): near-land cells
## there (painted water at the centre, 2 of 9 samples land) are land again, so the crossing keeps both its banks.
func _force_crossings() -> void:
	var taken := 0
	for vi in Geo.RIVERS.size():
		for cr in Geo.RIVERS[vi]["cross"]:
			var p := Geo.project(float(cr[2]), float(cr[3]))
			var cx := int(p.x / cell)
			var cy := int(p.y / cell)
			var rad := (2 if WIDE_CROSSINGS.has(str(cr[0])) else 1) * osc
			for dy in range(-rad, rad + 1):
				for dx in range(-rad, rad + 1):
					var x := clampi(cx + dx, 0, w - 1)
					var y := clampi(cy + dy, 0, h - 1)
					var c := _idx(x, y)
					if reg[c] != -1 or cand_mass[c] < 0:
						continue
					var r := cand_reg[c]
					if r < 0:
						for d in range(0, 8, 2):
							var q := _idx(clampi(x + DX[d], 0, w - 1), clampi(y + DY[d], 0, h - 1))
							if reg[q] >= 0 and mass[q] == cand_mass[c]:
								r = reg[q]
								break
					reg[c] = r if r >= 0 else -2
					mass[c] = cand_mass[c]
					joined.append([c, r, "crossing %s" % cr[0]])
					taken += 1
	if taken > 0:
		print("crossings: %d near-land cells taken back as land" % taken)


## A region whose cells lie in two land components of its settlement's landmass (a thin isthmus, a river delta the
## painted coast cuts at the cell centres): the cells of the shortest chain of near-land cells (painted water at the
## centre, but 2 of 9 samples on the landmass) between the pieces are land again, of that region. They are the only
## cells where the grid is land on painted water by design (`joined`).
func _reconnect() -> void:
	var nreg := CData.region_count()
	for guard in 8:
		var comp := _components()
		var sites := _site_cells()
		var changed := 0
		for r in nreg:
			var sc := comp[int(sites[r])]
			if sc < 0:
				continue
			var stray := {}
			for i in w * h:
				if reg[i] == r and comp[i] != sc:
					stray[comp[i]] = 1
			if not stray.is_empty():
				print("reconnect pass %d: %s has %d stray components" % [guard, CData.REGIONS[r]["key"], stray.size()])
			var keys := stray.keys()
			keys.sort()
			for sk in keys:
				var land := int(CData.REGIONS[r]["land"])
				var prev := PackedInt32Array()
				prev.resize(w * h)
				prev.fill(-2)
				var q: Array[int] = []
				for i in w * h:
					if reg[i] == r and comp[i] == int(sk):
						prev[i] = -1
						q.append(i)
				var qi := 0
				var goal := -1
				while qi < q.size() and goal < 0:
					var c := q[qi]
					qi += 1
					for d in range(0, 8, 2):   # (4-connected: a chain with no diagonal gaps)
						var nx := c % w + DX[d]
						var ny := c / w + DY[d]
						if nx < 0 or ny < 0 or nx >= w or ny >= h:
							continue
						var j := _idx(nx, ny)
						if prev[j] != -2:
							continue
						if reg[j] >= 0 and comp[j] == sc:
							prev[j] = c
							goal = j
							break
						if reg[j] == -1 and cand_mass[j] == land:
							prev[j] = c
							q.append(j)
				if goal < 0:
					printerr("reconnect: no chain for a piece of %s (%d cells, first %d,%d) to the settlement's component" % [CData.REGIONS[r]["key"], q.size(), q[0] % w, q[0] / w])
					continue
				var c2 := prev[goal]
				while c2 >= 0 and prev[c2] != -1:
					reg[c2] = r
					mass[c2] = land
					joined.append([c2, r, "reconnect"])
					changed += 1
					c2 = prev[c2]
		if changed == 0:
			break
	if not joined.is_empty():
		print("kept %d near-land cells as land (roads, crossings, reconnects)" % joined.size())
		for jc in joined:
			print("  joined %d,%d %s: %s" % [int(jc[0]) % w, int(jc[0]) / w, CData.REGIONS[int(jc[1])]["key"] if int(jc[1]) >= 0 else "wild", jc[2]])


## A landmass k split into several land components (pack other than Rome):
## fine when every region of k has all its cells in its settlement's
## component and every component holding region cells has a port on a sea
## lane (armies cross by sea; CGrid links the port cells).
func _sea_split_ok(comp: PackedInt32Array, k: int, sites: Array, ncomp: int) -> bool:
	if pack == "rome":
		return false
	var has_port := {}
	for r in CData.region_count():
		if int(CData.REGIONS[r]["land"]) != k:
			continue
		var sc := comp[int(sites[r])]
		for i in _cells_of(r):
			if comp[i] != sc:
				printerr("landmass %d: region %s has cells outside its settlement's land component (settlement %d,%d, a cell outside at %d,%d)" % [k, CData.REGIONS[r]["key"], int(sites[r]) % w, int(sites[r]) / w, i % w, i / w])
				return false
		if CData.is_port(r):
			has_port[sc] = 1
	for i in reg.size():
		if reg[i] >= 0 and mass[i] == k and not has_port.has(comp[i]):
			printerr("landmass %d: a land component (first cell %d, %d) has no port on a sea lane" % [k, i % w, i / w])
			return false
	print("landmass %d: %d land components, each with a port on a sea lane" % [k, ncomp])
	return true


## Cells of region r (in index order).
func _cells_of(r: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in reg.size():
		if reg[i] == r:
			out.append(i)
	return out


## Settlement cell of each region (the same rule as build()).
func _site_cells() -> Array:
	var out: Array = []
	for r in CData.region_count():
		var sp := Geo.site(r)
		out.append(_nearest_of_region(r, clampi(int(sp.x / cell), 0, w - 1), clampi(int(sp.y / cell), 0, h - 1)))
	return out


func _argmax(votes: Dictionary) -> int:
	var best := -1
	var bn := 0
	for k in votes:
		if int(votes[k]) > bn or (int(votes[k]) == bn and int(k) < best):
			best = int(k)
			bn = int(votes[k])
	return best


func _nearest_of_region(r: int, x: int, y: int) -> int:
	var best := -1
	var bd := 1 << 30
	for i in w * h:
		if reg[i] != r:
			continue
		var dx := i % w - x
		var dy := i / w - y
		var d := dx * dx + dy * dy
		if d < bd:
			bd = d
			best = i
	return best


## Same 8-connected step rule as campaign/cgrid.gd: both passable, same
## landmass; a diagonal needs one of its two orthogonal cells passable.
func _step_ok(a: int, b: int) -> bool:
	if reg[a] < 0 or reg[b] < 0 or mass[a] != mass[b]:
		return false
	var ax := a % w
	var ay := a / w
	var bx := b % w
	var by := b / w
	if ax != bx and ay != by:
		return reg[_idx(bx, ay)] >= 0 and mass[_idx(bx, ay)] == mass[a] \
			or reg[_idx(ax, by)] >= 0 and mass[_idx(ax, by)] == mass[a]
	return true


func _components() -> PackedInt32Array:
	var n := w * h
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var next := 0
	for s in n:
		if reg[s] < 0 or comp[s] >= 0:
			continue
		comp[s] = next
		var q: Array[int] = [s]
		var qi := 0
		while qi < q.size():
			var c := q[qi]
			qi += 1
			var cx := c % w
			var cy := c / w
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if dx == 0 and dy == 0:
						continue
					var nx := cx + dx
					var ny := cy + dy
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						continue
					var d := _idx(nx, ny)
					if comp[d] < 0 and _step_ok(c, d):
						comp[d] = next
						q.append(d)
		next += 1
	return comp


## Cells along the line from settlement a to b that are not passable get the
## nearer region (4-connected line, so no diagonal gaps).
func _corridor(a: int, b: int, ca: int, cb: int) -> int:
	var x0 := ca % w
	var y0 := ca / w
	var x1 := cb % w
	var y1 := cb / w
	var steps := maxi(absi(x1 - x0), absi(y1 - y0)) * 2 + 1
	var fixed := 0
	var land := int(CData.REGIONS[a]["land"])
	var py := y0
	for k in steps + 1:
		var x := x0 + (x1 - x0) * k / steps
		var y := y0 + (y1 - y0) * k / steps
		for c in [_idx(x, py), _idx(x, y)]:
			if reg[c] < 0 or mass[c] != land:
				var cx: int = c % w
				var cy: int = c / w
				var da := (cx - x0) * (cx - x0) + (cy - y0) * (cy - y0)
				var db := (cx - x1) * (cx - x1) + (cy - y1) * (cy - y1)
				reg[c] = a if da <= db else b
				mass[c] = land
				fixed += 1
		py = y
	if fixed > 0:
		print("corridor %s - %s: %d cells" % [CData.REGIONS[a]["key"], CData.REGIONS[b]["key"], fixed])
	return fixed


func _coastal(i: int) -> bool:
	var x := i % w
	var y := i / w
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := x + dx
			var ny := y + dy
			if nx < 0 or ny < 0 or nx >= w or ny >= h or reg[_idx(nx, ny)] == -1:
				return true
	return false


## The open sea as CLanes sees it (a 4-connected water of 300 cells or more; a lake or a lagoon is not).
func _open_cells() -> PackedByteArray:
	var n := w * h
	var open := PackedByteArray()
	open.resize(n)
	var seen := PackedByteArray()
	seen.resize(n)
	for c0 in n:
		if reg[c0] != -1 or seen[c0] != 0:
			continue
		var comp: Array = [c0]
		seen[c0] = 1
		var i := 0
		while i < comp.size():
			var u: int = comp[i]
			i += 1
			for k in range(0, 8, 2):
				var nx: int = u % w + DX[k]
				var ny: int = u / w + DY[k]
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var q := _idx(nx, ny)
				if reg[q] == -1 and seen[q] == 0:
					seen[q] = 1
					comp.append(q)
		if comp.size() >= 300 * osc * osc:
			for u in comp:
				open[u] = 1
	return open


## A cell of the region beside the open sea (a lake or a lagoon beside it does not count), 8 neighbours.
func _open_coast(i: int, open: PackedByteArray) -> bool:
	for d in 8:
		var nx := i % w + DX[d]
		var ny := i / w + DY[d]
		if nx >= 0 and ny >= 0 and nx < w and ny < h and open[_idx(nx, ny)] != 0:
			return true
	return false


## The port cell of region r: the coastal cell nearest the settlement (not the settlement's own cell); since 2026-11-12
## one beside the open sea when the region has any (the painted coast turns a gulf's cells into a lake that a thin
## strait joins to the sea: a port there would have no sea to sail).
func _port(r: int, s: int) -> int:
	if _open_m.size() != w * h:
		_open_m = _open_cells()
	var best := -1
	var bd := 1 << 30
	for pass_open in [true, false]:
		for i in w * h:
			if reg[i] != r or i == s or not _coastal(i):
				continue
			if pass_open and not _open_coast(i, _open_m):
				continue
			var dx := i % w - s % w
			var dy := i / w - s / w
			var d := dx * dx + dy * dy
			if d < bd:
				bd = d
				best = i
		if best >= 0:
			break
	if best < 0:
		best = s
	return best


func _camp(r: int, s: int) -> int:
	var sx := 0
	var sy := 0
	var cnt := 0
	for i in w * h:
		if reg[i] == r:
			sx += i % w
			sy += i / w
			cnt += 1
	var cxm := float(sx) / cnt
	var cym := float(sy) / cnt
	# Steps from the settlement over the region's own cells (8-connected, as an army walks): a camp is a field cell
	# a few steps away by foot, not across an inlet that the painted coast cuts into the region (2026-11-12; was the
	# Chebyshev distance, equal on open ground). Cells the walk does not reach keep the Chebyshev distance.
	var steps := {}
	steps[s] = 0
	var q: Array[int] = [s]
	var qi := 0
	while qi < q.size():
		var c := q[qi]
		qi += 1
		for d in 8:
			var nx := c % w + DX[d]
			var ny := c / w + DY[d]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var j := _idx(nx, ny)
			if reg[j] != r or steps.has(j) or not _step_ok(c, j):
				continue
			steps[j] = int(steps[c]) + 1
			q.append(j)
	# (distances and the score in old cells: the same map choice at any cell size)
	for min_d in [3, 2, 1]:
		var best := -1
		var bd := 1e9
		for i in w * h:
			if reg[i] != r:
				continue
			var cheb := maxi(absi(i % w - s % w), absi(i / w - s / w))
			var dist: int = int(steps[i]) if steps.has(i) else cheb
			if dist < min_d * osc:
				continue
			var dold := float(dist) / osc
			var d := ((i % w - cxm) * (i % w - cxm) + (i / w - cym) * (i / w - cym)) / float(osc * osc) + dold * 0.5 + maxf(dold - 3.0, 0.0) * 1.5
			if d < bd:
				bd = d
				best = i
		if best >= 0:
			return best
	return s


func _char(v: int) -> String:
	if v == -1:
		return SEA
	if v == -2:
		return WILD
	return char(65 + v) if v < 26 else char(97 + v - 26)


func _emit(sites: Array, ports: Array, camps: Array) -> String:
	var lines: Array[String] = []
	lines.append("extends RefCounted")
	lines.append("## Campaign nav grid (state format 6). GENERATED by tools/campaign_grid.gd")
	lines.append("## from game/campaign/map_geo.gd: do not edit by hand; regenerate.")
	lines.append("## ROWS: one string per row, one character per cell: \".\" sea, \",\"")
	lines.append("## unclaimed land (impassable), \"A\"-\"Z\" regions 0-25, \"a\"-\"z\" 26-51 (CData")
	lines.append("## REGIONS order). SITE / PORT / CAMP: per region the cell index (y * W + x)")
	lines.append("## of its settlement, its port (-1 none) and a field cell away from the")
	lines.append("## settlement. OVERRIDES: [cell, cost] pairs (a cost set directly; applied last).")
	lines.append("## TERRAIN: one string per row: \".\" the region's own terrain, \"h\" hill,")
	lines.append("## \"r\" ridge; upper case (\"=\" on the region's terrain, \"H\", \"R\"): also a")
	lines.append("## road cell. RIVER: [cell, mask] pairs, bit k of mask (directions N, NE,")
	lines.append("## E, SE, S, SW, W, NW) set when that step crosses a river. CROSS: [cell a,")
	lines.append("## cell b, crossing id (map_geo.gd crossings()), kind (0 ford, 1 bridge)]")
	lines.append("## per crossing: the river step a <-> b that may be taken.")
	lines.append("## HELD: the cells where the grid is land on painted water or sea on painted land at the cell's")
	lines.append("## centre on purpose (the painting is the rule: tools/grid_audit.gd): a road, a river crossing, a link that")
	lines.append("## keeps a region in one piece, a corridor between land routes, a sliver dropped, a channel that keeps a")
	lines.append("## port on the open sea. The campaign test holds the audit's mismatches to exactly this list.")
	lines.append("")
	lines.append("const CELL_PX := %d" % cell)
	lines.append("const W := %d" % w)
	lines.append("const H := %d" % h)
	lines.append("const SITE: Array[int] = %s" % str(sites))
	lines.append("const PORT: Array[int] = %s" % str(ports))
	lines.append("const CAMP: Array[int] = %s" % str(camps))
	lines.append("const OVERRIDES: Array[int] = []")
	var held: Array[int] = []
	for i in w * h:
		var cl := Audit.land_at(_pm, Vector2((i % w + 0.5) * cell, (i / w + 0.5) * cell))
		if cl != (reg[i] != -1):
			held.append(i)
	lines.append("const HELD: Array[int] = %s" % str(held))
	var rv: Array[String] = []
	for i in w * h:
		if rmask[i] != 0:
			rv.append("%d, %d" % [i, rmask[i]])
	lines.append("const RIVER: Array[int] = [%s]" % ", ".join(rv))
	var cv: Array[String] = []
	for cr in cross:
		cv.append("%d, %d, %d, %d" % cr)
	lines.append("const CROSS: Array[int] = [%s]" % ", ".join(cv))
	lines.append("const TERRAIN: Array[String] = [")
	for y in h:
		var t := ""
		for x in w:
			var i := _idx(x, y)
			t += (".hr" if road[i] == 0 else "=HR")[terr[i]]
		lines.append("\t\"%s\"," % t)
	lines.append("]")
	lines.append("const ROWS: Array[String] = [")
	for y in h:
		var s := ""
		for x in w:
			s += _char(reg[_idx(x, y)])
		lines.append("\t\"%s\"," % s)
	lines.append("]")
	return "\n".join(lines) + "\n"


# ------------------------------------------------- roads, rivers, hills ---

func _centre(i: int) -> Vector2:
	return Vector2((i % w + 0.5) * cell, (i / w + 0.5) * cell)


func _pass(i: int) -> bool:
	return i >= 0 and reg[i] >= 0


## Terrain overrides, roads, river edges and crossings, with their checks.
func _terrain() -> bool:
	var n := w * h
	var ok := true
	terr.resize(n)
	terr.fill(0)
	road.resize(n)
	road.fill(0)
	rmask.resize(n)
	rmask.fill(0)
	cross = []
	_cross_key = {}
	# Hills and ridges from the real elevation (campaign/data/elev_data.gd,
	# tools/geo_fit.py): a cell classed hill / ridge takes that kind where it
	# is rougher than its region's own terrain.
	var nh := [0, 0, 0]
	for i in n:
		if reg[i] < 0:
			continue
		var cl: int = Elev.CLASS[i / w].unicode_at(i % w) - 48
		var best := 2 if cl == 4 else (1 if cl == 3 else 0)
		if best == 0:
			continue
		var kind_t: int = CData.HILL if best == 1 else CData.RIDGE
		var own := int(CData.REGIONS[reg[i]]["terrain"])
		if int(CData.GRID_COST[kind_t]) > int(CData.GRID_COST.get(own, 10)):
			terr[i] = best
			nh[best] += 1
	# Roads.
	var chains: Array = []
	var nroad := 0
	for ri in Geo.ROADS.size():
		chains.append(Geo.line_cells(Geo.road_line(ri), float(cell), w, h))
	# Rivers: lines run on to the sea (or across the river they join).
	var lines: Array = []
	for vi in Geo.RIVERS.size():
		var line := Geo.river_line(vi)
		var into := int(Geo.RIVERS[vi]["into"])
		var d := (line[line.size() - 1] - line[line.size() - 2]).normalized()
		var p := line[line.size() - 1]
		var done := false
		for k in 60:
			if into < 0:
				var x := int(p.x / cell)
				var y := int(p.y / cell)
				if x < 0 or y < 0 or x >= w or y >= h or reg[_idx(x, y)] == -1:
					done = true
			else:
				var other: PackedVector2Array = lines[into] if into < lines.size() else Geo.river_line(into)
				for s3 in other.size() - 1:
					if Geometry2D.segment_intersects_segment(line[line.size() - 1], p, other[s3], other[s3 + 1]) != null:
						done = true
						break
			if done:
				line.append(p + d * cell * 0.5)
				break
			p += d * 5.0
		if not done:
			printerr("river %s: its mouth reaches no sea cell" % Geo.RIVERS[vi]["name"])
			ok = false
		lines.append(line)
	var bbs: Array = []
	for line in lines:
		var bb := Rect2(line[0], Vector2.ZERO)
		for q in line:
			bb = bb.expand(q)
		bbs.append(bb.grow(2.0))
	# Orthogonal edges (every pair on the grid): river index or -1.
	var e_east := PackedInt32Array()
	var e_south := PackedInt32Array()
	e_east.resize(n)
	e_south.resize(n)
	e_east.fill(-1)
	e_south.fill(-1)
	for i in n:
		var x := i % w
		var y := i / w
		if x + 1 < w:
			e_east[i] = _river_between(_centre(i), _centre(i + 1), lines, bbs)
		if y + 1 < h:
			e_south[i] = _river_between(_centre(i), _centre(i + w), lines, bbs)
	# A road along a river bank (2026-11-26, 10 px cells): a road cell cut off by the same river from both its
	# neighbours on the chain (the road and the river drawn within a cell of each other) is replaced by the cell
	# beside both neighbours on their side, so the road does not cross the river twice without a crossing.
	var swapped := 0
	for ri in chains.size():
		var cs: PackedInt32Array = chains[ri]
		# (a chain that steps over the river and straight back, a b a, drops the b a)
		var k0 := 1
		while k0 < cs.size() - 1:
			if cs[k0 - 1] == cs[k0 + 1] and _orth(cs[k0 - 1], cs[k0], e_east, e_south) >= 0:
				cs.remove_at(k0 + 1)
				cs.remove_at(k0)
				swapped += 1
			else:
				k0 += 1
		for k in range(1, cs.size() - 1):
			var a := cs[k - 1]
			var b := cs[k]
			var c := cs[k + 1]
			if absi(a - b) != 1 and absi(a - b) != w or absi(b - c) != 1 and absi(b - c) != w:
				continue
			var r1 := _orth(a, b, e_east, e_south)
			if r1 < 0 or r1 != _orth(b, c, e_east, e_south) or a % w == c % w or a / w == c / w:
				continue
			# the other corner of the 2 x 2 block of a, b, c
			var alt := _idx(a % w + c % w - b % w, a / w + c / w - b / w)
			if _pass(alt) and _orth(a, alt, e_east, e_south) < 0 and _orth(alt, c, e_east, e_south) < 0:
				cs[k] = alt
				swapped += 1
		chains[ri] = cs
	if swapped > 0:
		print("roads: %d road cells moved to the bank of their neighbours" % swapped)
	# A road ending by a town (2026-11-26, 10 px cells): a road cell within one old cell of a settlement's cell is joined
	# to it by a straight run of road cells, as the 20 px cell holding both did.
	var sites2 := _site_cells()
	for r in CData.region_count():
		var sc2 := int(sites2[r])
		# the road cells within one old cell, nearest first (chain order among equals); the first one a straight run
		# (x then y, else y then x) joins without a river edge (Mompox, on its island in the Magdalena: the nearest
		# road cell is across an arm of the river, the next one beside the town on its own bank)
		var cands: Array = []
		var on_road := false
		for ri in chains.size():
			for c in chains[ri]:
				var dd := maxi(absi(c % w - sc2 % w), absi(c / w - sc2 / w))
				if dd == 0:
					on_road = true
				if reg[c] >= 0 and dd <= osc:
					cands.append([dd, cands.size(), c])
		if on_road or cands.is_empty():
			continue
		cands.sort()
		for cand in cands:
			var best2 := int(cand[2])
			var linked := false
			for x_first in [true, false]:
				var link := PackedInt32Array([best2])
				var cx2 := best2 % w
				var cy2 := best2 / w
				while cx2 != sc2 % w or cy2 != sc2 / w:
					if (x_first or cy2 == sc2 / w) and cx2 != sc2 % w:
						cx2 += signi(sc2 % w - cx2)
					else:
						cy2 += signi(sc2 / w - cy2)
					link.append(_idx(cx2, cy2))
				var ok2 := true
				for k in range(1, link.size()):
					if not _pass(link[k]) or mass[link[k]] != mass[link[0]] or _orth(link[k - 1], link[k], e_east, e_south) >= 0:
						ok2 = false
				if ok2:
					chains.append(link)
					linked = true
					break
			if linked:
				break
	for ri in chains.size():
		for c in chains[ri]:
			if reg[c] == -1:
				printerr("road %s: cell (%d, %d) is sea" % [Geo.ROADS[ri][0], c % w, c / w])
				ok = false
			elif reg[c] >= 0 and road[c] == 0:
				road[c] = 1
				nroad += 1
	# Crossings.
	var road_step := {}  # a * n + b (a < b) -> 1: a step of a road chain
	for cs in chains:
		for k in range(1, cs.size()):
			var a := mini(cs[k - 1], cs[k])
			var b := maxi(cs[k - 1], cs[k])
			road_step[a * n + b] = 1
	var cid := 0
	for vi in Geo.RIVERS.size():
		for cr in Geo.RIVERS[vi]["cross"]:
			var p := Geo.project(float(cr[2]), float(cr[3]))
			var best := -1
			var bd := INF
			for pass_road in [true, false]:
				for i in n:
					for dk in 2:
						var j := i + 1 if dk == 0 else i + w
						var rv := e_east[i] if dk == 0 else e_south[i]
						if rv != vi or not _pass(i) or not _pass(j) or mass[i] != mass[j]:
							continue
						if pass_road and not road_step.has(i * n + j):
							continue
						if _cross_key.has(i * n + j):
							continue
						var dd := (_centre(i) + _centre(j)) * 0.5 - p
						var dist := dd.length()
						if dist > (2.0 if pass_road else 2.5) * cell * osc:
							continue
						if dist < bd - 0.001:
							bd = dist
							best = i * n + j
				if best >= 0:
					break
			if best < 0:
				printerr("crossing %s (%s): no river step near it" % [cr[0], Geo.RIVERS[vi]["name"]])
				ok = false
			else:
				var a2 := best / n
				var b2 := best % n
				cross.append([a2, b2, cid, int(cr[1])])
				_cross_key[a2 * n + b2] = cid
				_cross_key[b2 * n + a2] = cid
			cid += 1
	# The mask (passable pairs of one landmass only).
	var nedge := 0
	for i in n:
		if reg[i] < 0:
			continue
		var x := i % w
		var y := i / w
		for k in 8:
			var nx := x + DX[k]
			var ny := y + DY[k]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var j := _idx(nx, ny)
			if reg[j] < 0 or mass[j] != mass[i]:
				continue
			var hit := false
			if k % 2 == 0:
				hit = _orth(i, j, e_east, e_south) >= 0
			else:
				# Diagonal: its own line, or any orthogonal step of the 2 x 2.
				var o1 := _idx(nx, y)
				var o2 := _idx(x, ny)
				hit = _river_between(_centre(i), _centre(j), lines, bbs) >= 0 \
					or _orth(i, o1, e_east, e_south) >= 0 or _orth(o1, j, e_east, e_south) >= 0 \
					or _orth(i, o2, e_east, e_south) >= 0 or _orth(o2, j, e_east, e_south) >= 0
			if hit:
				rmask[i] |= 1 << k
				nedge += 1
	# Checks.
	for cr in cross:
		var a3: int = cr[0]
		var b3: int = cr[1]
		if not _pass(a3) or not _pass(b3) or mass[a3] != mass[b3] or absi(a3 - b3) != 1 and absi(a3 - b3) != w:
			printerr("crossing %d does not join two passable cells of one landmass" % int(cr[2]))
			ok = false
	for ri in chains.size():
		var cs: PackedInt32Array = chains[ri]
		for k in range(1, cs.size()):
			var a4 := cs[k - 1]
			var b4 := cs[k]
			if _pass(a4) and _pass(b4) and mass[a4] == mass[b4] and _orth(a4, b4, e_east, e_south) >= 0 \
					and not _cross_key.has(a4 * n + b4):
				printerr("road %s crosses the %s at (%d, %d) - (%d, %d) without a crossing" % [Geo.ROADS[ri][0] if ri < Geo.ROADS.size() else "link",
					Geo.RIVERS[_orth(a4, b4, e_east, e_south)]["name"], a4 % w, a4 / w, b4 % w, b4 / w])
				ok = false
	var comp := _components_rivers()
	# River slivers (2026-11-26, 10 px cells): a piece of land the river edges and the coast cut off, smaller than 4 old
	# cells and holding no settlement (a cell between a river mouth and the sea), is unclaimed land like any sliver.
	var rsize := {}
	for i in n:
		if comp[i] >= 0:
			rsize[comp[i]] = int(rsize.get(comp[i], 0)) + 1
	var site_comp := {}
	for sc0 in _site_cells() + _keep.keys():
		if int(sc0) >= 0 and comp[int(sc0)] >= 0:
			site_comp[comp[int(sc0)]] = 1
	var rsl := 0
	for i in n:
		if comp[i] >= 0 and int(rsize[comp[i]]) < 4 * osc * osc and not site_comp.has(comp[i]) and road[i] == 0:
			reg[i] = -2
			mass[i] = -1
			terr[i] = 0
			rsl += 1
	if rsl > 0:
		for i in n:
			if reg[i] < 0:
				rmask[i] = 0
				continue
			for k2 in 8:
				var nx2 := i % w + DX[k2]
				var ny2 := i / w + DY[k2]
				if nx2 >= 0 and ny2 >= 0 and nx2 < w and ny2 < h and reg[_idx(nx2, ny2)] < 0:
					rmask[i] &= ~(1 << k2)
		print("%d river sliver cells (cut off by a river, under 4 old cells) made unclaimed land" % rsl)
		comp = _components_rivers()
	for k in 8:
		var seen := {}
		for i in n:
			if reg[i] >= 0 and mass[i] == k:
				seen[comp[i]] = 1
		if seen.size() > 1 and _sea_split_ok(comp, k, _site_cells(), seen.size()):
			pass
		elif seen.size() > 1:
			var sizes := {}
			for i in n:
				if reg[i] >= 0 and mass[i] == k:
					if not sizes.has(comp[i]):
						sizes[comp[i]] = [0, i % w, i / w]
					sizes[comp[i]][0] += 1
			printerr("landmass %d has %d components with the rivers: [cells, x, y] %s" % [k, seen.size(), str(sizes.values())])
			ok = false
	print("terrain: %d hill, %d ridge override cells; %d road cells on %d roads; %d river steps (%d mask bits), %d crossings" % [
		nh[1], nh[2], nroad, chains.size(), nedge / 2, nedge, cross.size()])
	return ok


## River index whose line separates points a and b (the first by index), -1.
## (2026-11-26) Separates: the line crosses the segment a-b an odd number of times. A vertex exactly on the segment
## counts on one side only (half-open: on the line is the negative side), so a line that only touches the segment, or
## runs along it, or crosses it and comes back, leaves a and b on one bank. Before, any touch counted: at 10 px the
## Tagus runs along row 73's centre line west of Norba and a vertex at (306.4, 735.0) made a river step between two
## cells of the south bank, which Norba's bridge took (the real step had no crossing, so the bridge led nowhere).
func _river_between(a: Vector2, b: Vector2, lines: Array, bbs: Array) -> int:
	var sb := Rect2(a, Vector2.ZERO).expand(b)
	for vi in lines.size():
		if not (bbs[vi] as Rect2).intersects(sb):
			continue
		var line: PackedVector2Array = lines[vi]
		var hits := 0
		for k in line.size() - 1:
			var p := line[k]
			var q := line[k + 1]
			if (_orient(a, b, p) > 0.0) == (_orient(a, b, q) > 0.0):
				continue
			if _orient(p, q, a) * _orient(p, q, b) <= 0.0:
				hits += 1
		if hits % 2 == 1:
			return vi
	return -1


## Twice the signed area of the triangle o, p, q (positive: q left of o -> p).
func _orient(o: Vector2, p: Vector2, q: Vector2) -> float:
	return (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x)


## River on the orthogonal step a <-> b (-1 none).
func _orth(a: int, b: int, e_east: PackedInt32Array, e_south: PackedInt32Array) -> int:
	var lo := mini(a, b)
	var hi := maxi(a, b)
	return e_east[lo] if hi - lo == 1 else e_south[lo]


## Components over passable cells with the river edges (crossings open).
func _components_rivers() -> PackedInt32Array:
	var n := w * h
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var next := 0
	for s0 in n:
		if reg[s0] < 0 or comp[s0] >= 0:
			continue
		comp[s0] = next
		var q: Array[int] = [s0]
		var qi := 0
		while qi < q.size():
			var c := q[qi]
			qi += 1
			for k in 8:
				var nx := c % w + DX[k]
				var ny := c / w + DY[k]
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var d := _idx(nx, ny)
				if comp[d] >= 0 or not _step_ok(c, d):
					continue
				if rmask[c] & (1 << k) != 0 and not _cross_key.has(c * n + d):
					continue
				comp[d] = next
				q.append(d)
		next += 1
	return comp
