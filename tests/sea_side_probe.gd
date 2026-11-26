extends SceneTree
## The side edge of mirrored galley fights (2026-11-26; docs/design/sea.md "The side edge of the reflected start").
## Both sides AI, the same fleet each side (sea_probe's scenario by seed: the water, the wind about east), 72 seeds
## by default; prints side 0's wins per layout and one JSON line a battle with --json.
##   godot --headless --script res://tests/sea_side_probe.gd [-- --ships=trireme:4 --seeds=72
##       --layouts=ns,we,gauge0,gauge1,camp --open --wind=DEG --wstr=N --start=refl|rot --dbg=N --side=N --json=PATH]
## --open: open sea (no island, no coast); --wind / --wstr: the wind fixed; --start=refl: side 1 placed as the exact
## mirror image of side 0 across the field's middle line (the sim's own start is one, give or take the land);
## --start=rot: side 1 placed as side 0 turned half round the field's middle (no mirror: port stays port);
## --dbg=N: SeaSim.dbg_off, --side=N: SeaSim.dbg_side (measuring only). Prints only; no pass / fail.

const SeaSim := preload("res://sim/sea_sim.gd")
const SP := preload("res://tests/sea_probe.gd")
const FM := preload("res://sim/fixed_math.gd")

var seeds := 72
var seed0 := 0
var layouts: Array = ["ns"]
var open := false
var wind := -1
var wstr := -1
var start := ""
var json_f: FileAccess = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.substr(8))
		elif a.begins_with("--seed0="):
			seed0 = int(a.substr(8))
		elif a.begins_with("--layouts="):
			layouts = Array(a.substr(10).split(","))
		elif a.begins_with("--ships="):
			SP.ships0 = SP._ship_list(a.substr(8))
			SP.ships1 = SP.ships0.duplicate()
		elif a == "--open":
			open = true
		elif a.begins_with("--wind="):
			wind = int(a.substr(7))
		elif a.begins_with("--wstr="):
			wstr = int(a.substr(7))
		elif a.begins_with("--start="):
			start = a.substr(8)
		elif a.begins_with("--dbg="):
			SeaSim.dbg_off = int(a.substr(6))
		elif a.begins_with("--side="):
			var scr: Script = SeaSim
			scr.set("dbg_side", int(a.substr(7)))  # (absent in an older sim: no effect)
		elif a.begins_with("--json="):
			json_f = FileAccess.open(a.substr(7), FileAccess.WRITE)
	for lay: String in layouts:
		var w := [0, 0, 0]
		var len_sum := 0
		var rams := 0
		for sd in range(seed0, seed0 + seeds):
			var r := run_one(sd, lay)
			var win := int(r["winner"])
			w[win if win >= 0 else 2] += 1
			len_sum += int(r["dt"])
			rams += int(r["rams"])
			if json_f != null:
				r["lay"] = lay
				json_f.store_line(JSON.stringify(r))
		print("%s: side 0 wins %d / %d, side 1 %d, none %d; mean length %d s, rams %d" % [lay, w[0], seeds, w[1], w[2],
			len_sum / maxi(seeds, 1) / 10, rams])
	if json_f != null:
		json_f.close()
	quit(0)


## Side 1's ships placed from side 0's (the same rank: refl the mirror image, rot turned half round the middle).
static func place_from(sim: SeaSim, how: String, lay: String) -> void:
	var cx := sim.field_w * SeaSim.U / 2
	var cy := sim.field_h * SeaSim.U / 2
	var by_rank: Array = [{}, {}]
	for s in sim.n_units:
		(by_rank[sim.u_side[s]] as Dictionary)[sim.s_rank[s]] = s
	var ns := lay != "we"
	for s in sim.n_units:
		if sim.u_side[s] != 1 or not (by_rank[0] as Dictionary).has(sim.s_rank[s]):
			continue
		var o: int = by_rank[0][sim.s_rank[s]]
		var h := sim.heading(o)
		if how == "rot":
			sim.s_x[s] = 2 * cx - sim.s_x[o]
			sim.s_y[s] = 2 * cy - sim.s_y[o]
			h = (h + FM.ANGLE_HALF) & FM.ANGLE_MASK
		elif ns:
			sim.s_x[s] = sim.s_x[o]
			sim.s_y[s] = 2 * cy - sim.s_y[o]
			h = (-h) & FM.ANGLE_MASK
		else:
			sim.s_x[s] = 2 * cx - sim.s_x[o]
			sim.s_y[s] = sim.s_y[o]
			h = (FM.ANGLE_HALF - h) & FM.ANGLE_MASK
		sim.s_h16[s] = h * 16
		sim.s_want[s] = h
		sim.s_spd[s] = sim.s_spd[o]


func run_one(sd: int, lay: String) -> Dictionary:
	return battle(sd, lay, open, wind, wstr, start)


## One mirrored battle (sea_probe's scenario for seed sd, both sides the AI) played to its end: winner, length (ticks),
## rams, boardings.
static func battle(sd: int, lay: String, p_open: bool = false, p_wind: int = -1, p_wstr: int = -1, p_start: String = "") -> Dictionary:
	var scn: Dictionary = SP.scenario(sd, lay, "ai")
	if p_open:
		scn["land"] = {"kind": 0, "mseed": 1}
	if p_wind >= 0:
		scn["wind_deg"] = p_wind
	if p_wstr >= 0:
		scn["wind_str"] = p_wstr
	var sim := SeaSim.new()
	sim.setup(scn, sd * 101 + 7)
	if p_start != "":
		place_from(sim, p_start, str(scn["layout"]))
	for t in 9200:
		sim.step()
		if sim.ended != 0:
			break
	var r := sim.result()
	return {"seed": sd, "winner": int(r["winner"]), "dt": int(r["decided_tick"]), "rams": int(sim.stats.get("rams", 0)),
		"boardings": int(sim.stats["boardings"]), "wind": int(scn["wind_deg"])}
