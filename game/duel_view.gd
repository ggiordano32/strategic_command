extends RefCounted
## Men fight on the sim's beat (docs/design/art_pipeline.md "Fighting on the sim's beat (2026-11-14)"). View only: reads the sim's
## arrays after a tick and writes only its own; nothing here is in any hash. The 3D view with the animation set on and `--duel`
## not 0 (SoldierLayer.upload).
##
## Per fighting man (state 1) the view works out, from `cooldown`, `target` and the distance to his man:
##  - when his next blow falls (the look's tick + his cooldown, while he stays in reach), and when his last one did (a cooldown that
##    went up since the last look is a blow: the tick it was due), so the shader plays one swing timed to it, alternating attack and
##    attack2 per blow (by his index and his blow count), and the guard between;
##  - whom he struck (the man he targeted at the last look): a man seen dead the look his striker's blow was found is "killed in melee
##    by a found man": turned to face him (the facing override below, kept while his body lies) and drawn falling on his back;
##  - his drawn facing: toward his man (the sim's facing), or, with no man in reach, toward an enemy in reach who targets him; turned
##    at most TURN a tick, not snapped. While his unit is formed (below) he keeps the unit's facing and turns at most FORM_TURN (25
##    degrees) toward his man: a formed line fights shoulder to shoulder and keeps its front; one on one belongs to a broken line.
##  - formed: the unit is ready (not routing), not skirmishing, its disorder under FORMED_DIS, and the man within FORMED_SLOT of his
##    place in its formation (u_ax + off_x of his slot, as SoldierLayer._update_yaw reads it). A disordered, skirmishing or routing unit,
##    a man far off his place (pursuing, broken out) turns freely.
## The state word carries the swing (soldiers3d.gdshaderinc decodes it), the facing array the turns. Per-man state lives in packed
## arrays; a look allocates only the two copies it returns (and only while some man fights).

const FM := preload("res://sim/fixed_math.gd")

const TURN := 40       # drawn facing turn a tick (1024 a turn: 14 degrees)
const WIN := 12        # ticks between looks past which the state starts again (a restore, a pause)
const SLACK := 160     # past his reach a man still counts as in reach (the sim's INREACH_EXTRA is a metre; he strikes inside `reach`)
const MIN_BLOW := 5    # a cooldown this high after a drop is a blow (the sim's is 9 or more; out of reach it is 1 to 4)
const BODY_CAP := 1200 # bodies kept turned (the oldest forgotten)
const FORM_TURN := 71  # a formed man's drawn facing stays within this (25 degrees) of his unit's
const FORMED_DIS := 25 # a unit with more disorder (0..100) is not formed
const FORMED_SLOT := 3072  # a man this far (3 m) from his place is not in the line
var formed_men := 0    # statistics: fighting men drawn formed / free at the last look
var free_men := 0

var sts: PackedInt32Array      # the state words of the last look (the caller's own array when no man fights)
var fs: PackedInt32Array       # the facings of the last look (the sim's own array when nothing is turned)
var owns := false              # fs is the look's own copy (writable)
var found := 0                 # men seen dead whose striker was found (statistics for the tests)

var _n := 0
var _tick := -1
var _cd := PackedInt32Array()      # cooldown at the last look
var _tn := PackedInt32Array()      # the blow due: the look's tick + cooldown
var _tl := PackedInt32Array()      # the last blow's tick (-1000 none)
var _nb := PackedInt32Array()      # blows seen
var _tg := PackedInt32Array()      # his man at the last look
var _seen := PackedInt32Array()    # tick of the last look that found him fighting
var _inr := PackedInt32Array()     # in reach of his man at the last look
var _dfv := PackedInt32Array()     # drawn facing
var _ak := PackedInt32Array()      # an enemy in reach who targets him
var _akt := PackedInt32Array()     # ... the tick that was written
var _hit := PackedInt32Array()     # the last man seen to strike him
var _hitt := PackedInt32Array()    # ... the tick it was seen
var _cand := PackedInt32Array()    # men struck at this look
var _fl := PackedInt32Array()      # the men fighting at this look
var _flu := PackedInt32Array()     # ... their units
var _uform := PackedInt32Array()   # per unit: formed (see above)
var _fls := PackedInt32Array()     # ... their slots
var _kd := PackedInt32Array()      # per man: 1 killed in melee by a found man
var _kfi := PackedInt32Array()     # the bodies turned to their killers: man
var _kfv := PackedInt32Array()     # ... and facing


func _reset(n: int) -> void:
	_n = n
	for a in [_cd, _tn, _tl, _nb, _tg, _seen, _inr, _dfv, _ak, _akt, _hit, _hitt, _kd]:
		a.resize(n)
	_cd.fill(0)
	_tn.fill(0)
	_tl.fill(-1000)
	_nb.fill(0)
	_tg.fill(-1)
	_seen.fill(-1000)
	_inr.fill(0)
	_dfv.fill(0)
	_ak.fill(-1)
	_akt.fill(-1000)
	_hit.fill(-1)
	_hitt.fill(-1000)
	_kd.fill(0)
	_kfi.clear()
	_kfv.clear()
	_cand.clear()
	_fl.clear()
	_flu.clear()
	_fls.clear()


## 1 if man i was killed in melee by a man the view found (his state word carries it for the shader).
func killed(i: int) -> int:
	return _kd[i] if i < _kd.size() else 0


## The look after a tick: sim = the battle sim; words = the state words (the layer's, one per man and engine; copied before a write).
func look(sim, words: PackedInt32Array) -> void:
	var t: int = sim.tick
	var n: int = sim.n
	var ptick := _tick
	if n != _n or t < _tick or t - _tick > WIN:
		_reset(n)
		ptick = -1000
	var fresh := t != ptick   # (a second look at the same tick finds no new blow)
	var gap := clampi(t - ptick, 1, 6) if ptick > -1000 else 1
	_tick = t
	sts = words
	fs = sim.facing
	owns = false
	_cand.clear()
	_fl.clear()
	_flu.clear()
	_fls.clear()
	var ss: PackedInt32Array = sim.slot_soldier
	var st: PackedInt32Array = sim.state
	var tg: PackedInt32Array = sim.target
	var cds: PackedInt32Array = sim.cooldown
	var px: PackedInt32Array = sim.pos_x
	var py: PackedInt32Array = sim.pos_y
	var big: bool = sim.big_on != 0
	var nu: int = sim.n_units
	for u in nu:
		var alive: int = sim.u_alive[u]
		if alive <= 0 or sim.u_fighting[u] <= 0:
			continue
		var base: int = sim.u_slot_base[u]
		var reach: int = sim.u_reach[u] + SLACK
		for s in alive:
			var i: int = ss[base + s]
			if st[i] != 1:
				continue
			var j: int = tg[i]
			var c: int = cds[i]
			var sp := _seen[i] == ptick
			if sp:
				if fresh and c >= MIN_BLOW and c > _cd[i] - gap:
					var tb: int = _tn[i]
					if _inr[i] == 0 or tb <= ptick or tb > t:
						tb = t
					_tl[i] = tb
					_nb[i] += 1
					var v: int = _tg[i]
					if v >= 0:
						_hit[v] = i
						_hitt[v] = t
						_cand.append(v)
			else:
				_tl[i] = -1000
			var near := 0
			if j >= 0:
				var d: int = FM.approx_len(px[j] - px[i], py[j] - py[i])
				if big:
					d = maxi(d - sim.t_body_r[sim.u_type[sim.unit_of[j]]], 0)
				if d <= reach:
					near = 1
					_ak[j] = i
					_akt[j] = t
			_cd[i] = c
			_tn[i] = t + c
			_tg[i] = j
			_inr[i] = near
			_fl.append(i)
			_flu.append(u)
			_fls.append(base + s)
	# Men seen dead whose striker was found: turned to him, falling on their backs.
	for v in _cand:
		if st[v] == 4 and _kd[v] == 0 and _hitt[v] == t:
			var k: int = _hit[v]
			_kd[v] = 1
			found += 1
			var a := _angle(px[k] - px[v], py[k] - py[v])
			if absi(((a - sim.facing[v] + 512) & 1023) - 512) > TURN:
				_kfi.append(v)
				_kfv.append(a)
	if _kfi.size() > BODY_CAP:
		_kfi = _kfi.slice(_kfi.size() - BODY_CAP)
		_kfv = _kfv.slice(_kfv.size() - BODY_CAP)
	if _fl.is_empty():
		return
	fs = sim.facing.duplicate()
	owns = true
	sts = words.duplicate()
	var fcs: PackedInt32Array = sim.facing
	var uform := _uform
	if uform.size() != nu:
		uform.resize(nu)
	for u in nu:
		uform[u] = 1 if (sim.u_state[u] == 0 and sim.u_skirm[u] == 0 and sim.u_disorder[u] < FORMED_DIS) else 0
	formed_men = 0
	free_men = 0
	for k in _fl.size():
		var i: int = _fl[k]
		var u: int = _flu[k]
		var want: int = fcs[i]
		var near: int = _inr[i]
		if near == 0 and _akt[i] == t:
			var a: int = _ak[i]
			if st[a] == 1:
				want = _angle(px[a] - px[i], py[a] - py[i])
		if uform[u] != 0:
			var sl: int = _fls[k]
			var qx: int = sim.u_ax[u] + sim.off_x[sl] - px[i]
			var qy: int = sim.u_ay[u] + sim.off_y[sl] - py[i]
			if qx * qx + qy * qy <= FORMED_SLOT * FORMED_SLOT:
				var uf: int = sim.u_face[u]
				want = (uf + clampi(((want - uf + 512) & 1023) - 512, -FORM_TURN, FORM_TURN)) & 1023
				formed_men += 1
			else:
				free_men += 1
		else:
			free_men += 1
		var cur: int = _dfv[i] if _seen[i] == ptick else want
		var stp := clampi(((want - cur + 512) & 1023) - 512, -TURN * gap, TURN * gap)
		cur = (cur + stp) & 1023
		_dfv[i] = cur
		_seen[i] = t
		fs[i] = cur
		var h := ((i * 40503) >> 7) & 1
		var code := near + 2 * ((h + _nb[i]) & 1) + 4 * ((_tn[i] - 1) & 63)
		code += 256 * (((_tl[i] - 1) & 63) if _tl[i] > -1000 else ((_tn[i] - 33) & 63))
		sts[i] = 1 + 16 * (1 + code)


## The facings with the bodies turned to their killers applied (written into `facing` when `own`, else into a copy).
func apply_bodies(facing: PackedInt32Array, own: bool) -> PackedInt32Array:
	if _kfi.is_empty():
		return facing
	var f := facing if own else facing.duplicate()
	for k in _kfi.size():
		f[_kfi[k]] = _kfv[k]
	return f


static func _angle(dx: int, dy: int) -> int:
	return int(roundf(atan2(float(dy), float(dx)) * (1024.0 / TAU))) & 1023
