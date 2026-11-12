extends SceneTree
## Shots of "Reading the sea" (view only): the rings of a selected fleet, a blockaded port's plate, a warned path, the Raid
## mode's lane marks with a raider's income. Needs a window:  godot --script res://tests/sea_read_shots.gd -- --shots=DIR
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CSea := preload("res://campaign/csea.gd")
const CLanes := preload("res://campaign/clanes.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const SeaRead := preload("res://game/campaign/sea_read.gd")
const FogView := preload("res://game/campaign/fog_view.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var failures := 0
var shots_dir := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)


func _process(_d: float) -> bool:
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


func _shot(name: String, sz: Vector2i, keep_toast := false) -> void:
	if not keep_toast and cs._toast != null:
		cs._toast.queue_free()
		cs._toast = null
	for k in 8:
		await process_frame
	if shots_dir != "" and DisplayServer.get_name() != "headless":
		await create_timer(0.4).timeout
		root.get_texture().get_image().save_png("%s/%s_%dx%d.png" % [shots_dir, name, sz.x, sz.y])


func _main() -> void:
	CData.use_pack("west")
	FogView.all_seeing = true
	var eng := CData.faction_index("england")
	var st := CState.new_campaign("Rd", 11, [eng], {}, [], "west")
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "sea_read_shots")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	var hr := CData.region_index("havana")
	var vr := CData.region_index("veracruz")
	var ns := CData.faction_index("new_spain")
	var fl: Dictionary = CFleet.fleets_of(cs.st, eng)[0]
	var fid := int(fl["id"])
	var home := CFleet.cell(fl)
	var win := root.content_scale_size
	for sz in [Vector2i(844, 390), Vector2i(1280, 720)]:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		for k in 3:
			await process_frame
		# 1. the rings, the fleet off Port Royal
		cs.orders = []
		cs._replan()
		cs.select_fleet(fid)
		cs.zoom = 0.3
		cs.offset = cs._vp() * 0.5 - MapOverlay.cell_point(CFleet.cell(CFleet.fleet(cs.ps, fid))) * cs.zoom
		cs._refresh_map()
		await _shot("rings", sz)
		var n0 := 0
		for v in cs.overlay.sea_reach_rt:
			if v == 0:
				n0 += 1
		_check(cs.overlay.sea_rings.size() == 2 and cs.overlay.ring_labels.size() >= 6 and n0 > 0, "shot %dx%d: rings and labels (%d cells this turn, fleet %s at %d, moved %s)" % [sz.x, sz.y, n0, str(fid), CFleet.cell(CFleet.fleet(cs.ps, fid)), str(CFleet.fleet(cs.ps, fid).get("moved"))])
		# 2. a blockaded port's plate: the fleet on station off Havana, a Spanish fleet at the port
		var cur := CFleet.fleet(cs.st, fid)
		CFleet.place(cur, CSea.blockade_station(cs.st, eng, cur, hr))
		var spf := {"id": 970, "f": ns, "x": CGrid.cx(CFleet.harbour(hr)), "y": CGrid.cy(CFleet.harbour(hr)), "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}
		if CFleet.fleet(cs.st, 970).is_empty():
			(cs.st["fleets"] as Array).append(spf)
		cs._replan()
		cs.select_fleet(fid)
		cs.zoom = 1.0
		cs.focus_region(hr)
		await _shot("plate", sz)
		var found := false
		for pl in cs.overlay.plate_layout():
			if int(pl["bi"]["r"]) == hr:
				found = true
		_check(found, "shot %dx%d: Havana's plate" % [sz.x, sz.y])
		var lay: Array = cs.overlay.plate_layout()
		var barr: Rect2 = cs.cmd_bar.get_global_rect() if cs.cmd_bar.shown else Rect2()
		var clear := true
		for i in lay.size():
			var ri: Rect2 = lay[i]["rect"]
			if int(lay[i]["bi"]["r"]) == hr and barr.size != Vector2.ZERO and ri.intersects(barr):
				clear = false
			for j in range(i + 1, lay.size()):
				if ri.intersects(lay[j]["rect"]):
					clear = false
		_check(clear, "shot %dx%d: the plates (%d) overlap each other and the command bar nowhere" % [sz.x, sz.y, lay.size()])
		cs.select_region(hr)
		await _shot("plate_card", sz)
		# 3. a warned path: a loaded fleet attacking a Spanish fleet 8 cells off; then a sail past a Spanish fleet (the way round)
		cs.select_fleet(fid)
		(CFleet.fleet(cs.st, fid)["carry"] as Array).append(CState.armies_of(cs.st, eng)[0].duplicate(true))
		(cs.st["fleets"] as Array).erase(CFleet.fleet(cs.st, 970))   # (its zone round the harbour would hold the fleet in)
		CFleet.place(CFleet.fleet(cs.st, fid), home)
		cs._replan()
		var here := CFleet.cell(CFleet.fleet(cs.ps, fid))
		var rt0 := CFleet.reach(cs.ps, CFleet.fleet(cs.ps, fid), 0)
		var cnt0 := 0
		for v in rt0:
			if v == 0:
				cnt0 += 1
		print("reach0 cells ", cnt0, " speed ", CFleet.speed(CFleet.fleet(cs.ps, fid)), " moved ", CFleet.fleet(cs.ps, fid).get("moved"), " carry ", (CFleet.fleet(cs.ps, fid)["carry"] as Array).size())
		var far := here
		for c in rt0.size():
			if rt0[c] == 0 and CGrid.octile(here, c) > CGrid.octile(here, far) and CGrid.octile(here, c) <= 90:
				far = c
		var fx: Dictionary = {"id": 970, "f": ns, "x": CGrid.cx(far), "y": CGrid.cy(far), "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}
		(cs.st["fleets"] as Array).append(fx)
		cs._replan()
		cs.select_fleet(fid)
		cs.set_fmove(fid, -1, 970)
		print("here ", here, " far ", far, " octile ", CGrid.octile(here, far), " plan ", CFleet.plan(cs.ps, eng, fid, -1, 970).keys(), " orders ", cs.orders.size(), " paths ", cs.overlay.fleet_paths.size())
		cs.zoom = 0.9
		cs.offset = cs._vp() * 0.5 - MapOverlay.cell_point(far) * cs.zoom
		cs._refresh_map()
		await _shot("warn", sz, true)
		var wt := ""
		for fp in cs.overlay.fleet_paths:
			wt = str(fp.get("warn_text", ""))
		_check(wt.contains("rmies aboard") and not (cs.overlay.fleet_paths[0]["path"] as Array).is_empty(), "shot %dx%d: warned path '%s'" % [sz.x, sz.y, wt])
		cs.orders = []
		(CFleet.fleet(cs.st, fid)["carry"] as Array).clear()
		cs._replan()
		cs.select_fleet(fid)
		(cs.st["fleets"] as Array).erase(CFleet.fleet(cs.st, 970))
		var beyond := -1
		var foe_at := -1
		var tries := 0
		for c in rt0.size():
			if rt0[c] != 0 or CGrid.octile(here, c) < 60 or CGrid.octile(here, c) > 90 or tries > 40:
				continue
			var b := CGrid.at(CGrid.cx(c) * 2 - CGrid.cx(here), CGrid.cy(c) * 2 - CGrid.cy(here))
			if b < 0 or not CFleet.is_sea(b):
				continue
			tries += 1
			(cs.st["fleets"] as Array).append({"id": 971, "f": ns, "x": CGrid.cx(c), "y": CGrid.cy(c), "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0})
			cs._replan()
			var pp := CFleet.plan(cs.ps, eng, fid, b)
			if not pp.has("why") and not (SeaRead.path_danger(cs.ps, eng, CFleet.fleet(cs.ps, fid), pp)["direct"] as Array).is_empty():
				beyond = b
				foe_at = c
				break
			(cs.st["fleets"] as Array).erase(CFleet.fleet(cs.st, 971))
		_check(beyond >= 0, "shot %dx%d: a sail past a fleet found (%d tries)" % [sz.x, sz.y, tries])
		if beyond >= 0:
			cs.select_fleet(fid)
			cs.set_fmove(fid, beyond)
			cs.zoom = 0.9
			cs.offset = cs._vp() * 0.5 - MapOverlay.cell_point(foe_at) * cs.zoom
			cs._refresh_map()
			await _shot("detour", sz, true)
		var dt := ""
		for fp in cs.overlay.fleet_paths:
			dt = str(fp.get("warn_text", ""))
		_check(dt.contains("oes round"), "shot %dx%d: the way round is said: '%s'" % [sz.x, sz.y, dt])
		(cs.st["fleets"] as Array).erase(CFleet.fleet(cs.st, 971))
		cs.orders = []
		(cs.st["fleets"] as Array).erase(CFleet.fleet(cs.st, 970))
		CFleet.place(CFleet.fleet(cs.st, fid), CLanes.sea_cells(CLanes.lane_between(hr, vr))[0])
		cs._replan()
		# 4. the Raid mode's lanes, a raider on one
		var hv := CLanes.lane_between(hr, vr)
		cs.select_fleet(fid)
		cs.start_raid(fid)
		var poly := MapView.lane_poly(hv)
		cs.zoom = 0.8
		cs.offset = cs._vp() * 0.5 - poly[poly.size() / 2] * cs.zoom
		cs._refresh_map()
		await _shot("raid", sz, true)
		_check(not cs.overlay.raid_marks.is_empty(), "shot %dx%d: %d lane marks" % [sz.x, sz.y, cs.overlay.raid_marks.size()])
		cs.raid_mode = -1
		cs.close_side()
		cs.deselect_all()
	root.content_scale_size = win
	FogView.all_seeing = false
	print("RESULT: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
