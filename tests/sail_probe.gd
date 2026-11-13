extends SceneTree
## The sailing model probe (2026-11-12, "sailing without tacking"; docs/design/sea.md "Sailing without tacking (as
## built, 2026-11-12)"). Prints only; no pass / fail. Uses only the sim's public state, so it ran on the tacking model
## before the change as on the plain model after it.
##   godot --headless --script res://tests/sail_probe.gd -- [--seeds=72] [--parts=reach,fight] [--ups=frigates,...]
##       [--modes=ai,order] [--swap] [--sim=res://path/to/an/old/sea_sim.gd]
## The "before" figures (docs/design/sea.md) came from --sim= on a scratch copy of the tacking model (HEAD 29e04b4's
## sim/sea_sim.gd with its own sea_types.gd), not kept in the tree.
## reach: one ship alone on open water (wind from 090 at 80) ordered to a point 600 m off at 0 (dead upwind) to 180
##   degrees off the wind, five sailing rows: the time to arrive (within 35 m) over the straight-line time at her best
##   speed, the ground she covered over the straight line, her heading reversals (a turn of 45 degrees or more one way
##   and then the other).
## fight: AI against AI, the match-ups below over --seeds seeds (each seed played twice, the fleets swapping sides; the
##   campaign's waters as tests/sea_probe.gd "camp" builds them): wins by fleet (A the first list, B the second), the
##   battles decided only on the clock, the mean length; heading reversals and full circles (360 degrees one way since
##   the last reversal) per ship-minute of sailing; ships that fled (any flight: a ship's own or the fleet's) and of
##   those the ones that turned away in the first 2 minutes while their fleet still had 80 % or more of its starting
##   strength (the flight rule's _fl_strength), and ships struck in that window; the first broadside's time (2026-11-12:
##   how soon the fleets meet) and the ships struck within 60 s of it (how abrupt the fight is once joined). --modes=ai,order: "order" plays side 0
##   as a player who sends each ship without a target at the nearest enemy every 10 s (never flees), side 1 the AI;
##   "Side 0 wins" is then the player's. --swap lists side 1's ships first (the index-order check of sea_probe).

const ST := preload("res://sim/sea_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const SP := preload("res://tests/sea_probe.gd")

const ROWS := ["sloop", "brigantine", "frigate", "galleon", "ship_of_the_line"]
const OFFS := [0, 20, 45, 60, 90, 135, 180]
const REV := 128          # a reversal: a turn of 45 degrees one way, then 45 the other
const EARLY := 1200       # ticks: the first 2 minutes
const UPS := {
	"frigates": [["frigate"], ["frigate"]],
	"pairs": [["frigate", "sloop"], ["frigate", "sloop"]],
	"mixed": [["galleon", "frigate", "sloop"], ["galleon", "frigate", "sloop"]],
	"sloops_galleon": [["sloop", "sloop", "sloop"], ["galleon"]],
	"brigs_frigate": [["brigantine", "brigantine", "sloop"], ["frigate", "sloop"]],
	"line_frigates": [["ship_of_the_line"], ["frigate", "frigate"]],
	"triremes": [["trireme", "trireme", "trireme"], ["trireme", "trireme", "trireme"]],
}

var SeaSim: GDScript = preload("res://sim/sea_sim.gd")  # --sim=res://...: another sea sim script to measure (an old copy)
var seeds := 72
var parts: Array = ["reach", "fight"]
var ups: Array = UPS.keys()
var modes: Array = ["ai"]


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--parts="):
			parts = Array(a.substr(8).split(","))
		elif a.begins_with("--sim="):
			SeaSim = load(a.substr(6))
		elif a.begins_with("--modes="):
			modes = Array(a.substr(8).split(","))
		elif a == "--swap":
			SP.swap = true  # (side 1's ships listed first: an index-order check)
		elif a.begins_with("--ups="):
			ups = Array(a.substr(6).split(","))
	if "reach" in parts:
		_reach()
	if "fight" in parts:
		for m in modes:
			_fight(str(m))
	quit(0)


# ------------------------------------------------------------------ reach ---

func _reach() -> void:
	print("## reach: a ship ordered 600 m off at an angle off the wind (from 090, 80): time / straight-line time, path / 600 m, reversals")
	var hdr := "| Row |"
	var sep := "|---|"
	for o in OFFS:
		hdr += " %d deg |" % o
		sep += "---|"
	print(hdr)
	print(sep)
	var tot := 0.0
	var n := 0
	var worst := 0.0
	for key in ROWS:
		var line := "| %s |" % key
		for o: int in OFFS:
			var r := _reach_one(str(key), o)
			var ratio: float = r[0]
			line += " %s %.2f / %.2f / %d |" % ["" if r[3] else "(not there) ", ratio, float(r[1]), int(r[2])]
			tot += ratio
			n += 1
			worst = maxf(worst, ratio)
		print(line)
	print("reach: mean time ratio %.2f, worst %.2f (1.00: the straight line at her best speed)" % [tot / n, worst])


## [time ratio, path ratio, reversals, arrived].
func _reach_one(key: String, off_deg: int) -> Array:
	var brg := 90 + off_deg   # the wind from 090: 0 off the wind is dead upwind (east)
	var sx := 1100
	var sy := 800
	var dist := 600
	var tx := sx + int(round(dist * sin(deg_to_rad(brg))))
	var ty := sy - int(round(dist * cos(deg_to_rad(brg))))
	var scn := {"sea": 1, "wind_deg": 90, "wind_str": 80, "ai_sides": [0, 0], "time_limit": 900,
		"units": [{"side": 0, "t": key, "x": sx, "y": sy, "head": brg % 360}, {"side": 1, "t": "sloop", "x": 150, "y": 1450, "head": 270}]}
	var sim = SeaSim.new()
	sim.setup(scn, 7)
	sim.queue_order({"type": SeaSim.O_SAILS, "unit": 1, "on": 0, "tick": 0})
	sim.queue_order({"type": SeaSim.O_SAIL, "unit": 0, "x": tx, "y": ty, "tick": 0})
	var turns := Turns.new()
	turns.start(sim.heading(0))
	var path := 0
	var px: int = sim.s_x[0]
	var py: int = sim.s_y[0]
	var t_end := -1
	for i in 6000:
		sim.step()
		if i % 10 == 9:
			turns.feed(sim.heading(0))
			path += FM.approx_len(sim.s_x[0] - px, sim.s_y[0] - py)
			px = sim.s_x[0]
			py = sim.s_y[0]
		if i > 2 and sim.s_mode[0] == SeaSim.M_FREE:
			t_end = i + 1
			break
	var v: int = sim._vmax(0) * mini(450 + 80 * 7, 1100) / 1000
	var ideal := float((dist - 35) * SeaSim.U) / float(maxi(v, 1))
	var t := t_end if t_end > 0 else 6000
	return [t / ideal, float(path) / float(dist * SeaSim.U), turns.rev, t_end > 0]


# ------------------------------------------------------------------ fight ---

## Heading reversals (REV each way) and full circles of one ship, fed her heading every second.
class Turns:
	var last := 0
	var u := 0        # unwrapped heading
	var ext := 0      # the extreme of the current leg
	var hi := 0
	var lo := 0
	var dir := 0
	var ref := 0      # the circle count starts here (reset at a reversal)
	var rev := 0
	var loops := 0

	func start(h: int) -> void:
		last = h

	func feed(h: int) -> void:
		u += FM.angle_diff(last, h)
		last = h
		if dir == 0:
			hi = maxi(hi, u)
			lo = mini(lo, u)
			if hi - u >= REV:
				dir = -1
				ext = u
			elif u - lo >= REV:
				dir = 1
				ext = u
		elif dir > 0:
			if u > ext:
				ext = u
			elif ext - u >= REV:
				rev += 1
				dir = -1
				ext = u
				ref = u
		else:
			if u < ext:
				ext = u
			elif u - ext >= REV:
				rev += 1
				dir = 1
				ext = u
				ref = u
		if absi(u - ref) >= FM.ANGLE_FULL:
			loops += 1
			ref = u


func _fight(mode: String) -> void:
	print("## fight (%s): %s, %d seeds x 2 (the fleets swapping sides), the campaign's waters" % [mode,
		"AI v AI" if mode == "ai" else "a player who engages (side 0) v the AI", seeds])
	print("| Match-up | Battles | A wins | B wins | Side 0 wins | On the clock | Mean length | Reversals / ship-min | Circles / ship-min | Fled (ships) | Fled early at 80 %+ (ships / battles) | Struck early | First broadside (s) | Struck within 60 s of it |")
	print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	var qrows: PackedStringArray = []
	for up in ups:
		var fl: Array = UPS[str(up)]
		var agg := {"n": 0, "a": 0, "b": 0, "clock": 0, "len": 0, "rev": 0, "loops": 0, "smin": 0, "fled": 0,
			"early": 0, "early_b": 0, "struck": 0, "w0": 0, "first": 0, "quick": 0, "qrows": {}}
		for sd in range(1, seeds + 1):
			for flip in 2:
				var r := _battle(sd, fl[flip], fl[1 - flip], mode)
				agg["n"] += 1
				var w := int(r["winner"])
				if w >= 0:
					var a_won := (w == 0) == (flip == 0)
					agg["a" if a_won else "b"] += 1
					agg["w0"] += 1 if w == 0 else 0
				for k in ["clock", "len", "rev", "loops", "smin", "fled", "early", "struck", "first", "quick"]:
					agg[k] += int(r[k])
				agg["early_b"] += 1 if int(r["early"]) > 0 else 0
				for k2 in r["qrows"]:
					agg["qrows"][k2] = int(agg["qrows"].get(k2, 0)) + int(r["qrows"][k2])
		var n := maxi(int(agg["n"]), 1)
		var sm := maxf(float(agg["smin"]) / 6.0, 1.0)  # (ship-samples of 10 s) to ship-minutes
		var ml := float(agg["len"]) / n / 600.0
		print("| %s | %d | %d | %d | %d | %d | %d:%02d | %.2f | %.3f | %d | %d / %d | %d | %d | %d |" % [up, n, agg["a"], agg["b"], agg["w0"], agg["clock"],
			int(ml), int(ml * 60.0) % 60, float(agg["rev"]) / sm, float(agg["loops"]) / sm, agg["fled"], agg["early"],
			agg["early_b"], agg["struck"], int(agg["first"]) / n / 10, agg["quick"]])
		qrows.append("%s: %s" % [up, str(agg["qrows"])])
	print("struck within 60 s of the first broadside, by row: " + "; ".join(qrows))


func _battle(sd: int, f0: Array, f1: Array, mode: String) -> Dictionary:
	SP.ships0 = f0
	SP.ships1 = f1
	var scn: Dictionary = SP.scenario(sd, "camp", "ai")
	var player := mode == "order"
	if player:
		scn["ai_sides"] = [0, 1]
	var sim = SeaSim.new()
	sim.setup(scn, sd)
	var turns: Array = []
	for s in sim.n_units:
		var t := Turns.new()
		t.start(sim.heading(s))
		turns.append(t)
	var str0 := [maxi(sim._fl_strength(0), 1), maxi(sim._fl_strength(1), 1)]
	var fled := PackedInt32Array()
	fled.resize(sim.n_units)
	var r := {"clock": 0, "len": 0, "rev": 0, "loops": 0, "smin": 0, "fled": 0, "early": 0, "struck": 0, "winner": -1, "first": -1,
		"quick": 0, "qrows": {}}
	for i in 9200:
		if player and i % 100 == 0 and sim.decided_tick < 0:
			_player_orders(sim)
		sim.step()
		if int(r["first"]) < 0 and int(sim.stats["broadsides"]) > 0:
			r["first"] = sim.tick
		if i % 10 == 9 and sim.decided_tick < 0:
			for s in sim.n_units:
				if sim.u_state[s] != SeaSim.S_SAIL:
					continue
				if sim.s_grap[s] < 0:
					(turns[s] as Turns).feed(sim.heading(s))
					r["smin"] += 1
				if fled[s] == 0 and sim.s_mode[s] == SeaSim.M_FLEE:
					fled[s] = 1
					r["fled"] += 1
					var side: int = sim.u_side[s]
					if i < EARLY and sim._fl_strength(side) * 100 >= int(str0[side]) * 80:
						r["early"] += 1
		if sim.ended != 0:
			break
	for s in sim.n_units:
		r["rev"] += (turns[s] as Turns).rev
		r["loops"] += (turns[s] as Turns).loops
		if sim.s_end_t[s] >= 0 and sim.s_end_t[s] < EARLY and sim.u_state[s] in [SeaSim.S_STRUCK, SeaSim.S_TAKEN]:
			r["struck"] += 1
		if int(r["first"]) >= 0 and sim.s_end_t[s] >= 0 and sim.s_end_t[s] < int(r["first"]) + 600 and sim.u_state[s] in [SeaSim.S_STRUCK, SeaSim.S_TAKEN]:
			r["quick"] += 1
			var rk: String = ST.ROWS[sim.s_type[s]]["key"]
			r["qrows"][rk] = int(r["qrows"].get(rk, 0)) + 1
	r["winner"] = sim.winner
	if int(r["first"]) < 0:
		r["first"] = 0
	r["len"] = sim.decided_tick if sim.decided_tick >= 0 else 9000
	r["clock"] = 1 if sim.decided_tick >= sim.time_limit else 0
	return r


## The scripted player (side 0): each ship sailing without a live target engages the nearest enemy.
func _player_orders(sim) -> void:
	for s in sim.n_units:
		if sim.u_side[s] != 0 or sim.u_state[s] != SeaSim.S_SAIL or sim.s_grap[s] >= 0:
			continue
		var t: int = sim.s_tgt[s]
		if sim.s_mode[s] == SeaSim.M_ENGAGE and t >= 0 and sim.u_state[t] == SeaSim.S_SAIL:
			continue
		var best := -1
		var bd := 1 << 40
		for e in sim.n_units:
			if sim.u_side[e] == 1 and sim.u_state[e] == SeaSim.S_SAIL and sim.s_lit[e] < 0:
				var d: int = FM.approx_len(sim.s_x[e] - sim.s_x[s], sim.s_y[e] - sim.s_y[s])
				if d < bd:
					bd = d
					best = e
		if best >= 0:
			sim.queue_order({"type": SeaSim.O_TARGET, "unit": s, "target": best})
