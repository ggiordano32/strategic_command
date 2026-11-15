extends RefCounted
## Melee sets (docs/design/art_pipeline.md "Melee sets (as built, 2026-11-15)"). View only: reads the sim's arrays after a tick and
## writes only its own; nothing here is in any hash. A man whose unit row has a melee set (pikemen with the pike slung and the short
## sword drawn, musketeers with the bayonet fixed, marines with the cutlass, ...) is drawn with it while he fights hand to hand and
## with his normal set otherwise; the oblique view only (the melee sets are in the oblique base pack, assets/sprites_ob, never in the
## top-down sheet). `--side=0` / `?side=0` turns it off (SpriteOb.side).
##
## The table below is the one place that says which set swaps for which, and why:
##  - KIND_PIKE (pike lines): the sim says his sidearm is out (BattleSim.sidearm_out: his man at close quarters and his block cannot
##    present the shaft); held PIKE_HOLD ticks after it last held, so a flank flickering at the edge of the rule does not flicker the figure.
##  - KIND_SHOT (shot, the mounted pistols): he is in hand to hand: in state 1 (fighting) with his man within his unit's reach, or
##    the man a fighting man of an enemy unit has in reach (the blow received); held SHOT_HOLD ticks (2 s) after the last of it. A unit that is
##    shooting (u_ftarget) keeps its normal set.
## A man who dies keeps the set he died in. The per-man state is packed arrays; a look allocates nothing.

const SpriteAtlas := preload("res://game/sprite_atlas.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")

const KIND_PIKE := 1
const KIND_SHOT := 2
const PIKE_HOLD := 5      # ticks (0.5 s)
const SHOT_HOLD := 20     # ticks (2 s)
const SLACK := 160        # past his unit's reach a man still counts as in reach (as duel_view.gd)

## The melee sets, in atlas order after SpriteAtlas.SETS (the top-down pack's 49 sets): ids SpriteAtlas.SETS.size() + 1 + index
## (tools/sprites/spec.json atlas.sets, appended 2026-11-15, never reordered). [base set key, melee set key, kind]
const MELEE: Array = [
	["w_pikemen", "w_pikemen_side", KIND_PIKE],
	["pikemen", "pikemen_side", KIND_PIKE],
	["musketeers", "musketeers_bay", KIND_SHOT],
	["marines", "marines_side", KIND_SHOT],
	["grenadiers", "grenadiers_side", KIND_SHOT],
	["colonial_militia", "colonial_militia_club", KIND_SHOT],
	["pistoleers", "pistoleers_side", KIND_SHOT],
]

var side := PackedInt32Array()      # per man: the melee set he is drawn with now, 0 none
var changed := PackedInt32Array()   # the men whose value changed at the last look
var swapped := 0                    # statistics: men on a melee set at the last look (the living ones)

var _n := 0
var _tick := -1
var _umel := PackedInt32Array()     # per unit: the melee set of its row (0 none)
var _ukind := PackedInt32Array()
var _unit_n := -1
var _last := PackedInt32Array()     # per man: the tick of his last melee evidence
var _on := PackedInt32Array()       # the living men on a melee set
var _mk := PackedInt32Array()       # men with evidence at this look


## Every set key in id order: the top-down pack's, then the melee sets.
static func all_sets() -> Array:
	var out: Array = SpriteAtlas.SETS.duplicate()
	for m in MELEE:
		out.append(m[1])
	return out


## The set id of a melee set key (0 when unknown).
static func set_id(key: String) -> int:
	return all_sets().find(key) + 1


## The melee set key of a base set key ("" none).
static func melee_key(base_key: String) -> String:
	for m in MELEE:
		if m[0] == base_key:
			return m[1]
	return ""


## The melee set ids by base set id (0 none): for the layer's per-unit lookups.
static func table() -> PackedInt32Array:
	var t := PackedInt32Array()
	t.resize(SpriteAtlas.SETS.size() + 1 + MELEE.size())
	for m in MELEE:
		var b: int = SpriteAtlas.SETS.find(m[0]) + 1
		if b > 0:
			t[b] = set_id(m[1])
	return t


## The kind of a melee set id.
static func kind_of(mset: int) -> int:
	var k: int = mset - SpriteAtlas.SETS.size() - 1
	return MELEE[k][2] if k >= 0 and k < MELEE.size() else 0


func _reset(sim) -> void:
	changed.clear()
	for i in side.size():
		if side[i] != 0:
			changed.append(i)
	_n = sim.n
	side.resize(_n)
	side.fill(0)
	_last.resize(_n)
	_last.fill(-1000)
	_on.clear()
	_unit_n = -1


## The look after a tick; `avail(set id)` is false for a melee set the sheets do not have (its men are never swapped).
func look(sim, tab: PackedInt32Array, avail: Callable) -> void:
	var t: int = sim.tick
	var nu: int = sim.n_units
	if sim.n != _n or t < _tick:
		_reset(sim)
	else:
		changed.clear()
	if _unit_n != nu:
		_unit_n = nu
		_umel.resize(nu)
		_ukind.resize(nu)
		for u in nu:
			var b: int = UT.stat(sim.u_otype[u], "sprite_set")
			var m: int = tab[b] if b > 0 and b < tab.size() else 0
			if m > 0 and not avail.call(m):
				m = 0
			_umel[u] = m
			_ukind[u] = kind_of(m)
	_tick = t
	var ss: PackedInt32Array = sim.slot_soldier
	var st: PackedInt32Array = sim.state
	var tg: PackedInt32Array = sim.target
	var px: PackedInt32Array = sim.pos_x
	var py: PackedInt32Array = sim.pos_y
	var uo: PackedInt32Array = sim.unit_of
	var big: bool = sim.big_on != 0
	_mk.clear()
	for u in nu:
		if _umel[u] == 0 or sim.u_fighting[u] <= 0 or sim.u_alive[u] <= 0:
			continue
		var kind: int = _ukind[u]
		var base: int = sim.u_slot_base[u]
		if kind == KIND_PIKE:
			for s in sim.u_alive[u]:
				var i: int = ss[base + s]
				if st[i] == 1 and sim.sidearm_out(i):
					_mk.append(i)
		elif sim.u_ftarget[u] < 0:
			var reach: int = sim.u_reach[u] + SLACK
			for s in sim.u_alive[u]:
				var i: int = ss[base + s]
				var j: int = tg[i]
				if st[i] != 1 or j < 0:
					continue
				var d: int = FM.approx_len(px[j] - px[i], py[j] - py[i])
				if big:
					d = maxi(d - sim.t_body_r[sim.u_type[sim.unit_of[j]]], 0)
				if d <= reach:
					_mk.append(i)
					if _ukind[uo[j]] == KIND_SHOT:
						_mk.append(j)   # (the blow he receives)
	for i in _mk:
		_last[i] = t
		if side[i] == 0 and st[i] < 4:
			side[i] = _umel[uo[i]]
			changed.append(i)
			_on.append(i)
	# Holds: a man off the set when his hold ran out, his unit shoots, or he is dead (a dead man keeps his set).
	var keep := 0
	var live := 0
	for k in _on.size():
		var i: int = _on[k]
		var u: int = uo[i]
		if st[i] >= 4:
			continue
		var hold: int = PIKE_HOLD if _ukind[u] == KIND_PIKE else SHOT_HOLD
		if t - _last[i] > hold or (_ukind[u] == KIND_SHOT and sim.u_ftarget[u] >= 0):
			side[i] = 0
			changed.append(i)
			continue
		_on[keep] = i
		keep += 1
		live += 1
	_on.resize(keep)
	swapped = live
