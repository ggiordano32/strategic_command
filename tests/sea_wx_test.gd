extends SceneTree
## Weather on deck and for the galleys' missiles (2026-11-26; docs/design/sea.md "Weather on deck and for the galleys'
## missiles (as built, 2026-11-26)"), headless:
##   godot --headless --path . --script res://tests/sea_wx_test.gd [-- --record]
## (a) a boarding between two equal brigantines (pistol crews, musketeers and cutlass men aboard), clear against
## "downpour", 12 seeds: the powder volleys' casualties a minute of deck fight fall by 100 / (100 + Wx.reload_pct), the
## cold steel's kill rate a man-strike does not move; (b) two triremes of archers (and of musketeers) shooting at a
## quinquereme 50 m off, clear against "downpour" and "fog": hits a minute fall by 100 / (100 + Wx.spread_pct), the bows
## keep their rate, the muskets' rate falls by the reload factor; (c) in fog no missile is loosed beyond
## min(MSL_M, Wx.sight_m); (d) a fire ship is not lit by her crew in "rain" (an order, the AI, her morale breaking),
## and is lit on a clear day, and in rain the AI does not send her (no mark; she keeps off the enemy, 2026-11-26);
## (f) a fire aboard a frigate at 60 % crew, dry, "rain" and "drizzle", 12 seeds: in rain it grows Wx.burn_pct % as fast
## (more go out, fewer ships lost, less hull burnt), a drizzle runs as a dry day (2026-11-26); (e) the "melee", "galleys" and "canoes" scenarios of tests/sea_checks.gd, 12 seeds each,
## without weather: the per-tick state_hash trace equals the one recorded from the tree before this change
## (tests/data/sea_wx_base.json; --record writes it).

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const Wx := preload("res://sim/wx.gd")
const FM := preload("res://sim/fixed_math.gd")
const SeaChecks := preload("res://tests/sea_checks.gd")

const BASE := "res://tests/data/sea_wx_base.json"
const LAYOUTS: Array[String] = ["melee", "galleys", "canoes"]
const SEEDS := 12
const TICKS := 6000
const MIN_T := 600  # ticks a minute (10 a second)

var _fails := 0


func _check(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		_fails += 1


func _initialize() -> void:
	var record := OS.get_cmdline_user_args().has("--record")
	if record:
		_record()
		quit(0)
		return
	var first := []
	_deck(first)
	_missiles(first)
	_fog_reach(first)
	_fire()
	_hashes(first)
	print("LINE " + " ".join(first))
	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)


## Two ships stopped at (1200, 800) heading east and the given others; weather w; no AI.
func _sim(units: Array, w: String, p_seed: int) -> SeaSim:
	var scn := {"sea": 1, "wind_deg": 0, "wind_str": 50, "ai_sides": [0, 0], "land": {"kind": 0}, "units": units}
	if w != "":
		scn["weather"] = w
	var sim := SeaSim.new()
	sim.setup(scn, p_seed)
	for s in sim.n_units:
		sim.s_sail[s] = 0
		sim.s_spd[s] = 0
	return sim


# ---------------------------------------------------------------- (a) deck ---

func _brig(side: int, y: int) -> Dictionary:
	return {"side": side, "t": "brigantine", "ck": "england", "x": 1200, "y": y, "head": 90, "troops": 40,
		"tk": [["musketeers", 50], ["cutlass", 50]]}


## Summed over SEEDS boardings, the first minute of each deck fight (the volleys are fired then): [powder pm, powder
## men, steel pm, steel man-strikes, steel men, deck ticks, volleys].
func _deck_run(w: String) -> Array:
	var r := [0, 0, 0, 0, 0, 0, 0]
	for sd in SEEDS:
		var sim := _sim([_brig(0, 800), _brig(1, 822)], w, 100 + sd)
		sim._grapple(1, 0)
		for t in MIN_T:
			sim.step()
			if sim.k_on[1] == 0 and t > 2:
				break
		r[0] += int(sim.stats.get("deck_shot_pm", 0))
		r[1] += int(sim.stats.get("deck_shot_men", 0))
		r[2] += int(sim.stats.get("deck_steel_pm", 0))
		r[3] += int(sim.stats.get("deck_steel_n", 0))
		r[4] += int(sim.stats.get("deck_steel_men", 0))
		r[5] += int(sim.stats.get("deck_ticks", 0))
		r[6] += int(sim.stats.get("deck_shots", 0))
	return r


## The figures at the deck's opening: [f_atk, f_def, f_shot] of boarding 1.
func _deck_figs(w: String) -> Array:
	var sim := _sim([_brig(0, 800), _brig(1, 822)], w, 100)
	sim._grapple(1, 0)
	sim.step()
	var b := 1 * SeaSim.FIG
	return [sim.f_atk.slice(b, b + SeaSim.FIG), sim.f_def.slice(b, b + SeaSim.FIG), sim.f_shot.slice(b, b + SeaSim.FIG),
		sim.f_kind.slice(b, b + SeaSim.FIG)]


func _deck(first: Array) -> void:
	var t := Wx.tiers("downpour")
	var rl := Wx.reload_pct(t)
	var c := _deck_run("")
	var d := _deck_run("downpour")
	# Powder casualties a minute of deck fight (expected value, per mille summed / 1000).
	var pc := float(c[0]) / 1000.0 / maxf(float(c[5]) / MIN_T, 0.001)
	var pd := float(d[0]) / 1000.0 / maxf(float(d[5]) / MIN_T, 0.001)
	# Per volley-man: the factor itself, free of how long the fights last.
	var vc := float(c[0]) / maxf(float(c[6]), 1.0)
	var vd := float(d[0]) / maxf(float(d[6]), 1.0)
	var want := 100.0 / (100.0 + rl)
	var fig_c := _deck_figs("")
	var fig_d := _deck_figs("downpour")
	var shot_ratio_ok := true
	var n_pw := 0
	for i in (fig_c[2] as PackedInt32Array).size():
		var a: int = fig_c[2][i]
		var b: int = fig_d[2][i]
		if a > 0:
			n_pw += 1
			if b != a * 100 / (100 + rl):
				shot_ratio_ok = false
	_check(fig_c[0] == fig_d[0] and fig_c[1] == fig_d[1], "the blades' attack and defence on deck are the clear day's in a downpour")
	_check(shot_ratio_ok and n_pw > 0, "every powder figure's shot %% is x 100 / %d in a downpour (%d figures: pistols, muskets)" % [100 + rl, n_pw])
	var ratio := pd / maxf(pc, 0.001)
	print("deck (first minute of 12 boardings): powder casualties a minute clear %.2f, downpour %.2f (x%.3f; the factor %.3f); actual men %d -> %d; volleys %d -> %d; deck minutes %.1f -> %.1f" % [
		pc, pd, ratio, want, c[1], d[1], c[6], d[6], float(c[5]) / MIN_T, float(d[5]) / MIN_T])
	var sc := float(c[2]) / maxf(float(c[3]), 1.0)
	var sdn := float(d[2]) / maxf(float(d[3]), 1.0)
	var steel_c := float(c[4]) / maxf(float(c[5]) / MIN_T, 0.001)
	var steel_d := float(d[4]) / maxf(float(d[5]) / MIN_T, 0.001)
	print("deck: cold steel per mille a man-strike clear %.1f, downpour %.1f; steel casualties a minute %.2f -> %.2f" % [sc, sdn, steel_c, steel_d])
	_check(absf(vd / maxf(vc, 0.001) - want) <= 0.03, "a volley's expected casualties fall by the factor within rounding (x%.3f against %.3f)" % [vd / maxf(vc, 0.001), want])
	_check(absf(sdn / maxf(sc, 0.001) - 1.0) <= 0.05, "the cold steel's kill rate a man-strike does not move (x%.3f; morale only)" % (sdn / maxf(sc, 0.001)))
	first.append("deck %.2f -> %.2f" % [pc, pd])


# ------------------------------------------------------------ (b) missiles ---

func _gal(side: int, y: int, kit: String) -> Dictionary:
	return {"side": side, "t": "trireme", "ck": "rome", "x": 1200, "y": y, "head": 90, "troops": 40, "tk": [[kit, 100]]}


## Summed over SEEDS: [volleys, expected hits pm, hits] in MIN_T ticks; target at dist_m.
func _msl_run(w: String, kit: String, dist_m: int, fog_check: bool) -> Array:
	var r := [0, 0, 0, 0]
	for sd in SEEDS:
		var tgt := {"side": 1, "t": "quinquereme", "ck": "rome", "x": 1200, "y": 800 + dist_m, "head": 90, "crew": 250}
		var sim := _sim([_gal(0, 800, kit), tgt], w, 300 + sd)
		sim.s_fire[0] = 1
		sim.s_troops[1] = 0  # (she does not throw back)
		var seen := sim.ev_n
		for t in MIN_T:
			sim.step()
			while seen < sim.ev_n:
				var e := seen % SeaSim.EV_CAP
				seen += 1
				if sim.ev_k[e] == SeaSim.EV_MISSILE and fog_check:
					var a := sim.ev_a[e]
					var b := sim.ev_c[e]
					var dd := FM.approx_len(sim.s_x[b] - sim.s_x[a], sim.s_y[b] - sim.s_y[a]) / SeaSim.U
					r[3] = maxi(r[3], dd)
		r[0] += int(sim.stats.get("missiles", 0))
		r[1] += int(sim.stats.get("missile_pm", 0))
		r[2] += int(sim.stats.get("missile_men", 0))
	return r


func _missiles(first: Array) -> void:
	var spr_w := Wx.spread_pct(Wx.tiers("downpour"))
	var spr_f := Wx.spread_pct(Wx.tiers("fog"))
	var rl := Wx.reload_pct(Wx.tiers("downpour"))
	var c := _msl_run("", "archer", 50, false)
	var d := _msl_run("downpour", "archer", 50, false)
	var f := _msl_run("fog", "archer", 50, true)
	var hc := float(c[1]) / 1000.0 / SEEDS
	var hd := float(d[1]) / 1000.0 / SEEDS
	var hf := float(f[1]) / 1000.0 / SEEDS
	print("missiles (archers, 50 m; a ship, 12 seeds): volleys a minute clear %d, downpour %d, fog %d; hits a minute clear %.2f, downpour %.2f, fog %.2f (actual %d, %d, %d)" % [
		c[0] / SEEDS, d[0] / SEEDS, f[0] / SEEDS, hc, hd, hf, c[2], d[2], f[2]])
	_check(c[0] > 0 and c[0] == d[0] and c[0] == f[0], "bows keep their rate in a downpour and in fog (%d volleys)" % c[0])
	_check(absf(hd / maxf(hc, 0.001) - 100.0 / (100 + spr_w)) <= 0.02, "the archers' hits fall by 100 / %d in a downpour (x%.3f)" % [100 + spr_w, hd / maxf(hc, 0.001)])
	_check(absf(hf / maxf(hc, 0.001) - 100.0 / (100 + spr_f)) <= 0.02, "... and by 100 / %d in fog (x%.3f)" % [100 + spr_f, hf / maxf(hc, 0.001)])
	_check(f[3] <= mini(SeaSim.MSL_M, Wx.sight_m(Wx.tiers("fog"))), "no missile in fog beyond %d m (farthest %d m)" % [mini(SeaSim.MSL_M, Wx.sight_m(Wx.tiers("fog"))), f[3]])
	# Powder missiles: the musketeers' rate falls by the reload factor (over 5 minutes, so the timer shows).
	var mc := _msl_long("", "musketeers")
	var md := _msl_long("downpour", "musketeers")
	var bc := _msl_long("", "archer")
	var bd := _msl_long("downpour", "archer")
	print("missiles over 5 minutes: musketeers' volleys clear %d, downpour %d (x%.3f; 100 / %d = %.3f); archers' %d, %d" % [
		mc, md, float(md) / maxf(mc, 1), 100 + rl, 100.0 / (100 + rl), bc, bd])
	_check(bc == bd and bc > 0, "bows keep their rate over 5 minutes in a downpour")
	_check(md < mc and absf(float(md) / maxf(mc, 1) - 100.0 / (100 + rl)) <= 0.08, "the muskets' volleys fall by the reload factor within the timer's rounding")
	first.append("missiles %.2f -> %.2f fog %.2f" % [hc, hd, hf])


## Volleys in 5 minutes, both ships kept whole (crew and morale restored each tick, so neither strikes).
func _msl_long(w: String, kit: String) -> int:
	var tgt := {"side": 1, "t": "quinquereme", "ck": "rome", "x": 1200, "y": 850, "head": 90, "crew": 250}
	var sim := _sim([_gal(0, 800, kit), tgt], w, 300)
	sim.s_fire[0] = 1
	sim.s_troops[1] = 0
	for t in MIN_T * 5:
		sim.step()
		for u in 2:
			sim.s_crew[u] = sim.s_crew0[u]
			sim.s_mor[u] = 100
	return int(sim.stats.get("missiles", 0))


# ---------------------------------------------------------------- (c) fog ---

func _fog_reach(first: Array) -> void:
	var reach := mini(SeaSim.MSL_M, Wx.sight_m(Wx.tiers("fog")))
	var near := _msl_run("fog", "archer", reach - 5, false)
	var far := _msl_run("fog", "archer", reach + 10, false)
	_check(near[0] > 0 and far[0] == 0, "in fog the archers throw at %d m and not at %d m (sight %d m, MSL_M %d m)" % [
		reach - 5, reach + 10, Wx.sight_m(Wx.tiers("fog")), SeaSim.MSL_M])
	first.append("reach %d" % reach)


# --------------------------------------------------------------- (d) fire ---

func _fire() -> void:
	_check(not Wx.fire_ok(Wx.tiers("rain")) and Wx.fire_ok(Wx.tiers("drizzle")), "the table: no fire in rain, fire in a drizzle")
	for w in ["", "rain"]:
		var fs := {"side": 0, "t": "fire_ship", "x": 1200, "y": 800, "head": 90}
		var en := {"side": 1, "t": "frigate", "x": 1200, "y": 1100, "head": 90}
		# An order to light her.
		var a := _sim([fs, en], w, 5)
		a.queue_order({"unit": 0, "type": SeaSim.O_LIGHT})
		a.step()
		# Her morale breaking: her volunteers fire her, or (in rain) she strikes.
		var b := _sim([fs, en], w, 5)
		b._strike_or_light(0)
		var lit_b := b.s_lit[0] >= 0
		# The AI's run in the "fireship" scenario (unit 1 is the fire ship; 2 and 3 the enemy).
		# (2026-11-26) In rain the AI does not send her: no mark, never M_FIRE; she keeps to the station behind her
		# frigate and does not close with the enemy.
		var scn := SeaChecks.scenario("fireship")
		if w != "":
			scn["weather"] = w
		var lit_ai := 0
		var sent := 0        # ticks she sailed at a mark
		var mind := 1 << 30  # her closest approach to an enemy afloat, m
		var fates := []      # her state at each fight's end
		for sd in 4:
			var r := SeaSim.new()
			r.setup(scn, 11 + sd)
			for t in 3000:
				r.step()
				if r.u_state[1] == SeaSim.S_SAIL:
					if r.s_mode[1] == SeaSim.M_FIRE or r.s_tgt[1] >= 0:
						sent += 1
					for e in [2, 3]:
						if r.u_state[e] == SeaSim.S_SAIL:
							mind = mini(mind, FM.approx_len(r.s_x[e] - r.s_x[1], r.s_y[e] - r.s_y[1]) / SeaSim.U)
				if r.ended != 0:
					break
			lit_ai += int(r.stats.get("fireships", 0))
			fates.append(r.u_state[1])
		if w == "":
			_check(a.s_lit[0] >= 0 and lit_b and lit_ai > 0, "clear: an order lights her, her morale breaking fires her, the AI lit %d in 4 fights" % lit_ai)
		else:
			print("fire ship in rain (4 fights): ticks at a mark %d, closest to an enemy afloat %d m, her state at the end %s (0 sailing, 1 struck, 2 sunk, 3 taken, 4 fled)" % [
				sent, mind, str(fates)])
			_check(a.s_lit[0] < 0 and not lit_b and b.u_state[0] != SeaSim.S_SAIL and lit_ai == 0,
				"rain: the order is refused, at her morale breaking she strikes, the AI lit %d in 4 fights" % lit_ai)
			_check(sent == 0 and mind > 150 and not fates.has(SeaSim.S_STRUCK),
				"rain: the AI does not send her (%d ticks at a mark), she keeps off the enemy (closest %d m), she never strikes" % [sent, mind])
	_fire_grow()


## (2026-11-26) A frigate on fire (intensity 300) with 60 % of her crew (they beat down 27 a second; a dry fire grows
## 25 to 45 a second), no AI, 3 minutes: summed over SEEDS, [fires out, ticks to out (of those out), sunk, hull lost,
## peak intensity].
func _burn_run(w: String) -> Array:
	var r := [0, 0, 0, 0, 0]
	for sd in SEEDS:
		var sim := _sim([{"side": 0, "t": "frigate", "x": 1200, "y": 800, "head": 90},
				{"side": 1, "t": "frigate", "x": 1200, "y": 2000, "head": 90}], w, 700 + sd)
		sim.s_crew[0] = sim.s_crew0[0] * 60 / 100
		sim.s_burn[0] = 300
		var h0 := sim.s_hull[0]
		var peak := 300
		for t in MIN_T * 3:
			sim.step()
			peak = maxi(peak, sim.s_burn[0])
			if sim.s_burn[0] == 0 or sim.u_state[0] != SeaSim.S_SAIL:
				break
		if sim.s_burn[0] == 0 and sim.u_state[0] == SeaSim.S_SAIL:
			r[0] += 1
			r[1] += sim.tick
		r[2] += int(sim.u_state[0] == SeaSim.S_SUNK)
		r[3] += h0 - sim.s_hull[0]
		r[4] += peak
	return r


## (f) A fire aboard grows Wx.burn_pct % as fast in rain; dry (and in a drizzle) as before.
func _fire_grow() -> void:
	_check(Wx.burn_pct(Wx.tiers("rain")) == 50 and Wx.burn_pct(Wx.tiers("drizzle")) == 100, "the table: fires burn at 50 % in rain, 100 % in a drizzle")
	var c := _burn_run("")
	var d := _burn_run("rain")
	var z := _burn_run("drizzle")
	print("fire aboard (a frigate at 60 %% crew, intensity 300, 12 seeds): out dry %d, rain %d, drizzle %d; mean ticks to out dry %d, rain %d; sunk dry %d, rain %d; hull lost dry %d, rain %d; mean peak dry %d, rain %d" % [
		c[0], d[0], z[0], c[1] / maxi(c[0], 1), d[1] / maxi(d[0], 1), c[2], d[2], c[3], d[3], c[4] / SEEDS, d[4] / SEEDS])
	_check(c == z, "in a drizzle (no rule) the fire runs as on a dry day: %s" % str(c))
	_check(d[0] > c[0] and d[2] < c[2] and d[3] < c[3], "in rain more fires go out (%d against %d), fewer ships are lost (%d against %d), less hull burns (%d against %d)" % [
		d[0], c[0], d[2], c[2], d[3], c[3]])


# ------------------------------------------------------------- (e) hashes ---

func _trace(key: String, sd: int) -> Array:
	var r := SeaChecks.run(key, sd, TICKS)
	var h: PackedInt64Array = r["hashes"]
	return [h.size(), h[h.size() - 1], h.to_byte_array().hex_encode().md5_text()]


func _record() -> void:
	var out := {}
	for key in LAYOUTS:
		var rows := []
		for sd in SEEDS:
			rows.append(_trace(key, 1 + sd))
		out[key] = rows
	var f := FileAccess.open(BASE, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	print("recorded %s" % BASE)


func _hashes(first: Array) -> void:
	var base = JSON.parse_string(FileAccess.get_file_as_string(BASE))
	if not (base is Dictionary):
		_check(false, "the base hashes in %s" % BASE)
		return
	var n := 0
	var eq := 0
	for key in LAYOUTS:
		for sd in SEEDS:
			var now := _trace(key, 1 + sd)
			var was: Array = base[key][sd]
			n += 1
			if int(was[0]) == int(now[0]) and int(was[1]) == int(now[1]) and str(was[2]) == str(now[2]):
				eq += 1
			else:
				print("differs: %s seed %d: %s -> %s" % [key, 1 + sd, str(was), str(now)])
	_check(eq == n, "a sea fight without weather hashes as before: %d of %d traces (%s x %d seeds, every tick)" % [eq, n, ", ".join(LAYOUTS), SEEDS])
	first.append("hashes %d of %d" % [eq, n])
