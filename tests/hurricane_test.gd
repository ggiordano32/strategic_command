extends SceneTree
## The hurricane rules of 2026-11-19 (docs/design/sea.md "Hurricanes, as built, 2026-11-19"):
##   godot --headless --script res://tests/hurricane_test.gd
## None outside the season over 200 seeded years, never two alive, never one born the turn after one died, the disc
## and the track within their share of the sea, the forecast band = the cells the next move really covers, a docked
## fleet is safe, two clients reach one hash through a storm's life, the AI fleet leaves a forecast band, Rome has none.
## Exits 0 on success, 1 on failure.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CStorm := preload("res://campaign/cstorm.gd")
const CAIFleet := preload("res://campaign/cai_fleet.gd")

var failures := 0


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _init() -> void:
	CData.use_pack("rome")
	var rs := CState.new_campaign("r", 3, [])
	_check(not CStorm.on(rs) and not CStorm.pack_on(), "Rome: no hurricanes (STORM_BOX empty)")
	CData.use_pack("west")
	var st := CState.new_campaign("w", 11, [], {}, [], "west")
	var sea := 0
	for c in CGrid.count():
		if CFleet.is_sea(c):
			sea += 1
	_years(st, sea)
	_forecast(st)
	_docked(st)
	_lockstep()
	_ai(st)
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


## Cells of sea within radius r (cells) of the segment a-b (centi-cells).
func _band(ax: int, ay: int, bx: int, by: int, r: int, into: Dictionary) -> void:
	for y in range(maxi(mini(ay, by) / 100 - r - 1, 0), mini(maxi(ay, by) / 100 + r + 2, CGrid.height())):
		for x in range(maxi(mini(ax, bx) / 100 - r - 1, 0), mini(maxi(ax, bx) / 100 + r + 2, CGrid.width())):
			var c := CGrid.at(x, y)
			if c >= 0 and CFleet.is_sea(c) and CStorm.seg_d2(CStorm.cpx(c), CStorm.cpy(c), ax, ay, bx, by) <= r * r * 10000:
				into[c] = 1


## 200 seeded years of the storm machinery alone (the strike and the formation), the state otherwise empty.
func _years(st0: Dictionary, sea: int) -> void:
	var st := st0.duplicate(true)
	st["fleets"] = []
	st["armies"] = []
	var years := 200
	var born_turn: Array = []
	var last_death := -99
	var bad_season := 0
	var two := 0
	var after_death := 0
	var disc_max := 0
	var track_max := 0
	var tr_seen := {}
	var by_year := {}
	var heads_ok := true
	var winter := 0
	for t in years * 2:
		st["turn"] = t
		st["events"] = []
		CStorm.turn(st)
		var n := CStorm.storms(st).size()
		if n > 0 and not CStorm.season(t + 1):
			winter += 1
		if n > 1:
			two += 1
		for e in st["events"]:
			if str(e["k"]) == "storm_end":
				last_death = t
				if tr_seen.has(int(e["id"])):
					(tr_seen[int(e["id"])]["tr"] as Array).append([int(e["x"]), int(e["y"])])
		for s in CStorm.storms(st):
			var id := int(s["id"])
			if not tr_seen.has(id):
				tr_seen[id] = {"born": t, "tr": []}
				born_turn.append(t)
				if not CStorm.season(t + 1):
					bad_season += 1
				if last_death == t:
					after_death += 1
				var d := {}
				_band(int(s["px"]), int(s["py"]), int(s["px"]), int(s["py"]), int(s["r"]), d)
				disc_max = maxi(disc_max, d.size())
				by_year[(t + 1) / 2] = int(by_year.get((t + 1) / 2, 0)) + 1
			tr_seen[id]["tr"] = (s["tr"] as Array).duplicate(true)
			tr_seen[id]["r"] = int(s["r"])
			if int(s["h"]) not in [12, 13] or int(s["life"]) != 1:
				heads_ok = false
	for id in tr_seen:
		var cells := {}
		var trk: Array = tr_seen[id]["tr"]
		for i in range(trk.size() - 1):
			_band(int(trk[i][0]) * 100 + 50, int(trk[i][1]) * 100 + 50, int(trk[i + 1][0]) * 100 + 50, int(trk[i + 1][1]) * 100 + 50, 8, cells)
		if trk.size() >= 1:
			_band(int(trk[-1][0]) * 100 + 50, int(trk[-1][1]) * 100 + 50, int(trk[-1][0]) * 100 + 50, int(trk[-1][1]) * 100 + 50, 8, cells)
		track_max = maxi(track_max, cells.size())
	var none := 0
	for y in years:
		if not by_year.has(y):
			none += 1
	var per := float(born_turn.size()) / years
	_check(bad_season == 0 and not born_turn.is_empty(), "none outside the season: %d storms in %d years, all formed for a summer turn" % [born_turn.size(), years])
	_check(two == 0, "never two alive at once")
	_check(after_death == 0, "never one born on the tick one died (a storm dies at the end of its summer turn; the next can form only at the end of the winter after, for the next summer)")
	_check(per >= 0.4 and per <= 0.6 and none * 3 >= years, "%.2f storms a season year, %d of %d years with none" % [per, none, years])
	_check(disc_max * 100 <= sea * 8, "a storm's disc: at most %d sea cells = %.2f %% of the sea (limit 8 %%)" % [disc_max, 100.0 * disc_max / sea])
	_check(track_max * 100 <= sea * 20, "a storm's whole track: at most %d sea cells = %.2f %% of the sea (limit 20 %%)" % [track_max, 100.0 * track_max / sea])
	_check(heads_ok, "every storm has one move to make, heading west or west-north-west")
	_check(winter == 0, "no storm is ever on the map at the end of a winter turn")


## The forecast band is exactly what the next move covers: fleets in open water on every cell of the neighbourhood.
func _forecast(st0: Dictionary) -> void:
	var st := st0.duplicate(true)
	var s := {"id": 1, "px": 9000, "py": 6000, "h": 12, "v": 2800, "r": 7, "life": 2, "born": 0, "yr": 1650,
		"nm": "San Test", "tr": [[90, 60]], "lost": [], "ports": 0, "men": 0, "gold": 0}
	var ok_all := true
	var count := 0
	for pass_i in 2:  # the first move, then the curve
		var fleets: Array = []
		var id := 1000
		var cells: Array = []
		for y in range(maxi(int(s["py"]) / 100 - 20, 0), mini(int(s["py"]) / 100 + 21, CGrid.height())):
			for x in range(maxi(int(s["px"]) / 100 - 45, 0), mini(int(s["px"]) / 100 + 25, CGrid.width())):
				var c := CGrid.at(x, y)
				if c < 0 or not CFleet.is_sea(c) or (x + y) % 3 != 0:
					continue
				var far := true
				for r in CData.region_count():
					if CFleet.harbour(r) >= 0 and CGrid.cheb(CFleet.harbour(r), c) <= CFleet.PORT_CELLS + 1:
						far = false
				if not far:
					continue
				id += 1
				var f := {"id": id, "f": 0, "x": x, "y": y, "ships": [{"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}
				fleets.append(f)
				cells.append(c)
		var sp := st.duplicate(true)
		sp["fleets"] = fleets
		sp["armies"] = []
		sp["storms"] = [s.duplicate(true)]
		var ss: Dictionary = CStorm.storms(sp)[0]
		var forecast := {}
		for c in cells:
			if CStorm.in_cone(ss, c):
				forecast[c] = 1
		CStorm.strike_all(sp)
		var hit := {}
		var alive := {}
		for f in sp["fleets"]:
			alive[int(f["id"])] = f
		for i in fleets.size():
			var fid := 1001 + i
			var f: Variant = alive.get(fid)
			if f == null or (f["ships"][0] as Dictionary)["h"] != 100:
				hit[cells[i]] = 1
		for c in cells:
			count += 1
			if forecast.has(c) != hit.has(c):
				ok_all = false
		_check(not forecast.is_empty() and forecast.size() == hit.size(), "move %d: the forecast band holds %d fleets' cells, the strike hit %d (%d in the field)" % [
			pass_i + 1, forecast.size(), hit.size(), cells.size()])
		var moved: Dictionary = (CStorm.storms(sp)[0]) if not CStorm.storms(sp).is_empty() else {}
		if moved.is_empty():
			break
		s = moved.duplicate(true)
		s["tr"] = (s["tr"] as Array).duplicate(true)
	_check(ok_all and count > 100, "the forecast band equals the cells really covered, cell by cell (%d cells)" % count)


## A docked fleet is safe; one lying off the same quay is not.
func _docked(st0: Dictionary) -> void:
	var st := st0.duplicate(true)
	var hv := CData.region_index("havana")
	var dock := CFleet.dock(hv)
	var off := -1
	for j in CGrid.disc(dock, 4):
		if CFleet.is_sea(j) and j != dock:
			off = j
			break
	var a := {"id": 970, "f": 0, "x": CGrid.cx(dock), "y": CGrid.cy(dock), "ships": [], "carry": [], "moved": 0}
	for i in 6:
		(a["ships"] as Array).append({"t": "galleon", "h": 100, "c": 100})
	a["in"] = hv
	var b := a.duplicate(true)
	b.erase("in")
	b["id"] = 971
	b["x"] = CGrid.cx(off)
	b["y"] = CGrid.cy(off)
	st["fleets"] = [a, b]
	st["armies"] = []
	var s := {"id": 1, "px": CStorm.cpx(dock), "py": CStorm.cpy(dock), "h": 12, "v": 2800, "r": 7, "life": 2, "born": 0, "yr": 1650,
		"nm": "San Test", "tr": [[CGrid.cx(dock), CGrid.cy(dock)]], "lost": [], "ports": 0, "men": 0, "gold": 0}
	st["storms"] = [s]
	var docked := CFleet.docked(CFleet.fleet(st, 970))
	CStorm.strike(st, s, CStorm.cpx(dock), CStorm.cpy(dock), CStorm.cpx(dock), CStorm.cpy(dock))
	var ha := 0
	for sh in CFleet.fleet(st, 970).get("ships", []):
		ha += int(sh["h"])
	var hb := 0
	for sh in CFleet.fleet(st, 971).get("ships", []):
		hb += int(sh["h"])
	_check(docked == hv and ha == 600 and hb < ha, "a docked fleet is untouched (hull %d of 600, docked in %d); the same six galleons lying off the quay keep %d" % [ha, docked, hb])


## Two clients with the same submissions: one hash a turn through a storm's whole life.
func _lockstep() -> void:
	var a := CState.new_campaign("w", 1000, [], {}, [], "west")
	var b := CState.new_campaign("w", 1000, [], {}, [], "west")
	var same := true
	var seen_storm := false
	var turns := 0
	for t in 14:
		a = CTurn.resolve_turn(a, [])
		b = CTurn.resolve_turn(b, [])
		turns += 1
		if CState.hash_text(a) != CState.hash_text(b):
			same = false
		if not CStorm.storms(a).is_empty():
			seen_storm = true
	_check(same and seen_storm, "two clients: one state hash on each of %d turns, a storm at sea in them" % turns)
	var js := CState.from_json(CState.to_json(a))
	_check(CState.hash_text(js) == CState.hash_text(a), "a state with a storm round-trips JSON with the same hash")


## An AI fleet inside the forecast band leaves it; one outside stays out of it.
func _ai(st0: Dictionary) -> void:
	var st := st0.duplicate(true)
	var ai := CData.faction_index("dutch")
	var open := -1
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) >= 3 and CGrid.cx(c) > 100 and CGrid.cx(c) < 140 and CGrid.cy(c) > 30:
			var clear := true
			for r in CData.region_count():
				if CFleet.harbour(r) >= 0 and CGrid.cheb(CFleet.harbour(r), c) <= CFleet.PORT_CELLS + 1:
					clear = false
			if clear:
				open = c
				break
	var fl := {"id": 990, "f": ai, "x": CGrid.cx(open), "y": CGrid.cy(open), "ships": [{"t": "frigate", "h": 100, "c": 100}, {"t": "sloop", "h": 100, "c": 100}],
		"carry": [], "moved": 0}
	st["fleets"] = [fl]
	var s := {"id": 1, "px": CStorm.cpx(open) + 1500, "py": CStorm.cpy(open), "h": 12, "v": 2800, "r": 7, "life": 2, "born": 0, "yr": 1650,
		"nm": "San Test", "tr": [[CGrid.cx(open) + 15, CGrid.cy(open)]], "lost": [], "ports": 0, "men": 0, "gold": 0}
	st["storms"] = [s]
	var mvs: Array = []
	var fm: Array = []
	CAIFleet.act(st, ai, mvs, fm)
	var to := int(fm[0][1]) if not fm.is_empty() else -1
	_check(CStorm.danger(st, open) and to >= 0 and not CStorm.danger(st, to), "the AI fleet in the forecast band sails out of it (to %d)" % to)
	# Calm sea: the same fleet is not frozen by a storm far away (its band does not reach it): it may act, never run into the band.
	s["px"] = CStorm.cpx(open) + 9000
	s["tr"] = [[CGrid.cx(open) + 90, CGrid.cy(open)]]
	var fm2: Array = []
	CAIFleet.act(st, ai, [], fm2)
	var into := false
	for m in fm2:
		if CStorm.danger(st, int(m[1])):
			into = true
	_check(not CStorm.danger(st, open) and not into, "a storm far off: the fleet is not in the band and sails nowhere into it")
