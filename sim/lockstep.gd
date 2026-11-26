extends RefCounted
## Deterministic lockstep layer for live co-op battles (milestone 5). Pure
## logic, no networking: game/net/coop_session.gd feeds it the relay's
## message stream and drives it; tests feed it directly.
##
## Time is counted in lockstep frames at 10 Hz of wall time. Every input
## (a sim order or a control order) carries the frame it executes on ("f"),
## chosen by its issuer a few frames ahead. Each player's inputs arrive in
## numbered messages {p, n, k, o: [...]}: "k" (the mark) promises that the
## player will send no more inputs for frames <= k. A frame may only be
## processed when every participating player's mark has reached it, so every
## peer applies exactly the same inputs on exactly the same frame, sorted by
## (f, player, message number, index). Own messages are applied when sent
## (no round trip), others' when they arrive; duplicates are dropped by
## message number, so replaying a stream is harmless.
##
## A frame applies its inputs, then (unless paused) adds the speed to an
## accumulator in quarter ticks and steps the sim once per 4 (0.5x: every
## other frame; 4x: four steps), so pause and speed are lockstep state too.
##
## Lockstep state that every peer must agree on is hashed together with the
## sim (state_hash()): frame, pause / speed and their pending votes, who
## takes part, and the command table (which player commands each unit, and
## for whom a unit is held while its player is away). Inputs not yet due,
## marks and message counters are receipt state: they are in snapshots but
## not in the hash (peers legitimately differ in what they have received).
##
## Command rules (checked when an input is applied, so every peer rejects
## the same inputs): a sim order for a unit counts only from the player who
## commands that unit at that frame; an army withdrawal withdraws only the
## issuer's units; a player not taking part cannot order anything.
## Control inputs: pause / speed requests and answers (a vote: a request
## applies once a strict majority of the players taking part agree, the
## requester counting as yes; a tie or a majority against clears it and
## keeps the current state; alone, a request applies at once),
## gifting a unit to another player, admitting a (re)joining player, and the
## server's drop event (a disconnected or leaving player: their units go to
## the player named in the event, held for them until they are admitted
## again).
##
## Sides (custom battles, head-to-head, campaign battles with humans on
## both sides): every player belongs to the side of the units they command
## by default (u_home); a guest (no units of their own) to the side given
## for them in setup (guest_sides), else to the players' side when all are
## on one (co-op). p_side keeps it per player (hashed). Gifts go only to a
## player of the same side. Units of a player who is away (absent at the start,
## dropped, left) go to a player of their own side taking part (the one the
## server named if that one is), else the battle AI takes that side over
## (sim.ai_sides, hashed here; ai_take marks sides the AI holds) and hands it
## back when a player of that side is admitted again.
##
## Deployment phase (scenario "deploy_time"): placements are ordinary sim
## orders (BattleSim.ORDER_PLACE, for the player's own units; ORDER_WORKS,
## field works of the player's own side); "ready" is
## the sim's ORDER_READY with the issuer as `who`. Who must be ready
## (sim.dep_need) is kept here: the players taking part (set at the start,
## a dropped player's bit cleared, an admitted player's set), so the battle
## never waits for someone who has gone.
##
## End of the battle (after the decision): "pursue" (Continue) and "end"
## (End battle) are the sim's ORDER_PURSUE / ORDER_END with the issuer's
## side; one from any player taking part is enough (the sim's pursue flag
## and `ended` are hashed).

const BattleSim := preload("res://sim/battle_sim.gd")
const SeaSim := preload("res://sim/sea_sim.gd")

const FRAME_HZ := 10
const Q_TICK := 4                 # quarter ticks per sim tick
## Speed in quarter steps: any q in SPEED_Q_MIN..SPEED_Q_MAX (0.25x..4x).
## SPEED_QS are the slider's labelled ticks and the +/- key steps.
const SPEED_Q_MIN := 1
const SPEED_Q_MAX := 16
const SPEED_QS := [2, 4, 8, 16]   # 0.5x, 1x, 2x, 4x (the four speeds offered, 2026-10-10; Hud.SPEED_QS matches)
const SERVER := 250               # player id of server events

# Control input types (sim order types are 1..10).
const C_PAUSE := 101    # want: 1 pause, 0 resume
const C_SPEED := 102    # q: SPEED_Q_MIN..SPEED_Q_MAX
const C_ANSWER := 103   # what: 0 pause / 1 speed, yes: 1 / 0
const C_GIFT := 104     # unit, to
const C_ADMIT := 105    # who, keep (1: units held for them stay where they are)
const S_DROP := 120     # who, to (server event)

const _MAGIC := 0x314B534C  # "LSK1"

var sim  # BattleSim

# ---- hashed state ----
var frame := 0
var acc := 0
var speed_q := 4
var paused := 0
var vote_pause_by := -1
var vote_pause_want := 0
var vote_speed_by := -1
var vote_speed_q := 0
var vote_pause_yes := 0             # bit per player (id <= 30) agreeing with the pending pause vote
var vote_pause_no := 0
var vote_speed_yes := 0
var vote_speed_no := 0
var players := PackedInt32Array()   # every human player of the battle, ascending
var active := PackedInt32Array()    # per players[i]: 1 while taking part
var p_side := PackedInt32Array()    # per players[i]: the side they fight on (-1: none)
var u_cmd := PackedInt32Array()     # unit -> commanding player (-1: not a human's)
var u_away := PackedInt32Array()    # unit -> player it is held for (-1: none)
var u_home := PackedInt32Array()    # unit -> player who commands it by default
var ai_take := PackedInt32Array([0, 0])  # side -> 1 while the AI holds it for its absent players

# ---- receipt state (snapshotted, not hashed) ----
var queue: Array = []        # inputs not yet applied: {f, p, n, i, type, ...}
var marks := {}              # player -> mark (inputs complete through this frame)
var last_n := {}             # player -> last message number applied
var drop_at := {}            # player -> frame from which they are not awaited
var last_s := 0              # last relay sequence number processed

# ---- diagnostics (not state) ----
var rejected := 0            # inputs refused by the command rules or malformed (receive)
var late := 0                # inputs for frames already promised (dropped)
var applied := 0


## home[u]: the player who commands unit u by default (-1: enemy / AI).
## One entry past the scenario's units, when present, is the player for the
## units the sim adds itself (the towers of a walled city, on the defending
## side): the city's owner, who may gift them like any unit.
## present: players taking part from the first frame; units of the others
## start with `host`, held for them until they are admitted.
## guests: further players who may join (admitted like anyone) though no
## unit is theirs by default (a campaign ally whose army is not in the
## battle): they command what they are given (side_of).
## guest_sides: player -> side for guests (campaign battles with humans on
## both sides: a team-mate of a side's lead faction); without an entry a
## guest fights on the players' side when they are all on one (co-op).
func setup(scenario: Dictionary, p_seed: int, home: Array, present: Array, host: int, guests: Array = [],
		guest_sides: Dictionary = {}) -> void:
	# A sea battle (scenario "sea", N3a) runs on its own sim with the same
	# interface (sim/sea_sim.gd); every land battle on BattleSim as before.
	if int(scenario.get("sea", 0)) != 0:
		sim = SeaSim.new()
	else:
		sim = BattleSim.new()
	sim.setup(scenario, p_seed)
	frame = 0
	acc = 0
	speed_q = 4
	paused = 0
	_clear_votes()
	var ps: Array[int] = []
	for h in home:
		if int(h) >= 0 and not ps.has(int(h)):
			ps.append(int(h))
	for p in present:
		if not ps.has(int(p)):
			ps.append(int(p))
	for p in guests:
		if int(p) >= 0 and not ps.has(int(p)):
			ps.append(int(p))
	if host >= 0 and not ps.has(host):
		ps.append(host)
	ps.sort()
	players = PackedInt32Array(ps)
	active = PackedInt32Array()
	active.resize(players.size())
	for i in players.size():
		active[i] = 1 if present.has(players[i]) else 0
	var n_units: int = sim.n_units
	u_cmd = PackedInt32Array()
	u_away = PackedInt32Array()
	u_home = PackedInt32Array()
	u_cmd.resize(n_units)
	u_away.resize(n_units)
	u_home.resize(n_units)
	ai_take = PackedInt32Array([0, 0])
	var n_scn: int = (scenario["units"] as Array).size()
	for u in n_units:
		if u < mini(home.size(), n_scn):
			u_home[u] = int(home[u])
		elif u >= n_scn and sim.shp_on != 0 and sim.u_ship[u] >= 0:
			# (2026-11-05) A ship's hull or landing party: the controller the scenario gave her ("ctl"), else the player
			# of her side's first scenario unit.
			var sc_ctl: int = sim.sh_ctl[sim.u_ship[u]]
			u_home[u] = sc_ctl if sc_ctl >= -1 else -1
			if sc_ctl < -1:
				for k in mini(home.size(), n_scn):
					if sim.u_side[k] == sim.u_side[u]:
						u_home[u] = int(home[k])
						break
		elif u >= n_scn and home.size() > n_scn and sim.is_tower(u):
			u_home[u] = int(home[n_scn])
		elif u >= n_scn and sim.u_hand[u] >= 0:
			u_home[u] = u_home[sim.u_hand[u]]  # a war dog pack: its handlers' player
		elif u >= n_scn and sim.ch_on != 0 and sim.u_char[u] != 0:
			# A hero or agent: the player of his side's first scenario unit.
			u_home[u] = -1
			for k in mini(home.size(), n_scn):
				if sim.u_side[k] == sim.u_side[u]:
					u_home[u] = int(home[k])
					break
		else:
			u_home[u] = -1
	# Each player's side: that of their own units, else the guest's given
	# side, else the players' side when every player's units are on one.
	var any := -1
	for u in n_units:
		if u_home[u] >= 0:
			if any < 0:
				any = sim.u_side[u]
			elif any != sim.u_side[u]:
				any = -2
	p_side = PackedInt32Array()
	p_side.resize(players.size())
	for i in players.size():
		var ps_i := -1
		for u in n_units:
			if u_home[u] == players[i]:
				ps_i = sim.u_side[u]
				break
		if ps_i < 0 and guest_sides.has(players[i]):
			ps_i = clampi(int(guest_sides[players[i]]), -1, 1)
		if ps_i < 0 and any >= 0:
			ps_i = any
		p_side[i] = ps_i
	for u in n_units:
		var h := u_home[u]
		u_away[u] = -1
		if h < 0:
			u_cmd[u] = -1
		elif is_active(h):
			u_cmd[u] = h
		else:
			# Held for them by a player of their side taking part (the host
			# if it is one), else by the AI of that side.
			u_cmd[u] = _keeper(sim.u_side[u], host)
			u_away[u] = h
			if u_cmd[u] < 0:
				_ai_take(sim.u_side[u])
	if sim.dep_on != 0:
		sim.dep_need = _active_mask()
	queue = []
	marks = {}
	last_n = {}
	drop_at = {}
	last_s = 0
	for p in players:
		marks[p] = -1
		last_n[p] = 0


func is_active(p: int) -> bool:
	var i := players.find(p)
	return i >= 0 and active[i] != 0


func active_count() -> int:
	var c := 0
	for a in active:
		c += a
	return c


func active_players() -> Array[int]:
	var out: Array[int] = []
	for i in players.size():
		if active[i] != 0:
			out.append(players[i])
	return out


func commander(u: int) -> int:
	return u_cmd[u] if u >= 0 and u < u_cmd.size() else -1


## The side player p fights on (p_side: that of the units they command by
## default; a guest's given side, or the players' side in co-op); -1 for
## none or a stranger.
func side_of(p: int) -> int:
	var i := players.find(p)
	return p_side[i] if i >= 0 and i < p_side.size() else -1


## Players of `side` taking part, ascending.
func side_players(side: int) -> Array[int]:
	var out: Array[int] = []
	for i in players.size():
		if active[i] != 0 and p_side[i] == side:
			out.append(players[i])
	return out


## A player of `side` taking part to hold units for an absent one: `pref`
## if it is one, else the lowest (the first by faction index); -1 if none.
func _keeper(side: int, pref: int) -> int:
	if pref >= 0 and is_active(pref) and side_of(pref) == side:
		return pref
	for i in players.size():
		if active[i] != 0 and side_of(players[i]) == side:
			return players[i]
	return -1


## The battle AI takes over `side` (no player of it is taking part).
func _ai_take(side: int) -> void:
	if side < 0 or side > 1 or sim.ai_sides[side] != 0:
		return
	sim.ai_sides[side] = 1
	ai_take[side] = 1
	if sim is SeaSim:
		return
	if sim.city_on == 0 and sim.phase == BattleSim.PHASE_BATTLE and sim.ai_phase[side] == BattleSim.BattleAI.P_DEPLOY:
		# Mid-battle: advance from where the army stands (not a deployment).
		sim.ai_phase[side] = BattleSim.BattleAI.P_ADVANCE
		sim.ai_t[side] = sim.tick


func _active_mask() -> int:
	var m := 0
	for i in players.size():
		if active[i] != 0 and players[i] >= 0 and players[i] <= 30:
			m |= 1 << players[i]
	return m


# ------------------------------------------------------------- receiving ---

## A player's message {p, n, k, o: [inputs with "f" and "type"]}. Returns
## "ok", "dup" (already applied: ignored) or "gap" (a message is missing:
## the caller must resync).
##
## Malformed inputs are refused whole (2026-11-26): every value of a message
## and of its inputs must be a number (num_ok) before anything changes. A
## message whose "p" or "n" is not one is "bad" and changes nothing (its
## place in a stream cannot be known). An input with any other value (or
## that is not a Dictionary) is dropped whole and counted in `rejected`; it
## keeps its index, so the others of its message keep the (n, i) and the
## order seq they were sent with. A "k" that is not a number drops every
## input of the message and keeps the old mark. Either way the message
## counts as received (last_n moves on), so the sender's next message is
## not a gap and every peer stays in step.
func receive(msg: Dictionary) -> String:
	if not num_ok(msg.get("p", -1)) or not num_ok(msg.get("n", 0)):
		return "bad"
	var p := int(msg.get("p", -1))
	var n := int(msg.get("n", 0))
	if p < 0 or p >= SERVER:
		return "bad"
	var ln := int(last_n.get(p, 0))
	if n <= ln:
		return "dup"
	if n != ln + 1:
		return "gap"
	last_n[p] = n
	var prev_mark := int(marks.get(p, -1))
	var k_ok := num_ok(msg.get("k", prev_mark))
	var k := int(msg.get("k", prev_mark)) if k_ok else prev_mark
	var orders = msg.get("o", [])
	if orders is Array:
		var i := 0
		for o in orders:
			if not k_ok or not (o is Dictionary) or not input_ok(o):
				rejected += 1
				i += 1
				continue
			var d := {}
			for key in o:
				d[str(key)] = int(o[key])
			d["p"] = p
			d["n"] = n
			d["i"] = i
			i += 1
			var f := int(d.get("f", -1))
			# An input for a frame its issuer had already promised is a
			# protocol violation; every peer drops it alike.
			if f <= prev_mark or f > k:
				late += 1
				continue
			queue.append(d)
	if k > prev_mark:
		marks[p] = k
	return "ok"


## A value an input may carry: an int in the int32 range, or a float that is
## finite, whole and in that range (JSON numbers arrive as floats: a raw 5
## and a parsed 5.0 give the same verdict and the same int). A String, a
## bool, an Array, a Dictionary, null, a fractional or a huge number is not.
static func num_ok(v) -> bool:
	if v is int:
		return v >= -2147483648 and v <= 2147483647
	if v is float:
		return is_finite(v) and v == floorf(v) and v >= -2147483648.0 and v <= 2147483647.0
	return false


## Every value of input o is a number (num_ok).
static func input_ok(o: Dictionary) -> bool:
	for key in o:
		if not num_ok(o[key]):
			return false
	return true


## A relay event {s, t: "drop", who, after, to}: `who` is not awaited after
## frame `after`; from frame after + 1 their units go to `to`.
func receive_event(ev: Dictionary) -> String:
	var s := int(ev.get("s", 0))
	if s > 0 and s <= last_s:
		return "dup"
	if str(ev.get("t", "")) == "drop":
		var who := int(ev.get("who", -1))
		var after := int(ev.get("after", -1))
		if players.find(who) < 0:
			return "bad"
		# Never in a frame already processed (the relay computes `after`
		# from the last mark it passed on, which nobody can be past).
		var f := maxi(after + 1, frame)
		drop_at[who] = f
		queue.append({"f": f, "p": SERVER, "n": s, "i": 0, "type": S_DROP, "who": who,
			"to": int(ev.get("to", -1))})
	return "ok"


## Remember the relay sequence number of the last stream item processed.
func saw(s: int) -> void:
	last_s = maxi(last_s, s)


## Players whose inputs for the current frame are still missing.
func waiting_for() -> Array[int]:
	var out: Array[int] = []
	for i in players.size():
		var p := players[i]
		if active[i] == 0:
			continue
		if int(marks.get(p, -1)) >= frame:
			continue
		if drop_at.has(p) and int(drop_at[p]) <= frame:
			continue
		out.append(p)
	return out


func can_advance() -> bool:
	return waiting_for().is_empty()


## Highest mark of any player but `me` (-1 if none).
func max_mark(me: int = -1) -> int:
	var m := -1
	for p in marks:
		if int(p) != me:
			m = maxi(m, int(marks[p]))
	return m


# ------------------------------------------------------------ processing ---

static func _input_less(a: Dictionary, b: Dictionary) -> bool:
	if int(a["f"]) != int(b["f"]):
		return int(a["f"]) < int(b["f"])
	if int(a["p"]) != int(b["p"]):
		return int(a["p"]) < int(b["p"])
	if int(a["n"]) != int(b["n"]):
		return int(a["n"]) < int(b["n"])
	return int(a["i"]) < int(b["i"])


## Process one frame (call only when can_advance()). Returns the number of
## sim ticks stepped (0 while paused or at 0.5x on alternate frames).
func advance() -> int:
	if not queue.is_empty():
		var due: Array = []
		var rest: Array = []
		for o in queue:
			if int(o["f"]) <= frame:
				due.append(o)
			else:
				rest.append(o)
		if not due.is_empty():
			queue = rest
			due.sort_custom(_input_less)
			for o in due:
				_apply(o)
	var steps := 0
	if paused == 0:
		acc += speed_q
		while acc >= Q_TICK:
			sim.step()
			acc -= Q_TICK
			steps += 1
	frame += 1
	return steps


func _apply(o: Dictionary) -> void:
	var p := int(o["p"])
	var typ := int(o.get("type", 0))
	if p == SERVER:
		if typ == S_DROP:
			_drop(int(o.get("who", -1)), int(o.get("to", -1)))
		return
	if typ == C_ADMIT:
		var who := int(o.get("who", -1))
		# Normally the host admits; a lone player may admit themselves when
		# nobody takes part any more.
		if is_active(p) or (active_count() == 0 and who == p):
			_admit(who, int(o.get("keep", 0)))
			applied += 1
		else:
			rejected += 1
		return
	if not is_active(p):
		rejected += 1
		return
	applied += 1
	match typ:
		C_PAUSE:
			_vote_pause(p, 1 if int(o.get("want", 1)) != 0 else 0)
		C_SPEED:
			var q := int(o.get("q", 4))
			if q >= SPEED_Q_MIN and q <= SPEED_Q_MAX:
				_vote_speed(p, q)
			else:
				rejected += 1
				applied -= 1
		C_ANSWER:
			_answer(p, int(o.get("what", 0)), int(o.get("yes", 0)) != 0)
		C_GIFT:
			var u := int(o.get("unit", -1))
			var to := int(o.get("to", -1))
			if u >= 0 and u < u_cmd.size() and u_cmd[u] == p and to != p and is_active(to) \
					and side_of(to) == sim.u_side[u]:
				u_cmd[u] = to
				u_away[u] = -1
				var pk: int = sim.u_pack[u]
				if pk >= 0 and pk < u_cmd.size() and u_cmd[pk] == p:
					u_cmd[pk] = to  # (the handlers' pack goes with them)
					u_away[pk] = -1
			else:
				rejected += 1
				applied -= 1
		_:
			if typ == BattleSim.ORDER_READY:
				# Deployment: this player is ready (applied by the sim's next step).
				sim.queue_order({"tick": sim.tick, "type": BattleSim.ORDER_READY, "who": p, "player": p,
					"seq": int(o["n"]) * 64 + int(o["i"])})
			elif typ == BattleSim.ORDER_PURSUE or typ == BattleSim.ORDER_END:
				# The end of the battle (after the decision): Continue / End
				# battle for the issuer's side; one from any player is enough.
				sim.queue_order({"tick": sim.tick, "type": typ, "side": side_of(p), "player": p,
					"seq": int(o["n"]) * 64 + int(o["i"])})
			elif typ == BattleSim.ORDER_WORKS:
				# Deployment: field works of the issuer's own side.
				var d := {"tick": sim.tick, "type": typ, "side": side_of(p), "player": p,
					"seq": int(o["n"]) * 64 + int(o["i"])}
				for key in ["equip", "kind", "x", "y", "facing", "on"]:
					if o.has(key):
						d[key] = int(o[key])
				sim.queue_order(d)
			elif typ >= BattleSim.ORDER_MOVE and typ <= BattleSim.ORDER_LAST:
				_sim_order(p, o)
			else:
				rejected += 1
				applied -= 1


## A sim order from player p, if p commands the unit(s); fed to the sim for
## its next step with a canonical (player, seq).
func _sim_order(p: int, o: Dictionary) -> void:
	var typ := int(o["type"])
	var seq := int(o["n"]) * 64 + int(o["i"])
	if typ == BattleSim.ORDER_WITHDRAW_ALL:
		# Army withdrawal: the issuer's own units only.
		for u in u_cmd.size():
			if u_cmd[u] == p and sim.u_state[u] == BattleSim.U_READY:
				sim.queue_order({"tick": sim.tick, "type": BattleSim.ORDER_WITHDRAW, "unit": u,
					"player": p, "seq": seq})
		return
	var u := int(o.get("unit", -1))
	if u < 0 or u >= u_cmd.size() or u_cmd[u] != p:
		rejected += 1
		applied -= 1
		return
	var d := {}
	for key in o:
		if key in ["f", "p", "n", "i"]:
			continue
		d[key] = o[key]
	d["tick"] = sim.tick
	d["player"] = p
	d["seq"] = seq
	sim.queue_order(d)


func _clear_votes() -> void:
	vote_pause_by = -1
	vote_pause_want = 0
	vote_speed_by = -1
	vote_speed_q = 0
	vote_pause_yes = 0
	vote_pause_no = 0
	vote_speed_yes = 0
	vote_speed_no = 0


static func _bit(p: int) -> int:
	return 1 << p if p >= 0 and p <= 30 else 0


## Players taking part in mask m.
func _count_in(m: int) -> int:
	var c := 0
	for i in players.size():
		if active[i] != 0 and (m & _bit(players[i])) != 0:
			c += 1
	return c


## A vote's outcome by majority of the players taking part: 1 carried
## (more than half say yes), -1 lost (a majority can no longer be reached:
## a tie or more against), 0 still open.
func _tally(yes: int, no: int) -> int:
	var n := active_count()
	var y := _count_in(yes)
	var nn := _count_in(no & ~yes)
	if y * 2 > n:
		return 1
	if (n - nn) * 2 <= n:
		return -1
	return 0


func _vote_pause(p: int, want: int) -> void:
	if want == paused:
		if vote_pause_by >= 0 and vote_pause_want == want:
			vote_pause_by = -1
		return
	if active_count() <= 1:
		paused = want
		vote_pause_by = -1
		return
	if vote_pause_by == p and vote_pause_want == want:
		vote_pause_by = -1  # asked again: withdrawn
		return
	if vote_pause_by >= 0 and vote_pause_want == want:
		# Asking for the same thing is a yes.
		vote_pause_yes |= _bit(p)
		vote_pause_no &= ~_bit(p)
	else:
		vote_pause_by = p
		vote_pause_want = want
		vote_pause_yes = _bit(p)
		vote_pause_no = 0
	_settle_pause()


func _settle_pause() -> void:
	var t := _tally(vote_pause_yes, vote_pause_no)
	if t > 0:
		paused = vote_pause_want
	if t != 0:
		vote_pause_by = -1


func _settle_speed() -> void:
	var t := _tally(vote_speed_yes, vote_speed_no)
	if t > 0:
		speed_q = vote_speed_q
	if t != 0:
		vote_speed_by = -1


## "0.25x", "1.5x", "2x": a speed in quarter steps as players read it
## (display only).
static func speed_text(q: int) -> String:
	var s := "%.2f" % (q / 4.0)
	return s.rstrip("0").rstrip(".") + "x"


func _vote_speed(p: int, q: int) -> void:
	if q == speed_q:
		if vote_speed_by >= 0 and vote_speed_q == q:
			vote_speed_by = -1
		return
	if active_count() <= 1:
		speed_q = q
		vote_speed_by = -1
		return
	if vote_speed_by == p and vote_speed_q == q:
		vote_speed_by = -1
		return
	if vote_speed_by >= 0 and vote_speed_q == q:
		vote_speed_yes |= _bit(p)
		vote_speed_no &= ~_bit(p)
	else:
		vote_speed_by = p
		vote_speed_q = q
		vote_speed_yes = _bit(p)
		vote_speed_no = 0
	_settle_speed()


## Accept / Decline on another player's pending vote (two players: one
## answer settles it; more: a majority of those taking part).
func _answer(p: int, what: int, yes: bool) -> void:
	if what == 0 and vote_pause_by >= 0 and vote_pause_by != p:
		if yes:
			vote_pause_yes |= _bit(p)
			vote_pause_no &= ~_bit(p)
		else:
			vote_pause_no |= _bit(p)
			vote_pause_yes &= ~_bit(p)
		_settle_pause()
	elif what == 1 and vote_speed_by >= 0 and vote_speed_by != p:
		if yes:
			vote_speed_yes |= _bit(p)
			vote_speed_no &= ~_bit(p)
		else:
			vote_speed_no |= _bit(p)
			vote_speed_yes &= ~_bit(p)
		_settle_speed()


## Has player p voted on the pending pause (what 0) / speed (1) vote?
## 1 yes, -1 no, 0 not yet (the requester counts as yes).
func vote_of(what: int, p: int) -> int:
	var y := vote_pause_yes if what == 0 else vote_speed_yes
	var n := vote_pause_no if what == 0 else vote_speed_no
	if (y & _bit(p)) != 0:
		return 1
	if (n & _bit(p)) != 0:
		return -1
	return 0


func _drop(who: int, to: int) -> void:
	var i := players.find(who)
	if i < 0:
		return
	active[i] = 0
	if to >= 0 and not is_active(to):
		to = -1
	for u in u_cmd.size():
		if u_cmd[u] == who:
			# To the named player if they fight on the unit's side, else to
			# another player of that side, else the AI takes the side.
			var k := _keeper(sim.u_side[u], to)
			u_cmd[u] = k
			u_away[u] = who
			if k < 0:
				_ai_take(sim.u_side[u])
	if sim.dep_on != 0 and who >= 0 and who <= 30:
		sim.dep_need &= ~(1 << who)
	if vote_pause_by == who:
		vote_pause_by = -1
	if vote_speed_by == who:
		vote_speed_by = -1
	# Fewer players taking part: a pending vote may now have its majority
	# (or have lost it); alone, the one left decides.
	if vote_pause_by >= 0:
		_settle_pause()
	if vote_speed_by >= 0:
		_settle_speed()


func _admit(who: int, keep: int) -> void:
	var i := players.find(who)
	if i < 0 or active[i] != 0:
		return
	active[i] = 1
	drop_at.erase(who)
	var side := side_of(who)
	if side >= 0 and ai_take[side] != 0:
		# A player of the side is back: the AI hands it over.
		sim.ai_sides[side] = 0
		ai_take[side] = 0
		keep = 0
	for u in u_cmd.size():
		if u_away[u] == who:
			if keep == 0 or u_cmd[u] < 0:
				u_cmd[u] = who
			u_away[u] = -1
		elif u_cmd[u] < 0 and u_home[u] >= 0 and sim.u_side[u] == side:
			u_cmd[u] = who
	if sim.dep_on != 0 and who >= 0 and who <= 30:
		sim.dep_need |= 1 << who


# ------------------------------------------------------------------ view ---

## Sim orders not applied yet (lockstep inputs not due + the sim's pending
## orders), in application order, for the order preview.
func pending_sim_orders() -> Array:
	var out: Array = []
	var qs := queue.duplicate()
	qs.sort_custom(_input_less)
	for o in qs:
		var typ := int(o.get("type", 0))
		if typ < BattleSim.ORDER_MOVE or typ > BattleSim.ORDER_LAST:
			continue
		if typ == BattleSim.ORDER_WITHDRAW_ALL:
			for u in u_cmd.size():
				if u_cmd[u] == int(o["p"]) and sim.u_state[u] == BattleSim.U_READY:
					out.append({"tick": sim.tick, "type": BattleSim.ORDER_WITHDRAW, "unit": u})
			continue
		if typ == BattleSim.ORDER_WORKS:
			var dw: Dictionary = o.duplicate()
			dw["tick"] = sim.tick
			dw["side"] = side_of(int(o["p"]))
			out.append(dw)
			continue
		var u := int(o.get("unit", -1))
		if u < 0 or u >= u_cmd.size() or u_cmd[u] != int(o["p"]):
			continue
		var d: Dictionary = o.duplicate()
		d["tick"] = sim.tick
		out.append(d)
	for o in sim.pending_orders:
		if int(o.get("player", 0)) < 50:
			out.append(o)
	return out


# ------------------------------------------------------------------ hash ---

## 32-bit hash of the sim and the lockstep state every peer must agree on.
func state_hash() -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	var head := PackedInt64Array([sim.state_hash(), frame, acc, speed_q, paused, vote_pause_by,
		vote_pause_want, vote_speed_by, vote_speed_q, players.size(), u_cmd.size(),
		vote_pause_yes, vote_pause_no, vote_speed_yes, vote_speed_no])
	ctx.update(head.to_byte_array())
	ctx.update(players.to_byte_array())
	ctx.update(active.to_byte_array())
	ctx.update(p_side.to_byte_array())
	ctx.update(u_cmd.to_byte_array())
	ctx.update(u_away.to_byte_array())
	ctx.update(sim.ai_sides.to_byte_array())
	ctx.update(ai_take.to_byte_array())
	return ctx.finish().decode_u32(0)


# -------------------------------------------------------------- snapshot ---

## Everything (lockstep state, receipt state and the sim) as one blob.
func snapshot() -> PackedByteArray:
	var d := {"frame": frame, "acc": acc, "speed_q": speed_q, "paused": paused,
		"vote_pause_by": vote_pause_by, "vote_pause_want": vote_pause_want,
		"vote_speed_by": vote_speed_by, "vote_speed_q": vote_speed_q,
		"vote_pause_yes": vote_pause_yes, "vote_pause_no": vote_pause_no, "vote_speed_yes": vote_speed_yes,
		"vote_speed_no": vote_speed_no, "p_side": p_side,
		"players": players, "active": active, "u_cmd": u_cmd, "u_away": u_away, "u_home": u_home, "ai_take": ai_take,
		"queue": queue, "marks": marks, "last_n": last_n, "drop_at": drop_at, "last_s": last_s,
		"sim": sim.snapshot()}
	var raw := var_to_bytes(d)
	var out := PackedByteArray()
	out.resize(8)
	out.encode_u32(0, _MAGIC)
	out.encode_u32(4, raw.size())
	out.append_array(raw)  # the sim part is compressed already
	return out


## Load a snapshot() blob; the sim must already be set up with the same
## scenario and seed (setup()). Returns false on a bad blob.
func restore(blob: PackedByteArray) -> bool:
	if blob.size() < 8 or blob.decode_u32(0) != _MAGIC:
		return false
	var raw := blob.slice(8)
	if raw.size() != blob.decode_u32(4):
		return false
	var v = bytes_to_var(raw)
	if not (v is Dictionary):
		return false
	var d: Dictionary = v
	if not (d.get("sim") is PackedByteArray) or not (d.get("u_cmd") is PackedInt32Array):
		return false
	if (d["u_cmd"] as PackedInt32Array).size() != sim.n_units:
		return false
	if not sim.restore(d["sim"]):
		return false
	frame = int(d["frame"])
	acc = int(d["acc"])
	speed_q = int(d["speed_q"])
	paused = int(d["paused"])
	vote_pause_by = int(d["vote_pause_by"])
	vote_pause_want = int(d["vote_pause_want"])
	vote_speed_by = int(d["vote_speed_by"])
	vote_speed_q = int(d["vote_speed_q"])
	vote_pause_yes = int(d.get("vote_pause_yes", 0))
	vote_pause_no = int(d.get("vote_pause_no", 0))
	vote_speed_yes = int(d.get("vote_speed_yes", 0))
	vote_speed_no = int(d.get("vote_speed_no", 0))
	players = d["players"]
	active = d["active"]
	p_side = d["p_side"] if d.get("p_side") is PackedInt32Array else PackedInt32Array()
	if p_side.size() != players.size():
		p_side.resize(players.size())
		p_side.fill(-1)
	u_cmd = d["u_cmd"]
	u_away = d["u_away"]
	u_home = d["u_home"]
	ai_take = d.get("ai_take", PackedInt32Array([0, 0]))
	queue = d["queue"]
	marks = d["marks"]
	last_n = d["last_n"]
	drop_at = d["drop_at"]
	last_s = int(d["last_s"])
	return true
