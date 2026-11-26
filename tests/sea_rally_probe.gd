extends SceneTree
## The flight rally rate (2026-11-26): tests/sea_checks.gd "sea flight rally" over many seeds (the AI side 1 flees,
## the player side 0 heaves to and lets it go; did the fleet rally, and did it hold).
##   godot --headless --script res://tests/sea_rally_probe.gd [-- --seeds=72 --side=N]
## Prints only; no pass / fail.

const SeaSim := preload("res://sim/sea_sim.gd")
const SC := preload("res://tests/sea_checks.gd")


func _initialize() -> void:
	var seeds := 72
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--side="):
			var scr: Script = SeaSim
			scr.set("dbg_side", int(a.substr(7)))  # (absent in an older sim: no effect)
	var rallied := 0
	var held := 0
	var list: Array[String] = []
	for sd in range(1, seeds + 1):
		var r := rally(sd)
		rallied += r[0]
		held += r[1]
		if r[0] != 0:
			list.append(str(sd))
	print("rally: rallied %d / %d, held %d; seeds %s" % [rallied, seeds, held, ",".join(list)])
	quit(0)


## sea_checks' rally battle with seed sd: [rallied 0|1, held 0|1].
static func rally(sd: int) -> Array:
	var scn := SC.scenario("flight")
	scn["ai_sides"] = [0, 1]
	var at := [[1145, 1340, 0], [1255, 1380, 0], [1255, 260, 180], [1145, 220, 180]]
	scn["units"][3]["t"] = "frigate"
	for k in 4:
		var ud: Dictionary = scn["units"][k]
		ud["x"] = at[k][0]
		ud["y"] = at[k][1]
		ud["head"] = at[k][2]
	var sim := SeaSim.new()
	sim.setup(scn, sd)
	var stopped := false
	for i in 6000:
		if not stopped:
			for s in 2:
				if sim.u_state[s] == SeaSim.S_SAIL and (sim.s_mode[s] == SeaSim.M_FREE or i % 300 == 0):
					var t := 2 if sim.u_state[2] == SeaSim.S_SAIL else 3
					sim.queue_order({"type": SeaSim.O_TARGET, "unit": s, "target": t})
		if sim.fl_on[1] == 1 and not stopped:
			stopped = true
			for s in 2:
				sim.queue_order({"type": SeaSim.O_HOLD, "unit": s})
				sim.queue_order({"type": SeaSim.O_SAILS, "unit": s, "on": 0})
		sim.step()
		if sim.fl_on[1] == 2:
			var ok := 1
			for s in sim.n_units:
				if sim.u_side[s] == 1 and sim.u_state[s] == SeaSim.S_SAIL and sim.s_mode[s] == SeaSim.M_FLEE \
						and sim.s_ffl[s] != 0:
					ok = 0
			return [1, ok]
		if sim.decided_tick >= 0:
			break
	return [0, 0]
