extends SceneTree
## Street movement probe (2026-11-19; the owner: "The units are way to rigin to their group movement ... When they change
## directions, they completely reorganize. This makes direction changes take longer than they should").
## One unit on a flat field ordered 80 m at a bearing off its facing (0, 90, 180 degrees; the order's facing the way of
## travel as a tap gives it), and again with a second order at 40 m turning it 90 degrees; per case: the ideal walk time
## (distance / walk speed), the time until the order is done, t95 (order done and 19 men in 20 within 2 m of their places),
## the mean and worst distance a man walked against the anchor's, the facing flips (more than 45 degrees in a tick).
##   godot --headless --path . --script res://tests/street_probe.gd [-- --type=musketeers --n=100]
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const M := 1024
const ORDER_T := 20

func _initialize() -> void:
	var type := "musketeers"
	var n := 100
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--type="): type = a.substr(7)
		elif a.begins_with("--n="): n = int(a.substr(4))
	print("| case | ideal s | done s | t95 s | x ideal | man walk mean m | worst m | anchor m | flips | files |")
	print("|---|---|---|---|---|---|---|---|---|---|")
	for turn in [0, 256, 512]:
		_run(type, n, turn, -1)
	for turn2 in [256, 512]:
		_run(type, n, 0, turn2)
	quit()


func _run(type: String, n: int, turn: int, turn2: int) -> void:
	var t := UT.index_of(type)
	var face := 768
	var sc := Scenarios._test([Scenarios.unit(0, t, n, 150, 150, face), Scenarios.unit(1, UT.index_of("buccaneers"), 10, 285, 285, 0)], [])
	sc["deploy_time"] = 0
	var sim := BattleSim.new()
	sim.setup(sc, 7)
	var dist := 80
	var dir := (face + turn) & 1023
	var gx: int = sim.u_ax[0] + FM.cos_a(dir) * dist * M / FM.TRIG_ONE
	var gy: int = sim.u_ay[0] + FM.sin_a(dir) * dist * M / FM.TRIG_ONE
	var files: int = sim.files_of(0)
	var width: int = files * UT.stat(t, "file_sp")
	sim.queue_order(BattleSim.make_move_order(ORDER_T, 0, gx, gy, dir, width, 0))
	var total := dist
	var base: int = sim.u_slot_base[0]
	var lastx := PackedInt32Array()
	var lasty := PackedInt32Array()
	var walked := PackedInt64Array()
	for q in n:
		var i: int = sim.slot_soldier[base + q]
		lastx.append(sim.pos_x[i]); lasty.append(sim.pos_y[i]); walked.append(0)
	var ax0: int = sim.u_ax[0]
	var ay0: int = sim.u_ay[0]
	var aw := 0
	var lax := ax0
	var lay := ay0
	var lf: int = sim.u_face[0]
	var flips := 0
	var done := -1
	var t95 := -1
	var second := false
	var fmin := files
	for k in 4000:
		sim.step()
		var rel: int = sim.tick - ORDER_T
		if rel <= 0:
			continue
		if turn2 >= 0 and not second and FM.approx_len(sim.u_ax[0] - ax0, sim.u_ay[0] - ay0) >= 40 * M:
			second = true
			var d2 := (dir + turn2) & 1023
			gx = sim.u_ax[0] + FM.cos_a(d2) * 60 * M / FM.TRIG_ONE
			gy = sim.u_ay[0] + FM.sin_a(d2) * 60 * M / FM.TRIG_ONE
			sim.queue_order(BattleSim.make_move_order(sim.tick + 1, 0, gx, gy, d2, width, 0))
			total = 40 + 60
			done = -1
		aw += FM.approx_len(sim.u_ax[0] - lax, sim.u_ay[0] - lay)
		lax = sim.u_ax[0]; lay = sim.u_ay[0]
		if absi(FM.angle_diff(lf, sim.u_face[0])) > 128:
			flips += 1
		lf = sim.u_face[0]
		fmin = mini(fmin, sim.files_of(0))
		var off := 0
		for q in n:
			var i: int = sim.slot_soldier[base + q]
			walked[q] += FM.approx_len(sim.pos_x[i] - lastx[q], sim.pos_y[i] - lasty[q])
			lastx[q] = sim.pos_x[i]; lasty[q] = sim.pos_y[i]
			if FM.approx_len(sim.u_ax[0] + sim.off_x[base + q] - sim.pos_x[i], sim.u_ay[0] + sim.off_y[base + q] - sim.pos_y[i]) > 2 * M:
				off += 1
		if (turn2 < 0 or second) and done < 0 and sim.u_order[0] == BattleSim.O_NONE and rel > 5:
			done = rel
		if done >= 0 and off <= n / 20:
			t95 = rel
			break
	var ideal: float = float(total * M) / float(maxi(sim.t_walk[t], 1)) / 10.0
	var mean := 0.0
	var worst := 0.0
	for q in n:
		mean += float(walked[q]) / M
		worst = maxf(worst, float(walked[q]) / M)
	mean /= n
	var nm := ("turn %d" % (turn * 360 / 1024)) if turn2 < 0 else ("ahead 40 m then turn %d" % (turn2 * 360 / 1024))
	print("| %s | %.0f | %.0f | %.0f | %.2f | %.0f | %.0f | %.0f | %d | %d (min %d) |" % [nm, ideal, done / 10.0, t95 / 10.0, (t95 / 10.0) / ideal if ideal > 0 else 0.0,
		mean, worst, aw / float(M), flips, files, fmin])
