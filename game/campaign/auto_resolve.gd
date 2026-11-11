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
## stops at the sim's own end (`ended`) exactly as before. Nothing it reads
## for the card writes the sim: `readout()` and the ticker's `lines` are
## the card's data (view only; the result is the sim's, unchanged).
##
## Big battles run scaled down (FAST_ABOVE soldiers: every unit at
## FAST_SCALE % of its men, results scaled back up): about twice as fast,
## and the outcome statistics stay close (tests/campaign_battles.gd).

signal finished(outcome: Dictionary)

const BattleSim := preload("res://sim/battle_sim.gd")
const CBattle := preload("res://campaign/cbattle.gd")
const Ticker := preload("res://game/campaign/auto_ticker.gd")

const TARGET_FRAME_MS := 33     # a frame of the card: about 30 a second
const SLICE_MIN_MS := 12
const SLICE_MAX_MS := 26
const FAST_ABOVE := 2600
const FAST_SCALE := 50
const MAX_TICKS := 12000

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
	ticker = Ticker.new()
	ticker.setup(sim)
	_t0 = Time.get_ticks_msec()


## Test and tool entry: run the whole battle at once (no slices).
func run_all() -> void:
	while not _done and sim != null:
		sim.step()
		if sim.ended != 0 or sim.tick >= MAX_TICKS:
			ticker.scan(sim)
			_finish()


func _process(delta: float) -> void:
	if _done or sim == null:
		return
	var t := Time.get_ticks_usec()
	var other := maxf(delta * 1000.0 - _last_used, 0.0)
	var budget := clampf(TARGET_FRAME_MS - other, SLICE_MIN_MS, SLICE_MAX_MS) * 1000.0
	slices += 1
	while Time.get_ticks_usec() - t < budget:
		sim.step()
		if sim.ended != 0 or sim.tick >= MAX_TICKS:
			ticker.scan(sim)
			_finish()
			return
	_last_used = (Time.get_ticks_usec() - t) / 1000.0
	ticker.scan(sim)
	progress = clampf(float(sim.tick) / maxf(float(sim.time_limit), 1.0), 0.0, 0.99)


## The card's numbers: the clock, the limit (sim ticks), men alive and started per sim side.
func readout() -> Dictionary:
	return {"tick": sim.tick, "limit": sim.time_limit, "alive": [sim.alive_count(0), sim.alive_count(1)],
		"started": _started, "done": _done}


func _finish() -> void:
	_done = true
	progress = 1.0
	wall_ms = Time.get_ticks_msec() - _t0
	var out := CBattle.outcome_from_result(built, sim.result(), "auto")
	out["scale"] = scale
	out["wall_ms"] = wall_ms
	finished.emit(out)
