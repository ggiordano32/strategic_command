extends RefCounted
## "How this nation plays" (2026-11-16, the owner: "We also need to display how the brethren work at the beginning of the
## grand campaign. Because the player may have no idea"): a sheet of short rules shown once to a human player on turn 1 of
## a new campaign, and again from the game menu. Data: one table, BRIEFS, keyed by the faction's key; a faction with no
## entry shows nothing. Every number is read from the rules (CData / CSea constants and the state) when the sheet is
## built, so it never disagrees with them. View only: "seen" is a per-device flag in the tips file (tips.gd), never
## campaign state. Story campaigns and the lessons have their own openings and show nothing of this.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CSea := preload("res://campaign/csea.gd")
const CStory := preload("res://campaign/cstory.gd")
const Tips := preload("res://game/campaign/tips.gd")

## faction key -> {title, lines: [[icon, template, action]]}. A template's {tokens} come from values(); a line whose
## token is empty is left out (no patron, no enemies, nobody to trade with). action: "diplomacy" adds that button.
const BRIEFS := {
	"brethren": {
		"title": "The Articles of the Brethren",
		"lines": [
			["coin", "You live by plunder. Your havens earn {income} a turn and your crews cost {upkeep}.", ""],
			["assault", "Win a port and you choose: Sack it for gold and sail, or Hold it and draw {hold_pct}% of its income.", ""],
			["barracks", "Losses mend in a haven: dock at your own port or {patron}'s, and crews fill {refill}% a turn. A haven raises {haven_recruits} companies a turn.", ""],
			["peace", "{patron} gave you a letter of marque: its foes pay you {bonus}% more. War on {patron} voids it. It ends in {until}.", ""],
			["war", "{patron} is at war with {foes}. Take their towns: a sack also takes {purse}% of the owner's purse, so the rich ones pay most.", ""],
			["trade", "Trade treaties with {partners} pay about {trade} gold a turn each. Open Diplomacy.", "diplomacy"],
			["raid", "An army in enemy land takes {raid}% of its income a turn; a fleet on an enemy sea lane, {lane}% of its trade.", ""],
			["ship", "A galleon out-guns you: close fast and board her together.", ""],
		],
	},
}


static func key_of(f: int) -> String:
	return str(CData.FACTIONS[f]["key"]) if f >= 0 and f < CData.FACTIONS.size() else ""


static func has(f: int) -> bool:
	return BRIEFS.has(key_of(f))


static func title(f: int) -> String:
	return str(BRIEFS[key_of(f)]["title"]) if has(f) else ""


## The flag's key in the tips file (a per-device view flag).
static func flag(f: int) -> String:
	return "brief_" + key_of(f)


## The sheet is due: this faction has an entry, the campaign is not a story, and this device has not shown it yet.
static func due(st: Dictionary, f: int) -> bool:
	return has(f) and not CStory.on(st) and CState.is_human(st, f) and not Tips.seen(flag(f))


static func mark_seen(f: int) -> void:
	if has(f):
		Tips.mark(flag(f))


## The patron: the nation whose letter of marque f holds ([nation, until]; [-1, 0] none).
static func patron(st: Dictionary, f: int) -> Array:
	for m in CSea.marques(st):
		if int(m[1]) == f:
			return [int(m[0]), int(m[2])]
	return [-1, 0]


static func trade_partners(st: Dictionary, f: int) -> Array:
	var out: Array = []
	for g in CState.nf():
		if CRules.check_proposal(st, f, g, "trade") == "" and not CSea.pirate(g):
			out.append(g)
	return out


## What one more trade treaty with g pays f a turn (the income rule's own sum).
static func trade_pay(st: Dictionary, f: int, g: int) -> int:
	var n := mini(CState.regions_of(st, f).size(), CState.regions_of(st, g).size())
	return mini(CData.TRADE_CAP, CData.TRADE_BASE + CData.TRADE_PER_REGION * n)


static func _names(list: Array) -> String:
	var n: Array[String] = []
	for g in list:
		n.append(CData.faction_name(int(g)))
	if n.size() <= 1:
		return "".join(n)
	return ", ".join(n.slice(0, n.size() - 1)) + " and " + n[n.size() - 1]


## The tokens of the templates for faction f now.
static func values(st: Dictionary, f: int) -> Dictionary:
	var v := {}
	v["income"] = str(int(CRules.income(st, f)["total"]))
	v["upkeep"] = str(CRules.upkeep(st, f))
	v["hold_pct"] = str(CSea.k("PIRATE_LAND_PCT", 75))
	v["haven_recruits"] = str(CSea.k("HAVEN_RECRUITS", 2))
	v["refill"] = str(CData.REPLENISH_BASE)
	v["bonus"] = str(CSea.k("MARQUE_BONUS_PCT", 50))
	v["purse"] = str(CSea.k("SACK_TREASURY_PCT", 15))
	v["raid"] = str(CData.RAID_PCT)
	v["lane"] = str(CData.LANE_RAID_PCT * CData.LANE_RAID_TAKE / 100)
	var p := patron(st, f)
	v["patron"] = CData.faction_name(int(p[0])) if int(p[0]) >= 0 else ""
	v["until"] = CData.date_text(int(p[1])) if int(p[0]) >= 0 else ""
	var foes: Array = []
	if int(p[0]) >= 0:
		for g in CState.nf():
			if g != f and g != int(p[0]) and CState.alive(st, g) and CState.at_war(st, int(p[0]), g) and not CSea.pirate(g):
				foes.append(g)
	v["foes"] = _names(foes)
	var ps := trade_partners(st, f)
	v["partners"] = _names(ps)
	v["trade"] = str(trade_pay(st, f, int(ps[0]))) if not ps.is_empty() else ""
	return v


## The sheet's lines for faction f: [[icon, text, action], ...] (empty without an entry).
static func lines(st: Dictionary, f: int) -> Array:
	var out: Array = []
	if not has(f):
		return out
	var v := values(st, f)
	for row in BRIEFS[key_of(f)]["lines"]:
		var t := str(row[1])
		var skip := false
		for k in v:
			if t.find("{" + str(k) + "}") >= 0:
				if str(v[k]) == "":
					skip = true
				t = t.replace("{" + str(k) + "}", str(v[k]))
		if not skip:
			out.append([str(row[0]), t, str(row[2])])
	return out


## (2026-11-16) The trade hint: turns 1-5, a human faction with no trade treaty, a net income below zero and a nation it
## could trade with: one plain sentence naming them and what they would pay ("" when not due). View only; shown once
## per device by campaign_screen.tip_scan with the Diplomacy button (the Brethren's sheet says it too).
static func trade_hint(st: Dictionary, f: int) -> String:
	if f < 0 or CStory.on(st) or not CState.is_human(st, f) or int(st["turn"]) > 4:
		return ""
	for g in CState.nf():
		var d := CState.dip(st, f, g) if g != f else CState.PEACE
		if d == CState.TRADE or d == CState.ALLIED:
			return ""
	var ps := trade_partners(st, f)
	if ps.is_empty() or int(CRules.income(st, f)["total"]) - CRules.upkeep(st, f) >= 0:
		return ""
	return "Your income is short of your upkeep. Trade treaties are open with %s: about %d gold a turn each." % [
		_names(ps), trade_pay(st, f, int(ps[0]))]
