extends VBoxContainer
## The auto-resolve card (2026-11-11; view only): what the real battle sim is doing while a human's land auto-resolve
## runs (game/campaign/auto_resolve.gd). The battle clock against its time limit, both sides' men alive over started
## draining live, a ticker of real events (at most one new line a second), the battle's weather, and "Fight it myself"
## (offered while it runs: nothing of the auto-resolve has been uploaded or applied until it ends, and online the
## same seat may claim the battle again as "fight"). It only reads the resolver; it writes nothing of the rules.

const Kit := preload("res://game/campaign/ui_kit.gd")
const CData := preload("res://campaign/cdata.gd")
const Weather := preload("res://game/weather.gd")
const Ticker := preload("res://game/campaign/auto_ticker.gd")

const LINE_MS := 1000
const CARD_MS := 100       # the card's own update (bars, labels, ticker) runs at most this often, and once more at the end (force)
const KEEP_LINES := 3

var resolver: Node = null
var ours := 0              # the viewer's sim side
var clock_bar: ProgressBar
var clock_label: Label
var bars: Array = [null, null]       # per row (ours, theirs)
var bar_labels: Array = [null, null]
var ticker_labels: Array = []
var shown: Array = []      # the ticker's lines on screen, newest first (strings)
var _seen := 0             # lines of the resolver's ticker taken so far
var _last_ms := -100000
var _card_ms := -100000    # when the card last updated
var _rows: Array = [0, 1]  # row -> sim side


## b the pending battle, sim_side the build's [side of attackers, of defenders], cs the viewer's campaign side (0 / 1),
## weather the battle's weather token. ("Fight it myself" is the dialog's own button, in the bar that never scrolls.)
func setup(res: Node, b: Dictionary, cs: int, weather: String) -> void:
	resolver = res
	name = "auto_card"
	add_theme_constant_override("separation", 6)
	var ss: Array = res.built["sim_side"]
	ours = int(ss[cs])
	_rows = [ours, 1 - ours]
	var city := str(CData.REGIONS[int(b["r"])]["city"])
	var head := Kit.label("Auto-resolving the battle at %s: the real battle, both armies under the battle AI%s." % [
		city, " (big battle: fast mode, half-size units)" if res.scale < 100 else ""], Kit.FONT_SMALL + 1, Color.WHITE, true)
	head.name = "auto_head"
	add_child(head)
	if weather != "":
		var wl := Kit.label("Fought in: " + Weather.short_line(weather).get_slice(":", 0) + ".", Kit.FONT_SMALL, Kit.COL_DIM, true)
		wl.name = "auto_weather"
		wl.mouse_filter = Control.MOUSE_FILTER_PASS
		Kit.label_icon(wl, Weather.icon_of(weather))
		Kit.tip(wl, Weather.rule_title(weather), "\n".join(Weather.effects(weather)))
		add_child(wl)
	var facs: Array = [int(b["att_f"]), int(b["def_f"])]
	for row in 2:
		var sim_side: int = _rows[row]
		var camp_side := 0 if int(ss[0]) == sim_side else 1
		var h := Kit.hbox(8)
		h.add_child(Kit.faction_mark(facs[camp_side], 18.0))
		var nm := Kit.label(("%s (you)" if row == 0 else "%s") % str(CData.FACTIONS[facs[camp_side]]["name"]), Kit.FONT_SMALL, Color.WHITE)
		nm.custom_minimum_size.x = 110
		h.add_child(nm)
		var pb := ProgressBar.new()
		pb.name = "auto_men_%d" % row
		pb.custom_minimum_size = Vector2(150, 16)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pb.max_value = 1.0
		pb.value = 1.0
		pb.step = 0.001
		pb.show_percentage = false
		var fill := StyleBoxFlat.new()
		fill.bg_color = CData.faction_color(facs[camp_side])
		pb.add_theme_stylebox_override("fill", fill)
		var back := StyleBoxFlat.new()
		back.bg_color = Color(0.1, 0.08, 0.06, 0.8)
		pb.add_theme_stylebox_override("background", back)
		h.add_child(pb)
		var n := Kit.label("", Kit.FONT_SMALL, Kit.COL_DIM)
		n.name = "auto_men_text_%d" % row
		n.custom_minimum_size.x = 96
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(n)
		bars[row] = pb
		bar_labels[row] = n
		add_child(h)
	clock_label = Kit.label("", Kit.FONT_SMALL, Kit.COL_DIM)
	clock_label.name = "auto_clock_text"
	add_child(clock_label)
	clock_bar = ProgressBar.new()
	clock_bar.name = "auto_clock"
	clock_bar.custom_minimum_size = Vector2(300, 14)
	clock_bar.max_value = 1.0
	clock_bar.step = 0.001
	clock_bar.show_percentage = false
	var cf := StyleBoxFlat.new()
	cf.bg_color = Kit.COL_RULE
	clock_bar.add_theme_stylebox_override("fill", cf)
	var cb := StyleBoxFlat.new()
	cb.bg_color = Color(0.1, 0.08, 0.06, 0.8)
	clock_bar.add_theme_stylebox_override("background", cb)
	add_child(clock_bar)
	var tk := Kit.vbox(1)
	tk.name = "auto_ticker"
	tk.custom_minimum_size.y = KEEP_LINES * (Kit.FONT_SMALL + 6)
	for i in KEEP_LINES:
		var l := Kit.label(" ", Kit.FONT_SMALL, Color.WHITE if i == 0 else Kit.COL_DIM)
		l.name = "auto_line_%d" % i
		l.clip_text = true
		ticker_labels.append(l)
		tk.add_child(l)
	add_child(tk)
	refresh()


## Bring the card up to the resolver's state: called every frame, it updates at most every CARD_MS (the first call and
## `force`, the last one, always).
func refresh(force := false) -> void:
	if resolver == null or resolver.sim == null:
		return
	var now := Time.get_ticks_msec()
	if not force and now - _card_ms < CARD_MS:
		return
	_card_ms = now
	var r: Dictionary = resolver.readout()
	var alive: Array = r["alive"]
	var started: Array = r["started"]
	for row in 2:
		var s: int = _rows[row]
		var st := maxi(int(started[s]), 1)
		bars[row].value = float(alive[s]) / st
		bar_labels[row].text = "%d / %d" % [int(alive[s]), int(started[s])]
	var tick := int(r["tick"])
	var limit := int(r["limit"])
	clock_bar.value = clampf(float(tick) / maxf(float(limit), 1.0), 0.0, 1.0)
	var sec := tick / 10
	var lsec := limit / 10
	clock_label.text = "Battle clock %d:%02d of %d:%02d" % [sec / 60, sec % 60, lsec / 60, lsec % 60]
	_ticker()


## At most one new line a second (the first at once): the most important of what happened meanwhile, the later on a tie.
func _ticker() -> void:
	var lines: Array = resolver.ticker.lines
	if _seen >= lines.size():
		return
	var now := Time.get_ticks_msec()
	if not shown.is_empty() and now - _last_ms < LINE_MS:
		return
	var best := -1
	for i in range(_seen, lines.size()):
		if best < 0 or int(lines[i]["prio"]) >= int(lines[best]["prio"]):
			best = i
	_seen = lines.size()
	_last_ms = now
	shown.push_front(Ticker.said(lines[best], ours) + ".")
	while shown.size() > KEEP_LINES:
		shown.pop_back()
	for i in KEEP_LINES:
		(ticker_labels[i] as Label).text = str(shown[i]) if i < shown.size() else " "
