extends SceneTree
## The index-order check, tick by tick (2026-11-26; docs/design/sea.md "The index-order edge (as built,
## 2026-11-26)"). Plays each sea_probe battle twice from the same seed: as listed and with side 1's ships listed
## first (sea_probe --swap: the same fleets, places and wind, only the ships' indexes permuted), and compares the two
## every tick ship by ship (each ship against her own self in the other run): position, heading, speed, hull, crew,
## rigging, morale, state, mode, target, grapple, reload, fire. A sim whose rules favour no index plays the two alike
## to the end. Prints per battle the first tick and field that differ (or "same"), and the winners.
##   godot --headless --script res://tests/sea_swap_probe.gd -- [--seeds=24 --seed0=1 --layouts=ns,we,gauge0,gauge1,camp
##       --modes=ai,hold --ships=key:n,... --verbose --dbg=N (SeaSim.dbg_off: the fixes switched off, measuring)]
## Prints only; no pass / fail (tests/sea_swap_test.gd is the check).

const SeaSim := preload("res://sim/sea_sim.gd")
const SP := preload("res://tests/sea_probe.gd")

var seeds := 24
var seed0 := 1
var layouts: Array = ["ns", "we", "gauge0", "gauge1", "camp"]
var modes: Array = ["ai", "hold"]
var verbose := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--seed0="):
			seed0 = int(a.substr(8))
		elif a.begins_with("--layouts="):
			layouts = Array(a.substr(10).split(","))
		elif a.begins_with("--modes="):
			modes = Array(a.substr(8).split(","))
		elif a.begins_with("--ships="):
			SP.ships0 = SP._ship_list(a.substr(8))
			SP.ships1 = SP.ships0.duplicate()
		elif a == "--verbose":
			verbose = true
		elif a.begins_with("--dbg="):
			SeaSim.dbg_off = int(a.substr(6))  # (measuring: switch the index-order fixes off, SeaSim.dbg_off's bits)
	var same := 0
	var wsame := 0
	var n := 0
	for mode in modes:
		for lay in layouts:
			for sd in range(seed0, seed0 + seeds):
				var r := compare(sd, str(lay), str(mode), 9200)
				n += 1
				if int(r["tick"]) < 0:
					same += 1
				if int(r["w0"]) == int(r["w1"]):
					wsame += 1
				if verbose or int(r["tick"]) >= 0:
					print("%s %s seed %d: %s  winners %d / %d" % [mode, lay, sd,
						"same" if int(r["tick"]) < 0 else "differs at tick %d: %s" % [int(r["tick"]), str(r["what"])],
						int(r["w0"]), int(r["w1"])])
	print("battles %d: played alike %d, same winner %d" % [n, same, wsame])
	quit(0)


## The two runs of one battle: the first tick they differ (-1 none), what differed, the winners.
static func compare(sd: int, lay: String, mode: String, ticks: int) -> Dictionary:
	var sims: Array = []
	for sw in 2:
		SP.swap = sw == 1
		var scn := SP.scenario(sd, lay, mode)
		var sim := SeaSim.new()
		sim.setup(scn, sd * 101 + 7)
		if mode == "hold":
			for s in sim.n_units:
				if sim.u_side[s] == 0:
					sim.queue_order({"type": SeaSim.O_SAILS, "unit": s, "on": 0, "tick": 0})
		sims.append(sim)
	SP.swap = false
	var a: SeaSim = sims[0]
	var b: SeaSim = sims[1]
	# Ship i of run a is ship perm[i] of run b (side 0 listed first in a, side 1 first in b).
	var perm := PackedInt32Array()
	perm.resize(a.n_units)
	var n1 := 0
	for s in a.n_units:
		if a.u_side[s] == 1:
			n1 += 1
	var k0 := 0
	var k1 := 0
	for s in a.n_units:
		if a.u_side[s] == 0:
			perm[s] = n1 + k0
			k0 += 1
		else:
			perm[s] = k1
			k1 += 1
	var first := -1
	var what := ""
	var w := diff(a, b, perm)
	if w != "":
		return {"tick": 0, "what": "start " + w, "w0": -1, "w1": -1}
	for t in ticks:
		a.step()
		b.step()
		if first < 0:
			w = diff(a, b, perm)
			if w != "":
				first = a.tick
				what = w
		if a.ended != 0 and b.ended != 0:
			break
	return {"tick": first, "what": what, "w0": a.winner, "w1": b.winner}


## "" when every ship of a is as her own self in b, else the first field and ship that differ.
static func diff(a: SeaSim, b: SeaSim, perm: PackedInt32Array) -> String:
	if a.rng_state != b.rng_state:
		return "rng"
	if a.w_from != b.w_from:
		return "wind"
	for nm: String in ["u_state", "s_x", "s_y", "s_h16", "s_want", "s_spd", "s_hull", "s_crew", "s_rig", "s_troops",
			"s_mor", "s_mode", "s_sail", "s_burn", "s_shot", "s_fire", "s_touch", "s_av", "s_dash"]:
		var xa: PackedInt32Array = a.get(nm)
		var xb: PackedInt32Array = b.get(nm)
		for s in a.n_units:
			if xa[s] != xb[perm[s]]:
				return "%s ship %d (side %d): %d / %d" % [nm, s, a.u_side[s], xa[s], xb[perm[s]]]
	for nm: String in ["s_tgt", "s_grap", "s_tw", "s_fsg", "s_join"]:
		var ya: PackedInt32Array = a.get(nm)
		var yb: PackedInt32Array = b.get(nm)
		for s in a.n_units:
			var ia := ya[s]
			var ib := yb[perm[s]]
			if (ia < 0) != (ib < 0) or (ia >= 0 and perm[ia] != ib):
				return "%s ship %d (side %d): %d / %d" % [nm, s, a.u_side[s], ia, ib]
	for s in a.n_units:
		var o := perm[s]
		for k in 2:
			if a.s_rl[s * 2 + k] != b.s_rl[o * 2 + k] or a.s_ld[s * 2 + k] != b.s_ld[o * 2 + k]:
				return "reload ship %d (side %d)" % [s, a.u_side[s]]
	return ""
