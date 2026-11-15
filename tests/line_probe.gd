extends SceneTree
## Line probe (docs/design/battle_sim.md "Formed lines: the covered man, flank
## scoring, pole weapons out of order"): scripted duels, no AI, headless.
## Who piles on whom, how long a line holds, where the blows land, and the
## owner's cases (close fighters against a pike block: front, rear, flank,
## pinned in front, kited, in woods; skirmishers against a formed and a
## disordered line).
##   godot --headless --script res://tests/line_probe.gd -- [--seeds=24] [--only=a,b] [--group=line|pike|skirm|broken|order|missile|doctrine] [--json=PATH] [--list]
## Side 0's unit 0 is measured. Per case: time to decision, each side's
## losses, side wins, unit 0 broke (and when), attackers in reach of each
## targeted man of unit 0 by his place (covered: front rank, both
## neighbours up within 2 m, unit ready and in order; exposed: front rank
## otherwise; rear ranks; broken: unit not ready or the man routing / down),
## blows on unit 0 by its zone (a cooldown that rose, the striker in reach),
## its men killed per 10 s while formed and in the first 30 s after the
## break, and the sim's counters (cover bars, sidearm blows, pike turns);
## unit 0's losses before its first contact (the missile cases), and for
## unit 1 (the attacker) the share of its men in reach of their man while in
## contact, its men switching from one living man to another (per man per 10 s)
## and its closest pair of men (every 5th tick while fighting; the share of
## men whose nearest friend is under half SEPARATION).
## Missile units used as close fighters have no ammunition and no skirmish
## order (a player sending them in with the sword). Seeds 1000 + 7919 s.
const BattleSim := preload("res://sim/battle_sim.gd")
const Scenarios := preload("res://sim/scenarios.gd")
const UT := preload("res://sim/unit_types.gd")
const FM := preload("res://sim/fixed_math.gd")
const Terrain := preload("res://sim/terrain.gd")
const UP := Scenarios.FACE_UP
const DOWN := Scenarios.FACE_DOWN
const LEFT := Scenarios.FACE_LEFT
const M := BattleSim.M
const MAX_T := 3600

## Close fighters of equal price to a pike block (600 gold).
const CLOSE := {"buccaneers": 86, "canoe_raiders": 150, "rodeleros": 100, "heavy": 100}


func _atk(tick: int, u: int, t: int, run: int = 0) -> Dictionary:
	return {"tick": tick, "type": BattleSim.ORDER_ATTACK, "unit": u, "target": t, "run": run}


func _u(side: int, key: String, count: int, x: int, y: int, face: int, files: int = -1) -> Dictionary:
	return Scenarios.unit(side, UT.index_of(key), count, x, y, face, files)


## Men of row `key` for 600 gold (the probe's equal price).
func _nq(key: String) -> int:
	return 600 / UT.stat(UT.index_of(key), "cost")


func _sc(units: Array, orders: Array, woods: bool = false) -> Dictionary:
	var sc := {"width_m": 300, "height_m": 300, "ai_sides": [], "units": units, "orders": orders}
	if woods:
		sc["terrain"] = {"kind": Terrain.K_FLAT, "woods": [[150, 165, 90, 70, 2]]}
	return sc


## name -> [group, scenario, units with no ammunition / skirmish, unit kept disordered (-1 none)]
func _cases() -> Dictionary:
	var c := {}
	c["front_heavy"] = ["line", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, "heavy", 100, 150, 140, DOWN, 25)],
		[_atk(0, 0, 1), _atk(0, 1, 0)]), [], -1]
	c["front_spear"] = ["line", _sc([_u(0, "spear", 100, 150, 170, UP, 25), _u(1, "heavy", 100, 150, 140, DOWN, 25)],
		[_atk(0, 0, 1), _atk(0, 1, 0)]), [], -1]
	c["front_pike"] = ["line", _sc([_u(0, "pike", 120, 150, 170, UP, 20), _u(1, "heavy", 100, 150, 140, DOWN, 25)],
		[_atk(0, 1, 0)]), [], -1]
	c["front_musket"] = ["line", _sc([_u(0, "musketeers", 100, 150, 170, UP, 25), _u(1, "musketeers", 100, 150, 140, DOWN, 25)],
		[_atk(0, 0, 1), _atk(0, 1, 0)]), [0, 1], -1]
	c["hold_heavy"] = ["line", _sc([_u(0, "heavy", 100, 150, 170, UP), _u(1, "heavy", 100, 150, 140, DOWN)],
		[_atk(0, 1, 0)]), [], -1]
	c["spear_spear"] = ["line", _sc([_u(0, "spear", 100, 150, 170, UP, 25), _u(1, "spear", 100, 150, 140, DOWN, 25)],
		[_atk(0, 0, 1), _atk(0, 1, 0)]), [], -1]
	c["flank"] = ["line", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, "heavy", 100, 150, 130, DOWN, 25),
		_u(1, "heavy", 100, 200, 160, LEFT, 25)], [_atk(0, 1, 0), _atk(0, 0, 1), _atk(250, 2, 0, 1)]), [], -1]
	c["overlap"] = ["line", _sc([_u(0, "heavy", 100, 150, 170, UP, 20), _u(1, "heavy", 100, 150, 140, DOWN, 40)],
		[_atk(0, 0, 1), _atk(0, 1, 0)]), [], -1]
	for k in CLOSE:
		var nx: int = CLOSE[k]
		var nm := "canoe" if k == "canoe_raiders" else ("bucc" if k == "buccaneers" else ("rodel" if k == "rodeleros" else "heavy"))
		var dry := [1] if UT.cls(UT.index_of(k)) == UT.CLS_MISSILE else []
		var pk := "w_pikemen"
		c["pk_front_" + nm] = ["pike", _sc([_u(0, pk, 120, 150, 170, UP, 20), _u(1, k, nx, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), dry, -1]
		c["pk_rear_" + nm] = ["pike", _sc([_u(0, pk, 120, 150, 170, UP, 20), _u(1, k, nx, 150, 200, UP)],
			[_atk(0, 1, 0)]), dry, -1]
		c["pk_flank_" + nm] = ["pike", _sc([_u(0, pk, 120, 150, 170, UP, 20), _u(1, k, nx, 195, 173, LEFT)],
			[_atk(0, 1, 0)]), dry, -1]
		c["pk_pinned_" + nm] = ["pike", _sc([_u(0, pk, 120, 150, 170, UP, 20), _u(1, k, nx, 150, 215, UP),
			_u(1, "heavy", 100, 150, 140, DOWN, 25)], [_atk(0, 2, 0), _atk(250, 1, 0)]), dry, -1]
		c["pk_kited_" + nm] = ["pike", _sc([_u(0, pk, 120, 150, 170, UP, 20), _u(1, k, nx, 150, 215, UP),
			_u(1, "buccaneers", 60, 150, 100, DOWN)], [_atk(0, 2, 0), _atk(250, 1, 0)]), dry, -1]
		c["pk_woods_" + nm] = ["pike", _sc([_u(0, pk, 120, 150, 170, UP, 20), _u(1, k, nx, 150, 140, DOWN)],
			[_atk(0, 1, 0)], true), dry, -1]
	c["pk_front_rome_heavy"] = ["pike", _sc([_u(0, "pike", 120, 150, 170, UP, 20), _u(1, "heavy", 100, 150, 140, DOWN, 25)],
		[_atk(0, 1, 0)]), [], -1]
	c["pk_rear_rome_heavy"] = ["pike", _sc([_u(0, "pike", 120, 150, 170, UP, 20), _u(1, "heavy", 100, 150, 200, UP, 25)],
		[_atk(0, 1, 0)]), [], -1]
	c["skirm_formed"] = ["skirm", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, "canoe_raiders", 150, 150, 140, DOWN)],
		[_atk(0, 1, 0)]), [1], -1]
	c["skirm_disordered"] = ["skirm", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, "canoe_raiders", 150, 150, 140, DOWN)],
		[_atk(0, 1, 0)]), [1], 0]
	# Broken (kept disordered) heavy line against a broken pike block of equal price (600 gold), by a
	# skirmisher unit (canoe raiders 150, 600) and a light close-fighter unit (Rome light infantry 150, 600).
	for k in ["canoe_raiders", "light"]:
		var nm2 := "canoe" if k == "canoe_raiders" else "light"
		var dry2 := [1] if k == "canoe_raiders" else []
		c["dis_heavy_" + nm2] = ["broken", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, k, 150, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), dry2, 0]
		c["dis_pike_" + nm2] = ["broken", _sc([_u(0, "w_pikemen", 120, 150, 170, UP, 20), _u(1, k, 150, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), dry2, 0]
		c["ord_heavy_" + nm2] = ["broken", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, k, 150, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), dry2, -1]
	# Order (the note's (b)): equal heavy lines, side 0's out of order at contact (60, as after crossing dense woods; keep_dis 100 + unit: set once at its first contact).
	c["contact_dis_heavy"] = ["order", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, "heavy", 100, 150, 140, DOWN, 25)],
		[_atk(0, 0, 1), _atk(0, 1, 0)]), [], 100]
	c["contact_ord_heavy"] = ["order", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, "heavy", 100, 150, 140, DOWN, 25)],
		[_atk(0, 0, 1), _atk(0, 1, 0)]), [], -1]
	# Order after a chase: side 0's heavy runs down a weak light unit (40, breaks at once), then is sent at a
	# fresh heavy line standing beyond it.
	c["chase_fresh"] = ["order", _sc([_u(0, "heavy", 100, 150, 200, UP, 25), _u(1, "light", 40, 150, 170, DOWN, 20),
		_u(1, "heavy", 100, 150, 100, DOWN, 25)], [_atk(0, 0, 1, 1), _atk(200, 0, 2, 0)]), [], -1]
	# Order after woods: side 0's heavy walks through a band of medium woods and meets a fresh heavy line beyond.
	var wsc := _sc([_u(0, "heavy", 100, 150, 215, UP, 25), _u(1, "heavy", 100, 150, 120, DOWN, 25)], [_atk(0, 0, 1, 0)])
	wsc["terrain"] = {"kind": Terrain.K_FLAT, "woods": [[150, 170, 100, 25, 2]]}
	c["woods_fresh"] = ["order", wsc, [], -1]
	# The unit melee doctrine (docs/design/battle_sim.md "Unit melee doctrine", 2026-11-15), group "doctrine";
	# equal price (600 gold: count = 600 / the row's cost) unless the name says eq (equal numbers).
	# Legionaries (principes: the legionary edge) against Iberian heavy foot of the same stats (scutarii: none)
	# on a phalangite block's front, flank and rear.
	for k in ["principes", "scutarii"]:
		var nl := _nq(k)
		c["lg_front_" + k] = ["doctrine", _sc([_u(0, "phalangites", 120, 150, 170, UP, 20), _u(1, k, nl, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), [], -1]
		c["lg_flank_" + k] = ["doctrine", _sc([_u(0, "phalangites", 120, 150, 170, UP, 20), _u(1, k, nl, 195, 173, LEFT)],
			[_atk(0, 1, 0)]), [], -1]
		c["lg_rear_" + k] = ["doctrine", _sc([_u(0, "phalangites", 120, 150, 170, UP, 20), _u(1, k, nl, 150, 200, UP)],
			[_atk(0, 1, 0)]), [], -1]
	c["lg_rear_heavy"] = ["doctrine", _sc([_u(0, "pike", 120, 150, 170, UP, 20), _u(1, "heavy", 100, 150, 200, UP, 25)],
		[_atk(0, 1, 0)]), [], -1]
	c["lg_rear_rodel"] = ["doctrine", _sc([_u(0, "pike", 120, 150, 170, UP, 20), _u(1, "rodeleros", 100, 150, 200, UP, 25)],
		[_atk(0, 1, 0)]), [], -1]
	# Spears and pikes out of order (kept disordered) against light and heavy foot; spears in order for comparison.
	for k in ["light", "heavy"]:
		var nk := _nq(k)
		c["dis_spear_" + k] = ["doctrine", _sc([_u(0, "spear", _nq("spear"), 150, 170, UP, 25), _u(1, k, nk, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), [], 0]
		c["ord_spear_" + k] = ["doctrine", _sc([_u(0, "spear", _nq("spear"), 150, 170, UP, 25), _u(1, k, nk, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), [], -1]
		c["dis_rpike_" + k] = ["doctrine", _sc([_u(0, "pike", 120, 150, 170, UP, 20), _u(1, k, nk, 150, 140, DOWN)],
			[_atk(0, 1, 0)]), [], 0]
	# Shot in melee, no ammunition (bayonet, clubbed musket, cutlass, hanger): against Rome's light infantry, and
	# against each other at equal price and at equal numbers (100 a side); both sides attack.
	for k in ["musketeers", "colonial_militia", "marines", "grenadiers"]:
		c["sh_%s_light" % k] = ["doctrine", _sc([_u(0, k, _nq(k), 150, 170, UP), _u(1, "light", 150, 150, 140, DOWN)],
			[_atk(0, 0, 1), _atk(0, 1, 0)]), [0], -1]
	for pr in [["marines", "musketeers"], ["musketeers", "colonial_militia"], ["grenadiers", "musketeers"], ["marines", "colonial_militia"]]:
		c["sh_%s_%s" % pr] = ["doctrine", _sc([_u(0, pr[0], _nq(pr[0]), 150, 170, UP), _u(1, pr[1], _nq(pr[1]), 150, 140, DOWN)],
			[_atk(0, 0, 1), _atk(0, 1, 0)]), [0, 1], -1]
		c["sh_eq_%s_%s" % pr] = ["doctrine", _sc([_u(0, pr[0], 100, 150, 170, UP, 25), _u(1, pr[1], 100, 150, 140, DOWN, 25)],
			[_atk(0, 0, 1), _atk(0, 1, 0)]), [0, 1], -1]
	# Musketeers flanked in melee (the bayonet against the clubbed musket): a musketeer line fighting a
	# musketeer line in front, light infantry into its flank.
	c["sh_musk_flanked"] = ["doctrine", _sc([_u(0, "musketeers", 100, 150, 170, UP, 25), _u(1, "musketeers", 100, 150, 130, DOWN, 25),
		_u(1, "light", 100, 200, 160, LEFT, 25)], [_atk(0, 1, 0), _atk(0, 0, 1), _atk(150, 2, 0, 1)]), [0, 1], -1]
	# Cutlass men (one pistol volley at contact) against buccaneers (no musket balls: hand to hand) and light infantry.
	c["cl_cutlass_bucc"] = ["doctrine", _sc([_u(0, "buccaneers", _nq("buccaneers"), 150, 170, UP), _u(1, "cutlass", _nq("cutlass"), 150, 140, DOWN)],
		[_atk(0, 1, 0)]), [0], -1]
	c["cl_cutlass_light"] = ["doctrine", _sc([_u(0, "light", 150, 150, 170, UP), _u(1, "cutlass", _nq("cutlass"), 150, 140, DOWN)],
		[_atk(0, 1, 0)]), [], -1]
	# Canoe raiders with their javelins (close fighters: they throw on the way in and close) against javelin
	# skirmishers (the West's atlatl men and Rome's javelinmen, standing) and into an unpinned pike block's rear.
	for k in ["atlatl", "javelin"]:
		c["cn_canoe_" + k] = ["doctrine", _sc([_u(0, k, _nq(k), 150, 170, UP), _u(1, "canoe_raiders", 150, 150, 120, DOWN)],
			[_atk(0, 1, 0)]), [], -1]
	for k in ["atlatl", "javelin"]:
		c["cn_canoe_%s_run" % k] = ["doctrine", _sc([_u(0, k, _nq(k), 150, 170, UP), _u(1, "canoe_raiders", 150, 150, 120, DOWN)],
			[_atk(0, 1, 0, 1)]), [], -1]
	c["cn_canoe_pkrear"] = ["doctrine", _sc([_u(0, "w_pikemen", 120, 150, 170, UP, 20), _u(1, "canoe_raiders", 150, 150, 210, UP)],
		[_atk(0, 1, 0)]), [], -1]
	# Loose close fighters in woods against a heavy line kept out of order and one in order (the edge on a
	# disordered unit), and against a pike block in woods.
	for k in ["buccaneers", "canoe_raiders", "cutlass", "native_warriors", "maroons"]:
		var dk := [1] if UT.cls(UT.index_of(k)) == UT.CLS_MISSILE else []
		c["wd_%s_dis" % k] = ["doctrine", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, k, _nq(k), 150, 140, DOWN)],
			[_atk(0, 1, 0)], true), dk, 0]
		c["wd_%s_ord" % k] = ["doctrine", _sc([_u(0, "heavy", 100, 150, 170, UP, 25), _u(1, k, _nq(k), 150, 140, DOWN)],
			[_atk(0, 1, 0)], true), dk, -1]
		c["wd_%s_pike" % k] = ["doctrine", _sc([_u(0, "w_pikemen", 120, 150, 170, UP, 20), _u(1, k, _nq(k), 150, 140, DOWN)],
			[_atk(0, 1, 0)], true), dk, -1]
	# Missiles against armour: unit 0 walks 150 m at 80 shooters standing (no orders); its losses before contact.
	for tk2 in ["heavy", "w_pikemen", "native_warriors"]:
		for sh in ["archer", "musketeers"]:
			var n0 := 120 if tk2 == "w_pikemen" else 100
			c["msl_%s_%s" % [sh, tk2]] = ["missile", _sc([_u(0, tk2, n0, 150, 200, UP, 20 if tk2 == "w_pikemen" else 25),
				_u(1, sh, 80, 150, 50, DOWN, 20)], [_atk(0, 0, 1)]), [], -1]
	return c


func _initialize() -> void:
	var seeds := 24
	var only: Array = []
	var group := ""
	var json_path := ""
	var cases := _cases()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="): seeds = int(a.substr(8))
		elif a.begins_with("--only="): only = a.substr(7).split(",")
		elif a.begins_with("--group="): group = a.substr(8)
		elif a.begins_with("--json="): json_path = a.substr(7)
		elif a == "--list":
			for k in cases: print(k, " ", cases[k][0])
			quit(0)
			return
	var jf: FileAccess = null
	if json_path != "":
		jf = FileAccess.open(json_path, FileAccess.WRITE)
	print("line_probe: COVER_MAX %d ZONE_END_FLANK %d ARM_OUT_ON %d ARM_TURN_ON %d ARM_PIN %d SWARM_ON %d" % [
		BattleSim.COVER_MAX, BattleSim.ZONE_END_FLANK, BattleSim.ARM_OUT_ON, BattleSim.ARM_TURN_ON, BattleSim.ARM_PIN, BattleSim.SWARM_ON])
	for name: String in cases:
		if not only.is_empty() and not only.has(name): continue
		if group != "" and cases[name][0] != group: continue
		var r := _run(name, cases[name], seeds)
		print(_line(r))
		if jf != null:
			jf.store_line(JSON.stringify(r))
	if jf != null:
		jf.close()
	quit(0)


func _run(name: String, cs: Array, seeds: int) -> Dictionary:
	var sc: Dictionary = cs[1]
	var dry: Array = cs[2]
	var keep_dis: int = cs[3]
	# Attackers in reach per targeted man: 0 covered, 1 exposed front rank, 2 rear ranks, 3 broken / down.
	var att_n := PackedInt64Array(); att_n.resize(4)
	var att_sum := PackedInt64Array(); att_sum.resize(4)
	var att_3 := PackedInt64Array(); att_3.resize(4)
	var blows := PackedInt64Array(); blows.resize(3)
	var dur := 0.0; var lost0 := 0.0; var lost_s0 := 0.0; var lost_s1 := 0.0
	var wins := [0, 0, 0]
	var brk := 0; var brk_t := 0.0
	var pre_t := 0; var pre_k := 0; var post_t := 0; var post_k := 0
	var barred := 0; var sidearm := 0; var turns := 0; var pis_s := 0; var pis_k := 0
	var per_seed := []
	var pre_contact := 0
	var strike_sum := 0.0; var strike_n := 0; var flips := 0; var man_ticks1 := 0
	var min_sep := 1 << 30; var sep_n := 0; var sep_close := 0
	var t_us := 0
	var ticks := 0
	for s in seeds:
		var sim := BattleSim.new()
		sim.setup(sc.duplicate(true), 1000 + s * 7919)
		for u: int in dry:
			sim.u_ammo[u] = 0
			sim.u_skirm[u] = 0
			for i in sim.n:
				if sim.unit_of[i] == u:
					sim.ammo[i] = 0
		var n: int = sim.n
		var pcd := PackedInt32Array(); pcd.resize(n)
		var broke := -1
		var k_at := 0
		var ptg := PackedInt32Array(); ptg.resize(n); ptg.fill(-1)
		var contact_t := -1
		while sim.tick < MAX_T and sim.ended == 0:
			if keep_dis >= 0 and keep_dis < 100:
				sim.u_disorder[keep_dis] = maxi(sim.u_disorder[keep_dis], 60)
			var t0 := Time.get_ticks_usec()
			sim.step()
			t_us += Time.get_ticks_usec() - t0
			ticks += 1
			if broke < 0 and sim.u_state[0] != BattleSim.U_READY:
				broke = sim.tick
			if contact_t < 0 and (sim.u_fighting[0] > 0 or sim.ended != 0):
				contact_t = sim.tick
				pre_contact += sim.u_killed[0]
				if keep_dis >= 100:
					sim.u_disorder[keep_dis - 100] = maxi(sim.u_disorder[keep_dis - 100], 60)  # (out of order at contact)
			# Unit 1 (the attacker): share of its men in reach of their man, while it is in contact;
			# its nearest pair of men (every 5th tick); its men switching from one man to another.
			if sim.u_contact[1] != 0 and sim.u_alive[1] > 0 and sim.u_state[1] == BattleSim.U_READY:
				var in1 := 0
				for i in n:
					if sim.unit_of[i] != 1 or sim.state[i] >= 4: continue
					var t1: int = sim.target[i]
					if t1 >= 0 and sim.state[t1] < 4 and FM.approx_len(sim.pos_x[t1] - sim.pos_x[i], sim.pos_y[t1] - sim.pos_y[i]) <= sim.u_reach[1] + M:
						in1 += 1
					if t1 >= 0 and ptg[i] >= 0 and t1 != ptg[i] and sim.state[ptg[i]] < 4:  # (not his man killed)
						flips += 1
				strike_sum += float(in1) / sim.u_alive[1]
				strike_n += 1
				man_ticks1 += sim.u_alive[1]
				if sim.tick % 5 == 0 and sim.u_fighting[1] > 0:
					var xs := []
					for i in n:
						if sim.unit_of[i] == 1 and sim.state[i] < 4: xs.append(i)
					for a in xs.size():
						var best := 1 << 30
						for b in xs.size():
							if a == b: continue
							var dd := FM.approx_len(sim.pos_x[xs[a]] - sim.pos_x[xs[b]], sim.pos_y[xs[a]] - sim.pos_y[xs[b]])
							if dd < best: best = dd
						if best < 1 << 30:
							min_sep = mini(min_sep, best)
							sep_n += 1
							if best < BattleSim.SEPARATION / 2: sep_close += 1
			for i in n:
				ptg[i] = sim.target[i]
			var ready: bool = sim.u_state[0] == BattleSim.U_READY
			var st: PackedInt32Array = sim.state
			var tg: PackedInt32Array = sim.target
			var cd: PackedInt32Array = sim.cooldown
			var files: int = maxi(mini(sim.files_of(0), sim.u_alive[0]), 1)
			if ready:
				pre_t += 1
				k_at = sim.u_killed[0]
			var cnt := {}
			for i in n:
				if st[i] >= 4 or sim.u_side[sim.unit_of[i]] != 1: continue
				var t := tg[i]
				if t < 0 or sim.unit_of[t] != 0 or st[t] >= 4: continue
				var d := FM.approx_len(sim.pos_x[i] - sim.pos_x[t], sim.pos_y[i] - sim.pos_y[t])
				var inr: bool = d <= sim.u_reach[sim.unit_of[i]] + M
				if inr:
					cnt[t] = int(cnt.get(t, 0)) + 1
				if ready and inr and cd[i] > pcd[i] and cd[i] >= 5:
					blows[sim._zone(0, sim.pos_x[i], sim.pos_y[i])] += 1
			for t: int in cnt:
				var b := _place(sim, t, files)
				var k: int = cnt[t]
				att_n[b] += 1
				att_sum[b] += k
				if k >= 3: att_3[b] += 1
			pcd = cd.duplicate()
		if broke >= 0 and sim.u_alive[0] > 0:
			var t_end := broke + 300
			while sim.tick < t_end and sim.u_alive[0] > 0:
				sim.step()
			post_k += sim.u_killed[0] - k_at
			post_t += mini(sim.tick - broke, 300)
		elif broke >= 0:
			post_k += sim.u_killed[0] - k_at
			post_t += maxi(sim.tick - broke, 1)
		pre_k += k_at
		var dt: float = (sim.decided_tick if sim.decided_tick >= 0 else sim.tick) / 10.0
		dur += dt
		lost0 += sim.u_killed[0]
		var k0 := 0; var k1 := 0
		for u in sim.n_units:
			if sim.u_side[u] == 0: k0 += sim.u_killed[u]
			else: k1 += sim.u_killed[u]
		lost_s0 += k0; lost_s1 += k1
		var w: int = sim.winner if sim.winner >= 0 and sim.winner <= 1 else 2
		wins[w] += 1
		if broke >= 0:
			brk += 1; brk_t += broke / 10.0
		barred += sim.stat_cover_barred
		sidearm += sim.stat_sidearm
		turns += sim.stat_arm_turn
		pis_s += sim.stat_pis_shots
		pis_k += sim.stat_pis_kills
		per_seed.append([dt, w, k0, k1, broke])
	var sd := float(seeds)
	var r := {"case": name, "group": cs[0], "seeds": seeds,
		"cover_max": BattleSim.COVER_MAX, "end_flank": BattleSim.ZONE_END_FLANK, "arm_out": BattleSim.ARM_OUT_ON,
		"arm_turn": BattleSim.ARM_TURN_ON, "arm_pin": BattleSim.ARM_PIN, "swarm": BattleSim.SWARM_ON,
		"decided_s": dur / sd, "u0_lost": lost0 / sd, "side0_lost": lost_s0 / sd, "side1_lost": lost_s1 / sd,
		"win0": wins[0], "win1": wins[1], "draw": wins[2], "u0_broke": brk, "u0_broke_s": brk_t / maxi(brk, 1),
		"kill_formed_10s": 100.0 * pre_k / maxi(pre_t, 1), "kill_broken_10s": 100.0 * post_k / maxi(post_t, 1),
		"cover_barred": barred / sd, "sidearm_blows": sidearm / sd, "arm_turns": turns / sd,
		"tick_ms": t_us / 1000.0 / maxi(ticks, 1), "per_seed": per_seed,
		"u0_lost_before_contact": pre_contact / sd, "pistol_shots": pis_s / sd, "pistol_kills": pis_k / sd,
		"u1_striking_pct": 100.0 * strike_sum / maxi(strike_n, 1),
		"u1_switch_per_man_10s": 100.0 * flips / maxi(man_ticks1, 1),
		"u1_min_sep_m": (min_sep / 1024.0) if min_sep < 1 << 30 else -1.0,
		"u1_close_pair_pct": 100.0 * sep_close / maxi(sep_n, 1)}
	var labels := ["covered", "exposed", "rear", "broken"]
	for b in 4:
		r["att_" + labels[b]] = float(att_sum[b]) / maxi(att_n[b], 1)
		r["att3_" + labels[b]] = 100.0 * att_3[b] / maxi(att_n[b], 1)
		r["mt_" + labels[b]] = att_n[b]
	var bt := blows[0] + blows[1] + blows[2]
	r["blows"] = bt
	r["blow_front_pct"] = 100.0 * blows[0] / maxi(bt, 1)
	r["blow_flank_pct"] = 100.0 * blows[1] / maxi(bt, 1)
	r["blow_rear_pct"] = 100.0 * blows[2] / maxi(bt, 1)
	return r


## The place of man t of unit 0 (see the header).
func _place(sim: BattleSim, t: int, files: int) -> int:
	var st: PackedInt32Array = sim.state
	if sim.u_state[0] != BattleSim.U_READY or st[t] == BattleSim.S_ROUTING or st[t] == BattleSim.S_DOWN:
		return 3
	var sl: int = sim.slot_of[t]
	if sl >= files:
		return 2
	if sl < 1 or sl >= files - 1 or sim.u_disorder[0] >= BattleSim.DISORDERED:
		return 1
	var base: int = sim.u_slot_base[0]
	for o: int in [-1, 1]:
		var j: int = sim.slot_soldier[base + sl + o]
		if j < 0 or st[j] >= BattleSim.S_ROUTING:
			return 1
		if FM.approx_len(sim.pos_x[j] - sim.pos_x[t], sim.pos_y[j] - sim.pos_y[t]) > 2 * M:
			return 1
	return 0


func _line(r: Dictionary) -> String:
	return "%-22s %5.1f s  win0/1/draw %2d/%2d/%2d  lost u0 %5.1f s0 %5.1f s1 %5.1f  broke %2d @%5.1f  att cov %.2f exp %.2f rear %.2f brk %.2f  blows f/fl/r %2.0f/%2.0f/%2.0f%%  kill/10s %.2f -> %.2f  bar %.0f side %.0f turn %.0f" % [
		r["case"], r["decided_s"], r["win0"], r["win1"], r["draw"], r["u0_lost"], r["side0_lost"], r["side1_lost"],
		r["u0_broke"], r["u0_broke_s"], r["att_covered"], r["att_exposed"], r["att_rear"], r["att_broken"],
		r["blow_front_pct"], r["blow_flank_pct"], r["blow_rear_pct"], r["kill_formed_10s"], r["kill_broken_10s"],
		r["cover_barred"], r["sidearm_blows"], r["arm_turns"]] + ("  pre-contact %.1f  u1 striking %.0f%% switch %.2f minsep %.2f m close %.1f%%" % [
		r["u0_lost_before_contact"], r["u1_striking_pct"], r["u1_switch_per_man_10s"], r["u1_min_sep_m"], r["u1_close_pair_pct"]])
