extends SceneTree
## Shots of a selected English fleet with the anchor marks and an ordered blockade path (sail and blockade, view only).
## Needs a window:  godot --script res://tests/blockade_shots.gd -- --shots=DIR
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")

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


func _main() -> void:
	CData.use_pack("west")
	var eng := CData.faction_index("england")
	var st := CState.new_campaign("Blk", 11, [eng], {}, [], "west")
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "blockade_shots")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	var fl: Dictionary = CFleet.fleets_of(cs.ps, eng)[0]
	var fid := int(fl["id"])
	var hr := CData.region_index("havana")
	var win := root.content_scale_size
	for sz in [Vector2i(844, 390), Vector2i(1280, 720)]:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		for k in 3:
			await process_frame
		cs.orders = []
		cs._replan()
		cs.select_fleet(fid)
		cs.zoom = 0.6
		cs.focus_region(hr)
		for k in 6:
			await process_frame
		var anchors := 0
		for m in cs.overlay.port_marks:
			if str(m["kind"]) == "blockade":
				anchors += 1
		_check(anchors > 0, "shot %dx%d: %d anchors for the selected fleet" % [sz.x, sz.y, anchors])
		cs._right_order(cs.overlay.to_screen(cs.overlay.site_point(hr)))
		for k in 8:
			await process_frame
		var lab := ""
		for fp in cs.overlay.fleet_paths:
			lab = str(fp.get("label", ""))
		_check(lab.begins_with("Blockade La Habana"), "shot %dx%d: the path label '%s'" % [sz.x, sz.y, lab])
		if shots_dir != "" and DisplayServer.get_name() != "headless":
			await create_timer(0.4).timeout
			root.get_texture().get_image().save_png("%s/blockade_%dx%d.png" % [shots_dir, sz.x, sz.y])
	root.content_scale_size = win
	print("RESULT: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)
