extends PanelContainer
## The command bar of the overworld (user, 2026-10-15: "just a big list on the
## right ... move the army display to the bottom like Rome"): what is selected
## as cards along the bottom of the screen. View only: every button calls the
## screen / panels functions the side-panel buttons call (the screen's order
## list), nothing here touches the state.
##
##  - army: a leader card (emblem, general or army, men, units, movement,
##    stance, upkeep, supply in a siege, what it is doing), a strip of unit
##    cards (symbol, strength bar, tier pips, trait glyphs; a tap picks it for
##    Split / Disband, a long press opens its page, hovering shows the full
##    row), a grid of icon actions with a label under each;
##  - city: the city card, the garrison cards and a row of building chips,
##    the city's actions (Recruit, Build, City map, siege, Raid, Sally);
##  - fleet: the fleet card, a card per ship, the fleet's actions.
## Details opens the old full panel in the side panel (the side panel only
## opens on demand now). Desktop: between the map key and the End turn row,
## DESK_H high, full width at the bottom; the map key and the End turn row
## rise above its corners while it shows (the screen's _layout_bottom).
## Under PHONE_W (a phone): one horizontally scrollable row (card, unit
## cards, actions), PHONE_H high.
## An action that cannot be done is greyed and says why on hover and on a tap.

const FogView := preload("res://game/campaign/fog_view.gd")
const AudioFx := preload("res://game/audio.gd")
const TouchScroll := preload("res://game/touch_scroll.gd")
const Kit := preload("res://game/campaign/ui_kit.gd")
const UiIcons := preload("res://game/ui_icons.gd")
const IconRaster := preload("res://game/campaign/icon_raster.gd")
const Icons := preload("res://game/unit_icons.gd")
const Traits := preload("res://game/unit_traits.gd")
const UT := preload("res://sim/unit_types.gd")
const CData := preload("res://campaign/cdata.gd")
const CState := preload("res://campaign/cstate.gd")
const CRules := preload("res://campaign/crules.gd")
const CChars := preload("res://campaign/cchars.gd")
const CFleet := preload("res://campaign/cfleet.gd")
const CGrid := preload("res://campaign/cgrid.gd")
const CSea := preload("res://campaign/csea.gd")
const CLanes := preload("res://campaign/clanes.gd")
const Panels := preload("res://game/campaign/campaign_panels.gd")
const MapOverlay := preload("res://game/campaign/map_overlay.gd")
const DragReorder := preload("res://game/drag_reorder.gd")

const DESK_H := 132.0          # bar height, desktop / tablet
const PHONE_H := 96.0          # bar height under PHONE_W
const PHONE_W := 700.0
const MARGIN := 8.0
const CARD_W := 78.0           # unit card width (desktop, the widest)
const CARD_MIN_W := 56.0       # narrowest when the army is big
const CARD_W_PHONE := 62.0
const LEADER_W := 262.0
const LEADER_W_PHONE := 196.0
const SET_W := 300.0           # the set's summary card (multi-select)
const SET_W_PHONE := 220.0
const ACT_W := 64.0
const ACT_H := 56.0
const ACT_W_PHONE := 56.0
const ACT_ICON := 26           # icon size, desktop
const ACT_ICON_PHONE := 24
const ACT_FONT := 11
## (2026-11-01) A building chip's label: the chain's short name (CData.chain_short), and for the shorts still
## wider than the 52 px chip at ACT_FONT ("Shipyard 2" 56 px, "Workshop 1" 64, "Barracks 2" 56, "Hunting 2" 52,
## "Palisade 2" 54) these. The tip keeps the full name.
const CHIP_SHORT := {"Shipyard": "Yard", "Workshop": "Works", "Barracks": "Barr.", "Hunting": "Hunt", "Palisade": "Stakes"}
const MAX_TRAITS := 3
const PRIMARY := 3             # actions that stay on the bar when the rest fold under "..."
const FOLD_CARDS := 4          # the strip must hold this many cards (at their narrowest) beside the actions, else fold
const QUICK_MAX := 3           # quick recruit chips beside Recruit
const COL_BG := Color(0.07, 0.085, 0.075, 0.95)
const SeaRead := preload("res://game/campaign/sea_read.gd")
const WARM_ACTIONS := ["assault", "build", "cancel", "close", "details", "disband", "embark", "exchange", "merge", "raid",
	"raise", "recruit", "sally", "ship", "shipyard", "siege", "split", "view_map", "walls", "war", "withdraw", "more", "plus", "units", "deselect"]
const WARM_STATS := ["coin", "forage", "income", "men", "move", "units", "walls"]
const STANCE_SHORT := {0: "March", 2: "Forced", 3: "Fortify", 4: "Raid"}

var s  # the campaign screen
var phone := false
var shown := false
var _h := DESK_H
var _key := ""
var _scroll_keep := {}      # selection key -> strip scroll
var _strip: ScrollContainer = null
var _more: Array = []           # the actions folded under "..." (Buttons, not in the tree until the popover opens)
var _pop: Control = null        # the open "..." popover (a child of the screen's ui layer), null closed


func _init(screen) -> void:
	s = screen
	name = "command_bar"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	add_theme_stylebox_override("panel", Kit.box(COL_BG, 6.0, 8))
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_warm_icons()


## The bar's icons go into the raster atlas when the screen opens (icon_raster.gd), so the first selection
## already draws them as textures.
func _warm_icons() -> void:
	var acts: Array = WARM_ACTIONS.duplicate()
	acts.append_array(Panels.STANCE_ICONS.values())
	IconRaster.warm(acts, [ACT_ICON, ACT_ICON_PHONE])
	var small: Array = WARM_STATS.duplicate()
	small.append_array(Panels.STANCE_ICONS.values())
	small.append_array(Panels.CHAR_GLYPH)
	small.append_array(Panels.CHAR_GLYPH_WEST)
	IconRaster.warm(small, [UiIcons.px_for(12)])
	IconRaster.warm(Traits.TRAIT_ICONS.values(), [12, 14])


## Top edge (screen y) of the bar, the screen's height when it is hidden.
func top_y() -> float:
	var vp: Vector2 = s._vp()
	if not shown:
		return vp.y
	return vp.y - MARGIN - _h


## Height of the bar.
func height() -> float:
	return _h


func _place() -> void:
	offset_left = MARGIN
	offset_right = -MARGIN
	offset_bottom = -MARGIN
	offset_top = -MARGIN - _h


## Rebuild for the current selection (true: the bar shows something).
func refresh() -> bool:
	var vp: Vector2 = s._vp()
	phone = vp.x < PHONE_W
	_h = PHONE_H if phone else DESK_H
	var kind := ""
	var id := -1
	if s.set_size() > 1 and not s.set_detail:
		kind = "s"   # (multi-select: the set's own bar; a tapped card makes the focus's bar show, the set kept)
		id = s.sel_army if s.sel_army >= 0 else s.sel_fleet
	elif s.sel_army >= 0 and not CState.army(s.ps, s.sel_army).is_empty():
		kind = "a"
		id = s.sel_army
	elif s.sel_fleet >= 0 and CFleet.on(s.ps) and not CFleet.fleet(s.ps, s.sel_fleet).is_empty():
		kind = "f"
		id = s.sel_fleet
	elif s.sel_region >= 0:
		kind = "r"
		id = s.sel_region
	if _strip != null and is_instance_valid(_strip):
		_scroll_keep[_key] = _strip.scroll_horizontal
	_strip = null
	_close_more()
	for b in _more:
		if is_instance_valid(b) and b.get_parent() == null:
			b.queue_free()
	_more = []
	for c in get_children():
		remove_child(c)
		c.queue_free()
	if kind == "":
		shown = false
		visible = false
		_key = ""
		return false
	_key = "%s%d" % [kind, id]
	match kind:
		"s":
			_build_set()
		"a":
			_build_army(id)
		"f":
			_build_fleet(id)
		_:
			_build_region(id)
	# the real content height (the card, strip, two rows of buildings, the action grid) is the floor's ceiling:
	# the bar grows upward past a too-small _h, so what rises above its corners must use the real one
	_h = maxf(_h, ceilf(get_combined_minimum_size().y))
	_place()
	shown = true
	visible = true
	if _strip != null and int(_scroll_keep.get(_key, 0)) > 0:
		_restore.call_deferred(_key, int(_scroll_keep[_key]))
	return true


func _restore(key: String, v: int) -> void:
	if key == _key and _strip != null and is_instance_valid(_strip):
		_strip.scroll_horizontal = v


# ------------------------------------------------------------ pieces ---

func _sep() -> VSeparator:
	var v := VSeparator.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


func _stat(icon: String, text: String, tip: String, col: Color = Color.WHITE) -> Label:
	var l := Kit.icon_label(text, icon, 12, col)
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	return l


## The card on the left: emblem, title and sub line, glyph + number pairs,
## a status line.
func _leader(fac: int, title: String, sub: String, title_col: Color, stats: Array, status: String, status_col: Color, line: String = "", status_tip: String = "") -> Control:
	var v := Kit.vbox(3)
	v.name = "leader_card"
	v.custom_minimum_size.x = LEADER_W_PHONE if phone else LEADER_W
	var head := Kit.hbox(8)
	head.add_child(Kit.faction_mark(fac, 30.0 if phone else 36.0))
	var tv := Kit.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tl := Kit.label(title, 15, title_col) if phone else Kit.title(title, 18, title_col)   # the display face from 18 px
	tl.name = "leader_title"
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tl.custom_minimum_size.x = 40
	tv.add_child(tl)
	var sl := Kit.label(sub, 12, Kit.COL_DIM)
	sl.name = "leader_sub"
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sl.custom_minimum_size.x = 40
	tv.add_child(sl)
	head.add_child(tv)
	v.add_child(head)
	var fl := Kit.flow(10)
	fl.name = "leader_stats"
	for st in stats:
		fl.add_child(st)
	v.add_child(fl)
	if status != "":
		var stl := Kit.label(status, 12, status_col)
		stl.name = "leader_status"
		stl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		stl.custom_minimum_size.x = 40
		stl.tooltip_text = status_tip if status_tip != "" else (status if line == "" else "%s\n%s" % [status, line])
		stl.mouse_filter = Control.MOUSE_FILTER_STOP
		v.add_child(stl)
	if line != "" and not phone:
		# the summary under the status (a phone has no room: it is the status's tooltip)
		var ll := Kit.label(line, 11, Kit.COL_DIM)
		ll.name = "leader_line"
		ll.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ll.custom_minimum_size.x = 40
		v.add_child(ll)
	return v


## An icon action with its label under it. `off` (a reason) greys it: a tap
## then says why (touch has no hover); `lit` marks the current choice.
func _action(icon: String, label: String, tip: String, cb: Callable, off: String = "", nm: String = "", lit: bool = false) -> Button:
	var b := Button.new()
	b.name = "act_" + (nm if nm != "" else icon)
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", ACT_FONT)
	b.icon = IconRaster.tex(icon, ACT_ICON_PHONE if phone else ACT_ICON)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.add_theme_constant_override("h_separation", 0)
	b.add_theme_constant_override("icon_max_width", ACT_ICON_PHONE if phone else ACT_ICON)
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_CHAR
	b.custom_minimum_size = Vector2(ACT_W_PHONE if phone else ACT_W, PHONE_H - 26.0 if phone else ACT_H)
	Kit.tint_icon(b, Kit.COL_GOLD if lit else Kit.COL_TEXT)
	for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		var sb := Kit.box(_btn_col(st, lit), 2.0, 6)
		sb.content_margin_left = 1.0
		sb.content_margin_right = 1.0
		b.add_theme_stylebox_override(st, sb)
	if lit:
		b.add_theme_color_override("font_color", Kit.COL_GOLD)
		b.toggle_mode = true
		b.button_pressed = true
	b.tooltip_text = tip if off == "" else "%s\n%s" % [tip, off]
	if off != "":
		b.modulate = Color(1, 1, 1, 0.45)
		b.pressed.connect(func():
			AudioFx.play("refused", 0.9, 0.0, "ui")
			s.show_toast(off))
	else:
		b.pressed.connect(AudioFx.click)
		b.pressed.connect(cb)
	return b


func _btn_col(state: String, lit: bool) -> Color:
	var base := Color(0.8, 0.7, 0.3, 0.16) if lit else Color(1, 1, 1, 0.07)
	match state:
		"hover":
			return Color(base, 0.2)
		"pressed", "hover_pressed":
			return Color(base, 0.3)
		"focus":
			return Color(0, 0, 0, 0)
	return base


func _actions(list: Array) -> Control:
	if phone:
		var h := Kit.hbox(4)
		h.name = "actions"
		for b in list:
			h.add_child(b)
		return h
	var g := GridContainer.new()
	g.name = "actions"
	g.columns = maxi(1, ceili(list.size() / 2.0))
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	for b in list:
		g.add_child(b)
	return g


func _details_action() -> Button:
	if s.side.visible:
		return _action("close", "Hide", "Close the full panel (the selection stays)", func(): s.close_details(), "", "details")
	return _action("details", "Details", "The full panel: every order, list and number", func(): s.open_details(), "", "details")


## Put the pieces together: desktop: card, strip (scrolls), actions; phone:
## everything in one scrolling row.
func _assemble(leader: Control, cards: Array, extra: Array, actions: Array, quick: Control = null) -> void:
	actions = _fold(actions, cards.size(), quick)
	if phone:
		var sc := TouchScroll.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.name = "bar_scroll"
		var row := Kit.hbox(6)
		sc.add_child(row)
		row.add_child(leader)
		row.add_child(_sep())
		for c in cards:
			row.add_child(c)
		for e in extra:
			row.add_child(e)
		row.add_child(_sep())
		if quick != null:
			row.add_child(quick)
			row.add_child(_sep())
		row.add_child(_actions(actions))
		add_child(sc)
		_strip = sc
		return
	var root := Kit.hbox(8)
	add_child(root)
	root.add_child(leader)
	root.add_child(_sep())
	var sc2 := TouchScroll.new()
	sc2.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc2.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc2.name = "unit_strip"
	var strip := Kit.hbox(6)
	sc2.add_child(strip)
	for c in cards:
		strip.add_child(c)
	for e in extra:
		strip.add_child(e)
	sc2.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_WHEEL_DOWN or ev.button_index == MOUSE_BUTTON_WHEEL_UP):
			sc2.scroll_horizontal += (90 if ev.button_index == MOUSE_BUTTON_WHEEL_DOWN else -90)
			sc2.accept_event())
	root.add_child(sc2)
	root.add_child(_sep())
	if quick != null:
		root.add_child(quick)
		root.add_child(_sep())
	root.add_child(_actions(actions))
	_strip = sc2


## The "..." fold: when the actions do not fit beside the leader card and a strip that still shows FOLD_CARDS cards
## (a phone's single scrolling row, or a desktop bar on a narrow window), the first PRIMARY actions stay and the rest
## go under one "..." button that opens a popover (`_open_more`). The folded buttons are the same Buttons, built by
## `_action`, so their taps, greyed reasons and names are unchanged.
func _fold(list: Array, ncards: int, quick: Control) -> Array:
	_more = []
	if list.size() <= PRIMARY + 1:
		return list
	var fits := true
	if phone:
		fits = false   # one scrolling row: everything past the primary actions would be scrolled to
	else:
		var vp: Vector2 = s._vp()
		var act_w := ceili(list.size() / 2.0) * (ACT_W + 4.0)
		var qw := 0.0 if quick == null else quick.get_combined_minimum_size().x + 20.0
		var strip_need := minf(float(maxi(ncards, 1)), float(FOLD_CARDS)) * (CARD_MIN_W + 6.0)
		fits = vp.x - 2.0 * MARGIN - LEADER_W - act_w - qw - 60.0 >= strip_need
	if fits:
		return list
	var keep: Array = list.slice(0, PRIMARY)
	_more = list.slice(PRIMARY)
	var mb := _action("more", "...", "More actions (%d)" % _more.size(), func(): _open_more(), "", "more")
	keep.append(mb)
	return keep


func _close_more() -> void:
	if _pop != null and is_instance_valid(_pop):
		for b in _pop.find_children("*", "Button", true, false):
			if b.get_parent() != null:
				b.get_parent().remove_child(b)
		_pop.get_parent().remove_child(_pop)
		_pop.queue_free()
	_pop = null


## The popover over the "..." button: the folded actions in a flow, in the bar's look, with a full-screen catcher
## behind it (a tap anywhere else closes it and is not a map tap).
func _open_more() -> void:
	if _pop != null and is_instance_valid(_pop):
		_close_more()
		return
	var mb: Button = find_child("act_more", true, false)
	var layer := get_parent()
	if mb == null or layer == null or _more.is_empty():
		return
	var vp: Vector2 = s._vp()
	var catcher := Button.new()
	catcher.name = "more_catcher"
	catcher.flat = true
	catcher.focus_mode = Control.FOCUS_NONE
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	catcher.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	catcher.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	catcher.pressed.connect(_close_more)
	var pc := PanelContainer.new()
	pc.name = "more_pop"
	pc.add_theme_stylebox_override("panel", Kit.box(Color(0.07, 0.085, 0.075, 0.98), 6.0, 8))
	var fl := Kit.flow(4)
	fl.name = "more_flow"
	var per_row := mini(_more.size(), maxi(2, int((vp.x - 2.0 * MARGIN - 24.0) / ((ACT_W_PHONE if phone else ACT_W) + 4.0))))
	per_row = mini(per_row, 6)
	fl.custom_minimum_size.x = per_row * ((ACT_W_PHONE if phone else ACT_W) + 4.0) - 4.0
	for b in _more:
		fl.add_child(b)
		(b as Button).pressed.connect(_close_more, CONNECT_DEFERRED)
	pc.add_child(fl)
	catcher.add_child(pc)
	layer.add_child(catcher)
	_pop = catcher
	# above the bar, its right edge on the "..." button's, kept inside the viewport. The flow's own minimum height is
	# one row's, so the panel's size is worked out from the rows the buttons wrap into.
	var bw := (ACT_W_PHONE if phone else ACT_W) + 4.0
	var rows := ceili(float(_more.size()) / float(per_row))
	var bh: float = (_more[0] as Button).get_combined_minimum_size().y
	var sz := Vector2(per_row * bw - 4.0 + 12.0, rows * (bh + 4.0) - 4.0 + 12.0)
	pc.custom_minimum_size = sz
	pc.size = sz
	var br := mb.get_global_rect()
	var x := clampf(br.end.x - sz.x, MARGIN, maxf(MARGIN, vp.x - sz.x - MARGIN))
	var y := maxf(MARGIN, get_global_rect().position.y - sz.y - 4.0)
	pc.position = Vector2(x, y)


## Card width: the widest that lets n cards fit the strip on a desktop.
func _card_w(n: int, actions_n: int) -> float:
	if phone:
		return CARD_W_PHONE
	var vp: Vector2 = s._vp()
	var act_w := ceili(actions_n / 2.0) * (ACT_W + 4.0)
	var avail := vp.x - 2.0 * MARGIN - LEADER_W - act_w - 60.0
	if n <= 0:
		return CARD_W
	return clampf(floorf((avail - 6.0 * n) / n), CARD_MIN_W, CARD_W)


func _card_h() -> float:
	return (PHONE_H if phone else DESK_H) - 12.0 - (4.0 if phone else 14.0)


func _card(ty: int, men: int, full: int, fac: int, ak := -1, u: Dictionary = {}) -> UnitCard:
	var c := UnitCard.new(0.0, _card_h())
	c.ty = ty
	c.ak = ak
	c.vet = Traits.vet_of(u)
	c.vet_tip = Traits.vet_short(u)
	c.men = men
	c.full = maxi(full, 1)
	c.faction = fac
	c.col = CData.faction_color(fac) if fac >= 0 else Color(0.5, 0.5, 0.5)
	c.title = CData.unit_short(UT.key_of(ty), fac)   # the card is narrow: the short name
	c.pips = UT.tier_of(ty)
	c.tooltip_text = CData.unit_name(UT.key_of(ty), fac)
	if ak >= 0:
		c.tooltip_text += ", " + Traits.ammo_adj(ak)
	if c.vet_tip != "":
		c.tooltip_text += "\n" + c.vet_tip  # (veterancy: "Seasoned: 2 stars, 11 battles")
	return c


# -------------------------------------------------------------- army ---

func _status(a: Dictionary) -> Array:
	var ps: Dictionary = s.ps
	var id := int(a["id"])
	if int(a["busy"]) != 0:
		return ["In a battle", Kit.COL_BAD]
	var role := CRules.siege_role(ps, a)
	if role == 1:
		return ["Besieging %s: %s" % [CData.REGIONS[int(a["r"])]["city"], _stores(int(a["r"]))], Kit.COL_GOLD]
	if role == 2:
		return ["Besieged: %s" % _stores(int(a["r"])), Kit.COL_BAD]
	var p6: Dictionary = s.plan6(id)
	if p6.is_empty():
		var rg := int(a["r"])
		if CState.stance(a) == CData.ST_RAID and CState.grid_on(ps) and CRules.raid_map(ps)[rg] == int(a["f"]):
			return ["Raiding %s: +%d a turn" % [CData.REGIONS[rg]["city"], CRules._base_income(ps, rg) * CData.RAID_PCT / 100], Kit.COL_GOLD]
		var tres: int = MapOverlay.trespass_owner(ps, int(a["f"]), int(a["r"])) if int(a["f"]) == s.f else -1
		if tres >= 0:
			return ["Trespassing in %s's land" % CData.faction_name(tres), Color(1.0, 0.55, 0.1)]
		return ["Holding position", Kit.COL_DIM]
	var kind: String = s.move_kind(id)
	var verb: String = {"inside": "Going inside", "siege": "Laying siege", "join": "Joining the siege", "assault": "Storming",
		"relief": "Relieving", "merge": "Marching to merge", "attack": "Attacking", "sally": "Sallying", "raid": "Raiding"}.get(kind, "Marching")
	if int(p6.get("fleet", -1)) >= 0:
		verb = "Boarding fleet on arriving"
	var rt: Dictionary = s.route6(id)
	var when := ""
	if rt.has("why"):
		return ["Cannot march: %s" % str(rt["why"]), Kit.COL_BAD]
	if not (rt.get("t", []) as Array).is_empty():
		var last := int(rt["t"][-1])
		when = ", arrives this turn" if last == 0 else (", next turn" if last == 1 else ", in %d turns" % (last + 1))
	return [verb + when, Kit.COL_GOOD if kind in ["move", "inside", "merge"] else Kit.COL_BAD]


## "3 turns of stores left" of the siege record at region r (CState.siege_at's "supply": the turns the besieged hold
## out; each turn takes one, two while a blockade by sea stops the supply, CRules.end_turn).
func _stores(r: int) -> String:
	var n := int(CState.siege_at(s.ps, r).get("supply", 0))
	return "%d turn%s of stores left" % [n, "" if n == 1 else "s"]


## The army's summary line: men, companies, the stance's word.
func _army_line(a: Dictionary) -> String:
	var n := CState.unit_count(a)
	return "%d men, %d compan%s, %s" % [CState.men(a), n, "y" if n == 1 else "ies", str(CData.STANCE_NAMES.get(CState.stance(a), "Default")).replace("Default", "March")]


func _build_army(id: int) -> void:
	var ps: Dictionary = s.ps
	var a := CState.army(ps, id)
	var af := int(a["f"])
	var mine: bool = af == s.f
	var r := int(a["r"])
	var units: Array = a["units"]
	var busy := int(a["busy"]) != 0
	var role := CRules.siege_role(ps, a)
	var city := str(CData.REGIONS[r]["city"])
	var hero: Dictionary = CChars.in_slot(ps, id, CChars.SLOT_HERO)
	var title := "%s army" % CData.FACTIONS[af]["adj"]
	var sub := "at %s" % city
	if not hero.is_empty():
		title = str(hero.get("name", title))
		sub = "%s army at %s" % [CData.FACTIONS[af]["adj"], city]
	var arriving: Array = s.panels._army_recruits(id) if mine else []
	var up := 0
	for u in units:
		up += CState.upkeep_of(CState.unit_type(u))
	var cur := CState.stance(a)
	var stats: Array = []
	stats.append(_stat("men", "%d" % CState.men(a), "Men in the army"))
	stats.append(_stat("units", "%d/%d%s" % [CState.unit_count(a), CData.ARMY_MAX, " +%d" % arriving.size() if not arriving.is_empty() else ""],
		"Units of %d the army can hold%s" % [CData.ARMY_MAX, " (recruits arriving at the end of the turn)" if not arriving.is_empty() else ""]))
	stats.append(_stat("move", "%d/%d" % [CState.mp(a), CState.full_mp(ps, a)], "Movement points left this turn / in a full turn"))
	stats.append(_stat(str(Panels.STANCE_ICONS.get(cur, "stance_default")), str(STANCE_SHORT.get(cur, "March")),
		"Stance: %s" % str(CData.STANCE_NAMES.get(cur, "Default"))))
	if mine:
		stats.append(_stat("coin", "-%d/turn" % up, "Upkeep: what the army costs a turn (not the treasury)", Kit.COL_GOLD))
	if role != 0:
		var sg := CState.siege_at(ps, r)
		if not sg.is_empty():
			stats.append(_stat("forage", "%d" % int(sg.get("supply", 0)), "Turns of supplies left in the siege"))
	for c in CChars.of_army(ps, id):
		if int(CChars.slot_of(str(c["kind"]))) != CChars.SLOT_HERO:
			stats.append(_stat(Panels.char_glyph(str(c["kind"])), "", "%s: %s" % [CChars.slot_name(CChars.slot_of(str(c["kind"]))), str(c.get("name", ""))]))
	var stt := _status(a)
	var leader := _leader(af, title, sub, CData.faction_color(af).lightened(0.45), stats, str(stt[0]), stt[1], _army_line(a))
	# Actions.
	var acts: Array = []
	var sel: Array = s.panels._split_sel.get(id, [])
	var p6: Dictionary = s.plan6(id) if mine and not busy else {}
	if mine and not busy:
		if role != 2:
			var nxt: int = s.panels.next_stance(a)
			var rwhy: String = SeaRead.raid_why(ps, s.f, a)
			acts.append(_action(str(Panels.STANCE_ICONS[cur]), str(STANCE_SHORT.get(cur, "March")),
				"Stance: %s. %s\nTap for %s.%s" % [CData.STANCE_NAMES[cur], str(Panels.STANCE_HELP.get(cur, "")), CData.STANCE_NAMES[nxt],
					"\n" + rwhy + " (Raid is not offered here)." if rwhy != "" else ""],
				func(): s.panels._set_stance6(id, nxt), "", "stance"))
		if not p6.is_empty():
			var kind: String = s.move_kind(id)
			if kind in ["siege", "join", "assault"]:
				var assault := int(p6["mode"]) == CData.MODE_ASSAULT
				acts.append(_action("siege", "Siege", "On arrival: lay siege", func(): s.set_move_mode(id, CData.MODE_SIEGE), "", "arrive_siege", not assault))
				acts.append(_action("assault", "Assault", "On arrival: storm the walls", func(): s.set_move_mode(id, CData.MODE_ASSAULT), "", "arrive_assault", assault))
			acts.append(_action("cancel", "Cancel", "Cancel this army's march", func():
				s.set_move6(id, int(p6["cell"]), int(p6["tgt"]))
				s.select_army(id), "", "cancel_move"))
		if role == 1:
			var sr := r
			acts.append(_action("siege", "Siege", "The siege of %s: assault, withdraw" % CData.REGIONS[sr]["city"], func(): s.select_region(sr), "", "siege"))
		elif role == 2:
			acts.append(_action("sally", "Sally", "Sally out: select this army and tap a besieger on the map", func():
				s.show_toast("To sally: with this army selected, tap a besieger on the map."), "", "sally"))
		var nsel := sel.size()
		if role == 0:
			acts.append(_action("split", "Split", "Split the picked units off into a new army (tap unit cards to pick them)", func(): s.panels._split(id),
				"Tap unit cards to pick the units to split off" if nsel == 0 else ("Leave at least one unit behind" if nsel >= units.size() else ""), "split"))
		var parts: Array = s.panels._partners(ps, a)
		var merge_to := -1
		for o in parts:
			if int(o["f"]) == af and CRules.merge_check(ps, af, id, int(o["id"])) == "":
				merge_to = int(o["id"])
				break
		if not parts.is_empty():
			if merge_to >= 0:
				var mt := merge_to
				acts.append(_action("merge", "Merge", "Merge into the army beside it (%d units)" % CState.unit_count(CState.army(ps, mt)), func():
					s.panels._split_sel.erase(id)
					if s.add_order({"t": "merge", "army": id, "into": mt}) == "":
						s.select_army(mt), "", "merge"))
			acts.append(_action("exchange", "Exchange", "Trade units with the army beside it", func(): s.panels.show_exchange(id, -1), "", "exchange"))
		var rr := CRules.recruit_region(ps, a)
		if rr >= 0 and role == 0:
			acts.append(_action("recruit", "Recruit", "Recruit into this army at %s" % CData.REGIONS[rr]["city"],
				func(): s.panels.show_army_recruit(id), "This army is marching: cancel its move to recruit" if not p6.is_empty() else "", "recruit"))
		if role == 0:
			acts.append(_action("disband", "Disband", "Disband the picked units (their men go home)", func(): s.panels._disband(id),
				"Tap unit cards to pick the units to disband" if nsel == 0 else "", "disband"))
		if CFleet.on(ps):
			for fl in CFleet.fleets_of(ps, s.f):
				if CFleet.near_fleet(a, fl):
					var fid := int(fl["id"])
					var why := CFleet.embark_check(ps, s.f, id, fid)
					acts.append(_action("embark", "Board", "Board the fleet beside it (%d of %d places taken)" % [CFleet.carried_units(fl), CFleet.capacity(fl)],
						func(): s.embark(id, fid), why, "board"))
					break
	if not mine and not busy and s.f >= 0 and CState.grid_on(ps) and CState.at_war(ps, s.f, af):
		var ch: Array = s.panels.attacker_for(id)
		var by := int(ch[0])
		acts.append(_action("war", "Attack", "Attack them with your strongest army that reaches them this turn", func(): s.panels.attack_with(by, id),
			str(ch[1]), "attack"))
	if mine and s.set_size() > 1:
		acts.insert(0, _set_back_action())
	acts.append(_details_action())
	# Cards.
	var cw := _card_w(units.size() + arriving.size(), acts.size())
	var cards: Array = []
	# Drag a card (mouse: press and move; touch: hold until it lifts) to change
	# the order the army takes the field in: an "arrange" order, as in Details.
	var reorder: DragReorder = null
	if mine and not busy and units.size() > 1:
		reorder = DragReorder.new()
		reorder.name = "unit_reorder"
		reorder.vertical = false
		reorder.moved.connect(func(from: int, to: int): s.panels._arrange(id, from, to))
		reorder.held.connect(func(i: int): s.open_unit_page(CState.unit_type(units[i]), Callable(), "", af, UT.ammo_index(str(units[i].get("ak", ""))),
			units[i], id, i))
	for k in units.size():
		var u: Dictionary = units[k]
		var ty := CState.unit_type(u)
		var uak := UT.ammo_index(str(u.get("ak", "")))
		var c := _card(ty, int(u["n"]), UT.size_of(ty), af, uak, u)
		c.name = "unit_card_%d" % k
		if u.has("rt"):
			c.sub = "retrains"  # (a Retrain this turn: the tier-2 row at the end of the turn)
			c.tooltip_text += "\nRetrains as %s at the end of the turn" % CData.unit_name(str(u["rt"][0]), af)
		c.custom_minimum_size.x = cw
		c.selected = sel.has(k)
		var kk := k
		c.pressed.connect(func():
			if not mine or busy:
				s.open_unit_page(ty, Callable(), "", af, uak, u, id, kk)
				return
			var cur_sel: Array = s.panels._split_sel.get(id, [])
			if cur_sel.has(kk):
				cur_sel.erase(kk)
			else:
				cur_sel.append(kk)
			s.panels._split_sel[id] = cur_sel
			s.select_army(id))
		if reorder != null:
			reorder.items.append(c)
			c.gui_input.connect(func(e: InputEvent): reorder.feed(e, kk))
		else:
			c.long_pressed.connect(func(): s.open_unit_page(ty, Callable(), "", af, uak, u, id, kk))
		cards.append(c)
	for k in arriving.size():
		var rty := UT.index_of(str(arriving[k]["unit"]))
		var ac := _card(rty, -1, UT.size_of(rty), af)
		ac.name = "arriving_card_%d" % k
		ac.custom_minimum_size.x = cw
		ac.dim = true
		ac.sub = "joins"
		ac.tooltip_text = "%s: joins at the end of the turn" % CData.unit_name(UT.key_of(rty), af)
		var ro: Dictionary = arriving[k]
		ac.tooltip_text += " (tap to cancel the recruit)"
		ac.pressed.connect(func(): s.remove_orders(func(o): return is_same(o, ro)))
		ac.long_pressed.connect(func(): s.open_unit_page(rty, Callable(), "", af))
		cards.append(ac)
	var extra: Array = []
	if reorder != null:
		extra.append(reorder)
	_assemble(leader, cards, extra, acts)
	if reorder != null and _strip != null:
		reorder.scroll = _strip


# -------------------------------------------------------------- city ---

## The quick recruit chips beside Recruit: the first QUICK_MAX units the raise dialog lists (its order: the unit
## groups, the dialog's `_grouped` filter), each with the short name and the price; a tap queues one recruit of a new
## army (the order the dialog's Raise army sends); greyed, and a tap says why, when the turn's slots are used or the
## gold is short (CRules.recruit_options' own refusal).
func _quick_chips(r: int) -> Control:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var groups: Array = []
	for g in Traits.GROUP_LABEL.size():
		groups.append([])
	for o in Panels.best_options(ps, f, r):
		if Panels._is_locked(str(o["why"])):
			continue
		(groups[Traits.group_of(UT.index_of(str(o["t"])))] as Array).append(o)
	var list: Array = []
	for g in groups:
		list.append_array(g)
	if list.is_empty():
		return null
	var box := Kit.vbox(1)
	box.name = "quick_recruit"
	var cap := Kit.label("Quick recruit", 10, Kit.COL_DIM)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(cap)
	var row := Kit.hbox(3)
	row.name = "quick_row"
	var bh := (PHONE_H - 26.0 - 14.0) if phone else (ACT_H - 8.0)
	for k in mini(QUICK_MAX, list.size()):
		var o: Dictionary = list[k]
		var key := str(o["t"])
		var price := int(o["price"])
		var nm := CData.unit_short(key, f)
		var b := Button.new()
		b.name = "quick_" + key
		b.text = "%s\n%d" % [nm, price]
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_CHAR
		b.add_theme_font_size_override("font_size", 11)
		b.custom_minimum_size = Vector2(ACT_W_PHONE if phone else 58.0, bh + 14.0 if not phone else bh)
		for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			var sb := Kit.box(_btn_col(st, false), 2.0, 6)
			sb.content_margin_left = 1.0
			sb.content_margin_right = 1.0
			b.add_theme_stylebox_override(st, sb)
		var why := "" if o["ok"] else CData.local_text(str(o["why"]), f)
		b.tooltip_text = "Queue one %s (%d) for a new army at %s" % [CData.unit_name(key, f), price, CData.REGIONS[r]["city"]]
		if why != "":
			b.tooltip_text += "\n" + why
			b.modulate = Color(1, 1, 1, 0.45)
			b.pressed.connect(func():
				AudioFx.play("refused", 0.9, 0.0, "ui")
				s.show_toast(why))
		else:
			b.pressed.connect(AudioFx.click)
			b.pressed.connect(func(): s.add_order({"t": "recruit", "r": r, "unit": key, "new": 1}))
		row.add_child(b)
	box.add_child(row)
	return box



func _build_region(r: int) -> void:
	var ps: Dictionary = s.ps
	var f: int = s.f
	var rd: Dictionary = CData.REGIONS[r]
	var rs: Dictionary = ps["regions"][r]
	if not FogView.region_seen(r):
		# (fog) out of sight: the owner as last seen and when, nothing else
		var fo := FogView.shown_owner(ps, r)
		var ft := FogView.last_seen(ps, r)
		var fl := _leader(fo, str(rd["city"]), "Out of sight", CData.faction_color(fo).lightened(0.45) if fo >= 0 else Kit.COL_DIM, [],
			"Never seen" if ft < 0 else "As of turn %d: %s" % [ft, CData.faction_name(fo) if fo >= 0 else "independent"], Kit.COL_GOLD)
		_assemble(fl, [], [], [_details_action()])
		return
	var o := int(rs["owner"])
	var mine := o == f and f >= 0
	var lvl := int(rs["level"])
	var w := CState.walls(ps, r)
	var gar := CRules.garrison(ps, r)
	var gmen := 0
	for g in gar:
		gmen += int(g["n"])
	var sg := CState.siege_at(ps, r)
	var oname := CData.faction_name(o) if o >= 0 else "Independent"
	var stats: Array = []
	stats.append(_stat("income", "%d" % CRules.region_income(ps, r), "Income a turn"))
	stats.append(_stat("coin", "%d" % int(rd["wealth"]), "Wealth of the land"))
	stats.append(_stat("walls", "%d" % w, "Walls level %d" % w))
	stats.append(_stat("men", "%d" % gmen, "Garrison: %d men at %d%% strength" % [gmen, int(rs["gar"])]))
	var status := "Level %d of %d" % [lvl + 1, CData.LEVEL_NAMES.size()]
	var scol := Kit.COL_DIM
	var rbi: Dictionary = SeaRead.blockade_info(ps, f, r)
	var rtip := ""
	if not sg.is_empty():
		var tn := int(ps["turn"]) - int(sg["turn"])
		status = "Besieged by %s, turn %d: %s" % [CData.faction_name(int(sg["f"])), tn, _stores(r)]
		scol = Kit.COL_BAD
		stats.append(_stat("forage", "%d" % int(sg["supply"]), "Turns of supplies left in the siege"))
	elif not CState.battle_at(ps, r).is_empty():
		status = "A battle is pending here"
		scol = Kit.COL_BAD
	elif CRules.raider(ps, r) >= 0:
		status = "Raided by %s" % CData.faction_name(CRules.raider(ps, r))
		scol = Kit.COL_BAD
	elif not rbi.is_empty():
		status = str(rbi["short"])   # (Reading the sea) the blockade's numbers; the tooltip adds the rule
		scol = Kit.COL_BAD if int(rbi["held"]) == 1 and o == f else Kit.COL_GOLD
		rtip = "%s\n%s%s" % [str(rbi["line"]), str(rbi["rule"]), ("\n" + str(rbi["tip"])) if str(rbi["tip"]) != "" else ""]
	elif o != f and o >= 0 and f >= 0:
		match CState.dip(ps, f, o):
			CState.WAR:
				status = "At war with you"
				scol = Kit.COL_BAD
			CState.ALLIED:
				status = "Your ally"
				scol = Kit.COL_GOOD
			_:
				status = "At peace with you"
	var leader := _leader(o, str(rd["city"]), "%s of %s" % [CData.LEVEL_NAMES[lvl], oname], CData.faction_color(o).lightened(0.45) if o >= 0 else Kit.COL_DIM, stats, status, scol, "", rtip)
	# Actions.
	var acts: Array = []
	var grid := CState.grid_on(ps)
	if mine and grid:
		var why := Panels.raise_why(ps, f, r)
		var yt: Array = s.panels.ship_tab(r)
		if why != "" and bool(yt[0]) and str(yt[1]) == "":
			why = ""  # nothing to raise, but ships to build
		acts.append(_action("raise", "Recruit", "Raise a new army here%s (to add to an army, select it)" % (" or build ships" if bool(yt[0]) else ""),
			func(): s.panels.show_raise(r, s.panels.raise_tab_for(r)), why, "recruit"))
		acts.append(_action("build", "Build", "Buildings of this city: queue one", func(): s.panels.show_build(r), "", "build"))
	acts.append(_action("view_map", "City map", "The battle map of this settlement", func(): s.panels.show_city_map(r), "", "city_map"))
	if not sg.is_empty():
		var bs := CRules.besiegers(ps, r)
		var mine_b: Array = []
		for a in bs:
			if int(a["f"]) == f:
				mine_b.append(a)
		if not mine_b.is_empty():
			var ordered: bool = s.panels._has_order("assault", r)
			var leaving: bool = s.panels._withdrawing(mine_b, r)
			var no_assault := CRules.can_assault(ps, f, r)
			acts.append(_action("assault", "Assault", "Storm the walls at the end of the turn", func():
				s.panels._cancel_withdraw(mine_b, r)
				s.add_order({"t": "assault", "r": r})
				s.select_region(r), "Already ordered" if ordered else no_assault, "siege_assault", ordered))
			if ordered or leaving:
				acts.append(_action("siege", "Continue", "Keep up the siege instead", func():
					s.remove_orders(func(x): return str(x["t"]) == "assault" and int(x.get("r", -1)) == r)
					s.panels._cancel_withdraw(mine_b, r)
					s.select_region(r), "", "siege_continue"))
			acts.append(_action("withdraw", "Withdraw", "Lift the siege: the besiegers withdraw", func():
				s.remove_orders(func(x): return str(x["t"]) == "assault" and int(x.get("r", -1)) == r)
				s.panels._withdraw(mine_b, sg)
				s.select_region(r), "Already withdrawing" if leaving else "", "siege_withdraw", leaving))
		elif mine and not CRules.besieged_armies(ps, r).is_empty():
			acts.append(_action("sally", "Sally", "Sally out: select an army inside and tap a besieger on the map", func():
				s.show_toast("To sally: select an army inside (its banner under the city) and tap a besieger."), "", "sally"))
	elif f >= 0 and o != f and CState.at_war(ps, f, o) and CState.battle_at(ps, r).is_empty():
		var best := -1
		var best_d := 1000000
		var raider := -1
		for a in CState.armies_of(ps, f):
			if int(a["busy"]) != 0:
				continue
			var d := CGrid.cheb(CState.cell(a), CGrid.site(r))
			if d < best_d:
				best_d = d
				best = int(a["id"])
			if int(a["r"]) == r and raider < 0:
				raider = int(a["id"])
		var bid := best
		acts.append(_action("siege", "Besiege", "Select your nearest army, then tap the city to march on it", func():
			s.select_army(bid)
			s.show_toast("Army selected: tap the city again on the map to lay siege to it."),
			"No army of yours is free" if best < 0 else "", "besiege"))
		if raider >= 0:
			var rid := raider
			var ra := CState.army(ps, rid)
			var rwhy2: String = SeaRead.raid_why(ps, f, ra)
			acts.append(_action("raid", "Raid", "Put the army standing here on a raid: it takes part of the income",
				func(): s.panels._set_stance6(rid, 4), "Already raiding" if CState.stance(ra) == 4 else rwhy2, "raid", CState.stance(ra) == 4))
	acts.append(_details_action())
	# Cards: the garrison, then the building chips.
	var cw := _card_w(gar.size(), acts.size())
	var cards: Array = []
	for k in gar.size():
		var g: Dictionary = gar[k]
		var ty := UT.index_of(str(g["t"]))
		var c := _card(ty, int(g["n"]), int(g["full"]), o)
		c.name = "garrison_card_%d" % k
		c.custom_minimum_size.x = cw
		c.pressed.connect(func(): s.open_unit_page(ty, Callable(), "", o))
		c.long_pressed.connect(func(): s.open_unit_page(ty, Callable(), "", o))
		cards.append(c)
	var extra: Array = []
	if mine and grid:
		var chips: Array = []
		var bld: Array = rs["build"]
		for ci in CData.CHAINS.size():
			var ch: Dictionary = CData.CHAINS[ci]
			var cur := CState.building(ps, r, ci)
			var building: bool = not bld.is_empty() and int(bld[0]) == ci
			if cur == 0 and not building:
				continue
			var cshort := CData.chain_short(ci, f)
			var lab := "%s %d" % [CHIP_SHORT.get(cshort, cshort), cur]   # (the short name: the chip is narrow)
			var tip := "%s %d: %s" % [CData.chain_name(ci, f), cur, CData.chain_desc(ci, f)]
			if building:
				tip += "\nBuilding level %d: %d turn%s left." % [int(bld[1]), int(bld[2]), "" if int(bld[2]) == 1 else "s"]
			var chip := _action(CData.chain_icon(ci, f), ("%s >%d" % [CData.chain_short(ci, f), int(bld[1])]) if building else lab, tip,
				func(): s.show_toast(tip), "", "bld_" + str(ch["key"]), building)
			chip.custom_minimum_size = Vector2(ACT_W_PHONE if phone else 52.0, chip.custom_minimum_size.y if phone else ACT_H)
			chips.append(chip)
		if not chips.is_empty():
			var holder: Control
			if phone:
				var hb := Kit.hbox(4)
				hb.name = "building_row"
				for chp in chips:
					hb.add_child(chp)
				holder = hb
			else:
				var gd := GridContainer.new()
				gd.name = "building_row"
				gd.columns = maxi(1, ceili(chips.size() / 2.0))
				gd.add_theme_constant_override("h_separation", 4)
				gd.add_theme_constant_override("v_separation", 4)
				for chp in chips:
					gd.add_child(chp)
				holder = gd
			extra.append(_sep())
			extra.append(holder)
	_assemble(leader, cards, extra, acts, _quick_chips(r) if mine and grid and CRules.recruits_per_turn(ps, r) > 0 else null)


# --------------------------------------------------------- multi-select ---

func _commas(n: int) -> String:
	var t := str(absi(n))
	var out := ""
	while t.length() > 3:
		out = "," + t.substr(t.length() - 3) + out
		t = t.substr(0, t.length() - 3)
	return ("-" if n < 0 else "") + t + out


## "3 armies, 36 units, 4,120 men; 1 fleet, 9 ships, room for 24 units" (the set's totals; armies first).
func set_summary() -> String:
	var ps: Dictionary = s.ps
	var parts: Array = []
	var arm: Array = s.set_armies()
	if not arm.is_empty():
		var units := 0
		var men := 0
		for id in arm:
			var a := CState.army(ps, int(id))
			units += CState.unit_count(a)
			men += CState.men(a)
		parts.append("%d arm%s, %d unit%s, %s men" % [arm.size(), "y" if arm.size() == 1 else "ies", units, "" if units == 1 else "s", _commas(men)])
	var fls: Array = s.set_fleets()
	if not fls.is_empty():
		var ships := 0
		var room := 0
		for id in fls:
			var fl := CFleet.fleet(ps, int(id))
			ships += (fl["ships"] as Array).size()
			room += CFleet.capacity(fl) - CFleet.carried_units(fl)
		parts.append("%d fleet%s, %d ship%s, room for %d unit%s" % [fls.size(), "" if fls.size() == 1 else "s", ships, "" if ships == 1 else "s",
			room, "" if room == 1 else "s"])
	return "; ".join(parts)


func _set_back_action() -> Button:
	return _action("units", "Set (%d)" % s.set_size(), "Back to the whole selection (%s): orders go to all of it" % s.set_words(),
		func():
			s.set_detail = false
			s._after_set_change(), "", "set_back")


func _member_card(kind: String, id: int, cw: float) -> UnitCard:
	var ps: Dictionary = s.ps
	var c := UnitCard.new(cw, _card_h())
	var focus: bool = (kind == "a" and id == s.sel_army) or (kind == "f" and id == s.sel_fleet)
	c.name = ("member_army_%d" if kind == "a" else "member_fleet_%d") % id
	c.selected = focus
	c.no_pips = true
	if kind == "a":
		var a := CState.army(ps, id)
		var af := int(a["f"])
		var hero: Dictionary = CChars.in_slot(ps, id, CChars.SLOT_HERO)
		c.glyph = "units"
		c.title = str(hero.get("name", "")) if not hero.is_empty() else str(CData.REGIONS[int(a["r"])]["city"])
		var full := 0
		for u in a["units"]:
			full += UT.size_of(CState.unit_type(u))
		c.men = CState.men(a)
		c.full = maxi(full, 1)
		c.sub = "%d unit%s" % [CState.unit_count(a), "" if CState.unit_count(a) == 1 else "s"]
		c.col = CData.faction_color(af)
		c.tooltip_text = "%s: %s\n%d men, %d units, %s\nTap: its units and orders. Long press: take it out of the selection." % [
			s.army_label(id).substr(0, 1).to_upper() + s.army_label(id).substr(1), str(_status(a)[0]), CState.men(a), CState.unit_count(a), _army_line(a).split(", ")[-1]]
	else:
		var fl := CFleet.fleet(ps, id)
		var ff := int(fl["f"])
		var hull := 0
		for sh in fl["ships"]:
			hull += int(sh["h"])
		var ns := (fl["ships"] as Array).size()
		c.glyph = "ship"
		c.title = str(s.panels.sea_place(int(fl["x"]), int(fl["y"])))
		c.men = hull
		c.full = maxi(100 * ns, 1)
		c.sub = "%d ship%s" % [ns, "" if ns == 1 else "s"]
		c.col = CData.faction_color(ff)
		c.tooltip_text = "Fleet of %d ship%s, %d of %d places taken.\nTap: its ships and orders. Long press: take it out of the selection." % [
			ns, "" if ns == 1 else "s", CFleet.carried_units(fl), CFleet.capacity(fl)]
	var k := kind
	var i := id
	c.pressed.connect(func(): s.set_focus(k, i))
	c.long_pressed.connect(func(): s.add_to_set(k, i))
	return c


func _build_set() -> void:
	var ps: Dictionary = s.ps
	var fac: int = s.f
	var v := Kit.vbox(3)
	v.name = "leader_card"
	v.custom_minimum_size.x = SET_W_PHONE if phone else SET_W
	var head := Kit.hbox(8)
	head.add_child(Kit.faction_mark(fac, 30.0 if phone else 36.0))
	var tv := Kit.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tl := Kit.label("%d selected" % s.set_size(), 15, CData.faction_color(fac).lightened(0.45)) if phone else Kit.title("%d selected" % s.set_size(), 18, CData.faction_color(fac).lightened(0.45))
	tl.name = "leader_title"
	tl.custom_minimum_size.x = 40
	tv.add_child(tl)
	var sl := Kit.label(s.set_words() + (". Adding: tap to add" if s.add_mode else ""), 12, Kit.COL_GOLD if s.add_mode else Kit.COL_DIM)
	sl.name = "leader_sub"
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sl.custom_minimum_size.x = 40
	tv.add_child(sl)
	head.add_child(tv)
	v.add_child(head)
	var sm := Kit.label(set_summary(), 11, Kit.COL_TEXT, true)
	sm.name = "set_summary"
	sm.custom_minimum_size.x = (SET_W_PHONE if phone else SET_W) - 4.0   # (a wrapped label with a tiny minimum would claim a tall bar)
	sm.tooltip_text = sm.text
	v.add_child(sm)
	# Cards: one leader card per army, then per fleet (a long row scrolls).
	var members: Array = []
	for id in s.set_armies():
		members.append(["a", int(id)])
	for id in s.set_fleets():
		members.append(["f", int(id)])
	var acts: Array = []
	var arm: Array = s.set_armies()
	var fls: Array = s.set_fleets()
	if not arm.is_empty():
		var fa := CState.army(ps, int(arm[0]))
		var cur := CState.stance(fa)
		var nxt: int = s.panels.next_stance(fa)
		acts.append(_action(str(Panels.STANCE_ICONS[cur]), str(STANCE_SHORT.get(cur, "March")),
			"Stance of every selected army: %s (the first one's). Tap for %s for all of them." % [CData.STANCE_NAMES[cur], CData.STANCE_NAMES[nxt]],
			func(): s.stance_group(nxt), "", "stance"))
	var planned := false
	for id in arm:
		if not s.plan6(int(id)).is_empty():
			planned = true
	for id in fls:
		var vy: Array = s.planned_voyage(int(id))
		if int(vy[0]) >= 0 or int(vy[1]) >= 0:
			planned = true
	acts.append(_action("cancel", "Hold", "Take back every planned march and voyage of the selection",
		func(): s.hold_group(), "" if planned else "Nothing is planned to take back", "hold"))
	if arm.size() > 1:
		var tgt: int = int(arm[0])
		acts.append(_action("merge", "Merge", "Merge the other selected armies into the first (%s), within %d units; armies further off march and merge on arriving" % [s.army_label(tgt), CData.ARMY_MAX],
			func(): s.merge_group(s.set_armies(), tgt), "", "merge"))
	if not arm.is_empty() and not fls.is_empty():
		var room := 0
		for id in fls:
			var fl := CFleet.fleet(ps, int(id))
			room += CFleet.capacity(fl) - CFleet.carried_units(fl)
		acts.append(_action("embark", "Board", "Every selected army boards the selected fleets, first one then the next, until they are full (room for %d units)" % room,
			func(): s.board_set(), "", "board"))
	acts.append(_action("plus", "Add", "Tap armies and fleets on the map to add or remove them (Done ends it)",
		func():
			if s.add_mode:
				s.end_add_mode()
			else:
				s.enter_add_mode(), "", "add_mode", s.add_mode))
	acts.append(_action("deselect", "Clear", "Deselect everything", func(): s.deselect_all(), "", "clear"))
	var cw := _card_w(members.size(), acts.size()) + 10.0 if not phone else CARD_W_PHONE
	var cards: Array = []
	for m in members:
		cards.append(_member_card(str(m[0]), int(m[1]), clampf(cw, CARD_MIN_W + 6.0, 96.0) if not phone else CARD_W_PHONE))
	_assemble(v, cards, [], acts)


# ------------------------------------------------------------- fleet ---

## The fleet's summary: ships, troops aboard.
func _fleet_line(fl: Dictionary) -> String:
	var n := (fl["ships"] as Array).size()
	var line := "%d ship%s" % [n, "" if n == 1 else "s"]
	var u := CFleet.carried_units(fl)
	if u > 0:
		line += ", %d unit%s aboard" % [u, "" if u == 1 else "s"]
	return line


## Where a fleet holds a station now, in words: "Raiding <lane>: +<take> a turn" (CLanes.raiders and lane_state's
## "take") or "Blockading <port>: +<take> a turn" (CSea.blockader and blockade_take), "" none.
func _station(fl: Dictionary) -> String:
	var ps: Dictionary = s.ps
	var fid := int(fl["id"])
	if not CData.SEA_LANES.is_empty():
		var rt := CLanes.raiders(ps)
		for lane in CLanes.count():
			if rt.has(lane) and int((rt[lane] as Dictionary)["id"]) == fid:
				return SeaRead.raider_line(ps, fl, lane)   # "Raiding Havana - Veracruz: +18 a turn, cutting Spain 24"
	var rad := CSea.k("BLOCKADE_CELLS", 3)
	for r in CData.region_count():
		if CSea.blockader(ps, r) == int(fl["f"]) and CFleet.harbour(r) >= 0 and CGrid.cheb(CFleet.cell(fl), CFleet.harbour(r)) <= rad:
			return "Blockading %s: +%d a turn" % [CData.REGIONS[r]["city"], CSea.blockade_take(ps, r)]
	return ""



func _build_fleet(id: int) -> void:
	var ps: Dictionary = s.ps
	var fl := CFleet.fleet(ps, id)
	var ff := int(fl["f"])
	var mine: bool = ff == s.f
	var ships: Array = fl["ships"]
	var flota := CSea.is_flota(fl)
	var up := 0
	for sh in ships:
		up += int(CData.ship_row(str(sh["t"])).get("upkeep", 0))
	var place: String = s.panels.sea_place(int(fl["x"]), int(fl["y"]))
	var stats: Array = []
	stats.append(_stat("ship", "%d" % ships.size(), "Ships in the fleet"))
	stats.append(_stat("men", "%d/%d" % [CFleet.carried_units(fl), CFleet.capacity(fl)], "Units of troops aboard / places"))
	stats.append(_stat("move", "%d" % (CFleet.speed(fl) / 10), "Cells a turn on a beam reach"))
	if mine and not flota:
		stats.append(_stat("coin", "-%d/turn" % up, "Upkeep: what the army costs a turn (not the treasury)", Kit.COL_GOLD))
	var dkr := CFleet.docked(fl)
	var status := "Has sailed this turn" if int(fl.get("moved", 0)) != 0 else "In port at %s" % CData.REGIONS[dkr]["city"] if dkr >= 0 \
		else "In port" if CFleet.port_of(ps, fl, ff) >= 0 else "At sea"
	var vy: Array = s.planned_voyage(id) if mine else [-1, -1]
	var dko: int = s.dock_order(id) if mine else -1
	var casting: bool = mine and s.cast_off_planned(id)
	if mine and (int(vy[0]) >= 0 or int(vy[1]) >= 0):
		status = "Voyage planned"
		if dko >= 0:
			status = "Docking at %s" % CData.REGIONS[dko]["city"] if int(vy[0]) == CFleet.cell(fl) else "Sailing to dock at %s" % CData.REGIONS[dko]["city"]
	if casting:
		status = "Casting off"
	var shr := CFleet.supporting(ps, fl) if mine else -1
	if shr >= 0:
		status = "Supporting the shore at %s" % CData.REGIONS[shr]["city"]
	var planned := status == "Voyage planned" or dko >= 0 or casting or shr >= 0
	var station := _station(fl)
	if station != "" and not planned:
		status = station
	# (Reading the sea) off an enemy port (or bound for one): the blockade's numbers and the rule
	var bi: Dictionary = {} if flota else SeaRead.fleet_blockade(ps, s.f, fl, int(s.voyage_intent(id).get("r", -1)) if (mine and str(s.voyage_intent(id).get("kind", "")) == "blockade") else -1)
	var stip := ""
	var bcol := Kit.COL_GOOD if planned else (Kit.COL_GOLD if station != "" else Kit.COL_DIM)
	if not bi.is_empty() and (station == "" or station.begins_with("Blockading")):
		if station == "" and not planned:
			status = str(bi["short"])
			bcol = Kit.COL_GOLD
		stip = "%s\n%s%s" % [str(bi["line"]), str(bi["rule"]), ("\n" + str(bi["tip"])) if str(bi["tip"]) != "" else ""]
	var raid_danger := ""
	if mine and not flota and not (fl["carry"] as Array).is_empty() and (int(vy[0]) >= 0 or int(vy[1]) >= 0):
		var dgc := SeaRead.path_danger(ps, s.f, fl, CFleet.plan(ps, s.f, id, int(vy[0]), int(vy[1])))
		if int(dgc["risk"]) != 0:
			raid_danger = "Armies aboard are at stake in a sea battle"
			status = raid_danger
			bcol = Kit.COL_BAD
	var leader := _leader(ff, "The flota" if flota else "%s fleet" % CData.FACTIONS[ff]["adj"], place, CData.faction_color(ff).lightened(0.45), stats, status, bcol, _fleet_line(fl), stip)
	var acts: Array = []
	if mine and not flota and int(fl.get("moved", 0)) == 0:
		# (Docking) a fleet lying in port casts off (the same tap again takes the order back); one at sea docks.
		if casting:
			acts.append(_action("cancel", "Stay", "Stay in port: take the order to cast off back", func(): s.toggle_cast_off(id), "", "cast_off"))
		elif dkr >= 0 and dko < 0:
			acts.append(_action("move", "Cast off", "Cast off from the quay: the fleet lies off the port again, ready to sail or to fight", func(): s.toggle_cast_off(id), "", "cast_off"))
		elif not fl.has("sto") and dko < 0 and dkr < 0:
			acts.append(_action("ship", "Dock", "Dock in a port city of yours or an ally's: sheltered from storms and fights, repaired by the yard. At a dock it docks at once, elsewhere tap the city to sail in.", func(): s.start_dock(id), "", "dock"))
		if int(vy[0]) >= 0 or int(vy[1]) >= 0:
			acts.append(_action("cancel", "Cancel", "Cancel the voyage (whatever it was for: sail, blockade, raid, dock, landing)", func(): s.cancel_voyage(id), "", "cancel_voyage"))
		else:
			acts.append(_action("move", "Sail", "Tap the sea on the map to sail there, a lit beach to land the troops, an enemy fleet to attack it, your own fleet to join it", func():
				s.show_toast("Tap the sea to sail, a lit beach to land the troops aboard, an enemy fleet to attack, your own fleet to join it."), "", "sail"))
		# (Sea lanes) raid the richest enemy lane / blockade the richest enemy port in reach; a tap on a lane or a harbour
		# chooses one.
		if not s.raid_lanes_of(fl).is_empty():
			acts.append(_action("raid", "Raid", "Raid a lane: tap it on the map. Each lane shows what the raid pays you a turn (the fleet sails onto it and holds it; at the turn's end the lane pays %d%% less and you take %d%% of the cut); lanes of a faction you are not at war with say so." % [
				CData.LANE_RAID_PCT, CData.LANE_RAID_TAKE], func(): s.start_raid(id), "", "raid", s.raid_mode == id))
		# (2026-11-05) Support the shore: lie off the port town for the battle there (this turn and next).
		if shr >= 0:
			acts.append(_action("cancel", "Leave", "Stop supporting the shore at %s: the fleet keeps out of the battle there" % CData.REGIONS[shr]["city"],
				func(): s.toggle_shore(id), "", "shore"))
		elif CFleet.shore_check(ps, s.f, id) == "" and CFleet.shore_region(fl) >= 0:
			var sr := CFleet.shore_region(fl)
			acts.append(_action("siege", "Shore", "Support the shore at %s: the fleet stays where it lies, and in the battle for the town this turn or next its ships lie on the water, their guns firing on the land and a quarter of each crew ready to land in the boats" % CData.REGIONS[sr]["city"],
				func(): s.toggle_shore(id), "", "shore"))
		var bp: int = s.best_blockade(fl)
		if bp >= 0 and (fl["carry"] as Array).is_empty():
			acts.append(_action("siege", "Blockade", "Sail to an enemy port and blockade it: lie off its harbour, stronger than its own fleets there, and its sea trade and lanes pay nothing; a siege by land starves it sooner. Tap an enemy port (or right-click it) to choose; the blockade stands on arriving, however many turns away.",
				func(): s.start_blockade(id), "", "blockade"))
		for a in CState.armies_of(ps, s.f):
			if CFleet.near_fleet(a, fl):
				var aid := int(a["id"])
				acts.append(_action("embark", "Board", "Board an army of %d units" % CState.unit_count(a), func(): s.embark(aid, id),
					CFleet.embark_check(ps, s.f, aid, id), "board"))
				break
		var first_join := -1
		for o in CFleet.fleets_of(ps, s.f):
			if int(o["id"]) != id and not CSea.is_flota(o) and CGrid.cheb(CFleet.cell(o), CFleet.cell(fl)) <= 1:
				var oid := int(o["id"])
				acts.append(_action("merge", "Join", "Join the fleet alongside (%d ships)" % (o["ships"] as Array).size(), func():
					s.join_fleet(id, oid), "", "join" if first_join < 0 else "join_%d" % oid))
				if first_join < 0:
					first_join = oid
	if mine and not flota:
		var port := CFleet.port_of(ps, fl, ff)
		var yt: Array = s.panels.ship_tab(port) if port >= 0 else [false, ""]
		if bool(yt[0]):
			acts.append(_action("shipyard", CData.chain_short(CData.SHIPYARD, ff), "Build ships at %s" % CData.REGIONS[port]["city"],
				func(): s.panels.show_raise(port, "ship"), str(yt[1]), "shipyard"))
	if mine and s.set_size() > 1:
		acts.insert(0, _set_back_action())
	acts.append(_details_action())
	var cw := _card_w(ships.size(), acts.size())
	var cards: Array = []
	for k in ships.size():
		var sh: Dictionary = ships[k]
		var row := CData.ship_row(str(sh["t"]))
		var c := UnitCard.new(cw, _card_h())
		c.name = "ship_card_%d" % k
		c.glyph = "ship"
		c.title = str(row.get("name", sh["t"]))
		c.men = int(sh["h"])
		c.full = 100
		c.bar2 = clampf(float(int(sh["c"])) / 100.0, 0.0, 1.0)
		c.sub = "%d%%  %s" % [int(sh["h"]), CFleet.arms_text(row)]
		c.col = CData.faction_color(ff)
		c.tooltip_text = "%s: hull %d%%, crew %d%%, %s, carries %d.\n%s" % [c.title, int(sh["h"]), int(sh["c"]), CFleet.arms_text(row), int(row.get("cap", 0)), str(row.get("desc", ""))]
		c.pressed.connect(func(): s.show_toast(c.tooltip_text))
		cards.append(c)
	_assemble(leader, cards, [], acts)


# ------------------------------------------------------------- cards ---

## A unit (or ship) card: name, symbol in the side colour, tier pips,
## trait glyphs, strength bar with men / full.
class UnitCard extends Control:
	signal pressed
	signal long_pressed
	const LONG_PRESS_SEC := 0.5
	var ty := -1
	var glyph := ""            # a UI icon in place of a unit symbol (ships)
	var title := ""
	var men := 0               # -1: none (a planned recruit)
	var full := 1
	var bar2 := -1.0           # a second bar (crew), -1 none
	var col := Color(0.35, 0.6, 1.0)
	var faction := -1
	var selected := false
	var dim := false
	var sub := ""              # replaces "men/full" under the bar
	var pips := 0              # filled tier pips
	var ak := -1               # the special ammunition kind it carries (UT.AMMO row, -1 none): a badge on the symbol
	var vet := 0               # veterancy level 0-3: brass stars on a plate at the symbol's upper right (2026-11-06)
	var no_pips := false       # a set's member card: no tier pips
	var vet_tip := ""          # ... their tap hint ("Seasoned: 2 stars, 11 battles")
	var _press_t := -1.0
	var _long_fired := false
	var _hits: Array = []
	var _tap_hint := ""

	func _init(w: float, h: float) -> void:
		custom_minimum_size = Vector2(w, h)
		mouse_filter = Control.MOUSE_FILTER_STOP
		set_process(false)

	## Where the veterancy stars' plate is drawn (empty: no level): the symbol's upper right, inside the card.
	func vet_rect() -> Rect2:
		if vet <= 0:
			return Rect2()
		var compact := size.y < 90.0
		var fs := 10 if compact else 11
		var r := 13.0 if compact else 17.0
		var cy := fs + 5 + r
		var sr := 4.0 if compact else 4.5
		var vw := sr * 1.9 * vet + sr * 0.9
		var vh := sr * 2.6
		var c := Vector2(minf(size.x * 0.5 + r * 0.55 + vw * 0.5, size.x - vw * 0.5 - 2.0), cy - r * 0.78)
		return Rect2(c.x - vw * 0.5, c.y - vh * 0.5, vw, vh)

	func _make_custom_tooltip(_for_text: String) -> Object:
		if ty < 0 or men < 0:
			return null
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", Kit.box(Kit.PANEL_BG, 6.0, 6))
		var row := Kit.UnitRow.new(ty, men, col)
		row.faction = faction
		row.name_f = faction
		row.ak = ak
		row.vet = vet
		row.vet_tip = vet_tip
		p.add_child(row)
		return p

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_t = Time.get_ticks_msec() / 1000.0
				_long_fired = false
				_tap_hint = _hit_at(event.position)
				set_process(true)
			else:
				var inside := Rect2(Vector2.ZERO, size).has_point(event.position)
				var was := _press_t >= 0.0
				_press_t = -1.0
				set_process(false)
				if was and inside and not _long_fired and _tap_hint != "" and _tap_hint == _hit_at(event.position):
					Kit.show_hint(_tap_hint)
				elif was and inside and not _long_fired:
					pressed.emit()
			queue_redraw()
			accept_event()
		elif event is InputEventMouseMotion and _press_t >= 0.0:
			if not Rect2(Vector2.ZERO, size).has_point(event.position):
				_press_t = -1.0
				set_process(false)
				queue_redraw()

	## The drag helper took the press (a lifted card presses nothing).
	func cancel_press() -> void:
		_press_t = -1.0
		set_process(false)
		queue_redraw()

	func _hit_at(pos: Vector2) -> String:
		for h in _hits:
			if (h[0] as Rect2).grow(2).has_point(pos):
				return str(h[1])
		return ""

	func _process(_delta: float) -> void:
		if _press_t >= 0.0 and not _long_fired and Time.get_ticks_msec() / 1000.0 - _press_t >= LONG_PRESS_SEC:
			_long_fired = true
			_press_t = -1.0
			set_process(false)
			queue_redraw()
			long_pressed.emit()

	func _draw() -> void:
		var sz := size
		_hits = []
		var compact := sz.y < 90.0
		var a := 0.55 if dim else 1.0
		var bg := Color(1, 1, 1, 0.14) if selected else Color(1, 1, 1, 0.06)
		if _press_t >= 0.0:
			bg = Color(1, 1, 1, 0.24)
		draw_rect(Rect2(Vector2.ZERO, sz), bg)
		if selected:
			Kit.draw_trim(self, Rect2(Vector2.ZERO, sz), 2.0, 9.0)   # the gold trim: only the selected card has it
		var font := ThemeDB.fallback_font
		var fs := 10 if compact else 11
		draw_string(font, Vector2(3, fs + 2), title, HORIZONTAL_ALIGNMENT_CENTER, sz.x - 6, fs,
			Color(1, 1, 1, a) if ak < 0 else Color(Traits.ammo_color(ak).lightened(0.35), a))   # (a special arrow: the title in its colour)
		var r := 13.0 if compact else 17.0
		var cy := fs + 5 + r
		var cx := sz.x * 0.5
		if glyph != "":
			draw_circle(Vector2(cx, cy), r, Color(col, a))
			draw_arc(Vector2(cx, cy), r, 0, TAU, 20, Color(0, 0, 0, 0.75), 1.5, true)
			IconRaster.draw_icon(self, glyph, Rect2(cx - r * 0.75, cy - r * 0.75, r * 1.5, r * 1.5), Color(1, 1, 1, 0.95 * a))
		elif ty >= 0:
			Icons.draw_marker(self, Icons.icon_of(ty), Vector2(cx, cy), r, Color(col, a))
		if ak >= 0:
			# The special arrow it carries: a dark badge ringed in the kind's colour on the symbol's lower right corner.
			var br := 8.0 if compact else 9.0
			var bc := Vector2(cx + r * 0.8, cy + r * 0.72)
			var kc := Traits.ammo_color(ak)
			draw_circle(bc, br, Color(0.1, 0.09, 0.07, 0.95 * a))
			draw_arc(bc, br, 0, TAU, 20, Color(kc, a), 1.5, true)
			IconRaster.draw_icon(self, Traits.ammo_icon(ak), Rect2(bc.x - br * 0.72, bc.y - br * 0.72, br * 1.44, br * 1.44), Color(kc, a))
		if vet > 0:
			# Veterancy: 1-3 brass stars on a dark plate ringed in brass at the symbol's upper right (the arrow badge's
			# pattern; the tier pips stay on the left edge, the arrow badge on the lower right).
			Kit.draw_vet_badge(self, vet_rect().get_center(), vet, 4.0 if compact else 4.5, a)  # (no tap hint: a finger lands on the card)
		# Tier pips down the left edge (the tier; veterancy is the stars).
		for k in (0 if no_pips else 3):
			var py := cy + (k - 1) * 8.0
			var on := (2 - k) < pips
			draw_circle(Vector2(6, py), 2.4, Color(1.0, 0.85, 0.3, a) if on else Color(1, 1, 1, 0.13))
		# Trait glyphs under the symbol.
		if ty >= 0 and (men >= 0 or sub != ""):
			var tl: Array = Traits.traits(ty, faction)
			var gs := 12.0 if compact else 14.0
			var n := mini(tl.size(), 3)
			var gx := cx - (n * (gs + 3.0) - 3.0) * 0.5
			var gy := cy + r + (3.0 if compact else 4.0)
			for k in n:
				var rc := Rect2(gx + k * (gs + 3.0), gy, gs, gs)
				IconRaster.draw_icon(self, str(Traits.TRAIT_ICONS[tl[k]]), rc, Color(1, 0.9, 0.6, a))
				# (no tap hint on a glyph: the middle of a card is where a finger lands; the hover row has the traits)
		# Strength bar and numbers.
		var bw := sz.x - 12.0
		var by := sz.y - (22.0 if compact else 26.0)
		if men >= 0:
			var frac := clampf(float(men) / full, 0.0, 1.0)
			var bc := Kit.COL_GOOD if frac > 0.66 else (Kit.COL_GOLD if frac > 0.33 else Kit.COL_BAD)
			draw_rect(Rect2(6, by, bw, 7), Color(1, 1, 1, 0.14))
			draw_rect(Rect2(6, by, bw * frac, 7), Color(bc, 0.85 * a))
			if bar2 >= 0.0:
				draw_rect(Rect2(6, by + 9, bw, 4), Color(1, 1, 1, 0.14))
				draw_rect(Rect2(6, by + 9, bw * bar2, 4), Color(0.6, 0.75, 1.0, 0.85 * a))
		var t := "%d/%d" % [men, full] if sub == "" else sub
		if men < 0 and sub == "":
			t = ""
		draw_string(font, Vector2(3, sz.y - 3), t, HORIZONTAL_ALIGNMENT_CENTER, sz.x - 6, fs, Color(Kit.COL_DIM, a))
