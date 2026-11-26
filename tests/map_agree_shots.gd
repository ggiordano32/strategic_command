extends SceneTree
## Shots for the map agreement pass (2026-11-25), needs a window:
##   godot --script res://tests/map_agree_shots.gd -- --shots=DIR --tag=before|after
## sd_<tag>: a fleet off Puerto Rico selected, the tap in Santo Domingo's harbour water (the owner's report); the order it gives
## is printed. fleet_<tag>: a fleet docked at Port of Spain, New Orleans and Darien (the water spot the town plan chose).
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CLanes := preload("res://campaign/clanes.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
const FogView := preload("res://game/campaign/fog_view.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var shots_dir := ""
var tag := "after"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)
		elif a.begins_with("--tag="):
			tag = a.substr(6)


func _process(_d: float) -> bool:
	frame += 1
	if frame >= 8 and not started:
		started = true
		_main()
	return false


func _shot(name: String) -> void:
	for k in 10:
		await process_frame
	await create_timer(0.5).timeout
	if shots_dir != "":
		root.get_texture().get_image().save_png("%s/%s_%s.png" % [shots_dir, name, tag])
		print("shot ", name, "_", tag)


func _look(cx: float, cy: float, z: float) -> void:
	cs.zoom = z
	cs.offset = cs._vp() * 0.5 - Vector2(cx, cy) * float(CGrid.cell_px()) * z
	cs._clamp_view()
	cs._refresh_map()


func _main() -> void:
	CData.use_pack("west")
	FogView.all_seeing = true
	var eng := CData.faction_index("england")
	var st := CState.new_campaign("Agree", 11, [eng], {}, [], "west")
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "map_agree_shots")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	# 1. the owner's report
	var fl: Dictionary = CFleet.fleets_of(cs.st, eng)[0]
	var fid := int(fl["id"])
	CFleet.place(CFleet.fleet(cs.st, fid), CGrid.at(150, 69))
	cs._replan()
	cs.select_fleet(fid)
	cs.start_raid(fid)
	_look(142.0, 65.0, 1.6)
	await _shot("sd_mode")
	var sd := CData.region_index("santo_domingo")
	var tap_pt: Vector2 = cs.overlay.to_screen(MapOverlay.cell_point(CFleet.dock(sd)) + Vector2(10, 14))
	cs._tap_fleets(tap_pt)
	cs._refresh_map()
	var o := {}
	for q in cs.orders:
		if str(q["t"]) == "fmove" or str(q["t"]) == "fdock" or str(q["t"]) == "fblockade" or str(q["t"]) == "fraid":
			o = q
	print("tap in Santo Domingo's harbour water: ", str(o))
	await _shot("sd")
	cs.orders = []
	cs._replan()
	cs.deselect_all()
	# 2. docked fleets
	var seeds := ["port_of_spain", "new_orleans", "darien"]
	var ids: Array = []
	var extra := CFleet.fleets_of(cs.st, eng)
	for i in seeds.size():
		var r := CData.region_index(seeds[i])
		var target: Dictionary = extra[i % extra.size()] if i < extra.size() else {}
		if target.is_empty():
			continue
		CFleet.place(CFleet.fleet(cs.st, int(target["id"])), CFleet.dock(r))
		CFleet.dock_at(CFleet.fleet(cs.st, int(target["id"])), r)
		ids.append(r)
	cs._replan()
	for sname in seeds:
		var r2 := CData.region_index(sname)
		var cc := CFleet.dock(r2)
		_look(float(CGrid.cx(cc)), float(CGrid.cy(cc)), 2.2)
		await _shot("fleet_" + sname)
	print("RESULT: PASS")
	quit(0)
