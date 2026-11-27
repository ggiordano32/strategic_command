extends RefCounted
## Audit of the rules grid against the painted campaign map (2026-11-12).
## The painted land is the triangulated land and island meshes the map view
## draws (MapView.land_meshes), rasterised at STEP map px; the grid is the
## active pack's CGrid. Pure functions, no state of its own: tools/grid_audit_run.gd
## prints the report, tests/campaign_test.gd checks it.
##
## Per cell: land_pct = the share of the cell's samples on painted land
## (mainland polygons and the decoration islands), centre = the painted class
## at the cell centre (where a marker is drawn), and the grid class (sea, an
## unclaimed land, a region).
## Mismatch kinds:
##   sea_on_land  grid sea, the centre painted land (and land_pct at least HARD)
##   land_on_sea  grid land, the centre painted water (and land_pct at most 100 - HARD)
## Cells whose centre disagrees but whose land_pct is nearer the middle are
## "soft": a coast cell is half of each and the centre can fall either side.

const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const MapView := preload("res://game/campaign/map_view.gd")

const STEP := 2.0
const HARD := 50     # land_pct: a grid sea cell this much land (or a land cell this much water) is a hard mismatch


## The painted land as a byte mask (1 land) at STEP map px; {mask, w, h}.
static func painted_mask() -> Dictionary:
	var sz: Vector2 = Geo.SIZE
	var mw := int(ceil(sz.x / STEP))
	var mh := int(ceil(sz.y / STEP))
	var mask := PackedByteArray()
	mask.resize(mw * mh)
	for mesh in MapView.land_meshes(sz):
		var arr: Array = (mesh as ArrayMesh).surface_get_arrays(0)
		var vs: PackedVector2Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, ix.size(), 3):
			var a := vs[ix[t]]
			var b := vs[ix[t + 1]]
			var c := vs[ix[t + 2]]
			var x0 := maxi(int(floor(minf(a.x, minf(b.x, c.x)) / STEP)), 0)
			var x1 := mini(int(ceil(maxf(a.x, maxf(b.x, c.x)) / STEP)), mw - 1)
			var y0 := maxi(int(floor(minf(a.y, minf(b.y, c.y)) / STEP)), 0)
			var y1 := mini(int(ceil(maxf(a.y, maxf(b.y, c.y)) / STEP)), mh - 1)
			var den := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
			if absf(den) < 1e-9:
				continue
			for y in range(y0, y1 + 1):
				var py := (y + 0.5) * STEP
				for x in range(x0, x1 + 1):
					var px := (x + 0.5) * STEP
					var l1 := ((b.y - c.y) * (px - c.x) + (c.x - b.x) * (py - c.y)) / den
					var l2 := ((c.y - a.y) * (px - c.x) + (a.x - c.x) * (py - c.y)) / den
					if l1 >= 0.0 and l2 >= 0.0 and l1 + l2 <= 1.0:
						mask[y * mw + x] = 1
	return {"mask": mask, "w": mw, "h": mh}


static func land_at(pm: Dictionary, p: Vector2) -> bool:
	# (a point beyond the painted map's edge - the last grid row reaches a few px past it - takes the class of the
	# nearest painted pixel: the land the map is clipped through goes on)
	var x := clampi(int(p.x / STEP), 0, int(pm["w"]) - 1)
	var y := clampi(int(p.y / STEP), 0, int(pm["h"]) - 1)
	return (pm["mask"] as PackedByteArray)[y * int(pm["w"]) + x] != 0


## Per cell: [land_pct, centre_land (0/1)].
static func cell_stats(pm: Dictionary) -> Array:
	var w := CGrid.width()
	var h := CGrid.height()
	var px := float(CGrid.cell_px())
	var out: Array = []
	var k := int(px / STEP)
	var mw := int(pm["w"])
	var mask: PackedByteArray = pm["mask"]
	for c in w * h:
		var x0 := int(float(c % w) * px / STEP)
		var y0 := int(float(c / w) * px / STEP)
		var n := 0
		var tot := 0
		for dy in k:
			for dx in k:
				var xx := x0 + dx
				var yy := y0 + dy
				if xx < mw and yy < int(pm["h"]):
					tot += 1
					n += mask[yy * mw + xx]
		var centre := 1 if land_at(pm, Vector2((c % w + 0.5) * px, (c / w + 0.5) * px)) else 0
		out.append([n * 100 / maxi(tot, 1), centre])
	return out


## The mismatching cells: Array of [cell, kind ("sea_on_land" / "land_on_sea"), land_pct, hard (0/1)].
static func mismatches(stats: Array) -> Array:
	var out: Array = []
	for c in stats.size():
		var land_grid := CGrid.region(c) != -1
		var lp: int = stats[c][0]
		var centre: int = stats[c][1]
		if not land_grid and centre == 1:
			out.append([c, "sea_on_land", lp, 1 if lp >= HARD else 0])
		elif land_grid and centre == 0:
			out.append([c, "land_on_sea", lp, 1 if lp <= 100 - HARD else 0])
	return out


## Name of the nearest region (by settlement) and city to cell c, for cluster names.
static func nearest_name(c: int) -> String:
	var w := CGrid.width()
	var best := -1
	var bd := 1 << 30
	for r in CData.region_count():
		var s := CGrid.site(r)
		var d := (s % w - c % w) * (s % w - c % w) + (s / w - c / w) * (s / w - c / w)
		if d < bd:
			bd = d
			best = r
	return "%s (%d cells off)" % [CData.REGIONS[best]["city"], int(round(sqrt(float(bd))))]


## 8-connected clusters of mismatching cells of one kind: Array of {kind, cells, hard, name, bbox}.
static func clusters(mm: Array, hard_only: bool) -> Array:
	var w := CGrid.width()
	var by := {}
	for m in mm:
		if hard_only and int(m[3]) == 0:
			continue
		by[int(m[0])] = m
	var keys := by.keys()
	keys.sort()
	var seen := {}
	var out: Array = []
	for k in keys:
		if seen.has(k):
			continue
		var kind: String = by[k][1]
		var comp: Array = [k]
		seen[k] = 1
		var i := 0
		while i < comp.size():
			var u: int = comp[i]
			i += 1
			for d in 8:
				var q := CGrid.at(u % w + CGrid.DX[d], u / w + CGrid.DY[d])
				if q >= 0 and by.has(q) and not seen.has(q) and by[q][1] == kind:
					seen[q] = 1
					comp.append(q)
		comp.sort()
		var hard := 0
		var bb := [1 << 30, 1 << 30, -1, -1]
		for u in comp:
			hard += int(by[u][3])
			bb = [mini(bb[0], u % w), mini(bb[1], u / w), maxi(bb[2], u % w), maxi(bb[3], u / w)]
		out.append({"kind": kind, "cells": comp, "hard": hard, "name": nearest_name(comp[0]), "bbox": bb})
	out.sort_custom(func(a, b): return a["cells"].size() > b["cells"].size() or (a["cells"].size() == b["cells"].size() and a["cells"][0] < b["cells"][0]))
	return out


## Ports, lanes, stations and beaches of the active pack, for the before -> after comparison and the tests:
## {"regions": [[key, port, harbour, dock, beach, station cells, sea access]], "lanes": [[name, cells, valid]],
## "exits": [[port key, cells, valid]], "problems": [strings]}.
## Valid: every port region with a harbour has a dock (a sea cell of the open sea), a port cell on a sea lane has
## open sea beside it, a lane's route is non-empty and its inner cells are all open sea.
static func ports_report() -> Dictionary:
	const CFleet := preload("res://campaign/cfleet.gd")
	const CLanes := preload("res://campaign/clanes.gd")
	var w := CGrid.width()
	var out := {"regions": [], "lanes": [], "exits": [], "problems": []}
	var rad := 3   # CSea BLOCKADE_CELLS
	for r in CData.region_count():
		var key: String = CData.REGIONS[r]["key"]
		var hb := CFleet.harbour(r)
		var st := 0
		if hb >= 0:
			for dy in range(-rad, rad + 1):
				for dx in range(-rad, rad + 1):
					var j := CGrid.at(CGrid.cx(hb) + dx, CGrid.cy(hb) + dy)
					if j >= 0 and CLanes.is_open(j):
						st += 1
		var access := 0
		var pc := CGrid.port(r)
		if pc >= 0:
			for k in 8:
				var j := CGrid.at(CGrid.cx(pc) + CGrid.DX[k], CGrid.cy(pc) + CGrid.DY[k])
				if j >= 0 and CLanes.is_open(j):
					access += 1
		out["regions"].append([key, pc, hb, CFleet.dock(r), CFleet.beach(r), st, access])
		if hb >= 0 and (CFleet.dock(r) < 0 or st == 0):
			out["problems"].append("%s: harbour %d,%d without a dock or a blockade station" % [key, hb % w, hb / w])
		if CData.is_port(r) and pc >= 0 and access == 0:
			out["problems"].append("%s: port cell %d,%d has no open sea beside it" % [key, pc % w, pc / w])
	for i in CData.SEA_LANES.size():
		var cells := CLanes.lane(i)
		var ok := not cells.is_empty()
		for k in range(1, cells.size() - 1):
			if not CLanes.is_open(cells[k]):
				ok = false
		out["lanes"].append([CLanes.lane_name(i), cells.size(), 1 if ok else 0])
		if not ok:
			out["problems"].append("lane %s: no route over open sea" % CLanes.lane_name(i))
	for i in CData.SEA_LANE_EXITS.size():
		var cells2 := CLanes.exit_lane(i)
		var ok2 := not cells2.is_empty()
		for k in range(1, cells2.size() - 1):
			if not CLanes.is_open(cells2[k]):
				ok2 = false
		out["exits"].append([str(CData.SEA_LANE_EXITS[i][0]), cells2.size(), 1 if ok2 else 0])
		if not ok2:
			out["problems"].append("lane exit of %s: no route" % str(CData.SEA_LANE_EXITS[i][0]))
	return out


## Region borders: land cells (a region's) whose centre lies in the painted territory of another region (or of none)
## and more than one cell (cell_px) from the territory of the region the grid gives them. Array of
## [cell, grid region, painted region at the centre (-1 none), distance in map px to the grid region's territory].
static func region_mismatches() -> Array:
	var out: Array = []
	var px := float(CGrid.cell_px())
	for c in CGrid.count():
		var r := CGrid.region(c)
		if r < 0:
			continue
		var p := Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)
		var pr := Geo.region_at(p)
		if pr == r:
			continue
		var best := 1e9
		for piece in Geo.cell(r):
			var poly: PackedVector2Array = piece
			for i in poly.size():
				var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
				best = minf(best, p.distance_to(q))
		if best > px * CGrid.s():   # (one old cell: 20 map px at any cell size)
			out.append([c, r, pr, int(best)])
	return out
