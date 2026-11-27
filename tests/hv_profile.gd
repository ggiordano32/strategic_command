extends SceneTree
## Shots of a selected fleet's reach at sea and a selected army's reach and an enemy's zone on land (West, Jamaica),
## placed in map px so the same picture comes out at any cell size (the switch to 10 px cells, 2026-11-26).
##   godot --path . --resolution 1600x900 -s tests/cell_reach_shots.gd -- --shots=DIR [--tag=before] [--quality=high]
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CRules := preload("res://campaign/crules.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
const FogView := preload("res://game/campaign/fog_view.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var shots_dir := ""
var tag := "shot"
var wait_s := 0.6


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)
		elif a.begins_with("--tag="):
			tag = a.substr(6)
		elif a.begins_with("--wait="):
			wait_s = float(a.substr(7))


func _process(_d: float) -> bool:
	frame += 1
	if frame >= 8 and not started:
		started = true
		_main()
	return false


func _shot(name: String) -> void:
	if cs._toast != null:
		cs._toast.queue_free()
		cs._toast = null
	for k in 10:
		await process_frame
	await create_timer(wait_s).timeout
	var p := "%s/%s_%s.png" % [shots_dir, name, tag]
	root.get_texture().get_image().save_png(p)
	print("wrote ", p)


## The cell nearest map point p (map px) that is sea (want_sea) or of region r.
func _cell_near(p: Vector2, want_sea: bool, r: int) -> int:
	var best := -1
	var bd := INF
	for c in CGrid.count():
		var ok := CGrid.region(c) == -1 if want_sea else CGrid.region(c) == r
		if not ok:
			continue
		var d := (MapOverlay.cell_point(c) - p).length()
		if d < bd:
			bd = d
			best = c
	return best


## Scenes: [name, pack, faction key, fleet map point (lon, lat), army region key, zoom, centre (lon, lat)]. "far" scenes
## fit the whole map; "close" is the closest zoom on a coast. Everything is placed by map position, so the 20 px and
## 10 px trees draw the same picture.
const SCENES := [
	["rome_messina_fleet", "rome", "rome", [15.40, 37.95], "", 1.6, [15.55, 38.1]],
	["rome_messina_army", "rome", "rome", [15.40, 37.95], "bruttium", 1.6, [15.8, 38.2]],
	["west_windward_fleet", "west", "england", [-74.2, 19.9], "", 1.2, [-74.0, 19.9]],
	["west_windward_army", "west", "england", [-74.2, 19.9], "port_royal", 1.2, [-76.8, 18.0]],
	["rome_far", "rome", "rome", [15.40, 37.95], "bruttium", 0.0, [0.0, 0.0]],
	["west_far", "west", "england", [-74.2, 19.9], "port_royal", 0.0, [0.0, 0.0]],
	["west_close_coast", "west", "england", "port_royal", "", 2.2, "port_royal"],
	["rome_close_coast", "rome", "rome", "rhegium_key", "", 2.2, "rhegium_key"],
]

const ZProf := preload("res://game/campaign/zprof.gd")
const GeoM := preload("res://game/campaign/map_geo.gd")


func _only(name: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			return name in a.substr(7).split(",")
	return true


func _scene(sc: Array) -> void:
	var nm: String = sc[0]
	if not _only(nm):
		return
	if cs != null:
		cs.queue_free()
		await process_frame
	CData.use_pack(sc[1])
	FogView.all_seeing = true
	var fac := CData.faction_index(sc[2])
	var st := CState.new_campaign("Rs", 11, [fac], {}, [], sc[1])
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "cell_reach_shots")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	var fpt: Vector2
	if sc[3] is String:
		var kr := CData.region_index("bruttium" if sc[3] == "rhegium_key" else str(sc[3]))
		if kr < 0:
			kr = int(CState.armies_of(cs.st, fac)[0]["r"])   # (the player's first army's region: Jamaica in the West)
		fpt = MapOverlay.cell_point(CGrid.site(kr)) + Vector2(0, 45)
	else:
		fpt = GeoM.project(float(sc[3][0]), float(sc[3][1]))
	var fleets: Array = CFleet.fleets_of(cs.st, fac)
	if fleets.is_empty():
		print("NO FLEET for ", nm)
		return
	var fl: Dictionary = fleets[0]
	CFleet.place(fl, _cell_near(fpt, true, -1))
	cs.orders = []
	cs._replan()
	var z: float = float(sc[5])
	var ctr: Vector2
	if sc[6] is String:
		ctr = fpt + Vector2(0, -25)
	else:
		ctr = GeoM.project(float(sc[6][0]), float(sc[6][1]))
	if z <= 0.0:
		var sz := Vector2(CGrid.width(), CGrid.height()) * float(CGrid.cell_px())
		z = minf(cs._vp().x / sz.x, cs._vp().y / sz.y) * 0.95
		ctr = sz * 0.5
	cs.zoom = z
	cs.offset = cs._vp() * 0.5 - ctr * cs.zoom
	ZProf.on = true
	ZProf.us = {}
	var t_sel := Time.get_ticks_usec()
	if str(sc[4]) == "":
		cs.select_fleet(int(fl["id"]))
	else:
		var rr := CData.region_index(str(sc[4]))
		var a: Dictionary = CState.armies_of(cs.st, fac)[0]
		if rr >= 0:
			CState.place(a, _cell_near(MapOverlay.cell_point(CGrid.site(rr)) + Vector2(-40, 0), false, rr))
			a["r"] = rr
		cs._replan()
		var t_b := Time.get_ticks_usec()
		t_sel = t_b
		cs.select_army(int(a["id"]))
		var t_c := Time.get_ticks_usec()
		print("HV ", nm, " replan ms ", 0.0 / 1000.0, " select_army ms ", (t_c - t_b) / 1000.0)
	var t_d := Time.get_ticks_usec()
	cs._refresh_map()
	print("HV ", nm, " extra _refresh_map ms ", (Time.get_ticks_usec() - t_d) / 1000.0)
	var tot := (Time.get_ticks_usec() - t_sel) / 1000.0
	var d1: Dictionary = ZProf.us.duplicate()
	var t_rr := Time.get_ticks_usec()
	var _rr_reach := CFleet.reach(cs.ps, fl, 10) if str(sc[4]) == "" else PackedInt32Array()
	var tr_ms := (Time.get_ticks_usec() - t_rr) / 1000.0
	var t_pm := Time.get_ticks_usec()
	if str(sc[4]) == "":
		cs.port_marks_of(fl)
	var pm_ms := (Time.get_ticks_usec() - t_pm) / 1000.0
	ZProf.us = {}
	var t_fr := Time.get_ticks_usec()
	await process_frame
	await process_frame
	var fr_ms := (Time.get_ticks_usec() - t_fr) / 1000.0
	var ks: Array = []
	for k in d1:
		ks.append(k)
	ks.sort()
	var line := ""
	for k in ks:
		line += " %s=%.1f" % [k, float(d1[k]) / 1000.0]
	print("HV ", nm, " px=", CGrid.cell_px(), " total=", tot, " direct_reach10=", tr_ms, " direct_port_marks=", pm_ms, " VIEW=", tot - tr_ms - pm_ms, " |", line)
	line = ""
	for k in ZProf.us:
		line += " %s=%.1f" % [k, float(ZProf.us[k]) / 1000.0]
	print("HV ", nm, " 2 frames after ms=", fr_ms, " |", line)
	ZProf.on = false
	var rt: PackedInt32Array = cs.overlay.sea_reach_rt
	if rt.size() == CGrid.count():
		var n0 := 0
		var n1 := 0
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for c in rt.size():
			if rt[c] == 0:
				n0 += 1
				var cp := MapOverlay.cell_point(c)
				mn = Vector2(minf(mn.x, cp.x), minf(mn.y, cp.y))
				mx = Vector2(maxf(mx.x, cp.x), maxf(mx.y, cp.y))
			if rt[c] >= 0:
				n1 += 1
		print(nm, " fleet reach this turn (map px^2): ", n0 * CGrid.cell_px() * CGrid.cell_px(), " any turn: ", n1 * CGrid.cell_px() * CGrid.cell_px(), " bbox ", mn, mx, " fleet at ", MapOverlay.cell_point(CFleet.cell(fl)), " loops ", cs.overlay.sea_reach.size(), " filled ", cs.overlay._sea_reach_fill.size())
	if shots_dir != "":
		await _shot(nm)


func _main() -> void:
	if tag.begins_with("scenes"):
		for sc in SCENES:
			await _scene(sc)
		quit(0)
		return
	CData.use_pack("west")
	FogView.all_seeing = true
	var eng := CData.faction_index("england")
	var ns := CData.faction_index("new_spain")
	var st := CState.new_campaign("Rs", 11, [eng], {}, [], "west")
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "cell_reach_shots")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	var jr := CData.region_index("port_royal")
	if jr < 0:
		jr = int(CState.armies_of(cs.st, eng)[0]["r"])
	var site_p := MapOverlay.cell_point(CGrid.site(jr))
	# 1. a fleet 60 map px south of the harbour, selected: its reach
	var fl: Dictionary = CFleet.fleets_of(cs.st, eng)[0]
	var fid := int(fl["id"])
	CFleet.place(fl, _cell_near(site_p + Vector2(0, 60), true, -1))
	cs.orders = []
	cs._replan()
	cs.select_fleet(fid)
	cs.zoom = 1.2
	cs.offset = cs._vp() * 0.5 - (site_p + Vector2(0, 60)) * cs.zoom
	cs._refresh_map()
	await _shot("fleet_reach")
	# 2. an army 40 map px west of the town, an enemy army 100 map px east of it at war: its reach and the enemy's zone
	var a: Dictionary = CState.armies_of(cs.st, eng)[0]
	CState.place(a, _cell_near(site_p + Vector2(-40, 0), false, jr))
	a["r"] = jr
	var e: Dictionary = a.duplicate(true)
	e["id"] = 9901
	e["f"] = ns
	CState.place(e, _cell_near(site_p + Vector2(100, 0), false, jr))
	(cs.st["armies"] as Array).append(e)
	if not CState.at_war(cs.st, eng, ns):
		CRules.declare_war(cs.st, eng, ns, "")
	cs.orders = []
	cs._replan()
	cs.select_army(int(a["id"]))
	cs.zoom = 1.2
	cs.offset = cs._vp() * 0.5 - (site_p + Vector2(30, 0)) * cs.zoom
	cs._refresh_map()
	await _shot("army_reach")
	quit(0)
