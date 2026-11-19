extends RefCounted
## (2026-11-19) The turn summary's "who thinks less of you" notice: what fell in other factions' regard of the player
## (CDip regard events and the log) and in the player's repute since the player last looked, one line each with the
## reason from the recorded `why`. View only: reads the state, writes nothing to it.
##
## Nag rule: a line is shown when (a) a recorded event lowered the regard (any size: a trespass is -2 and is exactly
## what the owner asked about), or (b) the standing fade alone lowered it (no event; the rules record no "why" for the
## fade) and either the fall crosses a floor the AI acts on (FLOORS: trade 0, passage 10, alliance 25, team 50, the
## hate line -30 and the war line -40) or the net fall over the last HIST_MAX summaries is 5 or more. Repute: shown when
## an event lowered it. A floor crossed is always shown, with what it costs. Gains are not announced, only counted.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CDip := preload("res://campaign/cdip.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")

const HIST_MAX := 4
const SHOW_MAX := 4
const SLOW_SUM := 5
## [floor, what falling below it costs]
const FLOORS := [
	[50, "they will no longer take you into their team"],
	[25, "they will no longer ally with you"],
	[10, "they will no longer grant passage"],
	[0, "they will no longer trade"],
	[-30, "their war chance against you doubles"],
	[-40, "they may now declare war on armies trespassing in their land"],
]


## The standing a regard number means (bands follow the floors above).
static func standing(v: int) -> String:
	if v >= 50:
		return "Devoted"
	if v >= 25:
		return "Warm"
	if v >= 10:
		return "Friendly"
	if v >= 0:
		return "Neutral"
	if v > -30:
		return "Wary"
	if v > -40:
		return "Hostile"
	return "Hateful"


## The cost of falling from `before` to `now`: the lowest floor crossed ("" none).
static func crossed(before: int, now: int) -> String:
	var out := ""
	for fl in FLOORS:
		if before >= int(fl[0]) and now < int(fl[0]):
			out = str(fl[1])
	return out


## The regard of every faction for f, in index order (the snapshot kept in the session).
static func snapshot(ps: Dictionary, f: int) -> Array:
	var out: Array = []
	for g in CState.nf():
		out.append(CDip.regard(ps, g, f))
	return out


## Rows worst first: {"g": faction (-1 = the player's repute), "d": the fall (<0), "now": the number now, "why": [codes],
## "cost": text, "rose": ignored}; plus {"rose": N} as the last element of the result's second item.
## hist: the earlier snapshots (oldest first) of the player's regard and repute, [{"reg": [..], "rep": n}, ...].
## Returns [rows, number of factions whose regard of f rose and has no row].
static func build(ps: Dictionary, f: int, seen: int, hist: Array) -> Array:
	var rows: Array = []
	var rose := 0
	if f < 0 or not CDip.on(ps):
		return [rows, 0]
	var prev: Array = []
	if not hist.is_empty():
		prev = (hist[hist.size() - 1] as Dictionary).get("reg", [])
	var old: Array = []
	if not hist.is_empty():
		old = (hist[0] as Dictionary).get("reg", [])
	for g in CState.nf():
		if g == f or not CState.alive(ps, g):
			continue
		var now := CDip.regard(ps, g, f)
		var net := 0
		var neg := 0
		var whys: Array = []
		for e in ps["events"]:
			if str(e["k"]) == "regard" and int(e["turn"]) > seen and int(e["a"]) == g and int(e["b"]) == f:
				net += int(e["d"])
				if int(e["d"]) < 0:
					neg += int(e["d"])
					if not whys.has(str(e["why"])):
						whys.append(str(e["why"]))
		var before := int(prev[g]) if g < prev.size() else now - net
		if now < before and (neg < 0 or net < 0):
			rows.append({"g": g, "d": now - before, "now": now, "why": whys, "cost": crossed(before, now)})
			continue
		if now < before:  # the fade alone
			var cost := crossed(before, now)
			var span := (int(old[g]) - now) if g < old.size() else 0
			if cost != "" or span >= SLOW_SUM:
				rows.append({"g": g, "d": now - before, "now": now, "why": ["fade"], "cost": cost})
				continue
		if now > before:
			rose += 1
	# The player's repute: events only.
	var rd := 0
	var rwhys: Array = []
	for e in ps["events"]:
		if str(e["k"]) == "repute" and int(e["turn"]) > seen and int(e["f"]) == f and int(e["d"]) < 0:
			rd += int(e["d"])
			if not rwhys.has(str(e["why"])):
				rwhys.append(str(e["why"]))
	if rd < 0:
		rows.append({"g": -1, "d": rd, "now": CDip.repute(ps, f), "why": rwhys, "cost": ""})
	rows.sort_custom(func(a, b): return int(a["d"]) < int(b["d"]))
	return [rows, rose]


## One row's text.
static func line(r: Dictionary, why_fn: Callable, rep_fn: Callable) -> String:
	var why: Array[String] = []
	var g := int(r["g"])
	for w in r["why"]:
		why.append("the standing fade" if str(w) == "fade" else str(rep_fn.call(str(w)) if g < 0 else why_fn.call(str(w))))
	var because := ", ".join(why)
	var out := ""
	if g < 0:
		out = "Your repute fell %d, now %+d: %s." % [absi(int(r["d"])), int(r["now"]), because]
	else:
		out = "%s regards you less: %+d, now %s (%d): %s." % [CData.faction_name(g), int(r["d"]), standing(int(r["now"])), int(r["now"]), because]
	if str(r["cost"]) != "":
		out += " Past a line: " + str(r["cost"]) + "."
	return out


## The notice control (name "regard_notice"), or null when there is nothing. open(g) opens the Diplomacy screen on g
## (-1: no faction); more: whether the list is expanded (the "and N more" button calls expand).
static func make(res: Array, why_fn: Callable, rep_fn: Callable, open: Callable, expanded: bool = false, expand: Callable = Callable()) -> Control:
	var rows: Array = res[0]
	if rows.is_empty():
		return null
	var box := Kit.vbox(6)
	box.name = "regard_notice"
	box.add_child(Kit.label("Standing lost", Kit.FONT, Kit.COL_BAD))
	var n := rows.size() if expanded else mini(rows.size(), SHOW_MAX)
	for i in n:
		var r: Dictionary = rows[i]
		var hb := Kit.hbox(8)
		hb.name = "regard_row_%d" % i
		hb.add_child(Kit.faction_mark(int(r["g"]), 22))
		var l := Kit.label(line(r, why_fn, rep_fn), Kit.FONT_SMALL, Kit.COL_BAD, true)
		l.name = "regard_text_%d" % i
		hb.add_child(l)
		var g := int(r["g"])
		var b := Kit.button("Diplomacy", func(): open.call(g), 110, Kit.FONT_SMALL)
		b.name = "regard_open_%d" % i
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(b)
		box.add_child(hb)
	if rows.size() > n:
		var mb := Kit.button("and %d more" % (rows.size() - n), func():
			if expand.is_valid():
				expand.call()
			else:
				open.call(-1), 0, Kit.FONT_SMALL)
		mb.name = "regard_more"
		box.add_child(mb)
	if int(res[1]) > 0:
		var gl := Kit.label("(and regard rose with %d %s)" % [int(res[1]), "other" if int(res[1]) == 1 else "others"], Kit.FONT_SMALL, Kit.COL_DIM)
		gl.name = "regard_rose"
		box.add_child(gl)
	return box
