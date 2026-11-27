extends SceneTree
## godot --headless --script res://tools/map_agree.gd -- --pack=west [--out=path.md]
## (2026-11-25) Audit of the rules grid's ports and lanes against the painted towns: for every region the painted
## town's position (Geo.site), its SITE / PORT / CAMP cells, harbour and dock, the distance in old (20 px) cells from the town to
## its port and whether the port lies on the town's own painted landmass (a flood fill of the painted land from the
## town reaches within one cell of the port cell's centre); for every sea lane, exit and trade lane where its drawn
## ends fall against the ports of the towns it names. Reads the cell size from the grid; no literal 20.
const Audit := preload("res://tools/grid_audit.gd")
const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CLanes := preload("res://campaign/clanes.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const Minis := preload("res://game/campaign/minis_layer.gd")
const TownPlan := preload("res://game/campaign/town_plan.gd")
const CState := preload("res://campaign/cstate.gd")

const LANE_LAND := 1.5  # old (20 px) cells: a drawn lane over painted land farther than this from both its ends is a mismatch
const LANE_RUN := 1.5   # old (20 px) cells: the longest stretch of a drawn lane over painted land the tests allow (capes and islets its grid cells call sea)
const NEAR := 3.0      # old (20 px) cells: a port farther than this from its painted town is a mismatch
## (2026-11-26) Regions whose port may lie farther than NEAR from the painted town (old cells), used by the PORT, LANE
## end and DRAWN LANE checks of that region only. etruria: Arretium is an inland town; the painted coast is about 65 px
## from it, so its port is 3.5 old cells away and that is the truth of the map (the 20 px grid passed only because its
## coarse coast cell reached into the sea). No other region gets an entry.
const NEAR_AT := {"etruria": 3.6}


## The distance (old cells) region r's port and lane ends may lie from its painted town.
static func near_of(r: int) -> float:
	if r < 0:
		return NEAR
	return float(NEAR_AT.get(str(CData.REGIONS[r]["key"]), NEAR))
var pack := "west"
var out_path := ""


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			out_path = a.get_slice("=", 1)
	CData.use_pack(pack)
	Geo.use_pack(pack)
	var lines := report(pack)
	print("\n".join(lines))
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
	quit(0)


static func cpt(c: int) -> Vector2:
	var px := float(CGrid.cell_px())
	return Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)


static func xy(c: int) -> String:
	return "-" if c < 0 else "%d,%d" % [CGrid.cx(c), CGrid.cy(c)]


## The painted land cells (mask pixels) connected to map point p, as a byte mask the size of pm's.
static func landmass(pm: Dictionary, p: Vector2) -> PackedByteArray:
	var mw := int(pm["w"])
	var mh := int(pm["h"])
	var mask: PackedByteArray = pm["mask"]
	var seen := PackedByteArray()
	seen.resize(mw * mh)
	var sx := clampi(int(p.x / Audit.STEP), 0, mw - 1)
	var sy := clampi(int(p.y / Audit.STEP), 0, mh - 1)
	# start from the nearest land pixel within 12 px
	var start := -1
	var bd := 1 << 30
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			var x := sx + dx
			var y := sy + dy
			if x >= 0 and y >= 0 and x < mw and y < mh and mask[y * mw + x] != 0 and dx * dx + dy * dy < bd:
				bd = dx * dx + dy * dy
				start = y * mw + x
	if start < 0:
		return seen
	var stack: Array[int] = [start]
	seen[start] = 1
	while not stack.is_empty():
		var u: int = stack.pop_back()
		var ux := u % mw
		var uy := u / mw
		for k in 4:
			var vx := ux + CGrid.DX[k * 2]
			var vy := uy + CGrid.DY[k * 2]
			if vx < 0 or vy < 0 or vx >= mw or vy >= mh:
				continue
			var v := vy * mw + vx
			if mask[v] != 0 and seen[v] == 0:
				seen[v] = 1
				stack.append(v)
	return seen


## Is there landmass land within `rad` px of map point p.
static func near_land(pm: Dictionary, lm: PackedByteArray, p: Vector2, rad: float) -> bool:
	var mw := int(pm["w"])
	var mh := int(pm["h"])
	var r := int(ceil(rad / Audit.STEP))
	var cx := int(p.x / Audit.STEP)
	var cy := int(p.y / Audit.STEP)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x := cx + dx
			var y := cy + dy
			if x >= 0 and y >= 0 and x < mw and y < mh and lm[y * mw + x] != 0 and float(dx * dx + dy * dy) * Audit.STEP * Audit.STEP <= rad * rad:
				return true
	return false


## The mismatches the tests hold to none (set by report): ports, sites, docks, harbours, lane ends, fleet spots, long runs over land.
static var last_hard: Array = []


static func report(pk: String) -> Array:
	var pm := Audit.painted_mask()
	var px := float(CGrid.cell_px())
	var opx := px * CGrid.s()   # distances are reported and judged in old (20 px) cells: the same map distance at any cell size
	var lines: Array = []
	var bad: Array = []
	last_hard = []
	lines.append("## %s: %d x %d cells of %d px" % [pk, CGrid.width(), CGrid.height(), CGrid.cell_px()])
	lines.append("")
	lines.append("### regions: painted town (map px), SITE, PORT, CAMP, harbour, dock; port distance from the town in cells; port on the town's own painted coast")
	lines.append("| region | town px | SITE | PORT | CAMP | harbour | dock | town-PORT cells | PORT own coast | dock water |")
	lines.append("|---|---|---|---|---|---|---|---|---|---|")
	var lms: Array = []
	for r in CData.region_count():
		var key: String = CData.REGIONS[r]["key"]
		var tp := Geo.site(r)
		var lm := landmass(pm, tp)
		lms.append(lm)
		var pc := CGrid.port(r)
		var dist := -1.0
		var own := "-"
		if pc >= 0:
			dist = tp.distance_to(cpt(pc)) / opx
			own = "yes" if near_land(pm, lm, cpt(pc), opx) else "NO"   # (within one old cell: the same map radius at any cell size)
		var dk := CFleet.dock(r)
		var dw := "-"
		if dk >= 0:
			dw = "yes" if not Audit.land_at(pm, cpt(dk)) else "LAND"
		lines.append("| %s | %d,%d | %s | %s | %s | %s | %s | %s | %s | %s |" % [key, int(tp.x), int(tp.y), xy(CGrid.site(r)), xy(pc), xy(CGrid.camp(r)), xy(CFleet.harbour(r)), xy(dk), "-" if pc < 0 else "%.1f" % dist, own, dw])
		if pc >= 0 and (dist > near_of(r) or own == "NO"):
			bad.append("PORT %s: %.1f cells from its town, own coast %s" % [key, dist, own])
		if dk >= 0 and dw == "LAND":
			bad.append("DOCK %s: dock cell %s centre is painted land" % [key, xy(dk)])
		# the town itself against its SITE cell
		var sd := tp.distance_to(cpt(CGrid.site(r))) / opx
		if sd > NEAR:
			bad.append("SITE %s: SITE cell %.1f cells from its painted town" % [key, sd])
	lines.append("")
	lines.append("### lanes: drawn ends (the lane's first / last cell and the first / last sea cell) against the towns they name")
	lines.append("| lane | kind | end a cell | a: cells from town a | a: cells from port a | end b cell | b: cells from town b | b: cells from port b | route cells |")
	lines.append("|---|---|---|---|---|---|---|---|---|")
	for id in CLanes.total():
		var e := CLanes.ends(id)
		var ra: int = e[0]
		var rb: int = e[1]
		var cells := CLanes.cells_of(id)
		var nm := CLanes.lane_name(id)
		if cells.is_empty():
			lines.append("| %s | %s | EMPTY | | | | | | 0 |" % [nm, "exit" if CLanes.is_exit(id) else "lane"])
			bad.append("LANE %s: no route" % nm)
			continue
		var ca := cells[0]
		var cb := cells[cells.size() - 1]
		var da := Geo.site(ra).distance_to(cpt(ca)) / opx
		var dpa := cpt(CGrid.port(ra)).distance_to(cpt(ca)) / opx
		var sdb := "-"
		var sdp := "-"
		if rb >= 0:
			var db := Geo.site(rb).distance_to(cpt(cb)) / opx
			var dpb := cpt(CGrid.port(rb)).distance_to(cpt(cb)) / opx
			sdb = "%.1f" % db
			sdp = "%.1f" % dpb
			if db > near_of(rb):
				bad.append("LANE %s: end at %s is %.1f cells from %s" % [nm, xy(cb), db, CData.REGIONS[rb]["city"]])
		if da > near_of(ra):
			bad.append("LANE %s: end at %s is %.1f cells from %s" % [nm, xy(ca), da, CData.REGIONS[ra]["city"]])
		lines.append("| %s | %s | %s | %.1f | %.1f | %s | %s | %s | %d |" % [nm, "exit" if CLanes.is_exit(id) else "lane", xy(ca), da, dpa, xy(cb), sdb, sdp, cells.size()])
	lines.append("")
	lines.append("### drawn lanes (MapView.lane_poly, the smoothed curve): end points against the towns, and samples over painted land away from both ends")
	lines.append("| lane | start from town a (cells) | end from town b (cells) | samples | on painted land | longest land run (cells) |")
	lines.append("|---|---|---|---|---|---|")
	MapView._sync_gen()
	MapView._build_lanes()
	for id in CLanes.total():
		var poly := MapView.lane_poly(id)
		if poly.size() < 2:
			continue
		var e2 := CLanes.ends(id)
		var nm2 := CLanes.lane_name(id)
		var d0 := poly[0].distance_to(Geo.site(int(e2[0]))) / opx
		var d1 := (poly[poly.size() - 1].distance_to(Geo.site(int(e2[1]))) / opx) if int(e2[1]) >= 0 else -1.0
		var ns := 0
		var nl := 0
		var run := 0.0
		var best_run := 0.0
		for i in poly.size():
			var q: Vector2 = poly[i]
			if q.distance_to(poly[0]) < LANE_LAND * opx or q.distance_to(poly[poly.size() - 1]) < LANE_LAND * opx:
				continue
			ns += 1
			if Audit.land_at(pm, q):
				nl += 1
				run += 4.0
				best_run = maxf(best_run, run)
			else:
				run = 0.0
		lines.append("| %s | %.1f | %s | %d | %d | %.1f |" % [nm2, d0, "-" if d1 < 0.0 else "%.1f" % d1, ns, nl, best_run / opx])
		if d0 > near_of(int(e2[0])) or d1 > near_of(int(e2[1])):
			bad.append("DRAWN LANE %s: ends %.1f / %.1f cells from its towns" % [nm2, d0, d1])
		if nl > 0:
			bad.append("DRAWN LANE %s: %d of %d samples over painted land (longest run %.1f cells)" % [nm2, nl, ns, best_run / opx])
			if best_run / opx > LANE_RUN:
				last_hard.append(bad[-1])
	lines.append("")
	lines.append("### docked fleets: where a fleet docked at a port is drawn (the town plan's water spot, else beside the model) against its dock cell and the painted town")
	lines.append("| region | dock cell | water spot px | from dock cell (cells) | from town (cells) | water spot on painted land |")
	lines.append("|---|---|---|---|---|---|")
	var st := CState.new_campaign("Audit", 11, [0], {}, [], pk)
	for r in CData.region_count():
		var dk2 := CFleet.dock(r)
		if dk2 < 0:
			continue
		var pl: Dictionary = TownPlan.plan(st, r, true)
		var w: Vector2 = pl["water"]
		if w == Vector2.ZERO:
			lines.append("| %s | %s | none: the dock cell is drawn | 0.0 | %.1f | no |" % [CData.REGIONS[r]["key"], xy(dk2), cpt(dk2).distance_to(Geo.site(r)) / opx])
			continue
		var dd2 := w.distance_to(cpt(dk2)) / opx
		if dd2 > float(Minis.SPOT_MAX_CELLS):
			w = cpt(dk2)   # (Minis.fleet_spot: a plan spot this far from the dock cell is not used: the dock cell is drawn)
			dd2 = 0.0
		var dt2 := w.distance_to(Geo.site(r)) / opx
		var onl := Audit.land_at(pm, w)
		lines.append("| %s | %s | %d,%d | %.1f | %.1f | %s |" % [CData.REGIONS[r]["key"], xy(dk2), int(w.x), int(w.y), dd2, dt2, "LAND" if onl else "no"])
		if dd2 > float(Minis.SPOT_MAX_CELLS) or onl:
			bad.append("FLEET SPOT %s: drawn %.1f cells from its dock cell %s, %.1f from the town%s" % [CData.REGIONS[r]["key"], dd2, xy(dk2), dt2, ", over painted land" if onl else ""])
	lines.append("")
	lines.append("### blockade stations (harbour cell) and docks against the painted town (cells)")
	for r in CData.region_count():
		var hb := CFleet.harbour(r)
		if hb < 0:
			continue
		var tp2 := Geo.site(r)
		var dh := tp2.distance_to(cpt(hb)) / opx
		var dd := tp2.distance_to(cpt(CFleet.dock(r))) / opx if CFleet.dock(r) >= 0 else -1.0
		lines.append("- %s: harbour %s %.1f cells, dock %s %.1f cells" % [CData.REGIONS[r]["key"], xy(hb), dh, xy(CFleet.dock(r)), dd])
		if dh > NEAR + 1.0 or dd > NEAR + 2.0:
			bad.append("HARBOUR %s: harbour %.1f / dock %.1f cells from the town" % [CData.REGIONS[r]["key"], dh, dd])
	lines.append("")
	for b in bad:
		if not str(b).begins_with("DRAWN LANE") or "cells from its towns" in str(b):
			last_hard.append(b)
	lines.append("### MISMATCHES (%d), %d of them hard (the tests hold these to none)" % [bad.size(), last_hard.size()])
	for b in bad:
		lines.append("- " + str(b))
	return lines
