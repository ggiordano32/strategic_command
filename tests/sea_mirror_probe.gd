extends SceneTree
## The mirror check (2026-11-26; docs/design/sea.md "The side edge of the reflected start"): an open-sea battle whose
## start is an exact mirror image (the ns layout, the wind from dead east or west: side 1 the reflection of side 0
## across the field's middle line) is played and each ship compared with her mirror twin (the other side's ship of
## the same rank) every tick; prints the first tick and field where the two fleets stop being mirror images, what
## the ships were doing then, and the winner. A sim with no hand (no rule that favours starboard over port) keeps
## them mirror images until a hash bit or an RNG draw breaks the tie.
##   godot --headless --script res://tests/sea_mirror_probe.gd [-- --ships=trireme:4 --seeds=0..3 --side=N --tol=M]
## --tol=M: places within M metres and headings within M angle units count as alike (default 0: exact). Prints only.

const SeaSim := preload("res://sim/sea_sim.gd")
const SP := preload("res://tests/sea_probe.gd")
const FM := preload("res://sim/fixed_math.gd")


func _initialize() -> void:
	var a0 := 0
	var a1 := 3
	var tol := 0
	SP.ships0 = SP._ship_list("trireme:4")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ships="):
			SP.ships0 = SP._ship_list(a.substr(8))
		elif a.begins_with("--seeds="):
			var p := a.substr(8).split("..")
			a0 = int(p[0])
			a1 = int(p[p.size() - 1])
		elif a.begins_with("--side="):
			var scr: Script = SeaSim
			scr.set("dbg_side", int(a.substr(7)))
		elif a.begins_with("--tol="):
			tol = int(a.substr(6))
	SP.ships1 = SP.ships0.duplicate()
	for sd in range(a0, a1 + 1):
		print(str(check(sd, tol)["text"]))
	quit(0)


## {"tick": the first tick the fleets differ (-1: never), "why": the field, "text": the line printed, "winner"}.
static func check(sd: int, tol: int) -> Dictionary:
	var scn: Dictionary = SP.scenario(sd, "ns", "ai")
	scn["land"] = {"kind": 0, "mseed": 1}
	scn["wind_deg"] = 90
	var sim := SeaSim.new()
	sim.setup(scn, sd * 101 + 7)
	var twin := PackedInt32Array()
	twin.resize(sim.n_units)
	twin.fill(-1)
	for s in sim.n_units:
		for o in sim.n_units:
			if sim.u_side[o] != sim.u_side[s] and sim.s_rank[o] == sim.s_rank[s]:
				twin[s] = o
	var cy2 := sim.field_h * SeaSim.U
	var first := ""
	var fs := -1
	var at := -1
	var what := ""
	var rng0 := sim.rng_state
	var rng_t := -1  # (the first tick the sim's RNG was drawn: a parting after it may be chance, not a hand)
	for t in 9200:
		if rng_t < 0 and sim.rng_state != rng0:
			rng_t = t
		if first == "":
			for s in sim.n_units:
				var o := twin[s]
				if o < 0 or sim.u_side[s] != 0:
					continue
				var why := ""
				if absi(sim.s_x[s] - sim.s_x[o]) > tol * SeaSim.U or absi(sim.s_y[s] - (cy2 - sim.s_y[o])) > tol * SeaSim.U:
					why = "place"
				elif absi(FM.angle_diff(sim.heading(s), (-sim.heading(o)) & FM.ANGLE_MASK)) > tol:
					why = "heading"
				elif tol == 0 and (sim.s_h16[s] + sim.s_h16[o]) & 16383 != 0:
					why = "heading (sixteenths)"
				elif tol == 0 and sim.s_spd[s] != sim.s_spd[o]:
					why = "speed"
				elif sim.s_av[s] != -sim.s_av[o]:
					why = "giving way"
				elif sim.s_mode[s] != sim.s_mode[o] or sim.u_state[s] != sim.u_state[o] or sim.s_sail[s] != sim.s_sail[o]:
					why = "mode/state/stroke"
				elif sim.s_tgt[s] >= 0 and twin[sim.s_tgt[s]] != sim.s_tgt[o]:
					why = "target"
				elif sim.s_hull[s] != sim.s_hull[o] or sim.s_crew[s] != sim.s_crew[o] or sim.s_rig[s] != sim.s_rig[o]:
					why = "hull/crew/rig"
				if why != "":
					fs = sim._first_side()
					at = t
					what = why
					first = "tick %d ship %d (rank %d) %s: %s v %s" % [t, s, sim.s_rank[s], why, _desc(sim, s), _desc(sim, o)]
					break
		sim.w_goal = sim.w_base  # (the wind held from dead east: its shifts are the weather's, not a hand)
		sim.w_from = sim.w_base
		sim.step()
		if sim.ended != 0:
			break
	var txt := "seed %d (first side then %d): %s; the RNG first drawn by tick %d; winner %d at %d s" % [sd, fs,
		first if first != "" else "mirror images to the end", rng_t, int(sim.result()["winner"]), sim.tick / 10]
	return {"tick": at, "why": what, "text": txt, "winner": int(sim.result()["winner"]), "rng_t": rng_t}


static func _desc(sim: SeaSim, s: int) -> String:
	return "(%d,%d) spd%d dash%d h%d want%d mode%d tgt%d sail%d av%d hull%d rig%d" % [sim.s_x[s] / SeaSim.U, sim.s_y[s] / SeaSim.U, sim.s_spd[s], sim.s_dash[s], sim.heading(s),
		sim.s_want[s], sim.s_mode[s], sim.s_tgt[s], sim.s_sail[s], sim.s_av[s], sim.s_hull[s], sim.s_rig[s]]
