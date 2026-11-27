extends RefCounted
## A window of frame times for the playtest telemetry (2026-11-27, docs/design/sea.md "A sea fight sends its frame times"). It
## reads nothing from the engine: the screen feeds it one frame (the delta and the process time) and one sim step (the ms it took)
## at a time, and takes the window's figures when it is due, the formulas of the land battle's `perf` row (game/battle.gd,
## _send_perf_sample). View only: nothing here touches the sim.

var frames := PackedFloat32Array()   # this window's frame deltas (s)
var time := 0.0                      # their sum (s)
var proc := 0.0                      # the summed process time (s)
var ticks := 0                       # sim steps timed in this window
var tick_sum := 0.0                  # their summed time (ms)
var tick_max := 0.0                  # the longest (ms)


## One frame: its delta and the engine's process time for it (both seconds).
func add(delta: float, process_s: float) -> void:
	frames.append(delta)
	time += delta
	proc += process_s


## One sim step's time in ms.
func add_tick(ms: float) -> void:
	ticks += 1
	tick_sum += ms
	tick_max = maxf(tick_max, ms)


## (A millionth of a second of slack: a hundred frames of 0.05 s sum to a hair under 5 in floating point.)
func due(sample_sec: float) -> bool:
	return time >= sample_sec - 1e-6


## The window's figures; afterwards the window is empty.
func take() -> Dictionary:
	var sorted := frames.duplicate()
	sorted.sort()
	var n := sorted.size()
	var total := 0.0
	for f in sorted:
		total += f
	var fmax: float = sorted[n - 1] if n > 0 else 0.0
	var d := {
		"window_s": time, "frames": n,
		"fps_avg": (n / maxf(total, 0.001)) if n > 0 else 0.0,
		"fps_min": (1.0 / maxf(fmax, 0.0001)) if n > 0 else 0.0,
		"frame_ms_p95": (sorted[mini(n - 1, int(n * 0.95))] * 1000.0) if n > 0 else 0.0,
		"frame_ms_max": fmax * 1000.0,
		"process_ms": (proc * 1000.0 / n) if n > 0 else 0.0,
		"ticks": ticks,
		"sim_ms_mean": (tick_sum / ticks) if ticks > 0 else 0.0,
		"sim_ms_max": tick_max,
	}
	frames = PackedFloat32Array()
	time = 0.0
	proc = 0.0
	ticks = 0
	tick_sum = 0.0
	tick_max = 0.0
	return d
