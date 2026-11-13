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
