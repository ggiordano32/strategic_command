extends SceneTree
## Probe (read only): a fortified field battle's camp as the sim lays it (the trace, the gates, the palisade cells, the
## path graph) and, run AI against AI, what each side does at the gates (docs/design/siege_and_towns.md "The camp's
## gates and trace"). Args: --seed=N --ticks=N --pic=path.ppm (a picture of the grid), --sc=fort|big.

const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const MapGen := preload("res://sim/mapgen.gd")


func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + k + "="):
			return a.substr(k.length() + 3)
	return d


func _sc(kind: String) -> Dictionary:
	if kind == "big":
		var u := [Scenarios.unit(1, UT.HEAVY, 100, 150, 120, Scenarios.FACE_DOWN),
			Scenarios.unit(1, UT.HEAVY, 100, 250, 120, Scenarios.FACE_DOWN),
			Scenarios.unit(1, UT.ARCHER, 80, 200, 135, Scenarios.FACE_DOWN),
			Scenarios.unit(1, UT.SPEAR, 100, 200, 100, Scenarios.FACE_DOWN),
			Scenarios.unit(0, UT.HEAVY, 100, 120, 320, Scenarios.FACE_UP),
			Scenarios.unit(0, UT.HEAVY, 100, 200, 320, Scenarios.FACE_UP),
			Scenarios.unit(0, UT.HEAVY, 100, 280, 320, Scenarios.FACE_UP),
			Scenarios.unit(0, UT.ARCHER, 80, 200, 290, Scenarios.FACE_UP)]
		return {"width_m": 400, "height_m": 420, "ai_sides": [0, 1], "units": u, "orders": [], "fortified": 1}
	var units := [Scenarios.unit(1, UT.HEAVY, 100, 200, 125, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.ARCHER, 80, 200, 140, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.HEAVY, 100, 150, 125, Scenarios.FACE_DOWN),
		Scenarios.unit(0, UT.HEAVY, 100, 205, 300, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.ARCHER, 80, 270, 260, Scenarios.FACE_UP)]
	return {"width_m": 400, "height_m": 400, "ai_sides": [0, 1], "units": units, "orders": [], "fortified": 1}


func _init() -> void:
	var seed_v := int(_arg("seed", "4242"))
	var sim := BattleSim.new()
	var t0 := Time.get_ticks_usec()
	sim.setup(_sc(_arg("sc", "fort")), seed_v)
	print("setup %d ms; cg_on %d side %d closed %d gates %d nodes %d trace %s" % [(Time.get_ticks_usec() - t0) / 1000,
		sim.cg_on, sim.cg_side, sim.cg_closed, sim.n_gates, sim.ng_x.size(), str(Array(sim.cg_trace).map(func(v): return v / 1024))])
	for g in sim.n_gates:
		print("gate %d at %d,%d dir %d hw %d bb %s hp %d" % [g, sim.g_x[g] / 1024, sim.g_y[g] / 1024, sim.g_dir[g], sim.g_hw[g],
			str(sim.g_bb.slice(g * 4, g * 4 + 4)), sim.g_hp[g] / 100])
	var npal := 0
	var ngc := 0
	for c in sim.obs.size():
		if sim.obs[c] == MapGen.C_PALI:
			npal += 1
		elif MapGen.is_gate(sim.obs[c]):
			ngc += 1
	print("palisade cells %d gate cells %d sections %d..%d" % [npal, ngc, sim.cg_q0, sim.cg_q1])
	var pic := _arg("pic", "")
	var ticks := int(_arg("ticks", "0"))
	var tt := Time.get_ticks_usec()
	var last := ""
	for t in ticks:
		sim.step()
		if t % 100 == 0 or sim.ended != 0:
			var line := "t %d:" % t
			for g in sim.n_gates:
				line += " g%d %d/%d" % [g, sim.g_state[g], sim.g_hp[g] / 100]
			var al := [0, 0]
			for u in sim.n_units:
				if sim.u_alive[u] > 0 and sim.u_state[u] == BattleSim.U_READY:
					al[sim.u_side[u]] += sim.u_alive[u]
			line += " alive %s open %d shut %d hack %d burnt %d" % [str(al), sim.stat_cg_open, sim.stat_cg_shut, sim.stat_gate_hack, sim.stat_cg_burnt]
			if line != last:
				print(line)
				last = line
		if sim.ended != 0:
			break
	if ticks > 0:
		print("ran %d ticks, %.2f ms a tick; winner %d" % [sim.tick, float(Time.get_ticks_usec() - tt) / 1000.0 / maxf(sim.tick, 1), sim.winner])
	if pic != "":
		var f := FileAccess.open(pic, FileAccess.WRITE)
		f.store_string("P3\n%d %d\n255\n" % [sim.ob_w, sim.ob_h])
		var men := {}
		for i in sim.pos_x.size():
			if sim.state[i] < BattleSim.S_DEAD:
				men[(sim.pos_y[i] >> 11) * sim.ob_w + (sim.pos_x[i] >> 11)] = sim.u_side[sim.unit_of[i]]
		var nodes := {}
		for k in sim.ng_x.size():
			nodes[(sim.ng_y[k] >> 11) * sim.ob_w + (sim.ng_x[k] >> 11)] = true
		var sb := PackedStringArray()
		for c in sim.obs.size():
			var k: int = sim.obs[c]
			var col := "230 225 210"
			if men.has(c):
				col = "40 60 220" if int(men[c]) == 0 else "220 40 40"
			elif nodes.has(c):
				col = "0 160 0"
			elif k == MapGen.C_PALI:
				col = "90 60 30"
			elif MapGen.is_gate(k):
				col = "250 170 0" if sim.g_state[k - MapGen.C_GATE] == BattleSim.GATE_CLOSED else "250 250 0"
			elif k != MapGen.C_OPEN:
				col = "120 120 120"
			sb.append(col)
		f.store_string(" ".join(sb))
		f.close()
	quit()
