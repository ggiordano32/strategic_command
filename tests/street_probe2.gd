extends SceneTree
## Street movement probe, the town cases (2026-11-19): a musket line in the West open town (gap_probe's wtown) sent from
## the west edge up a street to a point beyond (A -> B), then: T1 ordered back to A from the middle of the street (80 s
## in), T3 halted there for 10 s and sent on, T4 sent to a goal inside a street, left to settle, then ordered back to A.
## Per case from the last order: ideal s (the way's length / walk speed, the way the anchor's own track), done s,
## t95 s, the men's mean and worst walk, relays (changes of the files), back (times the anchor's distance to its goal
## rose by 3 m), stuck (the most men at once 5 m off their place who have not moved a metre in 10 s).
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024
const A := Vector2i(277, 138)
const B := Vector2i(328, 24)
const S := Vector2i(361, 64)
var type := "musketeers"
var n := 100
var trace := false
var only := -1

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--type="): type = a.substr(7)
		elif a.begins_with("--n="): n = int(a.substr(4))
		elif a == "--trace": trace = true
		elif a.begins_with("--only="): only = int(a.substr(7))
	print("| case | ideal s | done s | t95 s | x ideal | man walk mean m | worst m | relays | back | stuck |")
	print("|---|---|---|---|---|---|---|---|---|---|")
	if only < 0 or only == 0: _run("T0 A to B", 0)
	if only < 0 or only == 1: _run("T1 back to A from mid street", 1)
	if only < 0 or only == 3: _run("T3 halt 10 s mid street, then on to B", 3)
	if only < 0 or only == 4: _run("T4 settle in a street, then back to A", 4)
	quit()


func _mk() -> BattleSim:
	var sc: Dictionary = Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	sc["ai_sides"] = []
	sc["deploy_time"] = 0
	sc["equip"] = []
	sc["orders"] = []
	var t := UT.index_of(type)
	sc["units"] = [Scenarios.unit(0, t, n, A.x, A.y, 0), Scenarios.unit(1, UT.index_of("buccaneers"), 10, 15, 15, 0)]
	var sim := BattleSim.new()
	sim.setup(sc, 3)
	if trace and "rm_dbg" in sim:
		sim.rm_dbg = 1
	return sim


func _move(sim: BattleSim, p: Vector2i, face: int) -> void:
	var t: int = sim.u_type[0]
	sim.queue_order(BattleSim.make_move_order(sim.tick + 1, 0, p.x * M, p.y * M, face, sim.u_ofiles[0] * UT.stat(t, "file_sp") if "u_ofiles" in sim else 25 * UT.stat(t, "file_sp"), 0))


func _run(nm: String, mode: int) -> void:
	var sim := _mk()
	var t: int = sim.u_type[0]
	var base: int = sim.u_slot_base[0]
	var goal := S if mode == 4 else B
	_move(sim, goal, 768)
	var phase := 0
	var t0 := -1          # the tick of the last order (the one measured)
	var aw := 0           # the anchor's walk up to the last order
	var lax: int = sim.u_ax[0]
	var lay: int = sim.u_ay[0]
	var lastx := PackedInt32Array(); var lasty := PackedInt32Array(); var walked := PackedInt64Array()
	var p10x := PackedInt32Array(); var p10y := PackedInt32Array()
	for q in n:
		var i: int = sim.slot_soldier[base + q]
		lastx.append(sim.pos_x[i]); lasty.append(sim.pos_y[i]); walked.append(0)
		p10x.append(sim.pos_x[i]); p10y.append(sim.pos_y[i])
	var relays := 0
	var lf: int = sim.files_of(0)
	var back := 0
	var best := 1 << 40
	var stuck_max := 0
	var done := -1
	var t95 := -1
	var cur_goal := goal
	var ideal_m := 0.0
	if mode == 0:
		t0 = sim.tick
	for k in 9000:
		sim.step()
		var d: int = FM.approx_len(sim.u_ax[0] - lax, sim.u_ay[0] - lay)
		lax = sim.u_ax[0]; lay = sim.u_ay[0]
		if t0 < 0 or mode == 0:
			aw += d
		# the scripted second order
		if phase == 0 and mode == 1 and sim.tick == 800:
			phase = 1; _move(sim, A, 512); cur_goal = A; t0 = sim.tick; ideal_m = aw / float(M)
		elif phase == 0 and mode == 3 and sim.tick == 800:
			phase = 1; sim.queue_order(BattleSim.make_halt_order(sim.tick + 1, 0))
		elif phase == 1 and mode == 3 and sim.tick == 900:
			phase = 2; _move(sim, B, 768); t0 = sim.tick
			ideal_m = FM.approx_len(sim.u_ax[0] - B.x * M, sim.u_ay[0] - B.y * M) / float(M) * 1.15
		elif phase == 0 and mode == 4 and sim.u_order[0] == BattleSim.O_NONE and sim.tick > 50 and _off(sim, base, 2 * M) <= n / 20:
			phase = 1; _move(sim, A, 512); cur_goal = A; t0 = sim.tick; ideal_m = aw / float(M)
		if t0 < 0:
			for q in n:
				var i0: int = sim.slot_soldier[base + q]
				lastx[q] = sim.pos_x[i0]; lasty[q] = sim.pos_y[i0]
			if sim.tick % 100 == 0:
				for q in n:
					var i1: int = sim.slot_soldier[base + q]
					p10x[q] = sim.pos_x[i1]; p10y[q] = sim.pos_y[i1]
			lf = sim.files_of(0)
			continue
		if sim.tick == t0:
			best = 1 << 40
			continue
		var rel: int = sim.tick - t0
		for q in n:
			var i: int = sim.slot_soldier[base + q]
			walked[q] += FM.approx_len(sim.pos_x[i] - lastx[q], sim.pos_y[i] - lasty[q])
			lastx[q] = sim.pos_x[i]; lasty[q] = sim.pos_y[i]
		if sim.files_of(0) != lf:
			relays += 1
			if trace:
				print("    relay t %d files %d -> %d sq %d gap %d w %.1f mwt %d order %d contact %d anchor %d,%d" % [rel, lf, sim.files_of(0), sim.u_sq[0], sim.u_gpx[0] / M, sim.u_gpw[0] / float(M),
					sim.u_mwt[0] if "u_mwt" in sim else -1, sim.u_order[0], sim.u_contact[0], sim.u_ax[0] / M, sim.u_ay[0] / M])
			lf = sim.files_of(0)
		var gd: int = FM.approx_len(sim.u_ax[0] - cur_goal.x * M, sim.u_ay[0] - cur_goal.y * M)
		if gd < best:
			best = gd
		elif gd > best + 3 * M:
			back += 1; best = gd
		if sim.tick % 100 == 0:
			var stk := 0
			for q in n:
				var i2: int = sim.slot_soldier[base + q]
				var off: int = FM.approx_len(sim.u_ax[0] + sim.off_x[base + q] - sim.pos_x[i2], sim.u_ay[0] + sim.off_y[base + q] - sim.pos_y[i2])
				if off > 5 * M and FM.approx_len(sim.pos_x[i2] - p10x[q], sim.pos_y[i2] - p10y[q]) < M:
					stk += 1
				p10x[q] = sim.pos_x[i2]; p10y[q] = sim.pos_y[i2]
			stuck_max = maxi(stuck_max, stk)
			if trace:
				print("  %s t %3d s order %d files %d anchor %d,%d off2 %d off10 %d stuck %d" % [nm, rel / 10, sim.u_order[0], sim.files_of(0), sim.u_ax[0] / M, sim.u_ay[0] / M,
					_off(sim, base, 2 * M), _off(sim, base, 10 * M), stk])
		if done < 0 and sim.u_order[0] == BattleSim.O_NONE and rel > 5:
			done = rel
		if done >= 0 and _off(sim, base, 2 * M) <= n / 20:
			t95 = rel
			break
	if mode == 0:
		ideal_m = aw / float(M)
	var ideal: float = ideal_m * M / float(maxi(sim.t_walk[t], 1)) / 10.0
	var mean := 0.0
	var worst := 0.0
	for q in n:
		mean += float(walked[q]) / M
		worst = maxf(worst, float(walked[q]) / M)
	mean /= n
	print("| %s | %.0f | %s | %s | %s | %.0f | %.0f | %d | %d | %d |" % [nm, ideal, ("%.0f" % (done / 10.0)) if done >= 0 else "never", ("%.0f" % (t95 / 10.0)) if t95 >= 0 else "never",
		("%.2f" % ((t95 / 10.0) / ideal)) if t95 >= 0 and ideal > 0 else "-", mean, worst, relays, back, stuck_max])


func _off(sim: BattleSim, base: int, lim: int) -> int:
	var c := 0
	for q in n:
		var i: int = sim.slot_soldier[base + q]
		if FM.approx_len(sim.u_ax[0] + sim.off_x[base + q] - sim.pos_x[i], sim.u_ay[0] + sim.off_y[base + q] - sim.pos_y[i]) > lim:
			c += 1
	return c
