extends SceneTree
## Marks keep their place across the zoom (2026-11-26; view only). Owner: "It would be nice if the army position stayed in the
## same place when you zoomed in and out on the overworld map." A new campaign of a pack (table style) with armies and fleets
## laid out in the cases below; the screen is set to each zoom and, between 0.6 and 1.8, to a run of in-between zooms; for every
## army and fleet the foot (the point the mark stands on: a banner's pole foot, a ship's waterline point) is taken in MAP px and
## compared with its place at zoom 1.0: at most 1.5 map px from zoom 0.6 up, 3 px below. Also measured at the settled zooms: the
## roundel and the strength bar relative to the foot in units of the mark's own scale (must not change), and that a tap on the foot
## selects that very army or fleet (overlay.army_at / fleet_at). `--story` opens the Brethren story and measures the hero figures'
## feet the same way; `--table` prints the case x zoom table of the worst offset from the zoom 1.0 place.
##   godot --path . --resolution 1280x720 -s tests/army_pin_test.gd -- --pack=west|rome [--story] [--table] [--quality=high]
## Cases: open (1, 2, 3 armies on one road cell), town1 / town2 / town3 (a garrison stack of that size), siege1 / siege3 (that many
## besiegers round a town, with its garrison), sea1 / sea3 (fleets at sea), dock (fleets docked at a port with a garrison of 3).
const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CStory := preload("res://campaign/cstory.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CRules := preload("res://campaign/crules.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const Minis := preload("res://game/campaign/minis_layer.gd")
const Overlay := preload("res://game/campaign/map_overlay.gd")
const Quality := preload("res://game/quality.gd")

const ZOOMS := [0.37, 0.6, 1.0, 1.2, 1.8, 2.5]
const TOL_FAR := 3.0
const TOL_NEAR := 1.5

var cs
var pack := "west"
var story := false
var story_open := false   # the hero's army on an open road cell (else inside its town)
var table := false
var st: Dictionary
var cases := {}          # case name -> [kind ("a" / "f"), [ids]]
var steps: Array = []    # [zoom, settled (a full redraw is waited for)]
var si := 0
var wait := 0
var frame := 0
var foot := {}           # mark key ("a12" / "f3" / "g0") -> {zoom -> map foot}
var rel := {}            # mark key -> {zoom -> [roundel offset, bar offset]} in units of the mark's scale
var tapfail: Array = []
var anim := {}           # mark key -> max offset from its zoom 1.0 place over the 0.6..1.8 run
var fails := 0
var view_r := 0
var clamp_note := -1.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pack="):
			pack = a.get_slice("=", 1)
		elif a == "--story" or a == "--story-open":
			story = true
			story_open = a == "--story-open"
			pack = "west"
		elif a == "--table":
			table = true
	FogView.all_seeing = true
	MapView.load_view_pref()
	MapView.set_style("table", false)
	MapView.set_terrain_view(true, false)
	PackView.use_pack(pack)
	if story:
		st = CStory.new_story("P", 3)
		var cf: int = int((CStory.captains(st))[0])
		var home: int = (CState.regions_of(st, cf))[0]
		var proto0: Array = (st["armies"][0]["units"] as Array).duplicate(true)
		var cell0 := CGrid.site(home)
		if story_open:
			cell0 = _open_cell(home, [])
		_army(st, cf, cell0, proto0)
		view_r = home
	else:
		st = _build()
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "army_pin_test")
	root.add_child(cs)
	Overlay.pin_probe = true
	for z in ZOOMS:
		steps.append([z, true])
	for k in 25:   # the zoom animation: 0.6 -> 1.8 and back, in log steps
		steps.append([0.6 * pow(3.0, float(k) / 24.0), false])
	for k in 25:
		steps.append([1.8 / pow(3.0, float(k) / 24.0), false])


func _fresh(base: Dictionary) -> Dictionary:
	var s := CState.copy(base)
	s["armies"] = []
	s["sieges"] = []
	s["battles"] = []
	if s.has("fleets"):
		s["fleets"] = []
	return s


func _army(s: Dictionary, f: int, c: int, proto: Array) -> int:
	var id := CRules.new_army_id(s, f)
	s["factions"][f]["next_army"] = int(s["factions"][f]["next_army"]) + 1
	var a := {"id": id, "f": f, "r": CGrid.region(c), "units": proto.duplicate(true), "from": -1, "moved": 0, "busy": 0}
	CState.place(a, c)
	CRules._insert_army(s, a)
	return id


func _fleet(s: Dictionary, proto: Dictionary, f: int, c: int, dock_r: int) -> int:
	var fl: Dictionary = (proto as Dictionary).duplicate(true)
	fl["id"] = int(s["next_fleet"])
	s["next_fleet"] = int(s["next_fleet"]) + 1
	fl["f"] = f
	fl["carry"] = []
	if fl.has("sh"):
		fl.erase("sh")
	CFleet.place(fl, c)
	if dock_r >= 0:
		fl["in"] = dock_r
	else:
		fl.erase("in")
	(s["fleets"] as Array).append(fl)
	return int(fl["id"])


func _open_cell(r: int, skip: Array) -> int:
	# a land cell of region r's neighbourhood with no settlement within two cells (an army on the open road)
	var s0 := CGrid.site(r)
	for rad in range(4, 12):
		for c in CGrid.disc(s0, rad):
			if CGrid.region(c) < 0 or skip.has(c):
				continue
			var ok := true
			for d in CGrid.disc(c, 2):
				if CGrid.site_region(d) >= 0:
					ok = false
					break
			if ok and CGrid.cheb(c, s0) >= 4:
				return c
	return -1


func _sea_cell(r: int, skip: Array) -> int:
	var d0 := CFleet.dock(r)
	for rad in range(3, 10):
		for c in CGrid.disc(d0, rad):
			if CFleet.is_sea(c) and CFleet.coast_dist(c) >= 2 and not skip.has(c) and CGrid.cheb(c, d0) >= 3:
				return c
	return -1


func _build() -> Dictionary:
	var keys: Array
	if pack == "west":
		keys = ["havana", "puerto_principe", "new_orleans", "santiago_de_cuba", "santo_domingo"]
	else:
		keys = ["latium", "bruttium", "etruria", "sicilia_occ", "apulia"]
	var base: Dictionary = CState.new_campaign("Z", 3, [0], {}, [], pack)
	base["humans"] = [0]
	var s := _fresh(base)
	var proto: Array = (base["armies"][0]["units"] as Array).duplicate(true)
	var fproto: Dictionary = (base["fleets"][0] as Dictionary) if base.has("fleets") and not (base["fleets"] as Array).is_empty() else {}
	var rs: Array = []
	for k in keys:
		rs.append(CData.region_index(k))
	view_r = rs[0]
	var taken: Array = []
	# town garrisons (the owner's own faction)
	for pr in [[rs[0], 3, "town3"], [rs[1], 2, "town2"], [rs[2], 1, "town1"]]:
		var r: int = pr[0]
		var f := CState.owner(s, r)
		var ids: Array = []
		for k in int(pr[1]):
			ids.append(_army(s, f, CGrid.site(r), proto))
		cases[str(pr[2])] = ["a", ids]
	# a siege: besiegers of region rs[3] on its ring (one, then three: two cases on two towns of the same pack)
	var sr: int = rs[3]
	var so := CState.owner(s, sr)
	var f2 := 1 if so != 1 else 2
	CState.set_dip(s, f2, so, CState.WAR)
	var gar := _army(s, so, CGrid.site(sr), proto)
	var ring: Array = []
	for d in CGrid.disc(CGrid.site(sr), 1):
		if d != CGrid.site(sr) and CGrid.region(d) >= 0:
			ring.append(d)
	var b3: Array = []
	for k in mini(3, ring.size()):
		b3.append(_army(s, f2, ring[k], proto))
	var first := CState.army(s, int(b3[0]))
	CRules.start_siege(s, sr, first, -1)
	for a in CState.armies_of(s, f2):
		CRules._set_from(CState.siege_at(s, sr), int(a["id"]), -1)
	cases["siege3"] = ["a", b3 + [gar]]
	# open cells: one, two and three armies on one cell each
	var f3 := CState.owner(s, rs[4])
	if f3 < 0:
		f3 = 0
	for n in [1, 2, 3]:
		var c := _open_cell(rs[4], taken)
		taken.append(c)
		for d in CGrid.disc(c, 4):
			taken.append(d)
		var ids2: Array = []
		for k in n:
			ids2.append(_army(s, f3, c, proto))
		cases["open%d" % n] = ["a", ids2]
	# a single besieger (second siege, on the home of the 3-stack's neighbour)
	if not fproto.is_empty():
		var ff := CState.owner(s, rs[0])
		var dk := CFleet.dock(rs[0])
		var dids: Array = []
		for k in 2:
			dids.append(_fleet(s, fproto, ff, dk, rs[0]))
		cases["dock"] = ["f", dids]
		for n in [1, 3]:
			var sc := _sea_cell(rs[0] if n == 1 else rs[1], taken)
			if sc < 0:
				continue
			taken.append(sc)
			var fids: Array = []
			for k in n:
				fids.append(_fleet(s, fproto, ff, sc, -1))
			cases["sea%d" % n] = ["f", fids]
	cases["town3"][1] = cases["town3"][1]
	return s


func _marks() -> Array:
	# [[key, kind, id]] of every mark to follow
	var out: Array = []
	if story:
		for e in Minis.figure_armies(st):
			out.append(["g%d_%s" % [int(e[0]), str(e[1])], "g", e])
		return out
	for c in cases:
		for id in cases[c][1]:
			out.append(["%s%d" % [cases[c][0], int(id)], str(cases[c][0]), int(id)])
	return out


func _measure(settled: bool) -> void:
	var ov = cs.overlay
	var z: float = ov.zoom
	var inv: Transform2D = ov.xform.affine_inverse()
	var apos: Dictionary = ov.army_positions()
	var fpos: Dictionary = ov.fleet_positions()
	var m: float = ov.mk()
	var sm := maxf(m, 0.8)
	var key_z := snappedf(z, 0.0001)
	if clamp_note < 0.0 and absf(z - float(steps[si - 1][0])) > 0.002:
		clamp_note = z
	if absf(z - float(steps[si - 1][0])) > 0.002 and settled:
		return   # (the pack's minimum zoom is above this step: nothing to compare)
	var anim_step := not settled
	for mk in _marks():
		var key: String = mk[0]
		var kind: String = mk[1]
		var f_s := Vector2.ZERO
		if kind == "a":
			var id: int = mk[2]
			if not apos.has(id):
				continue
			var cpos: Vector2 = apos[id]
			f_s = cpos + Vector2(-9.0, 8.0) * sm
			if settled:
				var pm: Dictionary = Overlay.probe_marks.get(key, {})
				if not pm.is_empty():
					f_s = pm["foot"]
					rel[key] = rel.get(key, {})
					rel[key][key_z] = [((pm["rnd"] as Vector2) - f_s) / float(pm["sm"]), ((pm["bar"] as Vector2) - f_s) / float(pm["sm"])]
				if ov.army_at(f_s) != id:
					tapfail.append("%s z%.2f tap on the foot picked army %d (foot %s, centres %s %s)" % [key, z, ov.army_at(f_s), f_s, cpos, apos.get(ov.army_at(f_s))])
		elif kind == "f":
			var id2: int = mk[2]
			if not fpos.has(id2):
				continue
			f_s = fpos[id2]
			if settled:
				var pf: Dictionary = Overlay.probe_marks.get(key, {})
				var ps := Minis.tile_px(z) / Minis.TILE_M * Minis.ship_k(z)
				if not pf.is_empty():
					rel[key] = rel.get(key, {})
					rel[key][key_z] = [((pf["rnd"] as Vector2) - f_s) / ps, Vector2.ZERO]
				if ov.fleet_at(f_s) != id2:
					tapfail.append("%s z%.2f tap on the foot picked fleet %d" % [key, z, ov.fleet_at(f_s)])
		else:
			var e: Array = mk[2]
			var small: bool = Quality.is_low() or m < Minis.FIG_SMALL_MK
			var pl: Array = cs.minis._fig_place(e, apos, m, small, Rect2(-1000, -1000, 4000, 4000))
			if pl.is_empty():
				continue
			f_s = pl[0]
		var mp: Vector2 = inv * f_s
		if not foot.has(key):
			foot[key] = {}
		if not anim_step:
			foot[key][key_z] = mp
		else:
			if not anim.has(key):
				anim[key] = []
			(anim[key] as Array).append([z, mp])


func _process(_d: float) -> bool:
	frame += 1
	if frame == 20:
		cs.close_dialog()
		cs.cover.visible = false
	if frame < 20:
		return false
	if wait > 0:
		wait -= 1
		return false
	if si > 0:
		var prev: Array = steps[si - 1]
		_measure(bool(prev[1]))
	if si >= steps.size():
		_report()
		return true
	var step: Array = steps[si]
	si += 1
	cs.focus_region(view_r, float(step[0]))
	wait = (40 if si == 1 else 12) if bool(step[1]) else 2
	return false


func _tol(z: float) -> float:
	return TOL_NEAR if z >= 0.6 - 0.001 else TOL_FAR


func _report() -> void:
	var worst := 0.0
	var worst_key := ""
	var rows: Dictionary = {}   # case -> {zoom -> worst offset}
	var case_of := {}
	for c in cases:
		for id in cases[c][1]:
			case_of["%s%d" % [cases[c][0], int(id)]] = c
	for key in foot:
		var d: Dictionary = foot[key]
		var ref_z := snappedf(1.0, 0.0001)
		if not d.has(ref_z):
			continue
		var p0: Vector2 = d[ref_z]
		var cn: String = case_of.get(key, "story")
		if not rows.has(cn):
			rows[cn] = {}
		for z in d:
			var off: float = (d[z] as Vector2).distance_to(p0)
			rows[cn][z] = maxf(float(rows[cn].get(z, 0.0)), off)
			if off > _tol(float(z)):
				fails += 1
				print("FAIL ", key, " (", cn, ") zoom ", z, ": foot ", snappedf(off, 0.01), " map px from its zoom 1.0 place")
			if off > worst:
				worst = off
				worst_key = "%s zoom %s" % [key, z]
		# the run of in-between zooms
		for e in anim.get(key, []):
			var off2: float = (e[1] as Vector2).distance_to(p0)
			if off2 > _tol(float(e[0])):
				fails += 1
				print("FAIL ", key, " (", cn, ") zoom ", snappedf(float(e[0]), 0.001), " (animation): foot ", snappedf(off2, 0.01))
			if off2 > worst:
				worst = off2
				worst_key = "%s zoom %.2f (animation)" % [key, float(e[0])]
	# the roundel and bar stay on the mark: same offset in the mark's own units at every settled zoom
	var rel_worst := 0.0
	var rel_key := ""
	for key in rel:
		var base_v = null
		for z in rel[key]:
			if base_v == null:
				base_v = rel[key][z]
				continue
			for i in 2:
				var dr := ((rel[key][z][i] as Vector2) - (base_v[i] as Vector2)).length()
				if dr > rel_worst:
					rel_worst = dr
					rel_key = "%s zoom %s part %d" % [key, z, i]
	if rel_worst > 0.02:
		fails += 1
		print("FAIL roundel / bar offsets change with the zoom: up to ", snappedf(rel_worst, 0.001), " of the mark's scale (", rel_key, ")")
	for t in tapfail:
		fails += 1
		print("FAIL ", t)
	if table:
		var names: Array = rows.keys()
		names.sort()
		var line := "case        "
		for z in ZOOMS:
			line += "%6.2f" % z
		print(line)
		for cn in names:
			line = "%-12s" % cn
			for z in ZOOMS:
				line += "%6.2f" % float(rows[cn].get(snappedf(z, 0.0001), -1.0))
			print(line)
	if clamp_note >= 0.0:
		print("(a step below the pack's minimum zoom was clamped to ", snappedf(clamp_note, 0.001), ")")
	if OS.get_cmdline_user_args().has("--dump"):
		for key in foot:
			print("DUMP ", key, " ", case_of.get(key, "?"), " map foot at 1.0 ", foot[key].get(1.0, Vector2.ZERO), " first anim ", (anim.get(key, [[0, Vector2.ZERO]])[0]), " settled ", foot[key])
	print("worst foot offset ", snappedf(worst, 0.01), " map px (", worst_key, "); roundel / bar relative change ", snappedf(rel_worst, 0.001), "; ", foot.size(), " marks; sites ", Minis.on_sites, " ships ", Minis.on_ships)
	print("RESULT: ", "PASS" if fails == 0 else "FAIL")
	quit(1 if fails > 0 else 0)
