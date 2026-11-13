extends Node
## Auto-resolve of a campaign battle with a human in it: the real battle sim,
## AI against AI, from the same deterministic inputs as a fought battle (so
## auto-resolve is honest, and as good as the battle AI, which is a little
## worse than good play).
##
## Fast and shown (2026-11-11): the sim runs with no view at all (no battle
## scene, no layers, no 3D: this node, a sim and a ticker are everything), in
## time slices that fill the frame (SLICE_MIN_MS .. SLICE_MAX_MS, the frame's
## other costs taken off a TARGET_FRAME_MS frame) so the card stays alive; it
## stops at the sim's own end (`ended`) or earlier, when the battle is decided
## (below). Nothing it reads for the card writes the sim: `readout()` and the
## ticker's `lines` are the card's data (view only).
##
## Big battles run scaled down (FAST_ABOVE soldiers: every unit at
## FAST_SCALE % of its men, results scaled back up): about twice as fast,
## and the outcome statistics stay close (tests/campaign_battles.gd).
##
## Stops when the battle is decided (2026-11-12, the owner's approval; campaign_rules.md "Auto-resolve stops when the
## battle is decided (as built, 2026-11-12)"): after every step `decide()` looks for a decided battle: the sim's own
## decision (a side with no unbroken unit: `winner` set; the pursuit's up to 60 s are not run), or a side beaten
## (every DECIDE_EVERY ticks: its men in unbroken units at most DECIDE_READY_PCT % of the other side's, its men alive
## at most DECIDE_ALIVE_PCT % of the other side's and DECIDE_OWN_PCT % of its own at the start, for DECIDE_SECS
## seconds running, not in the last DECIDE_LAST ticks before the time limit; in a siege only the attackers can be
## called beaten this way, the town falls by the sim's own rules). Never while a West fort holds out after its town
## fell (the storm of the fort decides `fort` in the result). The outcome is then completed by `complete()`, a fixed
## integer rule fitted on 52 battles run to their end (tests/auto_decide_probe.gd, tools/auto_decide.py): the
## beaten side's routing, withdrawing and still fighting men take the share of kills, routs and withdrawals the rest
## of the battle gave on average (more when the winners have horse), and on a beaten-side stop the winners take the
## kills its still fighting men would have dealt. A pure function of the sim at the stop, so of the battle's inputs:
## the same on every client (online the outcome is uploaded and applied by CTurn.apply_battle as before). Only this
## node stops early: a fought battle, the AI-only formula and the campaign harnesses never come here.

signal finished(outcome: Dictionary)

const BattleSim := preload("res://sim/battle_sim.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const Ticker := preload("res://game/campaign/auto_ticker.gd")
const UT := preload("res://sim/unit_types.gd")

const TARGET_FRAME_MS := 100    # a frame of the card: about 10 a second (2026-11-13: was 50; 2026-11-12: was 33). The card redraws once a
								# frame (auto_card.gd CARD_MS) and the rest of the frame is the sim's; a click waits at most one frame
const SLICE_MIN_MS := 12
const SLICE_MAX_MS := 90        # (2026-11-13: was 44; 26 before 2026-11-12)
const FAST_ABOVE := 2600
const FAST_SCALE := 50
const MAX_TICKS := 12000

# The decided test (fitted by tests/auto_decide_probe.gd on 52 battles: 0 winner flips, and a one-step looser
# READY or ALIVE alone also 0; docs: campaign_rules.md "Auto-resolve stops when the battle is decided").
const DECIDE_EVERY := 10        # ticks: a sim second
const DECIDE_READY_PCT := 40    # the beaten side's men in unbroken units, % of the other side's, at most ...
const DECIDE_ALIVE_PCT := 40    # ... its men alive, % of the other side's, at most ...
const DECIDE_OWN_PCT := 75      # ... and % of its own men at the start, at most ...
const DECIDE_SECS := 10         # ... for this many seconds running ...
const DECIDE_LAST := 3000       # ... and not in the last ticks before the time limit (a beaten side that holds out to it draws)
const END_AFTER := 600          # the outcome's "ticks" on an early stop: the stop + the sim's pursuit (BattleSim.END_AFTER)
const HORSE_SHARE := 15         # the winners have horse: mounted men this % of their men alive or more (CRules.ROUT_HORSE_SHARE)
# The completion: % of a beaten unit's men alive at the stop that the rest of the battle [killed, routed off,
# withdrew] on average, by how the run stopped (DONE_DECIDED: the sim's decision; DONE_BEATEN: the ratio test), by
# what the unit was doing then (routing; leaving the field; still fighting) and whether the winners have horse
# (index class * 2 + horse); and on a beaten-side stop the winners' extra killed, % of the beaten side's men still
# fighting. Fitted by tests/auto_decide_probe.gd + tools/auto_decide.py --fit on its 40 battles.
const DONE_DECIDED := [
	[14, 21, 0], [46, 13, 0],   # routing (50 units, 1,151 men / 34 units, 990 men in the fit)
	[5, 0, 39], [16, 5, 51],    # leaving (159 / 34 units: mostly a siege's attackers called off)
	[0, 0, 0], [0, 0, 0],       # still standing (8 units, 32 men: nothing happened to them)
]
const DONE_BEATEN := [
	[30, 6, 0], [30, 6, 0],     # routing (4 units, 100 men without horse; 1 unit with: the same)
	[5, 0, 39], [16, 5, 51],    # leaving (none in the fit: DONE_DECIDED's)
	[28, 0, 34], [39, 0, 34],   # still fighting (35 units, 1,090 men / 7 units, 398 men)
]
const DONE_WIN_KILLED := 38     # (577 winners killed after the stop per 1,488 beaten men still fighting)

var built: Dictionary = {}
var sim: BattleSim
var ticker: Ticker
var progress := 0.0
var scale := 100
var wall_ms := 0
var slices := 0
var _t0 := 0
var _start_alive := 1
var _done := false
var _last_used := 0.0
var _started := [0, 0]
var early_on := 1               # 0: run to the sim's end as before (tests, the probe's full runs)
var stopped := ""               # how the run ended early: "decided" (the sim's decision), "beaten" (the ratio test); "" ran to the end
var stop_tick := -1
var _men0 := [0, 0]             # men alive per sim side at the start (heroes and dog packs left out), for DECIDE_OWN_PCT
var _streak := [0, 0]


func start(st: Dictionary, b: Dictionary) -> void:
	built = CBattle.build(st, b, -1)
	var soldiers := 0
	for u in built["scenario"]["units"]:
		soldiers += int(u["count"])
	if soldiers > FAST_ABOVE:
		scale = FAST_SCALE
		built = CBattle.build(st, b, -1, FAST_SCALE)
	sim = BattleSim.new()
	sim.setup(built["scenario"], int(built["seed"]))
	_start_alive = maxi(sim.alive_count(), 1)
	for u in sim.n_units:
		_started[sim.u_side[u]] += sim.u_count0[u]
	_men0 = _men_now()[1]
	ticker = Ticker.new()
	ticker.setup(sim)
	_t0 = Time.get_ticks_msec()


## Test and tool entry: run the whole battle at once (no slices).
func run_all() -> void:
	while not _done and sim != null:
		_step()


## One sim step and its end checks; true when the run is over.
func _step() -> bool:
	sim.step()
	if sim.ended != 0 or sim.tick >= MAX_TICKS:
		ticker.scan(sim)
		_finish()
		return true
	if early_on != 0:
		var w := decide()
		if w >= 0:
			ticker.scan(sim)
			_finish_early(w)
			return true
	return false


func _process(delta: float) -> void:
	if _done or sim == null:
		return
	var t := Time.get_ticks_usec()
	var other := maxf(delta * 1000.0 - _last_used, 0.0)
	var budget := clampf(TARGET_FRAME_MS - other, SLICE_MIN_MS, SLICE_MAX_MS) * 1000.0
	slices += 1
	while Time.get_ticks_usec() - t < budget:
		if _step():
			return
	_last_used = (Time.get_ticks_usec() - t) / 1000.0
	ticker.scan(sim)
	progress = clampf(float(sim.tick) / maxf(float(sim.time_limit), 1.0), 0.0, 0.99)


## The card's numbers: the clock, the limit (sim ticks), men alive and started per sim side.
func readout() -> Dictionary:
	return {"tick": sim.tick, "limit": sim.time_limit, "alive": [sim.alive_count(0), sim.alive_count(1)],
		"started": _started, "done": _done}


## Men per sim side [in unbroken units (ready, not withdrawing, no fixed pieces), alive] (heroes, agents and dog
## packs left out).
func _men_now() -> Array:
	var rd := [0, 0]
	var al := [0, 0]
	for u in sim.n_units:
		if sim.u_char[u] != 0 or sim.u_hand[u] >= 0:
			continue
		var s: int = sim.u_side[u]
		al[s] += sim.u_alive[u]
		if sim.t_fixed[sim.u_type[u]] == 0 and sim.u_state[u] == BattleSim.U_READY and sim.u_order[u] != BattleSim.O_WITHDRAW:
			rd[s] += sim.u_alive[u]
	return [rd, al]


## The decided test, after a step: the sim side that has won, or -1 (go on). Sets `stopped` to how.
func decide() -> int:
	if sim.fort_held > 0:
		return -1  # (a West fort holding out after its town fell: its storm decides the result's "fort")
	if sim.winner == 0 or sim.winner == 1:
		stopped = "decided"
		return sim.winner
	if sim.winner >= 0 or sim.tick % DECIDE_EVERY != 0:
		return -1  # (a draw ends at once by itself)
	if sim.tick > sim.time_limit - DECIDE_LAST:
		_streak = [0, 0]
		return -1
	var m := _men_now()
	var rd: Array = m[0]
	var al: Array = m[1]
	for s in 2:
		var o := 1 - s
		var beaten: bool = int(rd[o]) > 0 and int(rd[s]) * 100 <= int(rd[o]) * DECIDE_READY_PCT \
			and int(al[s]) * 100 <= int(al[o]) * DECIDE_ALIVE_PCT and int(al[s]) * 100 <= int(_men0[s]) * DECIDE_OWN_PCT
		if sim.city_on != 0 and s == sim.city_def:
			beaten = false  # (a town falls by the sim's own rules: the plaza, the walls)
		_streak[s] = _streak[s] + 1 if beaten else 0
		if _streak[s] > DECIDE_SECS:
			stopped = "beaten"
			return o
	return -1


## The sim's result at an early stop with sim side w the winner, completed by the fixed rule (the class doc).
## Pure: reads the sim, writes nothing to it.
func complete(w: int) -> Dictionary:
	var res := sim.result()
	var wal := 0
	var wcav := 0
	var fight := 0
	for u in sim.n_units:
		if sim.u_char[u] != 0 or sim.u_hand[u] >= 0 or sim.u_state[u] >= BattleSim.U_DESTROYED:
			continue
		if sim.u_side[u] == w:
			wal += sim.u_alive[u]
			if UT.cls(sim.u_otype[u]) == UT.CLS_CAV:
				wcav += sim.u_alive[u]
		elif sim.u_state[u] == BattleSim.U_READY and sim.u_order[u] != BattleSim.O_WITHDRAW:
			fight += sim.u_alive[u]
	var hz := 1 if wal > 0 and wcav * 100 >= wal * HORSE_SHARE else 0
	var wkill := fight * DONE_WIN_KILLED / 100 if stopped == "beaten" else 0
	for r in res["units"]:
		var u := int(r["unit"])
		if int(r.get("char", 0)) != 0 or r.has("pack_of") or int(r.get("reserve", 0)) != 0:
			continue
		var n := sim.u_alive[u]
		if n <= 0:
			continue
		var d := [0, 0, 0]
		if sim.u_side[u] == w:
			if wkill > 0 and wal > 0 and sim.u_state[u] == BattleSim.U_READY:
				d[0] = mini(wkill * n / wal, n)
		else:
			var cls := 2
			if sim.u_state[u] == BattleSim.U_ROUTING:
				cls = 0
			elif sim.u_order[u] == BattleSim.O_WITHDRAW:
				cls = 1
			var row: Array = (DONE_BEATEN if stopped == "beaten" else DONE_DECIDED)[cls * 2 + hz]
			d[0] = n * int(row[0]) / 100
			d[1] = mini(n * int(row[1]) / 100, n - d[0])
			d[2] = mini(n * int(row[2]) / 100, n - d[0] - d[1])
		r["killed"] = int(r["killed"]) + d[0]
		r["routed_off"] = int(r["routed_off"]) + d[1]
		r["withdrawn"] = int(r["withdrawn"]) + d[2]
		r["remaining"] = int(r["remaining"]) - d[0] - d[1] - d[2]
		var t: Dictionary = res["sides"][sim.u_side[u]]
		t["killed"] = int(t["killed"]) + d[0]
		t["routed_off"] = int(t["routed_off"]) + d[1]
		t["withdrawn"] = int(t["withdrawn"]) + d[2]
		t["remaining"] = int(t["remaining"]) - d[0] - d[1] - d[2]
	res["winner"] = w
	if int(res["decided_tick"]) < 0:
		res["decided_tick"] = sim.tick
	res["tick"] = sim.tick + END_AFTER  # (the battle's length as the sim would have had it at least: rule (d)'s clock)
	return res


## The outcome of an early stop (also the probe's entry: it runs on to compare).
func early_outcome(w: int) -> Dictionary:
	var out := CBattle.outcome_from_result(built, complete(w), "auto")
	out["scale"] = scale
	return out


func _finish_early(w: int) -> void:
	_done = true
	progress = 1.0
	stop_tick = sim.tick
	wall_ms = Time.get_ticks_msec() - _t0
	var out := early_outcome(w)
	out["wall_ms"] = wall_ms
	finished.emit(out)


func _finish() -> void:
	_done = true
	progress = 1.0
	wall_ms = Time.get_ticks_msec() - _t0
	var out := CBattle.outcome_from_result(built, sim.result(), "auto")
	out["scale"] = scale
	out["wall_ms"] = wall_ms
	finished.emit(out)
