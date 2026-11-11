extends RefCounted
## Unit status marks (2026-11-11; docs/design/ui.md "Unit status marks"): small marks on a unit's marker and card for what
## its men suffer, drawn for both sides' visible units. View only: it READS the sim and writes nothing back.
##   poison  a green drop: men of the unit are poisoned (u_poisoned)
##   burn    a flame: the unit burns (u_burn)
##   win     a solid up triangle: the unit is winning its melee
##   lose    a solid down triangle: it is losing (pulsing when about to break: morale under the shaken line, 450)
## The melee tide has no sim state. Once a sim second the tracker samples every unit's men alive and morale; the men a
## unit lost in each second go into a ring of WIN_SEC seconds, and so do the men its melee opponents lost (the enemy
## units whose box is within the contact margin of its box). Score, in men: the opponents' losses minus its own, minus
## the morale it lost over the window beyond MOR_FREE (a fast fall counts against it, MOR_PER_MAN morale a man). Losing
## when the score is at most -margin, winning at +margin, margin the larger of TIDE_MIN men and a quarter of the men
## that fell on both sides; a state is kept while the score stays beyond half the margin, and any change waits at
## least HOLD_SEC after the last one, so the mark does not flicker. Out of melee for HOLD_SEC seconds: no tide.
## The cost is one pass over the units a sim second (opponents for the units in contact only), no per-soldier work.

const BattleSim := preload("res://sim/battle_sim.gd")

const WIN_SEC := 8          # the window, sim seconds
const HOLD_SEC := 3         # a state is kept at least this long; no melee for this long clears it
const TIDE_MIN := 4         # men: the least margin
const MOR_FREE := 60        # morale lost over the window before it counts
const MOR_PER_MAN := 25     # ... and then this much morale weighs one man
const SHAKEN := 450         # the card strip's "shaken" line (morale less fright)
const MAX_MARKS := 3

var _sec := -1
var _n := 0
var _prev_alive := PackedInt32Array()
var _own := PackedInt32Array()      # n * WIN_SEC: men lost per sim second, ring by second
var _opp := PackedInt32Array()      # n * WIN_SEC: men its melee opponents lost
var _mor := PackedInt32Array()      # n * (WIN_SEC + 1): morale (less fright) at each second's sample
var _first := 0                     # the second of the first sample since a reset
var _fight := PackedInt32Array()    # the last second the unit fought (-100: never)
var tide := PackedInt32Array()      # per unit: 1 winning, -1 losing, 0 even
var _since := PackedInt32Array()    # the second the state last changed
var last_own := PackedInt32Array()  # the window's sums at the last sample (the plate's numbers)
var last_opp := PackedInt32Array()
var last_mdrop := PackedInt32Array()
var changes := 0                    # (tests) how many state changes were made in all


func reset(sim: BattleSim) -> void:
	_n = sim.n_units
	_sec = -1
	_first = 0
	changes = 0
	_prev_alive = PackedInt32Array(); _prev_alive.resize(_n)
	_own = PackedInt32Array(); _own.resize(_n * WIN_SEC)
	_opp = PackedInt32Array(); _opp.resize(_n * WIN_SEC)
	_mor = PackedInt32Array(); _mor.resize(_n * (WIN_SEC + 1))
	_fight = PackedInt32Array(); _fight.resize(_n); _fight.fill(-100)
	tide = PackedInt32Array(); tide.resize(_n)
	_since = PackedInt32Array(); _since.resize(_n); _since.fill(-100)
	last_own = PackedInt32Array(); last_own.resize(_n)
	last_opp = PackedInt32Array(); last_opp.resize(_n)
	last_mdrop = PackedInt32Array(); last_mdrop.resize(_n)


## Sample if a new sim second has begun (cheap otherwise; call it as often as you like).
func update(sim: BattleSim) -> void:
	var sec: int = sim.tick / BattleSim.TICKS_PER_SECOND
	if sec == _sec and sim.n_units == _n:
		return
	if sim.n_units != _n or sec < _sec:
		reset(sim)   # (a restored snapshot, or another battle)
	var gap := 1 if _sec < 0 else mini(sec - _sec, WIN_SEC)
	var slot := sec % WIN_SEC
	var first := _sec < 0
	# (seconds skipped between two samples, at a fast speed: their slots are empty, the loss goes to this one)
	for g in range(1, gap):
		var sl := (sec - g) % WIN_SEC
		for u in _n:
			_own[u * WIN_SEC + sl] = 0
			_opp[u * WIN_SEC + sl] = 0
	var loss := PackedInt32Array()
	loss.resize(_n)
	for u in _n:
		var a: int = sim.u_alive[u]
		loss[u] = 0 if first else maxi(_prev_alive[u] - a, 0)
		_prev_alive[u] = a
		_mor[u * (WIN_SEC + 1) + sec % (WIN_SEC + 1)] = sim.u_morale[u] - sim.u_fright[u]
		if sim.u_fighting[u] > 0 and sim.u_state[u] == BattleSim.U_READY:
			_fight[u] = sec
	if first:
		_first = sec
	for u in _n:
		_own[u * WIN_SEC + slot] = loss[u]
		var o_loss := 0
		if sim.u_contact[u] != 0 and sim.u_state[u] == BattleSim.U_READY:
			var su: int = sim.u_side[u]
			var x0: int = sim.u_minx[u] - BattleSim.CONTACT_MARGIN
			var x1: int = sim.u_maxx[u] + BattleSim.CONTACT_MARGIN
			var y0: int = sim.u_miny[u] - BattleSim.CONTACT_MARGIN
			var y1: int = sim.u_maxy[u] + BattleSim.CONTACT_MARGIN
			for o in _n:
				if loss[o] == 0 or sim.u_side[o] == su or sim.u_state[o] > BattleSim.U_DESTROYED:
					continue
				if sim.u_maxx[o] < x0 or sim.u_minx[o] > x1 or sim.u_maxy[o] < y0 or sim.u_miny[o] > y1:
					continue
				o_loss += loss[o]
		_opp[u * WIN_SEC + slot] = o_loss
	for u in _n:
		_eval(sim, u, sec)
	_sec = sec


func _eval(sim: BattleSim, u: int, sec: int) -> void:
	var cur: int = tide[u]
	var in_melee := sec - _fight[u] <= HOLD_SEC and sim.u_state[u] == BattleSim.U_READY and sim.u_alive[u] > 0
	var own := 0
	var opp := 0
	for k in WIN_SEC:
		own += _own[u * WIN_SEC + k]
		opp += _opp[u * WIN_SEC + k]
	var old_sec := maxi(sec - WIN_SEC, _first)
	var m_old: int = _mor[u * (WIN_SEC + 1) + old_sec % (WIN_SEC + 1)]
	var m_now: int = _mor[u * (WIN_SEC + 1) + sec % (WIN_SEC + 1)]
	var mdrop := maxi(m_old - m_now, 0)
	last_own[u] = own
	last_opp[u] = opp
	last_mdrop[u] = mdrop
	var want := cur
	if not in_melee:
		want = 0
	else:
		var score10 := (opp - own) * 10 - maxi(mdrop - MOR_FREE, 0) * 10 / MOR_PER_MAN
		var margin10 := maxi(TIDE_MIN * 10, (own + opp) * 10 / 4)
		if score10 <= -margin10:
			want = -1
		elif score10 >= margin10:
			want = 1
		elif cur == -1 and score10 >= -margin10 / 2:
			want = 0
		elif cur == 1 and score10 <= margin10 / 2:
			want = 0
	if want != cur and (sec - _since[u] >= HOLD_SEC or not in_melee):
		tide[u] = want
		_since[u] = sec
		changes += 1


## Unit u's marks, in drawing order: "poison", "burn", then "win", "lose" or "lose!" (pulsing: about to break).
func marks_of(sim: BattleSim, u: int) -> Array:
	var out := []
	if u < 0 or u >= sim.n_units or sim.u_state[u] >= BattleSim.U_DESTROYED or sim.u_alive[u] <= 0:
		return out
	if sim.poi_on != 0 and sim.u_poisoned[u] > 0:
		out.append("poison")
	if sim.u_burn[u] > 0:
		out.append("burn")
	if u < tide.size() and sim.u_state[u] == BattleSim.U_READY:
		if tide[u] > 0:
			out.append("win")
		elif tide[u] < 0:
			out.append("lose!" if sim.u_morale[u] - sim.u_fright[u] < SHAKEN else "lose")
	return out


## The plate's plain sentences for unit u's marks, one a mark.
func lines_of(sim: BattleSim, u: int) -> Array:
	var out := []
	for m in marks_of(sim, u):
		match str(m):
			"poison":
				var pn: int = sim.u_poisoned[u]
				var secs := BattleSim.POISON_T / BattleSim.TICKS_PER_SECOND
				var die := maxi(pn / BattleSim.POISON_PER, 1)
				out.append("Poisoned: %d %s, losing %s every %d s." % [pn, "man" if pn == 1 else "men",
					"one" if die == 1 else str(die), secs])
			"burn":
				out.append("Burning: the men are on fire and lose heart while it lasts.")
			"win":
				out.append("Winning this fight: %d men lost to their %d in the last moments%s." % [
					last_own[u], last_opp[u], ", morale holding" if last_mdrop[u] <= MOR_FREE else ""])
			"lose", "lose!":
				var s := "Losing this fight: %d men lost to their %d in the last moments" % [last_own[u], last_opp[u]]
				s += ", morale falling." if last_mdrop[u] > MOR_FREE else "."
				if str(m) == "lose!":
					s += " About to break."
				out.append(s)
	return out


# ------------------------------------------------------------------ drawing ---
const COL_POISON := Color(0.55, 0.95, 0.22)
const COL_BURN := Color(1.0, 0.55, 0.15)
const COL_WIN := Color(0.35, 0.9, 0.42)
const COL_LOSE := Color(1.0, 0.32, 0.25)
const COL_RIM := Color(0.05, 0.04, 0.02, 0.9)


static func col_of(kind: String) -> Color:
	match kind:
		"poison": return COL_POISON
		"burn": return COL_BURN
		"win": return COL_WIN
	return COL_LOSE


## One mark as a dark disc of diameter d centred at c with its glyph (shapes differ, not only colours: a drop, a flame, a
## solid up triangle, a solid down triangle). t: seconds, for the pulse of "lose!". Used by the world and by the cards.
static func draw_mark(ci: CanvasItem, kind: String, c: Vector2, d: float, t: float = 0.0) -> void:
	var r := d * 0.5
	var col := col_of(kind)
	var k := kind.trim_suffix("!")
	var pulse := kind == "lose!"
	var a := 1.0
	if pulse:
		var s := 0.5 + 0.5 * sin(t * 7.0)
		a = 0.55 + 0.45 * s
		ci.draw_circle(c, r * (1.25 + 0.2 * s), Color(col, 0.35 * s))
	ci.draw_circle(c, r * 1.12, COL_RIM)
	ci.draw_circle(c, r, Color(col.darkened(0.7), 0.95))
	var g := Color(col, a)
	match k:
		"poison":
			ci.draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, -r * 0.78), c + Vector2(r * 0.28, -r * 0.3), c + Vector2(r * 0.5, 0.1 * r),
				c + Vector2(r * 0.46, r * 0.4), c + Vector2(r * 0.24, r * 0.64), c + Vector2(0, r * 0.72),
				c + Vector2(-r * 0.24, r * 0.64), c + Vector2(-r * 0.46, r * 0.4), c + Vector2(-r * 0.5, 0.1 * r),
				c + Vector2(-r * 0.28, -r * 0.3)]), g)
			ci.draw_circle(c + Vector2(-r * 0.16, r * 0.18), r * 0.1, Color(1, 1, 1, 0.55))
		"burn":
			ci.draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, -r * 0.85), c + Vector2(r * 0.22, -r * 0.4), c + Vector2(r * 0.55, -r * 0.05),
				c + Vector2(r * 0.5, r * 0.4), c + Vector2(r * 0.25, r * 0.7), c + Vector2(-r * 0.25, r * 0.7),
				c + Vector2(-r * 0.5, r * 0.4), c + Vector2(-r * 0.5, -r * 0.1), c + Vector2(-r * 0.2, -r * 0.2),
				c + Vector2(-r * 0.12, -r * 0.55)]), g)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.05), c + Vector2(r * 0.26, r * 0.35),
				c + Vector2(r * 0.14, r * 0.6), c + Vector2(-r * 0.14, r * 0.6), c + Vector2(-r * 0.26, r * 0.35)]),
				Color(1.0, 0.9, 0.4))
		"win":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.62), c + Vector2(r * 0.62, r * 0.4),
				c + Vector2(-r * 0.62, r * 0.4)]), g)
		_:
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, r * 0.62), c + Vector2(-r * 0.62, -r * 0.4),
				c + Vector2(r * 0.62, -r * 0.4)]), g)
