extends SceneTree
## The corvus over seeds (2026-11-26, the side edge; docs/design/sea.md "The side edge of the reflected start").
##   godot --headless --script res://tests/sea_corvus_probe.gd [-- --seeds=6 --side=N --trace]
##   godot --headless --script res://tests/sea_corvus_probe.gd -- --ships0=quinquereme:2 --ships1=quinquereme_p:2
##       [--seeds=36 --layouts=ns,camp --json=PATH]
## Without --ships0: sea_checks' "galleys" scenario by seed: the corvus drops (EV_GRAPPLE b 1), the corvus ships'
## rams, the winner per battle; --trace: for each corvus ship, every 10 ticks inside 60 m of an enemy, the distance,
## the grapple reach, the relative speed, her mode and target. With --ships0 / --ships1: sea_probe's scenario by seed,
## both sides the AI, each seed twice with the fleets swapping sides (2 x --seeds battles a layout): fleet A's
## (--ships0's) wins, the drops and the corvus ships' rams per battle. --side=N: SeaSim.dbg_side (measuring only).
## Prints only; no pass / fail.

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const SC := preload("res://tests/sea_checks.gd")
const SP := preload("res://tests/sea_probe.gd")


func _initialize() -> void:
	var seeds := 6
	var trace := false
	var layouts: Array = ["ns"]
	var json_f: FileAccess = null
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a == "--trace":
			trace = true
		elif a.begins_with("--side="):
			var scr: Script = SeaSim
			scr.set("dbg_side", int(a.substr(7)))
		elif a.begins_with("--ships0="):
			SP.ships0 = SP._ship_list(a.substr(9))
		elif a.begins_with("--ships1="):
			SP.ships1 = SP._ship_list(a.substr(9))
		elif a.begins_with("--layouts="):
			layouts = Array(a.substr(10).split(","))
		elif a.begins_with("--json="):
			json_f = FileAccess.open(a.substr(7), FileAccess.WRITE)
	if SP.ships0.is_empty():
		var tot := 0
		for sd in range(1, seeds + 1):
			var sim := SeaSim.new()
			sim.setup(SC.scenario("galleys"), sd)
			var r := play(sim, trace, sd)
			tot += int(r["drops"])
			print("seed %d: drops %d (stat %d), corvus ships' rams %d, rams %d, missiles %d, winner %d, tick %d" % [sd,
				r["drops"], int(sim.stats.get("corvus", 0)), r["cvrams"], int(sim.stats.get("rams", 0)),
				int(sim.stats.get("missiles", 0)), r["winner"], sim.tick])
		print("corvus drops total %d over %d seeds" % [tot, seeds])
		quit(0)
		return
	for lay: String in layouts:
		var wa := 0
		var none := 0
		var drops := 0
		var cvrams := 0
		var n := 0
		for sd in range(1, seeds + 1):
			for fl in 2:
				SP.flip = fl == 1
				var scn: Dictionary = SP.scenario(sd, lay, "ai")
				var sim := SeaSim.new()
				sim.setup(scn, sd * 101 + 7)
				var r := play(sim, false, sd)
				var w := int(r["winner"])
				if w < 0:
					none += 1
				elif (w == 0) != SP.flip:
					wa += 1
				drops += int(r["drops"])
				cvrams += int(r["cvrams"])
				n += 1
				if json_f != null:
					r["lay"] = lay
					r["flip"] = fl
					json_f.store_line(JSON.stringify(r))
		print("%s: fleet A wins %d / %d, none %d; corvus drops %d (%d.%02d a battle), corvus ships' rams %d" % [lay, wa,
			n, none, drops, drops / n, drops * 100 / n % 100, cvrams])
	if json_f != null:
		json_f.close()
	quit(0)


## Play sim to its end: the winner, the corvus drops and the corvus ships' rams (from the events).
static func play(sim: SeaSim, trace: bool, sd: int) -> Dictionary:
	var drops := 0
	var cvrams := 0
	var seen := 0
	for t in 9200:
		sim.step()
		while seen < sim.ev_n:
			var i := seen % SeaSim.EV_CAP
			seen += 1
			if sim.ev_k[i] == SeaSim.EV_GRAPPLE and sim.ev_b[i] == 1:
				drops += 1
			elif sim.ev_k[i] == SeaSim.EV_RAM and ST.stat(sim.s_type[sim.ev_a[i]], "corvus") != 0:
				cvrams += 1
		if trace and t % 10 == 0:
			for s in sim.n_units:
				if ST.stat(sim.s_type[s], "corvus") == 0 or sim.u_state[s] != SeaSim.S_SAIL:
					continue
				for o in sim.n_units:
					if sim.u_side[o] == sim.u_side[s] or sim.u_state[o] != SeaSim.S_SAIL:
						continue
					var d := FM.approx_len(sim.s_x[o] - sim.s_x[s], sim.s_y[o] - sim.s_y[s]) / SeaSim.U
					if d > 60:
						continue
					var reach := (ST.stat(sim.s_type[s], "len") + ST.stat(sim.s_type[o], "len")) * 40 / 100 + 8
					var vx := (FM.cos_a(sim.heading(s)) * sim.s_spd[s] - FM.cos_a(sim.heading(o)) * sim.s_spd[o]) >> 12
					var vy := (FM.sin_a(sim.heading(s)) * sim.s_spd[s] - FM.sin_a(sim.heading(o)) * sim.s_spd[o]) >> 12
					print("  sd %d t %d s%d->%d d %d reach %d rel %d spd %d/%d mode %d tgt %d grap %d dash %d" % [sd,
						sim.tick, s, o, d, reach, FM.approx_len(vx, vy), sim.s_spd[s], sim.s_spd[o], sim.s_mode[s],
						sim.s_tgt[s], sim.s_grap[s], sim.s_dash[s]])
		if sim.ended != 0:
			break
	return {"seed": sd, "winner": int(sim.result()["winner"]), "drops": drops, "cvrams": cvrams, "dt": sim.tick}
