extends SceneTree
## Fighting on the sim's beat: how many melee deaths the view finds a killer for (docs/design/art_pipeline.md "Fighting on the sim's
## beat"). Headless: godot --headless --script res://tests/duel_probe.gd -- [--sc=battle_2000] [--ticks=2500] [--every=1|2|4]
## A melee death is a man newly dead with a living man targeting him on that tick (the ground truth, read every tick); found is
## what DuelView flagged when looked at every `every` ticks (the view looks once a frame after up to 4 ticks).
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const DuelView := preload("res://game/duel_view.gd")


func _initialize() -> void:
	var scen := "battle_2000"
	var maxt := 2500
	var every := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sc="):
			scen = a.substr(5)
		elif a.begins_with("--ticks="):
			maxt = int(a.substr(8))
		elif a.begins_with("--every="):
			every = int(a.substr(8))
	var sim := BattleSim.new()
	sim.setup(Scenarios.make(scen), 42)
	var dv := DuelView.new()
	var n: int = sim.n
	var pst := PackedInt32Array()
	pst.resize(n)
	var deaths := 0
	var melee := 0
	var melee_found := 0
	var found_wrong := 0
	var seen_flag := PackedInt32Array()
	seen_flag.resize(n)
	var truth := PackedInt32Array()
	truth.resize(n)
	var look_us := 0
	var form := 0
	var free := 0
	var looks := 0
	for t in maxt:
		sim.step()
		var st: PackedInt32Array = sim.state
		var tg: PackedInt32Array = sim.target
		for d in n:
			if st[d] == 4 and pst[d] != 4:
				deaths += 1
				var mm := false
				for i in n:
					if tg[i] == d and st[i] < 4:
						mm = true
						break
				if mm:
					melee += 1
					truth[d] = 1
		pst = st.duplicate()
		if (t + 1) % every == 0:
			var l0 := Time.get_ticks_usec()
			dv.look(sim, sim.state)
			look_us += Time.get_ticks_usec() - l0
			form += dv.formed_men
			free += dv.free_men
			looks += 1
		if sim.ended != 0:
			break
	for d in n:
		if dv.killed(d) != 0:
			if truth[d] != 0:
				melee_found += 1
			else:
				found_wrong += 1
	print("scen %s ticks %d every %d: deaths %d, melee deaths %d, found %d (%.1f%%), found where no man targeted him %d, look %.0f us" % [
		scen, maxt, every, deaths, melee, melee_found, 100.0 * melee_found / maxf(melee, 1), found_wrong, float(look_us) / maxf(looks, 1)])
	print("fighting man-looks drawn formed %d, free %d (%.0f%% formed)" % [form, free, 100.0 * form / maxf(form + free, 1)])
	quit(0)
