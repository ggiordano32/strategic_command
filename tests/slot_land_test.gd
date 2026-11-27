extends SceneTree
## Banners stand on land and ships on water (2026-11-26; view only: MapOverlay.stack_feet, row_feet, dock_feet, army_feet,
## fleet_feet). Both packs. 1. Every region's town with 1 to 4 armies inside: every foot on land, else counted as a fall-back
## (a stack the rule could not seat); a town whose old straight column was wholly on land gets exactly the old feet.
## 2. Rows: every 5th land cell with sea within 5 cells, 2 and 3 free armies on it: every foot on land or counted (share under
## 5 %); inland cells (none with a foot of the old row off land) keep the old feet exactly. 3. Fleets: every port, 1 to 3 docked:
## on water or counted; 2 and 3 fleets sharing a sea cell beside land (every 5th): on water or counted.
## 4. Plans off (Minis.plans_on false): a docked fleet's foot is 30 px clear of its town's banners or counted.
##   godot --headless --path . -s tests/slot_land_test.gd
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CRules := preload("res://campaign/crules.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const Minis := preload("res://game/campaign/minis_layer.gd")
const Overlay := preload("res://game/campaign/map_overlay.gd")

var fails := 0
var proto: Array = []
var fproto: Dictionary = {}


func _chk(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)


func _fresh(base: Dictionary) -> Dictionary:
	var s := CState.copy(base)
	s["armies"] = []
	s["sieges"] = []
	s["battles"] = []
	s["fleets"] = []
	return s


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


func _row_ok_land(c0: Vector2, n: int) -> bool:
	for k in n:
		if not Overlay.foot_on_land(c0 + Vector2((k - (n - 1) * 0.5) * Overlay.SLOT_X, 0)):
			return false
	return true


func _near(c: int, rad: int, sea: bool) -> bool:
	for d in CGrid.disc(c, rad):
		if (CGrid.region(d) == -1) == sea and d != c:
			return true
	return false


## The first pass's order (column down, right, left, row above, then column 0 down), kept here to count against.
func _first_pass_feet(first: Vector2, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var col_down := 0
	for col in [0, 1, -1]:
		var j := 0
		while out.size() < n:
			var q := first + Vector2(col * Overlay.SLOT_X, j * Overlay.SLOT_Y)
			if (j > 0 or col != 0) and not Overlay.foot_on_land(q):
				break
			out.append(q)
			j += 1
		if col == 0:
			col_down = j
		if out.size() >= n:
			return out
	for col in [0, 1, -1]:
		if out.size() >= n:
			break
		var q2 := first + Vector2(col * Overlay.SLOT_X, -Overlay.SLOT_Y)
		if Overlay.foot_on_land(q2):
			out.append(q2)
	var k := col_down
	while out.size() < n:
		out.append(first + Vector2(0, k * Overlay.SLOT_Y))
		k += 1
	return out


## The second pass's order (columns 0 -1 -2 -3 2 3 1 each ending at its first slot off land, then the row above), kept to count against.
func _second_pass_feet(first: Vector2, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var col_down := 0
	for col in [0, -1, -2, -3, 2, 3, 1]:
		var j := 0
		while out.size() < n and (j < 4 or col == 0):
			var q := first + Vector2(col * Overlay.SLOT_X, j * Overlay.SLOT_Y)
			if (j > 0 or col != 0) and not Overlay.foot_on_land(q):
				break
			out.append(q)
			j += 1
		if col == 0:
			col_down = j
		if out.size() >= n:
			return out
	for col in [-1, -2, 2, 0, 1]:
		if out.size() >= n:
			break
		var q2 := first + Vector2(col * Overlay.SLOT_X, -Overlay.SLOT_Y)
		if Overlay.foot_on_land(q2):
			out.append(q2)
	var k := col_down
	while out.size() < n:
		out.append(first + Vector2(0, k * Overlay.SLOT_Y))
		k += 1
	return out


func _slot_of(q: Vector2, p0: Vector2) -> Vector2i:
	return Vector2i(roundi((q.x - p0.x) / Overlay.SLOT_X), roundi((q.y - p0.y) / Overlay.SLOT_Y))


## (a) every banner after the first touches (eight neighbours, slot units from p0) one placed before it.
func _touch_ok(feet: PackedVector2Array, p0: Vector2, fb: PackedInt32Array, t2: PackedInt32Array) -> bool:
	for k in range(1, feet.size()):
		if k in fb:
			continue
		if Overlay.land_id_at(feet[k]) != Overlay.land_id_at(p0):
			return false
		var sk := _slot_of(feet[k], p0)
		var ok := false
		for m in k:
			var sm := _slot_of(feet[m], p0)
			if absi(sm.x - sk.x) <= 1 and absi(sm.y - sk.y) <= 1 and (k in t2 or Overlay.line_on_land(feet[m], feet[k])):
				ok = true
		if not ok:
			return false
	return true


func _uses_slot(feet: PackedVector2Array, first: Vector2, col: int, row: int) -> bool:
	var q := first + Vector2(col * Overlay.SLOT_X, row * Overlay.SLOT_Y)
	for k in range(1, feet.size()):
		if feet[k].distance_to(q) < 0.01:
			return true
	return false


func _col_land(first: Vector2, n: int) -> bool:
	for k in n:
		if not Overlay.foot_on_land(first + Vector2(0, k * Overlay.SLOT_Y)):
			return false
		if k > 0 and not Overlay.line_on_land(first + Vector2(0, (k - 1) * Overlay.SLOT_Y), first + Vector2(0, k * Overlay.SLOT_Y)):
			return false
	return true


## (d) true if the stack uses (1,0) although a slot of the list before it was free, on land and touching the banners placed
## before it (the stack's banners in order, checked at each step that uses (1,0)).
func _list_before_10(feet: PackedVector2Array, p0: Vector2, n: int) -> bool:
	var before: Array[Vector2i] = []
	var list: Array[Vector2i] = []
	for j in range(1, maxi(n, 1)):
		list.append(Vector2i(0, j))
	for col in [-1, -2]:
		for j in 4:
			list.append(Vector2i(col, j))
	for j in range(1, 4):
		list.append(Vector2i(1, j))
	for j in 4:
		list.append(Vector2i(-3, j))
	for k in feet.size():
		var sk := _slot_of(feet[k], p0)
		if k > 0 and sk == Vector2i(1, 0):
			for c in list:
				if c in before or c == Vector2i(0, 0):
					continue
				var touch := false
				for t in before:
					if absi(t.x - c.x) <= 1 and absi(t.y - c.y) <= 1 and Overlay.line_on_land(p0 + Vector2(t.x * Overlay.SLOT_X, t.y * Overlay.SLOT_Y), p0 + Vector2(c.x * Overlay.SLOT_X, c.y * Overlay.SLOT_Y)):
						touch = true
				if touch and Overlay.foot_on_land(p0 + Vector2(c.x * Overlay.SLOT_X, c.y * Overlay.SLOT_Y)):
					return true
		before.append(sk)
	return false


func _cases(pack: String, base: Dictionary, ov) -> void:
	var keys: Array = ["havana", "port_royal", "santiago_de_cuba"] if pack == "west" else ["apulia"]
	for r in CData.region_count():
		if not (CData.REGIONS[r]["key"] in keys):
			continue
		var s := _fresh(base)
		var f := CState.owner(s, r)
		if f < 0:
			print("  case ", CData.REGIONS[r]["key"], ": no owner")
			continue
		for n in [1, 2, 3, 4]:
			s["armies"] = []
			for k in n:
				_army(s, f, CGrid.site(r))
			ov.state = s
			var first: Vector2 = ov._garrison_centre(r) + Overlay.BANNER_FOOT
			var feet := Overlay.stack_feet(first, n)
			var key := "%s %s n%d" % [pack, CData.REGIONS[r]["key"], n]
			for k in range(0, n):
				_chk(Overlay.foot_on_land(feet[k]), key + ": banner %d on land" % k)
			if CData.REGIONS[r]["key"] == "havana" and n == 4:
				var p0h: Vector2 = feet[0]
				for k in n:
					_chk(Overlay.foot_on_land(feet[k]), "havana 4 (plans %s): banner %d on land" % [str(Minis.plans_on), k])
					_chk(absf(feet[k].x - p0h.x) <= 2.0 * Overlay.SLOT_X + 0.01, "havana 4 (plans %s): banner %d within 2 slots in x" % [str(Minis.plans_on), k])
			var on1 := _uses_slot(feet, first, 1, 0)
			print("  case %s: %s%s" % [key, str(feet), " (uses +1,0)" if on1 else ""])


func _pack(pack: String) -> void:
	print("== ", pack)
	PackView.use_pack(pack)
	Minis.plans_on = true
	var base: Dictionary = CState.new_campaign("Z", 3, [0], {}, [], pack)
	base["humans"] = [0]
	proto = (base["armies"][0]["units"] as Array).duplicate(true)
	fproto = (base["fleets"][0] as Dictionary) if base.has("fleets") and not (base["fleets"] as Array).is_empty() else {}
	var ov := Overlay.new()
	ov.grid = true
	# 1. towns
	var stacks := 0
	var fell := 0
	var old_same := 0
	var old_n := 0
	var moved_towns := {}
	var nodata := 0
	var fb_old := 0   # stacks whose feet are not all on land with the first pass's order
	var slot1_old := 0
	var slot1_new := 0
	var fb_sec := 0
	var fb_total := 0
	var tier2_names: Array = []
	var other_region: Array = []
	var off_names: Array = []
	var moved_first: Array = []
	var row_above := 0
	var inland := 0
	var fell0 := 0   # ... of which the first banner's own place (slot 0, always used) is off land
	var nb_before := 0   # stacks with a banner (not the first) within AVOID_R of another town's mark, before / after the rule
	var nb_after := 0
	var nb_left: Array = []
	var col_moved: Array = []   # inland columns that changed because they ran onto a neighbour
	var fb_after := 0
	var moved_stacks: Array = []
	var off_after: Array = []
	for r in CData.region_count():
		var s := _fresh(base)
		var f := CState.owner(s, r)
		if f < 0:
			nodata += 1
			continue
		for n in [1, 2, 3, 4]:
			s["armies"] = []
			for k in n:
				_army(s, f, CGrid.site(r))
			ov.state = s
			var feet := ov.army_feet()
			var ids: Array = []
			for a in s["armies"]:
				ids.append(int(a["id"]))
			ids.sort()
			var first: Vector2 = ov._garrison_centre(r) + Overlay.BANNER_FOOT
			var old_ok := true
			var all_land := true
			for k in n:
				var oldp := first + Vector2(0, k * Overlay.SLOT_Y)
				if not Overlay.foot_on_land(oldp):
					old_ok = false
				if k > 0 and not Overlay.line_on_land(oldp - Vector2(0, Overlay.SLOT_Y), oldp):
					old_ok = false   # (a column across a water gap is not "inland": the clump rule leaves it)
				var q: Vector2 = feet[ids[k]]
				if not Overlay.foot_on_land(q):
					all_land = false
			stacks += 1
			var oldf := _first_pass_feet(first, n)
			var old_land := true
			for q0 in oldf:
				if not Overlay.foot_on_land(q0):
					old_land = false
			if not old_land:
				fb_old += 1
			if _uses_slot(oldf, first, 1, 0):
				slot1_old += 1
			var nfb := Overlay.stack_feet_fb(first, n)
			var newf: PackedVector2Array = nfb[0]
			var fbi: PackedInt32Array = nfb[1]
			var t2i: PackedInt32Array = nfb[2]
			var avoid: PackedVector2Array = ov.avoid_of(r)
			var nfa := Overlay.stack_feet_fb(first, n, avoid)
			var newa: PackedVector2Array = nfa[0]
			var cnt_b := false
			var cnt_a := false
			for k in range(1, n):
				if Overlay.on_neighbour(newf[k], avoid):
					cnt_b = true
				if Overlay.on_neighbour(newa[k], avoid):
					cnt_a = true
					# (a banner on a neighbour is only tier 3 (in t2) or the fall-back column: never tier 1 or 2)
					_chk((k in (nfa[2] as PackedInt32Array)) or (k in (nfa[1] as PackedInt32Array)), "%s %s n%d: banner %d on a neighbour in tier 1 or 2" % [pack, CData.REGIONS[r]["key"], n, k])
			_chk(newa[0] == newf[0], "%s %s n%d: the first place moved by the rule" % [pack, CData.REGIONS[r]["key"], n])
			_chk(newa.size() == n and (feet[ids[0]] as Vector2) == newa[0], "%s %s n%d: army_feet is not stack_feet with the avoid list" % [pack, CData.REGIONS[r]["key"], n])
			if newa != newf:
				moved_stacks.append("%s n%d" % [CData.REGIONS[r]["key"], n])
			if cnt_b:
				nb_before += 1
			if cnt_a:
				nb_after += 1
				nb_left.append("%s n%d" % [CData.REGIONS[r]["key"], n])
			fb_after += (nfa[1] as PackedInt32Array).size()
			for q0 in newa:
				if not Overlay.foot_on_land(q0):
					off_after.append("%s n%d" % [CData.REGIONS[r]["key"], n])
					break
			if newa != newf and n == 1:
				_chk(false, "n=1 moved by the rule")
			if newa != newf and _col_land(first, 6):
				col_moved.append("%s n%d" % [CData.REGIONS[r]["key"], n])
			if t2i.size() > 0:
				tier2_names.append("%s n%d" % [CData.REGIONS[r]["key"], n])
			# (h) no banner on land stands on another landmass than the first banner's
			for k in newf.size():
				if k in fbi or not Overlay.foot_on_land(newf[k]):
					continue
				if Overlay.land_id_at(newf[k]) != Overlay.land_id_at(newf[0]):
					_chk(false, "%s %s: banner %d on another landmass than the first" % [pack, CData.REGIONS[r]["key"], k])
			if CData.REGIONS[r]["key"] == "bruttium" and n == 2:   # (n = 3 cannot: the toe has only two land slots of the list on its landmass (p0 and (1,-1)); the third falls back)
				for q0 in newf:
					_chk(Overlay.foot_on_land(q0), "bruttium n%d: every banner on land" % n)
			fb_total += fbi.size()
			var p0 := newf[0]
			var reg0 := CGrid.region(Overlay.cell_of_point(newf[0]))
			for q0 in newf:
				var rg := CGrid.region(Overlay.cell_of_point(q0))
				if rg != reg0 and rg >= 0:
					other_region.append("%s n%d" % [CData.REGIONS[r]["key"], n])
					break
			var tag := "%s n%d" % [CData.REGIONS[r]["key"], n]
			_chk(_touch_ok(newf, p0, fbi, t2i), "%s %s: a banner does not touch an earlier one" % [pack, tag])
			var sec := _second_pass_feet(first, n)
			var sec_land := true
			for q0 in sec:
				if not Overlay.foot_on_land(q0):
					sec_land = false
			if not sec_land:
				fb_sec += 1
			var new_land := true
			for q0 in newf:
				if not Overlay.foot_on_land(q0):
					new_land = false
			if not new_land:
				off_names.append(tag)
			if n == 1 and not Overlay.foot_on_land(first):
				var off := p0 - first
				moved_first.append("%s (%d,%d)" % [CData.REGIONS[r]["key"], int(off.x), int(off.y)])
				_chk(off.length() <= 43.0 and Overlay.foot_on_land(p0), "%s %s: first place moved too far or not onto land" % [pack, tag])
			if _uses_slot(newf, p0, 0, -1) or _uses_slot(newf, p0, -1, -1) or _uses_slot(newf, p0, -2, -1) or _uses_slot(newf, p0, 1, -1):
				row_above += 1
			if _uses_slot(newf, p0, 1, 0):
				slot1_new += 1
				# (d) no earlier slot of the list that would have fitted: re-run the rule without (1,0) and its later slots
				var early := _list_before_10(newf, p0, n)
				_chk(not early, "%s %s: (1,0) used while an earlier slot fitted" % [pack, tag])
			if n == 1 and _col_land(first, 6):
				for n6 in range(1, 7):
					var f6 := Overlay.stack_feet(first, n6)
					var same6 := f6.size() == n6
					for k in n6:
						if f6[k] != first + Vector2(0, k * Overlay.SLOT_Y):
							same6 = false
					_chk(same6, "%s %s: inland column for n=%d" % [pack, tag, n6])
				inland += 1
			if old_ok:
				old_n += 1
				var same := true
				for k in n:
					if (feet[ids[k]] as Vector2) != first + Vector2(0, k * Overlay.SLOT_Y):
						same = false
				if not same and (newa != newf):
					same = true   # (moved by the neighbour rule: listed below)
				_chk(same, "%s r%d n%d: old column on land but feet moved" % [pack, r, n])
				if same:
					old_same += 1
			elif not all_land:
				fell += 1
				if not Overlay.foot_on_land(first):
					fell0 += 1
				moved_towns["%s n%d" % [CData.REGIONS[r]["key"], n]] = true
				if n <= 3:
					print("  town fall-back: ", CData.REGIONS[r]["key"], " n=", n)
	print("towns: stacks %d (regions without owner skipped: %d); old column on land %d, exactly old %d; fell back to a foot on water %d (first banner itself off land: %d)" % [stacks, nodata, old_n, old_same, fell, fell0])
	_chk(old_n == old_same, "towns old feet")
	print("bannoff: stacks with a banner (not the first) within %d px of a neighbour's mark: before %d, after %d (of %d); left: %s" % [int(Overlay.AVOID_R), nb_before, nb_after, stacks, str(nb_left)])
	print("bannoff: stacks with a foot off land after: %d %s; fall-back banners after: %d (before %d); inland columns changed: %d %s" % [off_after.size(), str(off_after), fb_after, fb_total, col_moved.size(), str(col_moved)])
	print("bannoff: stacks moved by the rule (%d): %s" % [moved_stacks.size(), str(moved_stacks)])
	_chk(off_after.size() <= off_names.size(), "%s: stacks off land not worse with the avoid rule" % pack)
	_chk(fb_after <= fb_total, "%s: fall-back banners not worse with the avoid rule" % pack)
	_chk(nb_after <= nb_before, "%s: neighbour banners not worse" % pack)
	print("towns: stacks with a foot off land: first pass %d, second pass %d, now %d" % [fb_old, fb_sec, off_names.size()])
	print("  now: ", str(off_names))
	print("towns whose first place moved (%d): %s" % [moved_first.size(), str(moved_first)])
	print("stacks using slot (+1,0): first pass %d, now %d; stacks using the row above: %d; inland towns checked n=1..6: %d" % [slot1_old, slot1_new, row_above, inland])
	print("tier 2 (landmass, no clear line) used by %d stacks: %s" % [tier2_names.size(), str(tier2_names)])
	print("(g) stacks with a banner in another region than the first's: %d %s; fall-back banners: %d" % [other_region.size(), str(other_region), fb_total])
	for nm in other_region:
		_chk(not nm.begins_with("bruttium"), "%s: bruttium stack across a strait" % pack)
	_chk(off_names.size() <= 24, "%s: stacks with a banner off land not above the second pass's 24" % pack)
	_chk(inland > 0, "%s: some inland town" % pack)
	_cases(pack, base, ov)
	if pack == "west":
		Minis.plans_on = false
		_cases(pack, base, ov)
		Minis.plans_on = true
	# 2. rows
	var rows := 0
	var rfell := 0
	var rsame := 0
	var rinland := 0
	var f0 := 0
	var rfell_c := 0   # ... of which the cell's own banner place is off land
	var rfell_n := {2: 0, 3: 0}
	var idx := 0
	var s2 := _fresh(base)
	for c in CGrid.count():
		if not CGrid.passable(c) or CGrid.site_region(c) >= 0:
			continue
		var coastal := _near(c, 5, true)
		if coastal:
			idx += 1
			if idx % 5 != 0:
				continue
		else:
			if c % 97 != 0 or _near(c, 9, true):
				continue
		var near_site := false
		for d in CGrid.disc(c, 2):
			if CGrid.site_region(d) >= 0:
				near_site = true
		if near_site:
			continue
		for n in [2, 3]:
			s2["armies"] = []
			for k in n:
				_army(s2, f0, c)
			ov.state = s2
			var feet := ov.army_feet()
			var c0 := Overlay.cell_point(c) + Overlay.BANNER_FOOT
			var ids2: Array = []
			for a in s2["armies"]:
				ids2.append(int(a["id"]))
			ids2.sort()
			var okl := true
			for id in ids2:
				if not Overlay.foot_on_land(feet[id]):
					okl = false
			rows += 1
			if not okl:
				rfell += 1
				rfell_n[n] += 1
				if not Overlay.foot_on_land(c0):
					rfell_c += 1
			if _row_ok_land(c0, n):
				var same2 := true
				for k in n:
					if (feet[ids2[k]] as Vector2) != c0 + Vector2((k - (n - 1) * 0.5) * Overlay.SLOT_X, 0):
						same2 = false
				_chk(same2, "%s row cell %d n%d old feet" % [pack, c, n])
				rsame += 1
				if not coastal:
					rinland += 1
	var share := 100.0 * rfell / maxf(rows, 1)
	print("rows: %d groups; every foot on land except %d fall-backs (%.2f %%); old straight row kept in %d (inland %d); fall-backs by n %s, cell place itself off land: %d" % [rows, rfell, share, rsame, rinland, str(rfell_n), rfell_c])
	_chk(100.0 * (rfell - rfell_c) / maxf(rows, 1) < 5.0, "rows fall-back share (cell place on land)")
	# 3. fleets docked
	var docks := 0
	var dfell := 0
	for r in CData.region_count():
		var hc := CFleet.harbour(r)
		var dc := CFleet.dock(r)
		var pc := dc if dc >= 0 else hc   # (a fleet lies in the dock cell, the sea cell)
		if pc < 0 or fproto.is_empty():
			continue
		var s3 := _fresh(base)
		for n in [1, 2, 3]:
			s3["fleets"] = []
			for k in n:
				_fleet(s3, 0, pc, r)
			ov.state = s3
			var ff := ov.fleet_feet()
			docks += 1
			var bad := false
			for id in ff:
				if not Overlay.foot_on_water(ff[id]):
					bad = true
			if bad:
				dfell += 1
				print("  dock fall-back: ", CData.REGIONS[r]["key"], " n=", n)
	print("docked: %d groups, %d with a foot not on water" % [docks, dfell])
	# fleets sharing a sea cell
	var sg := 0
	var sfell := 0
	var si := 0
	var s4 := _fresh(base)
	for c in CGrid.count():
		if CGrid.region(c) != -1 or not _near(c, 2, false) or fproto.is_empty():
			continue
		si += 1
		if si % 5 != 0:
			continue
		for n in [2, 3]:
			s4["fleets"] = []
			for k in n:
				_fleet(s4, 0, c, -1)
			ov.state = s4
			var ff2 := ov.fleet_feet()
			sg += 1
			for id in ff2:
				if not Overlay.foot_on_water(ff2[id]):
					sfell += 1
					break
	print("sea cells beside land: %d groups, %d with a foot not on water" % [sg, sfell])
	_chk(sg == 0 or 100.0 * sfell / sg < 8.0, "sea fall-back share")
	# 4. plans off: a fleet in port keeps 30 px off the garrison's banners
	Minis.plans_on = false
	var po := 0
	var pnear := 0
	var pmoved := 0
	for r in CData.region_count():
		var pc2 := CFleet.dock(r)
		if pc2 < 0:
			pc2 = CFleet.harbour(r)
		var own := CState.owner(base, r)
		if pc2 < 0 or own < 0 or fproto.is_empty():
			continue
		for nf in [1, 2, 3]:
			var s5 := _fresh(base)
			for k in 3:
				_army(s5, own, CGrid.site(r))
			for k in nf:
				_fleet(s5, own, pc2, r)
			ov.state = s5
			var ban: PackedVector2Array = Overlay.stack_feet(ov._garrison_centre(r) + Overlay.BANNER_FOOT, 3)
			var ff3 := ov.fleet_feet()
			var ids3 := ff3.keys()
			ids3.sort()
			var got := PackedVector2Array()
			for id in ids3:
				got.append(ff3[id])
			var plain := Overlay.row_feet(Overlay.cell_point(pc2), nf, Overlay.FLEET_SLOT, true, false)   # (a harbour cell may be land: the water rule's own places)
			var key := "%s %s x%d plans off" % [pack, CData.REGIONS[r]["key"], nf]
			for u in nf:
				for v in range(u + 1, nf):
					_chk(got[u].distance_to(got[v]) >= Overlay.FLEET_SLOT - 0.01, key + ": fleets keep their slots apart")
			po += 1
			if Overlay._near_any_of(plain, ban):
				pmoved += 1
				if Overlay._near_any_of(got, ban):
					pnear += 1
				else:
					_chk(Overlay._all_on(got, true), key + ": moved fleets on water")
			else:
				_chk(got == plain, key + ": fleets clear of the banners stay")
	print("plans off: %d port cases, %d had the fleet within 30 px of a banner, %d still within 30 px after the move (as today)" % [po, pmoved, pnear])
	Minis.plans_on = true
	ov.free()


func _initialize() -> void:
	FogView.all_seeing = true
	MapView.load_view_pref()
	MapView.set_style("table", false)
	MapView.set_terrain_view(true, false)
	for p in ["west", "rome"]:
		_pack(p)
	var plans := Minis.plans_on
	Minis.plans_on = plans
	print("RESULT: ", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
