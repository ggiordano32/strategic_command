extends SceneTree
## The campaign map mirrors the rules' contact reach (needs a window):
##   godot --script res://tests/touch_view_test.gd
## Contact ("next to") is CGrid.touch, a disc of the old cell's reach: at 10 px cells offsets (3, 1) and (2, 2) touch,
## (3, 2) does not. Two of our armies: CRules.merge_check and the map's merge tap agree (an immediate merge order
## only where they touch). Two of our fleets: CFleet._fmerge and the Join action agree ((2, 1) and (3, 1) merge,
## (3, 2) is "too far apart" and gets no order). The army the march preview marks as a merge target is one that touches
## a cell the march reaches (CGrid.touch_cells), and CRules.held_zones gives back, of an enemy's zone, the cells that
## touch it (the square ring when the march starts touching that enemy). Exits 0 on success, 1 on failure.

const CampaignScreen := preload("res://game/campaign/campaign_screen.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")

var cs: CampaignScreen
var frame := 0
var started := false
var failures := 0
var mk := -1


func _initialize() -> void:
	Input.use_accumulated_input = false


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


func _main() -> void:
	await _run()
	print("RESULT: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(0 if failures == 0 else 1)


## A cell whose block of radius 6 around it is all land (sea = false) or all sea, clear of every site; -1 none.
func _open_cell(sea: bool) -> int:
	var sites: Array = []
	for r in CData.region_count():
		sites.append(CGrid.site(r))
	for c in CGrid.count():
		var x := CGrid.cx(c)
		var y := CGrid.cy(c)
		if x < 8 or y < 8:
			continue
		var ok := true
		for dy in range(-6, 7):
			for dx in range(-6, 7):
				var j := CGrid.at(x + dx, y + dy)
				if j < 0 or CFleet.is_sea(j) != sea:
					ok = false
					break
				if not sea:
					for s in sites:
						if CGrid.cheb(j, int(s)) <= 3:
							ok = false
							break
				if not ok:
					break
			if not ok:
				break
		if ok:
			return c
	return -1


func _off(c: int, dx: int, dy: int) -> int:
	return CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c) + dy)


func _army_at(src: Dictionary, c: int, f: int = -1) -> int:
	var na := src.duplicate(true)
	if f < 0:
		f = int(src["f"])
	na["f"] = f
	na["id"] = CRules.new_army_id(cs.st, f)
	cs.st["factions"][f]["next_army"] = int(cs.st["factions"][f]["next_army"]) + 1
	na["moved"] = 0
	na["busy"] = 0
	na["dest_x"] = -1
	na["dest_y"] = -1
	na["tgt"] = -1
	na["dest_army"] = -1
	CState.place(na, c)
	CRules._insert_army(cs.st, na)
	return int(na["id"])


func _fleet_at(id: int, c: int) -> Dictionary:
	return {"id": id, "f": mk, "x": CGrid.cx(c), "y": CGrid.cy(c), "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}


func _has_order(t: String) -> bool:
	for o in cs.orders:
		if str(o["t"]) == t:
			return true
	return false


func _clear() -> void:
	cs.orders = []
	cs.moves = []
	cs.merge_tap = -1
	cs._replan()


func _run() -> void:
	CData.use_pack("west")
	mk = CData.faction_index("miskito")
	var st := CState.new_campaign("Touch", 3, [mk], {}, [], "west")
	var enemy := CData.faction_index("spain")
	if enemy < 0 or enemy == mk:
		enemy = (mk + 1) % CData.FACTIONS.size()
	CState.set_dip(st, mk, enemy, CState.WAR)
	var src: Dictionary = (CState.armies_of(st, mk)[0] as Dictionary).duplicate(true)
	var units: Array = src["units"]
	while units.size() > 2:
		units.pop_back()
	var keep: Array = []
	for a in st["armies"]:
		if int(a["f"]) != mk:
			keep.append(a)
	st["armies"] = keep
	cs = CampaignScreen.new()
	cs.open({"state": st, "session": {"subs": [], "plans": {}, "seen": {}}}, "touch_view_test")
	root.add_child(cs)
	await process_frame
	await process_frame
	if cs.dialog.visible:
		cs.close_dialog()
	cs.cover.visible = false
	var land := _open_cell(false)
	var sea := _open_cell(true)
	_check(land >= 0 and sea >= 0 and enemy >= 0, "touch_view: an open land cell (%d), open water (%d) and an enemy faction (%d)" % [land, sea, enemy])
	_check(CGrid.s() == 2 and CGrid.touch_d(3, 1) and CGrid.touch_d(2, 2) and not CGrid.touch_d(3, 2), "touch_view: the disc at s = 2: (3, 1) and (2, 2) touch, (3, 2) does not")

	# 1. Armies: (3, 1), (3, 2), (2, 2)
	var a0 := _army_at(src, land)
	var cases := [[Vector2i(3, 1), true], [Vector2i(3, 2), false], [Vector2i(2, 2), true]]
	for cse in cases:
		var d: Vector2i = cse[0]
		var want: bool = cse[1]
		var b0 := _army_at(src, _off(land, d.x, d.y))
		cs._replan()
		_clear()
		var rule := CRules.merge_check(cs.ps, mk, a0, b0) == ""
		var sa := CState.army(cs.ps, a0)
		var view_why := cs.merge_why(sa, b0)
		cs.select_army(a0)
		cs.set_join(a0, b0, true)
		var merge_order := _has_order("merge")
		_check(rule == want, "touch_view: army merge_check at %s is %s (the rule: %s)" % [str(d), want, rule])
		_check(merge_order == want, "touch_view: the army merge tap at %s gives an immediate merge order: %s (want %s; merge_why '%s')" % [str(d), merge_order, want, view_why])
		_clear()
		# take b0 away again
		var left: Array = []
		for a in cs.st["armies"]:
			if int(a["id"]) != b0:
				left.append(a)
		cs.st["armies"] = left
		cs._replan()

	# 2. Fleets: (2, 1), (3, 1), (3, 2)
	var f0 := 8001
	var fl_cases := [[Vector2i(2, 1), true], [Vector2i(3, 1), true], [Vector2i(3, 2), false]]
	for cse in fl_cases:
		var d: Vector2i = cse[0]
		var want: bool = cse[1]
		cs.st["fleets"] = [_fleet_at(f0, sea), _fleet_at(f0 + 1, _off(sea, d.x, d.y))]
		cs.st["next_fleet"] = f0 + 2
		cs._replan()
		_clear()
		var probe: Dictionary = cs.st.duplicate(true)
		var why := CFleet._fmerge(probe, mk, f0, f0 + 1)
		_check((why == "") == want and (want or why == "too far apart"), "touch_view: _fmerge at %s: '%s' (want %s)" % [str(d), why, "success" if want else "too far apart"])
		cs.select_fleet(f0)
		cs.join_fleet(f0, f0 + 1, true)
		_check(_has_order("fmerge") == want, "touch_view: the Join of a fleet at %s gives an fmerge order: %s (want %s)" % [str(d), _has_order("fmerge"), want])
		_check((cs._own_fleet_beside(_off(sea, d.x, d.y)) == f0) == want or (cs._own_fleet_beside(_off(sea, d.x, d.y)) == f0 + 1),
			"touch_view: _own_fleet_beside agrees with touch at %s" % str(d))
		_clear()
	cs.st["fleets"] = []
	cs._replan()

	# 3. The march preview against an enemy army: merge marks and held_zones
	var e0 := _army_at(src, _off(land, 0, 0), enemy)
	var e_cell := CState.cell(CState.army(cs.st, e0))
	var m0 := _army_at(src, _off(land, 5, 3))   # our marching army, clear of the enemy
	var m1 := _army_at(src, _off(land, 5, -4))    # our army on the far side, to merge into
	cs._replan()
	var sm := CState.army(cs.ps, m0)
	var em := CState.army(cs.ps, e0)
	_check(CRules.zone_r(cs.ps, em) > 0, "touch_view: the enemy army holds a zone (radius %d)" % CRules.zone_r(cs.ps, em))
	for starts_touching in [false, true]:
		var start: int = _off(e_cell, 2, 1) if starts_touching else _off(e_cell, -4, 0)
		var mv: Dictionary = (cs.ps["armies"] as Array)[0]
		for a in cs.ps["armies"]:
			if int(a["id"]) == m0:
				CState.place(a, start)
				mv = a
		var zm := PackedInt32Array()
		zm.resize(CGrid.count())
		zm.fill(0)
		CRules.held_zones(cs.ps, mv, zm)
		var expect := CGrid.ring_cells(e_cell) if CGrid.touch(e_cell, start) else CGrid.touch_cells(e_cell)
		var restored := PackedInt32Array()
		for c in CGrid.disc_m(e_cell, CRules.zone_r(cs.ps, em)):
			if zm[c] == 0:
				restored.append(c)
		var exp_sorted := Array(expect)
		exp_sorted.sort()
		var got := Array(restored)
		got.sort()
		_check(CGrid.touch(e_cell, start) == starts_touching and got == exp_sorted,
			"touch_view: held_zones leaves free the %d cells of %s when the march starts %s the enemy (got %d)" % [
				exp_sorted.size(), "the square ring" if starts_touching else "the touch disc", "touching" if starts_touching else "clear of", got.size()])
	# the view's merge marks: an army of ours is a merge target when it touches a cell the march reaches
	var rt := PackedInt32Array()
	rt.resize(CGrid.count())
	rt.fill(1)
	var target_c := CState.cell(CState.army(cs.ps, m1))
	var probe_near := _off(target_c, -3, 1)    # touching m1
	var probe_far := _off(target_c, -3, 2)     # not touching m1
	for a in cs.ps["armies"]:
		if int(a["id"]) == m0:
			CState.place(a, _off(land, 5, 1))
	sm = CState.army(cs.ps, m0)
	rt[probe_far] = 0
	var marked := false
	for m in cs._merge_marks(sm, rt):
		if int(m[0]) == m1:
			marked = true
	_check(not marked, "touch_view: a march reaching only a cell at (3, 2) from an army does not mark it for a merge")
	rt[probe_near] = 0
	marked = false
	for m in cs._merge_marks(sm, rt):
		if int(m[0]) == m1:
			marked = true
	# (merge_why must also pass: the preview marks only a merge a tap would accept)
	var why_m := cs.merge_why(sm, m1)
	_check(marked and why_m == "", "touch_view: a march reaching a cell at (3, 1) from an army marks it, and the tap would merge (merge_why '%s', marked %s)" % [why_m, marked])
