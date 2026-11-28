extends RefCounted
## Unit status marks (2026-11-11; docs/design/ui.md "Unit status marks"): small marks on a unit's marker and card for what
## its men suffer, drawn for both sides' visible units. View only: it READS the sim and writes nothing back.
##   poison  a green drop: men of the unit are poisoned (u_poisoned)
##   burn    a flame: the unit burns (u_burn)
##   win     a solid up triangle: the unit is winning its melee
##   form    three short bars: a musket company in a street is forming a line across it (BattleSim.street_forming)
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
const FIRE_MIN := 3         # men lost to missiles over the window before "under fire" shows (or won, for the shooters)

## How the causes are told apart (the sim keeps no per-unit cause counter and none is added): a unit's men lost in a sim
## second (the drop of u_alive) are MISSILE deaths for as much as the enemy shooters aimed at it (u_ftarget == the unit,
## not themselves in melee, plus the battery named in u_shelled_by for a hit in the last second) were credited with new kills
## (u_kills delta) that second, capped at the loss; the rest is MELEE when the unit is in contact (u_contact or fighting)
## and OTHER (poison, fire, a lone straggler) when not. The melee tide uses melee deaths only.
var _sec := -1
var _n := 0
var _prev_alive := PackedInt32Array()
var _prev_kills := PackedInt32Array()
var _own := PackedInt32Array()      # n * WIN_SEC: men lost in melee per sim second, ring by second
var _opp := PackedInt32Array()      # n * WIN_SEC: men its melee opponents lost in melee
var _own_m := PackedInt32Array()    # n * WIN_SEC: men lost to missiles
var _opp_m := PackedInt32Array()    # n * WIN_SEC: missile losses of the unit it shoots at
var _own_o := PackedInt32Array()    # n * WIN_SEC: other losses (poison, fire, not told)
var _mor := PackedInt32Array()      # n * (WIN_SEC + 1): morale (less fright) at each second's sample
var _first := 0                     # the second of the first sample since a reset
var _fight := PackedInt32Array()    # the last second the unit fought (-100: never)
var tide := PackedInt32Array()      # per unit: 1 winning, -1 losing, 0 even (the melee exchange)
var fire := PackedInt32Array()      # per unit: -1 under fire / losing the exchange of fire, 1 winning it, 0 none
var _since := PackedInt32Array()    # the second the tide state last changed
var _fsince := PackedInt32Array()   # ... the fire state
var last_own := PackedInt32Array()  # the window's sums at the last sample (the plate's numbers): melee deaths
var last_opp := PackedInt32Array()  # ... its melee opponents' melee deaths
var last_own_m := PackedInt32Array()  # ... men lost to missiles
var last_opp_m := PackedInt32Array()  # ... the missile losses of the unit it shoots at
var last_own_o := PackedInt32Array()  # ... men lost to other causes
var last_mdrop := PackedInt32Array()
var changes := 0                    # (tests) how many state changes were made in all


func _ia(n: int, v := 0) -> PackedInt32Array:
	var a := PackedInt32Array()
	a.resize(n)
	if v != 0:
		a.fill(v)
	return a


func reset(sim: BattleSim) -> void:
	_n = sim.n_units
	_sec = -1
	_first = 0
	changes = 0
	_prev_alive = _ia(_n)
	_prev_kills = _ia(_n)
	_own = _ia(_n * WIN_SEC); _opp = _ia(_n * WIN_SEC); _own_m = _ia(_n * WIN_SEC)
	_opp_m = _ia(_n * WIN_SEC); _own_o = _ia(_n * WIN_SEC)
	_mor = _ia(_n * (WIN_SEC + 1))
	_fight = _ia(_n, -100)
	tide = _ia(_n); fire = _ia(_n)
	_since = _ia(_n, -100); _fsince = _ia(_n, -100)
	last_own = _ia(_n); last_opp = _ia(_n); last_own_m = _ia(_n); last_opp_m = _ia(_n)
	last_own_o = _ia(_n); last_mdrop = _ia(_n)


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
			_own_m[u * WIN_SEC + sl] = 0
			_opp_m[u * WIN_SEC + sl] = 0
			_own_o[u * WIN_SEC + sl] = 0
	var loss := _ia(_n)
	var kd := _ia(_n)
	for u in _n:
		var a: int = sim.u_alive[u]
		loss[u] = 0 if first else maxi(_prev_alive[u] - a, 0)
		_prev_alive[u] = a
		var k: int = sim.u_kills[u]
		kd[u] = 0 if first else maxi(k - _prev_kills[u], 0)
		_prev_kills[u] = k
		_mor[u * (WIN_SEC + 1) + sec % (WIN_SEC + 1)] = sim.u_morale[u] - sim.u_fright[u]
		if sim.u_fighting[u] > 0 and sim.u_state[u] == BattleSim.U_READY:
			_fight[u] = sec
	if first:
		_first = sec
	# Missile deaths: the new kills of the enemy shooters aimed at the unit (each shooter once).
	var mm := _ia(_n)
	var used := _ia(_n)
	for s in _n:
		var t: int = sim.u_ftarget[s]
		if t >= 0 and t < _n and kd[s] > 0 and sim.u_fighting[s] == 0 and sim.u_side[t] != sim.u_side[s]:
			mm[t] += kd[s]
			used[s] = 1
	for u in _n:
		var sb: int = sim.u_shelled_by[u]
		if sb >= 0 and sb < _n and used[sb] == 0 and kd[sb] > 0 and sim.tick - sim.u_shelled_t[u] <= BattleSim.TICKS_PER_SECOND \
				and sim.u_side[sb] != sim.u_side[u]:
			mm[u] += kd[sb]
	var mis := _ia(_n)     # missile deaths
	var mel := _ia(_n)     # melee deaths
	var oth := _ia(_n)     # other
	for u in _n:
		mis[u] = mini(mm[u], loss[u])
		var rest := loss[u] - mis[u]
		if sim.u_contact[u] != 0 or sim.u_fighting[u] > 0:
			mel[u] = rest
		else:
			oth[u] = rest
	for u in _n:
		var i := u * WIN_SEC + slot
		_own[i] = mel[u]
		_own_m[i] = mis[u]
		_own_o[i] = oth[u]
		var o_loss := 0
		if sim.u_contact[u] != 0 and sim.u_state[u] == BattleSim.U_READY:
			var su: int = sim.u_side[u]
			var x0: int = sim.u_minx[u] - BattleSim.CONTACT_MARGIN
			var x1: int = sim.u_maxx[u] + BattleSim.CONTACT_MARGIN
			var y0: int = sim.u_miny[u] - BattleSim.CONTACT_MARGIN
			var y1: int = sim.u_maxy[u] + BattleSim.CONTACT_MARGIN
			for o in _n:
				if mel[o] == 0 or sim.u_side[o] == su or sim.u_state[o] > BattleSim.U_DESTROYED:
					continue
				if sim.u_maxx[o] < x0 or sim.u_minx[o] > x1 or sim.u_maxy[o] < y0 or sim.u_miny[o] > y1:
					continue
				o_loss += mel[o]
		_opp[i] = o_loss
		var t: int = sim.u_ftarget[u]
		_opp_m[i] = mis[t] if (t >= 0 and t < _n and sim.u_fighting[u] == 0 and sim.u_side[t] != sim.u_side[u]) else 0
	for u in _n:
		_eval(sim, u, sec)
	_sec = sec


func _eval(sim: BattleSim, u: int, sec: int) -> void:
	var cur: int = tide[u]
	var alive_ok: bool = sim.u_state[u] == BattleSim.U_READY and sim.u_alive[u] > 0
	var in_melee := sec - _fight[u] <= HOLD_SEC and alive_ok
	var own := 0
	var opp := 0
	var own_m := 0
	var opp_m := 0
	var own_o := 0
	for k in WIN_SEC:
		own += _own[u * WIN_SEC + k]
		opp += _opp[u * WIN_SEC + k]
		own_m += _own_m[u * WIN_SEC + k]
		opp_m += _opp_m[u * WIN_SEC + k]
		own_o += _own_o[u * WIN_SEC + k]
	var old_sec := maxi(sec - WIN_SEC, _first)
	var m_old: int = _mor[u * (WIN_SEC + 1) + old_sec % (WIN_SEC + 1)]
	var m_now: int = _mor[u * (WIN_SEC + 1) + sec % (WIN_SEC + 1)]
	var mdrop := maxi(m_old - m_now, 0)
	last_own[u] = own
	last_opp[u] = opp
	last_own_m[u] = own_m
	last_opp_m[u] = opp_m
	last_own_o[u] = own_o
	last_mdrop[u] = mdrop
	var want := cur
	if not in_melee:
		want = 0
	else:
		# The melee exchange alone; the morale lost beyond what the missile deaths explain still counts against it.
		var mor_x := maxi(mdrop - own_m * MOR_PER_MAN, 0)
		var score10 := (opp - own) * 10 - maxi(mor_x - MOR_FREE, 0) * 10 / MOR_PER_MAN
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
	# The exchange of fire: under fire when the missile deaths are at least FIRE_MIN and the unit is not answering them
	# (they are at least twice what its fire cost its target); winning when it is the other way round.
	var fcur: int = fire[u]
	var fwant := fcur
	if not alive_ok:
		fwant = 0
	elif own_m >= FIRE_MIN and own_m >= 2 * opp_m:
		fwant = -1
	elif opp_m >= FIRE_MIN and opp_m >= 2 * own_m:
		fwant = 1
	elif (fcur == -1 and (own_m < FIRE_MIN or own_m < opp_m + 1)) or (fcur == 1 and (opp_m < FIRE_MIN or opp_m < own_m + 1)):
		fwant = 0
	if fwant != fcur and (sec - _fsince[u] >= HOLD_SEC or not alive_ok):
		fire[u] = fwant
		_fsince[u] = sec
		changes += 1


## Unit u's marks, in priority order (at most MAX_MARKS): "lose" or "lose!" (pulsing: about to break), "fire" (under fire),
## "form" (forming a line across the street), "poison", "burn", "win", "fire+" (winning the exchange of fire).
func marks_of(sim: BattleSim, u: int) -> Array:
	var out := []
	if u < 0 or u >= sim.n_units or sim.u_state[u] >= BattleSim.U_DESTROYED or sim.u_alive[u] <= 0:
		return out
	var ready: bool = u < tide.size() and sim.u_state[u] == BattleSim.U_READY
	if ready and tide[u] < 0:
		out.append("lose!" if sim.u_morale[u] - sim.u_fright[u] < SHAKEN else "lose")
	if u < fire.size() and fire[u] < 0:
		out.append("fire")
	if ready and sim.street_forming(u):
		out.append("form")   # (a comparison per unit; nothing else is read while no unit is latched)
	if sim.poi_on != 0 and sim.u_poisoned[u] > 0:
		out.append("poison")
	if sim.u_burn[u] > 0:
		out.append("burn")
	if ready and tide[u] > 0:
		out.append("win")
	if u < fire.size() and fire[u] > 0:
		out.append("fire+")
	if out.size() > MAX_MARKS:
		out.resize(MAX_MARKS)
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
			"form":
				out.append("Forming a line across the street: an enemy is closing. They go back to cover when the threat is gone.")
			"burn":
				out.append("Burning: the men are on fire and lose heart while it lasts.")
			"win":
				out.append("Winning the melee: %d men lost to their %d%s." % [
					last_own[u], last_opp[u], ", morale holding" if last_mdrop[u] <= MOR_FREE else ""])
			"lose", "lose!":
				var s := "Losing the melee: %d men lost to their %d" % [last_own[u], last_opp[u]]
				s += ", morale falling." if last_mdrop[u] > MOR_FREE else "."
				if str(m) == "lose!":
					s += " About to break."
				out.append(s)
			"fire":
				out.append("Under fire: %d men lost to missiles, %d of theirs." % [last_own_m[u], last_opp_m[u]])
			"fire+":
				out.append("Winning the fire: %d men lost to missiles, %d of theirs." % [last_own_m[u], last_opp_m[u]])
	return out


# ------------------------------------------------------------------ drawing ---
const COL_POISON := Color(0.55, 0.95, 0.22)
const COL_BURN := Color(1.0, 0.55, 0.15)
const COL_WIN := Color(0.35, 0.9, 0.42)
const COL_LOSE := Color(1.0, 0.32, 0.25)
const COL_FORM := Color(0.62, 0.8, 1.0)
const COL_FIRE := Color(1.0, 0.78, 0.3)
const COL_FLOOD := Color(0.45, 0.78, 1.0)   # (the sea: taking water)
const COL_STRUCK := Color(0.92, 0.92, 0.88)  # (the sea: struck her colours)
const COL_RIM := Color(0.05, 0.04, 0.02, 0.9)


static func col_of(kind: String) -> Color:
	match kind:
		"poison": return COL_POISON
		"burn": return COL_BURN
		"win", "fire+": return COL_WIN
		"fire": return COL_FIRE
		"form": return COL_FORM
		"flood": return COL_FLOOD
		"struck": return COL_STRUCK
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
		"flood":
			# the sea's taking water: a drop over two waves (the drop of "poison", in blue)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.8), c + Vector2(r * 0.32, -r * 0.2), c + Vector2(r * 0.4, r * 0.1),
				c + Vector2(r * 0.22, r * 0.34), c + Vector2(-r * 0.22, r * 0.34), c + Vector2(-r * 0.4, r * 0.1), c + Vector2(-r * 0.32, -r * 0.2)]), g)
			for wy in [0.55, 0.8]:
				ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.65, r * wy), c + Vector2(-r * 0.3, r * (wy - 0.12)), c + Vector2(0, r * wy),
					c + Vector2(r * 0.3, r * (wy - 0.12)), c + Vector2(r * 0.65, r * wy)]), g, maxf(1.0, r * 0.14))
		"struck":
			# a flag lowered: the pole, a pennant hanging from its foot
			ci.draw_line(c + Vector2(-r * 0.3, -r * 0.75), c + Vector2(-r * 0.3, r * 0.7), g, maxf(1.2, r * 0.18))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.3, r * 0.05), c + Vector2(r * 0.7, r * 0.3), c + Vector2(-r * 0.3, r * 0.6)]), g)
		"burn":
			ci.draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, -r * 0.85), c + Vector2(r * 0.22, -r * 0.4), c + Vector2(r * 0.55, -r * 0.05),
				c + Vector2(r * 0.5, r * 0.4), c + Vector2(r * 0.25, r * 0.7), c + Vector2(-r * 0.25, r * 0.7),
				c + Vector2(-r * 0.5, r * 0.4), c + Vector2(-r * 0.5, -r * 0.1), c + Vector2(-r * 0.2, -r * 0.2),
				c + Vector2(-r * 0.12, -r * 0.55)]), g)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.05), c + Vector2(r * 0.26, r * 0.35),
				c + Vector2(r * 0.14, r * 0.6), c + Vector2(-r * 0.14, r * 0.6), c + Vector2(-r * 0.26, r * 0.35)]),
				Color(1.0, 0.9, 0.4))
		"fire", "fire+":
			# a shot: an arrow flying right with its head and fletching, a chevron below (down: under fire) or above (up)
			var ay := -r * 0.18 if k == "fire" else r * 0.18
			var dn := 1.0 if k == "fire" else -1.0
			ci.draw_line(c + Vector2(-r * 0.62, ay), c + Vector2(r * 0.34, ay), g, maxf(1.0, r * 0.16))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.64, ay), c + Vector2(r * 0.28, ay - r * 0.2),
				c + Vector2(r * 0.28, ay + r * 0.2)]), g)
			ci.draw_line(c + Vector2(-r * 0.62, ay), c + Vector2(-r * 0.78, ay - r * 0.18), g, maxf(1.0, r * 0.12))
			ci.draw_line(c + Vector2(-r * 0.62, ay), c + Vector2(-r * 0.78, ay + r * 0.18), g, maxf(1.0, r * 0.12))
			var cy := ay + dn * r * 0.5
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.4, cy), c + Vector2(0, cy + dn * r * 0.34),
				c + Vector2(r * 0.4, cy)]), g, maxf(1.2, r * 0.2))
		"form":
			# three short bars, the stance glyph of the line (ui_icons "stance_line")
			for by in [-0.62, -0.08, 0.46]:
				ci.draw_rect(Rect2(c + Vector2(-r * 0.62, r * by), Vector2(r * 1.24, maxf(1.2, r * 0.2))), g)
		"win":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.62), c + Vector2(r * 0.62, r * 0.4),
				c + Vector2(-r * 0.62, r * 0.4)]), g)
		_:
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, r * 0.62), c + Vector2(-r * 0.62, -r * 0.4),
				c + Vector2(r * 0.62, -r * 0.4)]), g)
