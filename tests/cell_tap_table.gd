extends SceneTree
## A table of taps along the coasts of both packs (view only, 2026-11-26, the 10 px grid): at ten places on each pack's
## largest landmasses a tap 3 map px out to sea (drawn water) with a fleet selected, and one 3 map px inland (drawn land)
## with an army selected. "cell" is the cell under the finger, "got" the cell the order goes to, "off" the map px from the
## finger to the centre of that cell; the land column is a loaded fleet's landing tap, "army" says whether the cell under
## the finger is walkable land (an army's tap goes to that cell). One pack a run (the geometry is cached):
##   godot --headless --path . -s tests/cell_tap_table.gd [-- --pack=west]
const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const FleetTap := preload("res://game/campaign/fleet_tap.gd")
const MapGeo := preload("res://game/campaign/map_geo.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")

var bad := 0


func _initialize() -> void:
	var packs: Array = ["west" if "--pack=west" in OS.get_cmdline_user_args() else "rome"]
	for pack in packs:
		CData.use_pack(pack)
		MapGeo.use_pack(pack)
		CGrid.ensure()
		print("== ", pack, " (cell ", CGrid.cell_px(), " px)")
		var polys: Array = MapGeo.lands()
		var big: Array = []
		for pl in polys:
			big.append(pl)
		big.sort_custom(func(a, b): return a.size() > b.size())
		var n := 0
		for pl in big.slice(0, 5):
			for k in 2:
				var v: PackedVector2Array = pl
				var i := (v.size() * (2 * k + 1)) / 5 + 7 * n
				i = i % v.size()
				var a := v[i]
				var b := v[(i + 1) % v.size()]
				var t := (b - a).normalized()
				var nrm := Vector2(-t.y, t.x)
				var mid := (a + b) * 0.5
				if MapGeo.on_land(mid + nrm * 3.0):
					nrm = -nrm
				var pw := mid + nrm * 3.0
				var pl2 := mid - nrm * 3.0
				if MapGeo.on_land(pw) or not MapGeo.on_land(pl2):
					continue
				n += 1
				var w := FleetTap.plan(pw, false)
				var l := FleetTap.plan(pl2, true)
				var fc := MapOverlay.cell_of_point(pl2)
				var walk := fc >= 0 and CGrid.passable(fc) and not CFleet.is_sea(fc)
				print("%2d water (%.0f,%.0f): %s  | land (%.0f,%.0f): %s  | army %s" % [n, pw.x, pw.y, _row(pw, w), pl2.x, pl2.y, _row(pl2, l), "walks on its cell" if walk else "cell is not walkable"])
				if n >= 10:
					break
			if n >= 10:
				break
	print("BAD ", bad)
	quit(0)


func _row(p: Vector2, r: Dictionary) -> String:
	var c := MapOverlay.cell_of_point(p)
	var g := int(r["cell"])
	if g < 0:
		return "cell %d got none (%s)" % [c, str(r["kind"])]
	var off := p.distance_to(MapOverlay.cell_point(g))
	if off > float(CGrid.cell_px()) * 1.5:
		bad += 1
	return "cell %d got %d %s off %.1f px%s" % [c, g, str(r["kind"]), off, " snapped" if bool(r["snapped"]) else ""]
