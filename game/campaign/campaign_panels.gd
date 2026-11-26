extends RefCounted
## Panels and dialogs of the campaign screen (built on demand from the
## preview state; every action goes back through the screen's order list):
## region, army, realm (faction overview), diplomacy, pending battles, battle
## result, turn summary, objectives, end-turn warnings, menu.

const CData := preload("res://campaign/cdata.gd")
const Ferries := preload("res://game/campaign/ferries.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CTurn := preload("res://campaign/cturn.gd")
const CAI := preload("res://campaign/cai.gd")
const CDip := preload("res://campaign/cdip.gd")
const CChars := preload("res://campaign/cchars.gd")
const FogView := preload("res://game/campaign/fog_view.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const UT := preload("res://sim/unit_types.gd")
const Terrain := preload("res://sim/terrain.gd")
const FallenCard := preload("res://game/campaign/fallen_card.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const Tips := preload("res://game/campaign/tips.gd")
const FactionBrief := preload("res://game/campaign/faction_brief.gd")
const RegardNotice := preload("res://game/campaign/regard_notice.gd")
const Traits := preload("res://game/unit_traits.gd")
const UiIcons := preload("res://game/ui_icons.gd")
const Saves := preload("res://game/campaign/saves.gd")
const CityPreview := preload("res://game/campaign/city_preview.gd")
const MapGen := preload("res://sim/mapgen.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const DragReorder := preload("res://game/drag_reorder.gd")
const BattleScreen := preload("res://game/campaign/battle_screen.gd")
const PackView := preload("res://game/campaign/pack_view.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CSea := preload("res://campaign/csea.gd")
const CStorm := preload("res://campaign/cstorm.gd")
const CCaptain := preload("res://campaign/ccaptain.gd")
const CStory := preload("res://campaign/cstory.gd")
const CLanes := preload("res://campaign/clanes.gd")
const SeaRead := preload("res://game/campaign/sea_read.gd")

var s  # the campaign screen
## Open / closed state of the collapsible card groups this session (never in
## the campaign state): key -> bool.
var _fold: Dictionary = {}
## The diplomacy screen: factions whose block is open (a tap on the header); dip_open_all opens every block (tests).
var _dip_open: Dictionary = {}
var _dip_after: Callable = Callable()  # what Close does after the Diplomacy screen opened from the summary notice
var _notice: Dictionary = {}  # (2026-11-19) the turn summary's standing-lost notice: {"key", "res", "all"} (built once a turn)
static var dip_open_all := false
var _split_sel: Dictionary = {}  # army id -> Array of selected unit indices
## The exchange panel's pending trade: {a (this army), b (the other), out
## [indices of a's units going to b], back [indices of b's coming to a]}.
var _xc: Dictionary = {}


func _init(screen) -> void:
	s = screen


func _fc(f: int) -> Color:
	return CData.faction_color(f)


func _close_row(box: Container, title: String, col: Color) -> void:
	var h := Kit.hbox(6)
	var t := Kit.title(title, 18, col)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(t)
	var b := Kit.icon_button("Close", "close", func(): s.close_details(), 70)
	b.name = "side_close"
	h.add_child(b)
	box.add_child(h)


# --------------------------------------------------------------- region ---

func region_panel(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var rd: Dictionary = CData.REGIONS[r]
	var rs: Dictionary = ps["regions"][r]
	if not FogView.region_seen(r):
		_unseen_region(box, r)   # (fog: only what was known when it was last seen)
		return
	var o := int(rs["owner"])
	var mine := o == f
	_close_row(box, "%s (%s)" % [rd["city"], rd["name"]], _fc(o).lightened(0.4))
	var lvl := int(rs["level"])
	var info := "%s of %s. %s, %s ground." % [CData.LEVEL_NAMES[lvl], CData.faction_name(o),
		"Key city" if CData.KEY_CITIES.has(str(rd["key"])) else ("Capital" if CData.is_capital(r) else "Wealth %d" % int(rd["wealth"])),
		Terrain.KIND_NAMES[int(rd["terrain"])].to_lower()]
	box.add_child(Kit.label(info, Kit.FONT_SMALL, Kit.COL_DIM, true))
	if mine and CState.grid_on(ps):
		var nrec := CRules.recruits_per_turn(ps, r)
		var rl0 := Kit.label("%s: %d recruit%s a turn" % [CData.LEVEL_NAMES[lvl], nrec, "" if nrec == 1 else "s"], Kit.FONT_SMALL, Kit.COL_DIM, true)
		rl0.name = "recruits_line"
		box.add_child(rl0)
	if o != f and f >= 0:
		var rel := ""
		var col := Color.WHITE
		if o < 0:
			rel = "Independent: can always be attacked."
			col = Kit.COL_BAD
		else:
			match CState.dip(ps, f, o):
				CState.WAR:
					rel = "%s is at war with you." % CData.faction_name(o)
					col = Kit.COL_BAD
				CState.PEACE:
					rel = "%s is at peace with you: declare war in Diplomacy to attack." % CData.faction_name(o)
				CState.TRADE:
					rel = "%s is at peace and trading with you." % CData.faction_name(o)
				CState.ALLIED:
					rel = "%s is your ally." % CData.faction_name(o)
					col = Kit.COL_GOOD
		box.add_child(Kit.label(rel, Kit.FONT_SMALL, col, true))
	var rd_f := CRules.raider(ps, r)
	if rd_f >= 0:
		var rtxt := "Raided by %s: half income." % CData.faction_name(rd_f)
		if CState.grid_on(ps):
			rtxt = "Raided by %s: it takes %d%% of the income." % [CData.faction_name(rd_f), CData.RAID_PCT]
		var rl := Kit.label(rtxt, Kit.FONT, Kit.COL_BAD if o == f else Kit.COL_GOLD, true)
		rl.name = "raided_note"
		Kit.label_icon(rl, "raid")
		box.add_child(rl)
	if CFleet.on(ps):
		_blockade_note(box, r)
		_sea_notes(box, r)
	_lane_note(box, r)
	if not CState.siege_at(ps, r).is_empty():
		if CState.grid_on(ps):
			_siege_section6(box, r)
		else:
			_siege_section(box, r)
	elif f >= 0 and CState.at_war(ps, f, o) and CState.battle_at(ps, r).is_empty():
		if CState.moves_on(ps) and not CState.grid_on(ps) and not CRules._mine_here(ps, f, r).is_empty():
			_raid_section(box, r)
		_attack_section(box, r)
	var gp := CRules.growth_per_turn(ps, r)
	var grow := "Growth %d/%d to %s (+%d a turn)" % [int(rs["growth"]), int(CData.GROWTH_TO[lvl + 1]), CData.LEVEL_NAMES[lvl + 1].to_lower(), gp] if lvl < CData.CITY else "Full-grown city"
	if mine and lvl < CData.CITY:
		var more := int(CData.RECRUITS_PER_TURN[lvl + 1]) - int(CData.RECRUITS_PER_TURN[lvl])
		if more > 0:
			grow += ", +%d recruit%s a turn" % [more, "" if more == 1 else "s"]
	box.add_child(Kit.label("Income %d a turn.  %s." % [CRules.region_income(ps, r), grow], Kit.FONT_SMALL, Color.WHITE, true))
	var b := CState.battle_at(ps, r)
	if not b.is_empty():
		box.add_child(Kit.label("A battle is pending here.", Kit.FONT, Kit.COL_BAD))
	box.add_child(Kit.label(CBattle.city_caption(ps, r) + ".", Kit.FONT_SMALL, Kit.COL_DIM, true))
	if not CState.grid_on(ps):
		var vb := Kit.icon_button("View battle map", "view_map", show_city_map.bind(r))
		vb.name = "view_battle_map"
		box.add_child(vb)
	# Armies here.
	var here := CState.armies_in(ps, r)
	if CState.grid_on(ps):
		here = []
		for a in ps["armies"]:
			if CGrid.cheb(CState.cell(a), CGrid.site(r)) <= 1 and FogView.army_seen(s.st, a):
				here.append(a)
	if not here.is_empty():
		box.add_child(Kit.section("Armies" if not CState.grid_on(ps) else "Armies at %s" % rd["city"]))
		for a in here:
			var bt := Kit.button("%s army: %d units, %d men" % [CData.FACTIONS[int(a["f"])]["adj"], CState.unit_count(a), CState.men(a)],
				s.select_army.bind(int(a["id"])))
			bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
			bt.add_theme_color_override("font_color", _fc(int(a["f"])).lightened(0.5))
			Kit.set_icon(bt, "men", _fc(int(a["f"])).lightened(0.5))
			box.add_child(bt)
	# (Docking) the fleets lying in port here (ours, and the enemy's that we see).
	if CFleet.on(ps):
		var docked_here: Array = []
		for fl in CFleet.docked_in(ps, r):
			if FogView.fleet_seen(s.st, fl) and not (fl["ships"] as Array).is_empty():
				docked_here.append(fl)
		if not docked_here.is_empty():
			var dsec := Kit.section("In port", "ship")
			dsec.name = "in_port_section"
			box.add_child(dsec)
			for fl in docked_here:
				var nships := (fl["ships"] as Array).size()
				var dbt := Kit.button("In port: %s fleet, %d ship%s" % [CData.FACTIONS[int(fl["f"])]["adj"], nships, "" if nships == 1 else "s"],
					s.select_fleet.bind(int(fl["id"])))
				dbt.name = "in_port_%d" % int(fl["id"])
				dbt.alignment = HORIZONTAL_ALIGNMENT_LEFT
				dbt.add_theme_color_override("font_color", _fc(int(fl["f"])).lightened(0.5))
				Kit.set_icon(dbt, "ship", _fc(int(fl["f"])).lightened(0.5))
				box.add_child(dbt)
	var grid := CState.grid_on(ps)
	if mine:
		if grid:
			_city_chars(box, r)  # recruits, buildings and ships: the Recruit and Build popups (the bar)
		else:
			_recruit(box, r)
			_buildings(box, r)
		if grid:
			_trains(box, r)
		if CFleet.on(ps) and not grid:
			_shipyard(box, r)
	_gift_section(box, r)
	# Garrison: what the settlement provides (by level and walls).
	var gar := CRules.garrison(ps, r)
	var brk := ", walls breached (%d)" % CState.breach(ps, r) if CState.breach(ps, r) > 0 and CState.walls(ps, r) > 0 else ""
	var gs := Kit.section("Garrison (%d%% strength, walls %d%s)" % [int(rs["gar"]), CState.walls(ps, r), brk], "walls")
	gs.name = "garrison_section"
	box.add_child(gs)
	if grid:
		box.add_child(Kit.label("Provided by the %s and its walls; it defends the city and recovers %d%% a turn." % [
			CData.LEVEL_NAMES[lvl].to_lower(), CData.GARRISON_REGEN], Kit.FONT_SMALL, Kit.COL_DIM, true))
	if brk != "":
		var bl := Kit.label("%d stretch%s of wall still breached from the last battle: the next battle here opens with them down, and the walls count a level lower. Mending one a turn costs %d (not while besieged)." % [
			CState.breach(ps, r), "" if CState.breach(ps, r) == 1 else "es", CData.wall_repair()], Kit.FONT_SMALL, Kit.COL_BAD, true)
		bl.name = "breach_note"
		box.add_child(bl)
	if grid:
		return  # the garrison's unit cards are on the command bar
	for g in gar:
		var gty := UT.index_of(str(g["t"]))
		var row := Kit.UnitRow.new(gty, int(g["n"]), _fc(o))
		row.name_f = o
		row.full = int(g["full"])
		box.add_child(row)


## Fog of war: a region out of sight, as last known (its owner, the turn of that look, the ground).
func _unseen_region(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var rd: Dictionary = CData.REGIONS[r]
	var o := FogView.shown_owner(ps, r)
	var t := FogView.last_seen(ps, r)
	_close_row(box, "%s (%s)" % [rd["city"], rd["name"]], _fc(o).lightened(0.4) if o >= 0 else Kit.COL_DIM)
	var fog := Kit.label("Out of sight. " + ("Never seen." if t < 0 else "As of turn %d it belonged to %s." % [t, CData.faction_name(o) if o >= 0 else "nobody (independent)"]),
		Kit.FONT, Kit.COL_GOLD, true)
	fog.name = "fog_note"
	box.add_child(fog)
	box.add_child(Kit.label("%s, %s ground. Send an army or a fleet near it, or take a neighbouring region, to see it again." % [
		"Key city" if CData.KEY_CITIES.has(str(rd["key"])) else ("Capital" if CData.is_capital(r) else "Wealth %d" % int(rd["wealth"])),
		Terrain.KIND_NAMES[int(rd["terrain"])].to_lower()], Kit.FONT_SMALL, Kit.COL_DIM, true))


## (Sea lanes) What the lanes of port r pay its owner a turn (a raid or a blockade cuts it), in a note under the port.
func _lane_note(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	if not CState.grid_on(ps) or CData.SEA_LANES.is_empty() or not CData.is_port(r) or CState.owner(ps, r) < 0:
		return
	var rt := CLanes.raiders(ps)
	var paid := 0
	var base := 0
	var n := 0
	var raided := 0
	var idle: Array[String] = []   # (2026-11-09) the owners of the other ports of lanes idle for want of a trade agreement
	var at_war := 0
	for id in CLanes.count():
		var e := CLanes.ends(id)
		if int(e[0]) != r and int(e[1]) != r:
			continue
		var ls := CLanes.lane_state(ps, id, rt)
		var half := int(ls["v"]) / 2 if int(e[0]) == r else int(ls["v"]) - int(ls["v"]) / 2
		base += half
		paid += int(ls["pa"]) if int(e[0]) == r else int(ls["pb"])
		n += 1
		if int(ls["rid"]) >= 0:
			raided += 1
		if CLanes.idle(ps, id):
			var other := CData.faction_name(int(ls["ob"]) if int(e[0]) == r else int(ls["oa"]))
			if not idle.has(other):
				idle.append(other)
		elif CLanes.at_war(ps, id):
			at_war += 1
	var t := "Sea lanes: %d lane%s pay this port %d a turn" % [n, "" if n == 1 else "s", paid]
	if paid < base:
		var whys: Array[String] = []
		if not idle.is_empty():
			whys.append("no trade agreement with %s" % ", ".join(idle))
		if at_war > 0:
			whys.append("%d lane%s at war" % [at_war, "" if at_war == 1 else "s"])
		if raided > 0:
			whys.append("%d lane%s raided" % [raided, "" if raided == 1 else "s"])
		if whys.is_empty():
			whys.append("a blockade or siege stops them")
		t += " of %d (%s)" % [base, "; ".join(whys)]
	t += "."
	var ll := Kit.label(t, Kit.FONT_SMALL, Kit.COL_BAD if paid < base and CState.owner(ps, r) == s.f else Kit.COL_DIM, true)
	ll.name = "lane_note"
	box.add_child(ll)


## (N2) A port's sea trade, its blockade, a pirate haven, a recent sack.
func _sea_notes(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var o := CState.owner(ps, r)
	var bk := CSea.blockader(ps, r)
	if bk >= 0:
		var t := "Blockaded by %s: %d of its %d sea trade a turn is lost; %s %d." % [CData.faction_name(bk),
			CSea.blockade_loss(ps, r), CSea.sea_trade(ps, r), "you take" if bk == f else "the blockaders take", CSea.blockade_take(ps, r)]
		var bl := Kit.label(t, Kit.FONT, Kit.COL_BAD if o == f else (Kit.COL_GOOD if bk == f else Kit.COL_GOLD), true)
		bl.name = "blockade_note"
		Kit.label_icon(bl, "ship")
		box.add_child(bl)
	elif CFleet.harbour(r) >= 0 and o >= 0:
		var tl := Kit.label("A port: sea trade %d a turn (an enemy fleet within %d cells of its harbour, stronger than its own there, blockades it)." % [
			CSea.sea_trade(ps, r), CSea.k("BLOCKADE_CELLS", 3)], Kit.FONT_SMALL, Kit.COL_DIM, true)
		tl.name = "sea_trade_note"
		box.add_child(tl)
	var gh := CStory.haven_hint(ps, r)  # (a story campaign) is the haven shielded?
	if gh != "":
		var gl := Kit.label(gh, Kit.FONT_SMALL, Color(0.45, 0.8, 0.45) if gh.begins_with("Shielded") else Color(0.95, 0.6, 0.3), true)
		gl.name = "grudge_hint"
		box.add_child(gl)
	if CSea.haven(ps, r):
		var hp := CSea.haven_off(ps, o, r, "buccaneers")
		var ht := "Pirate haven: buccaneers and cutlass men %d%% cheaper, %d more recruit%s a turn; pirate ships refit here (+%d). It raises %d companies a turn and builds a Barracks and a Range to level %d." % [
			hp, CSea.extra_recruits(ps, r), "" if CSea.extra_recruits(ps, r) == 1 else "s", CSea.k("HAVEN_REPAIR", 10),
			CRules.recruits_per_turn(ps, r), CSea.k("HAVEN_BUILD_MAX", 2)]
		var hl := Kit.label(ht, Kit.FONT_SMALL, Kit.COL_GOLD, true)
		hl.name = "haven_note"
		Kit.label_icon(hl, "crown")
		box.add_child(hl)
	if CSea.sacked_lately(ps, r):
		var ago := int(ps["turn"]) - int(ps["regions"][r]["sacked"])
		var sl := Kit.label("Sacked by pirates %s: little is left to take." % ("this turn" if ago <= 0 else ("last turn" if ago == 1 else "%d turns ago" % ago)),
			Kit.FONT_SMALL, Kit.COL_BAD, true)
		sl.name = "sacked_note"
		box.add_child(sl)
	elif f >= 0 and CSea.pirate(f) and o != f and CState.at_war(ps, f, o) and CFleet.harbour(r) >= 0:
		var sg := CSea.sack_gold(ps, r)
		var how := "you would sack it" if CSea.sacks(ps, r, f) else "you would take and hold it"
		var pl := Kit.label("Storm it and %s (a sack: about %d gold, its buildings down a level; set in the Realm panel)." % [
			how, int(sg[0]) + int(sg[1])], Kit.FONT_SMALL, Kit.COL_GOLD, true)
		pl.name = "sack_note"
		box.add_child(pl)
		if CStory.on(ps) and CSea.sacks(ps, r, f):
			# (A story campaign) Mercy on what a sack costs.
			var tip := str(CStory._c(ps, "SACK_TIP", "")).replace("{nation}", CData.faction_name(o))
			if tip != "":
				var ml := Kit.label("Mercy: " + tip, Kit.FONT_SMALL, Color(0.95, 0.75, 0.5), true)
				ml.name = "sack_tip"
				box.add_child(ml)


# ------------------------------------------------- gifts between players ---

## A number-only field (digits; empty reads as 0).
func _num_field(placeholder: String, nm: String, w: float = 90.0) -> LineEdit:
	var le := Kit.text_field(placeholder, "", w)
	le.name = nm
	le.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	le.text_changed.connect(func(t: String):
		var d := ""
		for ch in t:
			if ch >= "0" and ch <= "9":
				d += ch
		d = d.substr(0, 7)
		if d != t:
			le.text = d
			le.caret_column = d.length())
	return le


func _num(le: LineEdit) -> int:
	return int(le.text) if le.text.is_valid_int() else 0


## The alive human team-mates faction f may trade gifts with (any of them in
## an N-player campaign; never the AI).
func _gift_partners(ps: Dictionary, f: int) -> Array:
	var out: Array = []
	for g in ps["humans"]:
		if CRules.gift_partner_check(ps, f, int(g)) == "":
			out.append(int(g))
	return out


func _gift_order_text(o: Dictionary) -> String:
	var price := int(o.get("price", 0))
	var city := str(CData.REGIONS[int(o["r"])]["city"])
	if str(o["t"]) == "buy_region":
		return "Planned: offer %d for %s" % [price, city]
	return "Planned: %s to %s%s" % [city, _fname(int(o["to"])), " for %d" % price if price > 0 else " as a gift"]


## A planned gift / offer row with Cancel (the order is taken out; Undo
## brings it back).
func _planned_gift_row(box: Container, o: Dictionary, nm: String, after: Callable) -> void:
	var h := Kit.hbox(6)
	h.add_child(Kit.label(_gift_order_text(o) if str(o["t"]) != "gift_money" else "Planned: %d to %s" % [int(o["amount"]), _fname(int(o["to"]))],
		Kit.FONT_SMALL, Kit.COL_GOOD, true))
	var key := str(o)
	var cb := Kit.icon_button("Cancel", "cancel", func():
		s.remove_orders(func(x): return str(x) == key)
		after.call(), 80, Kit.FONT_SMALL)
	cb.name = nm
	h.add_child(cb)
	box.add_child(h)


## Region panel: give this city to the allied player (free, or for a price:
## an offer they accept next turn); the planned gift with Cancel.
func _gift_section(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	if f < 0:
		return
	var planned: Array = []
	for o in s.orders:
		if str(o["t"]) == "gift_region" and int(o.get("r", -1)) == r:
			planned.append(o)
	var partners := _gift_partners(ps, f)
	var mine := CState.owner(ps, r) == f
	if planned.is_empty() and (not mine or partners.is_empty()):
		return
	box.add_child(Kit.section("Gift to a team-mate", "gift"))
	for o in planned:
		_planned_gift_row(box, o, "gift_cancel", func(): pass)
	if not mine or not planned.is_empty():
		return
	box.add_child(Kit.label("The city passes with its garrison and buildings when the turn is resolved; with a price it is an offer the team-mate accepts next turn, paying then.",
		Kit.FONT_SMALL, Kit.COL_DIM, true))
	for g in partners:
		var why := CRules.gift_region_check(ps, f, r, g, 0)
		var h := Kit.hbox(6)
		var pf := _num_field("price", "gift_price_%s" % CData.FACTIONS[g]["key"])
		h.add_child(pf)
		var b := Kit.icon_button("Gift to %s" % _fname(g), "gift", func():
			s.add_order({"t": "gift_region", "r": r, "to": g, "price": _num(pf)}), 0)
		b.name = "gift_to_%s" % CData.FACTIONS[g]["key"]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL  # the row spans the panel
		b.disabled = why != ""
		h.add_child(b)
		box.add_child(h)
		if why != "":
			box.add_child(Kit.label("Cannot give it now: %s." % why, Kit.FONT_SMALL, Kit.COL_BAD, true))


## How faction f planned to answer city offer id: 1 accept, 0 decline, -1 not.
func _offer_answer(id: int) -> int:
	for o in s.orders:
		if int(o.get("id", -1)) == id:
			if str(o["t"]) == "accept_offer":
				return 1
			if str(o["t"]) == "decline_offer":
				return 0
	return -1


## Diplomacy, under the allied player g: their offers to us (Accept /
## Decline), our planned gifts and offers (Cancel), Offer money, Offer to
## buy one of their cities.
func _ally_deals(outer: VBoxContainer, g: int) -> void:
	# Indented under the ally's row (past its colour swatch), so the deals
	# read as that faction's.
	var mc := MarginContainer.new()
	mc.name = "deals_" + str(CData.FACTIONS[g]["key"])
	mc.add_theme_constant_override("margin_left", 24)
	outer.add_child(mc)
	var box := Kit.vbox(6)
	mc.add_child(box)
	var ps: Dictionary = s.ps
	var f: int = s.f
	var gk := str(CData.FACTIONS[g]["key"])
	var redraw := func(): show_diplomacy(g)
	for p in s.st["proposals"]:
		if not p.has("kind") or int(p["to"]) != f or int(p["from"]) != g:
			continue
		var pid := int(p["id"])
		var city := str(CData.REGIONS[int(p["r"])]["city"])
		var txt := "%s offers you %s for %d." % [_fname(g), city, int(p["price"])] if str(p["kind"]) == "offer_city" \
			else "%s offers %d for your %s." % [_fname(g), int(p["price"]), city]
		var h := Kit.hbox(6)
		h.add_child(Kit.label(txt, Kit.FONT, Kit.COL_GOLD, true))
		var ans := _offer_answer(pid)
		if ans < 0:
			var ab := Kit.icon_button("Accept", "accept", func():
				s.add_order({"t": "accept_offer", "id": pid})
				show_diplomacy(g), 80)
			ab.name = "offer_accept_%d" % pid
			h.add_child(ab)
			var db := Kit.icon_button("Decline", "decline", func():
				s.add_order({"t": "decline_offer", "id": pid})
				show_diplomacy(g), 80)
			db.name = "offer_decline_%d" % pid
			h.add_child(db)
		else:
			h.add_child(Kit.label("accepted" if ans == 1 else "declined", Kit.FONT_SMALL, Kit.COL_DIM))
			var cb := Kit.icon_button("Cancel", "cancel", func():
				s.remove_orders(func(o): return int(o.get("id", -1)) == pid and str(o["t"]) in ["accept_offer", "decline_offer"])
				show_diplomacy(g), 80, Kit.FONT_SMALL)
			cb.name = "offer_undo_%d" % pid
			h.add_child(cb)
		box.add_child(h)
	for o in s.orders:
		var t := str(o["t"])
		if ((t == "gift_region" or t == "gift_money") and int(o.get("to", -1)) == g) \
				or (t == "buy_region" and CState.owner(s.st, int(o.get("r", -1))) == g):
			_planned_gift_row(box, o, "deal_cancel", redraw)
	# Offer money.
	var mh := Kit.hbox(6)
	var mf := _num_field("amount", "money_amount_" + gk)
	mh.add_child(mf)
	var mb := Kit.icon_button("Offer money", "coin", func():
		if s.add_order({"t": "gift_money", "to": g, "amount": _num(mf)}) == "":
			show_diplomacy(g), 0)
	mb.name = "offer_money_" + gk
	mh.add_child(mb)
	box.add_child(mh)
	# Offer to buy one of their cities (those that may change hands now:
	# no army of theirs in it, not besieged, not their last).
	var theirs: Array = []
	for r in CState.regions_of(ps, g):
		if CRules.city_deal_check(ps, g, f, r, 0) == "":
			theirs.append(r)
	if theirs.is_empty():
		box.add_child(Kit.label("None of %s's cities can change hands now (an army of theirs in it, a siege or a battle there, or their last city)." % _fname(g),
			Kit.FONT_SMALL, Kit.COL_DIM, true))
		return
	var bh := Kit.flow(6)
	var pick := OptionButton.new()
	pick.name = "buy_city_" + gk
	pick.custom_minimum_size = Vector2(150, Kit.BTN_H)
	for r in theirs:
		pick.add_item(str(CData.REGIONS[r]["city"]), r)
	bh.add_child(pick)
	var pf := _num_field("price", "buy_price_" + gk)
	bh.add_child(pf)
	var bb := Kit.icon_button("Offer to buy", "buy", func():
		if pick.selected < 0:
			return
		if s.add_order({"t": "buy_region", "r": pick.get_item_id(pick.selected), "price": _num(pf)}) == "":
			show_diplomacy(g), 0)
	bb.name = "offer_buy_" + gk
	bh.add_child(bb)
	box.add_child(bh)


func _gift_text(e: Dictionary, f: int) -> String:
	var city := str(CData.REGIONS[int(e["r"])]["city"]) if e.has("r") else ""
	var a := int(e["f"]) if e.has("f") else int(e.get("from", -1))
	var b := int(e["to"])
	if a != f and b != f:
		return ""
	var who := func(x: int) -> String: return "you" if x == f else _fname(x)
	match str(e["k"]):
		"gift_money":
			return "%s gave %s %d." % ["You" if a == f else _fname(a), who.call(b), int(e["amount"])]
		"gift_region":
			var price := int(e["price"])
			return "%s handed %s to %s%s." % ["You" if a == f else _fname(a), city, who.call(b), " for %d" % price if price > 0 else " as a gift"]
		"city_offer":
			var price2 := int(e["price"])
			if str(e["kind"]) == "offer_city":
				return "%s offered %s to %s for %d (answer in Diplomacy next turn)." % ["You" if a == f else _fname(a), city, who.call(b), price2]
			return "%s offered %d for %s (answer in Diplomacy next turn)." % ["You" if a == f else _fname(a), price2, city]
		"city_declined":
			return "%s declined the offer about %s." % ["You" if a == f else _fname(a), city]
		"city_refused":
			return "The deal about %s fell through: %s." % [city, str(e["why"])]
	return ""


# ---------------------------------------------------------------- sieges ---

func _fname(f: int) -> String:
	return CData.faction_name(f)


func _has_order(t: String, r: int) -> bool:
	for o in s.orders:
		if str(o["t"]) == t and int(o.get("r", -1)) == r:
			return true
	return false


## Armies the player planning now has ordered into region r (in the preview
## state, still where they stand).
func planned_into(r: int) -> Array:
	var out: Array = []
	if CState.grid_on(s.ps):
		for a in CState.armies_of(s.ps, s.f):
			var p6: Dictionary = s.plan6(int(a["id"]))
			if not p6.is_empty() and int(p6["cell"]) == CGrid.site(r):
				out.append(a)
		return out
	for m in s.moves:
		if int(m[1]) == r:
			var a := CState.army(s.ps, int(m[0]))
			if not a.is_empty():
				out.append(a)
	return out


## The odds of what the player plans against region r: a relief of our
## besieged city (field battle: the relief and the armies inside with the
## garrison against the besiegers), else storming it with the armies ordered
## in and those already besieging it (garrison and armies there defending).
## {od, me, names, cols, kind ("relief" | "assault"), n (armies)}.
func plan_odds(r: int) -> Dictionary:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var o := CState.owner(ps, r)
	var att := planned_into(r)
	var sg := CState.siege_at(ps, r)
	if not sg.is_empty() and CState.friendly(ps, f, o):
		var od := CBattle.with_shown(CBattle.odds(ps, att + CRules.besieged_armies(ps, r), CRules.besiegers(ps, r), r, false, 0))
		return {"od": od, "me": 0, "names": [_fname(f), _fname(int(sg["f"]))], "cols": [_fc(f), _fc(int(sg["f"]))],
			"kind": "relief", "n": att.size()}
	for a in CRules.besiegers(ps, r):
		if not att.has(a):
			att.append(a)
	var defs: Array = []
	if o >= 0:
		for a in CState.armies_in(ps, r):
			if CState.friendly(ps, int(a["f"]), o):
				defs.append(a)
	var od2 := CBattle.shown_odds(ps, CBattle.preview_battle(ps, att, defs, r)) if not att.is_empty() \
		else CBattle.with_shown(CBattle.odds(ps, att, defs, r, true))
	return {"od": od2, "me": 0, "names": [_fname(f), _fname(o)], "cols": [_fc(f), _fc(o)], "kind": "assault", "n": att.size()}


## Region panel of a besieged settlement: who, how long, supplies; for a
## besieger the assault odds with Assault / Maintain, for the defender the
## sally odds with Sally.
func _siege_section(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var sg := CState.siege_at(ps, r)
	var o := CState.owner(ps, r)
	var p := Kit.panel(Color(0.35, 0.18, 0.08, 0.5), 8)
	p.name = "siege_panel"
	var v := Kit.vbox(6)
	p.add_child(v)
	box.add_child(p)
	var turn_n := int(ps["turn"]) - int(sg["turn"])
	var sup := int(sg["supply"])
	var sup_t := ("supplies %d turn%s left" % [sup, "" if sup == 1 else "s"]) if sup > 0 \
		else "out of supplies: the garrison loses %d%% a turn" % CData.SIEGE_STARVE_PCT
	var bs := CRules.besiegers(ps, r)
	var men := 0
	for a in bs:
		men += CState.men(a)
	v.add_child(Kit.label("Besieged by %s, turn %d of the siege, %s." % [_fname(int(sg["f"])), turn_n, sup_t],
		Kit.FONT, Kit.COL_GOLD, true))
	var eq_t := CBattle.equipment_text(ps, r)
	if eq_t != "":
		var eql := Kit.label(eq_t, Kit.FONT_SMALL, Color.WHITE, true)
		eql.name = "siege_equipment"
		Kit.label_icon(eql, "ladder")
		v.add_child(eql)
	var note := Kit.label("%d besieging arm%s, %d men. No income, recruits or building while besieged; with no garrison and no army inside it surrenders." % [
		bs.size(), "y" if bs.size() == 1 else "ies", men], Kit.FONT_SMALL, Kit.COL_DIM, true)
	if f < 0:
		v.add_child(note)
		return
	var mine := false
	for a in bs:
		if int(a["f"]) == f:
			mine = true
	if mine:
		var po := plan_odds(r)
		v.add_child(Kit.odds_view(po["od"], 0, po["names"], po["cols"], "If you storm it this turn, if nothing changes (all besiegers%s):" % (
			" and the armies marching in" if planned_into(r).size() > 0 else "")))
		var ordered := _has_order("assault", r)
		v.add_child(Kit.label("Orders: storm the walls at the end of the turn." if ordered else "Orders: keep up the siege.",
			Kit.FONT, Kit.COL_BAD if ordered else Color.WHITE, true))
		var h := Kit.flow(8)
		var ab := Kit.icon_button("Assault", "assault", func(): s.add_order({"t": "assault", "r": r}), 110)
		ab.name = "siege_assault"
		ab.disabled = ordered or CRules.can_assault(ps, f, r) != ""
		h.add_child(ab)
		var mb := Kit.icon_button("Maintain", "siege", func(): s.remove_orders(func(x): return str(x["t"]) == "assault" and int(x.get("r", -1)) == r), 110)
		mb.name = "siege_maintain"
		mb.disabled = not ordered
		h.add_child(mb)
		v.add_child(h)
		v.add_child(note)
	elif CState.friendly(ps, f, o):
		var inside := CRules.besieged_armies(ps, r)
		var od := CBattle.with_shown(CBattle.odds(ps, inside, bs, r, false, 0))
		v.add_child(Kit.odds_view(od, 0, [_fname(f), _fname(int(sg["f"]))], [_fc(f), _fc(int(sg["f"]))],
			"If the garrison and the armies inside sally (a field battle outside the walls):" if not inside.is_empty()
			else "If the garrison sallies (a field battle outside the walls):"))
		var ordered2 := _has_order("sally", r)
		var h2 := Kit.hbox(8)
		var sb := Kit.icon_button("Cancel sally" if ordered2 else "Sally", "cancel" if ordered2 else "sally", func():
			if ordered2:
				s.remove_orders(func(x): return str(x["t"]) == "sally" and int(x.get("r", -1)) == r)
			else:
				s.add_order({"t": "sally", "r": r}), 130)
		sb.name = "siege_sally"
		sb.disabled = not ordered2 and CRules.can_sally(ps, f, r) != ""
		h2.add_child(sb)
		h2.add_child(Kit.label("Orders: sally at the end of the turn." if ordered2 else "Win to lift the siege; lose and the siege goes on.",
			Kit.FONT_SMALL, Kit.COL_BAD if ordered2 else Kit.COL_DIM, true))
		v.add_child(h2)
		if planned_into(r).size() > 0:
			var po2 := plan_odds(r)
			v.add_child(Kit.odds_view(po2["od"], 0, po2["names"], po2["cols"], "Your relief (with the garrison and the armies inside riding out):"))
		else:
			v.add_child(Kit.label("An army of yours marching in relieves it: a field battle, the garrison and the armies inside fight on its side.",
				Kit.FONT_SMALL, Kit.COL_DIM, true))
		v.add_child(note)
	else:
		v.add_child(note)


## Version 5: the odds of army `army` (with the armies marching with it to
## r) against the enemy armies in the field in region r, which stop it
## there: {od, by (their faction)}; {} if none stand there.
func field_odds(army: int, r: int) -> Dictionary:
	var ps: Dictionary = s.ps
	var a := CState.army(ps, army)
	if a.is_empty() or not CState.moves_on(ps):
		return {}
	var foes := CRules.hostile_field(ps, r, int(a["f"]))
	if foes.is_empty():
		return {}
	var ours := planned_into(r)
	if not ours.has(a):
		ours.append(a)
	return {"od": CBattle.with_shown(CBattle.odds(ps, ours, foes, r, false, -1)), "by": int(foes[0]["f"])}


## Region panel of an enemy region where our armies stand without a siege
## (version 5, raiding): lay siege or storm the settlement from here.
func _raid_section(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var o := CState.owner(ps, r)
	var mine := CRules._mine_here(ps, f, r)
	var p := Kit.panel(Color(0.3, 0.2, 0.08, 0.5), 8)
	p.name = "raid_panel"
	var v := Kit.vbox(6)
	p.add_child(v)
	box.add_child(p)
	var sieging := _has_order("siege", r)
	var storming := _has_order("assault", r)
	var what := "Your arm%s here raid%s %s: half its income is lost to %s. %s is not attacked unless you order it." % [
		"y" if mine.size() == 1 else "ies", "s" if mine.size() == 1 else "", CData.REGIONS[r]["name"], CData.faction_name(o), CData.REGIONS[r]["city"]]
	if sieging:
		what = "Orders: lay siege to %s at the end of the turn." % CData.REGIONS[r]["city"]
	elif storming:
		what = "Orders: storm %s at the end of the turn." % CData.REGIONS[r]["city"]
	v.add_child(Kit.label(what, Kit.FONT, Kit.COL_GOLD, true))
	var foes := CRules.hostile_field(ps, r, f)
	if not foes.is_empty():
		var fo := CBattle.with_shown(CBattle.odds(ps, mine, foes, r, false, -1))
		v.add_child(Kit.odds_view(fo, 0, [_fname(f), _fname(int(foes[0]["f"]))], [_fc(f), _fc(int(foes[0]["f"]))],
			"Their army stands in the field here: a siege or an assault starts with a field battle:"))
	var h := Kit.hbox(8)
	var sb := Kit.icon_button("Cancel siege" if sieging else "Lay siege", "cancel" if sieging else "siege", func():
		if sieging:
			s.remove_orders(func(x): return str(x["t"]) == "siege" and int(x.get("r", -1)) == r)
		else:
			s.remove_orders(func(x): return str(x["t"]) == "assault" and int(x.get("r", -1)) == r)
			s.add_order({"t": "siege", "r": r}), 130)
	sb.name = "raid_siege"
	sb.disabled = not sieging and CRules.can_siege(ps, f, r) != ""
	h.add_child(sb)
	var ab := Kit.icon_button("Cancel assault" if storming else "Assault", "cancel" if storming else "assault", func():
		if storming:
			s.remove_orders(func(x): return str(x["t"]) == "assault" and int(x.get("r", -1)) == r)
		else:
			s.remove_orders(func(x): return str(x["t"]) == "siege" and int(x.get("r", -1)) == r)
			s.add_order({"t": "assault", "r": r}), 130)
	ab.name = "raid_assault"
	ab.disabled = not storming and CRules.can_assault(ps, f, r) != ""
	h.add_child(ab)
	v.add_child(h)
	var od := CBattle.shown_odds(ps, CBattle.preview_battle(ps, mine, _defs_of(ps, r), r)) if not mine.is_empty() \
		else CBattle.with_shown(CBattle.odds(ps, mine, _defs_of(ps, r), r, true))
	v.add_child(Kit.odds_view(od, 0, [_fname(f), _fname(o)], [_fc(f), _fc(o)], "If you storm it now, if nothing changes (garrison, walls and the armies inside):"))


static func _defs_of(ps: Dictionary, r: int) -> Array:
	var o := CState.owner(ps, r)
	var out: Array = []
	if o < 0:
		return out
	for a in CState.armies_in(ps, r):
		if CState.friendly(ps, int(a["f"]), o):
			out.append(a)
	return out


## Region panel of an enemy settlement: the odds of the armies ordered into
## it this turn.
func _attack_section(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var into := planned_into(r)
	if into.is_empty():
		return
	var po := plan_odds(r)
	var assault := 0
	for m in s.moves:
		if int(m[1]) == r and int(m[2]) == CData.MODE_ASSAULT:
			assault += 1
	if CState.grid_on(ps):
		assault = 0
		for a in into:
			if int(s.move_mode(int(a["id"]))) == CData.MODE_ASSAULT:
				assault += 1
	var verb := "storm it at once" if assault > 0 or not CState.sieges_on(ps) else "lay siege (no battle this turn)"
	if CState.grid_on(ps):
		verb = "storm it on arrival" if assault > 0 else "lay siege on arrival"
	elif CState.moves_on(ps):
		var marching := 0
		for m in s.moves:
			if int(m[1]) == r and int(m[2]) == CData.MODE_MARCH:
				marching += 1
		verb = "storm it on arrival" if assault > 0 else ("march in and raid it" if marching == into.size() else "lay siege on arrival")
	var what := "Planned: %d arm%s %s." % [into.size(), "y" if into.size() == 1 else "ies", verb]
	var p := Kit.panel(Color(0.3, 0.1, 0.08, 0.45), 8)
	p.name = "attack_panel"
	var v := Kit.vbox(6)
	p.add_child(v)
	v.add_child(Kit.label(what, Kit.FONT, Kit.COL_GOLD, true))
	v.add_child(Kit.odds_view(po["od"], 0, po["names"], po["cols"], "Odds of storming it, if nothing changes (garrison and walls included):"))
	if CState.sieges_on(ps) and assault == 0:
		v.add_child(Kit.label("A siege starves it: supplies %d turns, then the garrison weakens each turn." % CState.siege_supply(ps, r),
			Kit.FONT_SMALL, Kit.COL_DIM, true))
	box.add_child(p)


## The settlement's battle map as it stands now (CityPreview), with what
## shapes it: level, walls, gates, the main gate facing the approach.
func show_city_map(r: int) -> void:
	var ps: Dictionary = s.ps
	var rd: Dictionary = CData.REGIONS[r]
	var rs: Dictionary = ps["regions"][r]
	var lvl := int(rs["level"])
	var w := CState.walls(ps, r)
	var vp: Vector2 = s._vp()
	# Short landscape screens (phones): picture left, text right.
	var side := vp.y < 600.0
	var pw := minf(560.0, vp.x - 72.0)
	if side:
		pw = minf(vp.x * 0.42, 420.0)
	var prev := CityPreview.for_region(ps, r, pw)
	var maxh := clampf(vp.y * (0.62 if side else 0.5), 190.0, 400.0)
	if prev.custom_minimum_size.y > maxh:
		prev.custom_minimum_size = prev.custom_minimum_size * (maxh / prev.custom_minimum_size.y)
	var box: BoxContainer = Kit.vbox(8)
	if side:
		box = Kit.hbox(12)
	var cc := CenterContainer.new()
	cc.add_child(prev)
	box.add_child(cc)
	var txt := Kit.vbox(8)
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.custom_minimum_size = Vector2(280 if side else 0, 0)
	box.add_child(txt)
	var lay: Dictionary = prev.data["lay"]
	var ng := 0
	var cit := false
	for gd in lay["gates"]:
		if int((gd as Dictionary).get("cit", 0)) == 0:
			ng += 1
		else:
			cit = true
	txt.add_child(Kit.label(CBattle.city_caption(ps, r) + ".", Kit.FONT, Kit.COL_GOOD, true))
	var what := "%s, %s ground, %s%s." % [CData.LEVEL_NAMES[lvl], MapGen.PALETTE_NAMES[int(rd["ground"])].to_lower(),
		("walls level %d with %d gates and towers" % [w, ng]) if w > 0 else "no walls: an open town entered by its streets",
		" and a walled citadel (its plaza is the one to hold)" if cit else ""]
	txt.add_child(Kit.label(what, Kit.FONT, Color.WHITE, true))
	var how := "Attackers form up at the bottom (yellow arrow)" + (", before the main gate (red); its garrison's archers stand on the walls nearest the gates, a foot unit holds each gate and the rest the plaza. Break a gate with artillery or by hacking at it with infantry, then hold the plaza for a minute to take the city." if w > 0 else "; the defenders hold the street mouths and the plaza. Hold the plaza for a minute to take the town.")
	txt.add_child(Kit.label(how, Kit.FONT_SMALL, Kit.COL_DIM, true))
	txt.add_child(Kit.label("The map is fixed for this settlement: it changes only as it grows, builds or raises its walls.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	if side:
		pw += 300.0
	s.show_dialog("Battle map: %s" % rd["city"], box, [["Close", Callable()]], pw + 48.0)


func _buildings(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var rs: Dictionary = ps["regions"][r]
	box.add_child(Kit.section("Buildings (%d of %d slots)" % [(rs["slots"] as Array).size(), CState.slot_count(r, int(rs["level"]))], "build"))
	var bld: Array = rs["build"]
	var planned := -1
	for o in s.orders:
		if str(o["t"]) == "build" and int(o["r"]) == r:
			planned = int(o["chain"])
	for c in CData.CHAINS.size():
		var ch: Dictionary = CData.CHAINS[c]
		var cur := CState.building(ps, r, c)
		if c == CData.SHIPYARD and cur == 0 and CFleet.dock(r) < 0:
			continue  # (not a port)
		var h := Kit.hbox(6)
		var cname := CData.chain_name(c, f)
		var name := "%s %d" % [cname, cur] if cur > 0 else cname
		var l := Kit.icon_label(name, CData.chain_icon(c, f), Kit.FONT, Color.WHITE if cur > 0 else Kit.COL_DIM)
		l.custom_minimum_size.x = 104 + UiIcons.px_for(Kit.FONT) + Kit.ICON_GAP
		l.tooltip_text = CData.chain_desc(c, f)
		h.add_child(l)
		if not bld.is_empty() and int(bld[0]) == c:
			var t := Kit.label("-> %d: %d turn%s left" % [int(bld[1]), int(bld[2]), "" if int(bld[2]) == 1 else "s"], Kit.FONT_SMALL, Kit.COL_GOOD, true)
			h.add_child(t)
			if planned == c:
				var cb := Kit.icon_button("Cancel", "cancel", func(): s.remove_orders(func(o): return str(o["t"]) == "build" and int(o["r"]) == r), 70)
				h.add_child(cb)
		else:
			var info := CRules.build_info(ps, f, r, c)
			if info.has("why"):
				if cur == 0 and str(info["why"]) == "no free slot":
					continue
				var why := str(info["why"])
				if (why == "fully built" or why == "nothing of yours needs it") and cur == 0:
					continue
				if why == "nothing of yours needs it":
					why = "fully built"  # (the highest level this faction has a use for)
				h.add_child(Kit.label(why, Kit.FONT_SMALL, Kit.COL_DIM, true))
			else:
				var t := Kit.label("%d (%d turn%s)" % [int(info["cost"]), int(info["turns"]), "" if int(info["turns"]) == 1 else "s"], Kit.FONT_SMALL, Kit.COL_GOLD, true)
				h.add_child(t)
				var bb := Kit.icon_button("Build %d" % int(info["level"]) if cur == 0 else "Upgrade", "build" if cur == 0 else "upgrade", func(): s.add_order({"t": "build", "r": r, "chain": c}), 84)
				bb.name = "build_%s" % ch["key"]
				bb.tooltip_text = _chain_tip(c, f, int(info["level"]), info)
				h.add_child(bb)
		box.add_child(h)


## Recruit slots: one chit per recruit this settlement raises a turn, filled
## (the faction colour) for a queued recruit, an outline for a free slot, the
## slot's number inside. title: the section's text; the header's tip says what
## sets the number. Returns the header (a flow, so a phone wraps it).
func _slot_header(r: int, title: String, icon: String = "recruit") -> HFlowContainer:
	var ps: Dictionary = s.ps
	var rs: Dictionary = ps["regions"][r]
	var cap := CRules.recruits_per_turn(ps, r)
	var used := (rs["queue"] as Array).size()
	var fl := Kit.flow(6)
	fl.name = "recruit_slots"
	var head := Kit.section(title, icon)
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tip_txt := "A village raises 1 a turn, a town 2, a city 3; %sone general a turn. Recruits arrive at the end of the turn." % (
		"a pirate haven more with infamy; " if CData.pack == "west" else "")
	var ttl := "%s: %d recruit%s a turn" % [CData.LEVEL_NAMES[int(rs["level"])], cap, "" if cap == 1 else "s"]
	Kit.tip(head, ttl, tip_txt)
	fl.add_child(head)
	var fc := _fc(s.f)
	for k in cap:
		var chit := PanelContainer.new()
		chit.name = "slot_chit_%d" % k
		chit.custom_minimum_size = Vector2(26, 26)
		chit.mouse_filter = Control.MOUSE_FILTER_STOP
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 0
		sb.content_margin_right = 0
		sb.content_margin_top = 0
		sb.content_margin_bottom = 0
		var filled := k < used
		if filled:
			sb.bg_color = fc.darkened(0.15)
			sb.border_color = fc.lightened(0.45)
		else:
			sb.bg_color = Color(1, 1, 1, 0.04)
			sb.border_color = Color(1, 1, 1, 0.45)
		sb.set_border_width_all(2)
		chit.add_theme_stylebox_override("panel", sb)
		var nl := Kit.label(str(k + 1), Kit.FONT_SMALL, Color.WHITE if filled else Kit.COL_DIM)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chit.add_child(nl)
		Kit.tip(chit, "Slot %d of %d" % [k + 1, cap], ("Taken by a queued recruit. " if filled else "Free. ") + tip_txt)
		fl.add_child(chit)
	return fl


## The queued recruits of region r listed by name, each with an x that takes
## it back (the rules' cancel is removing the order). skip_new: leave out the
## new-army recruits (the "Raising a new army" line lists those).
func _queue_list(box: VBoxContainer, r: int, skip_new: bool = false) -> void:
	var k := 0
	for o in s.orders:
		if str(o["t"]) != "recruit" or int(o.get("r", -1)) != r:
			continue
		if skip_new and int(o.get("new", 0)) != 0:
			continue
		var qo: Dictionary = o
		var h := Kit.hbox(4)
		var l := Kit.label("%s%s" % [CData.unit_name(str(o["unit"]), s.f), " (new army)" if int(o.get("new", 0)) != 0 else (" (into an army)" if o.has("army") else "")],
			Kit.FONT, Color.WHITE, true)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		var xb := Kit.icon_button("", "close", func(): s.remove_orders(func(x): return is_same(x, qo)), 44)
		xb.name = "queue_cancel_%d" % k
		Kit.tip(xb, "Take back", "Remove this recruit from the turn; its slot is free again.")
		h.add_child(xb)
		box.add_child(h)
		k += 1


func _recruit(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var rs: Dictionary = ps["regions"][r]
	var q: Array = rs["queue"]
	box.add_child(_slot_header(r, "Recruit"))
	for k in q.size():
		var ty := UT.index_of(str(q[k]))
		var row := Kit.UnitRow.new(ty, -1, _fc(f), "planned")
		row.name_f = f
		row.sub_text = "arrives next turn"
		var h := Kit.hbox(4)
		h.add_child(row)
		var key := str(q[k])
		h.add_child(Kit.icon_button("", "close", func(): _cancel_recruit(r, key), 44))
		box.add_child(h)
	var make_rec := func(o: Dictionary) -> Control:
		var ty := UT.index_of(str(o["t"]))
		var why := CData.local_text(str(o["why"]), f)
		var row := Kit.UnitRow.new(ty, -1, _fc(f), str(o["price"]))
		row.faction = f
		row.sub_text = "Tier %d  -  upkeep %d" % [int(o["tier"]), CState.upkeep_of(ty)] if o["ok"] else why
		row.sub_bad = not o["ok"]
		if o["ok"] and str(o.get("ak", "")) != "":
			row.sub_text += "  -  + " + UT.ammo_text(UT.ammo_index(str(o["ak"])), "name").to_lower()
			row.ak = UT.ammo_index(str(o["ak"]))
		var key := str(o["t"])
		row.name = "recruit_row_" + key
		if o["lower"]:
			row.modulate = Color(1, 1, 1, 0.82)
		var open_page := func(): s.open_unit_page(ty,
			(func(): s.add_order({"t": "recruit", "r": r, "unit": key})) if o["ok"] else Callable(),
			"Recruit (%d)" % int(o["price"]), f)
		row.pressed.connect(open_page)
		row.long_pressed.connect(open_page)
		var h := Kit.hbox(4)
		h.add_child(row)
		var add := Kit.icon_button("", "plus", func(): s.add_order({"t": "recruit", "r": r, "unit": key}), 44)
		add.name = "recruit_" + key
		add.disabled = not o["ok"]
		h.add_child(add)
		return h
	_grouped(box, best_options(ps, f, r), make_rec, "rec")


## The recruit options as collapsible class groups (Foot, Spears, Missile,
## Horse, Beasts, Engines, Support), every unlocked row listed flat under the
## role its unit plays, a line's best tier first; a lower tier gets an upgrade
## arrow whose tip names the better row. make(o) builds one option's row (an
## HBox whose first child is the UnitRow). Open / closed state lives in _fold
## for the session.
func _grouped(box: VBoxContainer, opts_all: Array, make: Callable, tag: String) -> void:
	# Only what the buildings here allow now (a row held back by money or the
	# turn's slots stays, disabled); the locked rows ("needs Range 1") sit
	# behind one folded line at the end.
	var opts: Array = []
	var locked: Array = []
	var seen_line := {}
	for o0 in opts_all:
		if _is_locked(str(o0["why"])):
			var lo: Dictionary = o0.duplicate()
			lo["lower"] = false
			locked.append(lo)
			continue
		var e0: Dictionary = o0.duplicate()
		e0["lower"] = seen_line.has(str(o0["line"]))
		seen_line[str(o0["line"])] = 1
		opts.append(e0)
	_grouped_open(box, opts, make, tag)
	_locked_fold(box, locked.size(), tag, func(body: VBoxContainer):
		for lo2 in locked:
			body.add_child(make.call(lo2)))


## A refusal that is about what the settlement lacks (building, roster), not
## about money or this turn's slots.
static func _is_locked(why: String) -> bool:
	return why.begins_with("needs") or why == "not in your roster"


## "Not available here (n)": a folded line that expands to the locked rows
## (fill: called with the body box when it is built).
func _locked_fold(box: VBoxContainer, n: int, tag: String, fill: Callable) -> void:
	if n <= 0:
		return
	var fkey := "%s_locked" % tag
	var open: bool = bool(_fold.get(fkey, false))
	var head := Kit.button("Not available here (%d)%s" % [n, "" if open else "  +"], Callable(), 0, Kit.FONT_SMALL)
	head.name = "locked_%s" % tag
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.custom_minimum_size.y = 44
	var body := Kit.vbox(4)
	body.name = "locked_body_%s" % tag
	body.visible = open
	fill.call(body)
	head.pressed.connect(func():
		body.visible = not body.visible
		_fold[fkey] = body.visible
		head.text = "Not available here (%d)%s" % [n, "" if body.visible else "  +"])
	box.add_child(head)
	box.add_child(body)


func _grouped_open(box: VBoxContainer, opts: Array, make: Callable, tag: String) -> void:
	var groups: Array = []
	for g in Traits.GROUP_LABEL.size():
		groups.append([])
	var best_of := {}   # line -> the row above (the next better tier)
	for o in opts:
		var line := str(o["line"])
		var e: Dictionary = o
		if best_of.has(line):
			e = o.duplicate()
			e["up"] = str(best_of[line])
		best_of[line] = str(o["t"])
		(groups[Traits.group_of(UT.index_of(str(o["t"])))] as Array).append(e)
	for g in groups.size():
		var grows: Array = groups[g]
		if grows.is_empty():
			continue
		var n := grows.size()
		var gkey := "%s_g%d" % [tag, g]
		var open: bool = bool(_fold.get(gkey, true))
		var head := Kit.icon_button("%s (%d)" % [Traits.GROUP_LABEL[g], n], Traits.GROUP_ICONS[g], Callable(), 0)
		head.name = "group_%s_%d" % [tag, g]
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.custom_minimum_size.y = 44
		var body := Kit.vbox(4)
		body.visible = open
		head.pressed.connect(func():
			_fold[gkey] = not body.visible
			body.visible = not body.visible
			head.text = ("%s (%d)" % [Traits.GROUP_LABEL[g], n]) + ("" if body.visible else "  +"))
		if not open:
			head.text += "  +"
		box.add_child(head)
		box.add_child(body)
		for o in grows:
			var h: Control = make.call(o)
			if o.has("up") and h.get_child_count() > 0 and h.get_child(0) is Kit.UnitRow:
				var up := str(o["up"])
				var nd := CRules.needs(up)
				(h.get_child(0) as Kit.UnitRow).upgrade_tip = "Upgrades to %s at %s %d" % [CData.unit_name(up, s.f), CData.chain_name(int(nd[0]), s.f), int(nd[1])]
			body.add_child(h)


## The recruit list's rows: every tier the buildings unlock, per line, best
## tier first (a "lower" key marks the tiers under the best one, shown a
## little dimmer); locked higher tiers are left to the unit book.
static func best_options(ps: Dictionary, f: int, r: int) -> Array:
	var out: Array = []
	var shown := {}
	for o in CRules.recruit_options(ps, f, r):
		var line := str(o["line"])
		if str(o["why"]).begins_with("needs") and int(o["tier"]) > 1:
			continue
		var e: Dictionary = o.duplicate()
		e["lower"] = shown.has(line)
		shown[line] = 1
		out.append(e)
	return out


## Version 6 region panel: this turn's recruit slots, the planned new army
## (with X) and "Raise new army" (the picker).
func _raise_section(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	box.add_child(_slot_header(r, "Recruits"))
	_queue_list(box, r, true)
	var raising := _raise_orders(r)
	if not raising.is_empty():
		var names: Array[String] = []
		for o in raising:
			names.append(CData.unit_name(str(o["unit"]), f))
		var h := Kit.hbox(6)
		var l := Kit.label("Raising a new army: %d unit%s (%s), inside the walls at the end of the turn." % [raising.size(),
			"" if raising.size() == 1 else "s", ", ".join(names)], Kit.FONT, Kit.COL_GOOD, true)
		l.name = "raise_planned"
		h.add_child(l)
		var x := Kit.icon_button("", "close", func(): s.remove_orders(func(o): return _is_raise(o, r)), 44)
		x.name = "raise_cancel"
		h.add_child(x)
		box.add_child(h)
	var why := raise_why(ps, f, r)
	var b := Kit.icon_button("Raise new army" if raising.is_empty() else "Add to the new army", "raise", func(): show_raise(r), 0)
	b.name = "raise_army"
	b.disabled = why != ""
	box.add_child(b)
	var hint := "To recruit into an army, select an army standing at %s: its card has the recruit list. Recruits arrive at the end of the turn; an army taking recruits cannot march this turn." % CData.REGIONS[r]["city"]
	if why != "":
		hint = "Cannot raise an army now: %s. " % why + hint
	box.add_child(Kit.label(hint, Kit.FONT_SMALL, Kit.COL_DIM, true))


func _is_raise(o: Dictionary, r: int) -> bool:
	return str(o["t"]) == "recruit" and int(o.get("r", -1)) == r and int(o.get("new", 0)) != 0


## The planned "new army" recruit orders of region r.
func _raise_orders(r: int) -> Array:
	var out: Array = []
	for o in s.orders:
		if _is_raise(o, r):
			out.append(o)
	return out


## "" if faction f can raise (or add to) a new army in region r now, else
## why not (the region's: besieged, recruitment full, money...).
static func raise_why(ps: Dictionary, f: int, r: int) -> String:
	var first := ""
	for o in CRules.recruit_options(ps, f, r):
		if o["ok"]:
			return ""
		if first == "" or first.begins_with("needs") or first == "not in your roster":
			first = str(o["why"])
	return first if first != "" else "nothing to recruit"


## The units the city trains (what its buildings unlock): the best tier of
## each line with the building it needs; a tap opens the unit book.
func _trains(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var sec := Kit.section("Trains here", "barracks")
	sec.name = "trains_section"
	box.add_child(sec)
	var ro: Dictionary = CData.roster(f)
	var any := false
	for line in CData.LINE_ORDER:
		if not ro.has(line):
			continue
		var tiers: Array = ro[line]
		var best := ""
		var next := ""
		for k in tiers.size():
			var key := str(tiers[k])
			if key == "":
				continue
			var nd := CRules.needs(key)
			if CState.building(ps, r, int(nd[0])) >= int(nd[1]):
				best = key
			elif next == "":
				next = key
		if best == "":
			continue
		any = true
		var ty := UT.index_of(best)
		var nd2 := CRules.needs(best)
		var row := Kit.UnitRow.new(ty, -1, _fc(f), str(UT.price_of(ty)))
		row.name_f = f
		row.name = "trains_" + best
		var sub := "Tier %d (%s %d)" % [UT.tier_of(ty), CData.chain_name(int(nd2[0]), f), int(nd2[1])]
		if next != "":
			var nn := CRules.needs(next)
			sub += "; tier %d needs %s %d" % [UT.tier_of(UT.index_of(next)), CData.chain_name(int(nn[0]), f), int(nn[1])]
		row.sub_text = sub
		row.pressed.connect(func(): s.open_unit_page(ty, Callable(), "", f))
		box.add_child(row)
	if not any:
		box.add_child(Kit.label("No military buildings yet: build barracks, a range or stables to train units.", Kit.FONT_SMALL, Kit.COL_DIM, true))


## The "Raise new army" picker: {r, picks {unit key: count}} while open.
var _raise: Dictionary = {}


## Pick the units of a new army raised in region r this turn (up to the
## free slots and the treasury); Confirm adds one recruit order with
## "new": 1 per unit (one Undo step).
func show_raise(r: int, tab: String = "") -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	if int(_raise.get("r", -1)) != r:
		_raise = {"r": r, "picks": {}, "tab": raise_tab_for(r)}
	if tab != "":
		_raise["tab"] = tab
	var picks: Dictionary = _raise["picks"]
	var rs: Dictionary = ps["regions"][r]
	var cap := CRules.recruits_per_turn(ps, r)
	var free := cap - (rs["queue"] as Array).size()
	var money := int(ps["factions"][f]["treasury"])
	var n := 0
	var cost := 0
	var opts_rz := best_options(ps, f, r)
	for o in opts_rz:
		var key := str(o["t"])
		n += int(picks.get(key, 0))
		cost += int(picks.get(key, 0)) * int(o["price"])
		o["force"] = int(picks.get(key, 0)) > 0
	var v := Kit.vbox(6)
	v.name = "raise_panel"
	_raise_tabs(v, r)
	if str(_raise.get("tab", "army")) == "ship":
		_ship_tab(v, r)
		return
	var raising := _raise_orders(r)
	if not raising.is_empty():
		var names: Array[String] = []
		for o in raising:
			names.append(CData.unit_name(str(o["unit"]), f))
		var rh := Kit.hbox(6)
		var rl := Kit.label("Raising a new army: %d unit%s (%s), inside the walls at the end of the turn." % [raising.size(),
			"" if raising.size() == 1 else "s", ", ".join(names)], Kit.FONT, Kit.COL_GOOD, true)
		rl.name = "raise_planned"
		rh.add_child(rl)
		var rx := Kit.icon_button("", "close", func():
			s.remove_orders(func(o): return _is_raise(o, r))
			show_raise(r), 44)
		rx.name = "raise_cancel"
		rh.add_child(rx)
		v.add_child(rh)
	v.add_child(_slot_header(r, "Recruit slots"))
	v.add_child(Kit.label("Choose the units of a new army: up to %d more this turn at %s. It forms inside the walls at the end of the turn." % [
		free, CData.REGIONS[r]["city"]], Kit.FONT_SMALL, Kit.COL_DIM, true))
	var make_rz := func(o: Dictionary) -> Control:
		var key := str(o["t"])
		var ty := UT.index_of(key)
		var price := int(o["price"])
		var cnt := int(picks.get(key, 0))
		var ok: bool = o["ok"] or (cnt > 0)
		var row := Kit.UnitRow.new(ty, -1, _fc(f), str(price))
		row.faction = f
		row.name = "raise_row_" + key
		if o["lower"]:
			row.modulate = Color(1, 1, 1, 0.82)
		row.selected = cnt > 0
		row.sub_text = "Tier %d  -  upkeep %d" % [int(o["tier"]), CState.upkeep_of(ty)] if ok else CData.local_text(str(o["why"]), f)
		row.sub_bad = not ok
		if ok and str(o.get("ak", "")) != "":
			row.sub_text += "  -  + " + UT.ammo_text(UT.ammo_index(str(o["ak"])), "name").to_lower()
			row.ak = UT.ammo_index(str(o["ak"]))
		row.pressed.connect(func(): s.open_unit_page(ty, Callable(), "", f))
		var h := Kit.hbox(4)
		h.add_child(row)
		var minus := Kit.icon_button("", "minus", func(): _raise_pick(key, -1), 44)
		minus.name = "raise_minus_" + key
		minus.disabled = cnt == 0
		h.add_child(minus)
		var cl := Kit.label(str(cnt), Kit.FONT, Color.WHITE)
		cl.name = "raise_count_" + key
		cl.custom_minimum_size.x = 22
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.add_child(cl)
		var plus := Kit.icon_button("", "plus", func(): _raise_pick(key, 1), 44)
		plus.name = "raise_plus_" + key
		plus.disabled = not ok or n >= free or cost + price > money
		h.add_child(plus)
		return h
	_grouped(v, opts_rz, make_rz, "rz")
	var tl := Kit.label("%d unit%s, %s (treasury %s)." % [n, "" if n == 1 else "s", Kit.money(cost), Kit.money(money)],
		Kit.FONT, Kit.COL_GOLD if n > 0 else Kit.COL_DIM, true)
	tl.name = "raise_total"
	v.add_child(tl)
	s.show_dialog("Raise new army at %s" % CData.REGIONS[r]["city"], v,
		[["Cancel", func():
			_raise = {}
			s.close_dialog()], ["Raise army (%d)" % n, func(): _raise_confirm(r)]], 640)
	var btns: Array = s.dialog_buttons.get_children()
	if btns.size() >= 2:
		(btns[0] as Button).name = "raise_cancel_dialog"
		var okb := btns[btns.size() - 1] as Button
		okb.name = "raise_confirm"
		okb.disabled = n == 0


func _raise_pick(key: String, d: int) -> void:
	if _raise.is_empty():
		return
	var picks: Dictionary = _raise["picks"]
	picks[key] = maxi(int(picks.get(key, 0)) + d, 0)
	if int(picks[key]) == 0:
		picks.erase(key)
	show_raise(int(_raise["r"]))


func _raise_confirm(r: int) -> void:
	if _raise.is_empty():
		return
	var picks: Dictionary = _raise["picks"]
	var list: Array = []
	# Lines in display order (a Dictionary's order is the taps').
	for o in best_options(s.ps, s.f, r):
		var key := str(o["t"])
		for i in int(picks.get(key, 0)):
			list.append({"t": "recruit", "r": r, "unit": key, "new": 1})
	_raise = {}
	s.close_dialog()
	if list.is_empty():
		return
	if s.add_orders(list) == "":
		s._t("campaign_input", {"what": "raise_army", "n": list.size()})
	s.select_region(r)


func _cancel_recruit(r: int, key: String) -> void:
	# Remove the last planned recruit of this type here.
	var idx := -1
	for i in s.orders.size():
		var o: Dictionary = s.orders[i]
		if str(o["t"]) == "recruit" and int(o["r"]) == r and str(o["unit"]) == key:
			idx = i
	if idx >= 0:
		var target: Dictionary = s.orders[idx]
		s.remove_orders(func(o): return is_same(o, target))


# ----------------------------------------------------------------- army ---

func army_panel(box: VBoxContainer, id: int) -> void:
	var ps: Dictionary = s.ps
	var a := CState.army(ps, id)
	if a.is_empty():
		return
	var af := int(a["f"])
	var mine: bool = af == s.f
	var r := int(a["r"])
	_close_row(box, "%s army at %s" % [CData.FACTIONS[af]["adj"], CData.REGIONS[r]["city"]], _fc(af).lightened(0.4))
	var up := 0
	for u in a["units"]:
		up += CState.upkeep_of(CState.unit_type(u))
	var arriving: Array = _army_recruits(id) if mine else []
	var cnt_l := Kit.label("%d of %d units%s, %d men, upkeep %d" % [CState.unit_count(a), CData.ARMY_MAX,
		" (+%d arriving)" % arriving.size() if not arriving.is_empty() else "", CState.men(a), up], Kit.FONT_SMALL, Kit.COL_DIM, true)
	cnt_l.name = "army_count"
	Kit.label_icon(cnt_l, "men")
	box.add_child(cnt_l)
	_chars_block(box, a, mine)
	if mine and CFleet.on(ps) and not CState.grid_on(ps):
		_board_rows(box, a)
	if mine and CState.grid_on(ps):
		_army_orders6(box, a)  # the buttons (Board, Merge, Exchange, Cancel, Siege / Assault) are on the command bar
	elif mine:
		var mv: int = s.planned_move(id)
		var role := CRules.siege_role(ps, a)
		if int(a["busy"]) != 0:
			box.add_child(Kit.label("In a battle.", Kit.FONT, Kit.COL_BAD))
		elif mv >= 0:
			var h := Kit.vbox(4)
			var kind: String = s.move_kind(id)
			var verb: String = {"siege": "Lays siege to", "join": "Joins the siege of", "assault": "Assaults", "relief": "Relieves",
				"move": "Moves to", "raid": "Marches into"}.get(kind, "Moves to")
			var when := ""
			if CState.moves_on(ps):
				var rt: Dictionary = s.route(id)
				var turns: Array = rt.get("turns", [])
				if not turns.is_empty():
					var last := int(turns[-1])
					when = " (arrives this turn, %d points left)" % int(rt["left"]) if last == 0 else (" (arrives next turn)" if last == 1 else " (arrives in %d turns)" % (last + 1))
					if s.stored_move(id) == mv and s.planned_move(id) == mv and _no_order(id):
						when += ", marching on from an earlier turn"
			h.add_child(Kit.label("%s %s%s" % [verb, CData.REGIONS[mv]["name"], when], Kit.FONT,
				Kit.COL_GOOD if kind == "move" else Kit.COL_BAD, true))
			var hb := Kit.flow(6)
			if CState.moves_on(ps) and kind in ["raid", "siege", "assault"]:
				var nxt := CData.MODE_SIEGE if kind == "raid" else (CData.MODE_ASSAULT if kind == "siege" else CData.MODE_MARCH)
				var mb0 := Kit.icon_button({CData.MODE_SIEGE: "Lay siege", CData.MODE_ASSAULT: "Assault", CData.MODE_MARCH: "March only"}[nxt],
					{CData.MODE_SIEGE: "siege", CData.MODE_ASSAULT: "assault", CData.MODE_MARCH: "move"}[nxt],
					func(): s.set_move_mode(id, nxt), 96)
				mb0.name = "move_mode"
				hb.add_child(mb0)
			elif kind == "siege" or kind == "join" or (kind == "assault" and CState.sieges_on(ps)):
				var to_mode := CData.MODE_SIEGE if kind == "assault" else CData.MODE_ASSAULT
				var mb := Kit.icon_button("Lay siege" if kind == "assault" else "Assault", "siege" if kind == "assault" else "assault", func(): s.set_move_mode(id, to_mode), 96)
				mb.name = "move_mode"
				hb.add_child(mb)
			var cb := Kit.icon_button("Cancel move", "cancel", func(): s.set_move(id, mv), 110)
			cb.name = "cancel_move"
			hb.add_child(cb)
			h.add_child(hb)
			box.add_child(h)
		elif role == 1:
			var sg := CState.siege_at(ps, r)
			var h2 := Kit.hbox(6)
			h2.add_child(Kit.label("Besieging %s (turn %d). It stays until ordered away." % [CData.REGIONS[r]["city"],
				int(ps["turn"]) - int(sg["turn"])], Kit.FONT, Kit.COL_GOLD, true))
			var sp := Kit.icon_button("Siege", "siege", func(): s.select_region(r), 80)
			sp.name = "army_siege"
			h2.add_child(sp)
			box.add_child(h2)
		elif role == 2:
			var h3 := Kit.hbox(6)
			h3.add_child(Kit.label("Inside the besieged walls of %s: it can only leave by a sally." % CData.REGIONS[r]["city"],
				Kit.FONT, Kit.COL_BAD, true))
			var sp2 := Kit.icon_button("Siege", "siege", func(): s.select_region(r), 80)
			sp2.name = "army_siege"
			h3.add_child(sp2)
			box.add_child(h3)
		elif CState.moves_on(ps) and CState.at_war(ps, af, CState.owner(ps, r)):
			var h4 := Kit.hbox(6)
			h4.add_child(Kit.label("Raiding %s: %s gets half its income." % [CData.REGIONS[r]["name"], _fname(CState.owner(ps, r))],
				Kit.FONT, Kit.COL_GOLD, true))
			var rb := Kit.icon_button("Siege / assault", "siege", func(): s.select_region(r), 120)
			rb.name = "army_raid"
			h4.add_child(rb)
			box.add_child(h4)
		else:
			box.add_child(Kit.label("Tap a highlighted region on the map to move.", Kit.FONT_SMALL, Color.WHITE, true))
		if CState.moves_on(ps):
			_movement_rows(box, a)
	if CState.grid_on(ps):
		# The units, their order, Split / Disband, recruits and the stance are on
		# the command bar (command_bar.gd) and its popups.
		if mine and int(a["busy"]) == 0:
			_army_char_recruit(box, a)
		var tl := Kit.label("Units, their order, Split, Disband, Exchange, Recruit and the stance: on the bar below.", Kit.FONT_SMALL, Kit.COL_DIM, true)
		tl.name = "bar_note"
		box.add_child(tl)
		return
	var sel: Array = _split_sel.get(id, [])
	var units: Array = a["units"]
	# Drag a row to reorder the army (an "arrange" order; mouse: drag; touch:
	# long press until it lifts, then drag). Its long press without a drag
	# opens the unit page.
	var reorder: DragReorder = null
	if mine and int(a["busy"]) == 0 and units.size() > 1:
		reorder = DragReorder.new()
		reorder.name = "unit_reorder"
		reorder.vertical = true
		reorder.scroll = s.side_scroll
		box.add_child(reorder)
		reorder.moved.connect(func(from: int, to: int): _arrange(id, from, to))
		reorder.held.connect(func(i: int): s.open_unit_page(CState.unit_type(units[i]), Callable(), "", af, UT.ammo_index(str(units[i].get("ak", "")))))
	# Composition strip: class glyphs with unit counts; a tap shows / hides the
	# unit rows (state per army for the session; small armies start open).
	var host: Control = Kit.vbox(0)
	box.add_child(host)
	if units.size() > 1:
		var fkey := "army%d" % id
		host.visible = bool(_fold.get(fkey, units.size() <= 6))
		var strip := Button.new()
		strip.name = "army_strip"
		strip.focus_mode = Control.FOCUS_NONE
		strip.custom_minimum_size = Vector2(0, 44)
		strip.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var counts: Array = [0, 0, 0, 0, 0, 0]
		for u in units:
			counts[Traits.own_class(CState.unit_type(u))] += 1
		var sh := Kit.hbox(10)
		sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sh.alignment = BoxContainer.ALIGNMENT_BEGIN
		strip.add_child(sh)
		sh.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		for c in 6:
			if counts[c] == 0:
				continue
			var cl := Kit.icon_label("%d" % counts[c], Traits.CLASS_ICONS[c], Kit.FONT)
			cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sh.add_child(cl)
		var tl := Kit.label("units  " + ("-" if host.visible else "+"), Kit.FONT_SMALL, Kit.COL_DIM)
		tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sh.add_child(tl)
		strip.pressed.connect(func():
			host.visible = not host.visible
			_fold[fkey] = host.visible
			tl.text = "units  " + ("-" if host.visible else "+"))
		box.add_child(strip)
		box.move_child(strip, host.get_index())
	for k in units.size():
		var u: Dictionary = units[k]
		var ty := CState.unit_type(u)
		var row := Kit.UnitRow.new(ty, int(u["n"]), _fc(af), "", mine)
		row.name_f = af
		row.ak = UT.ammo_index(str(u.get("ak", "")))
		row.vet = Traits.vet_of(u)
		row.vet_tip = Traits.vet_short(u)
		row.selected = sel.has(k)
		row.name = "unit_%d" % k
		var kk := k
		if reorder != null:
			reorder.items.append(row)
			row.gui_input.connect(func(e: InputEvent): reorder.feed(e, kk))
		else:
			row.long_pressed.connect(func(): s.open_unit_page(ty, Callable(), "", af, UT.ammo_index(str(u.get("ak", ""))), u, id, kk))
		row.pressed.connect(func():
			var cur: Array = _split_sel.get(id, [])
			if cur.has(kk):
				cur.erase(kk)
			else:
				cur.append(kk)
			_split_sel[id] = cur
			s.select_army(id))
		host.add_child(row)
	# Planned recruits joining it at the end of the turn (version 6), greyed.
	for k in arriving.size():
		var ro: Dictionary = arriving[k]
		var rty := UT.index_of(str(ro["unit"]))
		var arow := Kit.UnitRow.new(rty, -1, _fc(af).darkened(0.35), "arriving")
		arow.name_f = af
		arow.sub_text = "joins at the end of the turn"
		arow.modulate = Color(1, 1, 1, 0.65)
		arow.name = "arriving_%d" % k
		arow.pressed.connect(func(): s.open_unit_page(rty, Callable(), "", af))
		var ah := Kit.hbox(4)
		ah.add_child(arow)
		var xb := Kit.icon_button("", "close", func(): s.remove_orders(func(o): return is_same(o, ro)), 44)
		xb.name = "recruit_cancel_%d" % k
		ah.add_child(xb)
		box.add_child(ah)
	if mine and CState.grid_on(ps):
		_army_recruit(box, a)
		_army_char_recruit(box, a)
	if not mine or int(a["busy"]) != 0 or CRules.siege_role(ps, a) != 0:
		return
	var fl := Kit.flow(6)
	var nsel := sel.size()
	var split := Kit.icon_button("Split off %d" % nsel, "split", func(): _split(id), 0)
	split.name = "split"
	split.disabled = nsel == 0 or nsel >= units.size()
	fl.add_child(split)
	var dis := Kit.icon_button("Disband %d" % nsel, "disband", func(): _disband(id), 0)
	dis.disabled = nsel == 0
	fl.add_child(dis)
	fl.add_child(Kit.icon_button("Book", "units", func():
		var ty := CState.unit_type(units[sel[0]] if nsel > 0 else units[0])
		s.open_unit_page(ty, Callable(), "", af), 0))
	var near := CState.armies_in(ps, r)
	if CState.grid_on(ps):
		near = []  # version 6: Merge and Exchange are at the top of the card
	for o in near:
		if int(o["id"]) != id and int(o["f"]) == af and int(o["busy"]) == 0 and CRules.siege_role(ps, o) == 0:
			var oid := int(o["id"])
			var mb := Kit.icon_button("Merge into army (%d units)" % CState.unit_count(o), "merge", func():
				_split_sel.erase(id)
				s.add_order({"t": "merge", "army": id, "into": oid})
				s.select_army(oid), 0)
			mb.disabled = CState.unit_count(o) + units.size() > CData.ARMY_MAX
			fl.add_child(mb)
	box.add_child(fl)
	box.add_child(Kit.label("Tap units to choose them for splitting or disbanding. Drag a unit (on a touch screen: hold it until it lifts) to change the order the army takes the field in.",
		Kit.FONT_SMALL, Kit.COL_DIM, true))


# ------------------------------------------------ heroes and agents (8a) ---

const CHAR_GLYPH: Array[String] = ["crown", "dagger", "scroll"]
## The West's four (the row's "glyph"): a hat, a knife, a cross, feathers.
const CHAR_GLYPH_WEST: Array[String] = ["hat", "knife", "cross", "feathers"]


## The glyph of character kind `kind`: his row's own ("glyph", the West's), else his slot's.
static func char_glyph(kind: String) -> String:
	var ty := UT.index_of(kind)
	var g := str(UT.TYPES[ty].get("glyph", "")) if ty >= 0 else ""
	return g if g != "" else CHAR_GLYPH[maxi(CChars.slot_of(kind), 0)]


## The "Characters" block of an army card: the three slots (hero, assassin,
## diplomat) with the character's name and kind, how long he is wounded and
## a Detach button (at a city of ours); a planned recruit for the army shows
## greyed until the end of the turn. Enemy armies show the characters that
## are not hidden (no assassins).
func _chars_block(box: VBoxContainer, a: Dictionary, mine: bool) -> void:
	var ps: Dictionary = s.ps
	var id := int(a["id"])
	var queued: Array = []
	if mine:
		for o in s.orders:
			if str(o["t"]) == "recruit_char" and int(o.get("army", -1)) == id:
				queued.append(o)
	var rows: Array = []
	for slot in 3:
		var c := CChars.in_slot(ps, id, slot)
		if not c.is_empty() and (mine or slot != CChars.SLOT_ASSASSIN):
			rows.append(_char_row(c, mine))
			continue
		var q: Dictionary = {}
		for o in queued:
			if CChars.slot_of(str(o["kind"])) == slot:
				q = o
		if not q.is_empty():
			rows.append(_char_queued_row(q))
		elif mine and CChars.available(CChars.KINDS[0]):
			var e := Kit.label("No %s" % CChars.slot_name(slot).to_lower(), Kit.FONT_SMALL, Kit.COL_DIM)
			e.name = "char_none_%d" % slot
			Kit.label_icon(e, CHAR_GLYPH[slot])
			rows.append(e)
	if CChars.of_army(ps, id).is_empty() and queued.is_empty():
		return  # (no character: the recruit rows further down offer them)
	var sec := Kit.section("Characters", "crown")
	sec.name = "chars_section"
	box.add_child(sec)
	for rw in rows:
		box.add_child(rw)


## One character of an army or a city: glyph, "Master of Horse  Marcus
## Valerius", wounded note; tap opens the unit page; Detach when allowed.
func _char_row(c: Dictionary, mine: bool, with_detach: bool = true) -> Control:
	var ps: Dictionary = s.ps
	var ty := UT.index_of(str(c["kind"]))
	var h := Kit.hbox(4)
	h.name = "char_row_%d" % int(c["id"])
	var col := _fc(int(c["f"])).lightened(0.5)
	var txt := "%s  %s" % [CChars.display(str(c["kind"])), str(c["name"])]
	var left := CChars.wounded_left(ps, c)
	var b := Kit.button(txt, func(): s.open_unit_page(ty, Callable(), "", int(c["f"])), 0.0, Kit.FONT_SMALL)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.add_theme_color_override("font_color", Kit.COL_BAD if left > 0 else col)
	Kit.set_icon(b, char_glyph(str(c["kind"])), Kit.COL_BAD if left > 0 else col)
	b.name = "char_%d" % int(c["id"])
	b.tooltip_text = Traits.char_text(ty)
	h.add_child(b)
	if left > 0:
		var wl := Kit.label("wounded %d" % left, Kit.FONT_SMALL, Kit.COL_BAD)
		wl.name = "char_wounded_%d" % int(c["id"])
		wl.tooltip_text = "Out of battle for %d more turn%s." % [left, "" if left == 1 else "s"]
		h.add_child(wl)
	if mine and with_detach and CChars.detach_check(ps, int(c["f"]), int(c["id"])) == "":
		var cid := int(c["id"])
		var d := Kit.icon_button("", "split", func(): s.add_order({"t": "detach", "id": cid}), 48)
		d.name = "detach_%d" % cid
		d.tooltip_text = "Detach: he stays in the city"
		h.add_child(d)
	return h


## A character planned for the army (a recruit order), greyed, with Cancel.
func _char_queued_row(o: Dictionary) -> Control:
	var h := Kit.hbox(4)
	var l := Kit.label("%s  (arrives at the end of the turn)" % CChars.display(str(o["kind"])), Kit.FONT_SMALL, Kit.COL_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Kit.label_icon(l, char_glyph(str(o["kind"])))
	h.name = "char_queued_%s" % str(o["kind"])
	h.add_child(l)
	h.add_child(Kit.icon_button("", "close", func(): s.remove_orders(func(x): return is_same(x, o)), 44))
	return h


## The characters standing in city r (not with an army): Attach to each of
## our armies there that has the slot free, and the planned recruits.
func _city_chars(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var list := CChars.in_city(ps, f, r)
	var queued: Array = []
	for o in s.orders:
		if str(o["t"]) == "recruit_char" and int(o["r"]) == r and int(o.get("army", -1)) < 0:
			queued.append(o)
	var avail := CChars.available(CChars.KINDS[0])
	if list.is_empty() and queued.is_empty() and not avail:
		return
	var sec := Kit.section("Characters at %s" % CData.REGIONS[r]["city"], "crown")
	sec.name = "city_chars_section"
	box.add_child(sec)
	var armies: Array = []
	for a in ps["armies"]:
		if int(a["f"]) == f and int(a["busy"]) == 0 and CGrid.cheb(CState.cell(a), CGrid.site(r)) <= 1:
			armies.append(a)
	for c in list:
		box.add_child(_char_row(c, true, false))
		var fl := Kit.flow(4)
		for a in armies:
			var aid := int(a["id"])
			var cid := int(c["id"])
			var bt := Kit.icon_button("Attach to army (%d units)" % CState.unit_count(a), "merge",
				func(): s.add_order({"t": "attach", "id": cid, "army": aid}), 0)
			bt.name = "attach_%d_%d" % [cid, aid]
			bt.disabled = CChars.attach_check(ps, f, cid, aid) != ""
			fl.add_child(bt)
		if armies.is_empty():
			box.add_child(Kit.label("No army of ours is here to take him.", Kit.FONT_SMALL, Kit.COL_DIM, true))
		else:
			box.add_child(fl)
	for o in queued:
		box.add_child(_char_queued_row(o))
	if list.is_empty() and queued.is_empty():
		box.add_child(Kit.label("No hero, assassin or diplomat waits here.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	_char_recruit_rows(box, r, -1)


## The army card's "Recruit character" rows, when it stands at a settlement of ours.
func _army_char_recruit(box: VBoxContainer, a: Dictionary) -> void:
	var r := CRules.recruit_region(s.ps, a)
	if r < 0 or int(a["busy"]) != 0 or not CChars.available(CChars.KINDS[0]):
		return
	_char_recruit_rows(box, r, int(a["id"]))


## "Recruit character": the three kinds with price and the building needed;
## army >= 0: he joins that army at the end of the turn, else he waits in
## the city. One character a turn per settlement.
func _char_recruit_rows(box: VBoxContainer, r: int, army: int) -> void:
	var ps: Dictionary = s.ps
	var sec := Kit.section("Recruit character at %s" % CData.REGIONS[r]["city"], "crown")
	sec.name = "char_recruit_section"
	box.add_child(sec)
	box.add_child(Kit.label("One a turn at a settlement; paid now, no unit slot, no upkeep.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	var locked: Array = []
	for kind in CChars.kinds_for(int(s.f)):
		if not CChars.available(kind):
			continue
		var nd0 := CChars.needs(kind)
		if CState.building(ps, r, int(nd0[0])) < int(nd0[1]):
			locked.append(kind)
			continue
		box.add_child(_char_recruit_row(r, army, kind))
	_locked_fold(box, locked.size(), "chr%d" % army, func(body: VBoxContainer):
		for k2 in locked:
			body.add_child(_char_recruit_row(r, army, str(k2))))


func _char_recruit_row(r: int, army: int, kind: String) -> Control:
	var ps: Dictionary = s.ps
	var f: int = s.f
	if true:
		var ty := UT.index_of(kind)
		var why := CChars.recruit_check(ps, f, r, kind, army)
		var nd := CChars.needs(kind)
		var row := Kit.UnitRow.new(ty, -1, _fc(f), str(CChars.price_of(kind)))
		row.faction = f
		row.sub_text = ("%s %d" % [CData.chain_name(int(nd[0]), f), int(nd[1])]) if why == "" else CData.local_text(why, f)
		row.name = "recruit_char_row_" + kind
		var order := {"t": "recruit_char", "kind": kind, "r": r}
		if army >= 0:
			order["army"] = army
		var add_it := func(): s.add_order(order.duplicate())
		var open_page := func(): s.open_unit_page(ty, add_it if why == "" else Callable(), "Recruit (%d)" % CChars.price_of(kind), f)
		row.pressed.connect(open_page)
		row.long_pressed.connect(open_page)
		var h := Kit.hbox(4)
		h.add_child(row)
		var add := Kit.icon_button("", "plus", add_it, 44)
		add.name = "recruit_char_" + kind
		add.disabled = why != ""
		h.add_child(add)
		return h
	return null


## The planned recruit orders into army id (version 6), in order.
func _army_recruits(id: int) -> Array:
	var out: Array = []
	for o in s.orders:
		if str(o["t"]) == "recruit" and int(o.get("army", -1)) == id:
			out.append(o)
	return out


## Version 6 army card: the recruit list when the army stands on or next to
## a settlement of ours: the slots used this turn, every unlocked tier per line
## (tap: the unit book with a Recruit button; "+" recruits at once); off
## while the army has a march planned (an army taking recruits cannot march
## this turn).
func _army_recruit(box: VBoxContainer, a: Dictionary) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var id := int(a["id"])
	var r := CRules.recruit_region(ps, a)
	if r < 0 or int(a["busy"]) != 0:
		return
	var sec := Kit.section("Recruit at %s" % CData.REGIONS[r]["city"], "recruit")
	sec.name = "recruit_section"
	box.add_child(sec)
	box.add_child(_slot_header(r, "Slots", ""))
	var sl := Kit.label("Recruits join this army at the end of the turn, and it cannot march this turn.",
		Kit.FONT_SMALL, Kit.COL_DIM, true)
	sl.name = "recruit_note"
	box.add_child(sl)
	if not s.plan6(id).is_empty():
		var ml := Kit.label("This army is marching this turn: cancel its move to recruit into it.", Kit.FONT, Kit.COL_GOLD, true)
		ml.name = "recruit_marching"
		box.add_child(ml)
		return
	var why_a := CRules.army_recruit_check(ps, f, r, id)
	var make_arm := func(o: Dictionary) -> Control:
		var ty := UT.index_of(str(o["t"]))
		var ok: bool = o["ok"] and why_a == ""
		var row := Kit.UnitRow.new(ty, -1, _fc(f), str(o["price"]))
		row.faction = f
		row.sub_text = "Tier %d  -  upkeep %d" % [int(o["tier"]), CState.upkeep_of(ty)] if ok else (CData.local_text(why_a, f) if o["ok"] else CData.local_text(str(o["why"]), f))
		row.sub_bad = not ok
		if ok and str(o.get("ak", "")) != "":
			row.sub_text += "  -  + " + UT.ammo_text(UT.ammo_index(str(o["ak"])), "name").to_lower()
			row.ak = UT.ammo_index(str(o["ak"]))
		var key := str(o["t"])
		row.name = "recruit_row_" + key
		if o["lower"]:
			row.modulate = Color(1, 1, 1, 0.82)
		var order := {"t": "recruit", "r": r, "unit": key, "army": id}
		var add_it := func():
			if s.add_order(order.duplicate()) == "":
				s._t("campaign_input", {"what": "recruit_army"})
		var open_page := func(): s.open_unit_page(ty, add_it if ok else Callable(), "Recruit (%d)" % int(o["price"]), f)
		row.pressed.connect(open_page)
		row.long_pressed.connect(open_page)
		var h := Kit.hbox(4)
		h.add_child(row)
		var add := Kit.icon_button("", "plus", add_it, 44)
		add.name = "recruit_" + key
		add.disabled = not ok
		h.add_child(add)
		return h
	_grouped(box, best_options(ps, f, r), make_arm, "arm")


## Version 6, top of the army card: "Merge into army (N units)" for each
## army of ours standing together with this one, and "Exchange units" when
## any friendly army (ours or the allied player's) does.
func _together_row(box: VBoxContainer, a: Dictionary) -> void:
	var ps: Dictionary = s.ps
	var id := int(a["id"])
	if int(a["busy"]) != 0:
		return
	var fl := Kit.flow(6)
	fl.name = "together_row"
	var any := false
	for o in _partners(ps, a):
		any = true
		var oid := int(o["id"])
		if int(o["f"]) != int(a["f"]):
			continue
		var mb := Kit.icon_button("Merge into army (%d units)" % CState.unit_count(o), "merge", func():
			_split_sel.erase(id)
			if s.add_order({"t": "merge", "army": id, "into": oid}) == "":
				s.select_army(oid), 0)
		mb.name = "merge_into_%d" % oid
		mb.disabled = CRules.merge_check(ps, int(a["f"]), id, oid) != ""
		fl.add_child(mb)
	if not any:
		return
	var xb := Kit.icon_button("Exchange units", "exchange", func(): show_exchange(id, -1), 0)
	xb.name = "exchange_units"
	fl.add_child(xb)
	box.add_child(fl)


## Friendly armies army a may trade units with now (ours, or an allied
## player's for a gift), by id.
func _partners(ps: Dictionary, a: Dictionary) -> Array:
	var out: Array = []
	var af := int(a["f"])
	for o in ps["armies"]:
		var of := int(o["f"])
		if int(o["id"]) == int(a["id"]):
			continue
		if of != af and not (CState.is_human(ps, of) and CState.is_human(ps, af) and CState.friendly(ps, af, of)):
			continue
		if CRules.together(ps, a, o) == "":
			out.append(o)
	return out


## The exchange panel (version 6): this army on the left, a nearby friendly
## army on the right (a picker when there are several). Tap a unit row to
## send it across; the counts and the cap show; Confirm adds one exchange
## order (to the allied player's army: a gift, only from this side).
func show_exchange(id: int, other: int) -> void:
	var ps: Dictionary = s.ps
	var a := CState.army(ps, id)
	if a.is_empty():
		return
	var parts := _partners(ps, a)
	if parts.is_empty():
		return
	if int(_xc.get("a", -1)) != id or (other >= 0 and int(_xc.get("b", -1)) != other):
		_xc = {"a": id, "b": other, "out": [], "back": []}
	var cur := -1
	for o in parts:
		if int(o["id"]) == int(_xc["b"]):
			cur = int(o["id"])
	if cur < 0:
		_xc = {"a": id, "b": int(parts[0]["id"]), "out": [], "back": []}
	var b := CState.army(ps, int(_xc["b"]))
	var f := int(a["f"])
	var gift := CRules.is_gift(ps, f, b)
	var out: Array = _xc["out"]
	var back: Array = _xc["back"]
	var v := Kit.vbox(8)
	v.name = "exchange_panel"
	if parts.size() > 1:
		var pick := Kit.flow(6)
		pick.add_child(Kit.label("With:", Kit.FONT_SMALL, Kit.COL_DIM))
		for o in parts:
			var oid := int(o["id"])
			var pb := Kit.button("%s army (%d)" % [CData.FACTIONS[int(o["f"])]["adj"], CState.unit_count(o)], func():
				_xc = {"a": id, "b": oid, "out": [], "back": []}
				show_exchange(id, oid), 0)
			pb.name = "xc_pick_%d" % oid
			pb.disabled = oid == int(b["id"])
			pb.add_theme_color_override("font_color", _fc(int(o["f"])).lightened(0.4))
			pick.add_child(pb)
		v.add_child(pick)
	var na := CState.unit_count(a) - out.size() + back.size()
	var nb := CState.unit_count(b) - back.size() + out.size()
	var cols := Kit.hbox(10)
	var left := Kit.vbox(4)
	var right := Kit.vbox(4)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	cols.add_child(right)
	var la := Kit.label("This army: %d / %d" % [na, CData.ARMY_MAX], Kit.FONT, Kit.COL_BAD if na > CData.ARMY_MAX else _fc(f).lightened(0.45))
	la.name = "xc_count_a"
	left.add_child(la)
	var bname := "%s army%s" % [CData.FACTIONS[int(b["f"])]["adj"], " (gift)" if gift else ""]
	var lb := Kit.label("%s: %d / %d" % [bname, nb, CData.ARMY_MAX], Kit.FONT, Kit.COL_BAD if nb > CData.ARMY_MAX else _fc(int(b["f"])).lightened(0.45))
	lb.name = "xc_count_b"
	right.add_child(lb)
	var au: Array = a["units"]
	var bu: Array = b["units"]
	# Units coming across first (framed), then the army's own.
	for k in bu.size():
		if back.has(k):
			left.add_child(_xc_row(bu[k], int(b["f"]), "in", "xb_%d" % k, true, _xc_toggle.bind("back", k)))
	for k in au.size():
		if not out.has(k):
			left.add_child(_xc_row(au[k], f, "", "xa_%d" % k, true, _xc_toggle.bind("out", k)))
	for k in au.size():
		if out.has(k):
			right.add_child(_xc_row(au[k], f, "gift" if gift else "in", "xa_%d" % k, true, _xc_toggle.bind("out", k)))
	for k in bu.size():
		if not back.has(k):
			right.add_child(_xc_row(bu[k], int(b["f"]), "", "xb_%d" % k, not gift, _xc_toggle.bind("back", k)))
	v.add_child(cols)
	var why := CRules.exchange_check(ps, f, id, int(b["id"]), out, back)
	var hint := "Tap a unit to send it across." if not gift else "Tap your units to give them to your ally; their units stay theirs."
	if why != "" and why != "no units chosen":
		hint = "Cannot: %s." % why
	var hl := Kit.label(hint, Kit.FONT_SMALL, Kit.COL_BAD if why != "" and why != "no units chosen" else Kit.COL_DIM, true)
	hl.name = "xc_hint"
	v.add_child(hl)
	var ok_text := ("Gift %d unit%s" % [out.size(), "" if out.size() == 1 else "s"]) if gift else "Exchange"
	# Confirm and Cancel in the dialog's button row: always in view. A
	# re-render after a tap keeps the scroll position (show_dialog).
	s.show_dialog("Exchange units" if not gift else "Give units to %s" % CData.faction_name(int(b["f"])), v,
		[["Cancel", func():
			_xc = {}
			s.close_dialog()], [ok_text, _xc_confirm]], 760)
	var btns: Array = s.dialog_buttons.get_children()
	if btns.size() >= 2:
		(btns[0] as Button).name = "xc_cancel"
		var ok := btns[btns.size() - 1] as Button
		ok.name = "xc_confirm"
		ok.disabled = why != ""
		if gift:
			ok.add_theme_color_override("font_color", _fc(int(b["f"])).lightened(0.5))


func _xc_row(u: Dictionary, uf: int, tag: String, nm: String, active: bool, cb: Callable) -> Control:
	var row := Kit.UnitRow.new(CState.unit_type(u), int(u["n"]), _fc(uf), tag, false)
	row.name_f = uf
	row.ak = UT.ammo_index(str(u.get("ak", "")))
	row.vet = Traits.vet_of(u)
	row.vet_tip = Traits.vet_short(u)
	row.name = nm
	row.selected = tag != ""
	if active:
		row.pressed.connect(cb)
	else:
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.modulate = Color(1, 1, 1, 0.75)
	return row


func _xc_toggle(side: String, k: int) -> void:
	if _xc.is_empty():
		return
	var list: Array = _xc[side]
	if list.has(k):
		list.erase(k)
	else:
		list.append(k)
	show_exchange(int(_xc["a"]), int(_xc["b"]))


func _xc_confirm() -> void:
	if _xc.is_empty():
		return
	var id := int(_xc["a"])
	var bid := int(_xc["b"])
	var out: Array = (_xc["out"] as Array).duplicate()
	var back: Array = (_xc["back"] as Array).duplicate()
	out.sort()
	back.sort()
	var o := {"t": "exchange", "from": id, "to": bid, "units": out}
	if not back.is_empty():
		o["back"] = back
	var gift := CRules.is_gift(s.ps, s.f, CState.army(s.ps, bid))
	_xc = {}
	s.close_dialog()
	_split_sel.erase(id)
	if s.add_order(o) == "":
		s._t("campaign_input", {"what": "exchange", "gift": 1 if gift else 0})
		if not CState.army(s.ps, id).is_empty():
			s.select_army(id)
		elif int(CState.army(s.ps, bid).get("f", -1)) == s.f:
			s.select_army(bid)
		else:
			s.close_side()


func _no_order(id: int) -> bool:
	for o in s.orders:
		if str(o["t"]) == "move" and int(o["army"]) == id:
			return false
	return true


## Version 5 army card rows: movement points and the stance toggle (Inside
## the walls / In the field) with what it means.
func _movement_rows(box: VBoxContainer, a: Dictionary) -> void:
	var ps: Dictionary = s.ps
	var id := int(a["id"])
	var full := CState.max_mp(a)
	var left := CState.mp(a)
	var rt: Dictionary = s.route(id)
	if not rt.is_empty() and not (rt["turns"] as Array).is_empty() and int(rt["turns"][-1]) == 0:
		left = int(rt["left"])
	var pace := "cavalry only" if full == CData.MP_CAV else ("artillery sets the pace" if full == CData.MP_ART else "on foot")
	var ml := Kit.label("Movement %d of %d points this turn (%s). Open ground costs %d, hills and ridges %d, heavy woods +%d; a sea lane takes a whole turn." % [
		left, full, pace, CData.COST_OPEN, CData.COST_ROUGH, CData.COST_WOODS], Kit.FONT_SMALL, Kit.COL_DIM, true)
	ml.name = "army_points"
	box.add_child(ml)
	var r := int(a["r"])
	if int(a["busy"]) != 0 or CRules.siege_role(ps, a) != 0:
		return
	var own := CState.friendly(ps, int(a["f"]), CState.owner(ps, r))
	var stance := CState.stance(a)
	var h := Kit.hbox(6)
	var inb := Kit.icon_button("Inside the walls" + (" (now)" if stance == CData.STANCE_GARRISON else ""), "inside",
		func(): _set_stance(id, CData.STANCE_GARRISON), 0)
	inb.name = "stance_inside"
	inb.disabled = stance == CData.STANCE_GARRISON or not own
	h.add_child(inb)
	var fb := Kit.icon_button("In the field" + (" (now)" if stance == CData.STANCE_FIELD else ""), "field",
		func(): _set_stance(id, CData.STANCE_FIELD), 0)
	fb.name = "stance_field"
	fb.disabled = stance == CData.STANCE_FIELD
	h.add_child(fb)
	box.add_child(h)
	var txt := ""
	if stance == CData.STANCE_GARRISON:
		txt = "Inside the walls of %s: it defends the settlement with the garrison and cannot be caught in the field, but stops no enemy and supports no battle outside." % CData.REGIONS[r]["city"]
	elif own:
		txt = "In the field: enemy armies marching into %s must fight it, and it joins battles it can reach this turn." % CData.REGIONS[r]["name"]
	else:
		txt = "In the field: enemy armies marching in must fight it, and it joins battles it can reach this turn. Only a settlement of your side can shelter it."
	box.add_child(Kit.label(txt, Kit.FONT_SMALL, Kit.COL_DIM, true))


## Toggle a stance: an order (no points spent); back to the stance it had
## at the start of the turn removes the order.
func _set_stance(id: int, st_v: int) -> void:
	s.remove_orders(func(x): return str(x["t"]) == "stance" and int(x.get("a", -1)) == id)
	var base := CState.army(s.st, id)
	if not base.is_empty() and CState.stance(base) != st_v:
		s.add_order({"t": "stance", "a": id, "s": st_v})
	s.select_army(id)


## A unit row of army id dropped at position `to`: one "arrange" order for
## the army this turn. A later drag rewrites the pending one (composing the
## two) unless an order after it changed the army's units (then a second
## arrange follows them); back to the turn's order drops it. The split
## selection follows its units; the card keeps its scroll position.
func _arrange(id: int, from: int, to: int) -> void:
	var n := CState.unit_count(CState.army(s.ps, id))
	if from < 0 or from >= n or to < 0 or to >= n or from == to:
		return
	var perm: Array = range(n)
	perm.insert(to, perm.pop_at(from))
	var sel: Array = _split_sel.get(id, [])
	if not sel.is_empty():
		var moved_sel: Array = []
		for k in n:
			if sel.has(int(perm[k])):
				moved_sel.append(k)
		_split_sel[id] = moved_sel
	var j := -1
	for k in s.orders.size():
		var o: Dictionary = s.orders[k]
		if str(o["t"]) == "arrange" and int(o.get("army", -1)) == id:
			j = k
	if j >= 0 and not _units_changed_after(id, j):
		var old: Array = s.orders[j]["order"]
		var comp: Array = []
		for k in n:
			comp.append(int(old[int(perm[k])]))
		var list: Array = s.orders.duplicate()
		if comp == range(n):
			list.remove_at(j)
		else:
			list[j] = {"t": "arrange", "army": id, "order": comp}
		s.set_orders(list)
	else:
		s.add_order({"t": "arrange", "army": id, "order": perm})
	s._t("campaign_input", {"what": "arrange"})
	s.select_army(id)  # the same army's card: show_side keeps its place


## An order after index j that changes army id's unit list.
func _units_changed_after(id: int, j: int) -> bool:
	for k in range(j + 1, s.orders.size()):
		var o: Dictionary = s.orders[k]
		var t := str(o["t"])
		if (t in ["split", "disband", "merge", "arrange"] and int(o.get("army", -1)) == id) \
				or (t == "merge" and int(o.get("into", -1)) == id) \
				or (t == "exchange" and (int(o.get("from", -1)) == id or int(o.get("to", -1)) == id)):
			return true
	return false


func _split(id: int) -> void:
	var sel: Array = _split_sel.get(id, [])
	if sel.is_empty():
		return
	var nid := CRules.new_army_id(s.ps, s.f)
	_split_sel.erase(id)
	if s.add_order({"t": "split", "army": id, "units": sel.duplicate(), "new": nid}) == "":
		s.select_army(nid)


func _disband(id: int) -> void:
	var sel: Array = _split_sel.get(id, [])
	if sel.is_empty():
		return
	var box := Kit.label("Disband %d unit%s? Their men go home and their upkeep stops." % [sel.size(), "" if sel.size() == 1 else "s"], Kit.FONT, Color.WHITE, true)
	s.show_dialog("Disband", box, [["Disband", func():
		_split_sel.erase(id)
		s.close_dialog()
		s.add_order({"t": "disband", "army": id, "units": sel.duplicate()})
		s.select_army(id)], ["Back", Callable()]], 420)


# -------------------------------------------------------------- faction ---

## Some lane paying faction f is cut by a raid now.
func _lanes_raided_for(ps: Dictionary, f: int) -> bool:
	var rt := CLanes.raiders(ps)
	for id in CLanes.count():
		if not rt.has(id):
			continue
		var ls := CLanes.lane_state(ps, id, rt)
		if (int(ls["oa"]) == f and int(ls["cuta"]) > 0) or (int(ls["ob"]) == f and int(ls["cutb"]) > 0):
			return true
	return false


func show_faction() -> void:
	s.tutorial.note("realm")
	var ps: Dictionary = s.ps
	var f: int = s.f if s.f >= 0 else int(ps["humans"][0])
	var box := Kit.vbox(6)
	var inc := CRules.income(ps, f)
	var up := CRules.upkeep(ps, f)
	box.add_child(Kit.label_icon(Kit.label("Treasury %s after this turn's spending." % Kit.money(int(ps["factions"][f]["treasury"])), Kit.FONT, Color.WHITE, true),
		"treasury", Kit.COL_GOLD))
	var sea_inc := ""
	if inc.has("plunder"):
		sea_inc = ", plunder %d, lost to blockades -%d" % [int(inc["plunder"]), int(inc["blockaded"])]
	if inc.has("lanes"):
		sea_inc += ", trade lanes %d" % int(inc["lanes"])
		if int(inc["lanes_lost"]) > 0:
			sea_inc += " (raids and blockades cost %d)" % int(inc["lanes_lost"])
		if int(inc["lane_take"]) > 0:
			sea_inc += ", raiding +%d" % int(inc["lane_take"])
	var rep := CRules.wall_repairs(ps, f)  # (breached walls mended, one stretch a town a turn)
	var rep_t := ", wall repairs -%d" % rep if rep > 0 else ""
	box.add_child(Kit.icon_label("Income %d (regions %d, trade %d%s, cost of a large realm -%d), upkeep %d%s: %+d a turn." % [
		int(inc["total"]), int(inc["regions"]), int(inc["trade"]), sea_inc, int(inc.get("corruption", 0)), up, rep_t, int(inc["total"]) - up - rep], "income", Kit.FONT, Kit.COL_GOLD, true))
	if inc.has("lanes") and _lanes_raided_for(ps, f):
		var sr := Kit.label("Stop a raid: attack the raiding fleet, blockade its home port, or make peace.", Kit.FONT_SMALL, Kit.COL_BAD, true)
		sr.name = "stop_raid_note"
		box.add_child(sr)
	if CFleet.on(ps):
		_realm_sea(box, f)
	box.add_child(Kit.label("A turn ending with less than nothing costs every unit a tenth of its men.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	box.add_child(Kit.section("Regions", "realm"))
	var fl := Kit.flow(6)
	for r in CState.regions_of(ps, f):
		var rs: Dictionary = ps["regions"][r]
		var busy := "" if (rs["build"] as Array).is_empty() else " *"
		fl.add_child(Kit.button("%s (%s, %d)%s" % [CData.REGIONS[r]["city"], CData.LEVEL_NAMES[int(rs["level"])].to_lower(),
			CRules.region_income(ps, r), busy], func():
			s.close_dialog()
			s.select_region(r)
			s.focus_region(r), 0, Kit.FONT_SMALL))
	box.add_child(fl)
	box.add_child(Kit.section("Armies"))
	var fl2 := Kit.flow(6)
	for a in CState.armies_of(ps, f):
		var id := int(a["id"])
		var mv: int = s.planned_move(id)
		var t := "%s: %d units%s" % [CData.REGIONS[int(a["r"])]["city"], CState.unit_count(a), " -> " + str(CData.REGIONS[mv]["city"]) if mv >= 0 else ""]
		fl2.add_child(Kit.button(t, func():
			s.close_dialog()
			s.select_army(id)
			s.focus_region(int(a["r"])), 0, Kit.FONT_SMALL))
	box.add_child(fl2)
	if CState.team_members(ps, CState.team(ps, f)).size() > 1:
		var tl := Kit.label_icon(Kit.label("Your " + _team_names(ps, f) + ".", Kit.FONT, Kit.COL_GOOD, true), "alliance")
		tl.name = "realm_team"
		box.add_child(tl)
		var ln := _leaving_turns(s.st, f)
		if ln > 0:
			box.add_child(Kit.label("Leaving in %d turn%s." % [ln, "" if ln == 1 else "s"], Kit.FONT_SMALL, Kit.COL_GOLD, true))
	var wars: Array[String] = []
	for g in CState.nf():
		if g != f and CState.alive(ps, g) and CState.dip(ps, f, g) == CState.WAR:
			wars.append(CData.faction_name(g))
	box.add_child(Kit.icon_label("At war with: " + (", ".join(wars) if not wars.is_empty() else "nobody"), "war", Kit.FONT, Kit.COL_BAD, true))
	var rb: Array = [["Chronicle", func(): show_chronicle()], ["Close", Callable()]]
	if CStory.on(ps):
		rb.push_front(["Story log", func(): s.story.show_log()])
	s.show_dialog(CData.faction_name(f), box, rb)


## (N2) The Realm panel's sea lines: plunder, infamy and the sack policy
## (pirates), letters of marque, the next flota.
func _realm_sea(box: VBoxContainer, f: int) -> void:
	var ps: Dictionary = s.ps
	var fs: Dictionary = ps["factions"][f]
	var pl := int(fs.get("plunder", 0))
	if pl > 0 or CSea.pirate(f):
		box.add_child(Kit.icon_label("Plunder taken in all: %d gold (prizes, blockades, the flota, sacks)." % pl, "coin", Kit.FONT_SMALL, Kit.COL_GOLD, true))
	if CSea.pirate(f):
		var inf := CSea.infamy(ps, f)
		var ctier := CCaptain.tier(CCaptain.best_fame(ps, f))  # (N2b) a famous captain's draw
		var extra := mini(inf / maxi(CSea.k("HAVEN_RECRUIT_INFAMY", 30), 1), 2) + (1 if ctier >= 3 else 0)
		var il := Kit.label_icon(Kit.label("Infamy %d of %d: haven crews %d%% cheaper, %d more recruit%s a turn; the nations hunt you %s." % [
			inf, CSea.k("INFAMY_MAX", 100), mini(CSea.k("HAVEN_PCT", 20) + inf / 5, CSea.k("HAVEN_MAX_PCT", 45)) + ctier * CSea.k("CAPT_HAVEN_PCT", 0),
			extra, "" if extra == 1 else "s",
			"hard" if inf >= 40 else ("harder" if inf >= 15 else "as anyone")], Kit.FONT, Kit.COL_GOLD, true), "crown", Kit.COL_GOLD)
		il.name = "realm_infamy"
		box.add_child(il)
		box.add_child(Kit.label("Infamy rises with every sack (+%d) and prize (+%d, a treasure galleon +%d) and fades %d a turn. A pirate realm lives while it has a ship." % [
			CSea.k("INFAMY_SACK", 12), CSea.k("INFAMY_PRIZE", 3), CSea.k("INFAMY_TREASURE", 8), CSea.k("INFAMY_DECAY", 1)], Kit.FONT_SMALL, Kit.COL_DIM, true))
		var pol := int(fs.get("sack_pol", 0))
		for o in s.orders:
			if str(o["t"]) == "sack_policy":
				pol = int(o["v"])
		var h := Kit.hbox(6)
		h.name = "sack_policy"
		h.add_child(Kit.label("A port we storm:", Kit.FONT_SMALL, Color.WHITE))
		var names := ["Auto (hold while under %d ports)" % CSea.k("PIRATE_HOLD", 2), "Sack it", "Hold it"]
		if CState.is_human(ps, f) and not CStory.on(ps):
			names[0] = "Ask me (hold if I do not answer)"  # (2026-11-16) a player is asked after each port won
		for v in 3:
			var b := Kit.button(names[v], func():
				s.remove_orders(func(o): return str(o["t"]) == "sack_policy")
				if v != int(fs.get("sack_pol", 0)):
					s.add_order({"t": "sack_policy", "v": v})
				s.close_dialog()
				show_faction(), 0, Kit.FONT_SMALL)
			b.disabled = v == pol
			h.add_child(b)
		box.add_child(h)
	for m in CSea.marques(ps):
		if int(m[0]) == f or int(m[1]) == f:
			var other := int(m[1]) if int(m[0]) == f else int(m[0])
			var ml := Kit.label("Letter of marque %s %s: %d turns left." % ["granted to" if int(m[0]) == f else "from",
				CData.faction_name(other), int(m[2]) - int(ps["turn"])], Kit.FONT_SMALL, Kit.COL_GOOD, true)
			ml.name = "realm_marque"
			box.add_child(ml)
	if (CData.ship_const("FLOTA_PARTS", []) as Array).is_empty():
		_realm_n2b(box, f)   # (R2: a pack without a flota has no flota line)
		return
	var at_sea := false
	for fl in CFleet.fleets(ps):
		if CSea.is_flota(fl):
			at_sea = true
	var nf := CSea.next_flota(ps)
	var ft := "The flota is at sea (gold marks on the map): whatever reaches the north edge pays Spain; whatever is taken pays the captor." if at_sea \
		else "The next flota gathers at Veracruz and Portobelo in %d turn%s." % [nf - int(ps["turn"]), "" if nf - int(ps["turn"]) == 1 else "s"]
	var fl2 := Kit.label(ft, Kit.FONT_SMALL, Kit.COL_GOLD, true)
	fl2.name = "realm_flota"
	box.add_child(fl2)
	_realm_n2b(box, f)


## (N2b) The fleet card's captain: name, fame and tier, the perks, the
## bounty on his head.
func _captain_rows(box: VBoxContainer, fl: Dictionary) -> void:
	var ps: Dictionary = s.ps
	var c := CCaptain.of_fleet(ps, int(fl["id"])) if ps.has("captains") else {}
	if c.is_empty():
		if CSea.pirate(int(fl["f"])) and not CSea.is_flota(fl):
			box.add_child(Kit.label("No captain of note yet: one may rise from the crew.", Kit.FONT_SMALL, Kit.COL_DIM, true))
		return
	var fame := int(c["fame"])
	var tn := CCaptain.tier_name(fame)
	var cl := Kit.label_icon(Kit.label("Captain %s: fame %d%s; %d prize%s, %d sack%s." % [str(c["nm"]), fame, " (%s)" % tn if tn != "" else "",
		int(c["pz"]), "" if int(c["pz"]) == 1 else "s", int(c["sk"]), "" if int(c["sk"]) == 1 else "s"],
		Kit.FONT, Color(1.0, 0.6, 0.5) if CCaptain.tier(fame) >= 2 else Kit.COL_GOLD, true), "crown", Kit.COL_GOLD)
	cl.name = "fleet_captain"
	box.add_child(cl)
	box.add_child(Kit.label(captain_perks(fame), Kit.FONT_SMALL, Kit.COL_DIM, true))


## What a captain of this fame brings (the fleet card and the Realm panel).
static func captain_perks(fame: int) -> String:
	var t := CCaptain.tier(fame)
	var tiers: Array = CData.ship_const("FAME_TIERS", [20, 45, 75])
	var bits: Array[String] = []
	var fp: Array = CData.ship_const("FEAR_PCT", [0, 5, 10, 20])
	if int(fp[t]) > 0:
		bits.append("the fleet fights %d%% harder (fear)" % int(fp[t]))
	if t >= 1:
		bits.append("haven crews %d%% cheaper" % (CSea.k("CAPT_HAVEN_PCT", 5) * t))
	if t >= 2:
		bits.append("beaten foes strike their colours sooner")
	if t >= 3:
		bits.append("one more recruit a turn in the havens")
	var b := CCaptain.bounty({"fame": fame})
	var head := "The nations' bounty: %d gold." % b if b > 0 else "No bounty yet (fame %d+)." % CSea.k("BOUNTY_FAME", 25)
	var nxt := ""
	if t < tiers.size():
		nxt = " Next: %s at fame %d." % [CData.ship_const("FAME_TIER_NAMES", ["", "Known", "Feared", "Legend"])[t + 1], int(tiers[t])]
	return "%s%s Fame grows with battles won, prizes, treasure galleons and sacks.%s" % [
		("Perks: " + ", ".join(bits) + ". ") if not bits.is_empty() else "", head, nxt]


## (N2b) The Realm panel: the pirates' captains, the bounties the nations
## pay, the hurricane season.
func _realm_n2b(box: VBoxContainer, f: int) -> void:
	var ps: Dictionary = s.ps
	if CSea.pirate(f) and ps.has("captains"):
		box.add_child(Kit.section("Captains", "crown"))
		var any := false
		for c in CCaptain.of_faction(ps, f):
			any = true
			var fid := int(c["fl"])
			var tn := CCaptain.tier_name(int(c["fame"]))
			var t := "%s: fame %d%s, %s." % [str(c["nm"]), int(c["fame"]), " (%s)" % tn if tn != "" else "",
				"ashore, waiting for a ship" if fid < 0 else "at sea"]
			if fid >= 0 and not CFleet.fleet(ps, fid).is_empty():
				var b := Kit.button(t, func():
					s.close_dialog()
					s.select_fleet(fid), 0, Kit.FONT_SMALL)
				b.name = "realm_captain_%d" % int(c["id"])
				box.add_child(b)
			else:
				box.add_child(Kit.label(t, Kit.FONT_SMALL, Kit.COL_DIM, true))
		if not any:
			box.add_child(Kit.label("None: a captain may rise on any of your fleets.", Kit.FONT_SMALL, Kit.COL_DIM, true))
		box.add_child(Kit.label("A captain whose fleet is destroyed may be killed, hanged, ransomed (if you can pay) or escape ashore to take another ship.",
			Kit.FONT_SMALL, Kit.COL_DIM, true))
	elif ps.has("captains"):
		var heads: Array[String] = []
		for c in CCaptain.all(ps):
			if CCaptain.bounty(c) > 0:
				heads.append("%s %d" % [str(c["nm"]), CCaptain.bounty(c)])
		var bl := Kit.label("Bounties (gold for a pirate captain killed or taken at sea): %s." % (", ".join(heads) if not heads.is_empty() else "none posted yet"),
			Kit.FONT_SMALL, Kit.COL_GOLD, true)
		bl.name = "realm_bounties"
		box.add_child(bl)
	if CStorm.pack_on():
		var n := CStorm.storms(ps).size()
		var hl := Kit.label("Hurricane season: the summer turns. %s Ships in a friendly port ride a storm out best; galleons and canoes founder first." % (
			"%s hurricane%s at sea now (orange: next turn's cone)." % [count_word(n).capitalize(), "" if n == 1 else "s"] if n > 0 else "No hurricane at sea now."),
			Kit.FONT_SMALL, Color(1.0, 0.72, 0.5), true)
		hl.name = "realm_storms"
		box.add_child(hl)


# ------------------------------------------------------------ diplomacy ---

func show_diplomacy(focus: int = -1, after: Callable = Callable()) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	if f < 0:
		return
	if focus >= 0:
		_dip_open[focus] = true
	var focus_row: Control = null
	var box := Kit.vbox(8)
	box.add_child(Kit.label("Proposals are answered when the turn is resolved; the other side weighs its strength against yours, how long the war has lasted and its losses.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	if CDip.on(ps):
		var rp := CDip.repute(ps, f)
		var rl := Kit.label("Your repute: %+d" % rp, Kit.FONT, _trust_col(rp), true)
		rl.name = "own_repute"
		box.add_child(rl)
		var rn := Kit.label("How every faction weighs your word. Breaking treaties, unprovoked wars and refused calls lower it; battles beside an ally raise it; it fades toward 0 each turn. Each faction's regard of you (the bar) is what it did to them, and fades too.", Kit.FONT_SMALL, Kit.COL_DIM, true)
		rn.name = "repute_note"
		box.add_child(rn)
	_dip_inbox(box, ps, f)
	_team_header(box, ps, f)
	for g in CState.nf():
		if g == f or not CState.alive(ps, g):
			continue
		var card := _dip_card(ps, f, g)
		box.add_child(card)
		if g == focus:
			focus_row = card.get_child(0)
	if after.is_valid():
		_dip_after = after  # (opened from the summary's notice: Close goes on with the summary; a redraw keeps it)
	s.show_dialog("Diplomacy", box, [["Close", func():
		var a := _dip_after
		_dip_after = Callable()
		if a.is_valid():
			a.call()
		else:
			s.close_dialog()]], 700)
	if focus_row != null:
		# Bring the faction asked about into view and mark it.
		var hl := StyleBoxFlat.new()
		hl.bg_color = Color(1, 0.85, 0.4, 0.16)
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", hl)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.show_behind_parent = true
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		focus_row.add_child(p)
		s.dialog_scroll.call_deferred("ensure_control_visible", focus_row)


## The colour of a trust number: red below 0, green above, white at 0.
func _trust_col(v: int) -> Color:
	return Kit.COL_BAD if v < 0 else (Kit.COL_GOOD if v > 0 else Color.WHITE)


## A short bar for a regard (-100..100): its width is the magnitude, red below 0, green above.
func _trust_bar(v: int, nm: String) -> Control:
	var c := Control.new()
	c.name = nm
	c.custom_minimum_size = Vector2(72, 8)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_meta("value", v)
	c.draw.connect(func():
		var w := c.size.x
		c.draw_rect(Rect2(0, 0, w, c.size.y), Color(1, 1, 1, 0.12))
		var fw := w * float(clampi(absi(v), 0, 100)) / 100.0
		c.draw_rect(Rect2(0, 0, fw, c.size.y), Kit.COL_BAD if v < 0 else Kit.COL_GOOD))
	return c


## What a regard-log reason (a code from campaign/cdip.gd) says, from the row's side: "you ..." is what we did.
func _regard_why(why: String) -> String:
	return {"war": "you declared war on them", "city_taken": "you took a city of theirs", "sacked": "you sacked a town of theirs",
		"trespass": "your armies trespassed in their land", "call_refused": "you left their call to arms unanswered",
		"trade_cancelled": "you cancelled trade", "left_at_war": "you left the alliance while they were at war",
		"peace": "peace made", "fought_together": "a battle fought side by side", "gift": "your gift", "treaty": "starting treaty",
		"kept_faith": "you answered their call to arms", "took_from_enemy": "you took a city from their enemy",
		"won_vs_enemy": "you beat their enemy in battle"}.get(why, why.replace("_", " "))


func _repute_why(why: String) -> String:
	return {"treaty_broken": "a broken treaty", "unprovoked_war": "an unprovoked war", "sack": "a town sacked",
		"call_refused": "a call to arms refused", "fought_together": "a battle fought beside an ally", "kept_faith": "a call to arms answered"}.get(why, why.replace("_", " "))


## Incoming proposals (not the city offers): team, alliance, passage and the calls to arms.
func _dip_inbox(box: VBoxContainer, ps: Dictionary, f: int) -> void:
	for p in ps["proposals"]:
		if int(p["to"]) != f or p.has("kind"):
			continue
		var pid := int(p["id"])
		var answered := -1
		for o in s.orders:
			if str(o["t"]) == "answer" and int(o["id"]) == pid:
				answered = int(o["accept"])
		var h := Kit.vbox(4)
		h.name = "proposal_%d" % pid
		var fn := CData.faction_name(int(p["from"]))
		var ptxt := "%s offers %s." % [fn, _what(str(p["what"]))]
		match str(p["what"]):
			"team":
				ptxt = "%s asks you to join their team (%s)." % [fn, _team_names(ps, int(p["from"]))]
			"alliance":
				ptxt = "%s offers an alliance: shared sight, each other's ports, reinforcing each other's battles and a defensive call to arms." % fn
			"passage":
				ptxt = "%s asks to march through your land for %d turns." % [fn, CDip.PASSAGE_TURNS]
			"call":
				ptxt = "%s calls you to arms against %s: accepting declares war; refusing costs regard %d and repute %d." % [fn,
					CData.faction_name(int(p.get("vs", -1))) if int(p.get("vs", -1)) >= 0 else "an enemy", CDip.REG_CALL_REFUSED, CDip.REP_CALL_REFUSED]
				ptxt += " Answering earns regard %+d and repute %+d, every city you take from them while %s fights them %+d, every battle won %+d." % [
					CDip.REG_KEPT_FAITH, CDip.REP_KEPT_FAITH, fn, CDip.REG_CALL_TOWN, CDip.REG_CALL_BATTLE]
		var l := Kit.label(ptxt, Kit.FONT, Kit.COL_GOLD, true)
		l.name = "proposal_text_%d" % pid
		h.add_child(l)
		var bh := Kit.hbox(6)
		if answered < 0:
			var ab := Kit.icon_button("Accept", "accept", func():
				s.add_order({"t": "answer", "id": pid, "accept": 1})
				show_diplomacy(), 80)
			ab.name = "proposal_accept_%d" % pid
			bh.add_child(ab)
			var rb := Kit.icon_button("Refuse", "decline", func():
				s.add_order({"t": "answer", "id": pid, "accept": 0})
				show_diplomacy(), 80)
			rb.name = "proposal_refuse_%d" % pid
			bh.add_child(rb)
		else:
			bh.add_child(Kit.label("accepted" if answered == 1 else "refused", Kit.FONT_SMALL, Kit.COL_DIM))
		h.add_child(bh)
		box.add_child(h)


## One faction's block: the header (crest, name, relation, their regard and repute; a tap opens it) and, open,
## the regard log, what they would answer and the actions. The header is child 0 (the focus mark goes there).
func _dip_card(ps: Dictionary, f: int, g: int) -> Control:
	var gk := str(CData.FACTIONS[g]["key"])
	var d := CState.dip(ps, f, g)
	var team := CState.same_team(ps, f, g)
	var open: bool = dip_open_all or bool(_dip_open.get(g, false))
	var card := Kit.vbox(4)
	card.name = "dip_%s" % gk
	var head := PanelContainer.new()
	head.name = "dip_head_%s" % gk
	var hb := Kit.hbox(8)
	head.add_child(hb)
	hb.add_child(Kit.faction_mark(g, 22))
	var tv := Kit.vbox(2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(tv)
	# Name and relation.
	var rel := CState.DIP_NAMES[d]
	if team:
		rel = "on your team (ally)"
	var held: Array[String] = []
	if CDip.has_passage(ps, f, g):
		held.append("passage until turn %d" % int(ps["passage"][g * CState.nf() + f]))
	if CDip.has_passage(ps, g, f):
		held.append("they cross our land until turn %d" % int(ps["passage"][f * CState.nf() + g]))
	if CFleet.on(ps):
		var mq := CSea.marque_of(ps, f, g)
		if not mq.is_empty():
			held.append("marque until turn %d" % int(mq[2]))
	if not held.is_empty():
		rel += ", " + ", ".join(held)
	var nl := Kit.label(CData.faction_name(g), Kit.FONT, CData.faction_color(g).lightened(0.45), true)
	nl.name = "dip_name_%s" % gk
	var rl := Kit.label("- " + rel, Kit.FONT, Kit.COL_BAD if d == CState.WAR else Color.WHITE, true)
	rl.name = "dip_rel_%s" % gk
	var line1 := Kit.flow(6)
	line1.add_child(nl)
	line1.add_child(rl)
	tv.add_child(line1)
	# Strength and regions (the fog keeps what it always did: regions as last seen, an army only as far as it is in sight).
	var mine := _fstrength(ps, f)
	var them := _fstrength(ps, g)
	var nreg := CState.regions_of(ps, g).size()
	var asof := ""
	if FogView.on:
		nreg = 0
		var oldest := 1 << 30
		for r2 in CData.region_count():
			if FogView.shown_owner(s.st, r2) != g:
				continue
			nreg += 1
			if not FogView.region_seen(r2):
				oldest = mini(oldest, FogView.last_seen(s.st, r2))
		var unseen_army := false
		for a2 in CState.armies_of(ps, g):
			if not FogView.army_seen(s.st, a2):
				unseen_army = true
		if oldest < (1 << 30):
			asof = " (regions as of turn %d)" % oldest
		if unseen_army:
			them = 0
			for a2 in CState.armies_of(ps, g):
				if FogView.army_seen(s.st, a2):
					them += CState.strength(a2)
			asof += " (army: only what you can see)"
	var desc := "%d regions, %s army.%s" % [nreg, _compare(mine, them), asof]
	if CState.team_members(ps, CState.team(ps, g)).size() > 1:
		desc += " " + _team_names(ps, g) + "."
	if CFleet.on(ps) and CSea.pirate(g):
		desc += " Pirates, infamy %d." % CSea.infamy(ps, g)
	var dl := Kit.label(desc, Kit.FONT_SMALL, Kit.COL_DIM, true)
	dl.name = "dip_desc_%s" % gk
	tv.add_child(dl)
	# Trust: their regard of us (the bar) and their repute.
	if CDip.on(ps):
		var rg := CDip.regard(ps, g, f)
		var th := Kit.hbox(8)
		th.name = "dip_trust_%s" % gk
		var rgl := Kit.label("Regard of you %+d" % rg, Kit.FONT_SMALL, _trust_col(rg))
		rgl.name = "dip_regard_%s" % gk
		th.add_child(rgl)
		th.add_child(_trust_bar(rg, "dip_bar_%s" % gk))
		var rpv := CDip.repute(ps, g)
		var rpl := Kit.label("Their own repute %+d" % rpv, Kit.FONT_SMALL, _trust_col(rpv))
		rpl.name = "dip_repute_%s" % gk
		th.add_child(rpl)
		tv.add_child(th)
	var tog := Kit.label("-" if open else "+", Kit.FONT_TITLE, Kit.COL_GOLD)
	tog.name = "dip_toggle_%s" % gk
	tog.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(tog)
	var pr := Kit.PressRow.new()
	pr.name = "dip_press_%s" % gk
	pr.pressed.connect(func():
		_dip_open[g] = not bool(_dip_open.get(g, false)) if not dip_open_all else false
		show_diplomacy())
	head.add_child(pr)
	card.add_child(head)
	if open:
		card.add_child(_dip_detail(ps, f, g, d, team))
	return card


## The open part of a faction's block.
func _dip_detail(ps: Dictionary, f: int, g: int, d: int, team: bool) -> Control:
	var gk := str(CData.FACTIONS[g]["key"])
	var mc := MarginContainer.new()
	mc.name = "dip_detail_%s" % gk
	mc.add_theme_constant_override("margin_left", 28)
	var box := Kit.vbox(4)
	mc.add_child(box)
	# Why they regard us as they do.
	if CDip.on(ps):
		var lg: Array = CDip.regard_log(ps, g, f)
		var i := lg.size() - 1
		var shown := 0
		while i >= 0 and shown < CDip.LOG_MAX:
			var e: Array = lg[i]
			var ll := Kit.label("turn %d: %s, %+d" % [int(e[0]), _regard_why(str(e[2])), int(e[1])], Kit.FONT_SMALL, _trust_col(int(e[1])), true)
			ll.name = "dip_log_%s_%d" % [gk, shown]
			box.add_child(ll)
			i -= 1
			shown += 1
		if shown == 0:
			var nl := Kit.label("Nothing has moved their regard of you lately.", Kit.FONT_SMALL, Kit.COL_DIM, true)
			nl.name = "dip_log_none_%s" % gk
			box.add_child(nl)
		var fn := Kit.label("Their regard also fades 1 a turn toward 0 (not logged).", Kit.FONT_SMALL, Kit.COL_DIM, true)
		fn.name = "dip_log_fade_%s" % gk
		box.add_child(fn)
	if team:
		if CRules.gift_partner_check(ps, f, g) == "":
			_ally_deals(box, g)
		return mc
	var stance := _stance(ps, f, g, d)
	if stance != null:
		box.add_child(stance)
	var tstance := _team_stance(ps, f, g)
	if tstance != null:
		box.add_child(tstance)
	if CFleet.on(ps) and not CState.is_human(ps, g) and CRules.check_proposal(ps, f, g, "marque") == "":
		var why_m: String = CAI.why(ps, f, g, "marque")
		var ml := Kit.label("Would accept a letter of marque (%d turns of peace; the pirates plunder %s's enemies at +%d%%)." % [
			CSea.k("MARQUE_TURNS", 12), CData.faction_name(g if not CSea.pirate(g) else f), CSea.k("MARQUE_BONUS_PCT", 50)]
			if why_m == "" else "Would refuse a letter of marque: %s." % why_m, Kit.FONT_SMALL, Kit.COL_GOOD if why_m == "" else Kit.COL_DIM, true)
		ml.name = "marque_stance"
		box.add_child(ml)
	var acts := Kit.flow(6)
	acts.name = "dip_acts_%s" % gk
	box.add_child(acts)
	# Pending orders on this faction.
	var planned := ""
	for o in s.orders:
		if (str(o["t"]) == "propose" or str(o["t"]) == "war") and int(o["to"]) == g:
			planned = str(o.get("what", "war"))
	var planned_leave := false
	for o in s.orders:
		if str(o["t"]) == "leave_alliance" and int(o.get("with", -1)) == g:
			planned_leave = true
	if planned != "":
		var ph := Kit.hbox(6)
		ph.name = "dip_planned_%s" % gk
		ph.add_child(Kit.label("Planned: " + _planned_text(planned), Kit.FONT_SMALL, Kit.COL_GOOD, true))
		ph.add_child(Kit.icon_button("Cancel", "cancel", func():
			s.remove_orders(func(o): return (str(o["t"]) == "propose" or str(o["t"]) == "war") and int(o["to"]) == g)
			show_diplomacy(), 80))
		box.add_child(ph)
	if planned_leave:
		var lh := Kit.hbox(6)
		lh.name = "dip_planned_leave_%s" % gk
		lh.add_child(Kit.label("Planned: leave the alliance (%d turns' notice)." % CDip.ALLIANCE_NOTICE, Kit.FONT_SMALL, Kit.COL_GOOD, true))
		lh.add_child(Kit.icon_button("Cancel", "cancel", func():
			s.remove_orders(func(o): return str(o["t"]) == "leave_alliance" and int(o.get("with", -1)) == g)
			show_diplomacy(), 80))
		box.add_child(lh)
	var gi := 0
	for o in s.orders:
		if str(o["t"]) == "gift" and int(o.get("to", -1)) == g:
			var gh := Kit.hbox(6)
			gh.name = "dip_planned_gift_%s_%d" % [gk, gi]
			gh.add_child(Kit.label("Planned: gift %d gold." % int(o["gold"]), Kit.FONT_SMALL, Kit.COL_GOOD, true))
			var go: Dictionary = o
			gh.add_child(Kit.icon_button("Cancel", "cancel", func():
				var done := [false]
				s.remove_orders(func(x):
					if not done[0] and x == go:
						done[0] = true
						return true
					return false)
				show_diplomacy(), 80))
			box.add_child(gh)
			gi += 1
	# Allied (not a team): notice of leaving, or the button.
	if d == CState.ALLIED:
		var since := CDip.leaving_since(s.st, f, g)
		if since < 0:
			since = CDip.leaving_since(s.st, g, f)
		if since >= 0:
			var left := maxi(1, CDip.ALLIANCE_NOTICE - (int(s.st["turn"]) - since))
			var ln := Kit.label("Leaving the alliance: %d turn%s left." % [left, "" if left == 1 else "s"], Kit.FONT_SMALL, Kit.COL_GOLD, true)
			ln.name = "dip_leaving_%s" % gk
			box.add_child(ln)
		elif not planned_leave:
			var lb := Kit.icon_button("Leave alliance", "decline", func(): _confirm_leave_alliance(g), 0)
			lb.name = "leave_alliance_%s" % gk
			acts.add_child(lb)
			var lhint := Kit.label("Leave alliance: %d turns' notice; you then trade." % CDip.ALLIANCE_NOTICE, Kit.FONT_SMALL, Kit.COL_DIM, true)
			lhint.name = "hint_leave_alliance_%s" % gk
			box.add_child(lhint)
	if planned == "":
		if d == CState.WAR:
			acts.add_child(_dip_button("Offer peace", "peace", {"t": "propose", "to": g, "what": "peace"}))
		if d == CState.PEACE:
			var tb := _dip_button("Offer trade", "trade", {"t": "propose", "to": g, "what": "trade"})
			tb.name = "dip_trade_%s" % gk
			acts.add_child(tb)
		if d == CState.TRADE:
			var cb := _dip_button("Cancel trade", "trade_end", {"t": "propose", "to": g, "what": "cancel_trade"})
			cb.name = "cancel_trade_%s" % gk
			acts.add_child(cb)
		if CFleet.on(ps) and CRules.check_proposal(ps, f, g, "marque") == "":
			var mb := _dip_button("Marque", "scroll", {"t": "propose", "to": g, "what": "marque"})
			mb.name = "marque_%s" % gk
			acts.add_child(mb)
		if d == CState.PEACE or d == CState.TRADE:
			_dip_treaty_button(box, acts, ps, f, g, "passage", "Propose passage", "scroll")
			_dip_treaty_button(box, acts, ps, f, g, "alliance", "Propose alliance", "alliance")
		if CRules.check_proposal(ps, f, g, "team") == "":
			var tb := _dip_button("Join our team", "alliance", {"t": "propose", "to": g, "what": "team"})
			tb.name = "team_%s" % gk
			acts.add_child(tb)
		if d != CState.WAR:
			var wb := Kit.icon_button("Declare war", "war", func(): _confirm_war(g), 0)
			wb.name = "war_%s" % gk
			wb.add_theme_color_override("font_color", Kit.COL_BAD)
			Kit.tint_icon(wb, Kit.COL_BAD)
			acts.add_child(wb)
	# (2026-11-09, lanes trade by agreement) The sea lanes between our ports and theirs: what a trade agreement would
	# open, or what they pay now.
	var lt := lane_treaty_text(ps, f, g)
	if lt != "":
		var lane_l := Kit.label(lt, Kit.FONT_SMALL, Kit.COL_GOLD if d == CState.PEACE else Kit.COL_DIM, true)
		lane_l.name = "dip_lanes_%s" % gk
		box.add_child(lane_l)
	# Gifts.
	if CDip.on(ps) and d != CState.WAR:
		var gl := Kit.flow(6)
		gl.name = "dip_gifts_%s" % gk
		gl.add_child(Kit.label("Gift gold:", Kit.FONT_SMALL, Kit.COL_DIM))
		var why_off: Array[String] = []
		for amt in [100, 250, 500]:
			var why: String = CDip.gift_check(ps, f, g, amt)
			var gb := Kit.icon_button("%d" % amt, "coin", func():
				s.add_order({"t": "gift", "to": g, "gold": amt})
				show_diplomacy(g), 0)
			gb.name = "gift_%d_%s" % [amt, gk]
			gb.disabled = why != ""
			gb.tooltip_text = why if why != "" else "Give %d gold: +%d regard (capped at +%d from gifts)" % [amt, amt / CDip.GIFT_GOLD, CDip.GIFT_CAP]
			if why != "":
				why_off.append("%d: %s" % [amt, why])
			gl.add_child(gb)
		box.add_child(gl)
		var cur := CDip.gift_share(ps, g, f)
		var gt := "Gifts: 100 gold = +%d regard, 250 = +%d, 500 = +%d, capped at +%d from gifts (now +%d); the gift share fades %d a turn." % [
			100 / CDip.GIFT_GOLD, 250 / CDip.GIFT_GOLD, 500 / CDip.GIFT_GOLD, CDip.GIFT_CAP, cur, CDip.GIFT_FADE]
		if not why_off.is_empty():
			gt += " Off: " + "; ".join(why_off) + "."
		var gh2 := Kit.label(gt, Kit.FONT_SMALL, Kit.COL_DIM, true)
		gh2.name = "hint_gift_%s" % gk
		box.add_child(gh2)
	return mc


## A treaty button whose answer depends on the AI's regard (passage, alliance): shown on when the rules allow and the
## AI would say yes (or the target is a human, who answers next turn); off with the refusal as its hint otherwise.
func _dip_treaty_button(box: VBoxContainer, acts: Control, ps: Dictionary, f: int, g: int, what: String, text: String, icon: String) -> void:
	var gk := str(CData.FACTIONS[g]["key"])
	var rules_why := CRules.check_proposal(ps, f, g, what)
	if what == "passage" and CDip.has_passage(ps, f, g):
		var hl := Kit.label("Passage held until turn %d." % int(ps["passage"][g * CState.nf() + f]), Kit.FONT_SMALL, Kit.COL_GOOD, true)
		hl.name = "hint_passage_%s" % gk
		box.add_child(hl)
		return
	var b := _dip_button(text, icon, {"t": "propose", "to": g, "what": what})
	b.name = "%s_%s" % [what, gk]
	var hint := ""
	var good := false
	if rules_why != "":
		hint = rules_why
		b.disabled = true
	elif CState.is_human(ps, g):
		hint = "they answer next turn"
	else:
		var why: String = CAI.why(ps, f, g, what)
		if why != "":
			hint = why
			b.disabled = true
		else:
			good = true
			hint = "would accept%s" % (" (%d turns)" % CDip.PASSAGE_TURNS if what == "passage" else "")
	b.tooltip_text = hint
	acts.add_child(b)
	var l := Kit.label("%s: %s." % [text, hint], Kit.FONT_SMALL,
		Kit.COL_GOOD if good else Kit.COL_DIM, true)
	l.name = "hint_%s_%s" % [what, gk]
	box.add_child(l)


func _planned_text(w: String) -> String:
	return {"team": "ask them to join our team", "alliance": "propose an alliance", "passage": "ask for passage through their land",
		"war": "declare war"}.get(w, _what(w))


func _confirm_leave_alliance(g: int) -> void:
	var l := Kit.label("Leave the alliance with %s? You stay allied for %d more turns (the notice), then you only trade. If they are at war when you give notice, their regard of you falls by %d." % [
		CData.faction_name(g), CDip.ALLIANCE_NOTICE, -CDip.REG_LEFT_AT_WAR], Kit.FONT, Color.WHITE, true)
	s.show_dialog("Leave alliance", l, [["Give notice", func():
		s.add_order({"t": "leave_alliance", "with": g})
		show_diplomacy(g)], ["Back", func(): show_diplomacy(g)]], 460)


## (2026-11-09, lanes trade by agreement) The diplomacy row's lane line for f and g ("" when no lane joins their
## ports, or in a state where mere peace still trades): at peace "A trade agreement opens 3 sea lanes: +12 a turn
## to us, +11 to them."; trading or allied "3 sea lanes trade with them: +12 a turn."; at war "3 sea lanes idle
## while at war (+12 a turn with a trade agreement)." (CLanes.treaty_value: the lanes' halves now, a blockaded or
## besieged port's half not counted).
static func lane_treaty_text(ps: Dictionary, f: int, g: int) -> String:
	if not CState.grid_on(ps) or CData.SEA_LANES.is_empty() or not CLanes.by_agreement(ps) or CState.same_team(ps, f, g):
		return ""
	var tv := CLanes.treaty_value(ps, f, g)
	var n := int(tv[2])
	if n == 0:
		return ""
	var lanes := "%d sea lane%s" % [n, "" if n == 1 else "s"]
	var d := CState.dip(ps, f, g)
	if d == CState.WAR:
		return "%s idle while at war (+%d a turn with a trade agreement)." % [lanes, int(tv[0])]
	if d == CState.PEACE:
		return "A trade agreement opens %s: +%d a turn to us, +%d to them." % [lanes, int(tv[0]), int(tv[1])]
	return "%s %s with them: +%d a turn." % [lanes, "trades" if n == 1 else "trade", int(tv[0])]


## What an AI faction would answer to the proposal this row offers (the same
## rule as CAI.accepts); null for humans, allies and when nothing is offered.
func _stance(ps: Dictionary, f: int, g: int, d: int) -> Control:
	if CState.is_human(ps, g):
		return null
	var what := "peace" if d == CState.WAR else ("trade" if d == CState.PEACE else "")
	if what == "":
		return null
	var why: String = CAI.why(ps, f, g, what)
	var l: Control
	if why == "":
		l = Kit.label("Would accept %s." % _what(what), Kit.FONT_SMALL, Kit.COL_GOOD, true)
	else:
		l = Kit.label("Would refuse %s: %s." % [_what(what), why], Kit.FONT_SMALL, Kit.COL_DIM, true)
	l.name = "stance"
	return l


func _member_names(ps: Dictionary, g: int) -> Array[String]:
	var names: Array[String] = []
	for m in CState.team_members(ps, CState.team(ps, g)):
		names.append(CData.faction_name(int(m)))
	return names


## "Team 2: Carthage, Syracuse" (the faction's team, its members' names).
func _team_names(ps: Dictionary, g: int) -> String:
	var names: Array[String] = []
	for m in CState.team_members(ps, CState.team(ps, g)):
		names.append(CData.faction_name(int(m)))
	return "Team %d: %s" % [CState.team(ps, g) + 1, ", ".join(names)]


## Turns of notice left for faction g on the state's record (0: not leaving).
func _leaving_turns(st: Dictionary, g: int) -> int:
	var since := CRules.leaving_since(st, g)
	if since < 0:
		return 0
	return maxi(1, CRules.TEAM_NOTICE_TURNS - (int(st["turn"]) - since))


## The top of the diplomacy dialog for a faction on a team: who is on it, who
## is leaving and when, and the Leave team button (confirm dialog).
func _team_header(box: VBoxContainer, ps: Dictionary, f: int) -> void:
	var members := CState.team_members(ps, CState.team(ps, f))
	if members.size() < 2:
		return
	var tb := Kit.vbox(4)
	tb.name = "team_box"
	tb.add_child(Kit.label("Your " + _team_names(ps, f) + ".", Kit.FONT, Kit.COL_GOOD, true))
	for m in members:
		var n := _leaving_turns(s.st, int(m))
		if n > 0:
			var who := "You are" if int(m) == f else "%s is" % CData.faction_name(int(m))
			var l := Kit.label("%s leaving the team: leaving in %d turn%s." % [who, n, "" if n == 1 else "s"], Kit.FONT_SMALL, Kit.COL_GOLD, true)
			l.name = "leaving_note" if int(m) == f else "leaving_note_%d" % int(m)
			tb.add_child(l)
	if CState.is_human(ps, f) and _leaving_turns(s.st, f) == 0:
		var planned := CRules.leaving_since(ps, f) >= 0
		if planned:
			var h := Kit.hbox(6)
			h.add_child(Kit.label("Planned: leave the team (%d turns' notice)." % CRules.TEAM_NOTICE_TURNS, Kit.FONT_SMALL, Kit.COL_GOOD))
			h.add_child(Kit.icon_button("Cancel", "cancel", func():
				s.remove_orders(func(o): return str(o["t"]) == "leave_team")
				show_diplomacy(), 80))
			tb.add_child(h)
		else:
			var lb := Kit.icon_button("Leave team", "decline", _confirm_leave_team, 0)
			lb.name = "leave_team"
			lb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			lb.add_theme_color_override("font_color", Kit.COL_BAD)
			tb.add_child(lb)
	box.add_child(tb)


func _confirm_leave_team() -> void:
	var l := Kit.label("Leave your team? You stay allied for %d more turns (the notice), then you are on a team of your own at peace with your old team-mates." % CRules.TEAM_NOTICE_TURNS, Kit.FONT, Color.WHITE, true)
	s.show_dialog("Leave team", l, [["Give notice", func():
		s.add_order({"t": "leave_team"})
		show_diplomacy()], ["Back", func(): show_diplomacy()]], 460)


## What g would answer to "join our team": an AI faction by the same rule as
## CAI.accepts (the stance line), a human "answers next turn". null when the
## proposal is not possible (same team, a battle or siege between the teams).
func _team_stance(ps: Dictionary, f: int, g: int) -> Control:
	if CRules.check_proposal(ps, f, g, "team") != "":
		return null
	var l: Control
	if CState.is_human(ps, g):
		l = Kit.label("Join our team: they answer next turn.", Kit.FONT_SMALL, Kit.COL_DIM, true)
	else:
		var why: String = CAI.why(ps, f, g, "team")
		if why == "":
			l = Kit.label("Join our team: would accept.", Kit.FONT_SMALL, Kit.COL_GOOD, true)
		else:
			l = Kit.label("Join our team: would refuse: %s." % why, Kit.FONT_SMALL, Kit.COL_DIM, true)
	l.name = "stance_team_%s" % CData.FACTIONS[g]["key"]
	return l


func _dip_button(text: String, icon: String, o: Dictionary) -> Button:
	return Kit.icon_button(text, icon, func():
		s.add_order(o)
		show_diplomacy(), 0)


func _confirm_war(g: int) -> void:
	var ps: Dictionary = s.ps
	var txt := "Declare war on %s? It takes effect when the turn is resolved, before armies move, so moves into their land can be planned right away and happen this turn." % CData.faction_name(g)
	if CDip.on(ps):
		for c in _war_costs(ps, s.f, g):
			txt += "\n" + c
	var l := Kit.label(txt, Kit.FONT, Color.WHITE, true)
	l.name = "war_confirm_text"
	s.show_dialog("War", l, [["Declare war", func():
		s.add_order({"t": "war", "to": g})
		show_diplomacy(g)], ["Back", func(): show_diplomacy(g)]], 460)


## What a war on g costs in trust, from the rules' table (CDip.on_war): a treaty broken, an unprovoked war, their regard.
func _war_costs(ps: Dictionary, f: int, g: int) -> Array[String]:
	var out: Array[String] = []
	var d := CState.dip(ps, f, g)
	if d == CState.TRADE or d == CState.ALLIED:
		out.append("breaking a treaty: repute %d" % CDip.REP_TREATY_BREAK)
	var provoked := false
	for a in ps["armies"]:
		if int(a["f"]) == g and CState.owner(ps, int(a["r"])) == f:
			provoked = true
	if not provoked:
		out.append("an unprovoked war (no army of theirs in your land): repute %d" % CDip.REP_UNPROVOKED)
	out.append("their regard of you: %d" % CDip.REG_WAR)
	if d == CState.ALLIED:
		out.append("the alliance ends")
	return out


func _what(w: String) -> String:
	return {"peace": "peace", "trade": "a trade agreement", "cancel_trade": "an end to trade", "war": "war",
		"team": "one team", "marque": "a letter of marque", "alliance": "an alliance", "passage": "military passage", "call": "a call to arms"}.get(w, w)


func _fstrength(ps: Dictionary, f: int) -> int:
	var t := 0
	for a in CState.armies_of(ps, f):
		t += CState.strength(a)
	return t


func _compare(mine: int, them: int) -> String:
	if them * 100 > mine * 150:
		return "much stronger"
	if them * 100 > mine * 110:
		return "stronger"
	if them * 100 * 150 < mine * 100 * 100:
		return "much weaker"
	if them * 110 < mine * 100:
		return "weaker"
	return "about equal"


# -------------------------------------------------------------- battles ---

func show_battles() -> void:
	if s.online != null:
		s.onl.show_battles()
		return
	var st: Dictionary = s.st
	var list := CTurn.pending_for(st)
	if FogView.on:
		var seen_l: Array = []
		for b in list:
			if FogView.battle_seen(st, b):
				seen_l.append(b)
		if not seen_l.is_empty():
			list = seen_l   # (fog: battles out of sight stay hidden; they are fought in their own turn)
	var box := Kit.vbox(10)
	if list.is_empty():
		box.add_child(Kit.label("No battles pending.", Kit.FONT, Color.WHITE))
		s.show_dialog("Battles", box, [["Close", Callable()]], 520)
		return
	if s._vp().y >= 600:  # a landscape phone: the battle screen needs the room
		box.add_child(Kit.label("Battles must be resolved before the turn can be planned. Auto-resolve lets the battle AI fight both sides (honest, a little worse than good command); Fight to command it yourself.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	for b in list:
		box.add_child(_battle_card(st, b))
	s.show_dialog("Pending battles (%d)" % list.size(), box, [["Close", Callable()]], 900, true)


func _battle_card(st: Dictionary, b: Dictionary) -> Control:
	return BattleScreen.pre(s, st, b)


## The battle screen's result state (game/campaign/battle_screen.gd) for
## the battle just applied: s._battle_snap was taken when it started.
func show_battle_result(events_before: int, outcome: Dictionary) -> void:
	var st: Dictionary = s.st
	var texts: Array = []
	var evs: Array = st["events"]
	for i in range(events_before, evs.size()):
		var t := event_text(evs[i], s.f)
		if t != "":
			texts.append(t)
	var snap: Dictionary = s._battle_snap
	if snap.is_empty():
		var box := Kit.vbox(6)
		for t2 in texts:
			box.add_child(Kit.label(t2, Kit.FONT, Color.WHITE, true))
		if int(outcome.get("forfeit", 0)) != 0:
			box.add_child(Kit.label("You left the battle: your army withdrew (a defeat).", Kit.FONT_SMALL, Kit.COL_DIM, true))
		var head := "The landing" if str(outcome.get("mode", "")) in ["standoff", "support"] else "Battle result"  # (2026-11-05) a stand-off, the shore supported: no battle
		s.show_dialog(head, box, [["Continue", func(): s._next_step()]], 560)
		return
	s.show_dialog("Battle result", BattleScreen.result(s, snap, outcome, st, texts), [["Continue", func(): s._next_step()]], 900, true)


# -------------------------------------------------------------- summary ---

## The chronicle's layout, one section per turn after `seen`, newest first:
## the world's rows (the state's `chronicle`, else the world kinds of the
## kept `events`), then "Yours" (the viewer's own rows from `events`).
func _chronicle_box(seen: int) -> Control:
	var st: Dictionary = s.st
	var f: int = s.f
	var world := {}  # turn -> Array of rows
	var yours := {}
	var ch: Array = st.get("chronicle", [])
	var ch_turns := {}
	for e in ch:
		ch_turns[int(e["turn"])] = 1
	var turns := {}
	for e in ch:
		if int(e["turn"]) > seen and (not _involves(e, f) or int(e["turn"]) <= int(st["turn"]) - CTurn.KEEP_EVENTS_TURNS) and _event_seen(st, e):
			(world.get_or_add(int(e["turn"]), []) as Array).append(e)
			turns[int(e["turn"])] = 1
	for e in st["events"]:
		var t := int(e["turn"])
		if t <= seen or str(e["k"]) == "moves":
			continue
		if _involves(e, f):
			if event_text(e, f) != "":
				(yours.get_or_add(t, []) as Array).append(e)
				turns[t] = 1
		elif not ch_turns.has(t) and CRules.CHRONICLE_KINDS.has(str(e["k"])) and _event_seen(st, e):
			(world.get_or_add(t, []) as Array).append(e)
			turns[t] = 1
	var list: Array = turns.keys()
	list.sort()
	list.reverse()
	var box := Kit.vbox(6)
	for t in list:
		box.add_child(Kit.section(CData.date_text(int(t))))
		for e in world.get(t, []):
			var tx := event_text(e, -1)
			if tx != "":
				box.add_child(Kit.label(tx, Kit.FONT_SMALL, Kit.COL_DIM, true))
		if yours.has(t):
			if world.has(t):
				box.add_child(Kit.label("Yours", Kit.FONT_SMALL, Kit.COL_GOLD))
			for e in yours[t]:
				box.add_child(Kit.label(event_text(e, f), Kit.FONT, _event_color(e, f), true))
	return box


## Realm -> Chronicle: every turn the state still remembers.
func show_chronicle() -> void:
	var box := _chronicle_box(-1)
	if box.get_child_count() == 0:
		box.add_child(Kit.label("Nothing has happened yet.", Kit.FONT, Color.WHITE))
	else:
		box.add_child(Kit.label("The world's events are kept for 60 turns; yours for the last two.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	s.show_dialog("Chronicle", box, [["Close", Callable()]], 700, true)


## "What happened since you last played": the chronicle of the turns after `seen`.
func show_summary(seen: int, then: Callable = Callable()) -> void:
	var st: Dictionary = s.st
	var f: int = s.f
	var box := Kit.vbox(8)
	box.add_child(Kit.label("%s. Treasury %s." % [CData.date_text(int(st["turn"])), Kit.money(int(st["factions"][f]["treasury"]))], Kit.FONT, Kit.COL_GOLD))
	var notice := _standing_notice(seen, then)
	if notice != null:
		box.add_child(notice)
	var ch := _chronicle_box(seen)
	if ch.get_child_count() == 0:
		ch.add_child(Kit.label("A quiet season for you.", Kit.FONT, Color.WHITE))
	box.add_child(ch)
	var falls := 0
	for e in st["events"]:
		# (2026-11-12) The fallen cards: our armies lost after a battle or melted away, and the enemy armies we destroyed.
		if falls < 3 and int(e["turn"]) > seen and FallenCard.is_fall(e) and (int(e["f"]) == f or int(e.get("by", -2)) == f):
			box.add_child(FallenCard.make(e))
			falls += 1
	var nb := CTurn.pending_for(st, f).size()
	var rl := raids_on(st, f)
	for rd in rl:
		box.add_child(Kit.label(raid_text(st, rd), Kit.FONT, Kit.COL_BAD, true))
	if nb > 0:
		box.add_child(Kit.label("%d battle%s to resolve before planning." % [nb, "" if nb == 1 else "s"], Kit.FONT, Kit.COL_BAD))
	var cont := then
	if int(st["turn"]) == 0 and nb == 0 and not then.is_valid() and FactionBrief.due(st, f):
		cont = func(): show_brief()  # (2026-11-16) turn 1: the faction's sheet after the opening news (the West's start has the marque in it)
	if not rl.is_empty() and nb == 0:
		cont = func():
			if then.is_valid():
				then.call()
			raid_toast(rl)
	s.show_dialog("Since you last played: %s" % CData.faction_name(f), box, [["Continue", cont]], 640)


## (2026-11-19) The notice of what fell in others' regard of the player and in the player's repute (regard_notice.gd).
## Built once a turn per seat (the snapshot of regards it compares with is kept in the session, with "seen"); a story
## campaign and a campaign without regard (older formats) show nothing. The Diplomacy button opens the screen on the
## faction; its Close comes back to what the summary would do next (`then`).
func _standing_notice(seen: int, then: Callable) -> Control:
	var st: Dictionary = s.st
	var f: int = s.f
	if f < 0 or CStory.on(st) or not CDip.on(s.ps):
		return null
	var key := "%d:%d" % [f, int(st["turn"])]
	if str(_notice.get("key", "")) != key:
		var ses: Dictionary = s.data["session"] if s.get("data") != null and (s.data as Dictionary).has("session") else {}
		var hs: Dictionary = ses.get_or_add("regard_hist", {})
		var hist: Array = hs.get(str(f), [])
		var res := RegardNotice.build(s.ps, f, seen, hist)
		hist.append({"reg": RegardNotice.snapshot(s.ps, f), "turn": int(st["turn"])})
		while hist.size() > RegardNotice.HIST_MAX:
			hist.remove_at(0)
		hs[str(f)] = hist
		_notice = {"key": key, "res": res, "all": false}
	return RegardNotice.make(_notice["res"], _regard_why, _repute_why, func(g: int):
		show_diplomacy(g, func():
			if then.is_valid():
				then.call()
			else:
				s.close_dialog()), bool(_notice["all"]), func():
		_notice["all"] = true
		show_summary(seen, then))


## Enemy armies raiding faction f's regions (version 6: an army at war with
## it in the raiding stance on its land, CRules.raider): [[region, army
## id], ...] in region order. Nothing engages them by itself: the player
## attacks them (select an army, tap the raiders; or the raiders' Attack).
func raids_on(st: Dictionary, f: int) -> Array:
	var out: Array = []
	if f < 0 or not CState.grid_on(st):
		return out
	for r in CState.regions_of(st, f):
		if CRules.raider(st, r) < 0:
			continue
		for a in st["armies"]:
			if int(a["r"]) == r and CState.stance(a) == CData.ST_RAID and int(a["busy"]) == 0 and CState.at_war(st, int(a["f"]), f) \
					and FogView.army_seen(st, a):   # (fog: only raiders in sight)
				out.append([r, int(a["id"])])
				break
	return out


func raid_text(st: Dictionary, rd: Array) -> String:
	var a := CState.army(st, int(rd[1]))
	return "Raiders beside %s: %s takes %d%% of its income until you drive them off. Tap them to attack." % [
		CData.REGIONS[int(rd[0])]["city"], CData.faction_name(int(a["f"])) if not a.is_empty() else "the enemy", CData.RAID_PCT]


## A toast for the first raid of rl (raids_on): Show selects the raiders
## (their bar has Attack) and brings them into view.
func raid_toast(rl: Array) -> void:
	if rl.is_empty():
		return
	var r := int(rl[0][0])
	var id := int(rl[0][1])
	var more := "" if rl.size() == 1 else " (and %d more raid%s)" % [rl.size() - 1, "" if rl.size() == 2 else "s"]
	s.show_toast("Raiders beside %s%s: tap them to attack." % [CData.REGIONS[r]["city"], more], ["Show", func():
		s.focus_region(r)
		s.select_army(id)])


## Version 6: which army of the player can attack enemy army `id` this turn
## (it reaches a cell next to it, CRules.links_of; the one already ordered
## to attack it first, else the strongest): [army id, why not ("" when one
## can)].
func attacker_for(id: int) -> Array:
	var st: Dictionary = s.st
	var f: int = s.f
	var e := CState.army(st, id)
	if f < 0 or e.is_empty() or not CState.grid_on(st):
		return [-1, "Not now"]
	if not CState.at_war(st, f, int(e["f"])):
		return [-1, "You are not at war with %s" % CData.faction_name(int(e["f"]))]
	if CRules.inside(st, e):
		return [-1, "They are inside their walls: besiege the city"]
	var best := -1
	var best_s := -1
	for a in CState.armies_of(st, f):
		var aid := int(a["id"])
		var p6: Dictionary = s.plan6(aid)
		if not p6.is_empty() and int(p6["tgt"]) == id:
			return [aid, ""]
		if not (CRules.links_of(st, a, CRules.reach6(st, a))["attack"] as Array).has(id):
			continue
		var sv := CState.strength(a)
		if sv > best_s:
			best_s = sv
			best = aid
	return [best, "" if best >= 0 else "None of your armies reaches them this turn"]


## Order army `by` of the player to attack enemy army `id` (as tapping it
## with `by` selected) and select `by`.
func attack_with(by: int, id: int) -> void:
	var e := CState.army(s.st, id)
	if by < 0 or e.is_empty():
		return
	var p6: Dictionary = s.plan6(by)
	if p6.is_empty() or int(p6["tgt"]) != id:
		s.set_move6(by, CState.cell(e), id)
	s.select_army(by)


func show_intro() -> void:
	if CStory.on(s.st):
		return  # (a story campaign: the story opens itself)
	var f: int = s.f
	var box := Kit.vbox(8)
	box.add_child(Kit.label("%s. You lead %s." % [CData.date_text(int(s.st["turn"])), CData.faction_name(f)], Kit.FONT, Kit.COL_GOLD, true))
	var how := "Each turn: move your armies (tap an army, then a highlighted region; red regions mean a battle), build and recruit in your regions (tap a region), and End turn. Battles are resolved before the next turn: auto-resolve or fight them yourself."
	if CState.grid_on(s.ps):
		how = "Each turn: march your armies (tap an army, then the map), recruit into an army standing at one of your cities (its card) or raise a new army there (tap the city), build (tap the city), and End turn. Battles are resolved before the next turn: auto-resolve or fight them yourself."
	box.add_child(Kit.label(how, Kit.FONT, Color.WHITE, true))
	var p := CRules.victory_progress(s.st)
	var lose := "You lose if %s is destroyed." % ("either player" if (s.st["humans"] as Array).size() > 1 else "your faction")
	if not CRules._players_one_team(s.st):
		lose = "A team wins when its members together hold that; you lose if your whole team falls."
	var kc: Array[String] = []
	for kr in CData.KEY_CITIES:
		kc.append(str(CData.REGIONS[CData.region_index(str(kr))]["city"]))
	var kc_text := kc[0] if kc.size() == 1 else ", ".join(kc.slice(0, kc.size() - 1)) + " and " + kc[kc.size() - 1]
	box.add_child(Kit.label("Goal: hold %d regions including %d of %s. %s" % [
		int(p["need_regions"]), int(p["need_capitals"]), kc_text, lose], Kit.FONT, Color.WHITE, true))
	if CState.team_members(s.st, CState.team(s.st, f)).size() > 1:
		box.add_child(Kit.label("Your " + _team_names(s.st, f) + ".", Kit.FONT, Kit.COL_GOOD, true))
	if FactionBrief.due(s.st, f):
		s.show_dialog("A new campaign", box, [["Start", func(): show_brief()]], 600)  # (2026-11-16) then the sheet of how this nation plays
		return
	s.show_dialog("A new campaign", box, [["Start", Callable()]], 600)


## (2026-11-16) "How this nation plays": the faction's sheet (faction_brief.gd), a parchment of short rules, on turn 1 of a new
## campaign (once per device) and from the game menu. One button closes it; Diplomacy opens that screen. Phone portrait: one
## column; wide screens: two. Nothing but a view flag is recorded.
func show_brief() -> void:
	var f: int = s.f
	if not FactionBrief.has(f):
		return
	FactionBrief.mark_seen(f)
	var ink := Color(0.2, 0.12, 0.05)
	var vp: Vector2 = s._vp()
	var sheet := Kit.panel(Color(0.87, 0.79, 0.61), 12)
	sheet.name = "brief_sheet"
	var sb := sheet.get_theme_stylebox("panel").duplicate()
	if sb is StyleBoxFlat:
		(sb as StyleBoxFlat).border_color = Color(0.45, 0.3, 0.14)
		(sb as StyleBoxFlat).set_border_width_all(2)
		sheet.add_theme_stylebox_override("panel", sb)
	var col := Kit.vbox(8)
	sheet.add_child(col)
	var short: bool = vp.y < 500.0   # a phone held sideways: smaller type, the room for the buttons only
	var hd := Kit.label(FactionBrief.title(f), 18 if short else (22 if vp.x >= 500 else 19), ink, true)
	hd.name = "brief_title"
	hd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hd)
	var wide := vp.x > vp.y * 1.3
	var grid := GridContainer.new()
	grid.columns = 2 if wide else 1
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 4 if short else 8)
	grid.name = "brief_lines"
	col.add_child(grid)
	var diplo := false
	var fs := 13 if short else (15 if vp.x >= 500 else 14)
	for row in FactionBrief.lines(s.st, f):
		var l := Kit.icon_label(str(row[1]), str(row[0]), fs, ink, true)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size.x = 150
		grid.add_child(l)
		if str(row[2]) == "diplomacy":
			diplo = true
	var buttons: Array = []
	if diplo:
		Tips.mark("hint_trade")  # (the sheet says it: no toast after)
		buttons.append(["Diplomacy", func(): show_diplomacy()])
	buttons.append(["Understood", Callable()])
	s.show_dialog("", sheet, buttons, 860 if wide else 560, true)
	if short:
		s.dialog_scroll.set_meta("max_h", vp.y - 24.0 - 64.0)  # (no title bar: only the buttons under the sheet)
		s._fit_dialog()


## (2026-11-16) A human pirate won a port: the choice (csea.gd sack_choice) before the result is applied. The answer goes into
## the outcome ("sack" 1 or 2), which travels with it (online upload, apply_battle), so both clients apply the same result.
func ask_sack(bid: int, outcome: Dictionary, due: Dictionary, pre: int = 0) -> void:
	var r := int(due["r"])
	var city := str(CData.REGIONS[r]["city"])
	var o := int(due["owner"])
	var owner_name := ("%s's" % CData.faction_name(o)) if o >= 0 else "independent"
	var box := Kit.vbox(10)
	box.add_child(Kit.label("%s is yours to take. What will the Brethren do?" % city, Kit.FONT, Kit.COL_GOLD, true))
	var sack := Kit.icon_label("Sack: %d gold now (%d from the town, %d from its owner's purse). Its buildings fall a level and the town stays %s; your men sail home." % [
		int(due["gold"]), int(due["town"]), int(due["purse"]), owner_name], "assault", Kit.FONT, Color.WHITE, true)
	sack.name = "sack_text"
	box.add_child(sack)
	var hold := Kit.icon_label("Hold: %s is yours and pays you %d gold a turn. Its garrison starts at %d%%, and its works and recruits are lost. Others may come for it." % [
		city, int(due["income"]), int(due["gar"])], "barracks", Kit.FONT, Color.WHITE, true)
	hold.name = "hold_text"
	box.add_child(hold)
	var pick := func(v: int):
		var oc := outcome.duplicate()
		oc["sack"] = v
		s.close_dialog()
		s._apply_battle(bid, oc)
	if pre == 1 or pre == 2:
		# (2026-11-25) chosen on the attack card: preselected here (its button lit and focused), one tap confirms or changes it
		var pl := Kit.label("You chose to %s it before the battle." % ("sack" if pre == 1 else "hold"), Kit.FONT_SMALL, Kit.COL_GOLD, true)
		pl.name = "sack_pre"
		box.add_child(pl)
	s.show_dialog("Sack or hold", box, [["Sack", func(): pick.call(1)], ["Hold", func(): pick.call(2)]], 560)
	if pre == 1 or pre == 2:
		for b in s.dialog_buttons.get_children():
			if b is Button and (b as Button).text == ("Sack" if pre == 1 else "Hold"):
				(b as Button).add_theme_color_override("font_color", Kit.COL_GOLD)
				(b as Button).name = "sack_preselected"


## Fog of war: may the planner read of event e (CSight.event_seen)?
func _event_seen(st: Dictionary, e: Dictionary) -> bool:
	return FogView.event_seen(st, e)


func _involves(e: Dictionary, f: int) -> bool:
	for k in ["f", "from", "to", "a", "b", "o", "by", "with", "g", "vs"]:
		if e.has(k) and int(e[k]) == f and str(e["k"]) != "move_failed":
			return true
	if str(e["k"]) == "battle" or str(e["k"]) == "sea_battle":
		return (e["att"] as Array).has(f) or (e["def"] as Array).has(f)
	if str(e["k"]) == "captured" or str(e["k"]) == "fleet_taken":
		return int(e["f"]) == f or int(e["from"]) == f
	if str(e["k"]) in ["order_failed", "move_failed"]:
		return int(e["f"]) == f
	if str(e["k"]) in ["team_joined", "team_notice", "team_left", "flota", "flota_arrived", "storm", "storm_end", "storm_season", "storm_fore", "galleon_taken",
			"galleon_lost", "captain_fate", "captain_fame", "captain_rise", "flota_held"]:
		return true  # the teams, the flota, hurricanes and pirate captains are world news
	if str(e["k"]) == "storm_hit":
		for l in e["lost"]:
			if int(l[0]) == f:
				return true
		for pt in e["ports"]:
			if CState.owner(s.ps, int(pt[0])) == f:
				return true
		return false
	return str(e["k"]) in ["victory", "defeat"]


func _event_color(e: Dictionary, f: int) -> Color:
	match str(e["k"]):
		"battle":
			var won := (int(e["winner"]) == 0 and (e["att"] as Array).has(f)) or (int(e["winner"]) == 1 and (e["def"] as Array).has(f))
			return Kit.COL_GOOD if won else Kit.COL_BAD
		"captured":
			return Kit.COL_GOOD if int(e["f"]) == f else Kit.COL_BAD
		"sea_battle":
			var won2 := (int(e["won"]) == 0 and (e["att"] as Array).has(f)) or (int(e["won"]) == 1 and (e["def"] as Array).has(f))
			return Kit.COL_GOOD if won2 else Kit.COL_BAD
		"ship_built", "landed", "embarked", "fleet_waits":
			return Kit.COL_GOOD
		"blockade", "sack":
			return Kit.COL_GOOD if int(e["f"]) == f else (Kit.COL_BAD if int(e["from"]) == f else Kit.COL_GOLD)
		"lane_raided":
			return Kit.COL_GOOD if int(e["f"]) == f else (Kit.COL_BAD if int(e["from"]) == f or int(e["to"]) == f else Kit.COL_GOLD)
		"fleet_taken":
			return Kit.COL_GOOD if int(e["f"]) == f else Kit.COL_BAD
		"fleet_to_sea":
			return Kit.COL_GOLD
		"landing_contested":
			var mine := int(e["f"]) == f
			var hw := str(e.get("how", ""))
			if hw == "pending":
				return Kit.COL_GOLD
			return Kit.COL_GOOD if mine == (hw == "won" or hw == "withdrew" or hw == "stood_off" or hw == "supported" or hw == "support") else Kit.COL_BAD
		"shore_set", "shore_support":
			return Kit.COL_GOOD if int(e["f"]) == f else Kit.COL_GOLD
		"shore_inland":
			return Kit.COL_GOLD
		"flota", "flota_arrived", "marque", "marque_end", "blockade_end", "galleon_taken", "galleon_lost", "flota_held", "captain_rise", "captain_fame":
			return Kit.COL_GOLD
		"storm", "storm_hit", "storm_end", "storm_season", "storm_fore":
			return Color(1.0, 0.72, 0.5)
		"captain_fate":
			return Kit.COL_BAD if int(e["f"]) == f else (Kit.COL_GOOD if int(e.get("by", -1)) == f else Kit.COL_GOLD)
		"army_sunk", "fmove_failed", "canoes_sunk":
			return Kit.COL_BAD
		"shattered", "melted", "attrition":
			return Kit.COL_BAD if int(e["f"]) == f else (Kit.COL_GOOD if int(e.get("by", -2)) == f else Kit.COL_GOLD)
		"war", "destroyed", "debt", "eliminated", "defeat", "order_failed", "move_failed", "starving":
			return Kit.COL_BAD
		"team_notice", "team_left", "alliance_notice", "passage_end", "call", "call_sat_out":
			return Kit.COL_GOLD
		"alliance", "alliance_left", "passage", "gold_gift":
			return Kit.COL_GOOD if str(e["k"]) != "alliance_left" else Kit.COL_GOLD
		"regard", "repute":
			return Kit.COL_GOOD if int(e["d"]) > 0 else Kit.COL_BAD
		"trespass":
			return Kit.COL_BAD if int(e["f"]) == f else Kit.COL_GOLD
		"call_answered":
			return Kit.COL_GOOD if int(e["accept"]) != 0 else Kit.COL_BAD
		"team_joined":
			return Kit.COL_GOOD
		"siege":
			return Kit.COL_BAD if int(e["o"]) == f else Kit.COL_GOLD
		"siege_lifted":
			return Kit.COL_GOOD if int(e["o"]) == f else Kit.COL_DIM
		"peace", "trade", "built", "recruited", "grew", "victory", "gift", "gift_money", "ransom", "char_recruited", "retrained":
			return Kit.COL_GOOD
		"char_wounded", "char_captured":
			return Kit.COL_BAD if int(e["f"]) == f else Kit.COL_GOOD
		"gift_region":
			return Kit.COL_GOOD if int(e["to"]) == f else Kit.COL_GOLD
		"city_offer":
			return Kit.COL_GOLD
		"city_refused", "city_declined":
			return Kit.COL_BAD
	return Color.WHITE


func _names(list: Array) -> String:
	var out: Array[String] = []
	for f in list:
		out.append(CData.faction_name(int(f)))
	return " and ".join(out)


## "Losses 267 of 599 and 40 of 300 men."; a side that fielded no men (a
## garrison-only defence, no army rows) is "the garrison" instead of "0 of 0".
func _loss_text(e: Dictionary) -> String:
	var am := int(e["att_men"])
	var dm := int(e["def_men"])
	if am > 0 and dm > 0:
		return "Losses %d of %d and %d of %d men." % [int(e["att_lost"]), am, int(e["def_lost"]), dm]
	var win := int(e["winner"])
	if am == 0 and dm == 0:
		return "Losses: none counted."
	if dm == 0:
		return "Losses %d of %d; the garrison %s." % [int(e["att_lost"]), am, "fell" if win == 0 else "held"]
	return "Losses %d of %d; the attackers' losses are not recorded." % [int(e["def_lost"]), dm]


func event_text(e: Dictionary, f: int) -> String:
	var t := _event_text0(e, f)
	if t != "" and str(e["k"]) == "battle" and e.has("vet"):
		var vl := vet_lines(e, f)
		if vl != "":
			t += " " + vl
	return t


static func ordinal(n: int) -> String:
	return Traits.ordinal(n)


## (2026-11-12, rout losses) " It lost 140 men in the rout." for a retreat event with "rout" (and the units it disbanded);
## "" without.
static func rout_words(e: Dictionary) -> String:
	var n := int(e.get("rout", 0))
	var d := int(e.get("disb", 0))
	if n <= 0:
		return ""
	return " It lost %d men in the rout%s." % [n, "; %d %s too weak to stand disbanded" % [d, "unit" if d == 1 else "units"] if d > 0 else ""]


## (2026-11-12) A battle event's rout words: " The beaten side withdrew before real fighting." " The rout cost them 140
## men; 1 army was destroyed." ("" none).
static func battle_rout_words(e: Dictionary) -> String:
	var out := ""
	if int(e.get("early", 0)) != 0:
		out += " The beaten side withdrew before real fighting, and paid for it in the pursuit."
	var n := int(e.get("rout", 0))
	var k := int(e.get("shattered", 0))
	if n > 0:
		out += " The rout cost the beaten %d men." % n
	if k > 0:
		out += " %s destroyed." % ("1 army was" if k == 1 else "%d armies were" % k)
	return out


## (2026-11-12) The line of an army gone (event shattered, destroyed with "why", melted): game/campaign/fallen_card.gd.
static func army_lost_text(e: Dictionary) -> String:
	return FallenCard.army_lost_text(e)


## Veterancy (2026-11-06): faction f's levels gained and lost in battle event e (its "vet" rows [faction, army,
## unit key, nth of its type, level, was]): "The 2nd Musketeers earned a star: now Seasoned." "" none.
func vet_lines(e: Dictionary, f: int) -> String:
	var out: Array[String] = []
	for v in e.get("vet", []):
		if f >= 0 and int(v[0]) != f:
			continue
		out.append(Traits.vet_change_text(v, CData.unit_name(str(v[2]), int(v[0]))))
	return " ".join(out)


func _event_text0(e: Dictionary, f: int) -> String:
	var city := func(r): return str(CData.REGIONS[int(r)]["city"])
	match str(e["k"]):
		"retrained":
			if f >= 0 and int(e["f"]) != f:
				return ""
			return "%s: the %s %s retrained as %s." % [city.call(e["r"]), ordinal(int(e.get("nth", 1))),
				CData.unit_name(str(e["from"]), int(e["f"])), CData.unit_name(str(e["t"]), int(e["f"]))]
		"battle":
			var w := "the attackers won" if int(e["winner"]) == 0 else "the defenders held"
			var how := str(e["mode"]).replace("formula", "fought out of sight")
			var loss := _loss_text(e)
			match str(e.get("kind", "")):
				"assault":
					return "Assault on %s: %s stormed the walls of %s; %s (%s). %s%s" % [city.call(e["r"]), _names(e["att"]), _names(e["def"]),
						("the city was sacked" if int(e.get("sacked", 0)) != 0 else "the city fell") if int(e["winner"]) == 0 else "the walls held", how, loss,
						battle_rout_words(e)]
				"sally", "relief":
					return "%s %s: %s against the besiegers, %s; %s (%s). %s%s" % ["Sally from" if str(e["kind"]) == "sally" else "Relief of",
						city.call(e["r"]), _names(e["def"]), _names(e["att"]),
						"the siege goes on" if int(e["winner"]) == 0 else "the siege is broken", how, loss, battle_rout_words(e)]
				"field":
					return "Field battle in %s: %s attacked %s in the open; %s (%s). %s%s" % [CData.REGIONS[int(e["r"])]["name"],
						_names(e["att"]), _names(e["def"]), "the defenders fell back" if int(e["winner"]) == 0 else "the attackers fell back", how, loss,
						battle_rout_words(e)]
			if int(e.get("sacked", 0)) != 0:
				w = "the attackers won and sacked the town"
			return "Battle of %s: %s attacked %s; %s (%s). %s%s" % [city.call(e["r"]),
				_names(e["att"]), _names(e["def"]), w, how, loss, battle_rout_words(e)]
		"captured":
			if str(e.get("how", "")) == "surrendered":
				return "%s surrendered to %s (%s) after a siege." % [city.call(e["r"]), CData.faction_name(int(e["f"])), CData.faction_name(int(e["from"]))]
			if int(e.get("sea", 0)) > 0:
				return "%s took %s from %s with the troops it landed from the sea." % [CData.faction_name(int(e["f"])), city.call(e["r"]),
					CData.faction_name(int(e["from"]))]
			return "%s took %s from %s." % [CData.faction_name(int(e["f"])), city.call(e["r"]), CData.faction_name(int(e["from"]))]
		"siege":
			return "%s laid siege to %s (%s)." % [CData.faction_name(int(e["f"])), city.call(e["r"]), CData.faction_name(int(e["o"]))]
		"siege_lifted":
			return "The siege of %s by %s was lifted%s." % [city.call(e["r"]), CData.faction_name(int(e["f"])),
				": the besiegers marched away" if str(e.get("why", "")) == "left" else ""]
		"starving":
			if f >= 0 and int(e["f"]) != f and int(e["by"]) != f:
				return ""
			return "%s is starving under siege: garrison at %d%%." % [city.call(e["r"]), int(e["gar"])]
		"intercepted":
			if int(e["f"]) != f and int(e["by"]) != f:
				return ""
			if e.has("x"):
				return "A %s army ran into %s's army in %s: a battle." % [CData.FACTIONS[int(e["f"])]["adj"],
					CData.faction_name(int(e["by"])), CData.REGIONS[int(e["r"])]["name"]]
			return "A %s army marching through %s was stopped by %s's army in the field." % [CData.FACTIONS[int(e["f"])]["adj"],
				CData.REGIONS[int(e["r"])]["name"], CData.faction_name(int(e["by"]))]
		"retreat":
			var rhow := str(e.get("how", ""))
			var radj: String = CData.FACTIONS[int(e["f"])]["adj"]
			var rname: String = CData.REGIONS[maxi(int(e["to"]), 0)]["name"]
			var rrout := rout_words(e)
			if rhow == "fleet":
				return "A %s army re-embarked on its fleet off %s: no ground to fall back on overland.%s" % [radj, rname, rrout]
			if rhow == "held":
				return "A %s army held its ground in %s: nowhere to fall back overland.%s" % [radj, rname, rrout]
			if rhow == "home":
				return "A %s army left lands at peace and went home to %s." % [radj, rname]
			if rhow != "":
				return "A %s army fell back to %s.%s" % [radj, rname, rrout]
			if e.has("x"):
				return "A %s army fell back in %s." % [CData.FACTIONS[int(e["f"])]["adj"], CData.REGIONS[maxi(int(e["to"]), 0)]["name"]]
			return "A %s army fell back from %s to %s." % [CData.FACTIONS[int(e["f"])]["adj"], city.call(e["r"]), city.call(e["to"])]
		"position_fixed":
			if f >= 0 and int(e["f"]) != f:
				return ""
			return "A %s army's position was corrected to %s, where it stands (was %s)." % [CData.FACTIONS[int(e["f"])]["adj"],
				CData.REGIONS[int(e["r"])]["name"], CData.REGIONS[maxi(int(e["was"]), 0)]["name"]]
		"fleet_fixed":
			if f >= 0 and int(e["f"]) != f:
				return ""
			return "The %s Fleet's position was corrected to the waters off %s%s." % [ordinal(int(e["nth"])), CData.REGIONS[int(e["near"])]["city"],
				" (its voyage was dropped)" if int(e.get("dropped", 0)) != 0 else ""]
		"march_dropped":
			if f >= 0 and int(e["f"]) != f:
				return ""
			return "A %s army's march was dropped: its destination is no longer dry land." % CData.FACTIONS[int(e["f"])]["adj"]
		"destroyed":
			if e.has("why"):
				return army_lost_text(e)  # (2026-11-12, version 10: its general named)
			return "A %s army of %d men was destroyed at %s with nowhere to retreat." % [CData.FACTIONS[int(e["f"])]["adj"], int(e["men"]), city.call(e["r"])]
		"shattered", "melted":
			return army_lost_text(e)
		"attrition":
			if f >= 0 and int(e["f"]) != f:
				return ""
			return "A %s army lost %d men with no land left to hold (%d left): retake a town to stop it." % [CData.FACTIONS[int(e["f"])]["adj"],
				int(e["men"]), int(e["left"])]
		"war":
			var wwhy := str(e.get("why", ""))
			if wwhy == "trespass":
				return "%s declares war on %s: their armies trespassed in its land." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"]))]
			if wwhy == "called":
				return "%s declared war on %s, answering an ally's call to arms." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"]))]
			return "%s declared war on %s." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"]))]
		"regard":
			# Only what moves another faction's regard of us, and only the larger moves (the log on the Diplomacy screen has the rest);
			# (2026-11-02) a call to arms kept always says so, with its reason.
			if f < 0 or int(e["b"]) != f:
				return ""
			var gn := CData.faction_name(int(e["a"]))
			var vn := CData.faction_name(int(e.get("vs", -1))) if int(e.get("vs", -1)) >= 0 else "the enemy"
			match str(e["why"]):
				"kept_faith":
					return "Kept faith with %s against %s: their regard of you %+d." % [gn, vn, int(e["d"])]
				"took_from_enemy":
					return "Took %s from %s, %s's enemy: %s's regard of you %+d." % [city.call(e["r"]) if int(e.get("r", -1)) >= 0 else "a city",
						vn, gn, gn, int(e["d"])]
				"won_vs_enemy":
					return "Beat %s, %s's enemy, in battle: %s's regard of you %+d." % [vn, gn, gn, int(e["d"])]
			if absi(int(e["d"])) < 5:
				return ""
			return "%s's regard of you: %+d (%s)." % [CData.faction_name(int(e["a"])), int(e["d"]), _regard_why(str(e["why"]))]
		"repute":
			if f < 0 or int(e["f"]) != f:
				return ""
			if str(e["why"]) == "kept_faith" and int(e.get("with", -1)) >= 0:
				return "Your repute: %+d (kept faith with %s)." % [int(e["d"]), CData.faction_name(int(e["with"]))]
			return "Your repute: %+d (%s)." % [int(e["d"]), _repute_why(str(e["why"]))]
		"alliance":
			return "%s and %s signed an alliance." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"]))]
		"alliance_notice":
			return "%s gave notice of leaving its alliance with %s: in %d turns they only trade." % [CData.faction_name(int(e["f"])), CData.faction_name(int(e["with"])), int(e["turns"])]
		"alliance_left":
			return "The alliance of %s and %s is over%s." % [CData.faction_name(int(e["f"])), CData.faction_name(int(e["with"])),
				" (%s sat out the war)" % CData.faction_name(int(e["with"])) if str(e.get("why", "")) == "sat_out" else ""]
		"passage":
			return "%s lets %s's armies cross its land until turn %d." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"])), int(e["until"])]
		"passage_end":
			return "%s's passage through %s's land has ended." % [CData.faction_name(int(e["b"])), CData.faction_name(int(e["a"]))]
		"gold_gift":
			return "%s gave %s %d gold%s." % [CData.faction_name(int(e["from"])), CData.faction_name(int(e["to"])), int(e["gold"]),
				" (regard +%d)" % int(e["d"]) if int(e["d"]) > 0 else " (their regard is at the gift cap)"]
		"trespass":
			if f < 0:
				return ""
			if int(e["f"]) == f:
				return "Your %s trespassed in %s's land: its regard of you falls (%d)." % ["army" if int(e["armies"]) == 1 else "%d armies" % int(e["armies"]), CData.faction_name(int(e["g"])), CDip.REG_TRESPASS * int(e["armies"])]
			return "%s's %s trespassed in your land." % [CData.faction_name(int(e["f"])), "army" if int(e["armies"]) == 1 else "%d armies" % int(e["armies"])]
		"call":
			if f < 0:
				return ""
			return "%s calls %s to arms against %s." % [CData.faction_name(int(e["from"])), CData.faction_name(int(e["to"])), CData.faction_name(int(e["vs"]))]
		"call_answered":
			if int(e["accept"]) != 0:
				return "%s answered %s's call and went to war on %s." % [CData.faction_name(int(e["to"])), CData.faction_name(int(e["from"])), CData.faction_name(int(e["vs"]))]
			return "%s refused %s's call to arms against %s." % [CData.faction_name(int(e["to"])), CData.faction_name(int(e["from"])), CData.faction_name(int(e["vs"]))]
		"call_sat_out":
			return "%s sat out %s's war on %s." % [CData.faction_name(int(e["to"])), CData.faction_name(int(e["from"])), CData.faction_name(int(e["vs"]))]
		"peace":
			return "%s and %s made peace." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"]))]
		"trade":
			return "%s and %s agreed to trade." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"]))]
		"trade_end":
			return "%s and %s stopped trading." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"]))]
		"refused":
			return "%s refused %s from %s." % [CData.faction_name(int(e["from"])), _what(str(e["what"])), CData.faction_name(int(e["to"]))]
		"proposal":
			return "%s offers %s (answer in Diplomacy this turn)." % [CData.faction_name(int(e["from"])), _what(str(e["what"]))]
		"built":
			if int(e["f"]) != f:
				return ""
			return "%s: %s %d completed." % [city.call(e["r"]), CData.chain_name(int(e["chain"]), f), int(e["level"])]
		"recruited":
			if int(e["f"]) != f:
				return ""
			var names: Array[String] = []
			for k in e["units"]:
				names.append(CData.unit_name(str(k), int(e["f"])))
			return "%s: recruited %s." % [city.call(e["r"]), ", ".join(names)]
		"char_recruited":
			if int(e["f"]) != f:
				return ""
			return "%s: %s %s joined you." % [city.call(e["r"]), CChars.display(str(e["kind"])), str(e["name"])]
		"char_wounded":
			var who := "%s %s" % [CChars.display(str(e["kind"])), str(e["name"])]
			if int(e["f"]) == f:
				return "%s fell in battle and is wounded for %d turns." % [who, int(e["turns"])]
			return "%s of %s fell in battle." % [who, CData.faction_name(int(e["f"]))]
		"char_captured":
			var who2 := "%s %s" % [CChars.display(str(e["kind"])), str(e["name"])]
			if int(e["f"]) == f:
				return "%s was left in %s and has been captured." % [who2, city.call(e["r"])]
			return "%s of %s was captured at %s." % [who2, CData.faction_name(int(e["f"])), city.call(e["r"])]
		"ransom":
			if int(e["f"]) != f:
				return ""
			return "Ransom for %d prisoners: %d gold." % [int(e["men"]), int(e["gold"])]
		"gift":
			var n := int(e["n"])
			if int(e["to"]) == f:
				return "%s gave you %d unit%s at %s." % [CData.faction_name(int(e["f"])), n, "" if n == 1 else "s", city.call(e["r"])]
			if int(e["f"]) == f:
				return "You gave %s %d unit%s at %s." % [CData.faction_name(int(e["to"])), n, "" if n == 1 else "s", city.call(e["r"])]
			return ""
		"gift_region", "gift_money", "city_offer", "city_refused", "city_declined":
			return _gift_text(e, f)
		"grew":
			if int(e["f"]) != f:
				return ""
			return "%s grew into a %s." % [city.call(e["r"]), CData.LEVEL_NAMES[int(e["level"])].to_lower()]
		"debt":
			if int(e["f"]) != f:
				return ""
			return "The treasury is empty (%d): men deserted." % int(e["treasury"])
		"eliminated":
			if str(e.get("how", "")) == "melted":
				return "%s's last army has melted away: %s is eliminated." % [CData.faction_name(int(e["f"])), CData.faction_name(int(e["f"]))]
			return "%s has been destroyed." % CData.faction_name(int(e["f"]))
		"order_failed":
			if int(e["f"]) != f:
				return ""
			return "An order could not be carried out: %s." % str(e["why"])
		"move_failed":
			if int(e["f"]) != f:
				return ""
			if str(e["why"]) == "mustering":
				return "An army taking recruits stayed to muster them this turn; a stored march goes on next turn."
			if int(e["to"]) < 0:
				return "An army could not move: %s." % str(e["why"])
			return "An army could not move to %s: %s." % [city.call(e["to"]), str(e["why"])]
		"victory":
			if e.has("team"):
				return "Victory! %s won." % _team_of_event(int(e["team"]), int(e["f"]))
			return "Victory!"
		"defeat":
			if e.has("team"):
				return "%s won: the campaign is lost." % _team_of_event(int(e["team"]), int(e["f"]))
			return "%s has fallen: the campaign is lost." % CData.faction_name(int(e["f"]))
		"team_notice":
			return "%s gave notice of leaving Team %d: in %d turns it is on its own." % [CData.faction_name(int(e["f"])), int(e["team"]) + 1, int(e["turns"])]
		"team_left":
			return "%s left Team %d and is at peace with %s." % [CData.faction_name(int(e["f"])), int(e["team"]) + 1, _names(e["mates"])]
		"team_joined":
			return "%s and %s joined their teams: %s now on Team %d." % [CData.faction_name(int(e["from"])), CData.faction_name(int(e["to"])),
				_names(e["members"]) + (" are" if (e["members"] as Array).size() > 1 else " is"), int(e["team"]) + 1]
		"sea_battle":
			return sea_battle_text(e)
		"sea_pending":
			return "Sea battle %s: %s against %s, to be fought or auto-resolved." % [sea_place(int(e["x"]), int(e["y"])),
				CData.faction_name(int(e["f"])), CData.faction_name(int(e["to"]))]
		"ship_built":
			return "A %s was launched at %s." % [str(CData.ship_row(str(e["ship"])).get("name", e["ship"])).to_lower(), city.call(e["r"])]
		"embarked":
			return "An army went aboard ship at %s." % city.call(e["r"])
		"fleet_waits":
			if int(e["f"]) != f:
				return ""
			return "A fleet of ours waits for an army marching to board it, then sails."
		"landed":
			return landed_text(e, f)
		"landing_contested":
			return landing_contested_text(e, f)
		"shore_set", "shore_support", "shore_inland":
			return shore_text(e, f)
		"fleet_to_sea":
			var whose := "Your fleet" if int(e["f"]) == f else "A %s fleet" % CData.FACTIONS[int(e["f"])]["adj"]
			var aboard := " with %d unit%s aboard" % [int(e["units"]), "" if int(e["units"]) == 1 else "s"] if int(e.get("units", 0)) > 0 else ""
			return "%s at %s (%d ship%s%s) put to sea when the town fell to %s." % [whose, city.call(e["r"]), int(e["ships"]),
				"" if int(e["ships"]) == 1 else "s", aboard, CData.faction_name(int(e["by"]))]
		"canoes_sunk":
			return "A %s army of %d men afloat was caught by %s's fleet and lost." % [CData.FACTIONS[int(e["f"])]["adj"], int(e["men"]), CData.faction_name(int(e["by"]))]
		"army_sunk":
			return "%s army of %d units went down with its ships." % [CData.FACTIONS[int(e["f"])]["adj"], int(e["units"])]
		"fmove_failed":
			return "A fleet could not sail: %s." % str(e["why"])
		"blockade":
			return "%s blockades %s (%s): its sea trade is cut." % [CData.faction_name(int(e["f"])), city.call(e["r"]), CData.faction_name(int(e["from"]))]
		"lane_raided":
			var lname := "%s - %s" % [city.call(e["ra"]), city.call(e["rb"])]
			if f >= 0 and (int(e["from"]) == f or int(e["to"]) == f):
				return "Our trade on the %s lane was raided by %s (%d gold)." % [lname, CData.faction_name(int(e["f"])), int(e["gold"])]
			if f >= 0 and int(e["f"]) == f:
				return "Our raiders cut the %s lane: %d gold, %d to us." % [lname, int(e["gold"]), int(e["take"])]
			return "%s raids the %s lane (%d gold)." % [CData.faction_name(int(e["f"])), lname, int(e["gold"])]
		"blockade_end":
			if f >= 0 and int(e["f"]) != f and int(e["from"]) != f:
				return ""
			return "The blockade of %s by %s is over." % [city.call(e["r"]), CData.faction_name(int(e["f"]))]
		"flota":
			var parts: Array[String] = []
			for pt in e["parts"]:
				parts.append("%d galleon%s at %s" % [int(pt[1]), "" if int(pt[1]) == 1 else "s", city.call(pt[0])])
			return "The flota gathers: %s, with the silver of the Indies, to meet at %s and sail for Spain." % [", ".join(parts),
				str(CData.REGIONS[CData.region_index(str(CData.ship_const("FLOTA_MEET", "havana")))]["city"])]
		"flota_arrived":
			var pays: Array[String] = []
			for pg in e["gold"]:
				pays.append("%s %d" % [CData.faction_name(int(pg[0])), int(pg[1])])
			return "The flota reached the open Atlantic: gold for %s." % (", ".join(pays) if not pays.is_empty() else "nobody")
		"sack":
			return "%s sacked %s%s: %d gold taken, %d building%s wrecked; the town stays %s." % [CData.faction_name(int(e["f"])), city.call(e["r"]),
				" (%s)" % CData.faction_name(int(e["from"])) if int(e["from"]) >= 0 else "", int(e["gold"]), int(e["buildings"]),
				"" if int(e["buildings"]) == 1 else "s", "independent" if int(e["from"]) < 0 else CData.FACTIONS[int(e["from"])]["adj"]]
		"fleet_taken":
			return "%s took the %d ship%s docked at %s (%s) as prizes when the city fell%s." % [CData.faction_name(int(e["f"])), int(e["ships"]),
				"" if int(e["ships"]) == 1 else "s", city.call(e["r"]), CData.faction_name(int(e["from"])),
				": enemy ships lay all round the harbour and they could not get out" if str(e.get("why", "")) == "penned" else ""]
		"marque":
			return "%s granted %s a letter of marque for %d turns: they keep the peace and plunder its enemies." % [
				CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"])), int(e["until"]) - int(e["turn"])]
		"marque_end":
			return "The letter of marque from %s to %s %s." % [CData.faction_name(int(e["a"])), CData.faction_name(int(e["b"])),
				"lapsed" if str(e["why"]) == "lapsed" else "is broken"]
		"storm", "storm_hit", "storm_end", "storm_season", "storm_fore", "flota_held":
			return storm_text(e)
		"captain_rise", "captain_fame", "captain_fate", "galleon_taken", "galleon_lost":
			return captain_text(e)
		"story":
			return story_text(e)
	return ""


## (2026-11-02) "Tierra Firme landed 7 units at Bluefields Lagoon from the sea (two Tierra Firme galleons and a Tierra
## Firme frigate)." An event of the old shape (no "n"): "An army landed in X."
func landed_text(e: Dictionary, _f: int) -> String:
	var rn := str(CData.REGIONS[int(e["r"])]["name"]) if int(e["r"]) >= 0 else ""
	if not e.has("n"):
		return "An army landed in %s." % rn if rn != "" else "An army landed."
	var ships: Array = []
	for k in e.get("ships", []):
		ships.append([int(e["f"]), str(k)])
	var fleet := ships_list(ships)
	if str(e.get("cap", "")) != "":
		fleet = "%s under %s" % [fleet, str(e["cap"])]
	var n := int(e["n"])
	return "%s landed %d unit%s %s from the sea%s." % [CData.faction_name(int(e["f"])), n, "" if n == 1 else "s",
		"at " + rn if rn != "" else "on the coast", " (%s)" % fleet if fleet != "" else ""]


## (2026-11-02) A contested landing: the fleets in the port came out, stayed in, won or lost.
func landing_contested_text(e: Dictionary, _f: int) -> String:
	var rn := str(CData.REGIONS[int(e["r"])]["name"]) if int(e.get("r", -1)) >= 0 else "the coast"
	var who := CData.faction_name(int(e["f"]))
	var dfn := CData.faction_name(int(e["to"])) if e.has("to") and int(e["to"]) >= 0 else "the defenders"
	match str(e.get("how", "")):
		"withdrew":
			return "%s's ships in port at %s stayed behind the mole: %s landed unopposed." % [dfn, rn, who]
		"stood_off":
			return "%s's ships at %s stood off and let the landing go: %s put the troops ashore unopposed." % [dfn, rn, who]
		"supported", "support":
			return "%s's ships at %s let the landing go to support the shore: %s put the troops ashore, and the ships will fight in the battle for the town." % [dfn, rn, who]
		"pending":
			return "%s tried to land at %s; %s's ships came out to meet them: the landing waits on the sea battle." % [who, rn, dfn]
		"won":
			return "%s beat %s's ships off %s and put the troops ashore." % [who, dfn, rn]
		"lost":
			return "%s's ships beat off %s's landing at %s." % [dfn, who, rn]
	return ""


## (2026-11-05) Support the shore: a fleet set to support the battle for a port town (shore_set), its part in that
## battle (shore_support), or a battle there fought away from the water (shore_inland). Shown to the fleet's own
## faction; a supporting fleet's battle is told to everyone.
func shore_text(e: Dictionary, f: int) -> String:
	var rn := str(CData.REGIONS[int(e["r"])]["city"]) if int(e.get("r", -1)) >= 0 else "the coast"
	var mine := int(e["f"]) == f
	var whose := "Your fleet" if mine else "%s's fleet" % CData.faction_name(int(e["f"]))
	match str(e["k"]):
		"shore_set":
			return "%s lies off %s to support the shore in the battle for it (this turn and next)." % [whose, rn] if mine else ""
		"shore_inland":
			return "%s off %s could not join the battle there: it was fought away from the water." % [whose, rn] if mine else ""
		"shore_support":
			if int(e.get("none", 0)) != 0:
				return "%s off %s could not join the battle: the town's map has no water for the ships." % [whose, rn]
			var line := "%s at %s supported the shore: %d men landed, %d lost, the guns fired %d time%s" % [whose, rn,
				int(e["landed"]), int(e["lost"]), int(e["fired"]), "" if int(e["fired"]) == 1 else "s"]
			if int(e.get("silenced", 0)) > 0:
				line += "; %d ship%s silenced" % [int(e["silenced"]), "" if int(e["silenced"]) == 1 else "s"]
			return line + "."
	return ""


## (A story campaign, campaign/cstory.gd) a story event in the chronicle.
func story_text(e: Dictionary) -> String:
	var st: Dictionary = s.st
	if not CStory.on(st):
		return ""
	var id := str(e.get("e", ""))
	if id == "raid":
		return "%s landed troops to storm %s." % [CData.faction_name(int(e["f"])), CData.REGIONS[int(e["r"])]["city"]]
	if id.begins_with("join_"):
		return "Le Boucher's ships now sail with %s." % CData.faction_name(int(e["f"]))
	return str(CStory.event_def(st, id).get("chron", ""))


# ------------------------------------------- hurricanes, captains (N2b) ---

const _WORDS: Array[String] = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]


static func count_word(n: int) -> String:
	return _WORDS[n] if n >= 0 and n < _WORDS.size() else str(n)


## "six Spanish galleons and an English sloop" from [[faction, ship key, ...]].
static func ships_list(lost: Array) -> String:
	var groups: Array = []  # [faction, key, n]
	for l in lost:
		var done := false
		for g in groups:
			if int(g[0]) == int(l[0]) and str(g[1]) == str(l[1]):
				g[2] = int(g[2]) + 1
				done = true
		if not done:
			groups.append([int(l[0]), str(l[1]), 1])
	var parts: Array[String] = []
	for g in groups:
		var nm := str(CData.ship_row(str(g[1])).get("name", g[1])).to_lower()
		var adj := str(CData.FACTIONS[int(g[0])]["adj"]) if int(g[0]) >= 0 else ""
		if int(g[2]) == 1:
			parts.append("%s %s %s" % ["an" if "aeiou".contains(adj.substr(0, 1).to_lower()) else "a", adj, nm])
		else:
			var pl := nm.replace("ship of the line", "ships of the line") if nm.contains("of the line") else nm + "s"
			parts.append("%s %s %s" % [count_word(int(g[2])), adj, pl])
	if parts.size() <= 1:
		return "".join(parts)
	return ", ".join(parts.slice(0, parts.size() - 1)) + " and " + parts[-1]


## Hurricane chronicle lines (storm formed, struck, blew out; the flota held).
func storm_text(e: Dictionary) -> String:
	var title := "the %s hurricane of %d" % [str(e.get("nm", "")), int(e.get("yr", 0))]
	match str(e["k"]):
		"storm":
			return "A hurricane is brewing east of the Windward Islands: %s. Next turn it passes %s (the shaded band on the map); ships in port ride it out best." % [
				title, sea_place(int(e.get("x1", e["x"])), int(e.get("y1", e["y"])))]
		"storm_season":
			return "The season of storms has begun."
		"storm_fore":
			return "The %s lies %s; next turn it passes %s." % [title.substr(4), sea_place(int(e["x"]), int(e["y"])), sea_place(int(e["x1"]), int(e["y1"]))]
		"storm_hit":
			var bits: Array[String] = []
			if not (e["lost"] as Array).is_empty():
				bits.append("sank %s" % ships_list(e["lost"]))
			var pn: Array[String] = []
			for pt in e["ports"]:
				pn.append(str(CData.REGIONS[int(pt[0])]["city"]))
			if not pn.is_empty():
				bits.append("battered %s" % ", ".join(pn))
			if int(e["men"]) > 0:
				bits.append("cost armies ashore %d men" % int(e["men"]))
			if bits.is_empty():
				bits.append("passed over %d ship%s without sinking one" % [int(e["ships"]), "" if int(e["ships"]) == 1 else "s"])
			return "%s %s: it %s." % ["The " + title.substr(4), sea_place(int(e["x1"]), int(e["y1"])), ", ".join(bits)]
		"storm_end":
			var lost: Array = e["lost"]
			var where := sea_place(int(e["x"]), int(e["y"]))
			if not lost.is_empty():
				where = sea_place(int(lost[0][2]), int(lost[0][3]))
			var t := "The %s %s %s" % [title.substr(4), "wrecked " + ships_list(lost) if not lost.is_empty() else "blew itself out", where]
			var more: Array[String] = []
			if int(e["ports"]) > 0:
				more.append("%s port%s battered" % [count_word(int(e["ports"])), "" if int(e["ports"]) == 1 else "s"])
			if int(e["men"]) > 0:
				more.append("%d men lost ashore" % int(e["men"]))
			if int(e.get("gold", 0)) > 0:
				more.append("%d in silver on the sea floor" % int(e["gold"]))
			return t + ("; " + ", ".join(more) if not more.is_empty() else "") + "."
		"flota_held":
			return "The flota waits out a hurricane at %s." % str(CData.REGIONS[maxi(int(e["r"]), 0)]["city"])
	return ""


## "the San José", but "La Bruja de Plata" (a name with its own article).
static func galleon_title(nm: String) -> String:
	return nm if nm.begins_with("La ") or nm.begins_with("El ") else "the " + nm


## Notorious captains and named galleons in the chronicle.
func captain_text(e: Dictionary) -> String:
	var fname := CData.faction_name(int(e["f"])) if int(e.get("f", -1)) >= 0 else "nobody"
	match str(e["k"]):
		"captain_rise":
			return "A new captain hoists the black flag for %s: %s." % [fname, str(e["nm"])]
		"captain_fame":
			match int(e["tier"]):
				1:
					return "%s is a name men know in every tavern from Tortuga to Port Royal (fame %d)." % [str(e["nm"]), int(e["fame"])]
				2:
					return "%s is feared across the Main: crews strike their colours at the sight of that flag (fame %d)." % [str(e["nm"]), int(e["fame"])]
			return "%s is a legend: the havens fill with men who want to sail under that flag (fame %d)." % [str(e["nm"]), int(e["fame"])]
		"captain_fate":
			var by := CData.faction_name(int(e["by"])) if int(e.get("by", -1)) >= 0 else ""
			var where := sea_place(int(e["x"]), int(e["y"]))
			var t := ""
			match str(e["how"]):
				"killed":
					t = "%s of %s was killed in a sea fight %s%s." % [str(e["nm"]), fname, where, " against " + by if by != "" else ""]
				"hanged":
					var at := " at %s" % CData.REGIONS[int(e["r"])]["city"] if int(e.get("r", -1)) >= 0 else ""
					if int(e.get("r", -1)) == CData.region_index(str(CData.ship_const("HANG_PORT", ""))):
						at = " at Gallows Point, Port Royal"
					t = "%s of %s was taken %s by %s and hanged%s." % [str(e["nm"]), fname, where, by, at]
				"ransomed":
					t = "%s of %s was taken %s by %s and ransomed for %d gold." % [str(e["nm"]), fname, where, by, int(e.get("gold", 0))]
				"drowned":
					t = "%s of %s went down with the ship in a hurricane %s." % [str(e["nm"]), fname, where]
				_:
					t = "%s of %s lost the fleet %s but escaped ashore to sail again." % [str(e["nm"]), fname, where]
			if int(e.get("bounty", 0)) > 0:
				t += " %s collects a bounty of %d gold." % [by, int(e["bounty"])]
			return t
		"galleon_taken":
			var who := "%s and %s" % [str(e["capt"]), fname] if e.has("capt") else fname
			return "Treasure! %s took %s %s: %d in silver%s." % [who, galleon_title(str(e["nm"])),
				sea_place(int(e["x"]), int(e["y"])) if int(e["x"]) >= 0 else "at sea", int(e["g"]),
				", the capitana of the flota" if int(e.get("cap", 0)) != 0 else ""]
		"galleon_lost":
			var gt := galleon_title(str(e["nm"]))
			var nm := gt.substr(0, 1).to_upper() + gt.substr(1) if str(e["nm"]) != "" else "A treasure ship"
			return "%s went down %s%s with %d in silver: a wreck marks the spot." % [nm, sea_place(int(e["x"]), int(e["y"])),
				" in a hurricane" if str(e["why"]) == "storm" else "", int(e["g"])]
	return ""


## Where a sea cell is: "off <the nearest settlement>".
func sea_place(x: int, y: int) -> String:
	var c := CGrid.at(x, y)
	var best := 0
	var bd := 1 << 30
	for r in CData.region_count():
		var d := CGrid.d2(c, CGrid.site(r))
		if d < bd:
			bd = d
			best = r
	return "off %s" % CData.REGIONS[best]["city"]


## A sea battle's report (auto-resolved: the result screen and the chronicle).
func sea_battle_text(e: Dictionary) -> String:
	var won := int(e["won"])
	var lines: Array[String] = []
	var sunk_n := 0
	var taken_n := 0
	for l in e["lost"]:
		if int(l[2]) == 1:
			taken_n += 1
		else:
			sunk_n += 1
	var t := "Sea battle %s: %s attacked %s; %s won." % [sea_place(int(e["x"]), int(e["y"])), _names(e["att"]), _names(e["def"]),
		_names(e["att"]) if won == 0 else _names(e["def"])]
	lines.append(t)
	if sunk_n + taken_n > 0:
		var parts: Array[String] = []
		for l in e["lost"]:
			parts.append("%s %s %s" % [CData.FACTIONS[int(l[0])]["adj"], str(CData.ship_row(str(l[1])).get("name", l[1])).to_lower(),
				"taken" if int(l[2]) == 1 else "sunk"])
		lines.append("Ships lost: %s." % ", ".join(parts))
	else:
		lines.append("No ship was lost.")
	var units := 0
	for x in e["sunk"]:
		units += int(x[2])
	if units > 0:
		lines.append("%d unit%s drowned with the transports." % [units, "" if units == 1 else "s"])
	if int(e.get("treasure", 0)) > 0:
		lines.append("%d treasure galleon%s of the flota taken!" % [int(e["treasure"]), "" if int(e["treasure"]) == 1 else "s"])
	if int(e.get("gold", 0)) > 0:
		lines.append("Prize money: %d gold." % int(e["gold"]))
	if int(e.get("fought", 0)) != 0:
		lines.append("(Fought%s.)" % (", the captain left the fight" if int(e.get("forfeit", 0)) != 0 else ""))
	else:
		lines.append("(Auto-resolved.)")
	return " ".join(lines)


# ----------------------------------------------------------- objectives ---

## The viewing player's faction (the realm shown), -1 if none.
func _me() -> int:
	if s.f >= 0:
		return s.f
	var hs: Array = s.st["humans"]
	return int(hs[0]) if not hs.is_empty() else -1


## "Team 2 (Rome, Carthage)" for a winning team: its members now, or just
## faction f when the team has since changed.
func _team_of_event(t: int, f: int) -> String:
	var names: Array[String] = []
	for m in CState.team_members(s.st, t):
		names.append(CData.faction_name(int(m)))
	if names.is_empty():
		names.append(CData.faction_name(f))
	return "Team %d (%s)" % [t + 1, ", ".join(names)]


func show_objectives() -> void:
	s.tutorial.note("goals")
	var st: Dictionary = s.ps
	var me := _me()
	var team_names := ""
	var p := CRules.victory_progress(st)
	if me >= 0 and CState.team_members(st, CState.team(st, me)).size() > 1:
		p = CRules.victory_progress(st, CState.team(st, me))
		team_names = ", ".join(_member_names(st, me))
	var box := Kit.vbox(8)
	box.add_child(Kit.label("Win together%s: hold %d regions (%s hold %d) including %d of the five great cities (%s hold %d)." % [
		" (" + team_names + ")" if team_names != "" else "", int(p["need_regions"]), "your team holds" if team_names != "" else "you hold", int(p["regions"]),
		int(p["need_capitals"]), "your team holds" if team_names != "" else "you hold", int(p["capitals"])], Kit.FONT, Color.WHITE, true))
	if team_names != "":
		box.add_child(Kit.label("Victory counts: %s." % ("only the regions the players hold (AI team-mates' do not)" if int(st["settings"].get("team_regions", 1)) == 0
			else "your whole team's regions, AI team-mates' too"), Kit.FONT_SMALL, Kit.COL_DIM, true))
	for key in CData.KEY_CITIES:
		var r := CData.region_index(key)
		var o := FogView.shown_owner(st, r)   # (fog: as last seen)
		var h := Kit.hbox(6)
		h.add_child(Kit.faction_mark(o, 18))
		h.add_child(Kit.label("%s - %s%s" % [CData.REGIONS[r]["city"], CData.faction_name(o) if not FogView.never(r) else "unknown",
			"" if FogView.region_seen(r) else " (as of turn %d)" % FogView.last_seen(st, r) if not FogView.never(r) else ""], Kit.FONT,
			Kit.COL_GOOD if CState.is_human(st, o) else Color.WHITE))
		box.add_child(h)
	var lose := "You lose if %s loses all its regions." % ("either player's faction" if (st["humans"] as Array).size() > 1 else "your faction")
	if not CRules._players_one_team(st):
		lose = "Another team wins when its members hold the same. You lose if every faction on your team falls."
	box.add_child(Kit.label(lose, Kit.FONT, Kit.COL_BAD, true))
	var t: Dictionary = st["settings"]
	box.add_child(Kit.label("Settings: turn timeout %s (%s), battles %s, AI aggression %d%%." % [
		"off" if int(t["turn_timeout_h"]) == 0 else "%d h" % int(t["turn_timeout_h"]),
		"online campaigns: the server's setting, see Online" if s.online != null else "used by online campaigns only",
		"always auto-resolved" if str(t["autoresolve"]) == "auto" else "your choice each time", int(t["ai_aggression"])], Kit.FONT_SMALL, Kit.COL_DIM, true))
	s.show_dialog("Objectives", box, [["Close", Callable()]], 560)


func show_game_over() -> void:
	var st: Dictionary = s.st
	var won := int(st["winner"]) == 1
	var box := Kit.vbox(8)
	var head := "Victory! %s is yours." % PackView.sea_name(CData.pack) if won else "Defeat."
	if st.has("winner_team"):
		var wt := int(st["winner_team"])
		var names := ", ".join(_member_names(st, int((CState.team_members(st, wt))[0])))
		var me: int = s.online.f if s.online != null else -1
		if me >= 0:
			won = CState.team(st, me) == wt
			head = ("Your team won: %s" if won else "Defeat. Team %d won: %s") % ([names] if won else [wt + 1, names])
		elif won:
			head = "Victory! Team %d won: %s" % [wt + 1, names]
		else:
			head = "Defeat. Team %d won: %s" % [wt + 1, names]
	var hl := Kit.label(head, 24, Kit.COL_GOOD if won else Kit.COL_BAD, true)
	hl.name = "game_over_head"
	box.add_child(hl)
	box.add_child(Kit.label("%s, turn %d." % [CData.date_text(int(st["turn"])), int(st["turn"])], Kit.FONT, Color.WHITE))
	s.show_dialog("The campaign is over", box, [["Back to menu", func(): s.request_exit()], ["Look at the map", Callable()]], 520)


# ------------------------------------------------------------- warnings ---

## Short list of things left undone this turn.
func warnings() -> Array:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var out: Array = []
	var idle := 0
	for a in CState.armies_of(ps, f):
		if int(a["busy"]) == 0 and s.planned_move(int(a["id"])) < 0 and CRules.siege_role(ps, a) == 0:
			var near_enemy := false
			for e in CData.adjacent(int(a["r"])):
				if CState.at_war(ps, f, CState.owner(ps, int(e[0]))):
					near_enemy = true
			if CState.grid_on(ps) and (CState.stance(a) == CData.ST_FORTIFY or CState.stance(a) == CData.ST_RAID or CRules.inside(ps, a)):
				near_enemy = false  # holding on purpose
			if near_enemy:
				idle += 1
	if idle > 0:
		out.append("%d arm%s next to an enemy without orders." % [idle, "y" if idle == 1 else "ies"])
	for rd in raids_on(s.st, f):
		var hit := false
		for o in s.orders:
			if str(o["t"]) == "move" and int(o.get("tgt", -1)) == int(rd[1]):
				hit = true
		if not hit:
			out.append("Raiders beside %s take %d%% of its income: select an army and tap them to attack." % [CData.REGIONS[int(rd[0])]["city"], CData.RAID_PCT])
	var can_build := 0
	var cheapest := 1 << 30
	for r in CState.regions_of(ps, f):
		if not (ps["regions"][r]["build"] as Array).is_empty():
			continue
		for c in CData.CHAINS.size():
			var info := CRules.build_info(ps, f, r, c)
			if not info.has("why"):
				can_build += 1
				cheapest = mini(cheapest, int(info["cost"]))
				break
	if can_build > 0:
		out.append("%d region%s could start a building (from %d)." % [can_build, "" if can_build == 1 else "s", cheapest])
	for p in s.st["proposals"]:
		if int(p["to"]) == f and p.has("kind") and _offer_answer(int(p["id"])) < 0:
			out.append("%s's offer about %s is unanswered (it lapses): Diplomacy." % [CData.faction_name(int(p["from"])), CData.REGIONS[int(p["r"])]["city"]])
	for p in ps["proposals"]:
		if int(p["to"]) == f and not p.has("kind"):
			var answered := false
			for o in s.orders:
				if str(o["t"]) == "answer" and int(o["id"]) == int(p["id"]):
					answered = true
			if not answered:
				out.append("%s's offer of %s is unanswered (it lapses)." % [CData.faction_name(int(p["from"])), _what(str(p["what"]))])
	return out


func show_warnings(list: Array) -> void:
	var box := Kit.vbox(6)
	for w in list:
		box.add_child(Kit.label("- " + str(w), Kit.FONT, Color.WHITE, true))
	s.show_dialog("Before you end the turn", box, [["End turn", func():
		s.close_dialog()
		s.end_turn(true)], ["Back", Callable()]], 520)


# ------------------------------------------------------------------ menu ---

func show_menu() -> void:
	s.game_menu.open()   # the overlay (game_menu.gd): Resume, Save, Options, Controls, Main menu


## Move a local campaign online: the current state becomes an online
## campaign (this device plays the faction planning now; the other human
## seat, if any, joins with the code). The local save stays as it is.
func show_go_online() -> void:
	var net: Node = s.get_node_or_null("/root/Net")
	var box := Kit.vbox(8)
	var hs: Array = s.st["humans"]
	var me: int = s.f if s.f >= 0 else int(hs[0])
	box.add_child(Kit.label("Upload this campaign to the server and play it online. You keep %s%s. Plans not yet ended are not uploaded. The local save stays on this device unchanged." % [
		CData.faction_name(me), (", and your ally joins as %s with a code" % CData.faction_name(int(hs[1] if int(hs[0]) == me else hs[0]))) if hs.size() > 1 else ""], Kit.FONT, Color.WHITE, true))
	var inv := Kit.text_field("Invite key (only if the server asks for one)", str(net.accounts.data.get("invite", "")) if net else "", 300, "Invite key", true)
	inv.name = "invite"
	box.add_child(Kit.field_box(inv))
	var info := Kit.label("", Kit.FONT_SMALL, Kit.COL_BAD, true)
	box.add_child(info)
	s.show_dialog("Play online", box, [["Upload", func():
		info.text = "Uploading..."
		info.add_theme_color_override("font_color", Kit.COL_DIM)
		var r: Dictionary = await net.create_campaign(s.st, me, {"invite": inv.text.strip_edges()})
		if not r["ok"]:
			info.add_theme_color_override("font_color", Kit.COL_BAD)
			info.text = "Could not create it: %s" % (str(r["message"]) if str(r["message"]) != "" else str(r["error"]))
			return
		s._t("online_create", {"from": "local", "turn": int(s.st["turn"])})
		s.set_meta("go_online", str(r["data"]["id"]))
		s.request_exit()], ["Back", Callable()]], 560)


func show_export() -> void:
	s.save()
	var text := Saves.export_text(s.data)
	var box := Kit.vbox(8)
	box.add_child(Kit.label("Copy this text and send it to the other player; they paste it under Story Campaign > Import on the main menu. It holds the whole campaign, including plans not yet ended.", Kit.FONT_SMALL, Color.WHITE, true))
	# (a short preview: a wrapping box over one line of hundreds of KB can freeze a phone; Copy takes the whole text)
	var te := TextEdit.new()
	te.text = text.substr(0, 200) + ("..." if text.length() > 200 else "")
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.custom_minimum_size = Vector2(300, 90)
	te.editable = false
	box.add_child(te)
	var copy := Kit.icon_button("Copy to clipboard", "copy", func():
		DisplayServer.clipboard_set(text)
		s._flash("Copied."), 0)
	box.add_child(copy)
	box.add_child(Kit.label("%d characters (the box shows the first 200; Copy takes all of it)." % text.length(), Kit.FONT_SMALL, Kit.COL_DIM))
	s.show_dialog("Export", box, [["Close", Callable()]], 620)


# ------------------------------------------- the continuous overworld (v6) ---

## The movement card's sentence on the ferry crossings (Rome): ordinary land to the rules, a ferry on the map.
const FERRY_HELP := " The two corridors over water (Venetia - Illyria, Numidia - Mauretania) are ferry crossings: they cost as the land they cross, and an army may stop aboard."
const STANCE_HELP := {
	0: "Default: marches at its normal pace, attacks and lays siege; its zone of control stops enemy marches.",
	2: "Forced march: half again as far, but it cannot attack or lay siege, has no zone of control, and fights shaken if caught.",
	3: "Fortify: it stays put; a wider zone of control, supports battles further off and defends better in the field.",
	4: "Raiding: a slower pace; standing in enemy land it takes half that region's income for you.",
}
const STANCE_ORDER: Array[int] = [0, 2, 3, 4]


## The stance a tap on the army's Stance button gives: the next in STANCE_ORDER, Raid skipped where it is not allowed
## (SeaRead.raid_why: only in another faction's land at war).
func next_stance(a: Dictionary) -> int:
	var cur := CState.stance(a)
	var i := STANCE_ORDER.find(cur)
	for k in range(1, STANCE_ORDER.size() + 1):
		var nx: int = STANCE_ORDER[(i + k) % STANCE_ORDER.size()]
		if nx == CData.ST_RAID and SeaRead.raid_why(s.ps, s.f, a) != "":
			continue
		return nx
	return cur
const STANCE_ICONS := {0: "stance_default", 2: "forced_march", 3: "fortify", 4: "raid"}


## (Reading the sea) The port's blockade in words under its card: the rules' sums, the rule, a second fleet that would tip it.
func _blockade_note(box: VBoxContainer, r: int) -> void:
	var bi := SeaRead.blockade_info(s.ps, s.f, r)
	if bi.is_empty():
		return
	var l := Kit.label(str(bi["line"]) + ".", Kit.FONT, Kit.COL_BAD if (int(bi["held"]) == 1 and CState.owner(s.ps, r) == s.f) else Kit.COL_GOLD, true)
	l.name = "blockade_note"
	Kit.label_icon(l, "siege")
	box.add_child(l)
	var rl := Kit.label(str(bi["rule"]), Kit.FONT_SMALL, Kit.COL_DIM, true)
	rl.name = "blockade_rule"
	box.add_child(rl)
	if str(bi["tip"]) != "":
		var tl := Kit.label(str(bi["tip"]), Kit.FONT_SMALL, Kit.COL_GOOD, true)
		tl.name = "blockade_tip"
		box.add_child(tl)


## The siege the army stands round (its region), -1 if none.
func _siege_of(ps: Dictionary, a: Dictionary) -> int:
	for sg in ps.get("sieges", []):
		if CGrid.cheb(CState.cell(a), CGrid.site(int(sg["r"]))) <= 1:
			return int(sg["r"])
	return -1


## Army card (version 6): what it does (its march and when it arrives, the
## siege it is in), the on-arrival switch for a hostile settlement, Cancel
## move, the points and the stance selector.
func _army_orders6(box: VBoxContainer, a: Dictionary) -> void:
	var ps: Dictionary = s.ps
	var id := int(a["id"])
	var role := CRules.siege_role(ps, a)
	if int(a["busy"]) != 0:
		box.add_child(Kit.label("In a battle.", Kit.FONT, Kit.COL_BAD))
		return
	var p6: Dictionary = s.plan6(id)
	if role == 1:
		var sr := _siege_of(ps, a)
		var h2 := Kit.hbox(6)
		var sg := CState.siege_at(ps, sr)
		h2.add_child(Kit.label("Besieging %s (turn %d)." % [CData.REGIONS[sr]["city"], int(ps["turn"]) - int(sg.get("turn", ps["turn"]))],
			Kit.FONT, Kit.COL_GOLD, true))
		box.add_child(h2)
	elif role == 2:
		var h3 := Kit.hbox(6)
		h3.add_child(Kit.label("Inside the besieged walls of %s: tap a besieger to sally against it." % CData.REGIONS[int(a["r"])]["city"],
			Kit.FONT, Kit.COL_BAD, true))
		box.add_child(h3)
	elif CRules.inside(ps, a):
		box.add_child(Kit.label("Inside the walls of %s: it defends the city with the garrison; it stops no enemy and supports no battle outside." % CData.REGIONS[int(a["r"])]["city"],
			Kit.FONT_SMALL, Kit.COL_DIM, true))
	if not p6.is_empty():
		var rt: Dictionary = s.route6(id)
		var kind: String = s.move_kind(id)
		var c := int(p6["cell"])
		var r := CGrid.region(c)
		var sr2 := CGrid.site_region(c)
		var place := str(CData.REGIONS[r]["name"]) if r >= 0 else "there"
		var verb := "Marches into %s" % place
		match kind:
			"inside":
				verb = "Goes inside the walls of %s" % CData.REGIONS[sr2]["city"]
			"siege":
				verb = "Lays siege to %s" % CData.REGIONS[sr2]["city"]
			"join":
				verb = "Joins the siege of %s" % CData.REGIONS[sr2]["city"]
			"assault":
				verb = "Storms %s" % CData.REGIONS[sr2]["city"]
			"relief":
				verb = "Relieves %s" % CData.REGIONS[maxi(sr2, r)]["city"]
			"merge":
				var jt := CState.army(ps, int(p6.get("join", -1)))
				verb = "Marches to merge into the army of %d units" % CState.unit_count(jt) if not jt.is_empty() else "Marches to merge"
			"attack", "sally":
				var t := CState.army(ps, int(p6["tgt"]))
				verb = "%s the %s army" % ["Sallies against" if kind == "sally" else "Attacks",
					CData.FACTIONS[int(t["f"])]["adj"] if not t.is_empty() else "enemy"]
		var when := ""
		if rt.has("why"):
			when = " - cannot march there now: %s" % str(rt["why"])
		elif not (rt.get("t", []) as Array).is_empty():
			var last := int(rt["t"][-1])
			when = " (arrives this turn, %d points left)" % int(rt["left"]) if last == 0 else (" (arrives next turn)" if last == 1 else " (arrives in %d turns)" % (last + 1))
		if bool(p6["stored"]):
			when += ", marching on from an earlier turn"
		var fnote := Ferries.route_note(rt.get("path", []) as Array)
		if fnote != "" and not rt.has("why"):
			verb += " " + fnote
		var ml := Kit.label(verb + when + ".", Kit.FONT, Kit.COL_GOOD if kind in ["move", "inside", "merge"] else Kit.COL_BAD, true)
		ml.name = "army_march"
		box.add_child(ml)
	elif role != 2:
		box.add_child(Kit.label("Tap the map (or drag the army) to march: the shaded area is this turn's reach; tap an enemy army to attack it, a city to besiege it.",
			Kit.FONT_SMALL, Color.WHITE, true))
	_movement_rows6(box, a)


func _movement_rows6(box: VBoxContainer, a: Dictionary) -> void:
	var ps: Dictionary = s.ps
	var full := CState.full_mp(ps, a)
	var left := CState.mp(a)
	var base := CState.max_mp(a)
	var pace := "cavalry only" if base == CData.MP_CAV else ("artillery sets the pace" if base == CData.MP_ART else "on foot")
	var ml := Kit.label("Movement %d of %d points this turn (%s). A cell of open ground costs %d, hills %d, ridges %d, heavy woods +%d (diagonals 1.4x), roads %d, fords +%d, bridges nothing extra; rivers cannot be crossed elsewhere; a sea lane takes a whole turn.%s" % [
		left, full, pace, int(CData.GRID_COST[CData.FLAT]), int(CData.GRID_COST[CData.HILL]), int(CData.GRID_COST[CData.RIDGE]),
		CData.GRID_WOODS, CData.GRID_ROAD, CData.GRID_FORD, FERRY_HELP if Ferries.has_any() else ""], Kit.FONT_SMALL, Kit.COL_DIM, true)
	ml.name = "army_points"
	box.add_child(ml)
	if CRules.siege_role(ps, a) == 2:
		return
	var cur := CState.stance(a)  # (the Stance action is on the command bar)
	var sl := Kit.label(str(STANCE_HELP.get(cur, "")), Kit.FONT_SMALL, Kit.COL_DIM, true)
	sl.name = "stance_help"
	box.add_child(sl)


## A stance order (no points spent); back to the stance it had at the start
## of the turn removes the order.
func _set_stance6(id: int, sv: int, quiet: bool = false) -> void:
	var base := CState.army(s.st, id)
	if sv == CData.ST_RAID and not base.is_empty():
		var rwhy := SeaRead.raid_why(s.ps, s.f, base)
		if rwhy != "":
			s._flash(rwhy + ".")   # (Reading the sea) the Raid stance is for another faction's land at war
			if not quiet:
				s.select_army(id)
			return
	var keep: Array = []
	for o in s.orders:
		if not (str(o["t"]) == "stance" and int(o.get("a", -1)) == id):
			keep.append(o)
	if keep.size() != s.orders.size():
		s._push_undo()
	s.orders = keep
	s._replan()
	if not base.is_empty() and CState.stance(base) != sv:
		s.add_order({"t": "stance", "a": id, "s": sv})
	s.save()
	if not quiet:
		s.select_army(id)


## The besieged city's panel (version 6): who, how long, supplies; a
## besieger gets the odds and Assault / Continue siege / Withdraw; the
## defender the odds of a sally (made on the map: an army inside taps a
## besieger) and of a relief.
func _siege_section6(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var sg := CState.siege_at(ps, r)
	var o := CState.owner(ps, r)
	var p := Kit.panel(Color(0.35, 0.18, 0.08, 0.5), 8)
	p.name = "siege_panel"
	var v := Kit.vbox(6)
	p.add_child(v)
	box.add_child(p)
	var turn_n := int(ps["turn"]) - int(sg["turn"])
	var sup := int(sg["supply"])
	var sup_t := ("supplies %d turn%s left" % [sup, "" if sup == 1 else "s"]) if sup > 0 \
		else "out of supplies: the garrison loses %d%% a turn, the besiegers %d%% of their men" % [CData.SIEGE_STARVE_PCT, CData.SIEGE_BESIEGER_PCT]
	var bs := CRules.besiegers(ps, r)
	var men := 0
	var mine: Array = []
	for a in bs:
		men += CState.men(a)
		if int(a["f"]) == f:
			mine.append(a)
	v.add_child(Kit.label("Besieged by %s, turn %d of the siege, %s." % [_fname(int(sg["f"])), turn_n, sup_t],
		Kit.FONT, Kit.COL_GOLD, true))
	var eq_t := CBattle.equipment_text(ps, r)
	if eq_t != "":
		var eql := Kit.label(eq_t, Kit.FONT_SMALL, Color.WHITE, true)
		eql.name = "siege_equipment"
		Kit.label_icon(eql, "ladder")
		v.add_child(eql)
	var note := Kit.label("%d besieging arm%s, %d men. No income, recruits or building while besieged; with no garrison and no army inside it surrenders." % [
		bs.size(), "y" if bs.size() == 1 else "ies", men], Kit.FONT_SMALL, Kit.COL_DIM, true)
	if f < 0:
		v.add_child(note)
		return
	if not mine.is_empty():
		var po := plan_odds(r)
		v.add_child(Kit.odds_view(po["od"], 0, po["names"], po["cols"], "If you storm it this turn, if nothing changes (all besiegers):"))
		var ordered := _has_order("assault", r)
		var leaving := _withdrawing(mine, r)
		var txt := "Orders: keep up the siege."
		if ordered:
			txt = "Orders: storm the walls at the end of the turn."
		elif leaving:
			txt = "Orders: withdraw (the siege is lifted when the last besieger leaves)."
		var ol := Kit.label(txt, Kit.FONT, Kit.COL_BAD if ordered or leaving else Color.WHITE, true)
		ol.name = "siege_orders"
		v.add_child(ol)
		v.add_child(note)
	elif CState.friendly(ps, f, o):
		var inside := CRules.besieged_armies(ps, r)
		if not inside.is_empty():
			var od := CBattle.with_shown(CBattle.odds(ps, inside, bs, r, false, 0))
			v.add_child(Kit.odds_view(od, 0, [_fname(f), _fname(int(sg["f"]))], [_fc(f), _fc(int(sg["f"]))],
				"If the armies inside sally with the garrison (a field battle outside the walls):"))
			var hl := Kit.label("To sally: select an army inside (its banner under the city) and tap a besieger.", Kit.FONT_SMALL, Color.WHITE, true)
			hl.name = "sally_hint"
			v.add_child(hl)
		if planned_into(r).size() > 0:
			var po2 := plan_odds(r)
			v.add_child(Kit.odds_view(po2["od"], 0, po2["names"], po2["cols"], "Your relief (with the garrison and the armies inside riding out):"))
		else:
			v.add_child(Kit.label("An army of yours marching onto the city relieves it: a field battle against a besieger, the garrison and the armies inside on its side.",
				Kit.FONT_SMALL, Kit.COL_DIM, true))
		v.add_child(note)
	else:
		v.add_child(note)


## Where a besieger withdraws to: the field cell of the region it came from
## when that is ours, else of our nearest region.
func _withdraw_cell(a: Dictionary, sg: Dictionary) -> int:
	var ps: Dictionary = s.ps
	var f := int(a["f"])
	for pr in sg.get("from", []):
		if int(pr[0]) == int(a["id"]) and int(pr[1]) >= 0 and CState.friendly(ps, f, CState.owner(ps, int(pr[1]))):
			return CState.field_cell(int(pr[1]))
	var best := -1
	var bd := 1 << 30
	for rr in CData.region_count():
		if CState.owner(ps, rr) == f and CState.siege_at(ps, rr).is_empty():
			var d := CGrid.d2(CState.cell(a), CGrid.site(rr))
			if d < bd:
				bd = d
				best = rr
	return CState.field_cell(best) if best >= 0 else -1


func _withdraw(mine: Array, sg: Dictionary) -> void:
	for a in mine:
		var c := _withdraw_cell(a, sg)
		if c < 0:
			continue
		var p6: Dictionary = s.plan6(int(a["id"]))
		if not p6.is_empty() and int(p6["cell"]) == c:
			continue
		s.set_move6(int(a["id"]), c, -1)


func _withdrawing(mine: Array, r: int) -> bool:
	if mine.is_empty():
		return false
	for a in mine:
		var p6: Dictionary = s.plan6(int(a["id"]))
		if p6.is_empty() or CGrid.cheb(int(p6["cell"]), CGrid.site(r)) <= 1:
			return false
	return true


func _cancel_withdraw(mine: Array, r: int) -> void:
	var ids: Array = []
	for a in mine:
		var p6: Dictionary = s.plan6(int(a["id"]))
		if not p6.is_empty() and CGrid.cheb(int(p6["cell"]), CGrid.site(r)) > 1:
			ids.append(int(a["id"]))
	if not ids.is_empty():
		s.remove_orders(func(x): return str(x["t"]) == "move" and ids.has(int(x["army"])))


# ---------------------------------------------------------------- fleets ---

## An army of ours beside fleets of ours: Board buttons (with room aboard).
func _board_rows(box: VBoxContainer, a: Dictionary) -> void:
	var ps: Dictionary = s.ps
	for fl in CFleet.fleets_of(ps, s.f):
		if not CFleet.near_fleet(a, fl):
			continue
		var fid := int(fl["id"])
		var why := CFleet.embark_check(ps, s.f, int(a["id"]), fid)
		var b := Kit.icon_button("Board the fleet (%d of %d places taken)" % [CFleet.carried_units(fl), CFleet.capacity(fl)], "move",
			func(): s.embark(int(a["id"]), fid), 0)
		b.name = "board_%d" % fid
		b.disabled = why != ""
		if why != "":
			b.tooltip_text = why
		box.add_child(b)


## The fleet card: its ships (hull and crew), the troops aboard, its pace
## and the wind, the voyage planned; for ours Board / Land / Cancel.
func fleet_panel(box: VBoxContainer, id: int) -> void:
	var ps: Dictionary = s.ps
	var fl := CFleet.fleet(ps, id)
	if fl.is_empty():
		return
	var ff := int(fl["f"])
	var mine: bool = ff == s.f
	var ships: Array = fl["ships"]
	var flota := CSea.is_flota(fl)
	_close_row(box, "%s %s" % ["The flota" if flota else CData.FACTIONS[ff]["adj"] + " fleet", sea_place(int(fl["x"]), int(fl["y"]))], _fc(ff).lightened(0.4))
	var up := 0
	for sh in ships:
		up += int(CData.ship_row(str(sh["t"])).get("upkeep", 0))
	if flota:
		up = 0
		var pays: Dictionary = {}
		for sh in ships:
			if int(sh.get("g", 0)) > 0:
				var o := int(sh.get("o", ff))
				pays[o] = int(pays.get(o, 0)) + int(sh["g"])
		var parts: Array[String] = []
		for o in CState.nf():
			if pays.has(o):
				parts.append("%d for %s" % [int(pays[o]), CData.faction_name(o)])
		var leg := int(fl["flota"])
		var tl := Kit.label_icon(Kit.label("Treasure aboard: %s. %s; it sails by the Crown's orders, not its owner's. Whatever is taken pays the captor." % [
			", ".join(parts) if not parts.is_empty() else "none left",
			["Bound for Havana to meet the other galleons", "Waiting at Havana for the other galleons", "Bound for Spain by the Florida Straits"][clampi(leg, 0, 2)]],
			Kit.FONT, Kit.COL_GOLD, true), "coin", Kit.COL_GOLD)
		tl.name = "flota_note"
		box.add_child(tl)
	_captain_rows(box, fl)
	var info := Kit.label("%d ship%s, power %d, upkeep %d. Pace %d cells a turn on a beam reach%s." % [ships.size(),
		"" if ships.size() == 1 else "s", CFleet.power(fl), up, CFleet.speed(fl) / 10,
		"; rowed, the wind does not matter" if not CFleet.sails(fl) else ""], Kit.FONT_SMALL, Kit.COL_DIM, true)
	info.name = "fleet_info"
	box.add_child(info)
	if CFleet.sails(fl):
		box.add_child(Kit.label("The trade wind blows from the east: westward the fleet runs at 125 %, on a beam reach 100 %, beating east 60 %.",
			Kit.FONT_SMALL, Kit.COL_DIM, true))
	if CFleet.coastal(fl):
		box.add_child(Kit.label("Canoes keep within %d cells of the shore." % int(CData.ship_const("COASTAL_CELLS", 2)), Kit.FONT_SMALL, Kit.COL_DIM, true))
	if mine and not flota:
		var tvy: Array = s.planned_voyage(id)
		var tiy: Dictionary = s.voyage_intent(id)
		var bi := SeaRead.fleet_blockade(ps, s.f, fl, int(tiy.get("r", -1)) if str(tiy.get("kind", "")) == "blockade" and (int(tvy[0]) >= 0) else -1)
		if not bi.is_empty():
			var bl := Kit.label(str(bi["line"]) + ".", Kit.FONT_SMALL, Kit.COL_GOLD, true)
			bl.name = "fleet_blockade"
			box.add_child(bl)
			var brl := Kit.label(str(bi["rule"]), Kit.FONT_SMALL, Kit.COL_DIM, true)
			brl.name = "fleet_blockade_rule"
			box.add_child(brl)
			if str(bi["tip"]) != "":
				var btl := Kit.label(str(bi["tip"]), Kit.FONT_SMALL, Kit.COL_GOOD, true)
				btl.name = "fleet_blockade_tip"
				box.add_child(btl)
	box.add_child(Kit.section("Ships", "ship"))
	for k in ships.size():
		var sh: Dictionary = ships[k]
		var row := CData.ship_row(str(sh["t"]))
		var h := Kit.hbox(6)
		var nm := Kit.icon_label(str(row.get("name", sh["t"])), "ship", Kit.FONT, _fc(ff).lightened(0.5))
		nm.custom_minimum_size.x = 140
		nm.tooltip_text = str(row.get("desc", ""))
		h.add_child(nm)
		var hc := int(sh["h"])
		var cc := int(sh["c"])
		h.add_child(Kit.label("hull %d%%, crew %d%%, %s, carries %d" % [hc, cc, CFleet.arms_text(row), int(row.get("cap", 0))],
			Kit.FONT_SMALL, Kit.COL_GOOD if mini(hc, cc) >= 70 else (Kit.COL_GOLD if mini(hc, cc) >= 40 else Kit.COL_BAD), true))
		box.add_child(h)
		if sh.has("nm"):  # (N2b) a named galleon: her name and her treasure
			var gt := ""
			if int(sh.get("g", 0)) > 0:
				gt = ": %d in silver%s" % [int(sh["g"]), ", the capitana" if int(sh.get("cap", 0)) != 0 else ""]
			var gl := Kit.label("    %s%s" % [str(sh["nm"]), gt], Kit.FONT_SMALL, Kit.COL_GOLD if int(sh.get("g", 0)) > 0 else Kit.COL_DIM, true)
			gl.name = "galleon_%d" % k
			box.add_child(gl)
	var port := CFleet.port_of(ps, fl, ff)
	var dkr := CFleet.docked(fl)
	var port_txt := "At sea: the crews thin a little every turn (scurvy)."
	if dkr >= 0:
		port_txt = "Docked at %s: sheltered from storms and fights, repaired by the yard (the faster the higher its Shipyard)." % CData.REGIONS[dkr]["city"]
	elif port >= 0:
		port_txt = "Lying off %s: the crews mend a little. Dock at the quay for the yard's work and a berth out of storms and fights." % CData.REGIONS[port]["city"]
	box.add_child(Kit.label(port_txt, Kit.FONT_SMALL, Kit.COL_DIM, true))
	box.add_child(Kit.section("Troops aboard (%d of %d places)" % [CFleet.carried_units(fl), CFleet.capacity(fl)], "men"))
	if (fl["carry"] as Array).is_empty() and not flota:
		box.add_child(Kit.label("None. An army beside the fleet (or in the port's city) boards it from its card, or select the army and tap the fleet.",
			Kit.FONT_SMALL, Kit.COL_DIM, true))
	for a in fl["carry"]:
		box.add_child(Kit.label("%s army: %d units, %d men" % [CData.FACTIONS[int(a["f"])]["adj"], CState.unit_count(a), CState.men(a)],
			Kit.FONT, _fc(int(a["f"])).lightened(0.5), true))
	if not mine or flota:
		return
	if int(fl.get("moved", 0)) != 0:
		box.add_child(Kit.label("Has sailed this turn.", Kit.FONT, Kit.COL_DIM))
		return
	var vy: Array = s.planned_voyage(id)
	if int(vy[0]) >= 0 or int(vy[1]) >= 0:
		var p := CFleet.plan(ps, s.f, id, int(vy[0]), int(vy[1]))
		var txt := "Voyage planned."
		if not p.has("why"):
			var last := int((p["t"] as Array)[-1]) if not (p["t"] as Array).is_empty() else 0
			var when := "this turn" if last == 0 else ("next turn" if last == 1 else "in %d turns" % (last + 1))
			if int(p.get("join", -1)) >= 0:
				var jf := CFleet.fleet(ps, int(p["join"]))
				txt = "Sailing to join the %s fleet (%d ships), %s." % [CData.FACTIONS[int(jf["f"])]["adj"], (jf["ships"] as Array).size(), when]
			elif int(p["tgt"]) >= 0:
				txt = "Attacks the %s fleet (%s)." % [CData.FACTIONS[int(CFleet.fleet(ps, int(p["tgt"]))["f"])]["adj"], when]
			elif s.dock_order(id) >= 0:
				txt = "Sails to dock at %s (%s)." % [CData.REGIONS[s.dock_order(id)]["city"], when]
			elif int(p["land"]) != 0:
				txt = "Sails to land the troops in %s (%s); the landing ends their turn." % [CData.REGIONS[CGrid.region(int(p["goal"]))]["name"], when]
			else:
				txt = "Sails %s (arrives %s)." % [sea_place(CGrid.cx(int(p["goal"])), CGrid.cy(int(p["goal"]))), when]
		if _boarding_army(id) >= 0:
			txt = "Waits this turn for the army to board, then sails. " + txt
		box.add_child(Kit.label(txt, Kit.FONT, Kit.COL_GOOD, true))
		if not p.has("why"):
			var dg := SeaRead.path_danger(ps, s.f, fl, p)   # (Reading the sea) what the path risks
			if not (dg["notes"] as Array).is_empty():
				var dl := Kit.label(SeaRead.danger_text(dg), Kit.FONT_SMALL, Kit.COL_BAD if (int(dg["risk"]) != 0 or int(dg["zone"]) >= 0 or int(dg["storm"]) >= 0) else Kit.COL_GOLD, true)
				dl.name = "fleet_danger"
				box.add_child(dl)
	else:
		box.add_child(Kit.label("Tap the sea to sail, a lit beach to land the troops aboard, an enemy fleet to attack, your own fleet to join it.", Kit.FONT_SMALL, Kit.COL_DIM, true))
	# (Cancel voyage, Board and Join are on the command bar.)


## The id of an army of ours marching to board fleet fid (a stored dest_fleet
## march, or a move order with "fleet" among the pending orders); -1 if none.
func _boarding_army(fid: int) -> int:
	for a in (s.ps as Dictionary)["armies"]:
		if int(a["f"]) == s.f and int(a.get("dest_fleet", -1)) == fid and int(a.get("dest_x", -1)) >= 0:
			return int(a["id"])
	for o in s.orders:
		if str(o.get("t", "")) == "move" and int(o.get("fleet", -1)) == fid:
			return int(o.get("army", -1))
	return -1


## The city's shipyard (a pack with ships, a port of ours): what is being
## launched, the ships it can build, the fleets in its harbour.
func _shipyard(box: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	if CFleet.dock(r) < 0:
		return
	var yard := CState.building(ps, r, CData.SHIPYARD)
	var yname := CData.chain_name(CData.SHIPYARD, f)
	var sec := Kit.section("Ships (%s %d)" % [yname, yard] if yard > 0 else "Ships (no %s)" % yname, "ship")
	sec.name = "shipyard_section"
	box.add_child(sec)
	var sq: Array = ps["regions"][r].get("sq", [])
	for g in _sq_groups(sq):
		var gk := str(g[0])
		var h := Kit.hbox(6)
		h.add_child(Kit.label(_sq_text(gk, int(g[1])), Kit.FONT, Kit.COL_GOOD, true))
		h.add_child(Kit.icon_button("", "close", func(): s.remove_orders(func(o): return str(o["t"]) == "ship" and int(o["r"]) == r and str(o.get("ship", "")) == gk), 44))
		box.add_child(h)
	var fk := str(CData.FACTIONS[f]["key"])
	for row in CData.ship_rows():
		if not (row["factions"] as Array).has(fk):
			continue
		var key := str(row["key"])
		var why := CFleet.ship_check(ps, f, r, key)
		var h := Kit.hbox(6)
		var nm := Kit.icon_label(str(row["name"]), "ship", Kit.FONT, Color.WHITE if why == "" else Kit.COL_DIM)
		nm.custom_minimum_size.x = 130
		nm.tooltip_text = str(row["desc"])
		h.add_child(nm)
		var sub := "%s, carries %d, pace %d%s; upkeep %d" % [CFleet.arms_text(row), int(row["cap"]), int(row["speed"]) / 10,
			", coastal" if int(row["coastal"]) != 0 else "", int(row["upkeep"])]
		h.add_child(Kit.label(sub if why == "" or why == "not enough money" or why == "already launching a ship" else CData.local_text(why, f),
			Kit.FONT_SMALL, Kit.COL_DIM, true))
		var bb := Kit.icon_button("%d" % int(row["cost"]), "plus", func(): s.add_order({"t": "ship", "r": r, "ship": key}), 70)
		bb.name = "ship_" + key
		bb.disabled = why != ""
		bb.tooltip_text = str(row["desc"])
		h.add_child(bb)
		box.add_child(h)
	for fl in CFleet.fleets(ps):
		if CGrid.cheb(CFleet.cell(fl), CFleet.harbour(r)) <= CFleet.PORT_CELLS:
			var fid := int(fl["id"])
			var bt := Kit.button("%s fleet: %d ships, %d aboard" % [CData.FACTIONS[int(fl["f"])]["adj"], (fl["ships"] as Array).size(),
				CFleet.carried_units(fl)], s.select_fleet.bind(fid))
			bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
			bt.add_theme_color_override("font_color", _fc(int(fl["f"])).lightened(0.5))
			box.add_child(bt)


# ----------------------------------------------- the command bar's popups ---

## The Army / Shipyard tabs of the Recruit popup. The Shipyard tab exists in a
## pack with ships at a port of ours; it is greyed without a Shipyard.
func ship_tab(r: int) -> Array:
	var ps: Dictionary = s.ps
	if not CFleet.on(ps) or CFleet.dock(r) < 0 or CState.owner(ps, r) != s.f:
		return [false, ""]
	return [true, "" if CState.building(ps, r, CData.SHIPYARD) > 0 else "needs a " + CData.chain_name(CData.SHIPYARD, s.f)]


## The tab a city's Recruit opens: Army, but Shipyard when there is nothing to
## raise and a yard to build in.
func raise_tab_for(r: int) -> String:
	var st: Array = ship_tab(r)
	if raise_why(s.ps, s.f, r) != "" and bool(st[0]) and str(st[1]) == "":
		return "ship"
	return "army"


func _raise_tabs(v: VBoxContainer, r: int) -> void:
	var st: Array = ship_tab(r)
	if not bool(st[0]):
		return
	var cur := str(_raise.get("tab", "army"))
	var h := Kit.hbox(6)
	h.name = "raise_tabs"
	for t in [["army", "Army", "raise"], ["ship", CData.chain_name(CData.SHIPYARD, s.f), "shipyard"]]:
		var key: String = t[0]
		var off: bool = key == "ship" and str(st[1]) != ""
		var b := Kit.icon_button(str(t[1]), str(t[2]), func():
			if off:
				s.show_toast("Ships: %s at %s." % [str(st[1]), CData.REGIONS[r]["city"]])
			else:
				show_raise(r, key), 130)
		b.name = "raise_tab_" + key
		b.toggle_mode = true
		b.button_pressed = cur == key
		if off:
			b.modulate = Color(1, 1, 1, 0.5)
			b.tooltip_text = str(st[1])
		h.add_child(b)
	v.add_child(h)


## The ship orders queued at a port as [[key, count]] in first-queued order.
func _sq_groups(sq: Array) -> Array:
	var out: Array = []
	for k in sq:
		var hit := false
		for g in out:
			if str(g[0]) == str(k):
				g[1] = int(g[1]) + 1
				hit = true
		if not hit:
			out.append([str(k), 1])
	return out


func _sq_text(key: String, n: int) -> String:
	return "%s x%d: launched at the end of the turn" % [CData.ship_row(key).get("name", key), n]


## The Shipyard tab: the ship rows to pick (one a turn), the queue, the fleets
## in the harbour; the dialog's button orders the ship.
func _ship_tab(v: VBoxContainer, r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var rs: Dictionary = ps["regions"][r]
	var yard := CState.building(ps, r, CData.SHIPYARD)
	var money := int(ps["factions"][f]["treasury"])
	var picked := str(_raise.get("ship", ""))
	var batches: Array = []
	var fk0 := str(CData.FACTIONS[f]["key"])
	for row0 in CData.ship_rows():
		if (row0["factions"] as Array).has(fk0) and int(row0.get("launch", 1)) > 1:
			batches.append("%s: %d a turn" % [str(row0["name"]).to_lower(), int(row0["launch"])])
	var batch := ", ".join(batches)
	v.add_child(Kit.label("Choose a ship: it is built at the %s (%s) and launched into the harbour at the end of the turn; %s." % [
		CData.chain_name(CData.SHIPYARD, f), "level %d" % yard if yard > 0 else "none yet",
		"one ship a turn" if batch == "" else "one ship a turn, or a batch of one kind: " + batch], Kit.FONT_SMALL, Kit.COL_DIM, true))
	for g in _sq_groups(rs.get("sq", [])):
		var gk := str(g[0])
		var h := Kit.hbox(6)
		var l := Kit.icon_label(_sq_text(gk, int(g[1])), "ship", Kit.FONT, Kit.COL_GOOD, true)
		l.name = "ship_queued"
		h.add_child(l)
		var x := Kit.icon_button("", "close", func(): s.remove_orders(func(o): return str(o["t"]) == "ship" and int(o["r"]) == r and str(o.get("ship", "")) == gk), 44)
		x.name = "ship_cancel"
		x.pressed.connect(func(): show_raise(r))
		h.add_child(x)
		v.add_child(h)
	var fk := str(CData.FACTIONS[f]["key"])
	var cost := 0
	var picked_name := ""
	for row in CData.ship_rows():
		if not (row["factions"] as Array).has(fk):
			continue
		var key := str(row["key"])
		var why := CFleet.ship_check(ps, f, r, key)
		var on := picked == key
		if on:
			cost = int(row["cost"])
			picked_name = str(row["name"])
		var srow := row
		if CData.ship_yard(row, f) != int(row["yard"]):
			srow = row.duplicate()
			srow["yard"] = CData.ship_yard(row, f)  # (the faction's own yard level: the Miskito's brigantine)
		var sr := Kit.ShipRow.new(srow, _fc(f), str(int(row["cost"])), CData.chain_name(CData.SHIPYARD, f))
		sr.name = "ship_" + key
		sr.selected = on
		var blocked := why != "" and why != "not enough money"
		var al = (row.get("ally", {}) as Dictionary).get(fk)
		if al != null:
			sr.sub_text += "  -  while trading with or allied to " + CDip.ally_names(al)  # (the hull's treaty condition)
		if why != "":
			sr.sub_text = CData.local_text(why, f)
			sr.sub_col = Kit.COL_DIM if not blocked else Kit.COL_BAD
		if blocked and not on:
			sr.modulate = Color(1, 1, 1, 0.82)
		else:
			sr.pressed.connect(func():
				_raise["ship"] = "" if on else key
				show_raise(r))
		sr.long_pressed.connect(func(): Kit.show_hint(str(row.get("desc", ""))))
		v.add_child(sr)
	var fl_here: Array = []
	for fl in CFleet.fleets(ps):
		if CGrid.cheb(CFleet.cell(fl), CFleet.harbour(r)) <= CFleet.PORT_CELLS:
			fl_here.append(fl)
	if not fl_here.is_empty():
		v.add_child(Kit.section("In the harbour", "ship"))
		for fl in fl_here:
			var fid := int(fl["id"])
			var bt := Kit.button("%s fleet: %d ships, %d aboard" % [CData.FACTIONS[int(fl["f"])]["adj"], (fl["ships"] as Array).size(),
				CFleet.carried_units(fl)], func():
				_raise = {}
				s.close_dialog()
				s.select_fleet(fid))
			bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
			bt.add_theme_color_override("font_color", _fc(int(fl["f"])).lightened(0.5))
			v.add_child(bt)
	var tl := Kit.label("%s (treasury %s)." % ["%s: %s" % [picked_name, Kit.money(cost)] if picked != "" else "No ship chosen", Kit.money(money)],
		Kit.FONT, Kit.COL_GOLD if picked != "" else Kit.COL_DIM, true)
	tl.name = "ship_total"
	v.add_child(tl)
	s.show_dialog("%s at %s" % [CData.chain_name(CData.SHIPYARD, f), CData.REGIONS[r]["city"]], v,
		[["Cancel", func():
			_raise = {}
			s.close_dialog()], ["Build ship", func():
			var key2 := str(_raise.get("ship", ""))
			_raise = {}
			s.close_dialog()
			if key2 != "" and s.add_order({"t": "ship", "r": r, "ship": key2}) == "":
				s._t("campaign_input", {"what": "build_ship"})
			s.select_region(r)]], 640)
	var btns: Array = s.dialog_buttons.get_children()
	if btns.size() >= 2:
		(btns[0] as Button).name = "raise_cancel_dialog"
		var okb := btns[btns.size() - 1] as Button
		okb.name = "ship_confirm"
		okb.disabled = picked == "" or CFleet.ship_check(ps, f, r, picked) != ""


var _popup: Dictionary = {}  # the open popup: {kind, id, title}


## After an order changed the plan: a Build / army Recruit popup still open is
## drawn again (the Recruit popup's own buttons re-render it).
func refresh_popup() -> void:
	if _popup.is_empty() or not s.dialog.visible or s.dialog_title.text != str(_popup["title"]):
		return
	if str(_popup["kind"]) == "build":
		show_build(int(_popup["id"]))
	elif str(_popup["kind"]) == "army":
		show_army_recruit(int(_popup["id"]))


## What the next level of chain c does for faction f, for the build panel: "Unlocks: Musketeers, poisoned
## arrows" (the faction's unit names and the ammunition's), else the chain's effect (the first clause of
## its text: income, growth, the walls, faster replenishment).
func _unlock_line(c: int, f: int, lvl: int, info: Dictionary) -> String:
	var names: Array[String] = []
	for k in info.get("unlocks", CData.chain_unlocks(f, c, lvl)):
		var key := str(k)
		if key.begins_with("ammo:"):
			var ai := UT.ammo_index(key.substr(5))
			names.append(UT.ammo_text(ai, "name").to_lower() if ai >= 0 else key.substr(5))
		elif UT.index_of(key) >= 0:
			names.append(CData.unit_name(key, f))
	if c == CData.SHIPYARD and f >= 0:
		# (2026-11-01) The ships of the faction's people that need this level (a treaty condition named).
		var fk := str(CData.FACTIONS[f]["key"])
		for row in CData.ship_rows():
			if (row["factions"] as Array).has(fk) and CData.ship_yard(row, f) == lvl:
				var al = (row.get("ally", {}) as Dictionary).get(fk)
				names.append(str(row["name"]) + ("" if al == null else " (trading with or allied to %s)" % CDip.ally_names(al)))
	if names.is_empty():
		if c == CData.BARRACKS or c == CData.RANGE or c == CData.STABLES or c == CData.WORKSHOP:
			return "Effect: faster replenishment"
		return "Effect: " + CData.chain_desc(c, f).get_slice(";", 0)
	return "Unlocks: " + ", ".join(names)


## The tooltip of chain c's build button: its text and what level lvl unlocks.
func _chain_tip(c: int, f: int, lvl: int, info: Dictionary) -> String:
	return "%s\n%s" % [CData.chain_desc(c, f), _unlock_line(c, f, lvl, info)]


## The Build popup: the queue on top (Cancel), then a row per building chain.
func show_build(r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var rs: Dictionary = ps["regions"][r]
	var bld: Array = rs["build"]
	var planned := -1
	for o in s.orders:
		if str(o["t"]) == "build" and int(o["r"]) == r:
			planned = int(o["chain"])
	var v := Kit.vbox(6)
	v.name = "build_panel"
	v.add_child(Kit.label("Buildings %d of %d slots, treasury %s. Tap a row to queue it; one building at a time." % [
		(rs["slots"] as Array).size(), CState.slot_count(r, int(rs["level"])), Kit.money(int(ps["factions"][f]["treasury"]))], Kit.FONT_SMALL, Kit.COL_DIM, true))
	if not bld.is_empty():
		var h := Kit.hbox(6)
		var ql := Kit.icon_label("Building: %s %d, %d turn%s left" % [CData.chain_name(int(bld[0]), f), int(bld[1]), int(bld[2]), "" if int(bld[2]) == 1 else "s"],
			CData.chain_icon(int(bld[0]), f), Kit.FONT, Kit.COL_GOOD, true)
		ql.name = "build_queue"
		h.add_child(ql)
		if planned == int(bld[0]):
			var cb := Kit.icon_button("Cancel", "cancel", func(): s.remove_orders(func(o): return str(o["t"]) == "build" and int(o["r"]) == r), 90)
			cb.name = "build_cancel"
			h.add_child(cb)
		v.add_child(h)
	for c in CData.CHAINS.size():
		var ch: Dictionary = CData.CHAINS[c]
		var cur := CState.building(ps, r, c)
		if c == CData.SHIPYARD and cur == 0 and CFleet.dock(r) < 0:
			continue  # (not a port)
		var info := CRules.build_info(ps, f, r, c)
		var why := str(info.get("why", ""))
		if cur == 0 and why == "no free slot":
			continue
		var building: bool = not bld.is_empty() and int(bld[0]) == c
		var nxt := cur + 1
		var cname := CData.chain_name(c, f)
		var capped := why == "nothing of yours needs it"  # (the highest level this faction has a use for)
		if capped and cur == 0:
			continue
		var head := "%s  %d -> %d" % [cname, cur, nxt] if cur < int(ch["levels"]) and not capped else "%s  %d (full)" % [cname, cur]
		if building:
			why = "being built"
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		var txt := head
		if why == "" or why == "being built":
			if info.has("cost"):
				txt += "    %d gold, %d turn%s" % [int(info["cost"]), int(info["turns"]), "" if int(info["turns"]) == 1 else "s"]
		var b := Kit.icon_button(txt, CData.chain_icon(c, f), func(): s.add_order({"t": "build", "r": r, "chain": c}), 0)
		b.name = "build_%s" % ch["key"]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = why != ""
		b.tooltip_text = _chain_tip(c, f, nxt, info)
		col.add_child(b)
		var desc := _unlock_line(c, f, nxt, info) if cur < int(ch["levels"]) and not capped else \
			("Nothing of yours needs a higher level" if capped else CData.chain_desc(c, f).get_slice(";", 0))
		if why != "" and not building and not capped:
			desc = "%s  -  %s" % [why, desc]
		var dl := Kit.label(desc, Kit.FONT_SMALL, Kit.COL_BAD if why != "" and not building and not capped and cur < int(ch["levels"]) else Kit.COL_DIM, true)
		dl.name = "build_unlocks_%s" % ch["key"]
		col.add_child(dl)
		v.add_child(col)
	var title := "Build at %s" % CData.REGIONS[r]["city"]
	_popup = {"kind": "build", "id": r, "title": title}
	s.show_dialog(title, v, [["Close", Callable()]], 640)


## The army's Recruit popup (the list that was in its card): recruit rows with
## +, the units arriving at the end of the turn with X.
func show_army_recruit(id: int) -> void:
	var ps: Dictionary = s.ps
	var a := CState.army(ps, id)
	if a.is_empty():
		return
	var v := Kit.vbox(6)
	v.name = "army_recruit_panel"
	var arriving: Array = _army_recruits(id)
	for k in arriving.size():
		var ro: Dictionary = arriving[k]
		var rty := UT.index_of(str(ro["unit"]))
		var arow := Kit.UnitRow.new(rty, -1, _fc(int(a["f"])).darkened(0.35), "arriving")
		arow.name_f = int(a["f"])
		arow.sub_text = "joins at the end of the turn"
		arow.modulate = Color(1, 1, 1, 0.65)
		arow.name = "arriving_%d" % k
		arow.pressed.connect(func(): s.open_unit_page(rty, Callable(), "", int(a["f"])))
		var ah := Kit.hbox(4)
		ah.add_child(arow)
		var xb := Kit.icon_button("", "close", func(): s.remove_orders(func(o): return is_same(o, ro)), 44)
		xb.name = "recruit_cancel_%d" % k
		ah.add_child(xb)
		v.add_child(ah)
	_army_recruit(v, a)
	var r := CRules.recruit_region(ps, a)
	var title := "Recruit into the army at %s" % (CData.REGIONS[r]["city"] if r >= 0 else "?")
	_popup = {"kind": "army", "id": id, "title": title}
	s.show_dialog(title, v, [["Close", Callable()]], 640)
