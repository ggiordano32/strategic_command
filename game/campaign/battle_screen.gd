extends RefCounted
## The battle screen on the overworld (docs/STATUS.md item 4b): one screen
## in two states, for auto-resolved and fought battles alike.
##
## Pre-battle (the Battles dialog, solo and online): a map preview (the
## settlement drawn from its seed by city_preview.gd, or the field's ground
## and woods with both deployment edges), both sides as rows of unit cards
## (symbol with tier mark, men, a health bar of men against full strength)
## grouped by army and faction, garrison and support armies included, the
## siege equipment line, the odds bar, and the buttons.
##
## Result (after auto-resolve or a fought battle): VICTORY / DEFEAT / DRAW
## for the viewing player, the one-line outcome, "Auto-resolved" / "Fought",
## and the same card rows with survivors against fielded (the lost part
## marked) and each unit's losses; per-side totals with the side's kills
## (the enemy's dead). A fought battle's outcome also carries each unit's
## kills (the sim's u_kills): its cards show "kills N"; an auto-resolved one
## does not, and the note says kills are counted per side.
##
## View only: reads the state, a snapshot taken when the battle starts and
## the outcome dictionary (CBattle.outcome_from_result); never writes state.

const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const Howto := preload("res://game/campaign/howto.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const CSea := preload("res://campaign/csea.gd")
const UT := preload("res://sim/unit_types.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const Terrain := preload("res://sim/terrain.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const Traits := preload("res://game/unit_traits.gd")
const UiIcons := preload("res://game/ui_icons.gd")
const CChars := preload("res://campaign/cchars.gd")
const Icons := preload("res://game/unit_icons.gd")
const CityPreview := preload("res://game/campaign/city_preview.gd")
const GroundPalette := preload("res://game/ground_palette.gd")
const SeaScreen := preload("res://game/campaign/sea_screen.gd")
const Weather := preload("res://game/weather.gd")
const FallenCard := preload("res://game/campaign/fallen_card.gd")
const CSeaShore := preload("res://campaign/cfleet.gd")  # (support the shore: the ships in the battle)

const WIDE := 640.0       # logical px: sides side by side from this dialog width
const COL_HEALTH := Color(0.45, 0.8, 0.4)
const COL_LOST := Color(0.9, 0.22, 0.18)
const KILLS_NOTE := "Each card shows that unit's own losses; kills are counted per side (the battle does not record which unit killed whom)."
## A fought battle's outcome carries each unit's kills (CBattle.outcome_from_result).
const KILLS_NOTE_UNITS := "Each card shows that unit's own losses and the enemies its men killed (kills, with kills per 10 men lost); tap a card for its kills by enemy type."


# ------------------------------------------------------------- snapshot ---

## Plain data of battle b as it stands (taken when the battle starts, so the
## result can be drawn after the state has moved on): per side, groups
## {army (-1 garrison), f, name, support, units: [{unit, ty, n, full, on}]}
## in the order CBattle.build fields them (`on` 1: on the field, 2: a
## reinforcement past the side's BATTLE_SIDE_MAX, arriving during the
## battle, 0: no men). me: the viewer's side (-1 neither).
static func snapshot(st: Dictionary, b: Dictionary, viewer: int) -> Dictionary:
	if b.has("sea"):
		return SeaScreen.snapshot(st, b, viewer)  # (N3a) a sea battle
	var r := int(b["r"])
	var kind := str(b.get("kind", ""))
	var arm := CRules.battle_armies(st, b)
	var facs := CRules.battle_factions(st, b)
	var reinf: Array = b.get("reinf", [])
	var sides := [[], []]
	var split := CBattle.field_split(st, b, arm)
	for sd in 2:
		var fk: Dictionary = split[sd]["field"]
		for a in arm[sd]:
			var f := int(a["f"])
			var g := {"army": int(a["id"]), "f": f, "name": "%s army" % str(CData.FACTIONS[f]["adj"]),
				"support": 1 if reinf.has(int(a["id"])) else 0, "units": [], "chars": []}
			# Heroes and agents that go in with it (the fit ones).
			for c in CChars.side_list(st, [a]):
				g["chars"].append({"id": int(c["id"]), "kind": str(c["kind"]), "name": str(c["name"])})
			for k in CState.unit_count(a):
				var u: Dictionary = a["units"][k]
				var n := int(u["n"])
				var ty := UT.index_of(str(u["t"]))
				var on := 0
				if n > 0:
					on = 1 if fk.has("%d:%d" % [int(a["id"]), k]) else 2
				g["units"].append({"unit": k, "ty": ty, "n": n, "full": maxi(UT.size_of(ty), 1), "on": on,
					"ak": str(u.get("ak", "")), "vet": Traits.vet_of(u)})
			sides[sd].append(g)
	if kind != "field":
		var gar := CRules.garrison(st, r)
		if not gar.is_empty():
			var g2 := {"army": -1, "f": CState.owner(st, r), "name": "Garrison of %s" % str(CData.REGIONS[r]["city"]),
				"support": 0, "units": []}
			for k in gar.size():
				var ty2 := UT.index_of(str(gar[k]["t"]))
				var n2 := int(gar[k]["n"])
				g2["units"].append({"unit": k, "ty": ty2, "n": n2, "full": maxi(int(gar[k]["full"]), 1), "on": 1 if n2 > 0 else 0})
			sides[1].append(g2)
	var me := -1
	for sd in 2:
		if me < 0 and facs[sd].has(viewer):
			me = sd
	if me < 0 and viewer >= 0:
		for sd in 2:
			for f in facs[sd]:
				if me < 0 and int(f) >= 0 and CState.friendly(st, int(f), viewer):
					me = sd
	return {"bid": int(b["id"]), "r": r, "kind": kind, "settlement": int(b.get("settlement", 1)),
		"facs": facs, "lead": [int(b["att_f"]), int(b["def_f"])], "sides": sides, "me": me,
		"walls": CState.walls(st, r), "equip": CBattle.siege_equipment(st, b), "title": title(st, b),
		"works": CBattle.works_of(st, b) if int(b.get("settlement", 1)) == 0 else {},
		"towers": _tower_counts(st, b), "shore": shore_line(st, b)}


## (2026-11-05, support the shore) The ships supporting battle b, by side ("" none): "At sea: the Miskito's frigate,
## frigate, sloop and sloop support the defenders (6 guns; 130 men to land in the boats)."
static func shore_line(st: Dictionary, b: Dictionary) -> String:
	var per := [[], []]
	var guns := [0, 0]
	var men := [0, 0]
	var facs := [-1, -1]
	for x in CSeaShore.shore_list(st, b):
		var cs := int(x["cs"])
		(per[cs] as Array).append(str((x["row"] as Dictionary).get("name", x["ship"]["t"])).to_lower())
		var e: Dictionary = CSeaShore.shore_entry(x, 0)
		guns[cs] += int(e["guns"])
		men[cs] += int(e["men"])
		facs[cs] = int(x["fl"]["f"])
	var out: Array = []
	for cs in 2:
		if (per[cs] as Array).is_empty():
			continue
		out.append("At sea: %s %s support%s the %s (%d gun%s firing on the land; %d men to land in the boats)." % [
			CData.FACTIONS[int(facs[cs])]["adj"], ", ".join(per[cs]), "s" if (per[cs] as Array).size() == 1 else "",
			"attackers" if cs == 0 else "defenders", guns[cs], "" if guns[cs] == 1 else "s", men[cs]])
	return " ".join(out)


## The wall engines the sim will add to a walled settlement's defenders
## (BattleSim._siege_towers): [bolt towers, stone towers, workshop 0/1], or []
## when there are none. Upper bounds: a small ring may hold fewer.
static func _tower_counts(st: Dictionary, b: Dictionary) -> Array:
	if int(b.get("settlement", 1)) == 0 or str(b.get("kind", "")) == "field":
		return []
	var wl := CState.walls(st, int(b["r"]))
	if wl < 2 or wl >= BattleSim.TOWERS_MAX.size():
		return []
	var shop := 1 if CBattle.city_buildings(st, int(b["r"])).has(BattleSim.TOWER_AMMO_BLD) else 0
	return [BattleSim.TOWERS_MAX[wl], BattleSim.TOWERS_STONE[wl], shop]


## The defenders' "Wall engines" line ("" none).
static func towers_line(snap: Dictionary) -> String:
	var t: Array = snap.get("towers", [])
	if t.is_empty():
		return ""
	var bits: Array[String] = []
	if int(t[0]) > 0:
		bits.append("%d bolt throwers" % int(t[0]))
	if int(t[1]) > 0:
		bits.append("%d stone throwers" % int(t[1]))
	var s := "Wall engines (up to): %s, on the towers, crewed and shooting on their own." % " and ".join(bits)
	if int(t[2]) != 0:
		s += " (Workshop: half as many shots again.)"
	return s


## The pre-battle card's reinforcements line.
static func arriving_line(n: int) -> String:
	return "Arriving: %d unit%s (past the %d on the field; they come up as units fall, or from 2 minutes in)" % [
		n, "" if n == 1 else "s", CData.BATTLE_SIDE_MAX]


static func _names(list: Array) -> String:
	var out: Array[String] = []
	for f in list:
		out.append(CData.faction_name(int(f)))
	return " and ".join(out)


## "Assault on Roma (Latium): Rome storm the walls held by Greeks".
static func title(st: Dictionary, b: Dictionary) -> String:
	if b.has("sea"):
		return SeaScreen.title(st, b)
	var r := int(b["r"])
	var facs := CRules.battle_factions(st, b)
	var a := _names(facs[0])
	var d := _names(facs[1])
	var city := str(CData.REGIONS[r]["city"])
	var reg := str(CData.REGIONS[r]["name"])
	match str(b.get("kind", "")):
		"assault":
			return "Assault on %s (%s): %s storm the walls held by %s" % [city, reg, a, d]
		"sally":
			return "Sally from %s (%s): %s ride out against the besiegers, %s (a field battle)" % [city, reg, d, a]
		"relief":
			return "Relief of %s (%s): %s and the garrison against the besiegers, %s (a field battle)" % [city, reg, d, a]
		"field":
			return "Field battle in %s: %s ran into %s in the open (no walls, no garrison)" % [reg, a, d]
	return "Battle of %s (%s): %s (attacking) against %s" % [city, reg, a, d]


## The siege equipment line ("" for a field battle or an open town).
static func equipment_line(snap: Dictionary) -> String:
	var w := int(snap["walls"])
	if int(snap["settlement"]) == 0 or w <= 0:
		return ""
	var eq: Dictionary = snap["equip"]
	var parts: Array[String] = []
	if int(eq.get("ladders", 0)) > 0:
		parts.append("%d sets of ladders" % int(eq["ladders"]))
	if int(eq.get("ram", 0)) > 0:
		parts.append("a ram")
	if int(eq.get("poles", 0)) > 0:
		parts.append("%d sets of scaling poles" % int(eq["poles"]))
	var nt := int(eq.get("towers", 0))
	if nt > 0:
		parts.append("a siege tower" if nt == 1 else "%d siege towers" % nt)
	var lst := ""
	for k in parts.size():
		lst += (", " if k < parts.size() - 1 else " and ") if k > 0 else ""
		lst += parts[k]
	var t := "Siege equipment: " + (lst if not parts.is_empty() else "none (the attackers' own artillery only)")
	if w >= 2:
		t += ". The walls (level %d) carry towers with engines." % w
	else:
		t += ". Walls level 1, no towers."
	return t


## The mantlets line of an assault ("" none): the attackers' wooden missile
## screens (BattleSim EQ_MANTLET).
static func mantlet_line(snap: Dictionary) -> String:
	if int(snap["settlement"]) == 0 or int(snap["walls"]) <= 0:
		return ""
	var n := int((snap["equip"] as Dictionary).get("mantlets", 0))
	if n <= 0:
		return ""
	return "Mantlets: %d for the attackers, wooden screens their foot carry and set down before their archers and engines (%d %% of the arrows at the men behind one stopped)." % [
		n, BattleSim.MANTLET_COVER_PCT]


## The field works line of a field battle ("" none): each side's stakes
## lines and caltrop fields to place in the deployment, and the defenders'
## camp when they stand fortified.
static func works_line(snap: Dictionary) -> String:
	var wk: Dictionary = snap.get("works", {})
	if wk.is_empty():
		return ""
	var parts: Array[String] = []
	for cs in 2:
		var w: Array = wk["w"][cs]
		var bits: Array[String] = []
		if int(w[0]) > 0:
			bits.append("%d stakes line%s" % [int(w[0]), "" if int(w[0]) == 1 else "s"])
		if int(w[1]) > 0:
			bits.append("%d caltrop field%s" % [int(w[1]), "" if int(w[1]) == 1 else "s"])
		if not bits.is_empty():
			parts.append("%s %s" % ["attackers" if cs == 0 else "defenders", " and ".join(bits)])
	var t := ""
	if bool(wk["fort"]):
		t = "The defenders are fortified: they fight in a camp, a ditch and a wooden palisade with open gaps. "
	if not parts.is_empty():
		t += "Field works (placed in the deployment): " + "; ".join(parts) + "."
	return t.strip_edges()


# ------------------------------------------------------------ pre-battle ---

static func _dialog_w(s) -> float:
	return minf(900.0, s._vp().x - 24) - 48


## Field battle b's scenario if it is fought at a river crossing (the
## scenario's "river" key, campaign/cbattle.gd), else {}.
static func _crossing(st: Dictionary, b: Dictionary) -> Dictionary:
	if int(b.get("settlement", 1)) != 0:
		return {}
	var sc: Dictionary = CBattle.build(st, b)["scenario"]
	return sc if sc.get("river") is Dictionary else {}


## The pre-battle screen of pending battle b as a card. The button row
## ("battle_buttons") sits under the odds, near the top, with a box for
## status lines above it ("battle_status"; the online dialog swaps the
## buttons and adds who holds the battle there).
static func pre(s, st: Dictionary, b: Dictionary) -> Control:
	if b.has("sea"):
		return SeaScreen.pre(s, st, b)
	var snap := snapshot(st, b, int(s.f))
	var w := _dialog_w(s)
	var wide := w >= WIDE
	var p := Kit.panel(Color(1, 1, 1, 0.06), 8)
	p.name = "battle_screen"
	var v := Kit.vbox(8)
	p.add_child(v)
	v.add_child(Kit.label(str(snap["title"]), Kit.FONT, Kit.COL_GOLD, true))
	var r := int(b["r"])
	# Map preview and the facts beside it (below it on a narrow screen).
	var top: BoxContainer = Kit.vbox(8)
	if wide:
		top = Kit.hbox(10)
	v.add_child(top)
	var pw := minf(w * (0.42 if wide else 1.0), 360.0)
	var prev: Control
	var cap := ""
	var csc := _crossing(st, b) if int(snap["settlement"]) == 0 else {}
	if int(snap["settlement"]) != 0:
		prev = CityPreview.for_region(st, r, pw)
		var sz: Vector2 = prev.custom_minimum_size
		var maxh := 300.0
		if s._vp().y < 600:
			maxh = 140.0  # a landscape phone: the buttons stay in sight
		elif wide:
			maxh = 230.0
		if sz.y > maxh:
			prev.custom_minimum_size = sz * (maxh / sz.y)
		cap = CBattle.city_caption(st, r) + ". Defenders inside, the arrow is the attackers' approach."
	elif not csc.is_empty():
		# A river crossing: the crossing's own map (docs/DESIGN.md "River crossings").
		var rv: Dictionary = csc["river"]
		prev = CityPreview.for_crossing(csc["terrain"], rv, pw, int(csc["width_m"]), int(csc["height_m"]))
		var cmin: Vector2 = prev.custom_minimum_size
		var cmax := 140.0 if s._vp().y < 600 else 230.0
		if cmin.y > cmax:
			prev.custom_minimum_size = cmin * (cmax / cmin.y)
		cap = "A river crossing by a %s: the defenders hold the far bank%s; the arrow is the attackers' way over." % [
			"bridge" if int(rv.get("kind", 0)) == 1 else "ford",
			", fortified at the crossing" if csc.has("fortified") else ""]
	else:
		prev = FieldPreview.new(r, [CData.faction_color(int(snap["lead"][0])), CData.faction_color(int(snap["lead"][1]))],
			Vector2(pw, minf(pw * 0.55, 120.0 if s._vp().y < 600 else 170.0)))
		var rd: Dictionary = CData.REGIONS[r]
		var where := "outside the walls of %s" % rd["city"] if str(snap["kind"]) in ["sally", "relief"] else "in the open"
		cap = "%s ground %s, woods %d%%. Attackers deploy from the south, defenders from the north." % [
			Terrain.KIND_NAMES[int(rd["terrain"])], where, int(rd["forest"])]
	prev.name = "battle_preview"
	prev.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	prev.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(prev)
	var info := Kit.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(info)
	info.add_child(Kit.label(cap, Kit.FONT_SMALL, Kit.COL_DIM, true))
	var eq := equipment_line(snap)
	if eq != "":
		var el := Kit.label(eq, Kit.FONT_SMALL, Color.WHITE, true)
		el.name = "siege_equipment"
		Kit.label_icon(el, "ladder")
		info.add_child(el)
	var ml := mantlet_line(snap)
	if ml != "":
		var mlab := Kit.label(ml, Kit.FONT_SMALL, Color.WHITE, true)
		mlab.name = "mantlets"
		Kit.label_icon(mlab, "mantlet")
		info.add_child(mlab)
	if str(snap.get("shore", "")) != "":
		var shl := Kit.label(str(snap["shore"]), Kit.FONT_SMALL, Color.WHITE, true)
		shl.name = "shore_ships"
		info.add_child(shl)
	var wl := works_line(snap)
	if wl != "":
		var wlab := Kit.label(wl, Kit.FONT_SMALL, Color.WHITE, true)
		wlab.name = "field_works"
		Kit.label_icon(wlab, "palisade" if bool(snap["works"]["fort"]) else "stakes")
		info.add_child(wlab)
	var wxs := str(b.get("weather", ""))
	if wxs != "" and not (s.tutorial != null and s.tutorial.is_lesson_battle(b)):
		# The forecast (2026-11-09): the battle's weather, decided by the rules, and what it does (game/weather.gd).
		var wxl := Kit.label("Weather: " + Weather.short_line(wxs) + ".", Kit.FONT_SMALL, Color.WHITE, true)
		wxl.name = "battle_weather"
		wxl.mouse_filter = Control.MOUSE_FILTER_PASS
		Kit.label_icon(wxl, Weather.icon_of(wxs))
		Kit.tip(wxl, Weather.rule_title(wxs), "\n".join(Weather.effects(wxs)) + "\nFought or auto-resolved, the battle is fought in this weather.")
		info.add_child(wxl)
	var facs: Array = snap["facs"]
	var hs := CRules.battle_humans(st, b)
	var human_att: bool = not hs.is_empty() and facs[0].has(hs[0])
	var lead: Array = snap["lead"]
	info.add_child(Kit.odds_view(CBattle.shown_odds(st, b), 0 if human_att else 1, [_names([lead[0]]), _names([lead[1]])],
		[CData.faction_color(int(lead[0])), CData.faction_color(int(lead[1]))],
		"Balance of power (the battle formula's estimate of the auto-resolve, which fights it out with the battle AI):"))
	var jl := join_line(st, b)
	if jl != "":
		var jlab := Kit.label(jl, Kit.FONT_SMALL, Color.WHITE, true)
		jlab.name = "battle_joiners"
		info.add_child(jlab)
	var nr := retreat_lines(st, b, int(s.f))
	for i in nr.size():
		# (2026-11-12) No retreat for an army that fell back once this turn; shattered if beaten far from friendly ground.
		var nlab := Kit.label(str(nr[i]), Kit.FONT_SMALL, Kit.COL_BAD, true)
		nlab.name = "no_retreat_%d" % i
		info.add_child(nlab)
	if not (b["reinf"] as Array).is_empty():
		if b.has("edge"):
			info.add_child(Kit.label("Reinforcements within a turn's march join%s." % (
				", arriving from the map edge they march from" if int(b.get("settlement", 1)) == 0 else ""), Kit.FONT_SMALL, Kit.COL_DIM, true))
		else:
			info.add_child(Kit.label("Reinforcements from neighbouring regions join the line.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	var status := Kit.vbox(4)
	status.name = "battle_status"
	info.add_child(status)
	var bid := int(b["id"])
	var sack_row := sack_card(s, st, b)
	if sack_row != null:
		info.add_child(sack_row)
	var h := Kit.hbox(8)
	h.name = "battle_buttons"
	h.alignment = BoxContainer.ALIGNMENT_END
	var ab := Kit.icon_button("Auto-resolve", "end_turn", func(): s.auto_resolve(bid), 130)
	ab.name = "auto_%d" % bid
	if s.tutorial != null and s.tutorial.is_lesson_battle(b):
		ab.disabled = true   # the tutorial's battle is the lesson: Fight only
		Kit.tip(ab, "", Howto.text("lesson_6_auto"))
	h.add_child(ab)
	var fb := Kit.icon_button("Fight", "battles", func(): s.fight(bid), 110)
	fb.name = "fight_%d" % bid
	h.add_child(fb)
	info.add_child(h)
	v.add_child(_sides(snap, {}, wide))
	return p


## (2026-11-25) Sack or hold, chosen when the attack is confirmed: for a human pirate attacking a port that the victory-
## screen question would be asked of (CSea.sack_choice with a win assumed: the same test), two toggle buttons "Sack" and
## "Hold" under one line saying what each does, preset to the default (CSea.sacks). The pick is the screen's own memory
## (`s.sack_pick`, battle id -> 1 / 2): the victory screen opens with it preselected and an auto-resolve uses it; no
## state key, no rules change. null when the choice would not be asked.
static func sack_card(s, st: Dictionary, b: Dictionary) -> Control:
	if int(s.f) < 0:
		return null
	var due := CSea.sack_choice(st, b, {"winner": 0, "draw": 0}, int(s.f))
	if due.is_empty():
		return null
	var bid := int(b["id"])
	if not s.sack_pick.has(bid):
		s.sack_pick[bid] = 1 if CSea.sacks(st, int(due["r"]), int(s.f)) else 2
	var city := str(CData.REGIONS[int(due["r"])]["city"])
	var o := int(due["owner"])
	var box := Kit.vbox(4)
	box.name = "sack_card"
	box.add_child(Kit.label("If %s falls:" % city, Kit.FONT_SMALL, Kit.COL_GOLD, true))
	var row := Kit.hbox(8)
	box.add_child(row)
	var info := Kit.label("", Kit.FONT_SMALL, Color.WHITE, true)
	info.name = "sack_info"
	box.add_child(info)
	var group := ButtonGroup.new()
	var show := func(v: int):
		info.text = ("Sack: %d gold now; its buildings fall a level and the town stays %s." % [int(due["gold"]),
			("%s's" % CData.faction_name(o)) if o >= 0 else "independent"]) if v == 1 else \
			("Hold: %s pays %d gold a turn; garrison %d%%, works and recruits lost." % [city, int(due["income"]), int(due["gar"])])
	for v in [1, 2]:
		var btn := Kit.button("Sack" if v == 1 else "Hold", Callable(), 110)
		btn.toggled.connect(func(on: bool):
			if on:
				s.sack_pick[bid] = v
				show.call(v))
		btn.name = "sack_btn" if v == 1 else "hold_btn"
		btn.toggle_mode = true
		btn.button_group = group
		btn.button_pressed = int(s.sack_pick[bid]) == v
		row.add_child(btn)
	show.call(int(s.sack_pick[bid]))
	return box


## (2026-11-12, rout losses and shattered armies) The warnings before battle b (version 10), the viewer's side first:
## "No retreat: your army fell back once this turn; beaten again, it is destroyed." / "Far from friendly ground: beaten
## badly (under a quarter of its men), your army is shattered." and the same of the enemy. [] none.
static func retreat_lines(st: Dictionary, b: Dictionary, viewer: int) -> Array:
	var out: Array = []
	if not CRules.rout_on(st) or b.has("sea"):
		return out
	var arm := CRules.battle_armies(st, b)
	var mine := CRules.battle_side_of(st, b, viewer)
	for k in 2:
		var sd := k if mine < 0 else (mine if k == 0 else 1 - mine)
		var fell := false
		var shat := false
		for a in arm[sd]:
			if (b["reinf"] as Array).has(int(a["id"])):
				continue
			var why := CRules.no_retreat(st, b, a)
			fell = fell or why == "fell"
			shat = shat or why == "shatter"
		var who := "the enemy"
		if sd == mine:
			who = "your army"
		elif mine < 0:
			who = "the attackers" if sd == 0 else "the defenders"
		if fell:
			out.append("No retreat: %s fell back once this turn; beaten again, it is destroyed." % who)
		elif shat:
			out.append("Far from friendly ground: beaten badly (under %d%% of its men left), %s is shattered, not withdrawn." % [CRules.SHATTER_PCT, who])
	return out


## (2026-11-12) The rout of battle snap["bid"] (its battle event): "The beaten withdrew before real fighting. The rout:
## 140 more men lost in the pursuit." ("" none).
static func rout_line(snap: Dictionary, st: Dictionary) -> String:
	var be := {}
	for e in st.get("events", []):
		if str(e.get("k", "")) == "battle" and int(e.get("battle", -1)) == int(snap.get("bid", -2)):
			be = e
	var out: Array[String] = []
	if int(be.get("early", 0)) != 0:
		out.append("The beaten side withdrew before real fighting: the pursuit cost it more.")
	if int(be.get("rout", 0)) > 0:
		out.append("The rout: %d more men lost in the pursuit." % int(be["rout"]))
	return " ".join(out)


## (2026-11-12) The armies of the battle (snap's sides) destroyed after it: their fallen-card events, in order.
static func fallen_events(snap: Dictionary, st: Dictionary) -> Array:
	var ids := {}
	for sd in 2:
		for g in snap["sides"][sd]:
			if int(g["army"]) >= 0:
				ids[int(g["army"])] = 1
	var out: Array = []
	for e in st.get("events", []):
		if FallenCard.is_fall(e) and ids.has(int(e.get("army", -1))) and int(e["turn"]) == int(st["turn"]):
			out.append(e)
	return out


## Several humans in the campaign: who may fight battle b live ("Players:
## Rome, Carthage (attackers); Macedon (defenders). Without an army,
## given units: Epirus (attackers)."); "" with one human.
static func join_line(st: Dictionary, b: Dictionary) -> String:
	if (st.get("humans", []) as Array).size() < 2:
		return ""
	var per := [[], []]
	for f in CRules.battle_humans(st, b):
		var cs := CRules.battle_side_of(st, b, int(f))
		if cs >= 0:
			per[cs].append(CData.faction_name(int(f)))
	var gs := [[], []]
	for f in CRules.battle_guests(st, b):
		var cs := CRules.battle_side_of(st, b, int(f))
		if cs >= 0:
			gs[cs].append(CData.faction_name(int(f)))
	var parts: Array[String] = []
	for cs in 2:
		if not (per[cs] as Array).is_empty():
			parts.append("%s (%s)" % [", ".join(per[cs]), "attackers" if cs == 0 else "defenders"])
	var t := "Players: %s." % "; ".join(parts)
	var gp: Array[String] = []
	for cs in 2:
		if not (gs[cs] as Array).is_empty():
			gp.append("%s (%s)" % [", ".join(gs[cs]), "attackers" if cs == 0 else "defenders"])
	if not gp.is_empty():
		t += " May join without an army, given units: %s." % "; ".join(gp)
	return t


## Tap on a result card: show (or hide, tapped again) that unit's kills by
## enemy type under its group's cards.
static func _toggle_kills(card: Control, detail: Label, cards: Array) -> void:
	if detail.visible and detail.get_meta("card", null) == card:
		detail.visible = false
		card.picked = false
		return
	for c in cards:
		c.picked = false
		c.queue_redraw()
	detail.set_meta("card", card)
	card.picked = true
	detail.text = Kit.kills_detail("%s (%d men)" % [CData.unit_name(UT.key_of(card.ty), card.name_f), card.men], card.kills, card.dead, card.kills_by)
	detail.visible = true
	card.queue_redraw()


## Both sides' card rows: attackers left, defenders right (stacked when
## narrow). res: outcome units keyed "army:unit" (empty: pre-battle).
static func _sides(snap: Dictionary, res: Dictionary, wide: bool) -> Control:
	var box: BoxContainer = Kit.vbox(10)
	if wide:
		box = Kit.hbox(12)
	box.name = "battle_sides"
	for sd in 2:
		box.add_child(_side(snap, sd, res))
	return box


static func _side(snap: Dictionary, sd: int, res: Dictionary) -> Control:
	var col := Kit.vbox(6)
	col.name = "side_%d" % sd
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.0
	var groups: Array = snap["sides"][sd]
	var men := 0
	var units := 0
	var arriving := 0
	for g in groups:
		for u in g["units"]:
			if int(u["on"]) != 0:
				men += int(u["n"])
				units += 1
			if int(u["on"]) == 2:
				arriving += 1
	var lead := int(snap["lead"][sd])
	var you := " (you)" if int(snap["me"]) == sd else ""
	var head := "%s%s: %s" % ["Attackers" if sd == 0 else "Defenders", you, _names(snap["facs"][sd])]
	col.add_child(Kit.label(head, Kit.FONT, CData.faction_color(lead).lightened(0.35), true))
	if res.is_empty():
		col.add_child(Kit.label("%d units, %d men" % [units, men], Kit.FONT_SMALL, Kit.COL_DIM))
		if arriving > 0:
			# Reinforcements (docs/DESIGN.md "Reinforcements"): past the side's
			# field slots, arriving as its units fall or after two minutes.
			var al := Kit.label(arriving_line(arriving), Kit.FONT_SMALL, Kit.COL_GOLD, true)
			al.name = "arriving_%d" % sd
			col.add_child(al)
	var tot := {"fielded": 0, "back": 0, "dead": 0, "fled": 0}
	for g in groups:
		var gh := Kit.hbox(6)
		gh.add_child(Kit.faction_mark(int(g["f"]), 16))
		var gmen := 0
		for u in g["units"]:
			gmen += int(u["n"])
		var gt := str(g["name"]) + (" (support)" if int(g["support"]) != 0 else "")
		gh.add_child(Kit.label("%s, %d men" % [gt, gmen], Kit.FONT_SMALL, Color.WHITE, true))
		col.add_child(gh)
		var fl := Kit.flow(5)
		var detail := Kit.label("", Kit.FONT_SMALL, Kit.COL_GOLD, true)
		detail.visible = false
		var gcards: Array = []
		for u in g["units"]:
			var card := UnitCard.new(int(u["ty"]), int(u["n"]), int(u["full"]), CData.faction_color(int(g["f"])))
			card.name_f = int(g["f"])
			card.fielded = int(u["on"]) != 0
			card.ak = UT.ammo_index(str(u.get("ak", "")))
			card.vet = int(u.get("vet", 0))
			var key := "%d:%d" % [int(g["army"]), int(u["unit"])]
			if not res.is_empty() and card.fielded:
				var e: Dictionary = res.get(key, {})
				if not e.is_empty():
					var routed := int(e["routed"])
					var back := mini(int(e["remaining"]) + int(e["withdrawn"]) + routed * CData.ROUT_RETURN / 100, card.men)
					card.back = back
					card.dead = int(e["killed"])
					card.set_kills(int(e.get("kills", -1)))
					card.kills_by = e.get("kills_by", [])
					tot["fielded"] += card.men
					tot["back"] += back
					tot["dead"] += int(e["killed"])
					tot["fled"] += routed
				else:
					card.back = card.men
					tot["fielded"] += card.men
					tot["back"] += card.men
			card.name = "card_%d_%s" % [sd, key.replace(":", "_").replace("-", "g")]
			card.tooltip_text = card.describe()
			fl.add_child(card)
			gcards.append(card)
			if card.kills >= 0 and card.back >= 0:
				card.tapped.connect(_toggle_kills.bind(card, detail, gcards))
		col.add_child(fl)
		detail.name = "kills_detail_%d_%d" % [sd, int(g["army"])]
		col.add_child(detail)
		for c in g.get("chars", []):
			var ty_c := UT.index_of(str(c["kind"]))
			var fell := res.has("c:%d" % int(c["id"])) and int(res["c:%d" % int(c["id"])]) == 0
			var cl := Kit.label("%s %s%s" % [CChars.display(str(c["kind"])), str(c["name"]), " fell, wounded" if fell else ""],
				Kit.FONT_SMALL, Kit.COL_BAD if fell else Kit.COL_GOLD, true)
			cl.name = "char_%d_%d" % [sd, int(c["id"])]
			cl.tooltip_text = Traits.char_text(ty_c)
			Kit.label_icon(cl, Traits.char_icon(ty_c))
			col.add_child(cl)
	var tl := towers_line(snap) if sd == 1 else ""
	if tl != "":
		if not res.is_empty():
			tl += " (Their fate is not part of the battle record.)"
		var tlab := Kit.label(tl, Kit.FONT_SMALL, Color.WHITE, true)
		tlab.name = "wall_engines"
		Kit.label_icon(tlab, "tower")
		col.add_child(tlab)
	if not res.is_empty():
		col.set_meta("totals", tot)
	return col


# ---------------------------------------------------------------- result ---

## The result screen of the battle in `snap` (taken at its start) with
## `outcome` applied: st is the state after it, events the texts of the
## events it produced (newest last).
static func result(s, snap: Dictionary, outcome: Dictionary, st: Dictionary, events: Array) -> Control:
	if snap.has("sea"):
		return SeaScreen.result(s, snap, outcome, st, events)
	var w := _dialog_w(s)
	var wide := w >= WIDE
	var v := Kit.vbox(8)
	v.name = "battle_result"
	var me := int(snap["me"])
	var winner := 1 if int(outcome.get("winner", 1)) != 0 else 0
	var draw := int(outcome.get("draw", 0)) != 0
	var word := "DRAW"
	var wcol := Kit.COL_GOLD
	var wicon := "draw"
	if not draw:
		if me < 0:
			word = "ATTACKERS WIN" if winner == 0 else "DEFENDERS WIN"
			wcol = Color.WHITE
			wicon = "victory"
		elif winner == me:
			word = "VICTORY"
			wcol = Kit.COL_GOOD
			wicon = "victory"
		else:
			word = "DEFEAT"
			wcol = Kit.COL_BAD
			wicon = "defeat"
	var banner := Kit.label(word, 40, wcol)
	banner.name = "result_banner"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_constant_override("outline_size", 6)
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	# The word between two copies of its icon (laurel, broken sword, scales).
	var bh := Kit.hbox(14)
	bh.name = "result_banner_row"
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	for k in 3:
		if k == 1:
			bh.add_child(banner)
			continue
		var ic := TextureRect.new()
		ic.name = "result_icon_%d" % (k / 2)
		ic.texture = UiIcons.tex(wicon, 38)
		ic.self_modulate = wcol
		ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bh.add_child(ic)
	v.add_child(bh)
	var mode := "Auto-resolved" if str(outcome.get("mode", "")) == "auto" else "Fought"
	if int(outcome.get("forfeit", 0)) != 0:
		mode = "Fought (you left the battle)"
	if int(outcome.get("live", 0)) != 0:
		mode = "Fought together"
	var ml := Kit.label("%s. %s" % [mode, str(snap["title"]).get_slice(":", 0)], Kit.FONT_SMALL, Kit.COL_DIM, true)
	ml.name = "result_mode"
	ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(ml)
	if str(snap.get("cause", "")) != "":
		# (2026-11-11) An auto-resolve's cause, read from the sim's events as it ran (game/campaign/auto_ticker.gd).
		var cl := Kit.label(str(snap["cause"]), Kit.FONT, Kit.COL_GOLD, true)
		cl.name = "result_cause"
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(cl)
	var ol := Kit.label(outcome_line(snap, outcome, st), Kit.FONT, Color.WHITE, true)
	ol.name = "result_outcome"
	ol.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(ol)
	if int(outcome.get("scale", 100)) < 100:
		v.add_child(Kit.label("(Big battle: auto-resolved at half unit size, results scaled up.)", Kit.FONT_SMALL, Kit.COL_DIM, true))
	var rl := rout_line(snap, st)
	if rl != "":
		var rlab := Kit.label(rl, Kit.FONT_SMALL, Kit.COL_BAD, true)
		rlab.name = "result_rout"
		rlab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(rlab)
	for fe in fallen_events(snap, st):
		v.add_child(FallenCard.make(fe))
	var vt := vet_line(snap, st)
	if vt != "":
		# Veterancy (2026-11-06): the stars this battle gave and took, the viewer's side's units.
		var vl := Kit.label(vt, Kit.FONT_SMALL, Kit.COL_BRASS, true)
		vl.name = "result_vet"
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(vl)
	var res := {}
	for e in outcome.get("units", []):
		res["%d:%d" % [int(e["army"]), int(e["unit"])]] = e
	for ce in outcome.get("chars", []):
		res["c:%d" % int(ce["id"])] = int(ce.get("alive", 1))
	var sides := _sides(snap, res, wide)
	v.add_child(sides)
	# Totals at the foot of each side; a side's kills are the other's dead.
	var tots: Array = []
	for sd in 2:
		tots.append(sides.get_child(sd).get_meta("totals", {"fielded": 0, "back": 0, "dead": 0, "fled": 0}))
	for sd in 2:
		var t: Dictionary = tots[sd]
		var lost := int(t["fielded"]) - int(t["back"])
		var txt := "Fielded %d, back %d, lost %d (%d dead, %d fled). Kills: %d." % [int(t["fielded"]), int(t["back"]), lost,
			int(t["dead"]), int(t["fled"]), int(tots[1 - sd]["dead"])]
		# Shown as a row of icon figures (men fielded / back, dead, fled,
		# kills); the sentence stays as the row's tooltip and in a hidden
		# label (totals_N) for the tests and the record.
		var row := Kit.flow(12)
		row.name = "totals_row_%d" % sd
		row.tooltip_text = txt
		row.add_child(Kit.icon_label("%d fielded, %d back" % [int(t["fielded"]), int(t["back"])], "men", Kit.FONT_SMALL, Kit.COL_GOLD))
		row.add_child(Kit.icon_label("%d dead" % int(t["dead"]), "killed", Kit.FONT_SMALL, Kit.COL_GOLD))
		row.add_child(Kit.icon_label("%d fled" % int(t["fled"]), "routed", Kit.FONT_SMALL, Kit.COL_GOLD))
		row.add_child(Kit.icon_label("%d kills" % int(tots[1 - sd]["dead"]), "battles", Kit.FONT_SMALL, Kit.COL_GOLD))
		(sides.get_child(sd) as Container).add_child(row)
		var pris: Array = outcome.get("prisoners", [0, 0])
		if pris.size() > sd and int(pris[sd]) > 0:
			var pl := Kit.icon_label("%d prisoners taken (%d gold ransom at the end of the turn)" % [int(pris[sd]),
				int(pris[sd]) * CData.PRISONER_RANSOM], "captured", Kit.FONT_SMALL, Kit.COL_GOLD, true)
			pl.name = "prisoners_%d" % sd
			(sides.get_child(sd) as Container).add_child(pl)
		var tl := Kit.label(txt, Kit.FONT_SMALL, Kit.COL_GOLD, true)
		tl.name = "totals_%d" % sd
		tl.visible = false
		(sides.get_child(sd) as Container).add_child(tl)
	var per_unit := false
	for e2 in outcome.get("units", []):
		if (e2 as Dictionary).has("kills"):
			per_unit = true
	var note := Kit.label((KILLS_NOTE_UNITS if per_unit else KILLS_NOTE) + " Of the men who fled, %d%% return to their units." % CData.ROUT_RETURN,
		Kit.FONT_SMALL, Kit.COL_DIM, true)
	note.name = "kills_note"
	v.add_child(note)
	if not events.is_empty():
		v.add_child(Kit.section("Reports"))
		for t2 in events:
			v.add_child(Kit.label(str(t2), Kit.FONT_SMALL, Color.WHITE, true))
	return v


## Veterancy (2026-11-06): the level changes of battle snap["bid"] (its "battle" event's "vet" rows in st) for the
## viewer's side's factions (every side's when the viewer fought in neither): "The 2nd Musketeers earned a star: now
## Seasoned." ("" none).
static func vet_line(snap: Dictionary, st: Dictionary) -> String:
	var rows: Array = []
	for e in st.get("events", []):
		if str(e.get("k", "")) == "battle" and int(e.get("battle", -1)) == int(snap.get("bid", -2)):
			rows = e.get("vet", [])
	var me := int(snap.get("me", -1))
	var out: Array[String] = []
	for v in rows:
		if me >= 0 and not (snap["facs"][me] as Array).has(int(v[0])):
			continue
		out.append(Traits.vet_change_text(v, CData.unit_name(str(v[2]), int(v[0]))))
	return " ".join(out)


## One line: what the battle decided (city taken / held, armies destroyed,
## withdrew, the siege continues or is broken, who holds the field).
static func outcome_line(snap: Dictionary, outcome: Dictionary, st: Dictionary) -> String:
	var r := int(snap["r"])
	var city := str(CData.REGIONS[r]["city"])
	var kind := str(snap["kind"])
	var winner := 1 if int(outcome.get("winner", 1)) != 0 else 0
	var draw := int(outcome.get("draw", 0)) != 0
	var loser := 1 - winner
	if kind in ["sally", "relief"] and draw:
		loser = 1  # a drawn sortie leaves the besiegers where they are
	var t := ""
	if int(outcome.get("forfeit", 0)) != 0:
		t = "You left the battle: your army withdrew (a defeat)."
	elif kind in ["sally", "relief"]:
		t = "The siege of %s continues." % city if loser == 1 else "The siege of %s is broken; the besiegers fall back." % city
	elif kind == "field":
		t = "%s hold the field; %s fall back." % [_names(snap["facs"][1 - loser]), _names(snap["facs"][loser])]
	elif loser == 1:
		var owner := CState.owner(st, r)
		if owner >= 0 and (snap["facs"][0] as Array).has(owner):
			t = "%s is taken by %s." % [city, CData.faction_name(owner)]
		else:
			t = "The defenders of %s are beaten, but no attacking army is left to take it." % city
	else:
		t = "%s is held; the attackers fall back." % city
	if draw and CState.grid_on(st) and int(st.get("version", 0)) >= 10:
		# (2026-11-09, the overland retreat) a draw moves nobody
		if kind in ["sally", "relief"]:
			t = "Neither side broke: the siege of %s continues and both sides stay where they fought." % city
		elif kind == "field":
			t = "Neither side broke: both armies stay where they fought."
		else:
			t = "Neither side broke: %s is held and the attackers stay where they fought." % city
	elif draw:
		t = "Neither side broke. " + t
	# Armies of either side that no longer exist.
	for sd in 2:
		var gone: Array[String] = []
		for g in snap["sides"][sd]:
			if int(g["army"]) < 0:
				continue
			if CState.army(st, int(g["army"])).is_empty():
				gone.append(str(g["name"]))
		if not gone.is_empty():
			t += " " + ("The %s is destroyed." % gone[0] if gone.size() == 1 else "%d armies are destroyed (%s)." % [gone.size(), ", ".join(gone)])
	return t


# ----------------------------------------------------------------- views ---

## A unit card: symbol (tier mark) in the faction colour, men, tier, short
## name, and a health bar of men against full strength. As a result card
## (back >= 0): survivors in colour, the lost part red, and "-lost".
class UnitCard extends Control:
	const W := 96.0
	const H := 60.0
	var ty := 0
	var men := 0
	var full := 1
	var back := -1
	var dead := 0
	var kills := -1  # enemies its men killed (a fought battle), -1 not known
	var kills_by: Array = []  # [[enemy type key, n], ...] most first
	var picked := false  # its kills are expanded under the cards
	signal tapped
	var ak := -1  # its special ammunition kind (UT.AMMO row), -1 none
	var vet := 0  # veterancy level at the battle's start: its stars on the marker's lower right (2026-11-06)
	var fielded := true
	var col := Color.WHITE
	var name_f := -1  # the card's faction, for its display name (CData.unit_name)

	func _init(p_ty: int, p_men: int, p_full: int, p_col: Color) -> void:
		ty = p_ty
		men = p_men
		full = maxi(p_full, 1)
		col = p_col
		custom_minimum_size = Vector2(W, H)
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed == false and e.button_index == MOUSE_BUTTON_LEFT and kills >= 0 and back >= 0:
			tapped.emit()
			accept_event()

	## A fought battle's card: the enemies its men killed, on a row of its
	## own above the name (the card grows by it).
	func set_kills(k: int) -> void:
		kills = k
		custom_minimum_size = Vector2(W, H + (12.0 if k >= 0 else 0.0))

	func describe() -> String:
		var t := "%s (tier %d): %d of %d men" % [CData.unit_name(UT.key_of(ty), name_f), UT.tier_of(ty), men, full]
		if not fielded:
			return t + ", not fielded (the side is full)"
		if back >= 0:
			t += "; %d back, %d lost (%d dead)" % [back, men - back, dead]
		if kills >= 0:
			t += "; %d kills" % kills
			var ef := Kit.effect_short(kills, dead)
			if ef != "":
				t += " (%s per 10 men lost)" % ef
			t += ". Tap for the kills by enemy type"
		if ak >= 0:
			t += "; carries %s" % UT.ammo_text(ak, "name").to_lower()
		if UT.stat(ty, "cmd_r") > 0:
			t += "; the army's general"
		if vet > 0:
			t += "; %s (%d star%s)" % [Traits.VET_NAMES[vet], vet, "" if vet == 1 else "s"]
		var trs := Traits.traits(ty)
		if not trs.is_empty():
			var names: Array[String] = []
			for x in trs:
				names.append(Traits.trait_text(x).get_slice(":", 0).to_lower())
			t += ". " + ", ".join(names)
		t += ". " + Traits.classes_text(ty, true) + " " + Traits.classes_text(ty, false)
		return t

	func _draw() -> void:
		var sz := size
		var font := ThemeDB.fallback_font
		draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, 0.07) if fielded else Color(1, 1, 1, 0.03))
		var r := 11.0
		var disc := col if fielded else Color(0.45, 0.45, 0.45)
		Icons.draw_marker(self, Icons.icon_of(ty), Vector2(r + 4, r + 4), r, disc)
		if vet > 0:
			var vsr := 3.2
			Kit.draw_vet_badge(self, Vector2(maxf(r + 4 + r * 0.4, (vsr * 1.9 * vet + vsr * 0.9) * 0.5 + 1.0), r * 2 + 6), vet, vsr,
				1.0 if fielded else 0.55)
		if UT.stat(ty, "cmd_r") > 0:
			# The general: his standard in gold in the top right corner.
			Kit.UiIcons.draw_icon(self, "general", Rect2(sz.x - 16, 3, 13, 13), Kit.COL_GOLD if fielded else Kit.COL_DIM)
		var x0 := r * 2 + 9
		var txt := Color.WHITE if fielded else Color(0.6, 0.6, 0.6)
		var big := str(back) if back >= 0 else str(men)
		draw_string(font, Vector2(x0, 17), big, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, txt)
		var bw := font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		if back >= 0:
			draw_string(font, Vector2(x0 + bw + 2, 17), "/%d" % men, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Kit.COL_DIM)
			if men - back > 0:
				var lt := "-%d" % (men - back)
				var lw := font.get_string_size(lt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				draw_string(font, Vector2(sz.x - lw - 3, 32), lt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.5, 0.42))
		else:
			var tier := UT.tier_of(ty)
			if tier > 1:
				var tt := "T%d" % tier
				var tw := font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				draw_string(font, Vector2(sz.x - tw - 3, 13), tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Kit.COL_GOLD)
		var gx := sz.x - 4.0
		for t in Traits.traits(ty):
			gx -= 12.0
			Kit.UiIcons.draw_icon(self, str(Traits.TRAIT_ICONS[t]), Rect2(gx, 17, 11, 11), Color(1, 0.9, 0.6) if fielded else Kit.COL_DIM)
		if ak >= 0:
			# Its special ammunition kind (fire, heavy, pots, blast).
			var kc := Traits.ammo_color(ak)
			Kit.UiIcons.draw_icon(self, Traits.ammo_icon(ak), Rect2(x0, 21, 11, 11), kc if fielded else Kit.COL_DIM)
			draw_string(font, Vector2(x0 + 13, 31), Traits.ammo_adj(ak), HORIZONTAL_ALIGNMENT_LEFT, sz.x - x0 - 16, 10,
				kc if fielded else Kit.COL_DIM)
		var nm := CData.unit_short(UT.key_of(ty), name_f)
		if not fielded:
			nm = "(reserve)"
		draw_string(font, Vector2(4, sz.y - 15), nm, HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, txt)
		if kills >= 0 and back >= 0:
			draw_string(font, Vector2(4, sz.y - 28), "kills %d" % kills, HORIZONTAL_ALIGNMENT_LEFT, sz.x - 8, 11, Kit.COL_GOLD)
			var ef := Kit.effect_short(kills, dead) if kills > 0 else ""
			if ef != "":
				# Effectiveness (kills per 10 men lost), right-aligned on the same row.
				var ew := font.get_string_size(ef, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				draw_string(font, Vector2(sz.x - ew - 3, sz.y - 28), ef, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Kit.COL_GOLD.darkened(0.25))
			if picked:
				draw_rect(Rect2(Vector2.ZERO, sz), Kit.COL_GOLD, false, 2.0)
		# Health bar: men (or survivors) against full strength.
		var bx := 4.0
		var by := sz.y - 10
		var bwid := sz.x - 8
		draw_rect(Rect2(bx, by, bwid, 7), Color(1, 1, 1, 0.12))
		var now := back if back >= 0 else men
		var f0 := clampf(float(now) / full, 0.0, 1.0)
		draw_rect(Rect2(bx, by, bwid * f0, 7), COL_HEALTH if fielded else Color(0.5, 0.5, 0.5))
		if back >= 0 and men > back:
			var f1 := clampf(float(men) / full, 0.0, 1.0)
			draw_rect(Rect2(bx + bwid * f0, by, bwid * (f1 - f0), 7), COL_LOST)
		draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, 0.12), false, 1.0)


## A field battle's ground at a glance: the region's ground colour, its
## relief and woods (view-only scatter), the attackers' band at the bottom
## and the defenders' at the top.
class FieldPreview extends Control:
	var r := 0
	var cols: Array = []

	func _init(p_r: int, p_cols: Array, p_size: Vector2) -> void:
		r = p_r
		cols = p_cols
		custom_minimum_size = p_size
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _draw() -> void:
		var rd: Dictionary = CData.REGIONS[r]
		var pal := GroundPalette.get_palette(int(rd["ground"]))
		var sz := size
		draw_rect(Rect2(Vector2.ZERO, sz), pal["base"])
		var rng := RandomNumberGenerator.new()
		rng.seed = 7919 * (r + 1)
		var kind := int(rd["terrain"])
		if kind != 0:
			for i in 4:
				var c := Vector2(rng.randf_range(0.15, 0.85) * sz.x, rng.randf_range(0.3, 0.7) * sz.y)
				var rad := rng.randf_range(0.12, 0.25) * sz.x
				for k in 3:
					draw_circle(c, rad * (1.0 - k * 0.3), Color(pal["high"], 0.35))
		var trees: Array = pal["trees"]
		for i in int(rd["forest"]) * 3:
			var p := Vector2(rng.randf() * sz.x, rng.randf_range(0.12, 0.88) * sz.y)
			draw_circle(p, rng.randf_range(2.0, 4.5), trees[i % trees.size()])
		var band := 14.0
		var font := ThemeDB.fallback_font
		draw_rect(Rect2(0, 0, sz.x, band), Color(cols[1], 0.85))
		draw_rect(Rect2(0, sz.y - band, sz.x, band), Color(cols[0], 0.85))
		draw_string(font, Vector2(6, band - 3), "Defenders", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		draw_string(font, Vector2(6, sz.y - 3), "Attackers", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		for k in 3:
			var x := sz.x * (0.3 + 0.2 * k)
			var y0 := sz.y - band - 4
			var y1 := sz.y * 0.55
			draw_line(Vector2(x, y0), Vector2(x, y1 + 8), Color(1.0, 0.85, 0.35, 0.9), 2.5)
			draw_colored_polygon(PackedVector2Array([Vector2(x, y1), Vector2(x - 6, y1 + 10), Vector2(x + 6, y1 + 10)]),
				Color(1.0, 0.85, 0.35, 0.9))
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.6), false, 1.0)
