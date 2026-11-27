extends SceneTree
## Coast taps with a fleet selected (needs a window): the resolver FleetTap behind CampaignScreen._tap_fleets.
##   godot --script res://tests/sea_tap_test.gd
## West pack, a real new campaign, England's first fleet selected: drawn water over a land cell sails to the open sea beside
## it (empty or loaded), drawn land with an army aboard is a landing, drawn land beside the shore with an empty fleet sails to
## the water beside it, far inland is refused as before, a lake is refused in words, the open sea is unchanged.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const MapGeo := preload("res://game/campaign/map_geo.gd")
const FleetTap := preload("res://game/campaign/fleet_tap.gd")
const CLanes := preload("res://campaign/clanes.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const CoastProbe := preload("res://tests/coast_tap_probe.gd")
const FogView := preload("res://game/campaign/fog_view.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var failures := 0
var fid := -1
var eng := -1
var px := 20.0


func _process(_d: float) -> bool:
	if DisplayServer.get_name() == "headless":   # (the one way every window-only test says so: tools/run_tests.sh counts it as skipped)
		print("SKIP: needs a window")
		quit(0)
		return true
	frame += 1
	if frame >= 8 and not started:
		started = true
		_main()
	return false


func _check(c: bool, what: String) -> void:
	if c:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		failures += 1


func _free_at(pt: Vector2) -> bool:
	return cs.overlay.settlement_at(pt) < 0 and cs.overlay.army_at(pt) < 0 and cs.overlay.fleet_at(pt) < 0


## The last fmove order (the dictionary), {} none.
func _order() -> Dictionary:
	var o := {}
	for q in cs.orders:
		if str(q["t"]) == "fmove":
			o = q
	return o


func _tap(pt: Vector2, loaded: bool) -> Dictionary:
	cs.set_orders([])
	cs.hint.text = ""
	for stt in [cs.st, cs.ps]:
		CFleet.fleet(stt, fid)["carry"] = [CState.armies_of(cs.st, eng)[0].duplicate(true)] if loaded else []
	cs.select_fleet(fid)
	cs._tap_fleets(pt)
	return _order()


func _cell_of(o: Dictionary) -> int:
	return CGrid.at(int(o["x"]), int(o["y"]))


func _scan(want: Callable, step: float = 7.0) -> Vector2:
	var y := step
	while y < CGrid.height() * px:
		var x := step
		while x < CGrid.width() * px:
			var pt := Vector2(x, y)
			if want.call(pt):
				return pt
			x += step
		y += step
	return Vector2(-1, -1)


func _main() -> void:
	CData.use_pack("west")
	MapGeo.use_pack("west")
	px = float(CGrid.cell_px())   # (map px of a grid cell: 10 since the halving; distances below are in old cells = px * CGrid.s())
	FogView.all_seeing = true
	eng = CData.faction_index("england")
	var st := CState.new_campaign("Tap", 11, [eng], {}, [], "west")
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "sea_tap_test")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.zoom = 1.0
	cs.offset = Vector2.ZERO
	fid = int(CFleet.fleets_of(cs.st, eng)[0]["id"])
	var home := CFleet.cell(CFleet.fleet(cs.ps, fid))
	var ok_plan := func(c: int) -> bool:
		return not CFleet.plan(cs.ps, cs.f, fid, c, -1).has("why")
	# (1) drawn water over a land cell, open sea within a cell beside it
	var w1 := _scan(func(pt: Vector2) -> bool:
		var c := FleetTap.nearest(pt, 0.5, func(_c): return true)
		if MapGeo.on_land(pt) or c < 0 or CFleet.is_sea(c) or CGrid.region(c) < 0 or not _free_at(pt):
			return false
		var pl := FleetTap.plan(pt, false)
		return pl["kind"] == "sea" and pl["snapped"] and bool(ok_plan.call(int(pl["cell"]))) and \
			FleetTap.nearest(pt, 1.0, func(cc): return CFleet.is_sea(cc)) >= 0)
	_check(w1.x >= 0, "a drawn-water point on a land cell exists")
	var o := _tap(w1, false)
	var c1 := _cell_of(o) if not o.is_empty() else -1
	_check(c1 >= 0 and CFleet.is_sea(c1) and w1.distance_to(MapOverlayCell(c1)) <= 2.5 * px * CGrid.s() and ok_plan.call(c1),
		"(1) drawn water over a land cell: an fmove to an open-sea cell within 2.5 cells, accepted by CFleet.plan")
	# (2) the same with an army aboard
	o = _tap(w1, true)
	var c2 := _cell_of(o) if not o.is_empty() else -1
	_check(c2 >= 0 and CFleet.is_sea(c2), "(2) the same point with an army aboard: still a sea move, not a landing")
	# (3) drawn land, army aboard: a landing
	var landed := false
	var tries := 0
	var y := 7.0
	while not landed and tries < 400 and y < CGrid.height() * px:
		var x := 7.0
		while not landed and x < CGrid.width() * px:
			var pt := Vector2(x, y)
			x += 53.0
			if MapGeo.on_land(pt) and _free_at(pt) and FleetTap.plan(pt, true)["kind"] == "land":
				tries += 1
				o = _tap(pt, true)
				if not o.is_empty() and not CFleet.is_sea(_cell_of(o)):
					landed = true
		y += 41.0
	_check(landed, "(3) drawn land with an army aboard: a landing voyage (fmove to a land cell) as before")
	# (4) drawn land near the shore, empty: a sea move
	var w4 := _scan(func(pt: Vector2) -> bool:
		if not MapGeo.on_land(pt) or not _free_at(pt):
			return false
		var c := FleetTap.nearest(pt, 0.5, func(_c): return true)
		if c < 0 or CFleet.is_sea(c) or not CGrid.passable(c):
			return false
		var pl := FleetTap.plan(pt, false)
		return pl["kind"] == "sea" and bool(ok_plan.call(int(pl["cell"]))))
	o = _tap(w4, false) if w4.x >= 0 else {}
	var c4 := _cell_of(o) if not o.is_empty() else -1
	_check(c4 >= 0 and CFleet.is_sea(c4), "(4) drawn land beside the shore, empty fleet: a sea move to the water beside it")
	# (5) well inland, empty: the old refusal, no order
	var w5 := _scan(func(pt: Vector2) -> bool:
		if not MapGeo.on_land(pt) or not _free_at(pt):
			return false
		var c := FleetTap.nearest(pt, 0.5, func(_c): return true)
		return c >= 0 and CGrid.passable(c) and not CFleet.is_sea(c) and FleetTap.nearest(pt, 6.0, func(cc): return CFleet.is_sea(cc)) < 0, 11.0)
	o = _tap(w5, false) if w5.x >= 0 else {"x": 0, "y": 0}
	_check(w5.x >= 0 and o.is_empty() and cs.hint.text.begins_with("No army aboard: board one first"), "(5) far inland, empty fleet: refused with the old message, no order (hint: %s)" % cs.hint.text.left(30))
	# (6) a lake: other water no ship reaches
	var lake := Vector2(-1, -1)
	var mar := CGrid.at(CGrid.m(126), CGrid.m(105))   # (Lake Maracaibo, old cells 126, 105 and 4 round it)
	for dy in range(-CGrid.m(4), CGrid.m(4) + 1):
		for dx in range(-CGrid.m(4), CGrid.m(4) + 1):
			var c := CGrid.at(CGrid.m(126) + dx, CGrid.m(105) + dy)
			if c < 0 or lake.x >= 0 or CFleet.is_sea(c) or CGrid.region(c) != -1:
				continue
			var pt := Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)
			if not MapGeo.on_land(pt) and _free_at(pt) and FleetTap.plan(pt, false)["kind"] == "none":
				lake = pt
	_check(lake.x >= 0 and mar >= 0, "a Lake Maracaibo point no ship reaches exists")
	o = _tap(lake, false) if lake.x >= 0 else {"x": 0, "y": 0}
	_check(o.is_empty() and cs.hint.text == "Ships cannot reach that water.", "(6) Lake Maracaibo: no order, flash '%s'" % cs.hint.text)
	# (7) a plain open-sea tap
	var w7 := _scan(func(pt: Vector2) -> bool:
		var c := FleetTap.nearest(pt, 0.5, func(_c): return true)
		return c >= 0 and CFleet.is_sea(c) and CFleet.coast_dist(c) >= 3 and not MapGeo.on_land(pt) and c != home and _free_at(pt) and bool(ok_plan.call(c)), 13.0)
	o = _tap(w7, false) if w7.x >= 0 else {}
	var c7 := _cell_of(o) if not o.is_empty() else -1
	_check(c7 >= 0 and c7 == CGrid.at(int(w7.x / px), int(w7.y / px)), "(7) open sea: an fmove to the tapped cell, unchanged")
	# (8) a tap in a port's harbour water is the harbour's, not the lane that ends there (2026-11-25: the owner's Santo Domingo: a tap
	# in its harbour ordered a raid on Havana - Santo Domingo whose station lay ten cells off); the lane's middle stays a lane
	var lane_sd := CLanes.lane_between(CData.region_index("havana"), CData.region_index("santo_domingo"))
	var sd_h := CFleet.harbour(CData.region_index("santo_domingo"))
	var poly := MapView.lane_poly(lane_sd)
	_check(lane_sd >= 0 and poly.size() > 10 and sd_h >= 0, "the Havana - Santo Domingo lane is drawn")
	var at_harbour: Vector2 = cs.overlay.to_screen(MapOverlayCell(CFleet.dock(CData.region_index("santo_domingo"))))
	_check(cs.overlay.lane_at(at_harbour, [lane_sd]) == -1, "(8) a tap on Santo Domingo's dock water is not the lane that ends there")
	_check(cs.overlay.lane_at(cs.overlay.to_screen(poly[poly.size() / 2]), [lane_sd]) == lane_sd, "(8) a tap on the middle of the lane is the lane")
	var near_end := cs.overlay.to_screen(poly[poly.size() - 1]) + Vector2(0, 4)
	_check(cs.overlay.lane_at(near_end, [lane_sd]) == -1, "(8) a tap on the lane's drawn end at the port is the port's")
	# (9) every drawn coast of both maps: points 4 px either side of the coastline, water gives a sea target, land (loaded) a land target
	for pk in ["west", "rome"]:
		CData.use_pack(pk)
		MapGeo.use_pack(pk)
		var cr := CoastProbe.run(4.0, 10.0)
		_check(int(cr["wmiss"]) == 0 and int(cr["lmiss"]) == 0, "(9) %s coasts: %d water and %d land probes, %d + %d misses" % [pk, int(cr["wn"]), int(cr["ln"]), int(cr["wmiss"]), int(cr["lmiss"])])
	CData.use_pack("west")
	MapGeo.use_pack("west")
	print("RESULT: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func MapOverlayCell(c: int) -> Vector2:
	return Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)
