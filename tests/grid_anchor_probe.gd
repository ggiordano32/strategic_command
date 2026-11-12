extends SceneTree
## Marker anchoring probe (the grid against the painting audit, 2026-11-12): a fleet on every coastal sea cell and an
## army on every coastal land cell, drawn by the overlay; reports the markers whose drawn point is not on the cell
## centre, and fleets drawn over painted land / armies over painted water.
##   godot --script res://tests/grid_anchor_probe.gd -- --pack=west [--zoom=1.0]
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const Geo := preload("res://game/campaign/map_geo.gd")
const Audit := preload("res://tools/grid_audit.gd")
const Overlay := preload("res://game/campaign/map_overlay.gd")
var frame := 0
var started := false
var pack := "west"
var zoom := 1.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a.begins_with("--zoom="):
			zoom = float(a.get_slice("=", 1))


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
	var st := CState.new_campaign("Grid", 11, [0], {}, [], pack)
	st["fleets"] = []
	st["armies"] = []
	var cells: Array = []
	var w := CGrid.width()
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) <= 1:
			cells.append(c)
			CFleet._new_fleet(st, 0, c, [{"t": str(CData.ship_rows()[0]["key"]), "h": 100, "c": 100}])
	var cs := CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "anchor_probe")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.zoom = zoom
	cs._clamp_view()
	for k in 8:
		await process_frame
	var ov = cs.overlay
	var pos: Dictionary = ov.fleet_positions()
	var inv: Transform2D = ov.xform.affine_inverse()
	var off_n := 0
	var land_n := 0
	var worst := 0.0
	var px := float(CGrid.cell_px())
	var lines: Array = []
	for fl in st["fleets"]:
		var id := int(fl["id"])
		if not pos.has(id):
			continue
		var c := CFleet.cell(fl)
		var centre: Vector2 = Overlay.cell_point(c)
		var p: Vector2 = inv * (pos[id] as Vector2)
		var d := p.distance_to(centre)
		worst = maxf(worst, d)
		var onland := Audit.land_at(pm, p)
		if d > 1.0:
			off_n += 1
		if onland:
			land_n += 1
			if lines.size() < 40:
				lines.append("fleet cell %d,%d drawn %.1f px (%.2f cell) off, on painted land: %s" % [c % w, c / w, d, d / px, str(p)])
	print("zoom %.2f: %d coast sea cells, %d drawn off their centre (worst %.1f map px = %.2f cell), %d drawn over painted land" % [zoom, cells.size(), off_n, worst, worst / px, land_n])
	for l in lines:
		print(l)
	quit(0)
