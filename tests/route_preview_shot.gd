extends SceneTree
## Pictures of the move preview (windowed): an army's dragged route with a detour (before: the line alone, as drawn until
## 2026-11-25; after: with the words that say where it stops and that it goes round), and a fleet's voyage:
##   godot --path . --resolution 1280x720 -s tests/route_preview_shot.gd -- --out=DIR
## Files DIR/route_army_before.png, route_army_after.png, route_fleet.png.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const RP := preload("res://game/campaign/route_preview.gd")
const Tips := preload("res://game/campaign/tips.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
var cs: CampaignScreen
var out := ""
var frame := 0
var started := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)


func _process(_d: float) -> bool:
	frame += 1
	if frame >= 8 and not started:
		started = true
		_main()
	return false


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if cs._toast != null:
		cs._toast.queue_free()   # (a first-time tip over the map)
		cs._toast = null
	await _frames(3)
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])


func _focus(c: int, z: float) -> void:
	cs.zoom = z
	var vp := cs._vp()
	cs.offset = Vector2(vp.x * 0.5, (vp.y + cs.TOP_H) * 0.5) - MapOverlay.cell_point(c) * z
	cs._clamp_view()
	cs.overlay.redraw_parts(true, true, true)


func _main() -> void:
	Tips.in_tests = true
	for k in ['tip_army_selected', 'tip_town_opened', 'tip_siege_laid', 'tip_deployment', 'tip_first_chip', 'tip_fleet_boarded', 'tip_proposal_received', 'tip_raid', 'tip_lane_raid', 'tip_battle_won']:
		Tips.mark(k)
	CState.new_campaign("pack", 1, [], {}, [], "west")
	var hs: Array = []
	for i in CData.faction_count():
		hs.append(i)
	var st := CState.new_campaign("route", 4242, hs, {}, [], "west")   # (every faction human: the search below)
	# An army whose route goes round the plain way.
	var found := {}
	var rng := 7
	for a in st["armies"]:
		for i in 80:
			rng = (rng * 1103515245 + 12345) & 0x7FFFFFFF
			var c0 := CState.cell(a)
			var dist := 10 + ((rng >> 8) % 80)
			rng = (rng * 1103515245 + 12345) & 0x7FFFFFFF
			var c := CGrid.at(CGrid.cx(c0) + ((rng >> 8) % (2 * dist)) - dist, CGrid.cy(c0) + ((rng >> 4) % (2 * dist)) - dist)
			if c < 0:
				continue
			var pv := RP.army(st, a, c, -1, -1, true)
			if not pv.has("why") and int(pv.get("detoured", 0)) > 0 and (pv["cells"] as Array).size() > 12 and found.is_empty():
				found = {"a": a, "c": c}
		if not found.is_empty():
			break
	var a: Dictionary = found["a"]
	var human := int(a["f"])
	st = CState.new_campaign("route", 4242, [human], {}, [], "west")   # (the same map, one human: no hand-over cover)
	print("army ", a["id"], " of faction ", human, " to cell ", found["c"])
	cs = CampaignScreen.new()
	var s := CState.copy(st)
	cs.open({"state": s, "session": {"subs": [], "plans": {}, "seen": {}}}, "route_preview_shot")
	root.add_child(cs)
	await _frames(40)
	cs.close_dialog()
	cs.f = human
	cs._set_planner(human, false)
	await _frames(4)
	cs.select_army(int(a["id"]))
	var mid := CGrid.at((CGrid.cx(CState.cell(a)) + CGrid.cx(int(found["c"]))) / 2, (CGrid.cy(CState.cell(a)) + CGrid.cy(int(found["c"]))) / 2)
	_focus(mid, 1.1)
	cs._drag_army = int(a["id"])
	cs._drag_preview(int(found["c"]), -1)
	var cap: String = str(cs.overlay.drag.get("caption", ""))
	print("army caption: ", cap, "  preview cost us: ", cs.preview_us)
	cs.overlay.drag.erase("caption")
	cs.overlay.redraw_parts(true, false, false)
	await _frames(6)
	await _shot("route_army_before")
	cs._drag_preview(int(found["c"]), -1)
	await _frames(6)
	await _shot("route_army_after")
	cs._drag_army = -1
	cs._drag_preview(-1, -1)
	# A fleet's voyage.
	var fl: Dictionary = CFleet.fleets_of(cs.ps, human)[0] if not CFleet.fleets_of(cs.ps, human).is_empty() else {}
	if fl.is_empty():
		for g in CData.faction_count():
			if not CFleet.fleets_of(cs.ps, g).is_empty():
				human = g
				fl = CFleet.fleets_of(cs.ps, g)[0]
				break
		cs.f = human
		cs._set_planner(human, false)
		await _frames(4)
	var fc := CFleet.cell(fl)
	var goal := -1
	for d in [40, 30, 24, 18, 12]:
		for dx in [-1, 1]:
			for dy in [-1, 0, 1]:
				var c2 := CGrid.at(CGrid.cx(fc) + dx * d, CGrid.cy(fc) + dy * d)
				if c2 >= 0 and goal < 0 and CFleet.is_sea(c2) and not RP.fleet(cs.ps, human, int(fl["id"]), c2, -1).has("why"):
					goal = c2
	print("fleet ", fl["id"], " of faction ", human, " to cell ", goal)
	cs.select_fleet(int(fl["id"]))
	cs._drag_fleet = int(fl["id"])
	cs._fleet_drag_preview(goal, -1)
	print("fleet caption: ", cs.overlay.fleet_drag.get("caption", ""), "  preview cost us: ", cs.preview_us)
	_focus(CGrid.at((CGrid.cx(fc) + CGrid.cx(goal)) / 2, (CGrid.cy(fc) + CGrid.cy(goal)) / 2), 1.4)
	await _frames(6)
	await _shot("route_fleet")
	quit(0)
