extends SceneTree
## A town's name keeps clear of the marks (2026-11-27; view only: MapOverlay.name_places, marks_all, name_clear).
## Both packs, every town, the three zooms 1.0, 1.6 (the display face starts) and 2.4, and the cases 1, 2, 3 fleets docked,
## 1, 2, 3, 4 armies inside, and 3 armies with 2 fleets. A name is covered when its text box meets a mark box (a banner with its
## count disc and bar, a ship with its count disc) of its own town or of another place (another town's, an army in the open).
## Counted with the rule off (MapOverlay.names_clear false: the names where the old code put them) and on, with the number of
## names at each rule per zoom. The state is set by hand, so the test bumps the overlay's _epoch (the key of its cached positions).
## Headless: the layout is computed from the state, nothing is drawn; the town layer is not there, so the model's size and the
## label lift are the fall-backs (a window shows the real ones: tests/slot_shots.gd).
##   godot --headless --path . -s tests/name_clear_test.gd
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CRules := preload("res://campaign/crules.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const Minis := preload("res://game/campaign/minis_layer.gd")
const Overlay := preload("res://game/campaign/map_overlay.gd")

const ZOOMS := [0.85, 1.0, 1.6, 2.0, 2.4]   # (0.85 and 2.0 added with the symbol test: the zooms of the pictures)
## [armies, fleets]
const CASES := [[0, 1], [0, 2], [0, 3], [1, 0], [2, 0], [3, 0], [4, 0], [3, 2]]

var fails := 0
var proto: Array = []
var fproto: Dictionary = {}


func _chk(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)


func _army(s: Dictionary, f: int, c: int) -> void:
	var id := CRules.new_army_id(s, f)
	s["factions"][f]["next_army"] = int(s["factions"][f]["next_army"]) + 1
	var a := {"id": id, "f": f, "r": CGrid.region(c), "units": proto.duplicate(true), "from": -1, "moved": 0, "busy": 0}
	CState.place(a, c)
	CRules._insert_army(s, a)


func _fleet(s: Dictionary, f: int, c: int, dock_r: int) -> void:
	var fl: Dictionary = fproto.duplicate(true)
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


## True if the name's box (grown by g px) meets one of the symbol boxes.
func _on_symbol(pl: Dictionary, syms: Array, g: float) -> bool:
	return Overlay._meets_any((pl["box"] as Rect2).grow(g), syms)


## The names (of any town) whose box meets a mark in `all` ([box, owner]): {region: [meets an own mark, meets another's mark]}.
func _hits(pl: Dictionary, all: Array) -> Dictionary:
	var out := {}
	for o in pl:
		var b: Rect2 = (pl[o] as Dictionary)["box"]
		var own := false
		var other := false
		for m in all:
			if b.intersects(m[0] as Rect2):
				if int(m[1]) == int(o):
					own = true
				else:
					other = true
		if own or other:
			out[o] = [own, other]
	return out


## A state or zoom was set by hand: the overlay's cached positions are keyed on _epoch (a redraw bumps it), so bump it.
func _put(ov, s: Dictionary, z: float) -> void:
	ov.state = s
	ov.zoom = z
	ov.xform = Transform2D(Vector2(z, 0), Vector2(0, z), Vector2(40.0, 30.0))
	ov._epoch += 1


func _state(base: Dictionary, f: int, pc: int, r: int, na: int, nf: int) -> Dictionary:
	var s := CState.copy(base)
	s["armies"] = []
	s["sieges"] = []
	s["battles"] = []
	s["fleets"] = []
	for k in na:
		_army(s, f, CGrid.site(r))
	for k in nf:
		_fleet(s, f, pc, r)
	return s


func _initialize() -> void:
	FogView.all_seeing = true
	Minis.on_sites = true
	Minis.on_ships = true
	var tot_off := [0, 0, 0]   # names covered: any, by their own town's mark, by another's
	var tot_on := [0, 0, 0]
	var rule3 := {}   # "pack town" -> true: the towns whose name stands at rule 3 somewhere
	var bad: Array = []
	var bad_extra: Array = []   # the same at the two zooms added with the symbol test (0.85, 2.0): reported, not asserted
	var cases := 0
	var own_rule := {}   # "zoom z" -> [rule 0, 1, 2, 3] of the name of the town with the marks
	var all_rule := {}   # "zoom z" -> [rule 0, 1, 2, 3] of every name
	var dock_rule := {}  # "zoom z" -> [rule 0, 1, 2, 3] of the towns with docked fleets (1 fleet), own name
	var maxrise := 0.0
	var sym_off := {}   # "zoom z" -> [names on another town's marker dot with the rule off, on]
	var sym_left: Array = []   # names still on another town's marker dot with the rule on ("pack town zoom")
	var sym_bad := 0   # names at rule 0, 1 or 2 whose box grown by 2 px meets another town's marker dot
	print("note: headless, no town plans: every town is a marker and a name stands at its marker, so this count does not see a name lifted over a painted town (the windowed pictures and slot_shots --why do)")
	for pack in ["west", "rome"]:
		print("== ", pack)
		PackView.use_pack(pack)
		Minis.plans_on = true
		var base: Dictionary = CState.new_campaign("Z", 3, [0], {}, [], pack)
		base["humans"] = [0]
		proto = (base["armies"][0]["units"] as Array).duplicate(true)
		fproto = (base["fleets"][0] as Dictionary) if base.has("fleets") and not (base["fleets"] as Array).is_empty() else {}
		var ov := Overlay.new()
		ov.grid = true
		var off_pack := [0, 0, 0]
		var on_pack := [0, 0, 0]
		for r in CData.region_count():
			var f := CState.owner(base, r)
			if f < 0:
				continue
			var dc := CFleet.dock(r)
			var pc := dc if dc >= 0 else CFleet.harbour(r)
			for cs in CASES:
				if int(cs[1]) > 0 and (pc < 0 or fproto.is_empty()):
					continue
				var s := _state(base, f, pc, r, int(cs[0]), int(cs[1]))
				for z in ZOOMS:
					_put(ov, s, z)
					cases += 1
					var key := "%s %s" % [pack, CData.REGIONS[r]["key"]]
					var zk := "zoom %s" % str(z)
					ov.names_clear = false
					var all0: Array = ov.marks_all()
					var h0 := _hits(ov.name_places(), all0)
					ov.names_clear = true
					var all1: Array = ov.marks_all()
					_chk(all0.size() == all1.size(), "%s: the marks do not depend on the switch" % key)
					var p1: Dictionary = ov.name_places()
					var h1 := _hits(p1, all1)
					if not sym_off.has(zk):
						sym_off[zk] = [0, 0]
					ov.names_clear = false
					var p0s: Dictionary = ov.name_places()
					ov.names_clear = true
					for o in p0s:
						if _on_symbol(p0s[o], ov.symbols_but(o), 0.0):
							sym_off[zk][0] += 1
					for o in p1:
						if _on_symbol(p1[o], ov.symbols_but(o), 0.0):
							sym_off[zk][1] += 1
							var nmk := "%s %s %s" % [pack, CData.REGIONS[o]["key"], zk]
							if not sym_left.has(nmk):
								sym_left.append(nmk)
						if int((p1[o] as Dictionary)["rule"]) < 3 and _on_symbol(p1[o], ov.symbols_but(o), 2.0):
							sym_bad += 1
					for o in h0:
						off_pack[0] += 1
						off_pack[1] += 1 if h0[o][0] else 0
						off_pack[2] += 1 if h0[o][1] else 0
					for o in h1:
						on_pack[0] += 1
						on_pack[1] += 1 if h1[o][0] else 0
						on_pack[2] += 1 if h1[o][1] else 0
						if int((p1[o] as Dictionary)["rule"]) != 3 and not (z in [1.0, 1.6, 2.4]):
							bad_extra.append("%s %s armies %d fleets %d %s rule %d" % [pack, CData.REGIONS[o]["key"], int(cs[0]), int(cs[1]), zk, int((p1[o] as Dictionary)["rule"])])
						elif int((p1[o] as Dictionary)["rule"]) != 3:
							bad.append("%s %s armies %d fleets %d %s rule %d" % [pack, CData.REGIONS[o]["key"], int(cs[0]), int(cs[1]), zk, int((p1[o] as Dictionary)["rule"])])
						else:
							rule3["%s %s" % [pack, CData.REGIONS[o]["key"]]] = true
					if not all_rule.has(zk):
						all_rule[zk] = [0, 0, 0, 0]
						own_rule[zk] = [0, 0, 0, 0]
						dock_rule[zk] = [0, 0, 0, 0]
					for o in p1:
						all_rule[zk][int((p1[o] as Dictionary)["rule"])] += 1
					if p1.has(r):
						own_rule[zk][int((p1[r] as Dictionary)["rule"])] += 1
						if int(cs[0]) == 0 and int(cs[1]) == 1:
							dock_rule[zk][int((p1[r] as Dictionary)["rule"])] += 1
					# no rise above 90 * max(1, zoom) px from where the old code puts the name (rule 1 only)
					ov.names_clear = false
					var p0: Dictionary = ov.name_places()
					for o in p1:
						if int((p1[o] as Dictionary)["rule"]) == 1 and p0.has(o):
							var dy: float = (p0[o]["tp"] as Vector2).y - (p1[o]["tp"] as Vector2).y
							maxrise = maxf(maxrise, dy)
							_chk(dy <= 90.0 + 0.01, "%s %s: rose %.1f px (at most 90)" % [pack, CData.REGIONS[o]["key"], dy])
		print("%s: covered names (any / by own town's mark / by another's) with the rule off %s, on %s" % [pack, off_pack, on_pack])
		for k in 3:
			tot_off[k] += off_pack[k]
			tot_on[k] += on_pack[k]
		ov.free()
	print("(town, case, zoom) tried: ", cases)
	print("TOTAL covered names (any / own / another's): rule off ", tot_off, ", on ", tot_on)
	for zk in all_rule:
		print("  ", zk, ": every name rule 0/1/2/3 = ", all_rule[zk], "; the marked town's name = ", own_rule[zk], "; docked-fleet towns (rule 0/1/2/3) = ", dock_rule[zk])
	for zk in sym_off:
		print("  ", zk, ": names on another town's marker dot, rule off ", sym_off[zk][0], ", on ", sym_off[zk][1])
	print("names still on another town's marker dot with the rule on (%d): %s" % [sym_left.size(), str(sym_left)])
	print("names at rule 0, 1 or 2 meeting another town's marker dot: ", sym_bad)
	_chk(sym_bad == 0, "with the rule on no name at rule 0, 1 or 2 meets another town's marker dot (%d)" % sym_bad)
	print("rule 3 towns: ", rule3.keys())
	print("max rise (px) of a rule 1 name: ", maxrise)
	if not bad.is_empty():
		print("covered with the rule on, not at rule 3 (first 12 of %d): " % bad.size(), bad.slice(0, 12))
	print("covered with the rule on at the added zooms, not at rule 3 (%d): %s" % [bad_extra.size(), str(bad_extra.slice(0, 12))])
	_chk(bad.is_empty(), "with the rule on, a covered name only where the rule is 3 (%d others)" % bad.size())
	_chk(int(tot_on[0]) < int(tot_off[0]), "the rule clears covered names")
	# named cases: [pack, town, armies, fleets, name town] clear of every mark at every zoom (rule off: reported)
	for want in [["west", "havana", 0, 2, "havana"], ["west", "port_royal", 3, 0, "port_royal"], ["rome", "zeugitana", 3, 0, "byzacena"], ["rome", "bruttium", 3, 0, "sicilia_or"]]:
		PackView.use_pack(want[0])
		Minis.plans_on = true
		var base2: Dictionary = CState.new_campaign("Z", 3, [0], {}, [], want[0])
		base2["humans"] = [0]
		proto = (base2["armies"][0]["units"] as Array).duplicate(true)
		fproto = (base2["fleets"][0] as Dictionary)
		var r2 := CData.region_index(want[1])
		var rn := CData.region_index(want[4])
		var f2 := CState.owner(base2, r2)
		var pc2 := CFleet.dock(r2) if CFleet.dock(r2) >= 0 else CFleet.harbour(r2)
		var s2 := _state(base2, f2, pc2, r2, int(want[2]), int(want[3]))
		var ov2 := Overlay.new()
		ov2.grid = true
		for z in ZOOMS:
			_put(ov2, s2, z)
			ov2.names_clear = false
			var off_hit := _hits(ov2.name_places(), ov2.marks_all()).has(rn)
			ov2.names_clear = true
			var pl: Dictionary = ov2.name_places()
			var on_hit := _hits(pl, ov2.marks_all()).has(rn)
			print("%s (%d armies, %d fleets) name of %s zoom %s: covered with the rule off %s, on %s (rule %d)" % [want[1], want[2], want[3], want[4], str(z), off_hit, on_hit, int((pl[rn] as Dictionary)["rule"])])
			_chk(pl.has(rn) and not on_hit, "%s (%d armies, %d fleets): the name of %s is clear at zoom %s" % [want[1], want[2], want[3], want[4], str(z)])
		ov2.free()
	print("RESULT: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
	quit(0 if fails == 0 else 1)
