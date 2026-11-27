extends RefCounted
## Where a pointer position becomes a fleet destination (view side only; the order sent is an ordinary fmove / voyage to a cell).
## The coast the player sees is drawn from polygons (MapGeo.on_land), not from the grid's cells, so a tap on drawn water may sit
## on a land cell or on other water. plan() answers {cell, kind, snapped[, why]}: kind "sea" (sail to cell), "land" (the tapped
## land cell; a loaded fleet lands), "none" (why: "no_army" | "no_water" | "" nothing to say).

const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const MapGeo := preload("res://game/campaign/map_geo.gd")

const SNAP_WATER := 5.0   # OLD (20 px) cells, x CGrid.s() in use (the same map distance on the finer grid): drawn water on a non-sea cell sails to the nearest open-sea cell this near (2026-11-25: was 3.5; water with none this near is a lagoon the rules do not sail)
const SNAP_LAND := 1.5    # old cells, x CGrid.s(): drawn land tapped with an empty fleet means the open sea this near
const SNAP_SHORE := 4.0   # old cells, x CGrid.s(): drawn land over a sea or an unclaimed cell: the nearest land cell this near is the one tapped (2026-11-25: was 1.5, sea cells only)
const WHY_WATER := "Ships cannot reach that water."


static func _cell_at(p: Vector2) -> int:
	var px := float(CGrid.cell_px())
	return CGrid.at(int(floor(p.x / px)), int(floor(p.y / px)))


## The cell whose centre is nearest map point p within `reach` cells, among those `want` accepts (Callable(cell) -> bool); ties
## to the lowest cell index; -1 none.
static func nearest(p: Vector2, reach: float, want: Callable) -> int:
	var px := float(CGrid.cell_px())
	var r := int(ceil(reach)) + 1
	var cx0 := int(floor(p.x / px))
	var cy0 := int(floor(p.y / px))
	var best := -1
	var bd := reach * px * reach * px
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := CGrid.at(cx0 + dx, cy0 + dy)
			if c < 0 or not want.call(c):
				continue
			var d := p.distance_squared_to(Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px))
			if d < bd or (d == bd and best >= 0 and c < best):
				bd = d
				best = c
	return best


static func _sea(c: int) -> bool:
	return CFleet.is_sea(c)


static func _land(c: int) -> bool:
	return not CFleet.is_sea(c) and CGrid.passable(c)


static func plan(p: Vector2, loaded: bool) -> Dictionary:
	var c := _cell_at(p)
	if c < 0:
		return {"cell": -1, "kind": "none", "snapped": false, "why": ""}
	var sea := CFleet.is_sea(c)
	if not MapGeo.on_land(p):
		if sea:
			return {"cell": c, "kind": "sea", "snapped": false}
		var s := nearest(p, SNAP_WATER * float(CGrid.s()), _sea)
		if s >= 0:
			return {"cell": s, "kind": "sea", "snapped": true}
		return {"cell": -1, "kind": "none", "snapped": false, "why": "no_water", "msg": WHY_WATER}
	# drawn land
	if loaded:
		var lc := c
		if sea or not CGrid.passable(c):
			lc = nearest(p, SNAP_SHORE * float(CGrid.s()), _land)
			if lc < 0:
				if sea:
					return {"cell": c, "kind": "sea", "snapped": false}
				return {"cell": -1, "kind": "none", "snapped": false, "why": ""}
		if CGrid.passable(lc) and not CFleet.is_sea(lc):
			return {"cell": lc, "kind": "land", "snapped": lc != c}
		return {"cell": -1, "kind": "none", "snapped": false, "why": ""}
	var s2 := nearest(p, SNAP_LAND * float(CGrid.s()), _sea)
	if s2 >= 0:
		return {"cell": s2, "kind": "sea", "snapped": s2 != c}
	if not sea and CGrid.passable(c):
		return {"cell": c, "kind": "none", "snapped": false, "why": "no_army", "msg": "No army aboard: board one first (tap the sea to sail empty)."}
	return {"cell": -1, "kind": "none", "snapped": false, "why": ""}
