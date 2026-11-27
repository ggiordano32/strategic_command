extends RefCounted
## The Options rows, shared by the title screen's Options page (game/main.gd) and the in-game Menu's (game/campaign/
## game_menu.gd): each setting is a row, the label (16, bone) with a one-line description under it (13, dim) on the left
## and a segmented control on the right (the control under the label when `narrow`: phones and the in-game column).
## Sections Display / Looks / Audio / Help with a gold rule between. The values are the ones the cycle buttons kept:
## the same settings files, nothing new is stored. View only.
##
##   var rows := OptionsRows.new()
##   rows.build(parent, {"prefix": "home", "narrow": false, "title": true, "dev": false, "win": get_window(),
##       "on_size": Callable, "on_controls": Callable, "on_book": Callable, "on_tests": Callable})
##   rows.refresh()   # the controls show the stored values again
## Controls are named "<prefix>_<key>": ui_size, quality, soldiers, fullscreen, battle_look, battle_dive, map_view, map_style,
## menu_emblems; audio_mute and audio_master / audio_effects / audio_ambient (sliders).

const Kit := preload("res://game/campaign/ui_kit.gd")
const AudioFx := preload("res://game/audio.gd")
const UiScale := preload("res://game/ui_scale.gd")
const Quality := preload("res://game/quality.gd")
const RenderScale := preload("res://game/render_scale.gd")
const SoldierLayer := preload("res://game/soldier_layer.gd")
const Figures3D := preload("res://game/figures3d.gd")
const BattleLook := preload("res://game/battle_look.gd")
const BoardView := preload("res://game/board_view.gd")
const ConfirmOrders := preload("res://game/confirm_orders.gd")
const TableMotion := preload("res://game/table_motion.gd")
const MapView := preload("res://game/campaign/map_view.gd")
const MenuPrefs := preload("res://game/menu/menu_prefs.gd")
const Emblem := preload("res://game/menu/emblem.gd")
const Tips := preload("res://game/campaign/tips.gd")

var seg := {}            # key -> Kit.Segmented
var sliders := {}        # "master" / "effects" / "ambient" -> HSlider
var descs := {}          # key -> the description Label
var buttons := {}        # "controls" / "book" / "tests" -> Button
var _o := {}
var _vals := {}          # audio key -> the value Label
var _building := false
var _parent: Control = null
var _slider_h := {}      # audio key -> the slider + value box (re-parented between the stacked rows and the compact row)
var _slider_row := {}    # audio key -> the stacked row of that slider
var _slider_unit := {}   # audio key -> the unit of the compact row
var _slider_compact: Control = null
var units: Array = []    # the caption units of the shared rows
var level := 0           # fit(): 0 full, 1 tight spacing, 2 + sliders side by side, 3 + no description lines, 4 + gaps trimmed, Figures beside Soldiers
var _spacers: Array = [] # the 4 px spacers over the section rules (2 px at level 4)
var _fig_unit: BoxContainer = null   # level 4: "Figures" caption + its capsule, moved into the Soldiers row
const MAX_LEVEL := 4


func build(parent: Control, o: Dictionary) -> void:
	_o = o
	_parent = parent
	_building = true
	var title: bool = bool(o.get("title", false))
	_section(parent, "Display", false)
	_choice(parent, "ui_size", "UI size", "Size of the buttons and text.", [["S", "S"], ["M", "M"], ["L", "L"]], UiScale.size_name(),
		"UI size", "Small, Medium or Large buttons and text. Large is easier on a phone or a tablet.", func(v):
			UiScale.set_size_name(_win(), str(v))
			_call("on_size"))
	# Confirm orders beside UI size, on the same row (the placement tool, game/confirm_orders.gd).
	_beside("ui_size", "confirm_orders", [["Auto", "auto"], ["On", "on"], ["Off", "off"]], ConfirmOrders.pref(), "Confirm orders",
		"On: with units selected a tap on the ground or a line drag places a ghost (move it, turn it, widen it) and Go sends the order; " \
		+ "the selection clears after Go. Off: a tap orders at once. Auto: On while you play by touch, Off with the mouse. " \
		+ "Attacks, the chips and Withdraw always order at once.", func(v): ConfirmOrders.save_pref(str(v)))
	_choice(parent, "quality", "Graphics", "How much detail to draw.", [["Auto", "auto"], ["High", "high"], ["Low", "low"]], Quality.load_pref(),
		"Graphics", "Auto picks Low on devices that need the compatible soldiers path or run a battle slowly, else High. Low: a plainer ground, " \
		+ "no grass or scrub, a still sea. Takes effect at the next battle; the map on the next open.", func(v):
			Quality.save_pref(str(v))
			refresh())
	# 3D resolution beside Graphics, on the same row (game/render_scale.gd); its one help line is the tip.
	_beside("quality", "render_scale", [["Auto", "auto"], ["100%", "100"], ["75%", "75"], ["60%", "60"], ["50%", "50"]], RenderScale.load_pref(), "3D resolution",
		"Lower it if battles run slowly; text and buttons stay sharp. How sharp the battle's 3D picture is drawn (the buttons, labels and order markers " \
		+ "always draw at full size). Auto starts at 100% and steps down by itself (75, 60, 50) if a battle runs slowly, never back up in the same session. " \
		+ "Takes effect at once.", func(v):
			RenderScale.save_pref(str(v))
			RenderScale.apply(_win())
			refresh())
	_choice(parent, "soldiers", "Soldiers", "How the soldiers are drawn. Compatible works on every device.", [["Auto", "auto"], ["Compatible", "cpu"]],
		SoldierLayer.load_pref(), "Soldiers", "Auto: the fast way, switching by itself to compatible if this device shows no soldiers. " \
		+ "Compatible: always the way that works everywhere (a little more work per tick); it draws no footprints.", func(v): SoldierLayer.save_pref(str(v)))
	_choice(parent, "figures", "Figures", "3D figures or painted cards for the soldiers.", [["3D figures", "model"], ["Cards", "cards"]],
		Figures3D.load_pref(), "Figures", "3D figures (the default): the soldiers drawn as small 3D models. Cards: the painted cards, lighter on some devices. " \
		+ "Takes effect at the next battle.", func(v): Figures3D.save_pref(str(v)))
	_toggle(parent, "fullscreen", "Fullscreen", "Fill the whole screen.", DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN,
		"Fullscreen", "Works on desktop and Android browsers; iPhone Safari has no fullscreen for pages: use Add to Home Screen.", func(on: bool):
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED))
	_fig_unit = _make_fig_unit()
	_section(parent, "Looks", true)
	_choice(parent, "battle_look", "Battle look", "Diorama is the heavier look, Painterly the lighter.", [["Diorama", "diorama"], ["Painterly", "painterly"]], BattleLook.pref(),
		"Battle look", "Diorama: a tabletop miniatures board (splatted ground, rim light and outlines, saturated colour, a bevelled edge): " \
		+ "the heavier of the two. Painterly: the softer, grounded look and the lighter one. Graphics Low trims both. Takes effect at the next battle.", func(v): BattleLook.save_pref(str(v)))
	# The table's motion on the same row (tabletop pass 5, game/table_motion.gd): the dive onto the table and the die.
	_beside("battle_look", "battle_dive", [["Motion", "on"], ["Still", "off"]], "on" if TableMotion.enabled() else "off", "Table motion",
		"Motion (the default): the camera dives onto the table as a battle opens, and a die rolls on an Auto-resolve. Still: " \
		+ "neither. A tap or a key skips either one. Takes effect at the next battle.", func(v): TableMotion.save_pref(str(v) == "on"))
	MapView.load_view_pref()
	_choice(parent, "map_view", "Map view", "Terrain draws the ground and the sea; Political only the owners' colours. Political is the lightest.",
		[["Terrain", "terrain"], ["Political", "political"]], "terrain" if MapView.terrain_view else "political", "Map view",
		"Terrain: the land and sea drawn with the Map style below. Political: flat owner colours and hatch marks, the cheapest map. " \
		+ "Takes effect at once.", func(v): MapView.set_terrain_view(str(v) == "terrain"))
	_choice(parent, "map_style", "Map style", "For the Terrain view. Table is the heaviest, Relief lighter.", [["Auto", "auto"], ["Table", "table"], ["Relief", "relief"]],
		MapView.style_pref, "Map style", "Auto: the map table for the Caribbean, the relief map for Rome. Table: painted miniatures, trees and a banded sea " \
		+ "(the heaviest). Relief: shaded land (lighter). Picking Table or Relief also switches the Map view to Terrain. Takes effect at once.", func(v):
			MapView.set_style(str(v))
			if (str(v) == "table" or str(v) == "relief") and not MapView.terrain_view:
				MapView.set_terrain_view(true)
				refresh())
	if title:
		_choice(parent, "menu_emblems", "Emblems", "The marks of the two settings.", [["Drawn", "drawn"], ["Painted", "painted"]],
			MenuPrefs.stored_emblems(), "Emblems", "Drawn in code, or painted pictures (when the files are installed).", func(v):
				MenuPrefs.set_emblems(str(v))
				if Engine.get_main_loop() is SceneTree:
					(Engine.get_main_loop() as SceneTree).call_group("menu_emblem", "queue_redraw")
				refresh())
	_section(parent, "Audio", true)
	var a = AudioFx.inst()
	_toggle(parent, "audio_mute", "Sound", "Everything you hear.", not (a != null and a.muted), "Sound", "Switches all sound on or off; the volumes below stay as set.", func(on: bool):
		var au = AudioFx.inst()
		if au != null:
			au.set_muted(not on))
	for k in ["master", "effects", "ambient"]:
		_slider(parent, k, {"master": "Master volume", "effects": "Effects", "ambient": "Ambient"}[k])
	if not bool(o.get("narrow", false)):
		_slider_compact = Kit.hbox(18)   # (the three sliders side by side, shown by fit() when the page is short)
		_slider_compact.name = "audio_compact"
		_slider_compact.visible = false
		for k in ["master", "effects", "ambient"]:
			var u := Kit.vbox(1)
			u.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			u.add_child(Kit.label({"master": "Master volume", "effects": "Effects", "ambient": "Ambient"}[k], 16, Kit.COL_BONE))
			_slider_unit[k] = u
			_slider_compact.add_child(u)
		parent.add_child(_slider_compact)
		parent.move_child(_slider_compact, parent.get_child_count() - 4)   # (right after the Sound row, before the stacked sliders)
	if bool(o.get("help", title)):
		_section(parent, "Help", true)
		var row := Kit.flow(8)
		parent.add_child(row)
		for d in [["controls", "Controls", "on_controls"], ["book", "Unit book", "on_book"]]:
			var b := Kit.button(d[1], _o.get(d[2], Callable()), 150)
			Kit.nav_style(b)
			b.name = "%s_%s" % [str(o["prefix"]), "controls" if d[0] == "controls" else "unit_book"]
			row.add_child(b)
			buttons[d[0]] = b
		if bool(o.get("dev", false)):
			var tb := Kit.button("Tests and benchmarks", _o.get("on_tests", Callable()), 190)
			Kit.nav_style(tb)
			tb.name = "%s_tests" % str(o["prefix"])
			row.add_child(tb)
			buttons["tests"] = tb
		row.add_child(_tips_button())
	else:
		_section(parent, "Tips", true)
		var trow := Kit.flow(8)
		parent.add_child(trow)
		trow.add_child(_tips_button())
	_building = false
	refresh()


## "Show the tips again": forgets which first-time tips were shown (game/campaign/tips.gd).
func _tips_button() -> Button:
	var tb := Kit.button("Show the tips again", Callable(), 170)
	Kit.nav_style(tb)
	tb.name = "%s_tips_reset" % str(_o["prefix"])
	Kit.tip(tb, "Show the tips again", "The short first-time tips (the first army you select, the first battle...) appear again, as if this device were new.")
	tb.pressed.connect(func():
		Tips.reset()
		tb.text = "The tips will show again")
	buttons["tips"] = tb
	return tb


## Fit the page to a short window (wide layout only; the narrow one scrolls): the first level that `fits` (a Callable
## answering whether the page needs no scroll) is kept: 1 tighter row spacing, 2 the audio sliders side by side, 3 the
## description lines gone (the controls keep their tips), 4 the gaps between sections and round the panel trimmed (the
## "on_level" callback of the page gets the level) and the Figures capsule moved beside Soldiers. Level 0 when it fits as built.
## Returns the level.
func fit(fits: Callable) -> int:
	if _parent == null or bool(_o.get("narrow", false)):
		return 0
	var lv := 0
	while lv <= MAX_LEVEL:
		_apply_level(lv)
		if fits.call():
			break
		lv += 1
	level = mini(lv, MAX_LEVEL)
	if level != lv:
		_apply_level(level)
	return level


func _apply_level(lv: int) -> void:
	level = lv
	_parent.add_theme_constant_override("separation", 8 if lv == 0 else (3 if lv < 3 else 1))
	for k in descs:
		var d := descs[k] as Label
		d.visible = lv < 3
	for sp in _spacers:
		(sp as Control).custom_minimum_size.y = 4 if lv < 4 else 2
	_figures_beside(lv >= 4)
	_call_level(lv)
	for u in units:
		var bu := u as BoxContainer
		bu.vertical = lv < 3
		bu.add_theme_constant_override("separation", 2 if lv < 3 else 6)
		var c0 := bu.get_child(0) as Label
		if str(c0.name).begins_with("caption_") and c0.modulate.a == 0.0:
			c0.visible = lv < 3   # (the blank line over a row's own capsule)
		c0.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		(bu.get_child(1) as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var side := lv >= 2 and _slider_compact != null
	for k in _slider_h:
		var h := _slider_h[k] as Control
		var home: Node = _slider_unit[k] if side else _slider_row[k]   # (the row's hbox: label on the left, the control last)
		if h.get_parent() != home:
			h.reparent(home, false)
		(_slider_row[k] as Control).visible = not side
	if _slider_compact != null:
		_slider_compact.visible = side


## Level 4: the Figures capsule (with its caption) sits in the Soldiers row, left of its capsule; the Figures row is hidden.
func _make_fig_unit() -> BoxContainer:
	var u := Kit.hbox(6)
	u.name = "cap_figures"
	u.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cap := Kit.label("Figures", 12, Kit.COL_DIM)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	u.add_child(cap)
	return u


func _figures_beside(on: bool) -> void:
	var fig := seg.get("figures") as Control
	var row_f := _parent.find_child("row_figures", false, false) as Control
	var row_s := _parent.find_child("row_soldiers", false, false) as Control
	if fig == null or row_f == null or row_s == null or _fig_unit == null or bool(_o.get("narrow", false)):
		return
	if on:
		if fig.get_parent() != _fig_unit:
			fig.reparent(_fig_unit, false)
		if _fig_unit.get_parent() != row_s:
			row_s.add_child(_fig_unit)
			row_s.move_child(_fig_unit, row_s.get_child_count() - 2)   # (before the Soldiers capsule, which was last)
	elif fig.get_parent() == _fig_unit:
		fig.reparent(row_f, false)   # (the row's hbox: label on the left, the capsule last)
		row_s.remove_child(_fig_unit)
	row_f.visible = not on


func _call_level(lv: int) -> void:
	var c = _o.get("on_level", Callable())
	if c is Callable and (c as Callable).is_valid():
		(c as Callable).call(lv)


## How many settings the page shows (capsules and sliders).
func find_row_count() -> int:
	return seg.size() + sliders.size()


func _win() -> Window:
	return _o["win"] as Window


func _call(key: String) -> void:
	var c = _o.get(key, Callable())
	if c is Callable and (c as Callable).is_valid():
		(c as Callable).call()


func _section(parent: Control, text: String, rule_before: bool) -> void:
	if rule_before:
		var sp := Control.new()
		sp.custom_minimum_size.y = 4
		_spacers.append(sp)
		parent.add_child(sp)
		parent.add_child(Kit.rule())
	var l := Kit.label(text, 18, Kit.COL_GOLD)
	l.name = "section_" + text.to_lower()
	parent.add_child(l)


## The row's frame: label + description left, the control right (below on a narrow layout).
func _frame(parent: Control, key: String, label: String, desc: String, control: Control) -> void:
	var left := Kit.vbox(1)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER   # (a label alone, its description hidden on a short page, sits level with its control)
	var l := Kit.label(label, 16, Kit.COL_BONE)
	left.add_child(l)
	var d := Kit.label(desc, 13, Kit.COL_DIM, true)
	d.name = "desc_" + key
	descs[key] = d
	if desc != "":
		left.add_child(d)
	var row: Control
	if bool(_o.get("narrow", false)):
		var v := Kit.vbox(4)
		v.add_child(left)
		control.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(control)
		row = v
	else:
		var h := Kit.hbox(14)
		h.add_child(left)
		control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(control)
		row = h
	row.name = "row_" + key
	parent.add_child(row)


func _choice(parent: Control, key: String, label: String, desc: String, options: Array, value, tip_title: String, tip_text: String, cb: Callable) -> void:
	var sg := Kit.segmented(options, value, Callable(), "%s_%s" % [str(_o["prefix"]), key])
	sg.changed.connect(func(v):
		if not _building:
			cb.call(v))
	Kit.tip(sg, tip_title, tip_text)
	seg[key] = sg
	_frame(parent, key, label, desc, sg)


## A second capsule on an existing row, beside that row's control (its own key, value and tip).
func _beside(row_key: String, key: String, options: Array, value, tip_title: String, tip_text: String, cb: Callable) -> void:
	var first := seg[row_key] as Control
	var host := first.get_parent()
	if str(host.name).begins_with("cap_"):
		host = host.get_parent()   # (the capsule sits in its caption unit, inside the pair)
	var pair: Container = Kit.hbox(10)
	if bool(_o.get("narrow", false)):
		pair = Kit.flow(10)   # (narrow: the capsules wrap)
	if host.has_meta("beside"):
		pair = host as Container   # (a third control on a row already shared: it joins the pair)
	else:
		pair.size_flags_vertical = first.size_flags_vertical
		# (a flow shrunk to its minimum is only as wide as its widest child, so it would wrap every unit: narrow fills the row's width)
		pair.size_flags_horizontal = Control.SIZE_FILL if bool(_o.get("narrow", false)) else first.size_flags_horizontal
		pair.set_meta("beside", true)
		host.add_child(pair)
		host.move_child(pair, first.get_index())
		var u0 := _unit()   # (the row's own capsule: a blank caption line keeps it level with the captioned ones; the row label names it)
		u0.name = "cap_" + row_key
		var blank := Kit.label(" ", 12, Kit.COL_DIM)   # (a blank caption line keeps the first capsule level with the captioned ones, wide or narrow)
		blank.modulate.a = 0.0
		blank.name = "caption_" + row_key
		u0.add_child(blank)
		pair.add_child(u0)
		first.reparent(u0, false)
	var sg := Kit.segmented(options, value, Callable(), "%s_%s" % [str(_o["prefix"]), key])
	sg.changed.connect(func(v):
		if not _building:
			cb.call(v))
	Kit.tip(sg, tip_title, tip_text)
	seg[key] = sg
	var unit := _unit()   # caption over capsule: the unit wraps as one on a narrow flow
	unit.name = "cap_" + key
	var cap := Kit.label(tip_title, 12, Kit.COL_DIM)
	cap.name = "caption_" + key
	unit.add_child(cap)
	unit.add_child(sg)
	pair.add_child(unit)


## A caption unit: caption over capsule (wraps as one on a narrow flow); on the shortest wide page (level 3) the caption sits
## left of its capsule instead, so the row keeps its height.
func _unit() -> BoxContainer:
	var u := BoxContainer.new()
	u.vertical = true
	u.add_theme_constant_override("separation", 2)
	units.append(u)
	return u


func _toggle(parent: Control, key: String, label: String, desc: String, on: bool, tip_title: String, tip_text: String, cb: Callable) -> void:
	var nm := key if key.begins_with("audio_") else "%s_%s" % [str(_o["prefix"]), key]
	var sg := Kit.toggle(on, Callable(), nm)
	sg.changed.connect(func(v):
		if not _building:
			cb.call(int(v) == 1))
	Kit.tip(sg, tip_title, tip_text)
	seg[key] = sg
	_frame(parent, key, label, desc, sg)


func _slider(parent: Control, k: String, label: String) -> void:
	var a = AudioFx.inst()
	var vol: Dictionary = a.vol if a != null else AudioFx.DEFAULTS
	var h := Kit.hbox(8)
	var s := Kit.slider(int(vol[k]), Callable(), 180.0)
	s.name = "audio_" + k
	var vl := Kit.label("", 15, Kit.COL_BONE)
	vl.custom_minimum_size.x = 48
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(s)
	h.add_child(vl)
	s.value_changed.connect(func(v: float):
		vl.text = "%d%%" % int(v)
		if _building:
			return
		var au = AudioFx.inst()
		if au != null:
			au.set_volume(k, int(v)))
	s.drag_ended.connect(func(_c: bool): AudioFx.play("tap", 1.0))
	Kit.tip(s, label, "Drag to set it from 0 to 100 percent.")
	sliders[k] = s
	_vals[k] = vl
	vl.text = "%d%%" % int(s.value)
	_slider_h[k] = h
	_frame(parent, "audio_" + k, label, "", h)
	_slider_row[k] = parent.get_child(parent.get_child_count() - 1)


## The controls show the stored values again (a battle may have switched Soldiers, another page the size).
func refresh() -> void:
	_building = true
	var put := func(key: String, v):
		if seg.has(key):
			(seg[key] as Kit.Segmented).set_value(v)
	put.call("ui_size", UiScale.size_name())
	put.call("confirm_orders", ConfirmOrders.pref())
	put.call("quality", Quality.load_pref())
	put.call("render_scale", RenderScale.load_pref())
	put.call("soldiers", SoldierLayer.load_pref())
	put.call("figures", Figures3D.load_pref())
	put.call("fullscreen", 1 if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else 0)
	put.call("battle_look", BattleLook.pref())
	put.call("battle_dive", "on" if TableMotion.enabled() else "off")
	MapView.load_view_pref()
	put.call("map_view", "terrain" if MapView.terrain_view else "political")
	put.call("map_style", MapView.style_pref)
	put.call("menu_emblems", MenuPrefs.stored_emblems())
	var a = AudioFx.inst()
	put.call("audio_mute", 0 if a != null and a.muted else 1)
	var vol: Dictionary = a.vol if a != null else AudioFx.DEFAULTS
	for k in sliders:
		(sliders[k] as HSlider).value = int(vol[k])
		(_vals[k] as Label).text = "%d%%" % int(vol[k])
	if descs.has("quality"):
		var p := Quality.load_pref()
		(descs["quality"] as Label).text = "How much detail to draw%s." % (" (now %s)" % ("Low" if Quality.is_low() else "High") if p == "auto" else "")
	if descs.has("menu_emblems"):
		var e := MenuPrefs.stored_emblems()
		var none := e == "painted" and Emblem.painted("west") == null and Emblem.painted("rome") == null
		(descs["menu_emblems"] as Label).text = "The marks of the two settings." + (" (No painted files installed.)" if none else "")
	_building = false
