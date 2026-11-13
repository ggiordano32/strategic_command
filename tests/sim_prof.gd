extends SceneTree
## Per-function battle sim profile (speed pass, 2026-11-13; tests/sim_prof_lib.gd does the wrapping):
##   godot --headless --script res://tests/sim_prof.gd -- [--scen=bench_2000,...] [--max-ticks=6000] [--top=15]
##       [--skip=a,b] [--calib] [--check] [--md=FILE]
## Runs each scenario as tests/benchmark.gd does (seed 42, to 30 s past the decision or --max-ticks) on the profiling
## subclass and prints the top functions by self time (ms a tick, share of the step). --calib: also prints the
## wrapped functions called more than 300 times a tick (candidates for --skip, as a wrapper costs about 1 us).
## --check: also runs the plain sim and requires the same final state_hash (the wrappers change nothing).
## Default skip list: helpers hot enough that their wrappers would distort the table. --tree=a,b: the callees of
## those functions by inclusive time (default step, _update_units, _update_soldiers, AI.think).

const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const Lib := preload("res://tests/sim_prof_lib.gd")

const SKIP := ["obs_kind", "nav_at", "height_at", "gh_at", "veg_bits", "veg_d", "files_of", "_base_files", "_xf_dir"]


func _init() -> void:
	var scens := ["skirmish", "bench_2000", "bench_4000", "bench_4000_city", "bench_4000_polis", "bench_4000_castrum"]
	var max_ticks := 6000
	var top := 15
	var calib := false
	var check := false
	var md := ""
	var tree: PackedStringArray = ["step", "_update_units", "_update_soldiers", "AI.think"]
	var skip := {}
	for k in SKIP:
		skip[k] = 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scen="):
			scens = a.get_slice("=", 1).split(",")
		elif a.begins_with("--max-ticks="):
			max_ticks = int(a.get_slice("=", 1))
		elif a.begins_with("--top="):
			top = int(a.get_slice("=", 1))
		elif a.begins_with("--skip="):
			for k in a.get_slice("=", 1).split(","):
				skip[k] = 1
		elif a == "--no-skip":
			skip.clear()
		elif a == "--calib":
			calib = true
		elif a == "--check":
			check = true
		elif a.begins_with("--tree="):
			tree = a.get_slice("=", 1).split(",")
		elif a.begins_with("--md="):
			md = a.get_slice("=", 1)
	var cls := Lib.make(skip)
	if cls == null:
		quit(1)
		return
	var text := ""
	for scen in scens:
		var sim = cls.new()
		sim.setup(Scenarios.make(scen), 42)
		sim.pf_stats.clear()
		var t0 := Time.get_ticks_usec()
		var end_tick := -1
		for t in max_ticks:
			sim.step()
			if sim.winner >= 0 and end_tick < 0:
				end_tick = sim.tick
			if end_tick >= 0 and sim.tick >= end_tick + 300:
				break
		var wall := (Time.get_ticks_usec() - t0) / 1000.0
		var head := "## %s: %d men, %d ticks, wall %.0f ms (%.2f ms a tick with the wrappers), hash %x" % [scen, sim.n,
			sim.tick, wall, wall / maxi(sim.tick, 1), sim.state_hash()]
		var body: String = Lib.table(sim, maxi(sim.tick, 1), top)
		print(head)
		print(body)
		text += head + "\n\n" + body + "\n"
		for par in tree:
			var cs: Array = Lib.callees(sim, par, maxi(sim.tick, 1))
			var ln := "  %s >" % par
			for k in mini(cs.size(), 10):
				ln += " %s %.3f," % [cs[k][0], cs[k][1]]
			print(ln)
			text += ln + "\n"
		text += "\n"
		if calib:
			for r in Lib.rows(sim):
				if float(r[1]) / sim.tick > 300.0:
					print("  hot: %s %.0f calls a tick" % [r[0], float(r[1]) / sim.tick])
		if check:
			var p := BattleSim.new()
			p.setup(Scenarios.make(scen), 42)
			for t in sim.tick:
				p.step()
			print("  check: %s" % ("SAME" if p.state_hash() == sim.state_hash() else "DIFFERENT %x" % p.state_hash()))
	if md != "":
		FileAccess.open(md, FileAccess.WRITE).store_string(text)
	quit(0)
