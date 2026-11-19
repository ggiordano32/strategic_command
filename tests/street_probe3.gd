extends SceneTree
## How far a column's places jump: per tick the mean and worst move of a place (anchor + offset), on the ticks of a
## full lay-out ((tick + u) % FLOW_EVERY == 0) and on the others. A to B in the West open town, a 100-man line.
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const MapGen := preload("res://sim/mapgen.gd")
const Terrain := preload("res://sim/terrain.gd")
const M := 1024

func _initialize() -> void:
	var sc: Dictionary = Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	sc["ai_sides"] = []; sc["deploy_time"] = 0; sc["equip"] = []; sc["orders"] = []
	var t := UT.index_of("musketeers")
	var n := 100
	sc["units"] = [Scenarios.unit(0, t, n, 277, 138, 0), Scenarios.unit(1, UT.index_of("buccaneers"), 10, 15, 15, 0)]
	var sim := BattleSim.new()
	sim.setup(sc, 3)
	sim.queue_order(BattleSim.make_move_order(1, 0, 328 * M, 24 * M, 768, 25 * UT.stat(t, "file_sp"), 0))
	var base: int = sim.u_slot_base[0]
	var px := PackedInt32Array(); var py := PackedInt32Array()
	px.resize(n); py.resize(n)
	var sf := 0.0; var nf := 0; var so := 0.0; var no := 0; var wf := 0.0; var wo := 0.0
	var big := 0
	for k in 1700:
		sim.step()
		if sim.tick in [450, 700, 950, 1200]:
			_shot(sim, base, n, OS.get_environment("HOME") + "/.cache/sc_street/png/m_%04d.png" % sim.tick)
		var full: bool = sim.tick % 10 == 0
		var mean := 0.0
		var worst := 0.0
		for q in n:
			var x: int = sim.u_ax[0] + sim.off_x[base + q]
			var y: int = sim.u_ay[0] + sim.off_y[base + q]
			if k > 0:
				var d := FM.approx_len(x - px[q], y - py[q]) / float(M)
				mean += d
				worst = maxf(worst, d)
			px[q] = x; py[q] = y
		mean /= n
		if k > 100 and sim.u_order[0] != 0:
			if full:
				sf += mean; nf += 1; wf = maxf(wf, worst)
			else:
				so += mean; no += 1; wo = maxf(wo, worst)
			if worst > 5.0:
				big += 1
				if big <= 12:
					print("  jump t %d files %d sq %d mean %.2f worst %.1f gap %d face %d" % [sim.tick, sim.files_of(0), sim.u_sq[0], mean, worst, sim.u_gpx[0] / M, sim.u_face[0]])
	print("full lay-out ticks: mean place move %.3f m (worst %.1f) over %d; other ticks: %.3f m (worst %.1f) over %d; walk speed %.3f m a tick; jumps over 5 m: %d" % [sf / maxi(nf, 1), wf, nf, so / maxi(no, 1), wo, no,
		sim.t_walk[t] / float(M), big])
	quit()


func _shot(sim: BattleSim, base: int, n: int, path: String) -> void:
	var px := 6
	var span := 80
	var img := Image.create(span * px, span * px, false, Image.FORMAT_RGB8)
	img.fill(Color(0.86, 0.83, 0.72))
	var x0: int = sim.u_ax[0] / M - span / 2
	var y0: int = sim.u_ay[0] / M - span / 2
	for yy in span:
		for xx in span:
			if (sim.nav_at((x0 + xx) * M + M / 2, (y0 + yy) * M + M / 2) & MapGen.NAV_GROUND) == 0:
				img.fill_rect(Rect2i(xx * px, yy * px, px, px), Color(0.5, 0.33, 0.2))
	for q in n:
		var sx: float = (sim.u_ax[0] + sim.off_x[base + q]) / float(M) - x0
		var sy: float = (sim.u_ay[0] + sim.off_y[base + q]) / float(M) - y0
		img.fill_rect(Rect2i(int(sx * px) - 1, int(sy * px) - 1, 3, 3), Color(0.9, 0.2, 0.2))
	for q in n:
		var i: int = sim.slot_soldier[base + q]
		var mx: float = sim.pos_x[i] / float(M) - x0
		var my: float = sim.pos_y[i] / float(M) - y0
		img.fill_rect(Rect2i(int(mx * px) - 1, int(my * px) - 1, 3, 3), Color(0.1, 0.2, 0.9))
	img.fill_rect(Rect2i(span * px / 2 - 3, span * px / 2 - 3, 7, 7), Color(0, 0, 0))
	img.save_png(path)
