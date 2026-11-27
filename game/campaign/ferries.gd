extends RefCounted
## Ferry crossings on the overworld (view only; nothing here is in the rules or the state).
##
## The Rome pack's two land corridors over painted water (Venetia - Illyria across the head of the Adriatic,
## Numidia - Mauretania along the Algerian coast; tools/campaign_grid.gd `_corridor`) are ordinary land cells in the
## rules (a region's cells, the audit's HELD exceptions, so the armies' routes and the AI are unchanged); the picture
## draws them as ferry crossings: a dashed lane, a landing stage at each end, a ferry plying the lane, an army that
## stands on one of those cells aboard a ferry (ferry_layer.gd draws; map_view.gd the lane; the key and the army card
## name them). This file is the data (per pack: the water cells in order, the two landing cells on painted land, the
## smoothed polyline) and the pure lookups; no Node, no engine time except `clock()`.

const CData := preload("res://campaign/cdata.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CState := preload("res://campaign/cstate.gd")

## Per pack: crossings {key, name, water [[x, y], ...] (the corridor's cells whose centre is painted water, in order from
## side a to side b), a / b [x, y] (the landing cells: the nearest cells of the corridor on painted land; the stage
## stands there, the ferry's lane runs between their centres)}. Cells of the 10 px grid (2026-11-26: regenerated from the
## corridors of the new grid data, the same crossings on the map as the 20 px cells' Adriatic [86, 7] - [101, 16] and
## Algerian [41, 54] - [19, 55]). Cells the audit holds beside these (isolated painted-water specks further along the
## corridor: Illyria 205,35; Mauretania 37,111 36,111) are not part of a crossing.
const PACKS := {
	"rome": [
		{"key": "adriatic", "name": "the Adriatic", "a": [173, 16], "b": [203, 33],
			"water": [[174, 16], [174, 17], [175, 17], [176, 17], [176, 18], [177, 18], [177, 19], [178, 19], [179, 19],
				[179, 20], [180, 20], [181, 20], [181, 21], [182, 21], [183, 21], [183, 22], [184, 22], [184, 23],
				[185, 23], [186, 23], [186, 24], [187, 24], [188, 24], [188, 25], [189, 25], [189, 26], [190, 26],
				[191, 26], [191, 27], [192, 27], [193, 27], [193, 28], [194, 28], [195, 28], [196, 29], [196, 30],
				[197, 30], [198, 30], [198, 31], [199, 31], [200, 32], [201, 33], [202, 33]]},
		{"key": "algerian", "name": "the Algerian coast", "a": [81, 109], "b": [39, 111],
			"water": [[80, 109], [79, 109], [78, 109], [77, 109], [76, 109], [75, 109], [74, 109], [73, 109], [72, 109],
				[71, 109], [70, 109], [69, 109], [68, 109], [68, 110], [67, 110], [66, 110], [65, 110], [64, 110],
				[63, 110], [62, 110], [61, 110], [60, 110], [59, 110], [58, 110], [57, 110], [56, 110], [55, 110],
				[54, 110], [53, 110], [52, 110], [52, 111], [51, 111], [50, 111], [49, 111], [48, 111], [47, 111],
				[46, 111], [45, 111], [44, 111], [43, 111], [42, 111], [41, 111], [40, 111]]},
	],
	"west": [],
}

const LANE_DASH := 4.5       # map px (before the line scale): shorter than the sea lanes' dash
const LANE_GAP := 3.5
const SPEED := 7.0           # map px a second the idle ferry plies at
const DWELL := 4.0           # seconds alongside a stage

static var _pack := ""
static var _list: Array = []
static var _cells := {}      # cell -> crossing index
## A test sets this to fix the idle ferry's clock (seconds); -1 uses the engine's.
static var clock_override := -1.0


static func clock() -> float:
	return clock_override if clock_override >= 0.0 else float(Time.get_ticks_msec()) / 1000.0


static func _cp(c: int) -> Vector2:
	var px := float(CGrid.cell_px())
	return Vector2((CGrid.cx(c) + 0.5) * px, (CGrid.cy(c) + 0.5) * px)


static func _chaikin(pts: PackedVector2Array, passes: int) -> PackedVector2Array:
	for _k in passes:
		if pts.size() < 3:
			return pts
		var out := PackedVector2Array([pts[0]])
		for i in pts.size() - 1:
			out.append(pts[i].lerp(pts[i + 1], 0.25))
			out.append(pts[i].lerp(pts[i + 1], 0.75))
		out.append(pts[pts.size() - 1])
		pts = out
	return pts


## The crossings of the active pack, built once per pack: [{key, name, cells (the water cells), a, b (landing cells),
## poly (map px: landing a to landing b, smoothed, 4 px apart), len (map px)}].
static func list() -> Array:
	if _pack == CData.pack and not _list.is_empty():
		return _list
	CGrid.ensure()
	_pack = CData.pack
	_list = []
	_cells = {}
	for e in PACKS.get(CData.pack, []):
		var cells: Array = []
		for w in e["water"]:
			var c := CGrid.at(int(w[0]), int(w[1]))
			if c >= 0:
				cells.append(c)
		var a := CGrid.at(int(e["a"][0]), int(e["a"][1]))
		var b := CGrid.at(int(e["b"][0]), int(e["b"][1]))
		var raw := PackedVector2Array([_cp(a)])
		for c in cells:
			raw.append(_cp(c))
		raw.append(_cp(b))
		var sm := _chaikin(raw, 2)
		var ln := 0.0
		for k in sm.size() - 1:
			ln += sm[k].distance_to(sm[k + 1])
		# resampled 4 px apart (even steps)
		var n := maxi(int(ln / 4.0), 2)
		var out := PackedVector2Array()
		var d := 0.0
		var k2 := 0
		var seg := sm[0].distance_to(sm[1])
		for i in n + 1:
			var target := ln * float(i) / float(n)
			while k2 < sm.size() - 2 and d + seg < target:
				d += seg
				k2 += 1
				seg = sm[k2].distance_to(sm[k2 + 1])
			var t := clampf((target - d) / maxf(seg, 0.0001), 0.0, 1.0)
			out.append(sm[k2].lerp(sm[k2 + 1], t))
		# the staircase of cells smoothed out: a moving average over about two cells, the two ends pinned
		for _pass in 3:
			var sm2 := out.duplicate()
			for k in range(1, out.size() - 1):
				var w := mini(5, mini(k, out.size() - 1 - k))
				var sum := Vector2.ZERO
				for j in range(-w, w + 1):
					sum += out[k + j]
				sm2[k] = sum / float(2 * w + 1)
			out = sm2
		_list.append({"key": e["key"], "name": e["name"], "cells": cells, "a": a, "b": b, "poly": out, "len": ln})
		for c in cells:
			_cells[c] = _list.size() - 1
	return _list


static func has_any() -> bool:
	return not list().is_empty()


## The crossing (index into list()) whose water cell c is, -1 none.
static func crossing_at(c: int) -> int:
	list()
	return int(_cells.get(c, -1))


## The first crossing a route's cells (an array of grid cells) runs over: its index, -1 none.
static func crossing_of_path(cells: Array) -> int:
	for c in cells:
		var i := crossing_at(int(c))
		if i >= 0:
			return i
	return -1


## The unit direction (map px) of crossing i's lane at distance s along it.
static func dir_at(i: int, s: float) -> Vector2:
	var p: PackedVector2Array = list()[i]["poly"]
	var at := clampf(s / 4.0, 0.0, float(p.size() - 1))
	var k := mini(int(at), p.size() - 2)
	var j := mini(k + 3, p.size() - 1)
	var d := p[j] - p[maxi(k - 2, 0)]
	return d.normalized() if d.length() > 0.001 else Vector2.RIGHT


## The point (map px) at distance s along crossing i's lane.
static func point_at(i: int, s: float) -> Vector2:
	var p: PackedVector2Array = list()[i]["poly"]
	var at := clampf(s / 4.0, 0.0, float(p.size() - 1))
	var k := mini(int(at), p.size() - 2)
	return p[k].lerp(p[k + 1], at - float(k))


## The idle ferry of crossing i at time t: {s (distance along from side a), leg (0 a to b, 1 b to a), moving, dir (the unit
## heading), p (map px)}. It waits DWELL seconds at each stage and plies at SPEED; each crossing starts at its own phase.
static func idle(i: int, t: float) -> Dictionary:
	var ln: float = list()[i]["len"]
	var run := ln / SPEED
	var period := 2.0 * (run + DWELL)
	var u := fposmod(t + float(i) * period * 0.37, period)
	var leg := 0
	var s := 0.0
	var moving := true
	if u < DWELL:
		s = 0.0
		moving = false
	elif u < DWELL + run:
		s = (u - DWELL) * SPEED
	elif u < 2.0 * DWELL + run:
		s = ln
		leg = 1
		moving = false
	else:
		s = ln - (u - 2.0 * DWELL - run) * SPEED
		leg = 1
	var d := dir_at(i, s)
	if leg == 1:
		d = -d
	# a ferry alongside a stage points back down the lane it came by
	return {"s": s, "leg": leg, "moving": moving, "dir": d, "p": point_at(i, s)}


## The owner faction (-1 none) of the region at side `side` (0 a, 1 b) of crossing i in state st.
static func side_owner(st: Dictionary, i: int, side: int) -> int:
	var c: int = list()[i]["a" if side == 0 else "b"]
	var r := CGrid.region(c)
	if r < 0 or st.is_empty() or r >= (st.get("regions", []) as Array).size():
		return -1
	return CState.owner(st, r)


## The ferries to draw: [{cross, p (map px), dir, faction, aboard (an army's), moving}] for state st (armies' positions:
## `pos_override` {army id: map px} during a replay; `seen` a Callable(army) -> bool, fog). An army standing on (or, in a
## replay, passing over) a water cell of a crossing is aboard a ferry there, in its faction's colour, and the idle ferry of
## that crossing is not drawn; else the crossing's idle ferry.
static func ferries(st: Dictionary, pos_override: Dictionary = {}, seen: Callable = Callable(), t: float = -1.0) -> Array:
	var out: Array = []
	if st.is_empty() or not has_any():
		return out   # (an old-format state has no cells)
	if t < 0.0:
		t = clock()
	var aboard := {}   # cell key (crossing:cell) -> entry
	var busy := {}
	for a in st.get("armies", []):
		if seen.is_valid() and not bool(seen.call(a)):
			continue
		var id := int(a["id"])
		var c := CState.cell(a)
		var p := _cp(c)
		if pos_override.has(id):
			p = pos_override[id]
			var px := float(CGrid.cell_px())
			c = CGrid.at(int(floor(p.x / px)), int(floor(p.y / px)))
		var i := crossing_at(c)
		if i < 0:
			continue
		busy[i] = true
		var key := "%d:%d" % [i, c]
		if not aboard.has(key) or int(a["id"]) < int(aboard[key]["army"]):
			var s := _nearest_s(i, p)
			aboard[key] = {"cross": i, "p": p, "dir": dir_at(i, s), "faction": int(a["f"]), "aboard": true, "moving": pos_override.has(id), "army": id}
	for k in aboard:
		out.append(aboard[k])
	for i in list().size():
		if busy.has(i):
			continue
		var d := idle(i, t)
		out.append({"cross": i, "p": d["p"], "dir": d["dir"], "faction": side_owner(st, i, int(d["leg"])), "aboard": false, "moving": d["moving"], "army": -1})
	return out


## Distance along crossing i's lane of the lane point nearest to map point p.
static func _nearest_s(i: int, p: Vector2) -> float:
	var poly: PackedVector2Array = list()[i]["poly"]
	var best := 0
	var bd := 1.0e12
	for k in poly.size():
		var d := poly[k].distance_squared_to(p)
		if d < bd:
			bd = d
			best = k
	return float(best) * 4.0


## The 8-way heading (0 east, anticlockwise, 45 degree steps: the ships' sprites) of map direction d (y down).
static func heading(d: Vector2) -> int:
	return int(round(atan2(-d.y, d.x) / (PI / 4.0))) & 7


## "by ferry across the Adriatic" for a route (grid cells) that uses a crossing, else "".
static func route_note(cells: Array) -> String:
	var i := crossing_of_path(cells)
	return "" if i < 0 else "by ferry across %s" % str(list()[i]["name"])


# ---- the chart style's ink shapes (also the Key's samples) ---

static func _lp(p: Vector2, d: Vector2, x: float, y: float, sc: float) -> Vector2:
	return p + d * (x * sc) + Vector2(-d.y, d.x) * (y * sc)


## A barge from above at p heading d (unit), sc world px a metre: dark planked hull, a lighter deck, the awning in col,
## a mast with its sail brailed, the steering oar. 28 m long.
static func draw_barge(ci: CanvasItem, p: Vector2, d: Vector2, sc: float, col: Color) -> void:
	var hull := PackedVector2Array()
	for q in [[-14.0, -4.6], [10.5, -4.6], [14.0, -2.4], [14.0, 2.4], [10.5, 4.6], [-14.0, 4.6]]:
		hull.append(_lp(p, d, q[0], q[1], sc))
	ci.draw_colored_polygon(PackedVector2Array([_lp(p, d, -14.0, -4.6, sc) + Vector2(1.5, 2.0), _lp(p, d, 14.0, -2.4, sc) + Vector2(1.5, 2.0),
		_lp(p, d, 14.0, 2.4, sc) + Vector2(1.5, 2.0), _lp(p, d, -14.0, 4.6, sc) + Vector2(1.5, 2.0)]), Color(0.03, 0.10, 0.20, 0.2))
	ci.draw_colored_polygon(hull, Color(0.40, 0.26, 0.13))
	var deck := PackedVector2Array()
	for q in [[-12.5, -3.4], [10.0, -3.4], [12.4, -1.8], [12.4, 1.8], [10.0, 3.4], [-12.5, 3.4]]:
		deck.append(_lp(p, d, q[0], q[1], sc))
	ci.draw_colored_polygon(deck, Color(0.66, 0.50, 0.30))
	var aw := PackedVector2Array()
	for q in [[-7.0, -3.0], [3.0, -3.0], [3.0, 3.0], [-7.0, 3.0]]:
		aw.append(_lp(p, d, q[0], q[1], sc))
	ci.draw_colored_polygon(aw, col.lightened(0.15))
	ci.draw_line(_lp(p, d, -7.0, 0.0, sc), _lp(p, d, 3.0, 0.0, sc), col.darkened(0.35), maxf(1.0, 0.5 * sc), true)
	ci.draw_line(_lp(p, d, 6.0, 0.0, sc), _lp(p, d, 6.0, -0.01, sc) + Vector2(0, -4.0 * sc), Color(0.25, 0.16, 0.08), maxf(1.0, 0.7 * sc), true)
	var oar := _lp(p, d, -14.0, 0.0, sc)
	ci.draw_line(oar, _lp(p, d, -18.0, 1.5, sc), Color(0.3, 0.2, 0.1), maxf(1.0, 0.6 * sc), true)
	var ho := hull.duplicate()
	ho.append(hull[0])
	ci.draw_polyline(ho, Color(0.05, 0.03, 0.02, 0.9), maxf(1.0, 0.7 * sc), true)


## A landing stage from above: a jetty from the shore out along d, a hut roofed in col beside its root, a post and a beacon at the head.
static func draw_stage(ci: CanvasItem, p: Vector2, d: Vector2, sc: float, col: Color) -> void:
	var jet := PackedVector2Array()
	for q in [[-3.0, -2.6], [15.0, -2.6], [15.0, 2.6], [-3.0, 2.6]]:
		jet.append(_lp(p, d, q[0], q[1], sc))
	ci.draw_colored_polygon(jet, Color(0.66, 0.46, 0.24))
	for k in 5:
		var x := -1.0 + 3.8 * float(k)
		ci.draw_line(_lp(p, d, x, -2.4, sc), _lp(p, d, x, 2.4, sc), Color(0.35, 0.22, 0.1, 0.8), maxf(1.0, 0.4 * sc), true)
	var jo := jet.duplicate()
	jo.append(jet[0])
	ci.draw_polyline(jo, Color(0.1, 0.06, 0.03, 0.9), maxf(1.0, 0.6 * sc), true)
	var hut := PackedVector2Array()
	for q in [[-4.0, 3.4], [2.0, 3.4], [2.0, 9.4], [-4.0, 9.4]]:
		hut.append(_lp(p, d, q[0], q[1], sc))
	ci.draw_colored_polygon(hut, col.lightened(0.1))
	var hh := hut.duplicate()
	hh.append(hut[0])
	ci.draw_polyline(hh, Color(0.1, 0.06, 0.03, 0.9), maxf(1.0, 0.6 * sc), true)
	var post := _lp(p, d, 15.0, 2.6, sc)
	ci.draw_circle(post, 1.1 * sc, Color(0.2, 0.12, 0.06))
	ci.draw_circle(post + Vector2(0, -1.4 * sc), 0.9 * sc, Color(1.0, 0.62, 0.15))
