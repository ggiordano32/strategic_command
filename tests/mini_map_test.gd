extends SceneTree
## The campaign map's mini map (game/campaign/mini_map.gd), a window is needed:
##   godot --path . --script res://tests/mini_map_test.gd [-- --shots=DIR]
## Both packs (the West as the Brethren, Rome): it exists, sits clear of the top bar, End turn, the side panel and the
## command bar at 390x844, 844x390, 1024x768 and 1280x720 (folded by default on a phone in portrait); a tap on it centres
## the main map on that place and a drag pans it with the box following (a tap does not select anything); the box is the
## main view after a pan and a zoom; an enemy army / fleet out of sight is not drawn and one in sight is; the fold tab
## folds it and the choice is read back from the per-device file; a touch that starts on the map and passes over it pans
## the map and does not move the chart. Exits 0 / 1.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const MiniMap := preload("res://game/campaign/mini_map.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const Tips := preload("res://game/campaign/tips.gd")
const MapKey := preload("res://game/campaign/map_key.gd")

const SIZES := [Vector2i(390, 844), Vector2i(844, 390), Vector2i(1024, 768), Vector2i(1280, 720)]
const CFG := "user://mini_map_test.cfg"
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


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	if shots_dir != "":
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots_dir, name])


func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


func _touch(p: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = _win(p)
	e.pressed = pressed
	Input.parse_input_event(e)


func _drag_to(from: Vector2, to: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = _win(to)
	e.relative = _win(to) - _win(from)
	Input.parse_input_event(e)


func _tap(p: Vector2) -> void:
	_touch(p, true)
	_touch(p, false)


func _open(st: Dictionary, tag: String) -> void:
	if cs != null:
		cs.queue_free()
		await _frames(3)
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "mini_map_test_" + tag)
	root.add_child(cs)
	await _frames(12)
	for i in 6:
		if cs.dialog.visible:
			cs.close_dialog()
			await _frames(4)
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	await _frames(4)


func _mini() -> MiniMap:
	return cs.mini_map


func _centre_mini_gp(map_pt: Vector2) -> Vector2:
	return _mini().global_position + _mini()._to_chart(map_pt)


func _clear_of(sz: Vector2i, what: String) -> void:
	var m := _mini()
	var r := m.get_global_rect()
	var tag := "%s at %dx%d" % [what, sz.x, sz.y]
	_check(Rect2(Vector2.ZERO, Vector2(sz)).grow(1.0).encloses(r), "the mini map is on screen, " + tag)
	_check(not r.intersects(cs.end_button.get_global_rect()), "not over End turn, " + tag)
	_check(not r.intersects(cs.find_child("top_bar", true, false).get_global_rect()), "not over the top bar, " + tag)
	if cs.side.visible:
		_check(not r.intersects(cs.side.get_global_rect()), "not over the side panel, " + tag)
	if cs.cmd_bar.shown:
		_check(not r.intersects(cs.cmd_bar.get_global_rect()), "not over the command bar, " + tag)


func _main() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	MiniMap.pref_path = CFG
	Tips.in_tests = true
	Tips.reset()
	CState.new_campaign("pack", 1, [], {}, [], "rome")
	var st_other := CState.new_campaign("other", 3, [CData.faction_index("rome")], {}, [], "rome")   # (fewer regions than the West)
	CState.new_campaign("pack", 1, [], {}, [], "west")
	var B := CData.faction_index("brethren")
	var st_w := CState.new_campaign("mini", 56954, [B], {}, [], "west")
	await _pack("west", st_w, B)
	_stale_state(st_other)
	CState.new_campaign("pack", 1, [], {}, [], "rome")   # (the pack first: faction indexes are the pack's)
	var R := CData.faction_index("rome")
	var st_r := CState.new_campaign("mini", 3, [R], {}, [], "rome")
	await _pack("rome", st_r, R)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	print("RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(0 if failures == 0 else 1)


## The overlay holds the other pack's (smaller) state for a frame after a switch: nothing is read by region index.
func _stale_state(other: Dictionary) -> void:
	var good: Dictionary = cs.overlay.state
	_check((other["regions"] as Array).size() < CData.region_count(), "stale: the other pack's state has fewer regions than the loaded pack")
	var rb := _mini().rebuilds
	cs.overlay.state = other
	_mini()._built_sig = []
	_mini().refresh_marks()
	_mini()._update_texture()
	_check(_mini()._owner_sig(other).is_empty(), "stale: no owner signature is read from the other pack's state")
	_check(_mini().rebuilds == rb, "stale: nothing is redrawn from the other pack's state")
	_check(_mini().drawn().is_empty(), "stale: nothing is drawn from the other pack's state")
	cs.overlay.state = good
	_mini().refresh_marks()
	_mini()._update_texture()
	_check(_mini().rebuilds == rb + 1, "stale: the right state draws the texture again")
	_check(not _mini().drawn().is_empty(), "stale: the right state draws its marks again")


func _pack(pack: String, st: Dictionary, me: int) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	root.content_scale_size = Vector2i(1280, 720)
	await _open(CState.copy(st), pack)
	_check(cs.mini_map != null and cs.mini_map.is_inside_tree(), "%s: the mini map exists on the campaign screen" % pack)
	_check(cs.f == me, "%s: playing the expected faction" % pack)
	await _frames(8)
	_check(_mini().rebuilds >= 1, "%s: the land texture was painted (%d)" % [pack, _mini().rebuilds])
	# layouts
	for sz in SIZES:
		root.content_scale_size = sz
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
		_mini()._pref_read = false
		await _frames(6)
		var portrait: bool = sz.x < sz.y and minf(sz.x, sz.y) < 600
		_check(_mini().folded == portrait, "%s %dx%d: folded by default only on a phone in portrait (folded %s)" % [pack, sz.x, sz.y, _mini().folded])
		_check(_mini().visible, "%s %dx%d: shown (tab or chart)" % [pack, sz.x, sz.y])
		_clear_of(sz, pack + " default")
		var tag := "%s_%dx%d" % [pack, sz.x, sz.y]
		_shot("%s_%s" % [tag, "folded" if _mini().folded else "open"])
		_mini().set_folded(false)
		await _frames(4)
		var lng := MiniMap.long_edge(Vector2(sz))
		_check(absf(_mini().chart.size.x - lng) < 1.5 or absf(_mini().chart.size.y - lng) < 1.5, "%s: chart long edge %d px at %dx%d" % [pack, int(lng), sz.x, sz.y])
		if minf(sz.x, sz.y) < 600:
			_check(lng >= 96.0 and lng <= minf(sz.x, sz.y) * 0.3, "phone chart %d px (22 percent of %d, 96 at least)" % [int(lng), mini_i(sz)])
		else:
			_check(lng >= 180.0 and lng <= 220.0, "desktop chart %d px" % int(lng))
		_shot("%s_open" % tag)
		_clear_of(sz, pack + " open")
		# with an army selected (the command bar) and the side panel open
		var mine := CState.armies_of(cs.ps, me)
		if not mine.is_empty():
			cs.select_army(int(mine[0]["id"]))
			await _frames(8)
			_clear_of(sz, pack + " army selected")
			_check(not _mini().visible or not _mini().get_global_rect().intersects(cs.cmd_bar.get_global_rect()), "%s: not over the selected army's card at %dx%d" % [pack, sz.x, sz.y])
			_shot("%s_selected" % tag)
			cs.deselect_all()
			await _frames(4)
	# the rest at the desktop size
	root.content_scale_size = Vector2i(1280, 720)
	await _frames(6)
	_mini().set_folded(false)
	await _frames(4)
	await _tap_and_drag(pack)
	await _fog(pack, me)
	await _fold(pack)


func mini_i(sz: Vector2i) -> int:
	return mini(sz.x, sz.y)


func _fit_zoom() -> float:
	var vp := cs._vp()
	return minf(vp.x / Geo.SIZE.x, (vp.y - cs.TOP_H) / Geo.SIZE.y)


func _tap_and_drag(pack: String) -> void:
	cs.zoom = _fit_zoom() * 2.5
	var mid := Geo.SIZE * 0.5
	var best := 0
	for r in CData.region_count():
		if Geo.site(r).distance_to(mid) < Geo.site(best).distance_to(mid):
			best = r
	cs.focus_region(0, cs.zoom)
	cs.offset = Vector2(40, 90)
	cs._clamp_view()
	await _frames(4)
	var before_sel := [cs.sel_army, cs.sel_fleet, cs.sel_region, cs.side.visible, cs.orders.size()]
	_tap(_centre_mini_gp(Geo.site(best)))
	await _frames(3)
	var at: Vector2 = Geo.site(best) * cs.zoom + cs.offset
	var want: Vector2 = _mini()._view_centre_screen()
	_check(at.distance_to(want) < 12.0, "%s: a tap on the chart centres the main map on that place (off by %d px)" % [pack, int(at.distance_to(want))])
	_check([cs.sel_army, cs.sel_fleet, cs.sel_region, cs.side.visible, cs.orders.size()] == before_sel, "%s: the tap selected and ordered nothing" % pack)
	# the box is the main view after a pan and a zoom
	for z in [1.0, 1.7]:
		cs.zoom = _fit_zoom() * 2.5 * z
		cs.offset += Vector2(-60, 35)
		cs._clamp_view()
		await _frames(3)
		var a: Vector2 = cs._map_point(Vector2(0.0, cs.TOP_H))
		var b: Vector2 = cs._map_point(Vector2(cs._vp().x, cs._vp().y - cs._bar_lift()))
		var bx := _mini().view_box()
		var want_box := Rect2(a, b - a).intersection(Rect2(Vector2.ZERO, Geo.SIZE))
		_check(bx.position.distance_to(want_box.position) < 1.0 and bx.size.distance_to(want_box.size) < 1.0, "%s: the box follows the view at zoom %.2f" % [pack, cs.zoom])
	# a drag pans continuously and the box follows
	var p0 := _centre_mini_gp(Geo.SIZE * 0.3)
	var p1 := _centre_mini_gp(Geo.SIZE * 0.6)
	var off0: Vector2 = cs.offset
	_touch(p0, true)
	_drag_to(p0, p0.lerp(p1, 0.5))
	await _frames(2)
	var mid_off: Vector2 = cs.offset
	_drag_to(p0.lerp(p1, 0.5), p1)
	await _frames(2)
	_touch(p1, false)
	await _frames(2)
	_check(mid_off != off0 and cs.offset != mid_off, "%s: a drag pans the main map as it goes" % pack)
	var c1: Vector2 = (_mini()._view_centre_screen() - cs.offset) / cs.zoom
	var tgt := Geo.SIZE * 0.6
	_check(c1.distance_to(tgt) < 14.0 / cs.zoom + 4.0, "%s: the box centre follows the finger (%d px off in the map)" % [pack, int(c1.distance_to(tgt))])
	_check(_mini().view_box().get_center().distance_to(c1) < 3.0, "%s: the box is where the view is after the drag" % pack)
	# a touch from the map across the chart is not stolen
	cs.offset = Vector2(40, 90)
	cs._clamp_view()
	await _frames(2)
	var o_a: Vector2 = cs.offset
	var s := Vector2(_mini().global_position.x - 120.0, _mini().global_position.y + 80.0)
	var e := s + Vector2(60.0, 0.0)
	var over := _mini().get_global_rect().get_center()
	_touch(s, true)
	_drag_to(s, e)
	await _frames(1)
	_drag_to(e, over)
	await _frames(1)
	_touch(over, false)
	await _frames(2)
	_check(not _mini()._drag, "%s: a touch that began on the map never became a chart drag" % pack)
	_check(cs.offset != o_a, "%s: it panned the map (offset moved by %s)" % [pack, str(cs.offset - o_a)])
	# wheel on the chart does not zoom the map
	var z0: float = cs.zoom
	var w := InputEventMouseButton.new()
	w.button_index = MOUSE_BUTTON_WHEEL_UP
	w.pressed = true
	w.position = _win(_mini().get_global_rect().get_center())
	Input.parse_input_event(w)
	await _frames(2)
	_check(is_equal_approx(cs.zoom, z0), "%s: the wheel over the chart leaves the map's zoom alone" % pack)


func _far_cell(st: Dictionary, me: int, sea: bool) -> int:
	var best := -1
	var bd := -1
	for c in CGrid.width() * CGrid.height():
		if sea != CFleet.is_sea(c) or FogView.cell_seen(c):
			continue
		var d := 99999
		for a in CState.armies_of(st, me):
			d = mini(d, CGrid.cheb(CState.cell(a), c))
		if d > bd:
			bd = d
			best = c
	return best


func _fog(pack: String, me: int) -> void:
	_check(FogView.on, "%s: fog of war is on" % pack)
	var st: Dictionary = cs.st
	var foe: Dictionary = {}
	for a in st["armies"]:
		if int(a["f"]) != me and CState.team(st, int(a["f"])) != CState.team(st, me):
			foe = a
			break
	_check(not foe.is_empty(), "%s: an enemy army exists" % pack)
	if foe.is_empty():
		return
	var far := _far_cell(st, me, false)
	CState.place(foe, far)
	FogView.update(st, cs.f)
	_check(not FogView.army_seen(st, foe), "%s: that army is out of sight" % pack)
	_check([0, int(foe["id"])] not in _mini().drawn(), "%s: an enemy army out of sight is not drawn" % pack)
	var mine := CState.armies_of(st, me)
	var mine_c := CState.cell(mine[0])
	var near := mine_c + 1 if CGrid.cheb(mine_c, mine_c + 1) <= 1 and not CFleet.is_sea(mine_c + 1) else mine_c
	CState.place(foe, near)
	FogView.update(st, cs.f)
	_check(FogView.army_seen(st, foe), "%s: that army stands in sight" % pack)
	_check([0, int(foe["id"])] in _mini().drawn(), "%s: an enemy army in sight is drawn" % pack)
	_check([0, int(mine[0]["id"])] in _mini().drawn(), "%s: our own army is drawn" % pack)
	if st.has("fleets"):
		var ef: Dictionary = {}
		var of: Dictionary = {}
		for fl in st["fleets"]:
			if (fl["ships"] as Array).is_empty():
				continue
			if int(fl["f"]) == me and of.is_empty():
				of = fl
			elif int(fl["f"]) != me and CState.team(st, int(fl["f"])) != CState.team(st, me) and ef.is_empty():
				ef = fl
		if not ef.is_empty() and not of.is_empty():
			CFleet.place(ef, _far_cell(st, me, true))
			FogView.update(st, cs.f)
			_check(not FogView.fleet_seen(st, ef), "%s: that fleet is out of sight" % pack)
			_check([1, int(ef["id"])] not in _mini().drawn(), "%s: an enemy fleet out of sight is not drawn" % pack)
			var oc := CFleet.cell(of)
			var sc := oc
			for d in [1, -1, CGrid.width(), -CGrid.width()]:
				if CFleet.is_sea(oc + d):
					sc = oc + d
					break
			CFleet.place(ef, sc)
			FogView.update(st, cs.f)
			_check(FogView.fleet_seen(st, ef) and [1, int(ef["id"])] in _mini().drawn(), "%s: an enemy fleet in sight is drawn" % pack)
	# the texture is not rebuilt by a pan
	var rb := _mini().rebuilds
	for i in 30:
		cs.offset += Vector2(3, 1)
		cs._clamp_view()
		await process_frame
	_check(_mini().rebuilds == rb, "%s: panning rebuilds no texture (%d rebuilds so far)" % [pack, _mini().rebuilds])


func _fold(pack: String) -> void:
	_mini().set_folded(false)
	await _frames(3)
	var tab := _mini().global_position + _mini()._tab_rect().get_center()
	_tap(tab)
	await _frames(3)
	_check(_mini().folded, "%s: a tap on the tab folds it" % pack)
	var cf := ConfigFile.new()
	_check(cf.load(CFG) == OK and int(cf.get_value("ui", "mini_map", 1)) == 0, "%s: the choice is stored per device" % pack)
	var m2 := MiniMap.new(cs)
	m2._layout()
	_check(m2.folded, "%s: a new screen reads it back (folded)" % pack)
	m2.free()
	tab = _mini().global_position + _mini()._tab_rect().get_center()
	_tap(tab)
	await _frames(3)
	_check(not _mini().folded, "%s: a tap on the folded tab opens it again" % pack)
	cf.load(CFG)
	_check(int(cf.get_value("ui", "mini_map", 0)) == 1, "%s: and that is stored too" % pack)
