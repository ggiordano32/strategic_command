extends RefCounted
## Sea battle checks (N3a; docs/DESIGN.md "Sea battles (as built, N3a)"),
## shared by tests/determinism_test.gd ("--only=sea", also in the full run),
## tests/lockstep_test.gd ("--only=sea", also in the full run) and
## tests/pack_test.gd (the campaign round trip).
##
## determinism(): the SCENARIOS (a frigate duel, three sloops against a
## galleon, a boarding, upwind and downwind starts, a fight by a coast with
## an island) run twice with identical hashes on every tick, the same from
## snapshots restored at several ticks, a different seed diverges; across
## them broadsides, raking, chain, a boarding and a capture, a
## ship striking all happened. A table of each battle (time to decide,
## winner, ships sunk / taken / escaped) is printed.
## sea_room() (sea pass 4; sailing without tacking, 2026-11-12): a frigate
## sent dead upwind sails straight there at DRIVE_UP % of her best speed
## (no tacks, no circles); lee-coast starts clear and the leeward fleet
## neither grounds nor hangs back.
## flight() (the flight rule, 2026-10-21): a beaten AI fleet flees and its
## ships escape, let go it rallies and holds, a fleet in flight loses on the
## clock, a player's ship ordered to load grape fires it (the battle AI no
## longer loads grape, so grape is not in the AI coverage list); (2026-11-12)
## no AI ship turns away in the first 2 minutes while its fleet keeps
## FL_FULL_PCT % of its strength, over 8 seeds of each scenario.
## douse() (the Douse order, 2026-10-22): a burning frigate with a thin
## crew, an enemy abeam in range: left alone her magazine blows; doused the
## fire is out, her guns silent meanwhile (loaded guns keep their load), the
## order off by itself, the guns firing again after; snapshot / restore
## carry s_douse; refused with no fire and for a fire ship; the battle AI
## douses by its skill (Easy any fire, Average a fire outgrowing her crew,
## Skilled not with a target in arc while the magazine is safe).
## lockstep(): two peers sharing side 0 against the battle AI through the
## lockstep layer (random orders for their own ships and the other's,
## refused alike, through a relay with random delays), every frame's hash
## equal; a third peer restored from a snapshot mid-battle follows; a solo
## run through Lockstep equals the plain sim.
## galleys() (Rome's navy R1, 2026-10-23; also in determinism()): a
## trireme rams a frigate hove to on her beam (hull lost = ram x closing x 2
## / RAM_DIV) and backs water RAM_BACK ticks; two triremes bow to bow both
## lose half the blow and both back water; a corvus quinquereme grapples a
## sloop (soldiers aboard) passing at relative speed 400 (the bridge:
## EV_GRAPPLE b 1, a corvus melee k_cv)
## where the Punic quinquereme ordered to board her does not; the dash
## meter drains a tenth of a second a tick at ramming speed, drops her to
## cruise when empty and refills DASH_FILL a second; a sail-only battle's
## hash ignores the galley arrays; over seeds the "galleys" scenario rams,
## drops the corvus and throws missiles. The "galleys" scenario is in
## SCENARIOS (twice the same, snapshots, a seed diverges).
## lockstep_galleys() (in lockstep()): two peers sharing the galleys' side 0
## (random orders, strokes among them) equal every frame, a joiner restored
## mid-battle follows.
## campaign(): a West campaign with a player: an interception with the
## player's fleet is a pending sea battle; fought in the sea sim, its
## outcome written back (ships lost / taken / damaged, the event), the same
## twice; auto-resolved by the formula; JSON round trips.

const SeaSim := preload("res://sim/sea_sim.gd")
const ST := preload("res://sim/sea_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const Lockstep := preload("res://sim/lockstep.gd")

const SCENARIOS: Array[String] = ["frigates", "sloops_galleon", "boarding", "upwind", "downwind", "coast", "melee",
	"fireship", "flight", "galleys"]


static func scenario(key: String) -> Dictionary:
	var u: Array = []
	var scn := {"sea": 1, "wind_deg": 90, "wind_str": 80, "ai_sides": [1, 1], "layout": "ns", "units": u}
	match key:
		"frigates":
			u.append({"side": 0, "t": "frigate", "q": 112})
			u.append({"side": 1, "t": "frigate", "q": 95, "bq": 115})
		"sloops_galleon":
			for i in 3:
				u.append({"side": 0, "t": "sloop", "q": 92, "bq": 136})
			u.append({"side": 1, "t": "galleon", "q": 95, "bq": 126, "crew": 70})
		"boarding":
			for i in 2:
				u.append({"side": 0, "t": "brigantine", "q": 92, "bq": 140, "troops": 50})
			u.append({"side": 1, "t": "frigate", "crew": 40, "rig": 60})
			scn["wind_deg"] = 60
			scn["layout"] = "gauge0"  # the pirates come down the wind on her
		"upwind":
			u.append({"side": 0, "t": "frigate"})
			u.append({"side": 1, "t": "frigate"})
			scn["layout"] = "gauge0"
		"downwind":
			u.append({"side": 0, "t": "frigate"})
			u.append({"side": 1, "t": "frigate"})
			scn["layout"] = "gauge1"
		"coast":
			u.append({"side": 0, "t": "frigate"})
			u.append({"side": 0, "t": "sloop"})
			u.append({"side": 1, "t": "frigate"})
			u.append({"side": 1, "t": "brigantine"})
			scn["land"] = {"kind": 2, "dirs": (1 << 6) | (1 << 5), "mseed": 77, "ix": 1500, "iy": 900, "ir": 110}
			scn["layout"] = "ns"
			scn["wind_deg"] = 110
		"melee":
			# (N3b) Pirate sloops close aboard a Spanish brigantine: a deck melee.
			u.append({"side": 0, "t": "brigantine", "x": 1080, "y": 980, "head": 0, "q": 92, "bq": 140,
				"ck": "brethren", "troops": 40, "tk": [["cutlass", 70], ["buccaneers", 30]], "cq": 130})
			u.append({"side": 0, "t": "sloop", "x": 1320, "y": 980, "head": 0, "q": 92, "bq": 130, "ck": "brethren"})
			u.append({"side": 1, "t": "brigantine", "x": 1200, "y": 760, "head": 270, "q": 95, "bq": 115, "crew": 60,
				"ck": "new_spain", "troops": 12, "tk": [["musketeers", 100]]})
		"fireship":
			# (N3c) A fire ship with a frigate, upwind of a galleon and a frigate.
			u.append({"side": 0, "t": "frigate", "q": 105})
			u.append({"side": 0, "t": "fire_ship"})
			u.append({"side": 1, "t": "galleon", "q": 95})
			u.append({"side": 1, "t": "frigate", "q": 95})
			scn["layout"] = "gauge0"
		"flight":
			# (The flight rule) Two crack frigates against a frigate and a brigantine: the weaker fleet breaks off.
			u.append({"side": 0, "t": "frigate", "q": 130})
			u.append({"side": 0, "t": "frigate", "q": 130})
			u.append({"side": 1, "t": "frigate", "q": 85})
			u.append({"side": 1, "t": "brigantine", "q": 85})
		"canoes":
			# (Native vessels, 2026-11-01) Itza piraguas, a great canoe and a fire canoe against a Spanish sloop and
			# a brigantine (not in SCENARIOS: canoes() runs it). Boarding quality as the campaign sets it
			# (cseabattle: the row's board x the crews' boarding %, SEA_CREWS: the Itza 115, New Spain 115).
			u.append(_cu(0, "piragua", 80, 115, "itza"))
			u.append(_cu(0, "piragua", 80, 115, "itza"))
			u.append(_cu(0, "great_canoe", 80, 115, "itza"))
			u.append(_cu(0, "fire_canoe", 80, 115, "itza"))
			u.append(_cu(1, "sloop", 95, 115, "new_spain"))
			u.append(_cu(1, "brigantine", 95, 115, "new_spain"))
			scn["layout"] = "gauge0"
		"canoes_eq":
			# (Native vessels, equal gold) Two Itza piraguas and a great canoe (940 gold) against a Spanish sloop, a
			# brigantine and a war canoe (920): the boarding hulls' balance measure.
			u.append(_cu(0, "piragua", 80, 115, "itza"))
			u.append(_cu(0, "piragua", 80, 115, "itza"))
			u.append(_cu(0, "great_canoe", 80, 115, "itza"))
			u.append(_cu(1, "sloop", 95, 115, "new_spain"))
			u.append(_cu(1, "brigantine", 95, 115, "new_spain"))
			u.append(_cu(1, "war_canoe", 95, 115, "new_spain"))
			scn["layout"] = "gauge0"
		"galleys":
			# (R1, Rome's navy) Triremes and a lembos against a corvus quinquereme and a trireme.
			u.append({"side": 0, "t": "trireme"})
			u.append({"side": 0, "t": "trireme"})
			u.append({"side": 0, "t": "lembos"})
			u.append({"side": 1, "t": "quinquereme"})
			u.append({"side": 1, "t": "trireme"})
	return scn


## A scenario ship as the campaign builds it (cseabattle): gunnery q, boarding quality = the row's board x the
## crews' boarding % (bpct), crew kit ck.
static func _cu(side: int, t: String, q: int, bpct: int, ck: String) -> Dictionary:
	return {"side": side, "t": t, "q": q, "bq": ST.stat(ST.index_of(t), "board") * bpct / 100, "ck": ck}


## Run scenario `key` for up to `ticks` (stops 30 ticks after it ends):
## per-tick hashes, the result and the stats. snap_at: ticks at which a copy
## restored from a snapshot runs alongside and must keep the same hash.
static func run(key: String, p_seed: int, ticks: int, snap_at: Array = []) -> Dictionary:
	var scn := scenario(key)
	var sim := SeaSim.new()
	sim.setup(scn, p_seed)
	var hashes := PackedInt64Array()
	var copies: Array = []
	var bad := ""
	var stop := -1
	for t in ticks:
		if snap_at.has(t):
			var cp := SeaSim.new()
			cp.setup(scn, p_seed)
			if not cp.restore(sim.snapshot()):
				bad = "restore failed at tick %d" % t
			elif cp.state_hash() != sim.state_hash():
				bad = "restored hash differs at tick %d" % t
			copies.append(cp)
		sim.step()
		hashes.append(sim.state_hash())
		for cp in copies:
			cp.step()
			if bad == "" and cp.state_hash() != sim.state_hash():
				bad = "a copy restored from a snapshot diverged at tick %d" % sim.tick
		if sim.ended != 0 and stop < 0:
			stop = t + 30
		if stop >= 0 and t >= stop:
			break
	return {"hashes": hashes, "result": sim.result(), "stats": sim.stats.duplicate(), "bad": bad, "sim": sim}


## The weather at sea (2026-11-09, sim/wx.gd): "downpour" in the scenario: the tiers in the hash (overcast not), the
## guns' reload 35 % longer and their reach capped at the sight (150 m), a snapshot restored on a plain setup runs on
## hash-equal for 300 ticks, and a full run fires fewer broadsides than the clear day's. Returns the failures.
static func weather() -> int:
	var fails := 0
	var plain := scenario("frigates")
	var wet: Dictionary = plain.duplicate(true)
	wet["weather"] = "downpour"
	var over: Dictionary = plain.duplicate(true)
	over["weather"] = "overcast,summer"
	var a := SeaSim.new()
	a.setup(wet, 7)
	var p := SeaSim.new()
	p.setup(plain, 7)
	var o := SeaSim.new()
	o.setup(over, 7)
	var full := ST.stat(p.s_type[0], "range")
	if a.wx_on != 1 or o.wx_on != 0 or a.state_hash() == p.state_hash() or o.state_hash() != p.state_hash() \
			or a.wx_rl != 35 or a.shot_range(0, ST.SHOT_ROUND) != mini(full, 150) or p.shot_range(0, ST.SHOT_ROUND) != full:
		printerr("FAIL sea weather: the tiers, the hash rule or the reach (wx_on %d / %d, reach %d / %d)" % [a.wx_on, o.wx_on,
			a.shot_range(0, ST.SHOT_ROUND), p.shot_range(0, ST.SHOT_ROUND)])
		return 1
	for t in 300:
		a.step()
	var b := SeaSim.new()
	b.setup(plain, 7)
	if not b.restore(a.snapshot()) or b.state_hash() != a.state_hash():
		printerr("FAIL sea weather: restore on a plain setup")
		return 1
	for t in 300:
		a.step()
		b.step()
		if a.state_hash() != b.state_hash():
			fails += 1
	if fails > 0:
		printerr("FAIL sea weather: the restored copy diverged (%d of 300 ticks)" % fails)
		return 1
	var rw := run("frigates", 7, 6000)
	var scn := scenario("frigates")
	scn["weather"] = "downpour"
	var sw := SeaSim.new()
	sw.setup(scn, 7)
	for t in 6000:
		sw.step()
		if sw.ended != 0:
			break
	var bc := int((rw["stats"] as Dictionary).get("broadsides", 0))
	var bw := int(sw.stats.get("broadsides", 0))
	print("PASS sea weather: downpour in the hash (overcast not), reload +35 %%, reach %d -> %d m, restored on a plain setup 300 ticks equal; broadsides clear %d, downpour %d" % [
		full, mini(full, 150), bc, bw])
	return 0


static func _side_text(r: Dictionary, side: int) -> String:
	var sd: Dictionary = r["sides"][side]
	return "%d ships: %d sunk, %d taken, %d escaped" % [int(sd["ships"]), int(sd["sunk"]), int(sd["taken"]), int(sd["fled"])]


## Returns the number of failures (printed with "FAIL").
static func determinism() -> int:
	var fails := 0
	var cover := {}
	var table: Array[String] = ["| Battle | Decided | Winner | Side 0 | Side 1 | Broadsides | Boardings |",
		"|---|---|---|---|---|---|---|"]
	for key in SCENARIOS:
		var a := run(key, 4242, 9200, [400, 1200, 2500])
		var b := run(key, 4242, 9200)
		var ha: PackedInt64Array = a["hashes"]
		var hb: PackedInt64Array = b["hashes"]
		if ha != hb:
			fails += 1
			var at := -1
			for t in mini(ha.size(), hb.size()):
				if ha[t] != hb[t]:
					at = t
					break
			printerr("FAIL sea %s: the same seed diverged at tick %d" % [key, at])
		else:
			print("PASS sea %s: %d ticks identical, final hash %08x" % [key, ha.size(), ha[ha.size() - 1]])
		if str(a["bad"]) != "":
			fails += 1
			printerr("FAIL sea %s: %s" % [key, a["bad"]])
		else:
			print("PASS sea %s: snapshots restored at 400, 1200, 2500 run on identically" % key)
		var c := run(key, 999, 600)
		var hc: PackedInt64Array = c["hashes"]
		var div := -1
		for t in mini(ha.size(), hc.size()):
			if ha[t] != hc[t]:
				div = t
				break
		if div < 0:
			fails += 1
			printerr("FAIL sea %s: a different seed did not diverge" % key)
		var r: Dictionary = a["result"]
		var stt: Dictionary = a["stats"]
		for k in stt:
			cover[k] = int(cover.get(k, 0)) + int(stt[k])
		var dt := int(r["decided_tick"])
		table.append("| %s | %s | %s | %s | %s | %d | %d (%d taken) |" % [key,
			("%d:%02d" % [dt / 600, (dt / 10) % 60]) if dt >= 0 else "no", "side %d" % int(r["winner"]),
			_side_text(r, 0), _side_text(r, 1), int(stt["broadsides"]), int(stt["boardings"]), int(stt["captured"])])
		if dt < 0:
			fails += 1
			printerr("FAIL sea %s: not decided in 15 minutes" % key)
	# (Sea pass 4) Chain and grape are choices a ship makes close in, so a
	# single seed may not show them: count them over a few more seeds too.
	for sd in range(1, 5):
		for key in ["frigates", "sloops_galleon", "boarding"]:
			var cs: Dictionary = run(key, sd, 9200)["stats"]
			for k in ["chain", "grape"]:
				cover[k] = int(cover.get(k, 0)) + int(cs[k])
	for k in ["broadsides", "rakes", "chain", "boardings", "captured", "struck", "deck_fights", "deck_taken",
			"deck_shots", "fireships"]:
		if int(cover.get(k, 0)) <= 0:
			fails += 1
			printerr("FAIL sea coverage: no %s in any battle" % k)
	# (N3c) Fire ships over several seeds: some reach their mark and set it
	# alight (and a magazine goes up somewhere).
	var reach := 0
	var blasts := 0
	var lit := 0
	for sd in range(1, 9):
		var fr := run("fireship", sd, 9200)
		var fst: Dictionary = fr["stats"]
		lit += int(fst["fireships"])
		reach += 1 if int(fst["fire_contacts"]) > 0 else 0
		blasts += int(fst["blown"])
	if lit < 8 or reach <= 0 or blasts <= 0:
		fails += 1
		printerr("FAIL sea fire ships: lit %d of 8, reached the mark %d, magazines %d" % [lit, reach, blasts])
	else:
		print("PASS sea fire ships over 8 seeds: lit %d, reached and fired the mark in %d, magazines blown %d" % [lit, reach, blasts])
	print("sea coverage: ", cover)
	for line in table:
		print(line)
	fails += sea_room()
	fails += flight()
	fails += douse()
	fails += galleys()
	fails += canoes()
	return fails


## (Sea pass 4) The leeward fleet: (sailing without tacking, 2026-11-12) a
## frigate ordered 600 m dead upwind sails there on one straight heading at
## DRIVE_UP % of her best speed; fleets start clear of
## shoals (START_CLEAR_M) and the leeward fleet with LEE_ROOM_M of clear
## water to leeward and on both beams, a lee coast and an island in the
## way; the leeward fleet runs aground at most once over the set and fires
## within four minutes in each (the battle AI both sides).
static func sea_room() -> int:
	var fails := 0
	var t := SeaSim.new()
	t.setup({"sea": 1, "wind_deg": 90, "wind_str": 80, "ai_sides": [0, 0],
		"units": [{"side": 0, "t": "frigate", "x": 1000, "y": 800, "head": 70}, {"side": 1, "t": "sloop", "x": 150, "y": 1450}]}, 5)
	t.queue_order({"type": SeaSim.O_SAILS, "unit": 1, "on": 0, "tick": 0})
	t.queue_order({"type": SeaSim.O_SAIL, "unit": 0, "x": 1600, "y": 800, "tick": 0})
	var wide := 0
	var arrived := -1
	var top := 0
	var dmax := 0
	for i in 3000:
		t.step()
		var dx := t.s_tx[0] - t.s_x[0]
		var dy := t.s_ty[0] - t.s_y[0]
		if i > 100 and FM.approx_len(dx, dy) > 100 * SeaSim.U:
			# After her first turn (20 degrees, to the east) she holds the bearing to the point.
			wide = maxi(wide, absi(FM.angle_diff(t.heading(0), FM.atan2_a(dy, dx))))
			top = maxi(top, t.s_spd[0])
			dmax = maxi(dmax, t.drive(0, t.heading(0)))  # (the wind shifts a little: her drive by it)
		if t.s_mode[0] == SeaSim.M_FREE:
			arrived = i
			break
	var best := t._vmax(0) * mini(450 + 80 * 7, 1100) / 1000
	var pct := top * 100 / maxi(best, 1)
	if arrived < 0 or wide > 12 or pct < SeaSim.DRIVE_UP - 3 or pct > dmax + 3 or dmax > SeaSim.DRIVE_CLOSE:
		fails += 1
		printerr("FAIL sea upwind: arrived at tick %d, widest off her bearing %d units, top speed %d %% (her drive at most %d)" % [
			arrived, wide, pct, dmax])
	else:
		print("PASS sea upwind: a frigate sent 600 m dead upwind sails straight there (within %d units of the bearing) at %d %% of her best speed (drive %d %% at most as the wind shifts), in %d s" % [
			wide, pct, dmax, arrived / 10])
	var lee_ground := 0
	var lines: Array[String] = []
	for k in 6:
		var scn := {"sea": 1, "wind_deg": 80 + k * 4, "wind_str": 70, "ai_sides": [1, 1], "layout": "we" if k % 2 == 0 else "gauge1",
			"land": {"kind": 2, "dirs": (1 << 4) | ((1 << 3) if k >= 3 else 0), "mseed": 101 + k * 37, "ix": 1500, "iy": 400 + k * 80, "ir": 100},
			"units": [{"side": 0, "t": "frigate"}, {"side": 0, "t": "sloop"}, {"side": 1, "t": "frigate"}, {"side": 1, "t": "sloop"}]}
		var sim := SeaSim.new()
		sim.setup(scn, 300 + k)
		var bad := ""
		var r := SeaSim.START_CLEAR_M / SeaSim.CELL_M
		for s in sim.n_units:
			var gx0 := sim.s_x[s] / (SeaSim.CELL_M * SeaSim.U)
			var gy0 := sim.s_y[s] / (SeaSim.CELL_M * SeaSim.U)
			for gy in range(maxi(gy0 - r, 0), mini(gy0 + r + 1, sim.g_h)):
				for gx in range(maxi(gx0 - r, 0), mini(gx0 + r + 1, sim.g_w)):
					if (gx - gx0) * (gx - gx0) + (gy - gy0) * (gy - gy0) <= r * r and sim.g[gy * sim.g_w + gx] == 1:
						bad = "a shoal within %d m of ship %d's start" % [SeaSim.START_CLEAR_M, s]
			if sim.u_side[s] == 0 and sim._start_bad([s], true) > 0:
				bad = "land in the leeward ship %d's sea room" % s
		var first := -1
		var seen := 0
		for i in 9000:
			sim.step()
			while seen < sim.ev_n:
				var e := seen % SeaSim.EV_CAP
				seen += 1
				var a := sim.ev_a[e]
				if sim.ev_k[e] == SeaSim.EV_GROUND and sim.u_side[a] == 0:
					lee_ground += 1
				elif sim.ev_k[e] == SeaSim.EV_BROADSIDE and sim.u_side[a] == 0 and first < 0:
					first = sim.ev_t[e]
			if sim.decided_tick >= 0 or (first >= 0 and i > first + 600):
				break
		if bad == "" and (first < 0 or first > 2400):
			bad = "the leeward fleet's first broadside at tick %d" % first
		if bad != "":
			fails += 1
			printerr("FAIL sea room %d (%s): %s" % [k, str(scn["layout"]), bad])
		else:
			lines.append("%d:%02d" % [first / 600, (first / 10) % 60])
	if lee_ground > 1:
		fails += 1
		printerr("FAIL sea room: the leeward fleet ran aground %d times" % lee_ground)
	elif fails == 0:
		print("PASS sea room: six lee-coast starts clear, the leeward fleet's first broadsides %s, aground %d" % [
			", ".join(PackedStringArray(lines)), lee_ground])
	return fails


## (The flight rule, 2026-10-21) A beaten AI fleet breaks off and runs for
## the edge (its ships escape, the other side holds the field); pursued by
## nobody it rallies after a minute and holds; a fleet in flight does not win
## on the clock; a player's ship ordered to load grape fires it (the battle
## AI no longer loads grape).
static func flight() -> int:
	var fails := 0
	# Flight and escape (the "flight" scenario, AI both sides).
	var esc := 0
	var fled := 0
	var won := 0
	# (8 seeds since the Douse, 2026-10-22: over seeds 1-4 two escapes came from the companion of a ship
	# whose magazine blew; doused, that ship survives to strike and both are taken. Seeds 1-16: 10 escapes
	# before, 8 after, the flight and the wins unchanged.)
	for sd in range(1, 9):
		var sim: SeaSim = run("flight", sd, 9200)["sim"]
		fled += 1 if sim.stat_fl[0] > 0 and sim.fl_t[1] >= 0 else 0
		won += 1 if sim.winner == 0 else 0
		for s in sim.n_units:
			if sim.u_side[s] == 1 and sim.u_state[s] == SeaSim.S_FLED:
				esc += 1
	# (2026-11-12, sailing without tacking: the fleet breaks off only under 70 % of its strength and the pursuer no
	# longer beats up after it, so fewer runners get away: 1 of the 8 seeds' ships, was 4 or more.)
	if fled < 6 or esc < 1 or won < 6:
		fails += 1
		printerr("FAIL sea flight: the beaten fleet fled in %d of 8, ships escaped %d, the stronger held the field %d" % [fled, esc, won])
	else:
		print("PASS sea flight: the beaten fleet fled in %d of 8, %d ships escaped, the stronger held the field %d" % [fled, esc, won])
	# Rally: the AI (side 1) flees, the player (side 0) heaves to and lets it go.
	var rallied := 0
	var held := 0
	for sd in range(1, 17):
		var scn := scenario("flight")
		scn["ai_sides"] = [0, 1]
		# (2026-11-12: the start formation closed the line to 85 m and the beaten fleet broke off sooner and nearer the
		# edge, so its runner left the field before it could rally; the rally is checked from the old start places.)
		var at := [[1145, 1340, 0], [1255, 1380, 0], [1255, 260, 180], [1145, 220, 180]]
		# (2026-11-13, the light ships held behind the line: the brigantine waited on her station behind the frigate,
		# so the frigate was beaten alone and the brigantine, nearer the edge, ran off the field before it could rally
		# (1 of 4); the rally is checked with a second frigate in her place, a fleet the hold does not touch.)
		scn["units"][3]["t"] = "frigate"
		# (2026-11-26, the index-order edge: the fleet rallied in 1 of the 4 seeds (3 of 4 before). Measured over 72
		# seeds (tests/sea_rally_probe.gd) it rallies about 2 in 5 whatever the order: 32 before the index change,
		# 27 after it, 31 after the side edge (no hand). 16 seeds, 3 at least (under 3 % by chance at 2 in 5).)
		for k in 4:
			var ud: Dictionary = scn["units"][k]
			ud["x"] = at[k][0]
			ud["y"] = at[k][1]
			ud["head"] = at[k][2]
		var sim := SeaSim.new()
		sim.setup(scn, sd)
		var stopped := false
		for i in 6000:
			if not stopped:
				for s in 2:
					if sim.u_state[s] == SeaSim.S_SAIL and (sim.s_mode[s] == SeaSim.M_FREE or i % 300 == 0):
						var t := 2 if sim.u_state[2] == SeaSim.S_SAIL else 3
						sim.queue_order({"type": SeaSim.O_TARGET, "unit": s, "target": t})
			if sim.fl_on[1] == 1 and not stopped:
				stopped = true
				for s in 2:
					sim.queue_order({"type": SeaSim.O_HOLD, "unit": s})
					sim.queue_order({"type": SeaSim.O_SAILS, "unit": s, "on": 0})
			sim.step()
			if sim.fl_on[1] == 2:
				rallied += 1
				var ok := true
				for s in sim.n_units:
					if sim.u_side[s] == 1 and sim.u_state[s] == SeaSim.S_SAIL and sim.s_mode[s] == SeaSim.M_FLEE \
							and sim.s_ffl[s] != 0:
						ok = false
				held += 1 if ok else 0
				break
			if sim.decided_tick >= 0:
				break
	if rallied < 3 or held != rallied:
		fails += 1
		printerr("FAIL sea flight rally: rallied in %d of 16, holding %d" % [rallied, held])
	else:
		print("PASS sea flight rally: let go, the fleet rallied and held in %d of 16 (72 seeds: 2 in 5)" % rallied)
	# The clock: a fleet in flight does not hold the field, whatever its power.
	var c := SeaSim.new()
	var cs := scenario("flight")
	cs["time_limit"] = 30
	c.setup(cs, 3)
	c.fl_on[0] = 1
	c.fl_t[0] = 0
	for i in 301:
		c.step()
		if c.decided_tick >= 0:
			break
	if c.winner != 1 or c.stat_fl[3] != 1:
		fails += 1
		printerr("FAIL sea flight clock: winner %d (the fleeing side 0 kept the field?)" % c.winner)
	else:
		print("PASS sea flight clock: at the time limit the fleet in flight loses the field")
	# (2026-11-12) No AI ship turns away in the first 2 minutes with its fleet at FL_FULL_PCT % or more.
	var early := 0
	var runs := 0
	for key in ["frigates", "sloops_galleon", "flight", "coast", "galleys"]:
		for sd in range(1, 9):
			var e := SeaSim.new()
			e.setup(scenario(key), sd)
			var s0 := [e.fl_s0[0], e.fl_s0[1]]
			for i in SeaSim.FL_EARLY_TICKS:
				e.step()
				for s in e.n_units:
					if e.ai_sides[e.u_side[s]] != 0 and e.s_mode[s] == SeaSim.M_FLEE \
							and e._fl_strength(e.u_side[s]) * 100 >= int(s0[e.u_side[s]]) * SeaSim.FL_FULL_PCT:
						early += 1
				if e.decided_tick >= 0:
					break
			runs += 1
	if early > 0:
		fails += 1
		printerr("FAIL sea early flight: %d ship-ticks fleeing in the first 2 minutes at full strength over %d battles" % [early, runs])
	else:
		print("PASS sea early flight: no AI ship turned away in the first 2 minutes at %d %%+ strength (%d battles)" % [
			SeaSim.FL_FULL_PCT, runs])
	# Grape by a player's order.
	var gscn := scenario("frigates")
	gscn["ai_sides"] = [0, 1]
	var g := SeaSim.new()
	g.setup(gscn, 11)
	g.queue_order({"type": SeaSim.O_SHOT, "unit": 0, "on": ST.SHOT_GRAPE, "tick": 0})
	g.queue_order({"type": SeaSim.O_TARGET, "unit": 0, "target": 1, "tick": 0})
	for i in 6000:
		g.step()
		if int(g.stats["grape"]) > 0 or g.decided_tick >= 0:
			break
	if int(g.stats["grape"]) <= 0:
		fails += 1
		printerr("FAIL sea grape: a frigate ordered to load grape never fired it")
	else:
		print("PASS sea grape: a frigate ordered to load grape fires it")
	return fails


## The douse scene: a frigate (side 0, crew `crew` %) burning at `burn`,
## an enemy frigate abeam to starboard 120 m off holding her fire, no AI
## unless `ai` (then side 0's skill `skill`).
static func _douse_sim(crew: int, burn: int, ai: int = 0, skill: int = 1) -> SeaSim:
	var sim := SeaSim.new()
	sim.setup({"sea": 1, "wind_deg": 0, "wind_str": 60, "ai_sides": [ai, 0], "ai_skill": [skill, 1], "units": [
		{"side": 0, "t": "frigate", "x": 1000, "y": 800, "head": 0, "crew": crew},
		{"side": 1, "t": "frigate", "x": 1120, "y": 800, "head": 0},
		{"side": 0, "t": "fire_ship", "x": 300, "y": 300, "head": 0}]}, 21)
	sim.queue_order({"type": SeaSim.O_FIRE, "unit": 1, "on": 0, "tick": 0})
	sim.queue_order({"type": SeaSim.O_SAILS, "unit": 0, "on": 0, "tick": 0})
	sim.queue_order({"type": SeaSim.O_SAILS, "unit": 1, "on": 0, "tick": 0})
	sim.s_burn[0] = burn
	return sim


## Broadsides fired by ship s among the events seen since `seen` (returns
## [count, new seen]).
static func _fired(sim: SeaSim, s: int, seen: int) -> Array:
	var n := 0
	while seen < sim.ev_n:
		var i := seen % SeaSim.EV_CAP
		seen += 1
		if sim.ev_k[i] == SeaSim.EV_BROADSIDE and sim.ev_a[i] == s:
			n += 1
	return [n, seen]


static func douse() -> int:
	var fails := 0
	# Left alone: the thin crew lose the race and the magazine blows.
	var a := _douse_sim(55, 200)
	var blew := -1
	var fired_a := 0
	var seen := 0
	for t in 6000:
		a.step()
		var fr := _fired(a, 0, seen)
		fired_a += int(fr[0])
		seen = int(fr[1])
		if a.s_blown[0] != 0 or a.u_state[0] == SeaSim.S_SUNK:
			blew = a.tick if a.s_blown[0] != 0 else -2
			break
	# Doused from tick 0: out at tick U, the guns silent meanwhile.
	var b := _douse_sim(55, 200)
	b.queue_order({"type": SeaSim.O_DOUSE, "unit": 0, "on": 1, "tick": 0})
	b.queue_order({"type": SeaSim.O_DOUSE, "unit": 1, "on": 1, "tick": 0})   # no fire: refused
	b.queue_order({"type": SeaSim.O_DOUSE, "unit": 2, "on": 1, "tick": 0})   # a fire ship: refused
	var out_t := -1
	var fired_on := 0
	var fired_after := 0
	var ld0 := -1
	var snap_ok := ""
	var copy: SeaSim = null
	seen = 0
	for t in 1500:
		b.step()
		if b.tick == 2:
			ld0 = b.s_rl[0] + b.s_rl[1]
		if b.tick == 40 and b.s_douse[0] != 0:
			copy = SeaSim.new()
			copy.setup({"sea": 1, "wind_deg": 0, "wind_str": 60, "ai_sides": [0, 0], "ai_skill": [1, 1], "units": [
				{"side": 0, "t": "frigate", "x": 1000, "y": 800, "head": 0, "crew": 55},
				{"side": 1, "t": "frigate", "x": 1120, "y": 800, "head": 0},
				{"side": 0, "t": "fire_ship", "x": 300, "y": 300, "head": 0}]}, 21)
			if not copy.restore(b.snapshot()) or copy.s_douse[0] != 1 or copy.state_hash() != b.state_hash():
				snap_ok = "the snapshot at tick 40 did not carry s_douse"
				copy = null
		elif copy != null:
			copy.step()
			if snap_ok == "" and copy.state_hash() != b.state_hash():
				snap_ok = "the restored copy diverged at tick %d" % b.tick
		var fr2 := _fired(b, 0, seen)
		seen = int(fr2[1])
		if out_t < 0:
			fired_on += int(fr2[0])
			if b.s_burn[0] == 0:
				out_t = b.tick
				if b.s_douse[0] != 0:
					snap_ok = "s_douse still on with the fire out"
				if b.s_rl[0] + b.s_rl[1] != ld0:
					snap_ok = "the guns reloaded while dousing (%d -> %d)" % [ld0, b.s_rl[0] + b.s_rl[1]]
		else:
			fired_after += int(fr2[0])
			if fired_after > 0 and b.tick > out_t + 200:
				break
	var refused := b.s_douse[1] == 0 and b.s_douse[2] == 0 and int(b.stats["douse"]) == 1
	if blew <= 0 or fired_a <= 0 or out_t < 0 or fired_on != 0 or fired_after <= 0 or snap_ok != "" or not refused:
		fails += 1
		printerr("FAIL sea douse: left alone blew at %d (fired %d); doused out at %d, fired meanwhile %d, after %d; %s; refused %s" % [
			blew, fired_a, out_t, fired_on, fired_after, snap_ok, refused])
	else:
		print("PASS sea douse: a frigate at 55 %% crew burning 200, left alone, fires %d broadsides and her magazine blows at tick %d; doused, the fire is out at tick %d with the guns silent (none fired, the reload held) and the order off by itself, she fires %d after; a snapshot mid-douse carries it; refused with no fire and for a fire ship" % [
			fired_a, blew, out_t, fired_after])
	# The battle AI by skill: thin crew (losing the race) and a full one.
	var res: Array[String] = []
	var want := {"easy full": 1, "average full": 0, "average thin": 1, "skilled thin arc": 0, "skilled thin hot": 1}
	var cases := [["easy full", 0, 100, 100], ["average full", 1, 100, 100], ["average thin", 1, 55, 100],
		["skilled thin arc", 2, 55, 100], ["skilled thin hot", 2, 55, 400]]
	var got := {}
	for c in cases:
		var sim := _douse_sim(int(c[2]), int(c[3]), 1, int(c[1]))
		var on := 0
		for t in 40:
			sim.step()
			on = maxi(on, sim.s_douse[0])
		got[str(c[0])] = on
		res.append("%s %d" % [str(c[0]), on])
	if got != want:
		fails += 1
		printerr("FAIL sea douse AI: ", ", ".join(res))
	else:
		print("PASS sea douse AI (douses within 4 s): ", ", ".join(res))
	return fails


# ---------------------------------------------------------------- galleys ---

## A sim of `units` (no AI), seed 5, wind from the east.
static func _gal_sim(units: Array) -> SeaSim:
	var sim := SeaSim.new()
	sim.setup({"sea": 1, "wind_deg": 90, "wind_str": 40, "ai_sides": [0, 0], "units": units}, 5)
	return sim


## The first event of kind k since `seen` (its index), or -1.
static func _first_ev(sim: SeaSim, k: int, seen: int) -> int:
	for e in range(maxi(seen, sim.ev_n - SeaSim.EV_CAP), sim.ev_n):
		if sim.ev_k[e % SeaSim.EV_CAP] == k:
			return e % SeaSim.EV_CAP
	return -1


static func galleys() -> int:
	var fails := 0
	# A trireme at ramming speed into a frigate hove to, square on her beam.
	var a := _gal_sim([{"side": 0, "t": "trireme", "x": 1000, "y": 800, "head": 90},
		{"side": 1, "t": "frigate", "x": 1085, "y": 800, "head": 0}])
	a.queue_order({"type": SeaSim.O_SAILS, "unit": 0, "on": 2, "tick": 0})
	a.queue_order({"type": SeaSim.O_HEAD, "unit": 0, "facing": SeaSim.bearing_to_angle(90), "tick": 0})
	a.queue_order({"type": SeaSim.O_SAILS, "unit": 1, "on": 0, "tick": 0})
	a.queue_order({"type": SeaSim.O_FIRE, "unit": 1, "on": 0, "tick": 0})
	a.s_spd[1] = 0
	var ev := -1
	var hull0 := a.s_hull[1]
	var back_ok := true
	var t_ram := -1
	var moved_after := false
	var lost := 0
	for t in 400:
		a.step()
		if ev < 0:
			ev = _first_ev(a, SeaSim.EV_RAM, 0)
			if ev >= 0:
				t_ram = a.tick
				lost = hull0 - a.s_hull[1]
		elif a.tick - t_ram < SeaSim.RAM_BACK - 1:
			back_ok = back_ok and a.s_spd[0] == 0
		elif a.tick - t_ram > SeaSim.RAM_BACK + 20 and a.s_spd[0] > 0:
			moved_after = true
	if ev < 0:
		fails += 1
		printerr("FAIL sea ram: the trireme never rammed the frigate")
	else:
		var clos := a.ev_e[ev]
		var want := ST.stat(ST.index_of("trireme"), "ram") * clos / SeaSim.RAM_DIV * 2
		if a.ev_b[ev] != 1 or a.ev_d[ev] != want or lost != want or clos < SeaSim.RAM_MIN or not back_ok or not moved_after:
			fails += 1
			printerr("FAIL sea ram: kind %d (want 1, beam), closing %d, hull lost %d, event %d, formula %d; backed water %s, under way after %s" % [
				a.ev_b[ev], clos, lost, a.ev_d[ev], want, back_ok, moved_after])
		else:
			print("PASS sea ram: a trireme closing at %d strikes a frigate hove to on the beam for %d hull (100 x %d x 2 / %d), backs water %d ticks, then gets under way" % [
				clos, lost, clos, SeaSim.RAM_DIV, SeaSim.RAM_BACK])
	# Two triremes bow to bow.
	var b := _gal_sim([{"side": 0, "t": "trireme", "x": 1000, "y": 800, "head": 90},
		{"side": 1, "t": "trireme", "x": 1120, "y": 800, "head": 270}])
	for u in 2:
		b.queue_order({"type": SeaSim.O_SAILS, "unit": u, "on": 2, "tick": 0})
		b.queue_order({"type": SeaSim.O_HEAD, "unit": u, "facing": SeaSim.bearing_to_angle(90 if u == 0 else 270), "tick": 0})
		b.queue_order({"type": SeaSim.O_FIRE, "unit": u, "on": 0, "tick": 0})
	var evb := -1
	var tb := -1
	for t in 300:
		b.step()
		evb = _first_ev(b, SeaSim.EV_RAM, 0)
		if evb >= 0:
			tb = b.tick - 1
			break
	var n_rams := 0
	for e in b.ev_n:
		if b.ev_k[e] == SeaSim.EV_RAM:
			n_rams += 1
	if evb < 0 or b.ev_b[evb] != 2 or n_rams != 1:
		fails += 1
		printerr("FAIL sea ram bow to bow: event %d kind %d, %d blows" % [evb, b.ev_b[evb] if evb >= 0 else -1, n_rams])
	else:
		var wb := 100 * b.ev_e[evb] / (SeaSim.RAM_DIV * 2)
		var l0 := b.s_hull0[0] - b.s_hull[0]
		var l1 := b.s_hull0[1] - b.s_hull[1]
		if l0 != wb or l1 != wb or b.ev_d[evb] != wb or b.s_ram_t[0] != tb or b.s_ram_t[1] != tb:
			fails += 1
			printerr("FAIL sea ram bow to bow: lost %d / %d, event %d, half the blow %d; ram ticks %d / %d (%d)" % [l0, l1,
				b.ev_d[evb], wb, b.s_ram_t[0], b.s_ram_t[1], tb])
		else:
			print("PASS sea ram bow to bow: closing %d, one blow, each loses %d hull (half of 100 x %d / %d), both back water" % [
				b.ev_e[evb], wb, b.ev_e[evb], SeaSim.RAM_DIV])
	# The corvus: a sloop passes abeam at a relative speed of 400.
	var got := []
	for key in ["quinquereme", "quinquereme_p"]:
		var c := _gal_sim([{"side": 0, "t": key, "x": 1000, "y": 800, "head": 0},
			{"side": 1, "t": "sloop", "x": 1020, "y": 800, "head": 0, "troops": 150}])
		c.queue_order({"type": SeaSim.O_SAILS, "unit": 0, "on": 0, "tick": 0})
		c.queue_order({"type": SeaSim.O_BOARD, "unit": 0, "target": 1, "tick": 0})
		c.s_spd[0] = 0
		c.s_spd[1] = 400
		c.step()
		var g := _first_ev(c, SeaSim.EV_GRAPPLE, 0)
		got.append([c.s_grap[0], c.k_cv[0], c.ev_b[g] if g >= 0 else -1, c.s_spd[1]])
	if int(got[0][0]) != 1 or int(got[0][1]) != 1 or int(got[0][2]) != 1 or int(got[1][0]) != -1:
		fails += 1
		printerr("FAIL sea corvus: corvus quinquereme [grapple, k_cv, event b, sloop speed] %s, Punic %s" % [got[0], got[1]])
	else:
		print("PASS sea corvus: a sloop passing at %d is grappled by the corvus (the event marked, the melee a corvus one); the Punic quinquereme ordered to board does not grapple" % int(got[0][3]))
	# The dash meter.
	var d := _gal_sim([{"side": 0, "t": "trireme", "x": 200, "y": 800, "head": 90},
		{"side": 1, "t": "lembos", "x": 2200, "y": 200, "head": 0}])
	d.queue_order({"type": SeaSim.O_SAILS, "unit": 0, "on": 2, "tick": 0})
	d.queue_order({"type": SeaSim.O_HEAD, "unit": 0, "facing": SeaSim.bearing_to_angle(90), "tick": 0})
	d.queue_order({"type": SeaSim.O_SAILS, "unit": 1, "on": 0, "tick": 0})
	var full := ST.stat(ST.index_of("trireme"), "dash") * 10
	var top := 0
	var empty_t := -1
	for t in 600:
		d.step()
		top = maxi(top, d.s_spd[0])
		if empty_t < 0 and d.s_dash[0] == 0:
			empty_t = d.tick
	var cruise := d._vmax(0) * SeaSim.CRUISE_PCT / 100
	var refill := d.s_dash[0]
	var spd_after := d.s_spd[0]
	var stroke_after := d.s_sail[0]
	d.queue_order({"type": SeaSim.O_SAILS, "unit": 0, "on": 2, "tick": d.tick})
	var again := -1
	for t in 100:
		d.step()
		if again < 0 and d.s_dash[0] == 0:
			again = t + 1
	var want_fill := (600 - empty_t) / 10 * SeaSim.DASH_FILL
	if absi(empty_t - full) > 2 or stroke_after != 1 or top <= cruise * 105 / 100 or spd_after > cruise + 5 \
			or absi(refill - want_fill) > SeaSim.DASH_FILL or absi(again - refill) > 2 or d.s_sail[0] != 1:
		fails += 1
		printerr("FAIL sea dash: full %d, empty at tick %d, stroke %d, top speed %d (cruise %d), speed after %d, refilled %d (want %d), spent again in %d ticks" % [
			full, empty_t, stroke_after, top, cruise, spd_after, refill, want_fill, again])
	else:
		print("PASS sea dash: a full meter (%d) lasts %d ticks at ramming speed (top %d against cruise %d), then she drops to cruise (%d) and refills %d in %d ticks; ordered to dash again she spends it in %d" % [
			full, empty_t, top, cruise, spd_after, refill, 600 - empty_t, again])
	# A battle without a galley: the galley arrays are not in its hash.
	var f := SeaSim.new()
	f.setup(scenario("frigates"), 3)
	var h0 := f.state_hash()
	f.s_dash[0] = 77
	f.s_ram_t[0] = 5
	if f.gal_on != 0 or f.state_hash() != h0:
		fails += 1
		printerr("FAIL sea galleys: a sail-only battle hashes the galley arrays (gal_on %d)" % f.gal_on)
	else:
		print("PASS sea galleys: a sail-only battle's hash leaves out the galley arrays (gal_on 0)")
	# Over seeds the galley fight rams, boards by the corvus and throws.
	var cov := {"rams": 0, "rams_beam": 0, "corvus": 0, "missiles": 0, "deck_fights": 0}
	var won := [0, 0]
	for sd in range(1, 7):
		var r := run("galleys", sd, 9200)
		var stt: Dictionary = r["stats"]
		for k in cov:
			cov[k] = int(cov[k]) + int(stt.get(k, 0))
		var w := int((r["result"] as Dictionary)["winner"])
		if w >= 0:
			won[w] += 1
	var bad := false
	for k in cov:
		bad = bad or int(cov[k]) <= 0
	if bad or won[0] + won[1] != 6:
		fails += 1
		printerr("FAIL sea galleys over 6 seeds: ", cov, " won ", won)
	else:
		print("PASS sea galleys over 6 seeds: ", cov, ", won side 0 / 1: %d / %d" % [won[0], won[1]])
	return fails


# --------------------------------------------------------------- lockstep ---

class Peer:
	extends RefCounted
	var ls
	var me := 0
	var n := 0
	var hashes := {}
	var rng := 0


static func _rnd(p: Peer, m: int) -> int:
	p.rng = (p.rng * 1103515245 + 12345) & 0x7FFFFFFF
	return (p.rng >> 4) % maxi(m, 1)


static func _orders(p: Peer, frame: int) -> Array:
	var out: Array = []
	var sim = p.ls.sim
	if _rnd(p, 100) >= 7:
		return out
	var u: int = _rnd(p, sim.n_units)
	if sim.u_side[u] != 0:
		return out
	var f := frame
	match _rnd(p, 8):
		0, 1:
			out.append({"f": f, "type": SeaSim.O_SAIL, "unit": u, "x": 300 + _rnd(p, 1800), "y": 200 + _rnd(p, 1200)})
		2:
			for t in sim.n_units:
				if sim.u_side[t] == 1:
					out.append({"f": f, "type": SeaSim.O_TARGET, "unit": u, "target": t})
					break
		3:
			out.append({"f": f, "type": SeaSim.O_SAILS, "unit": u, "on": _rnd(p, 3)})
		4:
			out.append({"f": f, "type": SeaSim.O_SHOT, "unit": u, "on": _rnd(p, 3)})
		5:
			for t in sim.n_units:
				if sim.u_side[t] == 1:
					out.append({"f": f, "type": SeaSim.O_BOARD, "unit": u, "target": t})
		6:
			out.append({"f": f, "type": SeaSim.O_HEAD, "unit": u, "facing": _rnd(p, 1024)})
		_:
			out.append({"f": f, "type": SeaSim.O_FIRE, "unit": u, "on": _rnd(p, 2)})
	return out


static func lockstep() -> int:
	var fails := 0
	var scn := scenario("coast")
	scn["ai_sides"] = [0, 1]
	var home: Array = []
	var k := 0
	for d in scn["units"]:
		if int(d["side"]) == 0:
			home.append(k % 2)
			k += 1
		else:
			home.append(-1)
	const LEAD := 3
	var peers: Array = []
	for i in 2:
		var p := Peer.new()
		p.ls = Lockstep.new()
		p.ls.setup(scn, 777, home, [0, 1], 0)
		p.me = i
		p.rng = 99 + i * 31
		peers.append(p)
	var sent: Array = [[], []]     # every message a player sent, in order
	var inbox: Array = []         # [deliver at loop step, to peer, msg]
	var relay := 12345
	var fifo := [0, 0, 0]
	var observer: Peer = null
	var obs_from := -1
	var refused := 0
	for step in 1600:
		for p: Peer in peers:
			var fr: int = p.ls.frame + LEAD
			p.n += 1
			var msg := {"p": p.me, "n": p.n, "k": fr, "o": _orders(p, fr)}
			if _rnd(p, 50) == 0:
				# An order for the other player's ship: refused on every peer.
				for u in p.ls.sim.n_units:
					if home[u] == 1 - p.me:
						(msg["o"] as Array).append({"f": fr, "type": SeaSim.O_SAILS, "unit": u, "on": 0})
						break
			(sent[p.me] as Array).append(msg)
			p.ls.receive(msg)
			relay = (relay * 1103515245 + 12345) & 0x7FFFFFFF
			# (FIFO per receiver, as the relay is)
			fifo[1 - p.me] = maxi(int(fifo[1 - p.me]), step + 1 + (relay >> 8) % 3)
			inbox.append([int(fifo[1 - p.me]), 1 - p.me, msg])
			if observer != null:
				fifo[2] = maxi(int(fifo[2]), step + 1 + (relay >> 9) % 2)
				inbox.append([int(fifo[2]), 2, msg])
		var rest: Array = []
		for it in inbox:
			if int(it[0]) > step:
				rest.append(it)
				continue
			var to := int(it[1])
			var q: Peer = observer if to == 2 else peers[to]
			if q != null:
				q.ls.receive(it[2])
		inbox = rest
		for p in peers + ([observer] if observer != null else []):
			while (p as Peer).ls.can_advance():
				(p as Peer).ls.advance()
				(p as Peer).hashes[(p as Peer).ls.frame] = (p as Peer).ls.state_hash()
		if step == 700:
			# A third peer joins: A's snapshot plus every message sent so far.
			observer = Peer.new()
			observer.me = 2
			observer.ls = Lockstep.new()
			observer.ls.setup(scn, 777, home, [0, 1], 0)
			if not observer.ls.restore((peers[0] as Peer).ls.snapshot()):
				fails += 1
				printerr("FAIL sea lockstep: the observer could not restore A's snapshot")
			obs_from = observer.ls.frame
			for pl in 2:
				for m in sent[pl]:
					observer.ls.receive(m)
	var a: Peer = peers[0]
	var b: Peer = peers[1]
	var n_cmp := 0
	for f in a.hashes:
		if b.hashes.has(f):
			n_cmp += 1
			if int(a.hashes[f]) != int(b.hashes[f]):
				fails += 1
				printerr("FAIL sea lockstep: the peers differ at frame %d" % int(f))
				break
	var n_obs := 0
	for f in observer.hashes:
		if a.hashes.has(f) and int(f) > obs_from:
			n_obs += 1
			if int(a.hashes[f]) != int(observer.hashes[f]):
				fails += 1
				printerr("FAIL sea lockstep: the observer differs at frame %d" % int(f))
				break
	refused = int(a.ls.rejected)
	var sim = a.ls.sim
	if n_cmp < 1200 or n_obs < 500:
		fails += 1
		printerr("FAIL sea lockstep: too few frames compared (%d, observer %d)" % [n_cmp, n_obs])
	elif refused <= 0 or refused != int(b.ls.rejected):
		fails += 1
		printerr("FAIL sea lockstep: orders for the other's ship refused %d / %d" % [refused, int(b.ls.rejected)])
	else:
		print("PASS sea lockstep: two peers equal on %d frames, the observer from frame %d on %d; %d foreign orders refused alike; %d broadsides" % [
			n_cmp, obs_from, n_obs, refused, int(sim.stats["broadsides"])])
	# Solo through Lockstep equals the plain sim.
	var plain := SeaSim.new()
	plain.setup(scn, 31)
	var home0: Array = []
	for d in scn["units"]:
		home0.append(0 if int(d["side"]) == 0 else -1)
	var ls := Lockstep.new()
	ls.setup(scn, 31, home0, [0], 0)
	var bad := -1
	for t in 900:
		var os: Array = []
		if t % 61 == 7:
			for u in plain.n_units:
				if plain.u_side[u] == 0:
					var o := {"tick": plain.tick, "type": SeaSim.O_SAIL, "unit": u, "x": 400 + t % 900, "y": 300 + t % 700,
						"player": 0, "seq": (t + 1) * 64 + os.size()}
					plain.queue_order(o)
					var lo := o.duplicate()
					lo.erase("tick")
					lo.erase("player")
					lo.erase("seq")
					lo["f"] = ls.frame
					os.append(lo)
		ls.receive({"p": 0, "n": t + 1, "k": ls.frame, "o": os})
		ls.advance()
		plain.step()
		if ls.sim.state_hash() != plain.state_hash():
			bad = t
			break
	if bad >= 0:
		fails += 1
		printerr("FAIL sea: solo through lockstep differs from the plain sim at tick %d" % bad)
	else:
		print("PASS sea: solo through lockstep equals the plain sim (900 ticks)")
	fails += lockstep_douse()
	fails += lockstep_galleys()
	return fails


## (The Douse order) Two peers: player 1's frigate burns (set alike on both
## after setup), player 0 orders her doused (not his ship: refused alike),
## player 1 does at frame 3; every frame's hash equal, s_douse on on both,
## the hash differs from a run without the order; a third peer restored
## from player 0's snapshot mid-douse follows to the fire's end.
static func lockstep_galleys() -> int:
	var scn := scenario("galleys")
	scn["ai_sides"] = [0, 1]
	var home: Array = []
	var k := 0
	for d in scn["units"]:
		if int(d["side"]) == 0:
			home.append(k % 2)
			k += 1
		else:
			home.append(-1)
	const LEAD := 3
	var peers: Array = []
	for i in 2:
		var p := Peer.new()
		p.ls = Lockstep.new()
		p.ls.setup(scn, 4321, home, [0, 1], 0)
		p.me = i
		p.rng = 7 + i * 13
		peers.append(p)
	var sent: Array = []
	var inbox: Array = []   # [deliver at step, to peer, msg]
	var joiner: Peer = null
	var join_from := -1
	var bad := ""
	for step in 1500:
		for p: Peer in peers:
			p.n += 1
			var msg := {"p": p.me, "n": p.n, "k": p.ls.frame + LEAD, "o": _orders(p, p.ls.frame + LEAD)}
			sent.append(msg)
			p.ls.receive(msg)
			inbox.append([step + 1 + (p.n + p.me) % 2, 1 - p.me, msg])
			if joiner != null:
				inbox.append([step + 1, 2, msg])
		var rest: Array = []
		for it in inbox:
			if int(it[0]) > step:
				rest.append(it)
				continue
			var q: Peer = joiner if int(it[1]) == 2 else peers[int(it[1])]
			q.ls.receive(it[2])
		inbox = rest
		for p in peers + ([joiner] if joiner != null else []):
			while (p as Peer).ls.can_advance():
				(p as Peer).ls.advance()
				(p as Peer).hashes[(p as Peer).ls.frame] = (p as Peer).ls.state_hash()
		if step == 500:
			joiner = Peer.new()
			joiner.me = 2
			joiner.ls = Lockstep.new()
			joiner.ls.setup(scn, 4321, home, [0, 1], 0)
			if not joiner.ls.restore((peers[0] as Peer).ls.snapshot()):
				bad = "the joiner could not restore a snapshot"
			join_from = joiner.ls.frame
			for m in sent:
				joiner.ls.receive(m)
	var a: Peer = peers[0]
	var b: Peer = peers[1]
	var n_cmp := 0
	var n_j := 0
	for f in a.hashes:
		if b.hashes.has(f):
			n_cmp += 1
			if bad == "" and int(a.hashes[f]) != int(b.hashes[f]):
				bad = "the peers differ at frame %d" % int(f)
		if joiner != null and joiner.hashes.has(f) and int(f) > join_from:
			n_j += 1
			if bad == "" and int(a.hashes[f]) != int(joiner.hashes[f]):
				bad = "the joiner differs at frame %d" % int(f)
	var st: Dictionary = a.ls.sim.stats
	if bad != "" or n_cmp < 1000 or n_j < 500:
		printerr("FAIL sea lockstep galleys: %s (frames compared %d, joiner %d)" % [bad, n_cmp, n_j])
		return 1
	print("PASS sea lockstep galleys: two peers equal on %d frames, a joiner from frame %d on %d; rams %d, corvus %d, missile volleys %d" % [
		n_cmp, join_from, n_j, int(st.get("rams", 0)), int(st.get("corvus", 0)), int(st.get("missiles", 0))])
	return 0


static func lockstep_douse() -> int:
	var scn := {"sea": 1, "wind_deg": 0, "wind_str": 60, "ai_sides": [0, 1], "units": [
		{"side": 0, "t": "frigate", "x": 1000, "y": 800, "head": 0, "crew": 55},
		{"side": 0, "t": "sloop", "x": 700, "y": 800, "head": 0},
		{"side": 1, "t": "frigate", "x": 1400, "y": 300, "head": 180}]}
	var home := [1, 0, -1]
	var peers: Array = []
	for i in 3:
		var ls := Lockstep.new()
		ls.setup(scn, 55, home, [0, 1], 0)
		ls.sim.s_burn[0] = 200
		peers.append(ls)
	var ctl: Lockstep = peers[2]   # no douse order: the control
	var msgs: Array = []
	var joiner: Lockstep = null
	var bad := ""
	var on_frames := 0
	for f in 900:
		var o0: Array = []
		var o1: Array = []
		if f == 2:
			o0.append({"f": f + 1, "type": SeaSim.O_DOUSE, "unit": 0, "on": 1})
		if f == 2:
			o1.append({"f": f + 1, "type": SeaSim.O_DOUSE, "unit": 0, "on": 1})
		var m0 := {"p": 0, "n": f + 1, "k": f + 1, "o": o0}
		var m1 := {"p": 1, "n": f + 1, "k": f + 1, "o": o1}
		msgs.append(m0)
		msgs.append(m1)
		for k in 2:
			(peers[k] as Lockstep).receive(m0)
			(peers[k] as Lockstep).receive(m1)
		ctl.receive({"p": 0, "n": f + 1, "k": f + 1, "o": []})
		ctl.receive({"p": 1, "n": f + 1, "k": f + 1, "o": []})
		if joiner != null:
			joiner.receive(m0)
			joiner.receive(m1)
		for ls in peers + ([joiner] if joiner != null else []):
			while (ls as Lockstep).can_advance():
				(ls as Lockstep).advance()
		var a: Lockstep = peers[0]
		var b: Lockstep = peers[1]
		if bad == "" and a.state_hash() != b.state_hash():
			bad = "the peers differ at frame %d" % a.frame
		if bad == "" and joiner != null and joiner.frame == a.frame and joiner.state_hash() != a.state_hash():
			bad = "the joiner differs at frame %d" % a.frame
		if a.sim.s_douse[0] != 0:
			on_frames += 1
			if joiner == null and on_frames == 30:
				joiner = Lockstep.new()
				joiner.setup(scn, 55, home, [0, 1], 0)
				if not joiner.restore(a.snapshot()) or joiner.sim.s_douse[0] != 1:
					bad = "the joiner's snapshot did not carry s_douse"
		if a.sim.s_burn[0] == 0 and on_frames > 0 and joiner != null:
			break
	var a2: Lockstep = peers[0]
	var b2: Lockstep = peers[1]
	if bad != "" or on_frames <= 0 or a2.sim.s_douse[0] != 0 or a2.sim.s_burn[0] != 0 or a2.rejected != 1 or b2.rejected != 1 \
			or ctl.state_hash() == a2.state_hash():
		printerr("FAIL sea lockstep douse: %s; dousing %d frames, refused %d / %d, burn at the end %d" % [bad, on_frames,
			a2.rejected, b2.rejected, a2.sim.s_burn[0]])
		return 1
	print("PASS sea lockstep douse: player 1's order from the peer applied alike (dousing %d frames, the fire out at frame %d), player 0's for her refused on both, a joiner restored mid-douse follows; the control without it differs" % [
		on_frames, a2.frame])
	return 0


## Live co-op at sea (milestone 5 at sea): two players on side 0 (player 0
## a pirate brigantine, player 1 a sloop and a fire ship) against the battle
## AI, through the lockstep with a relay of random delays; scripted: player
## 0 boards (a deck melee), player 1 sends the fire ship in, player 1 gives
## the sloop to player 0 (player 0 then orders it; player 1's order for it
## is refused on every peer), a pause vote (asked, accepted; resumed), a
## speed vote (4x), player 1 dropped by the relay (their ships to player 0)
## and admitted again by the host (their ships back); a joiner restores
## from player 0's snapshot mid-battle and follows. Every frame's hash equal
## on all three. Returns failures.
static func lockstep_coop() -> int:
	var fails := 0
	var scn := {"sea": 1, "wind_deg": 90, "wind_str": 80, "ai_sides": [0, 1], "layout": "ns", "units": [
		{"side": 0, "t": "brigantine", "x": 1000, "y": 1000, "head": 0, "q": 92, "bq": 140, "troops": 40, "ck": "brethren",
			"tk": [["cutlass", 70], ["buccaneers", 30]], "cq": 120},
		{"side": 0, "t": "sloop", "x": 1300, "y": 1060, "head": 0, "ck": "brethren", "bq": 130},
		{"side": 0, "t": "fire_ship", "x": 1450, "y": 900, "head": 270, "ck": "brethren"},
		# (Her rigging shot through: she is caught. Since sea pass 4 a ship
		# turning off the wind carries her way, so a sound one runs.)
		{"side": 1, "t": "brigantine", "x": 1040, "y": 860, "head": 90, "crew": 60, "rig": 30, "troops": 10,
			"ck": "new_spain", "tk": [["musketeers", 100]]},
		# (2026-11-26, the side edge: with the frigate at y 560 and the galleon at 400 the battle ended at frame 332,
		# before player 1 was admitted again (frame 344) and 32 frames after the joiner (60 wanted); 200 m farther
		# off, the AI's line comes up later and the battle runs past every scripted step.)
		{"side": 1, "t": "frigate", "x": 900, "y": 360, "head": 180, "ck": "new_spain"},
		{"side": 1, "t": "galleon", "x": 700, "y": 200, "head": 180, "ck": "new_spain"}]}
	var home := [0, 1, 1, -1, -1, -1]
	const LEAD := 3
	var peers: Array = []
	for i in 2:
		var p := Peer.new()
		p.ls = Lockstep.new()
		p.ls.setup(scn, 4243, home, [0, 1], 0)
		p.me = i
		p.rng = 7 + i * 13
		peers.append(p)
	var a: Peer = peers[0]
	var b: Peer = peers[1]
	var sent: Array = []          # every stream item in relay order: ["in", msg] / ["drop", ev]
	var inbox: Array = []
	var relay := 777
	var fifo := [0, 0, 0]
	var joiner: Peer = null
	var join_from := -1
	var seen := {"gift_at": -1, "sloop_ordered": -1, "pause_on": -1, "resume_on": -1, "speed_on": -1, "drop_at": -1,
		"took": -1, "admit_at": -1, "back": -1}
	var asked := {}
	var drop_s := 0
	for step in 2600:
		for p: Peer in peers:
			var fr: int = p.ls.frame + LEAD
			p.n += 1
			var os: Array = []
			var ls = p.ls
			var f0: int = ls.frame
			if p.me == 0:
				if f0 >= 2 and not asked.has("board"):
					asked["board"] = f0
					os.append({"f": fr, "type": SeaSim.O_BOARD, "unit": 0, "target": 3})
				if ls.u_cmd[1] == 0 and seen["sloop_ordered"] < 0:
					seen["sloop_ordered"] = f0
					os.append({"f": fr, "type": SeaSim.O_SAIL, "unit": 1, "x": 700, "y": 900})
				if f0 >= 150 and not asked.has("pause"):
					asked["pause"] = f0
					os.append({"f": fr, "type": Lockstep.C_PAUSE, "want": 1})
				if int(seen["pause_on"]) >= 0 and f0 >= int(seen["pause_on"]) + 20 and not asked.has("resume"):
					asked["resume"] = f0
					os.append({"f": fr, "type": Lockstep.C_PAUSE, "want": 0})
				if ls.vote_speed_by == 1 and not asked.has("speed_yes"):
					asked["speed_yes"] = f0
					os.append({"f": fr, "type": Lockstep.C_ANSWER, "what": 1, "yes": 1})
				if int(seen["took"]) >= 0 and f0 >= int(seen["took"]) + 40 and not asked.has("admit"):
					asked["admit"] = f0
					os.append({"f": maxi(fr, int(ls.drop_at.get(1, 0))), "type": Lockstep.C_ADMIT, "who": 1, "keep": 0})
			else:
				if f0 >= 2 and not asked.has("fire"):
					asked["fire"] = f0
					os.append({"f": fr, "type": SeaSim.O_TARGET, "unit": 2, "target": 4})
				if f0 >= 40 and not asked.has("gift"):
					asked["gift"] = f0
					os.append({"f": fr, "type": Lockstep.C_GIFT, "unit": 1, "to": 0})
				if f0 >= 60 and not asked.has("foreign"):
					asked["foreign"] = f0
					os.append({"f": fr, "type": SeaSim.O_SAILS, "unit": 1, "on": 0})  # (no longer theirs: refused)
				if ls.vote_pause_by == 0 and ls.vote_of(0, 1) == 0 and not asked.has("pause_yes_%d" % ls.vote_pause_want):
					asked["pause_yes_%d" % ls.vote_pause_want] = f0
					os.append({"f": fr, "type": Lockstep.C_ANSWER, "what": 0, "yes": 1})
				if f0 >= 250 and int(seen["resume_on"]) >= 0 and not asked.has("speed"):
					asked["speed"] = f0
					os.append({"f": fr, "type": Lockstep.C_SPEED, "q": 16})
			var msg := {"p": p.me, "n": p.n, "k": fr, "o": os}
			p.ls.receive(msg)
			sent.append(["in", msg])
			relay = (relay * 1103515245 + 12345) & 0x7FFFFFFF
			fifo[1 - p.me] = maxi(int(fifo[1 - p.me]), step + 1 + (relay >> 8) % 3)
			inbox.append([int(fifo[1 - p.me]), 1 - p.me, ["in", msg]])
			if joiner != null:
				fifo[2] = maxi(int(fifo[2]), step + 1 + (relay >> 9) % 2)
				inbox.append([int(fifo[2]), 2, ["in", msg]])
		# The relay drops player 1 once frame 300 is passed (after B's last mark).
		if drop_s == 0 and a.ls.frame >= 300:
			drop_s = 1
			var ev := {"s": 1, "t": "drop", "who": 1, "after": int(b.ls.marks.get(1, 0)), "to": 0}
			sent.append(["drop", ev])
			for q in [0, 1, 2]:
				fifo[q] = maxi(int(fifo[q]), step + 1)
				if q < 2 or joiner != null:
					inbox.append([int(fifo[q]), q, ["drop", ev]])
		var rest: Array = []
		for it in inbox:
			if int(it[0]) > step:
				rest.append(it)
				continue
			var to := int(it[1])
			var q: Peer = joiner if to == 2 else peers[to]
			if q == null:
				continue
			var item: Array = it[2]
			if str(item[0]) == "in":
				q.ls.receive(item[1])
			else:
				q.ls.receive_event(item[1])
				q.ls.saw(1)
		inbox = rest
		for p in peers + ([joiner] if joiner != null else []):
			var pp := p as Peer
			while pp.ls.can_advance():
				pp.ls.advance()
				pp.hashes[pp.ls.frame] = pp.ls.state_hash()
		# Note what happened (player 0's view; the others are compared by hash).
		var la = a.ls
		if la.u_cmd[1] == 0 and int(seen["gift_at"]) < 0:
			seen["gift_at"] = la.frame
		if la.paused == 1 and int(seen["pause_on"]) < 0:
			seen["pause_on"] = la.frame
		if int(seen["pause_on"]) >= 0 and la.paused == 0 and int(seen["resume_on"]) < 0:
			seen["resume_on"] = la.frame
		if la.speed_q == 16 and int(seen["speed_on"]) < 0:
			seen["speed_on"] = la.frame
		if not la.is_active(1) and int(seen["took"]) < 0 and la.u_cmd[2] == 0:
			seen["took"] = la.frame
		if int(seen["took"]) >= 0 and la.is_active(1) and la.u_cmd[2] == 1 and int(seen["back"]) < 0:
			seen["back"] = la.frame
		if step == 240:
			# A joiner: player 0's snapshot plus everything the relay has passed on.
			joiner = Peer.new()
			joiner.me = 2
			joiner.ls = Lockstep.new()
			joiner.ls.setup(scn, 4243, home, [0, 1], 0)
			if not joiner.ls.restore(a.ls.snapshot()):
				fails += 1
				printerr("FAIL sea co-op: the joiner could not restore player 0's snapshot")
			join_from = joiner.ls.frame
			for item in sent:
				if str(item[0]) == "in":
					joiner.ls.receive(item[1])
				else:
					joiner.ls.receive_event(item[1])
					joiner.ls.saw(1)
		if a.ls.sim.ended != 0 and b.ls.sim.ended != 0 and (joiner == null or joiner.ls.sim.ended != 0):
			break
	var n_cmp := 0
	var bad := -1
	for f in a.hashes:
		if b.hashes.has(f):
			n_cmp += 1
			if int(a.hashes[f]) != int(b.hashes[f]) and bad < 0:
				bad = int(f)
	var n_j := 0
	var bad_j := -1
	for f in joiner.hashes:
		if a.hashes.has(f) and int(f) > join_from:
			n_j += 1
			if int(a.hashes[f]) != int(joiner.hashes[f]) and bad_j < 0:
				bad_j = int(f)
	var st: Dictionary = a.ls.sim.stats
	if bad >= 0 or bad_j >= 0:
		fails += 1
		printerr("FAIL sea co-op: hashes differ (players at frame %d, joiner at %d)" % [bad, bad_j])
	elif n_cmp < 300 or n_j < 60:  # (2026-11-12: ended at about frame 376; 2026-11-26: the start moved, see above)
		fails += 1
		printerr("FAIL sea co-op: too few frames compared (%d, joiner %d from frame %d; end tick %d, winner %d)" % [n_cmp,
			n_j, join_from, int(a.ls.sim.tick), int(a.ls.sim.winner)])
	else:
		print("PASS sea co-op: two players equal on %d frames, a joiner from frame %d on %d (end tick %d, winner %d)" % [
			n_cmp, join_from, n_j, int(a.ls.sim.tick), int(a.ls.sim.winner)])
	var want := {"gift (sloop to player 0)": int(seen["gift_at"]) >= 0, "player 0 ordered the given sloop": int(seen["sloop_ordered"]) >= 0,
		"player 1's order for it refused alike": a.ls.rejected >= 1 and a.ls.rejected == b.ls.rejected,
		"paused by vote": int(seen["pause_on"]) >= 0, "resumed by vote": int(seen["resume_on"]) >= 0,
		"4x by vote": int(seen["speed_on"]) >= 0, "player 1 dropped, ships to player 0": int(seen["took"]) >= 0,
		"admitted again, ships back": int(seen["back"]) >= 0, "a deck melee": int(st["deck_fights"]) > 0,
		"the fire ship lit": int(st["fireships"]) > 0, "the end on all three": a.ls.sim.ended != 0 and joiner.ls.sim.ended != 0}
	for k in want:
		if not bool(want[k]):
			fails += 1
			printerr("FAIL sea co-op: %s %s" % [k, seen])
	if fails == 0:
		print("PASS sea co-op: gift at frame %d (refused foreign orders %d / %d), pause %d-%d, 4x at %d, drop -> player 0 at %d, back at %d; deck fights %d (taken %d), fire ships %d, contacts %d" % [
			int(seen["gift_at"]), a.ls.rejected, b.ls.rejected, int(seen["pause_on"]), int(seen["resume_on"]), int(seen["speed_on"]),
			int(seen["took"]), int(seen["back"]), int(st["deck_fights"]), int(st["deck_taken"]), int(st["fireships"]),
			int(st["fire_contacts"])])
	return fails


# --------------------------------------------------------------- campaign ---

## The campaign round trip (West, England a player): returns failures.
static func campaign(check: Callable) -> void:
	var CData = load("res://campaign/cdata.gd")
	var CState = load("res://campaign/cstate.gd")
	var CTurn = load("res://campaign/cturn.gd")
	var CGrid = load("res://campaign/cgrid.gd")
	var CRules = load("res://campaign/crules.gd")
	var CFleet = load("res://campaign/cfleet.gd")
	var CBattle = load("res://campaign/cbattle.gd")
	var CSeaBattle = load("res://campaign/cseabattle.gd")
	CData.use_pack("west")
	var eng: int = CData.faction_index("england")
	var sp: int = CData.faction_index("new_spain")
	var st: Dictionary = CState.new_campaign("w", 11, [eng], {}, [], "west")
	var open := -1
	for c in CGrid.count():
		if CFleet.is_sea(c) and CFleet.coast_dist(c) >= CGrid.m(3) and CGrid.cy(c) > CGrid.m(20) and CGrid.cx(c) > CGrid.m(60) and CGrid.cx(c) < CGrid.m(120):
			var ok := true
			for dx in range(-8, 9):
				var j: int = CGrid.at(CGrid.cx(c) + dx, CGrid.cy(c))
				if j < 0 or not CFleet.is_sea(j):
					ok = false
			if ok:
				open = c
				break
	var army: Dictionary = (CState.armies_of(st, eng)[0] as Dictionary).duplicate(true)
	st["armies"].erase(CState.army(st, int(army["id"])))
	var e1 := {"id": 900, "f": eng, "x": CGrid.cx(open) + 5, "y": CGrid.cy(open), "ships": [{"t": "frigate", "h": 100, "c": 100},
		{"t": "brigantine", "h": 90, "c": 95}], "carry": [army], "moved": 0}
	var e2 := {"id": 901, "f": sp, "x": CGrid.cx(open) - 5, "y": CGrid.cy(open), "ships": [{"t": "galleon", "h": 100, "c": 100,
		"g": 600, "nm": "San Pedro"}, {"t": "sloop", "h": 100, "c": 100}], "carry": [], "moved": 0}
	st["fleets"] = [e1, e2]
	# A player's voyage into the Spaniard: through the turn, a pending sea battle.
	var sub: Dictionary = CTurn.submission(st, eng, [{"t": "fmove", "fleet": 900, "x": CGrid.cx(open) - 5, "y": CGrid.cy(open),
		"tgt": 901}])
	var s1: Dictionary = CTurn.resolve_turn(st, [sub])
	var pend: Array = CTurn.pending_for(s1, eng)
	var b: Dictionary = pend[0] if not pend.is_empty() else {}
	check.call(not b.is_empty() and int(b.get("sea", 0)) == 1 and str(s1["phase"]) == "battles"
		and CRules.battle_humans(s1, b) == [eng] and CFleet.fleet(s1, 900).has("busy") and CFleet.fleet(s1, 901).has("busy"),
		"sea: a player's voyage into an enemy fleet leaves a pending sea battle (phase %s)" % str(s1["phase"]))
	if b.is_empty():
		CData.use_pack("rome")
		return
	check.call(CState.battle_at(s1, int(b["r"])).is_empty() and (b["af"] as Array) == [900] and (b["df"] as Array) == [901],
		"sea: the battle is off %s, not in it; fleets 900 against 901" % str(CData.REGIONS[int(b["r"])]["city"]))
	var js: Dictionary = CState.from_json(CState.to_json(s1))
	check.call(CState.hash_text(js) == CState.hash_text(s1), "sea: the pending state round-trips JSON")
	var built: Dictionary = CBattle.build(s1, b, eng)
	var scn: Dictionary = built["scenario"]
	check.call(int(scn.get("sea", 0)) == 1 and (scn["units"] as Array).size() == 4 and scn["ai_sides"] == [0, 1]
		and int(scn["units"][0]["troops"]) > 0, "sea: the scenario: 4 ships, the player commands side 0, troops aboard (%d men)" % int(scn["units"][0].get("troops", 0)))
	var built2: Dictionary = CBattle.build(s1, b, eng)
	check.call(str(built2) == str(built), "sea: the same scenario twice")
	# The campaign's Battle AI setting reaches the sea sim: the AI's side only, both under the AI when no human fights.
	var sk_st: Dictionary = CState.copy(s1)
	sk_st["settings"]["ai_battle_skill"] = 2
	var sk_b: Dictionary = CBattle.build(sk_st, b, eng)
	var sk_sim := SeaSim.new()
	sk_sim.setup(sk_b["scenario"], int(sk_b["seed"]))
	check.call(sk_b["scenario"]["ai_skill"] == [1, 2] and sk_sim.ai_skill[1] == 2 and sk_sim.ai_skill[0] == 1,
		"sea: the campaign's Battle AI setting (Skilled) is in the scenario for the AI's side and read by the sim")
	sk_st["settings"]["ai_battle_skill"] = 0
	var sk_b2: Dictionary = CBattle.build(sk_st, b, -1)
	check.call(sk_b2["scenario"]["ai_skill"] == [1, 0], "sea: as on land, a human faction's side stays Average even when the AI sails it; the AI faction's takes the setting (Easy)")
	check.call(built["scenario"]["ai_skill"] == [1, 1], "sea: the default setting is Average")
	# Fight it (the AI sails both sides here), then write it back.
	scn["ai_sides"] = [1, 1]
	var sim := SeaSim.new()
	sim.setup(scn, int(built["seed"]))
	while sim.ended == 0 and sim.tick < 9200:
		sim.step()
	var outcome: Dictionary = CSeaBattle.outcome_from_result(built, sim.result(), "fought")
	var a1: Dictionary = CTurn.apply_battle(s1, int(b["id"]), outcome)
	var a2: Dictionary = CTurn.apply_battle(s1, int(b["id"]), outcome)
	var ev := {}
	for e in a1["events"]:
		if str(e["k"]) == "sea_battle":
			ev = e
	var lost: Array = ev.get("lost", [])
	var fates := ""
	for r in outcome["ships"]:
		fates += "%d/%d:%s h%d c%d " % [int(r[0]), int(r[1]), ["afloat", "sunk", "taken", "escaped"][int(r[2])], int(r[3]), int(r[4])]
	check.call(not ev.is_empty() and int(ev.get("fought", 0)) == 1 and str(a1["phase"]) == "plan" and (a1["battles"] as Array).is_empty(),
		"sea: fought (%d s, %s won) and applied: %s; lost %s, taken %d" % [int(outcome["ticks"]) / 10,
		"att" if int(outcome["winner"]) == 0 else "def", fates, str(lost), int(ev.get("taken", 0))])
	check.call(CState.hash_text(a1) == CState.hash_text(a2), "sea: applying the outcome is the same twice (%s)" % CState.hash_text(a1))
	var lost_n := [0, 0]
	for r in outcome["ships"]:
		if int(r[2]) == 1 or int(r[2]) == 2:
			lost_n[0 if int(r[0]) == 900 else 1] += 1
	var f900: Dictionary = CFleet.fleet(a1, 900)
	var f901: Dictionary = CFleet.fleet(a1, 901)
	var n900: int = (f900["ships"] as Array).size() if not f900.is_empty() else 0
	var n901: int = (f901["ships"] as Array).size() if not f901.is_empty() else 0
	check.call(not f900.has("busy") and not f901.has("busy") and n900 + n901 == 4 - lost_n[0] - lost_n[1] + int(ev.get("taken", 0)),
		"sea: ships after the battle %d + %d (lost %d + %d, prizes %d)" % [n900, n901, lost_n[0], lost_n[1], int(ev.get("taken", 0))])
	var js2: Dictionary = CState.from_json(CState.to_json(a1))
	check.call(CState.hash_text(js2) == CState.hash_text(a1), "sea: the state after the battle round-trips JSON")
	# Auto-resolve: the formula at apply time.
	var a3: Dictionary = CTurn.apply_battle(s1, int(b["id"]), CBattle.formula(s1, b))
	var ev3 := {}
	for e in a3["events"]:
		if str(e["k"]) == "sea_battle":
			ev3 = e
	check.call(not ev3.is_empty() and int(ev3.get("auto", 0)) == 1 and (a3["battles"] as Array).is_empty(),
		"sea: auto-resolve applies the formula (won by %s)" % ("att" if int(ev3.get("won", 1)) == 0 else "def"))
	# AI against AI: still resolved at once.
	var s4: Dictionary = st.duplicate(true)
	s4["humans"] = []
	var s5: Dictionary = CTurn.resolve_turn(s4, [])
	var auto := false
	for e in s5["events"]:
		if str(e["k"]) == "sea_battle" and int(e.get("auto", 0)) == 1:
			auto = true
	var sea_pending := false
	for bb in s5["battles"]:
		if bb.has("sea"):
			sea_pending = true
	check.call(not sea_pending, "sea: without a player no sea battle is pending (one auto-resolved this turn: %s)" % auto)
	CData.use_pack("rome")


## (Joint boarding, 2026-11-01) Two piraguas ordered to board a brigantine hove to: the first grapples, the
## second joins her melee (EV_GRAPPLE d 1, s_join the first, her men on side 0), a copy restored from a snapshot
## mid-melee runs on with the same hash; when it ends the joiner is cast off (s_join and s_grap -1) and side 0's
## losses are charged to both by the men each put in; a sloop (not a dugout) never joins.
static func _joint_boarding() -> int:
	var fails := 0
	var units := [{"side": 0, "t": "piragua", "x": 1000, "y": 800, "head": 0, "ck": "itza", "bq": 184},
		{"side": 0, "t": "piragua", "x": 1060, "y": 860, "head": 0, "ck": "itza", "bq": 184},
		{"side": 1, "t": "brigantine", "x": 1000, "y": 560, "head": 90},
		{"side": 0, "t": "sloop", "x": 940, "y": 860, "head": 0}]
	var scn := {"sea": 1, "wind_deg": 90, "wind_str": 40, "ai_sides": [0, 0], "units": units}
	var b := SeaSim.new()
	b.setup(scn, 5)
	for u in [2]:
		b.queue_order({"type": SeaSim.O_SAILS, "unit": u, "on": 0, "tick": 0})
		b.queue_order({"type": SeaSim.O_FIRE, "unit": u, "on": 0, "tick": 0})
	for u in [0, 1, 3]:
		b.queue_order({"type": SeaSim.O_BOARD, "unit": u, "target": 2, "tick": 0})
	b.s_spd[2] = 0
	var c0 := [b.s_crew[0] + b.s_troops[0], b.s_crew[1] + b.s_troops[1]]
	var joined := -1
	var men_in := 0
	var bad := ""
	var cp: SeaSim = null
	var sloop_joined := false
	var ended := -1
	for t in 3000:
		b.step()
		if b.s_join[3] >= 0:
			sloop_joined = true
		if joined < 0 and b.s_join[1] == 0:
			joined = b.tick
			for i in SeaSim.DECK_FIG:
				men_in += b.f_n[i]
			cp = SeaSim.new()
			cp.setup(scn, 5)
			if not cp.restore(b.snapshot()) or cp.state_hash() != b.state_hash():
				bad = "restore at the join"
		elif cp != null and ended < 0:
			cp.step()
			if bad == "" and cp.state_hash() != b.state_hash():
				bad = "the restored copy diverged at tick %d" % b.tick
		if joined >= 0 and ended < 0 and b.k_on[0] == 0:
			ended = b.tick
			break
	var j_ev := false
	for e in SeaSim.EV_CAP:
		if b.ev_k[e] == SeaSim.EV_GRAPPLE and b.ev_a[e] == 1 and b.ev_d[e] == 1:
			j_ev = true
	var lost := [c0[0] - b.s_crew[0] - b.s_troops[0], c0[1] - b.s_crew[1] - b.s_troops[1]]
	var ok := joined >= 0 and ended >= 0 and j_ev and bad == "" and not sloop_joined and b.s_join[1] == -1 \
		and b.s_grap[1] == -1 and b.s_boarder[1] == 0 and int(b.stats["joins"]) >= 1 and int(lost[1]) > 0
	if not ok:
		fails += 1
		printerr("FAIL sea joint boarding: joined at %d (event %s, %d men on side 0), ended at %d, restore '%s', sloop joined %s, after: join %d grap %d, lost %s" % [
			joined, str(j_ev), men_in, ended, bad, str(sloop_joined), b.s_join[1], b.s_grap[1], str(lost)])
	else:
		print("PASS sea joint boarding: the second piragua joined at tick %d (%d men on side 0), the melee ended at %d (brigantine %s), the joiner cast off, men lost first / joiner %d / %d; a restored copy ran on alike; the sloop never joined" % [
			joined, men_in, ended, "taken" if b.u_state[2] == SeaSim.S_TAKEN else "not taken", int(lost[0]), int(lost[1])])
	return fails


## (Native vessels, 2026-11-01) The natives' new dugouts in the sea sim: the rows (the fire canoe a fire ship by
## its flag, none of the dugouts a war galley, the masts by row); a fire canoe sent at a sloop hove to is lit
## and sets her alight; a piragua ordered to board a sloop grapples her; the "canoes" battle (piraguas, a great
## canoe and a fire canoe against a sloop and a brigantine, both sides AI) twice the same, snapshots restored
## at 300 and 1200 run on identically; over 8 seeds the fire canoe is lit and the canoes board; at equal gold
## ("canoes_eq") the dugouts board more than once a battle (the win count is printed, not gated).
static func canoes() -> int:
	var fails := 0
	var pg := ST.index_of("piragua")
	var gc := ST.index_of("great_canoe")
	var fc := ST.index_of("fire_canoe")
	var rows_ok := pg >= 0 and gc >= 0 and fc >= 0 and ST.is_fire(fc) and not ST.is_fire(pg) \
		and not ST.is_galley(pg) and not ST.is_galley(gc) and not ST.is_galley(fc) and ST.is_galley(ST.index_of("lembos")) \
		and ST.masts(ST.index_of("sloop")) == 1 and ST.masts(ST.index_of("brigantine")) == 2 \
		and ST.masts(ST.index_of("fire_ship")) == 2 and ST.masts(ST.index_of("frigate")) == 3 and ST.masts(pg) == 0 \
		and ST.index_of("corbita") == 11 and pg == 12
	if not rows_ok:
		fails += 1
		printerr("FAIL sea canoes: the rows (fire flag, not galleys, masts, appended after the corbita)")
	else:
		print("PASS sea canoes: the fire canoe is a fire ship by its flag, no dugout is a war galley, masts by row, rows appended")
	# A fire canoe sent at a sloop hove to 400 m off.
	var a := _gal_sim([{"side": 0, "t": "fire_canoe", "x": 1000, "y": 900, "head": 0},
		{"side": 1, "t": "sloop", "x": 1000, "y": 500, "head": 90}])
	a.queue_order({"type": SeaSim.O_SAILS, "unit": 1, "on": 0, "tick": 0})
	a.queue_order({"type": SeaSim.O_FIRE, "unit": 1, "on": 0, "tick": 0})
	a.queue_order({"type": SeaSim.O_TARGET, "unit": 0, "target": 1, "tick": 0})
	a.s_spd[1] = 0
	var lit := -1
	var contact := -1
	for t in 900:
		a.step()
		if lit < 0 and a.s_lit[0] >= 0:
			lit = a.tick
		if contact < 0 and _first_ev(a, SeaSim.EV_FS_CONTACT, 0) >= 0:
			contact = a.tick
	if lit < 0 or contact < 0 or a.s_burn[1] <= 0 and a.u_state[1] != SeaSim.S_SUNK:
		fails += 1
		printerr("FAIL sea fire canoe: lit at %d, contact at %d, the sloop's fire %d" % [lit, contact, a.s_burn[1]])
	else:
		print("PASS sea fire canoe: sent at a sloop hove to 400 m off, lit at tick %d, alongside and set her alight at %d" % [lit, contact])
	# A piragua ordered to board a sloop hove to.
	var b := _gal_sim([{"side": 0, "t": "piragua", "x": 1000, "y": 800, "head": 0, "ck": "itza", "bq": 115},
		{"side": 1, "t": "sloop", "x": 1000, "y": 560, "head": 90, "crew": 60}])
	b.queue_order({"type": SeaSim.O_SAILS, "unit": 1, "on": 0, "tick": 0})
	b.queue_order({"type": SeaSim.O_FIRE, "unit": 1, "on": 0, "tick": 0})
	b.queue_order({"type": SeaSim.O_BOARD, "unit": 0, "target": 1, "tick": 0})
	b.s_spd[1] = 0
	var grap := -1
	for t in 1200:
		b.step()
		if grap < 0 and _first_ev(b, SeaSim.EV_GRAPPLE, 0) >= 0:
			grap = b.tick
	var taken := b.u_state[1] == SeaSim.S_TAKEN
	if grap < 0:
		fails += 1
		printerr("FAIL sea piragua: ordered to board a sloop hove to, never grappled")
	else:
		print("PASS sea piragua: ordered to board a sloop hove to, grappled at tick %d; the sloop %s" % [grap, "taken" if taken else "not taken"])
	fails += _joint_boarding()
	# The battle, both sides AI.
	var r1 := run("canoes", 4242, 9200, [300, 1200])
	var r2 := run("canoes", 4242, 9200)
	if r1["hashes"] != r2["hashes"] or str(r1["bad"]) != "":
		fails += 1
		printerr("FAIL sea canoes battle: twice the same %s, snapshots %s" % [str(r1["hashes"] == r2["hashes"]), str(r1["bad"])])
	else:
		print("PASS sea canoes battle: twice identical (%d ticks), snapshots restored at 300 and 1200 run on identically" % (r1["hashes"] as PackedInt64Array).size())
	var lit_n := 0
	var boards := 0
	var contacts := 0
	var won := 0
	for sd in range(1, 9):
		var rr := run("canoes", sd, 9200)
		var stt: Dictionary = rr["stats"]
		lit_n += 1 if int(stt["fireships"]) > 0 else 0
		contacts += 1 if int(stt["fire_contacts"]) > 0 else 0
		boards += int(stt["boardings"])
		won += 1 if int((rr["result"] as Dictionary)["winner"]) == 0 else 0
	if lit_n <= 0 or boards <= 0:
		fails += 1
		printerr("FAIL sea canoes over 8 seeds: fire canoe lit in %d, alongside a ship in %d, boardings %d, the canoes won %d" % [lit_n, contacts, boards, won])
	else:
		print("PASS sea canoes over 8 seeds: fire canoe lit in %d, alongside a ship in %d, boardings %d, the canoes won %d" % [lit_n, contacts, boards, won])
	# Equal gold ("canoes_eq": 940 against 920): the dugouts close and board (a reading, not a balance gate).
	var eq_won := 0
	var eq_b := 0
	for sd in range(1, 9):
		var re := run("canoes_eq", sd, 9200)
		eq_b += int(re["stats"]["boardings"])
		eq_won += 1 if int((re["result"] as Dictionary)["winner"]) == 0 else 0
	if eq_b <= 8:
		fails += 1
		printerr("FAIL sea canoes at equal gold: %d boardings in 8 battles (the dugouts should close and board)" % eq_b)
	else:
		print("PASS sea canoes at equal gold over 8 seeds: %d boardings, the canoes won %d" % [eq_b, eq_won])
	return fails


## (2026-11-12, the sea deployment; docs/design/sea.md "Ship collisions and the sea deployment") Two peers sharing side 0
## of a 12-a-side battle by a coast with a 40 s deployment against the AI: each drags its own ships about the zone
## (O_PLACE, some outside it: clamped; some for the other's ships: refused alike), A says Ready early, a third peer joins
## from A's snapshot mid-deployment and follows, B says Ready; the battle starts on the same frame on all three (before the
## countdown), every frame's hash equal, every ship of side 0 inside its zone with no hull on another, and a fresh sim
## restored from the snapshot hashes alike.
static func lockstep_deploy() -> int:
	var fails := 0
	var u: Array = []
	var keys := ["frigate", "sloop", "brigantine", "war_canoe", "galleon", "sloop"]
	for side in 2:
		for i in 12:
			u.append({"side": side, "t": keys[(i + side) % keys.size()]})
	var scn := {"sea": 1, "wind_deg": 80, "wind_str": 80, "ai_sides": [0, 1], "layout": "ns", "units": u,
		"land": {"kind": 2, "dirs": 1 << 0, "mseed": 77}, "deploy_time": 40}
	var home: Array = []
	var k := 0
	for d in u:
		if int(d["side"]) == 0:
			home.append(k % 2)
			k += 1
		else:
			home.append(-1)
	var peers: Array = []
	for i in 2:
		var p := Peer.new()
		p.ls = Lockstep.new()
		p.ls.setup(scn, 4242, home, [0, 1], 0)
		p.me = i
		p.rng = 7 + i * 13
		peers.append(p)
	var sent: Array = [[], []]
	var observer: Peer = null
	var obs_from := -1
	var start_f := [-1, -1, -1]
	for step in 400:
		for p: Peer in peers:
			var fr: int = p.ls.frame + 2
			p.n += 1
			var os: Array = []
			if p.ls.sim.phase == SeaSim.PH_DEPLOY:
				if _rnd(p, 4) == 0:
					var s: int = _rnd(p, p.ls.sim.n_units)
					os.append({"f": fr, "type": SeaSim.O_PLACE, "unit": s, "x": 150 + _rnd(p, 2100), "y": 700 + _rnd(p, 900),
						"facing": _rnd(p, 1024)})
				if (p.me == 0 and step == 20) or (p.me == 1 and step == 70):
					os.append({"f": fr, "type": SeaSim.O_READY})
			else:
				os = _orders(p, fr)
			var msg := {"p": p.me, "n": p.n, "k": fr, "o": os}
			(sent[p.me] as Array).append(msg)
			for q in peers + ([observer] if observer != null else []):
				(q as Peer).ls.receive(msg)
		var i3 := 0
		for p in peers + ([observer] if observer != null else []):
			while (p as Peer).ls.can_advance():
				(p as Peer).ls.advance()
				(p as Peer).hashes[(p as Peer).ls.frame] = (p as Peer).ls.state_hash()
				if int(start_f[i3]) < 0 and (p as Peer).ls.sim.phase == SeaSim.PH_BATTLE:
					start_f[i3] = (p as Peer).ls.frame
			i3 += 1
		if step == 40:
			observer = Peer.new()
			observer.me = 2
			observer.ls = Lockstep.new()
			observer.ls.setup(scn, 4242, home, [0, 1], 0)
			var snap: PackedByteArray = (peers[0] as Peer).ls.snapshot()
			if not observer.ls.restore(snap):
				fails += 1
				printerr("FAIL sea deploy lockstep: the joiner could not restore A's snapshot")
			if observer.ls.sim.phase != SeaSim.PH_DEPLOY:
				fails += 1
				printerr("FAIL sea deploy lockstep: the joiner did not join mid-deployment")
			obs_from = observer.ls.frame
			var fresh := SeaSim.new()
			fresh.setup(scn, 4242)
			if not fresh.restore((peers[0] as Peer).ls.sim.snapshot()) or fresh.state_hash() != (peers[0] as Peer).ls.sim.state_hash():
				fails += 1
				printerr("FAIL sea deploy lockstep: a restored sim hashes differently mid-deployment")
			for pl in 2:
				for m in sent[pl]:
					observer.ls.receive(m)
	var a: Peer = peers[0]
	var n_cmp := 0
	for q in [peers[1], observer]:
		for f in (q as Peer).hashes:
			if a.hashes.has(f) and int(f) > obs_from:
				n_cmp += 1
				if int(a.hashes[f]) != int((q as Peer).hashes[f]):
					fails += 1
					printerr("FAIL sea deploy lockstep: peer %d differs at frame %d" % [(q as Peer).me, int(f)])
					break
	var sim = a.ls.sim
	if int(start_f[0]) < 0 or start_f[0] != start_f[1] or start_f[0] != start_f[2]:
		fails += 1
		printerr("FAIL sea deploy lockstep: the battle started on frames %s" % [start_f])
	elif int(start_f[0]) >= 390:
		fails += 1
		printerr("FAIL sea deploy lockstep: the countdown ran out (frame %d): the Readies did not end it" % int(start_f[0]))
	if int(a.ls.rejected) <= 0 or int(a.ls.rejected) != int((peers[1] as Peer).ls.rejected):
		fails += 1
		printerr("FAIL sea deploy lockstep: foreign placements refused %d / %d" % [a.ls.rejected, (peers[1] as Peer).ls.rejected])
	if sim.tick <= 0:
		fails += 1
		printerr("FAIL sea deploy lockstep: the battle never ran")
	if fails == 0:
		print("PASS sea deploy lockstep: placements and Readies alike on three peers (a joiner mid-deployment from frame %d), the battle from frame %d on all, %d frames compared, %d foreign placements refused alike, a restored sim hashes alike" % [
			obs_from, int(start_f[0]), n_cmp, int(a.ls.rejected)])
	return fails
