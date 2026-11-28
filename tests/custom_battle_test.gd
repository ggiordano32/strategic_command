extends SceneTree
## Custom battles (game/custom/custom_setup.gd), headless:
##   godot --headless --script res://tests/custom_battle_test.gd
## Every template and a few hand-made setups (two armies a side, Player 2 on
## the enemy side, a settlement, funds) build into a scenario the same way
## twice (and the same after a JSON round trip, as the relay passes it on),
## with a player for every unit of a human side and the AI on the others;
## the battle deploys (the player places a unit, readies) and runs; the
## setup checks refuse what cannot be played; siege equipment (ladders, a
## ram) and the battle time limit reach the scenario; a unit's special
## ammunition kind ("ak") and a wagon's stock of its army's kinds ("aks")
## reach the sim, survive the online setup's JSON round trip and change the
## scenario hash both peers compare; one unit of each light horse and
## slinger row builds on a field and shoots (its weapon's kind, skirmish on,
## the Balearics' lead bullets); scorpions (with heavy bolts) and
## gastraphetes build on a field and both shoot. River crossings: "River
## crossing: ford / bridge" gives the scenario its "river" key from the map
## seed (side 2, or the fortified side, holding the far bank), the
## deployment zones end short of the water, the sim builds the crossing map
## (its camp at the crossing when fortified); none on a settlement map or
## without the option; a ford and a bridge battle run. Heroes and agents:
## a side's character toggles (all six a side) reach the scenario's "chars",
## cost their price, build into one-man units after the scenario's own
## (commanded by the side's player, the AI's on its side) on a field and in
## a settlement, and the result rows carry "char" / "alive".

const CS := preload("res://game/custom/custom_setup.gd")
const BattleSim := preload("res://sim/battle_sim.gd")
const FM := preload("res://sim/fixed_math.gd")
const Lockstep := preload("res://sim/lockstep.gd")
const UT := preload("res://sim/unit_types.gd")
const CoopSession := preload("res://game/net/coop_session.gd")
const Terrain := preload("res://sim/terrain.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const MapGen := preload("res://sim/mapgen.gd")
const SeaSim := preload("res://sim/sea_sim.gd")
const Wx := preload("res://sim/wx.gd")

var _ok := true


func _fail(msg: String) -> void:
	_ok = false
	printerr("FAIL " + msg)


func _init() -> void:
	if OS.get_cmdline_user_args().has("--only=vet"):
		_check_vet()
		await _check_vet_picker()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	var setups := {}
	for id in CS.TEMPLATES:
		setups["template " + id] = CS.template(id, 11)
	var two := CS.default_setup(5)
	two["sides"][0]["armies"].append({"ctrl": "ai", "units": [["spear", 100], ["archer", 80], ["bolt", 16]]})
	two["sides"][1]["armies"][0]["ctrl"] = "p2"
	two["sides"][1]["armies"].append({"ctrl": "p2", "units": [["phalangites", 120], ["companions", 60]]})
	setups["two armies a side, head-to-head"] = two
	var town := CS.default_setup(6)
	town["map"]["kind"] = "settlement"
	town["map"]["walls"] = 2
	town["map"]["def"] = 0
	town["sides"][0]["armies"][0]["units"].append(["javelin", 60])
	setups["settlement, players defend"] = town
	var storm := CS.default_setup(8)
	storm["map"]["kind"] = "settlement"
	storm["map"]["walls"] = 3
	storm["map"]["level"] = 2
	storm["map"]["ladders"] = 1
	storm["map"]["ram"] = 1
	storm["map"]["towers"] = 2
	storm["time"] = 1800
	setups["settlement, players storm with ladders, a ram and two siege towers, 30 min"] = storm
	var works := CS.default_setup(9)
	works["map"]["works"] = 2
	works["map"]["fortified"] = 1
	setups["field works, side 2 fortified"] = works
	var coop := CS.default_setup(7)
	coop["sides"][0]["armies"].append({"ctrl": "p2", "units": [["heavy2", 100], ["cav3", 60]]})
	setups["co-op"] = coop
	var ammo := _ammo_setup()
	setups["wagon and fire arrows, head-to-head"] = ammo
	var ammo_town: Dictionary = _ammo_setup()
	ammo_town["map"]["kind"] = "settlement"
	ammo_town["map"]["walls"] = 1
	setups["wagon and fire arrows, settlement"] = ammo_town
	var mant := CS.default_setup(12)
	mant["sides"][0]["mantlets"] = 4
	mant["sides"][1]["mantlets"] = 2
	setups["mantlets 4 / 2, field"] = mant
	var mant_town: Dictionary = JSON.parse_string(JSON.stringify(mant))
	mant_town["map"]["kind"] = "settlement"
	mant_town["map"]["walls"] = 1
	mant_town["map"]["ladders"] = 1
	setups["mantlets 4 / 2, settlement"] = mant_town
	var ford := CS.default_setup(13)
	ford["map"]["river"] = 0
	ford["map"]["fortified"] = 1
	setups["river crossing: a ford, side 2 fortified at it"] = ford
	var bridge := CS.default_setup(14)
	bridge["map"]["river"] = 1
	setups["river crossing: a bridge"] = bridge
	var chf := CS.default_setup(15)
	for sd in 2:
		for k in CS.CHAR_KEYS:
			CS.toggle_char(chf, sd, k)
	setups["heroes and agents, all six a side, field"] = chf
	var cht: Dictionary = JSON.parse_string(JSON.stringify(chf))
	cht["map"]["kind"] = "settlement"
	cht["map"]["walls"] = 1
	setups["heroes and agents, all six a side, settlement"] = cht
	for name in setups:
		var st: Dictionary = setups[name]
		var a := CS.build(st)
		var b := CS.build(JSON.parse_string(JSON.stringify(st)))
		if a.has("error"):
			_fail("%s: %s" % [name, a["error"]])
			continue
		if JSON.stringify([a["scenario"], a["seed"], a["home"]]) != JSON.stringify([b["scenario"], b["seed"], b["home"]]):
			_fail("%s: built differently after a JSON round trip" % name)
		var sc: Dictionary = a["scenario"]
		var home: Array = a["home"]
		var n_scn: int = (sc["units"] as Array).size()
		var walled: bool = str(st["map"].get("kind", "")) == "settlement" and int(st["map"].get("walls", 0)) > 0
		if home.size() != n_scn + (1 if walled else 0):
			_fail("%s: home has %d entries for %d units" % [name, home.size(), n_scn])
			continue
		for i in n_scn:
			var side := int(sc["units"][i]["side"])
			var human := not (sc["ai_sides"] as Array).has(side)
			if human != (int(home[i]) >= 0):
				_fail("%s: unit %d of side %d has player %d" % [name, i, side, int(home[i])])
				break
		_run(name, a)
	# Siege equipment and the time limit reach the scenario: equipment
	# objects (CS.LADDER_SETS sets of ladders and a ram), not units, so no
	# home entry of their own (only the towers' trailing one).
	var sb := CS.build(storm)
	var lad := 0
	var ram := 0
	var tws := 0
	for e in (sb["scenario"].get("equip", []) as Array):
		if int(e[0]) == BattleSim.EQ_LADDERS:
			lad += 1
		elif int(e[0]) == BattleSim.EQ_RAM:
			ram += 1
		elif int(e[0]) == BattleSim.EQ_TOWER:
			tws += 1
	var n_sc: int = (sb["scenario"]["units"] as Array).size()
	if lad != CS.LADDER_SETS or ram != 1 or tws != 2 or (sb["home"] as Array).size() != n_sc + 1 \
			or int(sb["scenario"].get("time_limit", 0)) != 1800:
		_fail("storm: %d ladder sets, %d rams, %d siege towers, %d home entries for %d units, time limit %s" % [lad, ram,
			tws, (sb["home"] as Array).size(), n_sc, str(sb["scenario"].get("time_limit", 0))])
	else:
		var tsim := BattleSim.new()
		tsim.setup(sb["scenario"], int(sb["seed"]))
		var tq := 0
		for q in tsim.n_eq:
			if tsim.q_kind[q] == BattleSim.EQ_TOWER and tsim.q_state[q] == BattleSim.Q_GROUND \
					and tsim.q_hp[q] == BattleSim.EQ_HP[BattleSim.EQ_TOWER]:
				tq += 1
		# Walls 1: the option gives no towers (they serve walls 2-3).
		var low: Dictionary = JSON.parse_string(JSON.stringify(storm))
		low["map"]["walls"] = 1
		var lb := CS.build(low)
		var low_t := 0
		for e in (lb["scenario"].get("equip", []) as Array):
			if int(e[0]) == BattleSim.EQ_TOWER:
				low_t += 1
		if tq != 2 or low_t != 0:
			_fail("storm: %d siege towers on the ground at the start (walls 1: %d)" % [tq, low_t])
		else:
			print("PASS storm with siege towers: 2 on the ground at the start (%d hit points each), none at walls 1" % BattleSim.EQ_HP[BattleSim.EQ_TOWER])
	_check_works()
	_check_ammo(ammo, "field")
	_check_ammo(ammo_town, "settlement")
	_check_light_missile()
	_check_light_art()
	_check_mantlets(mant, mant_town)
	_check_river(ford, bridge)
	_check_chars(chf, cht)
	# Checks.
	var bad := CS.default_setup(1)
	bad["sides"][1]["armies"] = []
	if CS.check(bad, false) == "":
		_fail("a side without an army was accepted")
	var rich := CS.default_setup(1)
	rich["funds"] = 1
	rich["sides"][0]["armies"][0]["units"].append(["companions", 60])
	if CS.check(rich, false) == "":
		_fail("a side over its funds was accepted")
	if CS.check(CS.default_setup(1), true) == "":
		_fail("online without an army for Player 2 was accepted")
	var three := CS.default_setup(1)
	three["sides"][0]["armies"].append({"ctrl": "p2", "units": [["heavy", 100]]})
	three["sides"][1]["armies"][0]["ctrl"] = "p2"
	if CS.check(three, true) == "":
		_fail("a player on both sides was accepted")
	# Solo: Player 2's armies on the other side become the AI's.
	var solo := CS.build(two, true)
	if not (solo["scenario"]["ai_sides"] as Array).has(1):
		_fail("solo: Player 2's side is not the AI's")
	_check_sea()
	_check_occupy()
	_check_play_scenarios()
	_check_lof()
	_check_vet()
	_check_weather()
	await _check_names()
	await _check_vet_picker()
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)


## Buildings block a flat shot (docs/design/battle_sim.md, as built 2026-11-06), on tests/lof_probe.gd's town case (a
## 60-man line 40 m off a pike block standing 8 m behind the outermost house of a West open town): a musket line
## ordered to attack has no line of fire at the start, takes no shot while it has none, walks round the house (the
## fire spot) and shoots once it has one, its balls not drawn across a house; on fire at will it neither shoots
## nor moves; a bow line lobs over the house (the lob's range cut) from where it stands.
func _check_lof() -> void:
	var Probe = load("res://tests/lof_probe.gd")
	for mode in ["atk", "faw"]:
		var sim := BattleSim.new()
		sim.setup(Probe.scenario("musket", "town", 40, mode), 7)
		if mode == "atk":
			sim.queue_order(BattleSim.make_attack_order(0, 0, 1, 0))
		sim.step()
		if sim.lof_units(0, 1):
			_fail("lof: the musket line has a line of fire through the house at the start")
		var x0: int = sim.u_cx[0]
		var y0: int = sim.u_cy[0]
		var first := -1
		var moved_first := 0
		var thru := 0
		var shots := 0
		for k in 600:
			var tb: int = sim.tick
			var had: bool = sim.lof_units(0, 1)
			sim.step()
			if sim.stat_shots > shots:
				if first < 0:
					first = k
					moved_first = int(Vector2(sim.u_cx[0] - x0, sim.u_cy[0] - y0).length()) / 1024
					if not had and not sim.lof_units(0, 1):
						_fail("lof: the musket line fired with no line of fire (tick %d)" % k)
				for p in sim.pr_t0.size():
					if sim.pr_t0[p] == tb and sim.pr_unit[p] == 0 \
							and Probe.crosses_house(sim, sim.pr_sx[p], sim.pr_sy[p], sim.pr_x[p], sim.pr_y[p]):
						thru += 1
				shots = sim.stat_shots
		var moved := int(Vector2(sim.u_cx[0] - x0, sim.u_cy[0] - y0).length()) / 1024
		if mode == "atk":
			if first < 0 or moved_first < 5 or sim.stat_lof_walk == 0:
				_fail("lof: the attack order did not walk round the house for a line (first shot tick %d, walked %d m, walk ticks %d)" % [first, moved_first, sim.stat_lof_walk])
			if thru * 10 > shots:
				_fail("lof: %d of %d balls drawn across a house" % [thru, shots])
		elif shots > 0 or moved > 2:
			_fail("lof: fire at will with no line shot %d balls or moved %d m" % [shots, moved])
	var sb := BattleSim.new()
	sb.setup(Probe.scenario("bow", "town", 40, "atk"), 7)
	sb.queue_order(BattleSim.make_attack_order(0, 0, 1, 0))
	sb.step()
	if not sb.lob_over_wall(0, 1):
		_fail("lof: the bow line's shot over the house is not a lob")
	var bx: int = sb.u_cx[0]
	var by: int = sb.u_cy[0]
	for k in 100:
		sb.step()
	if sb.stat_shots == 0 or int(Vector2(sb.u_cx[0] - bx, sb.u_cy[0] - by).length()) / 1024 > 3:
		_fail("lof: the bow line did not lob over the house from where it stands (%d shots)" % sb.stat_shots)
	print("lof: checked (musket walk, fire at will, bow lob)")
	_check_cover2()


## Cover and line of fire, second pass (docs/design/battle_sim.md "Cover and line of fire, second pass (as built,
## 2026-11-06)"): (1) light cover is real for a musket line: behind a 1.3 m yard wall shot from beyond it loses a
## quarter fewer men or more in 30 s than in the open (about half, measured), from the open side nothing; (2) the fire
## spot is scored: a tall wall before the target, a low wall on the far side of the two ways round: the spot is the
## covered one (without the low wall, the other), and the line walks there and fires; (3) the siege AI's short step:
## a defending musket line with no line of fire at a seen attacker in reach steps under 14 m to a spot with one.
func _check_cover2() -> void:
	const AP := preload("res://sim/ai_profile.gd")
	const SiegeAI := preload("res://sim/siege_ai.gd")
	var Probe = load("res://tests/lof_probe.gd")
	# (1) Light cover.
	var lost := {}
	var line_stops := {}
	for cs in ["open", "front", "behind"]:
		var tot := 0
		var stops := 0
		for sd in [1, 2]:
			var rk := []
			if cs != "open":
				for x in range(180, 221, 2):
					rk.append([x, 163, 1, 13])
			var sy := 233 if cs != "behind" else 90
			var sc := {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
				"terrain": {"kind": Terrain.K_FLAT, "rocks": rk},
				"units": [Scenarios.unit(0, UT.index_of("musketeers"), 60, 200, sy, Scenarios.FACE_UP if cs != "behind" else Scenarios.FACE_DOWN, 15),
					Scenarios.unit(1, UT.index_of("musketeers"), 40, 200, 160, Scenarios.FACE_DOWN, 10)]}
			var sim := BattleSim.new()
			sim.setup(sc, sd)
			sim.queue_order(BattleSim.make_fire_order(0, 1, 0))
			for k in 300:
				sim.step()
			tot += sim.u_count0[1] - sim.u_alive[1]
			stops += sim.stat_line_stop
		lost[cs] = tot
		line_stops[cs] = stops
	if lost["front"] * 4 > lost["open"] * 3 or line_stops["front"] == 0:
		_fail("cover2: a musket line behind a yard wall lost %d in 30 s against %d in the open (%d balls stopped)" % [lost["front"], lost["open"], line_stops["front"]])
	if line_stops["behind"] != 0:
		_fail("cover2: the yard wall behind the line stopped %d balls from the open side" % line_stops["behind"])
	# (2) The scored fire spot.
	var spots := {}
	for low in [0, -1]:
		var rk2 := []
		for x in range(190, 211, 2):
			for yy in [130, 132, 134, 136]:
				rk2.append([x, yy, 1, 50])
		if low != 0:
			for x in range(200 + low * 31 - 8, 200 + low * 31 + 9, 2):
				rk2.append([x, 152, 1, 13])
		var sc2 := {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
			"terrain": {"kind": Terrain.K_FLAT, "rocks": rk2},
			"units": [Scenarios.unit(0, UT.index_of("musketeers"), 40, 200, 165, Scenarios.FACE_UP, 10),
				Scenarios.unit(1, UT.index_of("w_pikemen"), 40, 200, 100, Scenarios.FACE_DOWN, 10),
				Scenarios.unit(0, UT.index_of("musketeers"), 10, 300, 60, Scenarios.FACE_DOWN, 5)]}
		var s2 := BattleSim.new()
		s2.setup(sc2, 3)
		s2.queue_order(BattleSim.make_attack_order(0, 0, 1, 0))
		s2.step()
		var sp: Vector3i = s2.fire_spot(0, 1)
		var face := FM.atan2_a(s2.u_cy[1] - sp.y, s2.u_cx[1] - sp.x)
		spots[low] = [sp, s2.cover_rating_front(sp.x, sp.y, face, 4 * 1024, s2.cover_who(0))]
		var x0: int = s2.u_cx[0]
		for k in 400:
			s2.step()
		if s2.stat_shots == 0 or absi(s2.u_cx[0] - x0) < 15 * 1024:
			_fail("cover2: the line did not walk round the wall to its spot and fire (low %d: %d shots, %d m aside)" % [low, s2.stat_shots, absi(s2.u_cx[0] - x0) / 1024])
	var sp0: Vector3i = spots[0][0]
	var sp1: Vector3i = spots[-1][0]
	if sp0.z == 0 or sp1.z == 0 or (sp0.x > 200 * 1024) == (sp1.x > 200 * 1024) or int(spots[-1][1]) < 1:
		_fail("cover2: the fire spot did not take the side with cover (open %s, with the low wall %s cover %d)" % [str(sp0), str(sp1), int(spots[-1][1])])
	# (3) The siege AI's step for a line.
	var sc3: Dictionary = Probe.town("musket", 40, "atk")
	var us: Array = sc3["units"]
	us[1]["type"] = UT.index_of("musketeers")
	us.append(Scenarios.unit(1, UT.index_of("musketeers"), 10, (int(us[0]["x_m"]) + int(us[1]["x_m"])) / 2 + 30,
		(int(us[0]["y_m"]) + int(us[1]["y_m"])) / 2, 0, 5))
	# (Third pass: the defender's front men see past the house from its post, LOF_MEN_ALL; the step is checked with only
	# its middle read, as the second pass built it.)
	var scr3: Script = BattleSim
	scr3.set("LOF_MEN_ALL", 0)
	var s3 := BattleSim.new()
	s3.setup(sc3, 7)
	s3.step()
	var hx: int = s3.u_ax[1]
	var hy: int = s3.u_ay[1]
	var kn := AP.row(AP.AVERAGE, 1)
	while (s3.tick + 7) % SiegeAI.S_LOF_STEP_EVERY >= kn[AP.UNIT_THINK]:
		s3.step()
	var lof0: bool = s3.lof_units(1, 0)
	SiegeAI._lof_step(s3, 1, kn, hx, hy)
	for k in 150:
		s3.step()
	var moved := int(Vector2(s3.u_ax[1] - hx, s3.u_ay[1] - hy).length()) / 1024
	var lof1: bool = s3.lof_units(1, 0)
	scr3.set("LOF_MEN_ALL", 1)
	if lof0 or not lof1 or moved > 22 or moved < 2:  # (third pass: a 20 m leash, S_LOF_LEASH)
		_fail("cover2: the defender's step for a line (line before %s, after %s, moved %d m)" % [str(lof0), str(lof1), moved])
	print("cover2: checked (light cover %d / %d lost, spot %s / %s, step %d m)" % [lost["front"], lost["open"], str(sp0), str(sp1), moved])
	_check_cover3()


## Cover and line of fire, third pass (2026-11-06; docs/design/battle_sim.md "Cover and line of fire, third pass"):
## (1) under fire the walk to a fire spot stops at LOF_SPOT_FIRE_GOOD of five front points (a musket line attacking a
## musket company behind a house fires sooner and walks less than stopping at four); (2) a formed line whose middle is
## behind a wall but whose flank files see takes the target and fires (it did not with only its middle read); (3) the
## cover chip's sim side: the units that shot at a unit (cover_shooters), and a house is no cover from its own garrison.
func _check_cover3() -> void:
	var Probe = load("res://tests/lof_probe.gd")
	var scr: Script = BattleSim
	var was_good: int = BattleSim.LOF_SPOT_FIRE_GOOD
	var res := {}
	# (The defenders behind the house are musketeers on town ground with the walkers in range: since shot takes cover
	# in a town firefight (2026-11-28, STREET_SHOT_ON) they step out to the house's corners at once, the walkers see
	# them and stop where they stand (first shots 30 ticks, walked 0 m, at 5 and at 4 alike). This check is about the
	# walk to a fire spot under fire, so it runs with that trigger off, as written; tests/determinism_test.gd
	# street-shot checks the trigger.)
	scr.set("STREET_SHOT_ON", 0)
	for good in [was_good, 4]:
		scr.set("LOF_SPOT_FIRE_GOOD", good)
		var ft := 0
		var wk := 0
		for dist in [40, 60, 100]:
			var sc: Dictionary = Probe.town("musket", dist, "atk")
			sc["units"][1]["type"] = UT.index_of("musketeers")
			var sim := BattleSim.new()
			sim.setup(sc, 7)
			sim.queue_order(BattleSim.make_attack_order(0, 0, 1, 0))
			var x0: int = sim.u_cx[0]
			var y0: int = sim.u_cy[0]
			var first := 900
			for k in 900:
				sim.step()
				if sim.stat_shots > 0:
					for p in sim.pr_t0.size():
						if sim.pr_t0[p] == sim.tick - 1 and sim.pr_unit[p] == 0 and sim.pr_t1[p] >= sim.tick:
							first = k
							break
				if first < 900:
					break
			ft += first
			wk += int(Vector2(sim.u_cx[0] - x0, sim.u_cy[0] - y0).length()) / 1024
		res[good] = [ft, wk]
	scr.set("LOF_SPOT_FIRE_GOOD", was_good)
	scr.set("STREET_SHOT_ON", 1)
	if int(res[was_good][0]) >= int(res[4][0]) or int(res[was_good][1]) >= int(res[4][1]):
		_fail("cover3: under fire the walk did not stop sooner at %d of 5 (first shots %s ticks, walked %s m) than at 4 (%s, %s)" % [
			was_good, res[was_good][0], res[was_good][1], res[4][0], res[4][1]])
	# (2) A partly seeing line: lof_probe's pikes half behind the house (moved out to x 226 / 230 m), a spotter of its
	# side seeing them: the line's middle has no line past the house corner, its left files have.
	var lines := {}
	for men_all in [0, 1]:
		scr.set("LOF_MEN_ALL", men_all)
		var shots := 0
		var lofs := 0
		for c in [[226, 60], [230, 40]]:
			var sc2: Dictionary = Probe.scenario("musket", "half", int(c[1]), "faw")
			sc2["units"][1]["x_m"] = int(c[0])
			sc2["units"].append(Scenarios.unit(0, UT.index_of("w_pikemen"), 20, 300, 230, 512, 10))
			var s2 := BattleSim.new()
			s2.setup(sc2, 3)
			s2.queue_order(BattleSim.make_fire_order(0, 0, 1))
			s2.step()
			if s2.lof_units(0, 1):
				lofs += 1
			for k in 200:
				s2.step()
			shots += s2.stat_shots
		lines[men_all] = [lofs, shots]
	scr.set("LOF_MEN_ALL", 1)
	if int(lines[0][0]) != 0 or int(lines[1][0]) != 2 or int(lines[1][1]) == 0 or int(lines[0][1]) != 0:
		_fail("cover3: the partly seeing line (middle only: lines %d of 2, %d shots; its front men too: %d of 2, %d shots)" % [
			lines[0][0], lines[0][1], lines[1][0], lines[1][1]])
	# (3) The chip's threats: who shot at the unit, and no cover from a garrison's own house.
	var sc3 := {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
		"terrain": {"kind": Terrain.K_FLAT},
		"units": [Scenarios.unit(0, UT.index_of("musketeers"), 40, 200, 230, Scenarios.FACE_UP, 10),
			Scenarios.unit(1, UT.index_of("musketeers"), 40, 200, 160, Scenarios.FACE_DOWN, 10)]}
	var s3 := BattleSim.new()
	s3.setup(sc3, 2)
	s3.queue_order(BattleSim.make_fire_order(0, 1, 1))
	s3.queue_order(BattleSim.make_fire_order(0, 0, 0))
	var none0: bool = s3.cover_shooters(0, 30).is_empty()
	for k in 200:
		s3.step()
	var sh: PackedInt32Array = s3.cover_shooters(0, 30)
	if not none0 or sh.size() != 1 or sh[0] != 1:
		_fail("cover3: cover_shooters (before %s, after %s)" % [str(none0), str(sh)])
	var st: BattleSim = BattleSim.new()
	st.setup(Probe.town("musket", 40, "atk"), 7)
	var skipped := 0
	var houses := 0
	for b in st.ob_dx.size():
		var face := FM.atan2_a(st.ob_iy[b] - st.ob_dy[b], st.ob_ix[b] - st.ob_dx[b])
		if st.cover_rating(st.ob_dx[b], st.ob_dy[b], face, BattleSim.COVW_LINE) != 2:
			continue
		houses += 1
		if st.cover_rating(st.ob_dx[b], st.ob_dy[b], face, BattleSim.COVW_LINE, b) == 0:
			skipped += 1
	if houses == 0 or skipped * 2 < houses:
		_fail("cover3: a house gave cover from its own garrison (%d of %d door steps still covered)" % [houses - skipped, houses])
	# (4) Rubble with some height: a breach's heap 3 m before a musket line shot at from beyond (cells turned to
	# rubble where the yard wall's rocks were laid), against flat rubble (RUBBLE_H 0) and from the open side.
	var was_h: int = BattleSim.RUBBLE_H
	var rlost := {}
	var rrate := {}
	for cs in ["flat", "heap", "behind"]:
		scr.set("RUBBLE_H", 0 if cs == "flat" else was_h)
		var tot := 0
		for sd in [1, 2]:
			var rk2 := []
			for x in range(180, 221, 2):
				rk2.append([x, 163, 1, 13])
			var sy := 233 if cs != "behind" else 90
			var sc4 := {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
				"terrain": {"kind": Terrain.K_FLAT, "rocks": rk2},
				"units": [Scenarios.unit(0, UT.index_of("musketeers"), 60, 200, sy, Scenarios.FACE_UP if cs != "behind" else Scenarios.FACE_DOWN, 15),
					Scenarios.unit(1, UT.index_of("musketeers"), 40, 200, 160, Scenarios.FACE_DOWN, 10)]}
			var s4 := BattleSim.new()
			s4.setup(sc4, sd)
			for c in s4.obs.size():
				if MapGen.is_land(s4.obs[c]):
					s4.obs[c] = MapGen.C_RUBBLE
					s4.rub_n += 1
			if sd == 1:
				rrate[cs] = s4.cover_rating_front(s4.u_ax[1], s4.u_ay[1], FM.atan2_a(s4.u_cy[0] - s4.u_ay[1], s4.u_cx[0] - s4.u_ax[1]), 4 * 1024, BattleSim.COVW_LINE)
			s4.queue_order(BattleSim.make_fire_order(0, 1, 0))
			for k in 300:
				s4.step()
			tot += s4.u_count0[1] - s4.u_alive[1]
		rlost[cs] = tot
	scr.set("RUBBLE_H", was_h)
	if rlost["heap"] * 4 > rlost["flat"] * 3 or int(rrate["heap"]) != 1 or int(rrate["flat"]) != 0 or int(rrate["behind"]) != 0:
		_fail("cover3: rubble as cover (lost behind the heap %d, flat rubble %d, shot from the open side %d; ratings %s)" % [
			rlost["heap"], rlost["flat"], rlost["behind"], str(rrate)])
	print("cover3: checked (stop under fire %s against %s, partly seeing line %s, shooters %s, garrison houses %d / %d, rubble lost %s ratings %s)" % [
		str(res[was_good]), str(res[4]), str(lines), str(sh), skipped, houses, str(rlost), str(rrate)])
	_check_cover4()
	_check_strike()
	_check_suppress()


## Suppression's set piece (2026-11-06): 100 musketeers (side 0) at (200, 220) and a line of 100 (side 1) at (200, 160),
## 60 m apart on open ground (sup_probe's), a yard wall (1.3 m rocks) 3 m before side 1 when `wall`; `t1` side 1's type.
func _sup_sc(wall: bool, t1: String = "musketeers", skill: int = 1) -> Dictionary:
	var rk := [[20, 20, 1, 13]]
	if wall:
		for x in range(176, 225, 2):
			rk.append([x, 163, 1, 13])
	return {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 900, "ai_skill": [skill, skill],
		"terrain": {"kind": Terrain.K_FLAT, "rocks": rk},
		"units": [Scenarios.unit(0, UT.index_of("musketeers"), 100, 200, 220, Scenarios.FACE_UP, 25),
			Scenarios.unit(1, UT.index_of(t1), 100, 200, 160, Scenarios.FACE_DOWN, 25)]}


## Suppression (2026-11-06; docs/design/battle_sim.md "Suppression (as built, 2026-11-06)"): (1) the meter rises under
## fire (side 1 holding its fire: suppressed within 3 s, its meter averaging lower behind a yard wall than in the open)
## and decays faster in heavy cover; (2) suppressed slows a musket line's volleys (its meter held at the suppressed
## level: fewer shots in 33 s, before its target breaks); (3) pinned: no charge (a pinned rodelero block on an attack order crawls at
## SUPP_SPEED_PIN % of the walk, no run; a move order moves it at the walk); (4) recovery: the fire stops and the line is clear again within 25 s;
## (5) Easy: no suppression at all (sup_on 0, no meter) and the state hash as with SUPP_FORCE 0.
func _check_suppress() -> void:
	var scr: Script = BattleSim
	# (1) The meter, open and behind a wall; (4) recovery once the fire stops.
	var avg := {}
	var first := -1
	var clear_t := -1
	var at_stop := -1
	for wall in [false, true]:
		var sum := 0
		var sim := BattleSim.new()
		sim.setup(_sup_sc(wall), 1)
		sim.queue_order(BattleSim.make_fire_order(0, 0, 1))
		sim.queue_order(BattleSim.make_fire_order(0, 1, 0))
		for k in 200:
			sim.step()
			sum += sim.u_sup[1]
			if not wall and first < 0 and sim.supp_state(1) >= BattleSim.SUP_SUPP:
				first = k
		avg[wall] = sum / 200
		if not wall:
			at_stop = sim.supp_state(1)
			sim.queue_order(BattleSim.make_fire_order(sim.tick, 0, 0))
			for k in 250:
				sim.step()
				if clear_t < 0 and sim.supp_state(1) == BattleSim.SUP_NONE:
					clear_t = k
	var dec := {}
	for cov in [0, 2]:
		var sd := BattleSim.new()
		sd.setup(_sup_sc(false), 1)
		sd.step()
		sd.u_sup[1] = 800
		sd.u_sut[1] = sd.tick
		sd.u_suc[1] = cov
		sd.u_sct[1] = sd.tick + 100000
		for k in 50:
			sd.step()
		dec[cov] = sd.u_sup[1]
	if first < 0 or first > 30 or int(avg[true]) >= int(avg[false]) or int(dec[2]) >= int(dec[0]) or at_stop < 1 or clear_t < 0 or clear_t > 250:
		_fail("suppress: the meter (suppressed at tick %d; average open %d, behind the wall %d; after 5 s quiet open %d, heavy %d; state when the fire stopped %d, clear after %d ticks)" % [
			first, avg[false], avg[true], dec[0], dec[2], at_stop, clear_t])
	# (2) Suppressed: fewer volleys.
	var shots := {}
	for held in [false, true]:
		var s2 := BattleSim.new()
		s2.setup(_sup_sc(false), 2)
		s2.queue_order(BattleSim.make_fire_order(0, 0, 1))
		s2.queue_order(BattleSim.make_fire_order(0, 1, 0))
		var n := 0
		for k in 330:
			if held:
				s2.u_sup[0] = 600
				s2.u_sut[0] = s2.tick
			var a0: int = s2.u_ammo[0]
			s2.step()
			n += a0 - s2.u_ammo[0]
		shots[held] = n
	if int(shots[true]) * 100 > int(shots[false]) * 85:
		_fail("suppress: a suppressed musket line fires %d shots in 33 s against %d" % [shots[true], shots[false]])
	# (3) Pinned: no charge, a move order at the walk.
	var moved := {}
	for mode in ["free", "pinned", "pinned_move"]:
		var s3 := BattleSim.new()
		s3.setup(_sup_sc(false, "rodeleros"), 3)
		s3.queue_order(BattleSim.make_fire_order(0, 0, 0))
		if mode == "pinned_move":
			s3.queue_order(BattleSim.make_move_order(0, 1, 200 * 1024, 120 * 1024, Scenarios.FACE_DOWN, 20 * 1024, 1))
		else:
			s3.queue_order(BattleSim.make_attack_order(0, 1, 0, 1))
		var y0: int = s3.u_ay[1]
		for k in 100:
			if mode != "free":
				s3.u_sup[1] = 1000
				s3.u_sut[1] = s3.tick
			s3.step()
		moved[mode] = absi(s3.u_ay[1] - y0) / 1024
	var walk_m: int = UT.stat(UT.index_of("rodeleros"), "walk") * 10 / 100  # (metres in 10 s at the walk)
	var crawl_m: int = walk_m * BattleSim.SUPP_SPEED_PIN / 100
	if int(moved["free"]) < 15 or int(moved["pinned"]) > crawl_m + 1 or int(moved["pinned"]) >= int(moved["free"]) \
			or int(moved["pinned_move"]) < walk_m / 2 or int(moved["pinned_move"]) > walk_m + 2:
		_fail("suppress: pinned (the charge moved %d m free, %d m pinned (the crawl %d m); a move order pinned %d m, the walk %d m)" % [
			moved["free"], moved["pinned"], crawl_m, moved["pinned_move"], walk_m])
	# (5) Easy: none at all.
	var hs := {}
	for v in [-1, 0]:
		scr.set("SUPP_FORCE", v)
		var s5 := BattleSim.new()
		s5.setup(_sup_sc(false, "musketeers", 0), 1)
		s5.queue_order(BattleSim.make_fire_order(0, 0, 1))
		s5.queue_order(BattleSim.make_fire_order(0, 1, 0))
		for k in 300:
			s5.step()
		hs[v] = [s5.sup_on, s5.sup_used, s5.u_sup[1], s5.state_hash()]
	scr.set("SUPP_FORCE", -1)
	if int(hs[-1][0]) != 0 or int(hs[-1][1]) != 0 or int(hs[-1][2]) != 0 or int(hs[-1][3]) != int(hs[0][3]):
		_fail("suppress: Easy has suppression (%s, forced off %s)" % [str(hs[-1]), str(hs[0])])
	print("suppress: checked (suppressed at tick %d, meter average open %d / wall %d, 5 s quiet open %d / heavy %d, clear %d ticks after; shots %d / suppressed %d; moved free %d m, pinned %d m, pinned on a move %d m; Easy %s)" % [
		first, avg[false], avg[true], dec[0], dec[2], clear_t, shots[false], shots[true], moved["free"], moved["pinned"], moved["pinned_move"], str(hs[-1])])
	_check_suppress2()


## Suppression, second pass (2026-11-06; docs/design/battle_sim.md "Suppression, second pass (as built, 2026-11-06)"):
## (6) the pin holds through the shooters' reload: a silent line 60 m from a musket company on fire at will, once
## pinned, stays pinned the next 10 s (the musket's reload is 12 s) in 3 seeds; with SUPP_QUIET_RELOAD 0 (the first
## pass's 2 s quiet) it is pinned later or for less; (7) the charge into a pinned unit keeps its run: a pinned rodelero
## block charging a pinned musket line moves at least twice as far in 10 s as one charging an unpinned line (the crawl),
## and the pinned line's balls feed nothing into its meter (its balls into another unit at its 35 % share);
## (8) a garrison can be suppressed, never pinned: a held building's meter stops below SUPP_T_PIN under any fire and
## decays at the open rate (not doubled), while a line in heavy cover outside a building is still pinned and doubled.
func _check_suppress2() -> void:
	var scr: Script = BattleSim
	# (6) The pin holds through the reload.
	var held := {}
	var firsts := {}
	for qr in [1, 0]:
		scr.set("SUPP_QUIET_RELOAD", qr)
		var h := 0
		var fs: Array = []
		for sd in [1, 2, 3]:
			var sim := BattleSim.new()
			sim.setup(_sup_sc(false), sd)
			sim.queue_order(BattleSim.make_fire_order(0, 0, 1))
			sim.queue_order(BattleSim.make_fire_order(0, 1, 0))
			var fp := -1
			for k in 400:
				sim.step()
				if fp < 0 and sim.supp_state(1) == BattleSim.SUP_PIN:
					fp = k
				elif fp >= 0 and k <= fp + 100 and sim.supp_state(1) == BattleSim.SUP_PIN:
					h += 1
			fs.append(fp)
		held[qr] = h
		firsts[qr] = fs
	scr.set("SUPP_QUIET_RELOAD", 1)
	if int(held[1]) < 290 or int(held[0]) >= int(held[1]) or (firsts[1] as Array).has(-1):
		_fail("suppress2: the pin through the reload (pinned at %s, held %d of 300 ticks; the first pass's quiet: at %s, %d)" % [
			str(firsts[1]), held[1], str(firsts[0]), held[0]])
		return
	# (7) The charge into a pinned unit keeps its run.
	var ran := {}
	for tp in [0, 1]:
		var s3 := BattleSim.new()
		s3.setup(_sup_sc(false, "rodeleros"), 3)
		s3.queue_order(BattleSim.make_fire_order(0, 0, 1))
		s3.queue_order(BattleSim.make_attack_order(0, 1, 0, 1))
		var y0: int = s3.u_ay[1]
		for k in 100:
			if k < 5:
				s3.u_sup[1] = 1000
				s3.u_sut[1] = s3.tick
			if tp == 1:
				s3.u_sup[0] = 1000
				s3.u_sut[0] = s3.tick
			s3.step()
		ran[tp] = absi(s3.u_ay[1] - y0) / 1024
	var s7 := BattleSim.new()
	s7.setup(_sup_sc(false, "rodeleros"), 3)
	s7.queue_order(BattleSim.make_attack_order(0, 1, 0, 1))
	s7.step()
	s7.step()
	var mty: int = s7.u_type[0]
	var g := [0, 0]
	for tp in [0, 1]:
		s7.u_sus[0] = BattleSim.SUP_PIN if tp == 1 else BattleSim.SUP_NONE
		s7.u_sup[1] = 0
		s7._supp_add(1, BattleSim.SUPP_HIT, 0, mty, false, s7._supp_share(0, s7.tick))
		g[tp] = s7.u_sup[1]
	var share_pin: int = s7._supp_share(0, s7.tick)
	if int(ran[1]) < 2 * int(ran[0]) or int(ran[1]) < 20 or g[0] <= 0 or g[1] != 0 or share_pin != BattleSim.SUPP_FIRE_PIN:
		_fail("suppress2: the charge into a pinned unit (moved %d m against %d m at an unpinned one; a hit gains %d, from the pinned target %d; its share %d %%)" % [
			ran[1], ran[0], g[0], g[1], share_pin])
		return
	# (8) A garrison: suppressed, never pinned; its decay not doubled.
	var res := {}
	for garr in [true, false]:
		var s8 := BattleSim.new()
		s8.setup(_sup_sc(false), 1)
		s8.step()
		if s8.u_occ.size() < s8.n_units:
			s8.u_occ.resize(s8.n_units)
		s8.occ_on = 1
		s8.u_occ[1] = 1 if garr else 0
		s8.u_suc[1] = 2
		s8.u_sct[1] = s8.tick + 100000
		var top := 0
		var st := 0
		for k in 200:
			s8._supp_add(1, BattleSim.SUPP_HIT, 0, s8.u_type[0], false)
			s8._supp_add(1, BattleSim.SUPP_HIT, 0, s8.u_type[0], false)
			s8._supp_add(1, BattleSim.SUPP_HIT, 0, s8.u_type[0], false)
			s8._supp_tick()
			s8.tick += 1
			top = maxi(top, s8.u_sup[1])
			st = maxi(st, s8.u_sus[1])
		s8.u_sup[1] = 700
		s8.u_suh[1] = -1000
		s8.u_sut[1] = -1000
		for k in 20:
			s8._supp_tick()
			s8.tick += 1
		res[garr] = [top, st, s8.u_sup[1]]
	if int(res[true][0]) >= BattleSim.SUPP_T_PIN or int(res[true][1]) != BattleSim.SUP_SUPP or int(res[false][1]) != BattleSim.SUP_PIN \
			or int(res[true][2]) <= int(res[false][2]):
		_fail("suppress2: a garrison (peak %d, state %d, after 2 s quiet %d) against a line in heavy cover (peak %d, state %d, %d)" % [
			res[true][0], res[true][1], res[true][2], res[false][0], res[false][1], res[false][2]])
		return
	print("PASS suppress2: the pin held %d of 300 ticks after it began (pinned at %s; the first pass's quiet %d, at %s); the charge into a pinned line %d m in 10 s against %d m (the crawl), a pinned line's hit gains 0 against %d; a garrison peaks at %d (suppressed), a heavy-cover line %d (pinned); 2 s quiet from 700: %d against %d" % [
		held[1], str(firsts[1]), held[0], str(firsts[0]), ran[1], ran[0], g[0], res[true][0], res[false][0], res[true][2], res[false][2]])



## Shots strike the walls they cross (2026-11-06; docs/design/battle_sim.md "Shots strike the walls they cross (as built,
## 2026-11-06)"), a Rome town (seed 303, level 1) on flat ground, no AI, the towers' engines holding: (1) a stone
## thrower 120 m out aimed at 60 spearmen 14 m inside a walls-2 tower (behind it from the battery): the arc meets the
## tower (art_arc_strike, the cell a tower's), its stones strike it (stat_strikes; the shatter in the view's ring),
## the stretch the tower joins loses hit points and the men lose fewer than with ARC_STRIKE_ON 0 (every stone through);
## (2) the same battery 160 m out from walls 1 (the palisade) aimed at men 30 m inside: the arc clears it, no strike,
## the stones come down among them; (3) a culverin's ball fired flat at men behind a shut gate (put in flight by hand:
## a gun refuses a shot with no line) strikes the gate (its hit points fall) and kills nobody behind it.
func _strike_sc(walls: int, ty: int, tower: bool, d_m: int, in_m: int) -> Dictionary:
	var city := {"seed": 303, "level": 1, "walls": walls, "bld": [1, 2, 4]}
	var terr := {"kind": Terrain.K_FLAT, "seed": 303 * 7 + 3, "forest": 0, "ground": 1}
	var att := [[ty, UT.size_of(ty)]]
	for k in 16:
		att.append([UT.SPEAR, 160])  # (room: the field grows with the attackers' layout; replaced below)
	var sc: Dictionary = Scenarios.settlement(city, terr, att, [[UT.SPEAR, 60]], 1, [])["scenario"]
	sc.erase("deploy_zones")
	var probe := BattleSim.new()
	probe.setup(sc, 1)
	for sg in probe.ws_x0.size():
		var mx: int = (probe.ws_x0[sg] + probe.ws_x1[sg]) / 2
		var my: int = (probe.ws_y0[sg] + probe.ws_y1[sg]) / 2
		if tower:
			if probe.ws_nb[sg * 2] < 0:
				continue
			mx = probe.ws_jx[sg * 2]
			my = probe.ws_jy[sg * 2]
		var dc: int = FM.cos_a(probe.ws_dir[sg])
		var ds: int = FM.sin_a(probe.ws_dir[sg])
		var tx: int = mx - dc * in_m * 1024 / FM.TRIG_ONE
		var tyy: int = my - ds * in_m * 1024 / FM.TRIG_ONE
		var bx: int = tx + dc * d_m * 1024 / FM.TRIG_ONE
		var by: int = tyy + ds * d_m * 1024 / FM.TRIG_ONE
		var ok := true
		for q in [[tx, tyy, 2], [bx, by, 6]]:
			for i in range(-int(q[2]), int(q[2]) + 1, 2):
				for j in range(-int(q[2]), int(q[2]) + 1, 2):
					var xx: int = int(q[0]) + i * 1024
					var yy: int = int(q[1]) + j * 1024
					if xx < 4096 or yy < 4096 or xx > probe.field_w - 4096 or yy > probe.field_h - 4096 \
							or probe.obs_kind(xx, yy) != MapGen.C_OPEN:
						ok = false
		if not ok:
			continue
		sc["units"] = [Scenarios.unit(0, ty, UT.size_of(ty), bx / 1024, by / 1024, FM.atan2_a(tyy - by, tx - bx)),
			Scenarios.unit(1, UT.SPEAR, 60, tx / 1024, tyy / 1024, FM.atan2_a(by - tyy, bx - tx))]
		sc["orders"] = [Scenarios.attack(0, 0, 1, 0)]
		sc["strike_sg"] = sg
		return sc
	return {}


func _strike_run(sc: Dictionary, on: int, ticks: int) -> Dictionary:
	var scr: Script = BattleSim
	scr.set("ARC_STRIKE_ON", on)
	var sim := BattleSim.new()
	sim.setup(sc, 7)
	for o in sim.n_units:
		if sim.u_side[o] == 1:
			sim.u_fire[o] = 0
	var sg: int = int(sc["strike_sg"])
	var hp0: int = sim.ws_hp[sg]
	var tw0 := 0  # (Towers that fall, 2026-11-07: a blow on a tower is the tower's now, not its stretch's)
	for t in sim.tw_hp.size():
		tw0 += sim.tw_hp[t]
	var arc: int = sim.art_arc_strike(0, 1)
	var arc_k := -1
	if arc >= 0:
		var nf: Vector2i = sim._near_face(1, sim.e_x[sim.u_eng0[0]], sim.e_y[sim.u_eng0[0]], sim.u_cx[1], sim.u_cy[1])
		var ex: int = sim.e_x[sim.u_eng0[0]]
		var ey: int = sim.e_y[sim.u_eng0[0]]
		var dd := maxi(FM.approx_len(nf.x - ex, nf.y - ey), 1)
		arc_k = sim.obs_kind(ex + (nf.x - ex) * arc / dd, ey + (nf.y - ey) * arc / dd)
	var fxh: int = sim.fx_head
	var shatter := 0
	var tower_strikes := 0
	for k in ticks:
		sim.step()
		while fxh != sim.fx_head:
			if sim.fx_k[fxh] == BattleSim.FXK_STRIKE:
				shatter += 1
				if sim.obs_kind(sim.fx_x[fxh], sim.fx_y[fxh]) == MapGen.C_TOWER:
					tower_strikes += 1
			fxh = (fxh + 1) % BattleSim.FX_CAP
	scr.set("ARC_STRIKE_ON", 1)
	var tw1 := 0
	for t in sim.tw_hp.size():
		tw1 += sim.tw_hp[t]
	return {"arc": arc, "arc_k": arc_k, "stones": sim.stat_stones, "strikes": sim.stat_strikes, "shatter": shatter,
		"tower": tower_strikes, "dmg": (hp0 - sim.ws_hp[sg] + tw0 - tw1) / 100, "lost": 60 - sim.u_alive[1], "hash": sim.state_hash()}


func _check_strike() -> void:
	# (1) A stone aimed past a walls-2 tower strikes the tower. (2026-11-07: with every stone through, those landing
	# on the tower's own cells still hurt it now that towers have hit points: less than the strikes do.)
	var sc1 := _strike_sc(2, UT.STONE, true, 120, 14)
	if sc1.is_empty():
		_fail("strike: no walls-2 tower with open ground 14 m inside and 120 m out")
		return
	var on := _strike_run(sc1, 1, 700)
	var off := _strike_run(sc1, 0, 700)
	if int(on["arc"]) < 0 or int(on["arc_k"]) != MapGen.C_TOWER or int(on["strikes"]) < 3 or int(on["tower"]) < 3 \
			or int(on["dmg"]) <= 0 or int(on["lost"]) >= int(off["lost"]) or int(off["strikes"]) != 0 or int(off["dmg"]) >= int(on["dmg"]):
		_fail("strike: past a walls-2 tower (on %s, off %s)" % [str(on), str(off)])
		return
	var again := _strike_run(sc1, 1, 700)
	if int(again["hash"]) != int(on["hash"]):
		_fail("strike: the repeat diverged")
		return
	# (2) A high lob over a low palisade passes.
	var sc2 := _strike_sc(1, UT.STONE, false, 160, 30)
	if sc2.is_empty():
		_fail("strike: no palisade stretch with open ground 30 m inside and 160 m out")
		return
	var lob := _strike_run(sc2, 1, 700)
	if int(lob["arc"]) >= 0 or int(lob["stones"]) < 6 or int(lob["strikes"]) * 5 > int(lob["stones"]) or int(lob["lost"]) <= 0:
		_fail("strike: the lob over the palisade (%s)" % str(lob))
		return
	# (3) A flat ball into a shut gate hits the gate.
	var city := {"seed": 303, "level": 1, "walls": 2, "bld": [1, 2, 4]}
	var terr := {"kind": Terrain.K_FLAT, "seed": 303 * 7 + 3, "forest": 0, "ground": 1}
	var gun := UT.index_of("field_gun")
	var sc3: Dictionary = Scenarios.settlement(city, terr, [[gun, UT.size_of(gun)]], [[UT.SPEAR, 60]], 1, [])["scenario"]
	sc3.erase("deploy_zones")
	var s3 := BattleSim.new()
	s3.setup(sc3, 3)
	var g := 0
	var gc := Vector2i(s3.g_x[g], s3.g_y[g])
	var gd: int = s3.g_dir[g]
	var ox: int = FM.cos_a(gd)
	var oy: int = FM.sin_a(gd)
	var gu := -1
	var tu := -1
	for u in s3.n_units:
		if s3.u_side[u] == 0 and s3.u_neng[u] > 0 and gu < 0:
			gu = u
		elif s3.u_side[u] == 1 and tu < 0 and s3.u_neng[u] == 0:
			tu = u
	var hp_g0: int = s3.g_hp[g]
	var alive0 := 0
	for u in s3.n_units:
		if s3.u_side[u] == 1:
			alive0 += s3.u_alive[u]
	var p: int = s3.pr_free
	s3.pr_free = s3.pr_next[p]
	s3.pr_count += 1
	s3.pr_sx[p] = gc.x + ox * 100 * 1024 / FM.TRIG_ONE
	s3.pr_sy[p] = gc.y + oy * 100 * 1024 / FM.TRIG_ONE
	s3.pr_x[p] = gc.x - ox * 15 * 1024 / FM.TRIG_ONE
	s3.pr_y[p] = gc.y - oy * 15 * 1024 / FM.TRIG_ONE
	s3.pr_t0[p] = s3.tick
	s3.pr_t1[p] = s3.tick
	s3.pr_unit[p] = gu
	s3.pr_ty[p] = s3.u_type[gu]
	s3.pr_tu[p] = tu
	s3.pr_ak[p] = -1
	var gst: int = s3.g_state[g]
	s3._land(p)
	var alive1 := 0
	for u in s3.n_units:
		if s3.u_side[u] == 1:
			alive1 += s3.u_alive[u]
	if gst != BattleSim.GATE_CLOSED or s3.g_hp[g] >= hp_g0 or alive1 != alive0:
		_fail("strike: a ball into the shut gate (state %d, hp %d -> %d, the defenders %d -> %d)" % [gst, hp_g0, s3.g_hp[g], alive0, alive1])
		return
	print("PASS strike: past a walls-2 tower %d stones, %d struck (%d on the tower), the stretch and the tower lost %d hp, %d men lost (every stone through: %d stones, %d struck, %d lost); over the palisade from 160 m %d stones, %d struck, %d lost; a ball into the shut gate %d -> %d hp, nobody behind hit" % [
		on["stones"], on["strikes"], on["tower"], on["dmg"], on["lost"], off["stones"], off["strikes"], off["lost"],
		lob["stones"], lob["strikes"], lob["lost"], hp_g0 / 100, s3.g_hp[g] / 100])


## A field set piece of the fourth pass: 60 musketeers (side 0) at (200, 200) shooting at a line of 40 (side 1) at
## (200, 158); a yard wall (1.3 m rocks, 2 m apart) across x 186-214 at y 168, 10 m before the line (too far for
## the formed line's chests to be behind it at 42 m: the chest line clears it beyond about 7 m); a far rock so the
## obstacle grid is on.
func _c4_sc() -> Dictionary:
	var rk := [[20, 20, 1, 13]]
	for x in range(186, 215, 2):
		rk.append([x, 168, 1, 13])
	return {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
		"terrain": {"kind": Terrain.K_FLAT, "rocks": rk},
		"units": [Scenarios.unit(0, UT.index_of("musketeers"), 60, 200, 200, Scenarios.FACE_UP, 15),
			Scenarios.unit(1, UT.index_of("musketeers"), 40, 200, 158, Scenarios.FACE_DOWN, 10)]}


## Cover and line of fire, fourth pass (2026-11-06; docs/design/battle_sim.md "Cover and line of fire, fourth pass"):
## (1) lines fight from cover: a musket line halted under fire (and one standing on an attack order) 10 m behind a
## yard wall sends men to its lee (none with LINE_COVER_ON 0), loses fewer, and its men go back to their places once the
## shooters are out of shot; (2) a West breach's heap blinds neither side (breach_rub's set piece: the line 5 m inside the breached
## stretch, 60 musketeers 40 m outside, 2 m lower; each has a line of fire at the other and shoots; the third pass's
## RUBBLE_AIM_BLOCK printed for reference) and still shelters (fewer lost than over flat rubble); (3) the stand-here
## check's fronts (_third_fronts: in a shooter's arc and range, not behind it, not the target's own); (4) return fire:
## a musket line on an attack order at a pike block, shot at from the side by a musket line, answers it
## (RETURN_FIRE_ON 0: it keeps its target and the side line loses none).
func _check_cover4() -> void:
	var scr: Script = BattleSim
	# (1) Lines fight from cover.
	var lost := {}
	var lee := {}
	var back := -2
	for on in [1, 0]:
		scr.set("LINE_COVER_ON", on)
		var tot := 0
		var men := 0
		for mode in ["halt", "atk"]:
			for sd in [1, 2]:
				var sim := BattleSim.new()
				sim.setup(_c4_sc(), sd)
				if mode == "atk":
					sim.queue_order(BattleSim.make_attack_order(0, 1, 0, 0))
				for k in 300:
					sim.step()
					if k == 119:
						# (12 s in, under fire: the men in the wall's lee.)
						var bs: int = sim.u_slot_base[1]
						for s_ in sim.u_alive[1]:
							var i: int = sim.slot_soldier[bs + s_]
							if sim.pos_y[i] >= 164 * 1024 and sim.pos_y[i] < 168 * 1024 and sim.pos_x[i] >= 184 * 1024 and sim.pos_x[i] <= 216 * 1024:
								men += 1
				tot += sim.u_count0[1] - sim.u_alive[1]
				if on == 1 and mode == "halt" and sd == 1:
					# The threat ends (the shooters out of shot): back to its places.
					sim.u_ammo[0] = 0
					for k in 200:
						sim.step()
					back = sim.u_cvb[1]
		lost[on] = tot
		lee[on] = men
	scr.set("LINE_COVER_ON", 1)
	if int(lee[1]) < 8 or int(lee[0]) > 2 or int(lost[1]) >= int(lost[0]) or back != -1:
		_fail("cover4: lines from cover (men in the wall's lee %d, off %d; lost %d, off %d; spots after the fire stopped %d)" % [
			lee[1], lee[0], lost[1], lost[0], back])
	# (2) A West breach's heap.
	var BR = load("res://tests/lof_probe.gd")
	var bsc: Dictionary = BR.breach_scenario("inside")
	var was_ab: int = BattleSim.RUBBLE_AIM_BLOCK
	var was_h: int = BattleSim.RUBBLE_H
	var see := {}
	for ab in [0, 1]:
		scr.set("RUBBLE_AIM_BLOCK", ab)
		var sb := BattleSim.new()
		sb.setup(bsc, 1)
		sb._breach(int(bsc["_breach"]), -1)
		sb.step()
		see[ab] = [sb.lof_units(0, 1), sb.lof_units(1, 0)]
	scr.set("RUBBLE_AIM_BLOCK", was_ab)
	var blost := {}
	var bshots := 0
	for cs in ["heap", "flat"]:
		scr.set("RUBBLE_H", was_h if cs == "heap" else 0)
		var tot := 0
		for sd in [1, 2]:
			var sb2 := BattleSim.new()
			sb2.setup(bsc, sd)
			sb2._breach(int(bsc["_breach"]), -1)
			sb2.queue_order(BattleSim.make_fire_order(0, 1, 1))
			for k in 300:
				var n0: int = sb2.stat_shots
				sb2.step()
				if sb2.stat_shots > n0 and cs == "heap":
					for p in sb2.pr_t0.size():
						if sb2.pr_t0[p] == sb2.tick - 1 and sb2.pr_unit[p] == 1 and sb2.pr_t1[p] >= sb2.tick:
							bshots += 1
			tot += sb2.u_count0[1] - sb2.u_alive[1]
		blost[cs] = tot
	scr.set("RUBBLE_H", was_h)
	if not bool(see[0][0]) or not bool(see[0][1]) or bshots == 0 \
			or int(blost["heap"]) == 0 or int(blost["heap"]) >= int(blost["flat"]):
		_fail("cover4: the breach heap (lines across it %s, with the third pass's aim block %s; the line's shots %d; lost behind the heap %d, flat %d)" % [
			str(see[0]), str(see[1]), bshots, blost["heap"], blost["flat"]])
	# (3) The stand-here check's fronts: a musket line at (300, 100) facing west.
	var sc3 := {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
		"terrain": {"kind": Terrain.K_FLAT, "rocks": [[20, 20, 1, 13]]},
		"units": [Scenarios.unit(0, UT.index_of("musketeers"), 40, 200, 200, Scenarios.FACE_UP, 10),
			Scenarios.unit(1, UT.index_of("musketeers"), 40, 300, 100, 512, 10),
			Scenarios.unit(1, UT.index_of("w_pikemen"), 40, 200, 120, Scenarios.FACE_DOWN, 10)]}
	var s3 := BattleSim.new()
	s3.setup(sc3, 1)
	s3.step()
	var f_in: int = s3._third_fronts(0, 2, 230 * 1024, 100 * 1024)
	var f_back: int = s3._third_fronts(0, 2, 350 * 1024, 100 * 1024)
	var f_tgt: int = s3._third_fronts(0, 1, 230 * 1024, 100 * 1024)
	if f_in <= 0 or f_back != 0 or f_tgt != 0:
		_fail("cover4: the fronts of other shooters (in front %d, behind %d, its own target's %d)" % [f_in, f_back, f_tgt])
	# (4) Return fire (the stand-here walk off: it would walk out of the side line's front).
	var rf := {}
	scr.set("STAND_CHECK_ON", 0)
	for on in [1, 0]:
		scr.set("RETURN_FIRE_ON", on)
		var sc4 := {"width_m": 400, "height_m": 400, "ai_sides": [], "orders": [], "los": 1, "time_limit": 600,
			"terrain": {"kind": Terrain.K_FLAT, "rocks": [[20, 20, 1, 13]]},
			"units": [Scenarios.unit(0, UT.index_of("musketeers"), 60, 200, 200, Scenarios.FACE_UP, 15),
				Scenarios.unit(1, UT.index_of("w_pikemen"), 40, 200, 140, Scenarios.FACE_DOWN, 10),
				Scenarios.unit(1, UT.index_of("musketeers"), 40, 270, 200, 512, 10)]}
		var s4 := BattleSim.new()
		s4.setup(sc4, 1)
		s4.queue_order(BattleSim.make_attack_order(0, 0, 1, 0))
		s4.queue_order(BattleSim.make_fire_order(0, 2, 1))
		for k in 200:
			s4.step()
		rf[on] = [s4.u_ftarget[0], s4.u_count0[2] - s4.u_alive[2], s4.stat_return_fire, s4.u_target[0], s4.u_state[0]]
	scr.set("RETURN_FIRE_ON", 1)
	scr.set("STAND_CHECK_ON", 1)
	if int(rf[1][0]) != 2 or int(rf[1][1]) == 0 or int(rf[1][3]) != 1 or int(rf[0][0]) != 1 or int(rf[0][1]) != 0:
		_fail("cover4: return fire (on: fire target %d, the side line lost %d, order target %d; off: fire target %d, lost %d)" % [
			rf[1][0], rf[1][1], rf[1][3], rf[0][0], rf[0][1]])
	print("cover4: checked (lines from cover: lee men %s lost %s; breach heap: lines %s / aim block %s, shots %d, lost %s; fronts %d / %d / %d; return fire %s)" % [
		str(lee), str(lost), str(see[0]), str(see[1]), bshots, str(blost), f_in, f_back, f_tgt, str(rf)])


## The three play scenarios in the Tests and benchmarks menu (docs/AI.md 44.1, 44.5, 44.6; 2026-11-05): each has a
## title, is listed in Scenarios.IDS, and loads and runs 60 s (600 ticks) of both AI sides with units moving and
## both sides still on the field, without a script error.
func _check_play_scenarios() -> void:
	for id in ["play_field", "salvo_field", "ambush_field"]:
		if not Scenarios.IDS.has(id) or Scenarios.title(id) == id:
			_fail("%s: not listed in the menu with a title" % id)
			continue
		var sim := BattleSim.new()
		sim.setup(Scenarios.make(id), 7)
		var x0: Array = []
		for u in sim.n_units:
			x0.append(sim.u_cy[u])
		for _t in 600:
			sim.step()
		var moved := 0
		var alive := [0, 0]
		for u in sim.n_units:
			if sim.u_cy[u] != x0[u]:
				moved += 1
			if sim.u_alive[u] > 0:
				alive[sim.u_side[u]] += 1
		if moved < sim.n_units / 2 or alive[0] == 0 or alive[1] == 0:
			_fail("%s: after 60 s %d of %d units moved, alive %s" % [id, moved, sim.n_units, str(alive)])


## Per-side unit names (west.gd UNIT_NAMES): a Miskito side's list and the battle HUD's cards name its units
## Miskito; the other side keeps the row names; Rome has no Names button.
func _check_names() -> void:
	const CustomBattle := preload("res://game/custom/custom_battle.gd")
	const PackView := preload("res://game/campaign/pack_view.gd")
	const BattleScr := preload("res://game/battle.gd")
	var st := CS.default_setup(3)
	CS.set_pack(st, "west")
	st["sides"][0]["armies"][0]["units"] = [["musketeers", 100], ["native_warriors", 80], ["chieftain", 40]]
	st["sides"][1]["armies"][0]["units"] = [["musketeers", 100], ["native_warriors", 80]]
	if CS.names_of(st, 0) != "" or CS.unit_label(st, 0, "musketeers") != "Musketeers":
		_fail("names: a side with no choice keeps the row names")
	st["sides"][0]["names"] = "miskito"
	if CS.unit_label(st, 0, "musketeers") != "Miskito Musketmen" or CS.unit_label(st, 0, "chieftain") != "King's Guard" \
			or CS.unit_label(st, 1, "musketeers") != "Musketeers":
		_fail("names: a Miskito side's labels (%s / %s)" % [CS.unit_label(st, 0, "musketeers"), CS.unit_label(st, 1, "musketeers")])
	var rs := CS.default_setup(3)
	rs["sides"][0]["names"] = "miskito"
	if CS.names_of(rs, 0) != "":
		_fail("names: Rome has no per-side names")
	# The setup screen: the side's army list.
	var cb: Control = CustomBattle.new()
	cb.setup = st.duplicate(true)
	root.add_child(cb)
	await process_frame
	await process_frame
	cb._rebuild()
	await process_frame
	var texts: Array[String] = []
	for l in cb.find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	var joined := "\n".join(texts)
	if not joined.contains("Miskito Musketmen") or not joined.contains("King's Guard"):
		_fail("names: the Miskito side's list shows Miskito Musketmen and King's Guard")
	var nb := cb.find_child("custom_names_0", true, false)
	if nb == null or not (nb as Button).text.contains("Miskito"):
		_fail("names: the Names button of side 1 reads Miskito")
	cb.queue_free()
	# The battle: the HUD cards.
	var built := CS.build(st, true)
	PackView.use_pack("west")
	var bt = BattleScr.new()
	bt.custom_scenario = built["scenario"]
	bt.seed_value = 5
	bt.side_name_fkeys = [CS.names_of(st, 0), CS.names_of(st, 1)]
	root.add_child(bt)
	for k in 8:
		await process_frame
	var mis := 0
	var plain := 0
	for u in bt.hud._cards:
		var nm: String = bt.hud._faces[u].name_text
		if bt.sim.u_side[u] == 0 and bt.sim.u_otype[u] == UT.index_of("musketeers") and nm.contains("Musketmen"):
			mis += 1
		if bt.sim.u_side[u] == 0 and bt.sim.u_otype[u] == UT.index_of("chieftain") and nm.contains("King's Guard"):
			plain += 1
	var sides_ok: bool = bt.hud.unit_faction.size() == bt.sim.n_units
	bt.free()
	PackView.use_pack("rome")
	if mis != 1 or plain != 1 or not sides_ok:
		_fail("names: the HUD cards name the Miskito side's musketeers Musketmen (%d) and the King's Guard (%d)" % [mis, plain])
	else:
		print("PASS names: a Miskito side shows its names in the setup list and the HUD cards")


## (N3a) The West setting's sea battle: the default builds a sea scenario
## (Player 1's side 0, the AI's side 1) the same twice, a coast and an
## island reach its land, the upwind start its layout; an empty side is
## refused; the battle runs to a decision.
func _check_sea() -> void:
	var st := CS.default_setup(5)
	CS.set_pack(st, "west")
	st["sea"] = CS.sea_default()
	var a := CS.build_sea(st)
	var b := CS.build_sea(JSON.parse_string(JSON.stringify(st)))
	if a.has("error") or str(a) != str(b) or int(a["scenario"].get("sea", 0)) != 1 or a["scenario"]["ai_sides"] != [0, 1]:
		_fail("sea: the default sea battle does not build the same twice: %s" % str(a.get("error", "")))
		return
	st["sea"]["water"] = 2
	st["sea"]["start"] = "gauge0"
	var c := CS.build_sea(st)
	if int(c["scenario"]["land"]["kind"]) != 2 or str(c["scenario"]["layout"]) != "gauge0":
		_fail("sea: the coast and the upwind start do not reach the scenario")
	st["sea"]["ships"][1] = []
	if CS.sea_check(st) == "":
		_fail("sea: a side without ships was accepted")
	var sim := SeaSim.new()
	var scn: Dictionary = a["scenario"]
	scn["ai_sides"] = [1, 1]
	sim.setup(scn, int(a["seed"]))
	while sim.ended == 0 and sim.tick < 9300:
		sim.step()
	if sim.ended == 0:
		_fail("sea: the custom sea battle was not decided")
	else:
		print("PASS sea: the custom sea battle builds the same twice and is decided in %d s (side %d)" % [sim.tick / 10, sim.winner])
	# (R2) Rome's setting: the five galley and merchant rows on offer, its own default (3 triremes and a quinquereme a side).
	var rs := CS.default_setup(5)
	rs["sea"] = CS.sea_default("rome")
	var ra := CS.build_sea(rs)
	var rl := CS.sea_ships("rome")
	if ra.has("error") or rl != ["lembos", "trireme", "quinquereme", "quinquereme_p", "corbita"] or CS.sea_ships("west") != CS.SEA_SHIPS \
			or (ra["scenario"]["units"] as Array).size() != 8 or int(ra["scenario"]["wind_deg"]) != 315:
		_fail("sea: Rome's custom sea setup (ships on offer, default fleets, north-westerly)")
		return
	CS.set_pack(rs, "west")
	if (rs["sea"]["ships"][0] as Array)[0] != "frigate":
		_fail("sea: switching the setting did not reset the fleets")
		return
	for k in rl:
		var rsim := SeaSim.new()
		var sc := CS.build_sea({"sea": {"on": 1, "ships": [[k, "trireme"], ["trireme", k]], "wind": 315, "str": 55, "water": 0, "start": "ns"},
			"sides": [{}, {}], "seed": 3})
		if sc.has("error"):
			_fail("sea: %s" % str(sc["error"]))
			return
		(sc["scenario"] as Dictionary)["ai_sides"] = [1, 1]
		rsim.setup(sc["scenario"], 3)
		while rsim.ended == 0 and rsim.tick < 9300:
			rsim.step()
		if rsim.ended == 0:
			_fail("sea: a battle with a %s was not decided" % k)
			return
	print("PASS sea: Rome's custom sea setup lists the five rows and fights with each of them")


## Player 1: archers with fire arrows, javelinmen with none, a supply
## train; Player 2: bolts with heavy bolts, a hand cart; an AI army with a
## wagon and no kinds.
func _ammo_setup() -> Dictionary:
	var st := CS.default_setup(9)
	var a0: Array = [["heavy", 100], ["archer", 80, "fire_arrows"], ["javelin", 60], ["wagon3", 10]]
	st["sides"][0]["armies"][0]["units"] = a0
	st["sides"][1]["armies"][0]["ctrl"] = "p2"
	st["sides"][1]["armies"][0]["units"] = [["spear", 100], ["bolt", 16, "heavy_bolts"], ["wagon", 8],
		["archer", 80, "heavy_bolts"]]  # (not a kind for bows: ignored)
	st["sides"][1]["armies"].append({"ctrl": "ai", "units": [["heavy", 100], ["wagon2", 8]]})
	return st


func _check_ammo(st: Dictionary, what: String) -> void:
	var fire := UT.ammo_index("fire_arrows")
	var heavy := UT.ammo_index("heavy_bolts")
	# Helpers.
	var e: Array = ["archer", 80]
	CS.set_unit_ak(e, fire)
	if CS.unit_ak(e) != fire or CS.unit_ak(["javelin", 60, "fire_arrows"]) >= 0:
		_fail("ammo %s: unit_ak / set_unit_ak" % what)
	CS.set_unit_ak(e, -1)
	if e.size() != 2:
		_fail("ammo %s: clearing the kind left %s" % [what, str(e)])
	# Online: the setup as the relay passes it on builds the same scenario,
	# with the same hash, and a different kind gives a different hash.
	var a := CS.build(st)
	var rt: Dictionary = JSON.parse_string(JSON.stringify(st))
	var b := CS.build(rt)
	var ha := CoopSession.scenario_hash(a["scenario"], int(a["seed"]), a["home"])
	var hb := CoopSession.scenario_hash(b["scenario"], int(b["seed"]), b["home"])
	if ha != hb or str(rt["sides"][0]["armies"][0]["units"][1][2]) != "fire_arrows":
		_fail("ammo %s: the online setup does not round-trip (%s / %s)" % [what, ha, hb])
	var other: Dictionary = st.duplicate(true)
	other["sides"][0]["armies"][0]["units"][1].resize(2)
	var c := CS.build(other)
	if CoopSession.scenario_hash(c["scenario"], int(c["seed"]), c["home"]) == ha:
		_fail("ammo %s: the kind does not change the scenario hash" % what)
	# The scenario's keys.
	var sc: Dictionary = a["scenario"]
	var arch := -1
	var bolt := -1
	var aks := {}   # type key -> "aks"
	for i in (sc["units"] as Array).size():
		var ud: Dictionary = sc["units"][i]
		var key := UT.key_of(int(ud["type"]))
		if key == "archer" and int(ud["side"]) == 0:
			arch = i
			if int(ud.get("ak", -1)) != fire:
				_fail("ammo %s: the archers' ak is %s" % [what, str(ud.get("ak"))])
		elif key == "archer" and ud.has("ak"):
			_fail("ammo %s: bows carry heavy bolts" % what)
		elif key == "bolt":
			bolt = i
			if int(ud.get("ak", -1)) != heavy:
				_fail("ammo %s: the bolts' ak is %s" % [what, str(ud.get("ak"))])
		elif key.begins_with("wagon"):
			aks[key] = ud.get("aks", [])
	if str(aks.get("wagon3")) != str([fire]) or str(aks.get("wagon")) != str([heavy]) or str(aks.get("wagon2")) != "[]":
		_fail("ammo %s: wagon stocks %s" % [what, str(aks)])
	# Field: the wagon stands in a rear line behind the rest of its army
	# (Scenarios.army_layout), not in the infantry line.
	if what == "field":
		var hh := int(sc["height_m"]) / 2
		var wy := -1
		var deepest := -1
		for ud in sc["units"]:
			if int(ud["side"]) != 0:
				continue
			var depth := absi(int(ud["y_m"]) - hh)
			if UT.stat(int(ud["type"]), "wagon") >= 0:
				wy = depth
			else:
				deepest = maxi(deepest, depth)
		if wy <= deepest:
			_fail("ammo %s: the wagon stands %d m from the middle, not behind its army (%d m)" % [what, wy, deepest])
	# The sim: the archers' kind, the battery's engines' kind, the wagons' stock.
	var sim = BattleSim.new()
	sim.setup(sc, int(a["seed"]))
	if sim.u_sk[arch] != fire:
		_fail("ammo %s: sim archers carry kind %d" % [what, sim.u_sk[arch]])
	if sim.u_eg[bolt] < 0 or sim.eg_sk[sim.u_eg[bolt]] != heavy:
		_fail("ammo %s: sim battery's engines carry no heavy bolts" % what)
	var found := 0
	for q in sim.n_eq:
		if sim.q_kind[q] != BattleSim.EQ_WAGON:
			continue
		var key := UT.key_of(sim.u_type[sim.q_unit[q]])
		var pct := UT.wagon_stat(UT.stat(sim.u_type[sim.q_unit[q]], "wagon"), "stock_pct")
		var want_fire := 1600 * pct / 100 * 33 / 100 if key == "wagon3" else 0
		var want_heavy := 22 * pct / 100 * 33 / 100 if key == "wagon" else 0
		if sim.wagon_stock(q, fire) != want_fire or sim.wagon_stock(q, heavy) != want_heavy \
				or sim.wagon_stock(q, UT.ammo_index("arrows")) != 1600 * pct / 100:
			_fail("ammo %s: %s stocks fire %d heavy %d" % [what, key, sim.wagon_stock(q, fire), sim.wagon_stock(q, heavy)])
		found += 1
		print("  %s: %s stocks arrows %d, fire arrows %d, heavy bolts %d" % [what, key,
			sim.wagon_stock(q, UT.ammo_index("arrows")), sim.wagon_stock(q, fire), sim.wagon_stock(q, heavy)])
	if found != 3:
		_fail("ammo %s: %d wagons in the sim" % [what, found])
	print("PASS ammo %s: archers kind %d, battery kind %d, hash %s" % [what, sim.u_sk[arch], sim.eg_sk[sim.u_eg[bolt]], ha])


## Missile cavalry and slingers (docs/DESIGN.md "Missile cavalry and
## slingers"): one unit of each row on side 0 (the Balearics with lead
## bullets), each told to attack a foot unit of the AI's, on an open field: each builds
## with its weapon's standard kind (javelins, sling stones), skirmish on and
## the riders mounted, and each has thrown or slung within 4 minutes.
func _check_light_missile() -> void:
	var rows := ["cav_jav", "numidians", "tarentines", "gallic_horse", "iberian_horse", "slinger", "balearic",
		"rhodians", "iberian_slingers"]
	var st := CS.default_setup(12)
	st["deploy"] = 0
	st["map"]["terrain"] = Terrain.K_FLAT
	st["map"]["woods"] = 0
	var a0: Array = []
	for k in rows:
		var e: Array = [k, UT.size_of(UT.index_of(k))]
		if k == "balearic":
			e.append("lead_bullets")
		a0.append(e)
	st["sides"][0]["armies"][0]["units"] = a0
	st["sides"][1]["armies"][0]["units"] = [["heavy", 100], ["light", 100], ["light", 100], ["spear", 100]]
	var b := CS.build(st)
	if b.has("error"):
		_fail("light missile: %s" % b["error"])
		return
	var sc: Dictionary = b["scenario"]
	# Each of ours is told to attack an enemy unit (the battle AI's use of
	# them is the AI's business, docs/AI.md); the AI fights side 1.
	var foes: Array = []
	for i in (sc["units"] as Array).size():
		if int(sc["units"][i]["side"]) == 1:
			foes.append(i)
	var orders: Array = []
	for i in (sc["units"] as Array).size():
		if int(sc["units"][i]["side"]) == 0:
			orders.append(Scenarios.attack(1, i, int(foes[orders.size() % foes.size()]), 1))
	sc["orders"] = orders
	sc["ai_sides"] = [1]
	var sim = BattleSim.new()
	sim.setup(sc, int(b["seed"]))
	var jav := UT.ammo_index("javelins")
	var sling := UT.ammo_index("sling")
	var lead := UT.ammo_index("lead_bullets")
	var units := {}   # row key -> sim unit
	var full := {}
	for u in sim.n_units:
		var key := UT.key_of(sim.u_type[u])
		if sim.u_side[u] == 0 and rows.has(key):
			units[key] = u
			full[key] = sim.u_ammo[u]
	if units.size() != rows.size():
		_fail("light missile: %d of %d rows in the sim" % [units.size(), rows.size()])
		return
	for k in rows:
		var u: int = units[k]
		var horse: bool = UT.line_of(sim.u_type[u]) == "cav_missile"
		var want := jav if horse else sling
		if sim.t_m_ak[sim.u_type[u]] != want or sim.u_skirm[u] != 1 or sim.u_cls[u] != UT.CLS_MISSILE \
				or (sim.t_mount[sim.u_type[u]] == UT.MOUNT_HORSE) != horse:
			_fail("light missile: %s builds with kind %d (want %d), skirmish %d, mount %d" % [k,
				sim.t_m_ak[sim.u_type[u]], want, sim.u_skirm[u], sim.t_mount[sim.u_type[u]]])
		if sim.u_sk[u] != (lead if k == "balearic" else -1):
			_fail("light missile: %s carries special kind %d" % [k, sim.u_sk[u]])
	var t := 0
	while t < 2400:
		sim.step()
		t += 1
		if t % 100 == 0:
			var all := true
			for k in rows:
				if sim.u_ammo[units[k]] >= int(full[k]):
					all = false
			if all:
				break
	var out: Array[String] = []
	for k in rows:
		var shots: int = int(full[k]) - sim.u_ammo[units[k]]
		if shots <= 0:
			# (Nine skirmishing rows in one crowd: one that fell back from the
			# AI's foot has no order left and shoots only at what comes within
			# its range past its friends, and in some battles nothing does (at
			# HEAD of 2026-10-30 two of eight neighbouring seeds; with pursuit
			# as a unit, docs/AI.md 46, the AI's foot chasing the other
			# skirmishers, this seed). Such a row is tried alone against the
			# AI's light foot: it must shoot there. Since 2026-10-30 (docs/AI.md
			# 47) a skirmisher that falls back keeps its attack order and takes
			# it up again; seeds +0..+7 still leave one row without a shot at
			# three of them, before and after: horse javelins (40 m) fall back
			# from foot within 30 m before they close to range.)
			var alone := _light_missile_alone(k, int(b["seed"]))
			out.append("%s 0 (alone %d)" % [k, alone])
			if alone <= 0:
				_fail("light missile: %s never shot in %d ticks, nor alone against light foot" % [k, t])
		else:
			out.append("%s %d" % [k, shots])
	print("PASS light missile: shots by tick %d: %s" % [t, ", ".join(out)])


## One light missile row alone (attack order, skirmish stance) against the
## AI's 100 light foot on a flat field: its shots in 1,500 ticks.
func _light_missile_alone(k: String, sd: int) -> int:
	var st := CS.default_setup(12)
	st["deploy"] = 0
	st["map"]["terrain"] = Terrain.K_FLAT
	st["map"]["woods"] = 0
	var e: Array = [k, UT.size_of(UT.index_of(k))]
	if k == "balearic":
		e.append("lead_bullets")
	st["sides"][0]["armies"][0]["units"] = [e]
	st["sides"][1]["armies"][0]["units"] = [["light", 100]]
	var b := CS.build(st)
	if b.has("error"):
		return 0
	var sc: Dictionary = b["scenario"]
	var mine := -1
	var foe := -1
	for i in (sc["units"] as Array).size():
		if int(sc["units"][i]["side"]) == 0 and mine < 0:
			mine = i
		elif int(sc["units"][i]["side"]) == 1 and foe < 0:
			foe = i
	sc["orders"] = [Scenarios.attack(1, mine, foe, 1)]
	sc["ai_sides"] = [1]
	var sim = BattleSim.new()
	sim.setup(sc, sd)
	var full: int = sim.u_ammo[mine]
	for i in 1500:
		sim.step()
		if sim.u_ammo[mine] < full:
			break
	return full - sim.u_ammo[mine]


## Light artillery (docs/DESIGN.md "Light artillery"): scorpions carrying
## heavy bolts and gastraphetes on side 0 of an open field, the AI's foot
## coming at them: both build (a battery of six engines with the heavy
## bolts, the belly-bows flat-shooting missile foot with arrows) and both
## shoot within 4 minutes (the battery at will, the belly-bows on an attack
## order).
func _check_light_art() -> void:
	var st := CS.default_setup(13)
	st["deploy"] = 0
	st["map"]["terrain"] = Terrain.K_FLAT
	st["map"]["woods"] = 0
	st["sides"][0]["armies"][0]["units"] = [["scorpions", 12, "heavy_bolts"], ["gastraphetes", 80], ["spear", 100]]
	st["sides"][1]["armies"][0]["units"] = [["heavy", 100], ["light", 100], ["spear", 100]]
	var b := CS.build(st)
	if b.has("error"):
		_fail("light art: %s" % b["error"])
		return
	var sc: Dictionary = b["scenario"]
	var foes: Array = []
	var sco := -1
	var gas := -1
	for i in (sc["units"] as Array).size():
		var key := UT.key_of(int(sc["units"][i]["type"]))
		if int(sc["units"][i]["side"]) == 1:
			foes.append(i)
		elif key == "scorpions":
			sco = i
		elif key == "gastraphetes":
			gas = i
	if sco < 0 or gas < 0:
		_fail("light art: rows missing from the scenario (%d, %d)" % [sco, gas])
		return
	sc["orders"] = [Scenarios.attack(1, gas, int(foes[0]), 0)]
	sc["ai_sides"] = [1]
	var sim = BattleSim.new()
	sim.setup(sc, int(b["seed"]))
	var su: int = -1
	var gu: int = -1
	for u in sim.n_units:
		if sim.u_side[u] == 0 and UT.key_of(sim.u_type[u]) == "scorpions":
			su = u
		elif sim.u_side[u] == 0 and UT.key_of(sim.u_type[u]) == "gastraphetes":
			gu = u
	if su < 0 or gu < 0 or sim.u_neng[su] != 6 or sim.u_cls[su] != UT.CLS_ART \
			or sim.eg_sk[sim.u_eg[su]] != UT.ammo_index("heavy_bolts") or sim.u_cls[gu] != UT.CLS_MISSILE \
			or sim.t_m_arc[sim.u_type[gu]] != 0 or sim.t_m_ak[sim.u_type[gu]] != UT.ammo_index("arrows") or sim.u_skirm[gu] != 0:
		_fail("light art: built wrong (battery %d with %d engines, belly-bows %d)" % [su, sim.u_neng[su] if su >= 0 else -1, gu])
		return
	var a0: int = sim.u_ammo[su]
	var g0: int = sim.u_ammo[gu]
	var t := 0
	while t < 2400:
		sim.step()
		t += 1
		if t % 100 == 0 and sim.u_ammo[su] < a0 and sim.u_ammo[gu] < g0:
			break
	if sim.u_ammo[su] >= a0 or sim.u_ammo[gu] >= g0:
		_fail("light art: by tick %d scorpions shot %d, gastraphetes %d" % [t, a0 - sim.u_ammo[su], g0 - sim.u_ammo[gu]])
		return
	print("PASS light art: 6 scorpions with heavy bolts and flat-shooting gastraphetes built; by tick %d the scorpions shot %d bolts, the gastraphetes %d" % [
		t, a0 - sim.u_ammo[su], g0 - sim.u_ammo[gu]])


## Deploy (place one unit of each human side, ready) and fight a little,
## through the lockstep layer with every player present.
## Mantlets (any map): each side's count reaches the scenario and the sim
## stands them, whole, before that side's missile troops and engines where
## the scenario puts them (an AI side's deployment moves its units after);
## a walled settlement's attackers' in the row of their siege pieces with
## their whole army behind it (2026-11-16); a setup without them has no key.
func _check_mantlets(field: Dictionary, town: Dictionary) -> void:
	if CS.build(CS.default_setup(12))["scenario"].has("mantlets"):
		_fail("mantlets: a setup without them puts the key in the scenario")
		return
	for st in [field, town]:
		var b := CS.build(st)
		var sc: Dictionary = b["scenario"]
		if str(sc.get("mantlets", [])) != str([4, 2]):
			_fail("mantlets %s: scenario key %s" % [str(st["map"]["kind"]), str(sc.get("mantlets", []))])
			continue
		var sim := BattleSim.new()
		sim.setup(sc, int(b["seed"]))
		var per := [0, 0]
		var near := 0
		for q in sim.n_eq:
			if sim.q_kind[q] != BattleSim.EQ_MANTLET:
				continue
			if sim.q_state[q] != BattleSim.Q_GROUND or sim.q_hp[q] != BattleSim.mantlet_hp(sim.q_len[q]):  # (a line at its unit's frontage)
				continue
			per[sim.q_side[q]] += 1
			if sim.city_on != 0 and sim.ws_x0.size() > 0 and sim.q_side[q] != sim.city_def:
				# (A walled settlement's attackers, 2026-11-16: their mantlets stand in the row of their siege pieces,
				# every unit of theirs behind it; BattleSim._siege_start.)
				var behind := true
				for u in sim.n_units:
					if sim.u_side[u] != sim.q_side[q] or sim.is_tower(u) or sim.u_state[u] != BattleSim.U_READY:
						continue
					var c0 := FM.cos_a(sim.u_face[u])
					var s0 := FM.sin_a(sim.u_face[u])
					if (sim.u_ax[u] - sim.q_x[q]) * c0 + (sim.u_ay[u] - sim.q_y[q]) * s0 >= 0:
						behind = false
				if behind:
					near += 1
				continue
			for ud in sc["units"]:
				var c := UT.cls(int(ud["type"]))
				if int(ud["side"]) == sim.q_side[q] and (c == UT.CLS_MISSILE or c == UT.CLS_ART) \
						and FM.approx_len(int(ud["x_m"]) * 1024 - sim.q_x[q], int(ud["y_m"]) * 1024 - sim.q_y[q]) <= 12 * 1024 + sim.q_len[q] / 2:
					near += 1
					break
		if per[0] != 4 or per[1] != 2 or near != 6:
			_fail("mantlets %s: standing %s, %d by a missile unit or engine" % [str(st["map"]["kind"]), str(per), near])
		else:
			print("PASS mantlets %s: 4 and 2 standing at the start (%d hit points a 6 m of line), each before a missile unit or engine of its side at its frontage" % [
				str(st["map"]["kind"]), BattleSim.MANTLET_HP])


func _run(name: String, b: Dictionary) -> void:
	var sc: Dictionary = b["scenario"]
	var players: Array = []
	for p in b["home"]:
		if int(p) >= 0 and not players.has(int(p)):
			players.append(int(p))
	var ls := Lockstep.new()
	ls.setup(sc, int(b["seed"]), b["home"], players, 0)
	var sim = ls.sim
	# The towers the sim added belong to the defending side's lead player
	# (the trailing home entry), the ram to the attackers' (a scenario unit).
	var n_scn: int = (sc["units"] as Array).size()
	var towers := 0
	for u in range(n_scn, sim.n_units):
		if sim.is_tower(u):
			towers += 1
			if ls.u_home[u] != int(b["home"][n_scn]):
				_fail("%s: tower %d has home %d, not %d" % [name, u, ls.u_home[u], int(b["home"][n_scn])])
				break
	if (b["home"] as Array).size() > n_scn:
		var def_side: int = sim.city_def
		var lead := -1
		for u in n_scn:
			if int(sc["units"][u]["side"]) == def_side and ls.u_home[u] >= 0:
				lead = ls.u_home[u]
				break
		if towers > 0 and lead != int(b["home"][n_scn]):
			_fail("%s: towers go to %d, the defenders' lead player is %d" % [name, int(b["home"][n_scn]), lead])
	var n := {}
	var deploy: bool = sim.phase == BattleSim.PHASE_DEPLOY
	var t0 := Time.get_ticks_msec()
	for f in 300:
		for p in players:
			var os: Array = []
			if f == 2:
				for u in sim.n_units:
					if ls.u_cmd[u] == p:
						os.append({"f": f, "type": BattleSim.ORDER_PLACE, "unit": u, "x": sim.u_ax[u] + 5 * 1024,
							"y": sim.u_ay[u], "facing": sim.u_face[u], "files": 10})
						break
			if f == 5:
				os.append({"f": f, "type": BattleSim.ORDER_READY})
			n[p] = int(n.get(p, 0)) + 1
			ls.receive({"p": p, "n": n[p], "k": f, "o": os})
		ls.advance()
	if deploy and sim.phase != BattleSim.PHASE_BATTLE:
		_fail("%s: the deployment did not end when everyone was ready" % name)
	if sim.tick < 200:
		_fail("%s: the battle hardly ran (tick %d)" % [name, sim.tick])
	print("PASS %s: %d units, %d soldiers, players %s, AI sides %s, deploy %s, %d ticks in %d ms" % [name, sim.n_units,
		sim.n, str(players), str(sc["ai_sides"]), str(deploy), sim.tick, Time.get_ticks_msec() - t0])


## Field works options (DESIGN.md "Field works and the fortified camp"):
## "works" 2 gives each side 4 stakes lines and 2 caltrop fields (as a
## Workshop 2), "fortified" 1 a camp round side 1 and its own 2 lines and a
## field on top; the sim builds them (stowed, the camp standing); none on a
## settlement map or without the options.
func _check_works() -> void:
	var st := CS.default_setup(9)
	st["map"]["works"] = 2
	st["map"]["fortified"] = 1
	var b := CS.build(st)
	var sc: Dictionary = b["scenario"]
	var sim := BattleSim.new()
	sim.setup(sc, int(b["seed"]))
	var cnt := {}
	for q in sim.n_eq:
		var key := "%d/%d/%d" % [sim.q_side[q], sim.q_kind[q], sim.q_state[q]]
		cnt[key] = int(cnt.get(key, 0)) + 1
	var plain := CS.build(CS.default_setup(9))
	var town := CS.default_setup(9)
	town["map"]["kind"] = "settlement"
	town["map"]["works"] = 2
	town["map"]["fortified"] = 1
	var tb := CS.build(town)
	var s0 := "0/%d/%d" % [BattleSim.EQ_STAKES, BattleSim.Q_STOWED]
	var c0 := "0/%d/%d" % [BattleSim.EQ_CALTROPS, BattleSim.Q_STOWED]
	var s1 := "1/%d/%d" % [BattleSim.EQ_STAKES, BattleSim.Q_FIXED]  # (the AI side places its own at the start)
	var c1 := "1/%d/%d" % [BattleSim.EQ_CALTROPS, BattleSim.Q_FIXED]
	var r1 := "1/%d/%d" % [BattleSim.EQ_RAMPART, BattleSim.Q_FIXED]
	var d1 := "1/%d/%d" % [BattleSim.EQ_DITCH, BattleSim.Q_FIXED]
	if str(sc.get("stakes", [])) != str([4, 6]) or str(sc.get("caltrops", [])) != str([2, 3]) \
			or int(sc.get("fortified", -1)) != 1 or int(cnt.get(s0, 0)) != 4 or int(cnt.get(c0, 0)) != 2 \
			or int(cnt.get(s1, 0)) != 6 or int(cnt.get(c1, 0)) != 3 or int(cnt.get(r1, 0)) < 4 or int(cnt.get(d1, 0)) < 4 \
			or (plain["scenario"] as Dictionary).has("stakes") or (plain["scenario"] as Dictionary).has("fortified") \
			or (tb["scenario"] as Dictionary).has("fortified") or (tb["scenario"] as Dictionary).has("stakes"):
		_fail("field works: scenario stakes %s caltrops %s fortified %s, pieces %s" % [str(sc.get("stakes")),
			str(sc.get("caltrops")), str(sc.get("fortified")), str(cnt)])
		return
	print("PASS field works: options give side 1 (fortified) 6 stakes lines and 3 caltrop fields, side 0 (the player) 4 and 2 to place, the AI's placed; the camp's %d palisade sections and %d ditch runs stand; none without the options or on a settlement map" % [
		int(cnt.get(r1, 0)), int(cnt.get(d1, 0))])



## River crossings (DESIGN.md "River crossings"): the option's scenario key,
## zones short of the water, the crossing map and the camp at it.
func _check_river(ford: Dictionary, bridge: Dictionary) -> void:
	var fb := CS.build(ford)
	var bb := CS.build(bridge)
	var fsc: Dictionary = fb["scenario"]
	var bsc: Dictionary = bb["scenario"]
	var plain := CS.build(CS.default_setup(13))
	var town: Dictionary = JSON.parse_string(JSON.stringify(ford))
	town["map"]["kind"] = "settlement"
	var tb := CS.build(town)
	var fr: Dictionary = fsc.get("river", {})
	var br: Dictionary = bsc.get("river", {})
	if fr.is_empty() or br.is_empty() or int(fr["kind"]) != 0 or int(br["kind"]) != 1 or int(fr["bank"]) != 1 \
			or int(br["bank"]) != 1 or (plain["scenario"] as Dictionary).has("river") \
			or (tb["scenario"] as Dictionary).has("river"):
		_fail("river: ford key %s, bridge key %s, plain %s, settlement %s" % [str(fr), str(br),
			str((plain["scenario"] as Dictionary).has("river")), str((tb["scenario"] as Dictionary).has("river"))])
		return
	var sim := BattleSim.new()
	sim.setup(fsc, int(fb["seed"]))
	var g: Dictionary = sim.riv
	var zone_wet := 0
	for z in fsc["deploy_zones"]:
		var s := int(z[0])
		for x in range(int(z[2]), int(z[4]) + 1, 8):
			var e := MapGen.river_edge(g, x, s)
			# side 0's zone below the water, side 1's above it
			if (s == 0 and int(z[3]) * 100 < e) or (s == 1 and int(z[5]) * 100 > e):
				zone_wet += 1
	var ramp := 0
	for q in sim.n_eq:
		if sim.q_kind[q] == BattleSim.EQ_RAMPART:
			ramp += 1
	var bsim := BattleSim.new()
	bsim.setup(bsc, int(bb["seed"]))
	var bridge_cells := 0
	for c in bsim.rv.size():
		if bsim.rv[c] == MapGen.R_BRIDGE:
			bridge_cells += 1
	if sim.riv_on == 0 or zone_wet != 0 or ramp < 4 or bsim.riv_on == 0 or bridge_cells <= 0 or sim.riv_box[2] <= sim.riv_box[0]:
		_fail("river: riv_on %d / %d, zone samples in or across the water %d, camp sections %d, bridge cells %d" % [
			sim.riv_on, bsim.riv_on, zone_wet, ramp, bridge_cells])
		return
	print("PASS river crossing option: a ford (side 2 fortified at it: %d palisade sections) and a bridge (%d cells) from the map seed, the zones short of the water, none without the option or on a settlement map" % [
		ramp, bridge_cells])


## Heroes and agents (docs/DESIGN.md "Heroes and agents"): the toggles reach
## the scenario, cost their price, become one-man character units after the
## scenario's own (Player 1's on side 1, the AI's on side 2), and the result
## rows carry "char" and "alive".
func _check_chars(field: Dictionary, town: Dictionary) -> void:
	var plain := CS.default_setup(15)
	var extra := CS.side_cost(field, 0) - CS.side_cost(plain, 0)
	var want := 0
	for k in CS.CHAR_KEYS:
		want += UT.price_of(UT.index_of(k))
	if extra != want:
		_fail("chars: the six cost %d, want %d" % [extra, want])
		return
	for st in [field, town]:
		var b := CS.build(st)
		var sc: Dictionary = b["scenario"]
		var lists: Array = sc.get("chars", [])
		if lists.size() != 2 or (lists[0] as Array).size() != 6 or (lists[1] as Array).size() != 6:
			_fail("chars: the scenario's chars are %s" % str(lists))
			return
		var players: Array = []
		for p in b["home"]:
			if int(p) >= 0 and not players.has(int(p)):
				players.append(int(p))
		var ls := Lockstep.new()
		ls.setup(sc, int(b["seed"]), b["home"], players, 0)
		var sim = ls.sim
		var n_scn: int = (sc["units"] as Array).size()
		var kinds := [[], []]
		var homes := [[], []]
		for u in range(n_scn, sim.n_units):
			if sim.u_char[u] != 0:
				kinds[sim.u_side[u]].append(sim.u_char[u])
				homes[sim.u_side[u]].append(ls.u_home[u])
		var r: Dictionary = sim.result()
		var rows := 0
		for row in r["units"]:
			if int(row.get("char", 0)) == 1 and int(row.get("alive", -1)) == 1:
				rows += 1
		var human: int = 0 if not (sc["ai_sides"] as Array).has(0) else 1
		if str(kinds[0]) != str([1, 2, 3, 4, 5, 6]) or str(kinds[1]) != str([1, 2, 3, 4, 5, 6]) or rows != 12 \
				or str(homes[human]) != str([0, 0, 0, 0, 0, 0]) or str(homes[1 - human]) != str([-1, -1, -1, -1, -1, -1]):
			_fail("chars (%s): kinds %s, homes %s, %d result rows" % [str(st["map"]["kind"]), str(kinds), str(homes), rows])
			return
		print("PASS chars (%s): six characters a side after the %d scenario units, kinds %s, Player 1 commands side %d's, the AI the other's; %d result rows with char 1 / alive 1; +%d gold a side" % [
			str(st["map"]["kind"]), n_scn, str(kinds[0]), human + 1, rows, extra])


## Occupy (slice 2c) is on in every West custom town (walls 0-3 and every plan
## as set: the West offers walls 0-2 and no Oppidum, an old setup is fitted) and
## off in Rome's.
func _check_occupy() -> void:
	var bad := ""
	for pack in ["west", "rome"]:
		for walls in 4:
			for plan in 5:
				var st := CS.default_setup(6)
				CS.set_pack(st, pack)
				st["map"]["kind"] = "settlement"
				st["map"]["walls"] = walls
				st["map"]["plan"] = plan
				var b := CS.build(st)
				if b.has("error"):
					bad += " %s w%d p%d: %s" % [pack, walls, plan, str(b["error"])]
					continue
				var sim := BattleSim.new()
				sim.setup(b["scenario"], int(b["seed"]))
				var want := 1 if pack == "west" else 0
				if sim.occ_on != want:
					bad += " %s walls %d plan %d occ_on %d;" % [pack, walls, plan, sim.occ_on]
	if bad != "":
		_fail("occupy:" + bad)
	else:
		print("PASS occupy: occ_on 1 on every West custom town (walls 0-3 and plans fitted to open towns), 0 on Rome's")


## Veterancy in battle (docs/design/battle_sim.md "Veterancy in battle (as built, 2026-11-06)"): the per-level
## effects on a level-3 unit against level 0 (to-hit attack and defence, pikes about half, shield block for shield
## units only, reload, scatter, morale at spawn and its cap, suppression gained, rally speed), the cap (no hit points,
## armour, damage, reach or ammunition change), no level: no "vet" key and the hash as before, a level: hashed and
## through snapshot / restore; the custom setup's picker (the unit entry's fourth element, kept by the ammunition
## picker, into the scenario's "vet", through a JSON round trip).
## The weather (2026-11-09, sim/wx.gd): the custom setup's Sky / Season / Ground reach the scenario; the tiers parse
## ("downpour,wet" rain 3 + mud; "blizzard" snow 3 + cover; "fog"; "overcast,summer" nothing); the derived numbers (reload
## +35 %, sight 150 m, the field guns' range capped at it, foot at 90 % of their walk, guns 75 %); fire arrows fall back
## to plain arrows from rain on and in a blizzard (kept in a drizzle), and a downpour battle runs and repeats.
func _check_weather() -> void:
	var st := CS.default_setup(4)
	st["weather"] = "downpour"
	st["season"] = "autumn"
	st["wx_ground"] = "wet"
	var built := CS.build(st, true)
	if str((built.get("scenario", {}) as Dictionary).get("weather", "")) != "downpour,autumn,wet":
		_fail("weather: the custom setup's picks did not reach the scenario (%s)" % str(built.get("scenario", {}).get("weather", "-")))
		return
	var st0 := CS.default_setup(4)
	if (CS.build(st0, true)["scenario"] as Dictionary).has("weather"):
		_fail("weather: a clear setup with no season put a weather into the scenario")
	for c in [["downpour,wet", [3, 0, 0, 1, 0]], ["blizzard", [0, 3, 0, 0, 1]], ["fog", [0, 0, 1, 0, 0]], ["overcast,summer", [0, 0, 0, 0, 0]],
			["drizzle", [1, 0, 0, 0, 0]], ["rain", [2, 0, 0, 1, 0]], ["clear,winter,snowcover", [0, 0, 0, 0, 1]], ["thunderstorm", [3, 0, 0, 1, 0]]]:
		if Wx.tiers(str(c[0])) != PackedInt32Array(c[1]):
			_fail("weather: %s parsed to %s, want %s" % [c[0], str(Wx.tiers(str(c[0]))), str(c[1])])
	var arc := UT.index_of("archer")
	var mus := UT.index_of("musketeers")
	var gun := UT.index_of("field_gun")
	var fa := UT.ammo_index("fire_arrows")
	var res := {}
	for w in ["", "drizzle", "rain", "downpour,wet", "blizzard"]:
		var units := [Scenarios.unit(0, arc, 80, 100, 200, Scenarios.FACE_UP), Scenarios.unit(0, mus, 100, 200, 200, Scenarios.FACE_UP),
			Scenarios.unit(0, gun, UT.size_of(gun), 300, 220, Scenarios.FACE_UP), Scenarios.unit(1, mus, 100, 200, 60, Scenarios.FACE_DOWN)]
		units[0]["ak"] = fa
		var sc := {"width_m": 400, "height_m": 300, "ai_sides": [], "units": units,
			"orders": [Scenarios.attack(0, 1, 3, 0), Scenarios.attack(0, 3, 1, 0)]}
		if w != "":
			sc["weather"] = w
		var sim := BattleSim.new()
		sim.setup(sc, 31)
		res[w] = [sim.u_sk[0], sim.fire_on, sim.wx_on, sim.wx_rl, sim.wx_sight, sim.t_m_range[gun], sim.t_walk[mus], sim.t_walk[gun]]
		if w == "downpour,wet":
			var h := []
			for rep in 2:
				var s2 := BattleSim.new()
				s2.setup(sc, 31)
				for t in 600:
					s2.step()
				h.append(s2.state_hash())
			if h[0] != h[1]:
				_fail("weather: a downpour battle diverged on repeat")
	var plain: Array = res[""]
	var dp: Array = res["downpour,wet"]
	if int(plain[0]) != fa or int(res["drizzle"][0]) != fa or int(res["rain"][0]) != -1 or int(dp[0]) != -1 or int(res["blizzard"][0]) != -1 \
			or int(dp[1]) != 0 or int(plain[1]) != 1:
		_fail("weather: the fire-arrow fallback (special kind clear %d, drizzle %d, rain %d, downpour %d, blizzard %d; fire_on %d / %d)" % [
			plain[0], res["drizzle"][0], res["rain"][0], dp[0], res["blizzard"][0], plain[1], dp[1]])
	elif int(plain[2]) != 0 or int(dp[2]) != 1 or int(dp[3]) != 35 or int(dp[4]) != 150 * BattleSim.M or int(dp[5]) != 150 * BattleSim.M \
			or int(dp[6]) != int(plain[6]) * 90 / 100 or int(dp[7]) != int(plain[7]) * 75 / 100 or int(plain[5]) != UT.stat(gun, "m_range"):
		_fail("weather: the derived numbers (clear %s, downpour %s)" % [str(plain), str(dp)])
	else:
		print("PASS weather: the setup's picks reach the scenario; tiers parse; downpour,wet: reload +%d %%, sight %d m, the guns' range %d m, foot walk %d -> %d, guns %d -> %d; fire arrows kept in a drizzle, plain shot from rain on and in a blizzard; repeats" % [
			dp[3], dp[4] / BattleSim.M, dp[5] / BattleSim.M, plain[6], dp[6], plain[7], dp[7]])


func _check_vet() -> void:
	var mus := UT.index_of("musketeers")
	var pik := UT.index_of("w_pikemen")
	var war := UT.index_of("native_warriors")
	var bad := 0
	for lv in [1, 2, 3]:
		var units := []
		for k in 6:
			var ty: int = [mus, mus, pik, pik, war, war][k]
			var u := Scenarios.unit(k & 1, ty, 100, 60 + 40 * k, 150 if (k & 1) == 0 else 100,
				Scenarios.FACE_UP if (k & 1) == 0 else Scenarios.FACE_DOWN)
			if (k & 1) == 0:
				u["vet"] = lv
			units.append(u)
		var sc := {"width_m": 400, "height_m": 300, "ai_sides": [], "orders": [], "units": units}
		var sim := BattleSim.new()
		sim.setup(sc, 77)
		sim._update_units_stats()
		var ok: bool = sim.vet_on == 1 and sim.u_vet[0] == lv and sim.u_vet[1] == 0
		for p in 3:
			var a := 2 * p
			var b := a + 1
			var pike := p == 1
			var da: int = (BattleSim.VET_ATT_PIKE if pike else BattleSim.VET_ATT)[lv]
			var dd: int = (BattleSim.VET_DEF_PIKE if pike else BattleSim.VET_DEF)[lv]
			if sim.u_att[a] - sim.u_att[b] != da or sim.u_def[a] - sim.u_def[b] != dd:
				ok = false
				_fail("vet %d unit %d: attack / defence +%d / +%d (want +%d / +%d)" % [lv, a, sim.u_att[a] - sim.u_att[b],
					sim.u_def[a] - sim.u_def[b], da, dd])
			if sim.u_morale[a] - sim.u_morale[b] != BattleSim.VET_MOR[lv] or sim._mor0(a) - sim._mor0(b) != BattleSim.VET_MOR[lv]:
				ok = false
				_fail("vet %d unit %d: morale at spawn / its cap +%d / +%d" % [lv, a, sim.u_morale[a] - sim.u_morale[b], sim._mor0(a) - sim._mor0(b)])
			if sim.u_dmg[a] != sim.u_dmg[b] or sim.u_reach[a] != sim.u_reach[b] or sim.u_ammo[a] != sim.u_ammo[b]:
				ok = false
				_fail("vet %d unit %d: damage, reach or ammunition changed" % [lv, a])
		for i in sim.n:
			if sim.unit_of[i] == 0 and sim.hp[i] != UT.stat(mus, "hp"):
				ok = false
		if sim._vet_rl(0, 1000) != 1000 * (100 - BattleSim.VET_RL[lv]) / 100 or sim._vet_rl(1, 1000) != 1000:
			ok = false
			_fail("vet %d: reload %d (fresh %d)" % [lv, sim._vet_rl(0, 1000), sim._vet_rl(1, 1000)])
		if sim._vet_spr(0, 1000) != 1000 * (100 - BattleSim.VET_SPR[lv]) / 100 or sim._vet_spr(1, 1000) != 1000:
			ok = false
			_fail("vet %d: scatter %d" % [lv, sim._vet_spr(0, 1000)])
		# Suppression gained: the same missile on both musket lines.
		sim.sup_on = 1
		sim._supp_add(0, 400, 1, mus, false)
		sim._supp_add(1, 400, 0, mus, false)
		if sim.u_sup[1] <= 0 or sim.u_sup[0] != sim.u_sup[1] * (100 - BattleSim.VET_SUP[lv]) / 100:
			ok = false
			_fail("vet %d: suppression gained %d against fresh %d" % [lv, sim.u_sup[0], sim.u_sup[1]])
		# Rally: a router out of reach gains 40 a second, a Seasoned one 25 % more, a Hardened 50 %.
		var rsim := BattleSim.new()
		rsim.setup({"width_m": 600, "height_m": 600, "ai_sides": [], "orders": [], "units": [
			Scenarios.unit(0, mus, 100, 100, 300, Scenarios.FACE_UP).merged({"vet": lv}),
			Scenarios.unit(0, mus, 100, 200, 300, Scenarios.FACE_UP),
			Scenarios.unit(1, mus, 100, 300, 30, Scenarios.FACE_DOWN)]}, 5)
		for u in 2:
			rsim._start_rout(u)
			rsim.u_morale[u] = -400
		for t in 20:
			rsim.step()
		var g0: int = rsim.u_morale[0] + 400
		var g1: int = rsim.u_morale[1] + 400
		if g1 <= 0 or g0 * 100 != g1 * (100 + BattleSim.VET_RALLY[lv]):
			ok = false
			_fail("vet %d: rally gain %d against fresh %d" % [lv, g0, g1])
		# Shield block: the West pikemen's shield (melee and missile) gains; the musketeers (none) do not.
		var shm := pik
		if UT.stat(shm, "shield") <= 0 or UT.stat(mus, "shield") != 0:
			ok = false
			_fail("vet: the shield rows changed (pikemen %d, musketeers %d)" % [UT.stat(shm, "shield"), UT.stat(mus, "shield")])
		# Hashed and through snapshot / restore.
		var h0: int = sim.state_hash()
		var sim2 := BattleSim.new()
		sim2.setup(sc, 77)
		var blob := sim.snapshot()
		var sim3 := BattleSim.new()
		sim3.setup(sc, 77)
		sim3.u_vet.fill(0)
		if not sim3.restore(blob) or sim3.u_vet[0] != lv or sim3.state_hash() != h0:
			ok = false
			_fail("vet %d: snapshot / restore lost the level" % lv)
		var fresh := sc.duplicate(true)
		for u in fresh["units"]:
			(u as Dictionary).erase("vet")
		var sf := BattleSim.new()
		sf.setup(fresh, 77)
		if sf.vet_on != 0 or sf.state_hash() == sim2.state_hash():
			ok = false
			_fail("vet %d: the level is not in the hash (or a fresh battle hashes it)" % lv)
		if not ok:
			bad += 1
	if bad == 0:
		print("PASS veterancy in battle: per level attack %s / defence %s (pikes %s / %s), morale %s, reload and scatter -%s / -%s %%, suppression -%s %%, rally +%s %%; no hp, armour, damage, reach or ammunition change; hashed, through snapshot / restore" % [
			str(BattleSim.VET_ATT), str(BattleSim.VET_DEF), str(BattleSim.VET_ATT_PIKE), str(BattleSim.VET_DEF_PIKE), str(BattleSim.VET_MOR),
			str(BattleSim.VET_RL), str(BattleSim.VET_SPR), str(BattleSim.VET_SUP), str(BattleSim.VET_RALLY)])
	# The picker: the unit entry's fourth element.
	var st := CS.default_setup(21)
	var e: Array = ["javelin", 60]
	st["sides"][0]["armies"][0]["units"] = [e, ["heavy", 100]]
	CS.set_unit_vet(e, 2)
	var fire := -1
	for k in CS.ammo_choices(UT.index_of("javelin")):
		fire = k
	if fire >= 0:
		CS.set_unit_ak(e, fire)
	var ok2 := CS.unit_vet(e) == 2 and CS.unit_vet(["heavy", 100]) == 0 and (fire < 0 or CS.unit_ak(e) == fire)
	var bt := CS.build(JSON.parse_string(JSON.stringify(st)))
	var vu := -1
	var n_vet := 0
	for ud in bt["scenario"]["units"]:
		if (ud as Dictionary).has("vet"):
			n_vet += 1
			vu = int(ud["vet"])
	if n_vet != 1 or vu != 2:
		ok2 = false
	CS.set_unit_vet(e, 0)
	if CS.unit_vet(e) != 0 or (fire < 0 and e.size() != 2):
		ok2 = false
	var b0 := CS.build(st)
	for ud in b0["scenario"]["units"]:
		if (ud as Dictionary).has("vet"):
			ok2 = false
	if ok2:
		print("PASS veterancy picker: a unit's level (the entry's fourth element) reaches the scenario's \"vet\" through a JSON round trip, kept by the ammunition picker; level 0 writes no key")
	else:
		_fail("veterancy picker: %s -> %d units with vet %d" % [str(e), n_vet, vu])


## The setup screen's Veterancy picker: a unit row's button (custom_vet_side_army_unit) reads Fresh, a tap sets Blooded
## (the entry's fourth element), a second Seasoned; the button reads the level.
func _check_vet_picker() -> void:
	const CustomBattle := preload("res://game/custom/custom_battle.gd")
	var st := CS.default_setup(4)
	st["sides"][0]["armies"][0]["units"] = [["heavy", 100], ["archer", 80]]
	var cb: Control = CustomBattle.new()
	cb.setup = st
	root.add_child(cb)
	await process_frame
	await process_frame
	cb._rebuild()
	await process_frame
	var b0 := cb.find_child("custom_vet_0_0_0", true, false) as Button
	var t0 := b0.text if b0 != null else "-"
	if b0 != null:
		b0.pressed.emit()
	await process_frame
	var b1 := cb.find_child("custom_vet_0_0_0", true, false) as Button
	if b1 != null:
		b1.pressed.emit()
	await process_frame
	var b2 := cb.find_child("custom_vet_0_0_0", true, false) as Button
	var e: Array = cb.setup["sides"][0]["armies"][0]["units"][0]
	var ok := t0 == "Fresh" and b2 != null and b2.text == "Seasoned" and CS.unit_vet(e) == 2 \
		and CS.unit_vet(cb.setup["sides"][0]["armies"][0]["units"][1]) == 0
	cb.queue_free()
	if ok:
		print("PASS veterancy picker on the setup screen: Fresh, a tap Blooded, another Seasoned (the entry %s)" % str(e))
	else:
		_fail("veterancy picker on the setup screen: %s -> %s, entry %s" % [t0, b2.text if b2 != null else "-", str(e)])
