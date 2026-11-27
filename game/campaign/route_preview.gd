extends RefCounted
## The route the rules will take, for the campaign view's previews (drag, planned-order lines, confirmation): one
## function per kind of mover, each a thin read of the same planner the turn resolution calls (CRules.plan_path for
## an army, CFleet.plan for a fleet), so the preview cannot disagree with the march. Read-only; computed when the
## aimed cell changes, never per frame (the callers cache by cell). docs/design/ui.md "The move preview is the rules'
## route (as built, 2026-11-25)".
##
## Both return {"why"} when there is no way, else {cells (every cell after the start, in order), turns (the turn each
## is reached, 0 = this turn), now (how many cells are walked this turn), stop ("" when the whole way is walked this
## turn, else why it stops short: "out of movement ..."), end (the cell it ends this turn on, -1 none), detour (turns
## the way round costs over the plain cheapest way, 0 none; only when `plain` is asked for), raw (the planner's result)}.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CGrid := preload("res://campaign/cgrid.gd")


## Army `a` aimed at cell c (enemy army tgt, or merge into army join), as the rules plan it in state `st` (`st` is the
## planning view's state: orders so far applied). plain: also find the cheapest way ignoring the detour rule.
static func army(st: Dictionary, a: Dictionary, c: int, tgt: int = -1, join: int = -1, plain: bool = false) -> Dictionary:
	var rt := CRules.plan_path(st, a, c, tgt, CData.MODE_SIEGE, {}, 12, join)
	if rt.has("why"):
		return {"why": str(rt["why"])}
	var out := _read(rt["path"], rt["t"])
	out["raw"] = rt
	out["detour"] = 0
	if plain and (rt["path"] as Array).size() >= 3 and CGrid.detour_rule:
		CGrid.detour_rule = false
		var pl := CRules.plan_path(st, a, c, tgt, CData.MODE_SIEGE, {}, 12, join)
		CGrid.detour_rule = true
		if not pl.has("why") and not (pl["t"] as Array).is_empty() and not (rt["t"] as Array).is_empty():
			out["detour"] = maxi(int(rt["t"][-1]) - int(pl["t"][-1]), 0)
			out["detoured"] = 1 if rt["path"] != pl["path"] else 0
	var left := int(rt["m"][int(out["now"]) - 1]) if int(out["now"]) > 0 else CState.mp(a)
	if str(out["stop"]) != "":
		var nc := _old_cells(int(out["now"]))
		out["stop"] = "Out of movement after %d cell%s: arrives in %d more turn%s" % [nc, "" if nc == 1 else "s",
			int(rt["t"][-1]), "" if int(rt["t"][-1]) == 1 else "s"] if int(out["now"]) > 0 else "No movement left this turn: starts next turn"
	out["left"] = left
	return out


## Fleet `fid` of faction f aimed at cell c (enemy fleet tgt), as CFleet.plan (the order's own planner) finds it.
static func fleet(st: Dictionary, f: int, fid: int, c: int, tgt: int = -1) -> Dictionary:
	var p := CFleet.plan(st, f, fid, c, tgt)
	if p.has("why"):
		return {"why": str(p["why"])}
	var out := _read(p["path"], p["t"])
	out["raw"] = p
	out["detour"] = 0
	if str(out["stop"]) != "":
		var last := int(p["t"][-1])
		var nc := _old_cells(int(out["now"]))
		out["stop"] = ("Out of sailing after %d cell%s: arrives in %d more turn%s" % [nc, "" if nc == 1 else "s", last, "" if last == 1 else "s"]) \
			if int(out["now"]) > 0 else "No sailing left this turn: starts next turn"
	return out


## Steps of the grid as the player's cells (the old 20 px cell the words always meant), a part of one counting as one.
static func _old_cells(n: int) -> int:
	return (n + CGrid.s() - 1) / CGrid.s()


static func _read(path: Array, ts: Array) -> Dictionary:
	var now := 0
	for k in path.size():
		if int(ts[k]) == 0:
			now = k + 1
	return {"cells": path.duplicate(), "turns": ts.duplicate(), "now": now, "stop": "" if now == path.size() else "x",
		"end": int(path[now - 1]) if now > 0 else -1}


## The preview's caption: where the route stops short ("Out of movement ...") and that it goes round the plain way
## ("Goes round the plain way: +1 turn"). "" when neither.
static func words(rp: Dictionary) -> String:
	var parts: Array[String] = []
	if str(rp.get("stop", "")) != "":
		parts.append(str(rp["stop"]))
	if int(rp.get("detoured", 0)) != 0:
		var d := int(rp.get("detour", 0))
		parts.append("Goes round the plain way" + (": +%d turn%s" % [d, "" if d == 1 else "s"] if d > 0 else ""))
	return ". ".join(parts)
