extends "res://game/hud.gd"
## The sea battle's HUD (2026-11-13, docs/design/ui.md "The sea battle HUD in line with the land's"): the LAND Hud
## (game/hud.gd) itself, built over a stand-in for its sim, with the sea's parts put in its places. The top bar (wood band,
## gold rule, Withdraw, Ships, Keys, Pause, the speed button and its slider, the menu), the card strip (CardFace, drag to
## reorder, status marks), the command bar (chips in clusters, More, the options popover, the long-press explanation), the
## group capsule and Add, the control-group chips, the Go bar, the Undo toast, the weather chip and plate, the deployment
## bar and the result card are the land's own widgets; this script only supplies the sea's content for them. The wind rose,
## the broadside gauges, the boarding inset, sail state and shot kinds stay the sea's. View only: it reads the sea sim and
## emits signals; game/sea_battle.gd turns them into sim orders.

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const SeaBook := preload("res://game/sea_book.gd")
const SeaMarks := preload("res://game/sea_marks.gd")

signal sea_chip(key: String)        # a single-action chip: "board", "hold", "flee", "douse", "light"
signal follow_toggled(on: bool)     # the follow chit (3D)
signal key_pressed                  # (unused: the Key panel is in the menu)

var sea                              # SeaSim
var rose: Control = null             # the wind rose, in the top bar's left (drawn by game/sea_battle.gd)
var follow_button: Button = null
var key_button: Button = null
var withdraw_sea_button: Button = null
var sea_deploying := false           # the deployment bar is up (top_height)
var form_seg: Kit.Segmented = null   # the deployment's formation capsule
var _sea_chips := {}                 # key -> chip
var _classes := {}                   # group kind -> Array of ship ids
var _sea_ok := Callable()            # (key, ship) -> bool: does the chip apply to that ship (dims it when not every one has it)
var _tips_key := ""
const UNDER_FIRE_TICKS := 30         # the card's orange edge shows for 3 s after a hit (s_hit_t)
var _face_key := {}                  # ship -> last card key


## The glyph id of a ship row in game/unit_icons.gd (40 small sailer, 41 ship, 42 ship of the line, 43 galley, 44 canoe, 45 fire ship).
static func glyph_of(ty: int) -> int:
	if ST.is_fire(ty) and ST.stat(ty, "canoe") == 0:
		return 45
	if ST.stat(ty, "canoe") != 0:
		return 45 if ST.is_fire(ty) else 44
	if ST.stat(ty, "oars") != 0:
		return 43
	if ST.stat(ty, "guns") >= 30:
		return 42
	if ST.masts(ty) <= 2 and ST.stat(ty, "guns") < 12:
		return 40
	return 41


## The class group a ship belongs to (the group capsule's kinds): "line" the heavy ships (a frigate and up), "skirmish" the
## light sailers, "shock" the oared (galleys and canoes), "horse" the fire craft.
static func class_of(ty: int) -> String:
	if ST.is_fire(ty):
		return "horse"
	if ST.stat(ty, "oars") != 0:
		return "shock"
	if ST.stat(ty, "guns") >= 12:
		return "line"
	return "skirmish"


## What Hud.build reads of its sim (one unit type of the land's, no state): the sea's counts and sides.
class Shim extends RefCounted:
	var n_units := 0
	var u_side := PackedInt32Array()
	var u_state := PackedInt32Array()
	var u_type := PackedInt32Array()
	var u_otype := PackedInt32Array()
	var u_vet := PackedInt32Array()
	var vet_on := 0
	var phase := 0


## The sea's card face: the land's CardFace (the marker, the name, the crew bar with its count, the hull as the thin bar
## above it, the shot kind at the right, the status marks, the gold brackets when picked) with the rigging as a line
## through the crew bar's top and the two broadside gauges along its foot (gold when loaded, filling while reloading).
class SeaFace extends CardFace:
	const M := preload("res://game/sea_marks.gd")
	const ROWS_H := 52.0
	var rig := 1.0
	var gauge: Array = []     # [port, starboard] fill 0..1000 per mille (-1: none: a fire ship)
	var loaded: Array = [true, true]
	var hull_pm := -1         # hull per mille of its start (-1: none)
	var mor := -1             # morale per mille of the full line (-1: none)
	var bar_rects: Array = [] # [kind, side, Rect2 in the card] of what was drawn (the hover and the long press read it)

	func _init() -> void:
		lead = 13.0
		crew_col = Color(M.COL_CREW, 0.6)

	func _draw() -> void:
		super._draw()
		bar_rects = []
		if state == ST_GONE:
			return
		var sz := size
		var bx := 3.0 if narrow else (minf(sz.y * 0.3, 10.0) * 2 + 6)
		var aw := sz.x - bx - 3
		var font := ThemeDB.fallback_font
		# the crew bar's glyph (the bar itself is the base's, at the foot, with the count)
		var by := sz.y - 14
		M.draw_glyph(self, "crew", Vector2(bx + 5.5, by + 6.0), 11.0, M.COL_CREW)
		bar_rects.append(["crew", 0, Rect2(bx, by, aw, 12.0)])
		# row 1: hull | rigging (narrow: the hull alone)
		var y1 := 21.0
		var half := (aw - 4.0) * 0.5 if not narrow else aw
		if hull_pm >= 0:
			var hf := hull_pm / 1000.0
			M.draw_glyph(self, "hull", Vector2(bx + 5.0, y1), 10.0, M.bar_col("hull", hf))
			var hr := Rect2(bx + 12.0, y1 - 2.75, half - 12.0, 5.5)
			M.draw_bar(self, hr, hf, M.bar_col("hull", hf))
			bar_rects.append(["hull", 0, Rect2(bx, y1 - 5.0, half, 10.0)])
		if not narrow:
			var rx := bx + half + 4.0
			M.draw_glyph(self, "rig", Vector2(rx + 5.0, y1), 10.0, M.COL_RIG)
			M.draw_bar(self, Rect2(rx + 12.0, y1 - 2.75, half - 12.0, 5.5), rig, M.COL_RIG)
			bar_rects.append(["rig", 0, Rect2(rx, y1 - 5.0, half, 10.0)])
		# row 2: port guns | starboard guns | morale (narrow: the two gauges and one glyph)
		var y2 := 31.0
		if gauge.size() == 2:
			var cols := 2 if narrow else 3
			var cw := (aw - 4.0 * (cols - 1)) / (cols + (0.0 if narrow else -0.1))
			var gw := cw if narrow else (aw - 8.0) * 0.34
			for k in 2:
				var g: int = gauge[k]
				var x := bx + k * (gw + 4.0)
				var col := M.bar_col("guns", 1.0, bool(loaded[k]))
				var gx := x
				if not narrow or k == 0:
					M.draw_glyph(self, "guns", Vector2(x + 4.5, y2), 9.0, col)
					gx = x + 10.0
				if not narrow:
					draw_string(font, Vector2(x + 10.0, y2 + 3.5), "P" if k == 0 else "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.9))
					gx = x + 16.0
				M.draw_bar(self, Rect2(gx, y2 - 2.0, maxf(x + gw - gx, 4.0), 4.0), clampf(g / 1000.0, 0.0, 1.0), col)
				bar_rects.append(["guns", k, Rect2(x, y2 - 5.0, gw, 10.0)])
			if not narrow and mor >= 0:
				var mx := bx + 2.0 * (gw + 4.0)
				M.draw_glyph(self, "mor", Vector2(mx + 4.5, y2), 9.0, M.COL_MORALE)
				M.draw_bar(self, Rect2(mx + 10.0, y2 - 2.0, maxf(bx + aw - mx - 10.0, 4.0), 4.0), mor / 1000.0, M.COL_MORALE)
				bar_rects.append(["mor", 0, Rect2(mx, y2 - 5.0, bx + aw - mx, 10.0)])
		elif not narrow and mor >= 0:
			M.draw_glyph(self, "mor", Vector2(bx + 4.5, y2), 9.0, M.COL_MORALE)
			M.draw_bar(self, Rect2(bx + 10.0, y2 - 2.0, aw - 10.0, 4.0), mor / 1000.0, M.COL_MORALE)
			bar_rects.append(["mor", 0, Rect2(bx, y2 - 5.0, aw, 10.0)])


## Build the HUD over `sea_sim`: `title`, `pack` the battle's name for a desktop's bar; `v3` the 3D view (the map and follow chits);
## `weather` the scenario's weather string ("" = clear); `wind_lines` the plate's lines after the weather's (the wind).
func build_sea(sea_sim, side: int, can_act: bool, title: String, pack: String, v3: bool, weather: String, wind_lines: PackedStringArray) -> void:
	sea = sea_sim
	var sh := Shim.new()
	sh.n_units = sea.n_units
	for s in sea.n_units:
		sh.u_side.append(sea.u_side[s])
		sh.u_state.append(0)
		sh.u_type.append(0)
		sh.u_otype.append(0)
		sh.u_vet.append(0)
	card_h = SeaFace.ROWS_H
	build(sh, side, can_act)
	# --- the top bar: no Orders / Paths; Units is Ships; Withdraw leaves the battle; the camera chits; the rose beside the weather
	Kit.tip(orders_button, "Orders", "Show every ship's course, target and place in her line, with a label (O).")
	paths_button.visible = false
	book_button.text = "Ships"
	Kit.tip(book_button, "Ship book", "Points of sail, sails, shot, boarding and every ship's numbers.")
	map_button.visible = v3
	key_button = _button("", Vector2(46, BTN_H), "details")
	key_button.name = "sea_key_button"
	Kit.tip(key_button, "Key", "What each line, marker and ship bar means.")
	key_button.pressed.connect(func(): key_pressed.emit())
	_top.add_child(key_button)
	_top.move_child(key_button, book_button.get_index() + 1)
	Kit.tip(controls_button, "Keys", "Every touch, mouse and key input at sea (F1).")
	var wi := withdraw_all_button.get_index()
	withdraw_all_button.visible = false
	withdraw_sea_button = _button("Withdraw", Vector2(0, BTN_H), "withdraw")
	withdraw_sea_button.name = "sea_withdraw"
	Kit.tip(withdraw_sea_button, "Withdraw", "Leave the battle. It counts as lost: your ships still fighting make their escape, the struck are taken. Asks to confirm.")
	withdraw_sea_button.pressed.connect(func(): _open_confirm(withdraw_sea_button, "Leave the battle? It counts as lost: your ships still fighting make their escape.", "Withdraw", "all"))
	withdraw_sea_button.disabled = not can_act
	place_run.visible = false   # (the Go bar at sea: Go and X)
	place_wp.visible = false
	_top.add_child(withdraw_sea_button)
	_top.move_child(withdraw_sea_button, wi)
	if v3:
		follow_button = _button("", Vector2(46, BTN_H), "target")
		follow_button.name = "follow"
		follow_button.toggle_mode = true
		BTheme.plate(follow_button, true)
		Kit.tip(follow_button, "Follow", "The camera follows the selected ship. Dragging the view lets go. A double tap on her card follows her too when she is your only ship or the whole fleet is selected.")
		follow_button.toggled.connect(func(on: bool): follow_toggled.emit(on))
		_top.add_child(follow_button)
		_top.move_child(follow_button, map_button.get_index() + 1)
	stats_button.visible = false
	rose = Control.new()
	rose.name = "sea_rose"
	rose.custom_minimum_size = Vector2(150, BTN_H)
	rose.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left.add_child(rose)
	_left.move_child(rose, 0)
	# --- the group capsule: All, the heavy ships, the light ones, the oared, the fire craft, None
	_relabel_groups()
	add_button.tooltip_text = ""
	Kit.tip(add_button, "Add", "Taps on ships or cards add to, or remove from, the selection.")
	# --- the cards: ship faces, and a ship tip
	for u in _faces.keys():
		var old: CardFace = _faces[u]
		var b: Button = _cards[u]
		var f := SeaFace.new()
		f.set_anchors_preset(Control.PRESET_FULL_RECT)
		f.mouse_filter = Control.MOUSE_FILTER_IGNORE
		f.icon = glyph_of(sea.s_type[u])
		f.side_col = Icons.SIDE_COLORS[side]
		b.remove_child(old)
		old.queue_free()
		b.add_child(f)
		_faces[u] = f
		Kit.tip(b, ST.name_of(sea.s_type[u]), "Tap to pick her. Hold or right click for her page in the ship book. Drag to move her in the strip.")
		var kind := class_of(sea.s_type[u])
		if not _classes.has(kind):
			_classes[kind] = []
		(_classes[kind] as Array).append(u)
	# --- the command bar: the sea's chips in the land's clusters
	_build_sea_chips()
	# --- the weather chip and plate, with the wind's lines
	wx_sea = true
	wx_extra = wind_lines
	set_weather("clear" if weather == "" else weather)
	set_title(title, pack)
	# --- the Keys page: the sea's rows
	controls.sea = true
	book_word = "Ship book"
	_sea_deploy_row()
	result_panel.name = "sea_result"
	_layout_cards()


## (2026-11-26) The top bar on a narrow screen: under 940 px (a phone held sideways, 844: the full-word row would run over the rose and the
## weather chip) the buttons that carry words (Withdraw, Ships, Keys, Orders) are
## icon-only and smaller (their tips name them), under 520 px (a phone upright) the Key and Keys buttons leave the bar for the
## menu, which has both rows, so the whole row of buttons fits at 412 px with the 3D view's two chits. Called by the screen
## on every layout; nothing happens unless the width crossed a limit.
var _top_tier := -1

func fit_top(vp_w: float) -> void:
	var tier := 2 if vp_w < 520.0 else (1 if vp_w < 940.0 else 0)
	if tier == _top_tier or withdraw_sea_button == null:
		return
	_top_tier = tier
	var compact := tier > 0
	withdraw_sea_button.text = "" if compact else "Withdraw"
	book_button.text = "" if compact else "Ships"
	controls_button.text = "" if compact else "Keys"
	set_orders_text(orders_button.button_pressed)
	var small := 40.0 if compact else 0.0
	withdraw_sea_button.custom_minimum_size.x = small
	book_button.custom_minimum_size.x = small if compact else 64.0
	controls_button.custom_minimum_size.x = small if compact else 54.0
	orders_button.custom_minimum_size.x = small if compact else 78.0
	key_button.custom_minimum_size.x = small if compact else 46.0
	if follow_button != null:
		follow_button.custom_minimum_size.x = small if compact else 46.0
	map_button.custom_minimum_size.x = small if compact else map_button.custom_minimum_size.x
	pause_button.custom_minimum_size.x = 56.0 if compact else 74.0
	speed_button.custom_minimum_size.x = 44.0 if compact else 50.0
	menu_button.custom_minimum_size.x = 44.0 if compact else 50.0
	key_button.visible = tier < 2
	controls_button.visible = tier < 2
	_top.reset_size()
	_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)   # (as the land builds it: the row grows leftward from the right edge)
	_top.offset_left -= MARGIN
	_top.offset_right = -MARGIN
	_top.offset_bottom += MARGIN
	_top.offset_top = MARGIN


func set_orders_text(on: bool) -> void:
	orders_button.text = "" if _top_tier > 0 else ("Orders: on" if on else "Orders")


func _relabel_groups() -> void:
	var words := {"all": ["All", "Select all", "Every ship you command."],
		"line": ["Big", "Heavy ships", "Select the heavy ships: frigates, galleons and ships of the line."],
		"skirmish": ["Small", "Light ships", "Select the sloops and brigantines."],
		"shock": ["Oars", "Oared ships", "Select the galleys and the canoes (the wind does not drive them)."],
		"horse": ["Fire", "Fire craft", "Select the fire ships and fire canoes."]}
	for k in words:
		var gb: Button = group_buttons.get(k)
		if gb == null:
			continue
		_cap_words[k] = words[k][0]
		gb.text = words[k][0]
		Kit.tip(gb, words[k][1], words[k][2])
		if k != "all" and not _has_class(k):
			gb.visible = false
	var gg: Button = group_buttons.get("guns")
	if gg != null:
		gg.visible = false
	Kit.tip(deselect_button, "Deselect", "Clear the selection (Esc).")
	_apply_capsule()


func _has_class(kind: String) -> bool:
	for u in sea.n_units:
		if sea.u_side[u] == _player_side and class_of(sea.s_type[u]) == kind:
			return true
	return false


## The sea's capsule is words (no role tiles).
func _apply_capsule() -> void:
	var compact := not BTheme.desktop(get_viewport().get_visible_rect().size.x)
	for k in _cap_words:
		var gb: Button = deselect_button if k == "none" else group_buttons.get(k)
		if gb == null:
			continue
		gb.text = str(_cap_words[k])
		for t in _cap_tiles.values():
			(t as Control).visible = false
		gb.custom_minimum_size.x = 38.0 if compact else 50.0
		gb.add_theme_font_size_override("font_size", FONT - 3 if compact else FONT)
		BTheme.trim_margins(gb, 3.0 if compact else 6.0)


func class_ships(kind: String) -> Array:
	return (_classes.get(kind, []) as Array).duplicate()


## The chips of the sea, in the bar's fixed order; the land's own are taken out of the bar.
func _build_sea_chips() -> void:
	for c in _chip_order.duplicate():
		if c == gift_button or group_chips.values().has(c) or c == group_plus:
			continue
		_chip_order.erase(c)
		if c.get_parent() != null:
			c.get_parent().remove_child(c)
		(c as Control).visible = false
	for b in [halt_button, advance_button, run_button, withdraw_button]:
		(b as Control).visible = false
	var defs := [
		["sail", "Sail", "ship", "Sail", "Full sail, battle sail or heave to. The wind only changes the speed: 55 % dead upwind, 75 % at 45 degrees, 100 % from the beam aft. A ship sails straight to her goal on any heading.", "Full", true],
		["form", "Formation", "stance_line", "Formation", "What a tap on the sea gives several ships: line abreast (across the way), line ahead (a column behind the leader) or as they are.", "Abreast", true],
		["hold", "Hold", "stance_hold", "Hold course", "Drop the order and keep sailing as she is.", "", false],
		["shot", "Shot", "ammo", "Shot", "Round shot breaks the hull, chain shot the rigging (her speed), grape the crew at short range. Loaded at the next reload.", "Round", true],
		["atwill", "Fire", "fire", "Fire", "Fire at will, or hold fire until a target is ordered.", "at will", true],
		["board", "Board", "embark", "Board", "Lay the next enemy you tap alongside and board her. A struck ship is taken the same way.", "", true],
		["flee", "Flee", "withdraw", "Flee", "Run for the map edge away from the enemy.", "", false],
		["douse", "Douse", "drop", "Douse", "All hands to the buckets while a ship burns: the guns are silent until the fire is out.", "", true],
		["light", "Light her", "fire", "Light her", "A fire ship: light her now, her crew take to the boat. (Tap an enemy to send her in.)", "", false]]
	for d in defs:
		var key: String = d[0]
		var c := _chip(key, str(d[1]), str(d[2]), str(d[3]), str(d[4]), str(d[5]), bool(d[6]) and key in ["board", "douse"])
		c.name = "chip_" + key
		c.visible = false
		c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_sea_chips[key] = c
		if key in ["sail", "form", "shot", "atwill"]:
			_multi(c, Callable())
		else:
			c.pressed.connect(func(): sea_chip.emit(key))
	var order := [_sea_chips["sail"], _sea_chips["form"], _sea_chips["hold"], _sea_chips["shot"], _sea_chips["atwill"], _sea_chips["board"],
		_sea_chips["flee"], _sea_chips["douse"], _sea_chips["light"], gift_button]
	var groups_ := group_chips.values() + [group_plus]
	_chip_order = order + groups_
	for c in _chip_order:
		if c.get_parent() == null:
			c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			chips_box.add_child(c)
	chips_box.move_child(cap_layer, chips_box.get_child_count() - 1)
	gift_button.tip_body = "Give the selected ships to your ally. They can give them back."
	gift_button._apply_tip()
	(_sea_chips["board"] as AbilityChip).low = false
	(_sea_chips["hold"] as AbilityChip).low = true


## Rows of the chips with choices; `galley` the sail rows' words.
func set_sea_rows(galley: bool) -> void:
	extra_rows["sail"] = [["Dash" if galley else "Full sail", "", 2], ["Cruise" if galley else "Battle sail", "", 1], ["Rest" if galley else "Heave to", "", 0]]
	extra_rows["form"] = [["Line abreast", "stance_line", 0], ["Line ahead", "stance_cover", 1], ["As they are", "stance_hold", 2]]
	extra_rows["shot"] = [["Round", "ammo", 0], ["Chain", "ammo", 1], ["Grape", "ammo", 2]]
	extra_rows["atwill"] = [["At will" if not galley else "At will", "fire", 1], ["Hold fire", "hold_fire", 0]]
	var sail: AbilityChip = _sea_chips["sail"]
	sail.label_name = "Stroke" if galley else "Sail"
	sail.tip_title = "Stroke" if galley else "Sail"
	sail._apply_tip()


## The chips' tips from the ship book's order help (game/sea_book.gd: the same words, the ranges of the first selected ship's guns).
func _sea_tips(ty: int, fire_on: bool) -> void:
	var key := "%d|%d" % [ty, 1 if fire_on else 0]
	if key == _tips_key:
		return
	_tips_key = key
	var one := {"hold": "sea_hold", "flee": "sea_flee", "douse": "sea_douse", "light": "sea_light", "board": "sea_board", "atwill": "sea_fire"}
	for k in one:
		var c: AbilityChip = _sea_chips[k]
		c.tip_body = str(SeaBook.order_help(str(one[k]), ty, fire_on)["tip"])
		c._apply_tip()
	var many := {"sail": ["sea_full", "sea_battle_sail", "sea_stop"], "shot": ["sea_round", "sea_chain", "sea_grape"]}
	for k in many:
		var c: AbilityChip = _sea_chips[k]
		var parts: Array = []
		for hk in many[k]:
			parts.append(str(SeaBook.order_help(str(hk), ty, fire_on)["tip"]))
		c.tip_body = "\n".join(parts)
		c._apply_tip()


func chip(key: String) -> AbilityChip:
	return _sea_chips[key]


## The selection's chips. `d`: sel (Array[int]), galley (bool), sail / shot / fire / form (int, -1 mixed), board (armed), hold / flee (lit),
## burning / dousing, fireship, gift (bool), mixed ({key: true}). `ok`: Callable (key, ship) -> bool for the dimming.
func set_sea_selection(d: Dictionary, ok: Callable) -> void:
	var units: Array[int] = []
	for x in d["sel"]:
		units.append(int(x))
	_sea_ok = ok
	_sel_n = units.size()
	for k in _cards:
		var on := units.has(k)
		(_cards[k] as Button).set_pressed_no_signal(on)
		var f: CardFace = _faces[k]
		if f.selected != on:
			f.selected = on
			f.queue_redraw()
	actions_box.visible = (not units.is_empty() or not _cg.is_empty())
	if chips_up != null and not actions_box.visible:
		chips_up.visible = false
	var galley: bool = bool(d.get("galley", false))
	set_sea_rows(galley)
	_sea_tips(int(d.get("type", 0)), int(d.get("fire", 1)) != 0)
	var any := not units.is_empty() and bool(d.get("orders", true))
	var sail: int = int(d.get("sail", 2))
	var shot: int = int(d.get("shot", 0))
	var fire: int = int(d.get("fire", 1))
	var form: int = int(d.get("form", 0))
	var rows_sail: Array = extra_rows["sail"]
	var rows_form: Array = extra_rows["form"]
	var rows_shot: Array = extra_rows["shot"]
	(_sea_chips["sail"] as AbilityChip).visible = any
	(_sea_chips["form"] as AbilityChip).visible = units.size() > 1
	(_sea_chips["hold"] as AbilityChip).visible = any
	(_sea_chips["shot"] as AbilityChip).visible = any and not galley and bool(d.get("guns", true))
	(_sea_chips["atwill"] as AbilityChip).visible = any and not bool(d.get("fireship_only", false))
	(_sea_chips["board"] as AbilityChip).visible = any and not bool(d.get("fireship_only", false))
	(_sea_chips["flee"] as AbilityChip).visible = any
	(_sea_chips["douse"] as AbilityChip).visible = bool(d.get("burning", false))
	(_sea_chips["light"] as AbilityChip).visible = bool(d.get("fireship", false))
	(_sea_chips["sail"] as AbilityChip).set_state(_word(rows_sail, sail))
	(_sea_chips["form"] as AbilityChip).set_state(_word(rows_form, form))
	(_sea_chips["shot"] as AbilityChip).set_state(_word(rows_shot, shot))
	(_sea_chips["atwill"] as AbilityChip).set_state("at will" if fire > 0 else "hold")
	Kit.set_icon(_sea_chips["atwill"], "fire" if fire > 0 else "hold_fire")
	(_sea_chips["board"] as AbilityChip).set_pressed_no_signal(bool(d.get("board", false)))
	(_sea_chips["board"] as AbilityChip).set_state("tap an enemy" if bool(d.get("board", false)) else "")
	(_sea_chips["douse"] as AbilityChip).set_pressed_no_signal(bool(d.get("dousing", false)))
	(_sea_chips["douse"] as AbilityChip).set_state("on" if bool(d.get("dousing", false)) else "")
	(_sea_chips["hold"] as AbilityChip).set_state("")
	(_sea_chips["flee"] as AbilityChip).set_state("")
	gift_button.visible = bool(d.get("gift", false))
	chip_mixed = d.get("mixed", {})
	for k in ["sail", "shot", "atwill", "form"]:
		if chip_mixed.get(k, false):
			(_sea_chips[k] as AbilityChip).set_state("mixed")
	_cur_val = {"sail": sail, "shot": shot, "atwill": 1 if fire > 0 else 0, "form": form}
	if _sel != units:
		_set_more_open(false)
		_close_options()
		_close_explain()
	_sel = units.duplicate()
	_update_group_chips(false)
	_update_common()
	_fit_actions()


static func _word(rows: Array, v: int) -> String:
	for r in rows:
		if int(r[2]) == v:
			return str(r[0])
	return ""


func _chip_applies(c: Button, u: int) -> bool:
	if not _sea_ok.is_valid():
		return true
	return bool(_sea_ok.call((c as AbilityChip).key, u))


func legend_entries() -> Array:
	var out: Array = []
	for cl in CLUSTERS:
		if cl == "Groups":
			out.append({"cluster": cl, "key": "groups", "name": "Groups", "icon": group_plus.icon, "title": "Control groups",
				"tip": "Up to nine fleets kept for this battle: a chip per group, and + makes the next one from the selection. A group chip: " + GROUP_TIP,
				"states": ["Set to selection", "Add selection", "Clear"]})
			continue
		for c in _cluster_sorted(_chip_order):
			var ch := c as AbilityChip
			if cluster_of(ch) != cl or ch.key.begins_with("grp"):
				continue
			var states: Array = []
			for r in _chip_rows(ch):
				states.append(str(r[0]))
			out.append({"cluster": cl, "key": ch.key, "name": ch.label_name, "icon": ch.icon, "title": ch.tip_title,
				"tip": ch.tip_body, "states": states})
	return out


## The top of the bar's visible content (cards, chips, the Add row), screen px.
func bar_top() -> float:
	return _bar_top()


func top_height() -> float:
	if sea_deploying:
		return MARGIN * 4 + BTN_H * 2
	return MARGIN * 2 + BTN_H


## The card strip: crew (bar and count), hull (the thin bar), rigging, the gauges, the sail word, marks. `names` ship -> short name,
## `marks` ship -> Array of StatusMarks kinds, `groups` ship -> control-group text; redrawn only when its key changes.
func update_ship_cards(names: Dictionary, marks: Dictionary, mine: Callable) -> void:
	for u in _cards:
		var f: SeaFace = _faces[u]
		var t: int = sea.s_type[u]
		var st: int = sea.u_state[u]
		var crew: int = sea.s_crew[u]
		var hull: int = sea.s_hull[u]
		var g0 := -1
		var g1 := -1
		var l0 := true
		var l1 := true
		if not ST.is_fire(t):
			var full := maxi(ST.stat(t, "reload") * 10 * 1000, 1)
			g0 = 1000 - 1000 * sea.s_rl[u * 2] / full
			g1 = 1000 - 1000 * sea.s_rl[u * 2 + 1] / full
			l0 = sea.s_rl[u * 2] == 0
			l1 = sea.s_rl[u * 2 + 1] == 0
		var word := _state_word(u)
		var under: bool = sea.tick - sea.s_hit_t[u] < UNDER_FIRE_TICKS and st == SeaSim.S_SAIL
		var ms: Array = marks.get(u, [])
		var gtxt := card_group_text(u)
		var key := "%d|%d|%d|%d|%d|%d|%d|%s|%s|%s|%d|%d|%d|%d" % [st, crew, hull, sea.s_rig[u], g0, g1, sea.s_shot[u], word, str(ms), gtxt, sea.s_burn[u], 1 if mine.call(u) else 0, sea.s_mor[u], 1 if under else 0]
		if str(_face_key.get(u, "")) == key and ms.is_empty():
			continue
		_face_key[u] = key
		f.name_text = str(names.get(u, ST.name_of(t)))
		f.number_text = str(u + 1)
		f.alive = crew
		f.count0 = maxi(sea.s_crew0[u], 1)
		f.bld_pm = -1
		f.hull_pm = 1000 * hull / maxi(sea.s_hull0[u], 1) if st == SeaSim.S_SAIL or st == SeaSim.S_STRUCK else -1
		f.mor = int(1000.0 * SeaMarks.morale_frac(sea, u)) if st == SeaSim.S_SAIL or st == SeaSim.S_STRUCK else -1
		f.rig = float(sea.s_rig[u]) / maxi(sea.s_rig0[u], 1)
		f.gauge = [g0, g1] if g0 >= 0 else []
		f.loaded = [l0, l1]
		f.ammo_text = "" if ST.is_fire(t) or ST.is_galley(t) else ["Rnd", "Chn", "Grp"][clampi(sea.s_shot[u], 0, 2)]
		f.state_text = word
		f.marks = ms
		f.group_text = gtxt
		f.under_fire = under
		match st:
			SeaSim.S_SUNK, SeaSim.S_FLED, SeaSim.S_TAKEN:
				f.state = CardFace.ST_GONE
			SeaSim.S_STRUCK:
				f.state = CardFace.ST_ROUT
			_:
				if sea.s_mode[u] == SeaSim.M_FLEE:
					f.state = CardFace.ST_WITHDRAW
				elif sea.s_burn[u] > 0 or hull * 4 < sea.s_hull0[u]:
					f.state = CardFace.ST_WAVER
				else:
					f.state = CardFace.ST_OK
		f.fighting = sea.s_grap[u] >= 0
		var glyphs: Array[String] = []
		if sea.s_fire[u] == 0 and not ST.is_fire(t):
			glyphs.append("hold_fire!")
		f.glyphs = glyphs
		f.summary = "%s: crew %d, hull %d %%" % [f.name_text, crew, 100 * hull / maxi(sea.s_hull0[u], 1)]
		f.queue_redraw()


func _state_word(u: int) -> String:
	var st: int = sea.u_state[u]
	match st:
		SeaSim.S_SUNK:
			return "Sunk"
		SeaSim.S_TAKEN:
			return "Taken"
		SeaSim.S_FLED:
			return "Fled"
		SeaSim.S_STRUCK:
			return "Struck"
	var t: int = sea.s_type[u]
	if sea.s_grap[u] >= 0:
		return "Boarding" if sea.s_boarder[u] != 0 else "Grappled"
	if ST.is_fire(t) and sea.s_lit[u] >= 0:
		return "Ablaze"
	if sea.s_douse[u] != 0:
		return "Dousing"
	if sea.s_burn[u] > 0:
		return "Fire"
	if sea.s_mode[u] == SeaSim.M_FLEE:
		return "Fleeing"
	var tg: int = sea.s_tgt[u]
	if sea.s_mode[u] == SeaSim.M_ENGAGE and tg >= 0 and sea.u_state[tg] == SeaSim.S_SAIL and sea.under_guns(u, tg):
		return "Too close"  # (2026-11-16) her target is under her guns: they cannot be depressed onto it
	var sl: int = sea.s_sail[u]
	if ST.is_galley(t):
		return ["Rest", "Cruise", ""][sl]
	return ["Hove to", "Battle sail", ""][sl]


## The deployment row inside the land's deployment panel: the countdown, the formation capsule, Start battle in one row.
func _sea_deploy_row() -> void:
	var dh: Control = deploy_label.get_parent()
	dh.name = "sea_deploy_row"
	deploy_label.name = "sea_deploy_label"
	ready_button.name = "sea_deploy_ready"


## The formation capsule of the deployment: forms [[label, id, key]], `cb` (key), `tips` id -> [title, tip].
func set_deploy_forms(forms: Array, cb: Callable, tips: Dictionary, lit: String) -> void:
	var dh: Control = deploy_label.get_parent()
	var opts: Array = []
	for f in forms:
		opts.append([f[0], f[1]])
	form_seg = BTheme.capsule(opts, cb, "sea_dep_form", 12, 70.0, BTN_H - 6.0, lit)
	form_seg.name = "sea_dep_form"
	for fb in form_seg.buttons():
		var fn: String = str(fb.get_meta("seg_value"))
		fb.name = fn
		if tips.has(fn):
			Kit.tip(fb, str(tips[fn][0]), str(tips[fn][1]))
	dh.add_child(form_seg)
	dh.move_child(form_seg, ready_button.get_index())


## The result card: banner title, one row per ship (crew, crew lost, hull left, kills, fate), a total row per side.
func show_sea_result(res: Dictionary, title: String, side: int, names: Dictionary, side_names: Array) -> void:
	result_title.text = title
	result_detail.text = ""
	result_detail.visible = false
	result_grid.columns = 7
	for c in result_grid.get_children():
		c.queue_free()
	var fate_words := {SeaSim.S_SAIL: "Afloat", SeaSim.S_STRUCK: "Struck", SeaSim.S_SUNK: "Sunk", SeaSim.S_TAKEN: "Taken", SeaSim.S_FLED: "Fled"}
	var fate_cols := {SeaSim.S_SAIL: Color(0.7, 1.0, 0.7), SeaSim.S_STRUCK: Color(1, 0.9, 0.35), SeaSim.S_SUNK: Color(1.0, 0.5, 0.4),
		SeaSim.S_TAKEN: Color(1.0, 0.7, 0.35), SeaSim.S_FLED: Color(0.75, 0.82, 1.0)}
	for sd in [side, 1 - side]:
		_cell(str(side_names[sd]), Color(0.35, 0.6, 1.0) if sd == 0 else Color(1.0, 0.45, 0.35))
		for h in ["Crew", "Lost", "Hull left", "Hull lost", "Kills", "Fate"]:
			_cell(h, Color(0.8, 0.8, 0.8))
		var c0 := 0
		var lost := 0
		var k := 0
		for r in res["units"]:
			if int(r["side"]) != sd:
				continue
			var u: int = int(r["unit"])
			var st: int = int(r["state"])
			var h0: int = maxi(int(r["hull0"]), 1)
			var hull: int = int(r["hull"]) if st != SeaSim.S_SUNK else 0
			var cl: int = int(r["crew0"]) - int(r["crew"])
			c0 += int(r["crew0"])
			lost += cl
			k += int(r["kills"])
			var nc := _cell("%s" % str(names.get(u, ST.name_of(ST.index_of(str(r["ship"]))))), Color.WHITE)
			nc.name = "result_ship_%d" % u
			_cell(str(int(r["crew0"])), Color.WHITE)
			_cell(str(cl), Color.WHITE)
			_cell("%d %%" % (100 * hull / h0), Color.WHITE)
			_cell("%d %%" % (100 - 100 * hull / h0), Color.WHITE)
			_cell(str(int(r["kills"])), Color(1, 0.85, 0.45))
			var fc := _cell(str(fate_words.get(st, "")), fate_cols.get(st, Color.WHITE))
			fc.name = "result_fate_%d" % u
		_cell("Total", Color(1, 1, 0.7))
		_cell(str(c0), Color(1, 1, 0.7))
		_cell(str(lost), Color(1, 1, 0.7))
		_cell("", Color(1, 1, 0.7))
		_cell("", Color(1, 1, 0.7))
		_cell(str(k), Color(1, 1, 0.7))
		_cell("", Color(1, 1, 0.7))
	result_panel.visible = true
