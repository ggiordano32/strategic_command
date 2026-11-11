extends RefCounted
## The auto-resolve card's ticker (2026-11-11; view only): real events read from the running sim's own state, once a
## time slice, never written back: a gate broken, a wall breached, a tower fallen, a unit routing or wiped out, a
## side's guns or horse gone, a side below half and a quarter of its men. Each line is {tick, side, kind, text, prio};
## `side` is the sim side it happened to (for "Our" / "Their"), `text` has a {w} placeholder for it. The cause line of
## the result is composed from the same list.

const BattleSim := preload("res://sim/battle_sim.gd")
const UT := preload("res://sim/unit_types.gd")
const UnitTraits := preload("res://game/unit_traits.gd")

const P_WORKS := 4
const P_GUNS := 3
const P_UNIT := 2
const P_MEN := 1

var lines: Array = []
var _ustate := PackedInt32Array()
var _gate := PackedInt32Array()
var _ev_seen := 0
var _gone := {}            # "guns0" ...: already said
var _men := {}             # "half0" ...: already said
var _started := [1, 1]
var _nth := PackedInt32Array()
var _groups := {}          # side -> role group -> unit indices


func setup(sim: BattleSim) -> void:
	_ustate = PackedInt32Array()
	for u in sim.n_units:
		_ustate.append(sim.u_state[u])
	_gate = sim.g_state.duplicate()
	_ev_seen = sim.ev_n
	_started = [1, 1]
	_nth = PackedInt32Array()
	var seen := {}
	for u in sim.n_units:
		_started[sim.u_side[u]] += sim.u_count0[u]
		var key := "%d:%d" % [sim.u_side[u], sim.u_otype[u]]
		seen[key] = int(seen.get(key, 0)) + 1
		_nth.append(int(seen[key]))
	for s in 2:
		_groups[s] = {"guns": [], "horse": []}
	for u in sim.n_units:
		var role := UT.role(sim.u_otype[u])
		if role.begins_with("guns"):
			_groups[sim.u_side[u]]["guns"].append(u)
		elif role.begins_with("horse"):
			_groups[sim.u_side[u]]["horse"].append(u)


func _add(sim: BattleSim, side: int, kind: String, text: String, prio: int) -> void:
	lines.append({"tick": sim.tick, "side": side, "kind": kind, "text": text, "prio": prio})


## Look at the sim: what changed since the last scan (cheap: per unit, per gate, the destruction ring).
func scan(sim: BattleSim) -> void:
	for g in mini(_gate.size(), sim.g_state.size()):
		if sim.g_state[g] != _gate[g]:
			if sim.g_state[g] == BattleSim.GATE_BROKEN:
				_add(sim, -1, "gate", "The gate is broken", P_WORKS)
			_gate[g] = sim.g_state[g]
	var cap := BattleSim.EV_N
	if sim.ev_n - _ev_seen > cap:
		_ev_seen = sim.ev_n - cap
	while _ev_seen < sim.ev_n:
		var k := sim.ev_k[_ev_seen % cap]
		if k == BattleSim.EV_BREACH:
			_add(sim, -1, "breach", "A wall is breached", P_WORKS)
		elif k == BattleSim.EV_TOWER:
			_add(sim, -1, "tower", "A tower falls", P_WORKS)
		_ev_seen += 1
	for u in sim.n_units:
		var s: int = sim.u_state[u]
		if s == _ustate[u]:
			continue
		_ustate[u] = s
		var side: int = sim.u_side[u]
		var nm := _name(sim, u)
		if s == BattleSim.U_ROUTING:
			_add(sim, side, "rout", "{w} %s rout" % nm, P_UNIT)
		elif s == BattleSim.U_DESTROYED:
			_add(sim, side, "wiped", "{w} %s are wiped out" % nm, P_UNIT)
	for side in 2:
		var g: Array = _groups[side]["guns"]
		if not g.is_empty() and not _gone.has("guns%d" % side) and _all_down(sim, g):
			_gone["guns%d" % side] = 1
			_add(sim, side, "guns", "{w} guns fall silent", P_GUNS)
		var h: Array = _groups[side]["horse"]
		if not h.is_empty() and not _gone.has("horse%d" % side) and _all_down(sim, h):
			_gone["horse%d" % side] = 1
			_add(sim, side, "horse", "{w} horse is broken", P_UNIT)
		var alive := sim.alive_count(side)
		if alive * 4 < _started[side] and not _men.has("q%d" % side):
			_men["q%d" % side] = 1
			_add(sim, side, "quarter", "{w} line is nearly gone", P_MEN)
		elif alive * 2 < _started[side] and not _men.has("h%d" % side):
			_men["h%d" % side] = 1
			_add(sim, side, "half", "{w} line is below half strength", P_MEN)


func _all_down(sim: BattleSim, us: Array) -> bool:
	for u in us:
		if sim.u_alive[u] > 0 and sim.u_state[u] == BattleSim.U_READY:
			return false
	return true


func _name(sim: BattleSim, u: int) -> String:
	var nm := UT.text(sim.u_otype[u], "name")
	var same := 0
	for o in sim.n_units:
		if sim.u_side[o] == sim.u_side[u] and sim.u_otype[o] == sim.u_otype[u]:
			same += 1
	if same > 1:
		return "%s %s" % [UnitTraits.ordinal(_nth[u]), nm]
	return nm


## The line `text` as the viewer (sim side `ours`) reads it: "{w}" is "Our" / "Their" (the works have no side).
static func said(line: Dictionary, ours: int) -> String:
	var side := int(line["side"])
	var w := "Our" if side == ours else "Their"
	var t: String = str(line["text"]).replace("{w}", w)
	return t


## The cause for the result card's opening line, from the events: who broke, and the works if they fell first.
## `ours` the viewer's sim side, `winner` the sim side that won (-1 / 2 a draw), `timed_out` the clock ran out.
func cause(ours: int, winner: int, timed_out: bool) -> String:
	if winner < 0 or winner > 1:
		return "Drawn: the clock ran out with neither side broken." if timed_out else "Drawn: neither side could break the other."
	var loser := 1 - winner
	var head := "Won" if winner == ours else "Lost"
	var who := "their" if loser != ours else "our"
	var routs := 0
	var gate_before := false
	var first_rout := -1
	for l in lines:
		if str(l["kind"]) == "rout" and int(l["side"]) == loser:
			routs += 1
			if first_rout < 0:
				first_rout = int(l["tick"])
	for l in lines:
		if str(l["kind"]) in ["gate", "breach"] and (first_rout < 0 or int(l["tick"]) <= first_rout):
			gate_before = true
	var how := "%s line broke" % who
	if routs == 0:
		how = "%s army was cut down" % who
	var tail := ""
	if gate_before:
		tail = " after the gate fell" if _has(lines, "gate") else " after the wall was breached"
	return "%s: %s%s." % [head, how, tail]


static func _has(ls: Array, kind: String) -> bool:
	for l in ls:
		if str(l["kind"]) == kind:
			return true
	return false
