extends SceneTree
## Probe (read only): how long one 100-man (the row's size) foot unit, unopposed, takes to hack a fortified camp's
## gate down (docs/design/siege_and_towns.md "The camp's gates and trace"): the camp of one defending unit (no AI,
## it stands at the back), the unit ordered at the front gate from 60 m out. Args: --units=heavy,light,... --pack=rome.

const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")


func _init() -> void:
	var keys := "heavy,light,spear,hoplites,warband,musketeers,w_pikemen,rodeleros,native_warriors,colonial_militia"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--units="):
			keys = a.substr(8)
	for k in keys.split(","):
		var ty := UT.index_of(k)
		var units := [Scenarios.unit(1, UT.ARCHER, 40, 200, 110, Scenarios.FACE_DOWN),
			Scenarios.unit(0, ty, UT.size_of(ty), 200, 240, Scenarios.FACE_UP)]
		var sc := {"width_m": 400, "height_m": 400, "ai_sides": [], "units": units, "orders": [], "fortified": 1}
		var sim := BattleSim.new()
		sim.setup(sc, 7)
		var g := -1
		for q in sim.n_gates:
			if sim.g_dir[q] == 256 and (g < 0 or absi(sim.g_x[q] - 200 * 1024) < absi(sim.g_x[g] - 200 * 1024)):
				g = q
		sim.u_ammo[0] = 0
		sim.queue_order({"tick": 0, "type": BattleSim.ORDER_ATTACK, "unit": 1, "gate": g, "run": 0, "hack": 1, "player": 0, "seq": 1})
		var t_first := -1
		while sim.tick < 3000 and sim.g_state[g] != BattleSim.GATE_BROKEN:
			sim.step()
			if t_first < 0 and sim.g_hp[g] < sim.g_hp0[g]:
				t_first = sim.tick
		print("HACK %s (%d men, dmg %d cd %d): first blow %.1f s, gate down %.1f s after it%s" % [k, UT.size_of(ty),
			UT.stat(ty, "damage"), UT.stat(ty, "cooldown"), t_first / 10.0,
			(sim.tick - t_first) / 10.0, "" if sim.g_state[g] == BattleSim.GATE_BROKEN else " (NOT BROKEN)"])
	quit()
