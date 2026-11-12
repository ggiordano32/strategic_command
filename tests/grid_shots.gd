extends SceneTree
## Shots of the painted map with the rules grid drawn over it (the grid against the painting audit, 2026-11-12).
## Needs a window:
##   godot --script res://tests/grid_shots.gd -- --pack=west --shots=DIR --view=name:cx:cy:zoom [--view=...] [--fleets]
## Sea cells blue (open) or cyan (a lake or lagoon), unclaimed land grey, a region's cells tinted by region; a cell whose
## centre disagrees with the painting is outlined red (sea on painted land) or yellow (land on painted water); with
## --fleets one fleet marker is drawn per sea cell of the view.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CLanes := preload("res://campaign/clanes.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const Audit := preload("res://tools/grid_audit.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var pack := "west"
var shots_dir := ""
var views: Array = []
var mism := {}
var dock_keys: Array = []


class Layer extends Control:
	var cs
	var mism := {}
	var labels := true

	func _draw() -> void:
		var ov = cs.overlay
		var px := float(CGrid.cell_px())
		var sz := get_viewport_rect().size
		for c in CGrid.count():
			var p0: Vector2 = ov.to_screen(Vector2(CGrid.cx(c) * px, CGrid.cy(c) * px))
			var p1: Vector2 = ov.to_screen(Vector2((CGrid.cx(c) + 1) * px, (CGrid.cy(c) + 1) * px))
			var r := Rect2(p0, p1 - p0)
			if not Rect2(Vector2.ZERO, sz).intersects(r):
				continue
			var reg := CGrid.region(c)
			var col := Color(0.1, 0.35, 0.9, 0.22)
			if reg == -1:
				col = Color(0.1, 0.35, 0.9, 0.22) if CLanes.is_open(c) else Color(0.0, 0.9, 0.9, 0.3)
			elif reg == -2:
				col = Color(0.5, 0.5, 0.5, 0.3)
			else:
				col = Color.from_hsv(fmod(reg * 0.618, 1.0), 0.6, 0.9, 0.22)
			draw_rect(r, col)
			draw_rect(r, Color(0, 0, 0, 0.25), false, 1.0)
			if mism.has(c):
				var m: Array = mism[c]
				draw_rect(r.grow(-2), Color(1, 0.1, 0.1) if m[1] == "sea_on_land" else Color(1, 0.9, 0.0), false, 3.0 if m[3] == 1 else 1.5)
			if labels and r.size.x > 60.0:
				draw_string(ThemeDB.fallback_font, r.position + Vector2(4, 14), "%d,%d" % [CGrid.cx(c), CGrid.cy(c)], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1))
		for r in CData.region_count():
			for pair in [[CGrid.site(r), Color.WHITE], [CGrid.port(r), Color.CYAN]]:
				var c: int = pair[0]
				if c < 0:
					continue
				draw_circle(ov.to_screen(ov.cell_point(c)), 5.0, pair[1])


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)
		elif a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a.begins_with("--dock="):
			dock_keys.append(a.substr(7))
		elif a.begins_with("--view="):
			views.append(a.substr(7))


func _process(_d: float) -> bool:
	frame += 1
	if frame >= 8 and not started:
		started = true
		_main()
	return false


func _main() -> void:
	CData.use_pack(pack)
	Geo.use_pack(pack)
	var pm := Audit.painted_mask()
	for m in Audit.mismatches(Audit.cell_stats(pm)):
		mism[int(m[0])] = m
	var f0 := 0
	var st := CState.new_campaign("Grid", 11, [f0], {}, [], pack)
	for k in dock_keys:
		var r := CData.region_index(k)
		var ships: Array = [{"t": str(CData.ship_rows()[0]["key"]), "h": 100, "c": 100}]
		for n in 2:
			CFleet.dock_at(CFleet._new_fleet(st, f0, CFleet.dock(r), ships.duplicate(true)), r)
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "grid_shots")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	for k in 3:
		await process_frame
	var layer := Layer.new()
	layer.cs = cs
	layer.mism = mism
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(layer)
	for v in views:
		var parts: PackedStringArray = (v as String).split(":")
		var c := Vector2(float(parts[1]), float(parts[2])) * float(CGrid.cell_px())
		cs.zoom = float(parts[3])
		var vp := cs._vp()
		cs.offset = vp * 0.5 - c * cs.zoom
		cs._clamp_view()
		for k in 8:
			await process_frame
		layer.queue_redraw()
		for k in 4:
			await process_frame
		await create_timer(0.5).timeout
		if shots_dir != "":
			root.get_texture().get_image().save_png("%s/%s.png" % [shots_dir, parts[0]])
			print("shot ", parts[0])
	quit(0)
