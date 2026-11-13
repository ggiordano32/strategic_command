extends SceneTree
## The ferry crossings on the overworld (view only, 2026-11-13): the data resolves on the grid, an army on a crossing's water
## cell is drawn aboard a ferry and the idle one hides, West has none; with --shots=DIR also shots of each crossing in each
## map style at map zoom and close, idle and with an army aboard (needs a window):
##   godot --script res://tests/ferry_view_test.gd [-- --shots=DIR --size=1280x720]
## Without --shots it also runs headless (the layer's draw callback still runs and leaves its probe `last`).
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const Ferries := preload("res://game/campaign/ferries.gd")
const RomeGrid := preload("res://campaign/data/grid_data.gd")
const Audit := preload("res://tools/grid_audit.gd")

var _ok := true
var audit := false   # --audit: also check the cells against the painted mask (slow)
var shots_dir := ""
var frame := 0
var started := false
var cs: CampaignScreen


func _check(c: bool, what: String) -> void:
	if not c:
		print("FAIL " + what)
		_ok = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--audit":
			audit = true
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)


func _process(_d: float) -> bool:
	frame += 1
	if frame >= 6 and not started:
		started = true
		_main()
	return false


func _data() -> void:
	CData.use_pack("west")
	Geo.use_pack("west")
	_check(Ferries.list().is_empty(), "West has no ferry crossings")
	CData.use_pack("rome")
	Geo.use_pack("rome")
	var L := Ferries.list()
	_check(L.size() == 2, "Rome has two crossings, has %d" % L.size())
	var pm := Audit.painted_mask() if audit else {}
	var px := float(CGrid.cell_px())
	for i in L.size():
		var e: Dictionary = L[i]
		var nm := str(e["key"])
		_check((e["cells"] as Array).size() >= 15, nm + ": the water run is long")
		for c in e["cells"]:
			_check(CGrid.region(int(c)) >= 0, "%s: water cell %d is an ordinary region cell (rules unchanged)" % [nm, c])
			_check(RomeGrid.HELD.has(int(c)), "%s: water cell %d,%d is one of the audit's held exceptions" % [nm, CGrid.cx(c), CGrid.cy(c)])
			_check(not audit or not Audit.land_at(pm, Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)), "%s: cell %d,%d is on painted water" % [nm, CGrid.cx(c), CGrid.cy(c)])
			_check(Ferries.crossing_at(int(c)) == i, nm + ": crossing_at")
		for k in ["a", "b"]:
			var c: int = e[k]
			_check(CGrid.region(c) >= 0, "%s: landing %s is a region cell" % [nm, k])
			_check(not RomeGrid.HELD.has(c), "%s: landing %s is not held (painted land)" % [nm, k])
			_check(not audit or Audit.land_at(pm, Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)), "%s: landing %s centre is on painted land" % [nm, k])
			_check(Ferries.crossing_at(c) == -1, nm + ": a landing cell is not aboard")
		_check((e["poly"] as PackedVector2Array).size() > 8, nm + ": polyline")
		_check(Ferries.route_note([e["cells"][3]]) != "", nm + ": route note")
	_check(Ferries.route_note([CGrid.at(5, 5)]) == "", "no note off a crossing")
	# the idle ferry moves along the lane and turns round
	var s0 := float(Ferries.idle(0, 0.0)["s"])
	var moved := false
	for t in range(0, 200, 5):
		if absf(float(Ferries.idle(0, float(t))["s"]) - s0) > 20.0:
			moved = true
	_check(moved, "the idle ferry plies")


func _main() -> void:
	print("ferry_view_test start")
	Ferries.clock_override = 10.0
	_data()
	var styles: Array = ["table", "relief"]
	var size := get_root().size
	var f0 := CData.faction_index("rome")
	var st := CState.new_campaign("Ferry", 11, [f0], {}, [], "rome")
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "ferry_view")
	root.add_child(cs)
	for k in 3:
		await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	var army: Dictionary = {}
	for a in st["armies"]:
		if int(a["f"]) == f0:
			army = a
			break
	var home := CState.cell(army)
	for style in styles:
		MapView.set_style(style, false)
		cs.map_view.queue_redraw()
		for ci in 2:
			var cr: Dictionary = Ferries.list()[ci]
			var mid: int = (cr["cells"] as Array)[(cr["cells"] as Array).size() / 2]
			var ln: float = cr["len"]
			var period := 2.0 * (ln / Ferries.SPEED + Ferries.DWELL)
			Ferries.clock_override = fposmod(Ferries.DWELL + ln / Ferries.SPEED * 0.5 - float(ci) * period * 0.37, period) + period   # the idle ferry mid-lane
			for zname in ["map", "close", "stage"]:
				for aboard in [false, true]:
					CState.place(army, mid if aboard else home)
					cs.overlay.state = st
					cs.zoom = 1.2 if zname == "map" else 2.5
					var cc: int = mid if zname != "stage" else int(cr["a"])
					var c := Vector2(CGrid.cx(cc) + 0.5, CGrid.cy(cc) + 0.5) * float(CGrid.cell_px())
					cs._clamp_view()   # (the zoom is clamped first, then the view centred on c)
					cs.offset = cs._vp() * 0.5 - c * cs.zoom
					cs._clamp_view()
					cs.map_view.queue_redraw()
					cs.overlay.queue_redraw()
					for k in 6:
						await process_frame
					cs.ferry_layer.queue_redraw()
					await process_frame
					await process_frame
					var last: Dictionary = cs.ferry_layer.last
					var tag := "%s/%s/%s/%s" % [style, cr["key"], zname, "aboard" if aboard else "idle"]
					_check(not last.is_empty(), tag + ": the ferry layer drew")
					if not last.is_empty():
						var n_ab := 0
						var n_idle := 0
						var on_this := 0
						for f in last["ferries"]:
							if bool(f["aboard"]):
								n_ab += 1
							else:
								n_idle += 1
							if int(f["cross"]) == ci:
								on_this += 1
						_check(on_this == 1, tag + ": one ferry on this lane, %d" % on_this)
						_check(n_ab == (1 if aboard else 0), tag + ": aboard count %d" % n_ab)
						_check(n_idle == (1 if aboard else 2), tag + ": idle count %d (the other lane's stays)" % n_idle)
						_check((last["stages"] as Array).size() == 4, tag + ": four stages")
						_check(bool(last["sprites"]) == (style == "table"), tag + ": sprites in the table style only")
						if aboard:
							for f in last["ferries"]:
								if bool(f["aboard"]):
									_check(int(f["faction"]) == f0, tag + ": aboard in the army's colour")
					if shots_dir != "":
						await create_timer(0.15).timeout
						root.get_texture().get_image().save_png("%s/%s.png" % [shots_dir, tag.replace("/", "_")])
	CState.place(army, home)
	print("ferry_view_test: ", "PASS" if _ok else "FAIL")
	quit(0 if _ok else 1)
