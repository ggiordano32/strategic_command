extends SceneTree
## Before / after pictures of the banner and ship places beside a town (the "slots" patch review). A windowed tool:
##   godot --path . --resolution 1600x900 -s tests/slot_shots.gd -- --shots=DIR --tag=before|after [--only=a,b] [--wait=1.0] [--zoom=0.85] [--names-off] [--old] [--crop=640x480]
## One 640 x 480 crop per case round the town as DIR/<case>_<tag>.png and one printed line per case: the feet (map px) of
## every banner and ship marker the overlay really draws at, each with land, water or other from the grid.
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CRules := preload("res://campaign/crules.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const Minis := preload("res://game/campaign/minis_layer.gd")
const MapView := preload("res://game/campaign/map_view.gd")

const ZOOM := 0.85   # a banner is ARMY_W 30 map px at full marker size; the 1024 x 576 viewport is shown at 1600 x 900, so about 40 image px
var cs: CampaignScreen
var frame := 0
var started := false
var shots_dir := ""
var tag := "shot"
var wait_s := 1.0
var zoom_v := ZOOM   # --zoom=<z>
var crop_w := 640
var crop_h := 480
var why := false   # --why: print what name_clear saw for every name in view
var names_off := false   # --names-off: the names where the old code put them

## [case, pack, region key, armies, fleets, plans, siege (besiegers), open coast row]
const CASES := [
	["havana_3", "west", "havana", 3, 0, true, 0, false],
	["havana_4", "west", "havana", 4, 0, true, 0, false],
	["havana_3_fleets", "west", "havana", 3, 2, true, 0, false],
	["havana_3_fleets_plansoff", "west", "havana", 3, 2, false, 0, false],
	["santiago_3", "west", "santiago_de_cuba", 3, 0, true, 0, false],
	["portroyal_3", "west", "port_royal", 3, 0, true, 0, false],
	["veracruz_2_fleets3", "west", "veracruz", 2, 3, true, 0, false],
	["cartagena_siege", "west", "cartagena", 2, 0, true, 3, false],
	["coast_row", "west", "havana", 3, 0, true, 0, true],
	["rome_bruttium_3", "rome", "bruttium", 3, 0, true, 0, false],
	["rome_apulia_3", "rome", "apulia", 3, 0, true, 0, false],
	["rome_carthage_3_fleets", "rome", "zeugitana", 3, 2, true, 0, false],
	["santa_marta_2", "west", "santa_marta", 2, 0, true, 0, false],
	["leogane_2", "west", "leogane", 2, 0, true, 0, false],
	["rome_campania_3", "rome", "campania", 3, 0, true, 0, false],
	["rome_epirus_3", "rome", "epirus", 3, 0, true, 0, false],
	["rome_achaea_3", "rome", "achaea", 3, 0, true, 0, false],
]


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
			DirAccess.make_dir_recursive_absolute(shots_dir)
		elif a.begins_with("--tag="):
			tag = a.substr(6)
		elif a.begins_with("--wait="):
			wait_s = float(a.substr(7))
		elif a.begins_with("--zoom="):
			zoom_v = float(a.substr(7))
		elif a.begins_with("--crop="):
			var wh := a.substr(7).split("x")
			crop_w = int(wh[0])
			crop_h = int(wh[1])
		elif a == "--old":   # main's behaviour: no avoid list for the banners, no marker-dot test for the names
			MapOverlay.neighbour_rule = false
		elif a == "--why":
			why = true
		elif a == "--names-off":
			names_off = true


func _process(_d: float) -> bool:
	frame += 1
	if frame >= 8 and not started:
		started = true
		_main()
	return false


func _only(name: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			return name in a.substr(7).split(",")
	return true


func _kind(p: Vector2) -> String:
	var c := MapOverlay.cell_of_point(p)
	if c < 0 or c >= CGrid.count():
		return "other"
	if CGrid.region(c) == -1:
		return "water"
	if CGrid.passable(c):
		return "land"
	return "other"


func _army(s: Dictionary, proto: Array, f: int, c: int) -> void:
	var id := CRules.new_army_id(s, f)
	s["factions"][f]["next_army"] = int(s["factions"][f]["next_army"]) + 1
	var a := {"id": id, "f": f, "r": CGrid.region(c), "units": proto.duplicate(true), "from": -1, "moved": 0, "busy": 0}
	CState.place(a, c)
	CRules._insert_army(s, a)


func _fleet(s: Dictionary, fproto: Dictionary, f: int, c: int, dock_r: int) -> void:
	var fl: Dictionary = fproto.duplicate(true)
	fl["id"] = int(s["next_fleet"])
	s["next_fleet"] = int(s["next_fleet"]) + 1
	fl["f"] = f
	fl["carry"] = []
	if fl.has("sh"):
		fl.erase("sh")
	CFleet.place(fl, c)
	fl["in"] = dock_r
	(s["fleets"] as Array).append(fl)


func _case(cd: Array) -> void:
	var nm: String = cd[0]
	if not _only(nm):
		return
	if cs != null:
		cs.queue_free()
		await process_frame
	CData.use_pack(cd[1])
	FogView.all_seeing = true
	Minis.plans_on = true
	MapView.terrain_view = true
	var r := CData.region_index(cd[2])
	if r < 0:
		print(nm, " NO REGION ", cd[2])
		return
	var base := CState.new_campaign("Rs", 11, [0], {}, [], cd[1])
	var proto: Array = (base["armies"][0]["units"] as Array).duplicate(true)
	var fproto: Dictionary = {}
	if base.has("fleets") and not (base["fleets"] as Array).is_empty():
		fproto = (base["fleets"][0] as Dictionary)
	var f := CState.owner(base, r)
	if f < 0:
		print(nm, " NO OWNER ", cd[2])
		return
	var st := base
	st["armies"] = []
	st["sieges"] = []
	st["battles"] = []
	st["fleets"] = []
	st["humans"] = [f]
	var site := CGrid.site(r)
	var notes := ""
	if bool(cd[7]):
		# open coast: a land cell of the town's region on a north coast with sea straight north, 120 to 220 px from the town
		var best := -1
		var bd := 1e9
		var site_pt := MapOverlay.cell_point(site)
		for c in CGrid.count():
			if CGrid.region(c) != r or not CGrid.passable(c):
				continue
			var n_c := c - CGrid.width()
			if n_c < 0 or CGrid.region(n_c) != -1:
				continue
			var d := (MapOverlay.cell_point(c) - site_pt).length()
			if d < 120.0 or d > 260.0:
				continue
			if d < bd:
				bd = d
				best = c
		if best < 0:
			print(nm, " NO COAST CELL")
			return
		site = best
		for k in int(cd[3]):
			_army(st, proto, f, best)
		notes = " coast cell %d at %s" % [best, MapOverlay.cell_point(best)]
	else:
		for k in int(cd[3]):
			_army(st, proto, f, site)
		if int(cd[6]) > 0:
			var enemy: int = (f + 1) % (st["factions"] as Array).size()
			if not CState.at_war(st, enemy, f):
				CRules.declare_war(st, enemy, f, "")
			var ring: Array = []
			for c in CGrid.disc(site, 2):
				if c != site and CGrid.touch(c, site) and CGrid.passable(c):
					ring.append(c)
			if ring.is_empty():
				ring.append(site)
			var first: Dictionary = {}
			for k in int(cd[6]):
				_army(st, proto, enemy, ring[k % ring.size()])
				first = (st["armies"] as Array).back() if first.is_empty() else first
			for a in st["armies"]:
				if int(a["f"]) == enemy:
					CRules.start_siege(st, r, a, 0)
					break
			notes = " besiegers on %d ring cells" % mini(ring.size(), int(cd[6]))
		if int(cd[4]) > 0:
			var dc := CFleet.dock(r)
			if dc < 0 or fproto.is_empty():
				notes += " NO DOCK/FLEET (docked fleets not built)"
			else:
				for k in int(cd[4]):
					_fleet(st, fproto, f, dc, r)
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "slot_shots")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	cs.map_key.persist = false
	cs.map_key.set_expanded(false)
	cs.orders = []
	cs._replan()
	var ctr := MapOverlay.cell_point(site)
	cs.zoom = zoom_v
	cs.overlay.names_clear = not names_off
	cs.offset = cs._vp() * 0.5 - ctr * cs.zoom
	cs._refresh_map()
	for k in 30:
		await process_frame
	if not bool(cd[5]):
		MapView.terrain_view = false   # (Minis._process: plans_on needs the terrain view; the town plans are then not drawn either)
		for k in 30:
			await process_frame
		cs._refresh_map()
		for k in 10:
			await process_frame
	if cs._toast != null:
		cs._toast.queue_free()
		cs._toast = null
	for k in 10:
		await process_frame
	await create_timer(wait_s).timeout
	var line := nm + " [plans " + ("on" if Minis.plans_on else "off") + "]" + notes
	var feet: Dictionary = cs.overlay.army_feet()
	var ids := feet.keys()
	ids.sort()
	var town := MapOverlay.cell_point(CGrid.site(r))
	for id in ids:
		var p: Vector2 = feet[id]
		line += "\n    banner %d foot (%.0f, %.0f) %s  d_town %.0f" % [id, p.x, p.y, _kind(p), p.distance_to(town)]
	var ff: Dictionary = cs.overlay.fleet_feet()
	ids = ff.keys()
	ids.sort()
	for id in ids:
		var p2: Vector2 = ff[id]
		line += "\n    ship %d foot (%.0f, %.0f) %s  d_town %.0f" % [id, p2.x, p2.y, _kind(p2), p2.distance_to(town)]
	line += "\n    town at (%.0f, %.0f)" % [town.x, town.y]
	if why:
		_why(cs.overlay, nm)
	var img := root.get_texture().get_image()
	var sp: Vector2 = (cs.offset + ctr * cs.zoom) * (float(img.get_width()) / cs._vp().x)   # (the view clamps at the map's edge: the town may stand off the middle)
	var x0 := clampi(int(sp.x) - crop_w / 2, 0, img.get_width() - crop_w)
	var y0 := clampi(int(sp.y) - crop_h / 2, 0, img.get_height() - crop_h)
	var crop := img.get_region(Rect2i(x0, y0, crop_w, crop_h))
	line += "\n    image %s vp %s offset %s zoom %.2f" % [img.get_size(), cs._vp(), cs.offset, cs.zoom]
	line += "\n    crop origin (%d, %d), town on screen at (%.0f, %.0f)" % [x0, y0, sp.x - x0, sp.y - y0]
	print(line)
	crop.save_png("%s/%s_%s.png" % [shots_dir, nm, tag])


func _kind_of_symbol(ov, r: int) -> String:
	var far_sym: bool = MapView.far_lod and (not Minis.on_sites or ov.zoom < Minis.SITE_MIN_ZOOM)
	return "model" if (Minis.on_sites and not far_sym and not Minis.weak(ov.zoom, r)) else "circle"


func _bs(b: Rect2) -> String:
	return "%.1f,%.1f,%.1f,%.1f" % [b.position.x, b.position.y, b.size.x, b.size.y]


## --why: per name in view, the place, the normal place and every box the name's box at the normal place (grown 2 px) meets.
func _why(ov, nm: String) -> void:
	var vp: Rect2 = Rect2(Vector2.ZERO, cs._vp())
	var key := func(r: int) -> String: return str(CData.REGIONS[r]["key"])
	var out := "WHY case %s zoom %.2f\n" % [nm, ov.zoom]
	for sy in ov.symbol_boxes():
		if vp.intersects(sy[0] as Rect2):
			out += "SYMBOL %s %s box %s\n" % [key.call(int(sy[1])), _kind_of_symbol(ov, int(sy[1])), _bs(sy[0])]
	var final: Dictionary = ov.name_places()
	var was: bool = ov.names_clear
	ov.names_clear = false
	var normal: Dictionary = ov.name_places()
	ov.names_clear = was
	var marks: Array = ov.marks_all()
	var bsz: Vector2 = MapOverlay.banner_box(Vector2.ZERO, ov.mark_sm()).size
	for r in final:
		var fb: Rect2 = final[r]["box"]
		if not vp.intersects(fb):
			continue
		var tpn: Vector2 = normal[r]["tp"]
		out += "NAME %s rule %d place %.1f,%.1f normal %.1f,%.1f\n" % [key.call(r), int(final[r]["rule"]), (final[r]["tp"] as Vector2).x, (final[r]["tp"] as Vector2).y, tpn.x, tpn.y]
		var nb: Rect2 = MapOverlay.name_box(tpn, float((normal[r]["box"] as Rect2).size.x - 4.0), int(final[r]["fs"])).grow(2.0)
		for m in marks:
			if nb.intersects(m[0] as Rect2):
				var kind := "banner" if ((m[0] as Rect2).size - bsz).length() < 0.01 else "ship"
				out += "  meets %s of %s box %s\n" % [kind, key.call(int(m[1])) if int(m[1]) >= 0 else "none", _bs(m[0])]
		for sy in ov.symbols_but(r):
			pass
		for sy2 in ov.symbol_boxes():
			if int(sy2[1]) != r and nb.intersects(sy2[0] as Rect2):
				out += "  meets symbol-%s of %s box %s\n" % [_kind_of_symbol(ov, int(sy2[1])), key.call(int(sy2[1])), _bs(sy2[0])]
		for o in final:
			if int(o) < int(r) and nb.intersects(final[o]["box"] as Rect2):
				out += "  meets name of %s box %s\n" % [key.call(int(o)), _bs(final[o]["box"])]
	print(out)


func _main() -> void:
	for cd in CASES:
		await _case(cd)
	quit(0)
