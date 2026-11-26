extends SceneTree
## The move preview draws the route the rules take (docs/design/ui.md "The move preview is the rules' route (as built,
## 2026-11-25)"):  godot --headless --path . -s tests/route_preview_test.gd [-- --verbose]
## For 20 army moves and 20 fleet moves on each map (West, Rome): the route the view previews (RoutePreview.army /
## RoutePreview.fleet, the one function the drag preview, the planned-order lines and the confirmation call; they call
## CRules.plan_path / CFleet.plan, the functions the turn resolution calls) is compared cell for cell with the cells
## the turn resolution walks (the "moves" / "fmoves" step log of CTurn.resolve_turn), the point it reaches this turn is
## the last cell walked, and a route that stops short says why. Also times one preview on the West map.
## Exits 0 on success, 1 on failure.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CRules := preload("res://campaign/crules.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const RoutePreview := preload("res://game/campaign/route_preview.gd")

var failures := 0
var verbose := false
var rng := 12345
var max_us := 0
var n_us := 0
var sum_us := 0


func _check(ok: bool, what: String) -> void:
	if not ok or verbose:
		print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _rand(n: int) -> int:
	rng = (rng * 1103515245 + 12345) & 0x7FFFFFFF
	return (rng >> 8) % n


func _init() -> void:
	verbose = "--verbose" in OS.get_cmdline_user_args()
	for pack in ["west", "rome"]:
		CState.new_campaign("pack", 1, [], {}, [], pack)
		var hs: Array = []
		for i in CData.faction_count():
			hs.append(i)
		var st := CState.new_campaign("route", 4242, hs, {}, [], pack)
		var h := CData.faction_index("brethren") if pack == "west" else 0
		print("%s: " % pack)
		_armies(st, h, pack)
		_fleets(st, h, pack)
		print("  %s: %d previews that found a route: mean %d us, worst %d us" % [pack, n_us, sum_us / maxi(n_us, 1), max_us])
		max_us = 0
		n_us = 0
		sum_us = 0
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func _time(us: int) -> void:
	max_us = maxi(max_us, us)
	n_us += 1
	sum_us += us


func _resolve(st: Dictionary, h: int, orders: Array) -> Dictionary:
	return CTurn.resolve_turn(st, [CTurn.submission(st, h, orders)])


func _armies(st: Dictionary, _h: int, pack: String) -> void:
	var h := _h
	var mine: Array = st["armies"].duplicate()
	var done := 0
	var detours := 0
	var tries := 0
	var total_us := 0
	while done < 20 and tries < 4000 and not mine.is_empty():
		tries += 1
		var a: Dictionary = mine[tries % mine.size()]
		var c0 := CState.cell(a)
		var dist := 6 + _rand(60)
		var c := CGrid.at(CGrid.cx(c0) + _rand(2 * dist) - dist, CGrid.cy(c0) + _rand(2 * dist) - dist)
		if c < 0 or c == c0:
			continue
		var t0 := Time.get_ticks_usec()
		var pv := RoutePreview.army(st, a, c, -1, -1, true)
		total_us += Time.get_ticks_usec() - t0
		if pv.has("why") or (pv["cells"] as Array).is_empty():
			continue
		_time(Time.get_ticks_usec() - t0)
		if int(pv.get("detoured", 0)) == 0 and detours < 4 and done >= 16:
			continue  # (the last of the 20 are detoured routes until four are in)
		h = int(a["f"])
		var out := _resolve(st, h, [{"t": "move", "army": int(a["id"]), "x": CGrid.cx(c), "y": CGrid.cy(c), "mode": CData.MODE_SIEGE, "persist": 1}])
		var walked: Array = []
		for e in out["events"]:
			if str(e["k"]) == "moves" and int(e["turn"]) == int(st["turn"]):
				for s in e["steps"]:
					if int(s[0]) == int(a["id"]):
						walked.append(CGrid.at(int(s[1]), int(s[2])))
		var cells: Array = pv["cells"]
		var now := int(pv["now"])
		var want := cells.slice(0, now)
		var battle := false
		for e in out["events"]:
			if str(e["k"]) == "battle" and int(e["turn"]) == int(st["turn"]):
				battle = true
		if walked != want and battle:
			continue  # (a field battle with another faction's army on the way: not the route's doing)
		done += 1
		_check(walked == want, "%s army %d to %d: %d cells previewed this turn, %d walked" % [pack, int(a["id"]), c, want.size(), walked.size()])
		if now < cells.size():
			_check(str(pv["stop"]) != "", "%s army %d stops short at cell %d (%s)" % [pack, int(a["id"]), int(cells[now - 1]) if now > 0 else c0, pv["stop"]])
		if int(pv.get("detoured", 0)) > 0:
			detours += 1
	_check(done == 20, "%s: 20 army moves compared (%d)" % [pack, done])
	_check(detours >= 4, "%s: at least four army routes go round the plain way (%d)" % [pack, detours])
	print("  %s armies: %d compared, %d routes with a detour, a preview costs %d us on average (%d tried)" % [pack, done, detours, total_us / maxi(tries, 1), tries])


func _fleets(st: Dictionary, h: int, pack: String) -> void:
	if not CFleet.on(st):
		print("  %s: no fleets" % pack)
		return
	var mine := CFleet.fleets_of(st, h)
	var done := 0
	var tries := 0
	var total_us := 0
	while done < 20 and tries < 400 and not mine.is_empty():
		tries += 1
		var fl: Dictionary = mine[tries % mine.size()]
		var c0 := CFleet.cell(fl)
		var dist := 6 + _rand(60)
		var c := CGrid.at(CGrid.cx(c0) + _rand(2 * dist) - dist, CGrid.cy(c0) + _rand(2 * dist) - dist)
		if c < 0 or c == c0:
			continue
		var t0 := Time.get_ticks_usec()
		var pv := RoutePreview.fleet(st, h, int(fl["id"]), c, -1)
		total_us += Time.get_ticks_usec() - t0
		if pv.has("why") or (pv["cells"] as Array).is_empty():
			continue
		_time(Time.get_ticks_usec() - t0)
		var out := _resolve(st, h, [{"t": "fmove", "fleet": int(fl["id"]), "x": CGrid.cx(c), "y": CGrid.cy(c), "persist": 1}])
		var walked: Array = []
		for e in out["events"]:
			if str(e["k"]) == "fmoves" and int(e["turn"]) == int(st["turn"]):
				for s in e["steps"]:
					if int(s[0]) == int(fl["id"]):
						walked.append(int(s[1]))
		var cells: Array = pv["cells"]
		var want := cells.slice(0, int(pv["now"]))
		var interrupted := false
		for e in out["events"]:
			if str(e["k"]) == "battle" and int(e["turn"]) == int(st["turn"]):
				interrupted = true
		if walked != want and interrupted:
			continue
		done += 1
		_check(walked == want, "%s fleet %d to %d: %d cells previewed this turn, %d sailed" % [pack, int(fl["id"]), c, want.size(), walked.size()])
		if int(pv["now"]) < cells.size():
			_check(str(pv["stop"]) != "", "%s fleet %d stops short (%s)" % [pack, int(fl["id"]), pv["stop"]])
	_check(done == 20, "%s: 20 fleet moves compared (%d)" % [pack, done])
	print("  %s fleets: %d compared, a preview costs %d us on average (%d tried)" % [pack, done, total_us / maxi(tries, 1), tries])
