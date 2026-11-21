extends SceneTree
## Hash trace for speed work (speed pass, 2026-11-13): runs scenarios as tests/benchmark.gd does (seed 42, to 30 s
## past the decision or --max-ticks) and prints one line each: ticks, the final state_hash and a digest of the
## state_hash every --every ticks. Run it on two trees (git archive of the base) and compare the lines: a change
## meant to keep results must leave them equal.
##   godot --headless --script res://tests/sim_hash_trace.gd -- [--scen=a,b] [--max-ticks=6000] [--every=50] [--rejoin=0]
## --rejoin=N: the scenario key "rejoin" set (a man's way back, 2026-11-21; 0 runs the old rules).

const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")


func _init() -> void:
	var scens := ["skirmish", "bench_2000", "bench_4000", "bench_4000_hills", "bench_4000_city", "bench_4000_polis",
		"bench_4000_castrum", "bench_west_muskets", "test_cav_art", "test_stone_line", "siege_town", "west_town"]
	var max_ticks := 6000
	var every := 50
	var rejoin := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scen="):
			scens = a.get_slice("=", 1).split(",")
		elif a.begins_with("--max-ticks="):
			max_ticks = int(a.get_slice("=", 1))
		elif a.begins_with("--every="):
			every = int(a.get_slice("=", 1))
		elif a.begins_with("--rejoin="):
			rejoin = int(a.get_slice("=", 1))
	for scen in scens:
		var sim := BattleSim.new()
		var sc: Dictionary = Scenarios.make(scen)
		if rejoin >= 0:
			sc["rejoin"] = rejoin
		sim.setup(sc, 42)
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		var end_tick := -1
		for t in max_ticks:
			sim.step()
			if sim.tick % every == 0:
				ctx.update(PackedInt64Array([sim.state_hash()]).to_byte_array())
			if sim.winner >= 0 and end_tick < 0:
				end_tick = sim.tick
			if end_tick >= 0 and sim.tick >= end_tick + 300:
				break
		print("TRACE %s ticks=%d final=%x digest=%s" % [scen, sim.tick, sim.state_hash(), ctx.finish().hex_encode().substr(0, 16)])
	quit(0)
