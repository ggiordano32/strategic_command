extends SceneTree
## Headless lockstep test (milestone 5), no network:
##   godot --headless --script res://tests/lockstep_test.gd [-- --quick]
##
## 1. Sim snapshot / restore: on several scenarios (terrain, artillery,
##    cavalry, projectiles in flight, pending orders) a sim restored from a
##    snapshot has the source's hash and stays identical tick by tick.
##    Snapshot sizes at 2,000 and 4,000 soldiers are printed.
## 2. Lockstep: two peers (players 0 and 1, the enemy under the battle AI)
##    exchange messages through a simulated relay (server sequence numbers,
##    a different random latency per peer, FIFO per peer) and issue
##    scripted random orders (moves and attack-moves) with different local timing: orders for their
##    own units and for the other's (refused alike), gifts and gifts back,
##    pause and speed votes with acceptances and refusals, an army
##    withdrawal of one player. The lockstep hash must be equal on every
##    frame. Then a disconnect: the relay drops player 1 (takeover: player
##    0 commands every friendly unit), player 1 comes back by snapshot,
##    catches up, says ready, is admitted and regains command.
## 3. A third peer joins mid-battle from a snapshot plus the relay's buffer
##    and reproduces the host's hash on every later frame.
## 4. A solo run of the same scenario through Lockstep with one player
##    equals a plain BattleSim run with the same orders (the lockstep layer
##    adds nothing to solo play).
## 5. Settlement battles (city maps: paths, gates, the plaza): two peers
##    attacking a walled town (orders at its gates for batteries and foot)
##    and two peers defending one (opening and closing gates), every frame
##    equal; snapshots of woods and city battles restore exactly (in 1).
## 6. AI profiles (sim/ai_profile.gd): a scenario naming the default
##    profile ("ai_skill" / "ai_style" AVERAGE / BALANCED) hashes exactly as
##    one without the keys; another profile is in the hash from tick 0 and
##    survives snapshot / restore (a sim set up with the default profile
##    takes the snapshot's).
## 7. Easy (docs/AI.md step 2: the deliberate-mistake roller draws from the
##    sim's RNG and keeps its cooldowns in hashed sim state): an AI battle
##    with both sides at Easy restored from snapshots at several ticks runs
##    on with the original's hash; two peers against an Easy enemy AI, with
##    a third joining mid-battle by snapshot, hash equal on every frame,
##    and the enemy did make mistakes.
## 8. Skilled (docs/AI.md step 3: its memory, BattleSim.ai_mem, is hashed
##    sim state): AI battles with a Skilled side (both sides on a field, a
##    Skilled attacker and a Skilled defender of a walled city) restored
##    from snapshots at several ticks run on with the original's hash; two
##    peers against a Skilled enemy AI, with a third joining mid-battle by
##    snapshot, hash equal on every frame, and the enemy did use its
##    Skilled behaviours.
## 9. Deployment phase and head-to-head (custom battles): two peers placing
##    their units and readying (one early), a third joining by snapshot
##    during the deployment; head-to-head with the countdown starting the
##    battle, placements of the enemy's units and gifts to the enemy
##    refused, a drop (the AI takes the dropped player's side) and the
##    return (handed back); a drop during the deployment starts the battle
##    without waiting. Every frame equal.
## 11. Units do not pass through each other: two peers fighting a street
##    (each peer orders its first unit to Hold street through the lockstep,
##    pathing phase C6)
##    fight (two columns meeting in a 10 m street, the enemy AI), a third
##    joining by snapshot while units wait behind the fighting ones: every
##    frame equal.
## 12. Heroes and agents (docs/DESIGN.md "Heroes and agents"): two peers,
##    player 0 commanding side 0's characters (two assassins, a diplomat,
##    a champion); one order of each new kind through the lockstep
##    (ORDER_SABOTAGE at their battery, ORDER_ATTEMPT on their general,
##    ORDER_PARLEY with their routing light infantry); every frame equal,
##    the acts done on both peers, copies restored from A's sim mid-act run
##    on equal.
## 16. A fleet at the shore (2026-11-05; "--only=shore"; docs/design/battle_sim.md "A fleet at the shore (as
##    built)"): a port town's battle with ships on both sides, two peers sharing the defenders (their frigate and
##    sloops at the quay), the attackers under the AI: player 0 orders the Land of the ship it commands (ORDER_LAND,
##    a lockstep input), player 1 orders the Land of a ship it does not command (refused alike); every frame equal, the parties sent ashore on the same tick on both peers, a third peer restored from
##    A's snapshot while a party paddles follows every later frame, and copies restored mid-paddle run on equal.
## 13. Three peers (battles with several humans, N-player campaigns): two
##    humans on side 0 (players 0 and 1) and one on side 1 (player 2), a
##    fourth human of side 0 (player 3) absent, whose units the keeper
##    (player 0, the host) holds; nobody's side is the battle AI's. 1,200
##    frames equal on all three; each commands only their own units (orders
##    for anyone else's refused alike); a gift from A to B mid-battle (and
##    one from A to the enemy refused); a pause vote carried 2-1 (A asks, C
##    declines: still open, B accepts: paused on the same frame for all),
##    the resume 2-0 of 3; an observer restored from B's snapshot
##    mid-battle follows every later frame.
## 10. Siege equipment and wall towers: the equal-force walls-3 siege with
##    ladders, a ram, tower engines and a 20 minute limit, restored from a
##    snapshot taken mid-climb (and at other ticks) runs on identically;
##    two peers attacking it (each sends a ladder unit up a stretch and the
##    ram at the main gate) with a third joining by snapshot while a unit is
##    on its ladders: every frame equal.
## 14. Reinforcements (docs/DESIGN.md "Reinforcements"; "--only=reinf"):
##    two peers on side 0 (three units on the field, two reserves at their
##    edge) against the AI (three and one); A withdraws a unit at once (its
##    slot frees: a reserve comes up mid-battle), the rest come by the
##    REINF_TIME rule; the peers order the arrivals they command; a third
##    peer joins by snapshot after the first arrival. Every frame equal; the
##    arrivals the same on all three.
## 16. The end of the battle (docs/DESIGN.md "Battle end: End battle /
##    Continue"; "--only=end"): test_pike_front head to head (player 0
##    side 0, player 1 side 1). Run 1: B (the losing side) sends Continue
##    before the decision (ignored) and after it; a third peer joins by
##    snapshot during the pursuit; A sends End battle 70 s after the
##    decision. Every frame equal on all three, the pursue flag set on all,
##    the battle past END_AFTER and ended on the same tick everywhere by the
##    End. Run 2: A's End alone ends it at once on both.
## 17. Waypoints (docs/DESIGN.md "Waypoints"; "--only=wp"): skirmish, two
##    peers on side 0 against the AI; A gives one of its units a move and
##    two appended waypoints (one run), B one of its units a move and a
##    waypoint, then appends another mid-chain; A's append for B's unit is
##    refused alike; a third peer joins by snapshot with waypoints queued.
##    A's chain ends in an appended attack on an AI unit (ORDER_ATTACK
##    "append" 1, 2026-10-30): queued on both as the final record and given
##    on both at the same pop. Every frame equal, the same pops on all three.
## 21. Malformed inputs are refused whole (2026-11-26; "--only=malformed"; docs/design "Malformed inputs are refused
##    whole"): skirmish, players 0 and 1 on side 0 against the AI. Peer A gets the messages as sent (raw values), B
##    their JSON round trip, C the same messages with only the well formed inputs. Player 0 sends, one a frame, an
##    input with a bad value (a String, a bool, an Array, a Dictionary, null, a fractional, a huge float, a huge int,
##    infinity; in a move, a pause and the type) and each order type with a required key missing or an index out of
##    range, each beside a valid move; a message with a bad mark and one with a bad player. A, B and C hash equal on
##    every frame (a refused input changes nothing), A and B count the same `rejected`, marks and message numbers,
##    and a later valid move is applied.
## Exits 0 on success.

const BattleSim := preload("res://sim/battle_sim.gd")
const Lockstep := preload("res://sim/lockstep.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const AIProfile := preload("res://sim/ai_profile.gd")
const MapGen := preload("res://sim/mapgen.gd")
const FM := preload("res://sim/fixed_math.gd")
const Terrain := preload("res://sim/terrain.gd")
const SeaChecks := preload("res://tests/sea_checks.gd")

var _ok := true
var quick := false


func _init() -> void:
	quick = OS.get_cmdline_user_args().has("--quick")
	if OS.get_cmdline_user_args().has("--only=deploy"):
		_test_deploy("coop")
		_test_deploy("h2h")
		_test_deploy("h2h_drop")
		_test_deploy_unlimited()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=bld"):
		_test_bld()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=file"):
		_test_file()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=wx"):
		_test_wx()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=siege"):
		_test_siege_snapshots()
		_test_lockstep_siege()
		_test_lockstep_siege_deploy()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=chars"):
		_test_lockstep_chars()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=three"):
		_test_three_peers()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=reinf"):
		_test_lockstep_reinf()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=sea"):
		_test_sea()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=street"):
		_test_lockstep_street()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=end"):
		_test_lockstep_end()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=occupy"):
		_test_lockstep_occupy()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=wp"):
		_test_lockstep_wp()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=vet"):
		_test_vet()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=camp"):
		_test_camp()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=malformed"):
		_test_malformed()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	if OS.get_cmdline_user_args().has("--only=shore"):
		_test_lockstep_shore()
		print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
		quit(0 if _ok else 1)
		return
	_test_snapshots()
	_test_profiles()
	_test_lockstep()
	_test_three_peers()
	_test_solo_equivalence()
	_test_lockstep_city(1)
	_test_lockstep_city(0)
	_test_lockstep_city(1, true)
	_test_lockstep_city(0, true)
	_test_siege_snapshots()
	_test_lockstep_siege()
	_test_lockstep_siege_deploy()
	_test_lockstep_street()
	_test_lockstep_occupy()
	_test_lockstep_wp()
	_test_lockstep_shore()
	_test_lockstep_chars()
	_test_lockstep_reinf()
	_test_lockstep_end()
	_test_easy_snapshots()
	_test_lockstep_easy()
	_test_skilled_snapshots()
	_test_lockstep_skilled()
	_test_deploy("coop")
	_test_deploy("h2h")
	_test_deploy("h2h_drop")
	_test_deploy_unlimited()
	_test_sea()
	_test_vet()
	_test_wx()
	_test_file()
	_test_bld()
	_test_camp()
	_test_malformed()
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)


## 19. Attacking a held building (2026-11-12; "--only=bld"; docs/design/siege_and_towns.md "Attacking a held building
## (as built, 2026-11-12)"): a West open town; 40 musketeers of side 1 (no AI) go into the pitched-roof house nearest
## the middle by a scripted ORDER_OCCUPY; player 0's musketeers 45 m off its side face and player 1's light guns 60 m
## off its back are ordered at it through the lockstep (an attack on the occupants; the building order). The
## musketeers shoot at the men at the windows facing them (walking to a spot with a line when they have none), the
## battery re-sites to a spot with a line to the building (_art_reline_pass) and fires; every frame equal on A and
## B; a third peer restored from A's snapshot while the battery is on its way follows every later frame; a plain sim
## restored mid-move runs on hash-equal.
func _test_bld() -> void:
	var scen: Dictionary = Scenarios.west_town(12, 1, 0, 0, Terrain.K_FLAT, MapGen.PAL_GREEN, MapGen.CUL_LATIN)
	scen["ai_sides"] = []
	scen["deploy_time"] = 0
	scen["equip"] = []
	var g := BattleSim.new()
	g.setup(scen.duplicate(true), 4242)
	var bb := -1
	var bd := 1 << 40
	for b in g.ob_ok.size():
		if g.ob_ok[b] == 0 or g.ob_sn[b] < 10 or g.ob_flat[b] != 0:
			continue
		var d := FM.approx_len(g.ob_dx[b] - g.field_w / 2, g.ob_dy[b] - g.field_h / 2)
		if d < bd:
			bd = d
			bb = b
	if bb < 0:
		_fail("bld: no house")
		return
	var oc := FM.cos_a(g.ob_face[bb])
	var os := FM.sin_a(g.ob_face[bb])
	var ps: Vector2i = BattleSim.open_snap(g, g.ob_ix[bb] - os * 45 * 1024 / FM.TRIG_ONE, g.ob_iy[bb] + oc * 45 * 1024 / FM.TRIG_ONE, MapGen.NAV_GROUND)
	var pg: Vector2i = BattleSim.open_snap(g, g.ob_ix[bb] - oc * 60 * 1024 / FM.TRIG_ONE, g.ob_iy[bb] - os * 60 * 1024 / FM.TRIG_ONE, MapGen.NAV_GROUND)
	var dp: Vector2i = BattleSim.open_snap(g, g.ob_dx[bb], g.ob_dy[bb], MapGen.NAV_GROUND)
	scen["units"] = [Scenarios.unit(0, UT.index_of("musketeers"), 100, ps.x / 1024, ps.y / 1024, FM.atan2_a(dp.y - ps.y, dp.x - ps.x)),
		Scenarios.unit(0, UT.index_of("light_gun"), 12, pg.x / 1024, pg.y / 1024, FM.atan2_a(dp.y - pg.y, dp.x - pg.x)),
		Scenarios.unit(1, UT.index_of("musketeers"), 40, dp.x / 1024, dp.y / 1024, 0)]
	scen["orders"] = [{"tick": 1, "type": BattleSim.ORDER_OCCUPY, "unit": 2, "building": bb},
		BattleSim.make_fire_order(1, 0, 0), BattleSim.make_fire_order(1, 1, 0)]
	var home: Array = [0, 1, -1]
	var relay := Relay.new()
	var pa := _new_peer(scen, home, 0, "A", [0, 1])
	var pb := _new_peer(scen, home, 1, "B", [0, 1])
	pa.latency = 1
	pb.latency = 3
	pb.d = 4
	var peers: Array[Peer] = [pa, pb]
	var total := 1300 if quick else 1700
	var pc: Peer = null
	var c_join := -1
	var now := 0
	var ordered := false
	var a0 := Vector2i.ZERO
	var g0 := Vector2i.ZERO
	var al0 := 0
	var am0 := 0
	var ea0 := 0
	while now < total * 3 and mini(pa.ls.frame, pb.ls.frame) < total:
		now += 1
		var sa = pa.ls.sim
		if not ordered and sa.tick >= 420 and sa.u_occ[2] == bb + 1:
			ordered = true
			a0 = Vector2i(sa.u_ax[0], sa.u_ay[0])
			g0 = Vector2i(sa.u_ax[1], sa.u_ay[1])
			al0 = sa.u_alive[2]
			am0 = sa.u_ammo[0]
			ea0 = _eng_shot(sa, 1)
			pa.issue({"type": BattleSim.ORDER_ATTACK, "unit": 0, "target": 2, "run": 0})
			pb.issue({"type": BattleSim.ORDER_ATTACK, "unit": 1, "target": -1, "bld": bb, "run": 0})
		for q in peers:
			q.flush(relay, now)
			q.deliver(relay, now)
			q.run(q.rng.randi() % 3, true)
		if pc != null:
			pc.flush(relay, now)
			pc.deliver(relay, now)
			pc.run(4, true)
		elif ordered and sa.u_order[1] == BattleSim.O_MOVE and sa.u_wpn[1] > 0 and sa.u_moved[1] > 0:
			c_join = now
			pc = _new_peer(scen, home, 1, "C", [0, 1])
			pc.online = true
			pc.latency = 2
			if not pc.ls.restore(pa.ls.snapshot()):
				_fail("bld lockstep: C could not restore A's snapshot")
				return
			pc.hashes[pc.ls.frame] = pc.ls.state_hash()
			pc.cursor = 0
			while pc.cursor < relay.items.size() and int(relay.items[pc.cursor]["s"]) <= pc.ls.last_s:
				pc.cursor += 1
			pc.sent_k = 1 << 30
			var a1 := BattleSim.new()
			a1.setup(scen.duplicate(true), 4242)
			var a2 := BattleSim.new()
			a2.setup(scen.duplicate(true), 4242)
			if not a1.restore(sa.snapshot()) or not a2.restore(sa.snapshot()) or a2.state_hash() != sa.state_hash():
				_fail("bld: a plain sim did not restore A's snapshot mid-move")
				return
			var bad := 0
			for t in 200:
				a1.step()
				a2.step()
				if a1.state_hash() != a2.state_hash():
					bad += 1
			if bad > 0:
				_fail("bld: copies restored mid-move diverged (%d of 200 ticks)" % bad)
				return
	var n_ab := _compare(pa, pb, 0, "bld A/B")
	var n_ac := _compare(pa, pc, c_join, "bld A/C") if pc != null else 0
	var s2 = pa.ls.sim
	var fired: int = am0 - s2.u_ammo[0]
	var gfired: int = ea0 - _eng_shot(s2, 1)
	var lost: int = al0 - s2.u_alive[2]
	var gwalk: int = FM.approx_len(s2.u_ax[1] - g0.x, s2.u_ay[1] - g0.y) / 1024
	if not ordered or pc == null or n_ab < total / 2 or n_ac < 100 or fired <= 0 or gfired <= 0 or lost <= 0 \
			or s2.stat_art_reline < 1:
		_fail("bld lockstep: ordered %s, frames A/B %d A/C %d (C joined %d), musket shots %d, gun shots %d, occupants lost %d, battery re-sited %d (walked %d m)" % [
			ordered, n_ab, n_ac, c_join, fired, gfired, lost, s2.stat_art_reline, gwalk])
	else:
		print("PASS bld lockstep: musketeers fired %d (walked %d m), the battery re-sited %d time(s) (%d m) and fired %d, occupants lost %d; %d frames A/B and %d A/C (C joined mid-move at step %d) equal, a plain sim restored mid-move ran 200 ticks equal" % [
			fired, FM.approx_len(s2.u_ax[0] - a0.x, s2.u_ay[0] - a0.y) / 1024, s2.stat_art_reline, gwalk, gfired, lost, n_ab, n_ac, c_join])


func _eng_shot(sim, u: int) -> int:
	var n := 0
	for k in sim.u_neng[u]:
		n += sim.e_ammo[sim.u_eng0[u] + k]
	return n


## 16. Veterancy (2026-11-06; "--only=vet"): bench_2000 with side 0's units at levels 1-3 by index and side 1 fresh,
## both sides AI: the levels are in the state hash (the same battle with no level hashes otherwise from the first
## tick), a copy restored from a snapshot at 60 s carries them and runs on hash-equal for 30 s, and a battle with no
## level keeps vet_on 0 (u_vet out of the hash: every golden stays).
## 20. The camp's gates (2026-11-20; "--only=camp"; docs/design/siege_and_towns.md "The camp's gates and trace"): a
## fortified field battle, both sides the battle AI. The gates' hit points and states are in the hash; a copy restored
## (on a fresh setup) from a snapshot taken while a gate is half hacked down runs on hash-equal for 60 s, its obstacle
## grid as the original's; a section burnt down (wrecked) before a snapshot comes back open on the restored copy.
func _test_camp() -> void:
	var units := [Scenarios.unit(1, UT.HEAVY, 100, 150, 120, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.HEAVY, 100, 250, 120, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.ARCHER, 80, 200, 135, Scenarios.FACE_DOWN),
		Scenarios.unit(0, UT.HEAVY, 100, 120, 320, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.HEAVY, 100, 200, 320, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.HEAVY, 100, 280, 320, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.ARCHER, 80, 200, 290, Scenarios.FACE_UP)]
	var scen := {"width_m": 400, "height_m": 420, "ai_sides": [0, 1], "units": units, "orders": [], "fortified": 1}
	var a := BattleSim.new()
	a.setup(scen.duplicate(true), 2024)
	if a.cg_on != 1 or a.n_gates < 2:
		_fail("camp: no camp gates (cg_on %d, %d gates)" % [a.cg_on, a.n_gates])
		return
	var h0 := a.state_hash()
	a.g_hp[0] -= 100
	var h1 := a.state_hash()
	a.g_hp[0] += 100
	if h0 == h1:
		_fail("camp: a gate's hit points are not in the hash")
		return
	var half := -1
	while a.tick < 6000 and a.winner < 0:
		a.step()
		for g in a.n_gates:
			if a.g_state[g] == BattleSim.GATE_CLOSED and a.g_hp[g] * 10 < a.g_hp0[g] * 8 and a.g_hp[g] * 10 > a.g_hp0[g] * 2:
				half = g
		if half >= 0:
			break
	if half < 0:
		_fail("camp: no gate was hacked half down in 600 s")
		return
	var t_snap := a.tick
	var hp_snap: int = a.g_hp[half] / 100
	var b := BattleSim.new()
	b.setup(scen.duplicate(true), 2024)
	if not b.restore(a.snapshot()) or b.state_hash() != a.state_hash() or b.obs != a.obs:
		_fail("camp: restore with gate %d at %d / %d did not reproduce the hash and the grid" % [half, a.g_hp[half] / 100, a.g_hp0[half] / 100])
		return
	var bad := 0
	for t in 600:
		a.step()
		b.step()
		if a.state_hash() != b.state_hash():
			bad += 1
	if bad > 0 or a.obs != b.obs:
		_fail("camp: the restored copy diverged (%d of 600 ticks)" % bad)
		return
	# A section burnt down: its palisade open again on a restored copy.
	var c := BattleSim.new()
	c.setup(scen.duplicate(true), 2024)
	for t in 50:
		c.step()
	var q := c.cg_q0
	while q < c.cg_q1 and c.q_kind[q] != BattleSim.EQ_RAMPART:
		q += 1
	var open0 := 0
	for cc in c.obs.size():
		if c.cw_cell[cc] == q + 1 and c.obs[cc] == MapGen.C_PALI:
			open0 += 1
	c._eq_wreck(q)
	var d := BattleSim.new()
	d.setup(scen.duplicate(true), 2024)
	if not d.restore(c.snapshot()) or d.obs != c.obs or d.nav != c.nav or d.state_hash() != c.state_hash() or open0 == 0 \
			or not c.camp_breach() or not d.camp_breach():
		_fail("camp: a burnt section's %d cells did not come back open on a restored copy" % open0)
		return
	# The route preview plans for the unit's own side (2026-11-26): route_to(..., side) gives the camp side's route
	# whichever side the sim planned for last, and puts the sim's side back.
	var e := BattleSim.new()
	e.setup(scen.duplicate(true), 2024)
	for t in 20:
		e.step()
	var cs: int = e.cg_side
	var uo := -1
	var ue := -1
	for u in e.n_units:
		if e.u_side[u] == cs and uo < 0 and UT.cls(e.u_type[u]) != UT.CLS_MISSILE:
			uo = u
		elif e.u_side[u] != cs and ue < 0 and UT.cls(e.u_type[u]) != UT.CLS_MISSILE:
			ue = u
	var src := Vector2i(e.u_ax[ue], e.u_ay[ue])
	var dst := Vector2i(e.u_ax[uo], e.u_ay[uo])
	var gm: int = e._ground_mask(uo)
	e._plan_path(ue, dst.x, dst.y)  # (the sim plans for the enemy side)
	var r_after_enemy: PackedInt32Array = e.route_to(src.x, src.y, dst.x, dst.y, gm, cs)
	var ps_kept: bool = e._ps == 1 - cs
	e._plan_path(uo, src.x, src.y)  # (the sim plans for the camp's side)
	var r_after_own: PackedInt32Array = e.route_to(src.x, src.y, dst.x, dst.y, gm, cs)
	var r_enemy: PackedInt32Array = e.route_to(src.x, src.y, dst.x, dst.y, gm, 1 - cs)
	if r_after_enemy != r_after_own or not ps_kept or e._ps != cs:
		_fail("camp: route_to for the camp's side differs after the sim planned for the enemy (%s / %s), or the sim's side was not put back" % [
			r_after_enemy, r_after_own])
		return
	# The sim's own planners too (2026-11-26): planned for the enemy side, snapshot, restored into a fresh sim (whose
	# _ps is whatever restore() left); an attack-move by the camp side's unit at the enemy runs on hash-equal.
	e._plan_path(ue, dst.x, dst.y)
	var f := BattleSim.new()
	f.setup(scen.duplicate(true), 2024)
	if not f.restore(e.snapshot()):
		_fail("camp: restore for the attack-move check failed")
		return
	var adv := {"tick": e.tick, "type": BattleSim.ORDER_ADVANCE, "unit": uo, "x": src.x, "y": src.y, "facing": e.u_face[uo],
		"width": 30 * BattleSim.M, "run": 0}
	e.queue_order(adv.duplicate())
	f.queue_order(adv.duplicate())
	var adv_bad := 0
	for t in 400:
		e.step()
		f.step()
		if e.state_hash() != f.state_hash():
			adv_bad += 1
	if adv_bad > 0 or e.route_to(src.x, src.y, dst.x, dst.y, gm, cs) != f.route_to(src.x, src.y, dst.x, dst.y, gm, cs):
		_fail("camp: an attack-move after a restore diverged from the unrestored sim (%d of 400 ticks)" % adv_bad)
		return
	print("PASS camp: gates' hit points in the hash; restored at %.1f s with gate %d at %d of %d hp, 600 ticks hash-equal and the same grid; a burnt section's %d palisade cells open on a restored copy; route_to for the camp's side the same after planning for either side (%d waypoints; %d for the enemy side); an attack-move after a restore 400 ticks hash-equal (%d charges)" % [
		t_snap / 10.0, half, hp_snap, a.g_hp0[half] / 100, open0, r_after_own.size() / 2, r_enemy.size() / 2, e.stat_adv_charge])


func _test_vet() -> void:
	var scen: Dictionary = Scenarios.make("battle_2000")
	scen["ai_sides"] = [0, 1]
	var plain: Dictionary = scen.duplicate(true)
	var k := 0
	for ud in scen["units"]:
		if int(ud["side"]) == 0:
			ud["vet"] = 1 + k % 3
			k += 1
	var a := BattleSim.new()
	a.setup(scen, 4711)
	var p := BattleSim.new()
	p.setup(plain, 4711)
	if a.vet_on != 1 or p.vet_on != 0 or a.state_hash() == p.state_hash():
		_fail("vet: the levels are not in the hash (vet_on %d / %d)" % [a.vet_on, p.vet_on])
		return
	while a.tick < 600 and a.winner < 0:
		a.step()
	var b := BattleSim.new()
	b.setup(plain, 4711)
	if not b.restore(a.snapshot()) or b.state_hash() != a.state_hash() or b.vet_on != 1 or b.u_vet != a.u_vet:
		_fail("vet: restore at 60 s did not reproduce the levels and the hash")
		return
	var bad := 0
	for t in 300:
		a.step()
		b.step()
		if a.state_hash() != b.state_hash():
			bad += 1
	if bad > 0:
		_fail("vet: the restored copy diverged (%d of 300 ticks)" % bad)
	else:
		print("PASS vet: levels 1-3 on side 0 in the hash, through snapshot / restore at 60 s (restored on a fresh setup), 300 ticks equal; no level: vet_on 0")


## 17. Weather (2026-11-09; "--only=wx"; sim/wx.gd): bench_west_muskets under "downpour,wet" (muskets, guns, mud):
## the tiers are in the hash (the same battle with no weather hashes otherwise from the first tick; "overcast,summer"
## hashes as no weather), a copy restored from a snapshot at 40 s carries them and runs on hash-equal for 30 s, and two
## peers through Lockstep (the enemy under the battle AI) hash alike on every frame, a third joining from a snapshot too.
func _test_wx() -> void:
	var scen: Dictionary = Scenarios.make("bench_west_muskets")
	scen["ai_sides"] = [0, 1]
	var plain: Dictionary = scen.duplicate(true)
	var over: Dictionary = scen.duplicate(true)
	over["weather"] = "overcast,summer"
	scen["weather"] = "downpour,wet"
	var a := BattleSim.new()
	a.setup(scen, 4711)
	var p := BattleSim.new()
	p.setup(plain, 4711)
	var o := BattleSim.new()
	o.setup(over, 4711)
	if a.wx_on != 1 or p.wx_on != 0 or o.wx_on != 0 or a.state_hash() == p.state_hash() or o.state_hash() != p.state_hash():
		_fail("wx: the tiers are not in the hash, or overcast is (wx_on %d / %d / %d)" % [a.wx_on, p.wx_on, o.wx_on])
		return
	while a.tick < 400 and a.winner < 0:
		a.step()
	var b := BattleSim.new()
	b.setup(plain, 4711)
	if not b.restore(a.snapshot()) or b.state_hash() != a.state_hash() or b.wx_on != 1 or b.wx_t != a.wx_t or b.wx_rl != a.wx_rl:
		_fail("wx: restore at 40 s did not reproduce the weather and the hash")
		return
	var bad := 0
	for t in 300:
		a.step()
		b.step()
		if a.state_hash() != b.state_hash():
			bad += 1
	if bad > 0:
		_fail("wx: the restored copy diverged (%d of 300 ticks)" % bad)
		return
	print("PASS wx: downpour,wet in the hash (overcast not), through snapshot / restore at 40 s (on a plain setup), 300 ticks equal")
	var ls: Dictionary = scen.duplicate(true)
	ls["ai_sides"] = [1]
	var probe := BattleSim.new()
	probe.setup(ls, 4242)
	var home := _home_split(probe)
	var enemy: Array = []
	for u in probe.n_units:
		if probe.u_side[u] == 1:
			enemy.append(u)
	var relay := Relay.new()
	var pa := _new_peer(ls, home, 0, "A", [0, 1])
	var pb := _new_peer(ls, home, 1, "B", [0, 1])
	pa.latency = 1
	pb.latency = 3
	pb.d = 4
	var peers: Array[Peer] = [pa, pb]
	var total := 600 if quick else 1500
	var pc: Peer = null
	var c_join := total / 3
	var now := 0
	while now < total * 3 and mini(pa.ls.frame, pb.ls.frame) < total:
		now += 1
		for q in peers:
			_script(q, now, enemy)
			q.flush(relay, now)
			q.deliver(relay, now)
			q.run(q.rng.randi() % 3, true)
		if pc != null:
			pc.flush(relay, now)
			pc.deliver(relay, now)
			pc.run(4, true)
		if now == c_join:
			pc = _new_peer(ls, home, 1, "C", [0, 1])
			pc.online = true
			pc.latency = 2
			if not pc.ls.restore(pa.ls.snapshot()):
				_fail("wx lockstep: C could not restore A's snapshot")
				return
			pc.hashes[pc.ls.frame] = pc.ls.state_hash()
			pc.cursor = 0
			while pc.cursor < relay.items.size() and int(relay.items[pc.cursor]["s"]) <= pc.ls.last_s:
				pc.cursor += 1
			pc.sent_k = 1 << 30
	var n_ab := _compare(pa, pb, 0, "wx A/B")
	var n_ac := _compare(pa, pc, c_join, "wx A/C") if pc != null else 0
	if n_ab < total / 2 or n_ac < 100 or pa.ls.sim.wx_on != 1:
		_fail("wx lockstep: too few frames compared (A/B %d, A/C %d) or no weather (wx_on %d)" % [n_ab, n_ac, pa.ls.sim.wx_on])
	elif n_ab > 0 and n_ac > 0:
		print("PASS wx lockstep: downpour,wet, %d frames A/B and %d A/C equal (sim tick %d)" % [n_ab, n_ac, pa.ls.sim.tick])
	if SeaChecks.weather() > 0:
		_ok = false


## 18. Units file through openings (2026-11-11; "--only=file"; docs/design/battle_sim.md "Units file through
## openings (as built, 2026-11-11)"): a Rome walls-1 ring town defended by two peers (side 0; the attackers under
## the AI, far off yet), the main gate opened by player 0 (ORDER_GATE through the lockstep) and two of their foot
## units sent out through it 40 m beyond (a sally): each narrows to the gate, files through and opens out
## (u_gp* set: fil_used on both); every frame equal on A and B; a third peer restored from A's snapshot while a
## unit is filing follows every later frame; and a plain sim restored from a snapshot mid-file runs on hash-equal.
func _test_file() -> void:
	var scen: Dictionary = Scenarios.siege_test(11, 1, 1, MapGen.PAL_DRY, Terrain.K_FLAT, 0)
	scen["ai_sides"] = [1]
	scen["deploy_time"] = 0
	scen["equip"] = []
	# (The attackers: one small unit in a far corner, so the sally files out unopposed.)
	var keep: Array = []
	var one := false
	for ud in scen["units"]:
		if int(ud["side"]) == 0:
			keep.append(ud)
		elif not one:
			one = true
			ud["count"] = 10
			ud["x_m"] = 15
			ud["y_m"] = 15
			keep.append(ud)
	scen["units"] = keep
	var probe := BattleSim.new()
	probe.setup(scen.duplicate(true), 4242)
	var home := _home_split(probe)
	var g := 0
	var movers: Array = []  # [unit, player]: of each player the foot unit inside the town nearest the gate
	var rin: int = probe.reach_at(probe.g_ix[g], probe.g_iy[g])
	for pl in 2:
		var best := -1
		var best_d := 1 << 40
		for u in probe.n_units:
			if probe.u_side[u] != 0 or int(home[u]) != pl or probe.u_wall[u] != 0 or probe.u_cls[u] == UT.CLS_ART \
					or probe.u_cls[u] == UT.CLS_CAV or probe.u_alive[u] < 40 or probe.reach_at(probe.u_ax[u], probe.u_ay[u]) != rin:
				continue
			var d := FM.approx_len(probe.u_ax[u] - probe.g_x[g], probe.u_ay[u] - probe.g_y[g])
			if d < best_d:
				best_d = d
				best = u
		if best >= 0:
			movers.append([best, pl])
	if movers.size() < 2:
		_fail("file: no two foot units of the two players")
		return
	var c := FM.cos_a(probe.g_dir[g])
	var s := FM.sin_a(probe.g_dir[g])
	var dx: int = probe.g_x[g] + c * 40 * 1024 / FM.TRIG_ONE
	var dy: int = probe.g_y[g] + s * 40 * 1024 / FM.TRIG_ONE
	var relay := Relay.new()
	var pa := _new_peer(scen, home, 0, "A", [0, 1])
	var pb := _new_peer(scen, home, 1, "B", [0, 1])
	pa.latency = 1
	pb.latency = 3
	pb.d = 4
	var peers: Array[Peer] = [pa, pb]
	var total := 1200 if quick else 1500
	var pc: Peer = null
	var c_join := -1
	var now := 0
	var filed := 0
	var opened := 0
	while now < total * 3 and mini(pa.ls.frame, pb.ls.frame) < total:
		now += 1
		if now == 2:
			pa.issue({"type": BattleSim.ORDER_GATE, "unit": int(movers[0][0] if int(movers[0][1]) == 0 else movers[1][0]), "gate": g, "on": 0})
		if now == 12:
			for mv in movers:
				var q: Peer = pa if int(mv[1]) == 0 else pb
				q.issue({"type": BattleSim.ORDER_MOVE, "unit": int(mv[0]), "x": dx, "y": dy, "facing": probe.g_dir[g],
					"width": 30 * 1024, "run": 0})
		for q in peers:
			q.flush(relay, now)
			q.deliver(relay, now)
			q.run(q.rng.randi() % 3, true)
		if pc != null:
			pc.flush(relay, now)
			pc.deliver(relay, now)
			pc.run(4, true)
		var sa = pa.ls.sim
		if sa.g_state[g] == BattleSim.GATE_OPEN:
			opened = 1
		var any := false
		for mv in movers:
			if sa.u_gpx[int(mv[0])] >= 0:
				any = true
		if any:
			filed += 1
		if pc == null and any and filed == 20:
			c_join = now
			pc = _new_peer(scen, home, 1, "C", [0, 1])
			pc.online = true
			pc.latency = 2
			if not pc.ls.restore(pa.ls.snapshot()):
				_fail("file lockstep: C could not restore A's snapshot")
				return
			pc.hashes[pc.ls.frame] = pc.ls.state_hash()
			pc.cursor = 0
			while pc.cursor < relay.items.size() and int(relay.items[pc.cursor]["s"]) <= pc.ls.last_s:
				pc.cursor += 1
			pc.sent_k = 1 << 30
			# (and a plain sim from A's sim's snapshot, mid-file, runs on hash-equal)
			var a2 := BattleSim.new()
			a2.setup(scen.duplicate(true), 4242)
			var a1 := BattleSim.new()
			a1.setup(scen.duplicate(true), 4242)
			if not a1.restore(sa.snapshot()) or not a2.restore(sa.snapshot()) or a2.state_hash() != sa.state_hash():
				_fail("file: a plain sim did not restore A's snapshot mid-file")
				return
			var bad := 0
			for t in 200:
				a1.step()
				a2.step()
				if a1.state_hash() != a2.state_hash():
					bad += 1
			if bad > 0 or a1.fil_used != 1:
				_fail("file: copies restored mid-file diverged (%d of 200 ticks, fil_used %d)" % [bad, a1.fil_used])
				return
	var n_ab := _compare(pa, pb, 0, "file A/B")
	var n_ac := _compare(pa, pc, 0, "file A/C") if pc != null else 0
	var sa2 = pa.ls.sim
	var sb2 = pb.ls.sim
	var outside := 0
	for mv in movers:
		var u: int = int(mv[0])
		if (sa2.u_cx[u] - sa2.g_x[g]) * c + (sa2.u_cy[u] - sa2.g_y[g]) * s > 10 * 1024 * FM.TRIG_ONE:
			outside += 1
	if pc == null or n_ab < total / 2 or n_ac < 100 or sa2.fil_used != 1 or sb2.fil_used != 1 or opened == 0 \
			or outside < 2:
		_fail("file lockstep: too few frames (A/B %d, A/C %d), no filing (fil_used %d / %d), the gate never opened (%d) or units not out (%d)" % [
			n_ab, n_ac, sa2.fil_used, sb2.fil_used, opened, outside])
	elif n_ab > 0 and n_ac > 0:
		print("PASS file lockstep: the gate opened and %d of 2 units filed out through it (%d men a unit), %d frames A/B and %d A/C (C joined mid-file at step %d) equal, a plain sim restored mid-file ran 200 ticks equal" % [
			outside, sa2.u_alive[int(movers[0][0])], n_ab, n_ac, c_join])


## 15. Sea battles (N3a; "--only=sea"; tests/sea_checks.gd): two peers
## sharing side 0 of a sea battle by a coast against the battle AI, random
## orders (their own ships' and, refused alike, the other's), every frame
## equal; a third peer restored from A's snapshot mid-battle follows; solo
## through Lockstep equals the plain SeaSim; a Douse order from the peer
## that commands the ship applied alike (the other's refused alike), a
## joiner from a snapshot mid-douse follows. Live co-op at sea
## (SeaChecks.lockstep_coop): two players on one side with a deck melee and
## a fire ship, a ship given and ordered by its new commander, pause and
## speed votes, a drop and re-admission, a joiner from a snapshot; every
## frame equal on all three. The deployment (SeaChecks.lockstep_deploy, 2026-11-12): placements and Readies alike,
## a joiner mid-deployment, a restored sim hashing alike.
func _test_sea() -> void:
	if SeaChecks.lockstep() > 0:
		_ok = false
	if SeaChecks.lockstep_coop() > 0:
		_ok = false
	if SeaChecks.lockstep_deploy() > 0:
		_ok = false


func _fail(msg: String) -> void:
	_ok = false
	printerr("FAIL " + msg)


# ------------------------------------------------------------- profiles ---

func _test_profiles() -> void:
	var base := Scenarios.make("skirmish")
	var plain := BattleSim.new()
	plain.setup(base, 7)
	var named := base.duplicate(true)
	named["ai_skill"] = [1, 1]
	named["ai_style"] = [1, 1]
	var dflt := BattleSim.new()
	dflt.setup(named, 7)
	var other := base.duplicate(true)
	other["ai_skill"] = [2, 0]
	other["ai_style"] = [0, 2]
	var prof := BattleSim.new()
	prof.setup(other, 7)
	if dflt.state_hash() != plain.state_hash():
		_fail("profiles: the default profile named in the scenario changed the hash")
	if prof.state_hash() == plain.state_hash():
		_fail("profiles: another profile is not in the hash at tick 0")
	for t in 50:
		prof.step()
	var snap := prof.snapshot()
	var back := BattleSim.new()
	back.setup(base, 7)
	if not back.restore(snap) or back.state_hash() != prof.state_hash() \
			or back.ai_skill != prof.ai_skill or back.ai_style != prof.ai_style:
		_fail("profiles: snapshot / restore lost the AI profile")
	else:
		print("PASS profiles: default hashes as before, others hashed (%08x vs %08x), snapshot keeps them" % [
			prof.state_hash(), plain.state_hash()])
	# The plays (sim/plays.gd, docs/AI.md 44): "ai_plays" every bit (-1)
	# hashes as no key; another mask is in the hash from tick 0 and survives
	# snapshot / restore, with the plays' memory (play_field: the tercio runs).
	var pf := Scenarios.make("play_field")
	pf.erase("ai_plays")
	var p0 := BattleSim.new()
	p0.setup(pf, 7)
	var pfa := pf.duplicate(true)
	pfa["ai_plays"] = [-1, -1]
	var p1 := BattleSim.new()
	p1.setup(pfa, 7)
	var pfb := pf.duplicate(true)
	pfb["ai_plays"] = [1, 0]
	var p2 := BattleSim.new()
	p2.setup(pfb, 7)
	if p1.state_hash() != p0.state_hash() or p1.ai_plays != PackedInt32Array([-1, -1]):
		_fail("plays: ai_plays every bit named in the scenario changed the hash")
	if p2.state_hash() == p0.state_hash() or p2.ai_plays != PackedInt32Array([1, 0]):
		_fail("plays: another ai_plays mask is not parsed or not in the hash at tick 0")
	for t in 300:
		p2.step()
	var psnap := p2.snapshot()
	var pback := BattleSim.new()
	pback.setup(pf, 7)
	if not pback.restore(psnap) or pback.state_hash() != p2.state_hash() or pback.ai_plays != p2.ai_plays \
			or pback.ai_mem != p2.ai_mem:
		_fail("plays: snapshot / restore lost ai_plays or the plays' memory")
	else:
		for t in 300:
			p2.step()
			pback.step()
		if pback.state_hash() != p2.state_hash():
			_fail("plays: a restored play_field does not run on exactly")
		else:
			print("PASS plays: ai_plays default hashes as before, a mask is hashed (%08x vs %08x), snapshot keeps it and the plays' memory" % [
				p2.state_hash(), p0.state_hash()])


# ----------------------------------------------------------------- easy ---

## Mistakes made by sim side `side` (BattleSim.stat_aic, AIProfile C_MISTAKE..).
static func _mistakes(sim, side: int) -> int:
	var n := 0
	for m in AIProfile.N_MISTAKES:
		n += sim.stat_aic[side * AIProfile.N_COUNTERS + AIProfile.C_MISTAKE + m]
	return n


## Both sides at Easy: snapshot / restore at several ticks runs on exactly.
func _test_easy_snapshots() -> void:
	for key in ["battle_2000", "siege_town"]:
		var scen: Dictionary = Scenarios.make(key)
		scen["ai_sides"] = [0, 1]
		scen["ai_skill"] = [0, 0]
		var a := BattleSim.new()
		a.setup(scen, 31337)
		var bad := 0
		var checks := 0
		for stop in ([600, 1500] if quick and key != "siege_town" else [600, 1500, 2400]):
			while a.tick < stop and a.winner < 0:
				a.step()
			var b := BattleSim.new()
			b.setup(scen, 31337)
			if not b.restore(a.snapshot()) or b.state_hash() != a.state_hash():
				_fail("easy %s: restore at tick %d did not reproduce the hash" % [key, stop])
				return
			for t in 200:
				a.step()
				b.step()
				checks += 1
				if a.state_hash() != b.state_hash():
					bad += 1
		if bad > 0:
			_fail("easy %s: restored copies diverged (%d of %d ticks)" % [key, bad, checks])
		else:
			print("PASS easy %s: both sides Easy, snapshot / restore runs on identically (%d ticks checked), mistakes %d / %d, cooldowns %s" % [
				key, checks, _mistakes(a, 0), _mistakes(a, 1), str(a.ai_mist)])
		if _mistakes(a, 0) + _mistakes(a, 1) == 0:
			_fail("easy %s: no mistake was made" % key)


## Two peers (side 0) against an Easy enemy AI, a third joining mid-battle:
## every frame hash-equal; the enemy made mistakes.
func _test_lockstep_easy() -> void:
	var scen: Dictionary = Scenarios.make("battle_2000")
	scen["ai_sides"] = [1]
	scen["ai_skill"] = [1, 0]
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var enemy: Array = []
	for u in probe.n_units:
		if probe.u_side[u] == 1:
			enemy.append(u)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var total := 1200 if quick else 3000
	var c: Peer = null
	var c_join := total / 3
	var now := 0
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			_script(p, now, enemy)
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		if now == c_join:
			c = _new_peer(scen, home, 1, "C", [0, 1])
			c.online = true
			c.latency = 2
			if not c.ls.restore(a.ls.snapshot()):
				_fail("easy lockstep: C could not restore A's snapshot")
				return
			c.hashes[c.ls.frame] = c.ls.state_hash()
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30
	var n_ab := _compare(a, b, 0, "easy A/B")
	var n_ac := _compare(a, c, c_join, "easy A/C") if c != null else 0
	var mk := _mistakes(a.ls.sim, 1)
	if n_ab < total / 2 or n_ac < 100:
		_fail("easy lockstep: too few frames compared (A/B %d, A/C %d)" % [n_ab, n_ac])
	elif n_ab > 0 and n_ac > 0:
		print("PASS easy lockstep: %d frames A/B and %d A/C equal against an Easy enemy (sim tick %d, its mistakes %d)" % [
			n_ab, n_ac, a.ls.sim.tick, mk])
	if mk == 0:
		_fail("easy lockstep: the Easy enemy made no mistake")


# -------------------------------------------------------------- skilled ---

## Skilled behaviours carried out by sim side `side` (rotations, reserve
## commits and the Skilled-only counters of BattleSim.stat_aic).
static func _skilled(sim, side: int) -> int:
	var n := 0
	for c in [AIProfile.C_ROTATION, AIProfile.C_RESERVE_COMMIT, AIProfile.C_CAV_STAY, AIProfile.C_DOUBLE,
			AIProfile.C_FOCUS, AIProfile.C_GUARD_FREE, AIProfile.C_WAVER_PULL, AIProfile.C_SIEGE, AIProfile.C_ART_PULL]:
		n += sim.stat_aic[side * AIProfile.N_COUNTERS + c]
	return n


## AI battles with a Skilled side: snapshot / restore at several ticks
## runs on exactly.
func _test_skilled_snapshots() -> void:
	for spec in [["battle_2000", [2, 2]], ["siege_city", [2, 1]], ["siege_city", [1, 2]]]:
		var key: String = spec[0]
		var scen: Dictionary = Scenarios.make(key)
		scen["ai_sides"] = [0, 1]
		scen["ai_skill"] = spec[1]
		var a := BattleSim.new()
		a.setup(scen, 31337)
		var bad := 0
		var checks := 0
		for stop in ([600, 1500] if quick else [600, 1500, 2400]):
			while a.tick < stop and a.winner < 0:
				a.step()
			var b := BattleSim.new()
			b.setup(scen, 31337)
			if not b.restore(a.snapshot()) or b.state_hash() != a.state_hash():
				_fail("skilled %s %s: restore at tick %d did not reproduce the hash" % [key, str(spec[1]), stop])
				return
			for t in 200:
				a.step()
				b.step()
				checks += 1
				if a.state_hash() != b.state_hash():
					bad += 1
		var used := _skilled(a, 0) + _skilled(a, 1)
		if bad > 0:
			_fail("skilled %s %s: restored copies diverged (%d of %d ticks)" % [key, str(spec[1]), bad, checks])
		else:
			print("PASS skilled %s %s: snapshot / restore runs on identically (%d ticks checked), Skilled moves %d / %d" % [
				key, str(spec[1]), checks, _skilled(a, 0), _skilled(a, 1)])
		if used == 0:
			_fail("skilled %s %s: no Skilled behaviour was used" % [key, str(spec[1])])


## Two peers (side 0) against a Skilled enemy AI, a third joining
## mid-battle: every frame hash-equal; the enemy used its Skilled moves.
func _test_lockstep_skilled() -> void:
	var scen: Dictionary = Scenarios.make("battle_2000")
	scen["ai_sides"] = [1]
	scen["ai_skill"] = [1, 2]
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var enemy: Array = []
	for u in probe.n_units:
		if probe.u_side[u] == 1:
			enemy.append(u)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var total := 1200 if quick else 3000
	var c: Peer = null
	var c_join := total / 3
	var now := 0
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			_script(p, now, enemy)
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		if now == c_join:
			c = _new_peer(scen, home, 1, "C", [0, 1])
			c.online = true
			c.latency = 2
			if not c.ls.restore(a.ls.snapshot()):
				_fail("skilled lockstep: C could not restore A's snapshot")
				return
			c.hashes[c.ls.frame] = c.ls.state_hash()
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30
	var n_ab := _compare(a, b, 0, "skilled A/B")
	var n_ac := _compare(a, c, c_join, "skilled A/C") if c != null else 0
	var used := _skilled(a.ls.sim, 1)
	if n_ab < total / 2 or n_ac < 100:
		_fail("skilled lockstep: too few frames compared (A/B %d, A/C %d)" % [n_ab, n_ac])
	elif n_ab > 0 and n_ac > 0:
		print("PASS skilled lockstep: %d frames A/B and %d A/C equal against a Skilled enemy (sim tick %d, its Skilled moves %d)" % [
			n_ab, n_ac, a.ls.sim.tick, used])
	if used == 0:
		_fail("skilled lockstep: the Skilled enemy used no Skilled behaviour")


# ------------------------------------------------------------ snapshots ---

func _test_snapshots() -> void:
	var cases := [["skirmish", 400], ["battle_2000", 700], ["test_cav_art", 250], ["test_stone_line", 300],
		["bench_4000", 600], ["bench_4000_hills", 50], ["test_woods", 500], ["siege_city", 900],
		["bench_4000_city", 1200], ["siege_polis", 900], ["siege_castrum", 700], ["siege_oppidum", 600]]
	for c in cases:
		var scen: Dictionary = Scenarios.make(str(c[0]))
		var a := BattleSim.new()
		a.setup(scen, 777)
		var at: int = c[1]
		for t in at:
			a.step()
		# A pending order the restored sim must apply too.
		for u in a.n_units:
			if a.u_side[u] == 0 and a.u_state[u] == BattleSim.U_READY:
				a.queue_order(BattleSim.make_halt_order(a.tick + 2, u))
				break
		var t0 := Time.get_ticks_usec()
		var blob := a.snapshot()
		var ms_snap := (Time.get_ticks_usec() - t0) / 1000.0
		var b := BattleSim.new()
		b.setup(scen, 777)
		t0 = Time.get_ticks_usec()
		var ok := b.restore(blob)
		var ms_rest := (Time.get_ticks_usec() - t0) / 1000.0
		if not ok:
			_fail("%s: restore refused its own snapshot" % c[0])
			continue
		if a.state_hash() != b.state_hash():
			_fail("%s: hash after restore %08x != %08x" % [c[0], b.state_hash(), a.state_hash()])
			continue
		var bad := -1
		var step_us := 0
		var nsteps := 150 if quick else 400
		for t in nsteps:
			a.step()
			var ts := Time.get_ticks_usec()
			b.step()
			step_us += Time.get_ticks_usec() - ts
			if a.state_hash() != b.state_hash():
				bad = a.tick
				break
		if bad >= 0:
			_fail("%s: restored sim diverged at tick %d" % [c[0], bad])
		else:
			print("PASS snapshot %s at tick %d: %d soldiers, %d projectiles, %d bytes (%.1f ms snapshot, %.1f ms restore), identical after; catch-up stepping %.2f ms/tick here" % [
				c[0], at, a.n, a.pr_count, blob.size(), ms_snap, ms_rest, step_us / 1000.0 / nsteps])
		# A snapshot of another battle is refused.
		var other := BattleSim.new()
		other.setup(Scenarios.make("test_pike_front"), 777)
		if other.restore(blob):
			_fail("%s: a snapshot was accepted by a different battle" % c[0])


# ------------------------------------------------------------- lockstep ---

## The relay: stamps sequence numbers, keeps everything, delivers to each
## peer in order after that peer's latency (in steps of the test clock).
class Relay:
	var items: Array = []      # {s, at, kind: "in" | "ev", msg}
	var seq := 0
	var last_n := {}           # player -> last message number passed on
	var last_k := {}           # player -> last mark passed on
	var dropped := {}          # player -> true while their input is refused

	func send(now: int, msg: Dictionary) -> bool:
		var p := int(msg["p"])
		if dropped.get(p, false):
			return false
		seq += 1
		last_n[p] = int(msg["n"])
		last_k[p] = maxi(int(last_k.get(p, -1)), int(msg["k"]))
		var m := msg.duplicate(true)
		m["s"] = seq
		items.append({"s": seq, "at": now, "kind": "in", "msg": m})
		return true

	func drop(now: int, who: int, to: int) -> void:
		dropped[who] = true
		seq += 1
		items.append({"s": seq, "at": now, "kind": "ev", "msg": {"s": seq, "t": "drop", "who": who,
			"after": int(last_k.get(who, -1)), "to": to}})


class Peer:
	var ls
	var me := 0
	var name := ""
	var d := 3
	var sent_k := -1
	var n := 0
	var outbox: Array = []
	var cursor := 0            # next relay item index to deliver
	var latency := 2
	var rng := RandomNumberGenerator.new()
	var hashes := {}           # frame -> hash
	var rejs := {}             # frame -> ls.rejected after it (peers stop at different frames)
	var online := true
	var admitted_at := -1      # frame of our admission seen in the stream

	func issue(o: Dictionary) -> void:
		outbox.append(o)

	## Send what is queued and advance our mark.
	func flush(relay, now: int) -> void:
		if not online:
			return
		var target: int = ls.frame + d
		if admitted_at >= 0:
			target = maxi(target, admitted_at)
		if not ls.is_active(me) and admitted_at < 0:
			outbox.clear()
			return
		var k := maxi(target, sent_k)
		if not outbox.is_empty():
			k = maxi(k, sent_k + 1)
		if k <= sent_k:
			return
		var os: Array = []
		for o in outbox:
			var o2: Dictionary = o.duplicate()
			o2["f"] = k
			os.append(o2)
		outbox.clear()
		n += 1
		sent_k = k
		var msg := {"p": me, "n": n, "k": k, "o": os}
		ls.receive(msg)
		relay.send(now, msg)

	func deliver(relay, now: int) -> void:
		if not online:
			return
		while cursor < relay.items.size():
			var it: Dictionary = relay.items[cursor]
			if int(it["at"]) + latency > now:
				break
			cursor += 1
			_take(it)

	func _take(it: Dictionary) -> void:
		var m: Dictionary = it["msg"]
		if str(it["kind"]) == "in":
			var r: String = ls.receive(m)
			if r == "gap":
				push_error("%s: gap in the stream at s=%d" % [name, int(it["s"])])
			for o in m.get("o", []):
				if int(o.get("type", 0)) == Lockstep.C_ADMIT and int(o.get("who", -1)) == me:
					admitted_at = int(o["f"])
		else:
			ls.receive_event(m)
		ls.saw(int(it["s"]))

	## Up to `budget` frames if the inputs are there.
	func run(budget: int, hash_all: bool) -> int:
		var done := 0
		while done < budget and ls.can_advance():
			ls.advance()
			done += 1
			if hash_all:
				hashes[ls.frame] = ls.state_hash()
				rejs[ls.frame] = ls.rejected
		return done


func _home_split(sim) -> Array:
	# Side 0 units alternate between players 0 and 1; the enemy is AI.
	var home: Array = []
	var k := 0
	for u in sim.n_units:
		if sim.u_side[u] == 0:
			home.append(k % 2)
			k += 1
		else:
			home.append(-1)
	return home


func _new_peer(scen: Dictionary, home: Array, me: int, nm: String, present: Array) -> Peer:
	var p := Peer.new()
	p.ls = Lockstep.new()
	p.ls.setup(scen, 4242, home, present, 0)
	p.me = me
	p.name = nm
	p.rng.seed = 1000 + me * 77
	return p


## Random orders for this peer: mostly for its own units, some for the
## other's (must be refused alike), gifts, votes.
func _script(p: Peer, step: int, enemy: Array) -> void:
	var sim = p.ls.sim
	var r := p.rng.randi() % 100
	if r < 6:
		var u: int = p.rng.randi() % sim.n_units
		if sim.u_side[u] != 0:
			return
		var x: int = sim.u_ax[u] + (p.rng.randi() % 41 - 20) * 1024
		var y: int = sim.u_ay[u] - (p.rng.randi() % 30) * 1024
		# (Every other step an attack-move, ORDER_ADVANCE 2026-11-25: its halts, charges and marches on are sim
		# state, hashed and in the snapshots the rejoins restore.)
		p.issue({"type": BattleSim.ORDER_ADVANCE if step % 2 == 0 else BattleSim.ORDER_MOVE, "unit": u, "x": x, "y": y,
			"facing": 768, "width": 30 * 1024, "run": p.rng.randi() % 2})
	elif r < 9 and not enemy.is_empty():
		var u2: int = p.rng.randi() % sim.n_units
		if sim.u_side[u2] == 0:
			p.issue({"type": BattleSim.ORDER_ATTACK, "unit": u2, "target": enemy[p.rng.randi() % enemy.size()], "run": 1})
	elif r == 10:
		# Gift one of my units to the other player.
		for u in sim.n_units:
			if p.ls.u_cmd[u] == p.me and p.rng.randi() % 3 == 0:
				p.issue({"type": Lockstep.C_GIFT, "unit": u, "to": 1 - p.me})
				break
	elif r == 11 and step % 7 == 0:
		p.issue({"type": Lockstep.C_PAUSE, "want": 1 - p.ls.paused})
	elif r == 12:
		p.issue({"type": Lockstep.C_SPEED, "q": [2, 4, 10, 5][p.rng.randi() % 4]})
	elif r == 13:
		# Answer whatever vote the other has pending (sometimes no).
		if p.ls.vote_pause_by >= 0 and p.ls.vote_pause_by != p.me:
			p.issue({"type": Lockstep.C_ANSWER, "what": 0, "yes": 1 if p.rng.randi() % 4 != 0 else 0})
		if p.ls.vote_speed_by >= 0 and p.ls.vote_speed_by != p.me:
			p.issue({"type": Lockstep.C_ANSWER, "what": 1, "yes": 1})


func _compare(a: Peer, b: Peer, from_frame: int, what: String) -> int:
	var n_cmp := 0
	for f in a.hashes:
		if int(f) < from_frame or not b.hashes.has(f):
			continue
		n_cmp += 1
		if int(a.hashes[f]) != int(b.hashes[f]):
			_fail("%s: %s and %s differ at frame %d (%08x vs %08x)" % [what, a.name, b.name, int(f), int(a.hashes[f]), int(b.hashes[f])])
			return -1
	return n_cmp


func _test_lockstep() -> void:
	var scen: Dictionary = Scenarios.make("battle_2000")
	scen["ai_sides"] = [1]
	# Elephants across peers (docs/DESIGN.md "Camels and elephants"): a unit
	# of side 0 behind its line, starting broken (morale 10 %): it runs amok
	# at once; its commander has its drivers kill it (ORDER_KILL) and A's sim
	# is snapshotted while the drivers are at it.
	var el_u: int = (scen["units"] as Array).size()
	scen["units"].append(Scenarios.unit(0, UT.index_of("elephant"), 12, int(scen["width_m"]) / 2,
		int(scen["height_m"]) - 40, Scenarios.FACE_UP))
	scen["units"][el_u]["morale_pct"] = 10
	# The general across peers (docs/DESIGN.md "The general"): six of side
	# 0's general's riders stand 30 m before side 1's missile screen; they
	# rout or fall early and the loss strikes side 0's army; A's sim is
	# snapshotted just before (while they are taking losses).
	var gen_u: int = (scen["units"] as Array).size()
	scen["units"].append(Scenarios.unit(0, UT.index_of("general"), 6, 280, 225, Scenarios.FACE_UP))
	var gen_snap := -1
	# War dogs across peers (docs/DESIGN.md "War dogs"): side 0's handlers
	# before the line release their pack (a unit the sim keeps with them
	# until then: it comes onto the field on both peers) at the first enemy
	# unit in range; A's sim is snapshotted the tick the pack is out.
	var dog_u: int = (scen["units"] as Array).size()
	scen["units"].append(Scenarios.unit(0, UT.index_of("dog_handlers"), 16, int(scen["width_m"]) / 2, 270,
		Scenarios.FACE_UP))
	var dog_sent := false
	var dog_snap := -1
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var enemy: Array = []
	for u in probe.n_units:
		if probe.u_side[u] == 1:
			enemy.append(u)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var waits := {"A": 0, "B": 0}
	var stats := {"pauses": 0, "speeds": 0, "gifts_ok": 0}
	var total := 900 if quick else 2200
	var now := 0
	var drop_at := total / 2
	var back_at := drop_at + 60
	var withdraw_at := total - 300
	var c: Peer = null
	var c_join := total / 3
	var max_frames := 0
	var kill_sent := false
	var kill_snap := -1
	var amok_seen := false
	while now < total * 3 and max_frames < total:
		now += 1
		for p in peers:
			# Different local timing: each peer runs 0-2 frames per clock step.
			if not p.online:
				continue
			_script(p, now, enemy)
			var psim = p.ls.sim
			if psim.u_amok[el_u] != 0:
				amok_seen = true
			if not kill_sent and p.ls.u_cmd[el_u] == p.me and psim.tick > 30 \
					and BattleSim.kill_refusal(psim, el_u) == "":
				p.issue({"type": BattleSim.ORDER_KILL, "unit": el_u})
				kill_sent = true
			if not dog_sent and p.ls.u_cmd[dog_u] == p.me and psim.tick > 20:
				for t in psim.n_units:
					if BattleSim.release_refusal(psim, dog_u, t) == "":
						p.issue({"type": BattleSim.ORDER_RELEASE, "unit": dog_u, "target": t})
						dog_sent = true
						break
			if p.me == 1 and now == withdraw_at and p.ls.is_active(1):
				p.issue({"type": BattleSim.ORDER_WITHDRAW_ALL, "side": 0})
			p.flush(relay, now)
			p.deliver(relay, now)
			var budget := p.rng.randi() % 3
			var before: int = p.ls.frame
			p.run(budget, true)
			if p.ls.frame == before and budget > 0:
				waits[p.name] = int(waits[p.name]) + 1
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)  # catches up faster
		max_frames = mini(a.ls.frame, b.ls.frame) if b.online else a.ls.frame
		if kill_snap < 0 and a.ls.sim.u_kill[el_u] > 0 and a.ls.sim.u_kill[el_u] < 40:
			# The drivers at work: two copies restored from A's sim run on equal.
			kill_snap = a.ls.sim.tick
			var kb: PackedByteArray = a.ls.sim.snapshot()
			var k1 := BattleSim.new()
			k1.setup(scen, 4242)
			var k2 := BattleSim.new()
			k2.setup(scen, 4242)
			if not k1.restore(kb) or not k2.restore(kb) or k1.state_hash() != a.ls.sim.state_hash():
				_fail("lockstep: restoring A's sim while the drivers kill the elephants changed its hash")
				return
			for t in 200:
				k1.step()
				k2.step()
				if k1.state_hash() != k2.state_hash():
					_fail("lockstep: copies restored mid-kill diverged after %d ticks" % (t + 1))
					return
			if k1.u_state[el_u] != BattleSim.U_DESTROYED:
				_fail("lockstep: the drivers did not kill the elephants (state %d)" % k1.u_state[el_u])
		var pk: int = a.ls.sim.u_pack[dog_u]
		if dog_snap < 0 and pk >= 0 and a.ls.sim.u_state[pk] == BattleSim.U_READY:
			# The pack just out: two copies restored from A's sim run on equal.
			dog_snap = a.ls.sim.tick
			var db: PackedByteArray = a.ls.sim.snapshot()
			var d1 := BattleSim.new()
			d1.setup(scen, 4242)
			var d2 := BattleSim.new()
			d2.setup(scen, 4242)
			if not d1.restore(db) or not d2.restore(db) or d1.state_hash() != a.ls.sim.state_hash():
				_fail("lockstep: restoring A's sim with the pack out changed its hash")
				return
			for t in 300:
				d1.step()
				d2.step()
				if d1.state_hash() != d2.state_hash():
					_fail("lockstep: copies restored with the pack out diverged after %d ticks" % (t + 1))
					return
		if gen_snap < 0 and a.ls.sim.u_cmdgone[gen_u] == 0 and a.ls.sim.u_killed[gen_u] >= 1:
			# The general's riders falling: two copies restored from A's sim run
			# on equal through his rout and the army's loss.
			gen_snap = a.ls.sim.tick
			var gb: PackedByteArray = a.ls.sim.snapshot()
			var g1 := BattleSim.new()
			g1.setup(scen, 4242)
			var g2 := BattleSim.new()
			g2.setup(scen, 4242)
			if not g1.restore(gb) or not g2.restore(gb) or g1.state_hash() != a.ls.sim.state_hash():
				_fail("lockstep: restoring A's sim before the general's fall changed its hash")
				return
			for t in 300:
				g1.step()
				g2.step()
				if g1.state_hash() != g2.state_hash():
					_fail("lockstep: copies restored before the general's fall diverged after %d ticks" % (t + 1))
					return
			if g1.u_cmdgone[gen_u] == 0 or g1.stat_cmd_falls != 1:
				_fail("lockstep: the general did not fall in the restored copies (state %d)" % g1.u_state[gen_u])
		# Third peer (an observer of player 1's seat) joins mid-battle by
		# snapshot + the relay's buffer.
		if now == c_join:
			c = _new_peer(scen, home, 1, "C", [0, 1])
			c.online = true
			c.latency = 2
			var blob: PackedByteArray = a.ls.snapshot()
			if not c.ls.restore(blob):
				_fail("C could not restore A's snapshot")
				return
			if c.ls.state_hash() != a.ls.state_hash():
				_fail("C's hash after restore differs from A's")
			c.hashes[c.ls.frame] = c.ls.state_hash()
			# Replay the relay from the snapshot's last sequence number.
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30  # C never sends (it is not a player)
			print("  C joined at frame %d from a %d-byte snapshot (relay at s=%d, snapshot s=%d)" % [
				c.ls.frame, blob.size(), relay.seq, c.ls.last_s])
		# Disconnect of B: the relay drops it, A takes over.
		if now == drop_at:
			b.online = false
			relay.drop(now, 1, 0)
		if now == back_at:
			# B comes back: snapshot from A, replay, then ready -> A admits.
			var nb := _new_peer(scen, home, 1, "B", [0, 1])
			nb.latency = b.latency
			nb.d = b.d
			if not nb.ls.restore(a.ls.snapshot()):
				_fail("B could not restore after reconnecting")
				return
			nb.cursor = 0
			while nb.cursor < relay.items.size() and int(relay.items[nb.cursor]["s"]) <= nb.ls.last_s:
				nb.cursor += 1
			nb.n = int(relay.last_n.get(1, 0))
			nb.sent_k = int(relay.last_k.get(1, -1))
			nb.hashes = b.hashes
			nb.hashes[nb.ls.frame] = nb.ls.state_hash()
			relay.dropped.erase(1)
			b = nb
			peers[1] = b
			# A admits B (as the host does when B says ready).
			a.issue({"type": Lockstep.C_ADMIT, "who": 1, "keep": 0})
	# Checks.
	var n_ab := _compare(a, b, 0, "A/B")
	var n_ac := _compare(a, c, c_join, "A/C") if c != null else 0
	var mine := 0
	for u in a.ls.u_cmd.size():
		if a.ls.u_cmd[u] == 1:
			mine += 1
	print("PASS lockstep: A at frame %d, B at %d; %d frames compared A/B, %d A/C; waits A %d B %d; sim tick %d; rejected %d, late %d; B commands %d units at the end; paused %d speed %d" % [
		a.ls.frame, b.ls.frame, n_ab, n_ac, waits["A"], waits["B"], a.ls.sim.tick, a.ls.rejected, a.ls.late, mine,
		a.ls.paused, a.ls.speed_q] if n_ab > 0 else "lockstep: nothing compared")
	if n_ab < total / 2:
		_fail("too few frames compared (%d)" % n_ab)
	if c != null and n_ac < 100:
		_fail("too few frames compared for the mid-battle joiner (%d)" % n_ac)
	if a.ls.rejected == 0:
		_fail("no order was refused (orders for the other player's units should be)")
	if not a.ls.is_active(1) or mine == 0:
		_fail("B did not regain command after being admitted again")
	if a.ls.sim.tick < 300:
		_fail("the sim hardly ran (tick %d)" % a.ls.sim.tick)
	if not amok_seen or kill_snap < 0 or a.ls.sim.u_state[el_u] != BattleSim.U_DESTROYED \
			or b.ls.sim.u_state[el_u] != BattleSim.U_DESTROYED:
		_fail("lockstep elephants: amok %s, snapshot mid-kill at tick %d, states %d / %d" % [amok_seen, kill_snap,
			a.ls.sim.u_state[el_u], b.ls.sim.u_state[el_u]])
	else:
		print("PASS lockstep elephants: amok from the start, the Kill order through the lockstep, snapshot mid-kill at tick %d ran on equal, dead on both peers" % kill_snap)
	if gen_snap < 0 or a.ls.sim.u_cmdgone[gen_u] == 0 or b.ls.sim.u_cmdgone[gen_u] == 0:
		_fail("lockstep general: snapshot at tick %d, fallen on A %d, on B %d" % [gen_snap, a.ls.sim.u_cmdgone[gen_u],
			b.ls.sim.u_cmdgone[gen_u]])
	else:
		print("PASS lockstep general: his riders fell under the enemy screen (state %d), the army's loss on both peers; snapshot before the fall at tick %d ran on equal through it" % [
			a.ls.sim.u_state[gen_u], gen_snap])
	var pa: int = a.ls.sim.u_pack[dog_u]
	var pb: int = b.ls.sim.u_pack[dog_u]
	if dog_snap < 0 or pa < 0 or pa != pb or a.ls.sim.stat_released < 1 or b.ls.sim.stat_released < 1 \
			or a.ls.u_cmd[pa] != a.ls.u_cmd[dog_u]:
		_fail("lockstep dogs: snapshot at tick %d, pack %d / %d, released %d / %d" % [dog_snap, pa, pb,
			a.ls.sim.stat_released, b.ls.sim.stat_released])
	else:
		print("PASS lockstep dogs: the pack (unit %d, commanded with its handlers) released through the lockstep on both peers (%d / %d releases, %d absorbs; kills %d / %d), snapshot with the pack out at tick %d ran on equal" % [
			pa, a.ls.sim.stat_released, b.ls.sim.stat_released, a.ls.sim.stat_absorbed, a.ls.sim.u_kills[pa],
			b.ls.sim.u_kills[pb], dog_snap])
	stats["pauses"] = 0
	# Deterministic unit-level checks of the control inputs.
	_check_controls(scen, home)
	_check_speed_vote(scen, home)
	_check_guest(scen, home)


## Small direct checks of the vote, gift, drop and admit rules.
func _check_controls(scen: Dictionary, home: Array) -> void:
	var ls := Lockstep.new()
	ls.setup(scen, 9, home, [0, 1], 0)
	var cnt := {0: 0, 1: 0}
	var send := func(p: int, k: int, os: Array) -> void:
		cnt[p] = int(cnt[p]) + 1
		for o in os:
			o["f"] = k
		ls.receive({"p": p, "n": cnt[p], "k": k, "o": os})
	# Frame 0: player 0 asks for pause; not yet paused.
	send.call(0, 0, [{"type": Lockstep.C_PAUSE, "want": 1}])
	send.call(1, 0, [])
	ls.advance()
	if ls.paused != 0 or ls.vote_pause_by != 0:
		_fail("a pause request applied without the other's agreement")
	# Frame 1: player 1 taps pause too: accepted.
	send.call(1, 1, [{"type": Lockstep.C_PAUSE, "want": 1}])
	send.call(0, 1, [])
	var t0: int = ls.sim.tick
	ls.advance()
	if ls.paused != 1 or ls.vote_pause_by != -1:
		_fail("pause not applied after both asked")
	if ls.can_advance():
		ls.advance()
	# Speed request refused.
	send.call(0, 3, [{"type": Lockstep.C_SPEED, "q": 8}])
	send.call(1, 3, [])
	while ls.frame <= 3:
		ls.advance()
	send.call(1, 4, [{"type": Lockstep.C_ANSWER, "what": 1, "yes": 0}])
	send.call(0, 4, [])
	ls.advance()
	if ls.speed_q != 4 or ls.vote_speed_by != -1:
		_fail("a refused speed request was applied or stayed pending")
	if ls.sim.tick != t0:
		_fail("the sim stepped while paused (tick %d, paused at %d)" % [ls.sim.tick, t0])
	# Gift: player 1 gifts unit u (theirs) to 0; player 0 then orders it,
	# player 1's order for it is refused.
	var u := -1
	for i in ls.u_cmd.size():
		if ls.u_cmd[i] == 1:
			u = i
			break
	send.call(1, 5, [{"type": Lockstep.C_GIFT, "unit": u, "to": 0}])
	send.call(0, 5, [{"type": Lockstep.C_GIFT, "unit": u, "to": 1}])  # not theirs yet: refused
	ls.advance()
	if ls.u_cmd[u] != 0:
		_fail("gift not applied (cmd %d)" % ls.u_cmd[u])
	var rej: int = ls.rejected
	send.call(1, 6, [{"type": BattleSim.ORDER_HALT, "unit": u}])
	send.call(0, 6, [{"type": BattleSim.ORDER_HALT, "unit": u}])
	ls.advance()
	if ls.rejected != rej + 1:
		_fail("an order for a gifted-away unit was not refused")
	# Gift back.
	send.call(0, 7, [{"type": Lockstep.C_GIFT, "unit": u, "to": 1}])
	send.call(1, 7, [])
	ls.advance()
	if ls.u_cmd[u] != 1:
		_fail("gift back not applied")
	# Drop player 1 after frame 8: player 0 takes over; pauses then apply
	# immediately (one player left).
	send.call(1, 8, [])
	send.call(0, 8, [])
	ls.receive_event({"s": 1, "t": "drop", "who": 1, "after": 8, "to": 0})
	ls.advance()
	send.call(0, 12, [{"type": Lockstep.C_PAUSE, "want": 0}])
	while ls.frame <= 12 and ls.can_advance():
		ls.advance()
	var held := 0
	for i in ls.u_cmd.size():
		if ls.u_away[i] == 1:
			held += 1
			if ls.u_cmd[i] != 0:
				_fail("a dropped player's unit did not go to the remaining player")
	if ls.is_active(1) or held == 0:
		_fail("drop not applied")
	if ls.paused != 0:
		_fail("with one player left a resume did not apply at once")
	# Admit player 1 again: units come back.
	send.call(0, 14, [{"type": Lockstep.C_ADMIT, "who": 1, "keep": 0}])
	while ls.frame <= 14 and ls.can_advance():
		ls.advance()
	if not ls.is_active(1):
		_fail("admit did not apply")
	for i in ls.u_cmd.size():
		if ls.u_home[i] == 1 and ls.u_cmd[i] != 1 and i != u:
			_fail("unit %d not returned to player 1 on admission" % i)
			break
	if ls.can_advance():
		_fail("after admission the sim did not wait for the admitted player's input")
	# Snapshot round trip of the lockstep layer.
	var blob: PackedByteArray = ls.snapshot()
	var ls2 := Lockstep.new()
	ls2.setup(scen, 9, home, [0, 1], 0)
	if not ls2.restore(blob) or ls2.state_hash() != ls.state_hash():
		_fail("lockstep snapshot round trip changed the hash")
	else:
		print("PASS controls: votes, refusal, gift and gift back, order refusal, drop + takeover, admit + return, snapshot round trip")


## The speed slider's votes: any quarter step 1..16. A proposes 2.5x (q 10,
## not one of the old 0.5 / 1 / 2 / 4x steps), B accepts; both peers apply
## it at the same frame with equal hashes. Out-of-range q is refused.
func _check_speed_vote(scen: Dictionary, home: Array) -> void:
	var peers: Array = []
	for me in [0, 1]:
		var l := Lockstep.new()
		l.setup(scen, 9, home, [0, 1], me)
		peers.append(l)
	var cnt := {0: 0, 1: 0}
	var send := func(p: int, k: int, os: Array) -> void:
		cnt[p] = int(cnt[p]) + 1
		for o in os:
			o["f"] = k
		for l in peers:
			l.receive({"p": p, "n": cnt[p], "k": k, "o": os.duplicate(true)})
	var step := func() -> void:
		for l in peers:
			l.advance()
	var a: Lockstep = peers[0]
	var b: Lockstep = peers[1]
	var rej0: int = a.rejected
	send.call(0, 0, [{"type": Lockstep.C_SPEED, "q": 0}, {"type": Lockstep.C_SPEED, "q": 17}])
	send.call(1, 0, [])
	step.call()
	if a.speed_q != 4 or a.vote_speed_by != -1 or a.rejected != rej0 + 2:
		_fail("an out-of-range speed q was taken")
	send.call(0, 1, [{"type": Lockstep.C_SPEED, "q": 10}])
	send.call(1, 1, [])
	step.call()
	if a.speed_q != 4 or a.vote_speed_by != 0 or a.vote_speed_q != 10 or b.vote_speed_q != 10:
		_fail("A's 2.5x proposal not pending on both (by %d q %d)" % [a.vote_speed_by, a.vote_speed_q])
	send.call(1, 2, [{"type": Lockstep.C_ANSWER, "what": 1, "yes": 1}])
	send.call(0, 2, [])
	step.call()
	if a.speed_q != 10 or b.speed_q != 10 or a.vote_speed_by != -1:
		_fail("B's accept did not apply 2.5x (A q %d, B q %d)" % [a.speed_q, b.speed_q])
	var t0: int = a.sim.tick
	for k in range(3, 23):
		send.call(0, k, [])
		send.call(1, k, [])
		step.call()
		if a.state_hash() != b.state_hash():
			_fail("speed vote: peers diverged at frame %d" % k)
			return
	# 20 frames at 2.5 ticks per frame: 50 ticks.
	if a.sim.tick - t0 != 50:
		_fail("2.5x did not step 2.5 ticks a frame (%d ticks in 20 frames)" % (a.sim.tick - t0))
	print("PASS speed vote: A proposes 2.5x (q 10), B accepts, both apply it at one frame, hashes equal over 20 frames, q 0 / 17 refused")


## A guest (a campaign ally whose army is not in the battle): admitted
## mid-battle, given a unit by the owner, commands it; the owner's order for
## it is refused; nobody else can be given units.
func _check_guest(scen: Dictionary, home: Array) -> void:
	var h0: Array = []
	for x in home:
		h0.append(0 if int(x) >= 0 else int(x))
	var ls := Lockstep.new()
	ls.setup(scen, 9, h0, [0], 0, [3])
	var cnt := {0: 0, 3: 0}
	var send := func(p: int, k: int, os: Array) -> void:
		cnt[p] = int(cnt[p]) + 1
		for o in os:
			o["f"] = k
		ls.receive({"p": p, "n": cnt[p], "k": k, "o": os})
	if ls.is_active(3) or not Array(ls.players).has(3) or ls.side_of(3) != ls.side_of(0) or ls.side_of(5) != -1:
		_fail("guest setup: players %s, active %s, sides %d / %d / %d" % [ls.players, ls.active, ls.side_of(3), ls.side_of(0), ls.side_of(5)])
	var u := -1
	for i in ls.u_cmd.size():
		if ls.u_cmd[i] == 0:
			u = i
			break
	# Not taking part yet: a gift to the guest is refused.
	send.call(0, 0, [{"type": Lockstep.C_GIFT, "unit": u, "to": 3}])
	ls.advance()
	if ls.u_cmd[u] != 0:
		_fail("a gift to a guest not taking part was applied")
	# Admitted at frame 1, then given the unit at frame 2.
	send.call(0, 1, [{"type": Lockstep.C_ADMIT, "who": 3, "keep": 0}])
	ls.advance()
	if not ls.is_active(3):
		_fail("guest not admitted")
	send.call(0, 2, [{"type": Lockstep.C_GIFT, "unit": u, "to": 3}, {"type": Lockstep.C_GIFT, "unit": u + 1, "to": 5}])
	send.call(3, 2, [])
	ls.advance()
	if ls.u_cmd[u] != 3 or ls.u_cmd[u + 1] != 0:
		_fail("gift to the guest: cmd %d (want 3), to an outsider: %d (want 0)" % [ls.u_cmd[u], ls.u_cmd[u + 1]])
	var rej: int = ls.rejected
	send.call(0, 3, [{"type": BattleSim.ORDER_HALT, "unit": u}])
	send.call(3, 3, [{"type": BattleSim.ORDER_HALT, "unit": u}])
	ls.advance()
	if ls.rejected != rej + 1:
		_fail("orders for the guest's unit: %d refused (want 1: the owner's)" % (ls.rejected - rej))
	var ls2 := Lockstep.new()
	ls2.setup(scen, 9, h0, [0], 0, [3])
	if not ls2.restore(ls.snapshot()) or ls2.state_hash() != ls.state_hash():
		_fail("guest: lockstep snapshot round trip changed the hash")
	else:
		print("PASS guest: admitted mid-battle, given a unit, commands it (the owner's order refused), outsiders get nothing, snapshot round trip")


## Three peers: A (player 0) and B (player 1) on side 0, C (player 2) on
## side 1, player 3 of side 0 absent (held by A). See 13 in the header.
func _test_three_peers() -> void:
	var scen: Dictionary = Scenarios.make("battle_2000")
	scen["ai_sides"] = []
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home: Array = []
	var k := 0
	for u in probe.n_units:
		if probe.u_side[u] == 0:
			home.append([0, 1, 3][k % 3])
			k += 1
		else:
			home.append(2)
	var relay := Relay.new()
	var names := ["A", "B", "C"]
	var peers: Array[Peer] = []
	for me in 3:
		var p := Peer.new()
		p.ls = Lockstep.new()
		p.ls.setup(scen, 4242, home, [0, 1, 2], 0)
		p.me = me
		p.name = names[me]
		p.rng.seed = 7000 + me * 31
		p.latency = [1, 3, 2][me]
		p.d = [3, 4, 3][me]
		peers.append(p)
	var a: Peer = peers[0]
	var b: Peer = peers[1]
	var c: Peer = peers[2]
	# Setup: sides, the keeper, nobody's side the AI's.
	var held := 0
	for u in a.ls.u_cmd.size():
		if a.ls.u_home[u] == 3:
			held += 1
			if a.ls.u_cmd[u] != 0 or a.ls.u_away[u] != 3:
				_fail("three peers: player 3's unit %d not held by the keeper (cmd %d away %d)" % [u, a.ls.u_cmd[u], a.ls.u_away[u]])
				return
	if a.ls.side_of(0) != 0 or a.ls.side_of(1) != 0 or a.ls.side_of(2) != 1 or a.ls.side_of(3) != 0 \
			or a.ls.sim.ai_sides[0] != 0 or a.ls.sim.ai_sides[1] != 0 or held == 0 or a.ls.is_active(3):
		_fail("three peers: setup sides %d %d %d %d, ai %s, held %d" % [a.ls.side_of(0), a.ls.side_of(1), a.ls.side_of(2),
			a.ls.side_of(3), a.ls.sim.ai_sides, held])
		return
	var total := 1200
	var now := 0
	var gift_u := -1
	var gift_sent := false
	var bad_gift_sent := false
	var votes := {"asked": -1, "declined": false, "open_after_no": false, "accepted": false, "paused_at": [-1, -1, -1],
		"resume_asked": -1, "resumed_at": [-1, -1, -1]}
	var obs: Peer = null
	var obs_from := -1
	var wrong_cmd := 0
	while now < total * 4 and (a.ls.frame < total or b.ls.frame < total or c.ls.frame < total):
		now += 1
		for p in peers:
			var ls = p.ls
			var sim = ls.sim
			# Orders: mostly for this player's units, now and then for a unit
			# commanded by someone else (refused alike everywhere).
			if p.rng.randi() % 100 < 8:
				var u: int = p.rng.randi() % sim.n_units
				if sim.u_state[u] == BattleSim.U_READY:
					var tgt := -1
					for t in sim.n_units:
						if sim.u_side[t] != sim.u_side[u] and sim.u_state[t] == BattleSim.U_READY:
							tgt = t
							if p.rng.randi() % 3 == 0:
								break
					if ls.u_cmd[u] != p.me:
						wrong_cmd += 1
					if tgt >= 0:
						p.issue({"type": BattleSim.ORDER_ATTACK, "unit": u, "target": tgt, "run": p.rng.randi() % 2})
			# A gives B one of its own units at frame 200, and tries one to the
			# enemy (refused).
			if p == a and ls.frame >= 200 and not gift_sent:
				for u in ls.u_cmd.size():
					if ls.u_cmd[u] == 0 and ls.u_home[u] == 0 and sim.u_state[u] == BattleSim.U_READY:
						gift_u = u
						break
				p.issue({"type": Lockstep.C_GIFT, "unit": gift_u, "to": 1})
				gift_sent = true
			if p == a and gift_sent and not bad_gift_sent and ls.u_cmd[gift_u] == 1:
				for u in ls.u_cmd.size():
					if ls.u_cmd[u] == 0 and u != gift_u:
						p.issue({"type": Lockstep.C_GIFT, "unit": u, "to": 2})
						break
				bad_gift_sent = true
			# The pause vote: A asks at 400; C declines; B accepts once C's no
			# is in (so the decline must have left it open).
			if p == a and ls.frame >= 400 and int(votes["asked"]) < 0:
				votes["asked"] = ls.frame
				p.issue({"type": Lockstep.C_PAUSE, "want": 1})
			if p == c and ls.vote_pause_by == 0 and ls.vote_pause_want == 1 and not votes["declined"]:
				votes["declined"] = true
				p.issue({"type": Lockstep.C_ANSWER, "what": 0, "yes": 0})
			if p == b and ls.vote_pause_by == 0 and ls.vote_pause_want == 1 and ls.vote_of(0, 2) == -1 and not votes["accepted"]:
				votes["open_after_no"] = true
				votes["accepted"] = true
				p.issue({"type": Lockstep.C_ANSWER, "what": 0, "yes": 1})
			if p == a and int(votes["paused_at"][0]) >= 0 and ls.frame >= int(votes["paused_at"][0]) + 30 \
					and int(votes["resume_asked"]) < 0:
				votes["resume_asked"] = ls.frame
				p.issue({"type": Lockstep.C_PAUSE, "want": 0})
			if p == b and ls.vote_pause_by == 0 and ls.vote_pause_want == 0 and ls.vote_of(0, 1) == 0:
				p.issue({"type": Lockstep.C_ANSWER, "what": 0, "yes": 1})
			p.flush(relay, now)
			p.deliver(relay, now)
			# Frame by frame, noting the frame that applied the pause and the
			# resume (the frame number before the advance).
			for i in p.rng.randi() % 3:
				var fr: int = ls.frame
				if p.run(1, true) == 0:
					break
				if ls.paused == 1 and int(votes["paused_at"][p.me]) < 0:
					votes["paused_at"][p.me] = fr
				if int(votes["paused_at"][p.me]) >= 0 and ls.paused == 0 and int(votes["resumed_at"][p.me]) < 0:
					votes["resumed_at"][p.me] = fr
		# An observer restored from B's snapshot at frame ~600 (mid-battle,
		# after the gift and the vote) follows the stream.
		if obs == null and b.ls.frame >= 600:
			obs = Peer.new()
			obs.ls = Lockstep.new()
			obs.ls.setup(scen, 4242, home, [], -1)
			obs.me = 9
			obs.name = "D"
			obs.latency = 2
			if not obs.ls.restore(b.ls.snapshot()) or obs.ls.state_hash() != b.ls.state_hash():
				_fail("three peers: the observer could not restore B's snapshot")
				return
			obs_from = obs.ls.frame
			obs.hashes[obs.ls.frame] = obs.ls.state_hash()
			while obs.cursor < relay.items.size() and int(relay.items[obs.cursor]["s"]) <= obs.ls.last_s:
				obs.cursor += 1
			obs.sent_k = 1 << 30
		if obs != null:
			obs.deliver(relay, now)
			obs.run(4, true)
	var n_ab := _compare(a, b, 0, "three A/B")
	var n_ac := _compare(a, c, 0, "three A/C")
	var n_ad := _compare(a, obs, obs_from, "three A/observer") if obs != null else 0
	if n_ab < 0 or n_ac < 0 or n_ad < 0:
		return
	if n_ab < total or n_ac < total:
		_fail("three peers: too few frames compared (A/B %d, A/C %d)" % [n_ab, n_ac])
	if n_ad < 300:
		_fail("three peers: too few frames compared for the observer (%d)" % n_ad)
	if gift_u < 0 or a.ls.u_cmd[gift_u] != 1 or b.ls.u_cmd[gift_u] != 1 or c.ls.u_cmd[gift_u] != 1:
		_fail("three peers: the gift A -> B did not apply on all (unit %d)" % gift_u)
	# Command table at the end: own units with their players, the absent
	# player's with the keeper, the gift with B, nothing with the enemy.
	for u in a.ls.u_cmd.size():
		var h: int = a.ls.u_home[u]
		var want := h
		if h == 3:
			want = 0
		if u == gift_u:
			want = 1
		if h >= 0 and a.ls.u_cmd[u] != want:
			_fail("three peers: unit %d (home %d) commanded by %d, want %d" % [u, h, a.ls.u_cmd[u], want])
			break
	# (Refusals compared at the last frame all three applied: the peers stop
	# a frame or two apart, and an order refused in the last of them counted
	# on some only; fight jitter pass, 2026-10-16, when the trajectory put
	# one there.)
	var fr_end := mini(a.ls.frame, mini(b.ls.frame, c.ls.frame))
	var ra0: int = a.rejs.get(fr_end, a.ls.rejected)
	var rb0: int = b.rejs.get(fr_end, b.ls.rejected)
	var rc0: int = c.rejs.get(fr_end, c.ls.rejected)
	if wrong_cmd == 0 or ra0 == 0 or ra0 != rb0 or ra0 != rc0:
		_fail("three peers: orders for others' units %d, refused A %d B %d C %d by frame %d (must be > 0 and equal)" % [wrong_cmd,
			ra0, rb0, rc0, fr_end])
	var pa: Array = votes["paused_at"]
	var ra: Array = votes["resumed_at"]
	if not votes["open_after_no"] or int(pa[0]) < 0 or pa[0] != pa[1] or pa[0] != pa[2] or int(ra[0]) <= int(pa[0]) \
			or ra[0] != ra[1] or ra[0] != ra[2]:
		_fail("three peers: pause vote (open after C's no %s) paused at %s, resumed at %s" % [votes["open_after_no"], pa, ra])
	if a.ls.sim.tick < 600:
		_fail("three peers: the sim hardly ran (tick %d)" % a.ls.sim.tick)
	print("PASS three peers: %d frames equal A/B, %d A/C, %d with the observer (from frame %d); %d units held for the absent player by the keeper; gift of unit %d A -> B, one to the enemy refused; %d orders for others' units, %d refused on each; pause carried 2-1 at frame %d (asked %d), resumed 2-0 of 3 at %d; sim tick %d" % [
		n_ab, n_ac, n_ad, obs_from, held, gift_u, wrong_cmd, a.ls.rejected, int(pa[0]), int(votes["asked"]), int(ra[0]), a.ls.sim.tick])
	_check_votes_n(scen, home)


## Majority votes with three and four players, by direct inputs: 1-1 of 3
## stays open, 2-1 carries; a tie of 4 (2-2) keeps the state; a speed vote
## carried by asking for the same speed.
func _check_votes_n(scen: Dictionary, home: Array) -> void:
	var h4: Array = home.duplicate()
	var ls := Lockstep.new()
	ls.setup(scen, 9, h4, [0, 1, 2, 3], 0)
	var cnt := {0: 0, 1: 0, 2: 0, 3: 0}
	var send := func(p: int, kk: int, os: Array) -> void:
		cnt[p] = int(cnt[p]) + 1
		for o in os:
			o["f"] = kk
		ls.receive({"p": p, "n": cnt[p], "k": kk, "o": os})
	var frame := func(ins: Dictionary) -> void:
		var f: int = ls.frame
		for p in [0, 1, 2, 3]:
			send.call(p, f, ins.get(p, []))
		ls.advance()
	# Four players: A asks, B yes (2 of 4: not a majority), C no, D no: a tie.
	frame.call({0: [{"type": Lockstep.C_PAUSE, "want": 1}]})
	frame.call({1: [{"type": Lockstep.C_ANSWER, "what": 0, "yes": 1}]})
	var open2 := ls.vote_pause_by == 0 and ls.paused == 0
	frame.call({2: [{"type": Lockstep.C_ANSWER, "what": 0, "yes": 0}]})
	var open3 := ls.vote_pause_by == 0
	frame.call({3: [{"type": Lockstep.C_ANSWER, "what": 0, "yes": 0}]})
	if not open2 or not open3 or ls.paused != 0 or ls.vote_pause_by != -1:
		_fail("votes of 4: 2 yes open %s, then 1 no open %s, the 2-2 tie: paused %d pending %d" % [open2, open3, ls.paused, ls.vote_pause_by])
	# Speed: C proposes 2x, A and D ask for 2x too: 3 of 4.
	frame.call({2: [{"type": Lockstep.C_SPEED, "q": 8}]})
	frame.call({0: [{"type": Lockstep.C_SPEED, "q": 8}]})
	var open_s := ls.vote_speed_by == 2 and ls.speed_q == 4
	frame.call({3: [{"type": Lockstep.C_SPEED, "q": 8}]})
	if not open_s or ls.speed_q != 8 or ls.vote_speed_by != -1:
		_fail("votes of 4: speed 2 of 4 open %s, 3 of 4: speed %d pending %d" % [open_s, ls.speed_q, ls.vote_speed_by])
	# Player 3 drops: three left; A asks, B yes: carried 2 of 3.
	ls.receive_event({"s": 1, "t": "drop", "who": 3, "after": ls.frame - 1, "to": 0})
	var f0: int = ls.frame
	send.call(0, f0, [{"type": Lockstep.C_PAUSE, "want": 1}])
	send.call(1, f0, [{"type": Lockstep.C_ANSWER, "what": 0, "yes": 1}])
	send.call(2, f0, [])
	ls.advance()
	# (Inputs before the relay's drop event in the frame: 2 of 4 leaves it
	# open; the drop makes it 2 of 3, carried.)
	if ls.paused != 1:
		_fail("votes of 3 after a drop: A asks, B accepts, D dropped in the same frame: paused %d pending %d" % [ls.paused, ls.vote_pause_by])
	var ls2 := Lockstep.new()
	ls2.setup(scen, 9, h4, [0, 1, 2, 3], 0)
	if not ls2.restore(ls.snapshot()) or ls2.state_hash() != ls.state_hash():
		_fail("votes: snapshot round trip changed the hash")
	else:
		print("PASS majority votes: 4 players 2-2 keeps the state, 3 of 4 carries a speed, 2 of 3 after a drop, snapshot round trip")


## One player alone through Lockstep (delay 0) = the plain sim with the
## same orders applied on the same ticks.
func _test_solo_equivalence() -> void:
	var scen: Dictionary = Scenarios.make("skirmish")
	scen["ai_sides"] = [1]
	var plain := BattleSim.new()
	plain.setup(scen, 31)
	var home: Array = []
	for u in plain.n_units:
		home.append(0 if plain.u_side[u] == 0 else -1)
	var ls := Lockstep.new()
	ls.setup(scen, 31, home, [0], 0)
	var n := 0
	var bad := -1
	for t in 800:
		var os: Array = []
		if t % 97 == 5:
			for u in plain.n_units:
				if plain.u_side[u] == 0:
					var o := BattleSim.make_move_order(plain.tick, u, plain.u_ax[u], plain.u_ay[u] - 20 * 1024, 768, 25 * 1024, 1)
					o["player"] = 0
					o["seq"] = (n + 1) * 64 + os.size()
					plain.queue_order(o)
					var lo := o.duplicate()
					lo.erase("tick")
					lo.erase("player")
					lo.erase("seq")
					lo["f"] = ls.frame
					os.append(lo)
		n += 1
		ls.receive({"p": 0, "n": n, "k": ls.frame, "o": os})
		ls.advance()
		plain.step()
		if ls.sim.state_hash() != plain.state_hash():
			bad = t
			break
	if bad >= 0:
		_fail("solo through lockstep differs from the plain sim at tick %d" % bad)
	else:
		print("PASS solo through lockstep equals the plain sim (800 ticks)")



# ---------------------------------------------------------- settlements ---

## Two peers on a walled town: attacking it (def_side 1; random orders plus
## orders at the gates for their batteries and foot), or defending it
## (def_side 0; random orders plus opening and closing gates; the AI
## attacks). Every frame's lockstep hash must agree.
func _test_lockstep_city(def_side: int, polis := false) -> void:
	var scen: Dictionary = Scenarios.siege_test(202, 1, 1, 2, 1, def_side)
	if polis:
		# A coastal polis on a hill with its acropolis: the gate orders
		# include the citadel's; defending players send wall units down
		# the stairs and back up onto other stretches.
		scen = Scenarios.siege_test(606, 2, 2, 2, 4, def_side, -1, 1, 1)
	scen["ai_sides"] = [1]
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var enemy: Array = []
	for u in probe.n_units:
		if probe.u_side[u] == 1:
			enemy.append(u)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var total := 400 if quick else 1200
	var now := 0
	var gate_orders := 0
	var wall_orders := 0
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			_script(p, now, enemy)
			var sim = p.ls.sim
			if def_side == 0 and polis and now % 53 == p.me * 17 and sim.ws_x0.size() > 1:
				# A wall unit down to the agora, or a unit on the ground up
				# onto a stretch of wall.
				for u in sim.n_units:
					if p.ls.u_cmd[u] != p.me or sim.u_state[u] != BattleSim.U_READY or sim.u_stair[u] != 0:
						continue
					if sim.u_wall[u] > 0:
						p.issue({"type": BattleSim.ORDER_MOVE, "unit": u, "x": sim.agora[0], "y": sim.agora[1],
							"facing": 256, "width": 12 * 1024, "run": 1})
					elif UT.cls(sim.u_type[u]) == UT.CLS_MISSILE:
						var sg: int = (now / 53) % sim.ws_x0.size()
						p.issue({"type": BattleSim.ORDER_MOVE, "unit": u, "x": (sim.ws_x0[sg] + sim.ws_x1[sg]) / 2,
							"y": (sim.ws_y0[sg] + sim.ws_y1[sg]) / 2, "facing": 256, "width": 12 * 1024, "run": 0})
					else:
						continue
					wall_orders += 1
					break
			if now % 37 == p.me * 11 and sim.n_gates > 0:
				# Orders at the gates by one of this player's units.
				for u in sim.n_units:
					if p.ls.u_cmd[u] != p.me or sim.u_state[u] != BattleSim.U_READY:
						continue
					var g: int = (now / 37) % sim.n_gates
					if def_side == 0:
						p.issue({"type": BattleSim.ORDER_GATE, "unit": u, "gate": g, "on": (now / 74) % 2})
					else:
						p.issue({"type": BattleSim.ORDER_ATTACK, "unit": u, "target": -1, "gate": g, "run": 1})
					gate_orders += 1
					break
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
	var n_ab := _compare(a, b, 0, "city A/B")
	var sim_a = a.ls.sim
	var gs := []
	for g in sim_a.n_gates:
		gs.append(sim_a.g_state[g])
	if n_ab < total / 2:
		_fail("city (defenders on side %d): too few frames compared (%d)" % [def_side, n_ab])
	else:
		print("PASS lockstep on a %s, players %s: %d frames equal A/B; %d gate orders, %d wall orders; gates %s; paths %d, gate opened %d / closed %d / broken %d, stairs down %d / up %d; sim tick %d" % [
			"coastal polis" if polis else "walled town", "attacking" if def_side == 1 else "defending", n_ab,
			gate_orders, wall_orders, str(gs), sim_a.stat_paths, sim_a.stat_gate_open, sim_a.stat_gate_close,
			sim_a.stat_gate_broken, sim_a.stat_stair_down, sim_a.stat_stair_up, sim_a.tick])
		# The quick run is too short for a climb (the march to a stair's foot
		# takes longer): it checks the way down only.
		if polis and def_side == 0 and (sim_a.stat_stair_down == 0 or (sim_a.stat_stair_up == 0 and not quick)):
			_fail("coastal polis (defending): no wall unit went down%s a stair" % ("" if quick else " and up"))


# ------------------------------------------------------ siege equipment ---

## The equal-force walls-3 siege with ladders, a ram and the city's tower
## engines (and a 20 minute time limit), both sides AI: snapshot / restore
## mid-carry (a unit carrying a piece of siege equipment), mid-climb (a unit
## on its ladders with men up and men below) and every 1500 ticks; later
## runs on exactly.
func _test_siege_snapshots() -> void:
	var scen := Scenarios.fair_siege(741, 3, 4, {"ladders": 3, "ram": 1})
	scen["time_limit"] = 1200
	var a := BattleSim.new()
	a.setup(scen, 31337)
	var stops: Array = []
	var climbing := false
	var carrying := false
	while a.tick < 9000 and a.winner < 0 and stops.size() < (3 if quick else 8):
		a.step()
		var mid := -1
		var car := -1
		for u in a.n_units:
			if a.u_carry[u] >= 0 and a.u_state[u] == BattleSim.U_READY:
				car = u
			if a.u_stair[u] == BattleSim.ST_LADDER:
				var up := 0
				var base: int = a.u_slot_base[u]
				for k in a.u_alive[u]:
					var i: int = a.slot_soldier[base + k]
					if a._on_walk(a.pos_x[i], a.pos_y[i]):
						up += 1
				if up > 0 and up < a.u_alive[u]:
					mid = u
		var take := (mid >= 0 and not climbing) or (car >= 0 and not carrying and a.tick > 300) or (a.tick % 1500 == 0)
		if take:
			climbing = climbing or mid >= 0
			carrying = carrying or (car >= 0 and a.tick > 300)
			stops.append(a.tick)
			var b := BattleSim.new()
			b.setup(scen, 31337)
			if not b.restore(a.snapshot()) or b.state_hash() != a.state_hash():
				_fail("siege: restore at tick %d did not reproduce the hash" % a.tick)
				return
			for t in 200:
				a.step()
				b.step()
				if a.state_hash() != b.state_hash():
					_fail("siege: the restored copy diverged %d ticks after tick %d" % [t + 1, stops[-1]])
					return
	if not carrying:
		_fail("siege: no snapshot was taken mid-carry (%s) or mid-climb (%s)" % [str(carrying), str(climbing)])
		return
	print("PASS siege snapshots: walls 3 with ladders, a ram and tower engines; restored at ticks %s (mid-carry, mid-climb %s) and ran on identically; picked up %d, planted %d, men up ladders %d, ram blows %d, tower hits %d" % [
		str(stops), str(climbing), a.stat_pickups, a.stat_planted, a.stat_ladder_up, a.stat_ram_blows, a.stat_tower_hits])


## Two peers attacking the walls-3 city with siege equipment (the
## defenders AI, with the city's tower engines; a 20 minute time limit):
## A's first infantry picks up a ladder set and puts it down again; B's
## second infantry picks that set up and plants it on the stretch nearest
## (climbing it); B's first foot carries the ram to the main gate; A's
## second infantry pushes the siege tower to the stretch nearest it, plants
## it and crosses (snapshots of A's sim while it pushes and once it is
## planted: two restored copies run on equal). A third peer joins by
## snapshot while B carries the ladders A dropped. Every frame's lockstep
## hash must agree.
func _test_lockstep_siege_deploy() -> void:
	# (Part of the siege case: siege equipment taken up in the deployment.)
	var scen := Scenarios.fair_siege(741, 2, 4, {"ladders": 2, "ram": 1, "mantlets": 2})
	scen["ai_sides"] = [1]
	scen["deploy_time"] = 40
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var lad := -1
	var mq := -1
	for q in probe.n_eq:
		if probe.q_side[q] != 0 or probe.q_state[q] != BattleSim.Q_GROUND:
			continue
		if lad < 0 and probe.q_kind[q] == BattleSim.EQ_LADDERS:
			lad = q
		if mq < 0 and probe.q_kind[q] == BattleSim.EQ_MANTLET:
			mq = q
	var ua := -1  # A's first infantry: the ladders
	var ub := -1  # B's first missile foot: a mantlet
	for u in probe.n_units:
		if ua < 0 and int(home[u]) == 0 and probe.u_cls[u] == UT.CLS_INF and UT.stat(probe.u_type[u], "wagon") < 0:
			ua = u
		if ub < 0 and int(home[u]) == 1 and probe.u_cls[u] == UT.CLS_MISSILE:
			ub = u
	if lad < 0 or mq < 0 or ua < 0 or ub < 0:
		_fail("siege deploy: no ladders / mantlet / units (%d %d %d %d)" % [lad, mq, ua, ub])
		return
	var total := 300 if quick else 700
	var now := 0
	var seen := {}  # peer -> [ladders carried by ua in the deployment, mantlet down, its length]
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			var sim = p.ls.sim
			if sim.phase == BattleSim.PHASE_DEPLOY:
				if p.me == 0 and now == 10:
					p.issue({"type": BattleSim.ORDER_PICKUP, "unit": ua, "equip": lad})
				if p.me == 0 and now == 30 and sim.u_carry[ua] == lad:
					p.issue({"type": BattleSim.ORDER_PLACE, "unit": ua, "x": sim.u_ax[ua] + 10 * 1024, "y": sim.u_ay[ua],
						"facing": sim.u_face[ua], "files": sim.u_files[ua]})
				if p.me == 1 and now == 12:
					p.issue({"type": BattleSim.ORDER_PICKUP, "unit": ub, "equip": mq})
					p.issue({"type": BattleSim.ORDER_PICKUP, "unit": ua, "equip": mq})  # (not B's unit: refused)
				if p.me == 1 and now == 40 and sim.u_carry[ub] == mq:
					p.issue({"type": BattleSim.ORDER_DROP, "unit": ub})
				if now == 70:
					p.issue({"type": BattleSim.ORDER_READY})
			elif not seen.has(p.name):
				seen[p.name] = [sim.q_state[lad] == BattleSim.Q_CARRIED and sim.q_unit[lad] == ua \
					and sim.q_x[lad] == sim.u_ax[ua], sim.q_state[mq] == BattleSim.Q_GROUND, sim.q_len[mq], sim.q_x[lad]]
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
	var n_ab := _compare(a, b, 0, "siege deploy A/B")
	if n_ab <= 0:
		_fail("siege deploy: no frames compared")
		return
	var sa: Array = seen.get("A", [])
	if sa.is_empty() or str(sa) != str(seen.get("B", [])) or not bool(sa[0]) or not bool(sa[1]):
		_fail("siege deploy: after the deployment A saw %s, B %s (want the ladders carried by A's unit, the mantlet down)" % [
			str(sa), str(seen.get("B", []))])
		return
	print("PASS siege deploy: A assigned its infantry to a ladder set in the deployment (carried from the start, moved with it), B its archers to a mantlet and put it down (%.1f m line); %d frames identical on both peers" % [
		int(sa[2]) / 1024.0, n_ab])


func _test_lockstep_siege() -> void:
	var scen := Scenarios.fair_siege(741, 3, 4, {"ladders": 3, "ram": 1, "towers": 1})
	scen["time_limit"] = 1200
	scen["ai_sides"] = [1]
	# Ammunition kinds and the wagon across peers: an archer unit of side 0
	# carrying fire arrows, a quarter of its load left, with a one-horse
	# wagon beside it; its commander switches it to fire arrows, then has it
	# refill at the wagon (docs/DESIGN.md "Ammunition kinds", "The
	# ammunition wagon").
	var a0: Dictionary = {}
	for ud in scen["units"]:
		if int(ud["side"]) == 0:
			a0 = ud
			break
	var arch2: int = (scen["units"] as Array).size()
	var au := Scenarios.unit(0, UT.ARCHER, 40, int(a0["x_m"]) + 30, int(a0["y_m"]) + (25 if int(a0["facing"]) == Scenarios.FACE_UP else -25), int(a0["facing"]))
	au["ak"] = UT.ammo_index("fire_arrows")
	au["ammo_pct"] = 25
	var wu := Scenarios.unit(0, UT.index_of("wagon2"), 8, int(a0["x_m"]) + 30, int(a0["y_m"]) + (36 if int(a0["facing"]) == Scenarios.FACE_UP else -36), int(a0["facing"]))
	wu["aks"] = [UT.ammo_index("fire_arrows")]
	scen["units"].append(au)
	scen["units"].append(wu)
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	# The siege tower is slow (about half a metre a second): it starts 25 m
	# out from the land-wall stretch nearest the attackers' first unit
	# (instead of at their edge) so that it is planted within the test.
	var tw_e := -1
	for k in (scen["equip"] as Array).size():
		if int(scen["equip"][k][0]) == BattleSim.EQ_TOWER:
			tw_e = k
	if tw_e >= 0:
		var u0 := -1
		for u in probe.n_units:
			if probe.u_side[u] == 0 and u0 < 0:
				u0 = u
		var bsg := -1
		var bd0 := 0
		for sg in probe.ws_x0.size():
			if (probe.ws_fl[sg] & (MapGen.SEG_SEA | MapGen.SEG_CIT)) != 0:
				continue
			var mp: Vector2i = BattleSim.seg_pt(probe, sg, BattleSim.seg_len(probe, sg) / 2)
			var d := absi(mp.x - probe.u_cx[u0]) + absi(mp.y - probe.u_cy[u0])
			if bsg < 0 or d < bd0:
				bsg = sg
				bd0 = d
		var mp0: Vector2i = BattleSim.seg_pt(probe, bsg, BattleSim.seg_len(probe, bsg) / 2)
		var dir: int = probe.ws_dir[bsg]
		scen["equip"][tw_e] = [BattleSim.EQ_TOWER, (mp0.x + FM.cos_a(dir) * 25 * 1024 / FM.TRIG_ONE) / 1024,
			(mp0.y + FM.sin_a(dir) * 25 * 1024 / FM.TRIG_ONE) / 1024]
		probe = BattleSim.new()
		probe.setup(scen, 4242)
	var home := _home_split(probe)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var total := 1500 if quick else 4500
	var c: Peer = null
	var c_join := -1
	var now := 0
	var orders := 0
	var dropped := false
	var a_carry_t := -1
	var b_carried := false
	var ram_q := -1
	var tw_q := -1
	for q in probe.n_eq:
		if probe.q_kind[q] == BattleSim.EQ_RAM:
			ram_q = q
		if probe.q_kind[q] == BattleSim.EQ_TOWER:
			tw_q = q
	var tw_snaps: Array = []  # A's sim: [tick, "pushing" / "planted"]
	# Its pushers: A's biggest plain infantry unit but the first (the ladders').
	var tw_u := -1
	var a_inf: Array = []
	for u in probe.n_units:
		if int(home[u]) == 0 and probe.u_cls[u] == UT.CLS_INF and UT.stat(probe.u_type[u], "wagon") < 0:
			a_inf.append(u)
	for k in range(1, a_inf.size()):
		if tw_u < 0 or probe.u_alive[a_inf[k]] > probe.u_alive[tw_u]:
			tw_u = a_inf[k]
	# Engines as equipment across peers: B leaves its bolt battery's engines,
	# A's archers take them up and later leave them.
	var bat := -1
	var arch := -1
	for u in probe.n_units:
		if probe.u_side[u] == 0 and bat < 0 and probe.u_type[u] == UT.BOLT:
			bat = u
		if probe.u_side[u] == 0 and arch < 0 and probe.u_type[u] == UT.ARCHER and int(home[u]) != int(home[bat]):
			arch = u
	var eg: int = probe.u_eg[bat]
	var e_left := false
	var a_eng_t := -1
	var a_eng_done := false
	var e_stage := 0  # snapshots of A's sim: 1 on the way to the engines, 2 working them, 3 left again
	var e_snaps: Array = []
	var k_sent := false
	var r_sent := false
	var r_snap := -1
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			var sim = p.ls.sim
			if p.ls.u_cmd[arch2] == p.me and now % 20 == 11:
				if not k_sent and sim.tick > 40:
					p.issue({"type": BattleSim.ORDER_AMMO, "unit": arch2, "on": 1})
					k_sent = true
					orders += 1
				elif k_sent and not r_sent and sim.tick > 90 and sim.u_akind[arch2] == 1:
					p.issue({"type": BattleSim.ORDER_REFILL, "unit": arch2, "on": 1})
					r_sent = true
					orders += 1
			if now % 20 == 9 + p.me * 5 and arch >= 0:
				if p.ls.u_cmd[bat] == p.me and not e_left and sim.tick > 150 and sim.u_eg[bat] == eg \
						and sim.u_state[bat] == BattleSim.U_READY:
					p.issue({"type": BattleSim.ORDER_DROP, "unit": bat})
					e_left = true
					orders += 1
				if p.ls.u_cmd[arch] == p.me and sim.u_state[arch] == BattleSim.U_READY and sim.engines_free(eg) \
						and sim.u_eg[bat] < 0 and not a_eng_done and sim.u_pick[arch] != BattleSim.PICK_ENG + eg:
					p.issue({"type": BattleSim.ORDER_PICKUP, "unit": arch, "engines": eg, "run": 1})
					orders += 1
				elif p.ls.u_cmd[arch] == p.me and sim.u_eg[arch] == eg:
					if a_eng_t < 0:
						a_eng_t = now
					elif now - a_eng_t > 300 and not a_eng_done:
						p.issue({"type": BattleSim.ORDER_DROP, "unit": arch})
						a_eng_done = true
						orders += 1
			if now % 20 == 5 + p.me * 7:
				var mine: Array = []
				for u in sim.n_units:
					if p.ls.u_cmd[u] == p.me and sim.u_state[u] == BattleSim.U_READY and sim.u_cls[u] == UT.CLS_INF \
							and sim.u_otype[u] == sim.u_type[u]:
						mine.append(u)  # (not the battery that left its engines)
				if mine.size() < 2:
					continue
				if p.me == 0:
					var ua: int = mine[0]
					if not dropped and sim.u_carry[ua] < 0 and sim.q_state[0] == BattleSim.Q_GROUND and sim.u_pick[ua] != 0:
						p.issue({"type": BattleSim.ORDER_PICKUP, "unit": ua, "equip": 0, "run": 1})
						orders += 1
					elif sim.u_carry[ua] == 0:
						if a_carry_t < 0:
							a_carry_t = now
						elif now - a_carry_t > 150 and not dropped:
							p.issue({"type": BattleSim.ORDER_DROP, "unit": ua})
							dropped = true
							orders += 1
					# The siege tower: A's second infantry to the nearest stretch.
					var ut: int = tw_u
					if tw_q >= 0 and ut >= 0 and sim.u_carry[ut] < 0 and sim.q_state[tw_q] == BattleSim.Q_GROUND and sim.u_pick[ut] != tw_q:
						p.issue({"type": BattleSim.ORDER_PICKUP, "unit": ut, "equip": tw_q, "run": 1})
						orders += 1
					elif tw_q >= 0 and ut >= 0 and sim.u_carry[ut] == tw_q and sim.u_stair[ut] == 0 and sim.u_order[ut] != BattleSim.O_MOVE:
						var tbest := -1
						var tbd := 0
						for sg in sim.ws_x0.size():
							var mp: Vector2i = BattleSim.seg_pt(sim, sg, BattleSim.seg_len(sim, sg) / 2)
							if BattleSim.ladder_set_for(sim, ut, sg, mp.x, mp.y) < 0:
								continue
							var d := absi(mp.x - sim.u_cx[ut]) + absi(mp.y - sim.u_cy[ut])
							if tbest < 0 or d < tbd:
								tbest = sg
								tbd = d
						if tbest >= 0:
							var tp: Vector2i = BattleSim.seg_pt(sim, tbest, BattleSim.seg_len(sim, tbest) / 2)
							p.issue({"type": BattleSim.ORDER_MOVE, "unit": ut, "x": tp.x, "y": tp.y, "facing": 768,
								"width": 20 * 1024, "run": 0})
							orders += 1
				else:
					var ur: int = mine[0]
					var ub: int = mine[1]
					if ram_q >= 0 and sim.u_carry[ur] < 0 and sim.q_state[ram_q] == BattleSim.Q_GROUND and sim.u_pick[ur] != ram_q:
						p.issue({"type": BattleSim.ORDER_PICKUP, "unit": ur, "equip": ram_q, "run": 1})
						orders += 1
					elif sim.u_carry[ur] == ram_q and sim.u_gtarget[ur] != 0 and sim.g_state[0] == BattleSim.GATE_CLOSED:
						p.issue({"type": BattleSim.ORDER_ATTACK, "unit": ur, "target": -1, "gate": 0, "run": 0})
						orders += 1
					if dropped and sim.u_carry[ub] < 0 and sim.q_state[0] == BattleSim.Q_GROUND and sim.u_pick[ub] != 0:
						p.issue({"type": BattleSim.ORDER_PICKUP, "unit": ub, "equip": 0, "run": 1})
						orders += 1
					elif sim.u_carry[ub] == 0 and sim.u_stair[ub] == 0:
						b_carried = true
						var best := -1
						var bd := 0
						for sg in sim.ws_x0.size():
							var mp: Vector2i = BattleSim.seg_pt(sim, sg, BattleSim.seg_len(sim, sg) / 2)
							if BattleSim.ladder_set_for(sim, ub, sg, mp.x, mp.y) < 0:
								continue
							var d := absi(mp.x - sim.u_cx[ub]) + absi(mp.y - sim.u_cy[ub])
							if best < 0 or d < bd:
								best = sg
								bd = d
						if best >= 0 and (sim.u_order[ub] != BattleSim.O_MOVE or sim.u_stair[ub] == 0):
							var lp: Vector2i = BattleSim.seg_pt(sim, best, BattleSim.seg_len(sim, best) / 2)
							p.issue({"type": BattleSim.ORDER_MOVE, "unit": ub, "x": lp.x, "y": lp.y, "facing": 768,
								"width": 20 * 1024, "run": 0})
							orders += 1
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		# Snapshot / restore across the pick-up and the drop: two copies of
		# A's sim restored from it run on equal.
		var sa = a.ls.sim
		var e_take := false
		if e_stage == 0 and sa.u_pick[arch] == BattleSim.PICK_ENG + eg:
			e_stage = 1
			e_take = true
		elif e_stage == 1 and sa.u_eg[arch] == eg and a_eng_t >= 0 and now - a_eng_t >= 60:
			e_stage = 2
			e_take = true
		elif e_stage == 2 and a_eng_done and sa.u_eg[arch] < 0:
			e_stage = 3
			e_take = true
		var tw_what := ""
		if tw_q >= 0 and tw_snaps.size() == 0 and sa.q_state[tw_q] == BattleSim.Q_CARRIED and sa.tick > 300:
			tw_what = "pushing"
		elif tw_q >= 0 and tw_snaps.size() == 1 and sa.q_state[tw_q] == BattleSim.Q_PLANTED:
			tw_what = "planted"
		if tw_what != "":
			var tb: PackedByteArray = sa.snapshot()
			var z1 := BattleSim.new()
			z1.setup(scen, 4242)
			var z2 := BattleSim.new()
			z2.setup(scen, 4242)
			if not z1.restore(tb) or not z2.restore(tb) or z1.state_hash() != sa.state_hash():
				_fail("siege lockstep: restoring A's sim with the siege tower %s did not reproduce its hash" % tw_what)
				return
			for t in 200:
				z1.step()
				z2.step()
				if z1.state_hash() != z2.state_hash():
					_fail("siege lockstep: copies restored with the siege tower %s diverged after %d ticks" % [tw_what, t + 1])
					return
			tw_snaps.append([sa.tick, tw_what])
		if r_snap < 0 and sa.u_rprog[arch2] == BattleSim.REFILL_FULL and sa.stat_refill_shots > 0:
			# Mid-refill at the wagon: two restored copies run on equal.
			r_snap = sa.tick
			var rb: PackedByteArray = sa.snapshot()
			var y1 := BattleSim.new()
			y1.setup(scen, 4242)
			var y2 := BattleSim.new()
			y2.setup(scen, 4242)
			if not y1.restore(rb) or not y2.restore(rb) or y1.state_hash() != sa.state_hash():
				_fail("siege lockstep: restoring A's sim mid-refill did not reproduce its hash")
				return
			for t in 200:
				y1.step()
				y2.step()
				if y1.state_hash() != y2.state_hash():
					_fail("siege lockstep: copies restored mid-refill diverged after %d ticks" % (t + 1))
					return
		if e_take:
			var blob: PackedByteArray = sa.snapshot()
			var x1 := BattleSim.new()
			x1.setup(scen, 4242)
			var x2 := BattleSim.new()
			x2.setup(scen, 4242)
			if not x1.restore(blob) or not x2.restore(blob) or x1.state_hash() != sa.state_hash():
				_fail("siege lockstep: restoring A's sim at the engines (stage %d) did not reproduce its hash" % e_stage)
				return
			for t in 200:
				x1.step()
				x2.step()
				if x1.state_hash() != x2.state_hash():
					_fail("siege lockstep: copies restored at the engines (stage %d) diverged after %d ticks" % [e_stage, t + 1])
					return
			e_snaps.append(sa.tick)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		elif now > 30 and (b_carried or now == total * 3 / 2):
			c_join = now
			c = _new_peer(scen, home, 1, "C", [0, 1])
			c.online = true
			c.latency = 2
			if not c.ls.restore(a.ls.snapshot()):
				_fail("siege lockstep: C could not restore A's snapshot")
				return
			c.hashes[c.ls.frame] = c.ls.state_hash()
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30
	var n_ab := _compare(a, b, 0, "siege A/B")
	var n_ac := _compare(a, c, c_join, "siege A/C") if c != null else 0
	var sim_a = a.ls.sim
	if n_ab < total / 2 or n_ac < 50:
		_fail("siege lockstep: too few frames compared (A/B %d, A/C %d)" % [n_ab, n_ac])
	elif n_ab > 0 and n_ac > 0:
		print("PASS siege lockstep: walls 3, ladders, a ram, tower engines, 20 min limit: %d frames A/B and %d A/C equal (C joined at frame %d, mid-carry %s); %d siege orders; picked up %d, dropped %d, planted %d, men up ladders %d, ram blows %d, tower hits %d, gates %s; sim tick %d" % [
			n_ab, n_ac, c_join, str(b_carried), orders, sim_a.stat_pickups, sim_a.stat_drops, sim_a.stat_planted,
			sim_a.stat_ladder_up, sim_a.stat_ram_blows, sim_a.stat_tower_hits, str(sim_a.g_state), sim_a.tick])
	if sim_a.stat_epick < 1 or sim_a.stat_edrop < 2 or e_snaps.size() < 3:
		_fail("siege lockstep: the engines were not left by B's battery, taken up and left by A's archers with snapshots on the way (%d / %d, snapshots at %s)" % [
			sim_a.stat_epick, sim_a.stat_edrop, str(e_snaps)])
	else:
		print("PASS siege lockstep engines: B's battery left them, A's archers took them up and left them (taken up %d, left %d), hashes equal; snapshot / restore on the way to them, while working them and once left (ticks %s) ran on identically" % [
			sim_a.stat_epick, sim_a.stat_edrop, str(e_snaps)])
	if not k_sent or not r_sent or r_snap < 0 or sim_a.stat_refill_shots <= 0 or sim_a.u_akind[arch2] != 1:
		_fail("siege lockstep: the archers' kind switch / wagon refill did not happen (sent %s %s, snapshot %d, shots %d)" % [
			str(k_sent), str(r_sent), r_snap, sim_a.stat_refill_shots])
	else:
		print("PASS siege lockstep kinds and wagon: archers switched to fire arrows, refilled %d missiles at the wagon; hashes equal; snapshot / restore mid-refill (tick %d) ran on identically" % [
			sim_a.stat_refill_shots, r_snap])
	if sim_a.stat_pickups < 3 or sim_a.stat_drops < 1 or not b_carried:
		_fail("siege lockstep: the equipment was not picked up, dropped and picked up again (%d / %d)" % [
			sim_a.stat_pickups, sim_a.stat_drops])
	elif not quick and sim_a.stat_planted == 0:
		_fail("siege lockstep: the ladders were never planted")
	if tw_snaps.size() < (1 if quick else 2) or (not quick and sim_a.stat_stw_planted < 1):
		_fail("siege lockstep: the siege tower was not pushed and planted across snapshots (%s; planted %d, men across %d, wrecked %d)" % [
			str(tw_snaps), sim_a.stat_stw_planted, sim_a.stat_stw_up, sim_a.stat_stw_wrecked])
	else:
		print("PASS siege lockstep siege tower: A pushed it and planted it (planted %d, men across %d), hashes equal; snapshot / restore %s ran on identically" % [
			sim_a.stat_stw_planted, sim_a.stat_stw_up, str(tw_snaps)])


# -------------------------------------------------------------- blocking ---

## Two peers (side 0, three heavy units in a 10 m street) against the AI's
## three coming down it; each peer sends its units at the enemy unit
## nearest them now and then; a third peer joins by snapshot once units
## are waiting behind friends who fight (the street fight under way).
func _test_lockstep_street() -> void:
	var units: Array = []
	for k in 3:
		units.append(Scenarios.unit(0, UT.HEAVY, 60, 150, 252 + k * 16, Scenarios.FACE_UP))
	for k in 3:
		units.append(Scenarios.unit(1, UT.HEAVY, 60, 150, 48 - k * 16, Scenarios.FACE_DOWN))
	for u in units:
		u["files"] = 8
	var scen := {"width_m": 300, "height_m": 300, "units": units, "ai_sides": [1],
		"terrain": {"kind": 0, "blocks": [[40, 60, 145, 240], [155, 60, 260, 240]], "urban": [[40, 60, 260, 240]]}}
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	# Not shortened by --quick: the columns meet and C joins after frame 900.
	var total := 1800
	var c: Peer = null
	var c_join := -1
	var now := 0
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			var sim = p.ls.sim
			if now == 20 + p.me * 7:
				# A stance order through the lockstep (pathing phase C6): each
				# peer's first unit holds the street; hashed from then on.
				for u in sim.n_units:
					if p.ls.u_cmd[u] == p.me:
						p.issue({"type": BattleSim.ORDER_STANCE, "unit": u, "stance": BattleSim.STANCE_HOLD})
						break
			if now % 40 == 5 + p.me * 13:
				for u in sim.n_units:
					if p.ls.u_cmd[u] != p.me or sim.u_state[u] != BattleSim.U_READY or sim.u_order[u] == BattleSim.O_ATTACK:
						continue
					var best := -1
					var bd := 0
					for o in sim.n_units:
						if sim.u_side[o] == 1 and sim.u_state[o] == BattleSim.U_READY:
							var d: int = absi(sim.u_cx[o] - sim.u_cx[u]) + absi(sim.u_cy[o] - sim.u_cy[u])
							if best < 0 or d < bd:
								best = o
								bd = d
					if best >= 0:
						p.issue({"type": BattleSim.ORDER_ATTACK, "unit": u, "target": best, "run": 0})
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		elif now > 30:
			var sa = a.ls.sim
			var fighting := false
			for u in sa.n_units:
				if sa.u_fighting[u] > 0:
					fighting = true
			if (fighting and sa.stat_queued > 20) or now == total * 3 / 2:
				c_join = now
				c = _new_peer(scen, home, 1, "C", [0, 1])
				c.online = true
				c.latency = 2
				if not c.ls.restore(a.ls.snapshot()):
					_fail("street lockstep: C could not restore A's snapshot")
					return
				c.hashes[c.ls.frame] = c.ls.state_hash()
				c.cursor = 0
				while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
					c.cursor += 1
				c.sent_k = 1 << 30
	var n_ab := _compare(a, b, 0, "street A/B")
	var n_ac := _compare(a, c, c_join, "street A/C") if c != null else 0
	var sim_a = a.ls.sim
	if n_ab < total / 2 or n_ac < 50:
		_fail("street lockstep: too few frames compared (A/B %d, A/C %d)" % [n_ab, n_ac])
	elif n_ab > 0 and n_ac > 0:
		print("PASS street lockstep: %d frames A/B and %d A/C equal (C joined at frame %d, mid street fight %s); waited behind friends %d, stopped at enemies %d, through friends %d; killed %d / %d; sim tick %d" % [
			n_ab, n_ac, c_join, str(c_join != total * 3 / 2), sim_a.stat_queued, sim_a.stat_blocked, sim_a.stat_pass,
			sim_a.u_killed[0] + sim_a.u_killed[1] + sim_a.u_killed[2], sim_a.u_killed[3] + sim_a.u_killed[4] + sim_a.u_killed[5], sim_a.tick])
	if sim_a.stat_queued == 0:
		_fail("street lockstep: nobody waited behind a fighting friend")
	var holds := 0
	for u in sim_a.n_units:
		if sim_a.u_stance[u] == BattleSim.STANCE_HOLD:
			holds += 1
	if sim_a.stn_on != 1 or holds != 2:
		_fail("street lockstep: the stance orders did not apply (stn_on %d, %d units holding the street)" % [sim_a.stn_on, holds])


## Unlimited deployment ("deploy_time" -1): two peers on side 0 against the
## AI; A is ready early, B much later: no countdown ends the deployment, the
## battle starts on B's Ready (frame after 140), on both peers at the same
## frame, and every frame's hash agrees.
func _test_deploy_unlimited() -> void:
	var scen: Dictionary = Scenarios.make("battle_2000")
	scen["terrain"] = {"kind": 2, "seed": 5}
	scen["deploy_time"] = -1
	scen["deploy_zones"] = Scenarios.field_zones(scen)
	scen["ai_sides"] = [1]
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var start_frame := {}
	var still := true
	var now := 0
	while now < 1500 and (a.ls.frame < 400 or b.ls.frame < 400):
		now += 1
		for p in peers:
			var sim = p.ls.sim
			if sim.phase == BattleSim.PHASE_DEPLOY:
				if now == 30 + p.me * 110:
					p.issue({"type": BattleSim.ORDER_READY})
			elif not start_frame.has(p.name):
				start_frame[p.name] = p.ls.frame
				if p.ls.frame < 100:  # (B's Ready is issued at step 140: A's alone started it)
					still = false
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
	var n_ab := _compare(a, b, 0, "deploy unlimited A/B")
	if n_ab <= 0 or not still or not start_frame.has("A") or not start_frame.has("B") \
			or a.ls.sim.dep_ticks != -1:
		_fail("deploy unlimited: frames %d, no early start %s, start frames %s" % [n_ab, str(still), str(start_frame)])
		return
	print("PASS deploy unlimited: no countdown, the battle started only after both Readies (frames %s); %d frames identical on both peers" % [
		str(start_frame), n_ab])


# ------------------------------------------------------------ deployment ---

## Two peers through the relay in a battle with a deployment phase.
## mode "coop": both on side 0 against the AI; A ready early, B later; a
##   third peer joins by snapshot during the deployment.
## mode "h2h": head-to-head (A side 0, B side 1, no AI); nobody readies
##   but A: the countdown starts the battle; then B drops (A is an enemy:
##   the AI takes B's side), comes back and is admitted (the AI hands it
##   back); gifts to the enemy refused.
## mode "h2h_drop": head-to-head, A ready early, B drops during the
##   deployment: the battle starts without waiting for B.
func _test_deploy(mode: String) -> void:
	var scen: Dictionary = Scenarios.make("battle_2000")
	scen["terrain"] = {"kind": 2, "seed": 5}
	scen["deploy_time"] = 40
	scen["deploy_zones"] = Scenarios.field_zones(scen)
	var h2h := mode != "coop"
	scen["ai_sides"] = [] if h2h else [1]
	if not h2h:
		# Field works: both sides' stakes (the players place side 0's in the
		# deployment through the lockstep, the AI side 1's at the start).
		scen["stakes"] = [2, 2]
		scen["caltrops"] = [1, 0]
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home: Array = []
	if h2h:
		for u in probe.n_units:
			home.append(probe.u_side[u])
	else:
		home = _home_split(probe)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var c: Peer = null
	var start_frame := {}
	var placed := {"A": 0, "B": 0}
	var works_n := 0
	var charged := {}
	var refused0: int = a.ls.rejected
	var now := 0
	var b_drop := 80 if mode == "h2h_drop" else (600 if mode == "h2h" else -1)
	var b_back := b_drop + 60 if mode == "h2h" else -1
	var ai_took := false
	var ai_gave := false
	var total := 900
	while now < total * 3 and a.ls.frame < total:
		now += 1
		for p in peers:
			if not p.online:
				continue
			var sim = p.ls.sim
			if sim.phase == BattleSim.PHASE_DEPLOY:
				if sim.tick != 0:
					_fail("%s %s: the sim clock ran during the deployment" % [mode, p.name])
				if now % 5 == p.me and now < 200:
					# Place one of my units somewhere in our half (clamped), and
					# try one of the other's (refused).
					var mine: Array = []
					var theirs: Array = []
					for u in sim.n_units:
						if p.ls.u_cmd[u] == p.me:
							mine.append(u)
						elif p.ls.u_cmd[u] >= 0:
							theirs.append(u)
					if not mine.is_empty():
						var u: int = mine[p.rng.randi() % mine.size()]
						p.issue({"type": BattleSim.ORDER_PLACE, "unit": u, "x": sim.u_ax[u] + (p.rng.randi() % 61 - 30) * 1024,
							"y": sim.u_ay[u] + (p.rng.randi() % 61 - 30) * 1024, "facing": sim.u_face[u], "files": 8 + p.rng.randi() % 10})
						placed[p.name] = int(placed[p.name]) + 1
					if not theirs.is_empty() and now % 20 == p.me:
						p.issue({"type": BattleSim.ORDER_PLACE, "unit": theirs[0], "x": 10 * 1024, "y": 10 * 1024,
							"facing": 0, "files": 8})
						if h2h:
							# A gift to the enemy: refused.
							p.issue({"type": Lockstep.C_GIFT, "unit": mine[0], "to": 1 - p.me})
				if not h2h and (now == 40 + p.me or now == 80 + p.me):
					# Field works of our side before our line: A a stakes line
					# (then turns it), B a stakes line and the caltrops.
					var fy := 1 << 30
					for u in sim.n_units:
						if sim.u_side[u] == 0:
							fy = mini(fy, sim.u_ay[u])
					var wx: int = sim.field_w / 2 + (p.me * 2 - 1) * 40 * 1024
					if now < 60:
						p.issue({"type": BattleSim.ORDER_WORKS, "kind": BattleSim.EQ_STAKES, "x": wx,
							"y": fy - 12 * 1024, "facing": 768})
						works_n += 1
					elif p.me == 0:
						for q in sim.n_eq:
							if sim.q_side[q] == 0 and sim.q_state[q] == BattleSim.Q_FIXED:
								p.issue({"type": BattleSim.ORDER_WORKS, "equip": q, "x": sim.q_x[q], "y": sim.q_y[q],
									"facing": 768 + 64})
								works_n += 1
								break
					else:
						p.issue({"type": BattleSim.ORDER_WORKS, "kind": BattleSim.EQ_CALTROPS, "x": wx,
							"y": fy - 30 * 1024, "facing": 768})
						works_n += 1
				var ready_at := 30 if p.me == 0 else (140 if mode == "coop" else -1)
				if now == ready_at:
					p.issue({"type": BattleSim.ORDER_READY})
			elif not start_frame.has(p.name):
				start_frame[p.name] = p.ls.frame
			elif not h2h and not charged.has(p.name):
				# Our riders charge the nearest enemy (across the AI's stakes).
				charged[p.name] = true
				for u in sim.n_units:
					if p.ls.u_cmd[u] == p.me and sim.u_cls[u] == UT.CLS_CAV:
						var t := -1
						var bd := 0
						for o in sim.n_units:
							if sim.u_side[o] == 1 and sim.u_state[o] == BattleSim.U_READY:
								var dd: int = absi(sim.u_ax[o] - sim.u_ax[u]) + absi(sim.u_ay[o] - sim.u_ay[u])
								if t < 0 or dd < bd:
									t = o
									bd = dd
						if t >= 0:
							p.issue({"type": BattleSim.ORDER_ATTACK, "unit": u, "target": t, "run": 1})
			elif now % 9 == p.me and (h2h or now > 400):
				_script(p, now, [])
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		if mode == "coop" and now == 60:
			# A third peer (B's seat on another device) joins during the deployment.
			c = _new_peer(scen, home, 1, "C", [0, 1])
			if not c.ls.restore(a.ls.snapshot()) or c.ls.state_hash() != a.ls.state_hash():
				_fail("deploy coop: C could not restore A's snapshot taken during the deployment")
				return
			if c.ls.sim.phase != BattleSim.PHASE_DEPLOY:
				_fail("deploy coop: the snapshot lost the deployment phase")
			c.hashes[c.ls.frame] = c.ls.state_hash()
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30
		if now == b_drop:
			b.online = false
			relay.drop(now, 1, 0)
		if mode == "h2h" and b_drop > 0 and now > b_drop and now < b_back and not ai_took:
			if a.ls.sim.ai_sides[1] != 0 and not a.ls.is_active(1):
				ai_took = true
				for u in a.ls.u_cmd.size():
					if a.ls.sim.u_side[u] == 1 and a.ls.u_cmd[u] != -1:
						_fail("h2h: a dropped enemy's unit went to the other player")
						break
		if now == b_back:
			var nb := _new_peer(scen, home, 1, "B", [0, 1])
			nb.latency = b.latency
			nb.d = b.d
			if not nb.ls.restore(a.ls.snapshot()):
				_fail("h2h: B could not restore after reconnecting")
				return
			nb.cursor = 0
			while nb.cursor < relay.items.size() and int(relay.items[nb.cursor]["s"]) <= nb.ls.last_s:
				nb.cursor += 1
			nb.n = int(relay.last_n.get(1, 0))
			nb.sent_k = int(relay.last_k.get(1, -1))
			nb.hashes = b.hashes
			relay.dropped.erase(1)
			b = nb
			peers[1] = b
			a.issue({"type": Lockstep.C_ADMIT, "who": 1, "keep": 0})
		if mode == "h2h" and now > b_back and b_back > 0 and not ai_gave and a.ls.is_active(1):
			ai_gave = a.ls.sim.ai_sides[1] == 0
	var n_ab := _compare(a, b, 0, "deploy %s A/B" % mode)
	var n_ac := _compare(a, c, 60, "deploy %s A/C" % mode) if c != null else 0
	var sf: int = start_frame.get("A", -1)
	var why := ""
	match mode:
		"coop":
			# B's ready (issued at clock 120) starts it, before the countdown (400).
			if sf < 100 or sf > 300:
				_fail("deploy coop: the battle started at frame %d (want after B's ready, before the countdown)" % sf)
			if c == null or n_ac < 100:
				_fail("deploy coop: too few frames compared for the joiner (%d)" % n_ac)
			var ws: BattleSim = a.ls.sim
			var fixed := [0, 0]
			for q in ws.n_eq:
				if ws.q_state[q] == BattleSim.Q_FIXED or ws.q_state[q] == BattleSim.Q_WRECKED:
					fixed[ws.q_side[q]] += 1
			if int(fixed[0]) != 3 or int(fixed[1]) != 2 or ws.stat_fw_cross <= 0:
				_fail("deploy coop: field works side 0 %d (want 3: two stakes, the caltrops), side 1 %d (the AI's 2), crossings %d" % [
					int(fixed[0]), int(fixed[1]), ws.stat_fw_cross])
			why = "started at frame %d on both readies; C joined during the deployment (%d frames equal); %d field works orders through the lockstep (A and B placed 3, the AI 2), riders crossed works %d times (%d rider-ticks stopped)" % [
				sf, n_ac, works_n, ws.stat_fw_cross, ws.stat_fw_stop]
		"h2h":
			if sf < 395 or sf > 410:
				_fail("deploy h2h: the countdown did not start the battle (frame %d)" % sf)
			if not ai_took:
				_fail("deploy h2h: the AI did not take over the dropped enemy's side")
			if not ai_gave:
				_fail("deploy h2h: the AI did not hand the side back on admission")
			if a.ls.rejected <= refused0:
				_fail("deploy h2h: no refusal (placing the enemy's units, gifts to the enemy)")
			why = "countdown started it at frame %d; B dropped: the AI took side 1, gave it back on admission; %d inputs refused" % [sf, a.ls.rejected]
		"h2h_drop":
			if sf < 40 or sf > 140:
				_fail("deploy h2h_drop: the battle did not start when B dropped (frame %d)" % sf)
			if a.ls.sim.ai_sides[1] == 0:
				_fail("deploy h2h_drop: the AI did not take B's side")
			why = "started at frame %d when the unready B dropped; the AI fights side 1" % sf
	# (The same start frame on both is implied by the hashes, which hold
	# the phase: start_frame is only when each peer's loop noticed it.)
	if n_ab < (60 if mode == "h2h_drop" else 300):
		_fail("deploy %s: too few frames compared (%d)" % [mode, n_ab])
	if int(placed["A"]) == 0 or int(placed["B"]) == 0:
		_fail("deploy %s: nothing placed" % mode)
	print("PASS deploy %s: %d frames equal A/B; %s; placements A %d B %d" % [mode, n_ab, why, int(placed["A"]), int(placed["B"])])


# ------------------------------------------------------ heroes and agents ---

func _test_lockstep_chars() -> void:
	var units: Array = [
		Scenarios.unit(0, UT.HEAVY, 60, 200, 270, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.HEAVY, 60, 300, 270, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.BOLT, 16, 110, 160, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.index_of("general"), 30, 240, 150, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.LIGHT, 60, 310, 225, Scenarios.FACE_DOWN)]
	units[4]["morale_pct"] = 10
	# (Their battery holds its fire: its bolts would cut down the assassin
	# walking in along its line of fire.)
	var scen := {"width_m": 400, "height_m": 400, "units": units, "ai_sides": [],
		"orders": [{"tick": 0, "type": BattleSim.ORDER_FIRE, "unit": 2, "on": 0}],
		"terrain": {"kind": 0},
		"chars": [[{"key": "assassin", "name": "A1"}, {"key": "assassin", "name": "A2"},
			{"key": "diplomat", "name": "D"}, {"key": "hero_foot", "name": "C"}], []]}
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var chars: Array[int] = []
	for u in probe.n_units:
		if probe.u_char[u] != 0:
			chars.append(u)
	var total := 1200
	var now := 0
	var sent := {"sab": false, "att": false, "par": false}
	var snap_t := -1
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			var sim = p.ls.sim
			if p.me == 0 and sim.tick > 5:
				if not sent["sab"] and p.ls.u_cmd[chars[0]] == 0:
					p.issue({"type": BattleSim.ORDER_SABOTAGE, "unit": chars[0], "eg": 0, "gate": -1})
					sent["sab"] = true
				if not sent["att"] and p.ls.u_cmd[chars[1]] == 0:
					p.issue({"type": BattleSim.ORDER_ATTEMPT, "unit": chars[1], "target": 3})
					sent["att"] = true
				if not sent["par"] and BattleSim.char_refusal(sim, {"type": BattleSim.ORDER_PARLEY, "unit": chars[2], "target": 4}) == "":
					p.issue({"type": BattleSim.ORDER_PARLEY, "unit": chars[2], "target": 4})
					sent["par"] = true
			if p.me == 1 and now == 50:
				# B's orders for A's characters are refused alike on both peers.
				p.issue({"type": BattleSim.ORDER_PARLEY, "unit": chars[2], "target": 4})
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		var sa = a.ls.sim
		if snap_t < 0 and sa.u_cho[chars[0]] == BattleSim.CHO_SAB_ENG and sa.u_chk[chars[0]] > 10:
			# Mid-sabotage: two copies restored from A's sim run on equal.
			snap_t = sa.tick
			var blob: PackedByteArray = sa.snapshot()
			var s1 := BattleSim.new()
			s1.setup(scen, 4242)
			var s2 := BattleSim.new()
			s2.setup(scen, 4242)
			if not s1.restore(blob) or not s2.restore(blob) or s1.state_hash() != sa.state_hash():
				_fail("chars lockstep: restoring A's sim mid-sabotage changed its hash")
				return
			for t in 300:
				s1.step()
				s2.step()
				if s1.state_hash() != s2.state_hash():
					_fail("chars lockstep: copies restored mid-sabotage diverged after %d ticks" % (t + 1))
					return
	var n_ab := _compare(a, b, 0, "chars A/B")
	var sa2 = a.ls.sim
	var sb2 = b.ls.sim
	var acts := "sabotage %d / %d, attempts %s / %s, parleys %d+%d / %d+%d, prisoners %d / %d" % [
		sa2.stat_sabotage, sb2.stat_sabotage, str(sa2.stat_attempt), str(sb2.stat_attempt),
		sa2.stat_parley_ok, sa2.stat_parley_fail, sb2.stat_parley_ok, sb2.stat_parley_fail, sa2.ch_pris[0], sb2.ch_pris[0]]
	if n_ab < total / 2 or snap_t < 0 or sa2.stat_sabotage <= 0 or sa2.stat_sabotage != sb2.stat_sabotage \
			or sa2.stat_attempt[0] + sa2.stat_attempt[1] + sa2.stat_attempt[2] != 1 \
			or sa2.stat_parley_ok + sa2.stat_parley_fail != 1 or str(sa2.stat_attempt) != str(sb2.stat_attempt):
		_fail("chars lockstep: %d frames compared, snapshot at %d, %s" % [n_ab, snap_t, acts])
	else:
		print("PASS chars lockstep: %d frames A/B equal; one order of each kind through the lockstep (%s; rejected %d); snapshot mid-sabotage at tick %d ran on equal" % [
			n_ab, acts, a.ls.rejected, snap_t])


func _test_lockstep_reinf() -> void:
	var units: Array = [
		Scenarios.unit(0, UT.HEAVY, 60, 120, 250, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.CAVALRY, 40, 60, 262, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.SPEAR, 60, 200, 250, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.HEAVY, 50, 120, 345, Scenarios.FACE_UP),
		Scenarios.unit(0, UT.ARCHER, 40, 200, 345, Scenarios.FACE_UP),
		Scenarios.unit(1, UT.HEAVY, 60, 120, 110, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.HEAVY, 60, 200, 110, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.JAVELIN, 40, 160, 95, Scenarios.FACE_DOWN),
		Scenarios.unit(1, UT.SPEAR, 60, 160, 15, Scenarios.FACE_DOWN)]
	for k in [3, 4, 8]:
		units[k]["reserve"] = 1
	var scen := {"width_m": 300, "height_m": 360, "units": units, "ai_sides": [1], "terrain": {"kind": 0}}
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	var home := _home_split(probe)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var total := 1600
	var c: Peer = null
	var c_join := -1
	var now := 0
	var wd_sent := false
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			var sim = p.ls.sim
			if p.me == 1 and not wd_sent and sim.tick > 3 and p.ls.u_cmd[1] == 1:
				p.issue({"type": BattleSim.ORDER_WITHDRAW, "unit": 1})  # (B's horse leave: a slot frees)
				wd_sent = true
			if now % 40 == 7 + p.me * 11:
				for u in sim.n_units:
					if p.ls.u_cmd[u] != p.me or sim.u_state[u] != BattleSim.U_READY or sim.u_order[u] != BattleSim.O_NONE:
						continue
					var best := -1
					var bd := 0
					for o in sim.n_units:
						if sim.u_side[o] == 1 and sim.u_state[o] == BattleSim.U_READY:
							var d: int = absi(sim.u_cx[o] - sim.u_cx[u]) + absi(sim.u_cy[o] - sim.u_cy[u])
							if best < 0 or d < bd:
								best = o
								bd = d
					if best >= 0:
						p.issue({"type": BattleSim.ORDER_ATTACK, "unit": u, "target": best, "run": 0})
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		elif a.ls.sim.stat_arrived > 0 and a.ls.sim.tick > 0:
			c_join = now
			c = _new_peer(scen, home, 1, "C", [0, 1])
			c.online = true
			c.latency = 2
			if not c.ls.restore(a.ls.snapshot()):
				_fail("reinf lockstep: C could not restore A's snapshot")
				return
			c.hashes[c.ls.frame] = c.ls.state_hash()
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30
	var n_ab := _compare(a, b, 0, "reinf A/B")
	var n_ac := _compare(a, c, c_join, "reinf A/C") if c != null else 0
	var sa = a.ls.sim
	var sb = b.ls.sim
	var arr_a: Array = []
	var arr_b: Array = []
	for u in sa.n_units:
		if sa.u_arr[u] >= 0:
			arr_a.append("%d@%d" % [u, sa.u_arr[u]])
		if sb.u_arr[u] >= 0:
			arr_b.append("%d@%d" % [u, sb.u_arr[u]])
	var ordered := 0
	for u in [3, 4]:
		if sa.u_arr[u] >= 0 and (sa.u_order[u] != BattleSim.O_NONE or sa.u_killed[u] + sa.u_withdrawn[u] + sa.u_routed_off[u] > 0):
			ordered += 1
	if n_ab < total / 2 or n_ac < 50 or arr_a.size() < 3 or str(arr_a) != str(arr_b) or sa.u_arr[3] < 0 \
			or sa.u_arr[3] >= BattleSim.REINF_TIME or sa.u_arr[8] < 0:
		_fail("reinf lockstep: A/B %d, A/C %d frames; arrivals A %s B %s" % [n_ab, n_ac, str(arr_a), str(arr_b)])
	else:
		print("PASS reinf lockstep: %d frames A/B and %d A/C equal (C joined at frame %d, after the first arrival); arrivals (unit@tick) %s on both, %d by the REINF_TIME rule; side 0's arrivals ordered by their players %d of 2; sim tick %d" % [
			n_ab, n_ac, c_join, " ".join(arr_a), sa.stat_arr_late, ordered, sa.tick])


# ------------------------------------------------------ end of battle ---

func _test_lockstep_end() -> void:
	for run in 2:
		var scen: Dictionary = Scenarios.make("test_pike_front")
		var home := [0, 1]
		var relay := Relay.new()
		var a := _new_peer(scen, home, 0, "A", [0, 1])
		var b := _new_peer(scen, home, 1, "B", [0, 1])
		a.latency = 1
		b.latency = 3
		b.d = 4
		var peers: Array[Peer] = [a, b]
		var c: Peer = null
		var c_join := -1
		var now := 0
		var early_sent := false
		var pur_sent := false
		var end_sent := false
		var pur_seen := -1
		while now < 20000 and not (a.ls.sim.ended != 0 and b.ls.sim.ended != 0 and (c == null or c.ls.sim.ended != 0)):
			now += 1
			for p in peers:
				var sim = p.ls.sim
				if run == 0 and p.me == 1 and not early_sent and sim.tick > 5:
					p.issue({"type": BattleSim.ORDER_PURSUE})  # (before the decision: nothing)
					early_sent = true
				if run == 0 and p.me == 1 and not pur_sent and sim.winner >= 0:
					p.issue({"type": BattleSim.ORDER_PURSUE})
					pur_sent = true
				if p.me == 0 and not end_sent and sim.winner >= 0 and sim.tick - sim.decided_tick >= (700 if run == 0 else 30):
					p.issue({"type": BattleSim.ORDER_END})
					end_sent = true
				p.flush(relay, now)
				p.deliver(relay, now)
				p.run(p.rng.randi() % 3, true)
			if pur_seen < 0 and a.ls.sim.pursue != 0:
				pur_seen = a.ls.sim.tick
			if c != null:
				c.flush(relay, now)
				c.deliver(relay, now)
				c.run(4, true)
			elif run == 0 and pur_seen >= 0 and a.ls.sim.tick > pur_seen + 50:
				c_join = now
				c = _new_peer(scen, home, 1, "C", [0, 1])
				c.latency = 2
				if not c.ls.restore(a.ls.snapshot()):
					_fail("end lockstep: C could not restore A's snapshot")
					return
				c.hashes[c.ls.frame] = c.ls.state_hash()
				c.cursor = 0
				while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
					c.cursor += 1
				c.sent_k = 1 << 30
		# Let everyone reach the same frame.
		for k in 200:
			now += 1
			for p in peers:
				p.flush(relay, now)
				p.deliver(relay, now)
				p.run(4, true)
		var n_ab := _compare(a, b, 0, "end A/B")
		var n_ac := _compare(a, c, c_join, "end A/C") if c != null else 0
		var sa = a.ls.sim
		var sb = b.ls.sim
		var dec: int = sa.decided_tick
		var ok: bool = n_ab > 500 and sa.ended != 0 and sb.ended != 0 and sa.pursue == sb.pursue and dec == sb.decided_tick \
				and sa.end_how() == "end"
		if run == 0:
			ok = ok and sa.pursue == 1 and pur_seen > dec and n_ac > 100 and c.ls.sim.ended != 0 and c.ls.sim.pursue == 1
		else:
			ok = ok and sa.pursue == 0
		if not ok:
			_fail("end lockstep run %d: A/B %d, A/C %d frames; decided %d / %d, pursue %d / %d (seen %d), ended %d / %d, %s" % [
				run, n_ab, n_ac, dec, sb.decided_tick, sa.pursue, sb.pursue, pur_seen, sa.ended, sb.ended, sa.end_how()])
		elif run == 0:
			print("PASS end lockstep: B's Continue before the decision ignored, after it the pursue flag on all three (tick %d, decided %d); C joined by snapshot during the pursuit; A's End battle ended it on every peer (%s); %d frames A/B and %d A/C equal" % [
				pur_seen, dec, sa.end_how(), n_ab, n_ac])
		else:
			print("PASS end lockstep: A's End battle 3 s after the decision ended it on both (pursue 0); %d frames A/B equal" % n_ab)


# ------------------------------------------- fighting from buildings (2c) ---

## Slice 2c (docs/DESIGN.md "Forts and fighting from buildings"): two peers
## on side 1 in a West village: peer A's musket company goes into the
## flat-roofed building nearest it by ORDER_OCCUPY through the lockstep,
## peer B's foot stand in the street by it; the AI's attackers (side 0)
## shoot at the building and storm its door. A third peer joins by snapshot while the building is held. Every
## frame's hash agrees on all three.
func _test_lockstep_occupy() -> void:
	var sc := Scenarios.west_town(11, 0, 0, 1, 0, MapGen.PAL_DRY, MapGen.CUL_LATIN)  # (Terrain.K_FLAT)
	var keep: Array = []
	var got := {}
	for ud in sc["units"]:
		var key := "%d:%s" % [int(ud["side"]), UT.key_of(int(ud["type"]))]
		if (key == "1:musketeers" or key == "1:rodeleros" or key == "0:musketeers" or key == "0:rodeleros" or key == "0:cutlass") \
				and not got.has(key):
			got[key] = true
			keep.append(ud)
	if not got.has("1:rodeleros"):
		var extra: Dictionary = (keep[0] as Dictionary).duplicate()
		for ud in keep:
			if int(ud["side"]) == 1:
				extra = (ud as Dictionary).duplicate()
		extra["type"] = UT.index_of("cutlass")
		extra["x_m"] = int(extra["x_m"]) + 12
		keep.append(extra)
	sc["units"] = keep
	sc["deploy_zones"] = []
	sc["ai_sides"] = [0]
	var probe := BattleSim.new()
	probe.setup(sc, 4242)
	var home: Array = []
	var k := 0
	for u in probe.n_units:
		if probe.u_side[u] == 1:
			home.append(k % 2)
			k += 1
		else:
			home.append(-1)
	var occ_u := -1
	for u in probe.n_units:
		if home[u] == 0 and UT.cls(probe.u_type[u]) == UT.CLS_MISSILE:
			occ_u = u
	if occ_u < 0:
		for u in probe.n_units:
			if home[u] == 0:
				occ_u = u
	var bb := -1
	var bd := 1 << 40
	for b in probe.ob_ok.size():
		if probe.ob_ok[b] == 0 or probe.ob_flat[b] == 0:
			continue
		var d: int = absi(probe.ob_dx[b] - probe.u_ax[occ_u]) + absi(probe.ob_dy[b] - probe.u_ay[occ_u])
		if d < bd:
			bd = d
			bb = b
	var relay := Relay.new()
	var a := _new_peer(sc, home, 0, "A", [0, 1])
	var b := _new_peer(sc, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var total := 1500
	var c: Peer = null
	var c_join := -1
	var now := 0
	var sent := false
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			if p.me == 0 and now == 15 and not sent:
				sent = true
				p.issue({"type": BattleSim.ORDER_OCCUPY, "unit": occ_u, "building": bb, "run": 1})
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		elif now > 30 and (a.ls.sim.u_occ[occ_u] > 0 and a.ls.frame > 400 or now == total * 3 / 2):
			c_join = now
			c = _new_peer(sc, home, 1, "C", [0, 1])
			c.online = true
			c.latency = 2
			if not c.ls.restore(a.ls.snapshot()):
				_fail("occupy lockstep: C could not restore A's snapshot")
				return
			c.hashes[c.ls.frame] = c.ls.state_hash()
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30
	var n_ab := _compare(a, b, 0, "occupy A/B")
	var n_ac := _compare(a, c, c_join, "occupy A/C") if c != null else 0
	var sa = a.ls.sim
	if n_ab < total / 2 or n_ac < 50:
		_fail("occupy lockstep: too few frames compared (A/B %d, A/C %d)" % [n_ab, n_ac])
	elif sa.stat_occ_in < 1:
		_fail("occupy lockstep: nobody went into a building (building %d)" % bb)
	elif n_ab > 0 and n_ac > 0:
		print("PASS occupy lockstep: %d frames A/B and %d A/C equal (C joined at frame %d with the building held); in %d, out %d, door blows %d, stopped %d; sim tick %d" % [
			n_ab, n_ac, c_join, sa.stat_occ_in, sa.stat_occ_out, sa.stat_occ_door, sa.stat_occ_stop, sa.tick])


func _test_lockstep_wp() -> void:
	var sc: Dictionary = Scenarios.make("skirmish")
	sc["ai_sides"] = [1]
	var probe := BattleSim.new()
	probe.setup(sc, 4242)
	var home := _home_split(probe)
	var ua := -1
	var ub := -1
	for u in probe.n_units:
		if UT.stat(probe.u_type[u], "fixed") != 0 or UT.cls(probe.u_type[u]) == UT.CLS_ART:
			continue
		if home[u] == 0 and ua < 0:
			ua = u
		elif home[u] == 1 and ub < 0:
			ub = u
	var ut := -1  # (A's final attack: the first enemy line unit)
	for u in probe.n_units:
		if ut < 0 and probe.u_side[u] != probe.u_side[ua] and UT.cls(probe.u_type[u]) != UT.CLS_ART:
			ut = u
	var M := BattleSim.M
	var w := 24 * M
	var relay := Relay.new()
	var a := _new_peer(sc, home, 0, "A", [0, 1])
	var b := _new_peer(sc, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var total := 1500
	var c: Peer = null
	var c_join := -1
	var now := 0
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			var ps = p.ls.sim
			if p.me == 0 and now == 15:
				var ax: int = ps.u_ax[ua]
				var ay: int = ps.u_ay[ua]
				p.issue({"type": BattleSim.ORDER_MOVE, "unit": ua, "x": ax, "y": ay - 25 * M, "facing": 768, "width": w, "run": 0})
				p.issue({"type": BattleSim.ORDER_MOVE, "unit": ua, "x": ax + 30 * M, "y": ay - 25 * M, "facing": 0, "width": w, "run": 1, "append": 1})
				p.issue({"type": BattleSim.ORDER_MOVE, "unit": ua, "x": ax + 30 * M, "y": ay - 55 * M, "facing": 768, "width": w, "run": 0, "append": 1})
				p.issue({"type": BattleSim.ORDER_ATTACK, "unit": ua, "target": ut, "run": 0, "append": 1})
				# (B's unit: refused alike.)
				p.issue({"type": BattleSim.ORDER_MOVE, "unit": ub, "x": ax, "y": ay, "facing": 0, "width": w, "run": 0, "append": 1})
			if p.me == 1 and now == 18:
				var bx: int = ps.u_ax[ub]
				var by: int = ps.u_ay[ub]
				p.issue({"type": BattleSim.ORDER_MOVE, "unit": ub, "x": bx - 20 * M, "y": by - 20 * M, "facing": 768, "width": w, "run": 0})
				p.issue({"type": BattleSim.ORDER_MOVE, "unit": ub, "x": bx - 40 * M, "y": by - 20 * M, "facing": 512, "width": w, "run": 0, "append": 1})
			if p.me == 1 and now == 120:
				var bx2: int = ps.u_ax[ub]
				var by2: int = ps.u_ay[ub]
				p.issue({"type": BattleSim.ORDER_MOVE, "unit": ub, "x": bx2 - 40 * M, "y": by2 - 50 * M, "facing": 768, "width": w, "run": 1, "append": 1})
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		elif now > 30 and ((a.ls.sim.stat_wp_pop >= 1 and (a.ls.sim.u_wpn[ua] > 0 or a.ls.sim.u_wpn[ub] > 0)) or now == total * 3 / 2):
			c_join = now
			c = _new_peer(sc, home, 1, "C", [0, 1])
			c.online = true
			c.latency = 2
			if not c.ls.restore(a.ls.snapshot()):
				_fail("waypoints lockstep: C could not restore A's snapshot")
				return
			c.hashes[c.ls.frame] = c.ls.state_hash()
			c.cursor = 0
			while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
				c.cursor += 1
			c.sent_k = 1 << 30
	var n_ab := _compare(a, b, 0, "waypoints A/B")
	var n_ac := _compare(a, c, c_join, "waypoints A/C") if c != null else 0
	var sa = a.ls.sim
	var sb = b.ls.sim
	if n_ab < total / 2 or n_ac < 50:
		_fail("waypoints lockstep: too few frames compared (A/B %d, A/C %d)" % [n_ab, n_ac])
	elif sa.stat_wp_atk != 1 or sb.stat_wp_atk != 1 or (c != null and c.ls.sim.stat_wp_atk != 1):
		_fail("waypoints lockstep: the final attack given A %d B %d C %d (target %d)" % [sa.stat_wp_atk, sb.stat_wp_atk, c.ls.sim.stat_wp_atk if c != null else -1, ut])
	elif sa.stat_wp_pop < 3 or sa.stat_wp_pop != sb.stat_wp_pop or sa.wp_on != 1:
		_fail("waypoints lockstep: pops A %d B %d (wp_on %d)" % [sa.stat_wp_pop, sb.stat_wp_pop, sa.wp_on])
	elif n_ab > 0 and n_ac > 0:
		print("PASS waypoints lockstep: %d frames A/B and %d A/C equal (C joined at frame %d with waypoints queued); %d waypoints popped on each, A's final attack on unit %d given on all three; rejected A %d B %d" % [
			n_ab, n_ac, c_join, sa.stat_wp_pop, ut, a.ls.rejected, b.ls.rejected])


# ------------------------------------------------- a fleet at the shore ---

func _test_lockstep_shore() -> void:
	var scen: Dictionary = Scenarios.shore_battle(1, 1, [0])
	var probe := BattleSim.new()
	probe.setup(scen, 4242)
	if probe.shp_on == 0:
		_fail("shore lockstep: no ships on the map")
		return
	# Side 1 (the defenders) alternate between players 0 and 1; the attackers are the AI's. The ships (units the
	# sim adds) go to the player of their side's first scenario unit (player 0).
	var home: Array = []
	var k := 0
	for u in (scen["units"] as Array).size():
		if int(scen["units"][u]["side"]) == 1:
			home.append(k % 2)
			k += 1
		else:
			home.append(-1)
	var relay := Relay.new()
	var a := _new_peer(scen, home, 0, "A", [0, 1])
	var b := _new_peer(scen, home, 1, "B", [0, 1])
	a.latency = 1
	b.latency = 3
	b.d = 4
	var peers: Array[Peer] = [a, b]
	var mine: Array = []   # side 1's hulls
	for s in probe.sh_side.size():
		if probe.sh_side[s] == 1:
			mine.append(probe.sh_unit[s])
	var total := 700 if quick else 1300
	var now := 0
	var c: Peer = null
	var c_join := -1
	var sent_a := false
	var sent_b := false
	var snap_ok := false
	while now < total * 3 and mini(a.ls.frame, b.ls.frame) < total:
		now += 1
		for p in peers:
			var sim = p.ls.sim
			if p.me == 0 and not sent_a and sim.tick > 40:
				p.issue({"type": BattleSim.ORDER_LAND, "unit": mine[0]})   # (its own frigate)
				sent_a = true
			if p.me == 1 and not sent_b and sim.tick > 60:
				p.issue({"type": BattleSim.ORDER_LAND, "unit": mine[1]})   # (a sloop player 0 commands: refused alike)
				sent_b = true
			p.flush(relay, now)
			p.deliver(relay, now)
			p.run(p.rng.randi() % 3, true)
		if c != null:
			c.flush(relay, now)
			c.deliver(relay, now)
			c.run(4, true)
		else:
			var sa0 = a.ls.sim
			var s0: int = sa0.u_ship[mine[0]]
			var pu: int = sa0.sh_party[s0]
			if sa0.sh_land[s0] >= 0 and pu >= 0 and sa0.u_wet[pu] > 0 and sa0.tick > sa0.sh_land[s0] + 5:
				c_join = now
				c = _new_peer(scen, home, 1, "C", [0, 1])
				c.online = true
				c.latency = 2
				if not c.ls.restore(a.ls.snapshot()):
					_fail("shore lockstep: C could not restore A's snapshot")
					return
				c.hashes[c.ls.frame] = c.ls.state_hash()
				c.cursor = 0
				while c.cursor < relay.items.size() and int(relay.items[c.cursor]["s"]) <= c.ls.last_s:
					c.cursor += 1
				c.sent_k = 1 << 30
				# Copies restored mid-paddle run on equal.
				var kb: PackedByteArray = sa0.snapshot()
				var k1 := BattleSim.new()
				k1.setup(scen, 4242)
				var k2 := BattleSim.new()
				k2.setup(scen, 4242)
				snap_ok = k1.restore(kb) and k2.restore(kb) and k1.state_hash() == sa0.state_hash()
				for t in 200:
					k1.step()
					k2.step()
					if k1.state_hash() != k2.state_hash():
						snap_ok = false
						break
	var n_ab := _compare(a, b, 0, "shore A/B")
	var n_ac := _compare(a, c, c_join, "shore A/C") if c != null else 0
	var sa = a.ls.sim
	var sb = b.ls.sim
	var lands_a: Array = []
	var lands_b: Array = []
	for s in sa.sh_side.size():
		lands_a.append(sa.sh_land[s])
		lands_b.append(sb.sh_land[s])
	var s_a: int = sa.u_ship[mine[0]]
	var s_b: int = sa.u_ship[mine[1]]
	if n_ab < total / 2 or n_ac < 50 or not snap_ok or str(lands_a) != str(lands_b) or sa.sh_land[s_a] < 0 \
			or sa.sh_land[s_b] >= 0 and sa.sh_land[s_b] < 60:
		_fail("shore lockstep: A/B %d, A/C %d frames, snapshot copies %s; lands A %s B %s" % [n_ab, n_ac, str(snap_ok),
			str(lands_a), str(lands_b)])
	else:
		print("PASS shore lockstep: %d frames A/B and %d A/C equal (C joined at frame %d, a party on the water); the Land ticks %s on both (the frigate's by its player; the sloop's from the other player refused); copies restored mid-paddle equal" % [
			n_ab, n_ac, c_join, str(lands_a)])


func _test_malformed() -> void:
	var sc: Dictionary = Scenarios.make("skirmish")
	sc["ai_sides"] = [1]
	var probe := BattleSim.new()
	probe.setup(sc.duplicate(true), 4242)
	var home := _home_split(probe)
	var mine: Array[int] = []
	var enemy := -1
	for u in probe.n_units:
		if home[u] == 0 and UT.stat(probe.u_type[u], "fixed") == 0 and UT.cls(probe.u_type[u]) != UT.CLS_ART:
			mine.append(u)
		elif probe.u_side[u] == 1 and enemy < 0:
			enemy = u
	if mine.size() < 2 or enemy < 0:
		_fail("malformed: skirmish has no two units of player 0 and an enemy")
		return
	var u0: int = mine[0]
	var u1: int = mine[1]
	var nu: int = probe.n_units
	var M := BattleSim.M
	var mv := func(u: int, dx: int) -> Dictionary:
		return {"type": BattleSim.ORDER_MOVE, "unit": u, "x": probe.u_ax[u] + dx * M, "y": probe.u_ay[u] - 10 * M,
			"facing": 768, "width": 30 * M, "run": 0}
	var no := func(o: Dictionary, key: String) -> Dictionary:
		var o2 := o.duplicate()
		o2.erase(key)
		return o2
	# Each bad input: [input, refused by the lockstep (true) or skipped by the sim (false)].
	var bad: Array = []
	for v in ["abc", true, [1], {"a": 1}, null, 1.5, 1e20, 1 << 40, INF]:
		var o: Dictionary = mv.call(u0, 5)
		o["x"] = v
		bad.append([o, true])
	bad.append([{"type": Lockstep.C_PAUSE, "want": "yes"}, true])
	bad.append([{"type": [BattleSim.ORDER_HALT], "unit": u0}, true])
	bad.append([no.call(mv.call(u0, 5), "unit"), true])
	var far: Dictionary = mv.call(u0, 5)
	far["unit"] = nu + 4
	bad.append([far, true])
	for key in ["x", "y", "facing", "width"]:
		bad.append([no.call(mv.call(u0, 5), key), false])
		var adv: Dictionary = no.call(mv.call(u0, 5), key)
		adv["type"] = BattleSim.ORDER_ADVANCE
		bad.append([adv, false])
	bad.append([{"type": BattleSim.ORDER_ATTACK, "unit": u0, "run": 1}, false])
	bad.append([{"type": BattleSim.ORDER_ATTACK, "unit": u0, "target": nu + 3, "run": 1}, false])
	bad.append([{"type": BattleSim.ORDER_ATTACK, "unit": u0, "target": -5, "run": 1}, false])
	for typ in [BattleSim.ORDER_RELEASE, BattleSim.ORDER_ATTEMPT, BattleSim.ORDER_PARLEY]:
		bad.append([{"type": typ, "unit": u0}, false])
	var n_sim := 0
	for b in bad:
		if not bool(b[1]):
			n_sim += 1
	var peers: Array = []
	for k in 3:
		var ls = Lockstep.new()
		ls.setup(sc.duplicate(true), 4242, home, [0, 1], 0)
		peers.append(ls)
	var a = peers[0]
	var b = peers[1]
	var c = peers[2]
	var n := [0, 0]
	var k_bad_at := bad.size() + 2
	var p_bad_at := bad.size() + 4
	var last_at := bad.size() + 10
	var last_mv: Dictionary = mv.call(u0, -12)
	var bad_frames := 0
	var differ := ""
	var applied_dx := -1
	for fr in last_at + 40:
		for p in [0, 1]:
			var k := fr + 2
			var os_all: Array = []
			var os_ok: Array = []
			if p == 0 and fr < bad.size():
				os_all.append(bad[fr][0])
				var ok_mv: Dictionary = mv.call(u1, 4 if fr % 2 == 0 else -4)
				os_all.append(ok_mv)
				os_ok.append(ok_mv)
			elif p == 0 and fr == last_at:
				os_all.append(last_mv)
				os_ok.append(last_mv)
			var msg := {"p": p, "n": n[p] + 1, "k": k, "o": os_all}
			var msg_c := {"p": p, "n": n[p] + 1, "k": k, "o": os_ok}
			if p == 1 and fr == k_bad_at:
				# A bad mark: the message counts, its inputs (a well formed move here) are dropped, the mark stays.
				msg["k"] = "late"
				msg["o"] = [mv.call(mine[mine.size() - 1], 3)]
				msg_c.erase("k")
			for q in 3:
				var o2: Array = []
				for o in (msg_c if q == 2 else msg)["o"]:
					var o3: Dictionary = o.duplicate()
					o3["f"] = k
					o2.append(o3)
				var m2: Dictionary = (msg_c if q == 2 else msg).duplicate()
				m2["o"] = o2
				if q == 1:
					m2 = JSON.parse_string(JSON.stringify(m2))
				var r: String = peers[q].receive(m2)
				if r != "ok":
					differ = "peer %d answered %s to player %d's message at frame %d" % [q, r, p, fr]
			n[p] += 1
		if fr == p_bad_at:
			# A bad player: "bad", nothing changes (its place in a stream cannot be known).
			var junk := {"p": [0], "n": n[0] + 1, "k": fr + 3, "o": [mv.call(u0, 2)]}
			if a.receive(junk) != "bad" or b.receive(JSON.parse_string(JSON.stringify(junk))) != "bad":
				differ = "a message with a bad player was not refused"
		for q in 3:
			if not peers[q].can_advance():
				differ = "peer %d cannot advance at frame %d (waiting for %s)" % [q, fr, str(peers[q].waiting_for())]
			else:
				peers[q].advance()
		if a.state_hash() != b.state_hash() or a.state_hash() != c.state_hash():
			bad_frames += 1
		if fr == last_at + 3:
			applied_dx = a.sim.u_dx[u0]
		if differ != "":
			break
	if differ != "":
		_fail("malformed: " + differ)
		return
	if bad_frames > 0:
		_fail("malformed: the raw, the JSON and the clean peer differ on %d frames" % bad_frames)
		return
	if a.rejected != b.rejected or a.rejected <= c.rejected or str(a.marks) != str(b.marks) \
			or str(a.last_n) != str(b.last_n) or str(a.marks) != str(c.marks) or str(a.last_n) != str(c.last_n):
		_fail("malformed: receipt differs: rejected %d / %d / %d, marks %s / %s / %s, last_n %s / %s / %s" % [
			a.rejected, b.rejected, c.rejected, a.marks, b.marks, c.marks, a.last_n, b.last_n, c.last_n])
		return
	if a.sim.stat_bad_orders != n_sim or b.sim.stat_bad_orders != n_sim or c.sim.stat_bad_orders != 0:
		_fail("malformed: the sim skipped %d / %d / %d orders, %d expected on A and B" % [a.sim.stat_bad_orders,
			b.sim.stat_bad_orders, c.sim.stat_bad_orders, n_sim])
		return
	var want_x := clampi(int(last_mv["x"]), 0, a.sim.field_w)
	if applied_dx != want_x:
		_fail("malformed: the later valid move was not applied (dx %d, %d sent)" % [applied_dx, want_x])
		return
	print("PASS malformed: %d bad inputs (%d refused by the lockstep, %d skipped by the sim), a bad mark and a bad player; raw, JSON and clean peers equal on %d frames, rejected %d / %d (%d clean), the later move applied" % [
		bad.size(), bad.size() - n_sim, n_sim, last_at + 40, a.rejected, b.rejected, c.rejected])
