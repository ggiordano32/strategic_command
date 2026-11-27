extends RefCounted
## Reading the sea (2026-11-12, view only; docs/design/sea.md "Reading the sea: rings, blockade strength, warnings,
## raids"). Pure reads of the campaign state for the overlay, the cards and the toasts: every number is the rules' own
## (CSea._blockade_sides, CSea.blockade_take, CLanes.lane_state, CFleet.plan / landing_defenders, CStorm.danger); nothing
## here writes the state.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CSea := preload("res://campaign/csea.gd")
const CLanes := preload("res://campaign/clanes.gd")
const CStorm := preload("res://campaign/cstorm.gd")
const FogView := preload("res://game/campaign/fog_view.gd")

## The one-sentence rule of a blockade (the port's card, the fleet's card and the plate's tap say it).
const RULE := "The strongest side at war within reach of the harbour blockades it; fleets of one nation add up; it must beat the port's own fleets."


# ------------------------------------------------------------------ blockades ---

## [faction, its power, the owner's side's power] near region r's harbour, as the rules count them
## (CSea._blockade_sides over the fleets' powers); a fleet out of the planner's sight counts nothing (fog).
static func blockade_sides(st: Dictionary, r: int) -> Array:
	var pw := PackedInt32Array()
	for fl in CFleet.fleets(st):
		pw.append(-1 if fl.has("flota") or (fl["ships"] as Array).is_empty() or not FogView.fleet_seen(st, fl) else CFleet.power(fl))
	return CSea._blockade_sides(st, r, pw)


## The faction's name for the line: "your" for the viewer (me), else the nation.
static func _who(me: int, g: int) -> String:
	return "your" if g == me and me >= 0 else CData.faction_name(g)


## What the blockade of region r's port is now, for the viewer `me`: {} when no fleet at war with the owner lies off
## the harbour and no blockade stands; else {r, held (1 a blockade stands), att (the faction), att_p, own_p, line, tip,
## rule}. line: "Blockade: England 46 against the port's 30" / "No blockade: your 18 against the port's 30: bring more
## ships"; tip: when a second fleet of ours would tip it, which one.
static func blockade_info(st: Dictionary, me: int, r: int) -> Dictionary:
	if r < 0 or r >= CData.region_count() or CFleet.harbour(r) < 0 or not st.has("fleets"):
		return {}
	var o := CState.owner(st, r)
	if o < 0:
		return {}
	var bk := CSea.blockader(st, r)
	var sd := blockade_sides(st, r)
	if bk < 0 and int(sd[0]) < 0:
		return {}
	var att := int(sd[0]) if int(sd[0]) >= 0 else bk
	var att_p := int(sd[1])
	var own_p := int(sd[2])
	var held := 1 if bk >= 0 else 0
	var mine_att := att == me and me >= 0
	var def_w := "your" if (o == me and me >= 0) else "the port's"
	var strong := att_p > own_p
	var line := ""
	var title := ""
	var tip := ""
	var nums := "%s %d against %s %d" % [_who(me, att), att_p, def_w, own_p]
	var snums := "%s %d v %d" % [_who(me, att), att_p, own_p]
	var short := ""
	if held == 1 and strong:
		title = "Blockade: %s" % ("you" if mine_att else CData.faction_name(att))
		line = "Blockade: " + nums
		short = "Blockade: " + snums
		if o == me and me >= 0:
			line += ": its trade is cut; sink or outnumber the blockaders to lift it"
	elif held == 1:
		title = "Blockade ends"
		line = "Blockade ends at the turn's end: " + nums
		short = "Blockade ends: " + snums
	elif strong:
		title = "Blockade next turn"
		line = "Blockade starts at the turn's end: " + nums
		short = "Blockade next turn: " + snums
	else:
		title = "No blockade"
		line = "No blockade: " + nums
		short = "No blockade: " + snums
		if mine_att:
			line += ": bring more ships"
			tip = second_fleet_tip(st, me, r, att_p, own_p)
		elif o == me and me >= 0:
			line += ": you hold the harbour"
	return {"r": r, "held": held, "att": att, "att_p": att_p, "own_p": own_p, "strong": 1 if strong else 0, "title": title,
		"line": line, "short": short, "tip": tip, "rule": RULE}


## "A second fleet would tip it: fleet 3 (power 20) is about 2 turns away" when one fleet of ours outside the harbour's
## reach, added to what lies there, beats the port's side ("" otherwise).
static func second_fleet_tip(st: Dictionary, me: int, r: int, att_p: int, own_p: int) -> String:
	var hb := CFleet.harbour(r)
	var rad := CGrid.m(CSea.k("BLOCKADE_CELLS", 3))
	var best := {}
	var best_t := 1 << 30
	for fl in CFleet.fleets(st):
		if int(fl["f"]) != me or fl.has("flota") or fl.has("sto") or (fl["ships"] as Array).is_empty() or CFleet.docked(fl) >= 0:
			continue
		if CGrid.cheb(CFleet.cell(fl), hb) <= rad:
			continue
		if att_p + CFleet.power(fl) <= own_p:
			continue
		var turns := ceili(float(CGrid.octile(CFleet.cell(fl), hb)) / float(maxi(CFleet.speed(fl) / 10, 1)))
		if turns < best_t:
			best_t = turns
			best = fl
	if best.is_empty():
		return ""
	return "A second fleet would tip it: fleet %d (power %d) is about %s away." % [int(best["id"]), CFleet.power(best),
		"1 turn" if best_t <= 1 else "%d turns" % best_t]


## The blockade words of the nearest enemy port within reach of fleet fl (or of `target` when >= 0: the port a
## voyage is for), {} when none; the info of blockade_info plus {r}.
static func fleet_blockade(st: Dictionary, me: int, fl: Dictionary, target: int = -1) -> Dictionary:
	if fl.is_empty() or not st.has("fleets"):
		return {}
	var rad := CGrid.m(CSea.k("BLOCKADE_CELLS", 3))
	var best := -1
	var bd := 1 << 30
	if target >= 0:
		best = target
	else:
		for r in CData.region_count():
			var hb := CFleet.harbour(r)
			var o := CState.owner(st, r)
			if hb < 0 or o < 0:
				continue
			var d := CGrid.cheb(CFleet.cell(fl), hb)
			if d > rad or not (CState.at_war(st, int(fl["f"]), o) or o == me):
				continue
			if d < bd:
				bd = d
				best = r
	if best < 0:
		return {}
	return blockade_info(st, me, best)


# --------------------------------------------------------------------- dangers ---

## The enemy fleets (at war with f, afloat, in sight) a voyage of f must reckon with.
static func known_foes(st: Dictionary, f: int) -> Array:
	var out: Array = []
	for e in CFleet.fleets(st):
		if not CState.at_war(st, f, int(e["f"])) or CFleet.docked(e) >= 0 or CFleet.spared(st, f, int(e["f"])) \
				or (e["ships"] as Array).is_empty() or not FogView.fleet_seen(st, e):
			continue
		out.append(e)
	return out


## The known foe whose zone holds cell c (ignoring fleet `skip`), -1 none (index into `foes`).
static func zone_hit(foes: Array, c: int, skip: int = -1) -> int:
	for i in foes.size():
		var e: Dictionary = foes[i]
		if int(e["id"]) != skip and CGrid.within(CFleet.cell(e), c, CFleet.FLEET_ZONE):
			return i
	return -1


## What a planned voyage p (CFleet.plan of fleet fl) risks: {zone (path index where it enters a known enemy fleet's
## zone, -1), zone_f (that fleet's faction), storm (path index inside a hurricane's cone, -1), contest (a landing the
## defenders meet), def_p (their power), detour (extra turns the way round the zone takes, 0), direct (the direct way's
## cells when it crosses a zone, else []), risk (armies aboard on a path that fights), notes (words)}.
static func path_danger(st: Dictionary, me: int, fl: Dictionary, p: Dictionary) -> Dictionary:
	var out := {"zone": -1, "zone_f": -1, "storm": -1, "contest": 0, "def_p": 0, "detour": 0, "direct": [], "risk": 0, "notes": []}
	if p.is_empty() or p.has("why") or fl.is_empty():
		return out
	var notes: Array = []
	var cells: Array = p.get("path", [])
	var tgt := int(p.get("tgt", -1))
	var foes := known_foes(st, me)
	for i in cells.size():
		var zi := zone_hit(foes, int(cells[i]), tgt)
		if zi >= 0:
			out["zone"] = i
			out["zone_f"] = int((foes[zi] as Dictionary)["f"])
			break
	if int(out["zone"]) >= 0:
		notes.append("enters the %s fleet's zone: battle" % str(CData.FACTIONS[int(out["zone_f"])]["adj"]))
	if int(p.get("land", 0)) != 0:
		var defs := CFleet.landing_defenders(st, fl, int(p.get("goal", -1)))
		var dp := 0
		for e in defs:
			dp += CFleet.power(e)
		if int(p.get("contest", 0)) != 0 or not defs.is_empty():
			out["contest"] = 1
			out["def_p"] = dp
			notes.append("contested landing" + (": defenders %d against your %d" % [dp, CFleet.power(fl)] if dp > 0 else ""))
	if CStorm.on(st):
		for i in cells.size():
			if CStorm.danger(st, int(cells[i])):
				out["storm"] = i
				notes.append("crosses the storm: damage")
				break
	# the way round: the direct path (no zone avoided) crosses a known zone, the planner's does not
	if not foes.is_empty() and int(out["zone"]) < 0 and tgt < 0 and int(p.get("join", -1)) < 0 and not cells.is_empty():
		var open := PackedByteArray()
		open.resize(CGrid.count())
		open.fill(0)
		var dp2 := CFleet.find_path(fl, int(p["goal"]), open, int(p.get("land", 0)) != 0, CFleet.MAX_TURNS)
		if not dp2.is_empty():
			var dc: Array = dp2["path"]
			var hit := -1
			for c in dc:
				hit = zone_hit(foes, int(c))
				if hit >= 0:
					break
			if hit >= 0:
				var extra := int((p["t"] as Array)[-1]) - int((dp2["t"] as Array)[-1]) if not (p["t"] as Array).is_empty() and not (dp2["t"] as Array).is_empty() else 0
				out["detour"] = maxi(extra, 0)
				out["direct"] = dc
				notes.append("goes round the %s fleet's zone%s" % [str(CData.FACTIONS[int((foes[hit] as Dictionary)["f"])]["adj"]),
					" (+%d turn%s)" % [extra, "" if extra == 1 else "s"] if extra > 0 else ""])
	if not (fl["carry"] as Array).is_empty() and (int(out["zone"]) >= 0 or int(out["contest"]) != 0 or tgt >= 0):
		out["risk"] = 1
		notes.append("armies aboard are at stake in a sea battle")
	out["notes"] = notes
	return out


## The danger words as one sentence for a toast / the card ("" when none): capitalised, ends in a full stop.
static func danger_text(d: Dictionary) -> String:
	var notes: Array = d.get("notes", [])
	if notes.is_empty():
		return ""
	var s := "; ".join(notes)
	return s.substr(0, 1).to_upper() + s.substr(1) + "."


# ----------------------------------------------------------------------- raids ---

## The take and the cut of fleet fl on lane id as the rules count them (CLanes.lane_state with fl as its raider):
## {take (gold a turn to fl's faction), cut (what the lane's owners lose), cut_who (words), idle (no trade agreement),
## war (the ends at war: no trade), v (its value)}.
static func lane_take(st: Dictionary, fl: Dictionary, id: int) -> Dictionary:
	var ls := CLanes.lane_state(st, id, {id: fl})
	var parts: Array[String] = []
	if int(ls["cuta"]) > 0 and int(ls["oa"]) >= 0:
		parts.append("%s %d" % [CData.faction_name(int(ls["oa"])), int(ls["cuta"])])
	if int(ls["cutb"]) > 0 and int(ls["ob"]) >= 0:
		parts.append("%s %d" % [CData.faction_name(int(ls["ob"])), int(ls["cutb"])])
	return {"take": int(ls["take"]), "cut": int(ls["cuta"]) + int(ls["cutb"]), "cut_who": ", ".join(parts),
		"idle": CLanes.idle(st, id), "war": CLanes.at_war(st, id), "v": int(ls["v"])}


## "+18 a turn" or the reason the lane pays nothing ("no trade agreement: +0", "at war: no trade, +0").
static func take_words(t: Dictionary) -> String:
	if bool(t["war"]):
		return "+0 (its ports are at war: no trade)"
	if bool(t["idle"]):
		return "+0 (no trade agreement between its ports)"
	return "+%d a turn" % int(t["take"])


## The raidable lanes of fleet fl for the Raid mode: [{id, kind "raid" / "war", take, cut, cut_who, idle, turns (1 =
## within this turn's sail, 0 on it already, -1 no way), why}], lanes that need a war marked "war" (never a lane whose
## ends are ours or our friends'). `rt`: CFleet.reach(st, fl, 10).
static func raid_marks(st: Dictionary, me: int, fl: Dictionary, rt: PackedInt32Array) -> Array:
	var out: Array = []
	if fl.is_empty() or int(fl["f"]) != me or fl.has("flota") or fl.has("sto") or fl.has("busy") or not CFleet.on(st) \
			or CData.SEA_LANES.is_empty():
		return out
	for id in CLanes.total():
		var e: Array = CLanes.ends(id)
		var hostile := CLanes.hostile(st, me, id)
		var other := false
		var ours := 0
		var ends := 0
		for x in e:
			if int(x) < 0:
				continue
			ends += 1
			var o := CState.owner(st, int(x))
			if o >= 0 and (o == me or CState.same_team(st, me, o)):
				ours += 1
			elif o >= 0 and not CState.friendly(st, me, o):
				other = true
		if ends > 0 and ours == ends:
			continue   # both ends ours: never offered
		if not hostile and not other:
			continue
		var stn := CLanes.raid_station(st, me, fl, id)
		var turns := -1
		if stn >= 0:
			turns = 0 if stn == CFleet.cell(fl) else (int(rt[stn]) + 1 if stn < rt.size() and rt[stn] >= 0 else -1)
		var d := lane_take(st, fl, id) if hostile else {"take": 0, "cut": 0, "cut_who": "", "idle": false, "war": false, "v": 0}
		out.append({"id": id, "kind": "raid" if hostile else "war", "take": int(d["take"]), "cut": int(d["cut"]), "cut_who": str(d["cut_who"]),
			"idle": bool(d["idle"]) or bool(d["war"]), "words": take_words(d) if hostile else "needs war",
			"turns": turns, "why": "" if hostile else "At peace with %s: declare war to raid the %s lane." % [_lane_other(st, me, id), CLanes.lane_name(id)]})
	return out


static func _lane_other(st: Dictionary, me: int, id: int) -> String:
	for x in CLanes.ends(id):
		if int(x) >= 0:
			var o := CState.owner(st, int(x))
			if o >= 0 and not CState.same_team(st, me, o):
				return CData.faction_name(o)
	return "its owner"


## The line of a fleet raiding lane `id` now: "Raiding Havana - Veracruz: +18 a turn, cutting Spain 24".
static func raider_line(st: Dictionary, fl: Dictionary, id: int) -> String:
	var t := lane_take(st, fl, id)
	var s := "Raiding %s: %s" % [CLanes.lane_name(id), take_words(t)]
	if int(t["cut"]) > 0:
		s += ", cutting %s" % str(t["cut_who"])
	return s


# ------------------------------------------------------------- army raid stance ---

## Why army a (of faction f) may not take the Raid stance here ("" when it may): raiding is for another faction's
## land at war (CRules.raid_map: the region's owner at war with the army, no siege).
static func raid_why(st: Dictionary, f: int, a: Dictionary) -> String:
	var r := int(a["r"])
	var o := CState.owner(st, r)
	if o >= 0 and (o == f or CState.friendly(st, f, o)):
		return "Raid: only in another faction's land"
	if o < 0 or not CState.at_war(st, f, o):
		return "Raid: only in the land of a faction you are at war with"
	return ""
