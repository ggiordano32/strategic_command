extends RefCounted
## Ship status marks at sea (2026-11-13, docs/design/ui.md "The sea battle HUD in line with the land's"): the land's marks
## (game/status_marks.gd draws them) for a ship's card and her marker, derived in the view from the sea sim's state; nothing
## is added to the sim and nothing is written back.
##   struck  a lowered flag: she has struck her colours (u_state S_STRUCK)
##   burn    a flame: she is on fire (s_burn), or a fire ship is lit
##   flood   a drop over waves: taking water: her hull fell by FLOOD_PM per mille of its start or more in the last WIN_SEC s
##   win     a solid up triangle: winning the boarding fight she is in
##   lose    a solid down triangle: losing it (pulsing, "lose!", when her crew is under a third of her start)
## The boarding tide has no sim state. Once a sim second the tracker samples every ship's hull and crew; while she is grappled
## the crew each side lost over the last WIN_SEC seconds is compared: winning at +margin men, losing at -margin (margin the
## larger of TIDE_MIN and a twentieth of her starting crew), a state is kept while the score stays beyond half the margin, and
## it clears HOLD_SEC after the grapple ends. One pass over the ships a sim second.

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const StatusMarks := preload("res://game/status_marks.gd")

const WIN_SEC := 10
const HOLD_SEC := 3
const FLOOD_PM := 40        # per mille of the hull at the start lost over the window before "taking water" shows
const TIDE_MIN := 3         # men

var _sec := -1
var _n := 0
var _hull := PackedInt32Array()     # n * (WIN_SEC + 1): hull at each second's sample (ring)
var _crew := PackedInt32Array()
var _first := 0
var tide := PackedInt32Array()      # per ship: 1 winning, -1 losing, 0 even
var flood := PackedInt32Array()     # per ship: hull per mille of the start lost over the window
var own_lost := PackedInt32Array()  # the window's crew lost, her own and her opponent's (the plate's numbers)
var opp_lost := PackedInt32Array()
var _last_grap := PackedInt32Array()  # the last second she was grappled (-100: never)


func reset(sea) -> void:
	_n = sea.n_units
	_sec = -1
	_first = 0
	_hull = PackedInt32Array()
	_hull.resize(_n * (WIN_SEC + 1))
	_crew = PackedInt32Array()
	_crew.resize(_n * (WIN_SEC + 1))
	for a in [tide, flood, own_lost, opp_lost, _last_grap]:
		a.resize(_n)
	tide.fill(0)
	flood.fill(0)
	own_lost.fill(0)
	opp_lost.fill(0)
	_last_grap.fill(-100)


## Call every frame: it samples once a sim second (a sim restored to an earlier second starts over).
func update(sea) -> void:
	if sea.n_units != _n:
		reset(sea)
	var sec: int = sea.tick / 10
	if sec == _sec:
		return
	if sec < _sec:
		reset(sea)
	if _sec < 0:
		_first = sec
	_sec = sec
	var ring := sec % (WIN_SEC + 1)
	for s in _n:
		_hull[s * (WIN_SEC + 1) + ring] = sea.s_hull[s]
		_crew[s * (WIN_SEC + 1) + ring] = sea.s_crew[s]
	var back := mini(sec - _first, WIN_SEC)
	var old := (sec - back) % (WIN_SEC + 1)
	for s in _n:
		var live: bool = sea.u_state[s] == SeaSim.S_SAIL or sea.u_state[s] == SeaSim.S_STRUCK
		if not live:
			flood[s] = 0
			tide[s] = 0
			continue
		var h0: int = maxi(sea.s_hull0[s], 1)
		flood[s] = maxi(_hull[s * (WIN_SEC + 1) + old] - sea.s_hull[s], 0) * 1000 / h0
		var o: int = sea.s_grap[s]
		if o >= 0 and o < _n:
			_last_grap[s] = sec
			own_lost[s] = maxi(_crew[s * (WIN_SEC + 1) + old] - sea.s_crew[s], 0)
			opp_lost[s] = maxi(_crew[o * (WIN_SEC + 1) + old] - sea.s_crew[o], 0)
			var score: int = opp_lost[s] - own_lost[s]
			var margin: int = maxi(TIDE_MIN, sea.s_crew0[s] / 20)
			var t: int = tide[s]
			if score >= margin:
				t = 1
			elif score <= -margin:
				t = -1
			elif absi(score) * 2 < margin:
				t = 0
			tide[s] = t
		elif sec - _last_grap[s] >= HOLD_SEC:
			tide[s] = 0


## Ship s's marks, in priority order (at most StatusMarks.MAX_MARKS): "struck", "lose" / "lose!", "burn", "flood", "win".
func marks_of(sea, s: int) -> Array:
	var out: Array = []
	if s < 0 or s >= _n:
		return out
	var st: int = sea.u_state[s]
	if st == SeaSim.S_STRUCK:
		out.append("struck")
	elif st != SeaSim.S_SAIL:
		return out
	if tide.size() > s and tide[s] < 0:
		out.append("lose!" if sea.s_crew[s] * 3 < sea.s_crew0[s] else "lose")
	if sea.s_burn[s] > 0 or (ST.is_fire(sea.s_type[s]) and sea.s_lit[s] >= 0):
		out.append("burn")
	if st == SeaSim.S_SAIL and flood[s] >= FLOOD_PM:
		out.append("flood")
	if tide[s] > 0:
		out.append("win")
	if out.size() > StatusMarks.MAX_MARKS:
		out.resize(StatusMarks.MAX_MARKS)
	return out


## The plain sentences of ship s's marks (the plate and the card's tip).
func lines_of(sea, s: int) -> Array:
	var out: Array = []
	for m in marks_of(sea, s):
		match str(m):
			"struck":
				out.append("Struck her colours: she has surrendered and is out of the fight. Lay a ship alongside to take her.")
			"burn":
				if ST.is_fire(sea.s_type[s]):
					out.append("Ablaze: a lit fire ship. She sets alight whatever she touches.")
				elif sea.s_douse[s] != 0:
					out.append("On fire; all hands are at the buckets and her guns are silent until it is out.")
				else:
					out.append("On fire. The fire eats her hull and rigging and may reach the magazine. Douse puts all hands to the buckets (the guns are silent meanwhile).")
			"flood":
				var lost: int = flood[s]
				var left: int = 100 * sea.s_hull[s] / maxi(sea.s_hull0[s], 1)
				var secs := ""
				if lost > 0:
					var per_s: float = float(lost) * sea.s_hull0[s] / 1000.0 / WIN_SEC
					if per_s > 0.0:
						secs = ", sinking in about %d s at this rate" % int(float(sea.s_hull[s]) / per_s)
				out.append("Taking water: her hull is at %d %% and fell %.1f %% of its start in the last %d s%s." % [left, lost / 10.0, WIN_SEC, secs])
			"win":
				out.append("Winning the boarding fight: in the last %d s her crew lost %d men to the enemy's %d." % [WIN_SEC, own_lost[s], opp_lost[s]])
			"lose", "lose!":
				var w := "Losing the boarding fight: in the last %d s her crew lost %d men to the enemy's %d." % [WIN_SEC, own_lost[s], opp_lost[s]]
				if str(m) == "lose!":
					w += " Her crew is down to a third: she may be taken."
				out.append(w)
	return out


# ------------------------------------------------------------------------------------------------ the ship bars' glyphs
## (2026-11-16, docs/design/ui.md "Ship bars explain themselves") One glyph, one colour and one sentence for each quantity a bar
## shows, the same over the ship, on her card, in the Key and in the Ship book: hull (a hull's cross-section), rigging (a sail),
## crew (a head under a hat), guns (a cannon; the card writes P or S beside it), morale (a flag). Drawn in code on a dark disc
## the way the status marks above are, no texture.

const BAR_KINDS := ["hull", "rig", "crew", "guns", "mor"]
const COL_RIG := Color(0.93, 0.87, 0.66)        # sail cloth
const COL_CREW := Color(0.6, 0.75, 1.0)
const COL_GUN_LOADED := Color(1.0, 0.85, 0.4)
const COL_GUN_RELOAD := Color(0.62, 0.56, 0.42)
const COL_MORALE := Color(0.95, 0.6, 0.74)
const COL_KEY := Color(0.04, 0.03, 0.02, 0.92)   # the keyline round every bar


## The colour of a bar: hull by its fraction (green above half, amber above a quarter, red below), the rest one each.
static func bar_col(kind: String, frac := 1.0, loaded := true) -> Color:
	match kind:
		"hull":
			return Color(0.45, 0.85, 0.4) if frac > 0.5 else (Color(0.95, 0.7, 0.25) if frac > 0.25 else Color(0.95, 0.3, 0.25))
		"rig":
			return COL_RIG
		"crew":
			return COL_CREW
		"guns":
			return COL_GUN_LOADED if loaded else COL_GUN_RELOAD
		"mor":
			return COL_MORALE
	return Color.WHITE


## A bar: a dark keyline, a dark trough, the fill. `r` is the bar itself (the keyline is drawn 1 px outside it).
static func draw_bar(ci: CanvasItem, r: Rect2, frac: float, col: Color) -> void:
	ci.draw_rect(r.grow(1.0), COL_KEY)
	ci.draw_rect(r, Color(0.0, 0.0, 0.0, 0.62))
	var w := r.size.x * clampf(frac, 0.0, 1.0)
	if w > 0.0:
		ci.draw_rect(Rect2(r.position, Vector2(maxf(w, 1.0) if frac > 0.0 else 0.0, r.size.y)), col)


## A glyph of diameter d centred at c, in colour col, on a dark disc.
static func draw_glyph(ci: CanvasItem, kind: String, c: Vector2, d: float, col: Color = Color.WHITE) -> void:
	var r := d * 0.5
	ci.draw_circle(c, r * 1.1, COL_KEY)
	ci.draw_circle(c, r, Color(col.darkened(0.72), 0.96))
	var lw := maxf(1.0, r * 0.2)
	match kind:
		"hull":
			# a cross-section: the bowl of the hull with a deck line and a plank seam
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.78, -r * 0.2), c + Vector2(r * 0.78, -r * 0.2),
				c + Vector2(r * 0.46, r * 0.6), c + Vector2(-r * 0.46, r * 0.6)]), col)
			ci.draw_line(c + Vector2(-r * 0.62, r * 0.18), c + Vector2(r * 0.62, r * 0.18), col.darkened(0.6), maxf(0.8, r * 0.12))
			ci.draw_line(c + Vector2(-r * 0.78, -r * 0.2), c + Vector2(r * 0.78, -r * 0.2), col.lightened(0.3), lw)
		"rig":
			# a mast with a bellied square sail under its yard
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.55, -r * 0.62), c + Vector2(r * 0.55, -r * 0.62),
				c + Vector2(r * 0.62, r * 0.05), c + Vector2(r * 0.42, r * 0.4), c + Vector2(-r * 0.42, r * 0.4), c + Vector2(-r * 0.62, r * 0.05)]), col)
			ci.draw_line(c + Vector2(0, -r * 0.88), c + Vector2(0, r * 0.82), col.lightened(0.25), lw)
			ci.draw_line(c + Vector2(-r * 0.72, -r * 0.62), c + Vector2(r * 0.72, -r * 0.62), col.lightened(0.25), lw)
		"crew":
			# a head under a tricorn hat, and the shoulders
			ci.draw_circle(c + Vector2(0, -r * 0.12), r * 0.3, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.62, r * 0.78), c + Vector2(-r * 0.5, r * 0.32),
				c + Vector2(0, r * 0.2), c + Vector2(r * 0.5, r * 0.32), c + Vector2(r * 0.62, r * 0.78)]), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.7, -r * 0.3), c + Vector2(0, -r * 0.88), c + Vector2(r * 0.7, -r * 0.3)]), col.lightened(0.2))
		"guns":
			# a cannon: the barrel on its carriage, a wheel under it
			ci.draw_line(c + Vector2(-r * 0.7, r * 0.05), c + Vector2(r * 0.72, -r * 0.2), col, maxf(1.6, r * 0.55))
			ci.draw_circle(c + Vector2(-r * 0.7, r * 0.05), r * 0.3, col)
			ci.draw_circle(c + Vector2(-r * 0.12, r * 0.55), r * 0.3, col.lightened(0.15))
			ci.draw_circle(c + Vector2(-r * 0.12, r * 0.55), r * 0.1, col.darkened(0.7))
		"mor":
			# a flag flying: the staff and a swallow-tailed pennant
			ci.draw_line(c + Vector2(-r * 0.5, -r * 0.82), c + Vector2(-r * 0.5, r * 0.82), col.lightened(0.2), lw)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.5, -r * 0.78), c + Vector2(r * 0.78, -r * 0.5),
				c + Vector2(r * 0.3, -r * 0.2), c + Vector2(r * 0.78, r * 0.1), c + Vector2(-r * 0.5, 0.0)]), col)


## Morale as a fraction of the full line (the sim's s_mor starts at 100 and a ship strikes when it is gone).
static func morale_frac(sea, s: int) -> float:
	return clampf(float(sea.s_mor[s]) / 100.0, 0.0, 1.0)


## The plate's one line for a bar of ship s (the number as well as the words). side: 0 port, 1 starboard (guns).
static func bar_line(sea, s: int, kind: String, side := 0) -> String:
	match kind:
		"hull":
			return "Hull %d of %d: she sinks at nothing." % [sea.s_hull[s], sea.s_hull0[s]]
		"rig":
			return "Rigging %d %%: torn sails slow her." % (100 * sea.s_rig[s] / maxi(sea.s_rig0[s], 1))
		"crew":
			return "Crew %d of %d: guns, sails and boarding need hands." % [sea.s_crew[s], sea.s_crew0[s]]
		"guns":
			var rl: int = sea.s_rl[s * 2 + side]
			return "%s guns: %s." % ["Port" if side == 0 else "Starboard", "loaded" if rl == 0 else "reloading"]
		"mor":
			return "Morale %d %%: when it breaks she strikes." % clampi(sea.s_mor[s], 0, 150)
	return ""
